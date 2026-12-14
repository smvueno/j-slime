import CoreAudio
import Foundation
import SlimeCore

/// Hears the default speakers and reports whether a beat is playing.
///
/// `start` opens a private Core Audio process tap on the default output
/// device. A browser playing YouTube is in that mix, because the tap is the
/// sound apps are sending to those speakers, not the microphone. Nothing is
/// written down: each buffer becomes one loudness number and is dropped.
/// The system asks for System Audio Recording the first time `start` runs,
/// and not before. `onChange` runs on the main queue.
@MainActor
final class SpeakerBeat {
    private(set) var hearing = false
    private(set) var beat = 0.5
    private(set) var drive = 0.0
    /// 0 on a hit, rising toward 1 at the next one.
    private(set) var phase = 0.0
    /// 1 is the usual size. A fuller chorus sits above 1.
    private(set) var weight = 1.0
    /// Seconds since the last kick on the beat.
    private(set) var sinceKick = 0.0
    var onChange: ((Bool, Double, Double) -> Void)?

    private var meter = BeatMeter()
    private var toldHearing = false
    private var toldBeat = 0.5
    private var toldDrive = 0.0
    private var tap: SpeakerTap?
    private let stalls = StallClock()
    private var generation = 0
    private var running = false
    /// True between `start` and `stop`. A failed or replaced tap is opened again only while this holds.
    private var wanted = false
    private var outputListener: AudioObjectPropertyListenerBlock?
    private var retryTimer: Timer?

    func start() {
        wanted = true
        watchDefaultOutput()
        cancelRetry()
        openTap()
    }

    func stop() {
        wanted = false
        unwatchDefaultOutput()
        cancelRetry()
        closeTap()
    }

    private func openTap() {
        guard !running else { return }
        running = true
        generation += 1
        let generation = generation
        let kept = beat
        meter = BeatMeter(beat: kept)
        if hearing {
            hearing = false
            drive = 0
            onChange?(false, kept, 0)
        }

        let tap = SpeakerTap()
        tap.onBuffered = { @Sendable [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == generation else { return }
                self.drain()
            }
        }
        self.tap = tap

        DispatchQueue.global(qos: .userInitiated).async { [weak self, tap] in
            let opened = tap.open()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else {
                        tap.close()
                        return
                    }
                    guard self.generation == generation else {
                        tap.close()
                        return
                    }
                    guard opened else {
                        self.failStart(keeping: kept)
                        return
                    }
                    self.armStallTimer()
                }
            }
        }
    }

    private func closeTap() {
        generation += 1
        running = false
        stalls.stop()
        tap?.close()
        tap = nil
    }

    /// The speakers changed, so the tap on the old ones hears nothing. Build it again on the new default.
    private func outputChanged() {
        guard wanted else { return }
        cancelRetry()
        closeTap()
        openTap()
    }

    private func watchDefaultOutput() {
        guard outputListener == nil else { return }
        var address = Self.defaultOutputAddress
        let listener: AudioObjectPropertyListenerBlock = { @Sendable [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.outputChanged()
            }
        }
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main,
            listener
        )
        guard status == noErr else {
            report("Slime could not follow speaker changes (\(statusText(status))).")
            return
        }
        outputListener = listener
    }

    private func unwatchDefaultOutput() {
        guard let listener = outputListener else { return }
        outputListener = nil
        var address = Self.defaultOutputAddress
        AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main,
            listener
        )
    }

    private static var defaultOutputAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    /// A tap that could not open is tried again slowly, until it opens or `stop` is called.
    private func scheduleRetry() {
        guard wanted, retryTimer == nil else { return }
        let timer = Timer(timeInterval: 10, repeats: false) { @Sendable [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.retryTimer = nil
                guard self.wanted else { return }
                self.openTap()
            }
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        retryTimer = timer
    }

    private func cancelRetry() {
        retryTimer?.invalidate()
        retryTimer = nil
    }

    private func drain() {
        guard running, let tap else { return }
        for sample in tap.takeLevels() {
            meter.push(time: sample.time, level: sample.level)
        }
        for flux in tap.takeFluxes() {
            meter.addFlux(time: flux.time, value: flux.value)
        }
        for flux in tap.takeLowFluxes() {
            meter.addLowFlux(time: flux.time, value: flux.value)
        }
        publish()
    }

    private func tick() {
        guard running, let tap else { return }
        drain()
        let now = ProcessInfo.processInfo.systemUptime
        let last = tap.lastLevelTime
        if last > 0, now - last >= 0.3 {
            meter.push(time: now, level: 0)
            publish()
        }
    }

    private func publish() {
        let changed = meter.hearing != toldHearing
            || abs(meter.beat - toldBeat) > 0.000_001
            || abs(meter.drive - toldDrive) > 0.02
        hearing = meter.hearing
        beat = meter.beat
        drive = meter.drive
        phase = meter.phase
        weight = meter.weight
        sinceKick = meter.sinceKick
        toldHearing = hearing
        toldBeat = beat
        toldDrive = drive
        tap?.setMayRest(!hearing)
        guard changed else { return }
        onChange?(hearing, beat, drive)
    }

    private func failStart(keeping beat: Double) {
        running = false
        tap?.close()
        tap = nil
        meter = BeatMeter(beat: beat)
        if hearing {
            hearing = false
            drive = 0
            onChange?(false, beat, 0)
        }
        scheduleRetry()
    }

    private func armStallTimer() {
        stalls.start { [weak self] in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
    }
}

/// Invalidates its timer when the listener is released, including if `stop` was skipped.
private final class StallClock: @unchecked Sendable {
    private var timer: Timer?

    func start(_ tick: @escaping @Sendable () -> Void) {
        stop()
        let timer = Timer(timeInterval: 0.25, repeats: true) { _ in tick() }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        let timer = timer
        self.timer = nil
        if Thread.isMainThread {
            timer?.invalidate()
        } else {
            DispatchQueue.main.async { timer?.invalidate() }
        }
    }

    deinit {
        stop()
    }
}

/// Copies speaker levels into a short ring. The audio thread never keeps samples.
private final class SpeakerTap: @unchecked Sendable {
    var onBuffered: @Sendable () -> Void = {}

    private let lock = NSLock()
    private var times = [Double](repeating: 0, count: 256)
    private var levels = [Double](repeating: 0, count: 256)
    private var write = 0
    private var stored = 0
    private var drainQueued = false
    private var lastTime = 0.0
    private var cancelled = false
    private var tapID: AudioObjectID = 0
    private var aggregateID: AudioObjectID = 0
    private var procID: AudioDeviceIOProcID?
    private var kind: SampleKind = .float32
    private var sampleRate = 48_000.0
    private var fluxTimes = [Double](repeating: 0, count: 512)
    private var fluxValues = [Double](repeating: 0, count: 512)
    private var fluxWrite = 0
    private var fluxStored = 0
    private var lowTimes = [Double](repeating: 0, count: 512)
    private var lowValues = [Double](repeating: 0, count: 512)
    private var lowWrite = 0
    private var lowStored = 0
    private var lastSlice = 0.0
    private var lowMem = 0.0
    private var lastLowSlice = 0.0
    /// One-pole lowpass toward about 140 Hz, so bass notes can be a pulse of their own.
    private var lowCoef = 0.018
    /// True while the meter is not hearing a beat. Only then may silent buffers
    /// wait for the stall clock instead of waking the main thread each time.
    private var mayRest = false
    private var lastQuiet = false
    /// Slice results for one buffer, written by the audio thread. Allocated once,
    /// so the realtime callback never allocates. Wraps like the rings it feeds.
    private static let sliceCapacity = 512
    private let sliceOffsets = UnsafeMutablePointer<Double>.allocate(capacity: SpeakerTap.sliceCapacity)
    private let sliceFluxes = UnsafeMutablePointer<Double>.allocate(capacity: SpeakerTap.sliceCapacity)
    private let sliceLows = UnsafeMutablePointer<Double>.allocate(capacity: SpeakerTap.sliceCapacity)

    deinit {
        close()
        sliceOffsets.deallocate()
        sliceFluxes.deallocate()
        sliceLows.deallocate()
    }

    func setMayRest(_ value: Bool) {
        lock.lock()
        mayRest = value
        lock.unlock()
    }

    /// The last time a buffer arrived, in seconds since boot. 0 before the first one.
    var lastLevelTime: Double {
        lock.lock()
        defer { lock.unlock() }
        return lastTime
    }

    func takeLowFluxes() -> [(time: Double, value: Double)] {
        lock.lock()
        defer { lock.unlock() }
        var batch: [(time: Double, value: Double)] = []
        batch.reserveCapacity(lowStored)
        let start = (lowWrite - lowStored + lowTimes.count) % lowTimes.count
        for offset in 0..<lowStored {
            let index = (start + offset) % lowTimes.count
            batch.append((lowTimes[index], lowValues[index]))
        }
        lowStored = 0
        return batch
    }

    func takeFluxes() -> [(time: Double, value: Double)] {
        lock.lock()
        defer { lock.unlock() }
        var batch: [(time: Double, value: Double)] = []
        batch.reserveCapacity(fluxStored)
        let start = (fluxWrite - fluxStored + fluxTimes.count) % fluxTimes.count
        for offset in 0..<fluxStored {
            let index = (start + offset) % fluxTimes.count
            batch.append((fluxTimes[index], fluxValues[index]))
        }
        fluxStored = 0
        return batch
    }

    func takeLevels() -> [(time: Double, level: Double)] {
        lock.lock()
        defer { lock.unlock() }
        var batch: [(time: Double, level: Double)] = []
        batch.reserveCapacity(stored)
        let start = (write - stored + times.count) % times.count
        for offset in 0..<stored {
            let index = (start + offset) % times.count
            batch.append((times[index], levels[index]))
        }
        stored = 0
        drainQueued = false
        return batch
    }

    func open() -> Bool {
        lock.lock()
        if cancelled {
            lock.unlock()
            return false
        }
        lock.unlock()

        let exclude = ownProcessID().map { [$0] } ?? []
        let outputUID = defaultOutputUID()
        guard let made = makeTap(excluding: exclude, outputUID: outputUID) else { return false }
        guard !isCancelled else {
            destroy(tap: made.id, aggregate: 0, proc: nil, stopProc: false)
            return false
        }
        guard let aggregate = makeAggregate(tapUID: made.uid, outputUID: outputUID) else {
            destroy(tap: made.id, aggregate: 0, proc: nil, stopProc: false)
            return false
        }
        let format = readKind(aggregate)
        lock.lock()
        kind = format
        lock.unlock()

        var proc: AudioDeviceIOProcID?
        let created = AudioDeviceCreateIOProcID(
            aggregate,
            Self.readProc,
            Unmanaged.passUnretained(self).toOpaque(),
            &proc
        )
        guard created == noErr, let proc else {
            report("Slime could not listen to the speakers (\(statusText(created))).")
            destroy(tap: made.id, aggregate: aggregate, proc: nil, stopProc: false)
            return false
        }
        let started = AudioDeviceStart(aggregate, proc)
        guard started == noErr else {
            report("Slime could not start listening to the speakers (\(statusText(started))).")
            destroy(tap: made.id, aggregate: aggregate, proc: proc, stopProc: false)
            return false
        }

        lock.lock()
        let stopNow = cancelled
        if !stopNow {
            tapID = made.id
            aggregateID = aggregate
            procID = proc
        }
        lock.unlock()
        if stopNow {
            destroy(tap: made.id, aggregate: aggregate, proc: proc, stopProc: true)
            return false
        }
        return true
    }

    func close() {
        lock.lock()
        cancelled = true
        let tap = tapID
        let aggregate = aggregateID
        let proc = procID
        tapID = 0
        aggregateID = 0
        procID = nil
        lock.unlock()
        destroy(tap: tap, aggregate: aggregate, proc: proc, stopProc: true)
    }

    private var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    private func consume(_ input: UnsafePointer<AudioBufferList>) {
        lock.lock()
        let format = kind
        let rate = sampleRate
        let coef = lowCoef
        lock.unlock()
        let measured = measure(input, kind: format, sampleRate: rate, lowCoef: coef)
        let time = ProcessInfo.processInfo.systemUptime
        lock.lock()
        times[write] = time
        levels[write] = measured.level
        write = (write + 1) % times.count
        if stored < times.count {
            stored += 1
        }
        let fluxStart = time - measured.duration
        // A ring keeps only its last entries, so slices past the scratch size were already dropped the same way.
        let kept = min(measured.slices, Self.sliceCapacity)
        for index in (measured.slices - kept) ..< measured.slices {
            let slot = index % Self.sliceCapacity
            fluxTimes[fluxWrite] = fluxStart + sliceOffsets[slot]
            fluxValues[fluxWrite] = sliceFluxes[slot]
            fluxWrite = (fluxWrite + 1) % fluxTimes.count
            if fluxStored < fluxTimes.count {
                fluxStored += 1
            }
        }
        for index in (measured.slices - kept) ..< measured.slices {
            let slot = index % Self.sliceCapacity
            lowTimes[lowWrite] = fluxStart + sliceOffsets[slot]
            lowValues[lowWrite] = sliceLows[slot]
            lowWrite = (lowWrite + 1) % lowTimes.count
            if lowStored < lowTimes.count {
                lowStored += 1
            }
        }
        lastTime = time
        // Silence twice in a row, with no beat being heard: the stall clock drains it.
        let quiet = measured.level < BeatMeter.silenceLevel
        let rest = quiet && lastQuiet && mayRest
        lastQuiet = quiet
        let schedule = !drainQueued && !rest
        if schedule { drainQueued = true }
        let notify = onBuffered
        lock.unlock()
        guard schedule else { return }
        DispatchQueue.main.async {
            notify()
        }
    }

    private func measure(
        _ list: UnsafePointer<AudioBufferList>,
        kind: SampleKind,
        sampleRate: Double,
        lowCoef: Double
    ) -> (
        level: Double,
        duration: Double,
        slices: Int
    ) {
        let sliceFrames = max(32, Int(sampleRate * 0.005))
        var sum = 0.0
        var count = 0
        var sliceSum = 0.0
        var sliceLow = 0.0
        var sliceCount = 0
        var frame = 0
        var slices = 0
        let offsets = sliceOffsets
        let fluxes = sliceFluxes
        let lows = sliceLows

        func take(_ sample: Double) {
            guard sample.isFinite else { return }
            lowMem += lowCoef * (sample - lowMem)
            sum += sample * sample
            count += 1
            sliceSum += sample * sample
            sliceLow += lowMem * lowMem
            sliceCount += 1
            frame += 1
            guard sliceCount >= sliceFrames else { return }
            let rms = (sliceSum / Double(sliceCount)).squareRoot()
            let flux = max(0, rms - lastSlice)
            lastSlice = rms
            let low = (sliceLow / Double(sliceCount)).squareRoot()
            let lowFlux = max(0, low - lastLowSlice)
            lastLowSlice = low
            let offset = Double(frame) / sampleRate
            let slot = slices % Self.sliceCapacity
            offsets[slot] = offset
            fluxes[slot] = flux
            lows[slot] = lowFlux
            slices += 1
            sliceSum = 0
            sliceLow = 0
            sliceCount = 0
        }

        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        for buffer in buffers {
            guard let data = buffer.mData, buffer.mDataByteSize > 0 else { continue }
            switch kind {
            case .float32:
                let n = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
                let samples = data.assumingMemoryBound(to: Float.self)
                for index in 0..<n { take(Double(samples[index])) }
            case .int16:
                let n = Int(buffer.mDataByteSize) / MemoryLayout<Int16>.size
                let samples = data.assumingMemoryBound(to: Int16.self)
                for index in 0..<n { take(Double(samples[index]) / 32768) }
            case .int32:
                let n = Int(buffer.mDataByteSize) / MemoryLayout<Int32>.size
                let samples = data.assumingMemoryBound(to: Int32.self)
                for index in 0..<n { take(Double(samples[index]) / 2147483648) }
            case .unsupported:
                return (0, 0, 0)
            }
        }
        guard count > 0 else { return (0, 0, 0) }
        let duration = sampleRate > 0 ? Double(frame) / sampleRate : 0
        return ((sum / Double(count)).squareRoot(), duration, slices)
    }

    private static let readProc: AudioDeviceIOProc = { _, _, input, _, _, _, client in
        guard let client else { return noErr }
        Unmanaged<SpeakerTap>.fromOpaque(client).takeUnretainedValue().consume(input)
        return noErr
    }

    private func makeTap(excluding: [AudioObjectID], outputUID: String?) -> (id: AudioObjectID, uid: String)? {
        if let outputUID {
            let description = CATapDescription(excludingProcesses: excluding, deviceUID: outputUID, stream: 0)
            if let made = install(description, announce: false) { return made }
        }
        let global = CATapDescription(stereoGlobalTapButExcludeProcesses: excluding)
        return install(global, announce: true)
    }

    private func install(_ description: CATapDescription, announce: Bool) -> (id: AudioObjectID, uid: String)? {
        description.name = "Slime"
        description.uuid = UUID()
        description.isPrivate = true
        description.isExclusive = true
        description.muteBehavior = .unmuted
        var tap = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateProcessTap(description, &tap)
        guard status == noErr, tap != AudioObjectID(kAudioObjectUnknown) else {
            if announce {
                report("Slime could not open the speakers (\(statusText(status))). Allow System Audio Recording for Slime, then try again.")
            }
            return nil
        }
        let uid = copyString(tap, selector: kAudioTapPropertyUID) ?? description.uuid.uuidString
        return (tap, uid)
    }

    private func makeAggregate(tapUID: String, outputUID: String?) -> AudioObjectID? {
        var description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Slime Speaker",
            kAudioAggregateDeviceUIDKey: "dev.slime.speaker.\(UUID().uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: false,
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapUID,
                    kAudioSubTapDriftCompensationKey: true,
                ] as [String: Any],
            ],
        ]
        if let outputUID {
            description[kAudioAggregateDeviceMainSubDeviceKey] = outputUID
        }
        var device = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &device)
        guard status == noErr, device != 0 else {
            report("Slime could not open the speaker mix (\(statusText(status))).")
            return nil
        }
        return device
    }

    private func destroy(tap: AudioObjectID, aggregate: AudioObjectID, proc: AudioDeviceIOProcID?, stopProc: Bool) {
        if let proc, aggregate != 0 {
            if stopProc { AudioDeviceStop(aggregate, proc) }
            AudioDeviceDestroyIOProcID(aggregate, proc)
        }
        if aggregate != 0 { AudioHardwareDestroyAggregateDevice(aggregate) }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
    }

    private func readKind(_ device: AudioObjectID) -> SampleKind {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamFormat,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &format)
        guard status == noErr else { return .float32 }
        if format.mSampleRate > 0 {
            sampleRate = format.mSampleRate
            lowCoef = 1 - exp(-2 * Double.pi * 140 / format.mSampleRate)
        }
        if format.mFormatFlags & kAudioFormatFlagIsBigEndian != 0 { return .unsupported }
        if format.mBitsPerChannel == 32 && format.mFormatFlags & kAudioFormatFlagIsFloat != 0 {
            return .float32
        }
        if format.mBitsPerChannel == 16 && format.mFormatFlags & kAudioFormatFlagIsSignedInteger != 0 {
            return .int16
        }
        if format.mBitsPerChannel == 32 && format.mFormatFlags & kAudioFormatFlagIsSignedInteger != 0 {
            return .int32
        }
        report("Slime cannot read this speaker format, so the beat stays quiet.")
        return .unsupported
    }

    private enum SampleKind {
        case float32
        case int16
        case int32
        case unsupported
    }
}

private func ownProcessID() -> AudioObjectID? {
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    var pid = ProcessInfo.processInfo.processIdentifier
    var object = AudioObjectID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    let status = AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject),
        &address,
        UInt32(MemoryLayout<pid_t>.size),
        &pid,
        &size,
        &object
    )
    guard status == noErr, object != AudioObjectID(kAudioObjectUnknown) else { return nil }
    return object
}

private func defaultOutputUID() -> String? {
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    var device = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    let status = AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject),
        &address,
        0,
        nil,
        &size,
        &device
    )
    guard status == noErr, device != 0 else { return nil }
    return copyString(device, selector: kAudioDevicePropertyDeviceUID)
}

private func copyString(_ object: AudioObjectID, selector: AudioObjectPropertySelector) -> String? {
    var address = AudioObjectPropertyAddress(
        mSelector: selector,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    var value: CFString = "" as CFString
    var size = UInt32(MemoryLayout<CFString>.stride)
    let status = withUnsafeMutablePointer(to: &value) {
        AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
    }
    guard status == noErr else { return nil }
    let text = value as String
    return text.isEmpty ? nil : text
}

private func report(_ message: String) {
    fputs(message + "\n", stderr)
}

private func statusText(_ status: OSStatus) -> String {
    let code = UInt32(bitPattern: status)
    let bytes = (0..<4).map { UInt8((code >> ((3 - $0) * 8)) & 0xFF) }
    if bytes.allSatisfy({ (32...126).contains($0) }), let text = String(bytes: bytes, encoding: .ascii) {
        return "\(text) (\(status))"
    }
    return "\(status)"
}
