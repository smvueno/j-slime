import AppKit
@preconcurrency import ApplicationServices
import Metal
import QuartzCore
import SlimeCore
import SlimeRender

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let radius = 26.0
    private var sim: SlimeSimulation?
    private var overlays: OverlayController?
    private var displayLink: CADisplayLink?
    private var pollTimer: Timer?
    private var lastTimestamp: CFTimeInterval?
    private var lastTrusted = false
    private var lastDock: Box?
    private var lastScreens: [Box] = []
    private let tuningStore = TuningStore()
    private var settingsWindow: SettingsWindow?
    /// Slider changes apply at once. The file is written once they stop for a moment.
    private var pendingSave: SoftBodyParams?
    private var saveTimer: Timer?
    private var lastDockPoll: CFTimeInterval = 0
    /// Keeps him from being napped while he is actually moving.
    /// Released while a still clip is asleep, and again on quit.
    private var runtimeActivity: NSObjectProtocol?
    private var wakeTimer: Timer?
    private var cadenceTimer: Timer?
    private var cadenceFPS: Float = 0
    private var sleepStarted: CFTimeInterval = 0
    private var systemPaused = false
    /// While the picture is asleep, this only checks whether the pointer has
    /// come close. It does not subscribe to every move on the screen.
    private var glanceTimer: Timer?
    /// Hears the speakers. Started with the pet, not before he exists.
    private let speakers = SpeakerBeat()
    private var hearing = false
    private var beat = 0.5
    private var drive = 0.0
    /// Waits until Accessibility is on, then starts him. He is not drawn before that.
    private var permissionTimer: Timer?
    private var linkFPS: Float = -1
    private var pollInterval = 0.0
    private var cpuLogURL: URL?
    private var logSecondStart: CFTimeInterval = 0
    private var presentsThisSecond = 0
    private var physicsAtLog = 0
    private let fastPoll = 0.12
    private let idlePoll = 1.0

    func applicationDidFinishLaunching(_ notification: Notification) {
        if AXIsProcessTrusted() {
            startPet()
            return
        }
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        permissionTimer = Timer.scheduledTimer(
            timeInterval: 0.4,
            target: self,
            selector: #selector(permissionGranted),
            userInfo: nil,
            repeats: true
        )
    }

    /// He stays invisible until the grant is real. Allowing it starts him
    /// from scratch, so he is placed on the Dock he can now see.
    @objc private func permissionGranted() {
        guard AXIsProcessTrusted() else { return }
        permissionTimer?.invalidate()
        permissionTimer = nil
        startPet()
    }

    private func startPet() {
        guard sim == nil else { return }
        guard let device = MTLCreateSystemDefaultDevice(),
              let renderer = SlimeRenderer(device: device),
              let queue = device.makeCommandQueue()
        else {
            fputs("Slime could not start Metal.\n", stderr)
            NSApp.terminate(nil)
            return
        }
        queue.label = "dev.slime.Slime.overlay"

        let simulation = SlimeSimulation(world: currentWorld(), radius: radius, params: tuningStore.load())
        if let clips = ClipLibrary.bundled() {
            simulation.useClips(clips, seed: UInt64.random(in: 1 ... UInt64.max))
        }
        let controller = OverlayController(sim: simulation, renderer: renderer, device: device, queue: queue)
        sim = simulation
        overlays = controller
        controller.onSettings = { [weak self] in
            self?.showSettings()
        }
        controller.sync(screens: NSScreen.screens)
        controller.present(simulation.renderState)
        controller.updateClickThrough()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged(_:)),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(
            self,
            selector: #selector(pauseDisplayLink(_:)),
            name: NSWorkspace.screensDidSleepNotification,
            object: nil
        )
        workspace.addObserver(
            self,
            selector: #selector(pauseDisplayLink(_:)),
            name: NSWorkspace.sessionDidResignActiveNotification,
            object: nil
        )
        workspace.addObserver(
            self,
            selector: #selector(resumeDisplayLink(_:)),
            name: NSWorkspace.screensDidWakeNotification,
            object: nil
        )
        workspace.addObserver(
            self,
            selector: #selector(resumeDisplayLink(_:)),
            name: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil
        )
        restartDisplayLink()
        setPollInterval(fastPoll)
        prepareCPULog()
        startGlance()
        speakers.onChange = { [weak self] hearing, beat, drive in
            MainActor.assumeIsolated {
                guard let self else { return }
                let woke = hearing && !self.hearing
                self.hearing = hearing
                self.beat = beat
                self.drive = drive
                if woke { self.wakeForDance() }
            }
        }
        speakers.start()
    }

    private func showSettings() {
        guard let sim else { return }
        if settingsWindow == nil {
            settingsWindow = SettingsWindow(params: sim.tuning) { [weak self] params in
                self?.sim?.tuning = params
                self?.scheduleSave(params)
            }
        }
        settingsWindow?.show(params: sim.tuning)
    }

    private func scheduleSave(_ params: SoftBodyParams) {
        pendingSave = params
        saveTimer?.invalidate()
        let timer = Timer(timeInterval: 0.5, target: self, selector: #selector(flushSave), userInfo: nil, repeats: false)
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        saveTimer = timer
    }

    @objc private func flushSave() {
        saveTimer?.invalidate()
        saveTimer = nil
        guard let params = pendingSave else { return }
        pendingSave = nil
        tuningStore.save(params)
    }

    func applicationWillTerminate(_ notification: Notification) {
        flushSave()
        if let runtimeActivity {
            ProcessInfo.processInfo.endActivity(runtimeActivity)
            self.runtimeActivity = nil
        }
        speakers.stop()
        displayLink?.invalidate()
        displayLink = nil
        wakeTimer?.invalidate()
        wakeTimer = nil
        stopCadence()
        pollTimer?.invalidate()
        pollTimer = nil
        permissionTimer?.invalidate()
        permissionTimer = nil
        glanceTimer?.invalidate()
        glanceTimer = nil
    }

    @objc private func screensChanged(_ notification: Notification) {
        rebuildWorld()
        restartDisplayLink()
    }

    /// Rebuilds only when the Accessibility grant flips or the Dock frame actually moves.
    @objc private func pollDock() {
        let now = CACurrentMediaTime()
        refreshPointer()
        flushCPULogIfDue()
        followBudget()
        // Reading the Dock through Accessibility can stall the main thread,
        // and that stall is a skipped picture. Once a second is enough to
        // notice the bar actually moving while a clip is playing.
        if sim?.isPlayingClip == true, now - lastDockPoll < 1 {
            return
        }
        lastDockPoll = now
        let trusted = AXIsProcessTrusted()
        let dock = effectiveDockFrame()
        if trusted != lastTrusted || framesDiffer(dock, lastDock) {
            rebuildWorld()
        }
    }

    @objc private func step(_ link: CADisplayLink) {
        // The link speeds up when the cursor moves anywhere on the display.
        // Extra callbacks would redraw him for no reason. Drop them.
        if let lastTimestamp {
            let gap = link.targetTimestamp - lastTimestamp
            if gap >= 0, gap < earliestStepGap() { return }
        }
        // `targetTimestamp` is when this picture will be shown. The callback's
        // own timestamp jumps when Accessibility or a drawable waits, and that
        // jump used to fast-forward the clip.
        let dt: CFTimeInterval
        if let lastTimestamp {
            let gap = link.targetTimestamp - lastTimestamp
            if gap.isFinite, gap > 0 {
                dt = gap
            } else {
                dt = link.duration > 0 ? link.duration : 1.0 / 60.0
            }
        } else {
            dt = link.duration > 0 ? link.duration : 1.0 / 60.0
        }
        lastTimestamp = link.targetTimestamp
        if dt.isFinite, dt > 0 {
            tick(dt: dt)
        } else {
            followBudget()
        }
    }

    /// One picture. Shared by the display link and the idle wake timer.
    private func tick(dt: Double) {
        guard let sim, let overlays else { return }
        refreshPointer()
        sim.hear(
            hearing: speakers.hearing,
            beat: speakers.beat,
            drive: speakers.drive,
            phase: speakers.phase,
            weight: speakers.weight,
            sinceKick: speakers.sinceKick
        )
        sim.advance(frameDt: dt)
        let drew = overlays.present(sim.renderState)
        overlays.setBehindDock(sim.isDucking)
        overlays.updateClickThrough()
        if drew { presentsThisSecond += 1 }
        flushCPULogIfDue()
        followBudget()
    }

    @objc private func pauseDisplayLink(_ notification: Notification) {
        systemPaused = true
        displayLink?.isPaused = true
        wakeTimer?.invalidate()
        wakeTimer = nil
        stopCadence()
        pollTimer?.invalidate()
        pollTimer = nil
        glanceTimer?.invalidate()
        glanceTimer = nil
        speakers.stop()
        allowNap()
    }

    /// Safe to call twice, or without a pause: each restart is a no-op when already running.
    @objc private func resumeDisplayLink(_ notification: Notification) {
        guard sim != nil else { return }
        systemPaused = false
        lastTimestamp = nil
        setPollInterval(fastPoll)
        if glanceTimer == nil { startGlance() }
        speakers.start()
        followBudget()
    }

    @objc private func wakeFromIdle() {
        let slept = CACurrentMediaTime() - sleepStarted
        wakeTimer = nil
        lastTimestamp = nil
        tick(dt: max(slept, 1.0 / 120.0))
    }

    @objc private func cadenceTick() {
        let now = CACurrentMediaTime()
        let dt = lastTimestamp.map { now - $0 } ?? (1.0 / Double(max(cadenceFPS, 1)))
        lastTimestamp = now
        tick(dt: max(dt, 1.0 / 120.0))
    }

    private func restartDisplayLink() {
        displayLink?.invalidate()
        lastTimestamp = nil
        linkFPS = -1
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let link = screen.displayLink(target: self, selector: #selector(step(_:)))
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        displayLink = link
        followBudget()
    }

    /// A far cursor never uses the display link: that link speeds up when
    /// the mouse moves anywhere on the screen. A steady timer draws him
    /// instead. The link is only for when he is watching or being held.
    private func followBudget() {
        guard !systemPaused, let sim else { return }
        switch sim.displayBudget {
        case .animate(let fps):
            if sim.wantsVSync {
                showFrames(fps)
            } else {
                startCadence(fps)
            }
        case .sleep(let seconds):
            if wakeTimer == nil {
                pauseForIdle(seconds)
            }
        }
    }

    /// How soon the next display callback is allowed to do work.
    /// A 59.94 Hz screen still gets through: the floor stays under one 60 fps frame.
    private func earliestStepGap() -> CFTimeInterval {
        guard let sim else { return 1.0 / 60.0 }
        switch sim.displayBudget {
        case .animate(let fps):
            return 0.85 / Double(max(fps, 1))
        case .sleep:
            return 1
        }
    }

    private func showFrames(_ fps: Float) {
        stopCadence()
        wakeTimer?.invalidate()
        wakeTimer = nil
        holdAwake()
        setPollInterval(fastPoll)
        ensureLink(fps)
        if displayLink?.isPaused == true {
            lastTimestamp = nil
            displayLink?.isPaused = false
        }
    }

    /// A repeating timer, with the display link paused. Cursor motion cannot
    /// change how often this fires.
    private func startCadence(_ fps: Float) {
        displayLink?.isPaused = true
        wakeTimer?.invalidate()
        wakeTimer = nil
        holdAwake()
        if sim?.isPlayingClip == true {
            setPollInterval(idlePoll)
        } else {
            setPollInterval(fastPoll)
        }
        if cadenceTimer != nil, abs(cadenceFPS - fps) < 0.5 { return }
        stopCadence()
        cadenceFPS = fps
        let interval = 1.0 / Double(max(fps, 1))
        let timer = Timer(timeInterval: interval, target: self, selector: #selector(cadenceTick), userInfo: nil, repeats: true)
        timer.tolerance = min(0.004, interval * 0.08)
        RunLoop.main.add(timer, forMode: .common)
        cadenceTimer = timer
    }

    private func stopCadence() {
        cadenceTimer?.invalidate()
        cadenceTimer = nil
        cadenceFPS = 0
    }

    private func pauseForIdle(_ seconds: Double) {
        displayLink?.isPaused = true
        stopCadence()
        setPollInterval(idlePoll)
        // A long wait can nap. A short one is a z, a blink, or the next pose,
        // and napping would freeze it.
        if seconds >= 0.4 {
            allowNap()
        } else {
            holdAwake()
        }
        sleepStarted = CACurrentMediaTime()
        let timer = Timer(timeInterval: seconds, target: self, selector: #selector(wakeFromIdle), userInfo: nil, repeats: false)
        timer.tolerance = min(0.004, seconds * 0.08)
        RunLoop.main.add(timer, forMode: .common)
        wakeTimer = timer
    }

    private func ensureLink(_ fps: Float) {
        guard let link = displayLink else { return }
        if abs(linkFPS - fps) < 0.5 { return }
        linkFPS = fps
        let screen = NSScreen.main ?? NSScreen.screens.first
        let hz = Float(screen?.maximumFramesPerSecond ?? 60)
        if abs(fps - PresentationRate.preferred) < 0.5 {
            let rate = PresentationRate.range(screenHz: hz)
            link.preferredFrameRateRange = CAFrameRateRange(
                minimum: rate.minimum,
                maximum: rate.maximum,
                preferred: rate.preferred
            )
        } else {
            let want = min(fps, hz > 1 ? hz : fps)
            let floor = min(PresentationRate.minimum, want)
            link.preferredFrameRateRange = CAFrameRateRange(
                minimum: floor,
                maximum: want,
                preferred: want
            )
        }
    }

    private func holdAwake() {
        guard runtimeActivity == nil else { return }
        runtimeActivity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "Slime is moving"
        )
    }

    private func allowNap() {
        guard let runtimeActivity else { return }
        ProcessInfo.processInfo.endActivity(runtimeActivity)
        self.runtimeActivity = nil
    }

    private func setPollInterval(_ interval: TimeInterval) {
        if pollTimer != nil, abs(pollInterval - interval) < 0.01 { return }
        pollInterval = interval
        pollTimer?.invalidate()
        let timer = Timer(timeInterval: interval, target: self, selector: #selector(pollDock), userInfo: nil, repeats: true)
        timer.tolerance = interval * 0.1
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func refreshPointer() {
        let mouse = NSEvent.mouseLocation
        sim?.setPointer(Vec2(Double(mouse.x), Double(mouse.y)))
    }

    private func startGlance() {
        glanceTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 20.0, target: self, selector: #selector(glancePointer), userInfo: nil, repeats: true)
        timer.tolerance = 0.1 / 20.0
        RunLoop.main.add(timer, forMode: .common)
        glanceTimer = timer
    }

    /// A song starts while he is asleep on a still picture. One tick, then the dance keeps the clock.
    private func wakeForDance() {
        guard !systemPaused else { return }
        let asleep = wakeTimer != nil || (displayLink?.isPaused == true && cadenceTimer == nil)
        guard asleep else { return }
        wakeTimer?.invalidate()
        wakeTimer = nil
        tick(dt: 1.0 / 60.0)
    }

    /// Twenty times a second, and only while the picture is asleep.
    /// A far pointer costs a distance check. Eyes, a pet, or a Dock hop wake the picture.
    @objc private func glancePointer() {
        guard !systemPaused, displayLink?.isPaused == true else { return }
        refreshPointer()
        guard sim?.pointerMatters() == true else {
            overlays?.updateClickThrough()
            return
        }
        wakeTimer?.invalidate()
        wakeTimer = nil
        tick(dt: 1.0 / 30.0)
    }

    private func prepareCPULog() {
        guard ProcessInfo.processInfo.arguments.contains("--cpu-log") else { return }
        cpuLogURL = URL(fileURLWithPath: "/tmp/slime-cpu.log")
        logSecondStart = CACurrentMediaTime()
        physicsAtLog = sim?.physicsSteps ?? 0
        presentsThisSecond = 0
    }

    private func flushCPULogIfDue() {
        guard let cpuLogURL else { return }
        let now = CACurrentMediaTime()
        guard now - logSecondStart >= 1 else { return }
        let steps = (sim?.physicsSteps ?? 0) - physicsAtLog
        let clip = sim?.isPlayingClip == true ? 1 : 0
        let budget: String
        switch sim?.displayBudget {
        case .animate(let fps):
            budget = "animate-\(Int(fps.rounded()))"
        case .sleep:
            budget = "sleep"
        case nil:
            budget = "none"
        }
        let line = "clip=\(clip) physics=\(steps) presents=\(presentsThisSecond) budget=\(budget)\n"
        if let data = line.data(using: .utf8) {
            if FileManager.default.fileExists(atPath: cpuLogURL.path),
               let handle = try? FileHandle(forWritingTo: cpuLogURL) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: cpuLogURL)
            }
        }
        presentsThisSecond = 0
        physicsAtLog = sim?.physicsSteps ?? 0
        logSecondStart = now
    }

    private func rebuildWorld() {
        guard let sim, let overlays else { return }
        let screens = NSScreen.screens.map { cocoaBox($0.frame) }
        let dock = effectiveDockFrame()
        let trusted = AXIsProcessTrusted()
        let changed = framesDiffer(dock, lastDock) || screens != lastScreens || trusted != lastTrusted
        lastDock = dock
        lastTrusted = trusted
        lastScreens = screens
        if changed {
            sim.setWorld(WorldGeometry(
                screens: screens,
                dock: dock.map { dockShape($0) }
            ))
        }
        overlays.sync(screens: NSScreen.screens)
    }

    private func currentWorld() -> WorldGeometry {
        let screens = NSScreen.screens.map { cocoaBox($0.frame) }
        let dock = effectiveDockFrame()
        lastDock = dock
        lastTrusted = AXIsProcessTrusted()
        lastScreens = screens
        return WorldGeometry(
            screens: screens,
            dock: dock.map { dockShape($0) }
        )
    }

    /// Resting sink, plus extra screen pixels. The Dock's reported frame sits
    /// higher than the visible bar, so without this he hovers above it.
    private func dockShape(_ frame: Box) -> DockShape {
        var shape = DockMath.shape(frame: frame, radius: radius)
        let screen = NSScreen.screens.first { cocoaBox($0.frame).contains(frame.center) }
        let scale = Double(screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
        shape.sink += 14 / max(scale, 1)
        return shape
    }

    /// Accessibility frame when it can be read. A failed read keeps the last good frame.
    /// Without permission, or before the first successful read, use the visible-frame gap.
    private func effectiveDockFrame() -> Box? {
        if let frame = DockAX.frame(around: sim?.renderState.centroid.x) { return frame }
        if AXIsProcessTrusted(), let lastDock { return lastDock }
        for screen in NSScreen.screens {
            if let frame = DockMath.fallbackFrame(
                screen: cocoaBox(screen.frame),
                visible: cocoaBox(screen.visibleFrame)
            ) {
                return frame
            }
        }
        return nil
    }

    private func framesDiffer(_ a: Box?, _ b: Box?) -> Bool {
        switch (a, b) {
        case (nil, nil):
            return false
        case let (lhs?, rhs?):
            return abs(lhs.minX - rhs.minX) > 0.5
                || abs(lhs.minY - rhs.minY) > 0.5
                || abs(lhs.maxX - rhs.maxX) > 0.5
                || abs(lhs.maxY - rhs.maxY) > 0.5
        default:
            return true
        }
    }
}
