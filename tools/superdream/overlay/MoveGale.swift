import simd

// With no HP write the ordinary attack retires at age 264. Ease back to
// the mark without firing an impact. A confirmed hit freezes this clock.
private func galeHold(_ age: Float) -> Float { 1 - smooth(age, 225, 263) }

// A peck hangs just out of reach until the HP write releases the dive.
// Sample the very same path backwards for the wake of the bill.
private struct PeckFlight {
  let reach, drift, lift, yaw, tilt, bank, tuck, bill: Float

  init(_ t: Float, _ h: Float) {
    let clock = MoveTimeline(age: t, hit: h)
    let sight = clock.envelope(.announce, 3, 11, 13, 24)
    let load = clock.envelope(.announce, 12, 29, 32, 44)
    let hold = galeHold(t)
    let climb = smooth(t, 31, 64) * hold
    let bankIn = clock.envelope(.announce, 30, 52, 55, 79)
    let aim = smooth(t, 53, 79) * hold
    let wait = sin((t - 79) * 0.14) * aim
    let dive = smooth(h, 0, 4)
    let poised = 1 - dive
    let bound = min(1, max(0, (h - 6) / 21))
    let arc = 4 * bound * (1 - bound)
    let plant = clock.envelope(.hit, 24, 28, 29, 37)
    let drive = dive * (1 - smooth(h, 5, 27))
    let snap = dive * (1 - smooth(h, 6, 13))
    reach = (0.77 * climb + 0.17 * aim - 0.105 * load) * poised + 1.3 * drive
    drift = 0.21 * bankIn * poised - 0.116 * arc
    let vault = 1.12 * dive * (1 - climb) + 0.48 * hold * (1 - hold)
    // Pivot on the front toes through the tuck and on landing.
    let pivot = 0.047 * sight + 0.067 * load
    let height = 0.66 * climb - 0.108 * aim + 0.029 * wait + vault + pivot
    lift = height * poised + 0.32 * drive + 0.34 * arc + 0.04 * plant
    yaw = (0.20 * sight - 0.25 * load + 0.20 * bankIn) * poised - 0.28 * arc
    tilt =
      (0.12 * sight + 0.16 * load - 0.21 * bankIn + 0.08 * aim) * poised
      + 0.35 * snap - 0.23 * arc + 0.108 * plant
    bank = -0.28 * bankIn * poised + 0.24 * arc
    tuck = 0.22 * load * poised + 0.20 * plant
    bill = (smooth(t, 40, 63) * hold * poised + dive) * (1 - smooth(h, 5, 11))
  }
}

extension BattleBeat {
  // An early result can arrive before takeoff. Borrow up to seven ticks
  // from the return hop so the approach always crosses the gap in flight.
  fileprivate var peckContact: Float {
    4 + (7 * (1 - smooth(age, 26, 73) * galeHold(age))).rounded()
  }
  fileprivate var peckClock: MoveTimeline {
    let t = impact
    let touch = peckContact
    let dive = t * 4 / touch
    let recovery = t - (touch - 4) * (1 - smooth(t, touch + 2, 37))
    return MoveTimeline(age: age, hit: t < touch ? dive : recovery)
  }

  func poseGale(_ p: inout Pose, forward: V2, casting: Bool) -> Bool {
    let h = impact
    let flank = V2(forward.y, -forward.x)
    switch move.rawValue {
    case "aeroblast":
      poseAeroblast(&p, forward, flank, casting)
    case "gust":
      if casting {
        // A deep scoop, then a shorter correcting downstroke. Follow the
        // second stroke into the clearing and hover against the backwash.
        let t = age + max(0, h)
        let rest = 1 - smooth(h, 0, 25)
        let load = timeline.envelope(.announce, 4, 24, 26, 40) * rest
        let rise = smooth(t, 24, 47) * (1 - smooth(t, 77, 110)) * rest
        let sweep = smooth(t, 45, 59) * (1 - smooth(t, 61, 79)) * rest
        let flick = smooth(t, 75, 87) * (1 - smooth(t, 90, 107)) * rest
        let press = smooth(t, 74, 108) * (1 - smooth(h, 7, 32)) * galeHold(age)
        let hover = press * sin((t - 87) * 0.17)
        let land = timeline.envelope(.hit, 25, 31, 32, 37) * smooth(age, 48, 87)
        let scalar9: Float = 0.18 * sweep - 0.14 * rise + 0.09 * flick + 0.39 * press
        p.position += forward * scalar9
        p.tilt = 0.14 * load - 0.18 * rise + 0.48 * sweep + 0.29 * flick + 0.11 * press
        p.yaw += 0.26 * rise - 0.45 * sweep - 0.21 * flick + 0.06 * hover
        p.lift = 0.41 * rise - 0.18 * sweep + 0.043 * flick + 0.087 * press + 0.023 * hover
        p.action.x = 0.18 * load + 0.12 * sweep + 0.11 * land
        p.action.z = 0.13 * rise - 0.21 * sweep - 0.11 * flick
      } else if h >= 0 {
        let toss = min(1, max(0, (h - 1) / 21))
        let arc = 4 * toss * (1 - toss)
        let shove = toss * (2 - toss) - smooth(h, 22, 36)
        let brace = timeline.envelope(.hit, 0, 3, 4, 9)
        let plant = timeline.envelope(.hit, 18, 23, 24, 33)
        let hop = timeline.envelope(.hit, 24, 29, 29, 36)
        p.position -= forward * (0.39 * shove)
        p.position += flank * (0.14 * arc - 0.07 * hop)
        p.lift = 0.35 * arc + 0.086 * hop + 0.05 * plant
        p.tilt = 0.12 * brace - 0.29 * arc + 0.12 * plant
        p.yaw += 0.55 * arc - 0.15 * hop
        p.action.z = 0.30 * arc
        p.action.x = 0.18 * brace + 0.23 * plant
        p.flash = 0.27 * brace
      }
    case "peck":
      let clock = peckClock
      let h = clock.hit
      if casting {
        let flight = PeckFlight(age, h)
        p.position += forward * flight.reach + flank * flight.drift
        p.lift = flight.lift
        p.yaw += flight.yaw
        p.tilt = flight.tilt
        p.action.x = flight.tuck
        p.action.z = flight.bank
      } else if h >= 4 {
        // The near shoulder folds first. The feet catch up on the skip.
        let jab = clock.envelope(.hit, 4, 7, 8, 15)
        let skip = min(1, max(0, (h - 6) / 10))
        let arc = 4 * skip * (1 - skip)
        let step = skip * (2 - skip) - smooth(h, 18, 34)
        let plant = clock.envelope(.hit, 13, 17, 18, 26)
        let hop = clock.envelope(.hit, 19, 25, 25, 34)
        p.position -= forward * (0.09 * jab + 0.36 * step)
        p.position -= flank * (0.11 * step)
        p.lift = 0.145 * arc + 0.075 * hop + 0.073 * jab + 0.05 * plant
        p.tilt = -0.24 * jab - 0.14 * arc + 0.12 * plant
        p.yaw += -0.31 * jab - 0.14 * step + 0.11 * hop
        p.action.x = 0.26 * jab + 0.17 * plant
        p.action.z = -0.21 * arc
        p.flash = 0.35 * jab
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
  mutating func drawGale(
    _ beat: BattleBeat, root: V, target: V, view: V, right: V, vertical: V, axis: V
  ) -> Bool {
    let gust = beat.move.rawValue == "gust"
    guard gust || beat.move.rawValue == "peck" else { return false }
    let h = beat.impact
    guard !beat.missed, h < 37 else { return true }
    let up = V(0, 1, 0)
    let side = cross(up, axis)

    // BattleInk supplies the live, tilted chest. Undo just our recoil to
    // keep the light and the foot of the vortex on the original hit plane.
    var chest = target
    if h > 0 {
      var delta = Pose(position: .zero, yaw: 0)
      _ = beat.poseGale(&delta, forward: V2(-axis.x, -axis.z), casting: false)
      let facing = axis * cos(delta.yaw) + side * sin(delta.yaw)
      chest -= V(delta.position.x, delta.lift, delta.position.y)
      chest += (facing * sin(delta.tilt) + up * (1 - cos(delta.tilt))) * 0.52
    }
    if gust {
      drawWhirlwind(beat, root, chest, axis, side)
    } else {
      drawBill(beat, root, chest, axis, side, view)
    }
    return true
  }

  // The lip of each sail is a sharp, folded edge. Its darker underside
  // stays legible against the sunlit grass even when the rim turns away.
  private mutating func windSail(
    _ power: Float, _ path: (Float) -> (V, V)
  ) {
    guard power > 0 else { return }
    let jade = C(0.015, 0.19, 0.29, 0.59 * power)
    let pearl = C(0.49, 1, 0.87, 0.67 * power)
    var points = [V]()
    var widths = [V]()
    points.reserveCapacity(29)
    widths.reserveCapacity(29)
    for i in 0...28 {
      let f = Float(i) / 28
      let (lip, fold) = path(f)
      let w = fold * (4 * f * (1 - f) * (0.42 + f))
      if let a = points.last, let b = widths.last {
        quad(a - b, lip - w, lip, a, jade, pearl)
      }
      points.append(lip)
      widths.append(w)
    }
    strip(points, widths, C(0.12, 0.78, 0.82, 0.87 * power), 1)
  }

  private mutating func drawWhirlwind(
    _ beat: BattleBeat, _ root: V, _ chest: V, _ axis: V, _ side: V
  ) {
    let h = beat.impact
    let t = beat.age + max(0, h)
    let up = V(0, 1, 0)
    let release = smooth(h, 0, 12)
    let hold = galeHold(beat.age)
    let air = smooth(t, 43, 65) * (1 - smooth(h, 8, 30)) * hold
    let approach = smooth(t, 51, 128)
    let travel = approach + (1 - approach) * smooth(h, 0, 9)
    let spin = (t - 46) * 0.147 + release * 1.3
    let stroke = 1 - smooth(h, 0, 9)
    let feet = V(root.x, 0, root.z)
    let mark = V(chest.x, 0, chest.z)
    let tint = C(0.13, 0.77, 0.71, 1)
    let start = feet + axis * 0.36
    let end = mark - axis * 0.85
    let center = start + (end - start) * travel + axis * (0.96 * release)
    let lean = 0.27 - 0.18 * travel + 0.16 * release
    let crest = center + up * (0.23 + 0.24 * travel) + axis * 0.26
    let fade = (1 - smooth(h, 9, 33)) * hold
    let wake = smooth(t, 64, 104) * (1 - smooth(h, 0, 15)) * hold
    let surge = smooth(h, 0, 22)
    let lift = beat.timeline.envelope(.hit, 1, 7, 9, 28)
    let a = C(crest, 0.68 * air)
    let b = C(crest - axis * 0.57 - up * 0.18, 0.36 * wake)
    let c = C(mark + axis * (1.35 * surge) + up * 0.14, 0.78 * lift)
    bend(axis, a, b, c)
    if h >= 0 {
      let strike = chest - axis * 0.39
      illuminate(
        Impact(source: C(strike, h + 1), impulse: C(normalize(axis + up * 0.57), 0.81), tint: tint))
    } else {
      illuminate(Impact(tint: tint))
    }

    // The foot splits around the defender's ankles. Both halves curl
    // upward behind the shoulders as the defender leaves the ground.
    for sign: Float in [-1, 1] {
      let u = smooth(h, 0, 19 + 2 * sign)
      guard u > 0, u < 1 else { continue }
      windSail(0.83 * sin(.pi * u)) { f in
        let angle = (0.69 * u + 0.47 * f) * .pi
        let radial = side * (sign * sin(angle)) - axis * cos(angle)
        let height = 0.11 + (0.14 + 0.73 * u) * f
        let lip = mark + axis * (0.49 * u) + radial * (0.41 + 0.37 * u) + up * height
        return (lip, (up - radial * 0.54) * 0.066)
      }
    }

    // Air scooped off both wings curls forward and down to meet at the
    // grass. The second stroke feeds a smaller pair into the running eddy.
    for j in 0...1 {
      let k = Float(j)
      let u = smooth(t, 26 + 40 * k, 68 + 34 * k)
      guard u > 0, u < 1 else { continue }
      let power = sin(.pi * u) * (1 - 0.38 * k) * stroke
      for sign: Float in [-1, 1] {
        windSail(power) { f in
          let turn = (0.62 * u + 0.38 * f) * .pi
          let reach = 0.37 + 0.72 * sin(turn) - 0.15 * k
          let span = side * (sign * reach)
          let y = (root.y + 0.87) * (1 - 0.81 * u) + 0.18 * sin(turn) + 0.064
          let lip = feet + span + axis * (0.23 - 0.82 * cos(turn)) + up * (y - 0.19 * f)
          return (lip, (span + axis * 0.81 + up * 0.58) * 0.078)
        }
      }
    }

    // The column narrows at the turf. On contact the bottom unwinds
    // first, the crown shears off and the whole roll pitches downrange.
    for i in 0..<3 {
      let k = Float(i)
      let open = smooth(t, 45 + 9 * k, 74 + 11 * k)
      let tear = smooth(h, 2 * k, 20 + 4 * k)
      let power = open * (1 - tear) * hold
      windSail(power) { f in
        let angle = spin + k * 1.79 + (f - 1) * (5.44 - tear * 2.3)
        let radial = axis * cos(angle) - side * sin(angle)
        let height = (0.26 * k + 0.29 * f) * (0.81 + 0.49 * travel + 0.31 * tear)
        let r = 0.15 + 0.43 * height + 0.065 * sin(.pi * f) + 0.27 * tear
        let slope = up + axis * lean + side * (0.14 * sin(spin * 0.54 + k * 0.54))
        let lip = center + slope * height + radial * (r * (0.47 + 0.53 * open)) + up * 0.13
        return (lip, (up + radial * 0.63) * (0.078 + 0.037 * height))
      }
    }

    // Lift torn blades out of the moving footprint, then throw them
    // tangent to the roll. Different masses complete different turns.
    guard fade > 0 else { return }
    let unwind = 5 * (1 - exp(-max(0, h) / 5))
    for i in 0..<24 {
      let k = Float(i)
      let life = 36 + 11 * cos(k * 3.1)
      let elapsed = beat.age + unwind - 48 - k * 1.83
      guard elapsed > 0 else { continue }
      let u = (elapsed / life).truncatingRemainder(dividingBy: 1)
      let angle = k * 2.4 + u * 5.6
      let out = axis * cos(angle) - side * sin(angle)
      let tangent = cross(out, up)
      let r = 0.23 + 0.39 * u + 0.13 * sin(k)
      let height = 4 * u * (1 - u) * (0.73 + 0.51 * sin(7.1 * k))
      let flight = smooth(h, 0, 24 + 0.31 * k)
      let carry = (out * r + tangent * (0.69 * flight)) * (1 + 0.34 * flight)
      let y = height * (1 - flight) + 1.24 * flight * (1 - flight)
      let p = center + carry + axis * (y * lean) + up * (0.11 + y)
      let roll = u * 9 + k + 5.4 * flight
      let size = (0.082 + 0.036 * sin(k * 3.72)) * sin(.pi * u) * fade
      let span = (tangent * cos(roll) + up * sin(roll)) * size
      let edge = out * (0.37 * size)
      let rib = p + cross(out, span) * 0.23
      let glint = max(0, dot(tangent * sin(roll) - up * cos(roll), V(0.39, 0.83, -0.43)))
      let leaf = C(0.41 + 0.42 * glint, 0.81 + 0.17 * glint, 0.09, 1)
      quad(p - span, p + edge, p + span, rib, C(0.06, 0.26, 0.04, 1), leaf)
      quad(p - span, rib, p + span, p - edge, leaf, C(0.11, 0.48, 0.09, 1))
    }
  }

  private mutating func drawBill(
    _ beat: BattleBeat, _ root: V, _ chest: V, _ axis: V, _ side: V, _ view: V
  ) {
    let clock = beat.peckClock
    let h = clock.hit
    let up = V(0, 1, 0)
    let flight = PeckFlight(beat.age, h)
    let gold = C(1, 0.49, 0.095, 1)
    let strike = axis * cos(0.35) - up * sin(0.35)
    let point = chest - axis * 0.445 + up * 0.02
    let hit = beat.impact - beat.peckContact
    let snap = clock.envelope(.hit, 3, 4, 5, 13)
    let land = clock.envelope(.hit, 22, 27, 28, 37)
    let push = point + axis * (smooth(hit, 0, 17) * 0.92)
    bend(
      axis, C(root + axis * 0.36, 0.32 * flight.bill), C(push, 0.67 * snap),
      C(root - axis * 0.22, 0.43 * land))
    if hit >= 0 {
      illuminate(Impact(source: C(point, hit + 1), impulse: C(strike, 0.84), tint: gold))
    } else {
      illuminate(Impact(tint: gold))
    }

    // In the normalized binds the short and long beak tips are at
    // (y,z) = (.483,.294) and (.509,.648). Roll about local +Z before
    // pitch and yaw, as in the creature vertex pass.
    func socket(_ p: PeckFlight) -> (V, V, V) {
      let turn = simd_quatf(angle: p.yaw, axis: up) * simd_quatf(angle: p.tilt, axis: side)
      let crown = turn.act(up * cos(p.bank) - side * sin(p.bank))
      let base = root + axis * (p.reach - flight.reach) + side * (p.drift - flight.drift)
      return (base + up * (p.lift - flight.lift) + crown * 0.50, turn.act(axis), crown)
    }
    let (face, bill, crown) = socket(flight)
    let across = cross(crown, bill)
    let power = flight.bill
    if power > 0 {
      // Two swept facets close over the real beak. The high ridge carries
      // a hot edge to the tip, with a thin dark split under the mandible.
      let heel = face + bill * 0.204
      let close = smooth(h, 0, 4)
      let tip = heel + bill * ((0.35 + 0.173 * close) * power)
      let gape = crown * (0.031 * power * (1 - close))
      let ridge = heel + crown * (0.107 * power) + bill * (0.17 * power)
      let chin = heel - crown * (0.074 * power) + bill * (0.093 * power)
      let lit = C(1, 0.96, 0.58, power)
      for sign: Float in [-1, 1] where dot(across, view) * sign > -0.18 {
        let edge = heel + across * (sign * 0.111 * power)
        let lip = edge + bill * (0.18 * power) - across * (sign * 0.031 * power)
        quad(edge, lip, tip + gape, ridge, C(0.98, 0.34, 0.04, power), lit)
        quad(
          edge, chin, tip - gape, lip - crown * 0.012,
          C(0.38, 0.095, 0.026, power), C(1, 0.64, 0.09, power))
      }
      let w = crown * (0.034 * power)
      strip([heel, ridge, tip + gape], [.zero, w, w * 0.4], gold * C(1, 1, 1, power), 1)
    }
    // Paired tracks bank with the face, then kink at the reversal.
    let wake = smooth(beat.age, 36, 57) * (1 - smooth(beat.age, 61, 82))
    let energy = max(wake * (1 - smooth(h, 0, 5)), clock.envelope(.hit, 0, 3, 7, 15))
    if energy > 0 {
      for sign: Float in [-1, 1] {
        var points = [V]()
        var widths = [V]()
        points.reserveCapacity(17)
        widths.reserveCapacity(17)
        for i in 0...16 {
          let f = Float(i) / 16
          let lag = 10 * (1 - f)
          let time = beat.age + min(0, max(0, h) - lag)
          let (p, dir, top) = socket(PeckFlight(time, h - lag))
          let s = cross(top, dir) * sign
          points.append(p + dir * (0.35 * f - 0.21) + s * (0.48 - 0.34 * f))
          widths.append((top + 0.57 * s) * (0.054 * sin(.pi * f)))
        }
        strip(points, widths, C(1, 0.65, 0.17, 0.87 * energy), 1)
      }
    }
    guard hit >= 0 else { return }

    // A tight fan of chisel-shaped chips springs back off the contact
    // plane. Each piece spins about its long axis as it decelerates.
    let normal = cross(strike, side)
    for i in 0..<11 {
      let k = Float(i)
      let u = (hit + 1 - Float(i % 3)) / (12 + 6 * abs(sin(k)))
      guard u > 0, u < 1 else { continue }
      let a = k * 2.4
      let radial = side * cos(a) + normal * sin(a)
      let dir = normalize(radial - strike * (0.22 + 0.44 * cos(4.1 * k)))
      let along = u * (2 - u)
      let distance = (0.47 + 0.35 * abs(cos(k * 1.4))) * along
      let p = point + dir * distance - up * (0.21 * u * u)
      let size = (1 - u) * smooth(p.y, 0.11, 0.34)
      guard size > 0 else { continue }
      let spin = k + 5.4 * u
      let tangent = cross(strike, radial)
      let width = tangent * cos(spin) + cross(dir, tangent) * sin(spin)
      let edge = width * (0.052 * size)
      let ridge = cross(dir, width) * (0.043 * size)
      let tip = p + dir * (0.21 * size)
      let tail = p - dir * (0.096 * size)
      let light = C(1, 1, 0.8, 1)
      quad(tail, p - edge, tip, p + ridge, C(1, 0.31, 0.035, 1), light)
      quad(tail, p + ridge, tip, p + edge, light, C(1, 0.75, 0.16, 1))
    }

    // Two loose feathers lag behind the rebound. The vane bends around
    // its shaft and the splits open towards the tip as it tumbles.
    for i in 0..<2 {
      let k = Float(i)
      let u = (h - 6 - 3 * k) / (24 + 2 * k)
      guard u > 0, u < 1 else { continue }
      let out = axis * -0.8 + side * (i == 0 ? 0.6 : -0.6)
      let air = 1 - exp(-3.2 * u)
      let turn = u * 5.2 + k * 2.1
      let y = u * (2.38 - 0.44 * k) * (1 - u) - 0.42 * u
      let p = point + out * (0.14 + 0.86 * air) + up * y + side * (0.12 * sin(2 * turn))
      let stem = up * cos(turn) + out * sin(turn)
      let crossbar = cross(up, out)
      let roll = turn * 1.48
      let across = crossbar * cos(roll) + cross(stem, crossbar) * sin(roll)
      let normal = cross(stem, across)
      let size = (0.38 - k * 0.074) * smooth(u, 0, 0.16) * (1 - smooth(u, 0.71, 1))
      let ivory = C(1, 0.94, 0.68, 1)
      let honey = C(0.96, 0.52, 0.12, 1)
      var shaft = p - stem * (0.5 * size)
      var leading = shaft
      var trailing = shaft
      for j in 1...10 {
        let f = Float(j) / 10
        let bow = 4 * f * (1 - f)
        let next = p + (stem * (f - 0.5) + normal * (0.12 * bow)) * size
        let edge = next + (stem * 0.098 - normal * 0.051) * (bow * size)
        let width = across * (0.175 * bow * size)
        let front = edge + width
        let back = edge - width * (j == 4 || j == 7 ? 0.34 : 0.85)
        quad(leading, front, next, shaft, honey, ivory)
        quad(trailing, back, next, shaft, C(0.20, 0.37, 0.53, 1), ivory)
        shaft = next
        leading = front
        trailing = back
      }
    }
  }
}

// Coil the whole column at the mouth. Only a result can let it unspool.
// On a miss use the middle of the standard sidestep as the firing window.
private struct Aeroblast {
  let time: MoveTimeline
  let draw, pinch: Float
  var release: Float { time.hit }
  static let crossing: Float = 8

  init(_ beat: BattleBeat) {
    let t: Float = beat.missed ? min(150, beat.age * (150 / 82)) : beat.age
    let release: Float = beat.missed ? max(-1, beat.age - 82) : beat.impact
    time = MoveTimeline(age: t, hit: release)
    let hold: Float = galeHold(t) * (1 - smooth(release, 0, 5))
    draw = smooth(t, 23, 88) * hold
    pinch = smooth(t, 82, 150) * hold
  }
}

extension BattleBeat {
  private func poseAeroblast(_ p: inout Pose, _ forward: V2, _ flank: V2, _ casting: Bool) {
    let wind: Aeroblast = Aeroblast(self)
    if casting {
      // Set low, open on a rising bank, then cinch the shoulders square.
      // The head leads the discharge. The root gives back under the thrust.
      let set: Float = wind.time.envelope(.announce, 3, 22, 25, 48) * (1 - smooth(wind.release, 0, 4))
      let bank: Float = wind.draw - wind.pinch
      let drive: Float = wind.time.envelope(.hit, 0, 4, 5, 12)
      let kick: Float = wind.time.envelope(.hit, 5, 12, 14, 30)
      let catchFoot: Float = wind.time.envelope(.hit, 14, 21, 22, 34)
      p.position += forward * (0.16 * drive - 0.14 * wind.draw - 0.19 * kick)
      p.position += flank * (0.085 * bank - 0.05 * kick)
      p.lift = 0.21 * bank + 0.074 * wind.pinch + 0.045 * drive + 0.095 * kick
      p.tilt = 0.18 * set - 0.24 * bank + 0.31 * drive - 0.18 * kick + 0.10 * catchFoot
      p.yaw += 0.40 * bank - 0.14 * drive + 0.09 * catchFoot
      p.action.x = 0.20 * set + 0.14 * wind.pinch + 0.16 * catchFoot
      p.action.y = 0.27 * bank + 0.46 * drive
      p.action.z = -0.26 * bank + 0.17 * drive - 0.095 * kick
    } else if !missed && impact >= Aeroblast.crossing {
      // The leading lip buckles the chest. The rest of the column rolls
      // the feet off the ground and the outside foot catches the turn.
      let t: Float = impact - Aeroblast.crossing
      let shock: MoveTimeline = MoveTimeline(age: age, hit: t)
      let crush: Float = shock.envelope(.hit, 0, 2, 3, 8)
      let travel: Float = min(1, max(0, (t - 1) / 15))
      let arc: Float = 4 * travel * (1 - travel)
      let skid: Float = travel * (2 - travel) - smooth(t, 16, 29)
      let plant: Float = shock.envelope(.hit, 12, 16, 17, 25)
      let right: Float = shock.envelope(.hit, 17, 22, 23, 29)
      p.position -= forward * (0.11 * crush + 0.56 * skid)
      p.position += flank * (0.18 * skid - 0.06 * right)
      p.lift = 0.32 * arc + 0.055 * crush + 0.048 * plant + 0.07 * right
      p.tilt = -0.32 * crush - 0.24 * arc + 0.21 * plant - 0.055 * right
      p.yaw += 0.18 * crush + 0.48 * arc - 0.19 * right
      p.action.x = 0.23 * crush + 0.24 * plant
      p.action.z = 0.34 * arc - 0.12 * right
      p.flash = 0.24 * crush
    }
  }
}

extension BattleInk {
  mutating func drawAeroblast(_ beat: BattleBeat, mouth: V, target: V, axis: V) {
    let wind: Aeroblast = Aeroblast(beat)
    let h: Float = wind.release
    let hit: Float = h - Aeroblast.crossing
    let charge: Float = smooth(wind.time.age, 21, 76) * galeHold(wind.time.age)
    let power: Float = max(charge, smooth(h, 0, 3))
    guard power > 0, h < 33 else { return }

    let up: V = V(0, 1, 0)
    let side: V = cross(up, axis)
    // Miss wide on the opposite side of the dodge. On a hit let the
    // successive folds peel over the moving shoulder, not a fixed mark.
    let mark: V = beat.missed ? target + side * 1.04 : target - axis * 0.34
    let span: V = mark - mouth
    let lead: Float = max(0, min(1, h / Aeroblast.crossing))
    let pass: Float = max(0, hit)
    let drift: Float = beat.missed ? 0.21 * pass : 0.57 * (1 - exp(-0.23 * pass))
    let front: V = mouth + span * lead + axis * drift
    let stream: Float = smooth(h, 0, 6) * (1 - smooth(h, 9, 20))
    bend(axis, C(mouth, 0.34 * wind.draw), C(front, 0.67 * stream))
    if !beat.missed && hit >= 0 {
      illuminate(Impact(source: C(mark, hit + 1), impulse: C(axis, 0.74), tint: C(0.54, 0.92, 1, 1)))
    }

    // Three turns of one folded ribbon. Slow the axial advance around
    // each crest so the air bunches into a curved lip, then stretches
    // into a narrow connecting thread. No particle history to retire.
    let spin: Float = beat.running * 0.077 + 2.1 * smooth(h, 0, 15)
    let tight: Float = smooth(wind.time.age, 82, 150)
    let radius: Float = 0.43 - 0.26 * tight
    let offset: Float = 0.4 * Float.pi
    let start: Float = sin(offset)
    var back: V = .zero
    var ridge: V = .zero
    var edge: V = .zero
    for i in 0...72 {
      let u: Float = Float(i) / 72
      let phase: Float = u * (6 * Float.pi) - offset
      let crest: Float = 0.5 + 0.5 * cos(phase)
      let delay: Float = 10 * u - 0.46 * (sin(phase) + start)
      let age: Float = h - delay
      let flight: Float = min(1, max(0, age / Aeroblast.crossing))
      let after: Float = max(0, age - Aeroblast.crossing)
      let open: Float = 1 - exp(-0.23 * after)
      let free: Float = smooth(age, 0, 5)
      let tail: Float = (1 - u) * (0.48 - 0.26 * tight) * (1 - free)
      let carry: Float = beat.missed ? 0.21 * after : (0.57 - 0.32 * u) * open
      let center: V = mouth + span * flight + axis * (tail + carry)
      let angle: Float = phase + spin + 1.6 * open
      let radial: V = side * cos(angle) + up * sin(angle)
      let coil: Float = radius * (0.48 + 0.64 * u)
      let bloom: Float = beat.missed ? 0.05 : 0.61 - 0.35 * u
      let roll: Float = 0.24 + 0.18 * crest + bloom * open
      let r: Float = (coil + (roll - coil) * free) * power
      let lip: V = center + radial * r
      let taper: Float = smooth(u, 0, 0.09) * (1 - smooth(u, 0.87, 1))
      let fade: Float = power * (1 - smooth(after, 5, 15))
      let width: Float = (0.016 + 0.083 * crest) * taper * fade * (1 - 0.54 * open)
      let fold: V = (axis * (0.53 + free) + radial * (0.87 - 1.5 * open)) * width
      let wake: V = lip - fold
      let rim: V = lip + (axis - radial * 0.36) * (0.28 * width)
      if i > 0 {
        let alpha: Float = fade * (0.37 + 0.63 * crest) * smooth(lip.y, 0, 0.14)
        quad(back, wake, lip, ridge, C(0.035, 0.19, 0.37, 0.32 * alpha), C(0.16, 0.78, 0.86, 0.76 * alpha))
        quad(ridge, lip, rim, edge, C(0.49, 0.95, 0.91, 0.88 * alpha), C(0.95, 1, 0.92, alpha))
      }
      back = wake
      ridge = lip
      edge = rim
    }
  }
}
