import AVFoundation
import Accelerate

enum Waveform {
    /// Per-bucket max |sample| across all channels, normalized by the global peak (linear, 0...1).
    /// Streams fixed 64k-frame chunks (bounded RAM); throws CancellationError when the task is cancelled.
    static func peaks(_ url: URL, count: Int) throws -> [Float] {
        guard count > 0 else { return [] }
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        let total = file.length, chans = Int(file.processingFormat.channelCount)
        var out = [Float](repeating: 0, count: count)
        guard total > 0, chans > 0 else { return out }
        let cap: AVAudioFrameCount = 1 << 16
        guard let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: cap) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let n64 = Int64(count)
        var pos: Int64 = 0
        while pos < total {
            try Task.checkCancellation()
            do {
                try file.read(into: buf, frameCount: AVAudioFrameCount(min(Int64(cap), total - pos)))
            } catch {
                if pos == 0 { throw error }
                break // damaged tail: keep what was decoded
            }
            let n = Int(buf.frameLength)
            guard n > 0, let data = buf.floatChannelData else { break }
            var i = 0
            while i < n {
                let b = Int(min(n64 - 1, (pos + Int64(i)) * n64 / total))
                let bucketEnd = ((Int64(b) + 1) * total + n64 - 1) / n64 - pos
                let end = b == count - 1 ? n : max(i + 1, Int(min(Int64(n), bucketEnd)))
                for ch in 0..<chans {
                    var m: Float = 0
                    vDSP_maxmgv(data[ch] + i, 1, &m, vDSP_Length(end - i))
                    if m.isFinite, m > out[b] { out[b] = m }
                }
                i = end
            }
            pos += Int64(n)
        }
        guard let top = out.max(), top > 0 else { return out }
        return out.map { min(1, $0 / top) }
    }
}
