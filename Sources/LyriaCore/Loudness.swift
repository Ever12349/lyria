import Foundation

/// Track loudness rules and an ITU-R BS.1770-4 integrated-loudness meter at 48 kHz.
public enum Loudness {
    /// AES TD1008 track-normalized music target.
    public static let targetLUFS = -16.0
    public static let sampleRate = 48_000
    /// 400 ms blocks.
    public static let blockSamples = 19_200
    /// 75% overlap, 100 ms hop.
    public static let hopSamples = 4_800

    /// Attenuation only. Nil or non-finite LUFS leaves the slider unchanged (gain 1).
    public static func effectiveVolume(slider: Double, integratedLUFS: Double?) -> Double {
        let level = min(max(slider, 0), 1)
        guard let integratedLUFS, integratedLUFS.isFinite else { return level }
        let gain = min(1, pow(10, (targetLUFS - integratedLUFS) / 20))
        return min(max(level * gain, 0), 1)
    }

    /// Incremental BS.1770-4 meter for 48 kHz mono or stereo Float PCM.
    public struct Meter: Sendable {
        private var leftovers: [[Double]]
        private var shelving: [Biquad]
        private var highpass: [Biquad]
        private var weights: [Double]
        private var absoluteGatedZ: [Double] = []

        public init(channelCount: Int) {
            let count = max(channelCount, 1)
            leftovers = Array(repeating: [], count: count)
            shelving = Array(repeating: Biquad.preFilter, count: count)
            highpass = Array(repeating: Biquad.highPass, count: count)
            weights = (0..<count).map { index in
                index < 3 ? 1.0 : 1.41
            }
        }

        public mutating func append(channels: [[Float]]) {
            guard !channels.isEmpty else { return }
            let count = min(channels.count, leftovers.count)
            let frames = channels[0].count
            guard frames > 0, channels.prefix(count).allSatisfy({ $0.count == frames }) else { return }
            for frame in 0..<frames {
                for channel in 0..<count {
                    let filtered = highpass[channel].process(shelving[channel].process(Double(channels[channel][frame])))
                    leftovers[channel].append(filtered)
                }
            }
            while leftovers[0].count >= Loudness.blockSamples {
                var z = 0.0
                for channel in 0..<count {
                    let block = leftovers[channel].prefix(Loudness.blockSamples)
                    var sum = 0.0
                    for sample in block {
                        sum += sample * sample
                    }
                    z += weights[channel] * sum / Double(Loudness.blockSamples)
                }
                if Self.loudness(z) > -70 {
                    absoluteGatedZ.append(z)
                }
                for channel in 0..<count {
                    leftovers[channel].removeFirst(Loudness.hopSamples)
                }
            }
        }

        public mutating func finish() -> Double? {
            Self.gatedLoudness(absoluteGatedZ)
        }

        private static func loudness(_ z: Double) -> Double {
            guard z > 0 else { return -Double.infinity }
            return -0.691 + 10 * log10(z)
        }

        private static func gatedLoudness(_ blocks: [Double]) -> Double? {
            guard !blocks.isEmpty else { return nil }
            let absolute = blocks.reduce(0, +) / Double(blocks.count)
            let relative = loudness(absolute) - 10
            let kept = blocks.filter { loudness($0) > relative }
            guard !kept.isEmpty else { return nil }
            return loudness(kept.reduce(0, +) / Double(kept.count))
        }
    }

    /// Convenience for already-buffered 48 kHz PCM. Returns nil when the file is too short or every block gates out.
    public static func integratedLUFS(channels: [[Float]]) -> Double? {
        var meter = Meter(channelCount: channels.count)
        meter.append(channels: channels)
        return meter.finish()
    }
}

/// ITU-R BS.1770-4 coefficients for 48 kHz.
private struct Biquad: Sendable {
    var b0, b1, b2, a1, a2: Double
    var x1 = 0.0
    var x2 = 0.0
    var y1 = 0.0
    var y2 = 0.0

    static let preFilter = Biquad(
        b0: 1.53512485958697,
        b1: -2.69169618940638,
        b2: 1.19839281085285,
        a1: -1.69065929318241,
        a2: 0.73248077421585
    )

    static let highPass = Biquad(
        b0: 1.0,
        b1: -2.0,
        b2: 1.0,
        a1: -1.99004745483398,
        a2: 0.99007225036621
    )

    mutating func process(_ x: Double) -> Double {
        let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1
        x1 = x
        y2 = y1
        y1 = y
        return y
    }
}
