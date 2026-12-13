import Foundation
import XCTest
@testable import SlimeCore

/// Idle simulation cost. Skipped unless `SLIME_PERF=1`.
/// `SLIME_PERF=1 swift test -c release --filter PerfBench`
final class PerfBench: XCTestCase {
    func testIdleSimulationCost() {
        guard ProcessInfo.processInfo.environment["SLIME_PERF"] == "1" else { return }

        var sim = settledSim()
        sim.setPointer(nil)

        let frameDt = 1.0 / 60.0
        let simulatedSeconds = 60.0
        let frames = Int((simulatedSeconds / frameDt).rounded())

        // Warm-up: one second.
        for _ in 0 ..< 60 {
            sim.advance(frameDt: frameDt)
            _ = sim.renderState
        }

        var calmFrames = 0
        var maxVelocity = 0.0
        var velocitySamples: [Double] = []

        let t0 = CFAbsoluteTimeGetCurrent()
        for _ in 0 ..< frames {
            sim.advance(frameDt: frameDt)
            if sim.isCalm { calmFrames += 1 }
            let speed = sim.meanSpeed
            maxVelocity = max(maxVelocity, speed)
            if velocitySamples.count < 120 {
                velocitySamples.append(speed)
            }
        }
        let advanceMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000

        sim = settledSim()
        sim.setPointer(nil)
        for _ in 0 ..< 60 {
            sim.advance(frameDt: frameDt)
            _ = sim.renderState
        }

        let t1 = CFAbsoluteTimeGetCurrent()
        for _ in 0 ..< frames {
            sim.advance(frameDt: frameDt)
            _ = sim.renderState
        }
        let advanceAndRenderMs = (CFAbsoluteTimeGetCurrent() - t1) * 1000

        let msPerSimSecondAdvance = advanceMs / simulatedSeconds
        let msPerSimSecondBoth = advanceAndRenderMs / simulatedSeconds
        let calmPct = 100 * Double(calmFrames) / Double(frames)

        print("PerfBench idle \(Int(simulatedSeconds))s @ 60fps, owner world, no pointer")
        print("  advance only:        \(String(format: "%.2f", msPerSimSecondAdvance)) ms per simulated second")
        print("  advance + renderState: \(String(format: "%.2f", msPerSimSecondBoth)) ms per simulated second")
        print("  isCalm: \(calmFrames)/\(frames) frames (\(String(format: "%.1f", calmPct))%)")
        print("  max |velocity| during run: \(String(format: "%.2f", maxVelocity))")
        if !velocitySamples.isEmpty {
            let sorted = velocitySamples.sorted()
            let p95 = sorted[Int(Double(sorted.count - 1) * 0.95)]
            print("  sample |velocity| p95 (first 120 frames): \(String(format: "%.2f", p95))")
        }
    }

    /// How much of an idle second each part of the body costs, and what happens
    /// if that body is asked to do fewer passes. Skipped unless `SLIME_PERF=1`.
    func testSolverCostStudy() {
        guard ProcessInfo.processInfo.environment["SLIME_PERF"] == "1" else { return }

        let seconds = 20.0
        let frame = 1.0 / 60.0
        let frames = Int((seconds / frame).rounded())
        let dock = w.dock!.box

        fputs("Solver study, \(Int(seconds))s idle @ 60fps, owner world\n", stderr)
        fputs("passes      ms/s    %core    calm%   maxSpd   onDock\n", stderr)
        for passes in [10, 8, 6, 4, 2, 1] {
            fputs("measuring \(passes)\n", stderr)
            let row = measure(passes: passes, frames: frames, frame: frame, dock: dock)
            let dockText = row.onDock ? "yes" : "NO"
            let core = row.msPerSecond / 10.0
            fputs(String(format: "%6d %10.2f %8.2f %8.1f %8.1f   %@\n",
                         passes, row.msPerSecond, core, row.calmPct, row.maxSpeed, dockText as NSString), stderr)
        }

        // Frame rate does not skip physics: a 30fps frame still catches up.
        let full = measure(passes: 10, frames: frames, frame: frame, dock: dock)
        let halfRateFrames = Int((seconds / (1.0 / 30.0)).rounded())
        let half = measure(passes: 10, frames: halfRateFrames, frame: 1.0 / 30.0, dock: dock)
        print(String(format: "60fps frames: %.2f ms/s    30fps frames, same catch-up: %.2f ms/s", full.msPerSecond, half.msPerSecond))
    }

    private struct CostRow {
        var msPerSecond: Double
        var calmPct: Double
        var maxSpeed: Double
        var onDock: Bool
    }

    private func measure(passes: Int, frames: Int, frame: Double, dock: Box) -> CostRow {
        var sim = settledSim()
        sim.setPointer(nil)
        sim.solverPasses = passes
        var calm = 0
        var maxSpeed = 0.0
        let t0 = CFAbsoluteTimeGetCurrent()
        for _ in 0 ..< frames {
            sim.advance(frameDt: frame)
            if sim.isCalm { calm += 1 }
            maxSpeed = max(maxSpeed, sim.meanSpeed)
        }
        let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000
        let seconds = Double(frames) * frame
        let centroid = sim.renderState.centroid
        let onDock = (dock.minX ... dock.maxX).contains(centroid.x) && centroid.y < dock.maxY + 80
        return CostRow(
            msPerSecond: ms / seconds,
            calmPct: 100 * Double(calm) / Double(frames),
            maxSpeed: maxSpeed,
            onDock: onDock
        )
    }
}