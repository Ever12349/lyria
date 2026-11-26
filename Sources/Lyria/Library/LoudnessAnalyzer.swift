import AVFoundation
import Foundation
import LyriaCore

enum LoudnessMeasureResult: Sendable {
    case measured(Double?)
    case cancelled
}

enum LoudnessAnalyzer {
    /// Decodes a file to 48 kHz PCM and measures integrated loudness. Failure is `measured(nil)`.
    static func measure(path: String, isCancelled: () -> Bool = { false }) -> LoudnessMeasureResult {
        let url = URL(fileURLWithPath: path)
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .audio).first else {
            return .measured(nil)
        }
        let channelCount = min(max(Self.channelCount(of: track), 1), 2)
        guard let reader = try? AVAssetReader(asset: asset) else {
            return .measured(nil)
        }
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: Loudness.sampleRate,
            AVNumberOfChannelsKey: channelCount,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return .measured(nil) }
        reader.add(output)
        guard reader.startReading() else { return .measured(nil) }

        var meter = Loudness.Meter(channelCount: channelCount)
        while let sampleBuffer = output.copyNextSampleBuffer() {
            if isCancelled() { return .cancelled }
            guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            let frameBytes = channelCount * MemoryLayout<Float>.size
            guard length >= frameBytes else { continue }
            var data = Data(count: length)
            let copied = data.withUnsafeMutableBytes { destination -> OSStatus in
                guard let base = destination.baseAddress else { return kCMBlockBufferBadCustomBlockSourceErr }
                return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: base)
            }
            guard copied == kCMBlockBufferNoErr else { continue }
            let frames = length / frameBytes
            var channels = Array(repeating: [Float](repeating: 0, count: frames), count: channelCount)
            data.withUnsafeBytes { raw in
                let samples = raw.bindMemory(to: Float.self)
                for frame in 0..<frames {
                    for channel in 0..<channelCount {
                        channels[channel][frame] = samples[frame * channelCount + channel]
                    }
                }
            }
            meter.append(channels: channels)
        }
        if isCancelled() { return .cancelled }
        if reader.status == .failed { return .measured(nil) }
        return .measured(meter.finish())
    }

    private static func channelCount(of track: AVAssetTrack) -> Int {
        for format in track.formatDescriptions {
            let description = format as! CMAudioFormatDescription
            if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description) {
                let count = Int(asbd.pointee.mChannelsPerFrame)
                if count > 0 { return count }
            }
        }
        return 2
    }
}
