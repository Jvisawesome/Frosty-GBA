import simd

// Substitute stitches a stand-in out of the user's own strength and hides
// behind it. Counter catches three blows on a spring-backed shield, winds
// tighter with each one, and gives the whole load back at once.
private struct Bulwark {
  let age, h, side, arrival: Float
  let missed, knockout: Bool

  init(_ beat: BattleBeat) {
    age = beat.status ? beat.age * (215 / beat.statusDuration) : beat.performanceAge
    side = beat.side
    missed = beat.missed
    h = missed || beat.status ? -1 : beat.impact
    knockout = beat.knockout && h >= 0
    let loaded = smooth(age, 52, 130) * (1 - smooth(age, 214, 248))
    arrival = 4 + (4 * (1 - loaded)).rounded()
  }
  var clock: MoveTimeline { MoveTimeline(age: age, hit: h) }
  var strike: Float { h - arrival }
  var rush: Float { smooth(h, 0, arrival) }
  var unwind: Float { 1 - smooth(age, 214, 252) }
  func arc(_ t: Float, _ a: Float, _ b: Float) -> Float { MoveSculpt.arc(t, a, b) }

  // MARK: Substitute

  static let puff: Float = 58
  // Strain, vanish into the smoke, then shelter behind the doll until its
  // stuffing turns back into light.
  var shelter: Pose {
    let t = age
    let strain = clock.envelope(.announce, 6, 34, 46, 58)
    let shake = strain * sin(t * 1.17)
    let hop = arc(t, 54, 78)
    let hide = smooth(t, 54, 76) * (1 - smooth(t, 184, 206))
    let squat = clock.envelope(.announce, 76, 82, 86, 98)
    let peek = clock.envelope(.announce, 104, 118, 134, 148)
    let start = arc(t, 126, 138)
    let home = arc(t, 184, 206)
    let pride = clock.envelope(.announce, 200, 206, 208, 214)
    var p = Pose(position: .zero, yaw: 0)
    p.position.y = -0.52 * hide + 0.08 * strain
    p.position.x = side * (0.016 * shake + 0.17 * peek * hide - 0.20 * hide)
    p.yaw = side * (0.035 * shake - 0.24 * peek)
    p.tilt = 0.22 * strain - 0.20 * hop + 0.09 * hide * (1 - peek) - 0.10 * home
    p.action.x = 0.22 * strain + 0.23 * squat + 0.15 * hide * (1 - peek) + 0.08 * pride
    p.action.y = 0.55 * strain + 0.4 * hop
    p.action.z = side * 0.14 * peek
    p.lift = max(MoveSculpt.footing(p), 0.30 * hop + 0.19 * home + 0.035 * start)
    p.flash = 0.24 * strain * (0.6 + 0.4 * sin(t * 0.42)) + 0.62 * clock.envelope(.announce, 47, 57, 60, 74)
      + 0.24 * clock.envelope(.announce, 186, 196, 199, 213)
    return p
  }

  struct Doll { var lift, squash, sway, nod, wave, scale: Float }
  var doll: Doll {
    let t = age
    let drop = 1.18 * (1 - powf(min(1, max(0, (t - 60) / 15)), 2))
    let hop = 0.27 * arc(t, 81, 99) + 0.09 * arc(t, 103, 113)
    let press = clock.envelope(.announce, 74, 76, 78, 84) + 0.62 * clock.envelope(.announce, 98, 100, 101, 107)
      + 0.25 * clock.envelope(.announce, 112, 114, 115, 120)
    let stretch = arc(t, 62, 76) + 0.5 * arc(t, 81, 99)
    let settle = t > 112 ? expf(-(t - 112) / 24) : 0
    let pop = clock.envelope(.announce, 172, 180, 181, 188)
    return Doll(lift: drop + hop, squash: 0.36 * press - 0.12 * stretch + 0.17 * pop,
      sway: 0.17 * settle * sin((t - 112) * 0.24) + 0.028 * sin(t * 0.078) * smooth(t, 114, 140),
      nod: 0.19 * clock.envelope(.announce, 126, 132, 136, 144),
      wave: smooth(t, 138, 148) * (1 - smooth(t, 166, 174)) * (0.5 + 0.5 * sin(t * 0.33)),
      scale: smooth(t, 59, 63) * (1 - smooth(t, 181, 189)))
  }

  // MARK: Counter

  static let blows: [Float] = [56, 88, 120]
  // 0 is a relaxed spring, 1 is coil-bound.
  var wound: Float {
    var x: Float = 0
    for b in Self.blows {
      x += 0.29 * smooth(age, b, b + 4)
      x += 0.10 * MoveSculpt.arc(age, b, b + 13)
    }
    x += 0.13 * smooth(age, 146, 172)
    return min(1.04, x) * unwind
  }
  var guardUp: Float {
    let up = smooth(age, 14, 42) * unwind
    return up + (1 - up) * smooth(h, 0, arrival - 1)
  }
  // Plate travel beyond its guard station, in tiles.
  var release: Float {
    guard h > 0 else { return 0 }
    return smooth(h, 0, arrival) + 0.10 * arc(strike, 0, 9)
  }

  func riposte() -> Pose {
    var p = Pose(position: .zero, yaw: 0)
    if missed {
      let pass = smooth(age, 63, 91)
      p.position.y = 1.20 * pass - 0.16 * arc(age, 18, 62)
      p.yaw = side * (-0.42 * smooth(age, 16, 54) + 0.80 * pass)
      p.tilt = 0.20 * arc(age, 14, 62) + 0.13 * arc(age, 63, 97)
      p.action.x = 0.21 * arc(age, 14, 62)
      p.lift = max(MoveSculpt.footing(p), 0.15 * arc(age, 63, 91))
      return p
    }
    let set = guardUp * (1 - rush) * unwind
    var jar: Float = 0
    for b in Self.blows { jar += smooth(age, b - 0.5, b + 2) * (1 - smooth(age, b + 3, b + 17)) }
    jar *= 1 - rush
    let tense = smooth(age, 140, 172) * unwind * (1 - rush)
    let quake = tense * sin(1.27 * (age + max(0, h)))
    p.position.y = -0.055 * set - 0.15 * wound * (1 - rush) - 0.075 * jar
    p.position.x = side * (0.07 * set + 0.010 * quake)
    p.yaw = side * (-0.40 * set - 0.22 * tense)
    p.tilt = 0.09 * set - 0.15 * jar + 0.13 * tense
    p.action.x = 0.13 * set + 0.12 * jar + 0.15 * tense + 0.014 * quake
    p.action.y = 0.3 * jar + 0.4 * tense
    p.action.z = side * (-0.05 * set)
    p.flash = 0.10 * jar
    if h > 0 {
      let home = smooth(h, arrival + 14, 35)
      let drive = rush * (1 - home)
      let kick = smooth(strike, 0, 2) * (1 - smooth(strike, 3, 10))
      let follow = smooth(strike, 0, 5) * (1 - home)
      p.position.y += 0.70 * drive - 0.13 * kick
      p.position.x += side * 0.12 * drive
      p.yaw += side * (0.38 * drive + 0.26 * follow)
      p.tilt += 0.21 * drive - 0.17 * kick
      p.action.x += 0.14 * kick
      p.action.y += 0.9 * drive
      p.action.z += side * 0.12 * drive
      p.lift += 0.11 * arc(h, 0, arrival) + 0.17 * arc(h, arrival + 14, 35)
    }
    p.lift = max(MoveSculpt.footing(p), p.lift)
    return p
  }

  func repaid() -> Pose {
    var p = Pose(position: .zero, yaw: 0)
    guard h >= 0 else { return p }
    // Folded over the plate for three ticks, then thrown clear.
    let fold = smooth(strike, 0, 2) * (1 - smooth(strike, 3, 7))
    let u = min(1, max(0, (strike - 2.5) / 13))
    let toss = 4 * u * (1 - u)
    let skid = smooth(strike, 15, 17) * (1 - smooth(strike, 18, 25))
    p.position.y = 0.10 * fold - 0.82 * u * (2 - u)
    p.position.x = side * 0.15 * toss
    p.tilt = 0.24 * fold - 0.46 * toss + 0.13 * skid
    p.yaw = side * (0.18 * fold - 0.43 * toss)
    p.action.x = 0.33 * fold + 0.25 * skid
    p.action.z = side * -0.31 * toss
    p.lift = 0.54 * toss + 0.10 * arc(strike, 15.5, 22)
    p.flash = 0.52 * fold
    if knockout {
      p.flash += smooth(h, 32, 61)
      p.lift += 0.57 * smooth(h, 33, 78)
      p.scale *= 1 - smooth(h, 50, 78)
    } else {
      let back = smooth(h, 27, 37)
      p.position *= 1 - back
      p.yaw *= 1 - back
      p.tilt *= 1 - back
      p.lift += 0.10 * arc(h, 27, 37)
    }
    p.lift = max(MoveSculpt.footing(p), p.lift)
    return p
  }
}

extension BattleBeat {
  func poseBulwark(_ p: inout Pose, forward: V2, casting: Bool) -> Bool {
    let q: Pose
    switch move.rawValue {
    case "substitute":
      guard casting && !missed else { return true }
      q = Bulwark(self).shelter
    case "counter":
      if missed && !casting { return true }
      q = casting ? Bulwark(self).riposte() : Bulwark(self).repaid()
    default: return false
    }
    p.position += forward * q.position.y + V2(0.6, 0.8) * (side * q.position.x)
    p.yaw += q.yaw
    p.tilt += q.tilt
    p.lift += q.lift
    p.scale *= q.scale
    p.action += q.action
    p.flash += q.flash
    return true
  }
}

// Keep a separate clock per active battler. The casting animation already
// has a full-size prop. Its smoke conceals the handoff to the smaller one
// that stays in front until the cartridge withdraws or breaks it.
struct Substitute {
  fileprivate final class Pattern {
    var face = BattleInk.V.zero
    var view = BattleInk.V.zero
    var vertices = [BattleInk.Vertex]()
  }
  fileprivate var pattern: Pattern?
  fileprivate var tick: Float = 0
  fileprivate var size: Float = 0
  fileprivate var flinch: Float = 0
  private var struck = false
  var visible: Bool { size > 0 }
  var inMotion: Bool { visible && (size < 1 || flinch > 0) }

  mutating func advance(_ live: BattleBattler, casting: BattleBeat?) {
    if live.absent || live.mon.hp == 0 || live.command == BattleReturn {
      self = Substitute()
      return
    }
    let up = live.substituteShown
    if !up && !visible { return }
    if up, !visible, let casting, casting.move == .substitute, Bulwark(casting).age < 186 {
      return
    }
    if up && pattern == nil { pattern = Pattern() }
    size = max(0, min(1, size + (up ? 0.1 : -0.125)))
    if size == 0 {
      self = Substitute()
      return
    }
    let blink = live.command == BattleHitAnimation
    flinch = blink && !struck ? 18 : max(0, flinch - 1)
    struck = blink
    tick = (tick + 1).truncatingRemainder(dividingBy: 180)
  }
}

extension BattleInk {
  // Cache only the unposed, lit cloth for the current view. Pressure from
  // a hit and the soft breathing squash scale about its planted feet.
  mutating func shelter(_ doll: Substitute, at mark: V2, forward axis: V2, eye: V) {
    guard let pattern = doll.pattern, doll.visible else { return }
    let front = V(axis.x, 0, axis.y)
    let near = V(-front.z, 0, front.x) * (front.z < 0 ? 1 : -1)
    let hit = sin(.pi * doll.flinch / 18)
    let post = V(mark.x, 0.012, mark.y) + front * (0.47 - 0.15 * hit) + near * 0.33
    let face = normalize(front * 0.80 + near * 0.62)
    let view = normalize(eye - post - V(0, 0.39, 0))
    if dot(pattern.view, view) < 0.993 || dot(pattern.face, face) < 0.999 {
      var shape = MoveSculpt(view)
      let neutral = Bulwark.Doll(lift: 0, squash: 0, sway: 0, nod: 0, wave: 0, scale: 1)
      plush(&shape, .zero, face, neutral, 0)
      var stamp = BattleInk()
      shape.paint(&stamp)
      pattern.vertices = stamp.vertices
      pattern.view = view
      pattern.face = face
    }
    let press = 0.22 * hit + 0.015 * sin(doll.tick * .pi / 45)
    let scale =
      V(1 + press * 0.55, 1 - press, 1 + press * 0.55)
      * (0.69 * smooth(doll.size, 0, 1))
    let anchor = -100 - BattleStage.lane(mark)
    vertices.reserveCapacity(vertices.count + pattern.vertices.count)
    for var v in pattern.vertices {
      v.position = post + v.position * scale
      v.brush.w = anchor
      vertices.append(v)
    }
  }

  mutating func drawBulwark(
    _ beat: BattleBeat, root: V, target: V, view: V, right: V, vertical: V, axis: V
  ) -> Bool {
    switch beat.move.rawValue {
    case "substitute":
      guard !beat.missed else { return true }
      standIn(Bulwark(beat), root, target, view, axis)
    case "counter":
      guard !beat.missed else { return true }
      springGuard(Bulwark(beat), root, target, view, right, vertical, axis)
    default: return false
    }
    return true
  }

  private mutating func standIn(_ c: Bulwark, _ root: V, _ target: V, _ view: V, _ axis: V) {
    let t = c.age
    guard t > 5, t < 214 else { return }
    let up = V(0, 1, 0), near = V(0.6, 0, 0.8)
    let p = c.shelter
    let mark = root - up * (p.lift + 0.012) - axis * p.position.y - near * (c.side * p.position.x)
    let look = normalize(target + view * 5.2 - (mark + up * 0.7))
    let right = normalize(cross(up, look)), tall = cross(look, right)
    let post = mark + axis * 0.24 + near * 0.20
    let lime = C(0.30, 1, 0.16, 1)
    let thud = t - 75
    let gone = t - 184
    if gone >= 0 {
      illuminate(Impact(source: C(post + up * 0.45, gone + 1), impulse: C(0, 1, 0, 0.55), tint: lime))
    } else if thud >= 0 {
      illuminate(Impact(source: C(post + up * 0.08, thud + 1), impulse: C(0, -1, 0, 0.85), tint: C(0.75, 1, 0.45, 1)))
    } else {
      illuminate(Impact(tint: lime))
    }
    let draw = smooth(t, 9, 28) * (1 - smooth(t, 50, 62))
    let ring = thud >= 0 ? sin(.pi * min(1, 0.05 + thud / 26)) : 0
    bend(axis, C(root + up * 0.25, 0.5 * draw), C(post + up * 0.1, max(0, 0.95 * ring)),
      C(mark + up * 0.2, 0.55 * MoveSculpt.arc(t, 184, 212)))

    // The user gives up some of its strength as thread. Three strands wind
    // off the body and knot together where the doll is about to land.
    if draw > 0 {
      let knot = post + up * 0.50
      for i in 0..<3 {
        let k = Float(i)
        let reach = smooth(t, 14 + 5 * k, 42 + 3 * k), cut = smooth(t, 44, 60)
        guard reach > cut else { continue }
        let line = (0...26).map { j -> V in
          let f = cut + (reach - cut) * Float(j) / 26
          let a = f * 9.4 + k * 2.094 - 0.075 * t
          let r = 0.60 * powf(1 - f, 0.6) + 0.03
          let low = root + up * (0.18 + 0.75 * min(1, f * 1.5))
          let coil = low + (axis * cos(a) + near * sin(a)) * r
          return coil + (knot - coil) * (f * f * f)
        }
        var normal = up
        let wide = line.indices.map { j -> V in
          let n = cross(line[min(26, j + 1)] - line[max(0, j - 1)], look)
          if length_squared(n) > 1e-8 {
            let next = normalize(n)
            normal = dot(next, normal) < 0 ? -next : next
          }
          return normal * 0.050
        }
        strip(line, wide, C(0.24, 1, 0.12, 1.1 * draw), 1)
      }
      let ball = smooth(t, 28, 50) * (1 - smooth(t, 58, 62))
      for d in [right, tall, normalize(right + tall)] {
        let r = d * (0.30 * ball)
        strip([knot - r, knot, knot + r], [.zero, cross(look, d) * (0.10 * ball), .zero], C(0.55, 1, 0.25, ball), 1)
      }
    }

    let d = c.doll
    if d.scale > 0.01 {
      var shape = MoveSculpt(look)
      let face = normalize(axis * 0.80 + near * 0.62)
      plush(&shape, post, face, d, t)
      shape.paint(&self)
      // Contact shadow on the grass, as the doll isn't a stage actor.
    }
    // Smoke hides the swap. It rolls outward from the first landing.
    for i in 0..<26 {
      let k = Float(i)
      let late = i >= 17
      let start: Float = late ? 182 + (k - 17) * 0.4 : Bulwark.puff - 5 + 0.45 * k
      let u = (t - start) / (late ? 24 : 31 + 5 * sin(k))
      guard u > 0, u < 1 else { continue }
      let a = k * 2.4
      let out = axis * cos(a) + near * sin(a)
      let base = late || i % 3 == 0 ? post : mark
      let q = base + out * (0.14 + 0.52 * u * (2 - u)) + up * (0.16 + 0.42 * abs(sin(k * 1.9)) + 0.36 * u)
      sculptPuff(q, right, tall, (late ? 0.13 : 0.22) + 0.23 * u, V(0.74, 0.80, 0.72),
        0.92 * smooth(u, 0, 0.10) * powf(1 - u, 0.75), k + 1.6 * u)
    }
    if thud >= 0, thud < 26 {
      // A tuft of stuffing and a skirt of grass jump on the heavy landing.
      let u = thud / 26
      let line = (0...32).map { j -> V in
        let a = Float(j) * .pi / 16
        return post + up * (0.05 + 0.05 * u) + (axis * cos(a) + near * sin(a)) * (0.24 + 0.72 * u * (2 - u))
      }
      strip(line, line.map { _ in up * (0.075 * (1 - u) * smooth(u, 0, 0.15)) }, C(0.55, 1, 0.24, 1 - u), 1)
    }
    // The spent doll comes home as motes and leaves a brief stitched shell.
    let home = smooth(t, 184, 198) * (1 - smooth(t, 203, 214))
    if home > 0 {
      for i in 0..<20 {
        let k = Float(i), u = min(1, max(0, (t - 183 - 0.35 * k) / 18))
        guard u > 0, u < 1 else { continue }
        let a = k * 2.4 + 2.6 * u
        let from = post + (axis * cos(a) + near * sin(a)) * 0.30 + up * (0.12 + 0.035 * k)
        let q = from + (root + up * 0.55 - from) * (u * u) + up * (0.30 * 4 * u * (1 - u))
        let w = right * (0.030 * sin(.pi * u))
        strip([q - up * 0.10, q + up * 0.02], [w, w], C(0.42, 1, 0.20, 1), 2)
      }
      for i in 0..<3 {
        let turn = Float(i) * 1.047 + 0.03 * t
        let side = axis * cos(turn) + near * sin(turn)
        for j in 0..<12 {
          let a = (Float(j) + 0.2) * .pi / 6, b = a + 0.30
          func at(_ a: Float) -> V { root + up * (0.55 + 0.78 * sin(a)) + side * (0.68 * cos(a)) }
          let w = look * 0
          _ = w
          let n = normalize(cross(at(b) - at(a), look) + up * 0.0001) * (0.036 * home)
          strip([at(a), at((a + b) * 0.5), at(b)], [n * 0.6, n, n * 0.6], C(0.42, 1, 0.20, 0.8 * home), 1)
        }
      }
    }
  }

  // A hand-sewn, bean-bottomed lizard. Volumes share one squash so the
  // seams, eyes and patches stay sewn to the cloth.
  private func plush(_ s: inout MoveSculpt, _ post: V, _ face: V, _ d: Bulwark.Doll, _ t: Float) {
    let up = V(0, 1, 0)
    let k = 1.02 * d.scale
    let flat = normalize(cross(up, face))
    let x = flat * cos(d.sway) - up * sin(d.sway), y = up * cos(d.sway) + flat * sin(d.sway)
    let high = 1 - d.squash, broad = 1 + 0.55 * d.squash
    let base = post + up * (d.lift + 0.01)
    // Bow the head from the neck while the bean bag stays planted.
    func at(_ px: Float, _ py: Float, _ pz: Float) -> V {
      let bow = d.nod * smooth(py, 0.42, 0.62)
      let qy = py - bow * (pz + 0.05), qz = pz + bow * (py - 0.45)
      return base + (x * (px * broad) + y * (qy * high) + face * (qz * broad)) * k
    }
    func lump(_ px: Float, _ py: Float, _ pz: Float, _ rx: Float, _ ry: Float, _ rz: Float,
      _ skin: MoveSculpt.Skin, _ lean: Float = 0, _ fine: Bool = false) {
      let a = x * cos(lean) + y * sin(lean), b = y * cos(lean) - x * sin(lean)
      s.ball(at(px, py, pz), a * (rx * broad * k), b * (ry * high * k), face * (rz * broad * k), skin,
        fine ? 18 : 10, fine ? 12 : 7)
    }
    let green = MoveSculpt.Skin(V(0.025, 0.115, 0.045), V(0.235, 0.56, 0.155), V(0.42, 0.72, 0.25), 0)
    let deep = MoveSculpt.Skin(V(0.012, 0.062, 0.030), V(0.085, 0.29, 0.095), V(0.2, 0.45, 0.14), 0)
    let cream = MoveSculpt.Skin(V(0.40, 0.25, 0.095), V(0.96, 0.80, 0.47), V(1, 0.9, 0.6), 0)
    let bead = MoveSculpt.Skin(V(0.004, 0.004, 0.006), V(0.035, 0.030, 0.040), V(0.2, 0.2, 0.25), 1)
    let thread = MoveSculpt.Skin(V(0.12, 0.045, 0.020), V(0.34, 0.13, 0.055), V(0.4, 0.2, 0.1), 0)
    let patch = MoveSculpt.Skin(V(0.27, 0.035, 0.020), V(0.80, 0.16, 0.075), V(1, 0.4, 0.2), 0)
    // Sewn-on pieces sort ahead of the cloth beneath when they face us.
    let seen = k * smooth(dot(face, s.view), -0.35, 0.35)
    // Tail, body and belly. Later pieces are proud of the earlier ones.
    let tail = (0...7).map { j -> V in
      let f = Float(j) / 7
      return at(-0.06 * f, 0.13 + 0.20 * f * f, -0.14 - 0.34 * f)
    }
    s.loft(tail, up, 9, green) { f in V2(repeating: 0.125 * k * powf(1 - f, 0.6) + 0.004) }
    lump(0, 0.27, 0, 0.255, 0.275, 0.225, green, 0, true)
    s.overlay = 0.09 * seen
    lump(0, 0.25, 0.062, 0.190, 0.215, 0.185, cream, 0, true)
    for w: Float in [-1, 1] {
      s.overlay = 0.10 * seen
      lump(w * 0.150, 0.062, 0.115, 0.098, 0.066, 0.135, green)
      s.overlay = 0.15 * seen
      lump(w * 0.150, 0.066, 0.225, 0.058, 0.043, 0.030, cream)
      s.overlay = 0.05 * k * smooth(dot(x * w, s.view), -0.3, 0.3)
      let lift = w > 0 ? d.wave : 0
      lump(w * (0.255 + 0.035 * lift), 0.37 + 0.13 * lift, 0.065, 0.070, 0.135, 0.075, green, w * (0.62 + 1.55 * lift))
      s.overlay = -0.10 * k
      lump(w * 0.180, 0.945, -0.02, 0.066, 0.125, 0.052, green, -w * 0.36)
      s.overlay = -0.05 * k
      lump(w * 0.184, 0.945, 0.018, 0.036, 0.085, 0.030, patch, -w * 0.36)
    }
    s.overlay = 0.04 * k
    lump(0, 0.695, 0.015, 0.300, 0.250, 0.255, green, 0, true)
    s.overlay = 0.16 * seen
    lump(0, 0.625, 0.200, 0.180, 0.118, 0.125, cream, 0, true)
    s.overlay = 0
    for j in 0..<4 {
      let f = Float(j)
      lump(0, 0.955 - 0.095 * f * f * 0.62, -0.09 - 0.082 * f, 0.030, 0.066, 0.052, deep)
    }
    for w: Float in [-1, 1] {
      s.overlay = 0.13 * seen
      lump(w * 0.138, 0.755, 0.232, 0.046, 0.056, 0.026, bead)
      s.overlay = 0.19 * seen
      lump(w * 0.138 - 0.014, 0.776, 0.254, 0.013, 0.015, 0.008, MoveSculpt.Skin(V(1, 1, 1), V(1, 1, 1), V(1, 1, 1)))
      s.overlay = 0.22 * seen
      lump(w * 0.052, 0.672, 0.316, 0.013, 0.012, 0.010, thread)
    }
    func stitch(_ a: V, _ b: V, _ r: Float = 0.0105) {
      s.loft([a, (a + b) * 0.5 + face * (0.006 * k), b], x, 5, thread) { _ in V2(repeating: r * k) }
    }
    s.overlay = 0.22 * seen
    // A crooked sewn smile, a seam down the belly and one bright repair.
    for j in 0..<6 {
      let a = Float(j) / 6 * 2 - 1, b = (Float(j) + 0.72) / 6 * 2 - 1
      func smile(_ u: Float) -> V {
        at(0.125 * u, 0.578 + 0.042 * u * u, 0.200 + 0.128 * sqrt(max(0, 1 - 0.56 * u * u)))
      }
      stitch(smile(a), smile(b))
    }
    for j in 0..<5 {
      let v = 0.125 + 0.062 * Float(j)
      let z = 0.066 + 0.186 * sqrt(max(0, 1 - powf((v - 0.25) / 0.215, 2)))
      stitch(at(-0.026, v, z), at(0.026, v + 0.012, z))
    }
    s.overlay = 0.15 * seen
    lump(-0.128, 0.36, 0.182, 0.056, 0.052, 0.022, patch, 0.35)
    s.overlay = 0
  }

  // MARK: Counter

  private mutating func springGuard(
    _ c: Bulwark, _ root: V, _ target: V, _ view: V, _ right: V, _ vertical: V, _ axis: V
  ) {
    let up = V(0, 1, 0), near = V(0.6, 0, 0.8)
    let t = c.strike, time = c.age + max(0, c.h)
    let tint = C(1, 0.27, 0.025, 1)
    let chest = root + up * 0.54 + near * 0.10
    // Once contact lands the shield stays there; it doesn't chase the recoil.
    let spot = V(10, 0, 15) + axis * 1.30 + V(0, 0.52, 0) - axis * 0.36
    let hit = c.h < 0 ? target - axis * 0.36 : spot
    let shown = c.guardUp * (1 - smooth(t, 15, 25))
    let wound = c.wound
    let guardAt = chest + axis * (0.92 - 0.40 * min(1, wound))
    let plate = guardAt + (hit - guardAt) * min(1.12, c.release) - axis * (0.30 * smooth(t, 9, 22))
    var blow: Float = -1
    for b in Bulwark.blows where c.age >= b { blow = c.age - b }
    if t >= 0 {
      illuminate(Impact(source: C(hit, t + 1), impulse: C(normalize(axis + up * 0.10), 1.55), tint: tint))
    } else if c.h < 0, blow >= 0, blow < 30, c.unwind > 0.9 {
      illuminate(Impact(source: C(plate + axis * 0.05, blow + 1), impulse: C(-axis, 0.50), tint: C(0.30, 0.60, 1, 1)))
    } else {
      illuminate(Impact(tint: tint))
    }
    let wave = smooth(t, 0, 27)
    bend(axis, C(root + up * 0.2, 0.55 * wound * (1 - c.rush)),
      C(V(hit.x, 0.12, hit.z) + axis * (1.55 * wave), t >= 0 ? sin(.pi * min(1, wave + 0.08)) : 0),
      C(V(plate.x, 0.2, plate.z), blow >= 0 && c.h < 0 ? 0.65 * (1 - smooth(blow, 0, 18)) : 0.7 * c.rush * (1 - smooth(t, 0, 10))))

    let heat = min(1, wound) * (1 - smooth(t, 3, 18))
    var shape = MoveSculpt(view)
    if shown > 0.01 {
      let steel = MoveSculpt.Skin(V(0.035, 0.065, 0.15) + V(0.42, -0.02, -0.12) * heat, V(0.36, 0.50, 0.76) + V(0.64, -0.33, -0.74) * heat,
        V(0.5, 0.8, 1) + V(0.5, -0.3, -0.9) * heat, 0.8, shown)
      let trim = MoveSculpt.Skin(V(0.42, 0.10, 0.008), V(1, 0.52, 0.075), V(1, 0.7, 0.2), 0.8, shown)
      let dark = MoveSculpt.Skin(V(0.012, 0.022, 0.060), V(0.085, 0.13, 0.27), V(0.3, 0.5, 0.9), 0.4, shown)
      // A flat-wire spring runs from the brace on the body to the plate.
      let back = chest + axis * (0.12 + 0.26 * c.release)
      let run = plate - back - axis * 0.10
      let coils: Float = 5.5
      let spring = (0...88).map { j -> V in
        let f = Float(j) / 88
        let a = f * coils * 2 * .pi + 0.6
        let r = (0.245 - 0.035 * f) * (0.35 + 0.65 * smooth(f, 0, 0.05)) * shown
        return back + run * f + (up * cos(a) + near * sin(a)) * r
      }
      shape.loft(spring, axis, 5, steel) { f in V2(0.034, 0.027) * shown }
      func slab(_ from: Float, _ to: Float, _ r: Float, _ bevel: Float, _ skin: MoveSculpt.Skin, _ turn: Float = 0) {
        let x = up * cos(turn) + near * sin(turn)
        let line = [from, from + 0.001, to - bevel, to].map { plate + axis * ($0 * shown) }
        shape.loft(line, x, 6, skin, hard: true) { f in
          V2(repeating: (f > 0.9 ? r - bevel * 1.5 : f < 0.1 ? r * 0.9 : r) * shown)
        }
      }
      slab(-0.075, -0.02, 0.36, 0.01, dark)
      slab(-0.025, 0.060, 0.50, 0.035, trim)
      slab(0.050, 0.095, 0.425, 0.025, steel)
      slab(0.085, 0.175, 0.185, 0.060, trim, .pi / 6)
      for i in 0..<6 {
        let a = Float(i) * .pi / 3
        let rivet = plate + (up * cos(a) + near * sin(a)) * (0.33 * shown) + axis * (0.10 * shown)
        shape.ball(rivet, up * (0.030 * shown), near * (0.030 * shown), axis * (0.026 * shown), trim, 8, 5)
      }
    }
    // Force comes down the lane as three blunt bolts, one per blow. Each
    // stops dead against the plate and stays there as heat in the spring.
    let blue = MoveSculpt.Skin(V(0.03, 0.10, 0.52), V(0.22, 0.60, 1), V(0.6, 0.9, 1), 0.5)
    if c.h < 0 {
      for (n, b) in Bulwark.blows.enumerated() {
        let u = (c.age - (b - 17)) / 17
        guard u > 0, c.age < b + 7 else { continue }
        let sideways: Float = 0.26 * Float(n - 1), upward: Float = 0.20 * Float(1 - abs(n - 1)) - 0.05
        let bend = near * sideways + up * upward
        let run = min(1, u)
        let scalar4: Float = 0.24 + 1.02 * (1 - run * run)
        let p = plate + axis * scalar4 + bend * (1 - run)
        let flat = smooth(c.age, b - 1, b + 4), fade = 1 - smooth(c.age, b + 1, b + 7)
        let r = 0.115 * smooth(u, 0, 0.25) * fade * (1 + 1.7 * flat)
        let long = 0.42 * smooth(u, 0, 0.3) * (1 - 0.88 * flat)
        let spine: [V] = (0...6).map { (k: Int) -> V in let along: Float = long * Float(k) / 6; return p + axis * along }
        shape.loft(spine, up, 6, blue, hard: true) { f in
          V2(repeating: r * (f < 0.1 ? 0.45 : powf(1.05 - f, 0.8)))
        }
      }
    }
    // Everything it took goes back out through the front of the plate.
    if t >= -1, t < 24 {
      let fire = MoveSculpt.Skin(V(0.72, 0.045, 0.004), V(1, 0.36, 0.028), V(1, 0.6, 0.12), 0.3)
      let white = MoveSculpt.Skin(V(1, 0.45, 0.10), V(1, 0.92, 0.66), V(1, 0.7, 0.2))
      for n in 0..<3 {
        let k = Float(n), v = t + 1 - 2.2 * k
        guard v > 0, v < 19 else { continue }
        let u = v / 19
        let p = hit + axis * (0.12 + 1.30 * u * (2 - u) - 0.10 * k) + up * (0.20 * smooth(v, 0, 9))
        let r = (0.32 + 0.33 * smooth(v, 0, 9) - 0.07 * k), fade = smooth(v, 0, 2) * (1 - smooth(v, 9, 19))
        // Hexagonal shock frames keep the shape of the plate that made them.
        let line = (0...6).map { j -> V in
          let a = Float(j) * .pi / 3 + 0.18 * u
          return p + (up * cos(a) + near * sin(a)) * r
        }
        for j in 0..<6 {
          shape.loft([line[j], (line[j] + line[j + 1]) * 0.5, line[j + 1]], axis, 4, n == 0 ? white : fire, hard: true) { _ in
            V2(0.085, 0.036) * fade
          }
        }
      }
      let star = smooth(t, -1, 1) * (1 - smooth(t, 4, 13))
      for i in 0..<10 where star > 0.01 {
        let a = Float(i) * .pi / 5 + 0.3
        let out = right * cos(a) + vertical * sin(a)
        let long: Float = (i.isMultiple(of: 2) ? 0.98 : 0.56) * (0.7 + 0.4 * smooth(t, 0, 6))
        let start = 0.10 + 0.55 * long * smooth(t, 4, 13)
        shape.loft([start, start + (long - start) * 0.24, long].map { hit + view * 0.34 + out * $0 }, cross(out, view), 4,
          i.isMultiple(of: 2) ? white : fire, hard: true) { f in
          V2(f == 0 ? 0.02 : f < 0.9 ? 0.095 : 0.001, f < 0.9 ? 0.05 : 0.001) * star
        }
      }
    }
    // Plate and spring break up into spent links after the recoil.
    if t > 14 {
      let brass = MoveSculpt.Skin(V(0.30, 0.055, 0.006), V(0.92, 0.36, 0.05), V(1, 0.6, 0.2), 0.7)
      for i in 0..<16 {
        let k = Float(i), u = (t - 14 - 0.25 * k) / 16
        guard u > 0, u < 1 else { continue }
        let a = k * 2.4
        let p = plate - axis * (0.05 * k) + (up * cos(a) + near * sin(a)) * (0.26 + 0.30 * u) + axis * (0.22 * u * sin(k)) + up * (0.38 * u - 0.95 * u * u)
        guard p.y > 0.03 else { continue }
        let r = 0.055 * (1 - u)
        let dir = up * cos(9 * u + k) + axis * sin(9 * u + k)
        shape.loft([p - dir * r, p, p + dir * r], near, 5, brass, hard: true) { _ in V2(r * 0.7, r * 0.4) }
      }
    }
    shape.paint(&self)

    if c.h < 0, blow >= 0, blow < 15, c.unwind > 0.9 {
      // Blue sparks splash back off the plate without touching the foe.
      let u = blow / 15
      for i in 0..<12 {
        let a = Float(i) * 0.524 + 0.2
        let out = up * cos(a) + near * sin(a)
        let p = plate + axis * (0.16 + 0.30 * u) + out * (0.16 + 0.62 * u * (2 - u))
        let run = normalize(out + axis * 0.5) * (0.24 * (1 - u))
        let n = cross(run, view)
        guard length_squared(n) > 1e-8 else { continue }
        let w = normalize(n) * 0.034
        strip([p - run, p], [w, w], C(0.24, 0.62, 1, 1 - u), 2)
      }
    }
    if heat > 0.1 {
      let glow = heat * (0.65 + 0.22 * sin(0.33 * time)) * shown
      let line = (0...24).map { j -> V in
        let a = Float(j) * .pi / 12
        return plate + axis * 0.07 + (up * cos(a) + near * sin(a)) * 0.40
      }
      strip(line, line.indices.map { j in
        let a = Float(j) * .pi / 12
        return (up * cos(a) + near * sin(a)) * 0.085
      }, C(1, 0.22, 0.014, glow), 1)
    }
    if c.rush > 0, t < 6 {
      for i in 0..<14 {
        let k = Float(i), a = k * 2.4
        let p = plate - axis * (0.10 + 0.30 * abs(sin(k * 3))) + (up * cos(a) + near * sin(a)) * (0.34 + 0.16 * abs(cos(k)))
        let w = normalize(cross(axis, view)) * 0.030
        strip([p - axis * (0.95 * c.rush), p], [w, w], C(1, 0.38, 0.05, 1 - smooth(t, 0, 6)), 2)
      }
    }
    if t >= 0, t < 33 { burst(hit, axis, view, t, 1.42) }
    for i in 0..<14 {
      let k = Float(i), u = (t - 2 - 0.35 * k) / (20 + 3 * sin(k))
      guard u > 0, u < 1 else { continue }
      let p = V(target.x, 0.12, target.z) + axis * (0.95 * u * (2 - u) * abs(cos(k * 1.7)) - 0.35) + near * (0.50 * sin(k * 2.4) * (0.4 + u)) + up * (0.36 * u)
      sculptPuff(p, right, vertical, 0.12 + 0.22 * u, V(0.36, 0.27, 0.15), 0.55 * smooth(u, 0, 0.12) * (1 - u), k + u)
    }
  }
}
