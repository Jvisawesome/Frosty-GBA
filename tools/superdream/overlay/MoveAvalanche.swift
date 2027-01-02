import simd

// Falling scree can miss the shoulders indefinitely. The stone over the
// brow has six display ticks of free fall after the cartridge commits damage.
private let slideStrike: Float = 6

private func skipArc(_ t: Float, _ start: Float, _ span: Float) -> Float {
  let u = min(1, max(0, (t - start) / span))
  return 4 * u * (1 - u)
}

extension BattleBeat {
  func poseAvalanche(_ p: inout Pose, forward: V2, casting: Bool) -> Bool {
    let left = V2(forward.y, -forward.x)
    let pitch = p.tilt
    switch move.rawValue {
    case "rock slide":
      let h = missed ? -1 : impact
      let t = performanceAge + max(0, h)
      let hold = 1 - smooth(age, 221, 263)
      let hit = h - slideStrike
      let cue = MoveTimeline(age: t, hit: hit)
      if casting {
        // Rock onto the heels, stamp both feet down on 46, then chop
        // through the last stone. The back foot comes home on the skip.
        let wait = (1 - smooth(h, 0, slideStrike)) * hold
        let load = cue.envelope(.announce, 3, 22, 24, 34) * wait
        let hop = skipArc(t, 25, 21) * wait
        let stamp = cue.envelope(.announce, 40, 47, 50, 67) * wait
        let rear = smooth(t, 56, 95) * wait
        let chop = smooth(h, 0, slideStrike) * (1 - smooth(hit, 2, 12))
        let set = smooth(t, 25, 46) * wait + smooth(h, 0, slideStrike)
        let step = skipArc(hit, 8, 13)
        let plant = cue.envelope(.hit, 19, 22, 23, 30)
        let strain = rear * sin(0.14 * (t - 82))
        let drive = set * (1 - smooth(hit, 8, 21))
        let scalar0: Float = 0.23 * drive - 0.12 * load + 0.12 * chop - 0.07 * rear
        p.position += forward * scalar0
        let scalar1: Float = 0.067 * hop - 0.058 * rear + 0.076 * chop
        p.position += left * side * scalar1
        p.yaw += side * (0.34 * load - 0.27 * stamp + 0.23 * rear - 0.29 * chop)
        p.tilt += 0.19 * load - 0.24 * hop + 0.23 * stamp - 0.083 * rear + 0.018 * strain
        p.tilt += 0.26 * chop - 0.11 * step + 0.09 * plant
        p.action.x += 0.28 * load + 0.26 * stamp + 0.19 * chop + 0.14 * plant
        p.action.y += 0.76 * hop + 0.92 * rear + 0.31 * chop
        p.action.z += side * (0.09 * load - 0.08 * stamp + 0.06 * rear - 0.13 * chop)
        p.lift += 0.31 * hop + 0.11 * step + 0.039 * chop
        if side > 0 { p.lift += 0.032 * rear }
      } else if !missed {
        // Look up between the flanking falls. Buckle vertically first,
        // then skid clear of the broken stone and bound back to the mark.
        let brace = smooth(t, 49, 77) * hold * (1 - smooth(hit, 0, 3))
        let duck = cue.envelope(.hit, 0, 2, 4, 9)
        let toss = skipArc(hit, 4, 12)
        let catchFoot = cue.envelope(.hit, 13, 16, 17, 23)
        let step = skipArc(hit, 18, 10)
        let plant = cue.envelope(.hit, 26, 28, 28, 31)
        let skid =
          (0.11 * smooth(hit, 0, 4) + 0.32 * smooth(hit, 3, 14))
          * (1 - smooth(hit, 18, 28))
        p.position -= forward * skid + left * (0.27 * side * skid)
        p.tilt -= (side > 0 ? 0.081 : 0.043) * brace + 0.28 * toss
        p.tilt += 0.24 * duck + 0.15 * catchFoot + 0.08 * plant
        p.yaw += side * (0.081 * brace * sin(t * 0.16) - 0.17 * duck + 0.27 * toss - 0.11 * step)
        p.action.x += 0.093 * brace + 0.34 * duck + 0.22 * catchFoot + 0.12 * plant
        p.action.z += side * (0.14 * duck - 0.18 * toss + 0.085 * catchFoot)
        p.lift += 0.209 * toss + 0.103 * step
        // RescueRig keeps the guard down until the announcement retires,
        // including when our look-up has already eased out on a timeout.
        let guardUp = active ? smooth(age, 110, 170) * (1 - resolve) : 0
        let guardLift = (side > 0 ? 0.036 : 0.015) * guardUp
        p.lift += max(0.034 * brace, guardLift) + 0.019 * duck
        p.lift += (side > 0 ? 0.009 : 0.028) * catchFoot
        p.flash += 0.39 * duck
        if knockout {
          p.flash += smooth(h, 32, 61)
          p.lift += 0.55 * smooth(h, 33, 78)
          p.scale *= 1 - smooth(h, 50, 78)
        }
      }
    case "sandstorm":
      // The wind crosses the pitch three times. Use only the announcement
      // clock here. Weather damage, if any, is a separate cartridge event.
      let cue = timeline
      if casting {
        let wind = cue.envelope(.announce, 4, 31, 34, 55)
        let sweep = cue.envelope(.announce, 32, 59, 62, 89)
        let turn = skipArc(age, 36, 25)
        let set = cue.envelope(.announce, 56, 63, 65, 81)
        let face = cue.envelope(.announce, 66, 89, 140, 177)
        let push = face * sin((age - 82) * .pi / 19)
        let release = skipArc(age, 152, 23)
        let scalar2: Float = 0.21 * sweep - 0.115 * wind + 0.11 * face - 0.032 * push
        p.position += forward * scalar2
        let scalar3: Float = 0.12 * wind - 0.14 * sweep + 0.044 * push
        p.position += left * side * scalar3
        p.yaw += side * (0.83 * wind - 1.09 * sweep + 0.22 * face + 0.083 * push)
        p.tilt += 0.21 * wind - 0.18 * turn + 0.17 * set + 0.10 * face - 0.09 * release
        p.action.x += 0.21 * wind + 0.19 * set + 0.11 * face
        p.action.y += 0.87 * sweep + 0.62 * face
        p.action.z += side * (-0.14 * wind + 0.19 * sweep - 0.07 * push)
        p.lift += 0.147 * turn + 0.07 * release
      } else if !missed {
        let brace = cue.envelope(.announce, 69, 92, 151, 189)
        let gust = sandPressure
        let slip = skipArc(age, 108, 16)
        let plant = cue.envelope(.announce, 121, 125, 127, 137)
        let back = skipArc(age, 163, 21)
        p.position -= forward * (0.091 * brace + 0.082 * gust + 0.103 * slip)
        p.position += left * side * (0.086 * brace - 0.065 * slip)
        p.yaw += side * (0.33 * brace + 0.11 * gust - 0.18 * back)
        p.tilt += 0.14 * brace - 0.19 * gust + 0.095 * plant
        p.action.x += 0.13 * brace + 0.084 * gust + 0.12 * plant
        p.action.z += side * (0.083 * brace + 0.065 * gust)
        p.lift += 0.089 * slip + 0.056 * back
      }
    default: return false
    }
    // Pitch in Field.metal is about the root. Pivot on the extended toes
    // of the two rescue stances and allow for the quadruped rig's hip
    // drop when its feet gather on the return step.
    let own = (casting ? side : -side) > 0
    p.lift += (own ? 0.447 : 0.222) * max(0, sin(p.tilt - pitch))
    if !own && !missed && move.rawValue == "rock slide" {
      p.lift += 0.054 * max(0, landing)
    }
    return true
  }

  private var sandPressure: Float {
    timeline.envelope(.announce, 81, 92, 94, 109)
      + timeline.envelope(.announce, 101, 113, 117, 134)
      + 0.74 * timeline.envelope(.announce, 124, 137, 138, 156)
  }
}

extension BattleInk {
  mutating func drawAvalanche(
    _ beat: BattleBeat, root: V, target: V, view: V, right: V, vertical: V, axis: V
  ) -> Bool {
    let slide = beat.move.rawValue == "rock slide"
    guard slide || beat.move.rawValue == "sandstorm" else { return false }
    guard !beat.missed, slide ? beat.impact < 37 : beat.age < 205 else { return true }

    // Recover the planted marks from the same root and pitched .52 socket
    // as BattleInk.update. A skipped tick mustn't tow debris after a fighter.
    let up = V(0, 1, 0)
    let forward = V2(axis.x, axis.z)
    var caster = Pose(position: .zero, yaw: 0)
    var guardPose = Pose(position: .zero, yaw: beat.side > 0 ? -0.927 : 2.215)
    _ = beat.poseAvalanche(&caster, forward: forward, casting: true)
    _ = beat.poseAvalanche(&guardPose, forward: -forward, casting: false)
    let facing = V(sin(guardPose.yaw), 0, cos(guardPose.yaw))
    let chest = up * cos(guardPose.tilt) + facing * sin(guardPose.tilt)
    let start = root - V(caster.position.x, caster.lift, caster.position.y)
    let offset = V(guardPose.position.x, guardPose.lift, guardPose.position.y)
    let mark = target - offset - chest * (0.52 * guardPose.scale)
    let far = cross(up, axis) * beat.side
    if slide {
      rockSlide(beat, start, mark, axis, far, view)
    } else {
      sandstorm(beat.age, start, mark, axis, far, view)
    }
    return true
  }

  // Contact darkens under a solid as it returns to the meadow.
  private mutating func talusShadow(_ p: V, _ dir: V, _ radius: Float, _ strength: Float) {
    guard strength > 0.002, radius > 0.004 else { return }
    let center = V(p.x, 0.021, p.z)
    let edge = cross(V(0, 1, 0), dir) * (0.76 * radius)
    let dark = Vertex(position: center, color: C(0.058, 0.024, 0.016, strength))
    var last = Vertex(position: center + dir * radius, color: .zero)
    for i in 1...10 {
      let a = Float(i % 10) * .pi / 5
      let point = center + dir * (radius * cos(a)) + edge * sin(a)
      let next = Vertex(position: point, color: .zero)
      vertices.append(contentsOf: [dark, last, next])
      last = next
    }
  }

  // Four-sided chips tumble around their long axis. Scale the facets down
  // to sand grains without ever rotating them into the camera plane.
  private mutating func grit(
    _ p: V, _ ray: V, _ spin: Float, _ r: Float, _ tint: V, _ view: V
  ) {
    guard r > 0.001 else { return }
    let up = V(0, 1, 0)
    let a = (ray * cos(spin) + up * sin(spin)) * r
    let b = cross(up, ray) * (0.71 * r)
    let c = (up * cos(spin) - ray * sin(spin)) * (0.72 * r)
    let low = min(-a.y - c.y * 0.42, a.y - c.y * 0.56, c.y, c.y * 0.33)
    let center = V(p.x, max(p.y, 0.016 - low), p.z)
    let x = center - a - c * 0.42
    let y = center + a - c * 0.56
    let z = center + c + b * 0.86
    let w = center + c * 0.33 - b
    func face(_ u: V, _ v: V, _ w: V) {
      let n = cross(v - u, w - u)
      guard dot(n, view) > 0 else { return }
      let sun = max(0, dot(normalize(n), V(0.386, 0.816, -0.429)))
      let color = C(tint * (0.48 + 0.71 * sun), 1)
      vertices.append(Vertex(position: u, color: color))
      vertices.append(Vertex(position: v, color: color))
      vertices.append(Vertex(position: w, color: C(tint * (0.68 + 0.64 * sun), 1)))
    }
    face(x, z, y)
    face(x, y, w)
    face(x, w, z)
    face(y, z, w)
  }
}

extension BattleInk {
  // The six wedges share the same poles and rim vertices until the break.
  // Each leaves with its own piece of the ochre vein and two fresh faces.
  private struct Shale {
    let sole, a, b, c, d, crown: V
    let grain, heat: Float
    let split: Bool
    var center: V { (a + b + c + d + sole + crown) / 6 }
  }

  private mutating func shaleFaces(_ rock: Shale, _ view: V) {
    let a = rock.a
    let b = rock.b
    let c = rock.c
    let d = rock.d
    let sole = rock.sole
    let crown = rock.crown
    let sun = V(0.386, 0.816, -0.429)
    let iron = V(0.46, 0.231, 0.092) + V(0.097, 0.078, 0.061) * rock.grain
    let shadow = V(0.064, 0.032, 0.044)
    let light = V(0.67, 0.22, 0.026) * rock.heat
    func stone(_ n: V) -> V {
      let bounce = max(0, dot(sun, n))
      let edge = 1 - smooth(dot(n, view), 0, 0.28)
      let sky = V(0.097, 0.11, 0.135) * max(0, n.y)
      return shadow + iron * (0.25 + 0.91 * bounce) + sky + V(0.23, 0.13, 0.06) * edge
    }
    func triangle(_ x: V, _ y: V, _ z: V, _ dye: V, _ tip: V) {
      vertices.append(Vertex(position: x, color: C(dye, 1)))
      vertices.append(Vertex(position: y, color: C(dye, 1)))
      vertices.append(Vertex(position: z, color: C(tip, 1)))
    }
    let low = normalize(cross(a - b, sole - b))
    if dot(low, view) > 0 {
      triangle(b, a, sole, stone(low) * 0.72 + light, shadow + light)
    }
    let wall = normalize(cross(c - a, d - b))
    if dot(wall, view) > 0 {
      let dye = stone(wall)
      quad(a, b, c, d, C(dye * 0.63 + light, 1), C(dye + light * 0.38, 1))
      let vein = dye + V(0.29, 0.143, 0.046) + light
      let x = a + (d - a) * (0.24 + 0.092 * rock.grain)
      let y = b + (c - b) * 0.41
      let elbow = (x + y) * 0.5 + (d - a) * 0.105
      let edge = elbow + (d - a) * 0.082
      triangle(a, x, elbow, dye * 0.47 + light, dye * 0.84)
      quad(x, elbow, edge, x + (d - a) * 0.13, C(dye * 0.47, 1), C(vein, 1))
      triangle(elbow, edge, y, vein, dye)
      let seam = c + (d - c) * (0.34 + 0.29 * rock.grain)
      triangle(c, seam, y, dye * 1.25, dye * 0.71 + light)
      triangle(seam, seam + (d - c) * 0.055, edge, shadow, vein)
    }
    let top = normalize(cross(c - d, crown - d))
    if dot(top, view) > 0 {
      let dye = stone(top) + V(0.093, 0.061, 0.029)
      let ledge = d + (c - d) * 0.31 + (crown - d) * (0.32 + 0.16 * rock.grain)
      triangle(d, c, ledge, dye + light * 0.34, dye * 0.87)
      triangle(ledge, c, crown, dye * 1.15, dye * 1.32)
      triangle(d, ledge, crown, dye * 0.81, dye)
      triangle(d, c, d + (c - d) * 0.4 + (crown - d) * 0.054, dye * 1.49, dye)
    }
    guard rock.split else { return }
    for (x, y, sign) in [(a, d, Float(1)), (b, c, -1)] {
      let n = normalize(cross(x - sole, crown - sole)) * sign
      if dot(n, view) > 0 {
        let fresh = stone(n) * 1.12 + V(0.092, 0.053, 0.021)
        let seam = (sole + crown + x) / 3
        triangle(x, sole, seam, fresh * 0.52, fresh + light)
        triangle(sole, crown, seam, fresh * 0.81 + light, fresh * 0.59)
        triangle(crown, y, seam, fresh * 1.23, fresh + light)
        triangle(x, y, seam, fresh, fresh * 0.57 + light)
        triangle(x, seam, x + (y - x) * 0.11, fresh + light, fresh * 1.83 + light)
      }
    }
  }

  private mutating func shale(
    _ shards: inout [Shale], at p: V, axis: V, radius: Float, spin: Float, seed: Float,
    splitTime: Float = -5
  ) {
    guard radius > 0.004 else { return }
    let up = V(0, 1, 0)
    let left = cross(up, axis)
    let turn = simd_quatf(angle: spin, axis: normalize(left + axis * (0.43 * sin(seed))))
    let crown = turn.act((up * 0.92 + axis * 0.23 - left * 0.11) * radius)
    let sole = turn.act(-up * (radius * 0.79))
    var rim = [(V, V)]()
    rim.reserveCapacity(6)
    var low = min(sole.y, crown.y)
    for i in 0..<6 {
      let k = Float(i)
      let grain = sin(k * 2.51 + seed)
      let a = k * (.pi / 3) + seed + 0.146 * grain
      let out = (axis * cos(a) + left * sin(a)) * (1 + 0.152 * cos(k * 4.9 + seed))
      let foot = turn.act((out + up * (-0.27 + 0.173 * grain)) * radius)
      let head = turn.act((out * (0.79 + 0.12 * grain) + up * (0.44 + 0.21 * grain)) * radius)
      rim.append((foot, head))
      low = min(low, foot.y, head.y)
    }
    let broken = splitTime > 0
    let ground = 0.021 - low
    let center = V(p.x, ground + p.y, p.z)
    if !broken {
      talusShadow(center, axis, radius * 1.83, 0.81 / (1 + 2.3 * (center.y - ground)))
    }
    let heat = smooth(splitTime, -4, 0) * (1 - smooth(splitTime, 0, 6))
    for i in 0..<6 {
      let (a, d) = rim[i]
      let (b, c) = rim[(i + 1) % 6]
      let k = Float(i)
      let grain = sin(k * 2.51 + seed)
      if !broken {
        shards.append(
          Shale(
            sole: center + sole, a: center + a, b: center + b, c: center + c,
            d: center + d, crown: center + crown, grain: grain,
            heat: heat, split: false))
        continue
      }

      // Stagger the landings. Match the fall to each wedge's rotated
      // support point, then spend the last of its spin on a short bounce.
      let ray = normalize(V(a.x + b.x, 0, a.z + b.z))
      let pivot = (a + b + c + d + sole + crown) / 6
      let life = 13 + 2.5 * grain
      let fly = min(splitTime, life)
      let bounce = min(5, splitTime - fly)
      let travel = fly + 0.41 * bounce * (1 - 0.10 * bounce)
      let size = (1 - 0.29 * smooth(splitTime, 1, 9)) * (1 - smooth(splitTime, life + 3, life + 12))
      guard size > 0.012 else { continue }
      let tumble = normalize(cross(up, ray) + up * (0.65 * grain))
      let roll = simd_quatf(angle: (0.21 + 0.13 * grain) * travel, axis: tumble)
      func offset(_ v: V) -> V { roll.act(v - pivot) * size }
      let bottom = min(
        offset(a).y, offset(b).y, offset(c).y, offset(d).y,
        offset(sole).y, offset(crown).y)
      let floor = 0.021 - bottom
      let velocity = ray * (0.059 + 0.016 * cos(4.1 * k)) + axis * 0.021
      var body = center + pivot + velocity * travel
      let u = fly / life
      body.y += (floor - body.y) * u * u + fly * (0.044 + 0.019 * grain) * (1 - u)
      body.y += 0.108 * skipArc(bounce, 0, 5)
      talusShadow(body, ray, radius * size, 0.77 / (1 + 3 * (body.y - floor)))
      shards.append(
        Shale(
          sole: body + offset(sole), a: body + offset(a), b: body + offset(b),
          c: body + offset(c), d: body + offset(d), crown: body + offset(crown),
          grain: grain, heat: heat, split: true))
    }
  }
}

extension BattleInk {
  // Plough up a pair of banks. Each clod starts at its own point along
  // the cut and turns a lip of green turf out over the exposed clay.
  private mutating func screeCut(
    _ base: V, _ ray: V, _ length: Float, _ t: Float, _ span: Float, _ force: Float, _ view: V
  ) {
    guard force > 0.01, t > 0, t < span + 20 else { return }
    let up = V(0, 1, 0)
    let side = cross(up, ray)
    let count = max(3, Int(length * 7))
    for i in 0..<count {
      let k = Float(i) / Float(count)
      let local = t - k * span
      let open = smooth(local, 0, 3) * (1 - smooth(local, 7, 20)) * force
      guard open > 0.004 else { continue }
      let rise = (0.036 + 0.105 * skipArc(local, 0, 10)) * open
      let heel = base + ray * (k * length) + side * (0.037 * sin(k * 31)) + up * 0.014
      let toe = heel + ray * (length * 1.24 / Float(count))
      let clay = C(0.14, 0.049, 0.019, open)
      for sign: Float in [-1, 1] {
        let out = side * sign
        let width = out * ((0.107 + 0.042 * cos(k * 37 + sign)) * open)
        let lip = width * 0.69 + up * rise
        let peak = heel + lip + ray * 0.041
        let tip = toe + lip * 0.67
        quad(heel, toe, tip, peak, clay, C(0.57, 0.24, 0.066, open))
        quad(
          heel + width, toe + width, tip, peak,
          C(0.081, 0.19, 0.016, open), C(0.61, 0.73, 0.087, open))
        let hop = skipArc(local, 0, 13)
        let v = ray * (0.39 + 0.17 * cos(47 * k)) + out * 0.23
        let at = heel + v * (min(1, local / 13) * force) + up * (0.34 * hop * force)
        grit(at, out, local * 0.37 + k * 29, 0.069 * hop * force, V(0.65, 0.34, 0.112), view)
      }
    }
  }

  private mutating func rockSlide(
    _ beat: BattleBeat, _ start: V, _ mark: V, _ axis: V, _ far: V, _ view: V
  ) {
    let h = beat.impact
    let t = beat.performanceAge + max(0, h)
    let hit = h - slideStrike
    let up = V(0, 1, 0)
    let stomp = t - 46
    let hold = (1 - smooth(beat.age, 225, 263)) * (1 - smooth(h, 1, 18))
    let toe = start + axis * 0.47
    let run = distance(toe, mark) - 0.54
    let front = toe + axis * (run * min(1, max(0, stomp / 21)))
    let pressure = skipArc(stomp, 0, 25) * hold
    let slide = smooth(t, 62, 84) * (1 - smooth(t, 212, 248)) * hold
    let shock = smooth(hit, 0, 4) * (1 - smooth(hit, 5, 22))
    let wave = mark + axis * (1.35 * smooth(hit, 1, 21))
    bend(
      axis, C(front, 0.73 * pressure), C(mark + far * 0.54, 0.26 * slide),
      C(wave, 0.92 * shock))
    let tint = C(0.87, 0.35, 0.064, 1)
    let brow = mark - axis * (beat.side > 0 ? 0.53 : 0.22) + up * (beat.side > 0 ? 0.85 : 1.23)
    if hit >= 0 {
      let blow = normalize(axis * 0.47 - up)
      illuminate(Impact(source: C(brow, hit + 1), impulse: C(blow, 1.07), tint: tint))
    } else {
      illuminate(Impact(tint: tint))
    }
    screeCut(toe, axis, run, stomp, 21, hold, view)

    // The stream runs diagonally across the fight. Leave the middle
    // lane open for the face and for the much heavier finishing rock.
    var shards = [Shale]()
    shards.reserveCapacity(42)
    for i in 0..<24 {
      let k = Float(i)
      let back = i.isMultiple(of: 2)
      let sign: Float = back ? 1 : -1
      let land = 70 + 7 * k + 2.6 * sin(k * 4.3)
      let dt = t - land
      guard dt > -22, dt < 27 else { continue }
      // Once the brow stone drops, stop feeding the flanks. Keep the stones
      // already visible falling and rolling on their original clock.
      let entry = beat.performanceAge - land
      let stone = hold * smooth(entry, -22, -15) * (1 - smooth(dt, 13, 27))
      guard stone > 0 else { continue }
      let seed = k * 2.41 + 1.27
      let r = (back ? 0.29 : 0.20) + 0.069 * cos(seed * 3.4)
      let out = normalize(axis + far * (0.63 * sign))
      let foot = mark + far * (sign * (0.71 + 0.12 * sin(seed)))
      let base = foot + axis * (0.71 * cos(k * 1.41 + 1.8) - 0.23)
      let drop = max(0, -dt)
      let runout = min(16, max(0, dt))
      let roll = runout * (1 - 0.03125 * runout)
      let travel = out * (0.065 * roll) - axis * (0.041 * drop)
      var pos = base + travel
      pos.y = drop * (0.197 - 0.0043 * drop)
      pos.y += 0.24 * skipArc(dt, 0, 10) + 0.043 * skipArc(dt, 10, 5)
      let spin = seed + 0.11 * (roll - drop)
      shale(&shards, at: pos, axis: out, radius: r * stone, spin: spin, seed: seed)
      screeCut(base, out, 0.47, dt, 6, (back ? 0.83 : 0.63) * hold, view)

      // A shower of chips peels off the uphill edge. Small stones lose
      // more speed on the way down and pepper the skid after the rock.
      for j in 0..<6 {
        let f = Float(j)
        let phase = 2.4 * f + seed
        let lag = dt - 1.26 * f
        let fall = max(0, -lag)
        let lift = skipArc(lag, 0, 9 + 3 * cos(phase))
        let fade = smooth(entry - 1.26 * f, -18, -11) * (1 - smooth(lag, 4, 13))
        let size = (0.056 + 0.026 * cos(phase * 3.1)) * fade * hold
        guard size > 0.001 else { continue }
        let ray = axis * cos(phase) + far * sin(phase)
        let delta = ray * (r + 0.17 + 0.013 * min(13, max(0, lag)))
        let alt = fall * (0.18 - 0.004 * fall) + lift * 0.21 + size * 1.27
        let chip = base + delta + axis * (0.043 * lag) + up * alt
        grit(chip, ray, spin + 0.22 * lag + phase, size, V(0.51, 0.265, 0.106), view)
      }
    }

    if h >= 0 {
      let drop = max(0, -hit)
      var p = brow - axis * (0.103 * drop)
      p.y = brow.y - 0.021 + drop * (0.32 - 0.019 * drop)
      shale(
        &shards, at: p, axis: axis, radius: 0.445 * smooth(h, 0, 1.7),
        spin: -0.19 * drop, seed: 0.24, splitTime: hit)
      for sign: Float in [-1, 1] {
        let ray = normalize(axis * 0.4 + far * sign)
        screeCut(mark, ray, 1.07, hit - 1, 8, 1, view)
      }
      // Small splinters get ahead of the six large pieces. The darker
      // basalt on the back of each chip reappears as the seam cools.
      for i in 0..<25 {
        let k = Float(i)
        let u = (hit - 0.44 * Float(i % 4)) / (13 + 3.2 * cos(2 * k))
        guard u > 0, u < 1 else { continue }
        let ray = axis * cos(2.4 * k) + far * sin(2.4 * k)
        let speed = u * (1.8 - 0.8 * u)
        let point = brow + ray * ((0.89 + 0.42 * sin(k * 7)) * speed)
        let arc = u * (1 - u) * (1.15 + 1.06 * sin(3.4 * k))
        let at = point + up * (arc - (brow.y - 0.06) * u * u)
        let chip = V(0.51, 0.27, 0.13) + V(0.82, 0.64, 0.29) * (1 - smooth(u, 0.12, 0.52))
        grit(at, ray, k + u * 10, 0.077 * (1 - u * u), chip, view)
      }
    }

    // Ink only reads scene depth. Paint the exposed shells back to front.
    shards.sort { dot($0.center - $1.center, view) < 0 }
    for shard in shards { shaleFaces(shard, view) }
  }
}

extension BattleInk {
  // A crescent sweeps up from the caster, banks high across the back of
  // the field, then scours the near turf on its return. The seven trains
  // of sand are ten ticks apart, as in the cartridge weather cue.
  private struct Dune {
    let center, axis, far: V
    let lane, age: Float

    struct Section {
      let foot, ridge, crest, lip, normal, streak: V
      let density, sun: Float
    }

    func section(_ f: Float) -> Section {
      let up = V(0, 1, 0)
      let u = (age - 22 * (1 - f)) / 88
      let a = 7.18 * u - 0.78 + 0.17 * sin(lane * 3.7)
      let x = -cos(a)
      let z = sin(a)
      let loft = smooth(z, -0.54, 0.93)
      let fill = smooth(u, 0, 0.17) * (1 - smooth(u, 0.73, 1))
      let width = 4 * f * (1 - f)
      let mass = fill * width * (0.74 + 0.49 * f)
      let radial = normalize(axis * (0.65 * x) + far * z)
      let ripple = sin(9.7 * f + 3.4 * lane - age * 0.22)
      let scallop = 0.092 * ripple + 0.053 * sin(23 * f + 8 * lane + age * 0.15)
      let reach = 1.64 + 0.23 * sin(2.3 * lane) + 0.17 * fill
      let sweep = 0.79 + 0.22 * cos(lane * 4.37) + 0.32 * fill
      let track = center + axis * (reach * x) + far * (sweep * z) + radial * (scallop * 0.53)
      let lift = 0.47 + 0.41 * cos(2.13 * lane + 0.36)
      let h = mass * (0.18 + 0.16 * lift + loft * (0.42 + 0.78 * lift) + scallop)
      let bank = radial * mass * (0.13 + 0.13 * loft)
      let foot = track + up * 0.018
      let lip = foot + up * h + bank * 0.38 + axis * (0.23 * h)
      let ridge = foot + bank + up * (h * 0.54) + axis * (0.082 * h)
      let crest = lip + bank * 0.64 - up * (0.11 * h)
      let sun = 0.78 + 0.13 * dot(radial, V(0.67, 0, -0.74)) + 0.12 * ripple
      let streak = crest + (ridge - crest) * (0.25 + 0.15 * sin(12 * f + lane - age * 0.18))
      return Section(
        foot: foot, ridge: ridge, crest: crest, lip: lip, normal: radial,
        streak: streak, density: mass, sun: sun)
    }
  }

  private mutating func sandBank(_ dune: Dune, _ view: V) {
    let up = V(0, 1, 0)
    let lane = dune.lane
    let time = dune.age
    let clay = V(0.54, 0.21, 0.039)
    let honey = V(1, 0.58, 0.135)
    let quartz = V(1.18, 0.91, 0.42)
    var last = dune.section(0)
    for i in 1...28 {
      let f = Float(i) / 28
      let next = dune.section(f)
      let weight = (last.density + next.density) * 0.5
      defer { last = next }
      guard weight > 0.001 else { continue }
      let sun = (last.sun + next.sun) * 0.5
      let shade = C(clay * sun, 0.52 * weight)
      let face = C(honey * sun, 0.68 * weight)
      let edge = C(quartz * sun, 0.87 * weight)
      // Dry, fluted windward face and an overhanging sunlit lip. Leave
      // windows of clear air below the faster, higher sheets.
      let loft = lane.truncatingRemainder(dividingBy: 3) * 0.34
      let a = last.foot + (last.ridge - last.foot) * loft
      let b = next.foot + (next.ridge - next.foot) * loft
      quad(a, b, next.ridge, last.ridge, C(clay, 0.036 * weight), shade)
      quad(last.ridge, next.ridge, next.crest, last.crest, shade, face)
      quad(last.crest, next.crest, next.lip, last.lip, face, edge)
      let x = last.ridge - last.crest
      let y = next.ridge - next.crest
      quad(last.streak, next.streak, next.streak + y * 0.077, last.streak + x * 0.077, edge, shade)
      if loft == 0 {
        let foot = C(0.28, 0.092, 0.018, weight * 0.43)
        let w = 0.23 * weight
        quad(
          last.foot, next.foot, next.foot + next.normal * w, last.foot + last.normal * w,
          foot, C(honey, 0))
      }

      // The upper grains spill out of the roll. The tangential kick
      // carries the lightest quartz well past the lip.
      let k = Float(i) * 3.87 + lane * 11
      let u = (time * 0.069 + 0.5 + 0.5 * sin(k)).truncatingRemainder(dividingBy: 1)
      let flight = 4 * u * (1 - u)
      let handed = dot(cross(up, dune.axis), dune.far)
      let ray = normalize(next.normal * 0.34 - cross(up, next.normal) * handed)
      let point = next.lip + ray * (u * (0.23 + 0.18 * sin(k * 3)))
      let pos = point + up * (flight * (0.16 + 0.12 * sin(k)) * weight)
      let size = (0.04 + 0.015 * cos(k * 2)) * weight * flight
      grit(pos, ray, u * 7 + k, size, i.isMultiple(of: 3) ? quartz : honey, view)
      let chip = next.streak + next.normal * (0.11 * sin(k * 3.2)) + y * (0.69 * sin(k))
      grit(chip, ray, k - time * 0.32, 0.031 * weight, i.isMultiple(of: 2) ? clay : quartz, view)
    }
  }

  // Wind shears three tongues off the bank. Roll the tips under as they
  // pass the defender, combing the same strip of grass as the gust.
  private mutating func sandSpindrift(
    _ front: C, _ axis: V, _ far: V, _ view: V, _ age: Float
  ) {
    guard front.w > 0 else { return }
    let up = V(0, 1, 0)
    let origin = V(front.x, front.y, front.z)
    for j in 0..<3 {
      let lane = Float(j - 1)
      let phase = lane * 2.37 + age * 0.16
      let bank = far * (lane * 0.47 + 0.12 * sin(phase))
      let lift = 0.38 + 0.23 * lane + 0.078 * cos(phase)
      var prior = origin + bank - axis * 1.18
      var edge = prior
      var spine = prior
      for i in 1...17 {
        let f = Float(i) / 17
        let curl = f * f * 4.32
        let arc = 4 * f * (1 - f)
        let span = axis * (1.3 * f - 1.18 + 0.31 * sin(curl))
        let drift = far * (0.22 * sin(phase - 4 * f) * arc)
        let ridge = origin + bank + span + drift + up * (lift * (1 - cos(curl)) * front.w)
        let flare = (up * cos(curl) - axis * sin(curl) + far * 0.64) * (0.096 * arc * front.w)
        let lower = ridge - flare
        let fold = ridge + far * (0.041 * arc * front.w)
        let strength = arc * front.w
        let dark = C(0.47, 0.18, 0.036, 0.43 * strength)
        let lit = C(1, 0.79, 0.32, strength)
        quad(edge, lower, fold, spine, dark, lit)
        quad(spine, fold, ridge, prior, lit, C(1, 0.54, 0.13, 0.41 * strength))
        let seed = Float(i * 23 + j * 17)
        let scatter = up * (0.107 * sin(seed + phase)) + far * (0.19 * cos(seed))
        let at = ridge + scatter * arc
        grit(at, axis, seed + phase, 0.041 * strength, V(1, 0.68, 0.23), view)
        prior = ridge
        edge = lower
        spine = fold
      }
    }
  }

  // A desert encounter opens in wind that is already passing across
  // the field. Keep it below the nameplates. The larger dunes and
  // heavy gusts belong to an actual Sandstorm attack.
  mutating func openingSand(_ tick: UInt8, _ eye: V) {
    guard (1...157).contains(tick) else { return }
    let t = Float(tick - 1)
    let up = V(0, 1, 0)
    let axis = normalize(V(1, 0, -0.28))
    let lateral = cross(up, axis)
    let center = V(10, 0.064, 15)
    let view = normalize(eye - center)
    let strength = smooth(t, 0, 28) * (1 - smooth(t, 129, 156))
    guard strength > 0 else { return }
    illuminate(Impact(tint: C(0.70, 0.39, 0.13, 0.54 * strength)))
    func wisp(_ start: Float, _ bank: Float, _ pressure: Float) -> C {
      let u = min(1, max(0, (t - start) / 58))
      let shear = 0.24 * sin(4.5 * u + bank)
      let p = center + axis * (6.9 * u - 2.96) + lateral * (bank + shear)
      return C(p, strength * pressure * 4 * u * (1 - u))
    }
    let far = wisp(0, 1.08, 0.42)
    let front = wisp(38, -0.9, 0.39)
    let last = wisp(92, 0.12, 0.28)
    bend(axis, far, front, last)
    for gust in [far, front, last] { sandSpindrift(gust, axis, lateral, view, t) }

    // Distinct high, sunlit grains and lower chips bouncing through
    // the grass. Phase comes from the live scroll task on every draw.
    for i in 0..<82 {
      let seed = Float(i)
      let speed = 0.016 + 0.004 * sin(3.2 * seed)
      let u = (t * speed + seed * 0.618).truncatingRemainder(dividingBy: 1)
      let span = sin(seed * 4.43) * 2.6 + 0.22 * cos(seed + 6 * u)
      let bounce = skipArc(u, 0, 0.57) + 0.38 * skipArc(u, 0.57, 0.43)
      let low = i.isMultiple(of: 3)
      let height = low ? 0.27 * bounce : (0.68 + 0.47 * sin(seed * 2.1)) * 4 * u * (1 - u)
      let p = center + axis * (6.5 * u - 3.25) + lateral * span + up * height
      let radius =
        (low ? Float(0.032) : 0.019) * strength * smooth(u, 0, 0.12) * (1 - smooth(u, 0.86, 1))
      let tint = low ? V(0.62, 0.34, 0.10) : V(0.99, 0.72, 0.31)
      grit(p, axis, seed + 11 * u, radius, tint, view)
    }
  }

  private mutating func sandstorm(_ t: Float, _ start: V, _ mark: V, _ axis: V, _ far: V, _ view: V)
  {
    guard t > 24 else { return }
    let up = V(0, 1, 0)
    let center = (start + mark) * 0.5
    let amber = C(0.72, 0.39, 0.082, 1)
    illuminate(Impact(tint: amber))
    // Saltating gravel under the high crosswind. Each front arrives
    // under the guarding foot on the corresponding change of balance.
    func gust(_ arrival: Float, _ strength: Float) -> C {
      let u = min(1, max(0, (t - arrival + 37) / 53))
      let travel = (mark - start) * (u * 53 / 37)
      let y = 0.09 + 0.20 * skipArc(u, 0, 1)
      return C(start + travel + up * y, strength * 4 * u * (1 - u))
    }
    let one = gust(92, 0.57)
    let two = gust(113, 0.73)
    let three = gust(137, 0.46)
    bend(axis, one, two, three)
    for i in 0..<7 {
      let lane = Float(i)
      let age = t - 24 - lane * 10
      guard age > 0, age < 110 else { continue }
      sandBank(Dune(center: center, axis: axis, far: far, lane: lane, age: age), view)
    }
    for front in [one, two, three] {
      sandSpindrift(front, axis, far, view, t)
    }

    // Break the orbit with a fast stream through the middle. Pebbles
    // skip twice, fine sand sails across the eyes and falls out downwind.
    for i in 0..<164 {
      let k = Float(i)
      let startTick = 31 + Float((i * 47) % 121)
      let fine = i % 3 != 0
      let span = 39 + 12 * cos(3.76 * k)
      let u = (t - startTick) / span
      guard u > 0, u < 1 else { continue }
      let lane = sin(k * 6.77)
      let arc = 4 * u * (1 - u)
      let skip = skipArc(u, 0, 0.66) + 0.23 * skipArc(u, 0.66, 0.34)
      let height = fine ? arc * (0.69 + 0.58 * cos(2.7 * k)) : skip * 0.26
      let reach = (fine ? 4.08 : 3.53) * u - 0.56 + 0.24 * cos(k)
      let sway = lane * (0.43 + 0.54 * u) + 0.22 * arc * sin(7 * u + k)
      let fade = smooth(u, 0, 0.09) * (1 - smooth(u, 0.83, 1))
      let r = (fine ? 0.026 : 0.043) * (0.84 + 0.28 * sin(k * 3.56)) * fade
      let p = start + axis * reach + far * sway + up * (0.01 + 1.2 * r + height)
      let sun = V(1, 0.71, 0.26) + V(0.26, 0.28, 0.23) * sin(k * 1.74)
      if !fine { talusShadow(p, axis, r * 2.4, 0.49 * (1 - skip)) }
      grit(p, axis, u * 13 + k, r, fine ? sun : V(0.69, 0.37, 0.093), view)
    }
  }
}
