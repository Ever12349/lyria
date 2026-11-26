import XCTest
import LyriaCore

final class LoudnessTests: XCTestCase {
    func testNilOrNonFiniteLUFSLeavesSliderUnchanged() {
        XCTAssertEqual(Loudness.effectiveVolume(slider: 0.8, integratedLUFS: nil), 0.8)
        XCTAssertEqual(Loudness.effectiveVolume(slider: 0.8, integratedLUFS: .nan), 0.8)
        XCTAssertEqual(Loudness.effectiveVolume(slider: 0.8, integratedLUFS: .infinity), 0.8)
    }

    func testSliderIsClamped() {
        XCTAssertEqual(Loudness.effectiveVolume(slider: -0.2, integratedLUFS: nil), 0)
        XCTAssertEqual(Loudness.effectiveVolume(slider: 1.4, integratedLUFS: nil), 1)
    }

    func testLouderThanTargetIsAttenuated() {
        let gain = pow(10.0, (-16.0 - 0.0) / 20.0)
        XCTAssertEqual(Loudness.effectiveVolume(slider: 1, integratedLUFS: 0), gain, accuracy: 1e-12)
        XCTAssertEqual(Loudness.effectiveVolume(slider: 0.5, integratedLUFS: 0), 0.5 * gain, accuracy: 1e-12)
    }

    func testQuieterThanTargetIsNotBoosted() {
        XCTAssertEqual(Loudness.effectiveVolume(slider: 1, integratedLUFS: -20), 1)
        XCTAssertEqual(Loudness.effectiveVolume(slider: 0.4, integratedLUFS: -24), 0.4)
    }

    func testTargetMatchesUnityGain() {
        XCTAssertEqual(Loudness.effectiveVolume(slider: 1, integratedLUFS: -16), 1)
    }

    func testSilenceAndShortSignalsAreUnmeasurable() {
        let silence = [Float](repeating: 0, count: Loudness.sampleRate * 2)
        XCTAssertNil(Loudness.integratedLUFS(channels: [silence, silence]))
        let short = sine(amplitude: 1, seconds: 0.2)
        XCTAssertNil(Loudness.integratedLUFS(channels: [short, short]))
    }

    func testStereoSineMatchesReferenceLoudness() {
        let full = sine(amplitude: 1, seconds: 3)
        let measured = Loudness.integratedLUFS(channels: [full, full])
        XCTAssertNotNil(measured)
        XCTAssertEqual(measured!, 0.006693296066717758, accuracy: 0.05)

        let quiet = sine(amplitude: 0.1, seconds: 3)
        let quietLUFS = Loudness.integratedLUFS(channels: [quiet, quiet])
        XCTAssertNotNil(quietLUFS)
        XCTAssertEqual(quietLUFS!, -19.993306703933314, accuracy: 0.05)
        XCTAssertEqual(measured! - quietLUFS!, 20, accuracy: 0.05)
    }

    func testMonoSineIsThreeLUQuieterThanStereoDuplicate() {
        let tone = sine(amplitude: 1, seconds: 3)
        let mono = Loudness.integratedLUFS(channels: [tone])
        let stereo = Loudness.integratedLUFS(channels: [tone, tone])
        XCTAssertEqual(mono!, -3.0036066605730944, accuracy: 0.05)
        XCTAssertEqual(stereo! - mono!, 3.01, accuracy: 0.05)
    }

    private func sine(amplitude: Float, seconds: Double, frequency: Double = 1000) -> [Float] {
        let count = Int(Double(Loudness.sampleRate) * seconds)
        let step = 2 * Double.pi * frequency / Double(Loudness.sampleRate)
        return (0..<count).map { index in
            Float(Double(amplitude) * sin(step * Double(index)))
        }
    }
}
