import XCTest
@testable import SlimeCore

final class ClipTests: XCTestCase {
    func testTakeRoundTripsPositionsAndVelocities() throws {
        let positions = (0 ..< SoftBody.pointCount).map { index in
            Vec2(Double(index) * 0.5, -Double(index) * 0.25)
        }
        let velocities = (0 ..< SoftBody.pointCount).map { index in
            Vec2(10 + Double(index), -3)
        }
        let take = ClipTake(
            name: "take-1",
            frames: [ClipFrame(positions: positions, velocities: velocities)]
        )
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("slime-take-roundtrip")
        try take.write(to: url)
        let read = try ClipTake.read(from: url, name: "take-1")
        XCTAssertEqual(read.frames.count, 1)
        for index in positions.indices {
            XCTAssertEqual(read.frames[0].positions[index].x, positions[index].x, accuracy: 1e-4)
            XCTAssertEqual(read.frames[0].positions[index].y, positions[index].y, accuracy: 1e-4)
            XCTAssertEqual(read.frames[0].velocities[index].x, velocities[index].x, accuracy: 1e-3)
            XCTAssertEqual(read.frames[0].velocities[index].y, velocities[index].y, accuracy: 1e-3)
        }
    }

    func testPlacingATakeOnAnotherSeatKeepsTheShape() {
        let home = Vec2(10, 20)
        let positions = (0 ..< SoftBody.pointCount).map { Vec2(Double($0) - home.x, 4) }
        let velocities = Array(repeating: Vec2(0, 12), count: SoftBody.pointCount)
        let take = ClipTake(name: "shape", frames: [ClipFrame(positions: positions, velocities: velocities)])
        let seat = Vec2(400, 80)
        let placed = take.placed(at: seat, time: 0)
        XCTAssertEqual(placed.positions.count, SoftBody.pointCount)
        for index in positions.indices {
            XCTAssertEqual(placed.positions[index].x, seat.x + positions[index].x, accuracy: 1e-9)
            XCTAssertEqual(placed.positions[index].y, seat.y + positions[index].y, accuracy: 1e-9)
            XCTAssertEqual(placed.velocities[index].y, 12, accuracy: 1e-9)
        }
    }

    func testGrabbedBeatsASeatedClip() {
        let moment = ClipMoment(grabbed: true, leftAlone: true)
        XCTAssertEqual(moment.winningSituation, .grabbed)
        var chooser = ClipChooser(seed: 3)
        let library = ClipLibrary(cards: [
            clipCard("wiggle", .leftAlone, weight: 5, action: .wiggle),
            physicsCard("grabbed", .grabbed),
        ])
        let picked = chooser.pick(from: library, situation: moment.winningSituation!)
        XCTAssertEqual(picked?.name, "grabbed")
        XCTAssertEqual(picked?.kind, .physics)
    }

    func testChooserDoesNotRepeatUnlessTheCardAllowsIt() {
        var chooser = ClipChooser(seed: 1)
        let library = ClipLibrary(cards: [
            clipCard("wiggle", .leftAlone, weight: 1, action: .wiggle),
            clipCard("nap", .leftAlone, weight: 1, action: .nap),
        ])
        let first = chooser.pick(from: library, situation: .leftAlone)
        chooser.noteClip(first!.name)
        let second = chooser.pick(from: library, situation: .leftAlone)
        XCTAssertNotEqual(first?.name, second?.name)

        var look = ClipChooser(seed: 9)
        let looks = ClipLibrary(cards: [
            clipCard("look-around", .leftAlone, weight: 1, allowsRepeat: true, action: .lookAround),
        ])
        let again = look.pick(from: looks, situation: .leftAlone)
        look.noteClip(again!.name)
        XCTAssertEqual(look.pick(from: looks, situation: .leftAlone)?.name, "look-around")
    }

    func testCardWithNoTakesIsSkipped() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("slime-cards-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("wiggle"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("grabbed"), withIntermediateDirectories: true)
        try """
        name: wiggle
        kind: clip
        situation: leftAlone
        weight: 0.16
        repeat: no
        action: wiggle
        """.write(to: root.appendingPathComponent("wiggle/card"), atomically: true, encoding: .utf8)
        try """
        name: grabbed
        kind: physics
        situation: grabbed
        weight: 1
        repeat: yes
        """.write(to: root.appendingPathComponent("grabbed/card"), atomically: true, encoding: .utf8)
        let library = try ClipLibrary.load(from: root)
        XCTAssertTrue(library.cards(for: .leftAlone).isEmpty)
        XCTAssertEqual(library.cards(for: .grabbed).map(\.name), ["grabbed"])
    }

    func testLeftAlonePicksSkipExcitedHappyAndEarlyNap() {
        var chooser = ClipChooser(seed: 1)
        let library = ClipLibrary(cards: [
            clipCard("excited-hop", .leftAlone, weight: 5, action: .excitedHop),
            clipCard("happy-bounce", .leftAlone, weight: 5, action: .happyBounce),
            clipCard("nap", .leftAlone, weight: 5, action: .nap),
            clipCard("wiggle", .leftAlone, weight: 1, action: .wiggle),
            clipCard("stay-still", .leftAlone, weight: 1, allowsRepeat: true, action: .stayStill),
        ])
        for _ in 0 ..< 24 {
            let card = chooser.pick(from: library, situation: .leftAlone, napAllowed: false)
            XCTAssertNotEqual(card?.action, .excitedHop)
            XCTAssertNotEqual(card?.action, .happyBounce)
            XCTAssertNotEqual(card?.action, .nap)
        }
    }

    func testRepoCardsMatchTheSituations() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/SlimeCore/Clips")
        let library = try ClipLibrary.load(from: root)
        let names = Set(library.cards.map(\.name))
        for required in ["stay-still", "look-around", "wiggle", "nap", "happy-bounce", "excited-hop",
                         "grabbed", "pointer-push", "dock-hit", "world-moved", "left-the-seat"] {
            XCTAssertTrue(names.contains(required), required)
        }
        let alone = library.cards.filter { $0.situation == .leftAlone }
        let weight = alone.reduce(0.0) { $0 + $1.weight }
        XCTAssertEqual(weight, 1, accuracy: 0.001)
        XCTAssertEqual(alone.first { $0.name == "look-around" }?.allowsRepeat, true)
        XCTAssertTrue(alone.filter { $0.name != "look-around" }.allSatisfy { !$0.allowsRepeat })
        XCTAssertEqual(ClipSituation.winningOrder, [
            .grabbed, .pointerPushingDock, .dockHitsHim, .worldMoved, .leftTheSeat, .leftAlone,
        ])
    }

    func testGrabDuringClipCopiesFrameAndDoesNotJump() {
        let sim = seatedSim()
        let velocities = Array(repeating: Vec2(4, -2), count: SoftBody.pointCount)
        sim.playClip(sim.frozenClip(repeats: 30, velocities: velocities))
        let positions = sim.skinPositions
        XCTAssertTrue(sim.grab(at: sim.skinCentroid))
        XCTAssertFalse(sim.isPlayingClip)
        for (before, after) in zip(positions, sim.skinPositions) {
            XCTAssertEqual(after.x, before.x, accuracy: 1e-6)
            XCTAssertEqual(after.y, before.y, accuracy: 1e-6)
        }
        for velocity in sim.skinVelocities {
            XCTAssertEqual(velocity.x, 4, accuracy: 1e-4)
            XCTAssertEqual(velocity.y, -2, accuracy: 1e-4)
        }
        let steps = sim.physicsSteps
        sim.advance(frameDt: 1.0 / 120.0)
        XCTAssertGreaterThan(sim.physicsSteps, steps)
    }

    func testPointerInDockHopZoneLeavesClipForPhysics() {
        let sim = seatedSim()
        sim.playClip(sim.frozenClip())
        let steps = sim.physicsSteps
        sim.setPointer(Vec2(sim.skinCentroid.x - 36, 36))
        sim.advance(frameDt: 1.0 / 120.0)
        XCTAssertFalse(sim.isPlayingClip)
        XCTAssertGreaterThan(sim.physicsSteps, steps)
        XCTAssertTrue(sim.hadMindPushDuringLastAdvance)
        XCTAssertGreaterThan(sim.lastMindPush.y, 60, "the hop is a real physics push")
    }

    func testWatchingAndPettingStayOnTheClip() {
        let sim = seatedSim()
        sim.playClip(sim.frozenClip(repeats: 180))
        let steps = sim.physicsSteps
        sim.setPointer(Vec2(sim.skinCentroid.x + 140, sim.skinCentroid.y + 30))
        for _ in 0 ..< 15 {
            sim.advance(frameDt: 1.0 / 60.0)
        }
        XCTAssertTrue(sim.isPlayingClip)
        XCTAssertEqual(sim.physicsSteps, steps)
        XCTAssertGreaterThan(sim.mind.face.look.x, 0.4)

        sim.setPointer(sim.skinCentroid)
        for _ in 0 ..< 30 {
            sim.advance(frameDt: 1.0 / 60.0)
        }
        XCTAssertTrue(sim.isPlayingClip)
        XCTAssertEqual(sim.physicsSteps, steps)
        XCTAssertEqual(sim.mind.face.wanted, .happy)
    }

    func testEyesStayInsidePlayedOutline() {
        let sim = seatedSim()
        sim.playClip(sim.frozenClip())
        sim.advance(frameDt: 1.0 / 60.0)
        let state = sim.renderState
        for sample in ellipseSamples(state.face) {
            XCTAssertTrue(pointInPolygon(sample, state.outline), "eye sample \(sample) left the outline")
        }
    }

    func testClipKeepsItsShapeAtAnotherSeat() {
        let sim = seatedSim()
        let clip = sim.frozenClip(repeats: 4)
        sim.playClip(clip)
        let first = sim.skinPositions.map { $0 - sim.skinCentroid }
        let moved = sim.skinCentroid.x + 280
        sim.installSkin(
            positions: sim.skinPositions.map { $0 + Vec2(280, 0) },
            velocities: sim.skinVelocities
        )
        sim.playClip(clip)
        let second = sim.skinPositions.map { $0 - sim.skinCentroid }
        for (a, b) in zip(first, second) {
            XCTAssertEqual(b.x, a.x, accuracy: 1e-6)
            XCTAssertEqual(b.y, a.y, accuracy: 1e-6)
        }
        XCTAssertEqual(sim.skinCentroid.x, moved, accuracy: 0.5)
    }

    /// A stalled display callback must not fast-forward the recording.
    /// At 60 fps, a quarter second is 15 source frames (about 10 points on
    /// this wiggle). The picture may catch up by one 30 fps step only.
    func testAStalledFrameDoesNotFlipThroughAWiggle() throws {
        let take = try recordedTake("wiggle", "take-1")
        let sim = seatedSim()
        let seat = sim.skinCentroid
        sim.playClip(take, action: .wiggle)
        sim.advance(frameDt: 0.25)
        let shown = sim.skinPositions
        let honest = take.placed(at: seat, time: 1.0 / 30.0).positions
        let runaway = take.placed(at: seat, time: 0.25).positions
        XCTAssertLessThan(
            maxSkinShift(shown, honest),
            0.35,
            "a late frame should land on the next short step, not a quarter second later"
        )
        XCTAssertGreaterThan(
            maxSkinShift(shown, runaway),
            5,
            "the stalled pose must not be the pose a quarter second into the wiggle"
        )
    }

    func testSixtyFramesPlayAWiggleAtRecordingSpeed() throws {
        let take = try recordedTake("wiggle", "take-1")
        let sim = seatedSim()
        let seat = sim.skinCentroid
        sim.playClip(take, action: .wiggle)
        for _ in 0 ..< 30 {
            sim.advance(frameDt: 1.0 / 60.0)
        }
        let shown = sim.skinPositions
        let expected = take.placed(at: seat, time: 0.5).positions
        XCTAssertLessThan(maxSkinShift(shown, expected), 0.2)
        XCTAssertTrue(sim.isPlayingClip)
    }

    func testPresentationAsksForSixtyWithoutSilencingTheLink() {
        let normal = PresentationRate.range(screenHz: 60)
        XCTAssertEqual(normal.preferred, 60)
        XCTAssertEqual(normal.minimum, 30)
        XCTAssertGreaterThanOrEqual(normal.maximum, normal.preferred)

        let fast = PresentationRate.range(screenHz: 120)
        XCTAssertEqual(fast.preferred, 60)
        XCTAssertEqual(fast.maximum, 60)
        XCTAssertLessThan(fast.minimum, fast.preferred)

        let odd = PresentationRate.range(screenHz: 59)
        XCTAssertLessThanOrEqual(odd.minimum, odd.preferred)
        XCTAssertLessThanOrEqual(odd.preferred, 59)
        XCTAssertGreaterThanOrEqual(odd.maximum, odd.preferred)
    }

    func testClipPlaybackDoesNotStepTheBody() {
        let sim = seatedSim()
        sim.playClip(sim.frozenClip())
        let steps = sim.physicsSteps
        for _ in 0 ..< 20 {
            sim.advance(frameDt: 1.0 / 60.0)
        }
        XCTAssertEqual(sim.physicsSteps, steps)
        XCTAssertTrue(sim.isPlayingClip)
    }

    func testARecordedLiftStaysOnTheClip() {
        let sim = seatedSim()
        let home = sim.skinCentroid
        let lifted = sim.skinPositions.map { $0 - home + Vec2(0, 180) }
        let frame = ClipFrame(
            positions: lifted,
            velocities: Array(repeating: Vec2(0, 40), count: SoftBody.pointCount)
        )
        sim.playClip(ClipTake(name: "up", frames: Array(repeating: frame, count: 20)))
        let steps = sim.physicsSteps
        sim.advance(frameDt: 1.0 / 60.0)
        XCTAssertTrue(sim.isPlayingClip)
        XCTAssertEqual(sim.physicsSteps, steps)
    }

    func testCalmSitReturnsToAClipAndThenStopsPhysics() {
        let sim = seatedSim(seed: 2)
        let take = sim.frozenClip(repeats: 90)
        let card = ClipCard(
            name: "stay-still",
            kind: .clip,
            situation: .leftAlone,
            weight: 1,
            allowsRepeat: true,
            action: .stayStill,
            takes: [take]
        )
        sim.useClips(ClipLibrary(cards: [card]), seed: 2)
        sim.prepareIdleTake(.stayStill)
        var found = false
        for _ in 0 ..< 240 {
            sim.advance(frameDt: 1.0 / 120.0)
            if sim.isPlayingClip {
                found = true
                break
            }
        }
        XCTAssertTrue(found, "a calm sit should blend into the library")
        let steps = sim.physicsSteps
        sim.advance(frameDt: 0.25)
        XCTAssertEqual(sim.physicsSteps, steps)
        XCTAssertTrue(sim.isPlayingClip)
    }

    func testSnugSitInsideTheDockStaysOnTheClip() {
        let sim = seatedSim()
        let world = clipDockWorld()
        let sunk = plantedInsideDock(sim.skinPositions, world: world, clearance: -0.4)
        let clearances = dockClearances(sunk, world: world)
        XCTAssertEqual(clearances.min() ?? 0, -0.4, accuracy: 0.08)
        XCTAssertGreaterThanOrEqual(clearances.filter { $0 < -0.05 }.count, 2)
        XCTAssertTrue(clearances.allSatisfy { $0 > -1.5 })
        sim.installSkin(positions: sunk, velocities: sim.skinVelocities)
        sim.playClip(sim.frozenClip())
        let steps = sim.physicsSteps
        var elapsed = 0.0
        while elapsed < 0.5 - 1e-9 {
            sim.advance(frameDt: 1.0 / 60.0)
            elapsed += 1.0 / 60.0
        }
        XCTAssertTrue(sim.isPlayingClip)
        XCTAssertEqual(sim.clipPace, .calm)
        XCTAssertEqual(sim.physicsSteps, steps)
    }

    func testWorldChangeLeavesTheClip() {
        let sim = seatedSim()
        sim.playClip(sim.frozenClip())
        var dock = clipDockWorld().dock!
        dock.box = Box(dock.box.minX + 80, dock.box.minY, dock.box.maxX + 80, dock.box.maxY)
        sim.setWorld(WorldGeometry(screens: clipDockWorld().screens, dock: dock))
        XCTAssertFalse(sim.isPlayingClip)
    }

    /// Magnified icons at the far end widen the reported bar. That is not the
    /// Dock moving, and it must not drop the sit for live physics.
    func testAFarDockStretchStaysOnTheClip() {
        let sim = seatedSim()
        sim.playClip(sim.frozenClip())
        let steps = sim.physicsSteps
        var dock = clipDockWorld().dock!
        dock.box = Box(dock.box.minX - 180, dock.box.minY, dock.box.maxX + 40, dock.box.maxY)
        sim.setWorld(WorldGeometry(screens: clipDockWorld().screens, dock: dock))
        XCTAssertTrue(sim.isPlayingClip)
        sim.advance(frameDt: 1.0 / 30.0)
        XCTAssertTrue(sim.isPlayingClip)
        XCTAssertEqual(sim.physicsSteps, steps)
    }

    /// The Dock's top drops a few points under a playing sit. The pinned clip
    /// would leave him floating there, so real physics settles him on the new top.
    func testADroppedDockTopDoesNotLeaveHimHovering() {
        let sim = seatedSim()
        let before = clipDockWorld().dock!
        let restGap = sim.skinPositions.map(\.y).min()! - before.solidBox.maxY
        sim.playClip(sim.frozenClip(repeats: 1200))
        XCTAssertTrue(sim.isPlayingClip)
        var lowered = before
        lowered.box = Box(before.box.minX, before.box.minY, before.box.maxX, before.box.maxY - 8)
        sim.setWorld(WorldGeometry(screens: clipDockWorld().screens, dock: lowered))
        for _ in 0 ..< 120 {
            sim.advance(frameDt: 1.0 / 60.0)
        }
        let gap = sim.skinPositions.map(\.y).min()! - lowered.solidBox.maxY
        XCTAssertEqual(gap, restGap, accuracy: 1.0, "he rests on the new top, not \(gap) pt off it")
    }

    /// A one-point drop in the reported top is jitter, and the sit stays on the clip.
    func testAOnePointDockTopDropStaysOnTheClip() {
        let sim = seatedSim()
        sim.playClip(sim.frozenClip())
        let steps = sim.physicsSteps
        var dock = clipDockWorld().dock!
        dock.box = Box(dock.box.minX, dock.box.minY, dock.box.maxX, dock.box.maxY - 1)
        sim.setWorld(WorldGeometry(screens: clipDockWorld().screens, dock: dock))
        XCTAssertTrue(sim.isPlayingClip)
        sim.advance(frameDt: 1.0 / 30.0)
        XCTAssertTrue(sim.isPlayingClip)
        XCTAssertEqual(sim.physicsSteps, steps)
    }

    /// The Dock grows into the played body. The flight stays inside the
    /// existing side-hit bounds.
    func testDockGrowingIntoPlayedBodyStaysInSideHitLimits() {
        let screen = Box(0, 0, 1200, 800)
        let beside = WorldGeometry(
            screens: [screen],
            dock: DockShape(box: Box(100, 0, 400, 70), cornerRadius: 18, sink: 4)
        )
        let sim = SlimeSimulation(world: beside, radius: 26, seed: 1)
        let round = SoftBody(center: Vec2(460, 90), radius: 26)
        sim.installSkin(positions: round.positions, velocities: round.velocities)
        sim.stepBody(times: 180)
        let start = sim.skinCentroid
        sim.playClip(sim.frozenClip(repeats: 8))
        XCTAssertTrue(sim.isPlayingClip)
        let hitting = WorldGeometry(
            screens: [screen],
            dock: DockShape(box: Box(100, 0, start.x + 8, 70), cornerRadius: 18, sink: 4)
        )
        sim.setWorld(hitting)
        XCTAssertFalse(sim.isPlayingClip)
        sim.prepareIdleTake(.stayStill)
        var peak = 0.0
        var far = start
        var highest = start.y
        for _ in 0 ..< 90 {
            sim.advance(frameDt: 1.0 / 120.0)
            peak = max(peak, sim.meanSpeed)
            highest = max(highest, sim.skinCentroid.y)
            if abs(sim.skinCentroid.x - start.x) > abs(far.x - start.x) {
                far = sim.skinCentroid
            }
        }
        let traveled = abs(far.x - start.x)
        let rise = highest - start.y
        XCTAssert((180 ... 380).contains(traveled), "side flight traveled \(traveled) at \(peak)")
        XCTAssert((40 ... 110).contains(rise), "side flight rose \(rise)")
    }

    /// Each take keeps its belly still and lets the centroid wander, the way the
    /// real recordings do. Chaining on that centroid used to walk him off the Dock.
    func testALongSitKeepsHisBellyOnTheDock() {
        let sim = seatedSim(seed: 4)
        let rise = driftingSit(from: sim, name: "rise", lift: 1.2, frames: 45)
        let fall = driftingSit(from: sim, name: "fall", lift: 0.9, frames: 45)
        sim.useClips(ClipLibrary(cards: [
            seatedCard("rise", take: rise),
            seatedCard("fall", take: fall),
        ]), seed: 4)
        sim.prepareIdleTake(.stayStill)
        var found = false
        for _ in 0 ..< 240 {
            sim.advance(frameDt: 1.0 / 120.0)
            if sim.isPlayingClip {
                found = true
                break
            }
        }
        XCTAssertTrue(found, "a calm sit should blend into the library")
        let contact = sim.skinPositions.map(\.y).min()!
        let steps = sim.physicsSteps
        var worst = 0.0
        var pinned = 0.0
        // Two minutes, or until he gets up for a stroll. Chained takes must
        // keep the belly on the bar for that whole sit.
        let frames = Int(120.0 / (1.0 / 30.0))
        for _ in 0 ..< frames {
            sim.advance(frameDt: 1.0 / 30.0)
            if !sim.isPlayingClip || sim.physicsSteps != steps { break }
            let belly = sim.skinPositions.map(\.y).min()!
            worst = max(worst, abs(belly - contact))
            pinned += 1.0 / 30.0
        }
        XCTAssertGreaterThan(pinned, 3, "the sit stays pinned long enough to chain takes")
        XCTAssertLessThan(worst, 0.75, "belly left the Dock by \(worst) pt while the clip was pinned")
    }

    func testACalmClipSleepsAndAMovingOneDoesNotSkip() throws {
        let still = try recordedTake("stay-still", "take-1")
        let sim = seatedSim()
        let seat = sim.skinCentroid
        sim.playClip(still, action: .stayStill)
        sim.setPointer(Vec2(-2000, -2000))
        guard case .sleep(let seconds) = sim.displayBudget else {
            XCTFail("a still sit with the pointer far away should sleep the display")
            return
        }
        XCTAssertGreaterThan(seconds, 0.2)
        sim.advance(frameDt: 0.5)
        let shown = sim.skinPositions
        let expected = still.placed(at: seat, time: 0.5).positions
        XCTAssertLessThan(maxSkinShift(shown, expected), 0.35)

        let wiggle = try recordedTake("wiggle", "take-1")
        sim.playClip(wiggle, action: .wiggle)
        XCTAssertEqual(sim.displayBudget, .animate(fps: 30))
    }

    func testANapKeepsTheZsMovingWhileTheBodySleeps() {
        let sim = seatedSim()
        sim.playClip(sim.frozenClip(), action: .nap)
        sim.setPointer(Vec2(-2000, -2000))
        // The face swap finishes, then a settled nap must not park until the clip ends.
        sim.advance(frameDt: 0.2)
        sim.advance(frameDt: 0.2)
        guard case .sleep(let seconds) = sim.displayBudget else {
            XCTFail("a settled nap should rest between z steps, got \(sim.displayBudget)")
            return
        }
        let hop = 1.0 / Double(PresentationRate.propFrames)
        XCTAssertLessThanOrEqual(seconds, hop + 0.0001)
        XCTAssertGreaterThan(seconds, 0)
        let before = sim.renderState.props
        sim.advance(frameDt: hop)
        let after = sim.renderState.props
        XCTAssertEqual(before.count, 3)
        let shift = zip(before, after).map { ($0.center - $1.center).length }.max() ?? 0
        XCTAssertGreaterThan(shift, 0.2, "the z's must drift while he sleeps")
        XCTAssertFalse(sim.wantsVSync)
    }

    func testAFarPointerDoesNotMatterAndACloseOneDoes() {
        let sim = seatedSim()
        sim.playClip(sim.frozenClip())
        let home = sim.skinCentroid
        sim.setPointer(Vec2(home.x + 2000, home.y + 2000))
        XCTAssertFalse(sim.pointerMatters())
        XCTAssertFalse(sim.wantsVSync)
        sim.setPointer(Vec2(home.x + 140, home.y + 30))
        XCTAssertTrue(sim.pointerMatters())
        XCTAssertTrue(sim.wantsVSync)
        sim.setPointer(Vec2(home.x + 2000, home.y + 2000))
        XCTAssertTrue(sim.grab(at: home))
        XCTAssertTrue(sim.wantsVSync, "a grab keeps the live clock even if the pointer then moves away")
        sim.setPointer(Vec2(home.x - 36, 36))
        XCTAssertTrue(sim.pointerMatters(), "the Dock hop zone still matters")
        sim.setPointer(Vec2(home.x - 500, 36))
        XCTAssertFalse(sim.pointerMatters(), "the far end of the Dock does not")
    }

    func testLivePhysicsAsksForSixty() {
        let sim = seatedSim()
        XCTAssertEqual(sim.displayBudget, .animate(fps: 60))
    }
}

/// Drops a settled skin until the deepest Dock points sit near `clearance`.
/// A snug real Dock does this on its own. The test Dock needs a nudge.
private func plantedInsideDock(_ points: [Vec2], world: WorldGeometry, clearance: Double) -> [Vec2] {
    var drop = 0.0
    var shifted = points
    for _ in 0 ..< 8 {
        guard let deepest = dockClearances(shifted, world: world).min() else { break }
        let step = deepest - clearance
        if abs(step) < 0.02 { break }
        drop += step
        shifted = points.map { Vec2($0.x, $0.y - drop) }
    }
    return shifted
}

private func dockClearances(_ points: [Vec2], world: WorldGeometry) -> [Double] {
    points.compactMap { point in
        let probe = world.slimeDistance(point)
        return probe.kind == .dock ? probe.distance : nil
    }
}

private func recordedTake(_ folder: String, _ name: String) throws -> ClipTake {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Sources/SlimeCore/Clips/\(folder)/\(name)")
    return try ClipTake.read(from: root, name: name)
}

private func maxSkinShift(_ a: [Vec2], _ b: [Vec2]) -> Double {
    zip(a, b).map { ($0 - $1).length }.max() ?? 0
}

private func clipDockWorld() -> WorldGeometry {
    WorldGeometry(
        screens: [Box(0, 0, 1400, 900)],
        dock: DockShape(box: Box(200, 0, 1100, 70), cornerRadius: 18, sink: 4)
    )
}

private func seatedSim(seed: UInt64 = 1) -> SlimeSimulation {
    SlimeSimulation(world: clipDockWorld(), radius: 26, seed: seed)
}

/// A seated take whose belly never moves, while the centroid rises by `lift`.
/// That is the drift the real clips hand to the next seat.
private func driftingSit(from sim: SlimeSimulation, name: String, lift: Double, frames: Int) -> ClipTake {
    let home = sim.skinCentroid
    let base = sim.skinPositions.map { $0 - home }
    let bottom = base.enumerated().min { $0.element.y < $1.element.y }!.offset
    let extra = lift * Double(base.count) / Double(base.count - 1)
    var end = base
    for index in end.indices where index != bottom {
        end[index].y += extra
    }
    let zeros = Array(repeating: Vec2.zero, count: base.count)
    var samples: [ClipFrame] = []
    let last = max(frames - 1, 1)
    for index in 0 ..< frames {
        let mix = Double(index) / Double(last)
        let positions = zip(base, end).map { $0 + ($1 - $0) * mix }
        samples.append(ClipFrame(positions: positions, velocities: zeros))
    }
    return ClipTake(name: name, fps: 60, frames: samples)
}

private func seatedCard(_ name: String, take: ClipTake) -> ClipCard {
    ClipCard(
        name: name,
        kind: .clip,
        situation: .leftAlone,
        weight: 1,
        allowsRepeat: false,
        action: .stayStill,
        takes: [take]
    )
}

private func clipCard(
    _ name: String,
    _ situation: ClipSituation,
    weight: Double,
    allowsRepeat: Bool = false,
    action: ClipAction
) -> ClipCard {
    ClipCard(
        name: name,
        kind: .clip,
        situation: situation,
        weight: weight,
        allowsRepeat: allowsRepeat,
        action: action,
        takes: [ClipTake(name: "take-1", frames: [ClipFrame(positions: [], velocities: [])])]
    )
}

private func physicsCard(_ name: String, _ situation: ClipSituation) -> ClipCard {
    ClipCard(
        name: name,
        kind: .physics,
        situation: situation,
        weight: 1,
        allowsRepeat: true,
        action: nil,
        takes: []
    )
}
