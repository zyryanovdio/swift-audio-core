import XCTest

@testable import AudioCore

final class AnalyzerTests: XCTestCase {
  func testBandSeparation() {
    for rate in [44100, 48000, 96000] {
      for (band, frequency) in [60.0, 700, 10500].enumerated() {
        let analyzer = Analyzer()
        var peak = SIMD3<Float>.zero
        let phase = 2 * Double.pi * frequency / Double(rate)
        for k in 0..<30 {
          let start = k * (rate / 100)
          let sound = (0..<(rate / 100)).map { Float(0.25 * sin(phase * Double(start + $0))) }
          sound.withUnsafeBufferPointer { analyzer.feed($0, rate: Double(rate), gain: 1) }
          let r = analyzer.snapshot()
          peak = pointwiseMax(peak, SIMD3(r.bass, r.snare, r.hat))
          XCTAssertEqual(r.drop, 0)
        }
        XCTAssertGreaterThan(peak[band], 0.5)
        XCTAssertEqual(peak[band], peak.max())
      }
    }
  }
  func testRateChangeResetsPartialBlock() {
    let analyzer = Analyzer()
    [Float](repeating: 0, count: 900).withUnsafeBufferPointer {
      analyzer.feed($0, rate: 96000, gain: 1)
    }
    [Float](repeating: 0.25, count: 480).withUnsafeBufferPointer {
      analyzer.feed($0, rate: 48000, gain: 1)
    }
    XCTAssertGreaterThan(analyzer.snapshot().energy, 0)
  }
}
