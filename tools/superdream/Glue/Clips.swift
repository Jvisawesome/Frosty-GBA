// The animations that come inside a model the player imports: sampled once into one matrix per joint and
// frame, and played at the moments of superdream's battle. Anything a model lacks is filled in by BodyMotion.
import Foundation
import simd

enum Clips {
  typealias V = SIMD3<Float>
  typealias Matrix = simd_float4x4
  enum Kind: Int, CaseIterable { case idle, attack, special, hit, faint, run }
  static let file = "clips.bin", rate: Float = 30, magic: UInt32 = 0x3150_4c43   // "CLP1"

  /// Which of the animations to use, by the names that games and tools give them.
  static func choose(_ names: [String]) -> [Kind: Int] {
    let words: [(Kind, [String])] = [
      (.faint, ["ba41", "down", "faint", "die", "death", "dead", "lose"]),
      (.hit, ["ba30", "damage", "hurt", "flinch", "gethit", "hitreact"]),
      (.special, ["ba21", "tokusyu", "rangeattack", "range", "special", "cast", "shoot", "spell", "beam"]),
      (.attack, ["ba20", "buturi", "attack", "physical", "bite", "punch", "kick", "slash", "strike"]),
      (.run, ["ba02", "run", "walk", "fi20", "fi21", "dash"]),
      (.idle, ["ba10_waita", "battlewait", "defaultwait", "ba10", "idle", "wait", "stand", "fi01", "breath", "loop"]),
    ]
    let keys = names.map { $0.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "_" } }
    var out = [Kind: Int]()
    for (kind, list) in words {
      search: for word in list {
        for (i, key) in keys.enumerated() where key.contains(word) && !out.values.contains(i) {
          if kind != .special, key.contains("range"), word == "attack" { continue }
          if key.contains("start") || key.contains("end"), keys.contains(where: { $0 != key && $0.contains(word) }) { continue }
          out[kind] = i
          break search
        }
      }
    }
    if out.isEmpty, names.count == 1 { out[.idle] = 0 }
    return out
  }

  /// Everything the battles will play, for joints that know their node. Nil without any animation of use.
  static func sample(_ input: GLB.Input, _ joints: [GLB.Joint], center: V, scale: Float) throws -> Data? {
    let doc = input.doc
    guard let animations = doc.animations, !animations.isEmpty, joints.contains(where: { $0.node >= 0 }) else { return nil }
    let chosen = choose(animations.map { $0.name ?? "" })
    guard !chosen.isEmpty else { return nil }
    var builder = GLB.Builder(input: input)
    let scene = try GLB.get(doc.scenes, doc.scene ?? 0, "scene")
    for node in scene.nodes ?? [] { try builder.visit(node, parent: -1, transform: matrix_identity_float4x4, depth: 0) }
    let still = joints.map { j in j.node >= 0 ? (builder.world[j.node] ?? matrix_identity_float4x4).inverse : matrix_identity_float4x4 }
    guard still.allSatisfy({ m in (0..<4).allSatisfy { c in (0..<4).allSatisfy { m[c][$0].isFinite } } }) else { return nil }

    struct Track { let path: String, times: [Float], values: [Float], width: Int, step: Bool }
    var body = Data(), heads = [UInt32]()
    for kind in Kind.allCases {
      guard let index = chosen[kind] else { continue }
      let clip = animations[index]
      var tracks = [Int: [Track]](), end: Float = 0
      for channel in clip.channels {
        guard let node = channel.target.node, let path = channel.target.path, ["translation", "rotation", "scale"].contains(path),
          clip.samplers.indices.contains(channel.sampler) else { continue }
        let s = clip.samplers[channel.sampler], width = path == "rotation" ? 4 : 3
        let input = try GLB.get(doc.accessors, s.input, "animation times"), output = try GLB.get(doc.accessors, s.output, "animation values")
        guard input.type == "SCALAR", output.type == "VEC\(width)", input.count <= 20000 else { continue }
        let times = try builder.values(input, width: 1)
        var values = try builder.values(output, width: width)
        if s.interpolation == "CUBICSPLINE", output.count == 3 * input.count {   // the keys without their tangents
          values = (0..<input.count).flatMap { k in values[(3 * k + 1) * width..<(3 * k + 2) * width] }
        }
        guard !times.isEmpty, values.count == times.count * width else { continue }
        end = max(end, times.last!)
        tracks[node, default: []].append(Track(path: path, times: times, values: values, width: width, step: s.interpolation == "STEP"))
      }
      guard end > 0.05, !tracks.isEmpty else { continue }
      let frames = min(Int((end * rate).rounded()), kind == .idle ? 300 : 150) + 1
      // The blow itself does the travelling. Only the lead joint's own way over the ground is taken out.
      let lead = joints.firstIndex { j in
        var at = j.node
        while at >= 0 { if tracks[at]?.contains(where: { $0.path == "translation" }) == true { return true }; at = builder.parents[at] ?? -1 }
        return false
      }
      heads += [UInt32(kind.rawValue), UInt32(frames)]
      for f in 0..<frames {
        let t = min(end, Float(f) / rate)
        var world = [Int: Matrix]()
        for i in builder.order {
          let node = doc.nodes[i]
          var local: Matrix
          if let moving = tracks[i] {
            var p = node.translation ?? [0, 0, 0], q = node.rotation ?? [0, 0, 0, 1], s = node.scale ?? [1, 1, 1]
            for track in moving {
              let v = Self.value(track.times, track.values, track.width, t, track.step)
              switch track.path { case "translation": p = v; case "rotation": q = v; default: s = v }
            }
            var turn = simd_quatf(ix: q[0], iy: q[1], iz: q[2], r: q[3])
            turn = turn.length > 1e-6 ? turn.normalized : simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
            local = Matrix(turn)
            for a in 0..<3 { local[a] *= s[a] }
            local[3] = SIMD4(p[0], p[1], p[2], 1)
          } else { local = try builder.transform(node) }
          let parent = builder.parents[i] ?? -1
          world[i] = parent < 0 ? local : world[parent]! * local
        }
        var drift = V.zero
        if kind == .attack || kind == .special || kind == .run, let lead, let m = world[joints[lead].node] {
          drift = V(m[3].x - joints[lead].point.x, 0, m[3].z - joints[lead].point.z)
        }
        for (i, joint) in joints.enumerated() {
          var m = matrix_identity_float4x4
          if joint.node >= 0, let w = world[joint.node] { m = w * still[i] }
          // From the file's space into the space the mesh was written in.
          let c = m * SIMD4(center, 1)
          let move = (V(c.x, c.y, c.z) - center - drift) * scale
          for v in [m[0], m[1], m[2], SIMD4(move, 1)] {
            for a in 0..<3 {
              let x = v[a]
              guard x.isFinite, abs(x) < 1e4 else { return nil }
              withUnsafeBytes(of: x) { body.append(contentsOf: $0) }
            }
          }
        }
      }
    }
    guard !heads.isEmpty else { return nil }
    var out = Data()
    for word in [magic, UInt32(joints.count), UInt32(heads.count / 2)] + heads { withUnsafeBytes(of: word.littleEndian) { out.append(contentsOf: $0) } }
    return out + body
  }

  private static func value(_ times: [Float], _ values: [Float], _ width: Int, _ t: Float, _ step: Bool) -> [Float] {
    var low = 0, high = times.count - 1
    if t <= times[0] { return Array(values[0..<width]) }
    if t >= times[high] { return Array(values[high * width..<(high + 1) * width]) }
    while high - low > 1 { let m = (low + high) / 2; if times[m] <= t { low = m } else { high = m } }
    let a = Array(values[low * width..<(low + 1) * width]), b = Array(values[high * width..<(high + 1) * width])
    if step { return a }
    let u = (t - times[low]) / max(1e-6, times[high] - times[low])
    if width == 4 {
      let p = simd_quatf(ix: a[0], iy: a[1], iz: a[2], r: a[3]), q = simd_quatf(ix: b[0], iy: b[1], iz: b[2], r: b[3])
      let m = simd_slerp(p.normalized, q.normalized, u)
      return [m.imag.x, m.imag.y, m.imag.z, m.real]
    }
    return (0..<width).map { a[$0] + (b[$0] - a[$0]) * u }
  }
}

/// Plays a model's own animations in battle.
final class ClipMotion {
  typealias Matrix = simd_float4x4
  private struct Clip { let start: Int, frames: Int, strike: Int }
  private let data: Data, count: Int
  private var clips = [Clips.Kind: Clip]()
  private let body: BodyMotion

  init?(_ data: Data, _ joints: [RescueJoint], _ body: BodyMotion) {
    func word(_ i: Int) -> Int { Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self) }) }
    guard data.count > 12, word(0) == Int(Clips.magic), word(1) == joints.count, (1...6).contains(word(2)) else { return nil }
    self.data = data
    self.body = body
    count = joints.count
    let n = word(2)
    guard data.count > 12 + 8 * n else { return nil }
    var at = 12 + 8 * n
    for k in 0..<n {
      guard let kind = Clips.Kind(rawValue: word(3 + 2 * k)) else { return nil }
      let frames = word(4 + 2 * k), bytes = frames * count * 48
      guard frames > 1, frames < 1000, at + bytes <= data.count else { return nil }
      clips[kind] = Clip(start: at, frames: frames, strike: 0)
      at += bytes
    }
    guard at == data.count else { return nil }
    // The blow of an attack is where the body reaches furthest forward.
    for kind in [Clips.Kind.attack, .special] {
      guard let c = clips[kind] else { continue }
      var best = 0, most = -Float.infinity
      for f in 0..<c.frames {
        let bones = frame(c, Float(f))
        var reach = -Float.infinity
        for (i, j) in joints.enumerated() { let p = bones[i] * SIMD4(j.pivot, 1); reach = max(reach, p.z) }
        if reach > most + 0.01 { (best, most) = (f, reach) }
      }
      if best < 3 || best > c.frames - 3 { best = c.frames * 2 / 5 }
      clips[kind] = Clip(start: c.start, frames: c.frames, strike: best)
    }
  }

  private func frame(_ c: Clip, _ at: Float, loop: Bool = false) -> [Matrix] {
    let last = c.frames - 1
    var x = at
    if loop { x = x.truncatingRemainder(dividingBy: Float(last)); if x < 0 { x += Float(last) } }
    x = max(0, min(Float(last), x))
    let a = Int(x), b = min(last, a + 1), u = x - Float(a)
    return data.withUnsafeBytes { raw in
      (0..<count).map { i in
        func read(_ f: Int) -> Matrix {
          let p = c.start + (f * count + i) * 48
          func col(_ k: Int, _ w: Float) -> SIMD4<Float> {
            SIMD4(raw.loadUnaligned(fromByteOffset: p + 12 * k, as: Float.self), raw.loadUnaligned(fromByteOffset: p + 12 * k + 4, as: Float.self),
                  raw.loadUnaligned(fromByteOffset: p + 12 * k + 8, as: Float.self), w)
          }
          return Matrix(columns: (col(0, 0), col(1, 0), col(2, 0), col(3, 1)))
        }
        return u < 0.01 ? read(a) : mix(read(a), read(b), u)
      }
    }
  }
  private func mix(_ a: Matrix, _ b: Matrix, _ u: Float) -> Matrix {
    Matrix(columns: (a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u, a[2] + (b[2] - a[2]) * u, a[3] + (b[3] - a[3]) * u))
  }
  private func mix(_ a: [Matrix], _ b: [Matrix], _ u: Float) -> [Matrix] {
    if u < 0.002 { return a }
    if u > 0.998 { return b }
    return zip(a, b).map { mix($0, $1, u) }
  }

  func palette(_ event: Encounter, side: Float) -> [Matrix] {
    // Two ticks to a frame of the animation.
    let t = Float(event.tick % 360000) / 2 + (side > 0 ? 0 : 23)
    let rest = clips[.idle].map { frame($0, t, loop: true) }
    guard let beat = event.shot else { return rest ?? body.palette(event, side: side) }
    var now = rest ?? body.palette(event, side: side)
    let age = beat.performanceAge, impact = beat.impact
    if beat.side == side {
      let near = !(beat.ranged || beat.status || beat.targetsSelf)
      if near, let run = clips[.run] { now = mix(now, frame(run, t * 1.2, loop: true), beat.gallop) }
      guard let c = (near ? clips[.attack] ?? clips[.special] : clips[.special] ?? clips[.attack]) else {
        // No attack of its own: lend it ours while it lasts.
        return mix(now, body.palette(event, side: side), smooth(age, 20, 50) * (1 - beat.resolve))
      }
      let blow: Float = near ? 168 : 98
      let since = near && impact >= 0 ? impact : min(age - blow, near ? 0 : .infinity)
      let at = Float(c.strike) + since / 2
      let w = smooth(at, 0, 8) * (1 - smooth(at, Float(c.frames) - 12, Float(c.frames) - 1)) * (beat.missed ? 1 - beat.resolve : 1)
      return mix(now, frame(c, at), w)
    }
    guard impact >= 0, !beat.status else { return now }
    if let hit = clips[.hit] {
      now = mix(now, frame(hit, impact / 2 + 2), smooth(impact, 0, 3) * (1 - smooth(impact / 2, Float(hit.frames) - 12, Float(hit.frames) - 2)))
    } else { now = mix(now, body.palette(event, side: side), 1 - smooth(impact, 24, 38)) }
    if beat.knockout {
      if let faint = clips[.faint] { now = mix(now, frame(faint, (impact - 8) * 0.75), smooth(impact, 6, 16)) }
      else { now = mix(now, body.palette(event, side: side), smooth(impact, 6, 20)) }
    }
    return now
  }
}
