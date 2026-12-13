import XCTest
@testable import SlimeCore

final class TuningTests: XCTestCase {
    func testSixSafeSlidersInOneGroup() {
        XCTAssertEqual(TuningSlider.all.map(\.id),
                       ["softness", "wobble", "grip", "weight", "flightStretch", "heldStretch"])
        XCTAssert(TuningSlider.all.allSatisfy { $0.group == .feel })
        XCTAssertEqual(TuningSlider.Group.allCases.count, 1)
    }

    func testEverySliderWritesWhatItReadsAndStaysInRange() {
        for slider in TuningSlider.all {
            var params = SoftBodyParams()
            let middle = (slider.lower + slider.upper) / 2
            slider.write(&params, middle)
            XCTAssertEqual(slider.read(params), middle, accuracy: 1e-9, slider.id)
            slider.write(&params, slider.upper * 10 + 10)
            XCTAssertEqual(slider.read(params), slider.upper, accuracy: 1e-9, slider.id)
            slider.write(&params, slider.lower - 10)
            XCTAssertEqual(slider.read(params), slider.lower, accuracy: 1e-9, slider.id)
            XCTAssertEqual(slider.value(forFraction: slider.fraction(for: middle)), middle, accuracy: 1e-9)
        }
    }

    func testDefaultsAreInsideEveryRange() {
        let d = SoftBodyParams()
        XCTAssertEqual(d, d.clamped())
    }

    func testTuningSurvivesJSON() throws {
        let params = SoftBodyParams(softness: 0.2, wobble: 0.9, grip: 0.5, weight: 1800, flightStretch: 0, heldStretch: 0.4)
        let back = SoftBodyParams.tuning(fromJSON: try params.tuningJSON())
        XCTAssertEqual(back, params)
    }

    func testBrokenJSONUsesDefaults() {
        XCTAssertEqual(SoftBodyParams.tuning(fromJSON: Data("not json".utf8)), SoftBodyParams())
    }

    func testOldPhysicsFileUsesDefaults() {
        let old = #"{"version": 1, "params": {"friction": 0.1, "viscosity": 3, "substeps": 2}}"#
        XCTAssertEqual(SoftBodyParams.tuning(fromJSON: Data(old.utf8)), SoftBodyParams())
    }

    func testPartialJSONKeepsOtherDefaults() {
        let json = #"{"version": 2, "params": {"grip": 0.5}}"#
        let back = SoftBodyParams.tuning(fromJSON: Data(json.utf8))
        XCTAssertEqual(back.grip, 0.5)
        XCTAssertEqual(back.softness, SoftBodyParams().softness)
        XCTAssertEqual(back.weight, SoftBodyParams().weight)
    }

    func testOutOfRangeJSONIsClamped() {
        let json = #"{"version": 2, "params": {"weight": 99999, "softness": -3}}"#
        let back = SoftBodyParams.tuning(fromJSON: Data(json.utf8))
        XCTAssertEqual(back.weight, SoftBodyParams.weightRange.upperBound)
        XCTAssertEqual(back.softness, SoftBodyParams.softnessRange.lowerBound)
    }

    func testSimulationKeepsHisBodyWhenTuningChanges() {
        let sim = settledSim()
        let before = sim.renderState.centroid
        sim.tuning = SoftBodyParams(softness: 0.9)
        XCTAssertEqual(sim.tuning.softness, 0.9)
        XCTAssertEqual(sim.renderState.centroid.x, before.x, accuracy: 1e-9)
        XCTAssertEqual(sim.renderState.centroid.y, before.y, accuracy: 1e-9)
    }
}
