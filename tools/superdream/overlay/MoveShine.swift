import simd

// Flash steals the daylight out of the clearing, shuts it in a glass bud and
// lets it go all at once. Magical Leaf grows its own ammunition. Twelve
// jewelled leaves hunt from every side and a thirteenth finishes the job.
// Both are written in the lane: x towards the near sideline, y at the opponent.
private struct ShineCue {
  let leaf, missed, knockout: Bool
  let age, hit, side: Float

  static let flashSpan: Float = 236
  static let leafSpan: Float = 74
  static let burst: Float = 108

  init?(_ beat: BattleBeat) {
    switch beat.move.rawValue {
    case "flash": leaf = false
    case "magical leaf": leaf = true
    default: return nil
    }
    age = beat.performanceAge
    side = beat.side
    missed = beat.missed
    hit = missed || !leaf ? -1 : beat.impact
    knockout = leaf && beat.knockout && hit >= 0
  }

  var clock: MoveTimeline { MoveTimeline(age: age, hit: hit) }
  var time: Float { age + max(0, hit) }

  func arc(_ t: Float, _ a: Float, _ b: Float) -> Float {
    let u = min(1, max(0, (t - a) / (b - a)))
    return 4 * u * (1 - u)
  }
  func pulse(_ a: Float, _ b: Float, _ c: Float, _ d: Float) -> Float {
    clock.envelope(.announce, a, b, c, d)
  }

  // Compression and pitch pivot on the sole. Raise the root by the edge
  // that would otherwise dig into the turf.
  func planted(_ p: Pose, _ air: Float) -> Pose {
    var p = p
    p.lift = air + max(0.40 * p.tilt, -0.27 * p.tilt) + 0.21 * abs(p.action.z)
    return p
  }

  func caster() -> Pose { leaf ? conductor() : lantern() }
  func receiver() -> Pose { leaf ? flurry() : dazzled() }

  // MARK: Flash

  // Bow over the light as it runs in, hold the breath, then throw the
  // chest open behind the shutter. The recoil walks one heel back.
  private func lantern() -> Pose {
    let b = ShineCue.burst
    let bow = pulse(4, 34, 74, 96)
    let hush = pulse(82, 99, b - 4, b + 1)
    let open = pulse(b - 2, b + 4, b + 33, b + 72)
    let kick = pulse(b, b + 4, b + 6, b + 24)
    let sigh = pulse(b + 52, b + 74, b + 82, b + 112)
    let quiver = hush * sin(age * 1.5) + 0.35 * open * sin(age * 0.9)
    var p = Pose(position: .zero, yaw: 0)
    p.position.y = 0.05 * bow - 0.11 * hush + 0.10 * open - 0.15 * kick
    p.position.x = 0.008 * quiver
    p.yaw = side * (0.10 * bow + 0.17 * hush - 0.05 * open)
    p.tilt = 0.17 * bow + 0.20 * hush - 0.17 * open - 0.05 * kick + 0.09 * sigh
    p.action.x = 0.13 * bow + 0.27 * hush + 0.14 * sigh
    p.action.y = 0.92 * open
    p.action.z = 0.05 * bow - 0.04 * open
    return planted(p, 0.13 * arc(age, b, b + 20))
  }

  // The head snaps away first. Two blind steps wander off the lane, then
  // it shakes the stars loose before finding its mark again.
  private func dazzled() -> Pose {
    let b = ShineCue.burst
    let wary = pulse(38, 82, b, b + 5)
    let snap = pulse(b + 3, b + 9, b + 24, b + 52)
    let blind = pulse(b + 14, b + 32, b + 72, b + 116)
    let one = arc(age, b + 20, b + 38)
    let two = arc(age, b + 44, b + 62)
    let home = arc(age, b + 88, b + 112)
    let shake = pulse(b + 62, b + 70, b + 82, b + 94) * sin((age - b) * 0.62)
    let sway = blind * sin((age - b) * 0.105)
    var p = Pose(position: .zero, yaw: 0)
    p.position.y = 0.04 * wary - 0.17 * snap - 0.13 * blind
    p.position.x = -0.10 * snap + 0.19 * sway
    p.yaw = side * (0.62 * snap + 0.24 * sway + 0.20 * shake)
    p.tilt = 0.05 * wary - 0.25 * snap + 0.10 * blind + 0.05 * sway
    p.action.x = 0.07 * wary + 0.12 * snap + 0.13 * blind + 0.12 * home
    p.action.z = -0.15 * snap + 0.14 * sway + 0.04 * shake
    return planted(p, 0.08 * arc(age, b + 3, b + 17) + 0.055 * (one + two) + 0.05 * home)
  }

  // MARK: Magical Leaf

  static let count = 12
  // Even leaves ride out early and circle. Odd ones leave the wheel.
  func arrival(_ i: Int) -> Float { 4 + 1.75 * Float((i * 5) % ShineCue.count) }
  static let queenLaunch: Float = 14
  static let queen: Float = 28

  var fade: Float {
    let quiet = 1 - smooth(age, 226, 256)
    return hit < 0 ? quiet : quiet + (1 - quiet) * smooth(hit, 0, 3)
  }

  // Coax the shoots up, turn once on the toes with them, then hold the
  // wheel overhead. The last leaf is thrown with the whole body.
  private func conductor() -> Pose {
    let hold = fade * (1 - smooth(hit, 0, 9))
    let kneel = pulse(3, 24, 38, 60) * hold
    let rise = pulse(40, 82, 236, 254) * hold
    let twirl = smooth(age, 48, 104)
    let sway = pulse(96, 122, 236, 254) * hold * sin(age * 0.072)
    let point = clock.envelope(.hit, 0, 4, 8, 16)
    let coil = clock.envelope(.hit, 8, 14, 15, 21)
    let whip = clock.envelope(.hit, 16, 21, 27, 48)
    let plant = clock.envelope(.hit, 20, 24, 27, 43)
    var p = Pose(position: .zero, yaw: 0)
    p.position.y = 0.05 * kneel + 0.10 * point - 0.17 * coil + 0.36 * whip
    p.position.x = 0.05 * sway - 0.06 * coil
    p.yaw = side * (0.24 * kneel + 0.10 * sway - 0.12 * point + 0.55 * coil - 0.34 * whip)
    // One full turn, already facing home when the wheel locks.
    // An early hit carries on round, or falls back if it had barely begun.
    let settle: Float = twirl < 0.4 ? 0 : 1
    p.yaw += side * 2 * .pi * (twirl + (settle - twirl) * smooth(hit, 0, 13))
    p.tilt = 0.25 * kneel - 0.12 * rise + 0.09 * point - 0.15 * coil + 0.24 * whip
    p.action.x = 0.24 * kneel + 0.15 * coil + 0.18 * plant
    p.action.y = 0.84 * rise + 0.55 * point + 0.95 * whip
    p.action.z = 0.05 * sway + 0.09 * coil - 0.07 * whip
    let hop = 0.11 * arc(age, 56, 98) * hold + 0.15 * arc(hit, 13, 22)
    return planted(p, hop)
  }

  // Each cut knocks the shoulder a different way. The last leaf takes the
  // feet, then two footfalls bring them back.
  private func flurry() -> Pose {
    let brace = pulse(118, 158, 236, 254) * fade * (1 - smooth(hit, 0, 4))
    var p = Pose(position: .zero, yaw: 0)
    var stagger: Float = 0
    for i in 0..<ShineCue.count {
      let t = hit - arrival(i)
      guard hit >= 0, t > 0 else { continue }
      let jolt = smooth(t, 0, 1.6) * (1 - smooth(t, 2, 9))
      let way: Float = i % 2 == 0 ? 1 : -1
      p.yaw += side * way * 0.13 * jolt
      p.action.z += way * 0.075 * jolt
      p.tilt -= 0.055 * jolt
      p.action.x += 0.05 * jolt
      p.flash += 0.10 * jolt
      stagger += smooth(t, 0, 5) / Float(ShineCue.count)
    }
    let t = hit < 0 ? -1 : hit - ShineCue.queen
    let home = knockout ? 0 : smooth(hit, 52, 70)
    let crush = smooth(t, 0, 2) * (1 - smooth(t, 3, 9))
    let u = min(1, max(0, t / 16))
    let toss = 4 * u * (1 - u)
    let land = t > 0 ? arc(t, 13, 24) : 0
    let push = 0.15 * stagger + 0.52 * u * (2 - u)
    p.position.y = 0.03 * brace - push * (1 - home)
    p.position.x = -0.12 * toss
    p.yaw += side * (0.07 * brace + 0.52 * toss - 0.13 * land)
    p.tilt += 0.05 * brace - 0.12 * crush - 0.29 * toss + 0.15 * land
    p.action.x += 0.09 * brace + 0.18 * crush + 0.21 * land
    p.action.z += -0.17 * toss
    p.flash += 0.42 * crush
    let steps = knockout ? 0 : 0.06 * (arc(hit, 52, 61) + arc(hit, 61, 70))
    p = planted(p, 0.29 * toss + steps)
    if knockout {
      p.flash += smooth(hit, 38, 62)
      p.lift += 0.57 * smooth(hit, 38, 80)
      p.scale *= 1 - smooth(hit, 54, 80)
    }
    return p
  }
}

extension BattleBeat {
  // Ticks after contact until the last leaf has gone. For the shared tail.
  static var shineSpan: Float { ShineCue.leafSpan }

  func poseShine(_ p: inout Pose, forward: V2, casting: Bool) -> Bool {
    guard let cue = ShineCue(self) else { return false }
    // BattleBeat supplies the sidestep on a miss.
    if missed && !casting { return true }
    let delta = casting ? cue.caster() : cue.receiver()
    p.position += V2(0.6, 0.8) * delta.position.x + forward * delta.position.y
    p.yaw += delta.yaw
    p.tilt += delta.tilt
    p.lift += delta.lift
    p.scale *= delta.scale
    p.action += delta.action
    p.flash += delta.flash
    return true
  }
}

// Ink reads scene depth but does not write it, so solid facets are sorted.
// Light is collected separately and goes over the top.
private struct ShineSkin {
  typealias V = BattleInk.V
  typealias C = BattleInk.C
  typealias Vertex = BattleInk.Vertex
  private struct Face {
    let a, b, c: Vertex
    let depth: Float
  }
  let view: V
  let sun = simd_normalize(V(0.33, 0.87, 0.28))
  private var faces = [Face]()
  private var light = [Vertex]()
  private var under = [Vertex]()

  init(_ view: V) {
    self.view = view
    faces.reserveCapacity(5200)
  }

  static func hue(_ h: Float, _ s: Float, _ v: Float) -> V {
    let k = V(h, h + 2.0 / 3, h + 1.0 / 3)
    let f = k - simd.floor(k)
    let ramp = simd_clamp(abs(f * 6 - 3) - 1, V.zero, V.one)
    return (V.one + (ramp - V.one) * s) * v
  }

  mutating func paint(_ ink: inout BattleInk) {
    faces.sort { $0.depth < $1.depth }
    ink.vertices.reserveCapacity(ink.vertices.count + 3 * faces.count + light.count + under.count)
    ink.vertices.append(contentsOf: under)
    for f in faces {
      ink.vertices.append(f.a)
      ink.vertices.append(f.b)
      ink.vertices.append(f.c)
    }
    ink.vertices.append(contentsOf: light)
  }

  mutating func face(_ a: Vertex, _ b: Vertex, _ c: Vertex, _ bias: Float = 0) {
    let depth = dot(a.position + b.position + c.position, view) + 3 * bias
    faces.append(Face(a: a, b: b, c: c, depth: depth))
  }

  // Constant brush coordinates land on the flat shoulder of the glint
  // kernel, which turns the additive pass into a plain coloured gradient.
  func ray(_ p: V, _ rgb: V, _ a: Float) -> Vertex {
    Vertex(position: p, color: C(rgb * 3.1, max(0, a)), brush: C(0.79, 1, 2, 0))
  }
  mutating func beam(_ a: Vertex, _ b: Vertex, _ c: Vertex) {
    light.append(a)
    light.append(b)
    light.append(c)
  }
  // Round white bloom with no edge: a black hue leaves only the core.
  mutating func glow(_ p: V, _ right: V, _ up: V, _ r: Float, _ power: Float) {
    guard power > 0.003, r > 0.001 else { return }
    func at(_ x: Float, _ y: Float) -> Vertex {
      Vertex(
        position: p + right * (x * r) + up * (y * r), color: C(0, 0, 0, power),
        brush: C(0.79 + 0.26 * x, 1.3 * y, 2, 0))
    }
    let q = [at(-1, -1), at(1, -1), at(1, 1), at(-1, 1)]
    beam(q[0], q[1], q[2])
    beam(q[0], q[2], q[3])
  }
  // Coloured halo as a fan, brightest in the middle.
  // Behind a solid it sits under the paint, so enamel keeps its colour.
  mutating func halo(
    _ p: V, _ right: V, _ up: V, _ r: Float, _ rgb: V, _ power: Float, behind: Bool = false,
    sides n: Int = 20
  ) {
    guard power > 0.003, r > 0.001 else { return }
    let mark = light.count
    defer {
      if behind {
        under.append(contentsOf: light[mark...])
        light.removeSubrange(mark...)
      }
    }
    let mid = ray(p, rgb, power)
    for i in 0..<n {
      let a = Float(i) * 2 * .pi / Float(n)
      let b = Float(i + 1) * 2 * .pi / Float(n)
      let p0 = right * cos(a) + up * sin(a)
      let p1 = right * cos(b) + up * sin(b)
      let c0 = ray(p + p0 * (0.42 * r), rgb, 0.27 * power)
      let c1 = ray(p + p1 * (0.42 * r), rgb, 0.27 * power)
      let e0 = ray(p + p0 * r, rgb, 0)
      let e1 = ray(p + p1 * r, rgb, 0)
      beam(mid, c0, c1)
      beam(c0, e0, e1)
      beam(c0, e1, c1)
    }
  }
  // A tapering shaft, lit along its spine and soft on both sides.
  mutating func shaft(
    _ a: V, _ b: V, _ wa: Float, _ wb: Float, _ rgb: V, _ power: Float, _ tail: Float = 0
  ) {
    let n = cross(b - a, view)
    guard power > 0.003, length_squared(n) > 1e-9 else { return }
    let w = normalize(n)
    let m = a + (b - a) * 0.4
    let wm = wa + (wb - wa) * 0.4
    let knots = [(a, wa, power), (m, wm, 0.62 * power), (b, wb, tail * power)]
    for i in 0..<2 {
      let (p, r, s) = knots[i]
      let (q, t, u) = knots[i + 1]
      for sign: Float in [-1, 1] {
        beam(ray(p, rgb, s), ray(q, rgb, u), ray(q + w * (t * sign), rgb, 0))
        beam(ray(p, rgb, s), ray(q + w * (t * sign), rgb, 0), ray(p + w * (r * sign), rgb, 0))
      }
    }
  }
  mutating func star(_ p: V, _ right: V, _ up: V, _ r: Float, _ rgb: V, _ power: Float) {
    guard power > 0.01, r > 0.002 else { return }
    for d in [right, -right, up * 1.5, -up * 1.5] {
      shaft(p, p + d * r, 0.13 * r, 0, rgb + V(repeating: 0.10), power)
    }
  }
  // A ribbon that thins and dims into its tail. Points run tail to head.
  mutating func wake(_ path: [V], _ r: Float, _ rgb: V, _ power: Float) {
    guard path.count > 2, power > 0.004 else { return }
    let last = path.count - 1
    var normal = V(0, 1, 0)
    var row = [Vertex]()
    for i in 0...last {
      let n = cross(path[min(i + 1, last)] - path[max(0, i - 1)], view)
      if length_squared(n) > 1e-10 {
        let next = normalize(n)
        normal = dot(next, normal) < 0 ? -next : next
      }
      let u = Float(i) / Float(last)
      let w = normal * (r * (0.12 + 0.88 * u) * (1 - 0.8 * smooth(u, 0.72, 1)))
      let a = power * u * u * (1 - smooth(u, 0.80, 1))
      let now = [ray(path[i] - w, rgb, 0), ray(path[i], rgb + V(repeating: 0.22 * u), a),
        ray(path[i] + w, rgb, 0)]
      if i > 0 {
        for j in 0..<2 {
          beam(row[j], row[j + 1], now[j + 1])
          beam(row[j], now[j + 1], now[j])
        }
      }
      row = now
    }
  }

  struct Leaf {
    var stem: V  // where the blade meets its stalk
    var tip: V  // unit, stem to tip
    var face: V  // unit, out of the upper surface
    var size: Float
    var hue: Float
    var curl: Float = 0.2
    var magic: Float = 1  // enamelled jewel, falling back to a plain leaf
    var alpha: Float = 1
    var gold: Bool = false
  }

  // A quilted, toothed blade. Veins are real relief, so they catch the sun
  // as the leaf turns; the underside is matte and carries a paler rib.
  mutating func blade(_ l: Leaf, fine: Bool = true) {
    guard l.size > 0.012, l.alpha > 0.01 else { return }
    let rows = fine ? 21 : 7
    let cols = fine ? 8 : 4
    let side = normalize(cross(l.tip, l.face))
    let out = cross(side, l.tip)
    let L = l.size
    let veins: Float = fine ? 7 : 2
    func spine(_ s: Float) -> V {
      let bow = l.curl * (1.5 * s * (1 - s) - 0.62 * s * s * s)
      return l.stem + l.tip * (L * s * (1 - 0.18 * abs(l.curl) * s)) + out * (L * bow)
    }
    func at(_ s: Float, _ x: Float) -> V {
      let ax = abs(x)
      let q = pow(s, 0.70)
      let body = pow(max(0, sin(.pi * q)), 0.88) * (1 - 0.30 * s)
      let saw = s * veins - simd.floor(s * veins)
      let teeth = fine ? 1 + 0.12 * (saw - 0.55) * ax * ax * ax * ax : 1
      let w = L * (l.gold ? 0.35 : 0.29) * body * teeth
      let quilt = cos(2 * .pi * (s * veins - 1.15 * ax)) * smooth(ax, 0.03, 0.4) * (1 - 0.7 * ax)
      let rise = w * (0.50 * pow(ax, 1.4)) + (fine ? L * 0.013 * quilt * body : 0)
      return spine(s) + side * (w * x) + out * rise
        + l.tip * (w * 0.20 * ax)
    }
    var grid = [V]()
    grid.reserveCapacity((rows + 1) * (cols + 1))
    for i in 0...rows {
      for j in 0...cols {
        grid.append(at(Float(i) / Float(rows), 2 * Float(j) / Float(cols) - 1))
      }
    }
    func g(_ i: Int, _ j: Int) -> V { grid[i * (cols + 1) + j] }
    var skin = [Vertex]()
    skin.reserveCapacity(grid.count)
    for i in 0...rows {
      for j in 0...cols {
        let s = Float(i) / Float(rows)
        let x = 2 * Float(j) / Float(cols) - 1
        let ax = abs(x)
        let du = g(min(rows, i + 1), j) - g(max(0, i - 1), j)
        let dv = g(i, min(cols, j + 1)) - g(i, max(0, j - 1))
        var n = cross(du, dv)
        n = length_squared(n) > 1e-14 ? normalize(n) : out
        if dot(n, out) < 0 { n = -n }
        let front = dot(n, view) > 0
        if !front { n = -n }
        let sunlit = max(0, dot(n, sun))
        let half = normalize(sun + view)
        let gloss = pow(max(0, dot(n, half)), 26) * (front ? 0.75 : 0.12)
        let graze = 1 - max(0, dot(n, view))
        let vein = pow(0.5 + 0.5 * cos(2 * .pi * (s * veins - 1.15 * ax)), 5) * smooth(ax, 0.02, 0.2)
        // The jewel colour drifts towards its neighbour at the rim and at
        // grazing angles. A spent leaf keeps the relief in meadow greens.
        let shift = l.hue + 0.10 * s - 0.07 * ax + 0.13 * graze
        var jewel = ShineSkin.hue(shift, 0.93, 0.17 + 0.36 * s + 0.17 * ax)
        jewel += ShineSkin.hue(shift + 0.08, 0.45, 0.40 * vein + 0.36 * graze * graze * graze)
        if l.gold {
          jewel = V(0.62, 0.27, 0.03) + (V(0.98, 0.70, 0.16) - V(0.62, 0.27, 0.03)) * (0.25 * s + 0.75 * ax)
          jewel += ShineSkin.hue(l.hue + 0.5 * s + 0.3 * graze, 0.62, 0.34 * vein + 0.34 * pow(ax, 6) + 0.30 * graze * graze)
        }
        let plain = V(0.10, 0.27, 0.045) + V(0.25, 0.27, 0.035) * (0.5 * s + 0.7 * ax * ax)
          + V(0.23, 0.25, 0.07) * vein
        let paint = plain + (jewel - plain) * l.magic
        let lamp = 0.50 + 0.62 * sunlit + 0.22 * l.magic
        let rgb = paint * lamp * (front ? 1 : 0.70) + V(1, 0.97, 0.86) * gloss
        skin.append(Vertex(position: g(i, j), color: C(simd_min(rgb, V.one), l.alpha)))
      }
    }
    for i in 0..<rows {
      for j in 0..<cols {
        let a = skin[i * (cols + 1) + j]
        let b = skin[i * (cols + 1) + j + 1]
        let c = skin[(i + 1) * (cols + 1) + j + 1]
        let d = skin[(i + 1) * (cols + 1) + j]
        face(a, b, c)
        face(a, c, d)
      }
    }
    // Round-shouldered rib from the cut stalk almost to the point.
    let ribs = fine ? 9 : 4
    let pale = l.gold ? V(1, 0.97, 0.78) : ShineSkin.hue(l.hue + 0.06, 0.30, 0.95)
    let straw = V(0.48, 0.55, 0.20)
    let tone = straw + (pale - straw) * l.magic
    let lean = cross(l.tip, view)
    let across = length_squared(lean) > 1e-6 ? normalize(lean) : side
    var prior: (V, Float)?
    for i in 0...ribs {
      let s = -0.24 + 1.17 * Float(i) / Float(ribs)
      let p = s < 0 ? l.stem + l.tip * (L * s) - out * (L * 0.9 * s * s) : spine(s)
      let r = L * 0.021 * (1 - 0.8 * max(0, s))
      if let (q, k) = prior {
        let dark = C(tone * 0.56, l.alpha)
        let lit = C(simd_min(tone, V.one), l.alpha)
        let a = Vertex(position: q - across * k, color: dark)
        let b = Vertex(position: q + across * k, color: lit)
        let c = Vertex(position: p + across * r, color: lit)
        let d = Vertex(position: p - across * r, color: dark)
        face(a, b, c, 0.012)
        face(a, c, d, 0.012)
      }
      prior = (p, r)
    }
  }

  // A tumbling scrap of leaf or a chip of glass: two folded facets.
  mutating func chip(_ p: V, _ long: V, _ wide: V, _ dark: C, _ lit: C) {
    let n = cross(long, wide)
    guard length_squared(n) > 1e-14 else { return }
    let ridge = Vertex(position: p + normalize(n) * (0.45 * length(wide)), color: lit)
    let a = Vertex(position: p - long, color: dark)
    let b = Vertex(position: p + long, color: lit)
    let c = Vertex(position: p - wide, color: dark)
    let d = Vertex(position: p + wide, color: (dark + lit) * 0.5)
    face(a, c, ridge)
    face(c, b, ridge)
    face(b, d, ridge)
    face(d, a, ridge)
  }
}

extension BattleInk {
  mutating func drawShine(
    _ beat: BattleBeat, root: V, target: V, view: V, right: V, vertical: V, axis: V
  ) -> Bool {
    guard let cue = ShineCue(beat) else { return false }
    guard !cue.missed else { return true }
    // Undo the performance to recover the two marks on the turf.
    let p = cue.caster()
    let near = V(0.6, 0, 0.8)
    let up = V(0, 1, 0)
    let home = root - axis * p.position.y - near * p.position.x - up * p.lift
    var skin = ShineSkin(view)
    if cue.leaf {
      guard cue.age > 8, cue.hit < 0 ? cue.age < 257 : cue.hit < ShineCue.leafSpan else { return true }
      magicalLeaf(cue, home, right, vertical, axis, near, &skin)
    } else {
      guard cue.age > 4, cue.age < ShineCue.flashSpan - 1 else { return true }
      flash(cue, home, root, target, right, vertical, axis, near, &skin)
    }
    skin.paint(&self)
    return true
  }
}

// MARK: - Flash

extension BattleInk {
  private mutating func flash(
    _ m: ShineCue, _ home: V, _ root: V, _ target: V, _ right: V, _ vertical: V, _ axis: V,
    _ near: V, _ skin: inout ShineSkin
  ) {
    let up = V(0, 1, 0)
    let t = m.age
    let b = ShineCue.burst
    let view = skin.view
    let drain = smooth(t, 10, 92)
    let blaze = smooth(t, b - 1, b + 5) * (1 - smooth(t, b + 26, b + 66))
    let after = m.pulse(b + 44, b + 66, b + 78, b + 122)
    let dusk = drain * (1 - smooth(t, b - 1, b + 3)) + 0.42 * after
    let seed = home + axis * 0.94 + up * 0.80 + near * 0.26
    let mid = home + axis * 1.3
    let warm = V(1, 0.80, 0.36)
    let gold = V(1, 0.62, 0.16)

    // The clearing loses its light. A sheet lies over the turf and folds up
    // behind the fighters, who stay lit by the seed alone.
    if dusk > 0.004 {
      var back = V(-view.x, 0, -view.z)
      back = length_squared(back) > 0.001 ? normalize(back) : V(0, 0, -1)
      let across = cross(up, back)
      func sheet(_ x: Float, _ y: Float) -> BattleInk.Vertex {
        let bend = min(y, 2.15)
        let q = V(mid.x, home.y + 0.16, mid.z) + across * x + back * bend + up * max(0, y - 2.15)
        let d = length(q - seed)
        let spill = (1 - smooth(d, 0.25, 1.9)) * (0.30 + 0.25 * sin(t * 0.21) * drain)
        let a = dusk * 0.80 * (1 - 0.62 * max(0, spill))
        return .init(position: q, color: C(0.006, 0.014, 0.052, a))
      }
      let xs: [Float] = [-9, -4, -2.6, -1.8, -1.2, -0.7, -0.25, 0.25, 0.7, 1.2, 1.8, 2.6, 4, 9]
      let ys: [Float] = [-7, -3.4, -2, -1.2, -0.6, 0, 0.6, 1.2, 1.7, 2.15, 2.9, 3.8, 5.4, 10]
      for i in 1..<ys.count {
        for j in 1..<xs.count {
          let q0 = sheet(xs[j - 1], ys[i - 1])
          let q1 = sheet(xs[j], ys[i - 1])
          let q2 = sheet(xs[j], ys[i])
          let q3 = sheet(xs[j - 1], ys[i])
          vertices.append(contentsOf: [q0, q1, q2, q0, q2, q3])
        }
      }
    }

    // A hard shadow leaps out behind each body while the shutter is open.
    if blaze > 0.01 {
      for (mark, reach, wide) in [
        (V(target.x, home.y, target.z), Float(3.1), Float(0.40)),
        (V(root.x, home.y, root.z), Float(-2.3), Float(0.34)),
      ] {
        let n = 12
        var prior: (V, V, Float)?
        for i in 0...n {
          let u = Float(i) / Float(n)
          let w = wide * (0.72 + 0.85 * u + 0.22 * sin(u * 7) * (1 - u))
          let c = mark + axis * (reach * u) + up * 0.105
          let a = 0.72 * blaze * (1 - u) * smooth(u, -0.1, 0.1)
          if let (q, r, k) = prior {
            for s: Float in [-1, 1] {
              let edge = near * s
              let dark = C(0.02, 0.016, 0.06, k)
              let far = C(0.02, 0.016, 0.06, a)
              let q0 = Vertex(position: q, color: dark)
              let q1 = Vertex(position: q + r * s * 0.72, color: dark)
              let c0 = Vertex(position: c, color: far)
              let c1 = Vertex(position: c + edge * (w * 0.72), color: far)
              let q2 = Vertex(position: q + r * s, color: C(0.02, 0.016, 0.06, 0))
              let c2 = Vertex(position: c + edge * w, color: C(0.02, 0.016, 0.06, 0))
              vertices.append(contentsOf: [q0, q1, c1, q0, c1, c0, q1, q2, c2, q1, c2, c1])
            }
          }
          prior = (c, near * w, a)
        }
      }
    }

    // Daylight comes off the grass in threads and spirals up into the seed.
    let draw = m.pulse(8, 26, 84, 101)
    if draw > 0.004 {
      for i in 0..<18 {
        let k = Float(i)
        let cycle = (t - 8 - 2.7 * k) / 47
        guard cycle > 0 else { continue }
        let u = cycle - simd.floor(cycle)
        guard cycle < 1.9 else { continue }
        let a0 = k * 2.39996
        let reach = 1.5 + 0.75 * abs(sin(k * 3.7))
        func along(_ v: Float) -> V {
          let v = min(1, max(0, v))
          let pull = v * v * (3 - 2 * v)
          let a = a0 + 3.6 * v * v
          let r = reach * (1 - pull) + 0.03
          let ground = V(seed.x, home.y + 0.13, seed.z)
          let radial = axis * cos(a) + near * sin(a)
          return ground + radial * r + up * ((seed.y - home.y - 0.13) * pow(pull, 1.7))
        }
        let path = (0...11).map { along(u * 1.18 - 0.30 * (1 - Float($0) / 11)) }
        let power = draw * sin(.pi * min(1, u * 1.04)) * 1.25
        skin.wake(path, 0.034, i % 3 == 0 ? V(0.55, 0.85, 1) : gold, power)
        if u < 0.84 { skin.star(path[11], right, vertical, 0.085, warm, power) }
      }
    }

    // Eight smoked-glass petals hinge on a brass collar behind the seed.
    let made = m.pulse(16, 44, b + 82, b + 112)
    let ajar = m.pulse(28, 52, 70, 92)
    let open = smooth(t, b - 1, b + 4)
    let shut = m.pulse(b + 62, b + 92, 400, 500)
    let ring = open * exp(-max(0, t - b - 3) * 0.10) * sin((t - b) * 0.72)
    let angle = 0.36 * ajar + (1.72 + 0.20 * ring) * open * (1 - 0.72 * shut)
    let squeeze = m.pulse(82, 100, b - 3, b)
    let bud = (0.27 - 0.045 * squeeze) * made
    let pole = normalize(axis * 0.80 + up * 0.38 + near * 0.46)
    let e1 = normalize(cross(up, pole))
    let e2 = cross(pole, e1)
    let hot = max(0, 0.16 + 0.70 * drain - 0.42 * squeeze + 1.8 * blaze) * made
      * (1 - smooth(t, b + 60, b + 100))
    let shiver = squeeze * 0.010 * sin(t * 2.3)
    let core = seed + e1 * shiver
    if bud > 0.01 {
      for i in 0..<8 {
        let turn = Float(i) * .pi / 4 + 0.008 * t + 0.42 * open
        petal(
          core, pole, e1 * cos(turn) + e2 * sin(turn), bud, angle + 0.05 * sin(Float(i) * 2.6) * open,
          hot, made * (1 - smooth(t, b + 92, b + 112)), &skin)
      }
      // Seams leak while it charges. The slits sweep like a lighthouse.
      let leak = (0.25 + 0.75 * drain) * made * (1 - squeeze * 0.72) * (1 - open)
      for i in 0..<8 {
        let turn = (Float(i) + 0.5) * .pi / 4 + 0.008 * t
        let out = e1 * cos(turn) + e2 * sin(turn)
        let d = normalize(out + pole * (0.35 + 0.5 * sin(Float(i) * 1.9)))
        let long = 0.36 + 0.34 * abs(sin(t * 0.061 + Float(i) * 1.7))
        skin.shaft(core + d * bud * 0.7, core + d * (bud + long), 0.016, 0.085, warm, 0.66 * leak)
      }
    }
    skin.halo(core, right, vertical, 0.80 + 0.9 * blaze, gold, 0.34 * hot + 0.12 * blaze, behind: blaze < 0.02)
    // Shut, only the seams may shine. Open, the naked seed whites out.
    let bare = max(open * (1 - 0.6 * shut), 0.55 * ajar)
    skin.glow(core, right, vertical, 0.20 + 0.50 * blaze, min(1.0, hot) * bare)
    skin.glow(core, right, vertical, 0.13 * made, 0.5 * drain * (1 - open) * (1 - bare))

    // Peak. Rays rake down the lane from between the petals and a thin
    // shell of light runs through both fighters and out over the trees.
    if blaze > 0.004 {
      let swell = smooth(t, b, b + 13)
      for i in 0..<30 {
        let k = Float(i)
        let a = k * 2.39996 + 0.0062 * (t - b) * (i % 2 == 0 ? 1 : -1)
        let cone = 0.16 + 1.62 * abs(sin(k * 1.37))
        let d = pole * cos(cone) + (e1 * cos(a) + e2 * sin(a)) * sin(cone)
        let long = (1.3 + 2.3 * abs(sin(k * 4.31))) * (0.35 + 0.65 * swell)
        let flicker = 0.80 + 0.20 * sin(t * 0.19 + k * 2.1)
        let tone = i % 5 == 0 ? V(0.62, 0.84, 1) : warm
        skin.shaft(
          core + d * 0.10, core + d * long, 0.022, 0.10 + 0.15 * abs(cos(k * 2.2)), tone,
          0.60 * blaze * flicker)
      }
      // Overexposure: a veil in front of the fighters, thickest at the seed.
      let veil = smooth(t, b, b + 5) * (1 - smooth(t, b + 9, b + 40))
      let front = core + view * 3.7
      skin.halo(front, right, vertical, 3.6, V(1, 0.93, 0.76), 0.15 * veil)
      skin.halo(front, right, vertical, 7, V(1, 0.96, 0.86), 0.07 * veil)
      for s: Float in [-1, 1] {
        skin.shaft(core, core + right * (2.9 * s), 0.055, 0.02, V(1, 0.9, 0.66), 0.95 * veil)
        skin.shaft(core, core + vertical * (1.25 * s), 0.045, 0.015, V(1, 0.9, 0.66), 0.7 * veil)
      }
    }
    let run = (t - b) / 34
    if run > 0, run < 1 {
      let r = 0.2 + 4.4 * run * (1.7 - 0.7 * run)
      let power = 0.62 * (1 - run) * (1 - run)
      let n = 30
      let rows = 9
      func shell(_ i: Int, _ j: Int) -> BattleInk.Vertex {
        let a = Float(i) * 2 * .pi / Float(n)
        let c = Float(j) / Float(rows) * 1.75
        let d = axis * cos(c) + (near * cos(a) + up * sin(a)) * sin(c)
        let rim = 1 - abs(dot(d, view))
        var q = core + d * r
        q.y = max(home.y + 0.03, q.y)
        let edge = 1 - smooth(Float(j) / Float(rows), 0.72, 1)
        return skin.ray(q, V(1, 0.87, 0.56), power * pow(rim, 5) * edge)
      }
      for j in 0..<rows {
        for i in 0..<n {
          let q0 = shell(i, j)
          let q2 = shell(i + 1, j + 1)
          skin.beam(q0, shell(i + 1, j), q2)
          skin.beam(q0, q2, shell(i, j + 1))
        }
      }
    }

    // What the target still sees: the shutter burned into its eyes. The
    // prints sink, drift and swap to their complementary colours.
    let face = target + up * 0.46 - axis * 0.52 + near * 0.14
    for i in 0..<5 {
      let k = Float(i)
      let life = (t - b - 22 - 9 * k) / (72 - 4 * k)
      guard life > 0, life < 1 else { continue }
      let a = k * 1.2566 + 0.030 * (t - b)
      let drift = near * (0.30 * cos(a)) - axis * (0.27 * sin(a))
      let p = face + drift + up * (0.13 * sin(a * 2 + k) + 0.12 - 0.16 * life)
      ghost(p, right, vertical, 0.175 - 0.021 * k, life, k, &skin)
    }

    // Spent light settles out of the air as pollen and goes cold.
    for i in 0..<46 {
      let k = Float(i)
      let life = (t - b - 6 - 0.55 * k) / (66 + 26 * abs(sin(k * 2.7)))
      guard life > 0, life < 1 else { continue }
      let a = k * 2.39996
      let r = (0.35 + 1.75 * abs(sin(k * 5.3))) * (1 - pow(1 - life, 3))
      let flutter = near * (0.07 * sin(t * 0.09 + k))
      let start = core + axis * (r * (0.55 + 0.75 * cos(a))) + near * (r * 0.78 * sin(a)) + flutter
      let lift = 0.62 * abs(cos(k * 3.1)) * (1 - pow(1 - life, 2)) - 1.45 * life * life
      let p = V(start.x, max(home.y + 0.07, start.y + lift), start.z)
      let power = smooth(life, 0, 0.08) * (1 - smooth(life, 0.55, 1))
      let blink = 0.62 + 0.38 * sin(t * 0.27 + k * 1.7)
      let tone = i % 4 == 0 ? V(0.5, 0.80, 1) : gold
      skin.halo(p, right, vertical, 0.062 + 0.045 * abs(sin(k * 1.9)), tone + V(repeating: 0.2), 1.4 * power * blink, sides: 8)
      if i % 9 == 0 { skin.star(p, right, vertical, 0.12, tone, power * blink) }
    }

    // The renderer's own contact light, held at its first tick so the grass
    // glows without being knocked flat. One rise and one fall, no strobing.
    let lamp = 0.34 * drain * made * (1 - 0.6 * squeeze) * (1 - open) + 0.62 * blaze
    if lamp > 0.01 {
      illuminate(
        Impact(
          source: C(core, 1.01), impulse: C(axis, lamp),
          tint: C(1 + 1.2 * blaze, 0.70 + 1.15 * blaze, 0.24 + 1.0 * blaze, 1)))
    } else {
      illuminate(Impact(tint: C(0.42, 0.30, 0.10, 1)))
    }
    let front = home + axis * (0.7 + 2.9 * smooth(t, b, b + 26)) + up * 0.1
    bend(axis, C(front, 0.17 * m.arc(t, b, b + 30)), C(seed - up * 0.6, 0.10 * draw))
  }

  // One shutter blade: a lune of the shell, swung out about its foot. The
  // smoked back shows a brass edge, the inside is mirror gold.
  private func petal(
    _ center: V, _ pole: V, _ out: V, _ r: Float, _ swing: Float, _ hot: Float, _ alpha: Float,
    _ skin: inout ShineSkin
  ) {
    let side = cross(pole, out)
    let hinge = center - pole * (r * 0.88) + out * (r * 0.30)
    let c = cos(swing)
    let s = sin(swing)
    func turn(_ v: V) -> V {
      let x = dot(v, out)
      let y = dot(v, pole)
      return out * (x * c + y * s) + pole * (y * c - x * s) + side * dot(v, side)
    }
    let rows = 9
    let cols = 4
    func at(_ i: Int, _ j: Int) -> (V, V) {
      let v = 0.30 + 2.80 * Float(i) / Float(rows)
      let w = (2 * Float(j) / Float(cols) - 1) * 0.43
      let n = -pole * cos(v) + (out * cos(w) + side * sin(w)) * sin(v)
      return (hinge + turn(center + n * r * (1 + 0.10 * sin(v)) - hinge), turn(n))
    }
    func tint(_ q: (V, V), _ i: Int, _ j: Int) -> BattleInk.Vertex {
      let outside = dot(q.1, skin.view) > 0
      let n = outside ? q.1 : -q.1
      let gloss = pow(max(0, dot(n, normalize(skin.sun + skin.view))), 34)
      let rim = pow(1 - max(0, dot(n, skin.view)), 3)
      let trim = j == 0 || j == cols || i == rows
      var rgb: V
      if outside {
        rgb = V(0.030, 0.034, 0.095) + V(0.055, 0.08, 0.20) * max(0, dot(n, skin.sun))
        if trim { rgb = V(0.78, 0.47, 0.13) * (0.5 + 0.6 * max(0, dot(n, skin.sun))) }
        rgb += V(0.18, 0.30, 0.66) * rim * 0.45 + V(1, 0.93, 0.8) * gloss
        rgb += V(1, 0.45, 0.08) * (0.10 * min(1.6, hot))
      } else {
        let h = min(1, 0.34 + 0.6 * hot)
        rgb = V(0.62, 0.34, 0.07) + (V(1, 0.90, 0.58) - V(0.62, 0.34, 0.07)) * h
        // Fluted mirror: a dark seam down the middle, amber at the foot.
        let flute = 1 - 0.26 * smooth(1 - abs(2 * Float(j) / Float(cols) - 1), 0.4, 1)
        let foot = smooth(Float(i) / Float(rows), 0, 0.75)
        rgb = rgb * V(1, 0.72 + 0.28 * foot, 0.40 + 0.60 * foot) * (flute * (0.62 + 0.40 * foot))
        rgb = rgb * (0.80 + 0.28 * max(0, dot(n, skin.sun))) + V(1, 0.95, 0.8) * gloss
        if trim { rgb = rgb * 0.4 + V(0.88, 0.56, 0.17) * 0.6 }
      }
      return .init(position: q.0, color: C(simd_min(rgb, V.one), alpha))
    }
    var row = (0...cols).map { tint(at(0, $0), 0, $0) }
    for i in 1...rows {
      let next = (0...cols).map { tint(at(i, $0), i, $0) }
      for j in 0..<cols {
        skin.face(row[j], row[j + 1], next[j + 1])
        skin.face(row[j], next[j + 1], next[j])
      }
      row = next
    }
  }

  private func ghost(
    _ p: V, _ right: V, _ up: V, _ size: Float, _ life: Float, _ seed: Float,
    _ skin: inout ShineSkin
  ) {
    let fade = smooth(life, 0, 0.16) * (1 - smooth(life, 0.55, 1))
    let r = size * (1.25 - 0.40 * life)
    let swap = smooth(life, 0.12, 0.6)
    let bruise = V(0.27, 0.06, 0.40) + V(0.02, 0.05, 0.30) * sin(seed * 2)
    let ember = V(1, 0.82, 0.30)
    let rim = ember + (ShineSkin.hue(0.42 + 0.09 * sin(seed * 2.6), 0.75, 0.95) - ember) * swap
    let q = p + skin.view * 0.10
    let n = 40
    // The open shutter seen by a tired eye: round, bruised, out of focus.
    func ringed(_ i: Int, _ k: Float) -> V {
      let a = Float(i) * 2 * .pi / Float(n)
      let b = a + seed + 0.7 * life
      return q + (right * cos(b) + up * sin(b)) * (r * k * (1 + 0.035 * sin(3 * a + life * 9)))
    }
    for i in 0..<n {
      func dark(_ j: Int, _ k: Float, _ a: Float) -> Vertex {
        Vertex(position: ringed(j, k), color: C(bruise, a * fade))
      }
      func lit(_ j: Int, _ k: Float, _ a: Float) -> Vertex { skin.ray(ringed(j, k), rim, a * fade) }
      let j = i + 1
      skin.face(Vertex(position: q, color: C(bruise, 0.66 * fade)), dark(i, 0.62, 0.56), dark(j, 0.62, 0.56))
      skin.face(dark(i, 0.62, 0.56), dark(i, 1, 0), dark(j, 1, 0))
      skin.face(dark(i, 0.62, 0.56), dark(j, 1, 0), dark(j, 0.62, 0.56))
      for (k0, k1, a0, a1) in [(Float(0.58), Float(0.80), Float(0), Float(0.62)), (0.80, 1.30, 0.62, 0)] {
        skin.beam(lit(i, k0, a0), lit(i, k1, a1), lit(j, k1, a1))
        skin.beam(lit(i, k0, a0), lit(j, k1, a1), lit(j, k0, a0))
      }
    }
  }
}

// MARK: - Magical Leaf

private struct LeafRoute {
  typealias V = BattleInk.V
  let m: ShineCue
  let home, axis, near: V
  let up = V(0, 1, 0)
  var ground: V { home + axis * 2.6 }
  var hub: V { home - axis * 0.26 - near * 0.20 + up * 1.20 }

  static func hue(_ i: Int) -> Float { 0.30 + 0.70 * Float((i * 7) % 12) / 12 }

  struct Place { var p, d: V; var size: Float }

  func slot(_ i: Int, _ t: Float) -> V {
    let a = Float(i) * .pi / 6 + 0.016 * t
    return across * cos(a) + up * sin(a)
  }
  // The wheel is turned three quarters to the lens, a halo behind the head.
  var facing: V { simd_normalize(axis * 0.52 + near * 0.85 + up * 0.10) }
  var across: V { simd_normalize(cross(up, facing)) }

  // Before the hit. Shoot, helix, wheel, and for the even leaves a long
  // hook out over the sideline into a ring around the opponent.
  func wait(_ i: Int, _ t: Float) -> Place {
    let k = Float(i)
    let a0 = k * .pi / 6
    let grow = smooth(t, 9 + 1.6 * k, 40 + 1.6 * k)
    let climb = smooth(t, 46 + 1.1 * k, 108 + 0.8 * k)
    let wheel = smooth(t, 88 + k, 128 + k)
    let a = a0 + 6.9 * climb
    let ring = near * cos(a) + axis * sin(a)
    let r = 0.80 - 0.10 * climb + 0.10 * sin(.pi * climb)
    let y = 0.03 + (0.45 + 0.85 * Float((i * 5) % 12) / 11) * climb
    let whirl = home + ring * r + up * y
    let bank = normalize(cross(ring, up) * -1 + up * 0.35)
    let sprout = normalize(up + ring * (0.30 + 0.16 * sin(t * 0.13 + k)))
    var d = sprout + (bank - sprout) * smooth(climb, 0, 0.32)
    let spoke = slot(i, t)
    let seat = hub + spoke * 0.34
    d += (normalize(spoke + facing * 0.34) - d) * wheel
    var p = whirl + (seat - whirl) * wheel
    var size = 0.56 * grow * (0.92 + 0.12 * sin(k * 2.3))
    if i % 2 == 0 {
      let u = smooth(t, 110 + 3.2 * k, 150 + 3.2 * k)
      let c = 2.1 * k + 0.050 * t
      let round = near * cos(c) - axis * sin(c)
      let orbit = ground + round * 1.02 + up * (0.62 + 0.34 * sin(c * 0.5 + k))
      let hook = near * ((i % 4 == 0 ? 1.0 : -0.75) * 4 * u * (1 - u)) + up * (1.7 * u * (1 - u))
      p = p + (orbit - p) * u + hook
      let chase = normalize(-near * sin(c) - axis * cos(c) + up * 0.16 * cos(c * 0.5 + k))
      d += (chase - d) * u
      size *= 1 - 0.10 * u
    }
    return Place(p: p, d: length_squared(d) > 1e-6 ? normalize(d) : up, size: size * m.fade)
  }

  // Where each cut lands, spread over the body and never twice in a row
  // from the same side.
  func mark(_ i: Int) -> V {
    let k = Float(i)
    return ground - axis * (0.20 + 0.10 * cos(k * 2.9)) + near * (0.23 * sin(k * 2.1))
      + up * (0.34 + 0.40 * abs(sin(k * 1.83)))
  }
  func leave(_ i: Int) -> V {
    let k = Float(i)
    return normalize(
      axis * (0.42 + 0.95 * sin(k * 2.9)) + near * ((i % 2 == 0 ? -1 : 1) * (0.45 + 0.65 * abs(cos(k * 1.3))))
        + up * (0.55 + 0.35 * cos(k * 1.7)))
  }

  // After the hit. Accelerate through the mark, sail on, then lose the
  // spell and rock down to the grass like any other leaf.
  func strike(_ i: Int, _ h: Float, _ from: V) -> V {
    let at = m.arrival(i)
    let m1 = mark(i)
    let out = leave(i)
    if h < at {
      let u = max(0, h / at)
      let v = u * u * (1.6 - 0.6 * u)
      let turn = m1 - out * 0.95 + up * 0.10
      let w = 1 - v
      return from * (w * w) + turn * (2 * w * v) + m1 * (v * v)
    }
    let t = h - at
    let sail = m1 + out * (1.18 * (1 - exp(-t / 5.5)))
    let k = Float(i)
    let drop = max(0, t - 9)
    let swing = near * (0.17 * sin(0.17 * drop + k)) * smooth(drop, 0, 9)
      + axis * (0.11 * cos(0.15 * drop + 2 * k) - 0.11 * cos(2 * k)) * smooth(drop, 0, 9)
    var p = sail + swing - up * (0.0245 * drop * smooth(drop, 0, 12) + 0.012 * abs(sin(0.17 * drop + k)))
    p.y = max(home.y + 0.075 + 0.012 * k.truncatingRemainder(dividingBy: 3), p.y)
    return p
  }

  func queen(_ h: Float) -> V {
    let from = hub + axis * 0.24
    let aim = ground - axis * 0.30 + near * 0.24 + up * 0.54
    let coil = smooth(h, 6, ShineCue.queenLaunch)
    let drawn = from - axis * (0.34 * coil) + up * (0.26 * coil)
    let u = min(1, max(0, (h - ShineCue.queenLaunch) / (ShineCue.queen - ShineCue.queenLaunch)))
    let v = u * u * (1.5 - 0.5 * u)
    return drawn + (aim - drawn) * v + up * (0.42 * v * (1 - v)) + near * (0.62 * v * (1 - v))
  }
}

extension BattleInk {
  private mutating func magicalLeaf(
    _ m: ShineCue, _ home: V, _ right: V, _ vertical: V, _ axis: V, _ near: V,
    _ skin: inout ShineSkin
  ) {
    let up = V(0, 1, 0)
    let t = m.age
    let h = m.hit
    let way = LeafRoute(m: m, home: home, axis: axis, near: near)
    let view = skin.view
    let clear = 1 - smooth(h, 62, ShineCue.leafSpan - 1)
    let queenIn = smooth(t, 106, 140) * m.fade
    let queenHit = h < 0 ? -1 : h - ShineCue.queen

    // Each shoot parts the turf in a little lit collar.
    let sow = m.pulse(9, 26, 58, 92) * (1 - smooth(h, 0, 8))
    if sow > 0.01 {
      for i in 0..<ShineCue.count {
        let k = Float(i)
        let a = k * .pi / 6
        let p = home + (near * cos(a) + axis * sin(a)) * 0.80
        let open = smooth(t, 6 + 1.6 * k, 20 + 1.6 * k) * sow
        let tone = ShineSkin.hue(LeafRoute.hue(i), 0.72, 0.9)
        skin.halo(p + up * 0.11, near, axis, 0.27 * open, tone, 0.42 * open)
        for j in 0..<5 {
          let b = Float(j) * 1.2566 + k
          let o = near * cos(b) + axis * sin(b)
          let q = p + o * (0.085 * open) + up * (0.055 * open)
          skin.chip(
            q, normalize(o + up * 0.9) * (0.062 * open), cross(up, o) * (0.026 * open),
            C(0.12, 0.075, 0.03, 1), C(0.36, 0.42, 0.10, 1))
        }
      }
    }

    // The jewelled dozen.
    for i in 0..<ShineCue.count {
      let k = Float(i)
      let held = way.wait(i, t)
      let hue = LeafRoute.hue(i)
      let tone = ShineSkin.hue(hue, 0.80, 0.95)
      var l = ShineSkin.Leaf(stem: held.p, tip: held.d, face: up, size: held.size, hue: hue + 0.0011 * m.time)
      var path = [V]()
      var speed: Float = 0
      if h < 0 {
        for j in 0...11 { path.append(way.wait(i, t - 1.25 * Float(11 - j)).p) }
        speed = length(path[11] - path[8]) / 3.75
        let spoke = way.slot(i, t)
        // Upper surfaces look out of the helix, then face down the lane.
        let a = k * .pi / 6 + 6.9 * smooth(t, 46 + 1.1 * k, 108 + 0.8 * k)
        let outward = near * cos(a) + axis * sin(a)
        let wheel = smooth(t, 88 + k, 128 + k)
        let u = i % 2 == 0 ? smooth(t, 110 + 3.2 * k, 150 + 3.2 * k) : 0
        var n = outward * -1 + up * 0.5
        n += (way.facing - spoke * 0.34 - n) * wheel
        let swing: Float = 0.35 * sin(0.11 * t + k)
        let aim: V = up * 0.75 + view * 0.45 + near * swing
        n += (normalize(aim) - n) * u
        l.face = n
        l.curl = 0.30 - 0.12 * wheel + 0.05 * sin(t * 0.11 + k)
        // Unroll from a tight bud.
        l.curl += 0.9 * (1 - smooth(t, 18 + 1.6 * k, 50 + 1.6 * k))
      } else {
        let at = m.arrival(i)
        for j in 0...11 { path.append(way.strike(i, max(0, h - 0.62 * Float(11 - j)), held.p)) }
        let p = path[11]
        let q = way.strike(i, h + 0.5, held.p)
        speed = length(q - p) * 2
        let since = h - at
        let aim = q - p
        let steer = length_squared(aim) > 1e-7 ? normalize(aim) : held.d
        let lead = smooth(h, 0, 3)
        l.stem = p
        l.tip = held.d + (steer - held.d) * lead
        let spin = 0.9 * h + k
        l.face = up + (near * cos(spin) + up * sin(spin) + axis * 0.2 - up) * lead
        l.size = held.size + (0.54 - held.size) * smooth(h, 0, 3)
        // Flutter: the blade lies across the swing and tips either way.
        let loose = smooth(since, 7, 17)
        if loose > 0 {
          let b = k * 2.4 + 0.035 * since
          let rock = 0.55 * sin(0.17 * max(0, since - 9) + k) * smooth(p.y - home.y, 0.09, 0.28)
          let lie = normalize(near * cos(b) + axis * sin(b) + up * rock * 0.6)
          l.tip += (lie - l.tip) * loose
          l.face += (normalize(up + near * rock) - l.face) * loose
        }
        l.magic = 1 - smooth(since, 6, 26)
        l.curl = 0.12 + 0.26 * loose
        l.alpha = clear
        l.size *= 0.72 + 0.28 * clear
        // The cut itself: a bright tapered chord through the body.
        let slash = smooth(since, -0.6, 1) * (1 - smooth(since, 2, 11))
        if slash > 0.01 {
          let c = way.mark(i) - axis * 0.10 + view * 0.20
          let d = way.leave(i)
          let long = 0.42 + 0.24 * smooth(since, 0, 5)
          skin.shaft(c, c + d * long, 0.045 * slash, 0, tone + V(repeating: 0.4), 1.15 * slash)
          skin.shaft(c, c - d * long, 0.045 * slash, 0, tone + V(repeating: 0.4), 1.15 * slash)
          for j in 0..<4 {
            let f = Float(j) + 4 * k
            let v = d * (0.050 + 0.03 * sin(f)) + near * (0.036 * cos(f * 2.4)) + up * (0.05 * abs(sin(f * 1.7)))
            let s = max(0, since)
            let q = c + v * s - up * (0.0024 * s * s)
            skin.star(q, right, vertical, 0.075 * slash, tone, slash)
          }
        }
      }
      // Keep the three axes honest after blending.
      l.tip = length_squared(l.tip) > 1e-5 ? normalize(l.tip) : up
      l.face -= l.tip * dot(l.face, l.tip)
      if length_squared(l.face) < 1e-4 {
        l.face = cross(l.tip, abs(l.tip.y) < 0.9 ? up : near)
      }
      l.face = normalize(l.face)
      let rush = smooth(speed, 0.010, 0.075) * l.magic * l.alpha
      skin.wake(path, 0.075 * (h < 0 ? 1 : 1.25), tone, 0.95 * rush)
      skin.halo(l.stem + l.tip * (0.5 * l.size), right, vertical, 0.36 * min(1, l.size / 0.4),
        tone, 0.30 * l.magic * l.alpha * m.fade, behind: true, sides: 14)
      skin.blade(l)
      if h < 0 || h < m.arrival(i) {
        let wink = pow(0.5 + 0.5 * sin(0.10 * t + 1.7 * k), 10) * smooth(t, 60, 90) * m.fade
        skin.star(l.stem + l.tip * (0.86 * l.size) + view * 0.05, right, vertical, 0.13, tone, wink)
      }
    }

    // The queen opens in the hub, gold with a prism rim.
    if queenIn > 0.01 && queenHit < 2 {
      let p = way.queen(h)
      let q = way.queen(h + 0.4)
      let flying = h < 0 ? 0 : smooth(h, ShineCue.queenLaunch, ShineCue.queenLaunch + 3)
      let steer = length_squared(q - p) > 1e-7 ? normalize(q - p) : axis
      let rest = normalize(axis * 0.42 + up * 0.88 + near * 0.05 * sin(t * 0.08))
      let tip = normalize(rest + (steer - rest) * flying)
      let roll = 0.25 * sin(t * 0.06) + 0.55 * flying * sin(0.42 * max(0, h - ShineCue.queenLaunch))
      var n = normalize(near + axis * 0.25) * cos(roll) + normalize(cross(near, tip)) * sin(roll)
      n = normalize(n - tip * dot(n, tip))
      let size = (0.74 + 0.10 * flying) * (h < 0 ? queenIn : max(queenIn, smooth(h, 0, 8)))
      let ends = 1 - smooth(queenHit, 0, 2)
      skin.halo(p + tip * 0.3, right, vertical, 0.95, V(1, 0.60, 0.13), 0.50 * queenIn * ends, behind: true)
      if flying > 0 {
        let path = (0...14).map { way.queen(max(ShineCue.queenLaunch - 2, h - 0.55 * Float(14 - $0))) }
        skin.wake(path, 0.24, V(1, 0.66, 0.16), 0.85 * flying * ends)
        for s: Float in [-1, 1] {
          let coil = path.enumerated().map { j, c in
            let a = 0.9 * h - 0.42 * Float(j)
            return c + (near * cos(a) + up * sin(a)) * (0.16 * s)
          }
          skin.wake(coil, 0.05, ShineSkin.hue(0.55 + 0.3 * s, 0.7, 1), flying * ends)
        }
      }
      skin.blade(
        .init(stem: p - tip * (0.42 * size), tip: tip, face: n, size: size, hue: 0.1 + 0.004 * m.time,
          curl: 0.16, alpha: ends, gold: true))
    }

    // It breaks open on the chest: a corolla of light, then shards of gold
    // that turn green as they fall.
    let heart = way.ground - axis * 0.10 + up * 0.52
    if queenHit >= 0 {
      let s = queenHit
      let pop = smooth(s, 0, 2) * (1 - smooth(s, 5, 20))
      let grow = 1 - exp(-s / 5)
      let c = heart + view * 0.30
      if pop > 0.004 {
        skin.glow(c, right, vertical, 0.34 + 0.32 * grow, 1.0 * pop)
        skin.halo(c, right, vertical, 1.5, V(1, 0.52, 0.10), 0.42 * pop)
        for i in 0..<12 {
          let k = Float(i)
          let a = k * .pi / 6 + 0.012 * s
          let d = normalize(right * cos(a) + vertical * sin(a) - axis * 0.12)
          let long = (i % 2 == 0 ? 1.32 : 0.86) * grow
          // Leaf-shaped petals with a rib, a shoulder and a drawn-out point.
          let tone = ShineSkin.hue(LeafRoute.hue(i), 0.80, 1)
          let w = normalize(cross(d, view)) * (0.17 * long)
          let curl = normalize(cross(d, view)) * (0.10 * long)
          var last: [BattleInk.Vertex]?
          for j in 0...8 {
            let u = Float(j) / 8
            let q = c + d * (0.10 + u * long) + curl * (u * u)
            let wide = pow(sin(.pi * pow(u, 0.8)), 1.1)
            let hot = V(1, 0.88, 0.55) * (1 - smooth(u, 0, 0.45))
            let a = pop * (1 - 0.55 * u)
            let now = [
              skin.ray(q - w * wide, tone, 0.62 * a), skin.ray(q - w * wide * 0.55, tone, 0.30 * a),
              skin.ray(q, tone + hot + V(repeating: 0.2), 0.85 * a),
              skin.ray(q + w * wide * 0.55, tone, 0.30 * a), skin.ray(q + w * wide, tone, 0.62 * a),
            ]
            if let prior = last {
              for e in 0..<4 {
                skin.beam(prior[e], prior[e + 1], now[e + 1])
                skin.beam(prior[e], now[e + 1], now[e])
              }
            }
            last = now
          }
        }
      }
      let run = smooth(s, 0, 24)
      if run < 1 {
        spiral(
          V(heart.x, home.y + 0.16, heart.z), axis: up, progress: max(0.001, run), radius: 0.3 + 1.35 * run,
          pitch: 0.10, tint: C(1, 0.74, 0.25, 0.62), count: 3)
      }
      for i in 0..<30 {
        let k = Float(i)
        let a = k * 2.39996
        let force = 0.050 + 0.062 * abs(sin(k * 3.9))
        let reach = 9 * (1 - exp(-s / 9))
        let d = near * cos(a) + axis * (0.45 + 0.8 * sin(a))
        var p = heart + d * (force * reach) + up * ((0.055 + 0.05 * abs(cos(k * 2.2))) * reach)
        p -= up * (0.00125 * s * s)
        p += near * (0.05 * sin(0.2 * s + k))
        let rest = p.y < home.y + 0.075
        if rest { p.y = home.y + 0.075 }
        let turn = rest ? k : 0.21 * s + k
        let d1 = normalize(near * cos(turn) + axis * sin(turn) + up * (rest ? 0.1 : 0.7 * sin(turn * 1.3)))
        var f = up * 0.8 + axis * (rest ? 0 : cos(turn)) + near * (rest ? 0 : 0.6 * sin(turn))
        f -= d1 * dot(f, d1)
        guard length_squared(f) > 1e-4 else { continue }
        skin.blade(
          .init(
            stem: p, tip: d1, face: normalize(f), size: (0.10 + 0.07 * abs(sin(k * 5.1))) * smooth(s, 0, 2),
            hue: LeafRoute.hue(i % 12), curl: 0.3, magic: 1 - smooth(s, 8, 28), alpha: clear,
            gold: i % 3 == 0), fine: false)
      }
      for i in 0..<18 {
        let k = Float(i)
        let life = (s - 5 - 1.1 * k) / 30
        guard life > 0, life < 1 else { continue }
        let a = k * 2.4 + life
        let p = heart + (near * cos(a) + axis * sin(a)) * (0.30 + 0.5 * abs(sin(k))) + up * (0.7 * life - 0.25)
        let tone = ShineSkin.hue(LeafRoute.hue(i % 12), 0.8, 1)
        skin.halo(p, right, vertical, 0.075, tone + V(repeating: 0.25), 1.3 * sin(.pi * life), sides: 8)
      }
    }

    // Lights. The flurry is one soft swell; only the queen gets the full
    // contact shock.
    let mint = C(0.24, 0.85, 0.52, 1)
    if queenHit >= 0 {
      illuminate(
        Impact(source: C(heart, queenHit + 1), impulse: C(normalize(axis - up * 0.2), 1.15), tint: C(1, 0.62, 0.17, 1)))
    } else if h >= 4 {
      illuminate(Impact(source: C(heart, h - 3), impulse: C(axis, 0.60), tint: C(0.42, 0.85, 0.72, 1)))
    } else {
      illuminate(Impact(tint: mint))
    }
    let orbit = smooth(t, 128, 172) * m.fade * (1 - smooth(h, 20, 34))
    let swirl = m.pulse(50, 74, 104, 136) * (1 - smooth(h, 0, 8))
    let c = 0.050 * t
    let gust = way.ground + (near * cos(c) - axis * sin(c)) * 0.9 + up * 0.1
    let wave = queenHit < 0 ? 0 : m.arc(queenHit, 0, 26)
    bend(
      axis, C(home + (near * cos(0.11 * t) + axis * sin(0.11 * t)) * 0.7 + up * 0.1, 0.42 * swirl),
      C(gust, 0.30 * orbit), C(way.ground + axis * (1.1 * smooth(queenHit, 0, 24)) + up * 0.1, 0.42 * wave))
  }
}
