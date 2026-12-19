import Foundation

struct Levels {
  var bass: Float = 0, snare: Float = 0, hat: Float = 0, drop: Float = 0, energy: Float = 0
}

// Cascaded low/high pass biquads isolate the percussive bands before transient tracking.
private struct Filter {
  var b0: Float = 0, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
  var x: Float = 0, y: Float = 0
  init(_ freq: Double, _ rate: Double, _ high: Bool = false) {
    let w = 2 * Double.pi * min(freq / rate, 0.455)
    let c = cos(w)
    let a = sin(w) / sqrt(2)
    b0 = Float((1 + (high ? c : -c)) / (2 * (1 + a)))
    b1 = (high ? -2 : 2) * b0
    b2 = b0
    a1 = Float(-2 * c / (1 + a))
    a2 = Float((1 - a) / (1 + a))
  }
  mutating func process(_ sample: Float) -> Float {
    let out = b0 * sample + x
    x = b1 * sample - a1 * out + y
    y = b2 * sample - a2 * out
    return out
  }
}
private struct Envelope {
  var fast: Float = 0, slow: Float = 0, peak: Float = 0, out: Float = 0, hold: Float = 0
  mutating func update(_ rms: Float, _ dt: Float, _ release: Float, _ floor: Float, _ body: Float)
    -> Float
  {
    fast += (rms - fast) * (rms > fast ? 0.72 : 0.21)
    slow += (fast - slow) * (1 - exp(-dt / 0.18))
    peak = max(fast, peak * exp(-dt / 3.5))
    let scale = max(peak * 0.68, floor)
    let level = min(1, fast / scale)
    let rise = max(0, fast - 1.42 * slow) / scale
    out *= exp(-dt / release)
    hold -= dt
    if rise > 0.17 && hold <= 0 && fast > floor * 0.08 {
      out = max(out, min(1, rise * 1.52))
      hold = 0.07
    }
    out = max(out, body * level)
    return out
  }
}
final class Analyzer {
  private var low = Filter(138, 48000), rumble = Filter(28, 48000, true)
  private var mid = Filter(2900, 48000), body = Filter(205, 48000, true),
    hi = Filter(6500, 48000, true)
  private var thump = Envelope(), hit = Envelope(), tick = Envelope()
  private var power = SIMD4<Float>.zero, count = 0, rate: Double = 0
  private var env = Levels(), peak: Float = 0, quiet: Float = 0, loud: Float = 0,
    cooldown: Float = 0
  private var armed = false
  private let lock = NSLock()
  func snapshot() -> Levels {
    lock.lock()
    defer { lock.unlock() }
    return env
  }
  func feed(_ mono: UnsafeBufferPointer<Float>, rate: Double, gain: Float) {
    guard rate > 8000, rate <= 768000, gain.isFinite else { return }
    lock.lock()
    defer { lock.unlock() }
    if self.rate != rate {
      self.rate = rate
      count = 0
      power = .zero
      low = Filter(138, rate)
      rumble = Filter(28, rate, true)
      mid = Filter(2900, rate)
      body = Filter(205, rate, true)
      hi = Filter(6500, rate, true)
    }
    let block = Int(rate * 0.01)
    for value in mono {
      let v = value.isFinite ? value * gain : 0
      let b = low.process(rumble.process(v))
      let m = mid.process(body.process(v))
      let h = hi.process(v)
      let data = SIMD4<Float>(b, m, h, v)
      power += data * data
      count += 1
      if count == block {
        let rms = (power / Float(block)).squareRoot()
        power = .zero
        count = 0
        advance(rms)
      }
    }
  }
  private func advance(_ x: SIMD4<Float>) {
    let dt: Float = 0.01
    env.bass = thump.update(x.x, dt, 0.145, 0.07, 0.34)
    env.snare = hit.update(max(0, x.y - x.x * 0.26 - x.z * 0.24), dt, 0.082, 0.052, 0)
    env.hat = tick.update(max(0, x.z - x.y * 0.08), dt, 0.075, 0.023, 0)
    peak = max(x.w, peak * 0.998)
    let level = min(1, x.w / max(0.06, peak * 0.56))
    env.energy += (level - env.energy) * (level > env.energy ? 0.18 : 0.023)
    env.drop = max(0, env.drop - dt / 1.6)
    cooldown -= dt
    if env.energy > 0.29 { loud = min(3, loud + dt) }
    if env.energy < 0.18 {
      quiet += dt
      if quiet > 1.0 && loud > 1.35 && cooldown <= 0 { armed = true }
      if quiet > 12 {
        loud = 0
        armed = false
      }
    } else if env.energy > 0.31 {
      quiet = 0
    }
    if armed && env.bass > 0.52 && level > 0.62 && x.x > 0.019 {
      env.drop = 1
      armed = false
      loud = 0
      quiet = 0
      cooldown = 7
    }
    if armed && env.energy > 0.34 && env.bass < 0.2 { armed = false }
  }
}
