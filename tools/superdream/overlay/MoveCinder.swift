import Dispatch
import simd

// Will-O-Wisp: seven little ghosts are struck alight one at a time, drift
// across in a nervous file, giggle around the target and go in. Their blue
// fire turns to a real burn, and the smallest one stays behind to look.
//
// Dragon Rage: the temper leaves the body as a dragon. It climbs out of the
// turf around its caster, rears and waits. The HP write sends it down the lane
// and round the target, where it rears again and empties its throat.
//
// Everything is a function of the announcement and hit clocks alone.
private struct Cinder {
  static let count = 7
  static let bite: Float = 188  // the first ghost goes in
  static let coiled: Float = 26
  static let breath: Float = 30
  static let spent: Float = 47

  let dragon, knockout: Bool
  let side, age, h, span, duration: Float

  init?(_ beat: BattleBeat) {
    switch beat.move.rawValue {
    case "will o wisp": dragon = false
    case "dragon rage": dragon = true
    default: return nil
    }
    side = beat.side
    age = beat.age
    h = beat.missed ? -1 : beat.impact
    knockout = beat.knockout && h >= 0
    span = beat.cinderSpan
    duration = beat.statusDuration
  }

  var time: Float { age + max(0, h) }
  func on(_ a: Float, _ b: Float, _ c: Float, _ d: Float) -> Float {
    smooth(age, a, b) * (1 - smooth(age, c, d))
  }
  func strike(_ a: Float, _ b: Float, _ c: Float, _ d: Float) -> Float {
    smooth(h, a, b) * (1 - smooth(h, c, d))
  }

  // MARK: Dragon clock
  var kept: Float { 1 - smooth(age, 224, 262) }
  var risen: Float { smooth(age, 14, 110) * kept }
  // An early result finds the dragon half out of the ground. Give it longer.
  var arrival: Float { 7 + (5 * (1 - risen)).rounded() }
  // Everything after the bite keeps the same length, whatever the approach.
  var b: Float { h < 0 ? -1 : h - arrival + 7 }
  var struck: Bool { h >= arrival }

  // MARK: Poses. Local x crosses the stance, y runs down the lane.
  func caster() -> Pose {
    var p = Pose(position: .zero, yaw: 0)
    if dragon {
      let wait = 1 - smooth(h, 0, 5)
      let crouch = on(3, 30, 38, 66) * wait
      let swell = smooth(age, 50, 112) * kept * wait
      let roar = on(112, 121, 146, 162) * wait
      let seethe = swell * sin(age * 0.17)
      let throwing = strike(0, 5, 11, 24)
      let brace = strike(Self.coiled, Self.breath + 1, Self.spent - 3, Self.spent + 8)
      let tired = strike(Self.spent + 2, Self.spent + 9, span - 15, span - 2)
      let pant = tired * sin((h - Self.spent) * 0.42)
      p.position.y = -0.12 * crouch - 0.09 * swell + 0.26 * throwing - 0.10 * brace
      p.position.x = side * 0.035 * seethe
      p.tilt = 0.17 * crouch - 0.16 * swell - 0.10 * roar + 0.29 * throwing + 0.07 * brace
      p.tilt += 0.13 * tired + 0.025 * pant + 0.012 * roar * sin(age * 1.6)
      p.yaw = side * (0.14 * crouch - 0.07 * swell - 0.10 * throwing)
      p.action.x = 0.26 * crouch + 0.05 * swell + 0.20 * throwing + 0.15 * tired + 0.03 * pant
      p.action.y = 0.55 * swell + 0.40 * roar + 0.7 * throwing
      p.lift = MoveSculpt.footing(p) + 0.10 * roar + 0.08 * MoveSculpt.arc(h, 1, 11)
    } else {
      let end = 1 - smooth(age, duration - 34, duration - 6)
      let breathe = on(2, 18, 60, 82)
      var nod: Float = 0
      for i in 0..<Self.count {
        let t = age - Self.lit(i)
        nod += smooth(t, -5, 0) * (1 - smooth(t, 1, 8))
      }
      let draw = on(68, 82, 85, 94)
      let send = on(86, 97, 112, 150)
      let conduct = on(100, 128, 172, 190)
      let snap = on(178, 188, 194, 214)
      let wave = sin((age - 100) * 0.085)
      p.position.y = -0.05 * breathe - 0.10 * draw + 0.15 * send + 0.09 * snap
      p.position.x = side * (0.05 * sin(age * 0.09) * breathe + 0.07 * wave * conduct)
      p.tilt = -0.07 * breathe + 0.055 * nod * breathe - 0.17 * draw + 0.17 * send + 0.19 * snap
      p.yaw = side * (0.16 * sin(age * 0.09) * breathe + 0.13 * wave * conduct + 0.20 * draw - 0.12 * send)
      p.action.x = 0.10 * draw + 0.09 * snap
      p.action.y = (0.35 * breathe + 0.75 * send + 0.45 * conduct) * end
      p.action.z = side * 0.05 * wave * conduct
      p.lift = MoveSculpt.footing(p) + 0.07 * send + 0.05 * snap + 0.03 * breathe * (1 + sin(age * 0.11))
    }
    return p
  }

  func receiver() -> Pose {
    var p = Pose(position: .zero, yaw: 0)
    if dragon {
      guard struck else { return p }
      let ram = strike(arrival, arrival + 2.5, arrival + 5, arrival + 13)
      let squeeze = smooth(b, 11, 18) * (1 - smooth(b, 27, 31))
      let raise = smooth(b, 8, 19) * (1 - smooth(b, Self.breath, Self.breath + 3.5))
      let crush = smooth(b, Self.breath, Self.breath + 4) * (1 - smooth(b, Self.spent - 3, Self.spent + 8))
      let dizzy = smooth(b, Self.spent + 1, Self.spent + 8) * (1 - smooth(h, span - 13, span - 2))
      let home: Float = knockout ? 0 : smooth(h, span - 22, span - 4)
      let struggle = sin(b * 1.25)
      p.position.y = -0.27 * smooth(h, arrival, arrival + 8) * (1 - home)
      p.tilt = -0.27 * ram - 0.13 * raise + 0.19 * crush + 0.035 * struggle * squeeze
      p.tilt += 0.022 * crush * sin(b * 2.3) + 0.07 * dizzy
      p.yaw = side * (0.34 * ram + 0.13 * struggle * squeeze - 0.16 * crush + 0.10 * dizzy * sin(b * 0.33))
      p.action.x = 0.20 * ram - 0.13 * raise + 0.36 * crush + 0.08 * dizzy
      p.action.z = side * (0.10 * struggle * squeeze + 0.055 * dizzy * sin(b * 0.33 + 1))
      p.lift = MoveSculpt.footing(p) * (1 - smooth(raise, 0, 0.6)) + 0.38 * raise + 0.10 * ram
      p.lift += 0.10 * 4 * home * (1 - home)
      p.flash = 0.30 * strike(arrival, arrival + 1.5, arrival + 2.5, arrival + 8)
      p.flash += 0.24 * smooth(b, Self.breath, Self.breath + 2) * (1 - smooth(b, Self.breath + 4, Self.breath + 15))
      if knockout {
        p.flash += smooth(h, 54, 72)
        p.lift += 0.57 * smooth(h, 55, 86)
        p.scale *= 1 - smooth(h, 64, 86)
      }
    } else {
      // Watching them go round is not a hit reaction. The burn is.
      let wary = on(138, 158, 178, Self.bite)
      p.yaw = side * 0.10 * wary * sin(age * 0.11)
      let burn = on(Self.bite + 2, Self.bite + 7, 224, 246)
      let sting = on(Self.bite + 1, Self.bite + 5, Self.bite + 7, Self.bite + 19)
      let hop = MoveSculpt.arc(age, Self.bite + 2, Self.bite + 15)
      let again = MoveSculpt.arc(age, Self.bite + 17, Self.bite + 27)
      let shake = burn * sin(age * 0.95)
      p.position.y = -0.15 * burn
      p.tilt = -0.17 * sting + 0.12 * burn * smooth(age, 206, 218) + 0.012 * shake
      p.yaw += side * (0.24 * sting + 0.075 * shake)
      p.action.x = -0.10 * hop + 0.17 * burn * smooth(age, 210, 222)
      p.action.z = side * 0.05 * shake
      p.lift = max(MoveSculpt.footing(p), 0.31 * hop + 0.13 * again)
      p.flash = 0.27 * sting
    }
    return p
  }

  // MARK: Ghost clock
  static func lit(_ i: Int) -> Float { 13 + 9 * Float(i) }
  static func leave(_ i: Int) -> Float { 88 + 5.5 * Float(i) }
  static func dive(_ i: Int) -> Float { i == count - 1 ? 1e5 : bite - 10 + 3.4 * Float(i) }
}

extension BattleBeat {
  // The coil and the breath both need room after the bite.
  var cinderSpan: Float { knockout ? 90 : 78 }

  func poseCinder(_ p: inout Pose, forward: V2, casting: Bool) -> Bool {
    guard let move = Cinder(self) else { return false }
    if missed && !casting { return true }
    let q = casting ? move.caster() : move.receiver()
    p.position += V2(forward.y, -forward.x) * q.position.x + forward * q.position.y
    p.yaw += q.yaw
    p.tilt += q.tilt
    p.lift += q.lift
    p.scale *= q.scale
    p.action += q.action
    p.flash += q.flash
    return true
  }
}

private func ash(_ i: Float, _ k: Float) -> Float {
  let x = sin(i * 12.9898 + k * 78.233) * 437.585
  return x - floor(x)
}

private func ramp(_ stops: [SIMD3<Float>], _ heat: Float) -> SIMD3<Float> {
  let x = min(0.9999, max(0, heat)) * Float(stops.count - 1)
  let i = Int(x)
  return stops[i] + (stops[i + 1] - stops[i]) * (x - Float(i))
}

// MARK: - Dragon's head

// Skull and jaw are distance fields, polygonized once by surface nets. Local z
// runs out through the nose, y through the crown.
private struct DrakeMesh {
  typealias V = SIMD3<Float>
  var points = [V](), normals = [V](), hollow = [Float]()
  var faces = [SIMD3<Int32>]()

  static let skull = DrakeMesh(V(-0.72, -0.24, -0.80), V(0.72, 0.66, 1.16), 0.044, crown)
  static let jaw = DrakeMesh(V(-0.42, -0.60, -0.32), V(0.42, 0.14, 1.04), 0.044, mandible)

  private static let warm: Void = DispatchQueue.global(qos: .userInitiated).async {
    _ = skull
    _ = jaw
  }
  // Sculpt off the main thread on the first tick, before the head is needed.
  static func prepare() { _ = warm }

  private static func bone(_ p: V, _ a: V, _ b: V, _ r: Float, _ s: Float) -> Float {
    let d = b - a
    let u = min(1, max(0, dot(p - a, d) / dot(d, d)))
    return length(p - a - d * u) - (r + (s - r) * u)
  }
  private static func egg(_ p: V, _ c: V, _ r: V) -> Float {
    let q = (p - c) / r
    let k = length(q)
    return k < 0.0001 ? -r.min() : k * (k - 1) / length(q / r)
  }
  private static func melt(_ a: Float, _ b: Float, _ k: Float) -> Float {
    let h = max(0, k - abs(a - b)) / k
    return min(a, b) - h * h * k * 0.25
  }

  private static func crown(_ q: V) -> SIMD2<Float> {
    let p = V(abs(q.x), q.y, q.z)
    var d = egg(p, V(0, 0.17, -0.16), V(0.34, 0.29, 0.46))
    d = melt(d, bone(p * V(1, 1.18, 1), V(0, 0.13, 0.12), V(0, 0.06, 0.84), 0.25, 0.165), 0.16)
    d = melt(d, bone(p, V(0, 0.27, 0.30), V(0, 0.15, 0.80), 0.045, 0.05), 0.09)
    d = melt(d, egg(p, V(0.115, 0.135, 0.93), V(0.105, 0.105, 0.12)), 0.07)
    d = melt(d, bone(p, V(0.30, 0.02, -0.12), V(0.225, 0.02, 0.40), 0.13, 0.07), 0.10)
    d = melt(d, bone(p, V(0.07, 0.255, 0.46), V(0.37, 0.44, -0.06), 0.055, 0.085), 0.06)
    d = melt(d, bone(p, V(0.37, 0.44, -0.06), V(0.46, 0.56, -0.36), 0.08, 0.008), 0.05)
    d = melt(d, bone(p, V(0.34, 0.04, -0.16), V(0.62, 0.12, -0.66), 0.115, 0.008), 0.08)
    d = melt(d, bone(p, V(0.29, -0.02, -0.12), V(0.50, -0.14, -0.50), 0.09, 0.008), 0.06)
    d = melt(d, bone(p, V(0, 0.20, -0.40), V(0, 0.08, -0.80), 0.25, 0.30), 0.12)
    // The palate, the sockets and the nostrils.
    let lip = -0.055 - 0.05 * smooth(p.z, 0.62, 0.95) + 0.045 * sin(p.z * 9) * smooth(p.z, 0.1, 0.3)
    let mouth = max(-(p.z + 0.02), p.y - lip)
    let eye = egg(p, V(0.285, 0.235, 0.215), V(0.115, 0.078, 0.145))
    let nose = egg(p, V(0.125, 0.165, 1.02), V(0.036, 0.034, 0.055))
    let cut = min(mouth, min(eye, nose))
    return SIMD2(max(d, -cut), smooth(-cut - d, -0.04, 0.03))
  }

  private static func mandible(_ q: V) -> SIMD2<Float> {
    let p = V(abs(q.x), q.y, q.z)
    var d = bone(p, V(0.235, -0.07, -0.14), V(0.115, -0.15, 0.74), 0.105, 0.072)
    d = melt(d, bone(p, V(0.115, -0.15, 0.74), V(0, -0.145, 0.84), 0.072, 0.075), 0.05)
    d = melt(d, egg(p, V(0, -0.175, 0.30), V(0.21, 0.075, 0.52)), 0.08)
    d = melt(d, bone(p, V(0, -0.18, 0.74), V(0, -0.50, 0.60), 0.07, 0.006), 0.07)
    d = melt(d, bone(p, V(0.18, -0.15, 0.22), V(0.30, -0.36, -0.08), 0.07, 0.006), 0.06)
    let trough = egg(p, V(0, -0.02, 0.34), V(0.135, 0.105, 0.44))
    return SIMD2(max(d, -trough), smooth(-trough - d, -0.03, 0.03))
  }

  private init(_ low: V, _ high: V, _ cell: Float, _ field: (V) -> SIMD2<Float>) {
    let size = (high - low) / cell
    let nx = Int(size.x) + 2, ny = Int(size.y) + 2, nz = Int(size.z) + 2
    var value = [Float](repeating: 0, count: nx * ny * nz)
    func at(_ i: Int, _ j: Int, _ k: Int) -> Int { (k * ny + j) * nx + i }
    for k in 0..<nz { for j in 0..<ny { for i in 0..<nx {
      value[at(i, j, k)] = field(low + V(Float(i), Float(j), Float(k)) * cell).x
    } } }
    var index = [Int32](repeating: -1, count: value.count)
    let corners: [(Int, Int, Int)] = [
      (0, 0, 0), (1, 0, 0), (0, 1, 0), (1, 1, 0), (0, 0, 1), (1, 0, 1), (0, 1, 1), (1, 1, 1),
    ]
    let edges = [
      (0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7),
    ]
    for k in 0..<nz - 1 { for j in 0..<ny - 1 { for i in 0..<nx - 1 {
      var sum = V.zero
      var count: Float = 0
      for (a, b) in edges {
        let p = corners[a], q = corners[b]
        let u = value[at(i + p.0, j + p.1, k + p.2)], v = value[at(i + q.0, j + q.1, k + q.2)]
        guard (u < 0) != (v < 0) else { continue }
        let from = V(Float(p.0), Float(p.1), Float(p.2)), to = V(Float(q.0), Float(q.1), Float(q.2))
        sum += from + (to - from) * (u / (u - v))
        count += 1
      }
      guard count > 0 else { continue }
      let p = low + (V(Float(i), Float(j), Float(k)) + sum / count) * cell
      let e: Float = 0.012
      let n = V(
        field(p + V(e, 0, 0)).x - field(p - V(e, 0, 0)).x,
        field(p + V(0, e, 0)).x - field(p - V(0, e, 0)).x,
        field(p + V(0, 0, e)).x - field(p - V(0, 0, e)).x)
      index[at(i, j, k)] = Int32(points.count)
      points.append(p)
      normals.append(length_squared(n) > 1e-12 ? normalize(n) : V(0, 1, 0))
      hollow.append(field(p).y)
    } } }
    func add(_ a: Int32, _ b: Int32, _ c: Int32, _ d: Int32) {
      guard min(min(a, b), min(c, d)) >= 0 else { return }
      for f in [SIMD3(a, b, c), SIMD3(a, c, d)] {
        let p = points[Int(f.x)], q = points[Int(f.y)], r = points[Int(f.z)]
        let out = normals[Int(f.x)] + normals[Int(f.y)] + normals[Int(f.z)]
        faces.append(dot(cross(q - p, r - p), out) >= 0 ? f : SIMD3(f.x, f.z, f.y))
      }
    }
    for k in 1..<nz - 1 { for j in 1..<ny - 1 { for i in 1..<nx - 1 {
      let inside = value[at(i, j, k)] < 0
      if inside != (value[at(i + 1, j, k)] < 0) {
        add(index[at(i, j - 1, k - 1)], index[at(i, j, k - 1)], index[at(i, j, k)], index[at(i, j - 1, k)])
      }
      if inside != (value[at(i, j + 1, k)] < 0) {
        add(index[at(i - 1, j, k - 1)], index[at(i, j, k - 1)], index[at(i, j, k)], index[at(i - 1, j, k)])
      }
      if inside != (value[at(i, j, k + 1)] < 0) {
        add(index[at(i - 1, j - 1, k)], index[at(i, j - 1, k)], index[at(i, j, k)], index[at(i - 1, j, k)])
      }
    } } }
  }
}

// MARK: - Forge

// Ink reads scene depth without writing it. Collect the outward faces of every
// closed form, light them, and paint them from far to near.
private struct CinderForge {
  typealias V = BattleInk.V
  typealias C = BattleInk.C
  typealias Vertex = BattleInk.Vertex
  struct Coat {
    var dark, lit, rim: V
    var gloss: Float = 0
    func mix(_ o: Coat, _ u: Float) -> Coat {
      Coat(dark: dark + (o.dark - dark) * u, lit: lit + (o.lit - lit) * u, rim: rim + (o.rim - rim) * u,
           gloss: gloss + (o.gloss - gloss) * u)
    }
  }
  private struct Face {
    let a, b, c: Vertex
    let depth: Float
  }
  // Soot, indigo, ultramarine, azure, ice.
  static let ghost = [
    V(0.012, 0.006, 0.055), V(0.055, 0.020, 0.36), V(0.020, 0.090, 0.92), V(0.010, 0.42, 1),
    V(0.20, 0.86, 1), V(0.86, 1, 1),
  ]
  static let ember = [
    V(0.016, 0.004, 0.006), V(0.21, 0.004, 0.005), V(0.86, 0.052, 0.003), V(1, 0.21, 0.006),
    V(1, 0.58, 0.045), V(1, 0.93, 0.46),
  ]
  // Dragonfire goes out through violet, not through red.
  static let rage = [
    V(0.022, 0.004, 0.045), V(0.17, 0.006, 0.26), V(0.62, 0.010, 0.33), V(1, 0.085, 0.09),
    V(1, 0.42, 0.035), V(1, 0.90, 0.42),
  ]
  static let ivory = Coat(dark: V(0.42, 0.24, 0.10), lit: V(1, 0.86, 0.58), rim: V(1, 0.6, 0.2), gloss: 0.5)

  let view: V
  let sun, half: V
  var lean: Float = 0  // paint order, in tiles
  private var faces = [Face]()

  init(_ view: V) {
    self.view = view
    sun = normalize(V(0.39, 0.82, -0.43) + view * 0.40)
    half = normalize(sun + view)
    faces.reserveCapacity(7000)
  }

  mutating func paint(_ ink: inout BattleInk) {
    faces.sort { $0.depth < $1.depth }
    ink.vertices.reserveCapacity(ink.vertices.count + faces.count * 3)
    for f in faces {
      ink.vertices.append(f.a)
      ink.vertices.append(f.b)
      ink.vertices.append(f.c)
    }
    faces.removeAll(keepingCapacity: true)
  }

  func shade(_ p: V, _ n: V, _ s: Coat, _ alpha: Float = 1) -> Vertex {
    let wrap = smooth(0.5 + 0.5 * dot(n, sun), 0.16, 0.97)
    let edge = 1 - max(0, dot(n, view))
    var rgb = s.dark + (s.lit - s.dark) * wrap + s.rim * (0.55 * edge * edge * edge)
    rgb += V(1, 0.95, 0.88) * (s.gloss * smooth(dot(n, half), 0.93, 0.995))
    return Vertex(position: p, color: C(simd_min(rgb, V(repeating: 1)), alpha))
  }
  mutating func face(_ a: Vertex, _ b: Vertex, _ c: Vertex) {
    guard dot(cross(b.position - a.position, c.position - a.position), view) > 0 else { return }
    faces.append(Face(a: a, b: b, c: c, depth: dot(view, a.position + b.position + c.position) + 3 * lean))
  }
  mutating func sheet(_ a: Vertex, _ b: Vertex, _ c: Vertex) {
    faces.append(Face(a: a, b: b, c: c, depth: dot(view, a.position + b.position + c.position) + 3 * lean))
  }

  // A closed surface on a grid with smooth normals from its neighbours.
  mutating func skin(
    _ columns: Int, _ rows: Int, _ at: (Float, Float) -> V,
    _ tint: (_ facing: Float, _ normal: V, _ u: Float, _ v: Float) -> C
  ) {
    var points = [V]()
    points.reserveCapacity(columns * (rows + 1))
    for i in 0...rows {
      for j in 0..<columns { points.append(at(Float(j) / Float(columns), Float(i) / Float(rows))) }
    }
    var ring = [Vertex]()
    ring.reserveCapacity(points.count)
    for i in 0...rows {
      for j in 0..<columns {
        let across = points[i * columns + (j + 1) % columns]
          - points[i * columns + (j + columns - 1) % columns]
        let along = points[min(rows, i + 1) * columns + j] - points[max(0, i - 1) * columns + j]
        var n = cross(across, along)
        if length_squared(n) < 1e-13 { n = along }
        n = length_squared(n) < 1e-13 ? view : normalize(n)
        ring.append(Vertex(position: points[i * columns + j],
          color: tint(dot(n, view), n, Float(j) / Float(columns), Float(i) / Float(rows))))
      }
    }
    for i in 0..<rows {
      for j in 0..<columns {
        let k = (j + 1) % columns
        let a = ring[i * columns + j], b = ring[i * columns + k]
        let c = ring[(i + 1) * columns + k], d = ring[(i + 1) * columns + j]
        face(a, b, c)
        face(a, c, d)
      }
    }
  }

  mutating func ball(_ p: V, _ x: V, _ y: V, _ z: V, _ coat: Coat, _ columns: Int = 10, _ rows: Int = 6) {
    let a = length_squared(x), b = length_squared(y), c = length_squared(z)
    guard min(a, min(b, c)) > 1e-10 else { return }
    let me = self
    skin(columns, rows, { u, v in
      let e = Float.pi * (v - 0.5), t = 2 * Float.pi * u
      return p + x * (cos(e) * cos(t)) + y * sin(e) - z * (cos(e) * sin(t))
    }, { _, n, _, _ in me.shade(p, n, coat).color })
  }

  // Horns, fangs, claws, whiskers, legs. Tapered tubes along a bent spine.
  mutating func tube(_ path: [V], _ r0: Float, _ r1: Float, _ sides: Int, _ coat: Coat, bulge: Float = 0) {
    guard path.count > 1, max(r0, r1) > 0.0015 else { return }
    let last = Float(path.count - 1)
    var frames = [(V, V)]()
    var x = V(0.31, 0.2, 0.93)
    for i in path.indices {
      let run = path[min(i + 1, path.count - 1)] - path[max(0, i - 1)]
      let t = length_squared(run) > 1e-12 ? normalize(run) : V(0, 1, 0)
      var flat = x - t * dot(x, t)
      if length_squared(flat) < 1e-6 { flat = cross(t, V(1, 0, 0)) + V(0, 0, 1e-4) }
      x = normalize(flat)
      frames.append((x, cross(t, x)))
    }
    let me = self
    skin(sides, path.count - 1, { u, v in
      let i = Int((v * last).rounded()), a = 2 * Float.pi * u
      let r = max(0.0005, r0 + (r1 - r0) * v + bulge * 4 * v * (1 - v))
      return path[i] + (frames[i].0 * cos(a) + frames[i].1 * sin(a)) * r
    }, { _, n, _, _ in me.shade(path[0], n, coat).color })
  }

  // A fluted tongue on a cubic spine. Pale and fat at the root, torn off dark.
  mutating func tongue(
    _ foot: V, _ belly: V, _ crest: V, _ tip: V, _ radius: Float, _ phase: Float, _ stops: [V],
    _ mix: ([V], Float)? = nil, heat: Float = 1, sides: Int = 8, steps: Int = 9
  ) {
    guard radius > 0.004 else { return }
    let ref = cross(tip - foot, view)
    let across = length_squared(ref) > 1e-8 ? normalize(ref) : V(1, 0, 0)
    func spine(_ t: Float) -> V {
      let s = 1 - t
      let p = foot * (s * s * s) + belly * (3 * s * s * t) + crest * (3 * s * t * t) + tip * (t * t * t)
      return p + across * (radius * 0.95 * t * t * sin(phase - 5.4 * t))
    }
    skin(sides, steps, { u, v in
      let z = normalize(spine(v + 0.02) - spine(v - 0.02) + V(0, 1e-5, 0))
      let x = normalize(cross(z, abs(z.y) < 0.95 ? V(0, 1, 0) : V(1, 0, 0)))
      let a = 2 * Float.pi * u + 1.1 * v
      let r = radius * 2.6 * powf(v, 0.56) * powf(max(0, 1 - v), 1.15) * (1 + 0.23 * sin(3 * a - 6 * v + phase))
      return spine(v) + (x * cos(a) + cross(z, x) * sin(a)) * r
    }, { facing, _, u, v in
      let seam = sin(3 * (2 * Float.pi * u + 1.1 * v) - 6 * v + phase)
      let core = smooth(facing, 0.05, 0.95)
      let t = heat * (0.24 + 0.74 * core - 0.15 * seam) * (1 - 0.66 * v * v) + 0.07 * (1 - v)
      var rgb = ramp(stops, t)
      // The second fuel climbs the tongue, it doesn't tint it.
      if let mix { rgb += (ramp(mix.0, t) - rgb) * smooth(mix.1 * 1.5 - v, 0, 0.30) }
      return C(rgb, 1)
    })
  }

  // Lumpy smoke, lit from underneath until it has climbed away.
  mutating func billow(_ p: V, _ r: Float, _ seed: Float, _ glow: V, _ alpha: Float) {
    guard r > 0.01, alpha > 0.01 else { return }
    let sun = self.sun
    skin(11, 7, { u, v in
      let a = 2 * Float.pi * u, e = Float.pi * (v - 0.5)
      let d = V(cos(e) * cos(a), sin(e), -cos(e) * sin(a))
      let k = abs(sin(d.x * 3.1 + seed) * cos(d.z * 2.9 - seed) + 0.6 * sin(d.y * 4.3 + seed * 2))
      return p + d * (r * (0.74 + 0.34 * k)) * V(1, 0.86, 1)
    }, { facing, n, _, _ in
      let day = 0.5 + 0.5 * dot(n, sun)
      let gray = V(0.038, 0.030, 0.050) + V(0.19, 0.16, 0.20) * (day * day)
      let rgb = gray * (0.72 + 0.28 * facing) + glow * smooth(-n.y, -0.35, 0.85)
      return C(simd_min(rgb, V(repeating: 1)), alpha)
    })
  }

  // A ridged scale, two facets either side of the keel.
  mutating func scale(_ root: V, _ tip: V, _ wide: V, _ out: V, _ coat: Coat, _ alpha: Float = 1, loose: Bool = false) {
    let waist = root + (tip - root) * 0.42
    let keel = waist + out
    let l = waist - wide, r = waist + wide
    for (a, b, c) in [(root, l, keel), (l, tip, keel), (tip, r, keel), (r, root, keel)] {
      var n = cross(b - a, c - a)
      guard length_squared(n) > 1e-14 else { continue }
      n = normalize(n)
      let up = dot(n, out) < 0 ? -n : n
      if loose {
        let facing = dot(up, view) < 0 ? -up : up
        sheet(shade(a, facing, coat, alpha), shade(b, facing, coat, alpha), shade(c, facing, coat, alpha))
      } else if dot(up, view) > 0 {
        sheet(shade(a, up, coat, alpha), shade(b, up, coat, alpha), shade(c, up, coat, alpha))
      }
    }
  }

  mutating func mesh(_ m: DrakeMesh, _ put: (V) -> V, _ turn: (V) -> V, _ coat: (V, Float) -> Coat) {
    var ready = [Vertex]()
    ready.reserveCapacity(m.points.count)
    for i in m.points.indices {
      ready.append(shade(put(m.points[i]), turn(m.normals[i]), coat(m.points[i], m.hollow[i])))
    }
    for f in m.faces { face(ready[Int(f.x)], ready[Int(f.y)], ready[Int(f.z)]) }
  }
}

// MARK: - Dragon's road

// One curve through the whole attack: out of the turf, round the caster, up
// into the strike, down the lane, round the target and up again. The body is
// only ever a window on this curve, so the tail goes where the head went.
private struct DrakePath {
  typealias V = SIMD3<Float>
  private var points = [V](), length = [Float]()
  private(set) var reared: Float = 0, struck: Float = 0, end: Float = 0

  init(_ base: V, _ mark: V, _ axis: V, _ near: V) {
    func ring(_ c: V, _ degrees: Float, _ r: Float, _ y: Float) -> V {
      let a = degrees * .pi / 180
      return V(c.x, 0, c.z) + axis * (r * cos(a)) + near * (r * sin(a)) + V(0, y, 0)
    }
    let up = V(0, 1, 0)
    let own: [V] = [
      ring(base, 262, 1.10, -1.35), ring(base, 238, 1.04, -0.62), ring(base, 206, 0.98, 0.02),
      ring(base, 168, 0.94, 0.30), ring(base, 128, 0.92, 0.29), ring(base, 88, 0.92, 0.25),
      ring(base, 46, 0.90, 0.33), ring(base, 4, 0.86, 0.56), ring(base, -42, 0.84, 0.84),
      ring(base, -88, 0.82, 1.08), ring(base, -132, 0.76, 1.31), ring(base, -176, 0.62, 1.58),
      base + axis * -0.34 + near * 0.26 + up * 1.98, base + axis * 0.08 + near * 0.50 + up * 2.24,
      base + axis * 0.56 + near * 0.56 + up * 2.10,
    ]
    let foe: [V] = [
      base + (mark - base) * 0.47 + near * 0.36 + up * 1.56,
      mark - axis * 0.62 + near * 0.05 + up * 0.72,
      ring(mark, 226, 0.80, 0.44), ring(mark, 270, 0.88, 0.34), ring(mark, 316, 0.92, 0.27),
      ring(mark, 362, 0.94, 0.24), ring(mark, 408, 0.94, 0.22), ring(mark, 452, 0.94, 0.24),
      ring(mark, 498, 0.92, 0.38), ring(mark, 544, 0.90, 0.68), ring(mark, 590, 0.88, 1.00),
      ring(mark, 634, 0.82, 1.32), ring(mark, 680, 0.70, 1.64),
      mark + axis * 0.34 - near * 0.10 + up * 2.02, mark + axis * 0.02 - near * 0.22 + up * 2.16,
      mark - axis * 0.20 - near * 0.24 + up * 1.90,
    ]
    let all = own + foe
    let fine = 9
    for i in 0..<all.count - 1 {
      let p = all[max(0, i - 1)], q = all[i], r = all[i + 1], s = all[min(all.count - 1, i + 2)]
      for j in 0..<fine {
        let t = Float(j) / Float(fine), t2 = t * t, t3 = t2 * t
        let a = q * 2 + (r - p) * t
        let b2 = (p * 2 - q * 5 + r * 4 - s) * t2
        let b3 = (q * 3 - p - r * 3 + s) * t3
        let b = b2 + b3
        points.append((a + b) * 0.5)
      }
    }
    points.append(all[all.count - 1])
    length = [0]
    for i in 1..<points.count { length.append(length[i - 1] + simd_length(points[i] - points[i - 1])) }
    reared = length[(own.count - 1) * fine]
    struck = length[(own.count + 1) * fine]
    end = length[length.count - 1]
  }

  func callAsFunction(_ q: Float) -> V {
    if q <= 0 { return points[0] + (points[0] - points[1]) * (-q / max(0.001, length[1])) }
    var lo = 0, hi = length.count - 1
    if q >= length[hi] { return points[hi] }
    while hi - lo > 1 {
      let m = (lo + hi) / 2
      if length[m] <= q { lo = m } else { hi = m }
    }
    return points[lo] + (points[hi] - points[lo]) * ((q - length[lo]) / max(1e-5, length[hi] - length[lo]))
  }
}

private struct Drake {
  typealias V = SIMD3<Float>
  typealias Coat = CinderForge.Coat
  static let size: Float = 5.7
  struct Rib {
    let p, along, back, flank: V
    let r, s, q: Float
  }
  let c: Cinder
  let road: DrakePath
  let head: Float
  let axis, near: V

  init(_ c: Cinder, _ base: V, _ mark: V, _ axis: V, _ near: V) {
    self.c = c
    self.axis = axis
    self.near = near
    road = DrakePath(base, mark, axis, near)
    let start = road.reared * c.risen
    if c.h < 0 {
      head = start
    } else if !c.struck {
      head = start + (road.struck - start) * powf(c.h / c.arrival, 1.7)
    } else {
      let u = min(1, (c.b - 7) / (Cinder.coiled - 7))
      head = road.struck + (road.end - road.struck) * (1 - powf(1 - u, 1.55))
    }
  }

  // The living curve: a slow swim while it waits, a hard shudder in the breath.
  func at(_ q: Float) -> V {
    let wait = smooth(c.age, 84, 124) * (1 - smooth(c.h, 0, 4))
    let blow = smooth(c.b, Cinder.breath - 1, Cinder.breath + 2) * (1 - smooth(c.b, Cinder.spent - 4, Cinder.spent + 2))
    let wave = sin(q * 1.9 - c.time * 0.10)
    let front = smooth(q, head - 2.2, head)
    var p = road(q) + V(0, (0.030 * wave) * (0.4 + wait), 0)
    p += near * (0.085 * wait * front * sin(c.time * 0.061)) + V(0, 0.055 * wait * front * sin(c.time * 0.083), 0)
    // Neck pulled back for the breath in, then pressed down behind it.
    let load = smooth(c.b, Cinder.coiled - 3, Cinder.breath - 1) * (1 - smooth(c.b, Cinder.breath, Cinder.breath + 3))
    p += (V(0, 0.16, 0) + axis * 0.07) * (load * front) - V(0, 0.08, 0) * (blow * front)
    p += near * (0.012 * blow * front * sin(c.b * 2.6))
    return p
  }

  // Fat behind the shoulders, thin at the neck, whip at the tail.
  static func girth(_ s: Float) -> Float {
    let neck = 0.118 + 0.050 * smooth(s, 0.02, 0.26)
    return neck * powf(max(0, 1 - s), 0.62) * (1 + 0.24 * smooth(s, 0.3, 0.6)) + 0.004
  }

  func rib(_ s: Float) -> Rib {
    let q = head - s * Self.size
    let p = at(q)
    var t = at(q + 0.035) - at(q - 0.035)
    t = simd_length_squared(t) > 1e-10 ? normalize(t) : axis
    let ref = V(0, 1, 0) - axis * 0.55 + near * 0.16
    var back = ref - t * dot(ref, t)
    back = simd_length_squared(back) > 1e-6 ? normalize(back) : near
    return Rib(p: p, along: t, back: back, flank: cross(back, t), r: Self.girth(s), s: s, q: q)
  }

  // It burns from the tail up once the breath is spent.
  static func front(_ b: Float) -> Float { 1.36 * (1 - smooth(b, Cinder.spent - 5, Cinder.spent + 11)) - 0.03 }
  var burnt: Float { Self.front(c.b) }
  func hot(_ s: Float) -> Float {
    guard c.b > 0 else { return 0 }
    let charge = smooth(c.b, Cinder.coiled - 2, Cinder.breath + 4)
    let pulse = 0.5 + 0.5 * sin(s * 26 + c.b * 0.62)
    return min(1, 0.30 * charge * pulse + smooth(s, burnt - 0.30, burnt))
  }
  var gape: Float {
    let roar = c.on(114, 121, 146, 160) * (1 - smooth(c.h, 0, 2))
    let snarl = 0.16 * smooth(c.age, 60, 90)
    let lunge = c.strike(0.5, c.arrival - 1, c.arrival + 0.5, c.arrival + 4)
    let blow = smooth(c.b, Cinder.breath - 3, Cinder.breath) * (1 - smooth(c.b, Cinder.spent - 2, Cinder.spent + 5))
    return min(1, snarl + max(roar, max(lunge * 1.1, blow)))
  }
  var throat: Float {
    let load = 0.35 + 0.65 * smooth(c.age, 118, 210)
    return c.h < 0 ? load * smooth(c.age, 90, 118) : 1 - smooth(c.b, Cinder.spent, Cinder.spent + 6)
  }

  static let hide = Coat(dark: V(0.020, 0.010, 0.095), lit: V(0.075, 0.040, 0.38), rim: V(0.50, 0.08, 0.70), gloss: 0.06)
  static let plate = Coat(dark: V(0.045, 0.018, 0.21), lit: V(0.145, 0.085, 0.70), rim: V(0.72, 0.14, 0.95), gloss: 0.22)
  static let belly = Coat(dark: V(0.50, 0.15, 0.030), lit: V(1, 0.63, 0.17), rim: V(1, 0.32, 0.10), gloss: 0.16)
  static let gold = Coat(dark: V(0.46, 0.16, 0.024), lit: V(1, 0.70, 0.18), rim: V(1, 0.45, 0.10), gloss: 0.55)
  static func lava(_ x: Float) -> Coat {
    let v = ramp(CinderForge.rage, 0.34 + 0.56 * x)
    return Coat(dark: v * 0.75, lit: v, rim: V(0.4, 0.2, 0.05), gloss: 0)
  }
  // Heat comes up through violet and rose, never as a white veil.
  static func heated(_ coat: Coat, _ x: Float) -> Coat {
    coat.mix(lava(-0.25 + 1.25 * x), smooth(x, 0.02, 0.42))
  }

  // Head frame at the end of the neck. It looks where it means to go.
  func skull(_ mark: V) -> (at: V, x: V, y: V, z: V) {
    let neck = rib(0)
    let wait = smooth(c.age, 78, 118) * (1 - smooth(c.h, 0, 3))
    let pour = smooth(c.b, Cinder.coiled - 5, Cinder.coiled + 1)
    let toFoe = normalize(mark + V(0, 0.6, 0) - neck.p)
    let toFloor = normalize(mark - near * 0.26 + V(0, 0.05, 0) - neck.p)
    var z = neck.along
    z += (normalize(toFoe + near * (0.30 + 0.10 * sin(c.time * 0.07))) - z) * wait
    z += (normalize(toFloor + near * 0.10) - z) * pour
    z = normalize(z)
    let ref = neck.back + near * 0.25 * wait
    let y = normalize(ref - z * dot(ref, z))
    return (neck.p + z * 0.10, cross(y, z), y, z)
  }

  func forge(_ f: inout CinderForge, _ mark: V) {
    let edge = burnt
    guard edge > 0.07, c.h >= 0 || c.risen > 0.01 else { return }
    let rings = 76, sides = 12
    var ribs = [Rib]()
    for i in 0...rings {
      let s = Float(i) / Float(rings)
      ribs.append(rib(min(s, edge)))
      if s >= edge { break }
    }
    func out(_ r: Rib, _ a: Float) -> V { r.back * cos(a) + r.flank * sin(a) }
    for i in 1..<ribs.count {
      let p = ribs[i - 1], q = ribs[i]
      if max(p.p.y, q.p.y) < -0.12 { continue }
      let heat = hot(q.s)
      for j in 0..<sides {
        let a = 2 * Float.pi * (Float(j) - 0.5) / Float(sides), b = a + 2 * Float.pi / Float(sides)
        let under = cos((a + b) * 0.5) < -0.42
        var coat = under ? Self.belly : Self.hide
        if under && i.isMultiple(of: 2) { coat = coat.mix(Self.hide, 0.42) }
        coat = Self.heated(coat, heat)
        let na = out(p, a), nb = out(p, b), nc = out(q, b), nd = out(q, a)
        let step: Float = under && i.isMultiple(of: 2) ? 0.93 : 1
        let va = f.shade(p.p + na * (p.r * step), na, coat), vb = f.shade(p.p + nb * (p.r * step), nb, coat)
        let vc = f.shade(q.p + nc * (q.r * step), nc, coat), vd = f.shade(q.p + nd * (q.r * step), nd, coat)
        f.face(va, vb, vc)
        f.face(va, vc, vd)
      }
    }
    // Overlapping scales on the back and flanks, laid from the tail.
    let rows = 74
    f.lean = 0.012
    for i in 1..<rows {
      let s = Float(i) / Float(rows)
      guard s < edge - 0.01 else { break }
      let r = rib(s)
      if r.p.y < -0.1 { continue }
      let odd = i.isMultiple(of: 2)
      let heat = hot(s)
      for j in 0..<(odd ? 5 : 4) {
        let a = (Float(j) - (odd ? 2 : 1.5)) * 0.66
        let n = out(r, a)
        guard dot(n, f.view) > -0.35 else { continue }
        let w = cross(n, r.along) * (r.r * 0.40)
        let root = r.p + n * (r.r * 0.96) + r.along * 0.045
        let tip = r.p + n * (r.r * 1.13) - r.along * 0.078
        let tone = 0.32 * ash(Float(i * 7 + j), 3) + 0.24 * abs(a) / 1.4
        f.scale(root, tip, w, n * (r.r * 0.15), Self.heated(Self.plate.mix(Self.hide, tone), heat))
      }
    }
    // The crest: gold spines at the neck that burn at their tips.
    f.lean = 0.02
    let spines = 31
    for i in 1..<spines {
      let s = Float(i) / Float(spines)
      guard s < edge - 0.02 else { break }
      let r = rib(s)
      if r.p.y < -0.1 { continue }
      let tall = (0.15 + 0.05 * sin(Float(i) * 2.4)) * (1 - 0.62 * s) * (0.8 + 0.2 * smooth(s, 0, 0.1))
      let foot = r.p + r.back * (r.r * 0.9)
      let tip = foot + r.back * tall - r.along * (tall * 0.95)
      let coat = Self.heated(Self.gold.mix(Self.lava(0.45), 0.45), hot(s))
      for hand: Float in [-1, 1] {
        let a = foot + r.along * 0.055, b = foot - r.along * 0.07, m = foot + r.flank * (hand * 0.022) + r.back * (tall * 0.25)
        let n = normalize(r.flank * hand + r.back * 0.35)
        guard dot(n, f.view) > 0 else { continue }
        let red = Self.lava(0.12)
        f.sheet(f.shade(a, n, coat), f.shade(m, n, coat), f.shade(tip, n, red))
        f.sheet(f.shade(m, n, coat), f.shade(b, n, coat), f.shade(tip, n, red))
      }
    }
    f.lean = 0
    // Two pairs of short legs, clawing at the air on the way past.
    for (k, s) in [Float(0.20), 0.60].enumerated() where s < edge - 0.04 {
      let r = rib(s)
      if r.p.y < 0.02 { continue }
      for hand: Float in [-1, 1] {
        let kick = sin(c.time * 0.13 + Float(k) * 2 + hand)
        let coat = Self.heated(Self.plate, hot(s))
        let hip = r.p + r.flank * (hand * r.r * 0.75) - r.back * (r.r * 0.3)
        let knee = hip + r.flank * (hand * 0.13) - r.back * 0.06 - r.along * (0.08 + 0.03 * kick)
        let wrist = knee + r.flank * (hand * 0.03) - r.back * 0.11 + r.along * (0.10 + 0.05 * kick)
        f.tube([hip, (hip + knee) * 0.5 + r.back * 0.02, knee, (knee + wrist) * 0.5, wrist], 0.062, 0.030, 7, coat)
        for t in -1...1 {
          let d = normalize(r.along * 0.9 - r.back * 0.55 + r.flank * (0.55 * Float(t)))
          f.tube([wrist, wrist + d * 0.060 + r.back * 0.012, wrist + d * 0.105 - r.back * 0.032], 0.020, 0.002, 5, Self.gold)
        }
      }
    }
    face(&f, mark)
  }

  private func face(_ f: inout CinderForge, _ mark: V) {
    let k = skull(mark)
    guard k.at.y > -0.2 else { return }
    let heat = hot(0)
    // The skull goes last and goes quickly.
    let born = 0.33 * smooth(burnt, 0.07, 0.20)
    guard born > 0.02 else { return }
    let mad = 0.5 + 0.5 * sin(c.time * 0.35)
    func turn(_ v: V) -> V { k.x * v.x + k.y * v.y + k.z * v.z }
    func put(_ v: V) -> V { k.at + turn(v) * born }
    let open = 0.72 * gape
    let hinge = V(0, -0.06, -0.10)
    let swing = simd_quatf(angle: open, axis: V(1, 0, 0))
    let nod = simd_quatf(angle: -0.30 * gape, axis: V(1, 0, 0))
    func upper(_ v: V) -> V { put(hinge + nod.act(v - hinge)) }
    func lower(_ v: V) -> V { put(hinge + swing.act(v - hinge)) }
    let glow = Self.lava(0.45 + 0.55 * throat)
    f.lean = 0.02
    f.mesh(.skull, upper, { turn(nod.act($0)) }, { p, hollow in
      let ridge = smooth(p.y, 0.16, 0.36)
      var coat = Self.hide.mix(Self.plate, 0.35 + 0.65 * ridge)
      let lip = (1 - smooth(p.y, -0.04, 0.045)) * smooth(p.z, -0.1, 0.1)
      coat = coat.mix(Self.gold, max(0.85 * lip, 0.75 * smooth(abs(p.x), 0.44, 0.58)))
      let inside = hollow * (1 - smooth(p.y, -0.03, 0.05))
      coat = coat.mix(Coat(dark: .zero, lit: V(0.03, 0.004, 0.03), rim: .zero), hollow * 0.9)
      return Self.heated(coat.mix(glow, inside * throat), heat)
    })
    f.mesh(.jaw, lower, { turn(swing.act($0)) }, { p, hollow in
      Self.heated(Self.belly.mix(Self.hide, 0.75 * smooth(p.y, -0.17, -0.09)).mix(glow, hollow), heat)
    })
    // Furnace at the back of the mouth.
    if gape > 0.2 {
      let r = born * 0.17
      f.ball(put(V(0, -0.11, 0.12)), k.x * r, k.y * (r * (0.4 + 0.8 * gape)), k.z * r * 1.5, glow, 10, 6)
    }
    f.lean = 0.05
    for hand: Float in [-1, 1] {
      // Lit eyes under the brow with a slit, narrowed.
      let eye = Coat(dark: V(1, 0.34, 0.02), lit: V(1, 0.88, 0.34), rim: V(1, 0.4, 0), gloss: 0.8)
      let e = V(hand * 0.262, 0.222, 0.222)
      let r = born * 0.075
      let look = turn(nod.act(V(hand, 0, 0)))
      f.ball(upper(e), look * r * 0.8, k.y * r * 0.82, k.z * r * 1.45, eye, 10, 6)
      f.lean = 0.07
      f.ball(upper(e + V(hand * 0.055, 0, 0.012)), look * r * 0.32, k.y * r * 0.76, k.z * r * 0.30,
             Coat(dark: V(0.06, 0, 0.02), lit: V(0.10, 0.01, 0.03), rim: .zero), 8, 5)
      f.lean = 0.05
      // Fangs.
      for (z, w, l) in [(Float(0.92), Float(0.085), Float(0.15)), (0.80, 0.135, 0.24), (0.64, 0.155, 0.13),
                        (0.48, 0.175, 0.12), (0.32, 0.20, 0.10)] {
        f.tube([upper(V(hand * w, -0.05, z)), upper(V(hand * w * 1.04, -0.06 - l * 0.6, z + 0.012)),
                upper(V(hand * w * 0.97, -0.06 - l, z - 0.03))], born * 0.036, 0.001, 6, CinderForge.ivory)
      }
      for (z, w, l) in [(Float(0.83), Float(0.06), Float(0.12)), (0.72, 0.115, 0.19), (0.54, 0.145, 0.11), (0.38, 0.17, 0.09)] {
        f.tube([lower(V(hand * w, -0.11, z)), lower(V(hand * w * 1.04, -0.09 + l * 0.6, z)),
                lower(V(hand * w, -0.09 + l, z - 0.025))], born * 0.032, 0.001, 6, CinderForge.ivory)
      }
      // Antlers.
      f.lean = 0
      let horn = [V(0.17, 0.36, -0.28), V(0.24, 0.58, -0.48), V(0.36, 0.76, -0.78), V(0.50, 0.98, -1.02), V(0.52, 1.24, -1.12)]
      f.tube(horn.map { upper($0 * V(hand, 1, 1)) }, born * 0.085, born * 0.006, 8, Self.gold, bulge: born * 0.012)
      let fork = [V(0.31, 0.70, -0.67), V(0.42, 0.72, -0.94), V(0.50, 0.68, -1.20)]
      f.tube(fork.map { upper($0 * V(hand, 1, 1)) }, born * 0.05, born * 0.004, 6, Self.gold)
      // Whiskers trail on their own slow wave.
      var hair = [V]()
      for i in 0...11 {
        let u = Float(i) / 11
        let w = sin(c.time * 0.12 - u * 4.4 + hand)
        hair.append(upper(V(hand * (0.19 + 0.62 * u + 0.12 * w * u), 0.04 + 0.30 * u * (1 - u) + 0.20 * w * u - 0.25 * u * u,
                            0.90 - 0.30 * u - 1.35 * u * u)))
      }
      f.tube(hair, born * 0.032, born * 0.006, 5, Self.gold)
    }
    // A mane of dragonfire streaming off the back of the skull.
    f.lean = -0.03
    let blaze = 0.72 + 0.28 * smooth(c.age, 110, 200) + 0.35 * smooth(c.b, 0, 6) * (1 - smooth(c.b, Cinder.spent, Cinder.spent + 8))
    for i in 0..<13 {
      let n = Float(i)
      let a = (n - 6) * 0.36
      let d = V(sin(a), cos(a), 0)
      let lick = sin(c.time * 0.24 + n * 2.1)
      let l = blaze * (0.92 + 0.42 * ash(n, 5) + 0.12 * lick) * (1 - 0.24 * abs(a) / 2.2)
      let from = V(d.x * 0.27, 0.10 + d.y * 0.20, -0.34)
      let flow = V(d.x * 0.40, d.y * 0.42, -0.62)
      f.tongue(upper(from), upper(from + flow * (0.42 * l)), upper(from + V(flow.x * 1.0, flow.y * 1.1 + 0.05 * lick, flow.z * 1.5) * (0.82 * l)),
               upper(from + V(flow.x * 0.8, flow.y * 1.5 + 0.12 * lick, flow.z * 2.3) * l), born * 0.115 * (0.8 + 0.2 * mad), n * 1.7 + c.time * 0.3,
               CinderForge.rage, heat: 0.92, sides: 7, steps: 8)
    }
    f.lean = 0
  }
}

// MARK: - Drawing

extension BattleInk {
  mutating func drawCinder(
    _ beat: BattleBeat, root: V, target: V, view: V, right: V, vertical: V, axis: V
  ) -> Bool {
    guard let c = Cinder(beat) else { return false }
    guard !beat.missed else { return true }
    if c.dragon ? c.h >= c.span - 1 : c.age >= c.duration - 1 { return true }
    let up = V(0, 1, 0)
    let side = cross(up, axis)
    // Take the performers' own motion back out. Fire and ground don't follow.
    let own = c.caster(), foe = c.receiver()
    let left = V(axis.z, 0, -axis.x)
    let stand = root - left * own.position.x - axis * own.position.y
    let facing = axis * cos(foe.yaw) + side * sin(foe.yaw)
    let chest = (up * cos(foe.tilt) - facing * sin(foe.tilt)) * (0.52 * foe.scale)
    let under = target - chest + axis * foe.position.y + left * foe.position.x
    let floor: Float = 0.052
    let base = V(stand.x, floor, stand.z), mark = V(under.x, floor, under.z)
    let near = V(0.6, 0, 0.8)
    var forge = CinderForge(view)
    if c.dragon {
      DrakeMesh.prepare()
      rageDraw(&forge, c, base, mark, axis, near, view, right, vertical)
    } else {
      wispDraw(&forge, c, base, mark, axis, near, view, right, vertical)
    }
    return true
  }

  private mutating func cinderQuad(_ a: V, _ b: V, _ c: V, _ d: V, _ p: C, _ q: C, _ r: C, _ s: C) {
    let w = Vertex(position: a, color: p), x = Vertex(position: b, color: q)
    let y = Vertex(position: c, color: r), z = Vertex(position: d, color: s)
    vertices.append(contentsOf: [w, x, y, y, z, w])
  }

  // Soft-edged char with a ragged rim, flat on the turf.
  private mutating func cinderScorch(_ p: V, _ r: Float, _ seed: Float, _ alpha: Float, _ glow: V) {
    guard alpha > 0.01, r > 0.01 else { return }
    let n = 22
    func rim(_ i: Int, _ k: Float) -> V {
      let a = Float(i % n) * 2 * .pi / Float(n)
      let w = 1 + 0.13 * sin(3 * a + seed) + 0.10 * sin(7 * a - seed * 2) + 0.05 * sin(13 * a)
      return p + V(cos(a), 0, sin(a)) * (r * k * w)
    }
    let heart = C(V(0.030, 0.019, 0.013) + glow, 0.90 * alpha), mid = C(V(0.024, 0.017, 0.010) + glow * 0.4, 0.80 * alpha)
    let end = C(0.030, 0.026, 0.010, 0)
    for i in 0..<n {
      cinderQuad(p, p, rim(i, 0.55), rim(i + 1, 0.55), heart, heart, mid, mid)
      cinderQuad(rim(i, 0.55), rim(i + 1, 0.55), rim(i + 1, 1), rim(i, 1), mid, mid, end, end)
    }
  }

  private mutating func cinderSpark(_ tail: V, _ head: V, _ w: Float, _ color: C, _ view: V) {
    let n = cross(head - tail, view)
    guard length_squared(n) > 1e-9, color.w > 0.01 else { return }
    let width = normalize(n) * w
    strip([tail, head + (head - tail) * 0.13], [width, width], color, 2)
  }

  // MARK: Will-O-Wisp

  // Where ghost i floats at tick t, before anyone touches it.
  private func wispSpot(_ i: Int, _ t: Float, _ base: V, _ mark: V, _ axis: V, _ near: V) -> V {
    let k = Float(i)
    let up = V(0, 1, 0)
    // Struck low in a horseshoe behind the caster, then lifted over it.
    let lit = Cinder.lit(i)
    let a = (152 + 31 * k + 7 * sin(t * 0.03 + k)) * .pi / 180
    let float = smooth(t, lit + 4, lit + 40)
    let r = 0.80 + 0.12 * sin(k * 2.2)
    let bob = 0.045 * sin(t * 0.115 + k * 1.9)
    let high = 0.30 + float * (0.72 + 0.28 * sin(k * .pi / 6)) + bob
    let home = base + axis * (r * cos(a)) + near * (r * sin(a)) + up * high
    // The ring at the other end closes a little on every lap.
    let speed = smooth(t, 140, 186)
    let turn = 0.052 * (t - 130) + 0.55 * speed * (t - 150) * 0.05 + k * 2 * .pi / Float(Cinder.count)
    let wide = 1.02 - 0.17 * smooth(t, 150, 186)
    let ring = mark + axis * (wide * cos(turn)) + near * (wide * sin(turn))
      + up * (0.52 + 0.17 * sin(turn * 2 + k) + bob)
    // A file with a wobble in it. They hesitate halfway across.
    let go = Cinder.leave(i)
    let raw = min(1, max(0, (t - go) / 48))
    let u = raw * raw * (3 - 2 * raw) + 0.05 * sin(2 * .pi * raw)
    guard u > 0 else { return home }
    let arc = sin(.pi * min(1, max(0, u)))
    let snake = near * (0.34 * arc * sin(u * 7.4 + k * 0.5)) + up * (arc * (0.30 + 0.13 * sin(u * 9.5 + k)))
    return home + (ring - home) * u + snake
  }

  private func wispBody(
    _ f: inout CinderForge, _ p: V, _ drift: V, _ size: Float, _ look: V, _ k: Float, _ t: Float,
    grin: Float, burn: Float
  ) {
    guard size > 0.006 else { return }
    let up = V(0, 1, 0)
    let stretch = min(1.6, length(drift) * 13)
    var tail = up - (length_squared(drift) > 1e-9 ? normalize(drift) : .zero) * V(1, 0.45, 1) * min(1.7, stretch * 1.4)
    // Never let the tail blow across its own face.
    let over = dot(tail, f.view) - 0.15
    if over > 0 { tail -= f.view * (0.9 * over) }
    tail = normalize(tail)
    let z = normalize(look)
    let y = normalize(up - z * dot(up, z))
    let x = cross(y, z)
    let sway = cross(tail, z)
    let tall = size * (3.6 + 0.9 * stretch)
    func spine(_ v: Float) -> V {
      let q = v * v
      return p - tail * (size * 0.95) + (tail * (0.55 * v + 0.45 * q) + up * (0.12 * q)) * tall
        + sway * (size * 0.62 * q * sin(t * 0.21 + k * 2 - v * 4.6))
    }
    func fold(_ u: Float, _ v: Float) -> Float {
      sin(4 * 2 * .pi * u + 3.6 * v - t * 0.20 + k) + 0.5 * sin(7 * 2 * .pi * u - 5 * v + t * 0.27)
    }
    f.skin(18, 14, { u, v in
      let o = spine(v)
      let d = normalize(spine(v + 0.03) - spine(max(0, v - 0.03)) + V(0, 1e-5, 0))
      let i = normalize(x - d * dot(x, d))
      let a = 2 * Float.pi * u
      let round = sqrt(max(0, 1 - powf(1 - min(1, v / 0.30), 2)))
      let r = size * round * powf(max(0, 1 - max(0, v - 0.24) / 0.76), 1.25) * (1 + 0.115 * fold(u, v) * smooth(v, 0.20, 0.6))
      return o + (i * cos(a) + cross(d, i) * sin(a)) * r
    }, { facing, n, u, v in
      let core = smooth(facing, 0.02, 0.98)
      let heat = (0.20 + 0.73 * core) * (1 - 0.72 * smooth(v, 0.30, 1)) - 0.05 * fold(u, v) * smooth(v, 0.2, 0.5) + 0.07 * n.y
      var rgb = ramp(CinderForge.ghost, heat)
      rgb += (ramp(CinderForge.ember, heat) - rgb) * burn
      return C(rgb, 1)
    })
    // Loose licks that leave the tail and shrink.
    for i in 0..<3 {
      let u = (t * 0.034 + Float(i) / 3 + k * 0.37).truncatingRemainder(dividingBy: 1)
      let r = size * 0.30 * sin(.pi * u)
      let q = spine(0.62 + 0.55 * u) + sway * (size * 0.55 * (Float(i) - 1))
      f.tongue(q, q + tail * r, q + tail * (2.1 * r) + sway * (0.5 * r), q + tail * (3.4 * r), r * 0.62, k + t * 0.2,
               CinderForge.ghost, burn > 0 ? (CinderForge.ember, burn) : nil, heat: 0.78, sides: 6, steps: 6)
    }
    // Two hollow eyes and a small mouth.
    let ink = CinderForge.Coat(dark: V(0.006, 0.004, 0.045), lit: V(0.012, 0.012, 0.11), rim: V(0.02, 0.05, 0.4))
    let blink = 1 - 0.88 * smooth(sin(t * 0.083 + k * 2.6), 0.975, 0.995)
    let heart = spine(0.26)
    f.lean = size * 1.2
    for hand: Float in [-1, 1] {
      let e = heart + (x * (hand * 0.36) + y * 0.13 + z * 0.86) * size
      f.ball(e, (x + y * (0.24 * hand)) * (size * 0.145), (y - x * (0.24 * hand)) * (size * (0.25 * blink)), z * (size * 0.11), ink, 10, 6)
    }
    f.ball(heart + (y * (-0.25 - 0.08 * grin) + z * 0.90) * size, x * (size * (0.10 + 0.15 * grin)), y * (size * (0.055 + 0.15 * grin)),
           z * (size * 0.08), ink, 10, 6)
    f.lean = 0
  }

  private mutating func wispDraw(
    _ f: inout CinderForge, _ c: Cinder, _ base: V, _ mark: V, _ axis: V, _ near: V, _ view: V, _ right: V, _ vertical: V
  ) {
    let t = c.age
    let up = V(0, 1, 0)
    let turning = smooth(t, 198, 214)
    let blue = V(0.05, 0.36, 1), red = V(1, 0.27, 0.03)
    let hue = blue + (red - blue) * turning
    let lamps = smooth(t, 14, 60) * (1 - smooth(t, 96, 128))
    let circle = smooth(t, 128, 164) * (1 - smooth(t, 222, 250))
    let flare = c.on(Cinder.bite, Cinder.bite + 9, 214, 246)
    let mid = wispSpot(3, t, base, mark, axis, near)
    let train = c.on(94, 106, 134, 150)
    bend(normalize(up + axis * 0.06), C(base - near * 0.25, 0.42 * lamps),
         C(V(mid.x, 0.06, mid.z), 0.40 * train), C(mark, 0.46 * circle + 0.40 * flare))
    var light = Impact(tint: C(hue, 1))
    if t >= Cinder.bite + 1 && t < Cinder.bite + 14 {
      light = Impact(source: C(mark + up * 0.30, t - Cinder.bite), impulse: C(up, 0.62), tint: C(hue, 1))
    }
    illuminate(light)

    // Burnt turf goes down first.
    let burnt = smooth(t, Cinder.bite + 2, Cinder.bite + 20) * (1 - smooth(t, c.duration - 24, c.duration - 3))
    let cool = 1 - smooth(t, 212, 244)
    cinderScorch(mark, 0.92 * (0.6 + 0.4 * smooth(burnt, 0, 1)), 1.4, 0.72 * burnt, V(0.10, 0.012, 0.002) * cool)

    for i in 0..<Cinder.count {
      let k = Float(i)
      let lit = Cinder.lit(i)
      guard t > lit - 7 else { continue }
      let last = i == Cinder.count - 1
      let full = (last ? 0.108 : 0.128 + 0.014 * sin(k * 2.7))
      // A coal in the grass, a spit of sparks, then the ghost stretches out.
      if t < lit + 13 {
        let spot = wispSpot(i, lit, base, mark, axis, near)
        for j in 0..<9 {
          let n = Float(j) + 11 * k
          let u = (t - lit) / (8 + 5 * ash(n, 2))
          guard u > 0, u < 1 else { continue }
          let a = n * 2.4
          let d = near * cos(a) + axis * sin(a) + up * (0.5 + ash(n, 4))
          let q = spot + d * (0.31 * u * (2 - u))
          cinderSpark(q - d * (0.10 * (1 - u)), q, 0.016 * (1 - u), C(0.16, 0.62, 1, 1 - u), view)
        }
      }
      let pop = smooth(t, lit, lit + 6) * (1 + 0.55 * c.on(lit + 1, lit + 5, lit + 6, lit + 15))
      let dive = Cinder.dive(i)
      let fall = min(1, max(0, (t - dive) / 11))
      guard fall < 1 else { continue }
      var p = wispSpot(i, min(t, dive), base, mark, axis, near)
      var drift = p - wispSpot(i, min(t, dive) - 1.5, base, mark, axis, near)
      var size = full * pop
      var look = view + normalize(mark + up * 0.6 - p) * 0.42
      var grin = 0.25 + 0.75 * c.on(150, 160, 178, 188) * (0.5 + 0.5 * sin(t * 0.55 + k))
      if fall > 0 {
        // Rear up, then straight in at the ribs.
        let u = fall * fall
        let end = mark + (p - mark) * 0.24 + up * 0.10
        p += (end - p) * u + up * (0.27 * sin(.pi * min(1, fall * 1.25)))
        drift = (end - p) * (0.10 * fall)
        size *= 1 - 0.35 * smooth(fall, 0.6, 1)
        grin = 1
      }
      if last {
        // The small one loses its nerve, slips out to the near side, away from the face, and peeks.
        let shy = smooth(t, 182, 206)
        let perch = mark + near * 1.02 + axis * 0.62 + up * (0.50 + 0.05 * sin(t * 0.13))
        let before = p
        p += (perch - p) * shy
        drift = drift * (1 - shy) + (p - before) * 0.02 * shy * (1 - shy)
        look += (view * 1.0 + axis * 0.35 * sin((t - 200) * 0.12) - look) * shy
        let gone = smooth(t, 232, 239)
        size *= (1 + 0.35 * c.on(226, 231, 232, 238)) * (1 - gone)
        grin = max(grin * (1 - shy), 0.7 * c.on(208, 214, 222, 229))
        if t > 234 {
          for j in 0..<6 {
            let u = (t - 234) / 15
            guard u < 1 else { continue }
            let a = Float(j) * 1.047
            let d = right * cos(a) + vertical * sin(a)
            f.billow(perch + d * (0.05 + 0.17 * u * (2 - u)) + up * (0.12 * u), 0.058 * sin(.pi * powf(u, 0.5)), Float(j) + 2,
                     blue * (0.25 * (1 - u)), 1 - smooth(u, 0.55, 1))
          }
        }
      }
      wispBody(&f, p, drift, size, look, k, t, grin: grin, burn: 0)
      // Pinpricks of cold light left hanging along the way.
      let moving = min(1, length(drift) * 22)
      for j in 0..<5 where moving > 0.05 && fall == 0 {
        let lag = 4 + 5 * Float(j) + 2 * ash(k, Float(j))
        guard t - lag > lit + 8 else { continue }
        let q = wispSpot(i, t - lag, base, mark, axis, near) + V(ash(k, Float(j) + 3) - 0.5, 0.004 * lag - 0.06, ash(k, Float(j) + 6) - 0.5) * 0.16
        cinderSpark(q - up * 0.045, q, 0.013 * (1 - lag / 32), C(0.10, 0.52, 1, 0.85 * moving * (1 - lag / 32)), view)
      }
    }

    // The burn takes. Blue at the root, then ordinary, painful orange.
    if t > Cinder.bite - 1 {
      for i in 0..<17 {
        let k = Float(i)
        let start = Cinder.bite + 5 * ash(k, 21) + 0.4 * k
        let stop = 216 + 13 * ash(k, 22)
        let live = smooth(t, start, start + 8) * (1 - smooth(t, stop, stop + 16))
        guard live > 0.02 else { continue }
        let a = k * 2 * .pi / 17 + 0.15
        let out = axis * cos(a) + near * sin(a)
        let front = smooth(dot(out, normalize(V(view.x, 0, view.z))), -0.35, 0.75)
        let surge = 1 + 0.55 * c.on(Cinder.bite + 5, Cinder.bite + 13, Cinder.bite + 18, Cinder.bite + 30)
        let wave = 0.84 + 0.16 * sin(t * 0.42 + k * 2.3)
        let size = live * wave * surge
        let foot = mark + out * (0.60 + 0.17 * ash(k, 23)) - up * (0.13 * size)
        let tall = up * (size * (0.86 + 0.36 * ash(k, 24)) * (1 - 0.66 * front))
        let turn = cross(up, out)
        let warm = smooth(t, 199 + 9 * ash(k, 25), 210 + 9 * ash(k, 25))
        f.tongue(foot, foot + tall * 0.3 + out * (0.12 * size), foot + tall * 0.78 + turn * (0.10 * size * sin(k * 3)),
                 foot + tall - out * (0.20 * size) + turn * (0.13 * size * sin(t * 0.23 + k)), 0.112 * size * (1 - 0.3 * front),
                 k * 1.9 + t * 0.33, CinderForge.ghost, (CinderForge.ember, warm), sides: 8, steps: 9)
      }
      // Six lit tufts that go on burning after the ring has died.
      for i in 0..<8 {
        let k = Float(i)
        let live = smooth(t, 210 + k, 220 + k) * (1 - smooth(t, c.duration - 26 + 1.3 * k, c.duration - 14 + 1.2 * k))
        guard live > 0.02 else { continue }
        let a = k * 2.4 + 0.4
        let foot = mark + (axis * cos(a) + near * sin(a)) * (0.52 + 0.30 * ash(k, 31))
        let size = live * (0.7 + 0.3 * sin(t * 0.4 + k * 2))
        let tall = up * (size * (0.17 + 0.16 * ash(k, 32)))
        let sway = near * (0.06 * size * sin(t * 0.27 + k))
        f.tongue(foot, foot + tall * 0.4 - sway, foot + tall * 0.8 + sway, foot + tall - sway, 0.055 * size, k + t * 0.4,
                 CinderForge.ember, sides: 6, steps: 7)
      }
      let away = normalize(V(-view.x, 0, -view.z))
      for i in 0..<9 {
        let k = Float(i)
        let u = (t - 212 - 2.6 * k) / 24
        guard u > 0, u < 1 else { continue }
        let q = mark + away * (0.42 + 0.2 * ash(k, 41)) + cross(up, away) * (0.75 * (ash(k, 42) - 0.5)) + up * (0.35 + 1.05 * u)
        f.billow(q, (0.09 + 0.08 * ash(k, 43)) * smooth(u, 0, 0.35) * (1 - 0.6 * smooth(u, 0.6, 1)), k * 1.7 + u,
                 red * (0.28 * (1 - smooth(u, 0.1, 0.5))), 0.85 * (1 - smooth(u, 0.5, 1)))
      }
    }
    f.paint(&self)
    for i in 0..<26 where t > Cinder.bite {
      let k = Float(i)
      let u = (t - Cinder.bite - 34 * ash(k, 51)) / (18 + 12 * ash(k, 52))
      guard u > 0, u < 1 else { continue }
      let a = k * 2.4 + 1.3 * u
      let q = mark + (axis * cos(a) + near * sin(a)) * (0.42 + 0.42 * ash(k, 53)) + up * (0.12 + 1.25 * u)
      let warm = smooth(t, 196, 210)
      let color = blue + (V(1, 0.42, 0.07) - blue) * warm
      cinderSpark(q - up * 0.07, q, 0.019 * sin(.pi * u), C(color, sin(.pi * u)), view)
    }
  }

  // MARK: Dragon Rage

  private mutating func rageDraw(
    _ f: inout CinderForge, _ c: Cinder, _ base: V, _ mark: V, _ axis: V, _ near: V, _ view: V, _ right: V, _ vertical: V
  ) {
    let up = V(0, 1, 0)
    let b = c.b, t = c.time
    let drake = Drake(c, base, mark, axis, near)
    let skull = drake.skull(mark)
    let maw = skull.at + skull.z * 0.22 - skull.y * 0.04
    let away = normalize(V(-view.x, 0, -view.z))
    let blowing = smooth(b, Cinder.breath - 1, Cinder.breath + 2) * (1 - smooth(b, Cinder.spent - 4, Cinder.spent + 3))
    let spill = mark - near * 0.26

    // Light and wind.
    let tint = C(1, 0.17, 0.10, 1)
    let stir = c.on(14, 40, 96, 126) * (1 - smooth(c.h, 0, 5))
    let held = smooth(c.age, 90, 130) * c.kept * (1 - smooth(c.h, 0, 5))
    let race = c.strike(0, 4, c.arrival + 1, c.arrival + 8)
    let coil = smooth(b, 7, 14) * (1 - smooth(b, 24, 31))
    let after = smooth(b, Cinder.breath, Cinder.breath + 3) * (1 - smooth(b, Cinder.spent, Cinder.spent + 18))
    bend(normalize(up + axis * 0.08), C(base, 0.42 * stir + 0.30 * held), C(V(maw.x, 0.07, maw.z), 0.75 * race),
         C(mark, 0.40 * coil + 0.88 * after))
    var light = Impact(tint: tint)
    if c.struck && c.h < c.arrival + 13 {
      light = Impact(source: C(mark - axis * 0.42 + up * 0.62, c.h - c.arrival + 1), impulse: C(axis, 1.05), tint: tint)
    } else if b >= Cinder.breath + 2 && b < Cinder.breath + 18 {
      light = Impact(source: C(spill + up * 0.12, b - Cinder.breath - 1), impulse: C(up, 1.25), tint: tint)
    }
    illuminate(light)

    // The coil is branded into the turf under the target.
    let fade = 1 - smooth(c.h, c.span - 16, c.span - 3)
    let brand = c.struck ? smooth(b, Cinder.breath, Cinder.breath + 8) * fade : 0
    if brand > 0.01 {
      let cool = 1 - smooth(b, Cinder.spent - 2, Cinder.spent + 22)
      cinderScorch(mark, 1.18, 0.6, 0.62 * brand, V(0.05, 0.004, 0.012) * cool)
      let n = 64
      var prior: (V, V, Float)?
      for i in 0...n {
        let s = Float(i) / Float(n)
        guard s <= smooth(b, Cinder.breath, Cinder.breath + 13) + 0.01 else { break }
        let a = 0.7 + s * 10.4
        let out = axis * cos(a) + near * sin(a)
        let r = 0.24 + 0.86 * s + 0.018 * sin(a * 7)
        let w = 0.075 * sin(.pi * min(1, 0.12 + s * 0.98)) * (1 + 0.2 * sin(a * 11)) + 0.004
        let p = mark + out * r + up * 0.004
        if let q = prior {
          let hot = cool * (0.80 + 0.20 * sin(a * 3 - b * 0.35))
          let core = C(ramp(CinderForge.rage, 0.16 + 0.70 * hot), brand)
          let rim = C(0.020, 0.010, 0.014, 0.92 * brand), soft = C(0.020, 0.012, 0.012, 0)
          for hand: Float in [-1, 1] {
            cinderQuad(q.0, p, p + out * (hand * w), q.0 + q.1 * (hand * q.2), core, core, rim, rim)
            cinderQuad(q.0 + q.1 * (hand * q.2), p + out * (hand * w), p + out * (hand * w * 2.3), q.0 + q.1 * (hand * q.2 * 2.3),
                       rim, rim, soft, soft)
          }
        }
        prior = (p, out, w)
      }
    }

    // Fire wells up where it leaves the ground, and in its wake down the lane.
    let hole = base + (axis * cos(3.6) + near * sin(3.6)) * 0.98
    let spring = c.on(18, 34, 100, 128) * (1 - smooth(c.h, 0, 6))
    for i in 0..<10 where spring > 0.02 {
      let k = Float(i)
      let a = k * 0.628
      let out = axis * cos(a) + near * sin(a)
      let size = spring * (0.72 + 0.28 * sin(t * 0.37 + k * 2.2))
      let foot = hole + out * 0.19 - up * (0.09 * size)
      let tall = up * (size * (0.36 + 0.26 * ash(k, 61)))
      f.tongue(foot, foot + tall * 0.3 + out * (0.12 * size), foot + tall * 0.8 + out * (0.10 * size),
               foot + tall - out * (0.06 * size), 0.092 * size, k * 2 + t * 0.34, CinderForge.rage)
    }
    for i in 0..<12 {
      let k = Float(i)
      let s = (k + 0.5) / 12
      let u = (c.h - c.arrival * (0.30 + 0.70 * s)) / 15
      guard c.h > 0, u > 0, u < 1 else { continue }
      let size = sin(.pi * powf(u, 0.55))
      let hand: Float = i.isMultiple(of: 2) ? 1 : -1
      let foot = base + (mark - base) * (0.24 + 0.52 * s) + near * (hand * (0.09 + 0.09 * u)) - up * (0.08 * size)
      let tall = up * (size * (0.36 + 0.24 * ash(k, 62)))
      f.tongue(foot, foot + tall * 0.25 + axis * (0.05 * size), foot + tall * 0.8 + axis * (0.20 * size),
               foot + tall + axis * (0.42 * size) + near * (hand * 0.10 * size), 0.095 * size, k * 2.3 + c.h * 0.5, CinderForge.rage)
    }

    drake.forge(&f, mark)

    // The skull goes out like a struck match.
    let puff = (b - Cinder.spent - 5.5) / 11
    if c.struck && puff > 0 && puff < 1 {
      let last = drake.rib(0).p + skull.z * 0.10
      for i in 0..<11 {
        let k = Float(i)
        let a = k * 0.571
        let out = right * cos(a) + vertical * sin(a)
        let size = sin(.pi * powf(puff, 0.5)) * (0.7 + 0.5 * ash(k, 68))
        let from = last + out * (0.05 + 0.26 * puff)
        f.tongue(from, from + out * (0.10 * size), from + out * (0.24 * size) + up * (0.07 * size),
                 from + out * (0.28 * size) + up * (0.24 * size), 0.075 * size, k * 1.9 + b * 0.5, CinderForge.rage, sides: 7, steps: 8)
      }
    }

    // The bite throws a crown of claws of fire off the near ribs.
    if c.struck && b < 24 {
      let u = (c.h - c.arrival) / 15
      let hit = mark - axis * 0.36 + up * 0.60
      for i in 0..<14 where u > 0 && u < 1 {
        let k = Float(i)
        let a = k * 0.449
        let out = up * sin(a) + near * cos(a)
        let size = sin(.pi * powf(u, 0.5)) * (0.75 + 0.5 * ash(k, 63))
        let from = hit + out * (0.16 + 0.50 * u) - axis * (0.10 * u)
        f.tongue(from, from + out * (0.16 * size), from + out * (0.38 * size) - axis * (0.10 * size),
                 from + out * (0.52 * size) - axis * (0.34 * size), 0.075 * size, k * 1.9 + b * 0.5, CinderForge.rage, sides: 7, steps: 8)
      }
    }

    if blowing > 0.01 { rageBreath(&f, c, maw, spill, blowing, axis, near) }
    // The breath hits the ground and has nowhere to go but out.
    if b > Cinder.breath {
      let since = b - Cinder.breath - 2
      let wall = smooth(since, 0, 6) * (1 - smooth(b, Cinder.spent - 2, Cinder.spent + 10))
      for i in 0..<22 where wall > 0.02 {
        let k = Float(i)
        let a = k * 2 * .pi / 22 + 0.035 * b
        let out = axis * cos(a) + near * sin(a)
        let front = smooth(-dot(out, away), -0.25, 0.7)
        let wave = 0.80 + 0.20 * sin(b * 0.55 + k * 2.3)
        let size = wall * wave
        let r = 0.55 + 0.42 * smooth(since, 0, 14) + 0.10 * ash(k, 64)
        let foot = mark + out * r - up * (0.15 * size)
        let turn = cross(up, out)
        let tall = up * (size * (1.55 + 0.60 * ash(k, 65)) * (1 - 0.78 * front))
        f.tongue(foot, foot + tall * 0.2 + out * (0.30 * size), foot + tall * 0.75 + out * (0.30 * size) + turn * (0.22 * size),
                 foot + tall + turn * (0.44 * size) - out * (0.05 * size), 0.165 * size * (1 - 0.35 * front), k * 1.9 + b * 0.5,
                 CinderForge.rage, sides: 9, steps: 10)
      }
      // Behind the target nothing holds it back: a fan of tall jets.
      let wing = cross(up, away)
      for i in 0..<6 where wall > 0.02 {
        let k = Float(i) - 2.5
        let lash = sin(b * 0.6 + k * 2.1)
        let size = smooth(since, 0.4 * abs(k), 6 + abs(k)) * (1 - smooth(b, Cinder.spent - 5 + abs(k), Cinder.spent + 7))
        let foot = mark + away * (0.62 - 0.05 * k * k) + wing * (0.33 * k) - up * (0.22 * size)
        let tall = up * (size * (2.35 - 0.24 * abs(k) + 0.12 * lash))
        f.tongue(foot, foot + tall * 0.24 + wing * (0.12 * k * size), foot + tall * 0.68 + wing * ((0.16 * k - 0.12 * lash) * size),
                 foot + tall + wing * ((0.10 * k + 0.24 * lash) * size), 0.225 * size, k * 2.7 + b * 0.6, CinderForge.rage,
                 heat: 1.03, sides: 10, steps: 12)
      }
      let u = since / 17
      if u > 0 && u < 1 {
        let reach = 0.70 + 1.15 * u * (2 - u)
        let size = smooth(u, 0, 0.2) * (1 - smooth(u, 0.45, 0.95))
        for i in 0..<24 {
          let k = Float(i)
          let a = (k + 0.5 * ash(k, 66)) * 2 * .pi / 24
          let out = axis * cos(a) + near * sin(a)
          let own = size * (0.65 + 0.5 * ash(k, 67))
          let foot = mark + out * reach - up * (0.13 * own)
          let tall = up * (0.50 * own)
          f.tongue(foot - out * (0.10 * own), foot + out * (0.05 * own) + tall * 0.2, foot + tall * 0.85 - out * (0.04 * own),
                   foot + tall * 1.1 + out * (0.14 * own), 0.105 * own, k * 2.1 + b * 0.5, CinderForge.rage, sides: 7, steps: 7)
        }
      }
    }

    // What is left: scales with the glow going out of them, and smoke.
    if b > Cinder.spent - 4 && c.struck {
      for i in 0..<64 {
        let n = Float(i)
        let s = 0.98 - 0.96 * n / 63
        // Invert the burn front to find the tick this scale came loose.
        var lo: Float = Cinder.spent - 5, hi: Float = Cinder.spent + 11
        for _ in 0..<7 {
          let m = (lo + hi) * 0.5
          if Drake.front(m) > s { lo = m } else { hi = m }
        }
        let age = b - lo
        guard age > 0 else { continue }
        let r = drake.rib(s)
        let a = 2 * Float.pi * ash(n, 71)
        let out = r.back * cos(a) + r.flank * sin(a)
        let from = r.p + out * r.r
        let drift = out * (0.42 * (1 - exp(-age / 9))) + near * (0.05 * sin(age * 0.20 + n))
        var p = from + drift + up * (0.12 * (1 - exp(-age / 5)) - 0.0030 * age * age * (0.6 + 0.6 * ash(n, 72)))
        let down = p.y < 0.075
        if down { p.y = 0.075 }
        let spin = down ? n : age * (0.15 + 0.18 * ash(n, 73)) + n
        let long = down ? axis * cos(n) + near * sin(n) : normalize(up * sin(spin) + axis * cos(spin) + near * 0.3)
        let wide = normalize(cross(long, down ? up : normalize(near + up * 0.4 + axis * 0.2)))
        let size = (0.055 + 0.030 * ash(n, 74)) * fade
        let glow = 1 - smooth(age, 3, 18)
        f.scale(p + long * size, p - long * size, wide * (size * 0.62), cross(long, wide) * (size * 0.30),
                Drake.plate.mix(Drake.lava(0.8), glow), 1, loose: true)
      }
      for i in 0..<13 {
        let k = Float(i)
        let u = (b - Cinder.spent - 1.1 * k) / (19 + 7 * ash(k, 81))
        guard u > 0, u < 1 else { continue }
        let q = mark + away * (0.45 + 0.4 * ash(k, 82)) + cross(up, away) * (1.5 * (ash(k, 83) - 0.5)) + up * (0.30 + 0.9 * ash(k, 84) + 0.85 * u)
        f.billow(q, (0.13 + 0.17 * ash(k, 85)) * smooth(u, 0, 0.32) * (1 - 0.7 * smooth(u, 0.55, 1)), k * 1.7 + u * 1.3,
                 ramp(CinderForge.rage, 0.5) * (0.5 * (1 - smooth(u, 0.05, 0.5))), 0.92 * (1 - smooth(u, 0.5, 1)) * fade)
      }
      for i in 0..<9 {
        let k = Float(i)
        let live = smooth(b, Cinder.spent + 2 + k, Cinder.spent + 9 + k) * fade
        guard live > 0.02 else { continue }
        let s = 0.18 + 0.09 * k
        let a = 0.7 + s * 10.4
        let foot = mark + (axis * cos(a) + near * sin(a)) * (0.24 + 0.86 * s)
        let size = live * (0.66 + 0.34 * sin(b * 0.42 + k * 2.1))
        let tall = up * (size * (0.20 + 0.18 * ash(k, 86)))
        let sway = near * (0.07 * size * sin(b * 0.3 + k))
        f.tongue(foot, foot + tall * 0.4 - sway, foot + tall * 0.8 + sway, foot + tall - sway, 0.062 * size, k + b * 0.45,
                 CinderForge.rage, sides: 6, steps: 7)
      }
    }
    f.paint(&self)
    rageSparks(c, base, mark, spill, axis, near, view)
  }

  // A folded jet from the open jaws. It thickens as it falls and tears off at
  // the top when the breath runs out.
  private func rageBreath(
    _ f: inout CinderForge, _ c: Cinder, _ maw: V, _ spill: V, _ power: Float, _ axis: V, _ near: V
  ) {
    let b = c.b
    let reach = smooth(b, Cinder.breath - 1, Cinder.breath + 2.5)
    let tear = smooth(b, Cinder.spent - 5, Cinder.spent + 3)
    let bottom = maw + (spill - maw) * reach
    let top = maw + (spill - maw) * (0.96 * tear)
    let run = bottom - top
    guard length(run) > 0.05 else { return }
    let z = normalize(run)
    let x = normalize(near - z * dot(near, z)), y = cross(z, x)
    for layer in 0..<2 {
      let inner = layer == 1
      f.lean = inner ? 0.05 : 0
      f.skin(inner ? 12 : 20, 22, { u, v in
        let a = 2 * Float.pi * u
        let wide = 0.060 + 0.21 * powf(v, 0.8) + 0.16 * smooth(v, 0.80, 1)
        let shut = smooth(v, 0, 0.05) * (1 - 0.9 * smooth(v, 0.985, 1))
        let fold = sin(3 * a + 7 * v - b * 0.55) + 0.55 * sin(5 * a - 13 * v + b * 1.15)
        let r = wide * shut * power * (inner ? 0.50 : 1) * (1 + 0.17 * fold)
        let snake = x * (0.045 * sin(v * 9 - b * 0.9)) + y * (0.035 * cos(v * 7 - b * 0.8))
        return top + run * v + snake * v * (1 - v) * 3 + (x * cos(a) + y * sin(a)) * r
      }, { facing, _, u, v in
        let a = 2 * Float.pi * u
        let fold = sin(3 * a + 7 * v - b * 0.55) + 0.55 * sin(5 * a - 13 * v + b * 1.15)
        let core = smooth(facing, 0, 0.95)
        let heat = inner ? 0.80 + 0.20 * core : 0.20 + 0.58 * core - 0.13 * fold
        return C(ramp(CinderForge.rage, heat - 0.22 * tear), 1)
      })
    }
    f.lean = 0
    // Rings of flame peeling back off the stream.
    for i in 0..<12 {
      let k = Float(i)
      let v = (b * 0.085 + k / 12).truncatingRemainder(dividingBy: 1)
      let a = k * 2.4 + b * 0.1
      let out = x * cos(a) + y * sin(a)
      let size = power * smooth(v, 0.05, 0.3) * (1 - smooth(v, 0.8, 1))
      let from = top + run * v + out * (0.05 + 0.20 * v)
      f.tongue(from, from + out * (0.10 * size) + z * (0.08 * size), from + out * (0.24 * size) - z * (0.02 * size),
               from + out * (0.28 * size) - z * (0.24 * size), 0.062 * size, k + b * 0.6, CinderForge.rage, sides: 6, steps: 7)
    }
  }

  private mutating func rageSparks(
    _ c: Cinder, _ base: V, _ mark: V, _ spill: V, _ axis: V, _ near: V, _ view: V
  ) {
    let up = V(0, 1, 0)
    let warm = C(1, 0.36, 0.10, 1), hot = C(1, 0.12, 0.30, 1)
    // Embers drawn up the coil while the temper builds.
    let draw = c.on(6, 34, 212, 244) * (1 - smooth(c.h, 0, 8))
    for i in 0..<22 where draw > 0.02 {
      let k = Float(i)
      let u = (c.time / (40 + 20 * ash(k, 91)) + ash(k, 92)).truncatingRemainder(dividingBy: 1)
      let a = -(k * 2.4 + 3.2 * u)
      let out = axis * cos(a) + near * sin(a)
      let p = base + out * (1.10 - 0.42 * u) + up * (0.05 + 1.7 * u)
      let run = (cross(out, up) * 0.05 + up * 0.06)
      cinderSpark(p - run, p, 0.018 * sin(.pi * u), (i % 3 == 0 ? hot : warm) * C(1, 1, 1, draw * sin(.pi * u)), view)
    }
    for (start, count, from, force) in [(c.arrival, 26, mark - axis * 0.38 + up * 0.6, Float(1)),
                                       (Cinder.breath + 2 + c.arrival - 7, 40, spill + up * 0.1, 1.25)] where c.struck {
      for i in 0..<count {
        let k = Float(i) + 50 * force
        let life = 13 + 20 * ash(k, 95)
        let t = c.h - start - 7 * ash(k, 96) * (force - 0.7)
        guard t > 0 && t < life else { continue }
        let a = k * 2.39996
        let out = axis * cos(a) + near * sin(a)
        let speed = (out * (0.07 + 0.11 * ash(k, 97)) + up * (0.05 + 0.13 * ash(k, 98))) * force
        func at(_ t: Float) -> V { from + speed * (11 * (1 - exp(-t / 11))) - up * (0.0021 * t * t) }
        let head = at(t)
        guard head.y > 0.03 else { continue }
        let u = t / life
        cinderSpark(at(max(0, t - 2.4)), head, 0.024 * (1 - 0.6 * u), (i % 3 == 0 ? hot : warm) * C(1, 1, 1, 1 - smooth(u, 0.5, 1)), view)
      }
    }
  }
}
