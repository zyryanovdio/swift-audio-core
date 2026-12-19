import AVFoundation
import XCTest
@testable import AudioCore

@MainActor private final class Output: OutputRouteBackend {
    var running = true
    var currentOutputID: UInt32? = 1
    var rejected: Set<UInt32> = []
    func stopOutput() { running = false }
    func setOutput(_ id: UInt32) throws { currentOutputID = id }
    func startOutput() throws {
        if let id = currentOutputID, rejected.contains(id) { throw AudioFailure.engineStartFailed }
        running = true
    }
}

final class AudioTests: XCTestCase {
    @MainActor func testRecovery() async throws {
        let output = Output()
        output.rejected = [2]
        XCTAssertThrowsError(try OutputRouteTransaction.select(2, decksPlaying: false, using: output)) {
            XCTAssertTrue($0 is OutputRouteFailure)
            XCTAssertNil(($0 as? OutputRouteFailure)?.recovery)
        }
        XCTAssertEqual(output.currentOutputID, 1)
        XCTAssertTrue(output.running)
        output.rejected.insert(1)
        XCTAssertThrowsError(try OutputRouteTransaction.select(2, decksPlaying: false, using: output)) {
            XCTAssertNotNil(($0 as? OutputRouteFailure)?.recovery)
        }
        XCTAssertFalse(output.running)
    }

    @MainActor func testSwitchAndPlaybackGuard() async throws {
        let output = Output()
        XCTAssertThrowsError(try OutputRouteTransaction.select(2, decksPlaying: true, using: output))
        XCTAssertEqual(output.currentOutputID, 1)
        try OutputRouteTransaction.select(2, decksPlaying: false, using: output)
        XCTAssertEqual(output.currentOutputID, 2)
        XCTAssertTrue(output.running)
    }

    func testPeaksAcrossChunkBoundary() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2))
        do {
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 131072))
            buffer.frameLength = buffer.frameCapacity
            let data = try XCTUnwrap(buffer.floatChannelData)
            for channel in 0..<2 {
                data[channel].update(repeating: 0, count: Int(buffer.frameLength))
            }
            data[0][65535] = 0.25
            data[1][65536] = -0.5
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            try file.write(from: buffer)
        }
        XCTAssertEqual(try Waveform.peaks(url, count: 4), [0, 0.5, 1, 0])
        XCTAssertEqual(try Waveform.peaks(url, count: 0), [])
    }
}
