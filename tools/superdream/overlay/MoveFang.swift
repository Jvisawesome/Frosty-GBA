import simd

extension BattleBeat {
  // The announcement can stop on any frame. Close the remaining distance
  // on the damage clock, keeping the tip, light and first flinch together.
  fileprivate var stingHit: Float { impact - 7 }
  fileprivate var biteHit: Float { impact - 4 }
  fileprivate var fangHold: Float { 1 - smooth(age, 211, 263) }
  fileprivate var stingDraw: Float {
    let load = smooth(performanceAge, 19, 89) * fangHold
    return load + (1 - load) * smooth(impact, 0, 4)
  }
  fileprivate var stingSight: Float {
    let lower = smooth(performanceAge, 80, 137)
    return lower + (1 - lower) * smooth(impact, 0, 5)
  }
  fileprivate var biteRush: Float { smooth(performanceAge, 46, 88) }
  fileprivate var biteLock: Float { smooth(impact, 0, 4) }
  fileprivate var biteTug: Float { timeline.envelope(.hit, 5, 10, 11, 16) }

  // The last stride runs on the damage clock. Seat the teeth five ticks
  // in, then drive down through the shoulders before letting go.
  fileprivate var crunchDrive: Float { smooth(impact, 0, 5) }
  fileprivate var crunchPress: Float { timeline.envelope(.hit, 5, 8, 10, 15) }

  private func poseCrunch(_ p: inout Pose, forward: V2, casting: Bool) {
    let flank: V2 = V2(-forward.y, forward.x)
    let press: Float = crunchPress
    if casting {
      let t: Float = performanceAge
      let drive: Float = missed ? smooth(t, 77, 95) : crunchDrive
      let wind: Float = (1 - drive) * fangHold
      let coil: Float = timeline.envelope(.announce, 5, 42, 49, 76) * wind
      let step: Float = smooth(t, 49, 91)
      let crossStep: Float = 4 * step * (1 - step) * wind
      let brace: Float = step * wind
      let gather: Float = brace * smooth(t, 97, 191)
      let strike: Float = drive * (1 - smooth(impact, 11, 29))
      let spring: Float = 4 * drive * (1 - drive)
      let recoil: Float = timeline.envelope(.hit, 11, 18, 18, 27)
      let catchFoot: Float = timeline.envelope(.hit, 24, 28, 29, 36)
      let advance: Float = 0.69 * brace - 0.13 * gather - 0.18 * coil
      p.position += forward * (advance + 1.37 * strike + 0.10 * press - 0.08 * catchFoot)
      p.position += flank * (0.13 * crossStep + 0.09 * brace - 0.08 * recoil)
      p.yaw += 0.28 * coil - 0.23 * brace + 0.18 * press - 0.10 * recoil
      p.tilt += 0.12 * coil - 0.14 * gather - 0.11 * spring
      p.tilt += 0.14 * strike + 0.09 * press - 0.24 * recoil + 0.09 * catchFoot
      p.lift += 0.10 * crossStep + 0.06 * gather + 0.18 * spring + 0.14 * recoil
      p.action.x = 0.22 * coil + 0.12 * brace + 0.09 * gather + 0.23 * press + 0.17 * catchFoot
      p.action.y = 0.31 * crossStep + 0.68 * spring + 0.23 * recoil
      p.action.z = -0.12 * crossStep + 0.11 * press - 0.07 * recoil
    } else {
      // Pin first. Only after the jaws shear away can the feet slide.
      let shock: Float = timeline.envelope(.hit, 5, 6, 7, 11)
      let skid: Float = timeline.envelope(.hit, 10, 17, 19, 36)
      let rock: Float = timeline.envelope(.hit, 10, 15, 16, 23)
      let plant: Float = timeline.envelope(.hit, 17, 21, 22, 31)
      p.position -= forward * (0.12 * press + 0.36 * skid)
      p.position += flank * (0.06 * press + 0.09 * skid)
      p.tilt += 0.17 * press - 0.21 * rock + 0.11 * plant
      p.yaw -= 0.13 * press + 0.23 * skid
      p.lift += 0.087 * rock
      p.action.x = 0.12 * shock + 0.24 * press + 0.16 * plant
      p.action.z = -0.12 * press + 0.09 * rock
      p.flash = 0.34 * shock
    }
  }

  func poseFang(_ p: inout Pose, forward: V2, casting: Bool) -> Bool {
    let t = performanceAge
    let h = impact
    let flank = V2(-forward.y, forward.x)
    switch move.rawValue {
    case "poison sting":
      if casting {
        // Dip, rear up with the thorn, then sight down its length.
        let cock = smooth(t, 9, 45) * (1 - smooth(t, 47, 83)) * (1 - smooth(h, 0, 4))
        let aim = stingDraw * (1 - smooth(h, 0, 6))
        let raise = aim * (1 - stingSight)
        let pitch = 0.15 * cock - 0.055 * aim - 0.16 * raise
        let jab = timeline.envelope(.hit, 0, 5, 6, 20)
        let catchFoot = timeline.envelope(.hit, 6, 10, 11, 19)
        let rock = timeline.envelope(.hit, 13, 20, 21, 31)
        let scalar6: Float = -0.09 * aim - 0.10 * raise + 0.28 * jab - 0.058 * rock
        p.position += forward * scalar6
        p.tilt += pitch + 0.16 * jab - 0.08 * rock
        p.yaw += 0.24 * cock - 0.19 * raise + 0.09 * rock
        // Rock about the rear contact patch as the head comes up.
        p.lift += max(0, -0.38 * pitch) + 0.10 * jab - 0.058 * catchFoot + 0.04 * rock
        p.action.x = 0.19 * cock + 0.13 * aim - 0.087 * raise + 0.15 * catchFoot
        p.action.z = 0.067 * cock - 0.04 * jab
      } else {
        let prick = timeline.envelope(.hit, 7, 10, 11, 17)
        let skip = timeline.envelope(.hit, 8, 16, 17, 33)
        let land = timeline.envelope(.hit, 16, 19, 20, 29)
        let tremor = sin(stingHit * 1.04) * timeline.envelope(.hit, 12, 16, 17, 30)
        p.position -= forward * (0.083 * prick + 0.22 * skip)
        p.position += flank * (0.047 * skip + 0.024 * tremor)
        p.yaw -= 0.16 * skip + 0.091 * tremor
        p.tilt += -0.16 * prick + 0.095 * land + 0.036 * tremor
        p.lift += 0.064 * prick + 0.093 * timeline.envelope(.hit, 9, 13, 13, 18)
        p.lift += 0.046 * timeline.envelope(.hit, 20, 25, 25, 32)
        p.action.x = 0.13 * prick + 0.17 * land
        p.action.z = 0.095 * prick - 0.047 * tremor
        p.flash = 0.31 * prick + 0.09 * land
      }
    case "crunch":
      poseCrunch(&p, forward: forward, casting: casting)
    case "bite":
      if casting {
        let coil = smooth(t, 6, 39) * (1 - smooth(t, 46, 63)) * (1 - biteLock)
        let stride = min(1, max(0, (t - 47) / 42))
        let bound = 4 * stride * (1 - stride) * (1 - biteLock)
        let push = biteRush * fangHold * (1 - biteLock)
        let rear = push * (0.067 + 0.061 * cos((t - 89) * 0.106))
        let clamp = biteLock * (1 - smooth(h, 11, 29))
        let spring = timeline.envelope(.hit, 11, 18, 18, 28)
        let land = timeline.envelope(.hit, 24, 29, 29, 36)
        // Bank during the bound, set both feet, then haul back with the
        // defender still in the jaws. The release sends them opposite ways.
        let reach = 0.54 * push + (1.32 - 0.18 * smooth(h, 5, 10)) * clamp - 0.17 * coil
        p.position += forward * (reach - 0.052 * land)
        p.position += flank * (0.16 * bound - 0.10 * biteTug - 0.085 * spring)
        p.yaw += 0.29 * coil - 0.18 * bound + 0.19 * biteTug - 0.09 * spring
        p.tilt += 0.14 * coil - rear + 0.106 * clamp - 0.16 * biteTug
        p.tilt += 0.13 * bound - 0.21 * spring + 0.095 * land
        p.lift += 0.068 * coil + 0.205 * bound + 0.40 * rear + 0.052 * clamp
        p.lift += 0.23 * spring + 0.042 * land
        p.action.x = 0.23 * coil + 0.12 * push - 0.64 * rear + 0.11 * clamp + 0.21 * land
        p.action.y = 0.43 * bound + 0.57 * push
        p.action.z = -0.10 * bound + 0.10 * biteTug
      } else {
        let pinch = timeline.envelope(.hit, 4, 6, 8, 13)
        let toss = timeline.envelope(.hit, 11, 18, 18, 25)
        let skid = timeline.envelope(.hit, 11, 22, 23, 36)
        let catchFoot = timeline.envelope(.hit, 21, 25, 26, 35)
        p.position += forward * (0.18 * biteTug - 0.41 * skid)
        p.position += flank * (0.10 * biteTug - 0.094 * toss)
        p.yaw += 0.18 * biteTug - 0.25 * toss
        p.tilt += 0.12 * biteTug - 0.22 * toss + 0.10 * catchFoot
        p.lift += 0.083 * biteTug + 0.21 * toss + 0.051 * catchFoot
        p.action.x = 0.17 * pinch + 0.075 * biteTug + 0.19 * catchFoot
        p.action.z = -0.084 * biteTug + 0.14 * toss
        p.flash = 0.37 * pinch
      }
    default: return false
    }
    if !casting && knockout {
      p.flash += smooth(h, 32, 61)
      p.lift += 0.57 * smooth(h, 33, 78)
      p.scale *= 1 - smooth(h, 50, 78)
    }
    return true
  }
}

extension BattleInk {
  mutating func drawFang(
    _ beat: BattleBeat, root: V, target: V, view: V, right: V, vertical: V, axis: V
  ) -> Bool {
    switch beat.move.rawValue {
    case "poison sting":
      if !beat.missed { sting(beat, root, target, axis, view) }
    case "crunch":
      if !beat.missed { crunch(beat, target, axis, view) }
    case "bite":
      if !beat.missed { bite(beat, root, target, axis, view) }
    default: return false
    }
    return true
  }

  // Cross sections in world space. Zero radii terminate in a single point.
  private struct Section {
    let center, u, v, tint: V

    init(_ center: V, _ u: V, _ v: V, _ tint: V) {
      self.center = center
      self.u = u
      self.v = v
      self.tint = tint
    }
  }

  // Ink tests scene depth but doesn't write depth itself. Keep the near
  // facets and light the bevels as they turn through the meadow sun.
  private mutating func facets(_ rings: [Section], _ view: V, sides: Int = 6) {
    let sun = V(0.39, 0.83, -0.41)
    let halfVector = normalize(sun + view)
    var x: Float = 1
    var y: Float = 0
    for i in 1...sides {
      let angle = 2 * Float.pi * Float(i % sides) / Float(sides)
      let nx = cos(angle)
      let ny = sin(angle)
      var a = rings[0].center + rings[0].u * x + rings[0].v * y
      var b = rings[0].center + rings[0].u * nx + rings[0].v * ny
      for j in 1..<rings.count {
        let lo = rings[j - 1]
        let hi = rings[j]
        let c = hi.center + hi.u * nx + hi.v * ny
        let d = hi.center + hi.u * x + hi.v * y
        defer {
          a = d
          b = c
        }
        let normal = cross(c - a, d - b)
        guard length_squared(normal) > 1e-15 else { continue }
        let outward = (a - lo.center) + (c - hi.center)
        let n = normalize(normal) * (dot(normal, outward) < 0 ? -1 : 1)
        guard dot(n, view) > 0 else { continue }
        let key = 0.55 + 0.41 * max(0, dot(n, sun)) + 0.13 * n.y
        let shine = powf(max(0, dot(n, halfVector)), 18)
        let gloss = V(0.89, 0.97, 1) * shine
        let base = C(lo.tint * key + gloss, 1)
        let tip = C(hi.tint * key + gloss, 1)
        if a != b {
          vertices.append(Vertex(position: a, color: base))
          vertices.append(Vertex(position: b, color: base))
          vertices.append(Vertex(position: c, color: tip))
        }
        if c != d {
          vertices.append(Vertex(position: c, color: tip))
          vertices.append(Vertex(position: d, color: tip))
          vertices.append(Vertex(position: a, color: base))
        }
      }
      x = nx
      y = ny
    }
  }

  // Undo just the defender's motion at the 0.52 socket used by BattleInk.
  // Detached fragments and light stay at the strike even through a throw.
  private func planted(_ beat: BattleBeat, _ target: V, _ axis: V) -> V {
    var pose = Pose(position: .zero, yaw: atan2f(-axis.x, -axis.z))
    _ = beat.poseFang(&pose, forward: V2(-axis.x, -axis.z), casting: false)
    let pitch = 0.52 * sin(pose.tilt)
    let offset = V(sin(pose.yaw) * pitch, 0.52 * (cos(pose.tilt) - 1), cos(pose.yaw) * pitch)
    return target - V(pose.position.x, pose.lift, pose.position.y) - offset
  }

  mutating func venom(_ p: V, _ radius: Float, _ height: Float, _ axis: V, _ view: V) {
    guard radius > 0.002 else { return }
    let rise = V(0, height, 0)
    let x = axis * radius
    let z = V(-x.z, 0, x.x)
    facets(
      [
        Section(p - rise, .zero, .zero, V(1, 0.32, 0.68)),
        Section(p - rise * 0.56, x * 0.84, z * 0.84, V(0.73, 0.055, 0.91)),
        Section(p, x, z, V(0.31, 0.025, 0.64)),
        Section(p + rise * 0.66, x * 0.70, z * 0.70, V(0.82, 0.38, 1)),
        Section(p + rise, .zero, .zero, V(1, 0.95, 1)),
      ], view, sides: 8)
  }

  private mutating func sting(_ beat: BattleBeat, _ root: V, _ target: V, _ axis: V, _ view: V) {
    let hit = beat.stingHit
    guard hit < 30 else { return }
    let up = V(0, 1, 0)
    let near = cross(axis, up) * beat.side
    let clock = beat.performanceAge + max(0, beat.impact)
    let draw = beat.stingDraw
    let fire = min(1, max(0, beat.impact / 7))
    let fly = fire * (0.33 + 0.67 * fire)
    let size = draw * (1 - smooth(hit, 2, 10))
    let socket = -axis * 0.23 + near * 0.09 + up * 0.085
    let tint = C(0.75, 0.12, 1, 1)
    if size > 0.004 {
      // Draw one barbed thorn out of the gathering venom. Its flutes
      // turn with the shaft and the weighted tail kicks on penetration.
      let lower = beat.stingSight
      let raised = 0.51 + draw * (0.25 - 0.16 * lower)
      let muzzle = root + up * raised + axis * (0.45 + 0.14 * lower)
      let line = normalize(axis + up * (0.37 - 0.40 * lower) + near * 0.083)
      let start = muzzle + line * (0.73 * draw)
      let end = target + socket
      let arc = up * 0.12 + near * 0.081
      let tip = start + (end - start) * fly + arc * (4 * fly * (1 - fly))
      let quiver = sin(max(0, hit) * 1.56) * 0.17 * (1 - smooth(hit, 0, 8))
      let dir = normalize(line + up * (quiver - 0.29 * fly) - near * (0.13 * fly))
      let u = normalize(cross(dir, up))
      let v = cross(u, dir)
      let roll = clock * 0.071 + 4.35 * fly
      let x = (u * cos(roll) + v * sin(roll)) * size
      let y = (v * cos(roll) - u * sin(roll)) * size
      let tail = tip - dir * (0.73 * size)
      let plum = V(0.19, 0.014, 0.38)
      let pink = V(1, 0.23, 0.74)
      let pearl = V(1, 0.96, 0.85)
      facets(
        [
          Section(tail - dir * (0.08 * size), .zero, .zero, plum),
          Section(tail, x * 0.078, y * 0.078, pink),
          Section(tail + dir * (0.16 * size), x * 0.043, y * 0.043, plum),
          Section(tip - dir * (0.31 * size), x * 0.065, y * 0.065, V(0.70, 0.27, 1)),
          Section(tip - dir * (0.27 * size), x * 0.066, y * 0.066, pearl),
          Section(tip, .zero, .zero, V(1, 1, 0.57)),
        ], view)
      for i in 0..<3 {
        let a = Float(i) * 2.094395
        let fin = x * cos(a) + y * sin(a)
        let edge = (y * cos(a) - x * sin(a)) * 0.027
        let hook = tail + dir * (0.093 * size) + fin * 0.17
        let joint = tail + dir * (0.32 * size) + fin * 0.067
        facets(
          [
            Section(hook, .zero, .zero, pink),
            Section(joint, edge, fin * 0.051, V(0.62, 0.08, 0.89)),
            Section(tip - dir * (0.21 * size), .zero, .zero, pearl),
          ], view, sides: 4)
      }
      // Feed each pearl into the bulb on the same quarter turn.
      for i in 0..<4 {
        let f = Float(i)
        let w = (clock * 0.018 + f * 0.25).truncatingRemainder(dividingBy: 1)
        let a = w * 4.2 + f * .pi / 2
        let radial = x * cos(a) + y * sin(a)
        let p = tail + radial * (0.48 * (1 - w)) - dir * (0.17 * (1 - w))
        let r = 0.062 * size * sin(.pi * w) * (1 - fly)
        venom(p, r, r * 1.16, axis, view)
      }
      let bulb = size * (0.107 + 0.013 * sin(clock * 0.018 * 8 * .pi))
      venom(tail, bulb, bulb * (1 - 0.27 * fly), axis, view)
      // The wet thread drawn out behind the barb pinches off into drops.
      let stretch = smooth(fire, 0.23, 1) * (1 - smooth(hit, 0, 6))
      if stretch > 0 {
        for i in 1...5 {
          let lag = Float(i) / 5
          let p = tail - dir * (0.51 * lag * stretch) - up * (0.16 * lag * lag)
          let radius = (0.055 - 0.035 * lag) * stretch
          venom(p, radius, radius * 0.78, axis, view)
        }
      }
      let draft = 4 * fire * (1 - fire)
      bend(axis, C(tip, 0.39 * draft), C(tail, 0.17 * draft))
    }
    guard hit >= 0 else { return }
    let mark = planted(beat, target, axis) + socket
    illuminate(
      Impact(source: C(mark, hit + 1), impulse: C(normalize(axis - up * 0.27), 0.57), tint: tint))
    let wave = smooth(hit, 0, 17)
    bend(axis, C(mark + axis * (0.91 * wave), 1.68 * wave * (1 - wave)))

    // The capsule breaks into six staggered bubbles. Stretch on ejection,
    // float clear of the shoulders, then pop into pairs of falling beads.
    for i in 0..<6 {
      let k = Float(i)
      let t = hit - 2.1 * k
      guard t > 0 else { continue }
      let a = k * 2.4
      let out = near * cos(a) + axis * sin(a)
      let life = 12 + 2 * cos(k)
      let u = min(1, t / life)
      let spread = u * (2 - u)
      let height = 0.29 + 0.46 * abs(sin(k * 1.6))
      let bubble = mark + (out * 0.47 + axis * 0.095) * spread + up * (height * u)
      let r = (0.081 + 0.024 * cos(k * 3)) * smooth(u, 0, 0.4) * (1 - smooth(u, 0.88, 1))
      venom(bubble, r, r * (1.37 - 0.54 * u), axis, view)
      let pop = (t - life) / 7
      if pop > 0 && pop < 1 {
        for s: Float in [-1, 1] {
          let pos = bubble + out * (s * (0.047 + 0.14 * pop)) + up * (pop * (0.21 - 0.31 * pop))
          venom(pos, 0.035 * (1 - pop), 0.045 * (1 - pop), axis, view)
        }
      }
    }
  }

  // A hooked shadow on each cheek. The trailing ends taper back to the
  // hinge, with two long upper fangs flanking a shorter lower one.
  private mutating func shadowArch(
    _ hinge: V, _ reach: V, _ across: V, _ out: V, _ view: V, upper: Bool, heat: Float
  ) {
    func socket(_ u: Float) -> V {
      let bow: Float = (1 - u) * (0.28 + 3.4 * u)
      let arc: Float = u * (1.55 - 0.55 * u)
      return hinge + reach * arc + across * bow + out * (0.15 * smooth(u, 0, 0.42))
    }
    let ink: V = V(0.053, 0.018, 0.12)
    let edge: V = V(0.49, 0.18, 0.91) + V(0.51, 0.44, 0.08) * heat
    var ridge: [Section] = []
    var rim: [Section] = []
    for i in 0...8 {
      let u: Float = Float(i) / 8
      let seat: V = socket(u)
      let width: Float = u * (1 - u)
      let radial: V = across + reach * (0.64 * smooth(u, 0.47, 1))
      let depth: V = radial * (0.45 * width)
      let height: V = out * (0.36 * width)
      ridge.append(Section(seat, depth, height, ink))
      rim.append(Section(seat + height * 0.84, depth * 0.61, height * 0.20, edge))
    }
    facets(ridge, view, sides: 4)
    facets(rim, view, sides: 4)
    for i in 0..<3 {
      let u: Float = (upper ? 0.35 : 0.23) + Float(i) * 0.26
      let seat: V = socket(u)
      let long: Bool = upper ? i != 1 : i == 1
      let drop: V = out * (long ? 0.29 : 0.16)
      let turn: Float = smooth(u, 0.47, 0.95)
      let base: V = (reach * (1 - 0.76 * turn) - across * (1.65 * turn)) * (long ? 0.115 : 0.084)
      let depth: V = (across + reach * (0.64 * turn)) * 0.095
      let hook: V = seat - drop * 0.58 + reach * 0.026
      facets([
        Section(seat, base, depth, ink),
        Section(hook, base * 0.56, depth * 0.68, edge),
        Section(seat - drop - reach * 0.066, .zero, .zero, V(1, 0.89, 1)),
      ], view, sides: 4)
    }
  }

  private mutating func crunch(_ beat: BattleBeat, _ target: V, _ axis: V, _ view: V) {
    let h: Float = beat.impact
    guard h > 0, h < 21 else { return }
    let up: V = V(0, 1, 0)
    let across: V = cross(axis, up)
    let press: Float = beat.crunchPress
    let size: Float = smooth(h, 0, 2) * (1 - smooth(h, 10, 14))
    if size > 0.001 {
      let open: Float = 1 - smooth(h, 2, 5) + 0.45 * smooth(h, 10, 14)
      let aim: V = normalize(axis - across * (0.20 * press))
      let side: V = cross(aim, up)
      let center: V = target + up * (0.11 - 0.12 * press)
      let hinge: V = center - aim * (0.76 * size + 0.32 * (1 - beat.crunchDrive))
      let near: Float = dot(side, view) > 0 ? 1 : -1
      let heat: Float = beat.timeline.envelope(.hit, 4, 5, 6, 10)
      for s: Float in [-near, near] {
        for upper: Bool in [false, true] {
          let angle: Float = open * (upper ? 0.72 : -0.39)
          let reach: V = aim * cos(angle) + up * sin(angle)
          let normal: V = up * cos(angle) - aim * sin(angle)
          let span: Float = (upper ? 0.64 : 0.58) - 0.066 * press
          shadowArch(hinge, reach * (1.04 * size), side * (s * span * size),
                     normal * (upper ? size : -size), view, upper: upper, heat: heat)
        }
      }
    }
    guard h >= 5 else { return }
    let mark: V = planted(beat, target, axis) - axis * 0.30
    let push: V = normalize(axis - up * 0.93)
    illuminate(Impact(source: C(mark, h - 4), impulse: C(push, 0.76), tint: C(0.63, 0.27, 1, 1)))
    let wave: Float = smooth(h, 5, 21)
    let front: V = mark + axis * (0.82 * wave)
    let split: V = across * (0.22 + 0.53 * wave)
    let force: Float = 2.36 * wave * (1 - wave)
    bend(axis, C(front - split, force), C(front + split, force))

    // Air squeezed out along the bite line peels around both shoulders.
    let air: Float = smooth(h, 5, 14)
    let width: Float = 0.21 * air * (1 - air)
    guard width > 0 else { return }
    for s: Float in [-1, 1] {
      let outward: V = across * s
      let crest: V = mark + outward * (0.49 + 0.55 * air) + axis * (0.37 * air)
      let end: V = crest + axis * (0.28 + 0.33 * air) - outward * 0.21
      strip([crest - axis * 0.39 - outward * 0.20, crest, end],
            [.zero, up * width, .zero], C(0.95, 0.79, 1, 0.82), 1)
    }
  }

  // One side of a dental arch, from the hinge around to the incisors.
  // The lower canine seats in the gap just behind the upper one.
  private mutating func jaw(
    _ hinge: V, _ forward: V, _ across: V, _ outward: V, _ view: V,
    upper: Bool, lock: Float
  ) {
    func seat(_ a: Float) -> V {
      let reach = sin(a)
      return hinge + forward * (0.97 * reach) + across * (0.43 * cos(a))
        + outward * (0.039 + 0.13 * reach)
    }
    func tangent(_ a: Float) -> V {
      forward * cos(a) - across * sin(a)
    }
    let wine = V(0.19, 0.018, 0.14)
    let cherry = V(0.87, 0.038, 0.14) + V(0.13, 0.33, 0.05) * lock
    let bone = V(1, 0.94, 0.78)
    var arch = [Section]()
    for i in 0...9 {
      let a = Float(i) * .pi / 18
      let radial = forward * sin(a) + across * cos(a)
      let width = smooth(a, 0, 0.46) * (0.074 - 0.029 * sin(a))
      let enamel = i.isMultiple(of: 2) ? wine : V(0.34, 0.035, 0.19)
      arch.append(Section(seat(a), radial * width, outward * width, enamel))
    }
    facets(arch, view)
    // A lit seam follows the cheek side of the moving socket.
    let seam = arch.map { rim in
      let p = rim.center + rim.u * 0.79 - rim.v * 0.34
      return Section(p, rim.u * 0.28, rim.v * 0.32, cherry)
    }
    facets(seam, view, sides: 4)
    for i in 0..<4 {
      let a: Float = (upper ? 0.28 : 0.16) + 0.35 * Float(i)
      let canine = i == 2
      let height: Float = canine ? (upper ? 0.32 : 0.23) : i == 0 ? 0.083 : 0.15
      let width: Float = canine ? 0.105 : 0.068
      let along = tangent(a) * width
      let lateral = (forward * sin(a) + across * cos(a)) * (0.74 * width)
      let tooth = seat(a) - outward * 0.026
      let drop = -outward * height
      let curl = forward * (height * 0.27) + across * (height * 0.09)
      facets(
        [
          Section(tooth, along, lateral, V(0.61, 0.32, 0.62)),
          Section(tooth + drop * 0.26, along * 0.85, lateral * 0.91, bone),
          Section(tooth + drop * 0.69 - curl * 0.25, along * 0.47, lateral * 0.44, V(1, 1, 1)),
          Section(tooth + drop - curl, .zero, .zero, V(1, 0.72, 0.28)),
        ], view)
    }
  }

  private mutating func bite(_ beat: BattleBeat, _ root: V, _ target: V, _ axis: V, _ view: V) {
    let t = beat.performanceAge
    let hit = beat.biteHit
    guard hit < 31 else { return }
    let up = V(0, 1, 0)
    let side = cross(axis, up)
    let lock = beat.biteLock
    let release = smooth(hit, 6, 12)
    let show = 0.84 * smooth(t, 38, 79) * beat.fangHold
    let size = (show + (1 - show) * lock) * (1 - smooth(hit, 8, 16))
    let thrust = beat.biteRush
    let rush = 4 * thrust * (1 - thrust) * (1 - lock)
    bend(axis, C(root + axis * 0.61, 0.46 * rush))
    if size > 0.005 {
      let gape = (1 - lock) * (0.92 + 0.08 * cos(t * 0.13)) + 0.71 * release
      let twist = 0.18 * beat.biteTug
      let aim = axis * cos(twist) - side * sin(twist)
      let across = side * cos(twist) + axis * sin(twist)
      let hinge = root + up * 0.59 + aim * 0.42
      let near: Float = dot(across, view) > 0 ? 1 : -1
      for s in [-near, near] {
        for upper in [false, true] {
          // The upper jaw swings further. Keep the lower jaw above the
          // grass when the forefeet take the weight of the lunge.
          let angle = gape * (upper ? 0.75 : -0.44)
          let f = aim * cos(angle) + up * sin(angle)
          let n = up * cos(angle) - aim * sin(angle)
          let width = s * size * (upper ? 1 : 0.84)
          jaw(
            hinge, f * size, across * width, n * (upper ? size : -size), view,
            upper: upper, lock: lock * (1 - release))
        }
      }
    }
    guard hit >= 0 else { return }
    let mark = planted(beat, target, axis) - axis * 0.34 + up * 0.093
    let tint = C(1, 0.13, 0.055, 1)
    illuminate(
      Impact(source: C(mark, hit + 1), impulse: C(normalize(axis - up * 0.64), 0.98), tint: tint))
    // Grass folds back during the yank, then parts in two under the skid.
    if hit < 7 {
      let grab = smooth(hit, 0, 7)
      bend(-axis, C(mark - axis * (0.46 * grab), 2.58 * grab * (1 - grab)))
    } else {
      let skid = smooth(hit, 7, 29)
      let front = mark + axis * (1.28 * skid)
      let edge = side * (0.18 + 0.46 * skid)
      let strength = skid * (1 - skid)
      bend(axis, C(front + edge, 1.92 * strength), C(front - edge, 1.68 * strength))
    }

    // Hot slivers spit out sideways from each interlocking canine. A
    // second, smaller spray tears free when the mandible drops away.
    for i in 0..<20 {
      let k = Float(i)
      let s: Float = i.isMultiple(of: 2) ? 1 : -1
      let age = hit - (i < 13 ? 0 : 7) - Float(i % 3) * 0.56
      let u = age / (13 + 8 * abs(sin(k * 5.9)))
      guard u >= 0 && u < 1 else { continue }
      let a = 2.4 * k
      let out = side * s + axis * (1.28 * cos(a))
      let speed = 0.64 + 0.22 * sin(1.7 * k)
      let rise = 0.36 + 0.99 * sin(a)
      let travel = speed * u * (1.32 - 0.65 * u)
      let p = mark + side * (0.27 * s) + out * travel + up * (u * (rise - 0.92 * u))
      let r = (0.044 + 0.016 * cos(7.1 * k)) * (1 - u) * smooth(p.y, 0.10, 0.38)
      guard r > 0.002 else { continue }
      let tangent = normalize(out * (speed * (1.32 - 1.30 * u)) + up * (rise - 1.84 * u))
      let w = normalize(cross(tangent, up)) * r
      let l = tangent * (3.7 * r)
      facets(
        [
          Section(p - l, .zero, .zero, V(0.46, 0.02, 0.11)),
          Section(p, w, cross(tangent, w), V(1, 0.36, 0.045)),
          Section(p + l * 0.56, .zero, .zero, V(1, 1, 0.68)),
        ], view, sides: 4)
    }
  }
}
