import simd

// Toxic creeps: one swallowed drop runs under the turf and comes up around
// the target. Sludge Bomb is all weight: a boulder of tar is hauled out of
// the ground, held overhead and thrown on the confirmed damage write.
private struct Venom {
  let bomb, knockout: Bool
  let side, age, boil, hit, delay: Float

  init?(_ beat: BattleBeat) {
    switch beat.move.rawValue {
    case "sludge bomb": bomb = true
    case "toxic": bomb = false
    default: return nil
    }
    side = beat.side
    hit = bomb && !beat.missed ? beat.impact : -1
    knockout = beat.knockout && hit >= 0
    // Toxic is authored over 236 frames. Fit it to the caption's lifetime.
    age = bomb ? beat.performanceAge : beat.age * (236 / beat.statusDuration)
    // The announcement clock nearly stops while the cartridge finishes its
    // own animation. Undo that brake for the bubbles and the strain only.
    var run = age
    if bomb, beat.scriptMove != 0, age > 182 {
      run = 182
      let ramp = min(20, age - 182) / 8
      for i in 0..<8 {
        run += ramp / (1 - 0.976 * smooth(182 + (Float(i) + 0.5) * ramp, 182, 202))
      }
      run += 41 * min(7, max(0, age - 202)) + max(0, age - 209)
    }
    boil = run
    let ready = smooth(age, 62, 132) * (1 - smooth(age, 216, 263))
    delay = 9 + (3 * (1 - ready)).rounded()
  }

  var time: Float { hit - delay }
  var clock: MoveTimeline { MoveTimeline(age: age, hit: hit) }
  var hold: Float { 1 - smooth(age, 216, 259) }
  var fly: Float { min(1, max(0, hit / delay)) }
  var fill: Float { (0.36 * smooth(age, 24, 62) + 0.64 * smooth(age, 56, 128)) * hold }
  var sway: Float { sin(boil * 0.071) * smooth(age, 80, 132) * hold }
  // The legs lead the lift. Catch the load once, then keep it overhead
  // for as long as the announcement lasts.
  var catchLoad: Float { clock.envelope(.announce, 82, 94, 96, 114) * (1 - fly) }
  var coil: Float { smooth(fly, 0, 0.22) * (1 - smooth(fly, 0.22, 0.50)) }
  // The last puddle stays under a fainting target while it dissolves.
  var end: Float { knockout ? 66 : 37 }

  func arc(_ x: Float, _ a: Float, _ b: Float) -> Float {
    let u = min(1, max(0, (x - a) / (b - a)))
    return 4 * u * (1 - u)
  }

  private func planted(_ pose: Pose) -> Pose {
    var p = pose
    let toe = 0.30 * max(0, sin(p.tilt)) + 0.17 * max(0, -sin(p.tilt)) + 0.2 * abs(sin(p.action.z))
    p.lift = max(p.lift, toe * (1 + 0.3 * p.action.x))
    return p
  }

  func caster(_ missed: Bool = false) -> Pose {
    var p = Pose(position: .zero, yaw: 0)
    if bomb {
      let grip = clock.envelope(.announce, 5, 34, 52, 77) * (1 - fly)
      let haul = smooth(age, 50, 88) * hold * (1 - smooth(fly, 0.18, 0.55))
      let drive = clock.envelope(.announce, 54, 74, 78, 95) * (1 - fly)
      let load = catchLoad
      let wind = coil
      // Push off the back foot before the shoulders come through.
      let step = smooth(fly, 0.19, 0.58) * (1 - smooth(hit, 13, 28))
      let heave = smooth(fly, 0.30, 0.75) * (1 - smooth(hit, 11, 22))
      let skid = clock.envelope(.hit, 7, 12, 14, 25)
      let settle = clock.envelope(.hit, 21, 27, 28, 37)
      let rock = sway * (1 - smooth(fly, 0, 0.45))
      p.position.y = 0.08 * grip - 0.14 * haul - 0.12 * wind + 0.32 * step + 0.07 * skid
      p.position.x = side * (0.055 * rock + 0.08 * wind - 0.07 * step)
      p.tilt = 0.32 * grip - 0.16 * haul - 0.12 * drive + 0.10 * load
      p.tilt += -0.16 * wind + 0.44 * heave - 0.085 * settle
      p.yaw = side * (0.24 * grip - 0.13 * haul - 0.23 * wind + 0.31 * heave)
      p.action.x = 0.35 * grip + 0.09 * haul + 0.21 * load + 0.18 * wind + 0.22 * skid + 0.09 * settle
      p.action.y = 0.40 * haul + 0.36 * drive + 0.30 * wind + 0.94 * heave
      p.action.z = side * (-0.075 * rock - 0.12 * wind + 0.13 * heave)
      p.lift = 0.13 * drive + 0.16 * arc(fly, 0.23, 0.91)
    } else {
      // Two gulps, a cough that throws the head forward, then low and still
      // while it steers the poison. Chin up as the skull rises.
      let stop: Float = missed ? 0 : 1
      let gulp = clock.envelope(.announce, 5, 17, 18, 27) + 0.8 * clock.envelope(.announce, 19, 29, 31, 38)
      let cough = clock.envelope(.announce, 34, 40, 43, 58)
      let steer = clock.envelope(.announce, 55, 76, 108, 128) * stop
      let raise = clock.envelope(.announce, 116, 144, 165, 176) * stop
      let slam = clock.envelope(.announce, 170, 178, 184, 207) * stop
      let pulse = steer * sin(age * 0.24)
      p.position.y = -0.085 * gulp + 0.19 * cough + 0.09 * steer + 0.12 * slam - 0.05 * raise
      p.tilt = -0.17 * gulp + 0.37 * cough + 0.15 * steer + 0.022 * pulse - 0.15 * raise + 0.24 * slam
      p.yaw = side * (-0.10 * gulp + 0.10 * cough - 0.13 * steer + 0.11 * raise)
      p.action.x = 0.12 * gulp + 0.10 * cough + (0.23 + 0.035 * sin(age * 0.24)) * steer + 0.17 * slam
      p.action.y = 0.30 * gulp + 0.95 * cough + 0.62 * raise + 0.4 * slam
      p.action.z = side * 0.055 * pulse
      p.lift = 0.09 * arc(age, 35, 46)
    }
    return planted(p)
  }

  // Forward is toward the attacker here, so a negative y is a retreat.
  func receiver() -> Pose {
    var p = Pose(position: .zero, yaw: 0)
    if bomb {
      let t = time
      let c = MoveTimeline(age: age, hit: t)
      let brace = smooth(age, 72, 128) * hold * (1 - smooth(hit, delay - 2, delay + 1))
      let home = knockout ? 0 : smooth(hit, 27, 36)
      let crush = c.envelope(.hit, 0, 2, 3, 7)
      let flight = min(1, max(0, (t - 1) / 11))
      let air = 4 * flight * (1 - flight)
      let land = c.envelope(.hit, 10, 13, 14, 19)
      // Shake the tar off like a wet dog before stepping back to the mark.
      let rest = min(26, end - delay - 1)
      let wring = c.envelope(.hit, 13, 16, 20, rest) * sin((t - 13) * 1.32)
      p.position.y = (-0.62 * flight * (2 - flight) - 0.05 * smooth(t, 11, 15)) * (1 - home)
      p.position.y += 0.05 * crush - 0.05 * brace
      p.position.x = side * (0.10 * air + 0.045 * wring)
      p.tilt = -0.08 * brace + 0.17 * crush - 0.36 * air + 0.17 * land
      p.yaw = side * (0.13 * brace - 0.31 * air + 0.33 * wring)
      p.action.x = 0.12 * brace + 0.40 * crush + 0.31 * land
      p.action.y = 0.24 * air
      p.action.z = side * (0.22 * air + 0.16 * wring)
      p.lift = 0.24 * air + 0.09 * arc(hit, 27, 36)
      p.flash = 0.36 * crush
      if knockout {
        p.flash += smooth(hit, 32, 61)
        p.lift += 0.57 * smooth(hit, 33, 78)
        p.scale *= 1 - smooth(hit, 50, 78)
      }
    } else {
      // Something moves under its feet. It hops, finds the ring has closed,
      // shrinks from the skull and is left swaying on its paws.
      let hop = arc(age, 97, 111)
      let cower = clock.envelope(.announce, 116, 141, 173, 180)
      let douse = clock.envelope(.announce, 177, 183, 187, 200)
      let sick = clock.envelope(.announce, 187, 201, 215, 235)
      let hiccup = arc(age, 205, 216)
      let reel = sick * sin((age - 187) * 0.19)
      let shiver = (cower + 0.6 * douse) * sin(age * 1.17)
      p.position.y = -0.10 * hop - 0.13 * cower - 0.07 * douse
      p.position.x = side * 0.055 * reel
      p.tilt = -0.11 * hop - 0.13 * cower + 0.23 * douse + 0.12 * sick - 0.16 * hiccup + 0.012 * shiver
      p.yaw = side * (0.15 * hop - 0.12 * cower + 0.17 * reel) + 0.016 * shiver
      p.action.x = 0.26 * cower + 0.36 * douse + 0.10 * sick
      p.action.y = 0.4 * hiccup
      p.action.z = side * 0.12 * reel + 0.011 * shiver
      p.lift = 0.15 * hop + 0.05 * hiccup
      p.flash = 0.10 * douse
    }
    return planted(p)
  }
}

extension BattleBeat {
  func poseVenom(_ p: inout Pose, forward: V2, casting: Bool) -> Bool {
    guard let f = Venom(self) else { return false }
    if missed && !casting { return true }
    let d = casting ? f.caster(missed) : f.receiver()
    p.position += V2(forward.y, -forward.x) * d.position.x + forward * d.position.y
    p.tilt += d.tilt
    p.yaw += d.yaw
    p.lift += d.lift
    p.scale *= d.scale
    p.action += d.action
    p.flash += d.flash
    return true
  }
}

// MARK: - Goo

// Ink has no depth writes. Build every wet surface from a grid with smooth
// normals, light it like a thick varnish, and sort the facets far to near.
private struct Goo {
  typealias V = BattleInk.V
  typealias C = BattleInk.C
  typealias Vertex = BattleInk.Vertex

  struct Sample {
    var p: V
    var heat: Float = 0  // light carried inside the fluid
    var shade: Float = 1
    var alpha: Float = 1
    var gloss: Float = 1
  }
  private struct Face {
    let a, b, c: Vertex
    let depth: Float
  }
  let view: V
  let deep, body, glow, acid: V
  private let light = normalize(V(0.39, 0.82, -0.43))
  private let halfway, kicker: V
  var bias: Float = 0  // resolves an inset that would tie with its shell
  private var faces = [Face]()
  private var points = [Sample]()
  private var normals = [V]()
  private var lit = [Vertex]()

  init(_ view: V, bomb: Bool) {
    self.view = view
    let key = view + V(0.39, 0.82, -0.43)
    halfway = length_squared(key) > 0.0001 ? normalize(key) : V(0, 1, 0)
    let side = normalize(cross(V(0, 1, 0), view) + V(0.0001, 0, 0))
    kicker = normalize(view * 0.62 + V(0, 0.42, 0) + side * 0.66)
    // Framebuffer values are linear light.
    deep = bomb ? V(0.0045, 0.0016, 0.0075) : V(0.014, 0.0012, 0.046)
    body = bomb ? V(0.054, 0.0125, 0.066) : V(0.155, 0.012, 0.31)
    glow = bomb ? V(0.36, 0.045, 0.31) : V(0.78, 0.075, 0.92)
    acid = bomb ? V(0.30, 0.25, 0.018) : V(0.42, 0.95, 0.025)
    faces.reserveCapacity(9000)
  }

  mutating func paint(_ ink: inout BattleInk) {
    faces.sort { $0.depth < $1.depth }
    ink.vertices.reserveCapacity(ink.vertices.count + 3 * faces.count)
    for f in faces {
      ink.vertices.append(f.a)
      ink.vertices.append(f.b)
      ink.vertices.append(f.c)
    }
  }

  // u turns counter-clockwise around the direction of v. That makes
  // du x dv the outside of a closed volume. Open sheets face the lens.
  mutating func surface(
    _ nu: Int, _ nv: Int, wrap: Bool = true, closed: Bool = true, film: Float = 0,
    _ at: (Float, Float) -> Sample
  ) {
    let w = nu + 1
    points.removeAll(keepingCapacity: true)
    normals.removeAll(keepingCapacity: true)
    lit.removeAll(keepingCapacity: true)
    for j in 0...nv {
      let v = Float(j) / Float(nv)
      for i in 0..<nu { points.append(at(Float(i) / Float(nu), v)) }
      points.append(wrap ? points[j * w] : at(1, v))
    }
    for j in 0...nv {
      for i in 0...nu {
        let l = i > 0 ? i - 1 : wrap ? nu - 1 : 0
        let r = i < nu ? i + 1 : wrap ? 1 : nu
        let lo = max(0, j - 1), hi = min(nv, j + 1)
        // On a pole borrow the turn of the neighbouring ring.
        let ring = length_squared(points[j * w + r].p - points[j * w + l].p) > 1e-9 ? j : j == 0 ? 1 : nv - 1
        let du = points[ring * w + r].p - points[ring * w + l].p
        let dv = points[hi * w + i].p - points[lo * w + i].p
        var n = cross(du, dv)
        n = length_squared(n) > 1e-16 ? normalize(n) : view
        if !closed && dot(n, view) < 0 { n = -n }
        normals.append(n)
      }
    }
    if closed {
      // Smooth the fan at both ends into one shared normal.
      for j in [0, nv] where length_squared(points[j * w].p - points[j * w + nu / 2].p) < 1e-9 {
        var sum = V.zero
        for i in 0..<nu { sum += normals[j * w + i] }
        guard length_squared(sum) > 1e-8 else { continue }
        let n = normalize(sum)
        for i in 0...nu { normals[j * w + i] = n }
      }
    }
    for i in points.indices { lit.append(varnish(points[i], normals[i], film)) }
    for j in 0..<nv {
      for i in 0..<nu {
        let a = j * w + i
        facet(a, a + 1, a + w + 1, closed)
        facet(a, a + w + 1, a + w, closed)
      }
    }
  }

  private mutating func facet(_ i: Int, _ j: Int, _ k: Int, _ closed: Bool) {
    let a = lit[i], b = lit[j], c = lit[k]
    let n = cross(b.position - a.position, c.position - a.position)
    // The lens has perspective, so keep walls that are only just turned away.
    guard length_squared(n) > 1e-17, !closed || dot(n, view) > -0.3 * length(n),
      a.color.w + b.color.w + c.color.w > 0.004 else { return }
    faces.append(Face(a: a, b: b, c: c, depth: bias + dot(view, a.position + b.position + c.position)))
  }

  private func varnish(_ s: Sample, _ n: V, _ film: Float) -> Vertex {
    let facing = max(0, dot(n, view))
    let rim = (1 - facing) * (1 - facing)
    let sun = smooth(dot(n, light), -0.48, 0.92)
    var rgb = deep + (body - deep) * (0.10 + 0.90 * sun)
    // Thin edges let the light through. An oil film turns with the normal.
    let scalar22: Float = 0.40 * rim * (0.35 + 0.65 * sun) * (1 - 0.65 * max(0, n.y))
    rgb += glow * scalar22
    let oil = 0.5 + 0.5 * sin(7.4 * n.y + 4.6 * n.x + 2.1 * n.z)
    rgb += acid * (0.20 * oil * oil * rim)
    rgb += V(0.008, 0.018, 0.002) * max(0, -n.y)
    let hot = min(1, max(0, s.heat))
    rgb += (glow + (acid - glow) * smooth(hot, 0.55, 1) - rgb) * hot
    rgb *= s.shade
    let sky = V(0.21, 0.30, 0.62) * (0.34 * rim * smooth(n.y, -0.25, 0.85))
    let spark = smooth(dot(n, halfway), 0.962, 0.991)
    let soft = 0.085 * smooth(dot(n, halfway), 0.72, 0.97)
    let back = 0.20 * smooth(dot(n, kicker), 0.90, 0.985)
    let wet = min(1, s.shade) * s.gloss
    rgb += (sky + V(0.95, 0.84, 1.0) * (0.86 * spark) + (glow + V(repeating: 0.35)) * soft
      + V(0.46, 0.35, 0.92) * back) * wet
    // A bubble is a shell. Look straight through its middle.
    let skin = 1 - film * (1 - min(1, 0.12 + 0.92 * rim + spark + 1.2 * back))
    let c = simd_clamp(rgb, .zero, V(repeating: 1))
    return Vertex(position: s.p, color: C(c, min(1, max(0, s.alpha * skin))))
  }

  static func frame(_ z: V) -> (V, V) {
    let x = normalize(cross(abs(z.y) < 0.95 ? V(0, 1, 0) : V(1, 0, 0), z))
    return (x, cross(z, x))
  }

  // Round drop. The tail end narrows with speed.
  mutating func drop(
    _ p: V, _ flight: V, _ r: Float, stretch: Float = 1, heat: Float = 0, sides: Int = 9
  ) {
    guard r > 0.003, length_squared(flight) > 1e-9 else { return }
    let z = normalize(flight)
    let (x, y) = Self.frame(z)
    let taper = min(0.82, 0.95 * max(0, stretch - 1))
    surface(sides, max(4, sides / 2 + 1)) { u, v in
      let a = u * 2 * .pi, h = v * .pi
      let w = v == 0 || v == 1 ? 0 : sin(h) * (1 - taper + taper * v)
      let q = (x * cos(a) + y * sin(a)) * w - z * (cos(h) * stretch)
      return Sample(p: p + q * r, heat: heat)
    }
  }

  // A thin skin over a glowing pocket. 'burst' tears it open from the top.
  mutating func bubble(_ p: V, _ r: Float, _ burst: Float, _ heat: Float, alpha: Float = 1) {
    guard r > 0.006 else { return }
    let up = V(0, 1, 0)
    if burst < 0.35 {
      let swell = 1 + 0.35 * burst
      surface(16, 9, film: 0.82) { u, v in
        let a = u * 2 * .pi, h = v * .pi
        let w = v == 0 || v == 1 ? 0 : sin(h)
        let n = V(cos(a) * w, -cos(h), -sin(a) * w)
        let wobble = 1 + 0.035 * sin(3 * a + 9 * r + p.y * 7)
        return Sample(p: p + n * (r * swell * wobble), heat: heat, alpha: alpha)
      }
    }
    guard burst > 0.25, burst < 1 else { return }
    let u = smooth(burst, 0.2, 1)
    for i in 0..<6 {
      let a = Float(i) * 1.047 + p.x * 9
      let out = V(cos(a), 0.45 + 0.5 * sin(Float(i) * 2.6), sin(a))
      let q = p + out * (r * (1 + 0.9 * u)) - up * (r * 1.3 * u * u)
      drop(q, out - up * (1.6 * u), 0.19 * r * (1 - u), stretch: 1.6, heat: heat, sides: 5)
    }
  }

  // Parallel-transported tube. A zero radius closes either end.
  mutating func rope(_ steps: Int, _ sides: Int, _ path: (Float) -> (p: V, r: Float, heat: Float)) {
    let knots = (0...steps).map { path(Float($0) / Float(steps)) }
    guard knots.contains(where: { $0.r > 0.003 }) else { return }
    var frames = [(V, V)]()
    var x = V(0.31, 0.2, 0.93)
    for i in knots.indices {
      let chord = knots[min(i + 1, steps)].p - knots[max(0, i - 1)].p
      if length_squared(chord) > 1e-10 {
        let z = normalize(chord)
        if abs(dot(x, z)) > 0.98 { x = Self.frame(z).0 }
        let y = normalize(cross(z, x))
        x = cross(y, z)
        frames.append((x, y))
      } else {
        frames.append(frames.last ?? (V(1, 0, 0), V(0, 0, 1)))
      }
    }
    surface(sides, steps) { u, v in
      let i = Int((v * Float(steps)).rounded())
      let a = u * 2 * Float.pi
      let k = knots[i]
      return Sample(p: k.p + (frames[i].0 * cos(a) + frames[i].1 * sin(a)) * k.r, heat: k.heat)
    }
  }

  // A thick puddle with a rolled lip, so it reads as volume, not a stain.
  mutating func puddle(
    _ center: V, _ axis: V, _ span: V2, _ thick: Float, _ phase: Float, _ power: Float,
    heat: Float = 0, seed: Float = 0, sides: Int = 34
  ) {
    guard power > 0.01 else { return }
    let left = cross(V(0, 1, 0), axis)
    let size = 0.25 + 0.75 * power
    surface(sides, 10, closed: false) { u, r in
      let a = -u * 2 * Float.pi
      let lobe = 1 + 0.085 * sin(2 * a + seed) + 0.065 * sin(3 * a - 1.7 * seed) + 0.035 * sin(7 * a + 2 * sin(a) + seed)
      let s = r * lobe * size
      let q = axis * (cos(a) * span.y * s) + left * (sin(a) * span.x * s)
      let lip = sqrt(max(0, 1 - r * r * r * r))
      let roll = 0.22 * sin(9 * r * lobe - phase) * (1 - r) + 0.18 * sin(2 * a + 5 * r + phase * 0.6) * r * (1 - r)
      let y = 0.012 + thick * power * (lip * (0.72 + 0.28 * r) + (sides < 16 ? 0.15 : 1) * roll)
      let ember = heat * (1 - smooth(r, 0.1, 0.95)) * (0.6 + 0.4 * sin(4 * a + 6 * r - phase))
      return Sample(
        p: center + q + V(0, y, 0), heat: ember, alpha: smooth(power, 0, 0.2) * (1 - 0.6 * smooth(r, 0.93, 1)), gloss: 0.5)
    }
  }
}

extension BattleInk {
  mutating func drawVenom(
    _ beat: BattleBeat, root: V, target: V, view: V, right: V, vertical: V, axis: V
  ) -> Bool {
    guard let f = Venom(beat) else { return false }
    guard !beat.missed, f.age > 3 || f.hit >= 0, f.hit < f.end, f.bomb || f.age < 236 else { return true }
    let up = V(0, 1, 0)
    let left = cross(up, axis)
    let p = f.caster()
    let base = root - axis * p.position.y - left * p.position.x - up * p.lift
    // BattleInk hands over a chest point that is already moving. Take the
    // reaction back out so spilled fluid stays where it was spilled.
    let q = f.receiver()
    let turn = (f.side > 0 ? Float(-0.927) : 2.215) + q.yaw
    let spine = V(sin(turn), 0, cos(turn)) * sin(q.tilt) + up * cos(q.tilt)
    let foot = target + axis * q.position.y + left * q.position.x - up * q.lift - spine * (0.52 * q.scale)
    var goo = Goo(view, bomb: f.bomb)
    if f.bomb {
      sludge(f, base, foot, target, axis, left, &goo)
    } else {
      toxin(f, base, foot, axis, left, view, &goo)
    }
    goo.paint(&self)
    return true
  }
}

// MARK: - Sludge Bomb

extension BattleInk {
  private mutating func sludge(
    _ f: Venom, _ base: V, _ foot: V, _ target: V, _ axis: V, _ left: V, _ goo: inout Goo
  ) {
    let up = V(0, 1, 0)
    let t = f.time
    let boil = f.boil + max(0, f.hit)
    let fly = f.fly
    let charge = f.fill + (1 - f.fill) * smooth(fly, 0, 0.5)
    let mark = foot - axis * (f.side > 0 ? 0.50 : 0.30) + up * (f.side > 0 ? 0.50 : 0.66)
    let tint = C(0.40, 0.10, 0.47, 1)
    let well = base + axis * (f.side > 0 ? 1.0 : 1.08)
    let lift = (0.18 * smooth(f.age, 40, 68) + 0.82 * smooth(f.age, 60, 90)) * f.hold
    let hoist = lift + (1 - lift) * smooth(fly, 0, 0.40)
    let height: Float = f.side > 0 ? 0.98 : 1.10
    let dip = 0.12 * f.catchLoad + 0.10 * f.coil
    let hover = well - axis * (0.10 * hoist) + left * (f.side * 0.10 * f.sway)
      + up * (0.20 + height * hoist + 0.025 * sin(boil * 0.142) * hoist - dip)
    // The load lags the hips. Accelerate out of the backswing, then
    // keep horizontal speed through contact as gravity turns the nose down.
    let release: Float = 0.27, ramp: Float = 0.20
    let launch = hover - axis * (0.22 * smooth(fly, 0, release))
    let elapsed = max(0, fly - release)
    // Integrating the speed ramp costs half its duration at full speed.
    let duration = 1 - release - 0.5 * ramp
    let go = elapsed < ramp ? elapsed * elapsed / (2 * ramp * duration) : 1 - (1 - fly) / duration
    let span = mark - launch
    func flight(_ g: Float) -> V {
      launch + span * g + up * (1.72 * g * (1 - g))
    }
    let center = flight(go)

    if t >= 0 {
      illuminate(Impact(source: C(mark, t + 1), impulse: C(normalize(axis - up * 0.38), 1.32), tint: tint))
      let run = smooth(t, 0, 16)
      let shove = (1 - smooth(t, 9, 27)) * smooth(t, 0, 2)
      let floor = foot - axis * 0.2 + axis * (1.15 * run)
      let wing = left * (0.2 + 0.6 * run)
      bend(axis, C(floor + wing, 0.82 * shove), C(floor - wing, 0.82 * shove),
        C(foot + axis * 0.35, 0.5 * (1 - smooth(f.hit, 26, f.end))))
    } else {
      illuminate(Impact(tint: tint))
      bend(axis, C(well + up * 0.05, 0.60 * charge * (1 - fly)),
        C(center.x, base.y + 0.05, center.z, 0.7 * fly))
    }

    // Tar wells up through three seams in the turf.
    let feed = f.clock.envelope(.announce, 8, 38, 122, 152) * (1 - smooth(f.hit, 0, 13))
    let sag = f.clock.envelope(.announce, 216, 236, 246, 263) * (1 - fly)
    goo.puddle(well, axis, V2(0.62, 0.50), 0.085, boil * 0.13, max(feed, sag), heat: 0.05, seed: 1.3)
    for i in 0..<3 {
      let k = Float(i)
      let a = k * 2.094 + 0.55
      let vent = well + axis * (0.55 * cos(a)) + left * (0.66 * sin(a) * f.side)
      let live = f.clock.envelope(.announce, 10 + 7 * k, 28 + 7 * k, 116, 146) * (1 - smooth(f.hit, 0, 11))
      goo.puddle(vent, axis, V2(0.25, 0.21), 0.10, boil * 0.17 + k, live, heat: 0.16, seed: 2.1 * k, sides: 20)
      let head = smooth(f.age, 16 + 7 * k, 58 + 7 * k)
      let tail = max(smooth(f.age, 104 + 6 * k, 140 + 6 * k), smooth(fly, 0, 0.7))
      guard head > tail + 0.02, f.hold > 0.05 else { continue }
      // Muscular ropes: each swallow travels up the column into the bomb.
      goo.rope(22, 9) { u in
        let s = tail + (head - tail) * u
        let wind = a + 2.7 * s
        let ring = axis * cos(wind) + left * (sin(wind) * f.side)
        let r = 0.58 * (1 - s) * (1 + 0.5 * s) + 0.05
        let rise = (center.y - base.y) * (0.36 * s + 0.64 * s * s)
        let p = V(well.x, base.y, well.z) + (V(center.x, 0, center.z) - V(well.x, 0, well.z)) * s
          + ring * r + up * (0.03 + rise)
        let swallow = 0.5 + 0.5 * sin(15 * s - boil * 0.27 + k)
        let cap = smooth(u, 1.0, 0.86)
        let girth = (0.105 - 0.045 * s + 0.042 * swallow * swallow) * (u == 0 && tail > 0.01 ? 0 : 1)
        return (p, girth * cap * min(1, 3 * (1 - tail)), 0.20 * swallow * swallow)
      }
    }

    // The boulder itself.
    let squash = smooth(t, 0, 2.4)
    let gone = smooth(t, 2, 5.5)
    let size = 0.43 * powf(max(0, charge), 0.45) * smooth(charge, 0, 0.12) * (1 - gone)
    if size > 0.01 {
      let blend = smooth(fly, 0.24, 0.54)
      let travel = normalize(span + up * (1.72 * (1 - 2 * go)))
      let nose = travel + (axis - travel) * squash
      let pole = normalize(up * (1 - blend) + nose * blend + left * (0.10 * f.sway * (1 - blend)))
      let stretch = 0.34 * blend * (1 - 0.35 * go) - 0.14 * (f.catchLoad + f.coil)
      let long = (1 + stretch) * (1 - squash) + 0.30 * squash
      let wide = 1 / sqrt(long + 0.15 * squash)
      let at = center + axis * (0.16 * squash) - up * (0.09 * squash)
      boulder(at, pole, left, size, long, wide, boil, 1 - blend, &goo)
      // Strings hang from the belly and stretch until they part.
      let hang = smooth(charge, 0.45, 0.9) * (1 - smooth(fly, 0.12, 0.5))
      for i in 0..<5 where hang > 0.02 {
        let k = Float(i)
        let cycle = boil * (0.0125 + 0.002 * k) + 0.381 * k
        let u = cycle - floorf(cycle)
        let a = k * 2.4
        let hip = at + (axis * cos(a) + left * sin(a)) * (size * 0.52) - up * (size * (0.86 - 0.05 * k))
        let reach = min(hip.y - base.y - 0.05, 0.12 + 0.95 * u * u)
        let snap = smooth(u, 0.72, 0.86)
        let neck = 0.030 * (1 - 0.7 * u) * hang
        goo.rope(9, 6) { s in
          let y = reach * s * (1 - snap)
          let r = neck * (1 - 0.65 * sin(.pi * s)) + 0.05 * (1 - s) * (1 - s) * hang
          return (hip - up * y, s == 1 ? 0 : r, 0.05)
        }
        let bead = hip - up * reach
        goo.drop(bead, -up, (0.030 + 0.034 * u) * hang * (1 - smooth(u, 0.93, 1)), stretch: 1.25, heat: 0.05)
      }
      // One drawn-out wake. Its tip catches up as the nose flattens.
      let wake = smooth(go, 0, 0.26) * (1 - squash)
      if wake > 0.02 {
        goo.rope(12, 8) { s in
          let lag = min(go, 0.42) * (1 - s) * wake
          let p = flight(go - lag) - up * (0.075 * (1 - s) * wake)
          let neck = 0.045 + 0.16 * s * s + 0.045 * (1 - smooth(s, 0.12, 0.35))
          return (p, s == 0 || s == 1 ? 0 : neck * wake, 0.08 * (1 - s))
        }
      }
    }
    if t > 0 { splatter(f, t, mark, foot, target, axis, left, &goo) }
  }

  // Slow lumps, plus blisters that swell, burst and leave a dent.
  private func boulder(
    _ p: V, _ pole: V, _ left: V, _ r: Float, _ long: Float, _ wide: Float, _ boil: Float, _ weight: Float,
    _ goo: inout Goo
  ) {
    // Keep the same blisters facing out as the pole tips past vertical.
    let y = normalize(cross(pole, left))
    let x = cross(y, pole)
    var sites = [(V, Float, Float)]()
    for i in 0..<11 {
      let k = Float(i)
      let h = 1 - 2 * (k + 0.5) / 11
      let a = k * 2.39996
      let w = sqrt(1 - h * h)
      let cycle = boil * (0.0165 + 0.0035 * sin(3 * k)) + 0.381 * k
      let u = cycle - floorf(cycle)
      let swell = smooth(u, 0, 0.8) * (1 - smooth(u, 0.86, 0.91))
      let dent = smooth(u, 0.86, 0.91) * (1 - smooth(u, 0.91, 1))
      sites.append((V(cos(a) * w, sin(a) * w, h), 0.27 * swell - 0.10 * dent, 0.16 + 0.10 * abs(sin(k * 5))))
    }
    // A burst blister can fold over itself. Close it with a dark heart.
    goo.bias = -3 * 0.5 * r
    goo.surface(16, 10) { u, v in
      let a = u * 2 * Float.pi, h = v * .pi
      let w = v == 0 || v == 1 ? 0 : sin(h) * wide
      let q = x * (cos(a) * w) + y * (sin(a) * w) - pole * (cos(h) * long)
      return .init(p: p + q * (0.84 * r), shade: 0.4, gloss: 0)
    }
    goo.bias = 0
    goo.surface(56, 36) { u, v in
      let a = u * 2 * .pi, h = v * .pi
      let w = v == 0 || v == 1 ? 0 : sin(h)
      let n = V(cos(a) * w, sin(a) * w, -cos(h))
      var bump: Float = 0.05 * sin(3.4 * n.x + 0.061 * boil) * sin(3.1 * n.y - 0.047 * boil)
      bump += 0.035 * sin(5.3 * n.z + 2.2 * n.x + 0.083 * boil)
      var warm: Float = 0
      for (d, height, spread) in sites {
        let gap = 2 - 2 * dot(n, d)
        let dome = exp(-gap / (spread * spread * 1.6))
        bump += height * dome
        warm += max(0, height) * dome * dome
      }
      let droop = 0.20 * weight * max(0, -n.z) * max(0, -n.z)
      let radial = (x * n.x + y * n.y) * wide + pole * (n.z * long)
      return .init(p: p + radial * (r * (1 + bump + droop)), heat: 1.15 * warm, shade: 0.86 + 0.5 * bump)
    }
  }

  private func splatter(
    _ f: Venom, _ t: Float, _ mark: V, _ foot: V, _ target: V, _ axis: V, _ left: V,
    _ goo: inout Goo
  ) {
    let up = V(0, 1, 0)
    let boil = f.boil + f.hit
    let home = f.end - f.delay
    // The flattened mass peels around the shoulders. The sides carry
    // farther than the top, leaving the face clear as the target recoils.
    let spread = min(1, t / 9)
    let open = spread * (2 - spread)
    let fold = smooth(t, 1, 10)
    let fall = min(1, t / 15)
    let drain = smooth(t, 3, 11)
    let live = smooth(t, 0, 2) * (1 - smooth(t, 8, 13))
    func rim(_ u: Float, _ v: Float) -> V {
      let a = (1.30 * u - 0.15) * Float.pi
      let across = cos(a), high = sin(a)
      let lobe = 0.5 - 0.5 * cos(10 * Float.pi * u)
      let reach = 0.34 + open * (0.49 + 0.35 * lobe + 0.10 * f.side * across)
      let lip = v * v
      let width = across * reach * v
      let rise = high * reach * v * 0.80 - 0.94 * fall * fall * lip
      let depth = (0.16 + 0.82 * fold) * lip - 0.06 + 0.26 * drain
      var p = mark + left * width + up * rise + axis * depth
      p.y = max(foot.y + 0.035, p.y)
      return p
    }
    if live > 0.01 {
      goo.surface(50, 8, wrap: false, closed: false) { u, v in
        let inner = 0.70 * drain
        let r = inner + (1 - inner) * v
        let edge = smooth(min(u, 1 - u), 0, 0.08)
        let alpha = live * edge * (1 - drain * (1 - smooth(v, 0, 0.35)))
        return .init(p: rim(u, r), heat: 0.18 * v * v, shade: 0.9, alpha: alpha)
      }
    }
    // Pull the five tips directly out of the sheet, then let the necks
    // draw up into the bulbs as they drop into the pool.
    for i in 0..<5 {
      let u = (Float(i) + 0.5) / 5
      let release = 6 + 2 * abs(2 * u - 1)
      let shrink = smooth(t, 0, 2) * (1 - smooth(t, release + 4, release + 9))
      guard shrink > 0.02 else { continue }
      let root = 0.54 + 0.54 * smooth(t, release, release + 6)
      goo.rope(11, 7) { s in
        let v = root + (1.12 - root) * s
        let neck = 0.042 + 0.035 * (1 - s) + 0.052 * smooth(s, 0.58, 0.86)
        return (rim(u, v), s == 0 || s == 1 ? 0 : neck * shrink, 0.16 * s)
      }
    }

    // Everything flung free follows gravity and lands as its own puddle.
    let g: Float = 0.0205
    for i in 0..<14 {
      let k = Float(i)
      let a = k * 2.39996
      let late = i % 5 == 0 ? Float(2.2) : 0.6 * Float(i % 3)
      let time = t - 1 - late
      guard time > 0 else { continue }
      let ray = axis * (0.55 + 0.85 * cos(a)) + left * (1.05 * sin(a))
      let speed = 0.034 + 0.030 * abs(sin(k * 4.7))
      let vy = 0.085 + 0.125 * abs(sin(k * 2.93 + 0.4))
      let r = 0.036 + 0.042 * abs(cos(k * 5.21))
      let from = mark + ray * 0.17 + up * (0.12 * sin(a))
      let stop = (vy + sqrt(vy * vy + 2 * g * (from.y - foot.y))) / g
      let s = min(time, stop)
      let p = from + ray * (speed * s) + up * (vy * s - 0.5 * g * s * s)
      if time < stop {
        let v = ray * speed + up * (vy - g * s)
        goo.drop(p, v, r, stretch: 1.1 + 4.2 * length(v), heat: 0.10, sides: 8)
      } else {
        let spread = smooth(time, stop, stop + 4)
        let dry = 1 - smooth(t, home - 9 + 4 * sin(k), home)
        let seat = V(p.x, foot.y, p.z)
        goo.puddle(seat, normalize(ray), V2(2.0, 2.5) * r, 0.62 * r, k, spread * dry, seed: k, sides: 11)
        let hop = min(1, (time - stop) / 7)
        goo.drop(seat + up * (0.30 * hop * (1 - hop) + 0.02), up, 0.42 * r * (1 - hop) * dry, sides: 5)
      }
    }

    // The bulk slides off into one heavy pool, still blowing bubbles.
    let pool = smooth(t, 3, 14) * (1 - smooth(t, home - 10, home))
    let seat = foot + axis * 0.12
    goo.puddle(seat, axis, V2(0.92, 0.84), 0.115, boil * 0.16, pool, heat: 0.05, seed: 4.2, sides: 44)
    for i in 0..<8 {
      let k = Float(i)
      let u = (t - 8 - 2.3 * k) / (9 + 2 * sin(k * 2))
      guard u > 0, u < 1.5 else { continue }
      let a = k * 2.39996
      let spot = seat + axis * (0.62 * cos(a) - 0.08) + left * (0.72 * sin(a)) + up * 0.07
      goo.bubble(spot, (0.095 + 0.035 * sin(k * 4)) * smooth(u, 0, 0.9) * pool, max(0, (u - 1) / 0.5), 0.22)
    }
    // What stuck to the body keeps moving with it, and runs down.
    let stick = smooth(t, 1, 4) * (1 - smooth(t, 15, 26))
    for i in 0..<7 where stick > 0.02 {
      let k = Float(i)
      let a = (k - 3) * 0.47
      let slide = 0.030 * max(0, t - 5) * (0.7 + 0.4 * abs(sin(k * 3)))
      let half: Float = f.side > 0 ? 0.42 : 0.27
      let rise = 0.26 - 0.13 * abs(k - 3) + 0.10 * sin(k * 4)
      var p = target - axis * (half * cos(a)) + left * (0.41 * sin(a)) + up * (rise - slide)
      p.y = max(foot.y + 0.08, p.y)
      let run = min(0.10 + 1.5 * slide, p.y - foot.y - 0.03)
      goo.drop(p, up, (0.085 + 0.03 * cos(k * 2)) * stick, stretch: 1.25, heat: 0.05, sides: 11)
      goo.rope(6, 6) { s in
        (p - up * (run * s), s == 1 ? 0 : 0.040 * (1 - 0.6 * s) * stick, 0.05)
      }
    }
    // Drops wrung out by the shake.
    for i in 0..<12 {
      let k = Float(i)
      let time = t - 14 - 0.8 * k
      guard time > 0, time < 11 else { continue }
      let a = k * 2.39996
      let ray = axis * cos(a) + left * sin(a)
      let p = target + axis * 0.2 + ray * (0.24 + 0.062 * time) + up * (0.075 * time - 0.0105 * time * time)
      guard p.y > foot.y + 0.02 else { continue }
      goo.drop(p, ray * 0.06 + up * (0.075 - 0.021 * time), 0.036 * (1 - time / 11), stretch: 1.5, sides: 6)
    }
  }
}

// MARK: - Toxic

extension BattleInk {
  private mutating func toxin(
    _ f: Venom, _ base: V, _ foot: V, _ axis: V, _ left: V, _ view: V, _ goo: inout Goo
  ) {
    let up = V(0, 1, 0)
    let t = f.age
    let mouth = base + axis * (f.side > 0 ? 0.80 : 0.96) + up * (f.side > 0 ? 0.85 : 0.29)
    let land = base + axis * 1.26
    let out = 1 - smooth(t, 212, 234)
    illuminate(Impact(tint: C(0.40, 0.07, 0.60, 1)))

    // One thick mouthful. A string still ties it to the lip as it falls.
    let u = (t - 38) / 15
    let form = smooth(t, 30, 38)
    if t < 53 && form > 0 {
      let s = max(0, u)
      let p = mouth + (land - mouth) * s + up * ((f.side > 0 ? 0.72 : 0.34) * s * (1 - s))
      let v = (land - mouth) + up * ((f.side > 0 ? 0.72 : 0.34) * (1 - 2 * s))
      goo.drop(p, v, 0.128 * form, stretch: 1 + 0.42 * smooth(s, 0, 0.4), heat: 0.42, sides: 16)
      let cut = smooth(s, 0.45, 0.8)
      goo.rope(10, 6) { q in
        let w = cut + (1 - cut) * q
        let line = mouth + (p - mouth) * w - up * (0.10 * sin(.pi * w) * s)
        return (line, (q == 0 ? 0 : 0.012 + 0.030 * w * w) * form * (1 - 0.7 * s), 0.35)
      }
    }
    let plop = f.clock.envelope(.announce, 51, 58, 78, 104)
    goo.puddle(land, axis, V2(0.40, 0.44), 0.075, t * 0.21, plop, heat: 0.5, seed: 0.7)
    for i in 0..<11 {
      let k = Float(i)
      let w = (t - 52) / (13 + 3 * sin(k * 3))
      guard w > 0, w < 1 else { continue }
      let a = k * 0.571
      let ray = axis * cos(a) + left * sin(a)
      let h = 0.30 + 0.16 * abs(sin(k * 2.7))
      let p = land + ray * (0.10 + 0.42 * w) + up * (4 * h * w * (1 - w) + 0.03)
      goo.drop(p, ray * 0.42 + up * (4 * h * (1 - 2 * w)), 0.050 * (1 - 0.5 * w), stretch: 1.6, heat: 0.35, sides: 7)
    }

    // Three swollen veins shoulder through the turf. The lit clots inside
    // them outrun the front, so the direction reads even on one frame.
    let front = smooth(t, 58, 98)
    let spent = smooth(t, 108, 140)
    let ring: Float = 0.80
    func vein(_ k: Float, _ s: Float) -> V {
      let lane = (k - 1) * f.side
      let start = land, goal = foot - axis * (ring * cos(lane * 0.9)) + left * (ring * sin(lane * 0.9))
      let bow = left * (lane * 0.34 * sin(.pi * s) + 0.085 * sin(11 * s + 2.4 * k) * sin(.pi * s))
      return start + (goal - start) * s + bow
    }
    if front > 0 && spent < 1 {
      for i in 0..<3 {
        let k = Float(i)
        let head = min(1, front * (1.04 - 0.05 * abs(k - 1)))
        let tail = min(head, spent)
        goo.rope(30, 8) { q in
          let s = tail + (head - tail) * q
          let clot = powf(0.5 + 0.5 * sin(17 * s - 0.55 * t + 2 * k), 3)
          let r = (0.052 + 0.026 * clot) * smooth(q, 0, 0.06) * smooth(q, 1, 0.94)
          return (vein(k, s) + up * (0.055 + 0.2 * r), r, 0.04 + 0.46 * clot)
        }
        // Side shoots stab out of each bend and wither behind the front.
        for j in 0..<4 {
          let at = 0.18 + 0.21 * Float(j)
          let grow = smooth(head, at, at + 0.2) * (1 - smooth(tail, at - 0.12, at + 0.05))
          guard grow > 0.02 else { continue }
          let from = vein(k, at)
          let sign: Float = (i + j) % 2 == 0 ? 1 : -1
          let dir = normalize(axis * 0.8 + left * sign)
          goo.rope(8, 6) { q in
            let p = from + dir * (0.32 * grow * q) + axis * (0.07 * sin(5 * q)) + up * 0.05
            return (p, 0.044 * (1 - q) * grow, 0.25 * (1 - q))
          }
        }
      }
    }

    // The veins meet and the ground around the target turns to a moat.
    let moat = smooth(t, 93, 124) * out
    let slam = smooth(t, 175, 184)
    let well = foot
    if moat > 0.01 {
      let close = smooth(t, 93, 118)
      let flood = smooth(t, 175, 187)
      let inner = 0.60 * (1 - flood) + 0.02
      goo.surface(64, 10, closed: false) { a, r in
        let angle = -a * 2 * Float.pi
        // The two ends race around from the near side and join behind.
        let arrive = smooth(close * 1.25 - 0.25 * (0.5 - 0.5 * cos(angle)) * 1.0, 0.55 - 0.5 * cos(angle) * -0.5, 1)
        let lobe = 1 + 0.05 * sin(2 * angle + 0.4) + 0.05 * sin(3 * angle - 1) + 0.03 * sin(7 * angle + 2 * sin(angle))
        let radius = inner + (0.98 * lobe + 0.10 * f.arc(t, 178, 203) - inner) * r
        let ray = (axis * -cos(angle) + left * sin(angle)) * (0.42 + 0.58 * out)
        let crest = sqrt(max(0, 1 - powf(abs(2 * r - 1), 3)))
        let churn = 0.5 + 0.5 * sin(4 * angle - 0.19 * t + 5 * r)
        let y = 0.014 + moat * arrive * (0.095 * crest + 0.035 * churn * crest)
        let ember = (0.05 + 0.32 * churn * churn) * crest * (1 - 0.5 * slam)
        return .init(p: well + ray * radius + up * y, heat: ember, alpha: smooth(moat, 0, 0.25) * smooth(arrive, 0, 0.3), gloss: 0.6)
      }
    }

    // Six columns climb out of the moat, lean in and knot into the skull.
    let climb = smooth(t, 112, 138)
    let face = V(view.x, 0, view.z)
    let gaze = normalize((length_squared(face) > 0.01 ? normalize(face) : left) - axis * 0.30)
    let rise = smooth(t, 129, 154)
    let coil = smooth(t, 164, 173)
    let bob = 0.030 * sin(t * 0.21) * rise
    let peak = well + up * ((f.side > 0 ? 1.86 : 2.08) + bob + 0.14 * coil - 1.42 * slam) - gaze * (0.12 * (1 - slam))
    if climb > 0 && slam < 1 {
      for i in 0..<6 {
        let k = Float(i)
        let a = k * 1.0472 + 0.3
        // Once the skull has drunk enough the columns lose their grip on
        // it and slump back into the moat, one after another.
        let tail: Float = 0
        let head = climb * (1 - smooth(t, 143 + 1.3 * k, 158 + 1.3 * k))
        guard head > 0.03 else { continue }
        goo.rope(20, 8) { q in
          let s = tail + (head - tail) * q
          let wind = a + 1.9 * s * f.side + 0.012 * t
          let r = 0.80 - 0.10 * s - 0.62 * s * s + 0.10 * sin(.pi * s)
          let p = well - gaze * (0.34 * s * s) + (axis * cos(wind) + left * sin(wind)) * r + up * (0.04 + (peak.y - well.y - 0.42) * s)
          let clot = powf(0.5 + 0.5 * sin(13 * s - 0.42 * t + 1.7 * k), 3)
          let girth = (0.082 - 0.024 * s + 0.030 * clot) * smooth(q, 1, 0.88)
          return (p, girth * smooth(head, 0.02, 0.3), 0.10 + 0.55 * clot)
        }
      }
    }
    if rise > 0.02 && slam < 0.98 {
      skull(t, peak, gaze, rise * (f.side > 0 ? 1 : 0.93), coil, slam, &goo)
    }

    // The plunge: a bell of poison drops over the target and floods out.
    let bell = smooth(t, 175, 181) * (1 - smooth(t, 187, 199))
    if bell > 0.01 {
      let fall = smooth(t, 175, 185)
      let wash = smooth(t, 181, 197)
      goo.surface(48, 9, closed: false) { u, v in
        let a = -u * 2 * Float.pi
        let tooth = 0.5 + 0.5 * cos(8 * a + sin(3 * a))
        let ray = axis * cos(a) + left * sin(a)
        let tall: Float = f.side > 0 ? 1 : 1.42
        let top = tall * 1.55 * (1 - fall) + tall * 0.98 * (1 - wash) * fall + 0.05
        let r = (0.72 + 0.55 * wash) * sqrt(v) + 0.10 * tooth * v
        let y = top * (1 - v * v) + 0.05 + 0.36 * f.arc(t, 181, 198) * smooth(v, 0.6, 1) * tooth
        let torn = smooth(v, 0.1, 0.4) + (1 - smooth(t, 183, 189))
        return .init(p: well + ray * r + up * y, heat: 0.16 + 0.35 * v * tooth, alpha: 0.88 * bell * min(1, torn))
      }
    }
    for i in 0..<20 {
      let k = Float(i)
      let time = t - 181 - 0.5 * Float(i % 4)
      guard time > 0 else { continue }
      let a = k * 2.39996
      let ray = axis * cos(a) + left * sin(a)
      let vy = 0.085 + 0.075 * abs(sin(k * 3.1))
      let g: Float = 0.0125
      let stop = 2 * vy / g
      guard time < stop else { continue }
      let p = well + ray * (0.62 + (0.026 + 0.018 * abs(cos(k * 2))) * time) + up * (0.06 + vy * time - 0.5 * g * time * time)
      goo.drop(p, ray * 0.035 + up * (vy - g * time), 0.030 + 0.030 * abs(sin(k * 5)), stretch: 1.45, heat: 0.36, sides: 8)
    }

    // Bubbles blister in the moat, let go and drift up past the target.
    for i in 0..<16 {
      let k = Float(i)
      let start = i < 8 ? 112 + 5.5 * k : 186 + 2.9 * (k - 8)
      let life: Float = i < 8 ? 34 : 25 + 4 * sin(k)
      let w = (t - start) / life
      guard w > 0, w < 1.2 else { continue }
      let a = k * 2.39996 + 0.8
      let ray = axis * cos(a) + left * sin(a)
      let float = smooth(w, 0.36, 1.1)
      let span: Float = i < 8 ? 0.80 : 0.40 + 0.35 * abs(sin(k * 3))
      let climb = (i < 8 ? 0.62 : 1.05) * float
      let p = well + ray * (span + 0.05 * sin(5 * w + k)) + up * (0.07 + climb + 0.3 * abs(sin(k)) * float)
      let r = (0.080 + 0.055 * abs(sin(k * 4.3))) * smooth(w, 0, 0.5)
      goo.bubble(p, r, max(0, (w - 1) / 0.2), 0.30, alpha: 1)
    }

    let run = land + (foot - land) * front
    bend(axis, C(run + up * 0.05, 0.62 * (max(plop, smooth(t, 54, 64)) * (1 - smooth(t, 100, 120)))),
      C(foot + left * 0.62 + up * 0.05, 0.40 * moat + 0.4 * f.arc(t, 175, 203)),
      C(foot - left * 0.62 + up * 0.05, 0.40 * moat + 0.4 * f.arc(t, 175, 203)))
  }

  // Modelled from one deformed sphere, with a hinged jaw. The sockets and
  // nose are real cavities, so they stay dark from every camera angle.
  private func skull(
    _ t: Float, _ p: V, _ gaze: V, _ rise: Float, _ coil: Float, _ slam: Float,
    _ goo: inout Goo
  ) {
    let up = V(0, 1, 0)
    let size = 0.60 * rise * (1 - 0.35 * slam)
    let nod = 0.10 * sin(t * 0.21) - 0.38 * coil + 1.05 * slam
    let z = normalize(gaze * cos(nod) - up * sin(nod))
    let x = normalize(cross(up, z))
    let y = cross(z, x)
    let melt = 1 - smooth(rise, 0.35, 0.85)
    let gape = 0.16 + 0.40 * smooth(t, 151, 156) * (1 - smooth(t, 158, 162)) + 0.62 * coil
    func bowl(_ d: V, _ c: V, _ rx: Float, _ ry: Float, _ lean: Float) -> Float {
      guard d.z > 0 else { return 0 }
      let a = d.x - c.x, b = d.y - c.y
      let u = (a * cos(lean) + b * sin(lean)) / rx, v = (b * cos(lean) - a * sin(lean)) / ry
      return 1 - smooth(u * u + v * v, 0.22, 1.5)
    }
    // A near-black core closes the cavities behind overhanging brows.
    goo.surface(18, 12) { u, v in
      let a = u * 2 * Float.pi, h = v * .pi
      let w = v == 0 || v == 1 ? 0 : sin(h)
      let q = x * (sin(a) * w * 0.70) - y * (cos(h) * 0.54) + z * (cos(a) * w * 0.70)
      return .init(p: p + q * size, shade: 0.12, gloss: 0)
    }
    goo.surface(72, 44) { u, v in
      // Spend most of the grid on the face.
      let turn = u * 2 * Float.pi
      let a = turn - 0.55 * sin(turn)
      let h = v * .pi
      let w = v == 0 || v == 1 ? 0 : sin(h)
      let d = V(sin(a) * w, -cos(h), cos(a) * w)
      let low = smooth(-d.y, 0.05, 0.72)
      let eyes = bowl(d, V(0.37, 0.02, 0), 0.26, 0.22, -0.30) + bowl(d, V(-0.37, 0.02, 0), 0.26, 0.22, 0.30)
      let nose = bowl(d, V(0.075, -0.33, 0), 0.085, 0.14, 0.35) + bowl(d, V(-0.075, -0.33, 0), 0.085, 0.14, -0.35)
      let cavity = min(1, eyes + nose) * (1 - melt)
      var q = d
      q.x *= 0.93 - 0.36 * low
      q.y *= d.y > 0 ? 0.92 : 0.80
      q.z *= 1.03 - 0.10 * low
      let brow = exp(-powf((d.y - 0.27) / 0.12, 2)) * max(0, d.z)
      let cheek = exp(-powf((d.y + 0.24) / 0.15, 2)) * exp(-powf((abs(d.x) - 0.66) / 0.20, 2)) * max(0, d.z + 0.3)
      let tooth = smooth(-d.y, 0.60, 0.72) * (1 - smooth(-d.y, 0.90, 0.97)) * max(0, d.z)
      let gap = 0.5 + 0.5 * cos(a * 17)
      var r = 1 + 0.09 * brow + 0.12 * cheek - 0.30 * cavity
      r += 0.10 * tooth * (gap - 0.45) + 0.05 * melt * sin(5 * a + 7 * h + 0.3 * t)
      r += 0.014 * sin(6 * d.x + 4 * d.y - 0.16 * t)
      let point = p + (x * q.x + y * q.y + z * q.z) * (size * r)
      let crown = smooth(d.y, 0.15, 0.95)
      let shade = (1 - 0.94 * cavity) * (1 - 0.75 * cavity) * (1 - 0.75 * tooth * (1 - gap))
      return .init(
        p: point, heat: (0.05 + 0.07 * crown + 0.14 * tooth * gap + 0.09 * cheek) * (1 - cavity), shade: shade,
        gloss: 1 - smooth(cavity, 0, 0.25))
    }
    guard melt < 0.9 else { return }
    // Acid embers float in the sockets.
    goo.bias = 3 * 0.30 * size
    for s: Float in [-1, 1] {
      let at = p + (x * (0.345 * s) + y * 0.0 + z * 0.74) * size
      let slant = normalize(x * s + y * 0.42)
      let burn = 1 + 0.45 * coil + 0.08 * sin(t * 0.7 + s)
      goo.surface(12, 8) { u, v in
        let a = u * 2 * Float.pi, h = v * .pi
        let w = v == 0 || v == 1 ? 0 : sin(h)
        let q = cross(slant, z) * (sin(a) * w * 0.052) * s + z * (cos(a) * w * 0.05) * s
        let r = (q * s - slant * (cos(h) * 0.115)) * (size * burn * (1 - melt))
        return .init(p: at + r, heat: 1, gloss: 0.4)
      }
    }
    goo.bias = 0
    // Jaw: a bent bar that hangs from the cheeks, with its own teeth.
    let swing = gape
    let hinge = y * -0.40 - z * 0.02
    goo.surface(12, 30) { u, v in
      let a = u * 2 * Float.pi
      let s = 1 - 2 * v
      let bend = s * 1.72
      let ends = sqrt(max(0, 1 - powf(abs(s), 6)))
      let front = cos(bend)
      let bar = x * (0.52 * sin(bend)) + z * (0.18 + 0.60 * front)
      let drop = -0.36 - 0.10 * front + 0.30 * smooth(abs(s), 0.62, 1)
      let outward = normalize(x * sin(bend) + z * (front + 0.25))
      let gap = 0.5 + 0.5 * cos(s * 24)
      let lip = max(0, sin(a))
      let thick = (0.115 + 0.035 * front) * ends
      let section = outward * (cos(a) * thick * 0.72) + y * (sin(a) * thick * (1 + 0.55 * lip * gap * max(0, front)))
      let raw = bar + y * drop + section - hinge
      let turned = raw + (z * -dot(raw, y) + y * dot(raw, z)) * -swing * 0.72
      let teeth = lip * max(0, front)
      return .init(
        p: p + (hinge + turned) * (size * (1 - melt)), heat: 0.05 + 0.16 * teeth * gap,
        shade: 1 - 0.45 * teeth * (1 - gap))
    }
    // Poison keeps running off the chin.
    let dry = (1 - melt) * (1 - smooth(slam, 0, 0.4))
    for i in 0..<5 {
      let k = Float(i)
      let cycle = t * 0.031 + 0.37 * k
      let u = cycle - floorf(cycle)
      let root = p + (x * ((k - 2) * 0.17) + z * (0.62 - 0.05 * abs(k - 2)) - y * (0.80 + 0.30 * gape)) * size
      goo.rope(7, 6) { s in
        (root - up * ((0.06 + 0.26 * u) * s * size * 2), s == 1 ? 0 : 0.026 * (1 - 0.55 * s) * (1 - smooth(u, 0.7, 1)) * dry, 0.3)
      }
      goo.drop(root - up * ((0.06 + 0.26 * u + 0.5 * smooth(u, 0.7, 1)) * size * 2), up, 0.034 * (1 - smooth(u, 0.9, 1)) * dry, stretch: 1.4, heat: 0.36, sides: 7)
    }
  }
}
