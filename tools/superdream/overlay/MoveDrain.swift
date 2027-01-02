import simd

// The HP edge can arrive halfway through a cast. Let the growing tip finish
// its reach in that case, and carry its oscillation through the clock change.
private struct DrainTiming {
  let giga: Bool
  let time, hit, wind, reach, pull, catchTime: Float
  let outward, intake: Float
  var flight: Float { smooth(hit, 4, catchTime) }

  init?(_ beat: BattleBeat) {
    switch beat.move.rawValue {
    case "mega drain": giga = false
    case "giga drain": giga = true
    default: return nil
    }
    let h = beat.impact
    hit = h
    time = beat.age + max(0, h)
    let sustain = 1 - smooth(beat.age, 225, 263)
    wind = sustain * (1 - smooth(h, 0, 11))
    let growth = smooth(beat.age, giga ? 48 : 27, giga ? 95 : 74)
    let close = smooth(h, 0, 4)
    reach = growth * sustain * (1 - close) + close
    outward = 4 * growth * (1 - growth) * (1 - smooth(h, 0, 3))
    intake = smooth(beat.age, giga ? 95 : 74, giga ? 120 : 90) * wind
    catchTime = giga ? 19 : 16
    pull = beat.timeline.envelope(.hit, 0, giga ? 7 : 5, 8, catchTime)
  }
}

extension BattleBeat {
  func poseDrain(_ p: inout Pose, forward: V2, casting: Bool) -> Bool {
    guard let cue = DrainTiming(self) else { return false }
    let giga = cue.giga
    let h = cue.hit
    let flank = V2(forward.y, -forward.x)
    let pull = cue.pull
    let clock = timeline
    if casting {
      let catchTime = cue.catchTime
      let catchWeight = clock.envelope(.hit, catchTime - 3, catchTime + 2, catchTime + 3, 29)
      let rise = clock.envelope(.hit, catchTime + 1, 27, 28, 36)
      let breath = sin(cue.time * (giga ? 0.082 : 0.119))
      let hold = smooth(age, giga ? 53 : 33, giga ? 84 : 56) * cue.wind
      // Pitch is applied about the root, behind the toe pads. Compensate
      // the planted foot through the lean and RescueRig's returning step.
      let toe: Float = side > 0 ? 0.45 : 0.20
      p.lift += 0.032 * catchWeight
      if giga {
        // Drive the roots with a two-foot plant. Drag the hips back before
        // the shoulders open to take the returning weight.
        let load = clock.envelope(.announce, 5, 25, 28, 43) * cue.wind
        let step = smooth(age, 26, 51)
        let u = min(1, max(0, (age - 26) / 25))
        let leap = 4 * u * (1 - u) * cue.wind
        let stamp = clock.envelope(.announce, 39, 52, 55, 78) * cue.wind
        let drive = step * cue.wind
        let scalar5: Float = 0.24 * drive - 0.12 * load - 0.21 * pull - 0.12 * catchWeight
        p.position += forward * scalar5
        p.yaw += 0.34 * load - 0.23 * drive + 0.39 * pull - 0.12 * rise
        let lean = 0.17 * load + 0.28 * stamp + (0.12 + 0.04 * breath) * hold
        p.tilt += lean - 0.18 * leap
        p.tilt += -0.23 * pull + 0.17 * catchWeight - 0.16 * rise
        p.lift += 0.23 * leap + toe * (lean + 0.17 * catchWeight)
        p.lift += 0.061 * pull + 0.127 * rise
        p.action.x += 0.25 * load + 0.29 * stamp + 0.22 * catchWeight
        p.action.y += 0.62 * leap + 0.42 * hold + 0.71 * rise
        p.action.z += 0.11 * load - 0.094 * pull
      } else {
        // Wind across the rear foot, flick the frond up, then reel it
        // back over the opposite shoulder with a small answering bounce.
        let wind = clock.envelope(.announce, 4, 24, 26, 43) * cue.wind
        let flick = clock.envelope(.announce, 24, 41, 43, 69) * cue.wind
        let turn = (0.15 + 0.064 * breath) * hold
        let step = 0.092 * hold + 0.32 * turn + 0.11 * flick - 0.087 * wind
        p.position += forward * (step - 0.14 * pull)
        p.position += flank * (0.079 * wind - 0.081 * flick + 0.09 * pull)
        p.yaw += -0.57 * wind + 0.46 * flick + turn - 0.42 * pull + 0.14 * catchWeight
        p.tilt += 0.14 * wind - 0.13 * flick + 0.67 * turn - 0.16 * pull
        p.tilt += 0.13 * catchWeight - 0.11 * rise
        p.lift += toe * (0.14 * wind + 0.67 * turn + 0.13 * catchWeight)
        p.lift += 0.122 * flick + 0.065 * pull + 0.078 * rise
        p.action.x += 0.19 * wind + 0.14 * catchWeight
        p.action.y += 0.59 * flick + 0.32 * hold + 0.42 * rise
        p.action.z += 0.13 * flick - 0.108 * pull
      }
      p.flash += (giga ? 0.37 : 0.25) * clock.envelope(.hit, catchTime, catchTime + 4, 25, 34)
      return true
    }

    guard !missed, h >= 0 else { return true }
    // First drawn *toward* the caster. The tether lets go at the apex,
    // sending the defender back onto its heels before the recovery step.
    let pinch = clock.envelope(.hit, 0, 3, 4, 10)
    let u = min(1, h / (giga ? 17 : 13))
    let air = 4 * u * (1 - u)
    let land = clock.envelope(.hit, giga ? 12 : 9, giga ? 17 : 14, 19, 25)
    let step = smooth(h, 19, 34)
    let back = smooth(h, 7, giga ? 18 : 15) * (1 - step)
    let roll = giga ? 0.26 * air : -0.31 * pull
    p.position += forward * ((giga ? 0.31 : 0.19) * pull - (giga ? 0.24 : 0.12) * back)
    p.position += flank * (0.37 * roll)
    p.yaw += roll - 0.13 * back
    p.tilt += 0.24 * pinch - (giga ? 0.29 : 0.19) * air + 0.16 * land
    p.lift += (giga ? 0.29 : 0.146) * air + (side > 0 ? 0.045 : 0.077) * land
    p.lift += 0.36 * step * (1 - step) + 0.017 * clock.envelope(.hit, 25, 30, 32, 36)
    p.action.x += 0.19 * pinch + 0.23 * land
    p.action.z += 0.58 * roll
    p.flash += (giga ? 0.41 : 0.28) * pinch
    if knockout {
      p.flash += smooth(h, 32, 61)
      p.lift += 0.52 * smooth(h, 33, 78)
      p.scale *= 1 - smooth(h, 50, 78)
    }
    return true
  }
}

extension BattleInk {
  // Two fluted halves share a raised, sunlit midrib. Curl is quadratic so
  // the base and point stay attached as a leaf springs open or folds shut.
  private mutating func drainBlade(
    _ base: V, _ tip: V, _ bow: V, _ width: V, gold: Float = 0
  ) {
    guard length_squared(width) > 0.000009 else { return }
    let key = dot(normalize(width), V(0.386, 0.816, -0.429))
    let shade = V(0.009, 0.14, 0.096) + V(0.52, 0.043, -0.09) * gold
    let leaf = V(0.074, 0.72, 0.16) + V(0.92, -0.023, -0.13) * gold
    let light = V(0.59, 1, 0.108) + V(0.41, 0, 0.56) * gold
    let vein = C(1, 1, 0.39 + 0.55 * gold, 1)
    var l = base
    var a = base
    var b = base
    var r = base
    for i in 1...6 {
      let u = Float(i) / 6
      let f = 4 * u * (1 - u)
      let rib = base + (tip - base) * u + bow * f
      let drop = bow * (0.36 * f)
      let w = width * (f * (1.24 - 0.48 * u))
      let left = rib - drop * (1.5 - u) - w
      let right = rib - drop * (0.5 + u) + w
      let x = rib - w * 0.069
      let y = rib + w * 0.069
      let rim = C(shade + (leaf - shade) * u, 1)
      let lit = leaf + (light - leaf) * (u * u)
      let sun = C(lit * (0.83 + 0.16 * key), 1)
      let shadow = C(lit * (0.84 - 0.16 * key), 1)
      // Triangular ends meet in a single point at each pole.
      if i == 1 {
        drainTriangle(base, left, x, rim, rim, sun)
        drainTriangle(base, x, y, rim, vein, vein)
        drainTriangle(base, y, right, rim, shadow, rim)
      } else if i == 6 {
        drainTriangle(l, tip, a, rim, vein, sun)
        drainTriangle(a, tip, b, vein, vein, vein)
        drainTriangle(b, tip, r, shadow, vein, rim)
      } else {
        quad(l, left, x, a, rim, sun)
        quad(b, y, right, r, shadow, rim)
        quad(a, b, y, x, vein, vein)
      }
      (l, a, b, r) = (left, x, y, right)
    }
  }

  private mutating func drainTriangle(_ a: V, _ b: V, _ c: V, _ x: C, _ y: C, _ z: C) {
    vertices.append(Vertex(position: a, color: x))
    vertices.append(Vertex(position: b, color: y))
    vertices.append(Vertex(position: c, color: z))
  }

  // Ink tests the meadow depth without writing it. Cull the back of the
  // tubes and jewels here so their dark undersides cannot paint over them.
  private mutating func drainFace(_ a: Vertex, _ b: Vertex, _ c: Vertex, _ view: V) {
    if dot(cross(b.position - a.position, c.position - a.position), view) > 0 {
      vertices.append(a)
      vertices.append(b)
      vertices.append(c)
    }
  }

  private mutating func drainBand(_ a: [Vertex], _ b: [Vertex], _ view: V) {
    for i in a.indices {
      let k = (i + 1) % a.count
      drainFace(a[i], a[k], b[k], view)
      drainFace(b[k], b[i], a[i], view)
    }
  }

  private mutating func drainStem(
    _ path: [V], _ across: V, _ radius: Float, _ view: V, rooted: Bool = false
  ) {
    guard radius > 0.001 else { return }
    var normal = across
    var prev = [Vertex]()
    var rim = [Vertex]()
    prev.reserveCapacity(6)
    rim.reserveCapacity(6)
    let end = path.count - 1
    for j in 0...end {
      let span = path[min(j + 1, end)] - path[max(0, j - 1)]
      guard length_squared(span) > 0.0000001 else { continue }
      let tangent = normalize(span)
      let binormal = cross(tangent, normal)
      guard length_squared(binormal) > 0.000001 else { continue }
      let top = normalize(binormal)
      normal = cross(top, tangent)
      // Leave the spiral fine even as it unrolls. Both ends of each
      // taproot taper into the soil when the caster steps away.
      let u = min(1, Float(j) / 24)
      let taper = rooted ? smooth(Float(min(j, end - j)), 0, 3) : 1 - 0.69 * u * u
      let size = radius * taper
      rim.removeAll(keepingCapacity: true)
      for i in 0..<6 {
        let angle = Float(i) * .pi / 3
        let radial = normal * cos(angle) + top * sin(angle)
        let light = smooth(dot(radial, V(0.386, 0.816, -0.429)), -0.68, 0.91)
        let color = V(0.011, 0.115, 0.053) + V(0.34, 0.65, 0.037) * light
        let stripe: V = i == 1 ? V(0.42, 0.23, 0.039) : .zero
        rim.append(Vertex(position: path[j] + radial * size, color: C(color + stripe, 1)))
      }
      drainBand(prev, rim, view)
      swap(&prev, &rim)
    }
  }

  // A hanging drop pinches behind the advancing face. The little inverted
  // pool of sunlight below the belly rolls around with the flight tangent.
  private mutating func nectar(_ p: V, _ velocity: V, _ r: Float, _ view: V, gold: Float = 0) {
    guard r > 0.002 else { return }
    let dir = length_squared(velocity) > 0.000001 ? normalize(velocity) : V(0, 1, 0)
    let side = normalize(cross(dir, abs(dir.y) < 0.94 ? V(0, 1, 0) : V(1, 0, 0)))
    let top = cross(dir, side)
    let sun = V(0.386, 0.816, -0.429)
    let halfRay = sun + view
    let gleam = length_squared(halfRay) > 0.00001 ? normalize(halfRay) : sun
    let honey = V(0.017, 0.67, 0.33) + V(0.95, -0.23, -0.31) * gold
    let slices = r > 0.065 ? 12 : 8
    let rings = r > 0.065 ? 7 : 5
    let tail = Vertex(position: p - dir * (1.63 * r), color: C(0.99, 1, 0.68, 1))
    var prev = [Vertex](repeating: tail, count: slices)
    var belt = [Vertex](repeating: tail, count: slices)
    for j in 1...rings {
      let angle = Float(j) * .pi / Float(rings)
      let z = j == rings ? Float(1) : -cos(angle)
      let width = j == rings ? Float(0) : sin(angle)
      let center = p + dir * (r * z * (1.23 - 0.4 * z))
      for i in 0..<slices {
        let phase = Float(i) * 2 * .pi / Float(slices)
        let radial = side * cos(phase) + top * sin(phase)
        let n = dir * z + radial * width
        let edge = 1 - smooth(abs(dot(n, view)), 0.05, 0.48)
        let wet = smooth(dot(n, gleam), 0.86, 0.98)
        let pool = smooth(dot(n, -sun), 0.09, 0.89)
        let core = honey * (0.58 + 0.48 * abs(dot(n, view))) + V(0.71, 0.61, 0.09) * pool
        let color = core + V(0.34, 0.65, 0.61) * edge + V(1, 1, 0.94) * wet
        let pos = center + radial * (r * width * (0.9 + 0.26 * z))
        belt[i] = Vertex(position: pos, color: C(min(color, V(repeating: 1)), 1))
      }
      drainBand(prev, belt, view)
      swap(&prev, &belt)
    }
  }
}

extension BattleInk {
  mutating func drawDrain(
    _ beat: BattleBeat, root: V, target: V, view: V, right: V, vertical: V, axis: V
  ) -> Bool {
    guard let cue = DrainTiming(beat) else { return false }
    let h = cue.hit
    guard !beat.missed, h < 37,
      h >= 0 || (beat.age > (cue.giga ? 25 : 10) && cue.wind > 0)
    else { return true }
    let up = V(0, 1, 0)
    let side = cross(up, axis)
    let forward = V2(axis.x, axis.z)
    var caster = Pose(position: .zero, yaw: beat.side > 0 ? 2.215 : -0.927)
    _ = beat.poseDrain(&caster, forward: forward, casting: true)
    let aim = V(sin(caster.yaw), 0, cos(caster.yaw))
    let y: Float = beat.side > 0 ? 0.66 : 0.52
    let z: Float = beat.side > 0 ? 0.26 : 0.46
    let chest =
      root + aim * (z * cos(caster.tilt) + y * sin(caster.tilt))
      + up * (y * cos(caster.tilt) - z * sin(caster.tilt))

    // Invert BattleInk's world(victim, [0,.52,0]) for planted roots. Keep
    // the sap on that live socket until it tears free on the fourth tick.
    func socket(_ sample: BattleBeat) -> V {
      var p = Pose(position: .zero, yaw: beat.side > 0 ? -0.927 : 2.215)
      _ = sample.poseDrain(&p, forward: -forward, casting: false)
      let facing = V(sin(p.yaw), 0, cos(p.yaw))
      let offset = up * cos(p.tilt) + facing * sin(p.tilt)
      return V(p.position.x, p.lift, p.position.y) + offset * (p.scale * 0.52)
    }
    let ground = target - (h > 0 ? socket(beat) : up * 0.52)
    let face = up * (beat.side > 0 ? 0.57 : 0.68) - axis * (beat.side > 0 ? 0.61 : 0.39)
    let mark = ground + face
    var donor = target + face - up * 0.52
    if h > 4 {
      var release = beat
      release.contact = 4
      donor = mark + socket(release) - up * 0.52
    }
    let head: V
    if cue.giga {
      let bed = root - V(caster.position.x, caster.lift, caster.position.y)
      head = taproots(cue, bed, ground, donor, chest, axis, side, view)
    } else {
      head = fiddlehead(cue, donor, chest, axis, side, view)
    }

    let lime = C(0.25, 0.91, 0.12, 1)
    let amber = C(1, 0.78, 0.105, 1)
    let caught = h - cue.catchTime
    if caught >= 0 {
      illuminate(
        Impact(
          source: C(chest, caught + 1), impulse: C(up, cue.giga ? 0.80 : 0.49),
          tint: amber))
      regrow(cue, root, chest, axis, side, view)
    } else if h >= 0 {
      illuminate(
        Impact(
          source: C(mark, h + 1), impulse: C(-axis, cue.giga ? 1.06 : 0.71),
          tint: lime))
    } else {
      illuminate(Impact(tint: lime))
    }

    // Outward furrow, inward slipstream, then a last gust past the caster.
    let wake = 4 * cue.flight * (1 - cue.flight)
    let receive = beat.timeline.envelope(.hit, cue.catchTime - 3, cue.catchTime + 1, 23, 35)
    let stamp =
      cue.giga ? beat.timeline.envelope(.announce, 47, 52, 53, 66) * (1 - smooth(h, 0, 3)) : 0
    if cue.outward > 0 || stamp > 0 {
      bend(axis, C(head, cue.outward * (cue.giga ? 0.76 : 0.29)), C(root, 0.58 * stamp))
    } else {
      let flow = (0.21 + 0.11 * sin(cue.time * 0.13)) * cue.intake
      let wave = chest - axis * (0.8 * smooth(caught, 0, 15))
      bend(
        -axis, C(donor, flow + cue.pull * 0.47), C(head, wake * (cue.giga ? 0.83 : 0.49)),
        C(wave, receive * 0.63))
    }
    return true
  }

  // A crozier unwinds over the gap. On release the stem springs back under
  // the two drops, with each leaflet closing just before the tip passes it.
  private mutating func fiddlehead(
    _ cue: DrainTiming, _ donor: V, _ chest: V, _ axis: V, _ side: V, _ view: V
  ) -> V {
    let up = V(0, 1, 0)
    let t = cue.time
    let h = cue.hit
    let reach = cue.reach * (1 - cue.flight)
    let bow = 0.49 + 0.077 * sin(t * 0.119) - 0.24 * cue.pull
    let end = donor - axis * (0.48 * (1 - smooth(h, 0, 3)))
    func stem(_ u: Float) -> V {
      let curl = 4 * u * (1 - u)
      let sag = 0.073 * sin(8 * u - t * 0.16)
      let sway = side * (0.21 * cos(4.7 * u + 0.052 * t))
      return chest + (end - chest) * u + (up * (bow + sag) + sway) * curl
    }
    let head = stem(reach)
    let strength = smooth(reach, 0, 0.39)
    // The seed splits in the crook of the arm before the shoot escapes.
    let bud = smooth(t, 10, 28) * (1 - smooth(t, 33, 51)) * cue.wind
    if bud > 0 {
      let p = chest + axis * (0.29 * bud)
      let split = smooth(t, 24, 40)
      for i in 0..<4 {
        let a = Float(i) * .pi / 2 + 0.049 * t
        let out = up * cos(a) + side * sin(a)
        let tip = p + (axis * (0.23 - 0.37 * split) + out * (0.04 + 0.31 * split)) * bud
        drainBlade(
          p - axis * (0.16 * bud), tip, out * (0.15 * bud), cross(axis, out) * (0.08 * bud))
      }
      nectar(p + up * (0.08 * bud), up, 0.117 * bud, view, gold: 0.82)
    }
    if strength > 0 {
      var path = (0...24).map { stem(reach * Float($0) / 24) }
      let tangent = head - stem(reach - 0.02)
      let pitch = atan2(dot(tangent, up), dot(tangent, axis))
      let loop = strength * (1 - smooth(h, 0, 5))
      let radius = (0.144 + 0.027 * cos(t * 0.146)) * loop
      // Roll up in the plane of the arch, following its terminal pitch.
      for i in 1...16 where radius > 0.001 {
        let a = Float(i) * 0.419
        let r = radius * (1 - 0.096 * a)
        let x = r * sin(a + pitch) - radius * sin(pitch)
        let y = radius * cos(pitch) - r * cos(a + pitch)
        path.append(head + axis * x + up * y + side * (a * 0.012 * loop))
      }
      drainStem(path, side, 0.041 * strength, view)
      if let bud = path.last {
        nectar(bud, -up, 0.068 * loop, view, gold: 0.77)
      }
      for i in 0..<9 {
        let k = Float(i)
        let u = 0.095 + k * 0.094
        let open = smooth(reach, u, u + 0.14)
        guard open > 0 else { continue }
        let sign: Float = i.isMultiple(of: 2) ? 1 : -1
        let p = stem(u)
        let tilt = 0.62 + 0.24 * sin(0.13 * t + k)
        let out = (side * cos(tilt) + up * sin(tilt)) * sign
        let size = (0.37 - 0.14 * u) * open
        let tip = p + (out * open - axis * (1.07 - 0.59 * open)) * size
        let width = (up * cos(tilt) - side * sin(tilt) + axis * (0.43 * sign)) * (0.33 * size)
        drainBlade(p, tip, (out * 0.34 + axis * 0.14) * size, width)
      }
      // Dew runs down the underside, sagging away from each high point.
      for i in 0..<7 {
        let k = Float(i)
        let age = (t - 73 - 26 * k) / 46
        guard age > 0, age < 1 else { continue }
        let u = (1 - age * age) * reach
        let r = sin(.pi * age) * cue.wind * (0.071 + 0.014 * cos(k * .pi))
        nectar(stem(u) - up * r, stem(u - 0.02) - stem(u), r, view, gold: 0.18)
      }
    }
    for i in [1, 0] {
      let lag = Float(i) * 3
      let size: Float = i == 0 ? 0.144 : 0.093
      let u = 1 - smooth(h - lag, 4, cue.catchTime)
      let fade = smooth(h - lag, cue.catchTime - 3, cue.catchTime + 1)
      let swell = smooth(h - lag, 0, 4) * (1 - fade)
      let p = stem(u) - up * (0.62 * size * swell)
      nectar(p, stem(u - 0.02) - stem(u), size * swell, view, gold: 0.36 * Float(i))
    }
    return head
  }
}

extension BattleInk {
  // Occlusion at the point where a root breaks the surface. Keep the
  // gradient on the soil, below the actual blades of grass.
  private mutating func drainShade(_ center: V, _ radius: Float, _ opacity: Float) {
    guard opacity > 0.002 else { return }
    let p = V(center.x, 0.017, center.z)
    let shade = C(0.019, 0.041, 0.015, opacity)
    var a = p + V(radius, 0, 0)
    for i in 1...12 {
      let angle = Float(i) * .pi / 6
      let b = p + V(cos(angle), 0, sin(angle)) * radius
      drainTriangle(p, a, b, shade, .zero, .zero)
      a = b
    }
  }

  // A split root races the length of the clearing. The traveling ridge
  // pushes up through the sod, leaving the woody part down in the grass.
  private mutating func taproots(
    _ cue: DrainTiming, _ bed: V, _ ground: V, _ donor: V, _ chest: V,
    _ axis: V, _ side: V, _ view: V
  ) -> V {
    let up = V(0, 1, 0)
    let t = cue.time
    let h = cue.hit
    let reach = cue.reach
    let soil = bed + axis * 0.46 + up * 0.071
    let heart = ground + up * 0.042
    let front = soil + (heart - soil) * reach
    let grow = smooth(reach, 0, 0.24) * (1 - smooth(h, 4, 14))
    // The sod gathers under the lifted foot, then fans away on the plant.
    let plant = smooth(t, 25, 49) * (1 - smooth(t, 55, 83)) * cue.wind
    drainShade(soil, 0.65, 0.55 * max(plant, grow))
    drainShade(front, 0.53, 0.51 * grow)
    if plant > 0 {
      let kick = smooth(t, 49, 75)
      let spring = 4 * kick * (1 - kick)
      for i in 0..<11 {
        let k = Float(i)
        let out = axis * cos(2.4 * k) + side * sin(2.4 * k)
        let span = 0.48 + 0.14 * sin(9 * k)
        let p = soil + out * (span * (1.2 - 0.48 * plant + kick))
        let start = p + up * (spring * (0.23 + 0.088 * cos(k)))
        let tip = start + (up * (0.22 - 0.19 * kick) + out * (0.54 * kick - 0.19)) * plant
        let width = cross(up, out) * (0.059 * plant)
        drainBlade(start, tip, (up + out) * (plant * 0.065), width)
      }
    }
    if grow > 0 {
      for sign: Float in [-1, 1] {
        let out = side * sign
        // Alternate the two roots. Each passing pocket of sap lifts a
        // short section and the attached shoots before settling back.
        let phase = (t / 54 + 0.25 * sign).truncatingRemainder(dividingBy: 1)
        let pocket = 1 - phase
        let swell = sin(.pi * phase) * cue.intake
        func root(_ u: Float) -> V {
          let spread = 0.11 + 0.17 * sin(8 * u) + 0.22 * u
          let wave = max(0, 1 - abs(reach - u - 0.086) * 5.8)
          let heave = 0.041 * sin(14 * u) + 0.158 * wave * (1 - smooth(reach, 0.85, 1))
          let pulse = swell * (1 - smooth(abs(u - pocket), 0, 0.24))
          let rise = (0.062 + heave + 0.12 * pulse) * smooth(u, 0, 0.08) * grow
          return soil + (heart - soil) * u + out * spread + up * rise
        }
        let path = (0...24).map { root(Float($0) * reach / 24) }
        for i in 1...4 { drainShade(path[i * 5], 0.29, grow * 0.42) }
        drainStem(path, side, 0.068 * grow, view, rooted: true)
        for i in 1...5 {
          let k = Float(i)
          let u = k * 0.149
          let a = smooth(reach, u, u + 0.15) * grow
          let p = root(u)
          let size = a * (0.18 + 0.07 * sin(k * 4 + sign))
          let tip = p + (out + axis * 0.49 + up * (1.39 - a)) * size
          drainBlade(p, tip, (up - axis) * (size * 0.38), (axis + out * 0.21) * (size * 0.34))
        }
        let u = pocket * reach
        let tangent = root(u - 0.01) - root(u + 0.01)
        nectar(root(u) + up * 0.046, tangent, 0.105 * swell * grow, view, gold: 0.25)
      }
    }

    // The back leaves grow taller than the lip nearest the lens. Fold
    // them inwards in sequence, then let the whole cup snap down and out.
    let cup = smooth(reach, 0.74, 1) * (1 - smooth(h, 7, 18))
    let close = smooth(h, 0, 4) * (1 - smooth(h, 5, 11))
    if cup > 0 {
      for i in 0..<8 {
        let k = Float(i)
        let angle = 0.14 + k * .pi / 4
        let radial = axis * cos(angle) + side * sin(angle)
        let across = cross(up, radial)
        let pulse = sin(t * 0.098 - k * 1.57)
        let open = max(smooth(t, 76 + 3 * k, 106 + 3 * k), smooth(h, 0, 4)) * cup
        let tall = 0.73 - 0.27 * dot(radial, V(0.33, 0, 0.94)) + 0.10 * cos(k * .pi)
        let length = open * (tall + 0.083 * pulse)
        let start = heart + radial * 0.31
        let lip = 0.58 - 0.36 * open - 0.54 * close + 0.11 * pulse
        let tip = start + (radial * lip + up * (open + 0.18 * close) + across * 0.22) * length
        let bow = (radial * 0.28 + up * 0.12 - across * 0.09) * length
        drainBlade(start, tip, bow, across * (0.196 * open), gold: 0.22 * close)
        // Beads well up at the pointed leaves and are stripped into
        // the air in threes, following a widening, then tightening helix.
        let phase = (t / 49 + k / 3).truncatingRemainder(dividingBy: 1)
        let u = smooth(phase, 0.18, 1)
        let turn = angle + 2.67 * u
        let arch = 4 * u * (1 - u)
        let bowOut = (axis * cos(turn) + side * sin(turn)) * 0.36 + up * 0.49
        let p = tip + (donor - tip) * u + bowOut * arch
        let turnRate = (side * cos(turn) - axis * sin(turn)) * (2.67 * 0.36)
        let tangent = donor - tip + bowOut * (4 - 8 * u) + turnRate * arch
        let r = sin(.pi * phase) * open * (1 - smooth(h, 0, 4)) * 0.078
        nectar(p, tangent, r, view, gold: 0.29)
      }
    }

    // Three distinct streams. The central drop rises high between the
    // shoulders, the outriders bank under it and cross on the descent.
    func stream(_ u: Float, _ lane: Float) -> V {
      let arc = 4 * u * (1 - u)
      let a = 3.45 * u - 0.42
      let lift = lane == 0 ? 0.72 : 0.27 + 0.24 * lane * sin(a)
      let drift = 0.55 * lane * cos(a)
      return donor + (chest - donor) * u + (up * lift + side * drift) * arc
    }
    let head = stream(cue.flight, 0)
    guard h > 0 else { return front }
    let near: Float = dot(side, view) < 0 ? -1 : 1
    for lane in [-near, Float(0), near] {
      let lag: Float = lane == 0 ? 0 : lane + 2
      let size: Float = lane == 0 ? 0.206 : 0.123
      for j in (0...3).reversed() {
        let k = Float(j)
        let time = h - lag - 1.36 * k
        let u = smooth(time, 4, cue.catchTime)
        let swell = smooth(time, 0, 4) * (1 - smooth(time, cue.catchTime - 4, cue.catchTime + 1))
        let r = size * swell / (1 + k * 1.27)
        let p = stream(u, lane)
        let tangent = stream(u + 0.01, lane) - stream(u - 0.01, lane)
        nectar(p, tangent, r, view, gold: lane == 0 ? 0.08 : 0.53)
      }
    }
    return h < 4 ? front : head
  }

  // Mega sprouts two opposite pairs at the catch. Giga opens a second,
  // smaller whorl a beat later, with pollen carrying the motion upward.
  private mutating func regrow(
    _ cue: DrainTiming, _ root: V, _ chest: V, _ axis: V, _ side: V, _ view: V
  ) {
    let t = cue.hit - cue.catchTime
    let up = V(0, 1, 0)
    let count = cue.giga ? 7 : 4
    for tier in 0..<(cue.giga ? 2 : 1) {
      for i in 0..<count {
        let k = Float(i)
        let ring = Float(tier)
        let a = (k + 0.5 * ring) * 2 * .pi / Float(count) + 0.59
        let dir = axis * cos(a) + side * sin(a)
        let age = t - 2.3 * ring - 0.81 * (1 + sin(a))
        let open = smooth(age, 0, 5)
        let spread = smooth(age, 1, 10)
        let fly = smooth(cue.hit, 25, 37)
        let energy = open * (1 - fly)
        let p = root + up * (0.13 + 0.94 * fly) + dir * (0.19 + 0.32 * spread)
        let size = (cue.giga ? 0.71 - 0.21 * ring : 0.49) * energy
        let tip = p + (up * (1.48 - 0.69 * spread) + dir * (spread - 0.27)) * size
        let curve = (up * 0.21 - dir * 0.20) * size
        drainBlade(p, tip, curve, cross(up, dir) * (0.27 * size), gold: 0.18 + 0.82 * ring)
      }
    }
    for i in 0..<(cue.giga ? 19 : 9) {
      let k = Float(i)
      let u = (t - Float(i % 5) * 0.81) / (12 + 1.8 * sin(k))
      guard u > 0, u < 1 else { continue }
      let a = 2.4 * k + 1.16 * u
      let dir = axis * cos(a) + side * sin(a)
      let speed = 0.81 + 0.21 * sin(k * 4)
      let p = chest + dir * (u * 0.83) + up * (u * (1.76 * speed - 0.91 * u))
      let r = sin(.pi * u) * (0.041 + 0.011 * cos(k))
      nectar(p, dir + up * (1.76 * speed - 1.82 * u), r, view, gold: 0.85)
    }
  }
}
