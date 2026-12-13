import XCTest
@testable import SlimeCore

final class MindTests: XCTestCase {
    // MARK: - Grab and release

    func testGrabShowsSurprisedThenHappy() {
        var mind = SlimeMind(seed: 1)
        let input = calmInput(isHeld: true, isTouching: false, onDock: false)
        run(&mind, input, seconds: 0.1)
        XCTAssertEqual(mind.face.wanted, .surprised)
        run(&mind, input, seconds: 0.4)
        XCTAssertEqual(mind.face.wanted, .happy)
    }

    func testFastShakeShowsExcited() {
        var mind = SlimeMind(seed: 2)
        let input = calmInput(velocity: Vec2(1600, 0), isHeld: true, isTouching: false, onDock: false)
        run(&mind, input, seconds: 0.1)
        XCTAssertEqual(mind.face.wanted, .excited)
    }

    // MARK: - Impacts

    func testHardLandingSplatsThenOuchThenIdle() {
        var mind = SlimeMind(seed: 3)
        let hit = calmInput(impact: Impact(speed: 1200, kind: .floor, normal: Vec2(0, 1)))
        let after = calmInput()

        var sawIdle = false
        var elapsed = 0.0
        var lastSquash = 0.0
        while elapsed < 3.5 {
            let input = elapsed == 0 ? hit : after
            let out = mind.step(input)
            elapsed += input.dt
            if elapsed <= 0.3 { lastSquash = out.pose.squash }
            if mind.activity == .idle { sawIdle = true }
            if abs(elapsed - 0.3) < after.dt / 2 {
                XCTAssertEqual(mind.face.wanted, .dizzy, "at \(elapsed)s")
                XCTAssertGreaterThanOrEqual(lastSquash, 0.4, "at \(elapsed)s")
            }
            if abs(elapsed - 0.8) < after.dt / 2 {
                XCTAssertEqual(mind.face.wanted, .ouch, "at \(elapsed)s")
            }
        }
        XCTAssertTrue(sawIdle, "activity should reach idle by 3.5s")
    }

    /// Controller ruling R16: a settling micro-bounce (and a small wall
    /// bump) right after a hard landing must not interrupt the splat's own
    /// recovery, even with `hurt` already set by an earlier ceiling hit.
    func testSettleBounceDoesntInterruptSplat() {
        var mind = SlimeMind(seed: 25)
        _ = mind.step(calmInput(impact: Impact(speed: 700, kind: .ceiling, normal: Vec2(0, -1))))

        let splatLanding = calmInput(impact: Impact(speed: 1200, kind: .floor, normal: Vec2(0, 1)))
        let settleBounce = calmInput(impact: Impact(speed: 300, kind: .floor, normal: Vec2(0, 1)))
        let wallBump = calmInput(impact: Impact(speed: 500, kind: .wall, normal: Vec2(-1, 0)))
        let after = calmInput()

        var sawIdle = false
        var lastSquash = 0.0
        var elapsed = 0.0
        while elapsed < 3.5 {
            let input: MindInput
            if elapsed == 0 {
                input = splatLanding
            } else if abs(elapsed - 0.1) < after.dt / 2 {
                input = settleBounce
            } else if abs(elapsed - 0.2) < after.dt / 2 {
                input = wallBump
            } else {
                input = after
            }
            let out = mind.step(input)
            elapsed += input.dt
            if elapsed <= 0.3 { lastSquash = out.pose.squash }
            if mind.activity == .idle { sawIdle = true }
            if abs(elapsed - 0.3) < after.dt / 2 {
                XCTAssertGreaterThanOrEqual(lastSquash, 0.4, "at \(elapsed)s")
            }
            if abs(elapsed - 0.8) < after.dt / 2 {
                XCTAssertEqual(mind.face.wanted, .ouch, "at \(elapsed)s")
            }
        }
        XCTAssertTrue(sawIdle, "activity should reach idle by 3.5s despite the bounce and bump")
    }

    /// A hard landing goes flat, then back to round. It does not stretch him
    /// upward or play the old wiggle while he pops.
    func testSplatSettlesFlatThenRoundWithoutPopping() {
        var mind = SlimeMind(seed: 3)
        let hit = calmInput(impact: Impact(speed: 1200, kind: .floor, normal: Vec2(0, 1)))
        let after = calmInput()
        var elapsed = 0.0
        var idleByOneSecond = false
        while elapsed < 1.6 {
            let input = elapsed == 0 ? hit : after
            let out = mind.step(input)
            elapsed += input.dt
            if elapsed >= 1.0, mind.activity == .idle { idleByOneSecond = true }
            if elapsed > 0.7 {
                XCTAssertGreaterThanOrEqual(out.pose.squash, 0, "squash \(out.pose.squash) at \(elapsed)s")
                XCTAssertGreaterThanOrEqual(mind.behaviorPoseGoal.squash, 0, "goal at \(elapsed)s")
                XCTAssertEqual(mind.behaviorPoseGoal.lean, 0, accuracy: 1e-9, "wiggle pop at \(elapsed)s")
            }
        }
        XCTAssertTrue(idleByOneSecond, "the flat moment should be over within a second, got \(mind.activity)")
        XCTAssertNotEqual(mind.activity, .reforming)
    }

    func testSoftLandings() {
        var surprisedMind = SlimeMind(seed: 4)
        _ = surprisedMind.step(calmInput(impact: Impact(speed: 600, kind: .floor, normal: Vec2(0, 1))))
        XCTAssertEqual(surprisedMind.face.wanted, .surprised)

        var quietMind = SlimeMind(seed: 5)
        _ = quietMind.step(calmInput(impact: Impact(speed: 300, kind: .floor, normal: Vec2(0, 1))))
        XCTAssertEqual(quietMind.face.wanted, .content)
    }

    func testWallAndCeilingHits() {
        var wallMind = SlimeMind(seed: 6)
        _ = wallMind.step(calmInput(impact: Impact(speed: 500, kind: .wall, normal: Vec2(-1, 0))))
        XCTAssertEqual(wallMind.face.wanted, .ouch)

        var ceilingMind = SlimeMind(seed: 7)
        _ = ceilingMind.step(calmInput(impact: Impact(speed: 700, kind: .ceiling, normal: Vec2(0, -1))))
        XCTAssertEqual(ceilingMind.face.wanted, .ouch)

        var softWallMind = SlimeMind(seed: 8)
        _ = softWallMind.step(calmInput(impact: Impact(speed: 300, kind: .wall, normal: Vec2(-1, 0))))
        XCTAssertEqual(softWallMind.face.wanted, .content)
    }

    func testHurtMakesTheNextLandingSayOuch() {
        var mind = SlimeMind(seed: 9)
        _ = mind.step(calmInput(impact: Impact(speed: 900, kind: .wall, normal: Vec2(-1, 0))))
        // Let the wall's own ouch override expire before the landing, so the
        // ouch we check for can only have come from the hurt flag.
        run(&mind, calmInput(), seconds: 1.2)
        XCTAssertNotEqual(mind.face.wanted, .ouch)
        _ = mind.step(calmInput(impact: Impact(speed: 400, kind: .floor, normal: Vec2(0, 1))))
        XCTAssertEqual(mind.face.wanted, .ouch)
    }

    /// Controller ruling R14: in the real simulation, `MindInput.impact` is
    /// non-nil on almost every touching step, even at near-zero speed. A
    /// hop's second push and a wiggle's scheduled beats must survive a
    /// constant stream of these tiny impacts.
    func testTinyImpactsDontInterruptScheduledMoves() {
        var hopMind = SlimeMind(seed: 20)
        hopMind.start(.excitedHop)
        let tinyImpact = Impact(speed: 20, kind: .dock, normal: Vec2(0, 1))
        let input = calmInput(impact: tinyImpact)
        var pushTimes: [Double] = []
        var elapsed = 0.0
        while elapsed < 1.1 {
            let out = hopMind.step(input)
            elapsed += input.dt
            if out.push.y != 0 { pushTimes.append(elapsed) }
        }
        XCTAssertEqual(pushTimes.count, 2, "both hops should still land despite constant tiny impacts")
        if pushTimes.count == 2 {
            XCTAssertEqual(pushTimes[0], 0.12, accuracy: 0.01)
            // The second hop fires 0.85 s after the pick, not after the
            // first push; check it relative to the first push's own actual
            // (quantized) arrival so step-rounding can't stack across both.
            XCTAssertEqual(pushTimes[1] - pushTimes[0], 0.85, accuracy: 0.02)
        }

        var wiggleMind = SlimeMind(seed: 21)
        wiggleMind.start(.wiggle)
        elapsed = 0.0
        var checkedLeanDip = false
        while elapsed < 0.3 {
            _ = wiggleMind.step(input)
            elapsed += input.dt
            if !checkedLeanDip, elapsed > 0.18 {
                XCTAssertEqual(wiggleMind.behaviorPoseGoal.lean, -0.20, accuracy: 1e-9)
                checkedLeanDip = true
            }
        }
        XCTAssertTrue(checkedLeanDip)
    }

    func testTinyImpactsDontSpendHurt() {
        var mind = SlimeMind(seed: 22)
        _ = mind.step(calmInput(impact: Impact(speed: 900, kind: .wall, normal: Vec2(-1, 0))))
        // Let the wall's own ouch expire so the later check can't be
        // confused with it.
        run(&mind, calmInput(), seconds: 1.2)
        XCTAssertNotEqual(mind.face.wanted, .ouch)

        let tiny = calmInput(impact: Impact(speed: 30, kind: .floor, normal: Vec2(0, 1)))
        run(&mind, tiny, seconds: 0.5)
        XCTAssertNotEqual(mind.face.wanted, .ouch, "tiny impacts must not spend the hurt flag")

        _ = mind.step(calmInput(impact: Impact(speed: 400, kind: .floor, normal: Vec2(0, 1))))
        XCTAssertEqual(mind.face.wanted, .ouch, "hurt should still be waiting for a real landing")
    }

    // MARK: - Ducking

    func testPointerOnTheDockMakesHimJumpAside() {
        var mind = SlimeMind(seed: 10)
        let near = calmInput(pointer: Vec2(-40, -10), pointerInDock: true)
        var jump = Vec2.zero
        for _ in 0 ..< 10 {
            let out = mind.step(near)
            if out.push.length > 1 {
                jump = out.push
                break
            }
        }
        XCTAssertGreaterThan(jump.x, 80, "a little away from a pointer on his left")
        XCTAssertLessThan(jump.x, 350, "a small sidestep, not a shove")
        XCTAssertGreaterThan(jump.y, 60, "still a hop, even on a short one")
        XCTAssertLessThan(mind.behaviorPoseGoal.squash, 0.2)

        var soon = Vec2.zero
        for _ in 0 ..< Int(0.12 / near.dt) {
            soon = soon + mind.step(near).push
        }
        XCTAssertEqual(soon, .zero, "one hop, not a shove every step")
    }

    func testClosePointerUnderHimJumpsHigherAndLooksDown() {
        var farMind = SlimeMind(seed: 1)
        var closeMind = SlimeMind(seed: 1)
        let far = calmInput(pointer: Vec2(-40, -30), pointerInDock: true)
        let close = calmInput(pointer: Vec2(4, -40), pointerInDock: true)
        let farPush = farMind.step(far).push
        let closePush = closeMind.step(close).push
        XCTAssertGreaterThan(closePush.y, 600, "a pointer right underneath still clears the high minimum")
        XCTAssertLessThan(farPush.y, 450, "a far hop stays in the small range")
        XCTAssertGreaterThan(closePush.x, farPush.x, "the high hop keeps a wider sidestep")
        XCTAssertLessThan(closeMind.face.lookTarget.y, -0.6, "he looks down at it")
        XCTAssertEqual(closeMind.face.wanted, .surprised)
    }

    func testSmallJumpsReachWellOutAlongTheDock() {
        var outThere = SlimeMind(seed: 2)
        var tooFar = SlimeMind(seed: 2)
        let reaching = calmInput(pointer: Vec2(-180, -30), pointerInDock: true)
        let beyond = calmInput(pointer: Vec2(-320, -30), pointerInDock: true)
        let hop = outThere.step(reaching).push
        XCTAssertGreaterThan(hop.y, 100, "icons lifting well out still get a small hop")
        XCTAssertLessThan(hop.x, 160, "that far hop stays the small sidestep")
        XCTAssertEqual(tooFar.step(beyond).push, .zero)
    }

    func testDockHopsAreNotAllTheSameHeight() {
        var mind = SlimeMind(seed: 7)
        let close = calmInput(pointer: Vec2(4, -40), pointerInDock: true)
        let first = mind.step(close).push.y
        var second = 0.0
        for _ in 0 ..< Int(1.4 / close.dt) {
            let y = mind.step(close).push.y
            if y > 1 { second = y; break }
        }
        XCTAssertGreaterThan(second, 500)
        XCTAssertNotEqual(first, second)
        XCTAssertGreaterThan(min(first, second) * 1.15, 0)
        let ratio = max(first, second) / min(first, second)
        XCTAssertGreaterThan(ratio, 1.01)
    }

    func testJumpAsideDoesNotLeaveHimFlat() {
        var mind = SlimeMind(seed: 23)
        let near = calmInput(pointer: Vec2(-40, -10), pointerInDock: true)
        _ = run(&mind, near, seconds: 0.2)
        let after = run(&mind, calmInput(pointerInDock: false), seconds: 0.5)
        XCTAssertLessThan(after.pose.squash, 0.2)
        XCTAssertNotEqual(mind.activity, .ducking)
    }

    func testDuckCancelsPendingHopsAndWiggles() {
        var hopMind = SlimeMind(seed: 25)
        hopMind.start(.excitedHop)
        let near = calmInput(pointer: Vec2(-40, -10), pointerInDock: true)
        run(&hopMind, calmInput(), seconds: 0.05)
        let out = hopMind.step(near)
        XCTAssertGreaterThan(out.push.y, 100)

        var verticalOnly = 0
        for _ in 0 ..< Int(0.5 / near.dt) {
            let push = hopMind.step(near).push
            if push.y > 1, abs(push.x) < 1 { verticalOnly += 1 }
        }
        XCTAssertEqual(verticalOnly, 0, "the old hop must not fire after he jumps aside")

        var wiggleMind = SlimeMind(seed: 26)
        wiggleMind.start(.wiggle)
        run(&wiggleMind, calmInput(), seconds: 0.05)
        _ = wiggleMind.step(near)
        XCTAssertEqual(wiggleMind.behaviorPoseGoal.lean, 0, accuracy: 1e-9)
        XCTAssertLessThan(wiggleMind.behaviorPoseGoal.squash, 0.25)
    }

    func testPointerNearHimOnTheDockJumpsAgainAfterTheHop() {
        var mind = SlimeMind(seed: 24)
        let near = calmInput(pointer: Vec2(-20, 0), pointerInDock: true)
        XCTAssertGreaterThan(mind.step(near).push.x, 0)
        var during = Vec2.zero
        for _ in 0 ..< Int(0.25 / near.dt) {
            during = during + mind.step(near).push
        }
        XCTAssertEqual(during, .zero)
        var again = Vec2.zero
        for _ in 0 ..< Int(1.3 / near.dt) {
            let push = mind.step(near).push
            if push.length > again.length { again = push }
        }
        XCTAssertGreaterThan(again.length, 100, "a pointer that stays on him gets another hop")
    }

    // MARK: - Petting and watching

    func testPettingNeedsTheCursorToRest() {
        var mind = SlimeMind(seed: 11)
        let petting = calmInput(pointerOnBody: true)
        run(&mind, petting, seconds: 0.2)
        XCTAssertNotEqual(mind.face.wanted, .happy)
        run(&mind, petting, seconds: 0.2)
        XCTAssertEqual(mind.face.wanted, .happy)
    }

    func testWatchesCursorNearbyOnly() {
        var near = SlimeMind(seed: 12)
        _ = near.step(calmInput(pointer: Vec2(100, 0)))
        XCTAssertGreaterThan(near.face.lookTarget.x, 0.6)

        var far = SlimeMind(seed: 13)
        _ = far.step(calmInput(pointer: Vec2(400, 0)))
        XCTAssertLessThan(far.face.lookTarget.x, 0.3)
    }

    // MARK: - Hops

    func testHopPushMatchesHeight() {
        var mind = SlimeMind(seed: 14)
        mind.start(.excitedHop)
        let input = calmInput()
        var elapsed = 0.0
        var found: (time: Double, push: Vec2)?
        while elapsed < 1.0, found == nil {
            let out = mind.step(input)
            elapsed += input.dt
            if out.push.y != 0 { found = (elapsed, out.push) }
        }
        guard let found else { return XCTFail("hop never pushed") }
        XCTAssertEqual(found.time, 0.12, accuracy: 0.01)
        let expected = (2.0 * 2500 * 1.6 * 26).squareRoot()
        XCTAssertEqual(found.push.y, expected, accuracy: expected * 0.01)
    }

    // MARK: - Idle mix

    func testIdleMixUsesEveryActionAndNeverRepeats() {
        var mind = SlimeMind(seed: 7)
        let input = calmInput()
        var starts: [(time: Double, action: SlimeMind.IdleAction)] = []
        var seenCount = 0
        var elapsed = 0.0
        let totalSeconds = 30.0 * 60.0
        while elapsed < totalSeconds {
            _ = mind.step(input)
            elapsed += input.dt
            if mind.idlePickCount != seenCount {
                seenCount = mind.idlePickCount
                if let action = mind.lastIdleAction {
                    starts.append((elapsed, action))
                }
            }
        }

        let seen = Set(starts.map(\.action))
        XCTAssertEqual(
            seen,
            Set([SlimeMind.IdleAction.lookAround, .wiggle, .nap, .stayStill]),
            "left alone: look, wiggle, nap, still. Saw \(seen)"
        )
        XCTAssertFalse(seen.contains(.excitedHop))
        XCTAssertFalse(seen.contains(.happyBounce))

        for i in 1 ..< starts.count where starts[i].action != .lookAround {
            XCTAssertNotEqual(starts[i].action, starts[i - 1].action, "non-look action repeated at pick \(i)")
        }

        let gaps = zip(starts, starts.dropFirst()).map { $1.time - $0.time }
        let meanGap = gaps.reduce(0, +) / Double(gaps.count)
        XCTAssert((1.5 ... 6.0).contains(meanGap), "mean gap between action starts was \(meanGap)")
    }

    func testNapWaitsUntilHeHasBeenQuiet() {
        for seed in UInt64(1) ... 6 {
            var mind = SlimeMind(seed: seed)
            let input = calmInput()
            var elapsed = 0.0
            var picks: [SlimeMind.IdleAction] = []
            var seenCount = 0
            while elapsed < 40 {
                _ = mind.step(input)
                elapsed += input.dt
                if mind.idlePickCount != seenCount {
                    seenCount = mind.idlePickCount
                    if let action = mind.lastIdleAction { picks.append(action) }
                }
            }
            XCTAssertFalse(picks.contains(.nap), "seed \(seed) napped before a quiet minute: \(picks)")
            XCTAssertFalse(picks.contains(.excitedHop), "seed \(seed)")
            XCTAssertFalse(picks.contains(.happyBounce), "seed \(seed)")
        }
    }

    func testOffTheDockHopsHomeOnceAndLooksPutOut() {
        var mind = SlimeMind(seed: 4)
        let input = calmInput(
            centroid: Vec2(0, 30),
            onDock: false,
            atHome: false,
            dockTarget: Vec2(220, 58)
        )
        let first = mind.step(input)
        XCTAssertEqual(mind.face.wanted, .putOut)
        XCTAssertEqual(first.push, .zero, "a hop squashes before it pushes")

        var pushes: [Vec2] = []
        var elapsed = input.dt
        while elapsed < 0.45 {
            let out = mind.step(input)
            elapsed += input.dt
            if out.push.length > 1 { pushes.append(out.push) }
            XCTAssertEqual(mind.face.wanted, .putOut, "at \(elapsed)s")
        }
        XCTAssertEqual(pushes.count, 1, "one hop, not a shove every step: \(pushes)")
        guard pushes.count == 1 else { return }
        XCTAssertGreaterThan(pushes[0].y, 100)
        XCTAssertGreaterThan(pushes[0].x, 20, "toward the Dock, not straight up")
    }

    /// A lower screen: he bonks the step, hops back a few steps, then jumps
    /// twice as high. Each miss doubles again. A jump that clears the side
    /// goes back to the small hop, and the climb landing is not a splat.
    func testSideBumpBacksUpThenDoublesTheJump() {
        var mind = SlimeMind(seed: 4)
        let away = calmInput(
            centroid: Vec2(0, 30),
            onDock: false,
            atHome: false,
            dockTarget: Vec2(400, 330)
        )
        let bumped = calmInput(
            centroid: Vec2(0, 30),
            onDock: false,
            impact: Impact(speed: 480, kind: .wall, normal: Vec2(-1, 0)),
            atHome: false,
            dockTarget: Vec2(400, 330)
        )
        let first = nextHomePush(&mind, away)
        XCTAssertGreaterThan(first.x, 20, "starts toward the Dock")

        _ = mind.step(bumped)
        let back1 = nextHomePush(&mind, away)
        let back2 = nextHomePush(&mind, away)
        let back3 = nextHomePush(&mind, away)
        XCTAssertLessThan(back1.x, -20, "backs away from the wall")
        XCTAssertLessThan(back2.x, -20)
        XCTAssertLessThan(back3.x, -20)
        XCTAssertEqual(back1.y, first.y, accuracy: 8, "the backup is the small hop")

        let doubled = nextHomePush(&mind, away)
        XCTAssertGreaterThan(doubled.x, 20, "then he faces the step again")
        XCTAssertEqual(doubled.y, first.y * 2.0.squareRoot(), accuracy: 12, "one miss doubles the height")

        _ = mind.step(bumped)
        _ = nextHomePush(&mind, away)
        _ = nextHomePush(&mind, away)
        _ = nextHomePush(&mind, away)
        let quadrupled = nextHomePush(&mind, away)
        XCTAssertGreaterThan(quadrupled.x, 20)
        XCTAssertEqual(quadrupled.y, first.y * 2, accuracy: 20, "the next miss doubles again")

        let climb = calmInput(
            centroid: Vec2(0, 300),
            velocity: Vec2(0, -quadrupled.y),
            onDock: false,
            impact: Impact(speed: quadrupled.y, kind: .floor, normal: Vec2(0, 1)),
            atHome: false,
            dockTarget: Vec2(400, 330)
        )
        _ = mind.step(climb)
        XCTAssertNotEqual(mind.face.wanted, .dizzy, "a climb landing is not a hard throw")

        let settled = nextHomePush(&mind, away)
        XCTAssertEqual(settled.y, first.y, accuracy: 8, "a clear hop goes back to the small one")
        XCTAssertGreaterThan(settled.x, 20)
    }

    /// The far end of the screen that has no Dock faces home. Hitting it
    /// must not turn him around to jump at that wall.
    func testFarEndWallDoesNotSendHimBack() {
        var mind = SlimeMind(seed: 4)
        let away = calmInput(
            centroid: Vec2(0, 30),
            onDock: false,
            atHome: false,
            dockTarget: Vec2(400, 330)
        )
        let endWall = calmInput(
            centroid: Vec2(0, 30),
            onDock: false,
            impact: Impact(speed: 480, kind: .wall, normal: Vec2(1, 0)),
            atHome: false,
            dockTarget: Vec2(400, 330)
        )
        let first = nextHomePush(&mind, away)
        XCTAssertGreaterThan(first.x, 20, "starts toward the Dock")
        _ = mind.step(endWall)
        let next = nextHomePush(&mind, away)
        XCTAssertGreaterThan(next.x, 20, "the far end is not the step")
        XCTAssertEqual(next.y, first.y, accuracy: 8, "he does not double at the wrong wall")
    }

    private func nextHomePush(_ mind: inout SlimeMind, _ input: MindInput) -> Vec2 {
        var elapsed = 0.0
        while elapsed < 2 {
            let out = mind.step(input)
            elapsed += input.dt
            if out.push.length > 1 { return out.push }
        }
        return .zero
    }

    func testArrivingHomeShowsHappyOnce() {
        var mind = SlimeMind(seed: 5)
        let away = calmInput(
            centroid: Vec2(0, 30),
            onDock: false,
            atHome: false,
            dockTarget: Vec2(80, 58)
        )
        run(&mind, away, seconds: 0.05)
        XCTAssertEqual(mind.face.wanted, .putOut)

        let home = calmInput(
            centroid: Vec2(80, 84),
            atHome: true,
            dockTarget: Vec2(80, 58)
        )
        _ = mind.step(home)
        XCTAssertEqual(mind.face.wanted, .happy)
        run(&mind, home, seconds: 0.5)
        XCTAssertEqual(mind.face.wanted, .happy, "the greeting holds")
        run(&mind, home, seconds: 0.9)
        XCTAssertEqual(mind.face.wanted, .content, "then calm, not happy forever")
        run(&mind, home, seconds: 0.4)
        XCTAssertEqual(mind.face.wanted, .content, "sitting still does not greet again")
    }

    func testStrollHopIsSidewaysAndNotExcited() {
        var mind = SlimeMind(seed: 9)
        let home = calmInput(
            centroid: Vec2(0, 84),
            atHome: true,
            dockTarget: Vec2(0, 58),
            dockWalkMinX: -200,
            dockWalkMaxX: 200
        )
        run(&mind, home, seconds: 0.1)
        mind.startStroll(toward: 160)
        var push = Vec2.zero
        var elapsed = 0.0
        while elapsed < 0.4 {
            let out = mind.step(home)
            elapsed += home.dt
            if out.push.length > 1 {
                push = out.push
                break
            }
        }
        XCTAssertGreaterThan(push.x, 20, "a stroll steps along the Dock")
        XCTAssertGreaterThan(push.y, 80, "same small hop")
        XCTAssertNotEqual(mind.face.wanted, .excited)
    }

    // MARK: - Held cancels everything

    func testHeldCancelsEverything() {
        var mind = SlimeMind(seed: 15)
        mind.start(.excitedHop)
        let free = calmInput()
        run(&mind, free, seconds: 0.05)

        let held = calmInput(isHeld: true)
        let firstHeldOutput = mind.step(held)
        XCTAssertEqual(firstHeldOutput.pose, .neutral)

        var sawPush = false
        for _ in 0 ..< Int(2.0 * 120) {
            let out = mind.step(held)
            if out.push != .zero { sawPush = true }
        }
        XCTAssertFalse(sawPush, "the cancelled hop should never push")
    }

    // MARK: - Reset

    func testResetGoesIdle() {
        var mind = SlimeMind(seed: 16)
        _ = mind.step(calmInput(impact: Impact(speed: 1200, kind: .floor, normal: Vec2(0, 1))))
        run(&mind, calmInput(), seconds: 0.2)
        XCTAssertEqual(mind.face.wanted, .dizzy, "sanity: still mid-splat")

        mind.reset()
        XCTAssertEqual(mind.activity, .idle)
        XCTAssertEqual(mind.face.wanted, .content)

        let out = mind.step(calmInput())
        XCTAssertEqual(out.pose.squash, 0, accuracy: 0.05)
        XCTAssertEqual(out.pose.lean, 0, accuracy: 1e-9)
    }

    // MARK: - Helpers

    private func calmInput(
        dt: Double = 1.0 / 120.0,
        radius: Double = 26,
        weight: Double = 2500,
        centroid: Vec2 = .zero,
        velocity: Vec2 = .zero,
        isHeld: Bool = false,
        isTouching: Bool = true,
        onDock: Bool = true,
        impact: Impact? = nil,
        pointer: Vec2? = nil,
        pointerOnBody: Bool = false,
        pointerInDock: Bool = false,
        atHome: Bool = false,
        dockTarget: Vec2? = nil,
        dockWalkMinX: Double? = nil,
        dockWalkMaxX: Double? = nil
    ) -> MindInput {
        MindInput(
            dt: dt,
            radius: radius,
            weight: weight,
            centroid: centroid,
            velocity: velocity,
            isHeld: isHeld,
            isTouching: isTouching,
            onDock: onDock,
            impact: impact,
            pointer: pointer,
            pointerOnBody: pointerOnBody,
            pointerInDock: pointerInDock,
            atHome: atHome,
            dockTarget: dockTarget,
            dockWalkMinX: dockWalkMinX,
            dockWalkMaxX: dockWalkMaxX
        )
    }

    @discardableResult
    private func run(_ mind: inout SlimeMind, _ input: MindInput, seconds: Double) -> MindOutput {
        let steps = max(Int((seconds / input.dt).rounded()), 0)
        var last = MindOutput(pose: .neutral, push: .zero, nudge: nil)
        for _ in 0 ..< steps {
            last = mind.step(input)
        }
        return last
    }

}
