import simd

// Psycho Boost. Two strands climb out of the turf around the user, unwind into
// a gimbal and hold a loose crystal shut while it overloads. The HP edge lets
// it go. The same strands corkscrew after it, cage whatever it hit in mid air,
// then snap, and everything that was hanging weightless comes down at once.
private struct Strike {
  typealias V = BattleInk.V
  static let blow: Float = 7
  static let snap: Float = 23  // on the clock that starts at the blow
  static let land: Float = 31
  static let near = V(0.6, 0, 0.8)
  static let up = V(0, 1, 0)

  let age, h, side, span: Float
  let knockout: Bool

  init?(_ beat: BattleBeat) {
    guard beat.move.rawValue == "psycho boost" else { return nil }
    age = beat.age
    h = beat.missed ? -1 : beat.impact
    side = beat.side
    knockout = beat.knockout && h >= 0
    span = beat.strikeSpan
  }

  var b: Float { h - Self.blow }
  var time: Float { age + max(0, h) }
  // A quick result still has to build the crystal before it can be thrown.
  var rush: Float { smooth(h, 0, 3) }
  var kept: Float { 1 - smooth(age, 226, 262) }
  func cue(_ a: Float, _ b: Float) -> Float { smooth(age, a, b) * kept * (1 - rush) + rush }
  func envelope(_ a: Float, _ b: Float, _ c: Float, _ d: Float) -> Float {
    smooth(age, a, b) * (1 - smooth(age, c, d)) * (1 - rush)
  }
  func strike(_ a: Float, _ b: Float, _ c: Float, _ d: Float) -> Float {
    smooth(h, a, b) * (1 - smooth(h, c, d))
  }
  static func arc(_ t: Float, _ a: Float, _ b: Float) -> Float {
    let u = min(1, max(0, (t - a) / (b - a)))
    return 4 * u * (1 - u)
  }
  // Overload. The beats come closer together as the crystal fills.
  var strain: Float { cue(136, 196) }
  var pulse: Float {
    let x = time * (0.13 + 0.0005 * min(time, 220))
    let s = max(0, sin(x))
    return s * s * s
  }

  // Local x runs to the near sideline and y down the lane.
  func caster() -> Pose {
    let coil = envelope(4, 29, 35, 54)
    let hover = envelope(42, 74, 226, 262)
    let open = envelope(44, 70, 92, 124)
    let hold = envelope(100, 138, 226, 262)
    let tremble = hold * strain * sin(age * 0.91)
    let cock = strike(0, 2.5, 3, 5.2)
    let push = strike(3, 6, 8, 16)
    let shove = strike(7, 17, 41, span - 5)
    let float = strike(0, 2, 14, 28)
    let spent = strike(29, 38, span - 15, span - 2)
    let pant = spent * sin((h - 30) * 0.34)
    let bob = sin(age * 0.085)
    var p = Pose(position: .zero, yaw: 0)
    p.position.y = -0.10 * coil + 0.05 * open - 0.06 * hold - 0.11 * cock + 0.21 * push - 0.31 * shove
    p.position.x = -0.05 * coil + 0.012 * tremble
    p.tilt = 0.20 * coil - 0.17 * open - 0.09 * hold + 0.010 * tremble
    p.tilt += -0.29 * cock + 0.34 * push - 0.13 * strike(9, 15, 19, 29) + 0.21 * spent + 0.035 * pant
    p.yaw = 0.24 * coil - 0.20 * open + 0.07 * hold - 0.16 * cock + 0.12 * push + 0.08 * spent
    p.action.x = 0.25 * coil + 0.22 * push + 0.25 * spent + 0.04 * pant
    p.action.y = 0.82 * open + 0.55 * hold + 0.70 * cock + 0.62 * push
    p.action.z = 0.06 * coil - 0.08 * open + 0.012 * tremble
    p.lift = (0.23 + 0.026 * bob) * hover + 0.22 * float + 0.05 * Self.arc(h, 27, 35)
    p.lift += 0.37 * abs(p.tilt) + 0.22 * abs(p.action.z)
    p.flash = 0.09 * open + 0.10 * hold * pulse + 0.22 * cock
    return p
  }

  // Shared by the body, the cage and everything floating beside them.
  func ride(_ b: Float) -> Float {
    guard b > 0 else { return 0 }
    let hang: Float = 0.98
    if b < Self.snap {
      let u = min(1, b / 10)
      return hang * (1 - (1 - u) * (1 - u) * (1 - u)) + 0.035 * sin((b - 10) * 0.42) * smooth(b, 9, 13)
    }
    let u = (b - Self.snap) / (Self.land - Self.snap)
    return max(0, (hang + 0.12 * u) * (1 - u * u))
  }

  func receiver() -> Pose {
    var p = Pose(position: .zero, yaw: 0)
    guard b >= 0 else { return p }
    let jolt = smooth(b, 0, 1.6) * (1 - smooth(b, 3, 8))
    let adrift = smooth(b, 2, 10) * (1 - smooth(b, 22, 30))
    let crush = smooth(b, 17, 21) * (1 - smooth(b, 22, 26))
    let slam = smooth(b, 29.5, 32) * (1 - smooth(b, 34, 41))
    let home: Float = knockout ? 0 : smooth(b, 38, 52)
    let step = 4 * home * (1 - home)
    let turn = smooth(b, 0, 12) + 0.35 * smooth(b, 8, 24)
    let shake = crush * sin(b * 2.3)
    p.position.y = 0.43 * smooth(b, 0, 13) * (1 - home)
    p.position.x = -0.10 * adrift + 0.025 * shake
    p.tilt = -0.24 * jolt - 0.40 * adrift + 0.18 * slam - 0.05 * step
    p.yaw = (0.62 * turn) * (1 - smooth(b, 22, 32)) - 0.24 * jolt - 0.12 * step
    p.action.x = 0.24 * jolt + 0.21 * crush + 0.35 * slam
    p.action.y = 0.62 * adrift
    p.action.z = -0.20 * adrift + 0.07 * slam + 0.04 * shake
    let fly = ride(b)
    p.lift = fly + 0.37 * abs(p.tilt) * (1 - smooth(fly, 0, 0.4)) + 0.10 * Self.arc(b, 32, 39) + 0.08 * step
    p.flash = 0.55 * jolt + 0.20 * crush
    if knockout {
      p.flash += smooth(h, 45, 67)
      p.lift += 0.57 * smooth(h, 46, 84)
      p.scale *= 1 - smooth(h, 57, 84)
    }
    return p
  }
}

extension BattleBeat {
  // The victim hangs for a third of a second and still has to come down.
  var strikeSpan: Float { knockout ? 90 : 64 }

  func poseStrike(_ p: inout Pose, forward: V2, casting: Bool) -> Bool {
    guard let move = Strike(self) else { return false }
    if missed && !casting { return true }
    let q = casting ? move.caster() : move.receiver()
    let axis = casting ? forward : -forward
    p.position += V2(Strike.near.x, Strike.near.z) * q.position.x + axis * q.position.y
    p.yaw += q.yaw * side
    p.tilt += q.tilt
    p.lift += q.lift
    p.scale *= q.scale
    p.action += q.action * SIMD4<Float>(1, 1, side, 1)
    p.flash += q.flash
    return true
  }
}

private func fleck(_ i: Float, _ k: Float) -> Float {
  let x = sin(i * 12.9898 + k * 78.233) * 437.585
  return x - floor(x)
}

private func blend(_ a: BattleInk.V, _ b: BattleInk.V, _ t: Float) -> BattleInk.V { a + (b - a) * t }

// Eighty flat panels of a twice-cut icosahedron. They drift in, lock around
// the charge, and are the same pieces that come off it at the blow.
private enum StrikeShell {
  typealias V = BattleInk.V
  static let faces: [(V, V, V)] = {
    let g: Float = 1.618034
    let v = [
      V(-1, g, 0), V(1, g, 0), V(-1, -g, 0), V(1, -g, 0), V(0, -1, g), V(0, 1, g),
      V(0, -1, -g), V(0, 1, -g), V(g, 0, -1), V(g, 0, 1), V(-g, 0, -1), V(-g, 0, 1),
    ].map { normalize($0) }
    let t = [
      (0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4),
      (11, 10, 2), (10, 7, 6), (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9),
      (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1),
    ]
    var out = [(V, V, V)]()
    for (i, j, k) in t {
      let a = v[i], b = v[j], c = v[k]
      let d = normalize(a + b), e = normalize(b + c), f = normalize(c + a)
      out += [(a, d, f), (d, b, e), (f, e, c), (d, e, f)]
    }
    return out
  }()
}

// Ink has no depth writes, so closed glass is culled and painted far to near.
private struct StrikeForge {
  typealias V = BattleInk.V
  typealias C = BattleInk.C
  typealias Vertex = BattleInk.Vertex
  private struct Face {
    let a, b, c: Vertex
    let depth: Float
  }
  let view: V
  private var faces = [Face]()
  static let sun = normalize(V(0.39, 0.82, -0.20))

  init(_ view: V) {
    self.view = view
    faces.reserveCapacity(6000)
  }

  mutating func paint(_ ink: inout BattleInk) {
    faces.sort { $0.depth < $1.depth }
    ink.vertices.reserveCapacity(ink.vertices.count + faces.count * 3)
    for f in faces {
      ink.vertices.append(f.a)
      ink.vertices.append(f.b)
      ink.vertices.append(f.c)
    }
  }

  // Polished glass: a body colour, a lavender sky in the grazing faces and
  // one hard window of light. Facets stay flat, so the window blinks across.
  func gloss(_ n: V, _ base: V, _ glow: V = .zero, shine: Float = 0.72) -> V {
    let nv = max(0, dot(n, view))
    let r = n * (2 * nv) - view
    let day = 0.5 + 0.5 * dot(n, Self.sun)
    let sky = blend(V(0.05, 0.012, 0.13), V(0.62, 0.66, 1), smooth(r.y, -0.3, 0.9))
    let e = 1 - nv
    let edge = 0.10 + 0.90 * e * e * e
    let window = smooth(dot(r, Self.sun), 0.74, 0.95)
    let rgb = base * (0.17 + 0.83 * day * day) + sky * (0.58 * edge) + V(1, 0.94, 1) * (shine * window) + glow
    return simd_min(rgb, V(repeating: 1))
  }

  mutating func tri(_ a: V, _ b: V, _ c: V, _ ca: C, _ cb: C, _ cc: C, both: Bool = false) {
    if !both && dot(cross(b - a, c - a), view) <= 0 { return }
    faces.append(
      Face(
        a: Vertex(position: a, color: ca), b: Vertex(position: b, color: cb),
        c: Vertex(position: c, color: cc), depth: dot(view, a + b + c)))
  }

  mutating func quad(_ a: V, _ b: V, _ c: V, _ d: V, _ ca: C, _ cb: C, _ cc: C, _ cd: C) {
    tri(a, b, c, ca, cb, cc)
    tri(a, c, d, ca, cc, cd)
  }

  // A bevelled band with a lit groove down the middle of each broad side.
  mutating func band(
    _ points: [V], _ normals: [V], _ widths: [Float], _ dye: V, _ light: V, _ flow: Float,
    _ charge: Float, _ alpha: Float
  ) {
    let n = points.count
    guard n > 2, alpha > 0.01 else { return }
    // Across the section: broad face, groove, bevels. Mirrored underneath.
    let xs: [Float] = [1, 0.70, 0.21, 0.13, -0.13, -0.21, -0.70, -1]
    let ys: [Float] = [0, 0.30, 0.34, 0.20, 0.20, 0.34, 0.30, 0]
    var last = [V](), lastAcross = V.zero, lastOut = V.zero, lastBeat: Float = 0
    for i in 0..<n {
      let along = points[min(n - 1, i + 1)] - points[max(0, i - 1)]
      guard length_squared(along) > 1e-10 else { continue }
      let z = normalize(along)
      var out = normals[i] - z * dot(normals[i], z)
      if length_squared(out) < 1e-6 { out = cross(z, abs(z.y) < 0.9 ? V(0, 1, 0) : V(1, 0, 0)) }
      out = normalize(out)
      let across = cross(z, out)
      let w = widths[i]
      var row = [V]()
      row.reserveCapacity(16)
      for j in 0..<8 { row.append(points[i] + across * (xs[j] * w) + out * (ys[j] * w)) }
      for j in 0..<8 { row.append(points[i] - across * (xs[j] * w) - out * (ys[j] * w)) }
      let s = Float(i) / Float(n - 1)
      let run = max(0, sin(s * 18.85 - flow))
      let beat = run * run * run
      if !last.isEmpty {
        for j in 0..<16 where j != 7 && j != 15 {
          let m = j % 8, k = j + 1
          let flip: Float = j < 8 ? 1 : -1
          func normal(_ x: V, _ o: V) -> V {
            let dx = xs[m] - xs[m + 1], dy = ys[m + 1] - ys[m]
            return normalize(x * dy + o * dx) * flip
          }
          let groove = m == 3
          let wall = m == 2 || m == 4
          let warm = light * (wall ? 0.42 : 0.045) * charge
          func tint(_ x: V, _ o: V, _ beat: Float) -> C {
            groove
              ? C(simd_min(light * (0.42 + 0.58 * charge) + V(repeating: 0.75 * beat), V(repeating: 1)), alpha)
              : C(gloss(normal(x, o), dye, warm * (0.4 + beat)), alpha)
          }
          let ca = tint(lastAcross, lastOut, lastBeat), cb = tint(across, out, beat)
          quad(last[j], last[k], row[k], row[j], ca, ca, cb, cb)
        }
      }
      last = row
      lastAcross = across
      lastOut = out
      lastBeat = beat
    }
  }

  // A panel of the shell: polished bevelled front, thickness, and a hot back.
  mutating func panel(
    _ a: V, _ b: V, _ c: V, _ depth: V, _ dye: V, _ hot: V, _ heat: Float, _ alpha: Float
  ) {
    guard alpha > 0.01 else { return }
    let m = (a + b + c) / 3
    let n = cross(b - a, c - a)
    guard length_squared(n) > 1e-14 else { return }
    let front = normalize(n)
    let corners = [a, b, c]
    let inner = corners.map { m + ($0 - m) * 0.70 + depth * 0.26 }
    let root = corners.map { m + ($0 - m) * 0.86 - depth }
    // Unequal corners read as depth inside the stone.
    let face: [C] = [0, 1, 2].map { (i: Int) -> C in
      let base: Float = 0.42 + 0.70 * Float(i), glow: Float = heat * 0.20 * Float(2 - i)
      return C(gloss(front, dye * base, hot * glow), alpha)
    }
    tri(inner[0], inner[1], inner[2], face[0], face[1], face[2])
    for i in 0..<3 {
      let j = (i + 1) % 3
      let slope = normalize(front * 0.55 + normalize((corners[i] + corners[j]) * 0.5 - m + front * 1e-4))
      let lip = C(gloss(slope, dye * 1.6, hot * (0.24 * heat)), alpha)
      let burn = C(simd_min(blend(dye * 0.4, hot, heat), V(repeating: 1)), alpha)
      quad(corners[i], corners[j], inner[j], inner[i], lip, lip, lip, lip)
      quad(root[i], root[j], corners[j], corners[i], burn, burn, lip, lip)
    }
    let back = C(simd_min(blend(dye * 0.3, hot, heat), V(repeating: 1)), alpha)
    tri(root[0], root[2], root[1], back, back, back)
  }

  // A long cut crystal with an off-centre waist.
  mutating func spike(
    _ foot: V, _ tip: V, _ width: Float, _ roll: Float, _ dye: V, _ hot: V, _ heat: Float, _ alpha: Float
  ) {
    let z = tip - foot
    guard length_squared(z) > 1e-8, width > 0.002, alpha > 0.01 else { return }
    let d = normalize(z)
    let x = normalize(cross(d, abs(d.y) < 0.9 ? V(0, 1, 0) : V(1, 0, 0)))
    let y = cross(d, x)
    let waist = foot + z * 0.34
    let ring = (0..<5).map { i -> V in
      let a = roll + Float(i) * (2 * .pi / 5)
      return waist + (x * cos(a) + y * sin(a)) * (width * (0.82 + 0.3 * fleck(Float(i), roll)))
    }
    let core = C(simd_min(blend(dye, hot, heat), V(repeating: 1)), alpha)
    for i in 0..<5 {
      let j = (i + 1) % 5
      for (t, pole) in [(tip, false), (foot, true)] {
        let p = pole ? ring[j] : ring[i], q = pole ? ring[i] : ring[j]
        let n = cross(q - p, t - p)
        guard length_squared(n) > 1e-14 else { continue }
        let side = C(gloss(normalize(n), dye, hot * (0.15 * heat), shine: 0.5), alpha)
        let end = pole ? core : C(gloss(normalize(n), dye * 1.5, hot * (0.20 * heat), shine: 0.5), alpha)
        tri(p, q, t, side, side, end)
      }
    }
  }

  // Closed surface on a sphere, coloured by how squarely it faces the lens.
  mutating func globe(
    _ center: V, _ radii: V, _ columns: Int, _ rows: Int, pull: V = .zero, _ bump: (V) -> Float = { _ in 1 },
    _ tint: (_ facing: Float, _ d: V) -> C
  ) {
    var last = [(V, C)]()
    for i in 0...rows {
      let e = Float.pi * (Float(i) / Float(rows) - 0.5)
      var row = [(V, C)]()
      row.reserveCapacity(columns)
      for j in 0..<columns {
        let a = 2 * Float.pi * Float(j) / Float(columns)
        let d = V(cos(e) * cos(a), sin(e), -cos(e) * sin(a))
        let p = d * radii * bump(d)
        row.append((center + p + pull * dot(p, pull), tint(dot(d, view), d)))
      }
      if !last.isEmpty {
        for j in 0..<columns {
          let k = (j + 1) % columns
          quad(last[j].0, last[k].0, row[k].0, row[j].0, last[j].1, last[k].1, row[k].1, row[j].1)
        }
      }
      last = row
    }
  }

  // Dust with a lumpy outline. The far side of the sun stays violet.
  mutating func puff(_ p: V, _ r: Float, _ seed: Float, _ alpha: Float) {
    guard r > 0.01, alpha > 0.01 else { return }
    globe(p, V(r, r * 0.62, r), 14, 9, { d in
      0.76 + 0.32 * abs(sin(d.x * 3.1 + seed) * cos(d.z * 2.9 - seed) + 0.6 * sin(d.y * 4.3 + seed * 2))
    }, { facing, d in
      let day = 0.5 + 0.5 * dot(d, Self.sun)
      return C(blend(V(0.20, 0.15, 0.24), V(0.70, 0.62, 0.55), day * day), alpha * smooth(facing, 0.02, 0.95))
    })
  }

  // A thin hexagonal pane with a bright bevel. Its middle stays see-through.
  mutating func tile(
    _ center: V, _ turn: simd_quatf, _ r: Float, _ thick: Float, _ dye: V, _ hot: V, _ heat: Float,
    _ alpha: Float
  ) {
    guard r > 0.01, alpha > 0.01 else { return }
    let n = turn.act(V(0, 1, 0))
    let ring = (0..<6).map { i -> V in
      let a = Float(i) * (.pi / 3)
      return turn.act(V(cos(a), 0, -sin(a)))
    }
    let pane = C(gloss(n, dye, hot * (0.16 * heat), shine: 0.12), alpha * 0.66)
    let mid = C(gloss(n, dye * 0.5, shine: 0.08), alpha * 0.44)
    let glow = simd_min(blend(dye * 1.3, hot, 0.14 + 0.62 * heat), V(repeating: 1))
    let under = n * -thick
    for i in 0..<6 {
      let j = (i + 1) % 6
      let a = center + ring[i] * r, b = center + ring[j] * r
      let c = center + ring[i] * (r * 0.80) + n * (0.22 * thick)
      let d = center + ring[j] * (r * 0.80) + n * (0.22 * thick)
      let slope = normalize(ring[i] + ring[j])
      let lip = C(gloss(normalize(n + slope * 0.8), glow, hot * (0.26 * heat), shine: 0.34), alpha)
      let side = C(gloss(slope, dye * 1.5, hot * (0.42 * heat), shine: 0.10), alpha * 0.92)
      let foot = C(glow, alpha * 0.9)
      quad(a, b, d, c, lip, lip, lip, lip)
      tri(center + n * (0.22 * thick), c, d, mid, pane, pane)
      quad(a + under, b + under, b, a, foot, foot, side, side)
      tri(center + under, b + under, a + under, mid, foot, foot)
    }
  }
}

private struct StrikeStage {
  typealias V = BattleInk.V
  let move: Strike
  let base, mark, axis: V
  let up = Strike.up, near = Strike.near

  static let dye: [V] = [V(0.72, 0.035, 0.085), V(0.006, 0.27, 0.33)]
  static let light: [V] = [V(1, 0.36, 0.33), V(0.20, 1, 0.88)]
  static let stone = V(0.17, 0.022, 0.40)
  static let rose = V(1, 0.22, 0.66)

  var chest: V { mark + up * 0.78 }
  var hold: V { base + axis * (0.93 + 0.02 * sin(move.time * 0.11)) + up * (1.36 + 0.04 * sin(move.time * 0.085)) }
  var gather: Float { move.cue(88, 142) }
  var flight: Float {
    let u = min(1, max(0, (move.h - 3) / (Strike.blow - 3)))
    return u * u * (1.4 - 0.4 * u)
  }
  // It swells with the strain, and the gimbal has to open for it.
  var girth: Float { 1 + 0.36 * move.strain }
  var aim: V { normalize(chest - hold) }
  var core: V {
    let cock = smooth(move.h, 0, 2.6) * (1 - smooth(move.h, 3, 4.5))
    return hold - aim * (0.17 * cock) + (chest - axis * 0.36 - hold) * flight
  }
  var cage: V { mark + axis * (0.43 * smooth(move.b, 0, 13)) + up * (0.60 + move.ride(min(move.b, Strike.snap))) }

  private func ring(_ center: V, _ k: Int, _ s: Float, _ r: Float, _ turn: simd_quatf) -> (V, V) {
    let a = 2 * Float.pi * s
    let d = turn.act(V(cos(a), 0, sin(a)))
    return (center + d * r, d)
  }

  // One parameter along a strand, whichever of its four shapes it is in.
  func strand(_ k: Int, _ s: Float) -> (point: V, normal: V) {
    let hand = Float(k)
    let t = move.time
    let b = move.b
    // Climbing: opposite phases of one double helix around the user.
    let grown = move.cue(16, 82)
    let a = hand * .pi + s * 11.2 - t * 0.055 + 0.6
    let radial = near * cos(a) + axis * sin(a)
    let flare = 0.70 + 0.10 * cos(s * 2.4) + 0.16 * (1 - smooth(s, 0, 0.18))
    var p = base + radial * (flare * (0.4 + 0.6 * smooth(grown, 0, 0.4))) + up * (0.05 + 1.98 * s * grown)
    var n = radial
    // Locked: two gimbal rings. They fall into line with the shot as it cocks.
    let g = min(1, max(0, 1.55 * gather - 0.55 * (1 - s)))
    let w1 = smooth(g, 0, 1)
    if w1 > 0 {
      let line = smooth(move.h, 0, 2.6)
      let spin = t * (0.075 + 0.02 * hand) + move.strain * t * 0.02
      let free = simd_quatf(angle: spin * (k == 0 ? 1 : -1.2) + hand * 1.3, axis: normalize(V(0.4 + hand, 0.7 - 0.9 * hand, 0.6)))
      let lined = simd_quatf(from: V(0, 1, 0), to: aim) * simd_quatf(angle: t * 0.3 + hand, axis: V(0, 1, 0))
      let r = (0.46 + 0.13 * hand) * girth * (1 - 0.05 * move.pulse * move.strain) * (1 - 0.18 * line)
      let q = ring(core - aim * (line * (0.10 + 0.24 * hand)), k, s, r, simd_slerp(free, lined, line))
      p = blend(p, q.0, w1)
      n = blend(n, q.1, w1)
    }
    // Loosed: a corkscrew from the muzzle to the back of the crystal.
    let w2 = smooth(move.h, 2.6, 4.6)
    if w2 > 0 {
      let x = normalize(cross(aim, up)), y = cross(x, aim)
      let q = hand * .pi + s * 13 - t * 0.55
      let d = x * cos(q) + y * sin(q)
      let tail = hold - aim * 0.2 + (chest - hold) * (0.92 * smooth(b, -1, 5))
      p = blend(p, tail + (core - tail) * s + d * (0.15 + 0.20 * (1 - s)), w2)
      n = blend(n, d, w2)
    }
    // Caught: the pair whips round the body and turns against each other.
    let w3 = smooth(b + 1.6 * s, 0, 5)
    if w3 > 0 {
      let slow = b < 0 ? 0 : 5.2 * (1 - exp(-b / 6)) + 0.075 * b
      let free = simd_quatf(angle: slow * (k == 0 ? 1 : -0.9) + hand * 1.5, axis: normalize(V(0.75, 0.3 + 0.5 * hand, 0.9 * (hand - 0.5))))
      let lean = simd_quatf(angle: 0.62 - 1.24 * hand, axis: near)
      let grip = smooth(b, 16, Strike.snap)
      let q = ring(cage, k, s, (1.02 + 0.16 * hand) * (1 - 0.23 * grip) * (0.85 + 0.15 * smooth(b, 2, 9)), lean * free)
      p = blend(p, q.0, w3)
      n = blend(n, q.1, w3)
    }
    return (p, length_squared(n) < 1e-6 ? up : normalize(n))
  }
}

extension BattleInk {
  mutating func drawStrike(
    _ beat: BattleBeat, root: V, target: V, view: V, right: V, vertical: V, axis: V
  ) -> Bool {
    guard let move = Strike(beat) else { return false }
    guard !beat.missed, move.h < move.span - 1 else { return true }
    let up = V(0, 1, 0)
    // Put both fighters back on their marks. Nothing here follows a pose twice.
    let c = move.caster(), q = move.receiver()
    let base = root - Strike.near * c.position.x - axis * c.position.y - up * c.lift
    let yaw = (move.side > 0 ? Float(-0.927) : 2.215) + q.yaw * move.side
    let face = V(sin(yaw), 0, cos(yaw))
    let pivot = (up * cos(q.tilt) + face * sin(q.tilt)) * (0.52 * q.scale)
    let mark = target - pivot - Strike.near * q.position.x - axis * q.position.y - up * q.lift
    let stage = StrikeStage(move: move, base: base, mark: mark, axis: axis)
    let b = move.b

    let grown = move.cue(16, 82)
    let built = move.cue(58, 128)
    let tint = C(blend(V(0.60, 0.16, 1), StrikeStage.rose, 0.35 + 0.65 * move.strain), 1)
    let core = stage.core
    if b >= 0 && b < Strike.land {
      illuminate(Impact(source: C(stage.chest - axis * 0.2, b + 1), impulse: C(normalize(axis + up * 0.5), 1.15), tint: tint))
    } else if b >= Strike.land && b < Strike.land + 18 {
      illuminate(Impact(source: C(mark + axis * 0.43 + up * 0.06, b - Strike.land + 1), impulse: C(-up, 0.62), tint: tint))
    } else {
      illuminate(Impact(tint: tint))
    }
    let wave = smooth(b, 0, 3) * (1 - smooth(b, 10, 27))
    let float = smooth(b, 2, 9) * (1 - smooth(b, Strike.snap, Strike.land))
    let thud = smooth(b, 30, 32) * (1 - smooth(b, 34, 46))
    bend(
      axis, C(base + up * 0.25, 0.26 * grown * (1 - built) + 0.14 * built * (1 - smooth(move.h, 3, 9))),
      C(core.x, max(0.3, core.y - 0.75), core.z, b < 0 ? 0.34 * built * (0.75 + 0.25 * move.pulse) : 0.95 * wave),
      C(mark + axis * (0.43 + 0.5 * thud) + up * 0.12, 0.42 * float + 0.85 * thud))

    var forge = StrikeForge(view)
    strikeFloor(&forge, stage)
    strikeCore(&forge, stage, view, right, vertical)
    strikeStrands(&forge, stage, view)
    strikeBurst(&forge, stage)
    strikeDregs(&forge, stage)
    forge.paint(&self)
    strikeSparks(stage, view)
    return true
  }

  // Soft light with no surface of its own, drawn under everything else.
  private mutating func strikeGlow(_ p: V, _ r: Float, _ rgb: V, _ power: Float, _ right: V, _ vertical: V) {
    guard power > 0.005, r > 0.01 else { return }
    let hot: [Float] = [0.34, 0.115, 0.026, 0]
    let at: [Float] = [0, 0.32, 0.64, 1]
    for i in 0..<24 {
      let a = Float(i) * (.pi / 12), e = Float(i + 1) * (.pi / 12)
      let d = right * cos(a) + vertical * sin(a), f = right * cos(e) + vertical * sin(e)
      for j in 0..<3 {
        // Nearly additive: strong colour under a thin coverage.
        quad(
          p + d * (r * at[j]), p + f * (r * at[j]), p + f * (r * at[j + 1]), p + d * (r * at[j + 1]),
          C(rgb * 3, hot[j] * power), C(rgb * 3, hot[j + 1] * power))
      }
    }
  }

  // Panes surface around the user, run down the lane while the charge builds,
  // and mark the ground the shot is going to. At the blow they leave it.
  private func strikeFloor(_ forge: inout StrikeForge, _ stage: StrikeStage) {
    let move = stage.move
    let b = move.b
    let up = stage.up, axis = stage.axis, near = stage.near
    let lane = dot(stage.mark - stage.base, axis)
    let r: Float = 0.27
    let fade = 1 - smooth(b, 34, 50)
    guard fade > 0 else { return }
    for i in -3...11 {
      for j in -4...4 {
        let x = Float(i) * r * 1.5, z = (Float(j) + (i & 1 == 0 ? 0 : 0.5)) * r * 1.732
        let n = Float(i * 31 + j * 7)
        let fromUser = sqrt(x * x + z * z)
        let dx = x - lane - 0.18
        let fromFoe = sqrt(dx * dx + z * z)
        // Around the user, then a spine, then a rosette under the target.
        let first = fromUser < 0.95 ? move.cue(20 + 26 * fromUser, 44 + 26 * fromUser) * (1 - smooth(move.h, 6 + 6 * fromUser, 16 + 6 * fromUser)) : 0
        let road = abs(z) < 0.34 && x > 0.3 && x < lane ? move.cue(92 + 26 * x, 116 + 26 * x) * (1 - smooth(b, 0, 7)) : 0
        let under = fromFoe < 1.32 ? move.cue(146 + 22 * fromFoe, 176 + 22 * fromFoe) : 0
        let show = max(first, max(road, under)) * (0.55 + 0.45 * fleck(n, 3))
        guard show > 0.02 else { continue }
        let ripple = sin(move.time * 0.12 - fromUser * 3.4)
        var at = stage.base + axis * x + near * z + up * (0.055 + 0.035 * show + 0.018 * ripple * show)
        var turn = simd_quatf(angle: atan2f(-axis.z, axis.x), axis: up)
        var heat = 0.30 + 0.42 * max(0, ripple) + 0.3 * move.strain * move.pulse
        var size = r * 0.93 * smooth(show, 0, 0.55)
        var alpha = 0.92 * fade
        if under > 0 && b > 0 {
          // Up with the body, weightless, then down together.
          let late = b - 2.6 * fromFoe
          let hang = 0.24 + 0.95 * fleck(n, 5) * (1.2 - 0.55 * fromFoe)
          let lift: Float
          if late <= 0 {
            lift = 0
          } else if b < Strike.snap {
            let u = min(1, late / 9)
            lift = hang * (1 - (1 - u) * (1 - u) * (1 - u)) + 0.03 * sin(b * 0.4 + n)
          } else {
            let u = min(1, (b - Strike.snap) / (5.5 + 3.5 * hang))
            lift = hang * (1 - u * u)
          }
          let grounded = b > Strike.snap ? smooth(b, Strike.snap + 3, Strike.snap + 9) : 0
          let out = normalize(axis * dx + near * z + near * 1e-4)
          let slip = smooth(late, 0, 14)
          at += up * lift + out * (slip * (0.20 + 0.42 * fleck(n, 6)))
          let roll = slip * (0.9 + 1.5 * fleck(n, 7)) + 0.022 * max(0, late)
          let hinge = normalize(cross(up, out) + (axis * (fleck(n, 8) - 0.5) + up * (fleck(n, 9) - 0.5)) * 0.8)
          // Settles on a face again, not on a corner.
          let flat = roll * (1 - grounded) + 0.10 * (fleck(n, 10) - 0.5) * grounded
          turn = simd_quatf(angle: flat, axis: hinge) * turn
          heat = 1 - 0.55 * smooth(b, 2, 14) - 0.4 * grounded
          size *= 1 - 0.30 * slip * fleck(n, 11)
          alpha *= 1 - smooth(b, 31 + 7 * fleck(n, 12), 42 + 7 * fleck(n, 12))
        }
        let mix = fleck(n, 4)
        let dye = blend(StrikeStage.stone, StrikeStage.dye[1], 0.75 * mix)
        let hot = blend(V(1, 0.34, 0.86), StrikeStage.light[1], mix)
        forge.tile(at, turn, size, 0.055, dye, hot, heat, alpha)
      }
    }
  }

  private mutating func strikeCore(
    _ forge: inout StrikeForge, _ stage: StrikeStage, _ view: V, _ right: V, _ vertical: V
  ) {
    let move = stage.move
    let b = move.b
    let up = stage.up, axis = stage.axis, near = stage.near
    let core = stage.core, aim = stage.aim
    let cock = smooth(move.h, 0, 2.6)
    let beatUp = move.pulse * (0.35 + 0.65 * move.strain)
    let built = move.cue(58, 128)
    let radius = 0.32 * stage.girth * (1 + 0.075 * beatUp) * (1 - 0.18 * cock * (1 - smooth(move.h, 3, 5)))
    let fired = smooth(move.h, 3, 5.5) * (1 - smooth(b, -1, 0.5))
    func stretch(_ d: V) -> V { d + aim * (dot(d, aim) * 0.75 * fired) }
    let spin = simd_quatf(angle: move.time * 0.045 + 5 * smooth(move.h, 2, 8), axis: normalize(V(0.3, 1, 0.2)))

    if b < 1 {
      let lit = built * (1 - smooth(b, -0.5, 1))
      strikeGlow(core, 1.20 * stage.girth + 0.22 * beatUp, V(0.85, 0.16, 1), lit * (0.62 + 0.5 * beatUp), right, vertical)
      // The charge itself. Rolling bands under the glass.
      forge.globe(core, V(repeating: radius * 0.84 * move.cue(48, 104) * (1 - smooth(b, -0.5, 1))), 20, 13, pull: aim * sqrt(0.75 * fired), { d in
        1 + 0.05 * sin(d.y * 9 + move.time * 0.3)
      }, { facing, d in
        let band = 0.5 + 0.5 * sin(d.y * 7 + 2.2 * sin(d.x * 3 + move.time * 0.09) - move.time * 0.17)
        let heat = smooth(facing, 0.1, 1) * (0.52 + 0.34 * band + 0.28 * beatUp)
        return C(simd_min(blend(V(0.60, 0.012, 0.42), V(1, 0.86, 0.94), heat), V(repeating: 1)), 1)
      })
    }
    // The eighty panels: adrift, closed, stretched, blown, hanging, falling.
    let gap = 0.035 + 0.055 * move.strain + 0.12 * beatUp * move.strain - 0.05 * cock
    for (i, f) in StrikeShell.faces.enumerated() {
      let k = Float(i)
      let m = (f.0 + f.1 + f.2) / 3
      let late = fleck(k, 1)
      let seat = move.cue(66 + 40 * late, 96 + 40 * late)
      let born = move.cue(24 + 34 * late, 44 + 34 * late)
      guard born > 0.01 else { continue }
      let own = simd_quatf(angle: (1 - seat) * (1.6 + 2 * late) + (1 - seat) * move.time * 0.05, axis: normalize(V(fleck(k, 2) - 0.5, fleck(k, 3) - 0.5, fleck(k, 4) - 0.4)))
      var center: V
      var turn = spin
      var scale = radius * born * (1 - 0.35 * (1 - seat))
      var alpha: Float = 1
      var heat = 0.40 + 0.45 * beatUp + 0.15 * move.strain
      if b < 0 {
        let home = core + stretch(spin.act(m)) * (radius * (1 + gap))
        // Loose pieces circle the user on the same screw as the strands.
        let a = k * 2.39996 + move.time * 0.045
        let orbit = stage.base + (near * cos(a) + axis * sin(a)) * (0.92 + 0.40 * fleck(k, 5))
          + up * (0.16 + 1.75 * fleck(k, 6) * born + 0.05 * sin(move.time * 0.07 + k))
        let lead = seat * seat * (3 - 2 * seat)
        let swing = up * (0.30 * sin(.pi * lead)) - axis * (0.12 * sin(.pi * lead))
        center = blend(orbit, home, lead) + swing
        turn = simd_slerp(spin * own, spin, seat)
        heat *= 0.35 + 0.65 * seat
      } else {
        let from = spin.act(m)
        let burst = normalize(from + axis * (0.55 * fleck(k, 7)) + up * 0.24)
        let reach = 0.95 + 1.35 * fleck(k, 8)
        let t = min(b, Strike.snap)
        let drift = burst * (reach * (1 - exp(-t / 5.2))) + burst * (0.004 * t)
        center = stage.chest - axis * 0.36 + from * radius + drift
        let spinning = (2.2 + 4 * fleck(k, 9)) * (1 - exp(-b / 7)) + 0.018 * b
        turn = simd_quatf(angle: spinning, axis: normalize(V(fleck(k, 10) - 0.5, fleck(k, 11) - 0.5, 0.3))) * spin
        let drop = max(0, b - Strike.snap - 1.5 * fleck(k, 12))
        let floor = stage.mark.y + 0.05
        let height = max(0.02, center.y - floor)
        let fallTime = sqrt(height / 0.0125)
        if drop > 0 {
          // One hop off the turf, then it stays where it stopped.
          let u = min(drop, fallTime)
          let hop = min(1, max(0, (drop - fallTime) / 8))
          center.y = max(floor, center.y - 0.0125 * u * u) + 0.10 * 4 * hop * (1 - hop)
          center += V(burst.x, 0, burst.z) * (0.010 * u + 0.07 * hop)
          turn = simd_quatf(angle: 0.13 * u + 0.9 * hop, axis: normalize(cross(up, burst) + up * 0.1)) * turn
        }
        center.y = max(floor, center.y)
        scale = radius * (1.0 + 0.30 * fleck(k, 13)) * (i.isMultiple(of: 3) ? 1.0 : 0.74)
        // Half of them burn out in the air so the ground is not littered.
        let last: Float = i.isMultiple(of: 2) ? 38 + 7 * late : 17 + 11 * late
        alpha = 1 - smooth(b, last, last + 9)
        scale *= 0.4 + 0.6 * alpha
        heat = 1 - 0.75 * smooth(b, 2, 20)
      }
      let shrink = 1 - gap * 1.1
      func corner(_ v: V) -> V { center + (b < 0 ? stretch(turn.act(v - m)) : turn.act(v - m)) * (scale * shrink) }
      let depth = turn.act(normalize(m)) * (scale * 0.13)
      let dye = blend(StrikeStage.stone, i % 5 == 0 ? StrikeStage.dye[1] : V(0.36, 0.02, 0.30), 0.55 * fleck(k, 14))
      forge.panel(corner(f.0), corner(f.1), corner(f.2), depth, dye, V(1, 0.42, 0.84), heat, alpha)
    }
    // Discharge between the glass and the gimbal.
    guard b < 0, move.strain > 0.05 || cock > 0 else { return }
    for i in 0..<4 {
      let k = Float(i)
      let slot = floor(move.time / 5 + k * 0.25)
      let live = 1 - abs(2 * (move.time / 5 + k * 0.25 - slot) - 1)
      let s = fleck(slot, k + 20)
      let end = stage.strand(i % 2, s).point
      let start = core + normalize(end - core) * radius
      var path = [V](), wide = [V]()
      for j in 0...6 {
        let u = Float(j) / 6
        let jag = V(fleck(slot + Float(j), 31) - 0.5, fleck(slot + Float(j), 32) - 0.5, fleck(slot + Float(j), 33) - 0.5)
        path.append(blend(start, end, u) + jag * (0.17 * sin(.pi * u)))
        wide.append(vertical * (0.020 * (0.4 + live)))
      }
      strip(path, wide, C(0.95, 0.35, 1, live * max(move.strain, cock)), 1)
    }
  }

  private mutating func strikeStrands(_ forge: inout StrikeForge, _ stage: StrikeStage, _ view: V) {
    let move = stage.move
    let b = move.b
    let grown = move.cue(16, 82)
    guard grown > 0.01, b < Strike.snap + 24 else { return }
    let closed = smooth(stage.gather, 0.8, 1) * (1 - smooth(move.h, 2.4, 4)) + smooth(b, 3, 6)
    let charge = 0.45 + 0.55 * max(move.strain * (0.5 + 0.5 * move.pulse), smooth(move.h, 0, 3))
    let wide: Float = 0.068 + 0.014 * stage.gather * (1 - smooth(move.h, 2, 5)) + 0.036 * smooth(b, 0, 6)
    let steps = 72
    for k in 0..<2 {
      let dye = StrikeStage.dye[k], light = StrikeStage.light[k]
      if b < Strike.snap {
        var points = [V](), normals = [V](), widths = [Float]()
        for i in 0...steps {
          let s = Float(i) / Float(steps)
          let p = stage.strand(k, s)
          points.append(p.point)
          normals.append(p.normal)
          let taper = smooth(s, 0, 0.10) * (1 - smooth(s, 0.88, 1))
          widths.append(max(0.002, wide * smooth(grown, 0, 0.25) * (taper + (1 - taper) * min(1, closed))))
        }
        forge.band(points, normals, widths, dye, light, move.time * 0.24, charge, 1)
        // Cut beads ride the band. They are what the helix is strung with.
        for i in 0..<7 {
          let s = (Float(i) + 0.5) / 7
          let p = stage.strand(k, s)
          let size = smooth(grown, s * 0.8, s * 0.8 + 0.2) * (0.085 + 0.045 * smooth(b, 0, 6))
          let away = p.normal * (k == 0 ? 1 : -1)
          forge.spike(p.point - away * (0.55 * size), p.point + away * (1.65 * size), 0.46 * size, move.time * 0.05 + s,
                      light * 0.55, V(1, 0.93, 0.98), charge, 1)
        }
        continue
      }
      // Snapped. Nine curved lengths keep the bend they had and drop.
      let t = b - Strike.snap
      let gone = 1 - smooth(t, 14, 23)
      for i in 0..<9 {
        let n = Float(i + 9 * k)
        let mid = stage.strand(k, (Float(i) + 0.5) / 9)
        let out = normalize(mid.point - stage.cage + V(0, 1e-4, 0))
        let push = out * ((0.75 + 0.7 * fleck(n, 41)) * (1 - exp(-t / 7)))
        let turn = simd_quatf(angle: t * (0.09 + 0.12 * fleck(n, 42)), axis: normalize(cross(out, stage.up) + V(0.02, 0.4 * (fleck(n, 43) - 0.5), 0)))
        let floor = stage.mark.y + 0.05
        var middle = mid.point + push - stage.up * (0.0105 * t * t)
        middle.y = max(floor, middle.y)
        var points = [V](), normals = [V](), widths = [Float]()
        for j in 0...7 {
          let u = Float(j) / 7
          let p = stage.strand(k, (Float(i) + 0.04 + 0.92 * u) / 9)
          var at = middle + turn.act(p.point - mid.point)
          at.y = max(floor, at.y)
          points.append(at)
          normals.append(turn.act(p.normal))
          widths.append(max(0.002, wide * gone * powf(sin(.pi * (0.06 + 0.88 * u)), 0.6)))
        }
        forge.band(points, normals, widths, dye, light, move.time * 0.24, charge * (1 - smooth(t, 0, 10)), gone)
      }
    }
  }

  private func strikeBurst(_ forge: inout StrikeForge, _ stage: StrikeStage) {
    let move = stage.move
    let b = move.b
    let up = stage.up, axis = stage.axis, near = stage.near
    // Two hoops of pressure stay behind where it was let go.
    let aim = stage.aim
    let x = normalize(cross(aim, up)), y = cross(x, aim)
    for i in 0..<3 {
      let k = Float(i)
      let u = (move.h - 3 - 1.1 * k) / 13
      guard u > 0 && u < 1 else { continue }
      let r = 0.24 + (0.66 - 0.12 * k) * (1 - (1 - u) * (1 - u))
      let at = stage.hold + aim * (0.18 + 0.36 * k + 0.16 * u)
      var points = [V](), normals = [V](), widths = [Float]()
      for j in 0...30 {
        let a = Float(j) * (2 * .pi / 30)
        let d = x * cos(a) + y * sin(a)
        points.append(at + d * r)
        normals.append(d)
        widths.append(max(0.002, 0.075 * (1 - u) * smooth(u, 0, 0.12)))
      }
      forge.band(points, normals, widths, StrikeStage.stone * 1.6, V(1, 0.5, 0.9), move.time * 0.4, 1 - u, 1 - smooth(u, 0.6, 1))
    }
    guard b >= 0 else { return }
    let chest = stage.chest - axis * 0.16
    // The flower: crystals thrown outward in one tick, drawn back in ten.
    for i in 0..<22 {
      let k = Float(i)
      let e = 1 - 2 * (k + 0.5) / 22
      let a = k * 2.39996 + 0.4
      let flat = sqrt(1 - e * e)
      let d = normalize(near * (flat * cos(a)) + up * (e + 0.18) + axis * (flat * sin(a) + 0.12))
      let live = smooth(b, 0.2 * fleck(k, 51) - 0.6, 2.4) * (1 - smooth(b, 8 + 3 * fleck(k, 52), 15 + 4 * fleck(k, 52)))
      guard live > 0.01 else { continue }
      let far = (1.15 + 1.30 * fleck(k, 53)) * live
      let foot = chest + d * (0.10 + 0.55 * smooth(b, 4, 14))
      let tip = foot + d * far
      guard tip.y > stage.mark.y - 0.1 else { continue }
      let dye = i % 3 == 0 ? StrikeStage.dye[1] : i % 3 == 1 ? StrikeStage.dye[0] : StrikeStage.stone * 1.4
      forge.spike(foot, tip, 0.15 * live * (0.7 + 0.6 * fleck(k, 54)), k + b * 0.05, dye, V(1, 0.72, 0.92),
                  1 - 0.7 * smooth(b, 2, 12), 1)
    }
    // White heart, then a clear skin of pressure racing out of it.
    let heart = smooth(b, -0.5, 2) * (1 - smooth(b, 3.5, 8))
    if heart > 0.01 {
      forge.globe(chest + up * (0.5 * move.ride(b)), V(repeating: 0.28 + 0.27 * smooth(b, 0, 5)), 20, 12, { _ in 1 }, { facing, _ in
        C(simd_min(blend(V(1, 0.12, 0.60), V(1, 0.96, 1), smooth(facing, 0.05, 0.8)), V(repeating: 1)), heart * smooth(facing, 0, 0.4))
      })
    }
    for (start, size, hue, center) in [
      (Float(0.5), Float(2.05), V(0.95, 0.45, 1), chest), (Strike.snap, 1.45, V(0.35, 1, 0.92), stage.cage),
    ] {
      let u = (b - start) / 13
      guard u > 0 && u < 1 else { continue }
      let r = 0.35 + size * (1 - (1 - u) * (1 - u))
      forge.globe(center, V(repeating: r), 28, 16) { facing, _ in
        let e = 1 - max(0, facing)
        return C(hue, (0.04 + 0.62 * e * e * e * e) * (1 - u) * (1 - u) * smooth(facing, 0, 0.06))
      }
    }
    // It lands: a low skirt of dust out of the ring of panes.
    let t = (b - Strike.land) / 18
    for i in 0..<20 where t > 0 && t < 1 {
      let k = Float(i)
      let a = k * 2.39996
      let out = axis * cos(a) + near * sin(a)
      let slip = t * (2 - t)
      let r = (0.19 + 0.13 * fleck(k, 61)) * sin(.pi * powf(t, 0.55))
      forge.puff(stage.mark + axis * 0.43 + out * (0.28 + (0.50 + 0.55 * fleck(k, 62)) * slip) + up * (0.05 + 0.15 * slip), r, k * 2.3 + t,
                 0.58 * (1 - smooth(t, 0.35, 1)))
    }
  }

  // What it cost. Dull splinters slide off the user as its power drops away.
  private func strikeDregs(_ forge: inout StrikeForge, _ stage: StrikeStage) {
    let h = stage.move.h
    guard h > 26 else { return }
    let base = stage.base - stage.axis * 0.31
    for i in 0..<16 {
      let k = Float(i)
      let u = (h - 27 - 0.9 * k) / (15 + 5 * fleck(k, 71))
      guard u > 0 && u < 1 else { continue }
      let a = k * 2.4
      let out = stage.near * cos(a) + stage.axis * sin(a)
      let p = base + out * (0.34 + 0.22 * fleck(k, 72) + 0.10 * u) + stage.up * ((0.45 + 1.05 * fleck(k, 73)) * (1 - u * u) + 0.06)
      let size = 0.115 * smooth(u, 0, 0.15) * (1 - smooth(u, 0.8, 1)) * (0.7 + 0.6 * fleck(k, 74))
      let d = normalize(stage.up * -1 + out * (0.35 * sin(u * 7 + k)))
      forge.spike(p - d * size, p + d * (1.1 * size), 0.34 * size, k + 3 * u, blend(StrikeStage.stone, V(0.12, 0.11, 0.17), 0.65),
                  V(0.6, 0.45, 0.9), 0.35 * (1 - u), 1)
    }
  }

  private mutating func strikeSparks(_ stage: StrikeStage, _ view: V) {
    let move = stage.move
    let b = move.b
    let up = stage.up, axis = stage.axis, near = stage.near
    func streak(_ tail: V, _ head: V, _ w: Float, _ color: C) {
      let n = cross(head - tail, view)
      guard length_squared(n) > 1e-9, color.w > 0.01 else { return }
      let width = normalize(n) * w
      strip([tail, head + (head - tail) * 0.13], [width, width], color, 2)
    }
    if b < 0 {
      // Drawn in from every side, turning as they close.
      let pull = move.cue(96, 150) * (1 - smooth(move.h, 1, 3))
      for i in 0..<26 where pull > 0.02 {
        let k = Float(i)
        let life = 30 + 16 * fleck(k, 81)
        let u = (move.time / life + fleck(k, 82)).truncatingRemainder(dividingBy: 1)
        let e = 1.8 * fleck(k, 83) - 0.8
        func at(_ u: Float) -> V {
          let a = k * 2.4 + 2.3 * u * u
          let r = 0.34 + 1.25 * (1 - u) * (1 - u)
          let flat = sqrt(max(0, 1 - e * e))
          return stage.core + (near * (cos(a) * flat) + axis * (sin(a) * flat) + up * e) * r
        }
        let head = at(u)
        guard head.y > stage.base.y + 0.08 else { continue }
        let hue = i % 3 == 0 ? StrikeStage.light[1] : V(1, 0.34, 0.86)
        streak(at(max(0, u - 0.07)), head, 0.020 * sin(.pi * u), C(hue, pull * sin(.pi * u)))
      }
      return
    }
    for i in 0..<46 {
      let k = Float(i)
      let second = i >= 30
      let t = b - (second ? Strike.snap : 3 * fleck(k, 91))
      let life = 12 + 14 * fleck(k, 92)
      guard t > 0 && t < life else { continue }
      let a = k * 2.39996
      let d = normalize((near * cos(a) + axis * sin(a)) + up * (1.9 * fleck(k, 93) - 0.6) + axis * (second ? 0 : 0.5))
      let from = second ? stage.cage + d * 0.75 : stage.chest
      func at(_ t: Float) -> V { from + d * ((1.2 + 1.5 * fleck(k, 94)) * (1 - exp(-t / 7))) - up * (0.0014 * t * t) }
      let head = at(t)
      guard head.y > stage.mark.y + 0.04 else { continue }
      let u = t / life
      let hue = i % 3 == 0 ? StrikeStage.light[1] : V(1, 0.40, 0.80)
      streak(at(max(0, t - 2.2)), head, 0.026 * (1 - 0.6 * u), C(hue, 1 - smooth(u, 0.45, 1)))
    }
  }
}
