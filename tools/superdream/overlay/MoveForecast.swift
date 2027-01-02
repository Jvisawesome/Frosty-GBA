import simd

// The announcement can stop anywhere, including halfway through the pickup.
// Spend a few more display ticks crossing the lane if the result came early.
extension BattleBeat {
  fileprivate var forecastHold: Float { 1 - smooth(age, 225, 263) }

  fileprivate var forecastDelay: Float {
    let toss = move.rawValue == "weather ball"
    let ready = smooth(age, toss ? 37 : 52, toss ? 104 : 98) * forecastHold
    return (toss ? 5 : 3) + (4 * (1 - ready)).rounded()
  }

  func poseForecast(_ p: inout Pose, forward: V2, casting: Bool) -> Bool {
    let toss: Bool
    switch move.rawValue {
    case "weather ball": toss = true
    case "water pulse": toss = false
    default: return false
    }
    if casting {
      if toss { tossWeather(&p, forward) } else { sendPulse(&p, forward) }
      return true
    }
    guard !missed else { return true }

    let h = impact
    let t = h - forecastDelay
    let hit = MoveTimeline(age: age, hit: t)
    let flank = V2(forward.y, -forward.x)
    let home = knockout ? 0 : smooth(h, 24, 35)
    let step = 4 * home * (1 - home)
    let heel = knockout ? 0 : timeline.envelope(.hit, 32, 35, 35, 37)
    let watch = smooth(age, 52, 104) * forecastHold * (1 - smooth(t, 0, 5))

    if toss {
      // Look up. The ball pins the shoulders first, then the compressed
      // stance springs out from under it and catches on the outside foot.
      let pin = hit.envelope(.hit, 0, 2, 3, 7)
      let u = min(1, max(0, (t - 3) / 12))
      let hop = 4 * u * (1 - u)
      let catchFoot = hit.envelope(.hit, 12, 15, 16, 21)
      let shove = 0.076 * smooth(t, 0, 4) + 0.35 * u * (2 - u) + 0.066 * smooth(t, 13, 17)
      p.position -= forward * (shove * (1 - home)) + flank * (0.115 * hop)
      p.tilt += -0.092 * watch + 0.177 * pin - 0.29 * hop + 0.14 * catchFoot
      p.yaw += 0.12 * watch - 0.32 * hop + 0.13 * catchFoot
      p.lift += 0.035 * watch + 0.096 * pin + 0.285 * hop + 0.066 * catchFoot
      p.action.x = 0.056 * watch + 0.30 * pin + 0.225 * catchFoot
      p.action.z = 0.08 * pin - 0.21 * hop
      p.flash = 0.48 * pin
    } else {
      // Two alternating shoulder checks, then the largest breaker takes
      // both feet. Leave the last little slide on the ground.
      let left = hit.envelope(.hit, 0, 2, 2, 6)
      let right = hit.envelope(.hit, 5, 7, 7, 11)
      let surge = hit.envelope(.hit, 10, 13, 14, 19)
      let sway = left - right
      let skid = min(1, max(0, (t - 10) / 11))
      let push = 0.109 * smooth(t, 0, 5) + 0.14 * smooth(t, 5, 10) + 0.31 * skid * (2 - skid)
      let plant = hit.envelope(.hit, 16, 19, 20, 24)
      p.position -= forward * (push * (1 - home)) + flank * (0.057 * sway + 0.103 * surge)
      p.tilt += 0.046 * watch - 0.125 * left - 0.17 * right - 0.27 * surge + 0.13 * plant
      p.yaw += 0.225 * sway - 0.18 * surge
      p.lift += 0.021 * watch + 0.062 * left + 0.084 * right + 0.17 * surge + 0.065 * plant
      p.action.x = 0.088 * watch + 0.122 * (left + right) + 0.12 * surge + 0.20 * plant
      p.action.z = -0.105 * sway + 0.16 * surge
      p.flash = 0.23 * left + 0.30 * right + 0.42 * surge
    }
    p.tilt += 0.10 * heel - 0.095 * step
    p.lift += 0.106 * step + 0.043 * heel
    p.action.x += 0.14 * heel
    if knockout {
      let slump = timeline.envelope(.hit, 26, 34, 40, 54)
      p.action.x += 0.18 * slump
      p.tilt += 0.12 * slump
      p.lift += 0.046 * slump + 0.57 * smooth(h, 33, 78)
      p.flash += smooth(h, 32, 61)
      p.scale *= 1 - smooth(h, 50, 78)
    }
    return true
  }

  private func tossWeather(_ p: inout Pose, _ forward: V2) {
    let h = impact
    let hold = forecastHold * (1 - smooth(h, 0, 15))
    let dip = timeline.envelope(.announce, 4, 26, 31, 42) * hold
    let arch = timeline.envelope(.announce, 29, 42, 47, 65) * hold
    let u = min(1, max(0, (age - 32) / 34))
    let bound = 4 * u * (1 - u) * hold
    let catchFoot = timeline.envelope(.announce, 60, 67, 69, 84) * hold
    let guide = smooth(age, 62, 108) * hold
    let rock = sin((age - 94) * 0.105) * guide
    let chop = timeline.envelope(.hit, 0, forecastDelay, forecastDelay + 1, 18)
    let back = timeline.envelope(.hit, 12, 21, 21, 32)
    let set = timeline.envelope(.hit, 25, 30, 31, 37)
    let pitch = 0.19 * dip - 0.26 * arch + 0.16 * catchFoot - 0.08 * guide
    let bank = -0.135 * dip + 0.16 * bound + 0.054 * rock - 0.11 * chop
    let flank = V2(forward.y, -forward.x)
    let scalar7: Float = -0.09 * dip + 0.17 * bound + 0.12 * guide + 0.20 * chop
    p.position += forward * scalar7
    let scalar8: Float = 0.088 * dip - 0.102 * bound + 0.058 * back
    p.position += flank * scalar8
    p.yaw += 0.39 * dip - 0.34 * bound + 0.07 * rock - 0.22 * chop + 0.14 * back
    p.tilt += pitch + 0.32 * chop - 0.17 * back + 0.085 * set
    p.lift += 0.174 * abs(pitch) + 0.16 * abs(bank) + 0.24 * bound + 0.062 * chop
    p.lift += 0.121 * back + 0.024 * set
    p.action.x = 0.245 * dip + 0.16 * catchFoot + 0.13 * chop + 0.10 * set
    p.action.y = 0.65 * arch + 0.37 * chop
    p.action.z = bank
    p.flash = 0.13 * arch + 0.12 * chop
  }

  private func sendPulse(_ p: inout Pose, _ forward: V2) {
    let h = impact
    let hold = forecastHold * (1 - smooth(h, 0, 15))
    let fill = timeline.envelope(.announce, 5, 36, 41, 54) * hold
    let drive = timeline.envelope(.announce, 42, 52, 62, 77) * hold
    var kick: Float = 0
    for i in 0..<3 {
      let a = 52 + 5 * Float(i)
      kick += timeline.envelope(.announce, a, a + 2, a + 2, a + 6) * hold * (0.68 + 0.16 * Float(i))
    }
    let skid = smooth(age, 51, 71) * forecastHold * (1 - smooth(h, 9, 26))
    let push = smooth(age, 71, 99) * hold
    let breathe = sin((age - 84) * 0.21) * push
    let last = timeline.envelope(.hit, 0, 5, 8, 17)
    let step = timeline.envelope(.hit, 12, 19, 19, 26)
    let heel = timeline.envelope(.hit, 22, 26, 27, 35)
    let pitch = -0.099 * fill + 0.077 * drive - 0.081 * kick + 0.027 * push
    let bank = 0.066 * fill - 0.045 * drive + 0.044 * breathe - 0.054 * last
    // Keep some of the backward travel through the drive. This leaves
    // room to advance even the third ring from the longer foe socket.
    let scalarZ: Float = -0.27 * fill - 0.084 * drive - 0.041 * kick - 0.36 * skid + 0.11 * last
    p.position += forward * scalarZ
    p.tilt += pitch + 0.095 * last - 0.077 * step + 0.057 * heel
    p.yaw += -0.20 * fill + 0.105 * drive - 0.047 * kick + 0.082 * step
    // Rock off the tail on the intake, then transfer the pivot forward
    // to clear the long front of the aquatic binds during each heave.
    p.lift += 1.19 * abs(pitch) + 0.39 * abs(bank) + 0.032 * fill
    p.lift += 0.126 * last + 0.133 * step + 0.075 * heel
    p.action.x = 0.038 * fill + 0.13 * drive + 0.093 * kick + 0.081 * push + 0.16 * heel
    p.action.y = 0.45 * fill + 0.17 * drive
    p.action.z = bank
    p.flash = 0.10 * kick + 0.074 * last
  }
}

extension BattleInk {
  mutating func drawForecast(
    _ beat: BattleBeat, root: V, target: V, view: V, right: V, vertical: V, axis: V
  ) -> Bool {
    let toss: Bool
    switch beat.move.rawValue {
    case "weather ball": toss = true
    case "water pulse": toss = false
    default: return false
    }
    guard !beat.missed, beat.impact < 37 else { return true }

    // Root contains the caster's translation and lift. Sample its motion
    // again at release so detached weather never follows the return step.
    let forward = V2(axis.x, axis.z)
    var cast = Pose(position: .zero, yaw: 0)
    _ = beat.poseForecast(&cast, forward: forward, casting: true)
    let base = root - V(cast.position.x, cast.lift, cast.position.y)
    let face = target - axis * (beat.side > 0 ? 0.53 : 0.30)
    if toss {
      weatherBall(beat, base, face, axis, view)
    } else {
      waterPulse(beat, base, face, axis, view)
    }
    return true
  }

  // Field.metal compresses and banks unskinned actors before pitch and yaw.
  private func forecastSocket(
    _ beat: BattleBeat, _ base: V, _ axis: V, _ age: Float, _ y: Float, _ z: Float
  ) -> V {
    var sample = beat
    sample.age = age
    sample.contact = nil
    var p = Pose(position: .zero, yaw: beat.side > 0 ? 2.215 : -0.927)
    _ = sample.poseForecast(&p, forward: V2(axis.x, axis.z), casting: true)
    let bank = simd_quatf(angle: p.action.z, axis: V(0, 0, 1))
    let pitch = simd_quatf(angle: p.tilt, axis: V(1, 0, 0))
    let yaw = simd_quatf(angle: p.yaw, axis: V(0, 1, 0))
    let local = V(0, y * (1 - p.action.x), z * (1 + 0.31 * p.action.x))
    return base + V(p.position.x, p.lift, p.position.y) + (yaw * pitch * bank).act(local)
  }

  // BattleInk.update supplies the tilted .52 pivot. Take out its motion
  // since this particular crest landed, including the rounded stage yaw.
  private func forecastMark(_ beat: BattleBeat, _ face: V, _ axis: V, at hit: Float) -> V {
    guard beat.impact > hit else { return face }
    func offset(_ t: Float) -> V {
      var sample = beat
      sample.contact = t
      var p = Pose(position: .zero, yaw: beat.side > 0 ? -0.927 : 2.215)
      _ = sample.poseForecast(&p, forward: -V2(axis.x, axis.z), casting: false)
      let facing = V(sin(p.yaw), 0, cos(p.yaw))
      let pivot = V(0, cos(p.tilt), 0) + facing * sin(p.tilt)
      return V(p.position.x, p.lift, p.position.y) + pivot * (0.52 * p.scale)
    }
    return face + (offset(hit) - offset(beat.impact))
  }

  private enum Condensate { case globe, cloud, water, amber }

  // Convex skins only submit the near side. The ink pass reads depth
  // from the meadow and combatants but has no depth writes of its own.
  private mutating func condensate(
    _ center: V, _ pole: V, _ radius: Float, _ aspect: Float, _ view: V,
    _ kind: Condensate, _ power: Float, spin: Float = 0
  ) {
    guard radius > 0.002, power > 0.001, length_squared(pole) > 0.0000001 else { return }
    let large = kind == .globe
    let sides = large ? 24 : radius > 0.063 ? 10 : 6
    let rows = large ? 14 : radius > 0.063 ? 6 : 4
    let z = normalize(pole)
    let x = normalize(cross(abs(z.y) > 0.96 ? V(1, 0, 0) : V(0, 1, 0), z))
    let y = cross(z, x)
    let sun = V(0.387, 0.816, -0.43)
    let halfLight = normalize(view + sun)
    var ring = [Vertex](repeating: Vertex(position: center, color: .zero), count: sides)
    var next = ring
    for j in 0...rows {
      let a = Float(j) * .pi / Float(rows)
      let rise = -cos(a)
      let width = j == rows ? 0 : sin(a)
      for i in 0..<sides {
        let azimuth = Float(i) * (2 * .pi / Float(sides))
        let radial = x * cos(azimuth) + y * sin(azimuth)
        let point = radial * width + z * (rise * aspect)
        let n = normalize(radial * width + z * (rise / aspect))
        let light = smooth(dot(n, sun), -0.56, 0.92)
        let rim = 1 - smooth(dot(n, view), 0.02, 0.55)
        let shine = smooth(dot(n, halfLight), 0.91, 0.995)
        let rgb: V
        switch kind {
        case .globe:
          // A moving gold horizon between a plum thunderhead and blue sky.
          let line = rise + 0.135 * width * sin(3 * azimuth + 2 * rise + spin)
          let dawn = smooth(line, -0.52, -0.04) * (1 - smooth(line, 0.04, 0.49))
          let sky = V(0.058, 0.034, 0.24) + V(0.12, 0.39, 0.61) * smooth(line, -0.49, 0.71)
          let glow = V(1, 0.51 + 0.39 * light, 0.122) * dawn
          rgb = sky * (1 - dawn) + glow + V(0.65, 0.86, 1) * (0.48 * rim + shine)
        case .cloud:
          rgb = V(0.18, 0.18, 0.46) + V(0.88, 0.80, 0.54) * light + V(0.27, 0.35, 0.48) * rim
        case .water:
          let sky = smooth(n.y, 0.02, 0.91)
          let caustic = max(rim, -n.y)
          let blue = V(0.008, 0.084, 0.53) + V(0.041, 0.46, 0.43) * sky
          rgb = blue + V(0.08, 0.58, 0.47) * caustic + V(0.93, 0.95, 1) * shine
        case .amber:
          rgb = V(0.93, 0.21, 0.019) + V(0.12, 0.73, 0.32) * light + V(repeating: shine)
        }
        next[i] = Vertex(
          position: center + point * radius, color: C(simd_min(rgb, V(repeating: 1)), power))
      }
      if j > 0 {
        for i in 0..<sides {
          let k = (i + 1) % sides
          let p = ring[i]
          let q = ring[k]
          let r = next[k]
          let s = next[i]
          if dot(cross(r.position - p.position, s.position - q.position), view) > 0 {
            if j > 1 { vertices += [p, q, r] }
            if j < rows { vertices += [r, s, p] }
          }
        }
      }
      swap(&ring, &next)
    }
  }
}

extension BattleInk {
  private mutating func weatherBall(
    _ beat: BattleBeat, _ base: V, _ face: V, _ axis: V, _ view: V
  ) {
    let a = beat.age
    let h = beat.impact
    let t = a + max(0, h)
    let up = V(0, 1, 0)
    let side = cross(up, axis)
    let hit = beat.forecastDelay
    let age = h - hit
    let mark = forecastMark(beat, face, axis, at: hit) + up * 0.17
    let dive = min(1, max(0, h / hit))
    let load = smooth(a, 9, 36)
    let live = load * beat.forecastHold
    let power = live + (1 - live) * smooth(dive, 0, 0.48)
    guard power > 0 else { return }

    // Castform's normalized front is (0, .478, .301). The pearl grows
    // out from there, leaving the face on the upward flick at tick 39.
    let release = forecastSocket(beat, base, axis, min(a, 39), 0.478, 0.301 + 0.163 * load)
    let rise = min(1, max(0, (a - 39) / 39))
    let climb = rise * (2 - rise)
    let drift = 0.67 * smooth(a, 38, 93) + 0.33 * smooth(a, 88, 160)
    let roll = (t - 39) * 0.122
    let turn = side * (0.24 * sin(roll * 0.57) * climb)
    var loft = release + (mark - axis * 0.39 - release) * drift + turn
    loft.y += (1.38 + 0.068 * sin(roll) - loft.y) * climb
    // Accelerate through the last stretch. Even a hit during the dip
    // describes an arc rather than sliding across the floor.
    let bow = 4 * dive * (1 - dive)
    let center = loft + (mark - loft) * (dive * dive) + up * (0.52 * bow * (1 - climb))
    let spin = 0.108 * t + 1.6 * dive
    let squash = smooth(age, 0, 2)
    let size = power * (1 - smooth(age, 1, 5))
    let radius = size * (0.145 + 0.11 * climb + 0.046 * dive + 0.072 * squash)
    let height = 1 + 0.26 * bow + 0.18 * rise * (1 - rise) - 0.56 * squash

    let gust = smooth(age, 0, 5) * (1 - smooth(age, 7, 25))
    let sweep = smooth(age, 0, 21)
    let foot = V(mark.x, 0.105, mark.z) + axis * (1.21 * sweep)
    let wing = side * (0.19 + 0.67 * sweep)
    let force = 0.27 * (1 - climb) * (1 - dive) + 0.15 + 0.66 * dive
    bend(axis, C(center, size * force), C(foot + wing, 0.79 * gust), C(foot - wing, 0.79 * gust))
    let tint = C(1, 0.63, 0.17, 1)
    if age >= 0 {
      let normal = normalize(axis * 0.54 - up)
      illuminate(Impact(source: C(mark, age + 1), impulse: C(normal, 1.10), tint: tint))
      downburst(mark, axis, side, view, age)
    } else {
      illuminate(Impact(tint: tint))
    }
    guard radius > 0.002 else { return }

    // Build a tilted rotating weather system. Draw the far arcs and
    // billows first, then the horizon, then their near halves.
    let pole = normalize(up + side * (0.29 * cos(spin * 0.61)) - axis * (0.34 + 0.32 * dive))
    let x = normalize(cross(pole, axis))
    let y = cross(pole, x)
    let open = (1 - climb) * (1 - dive)
    let spread = 0.45 * (1 - power) + 0.15 * open + 1.43 * radius
    let cold = C(0.095, 0.27, 0.67, 0.87 * size)
    let hot = C(1, 0.55, 0.045, 0.96 * size)
    let ice = C(0.90, 0.98, 1, size)
    for near in [false, true] {
      if near { condensate(center, pole, radius, height, view, .globe, size, spin: spin) }
      for k in 0..<3 {
        let lane = Float(k - 1)
        let start = spin + 2.0944 * lane
        let dye = k == 1 ? hot : cold
        var last = V.zero
        var ridge = V.zero
        var edge = V.zero
        for j in 0...24 {
          let f = Float(j) / 24
          let angle = start + f * (2.53 + open * 0.81)
          let out = x * cos(angle) + y * sin(angle)
          let lift = (0.49 * lane + 0.59 * (f - 0.5)) * radius * height
          let depth = spread * (1.37 - 0.64 * f + 0.052 * sin(6 * f + spin))
          let p = center + out * depth + pole * lift
          let width = (out * 0.72 + pole) * (radius * 0.24 * sin(f * .pi))
          let fold = p + (pole - out) * (length(width) * 0.27)
          if j > 0, (dot((p + last) * 0.5 - center, view) > 0) == near {
            quad(last - edge, p - width, fold, ridge, dye, ice)
            quad(ridge, fold, p + width, last + edge, ice, dye)
          }
          last = p
          ridge = fold
          edge = width
          guard (dot(p - center, view) > 0) == near else { continue }
          if k == 1 && j == 17 {
            condensate(p, pole, 0.26 * radius, 1, view, .amber, size)
          } else if k != 1 && (12...21).contains(j) && j % 3 == 0 {
            let r = radius * (j == 18 ? 0.45 : j == 15 ? 0.34 : 0.223)
            let billow = p + pole * (j == 18 ? 0.29 * r : -0.16 * r)
            condensate(billow, pole, r, 0.91, view, .cloud, size)
          }
        }
        // Fine squalls peel from the two cloud banks. As the globe
        // dives they trail above it, turning the descent into a streak.
        guard k != 1, climb > 0, dive < 1 else { continue }
        for j in 0..<6 {
          let seed = Float(j)
          let u = (0.064 * t + 0.382 * seed + 0.21 * lane).truncatingRemainder(dividingBy: 1)
          let angle = start + 1.78 + 0.19 * sin(seed * 4.1) - 0.92 * u
          let out = x * cos(angle) + y * sin(angle)
          let wind = -cross(pole, out) * 0.39 - axis * (0.26 * dive)
          let fall = 0.69 * dive - 0.43 * u * (1 - dive)
          let p = center + out * (spread * 0.90 + 0.11 * u) + pole * (lane * radius * 0.49)
          let point = p + up * (u * fall) - axis * (0.26 * u * dive)
          guard (dot(point - center, view) > 0) == near else { continue }
          let r = 0.021 * size * climb * sin(.pi * u) * (1 - dive * dive)
          condensate(point, wind + up * fall, r, 1.66 + 1.86 * u + 3.6 * dive, view, .water, size)
        }
      }
    }
  }

  private mutating func downburst(_ mark: V, _ axis: V, _ side: V, _ view: V, _ age: Float) {
    let up = V(0, 1, 0)
    // The cloud banks turn inside out, strike the blades and curl back
    // up from the ground. Leave a clear central pocket for the rebound.
    for i in 0..<5 {
      let k = Float(i)
      let u = (age - 0.54 * k) / (16 + 2 * cos(4 * k))
      guard u > 0, u < 1 else { continue }
      let reach = u * (2 - u)
      let power = 1 - smooth(u, 0.49, 1)
      let blue = C(0.125, 0.19, 0.53, 0.72 * power)
      let gold = C(1, 0.62, 0.15, 0.90 * power)
      let white = C(1, 0.97, 0.88, power)
      var last = V.zero
      var edge = V.zero
      var ridge = V.zero
      for j in 0...19 {
        let f = Float(j) / 19
        let a = k * 1.25664 + f * 1.12 + 1.45 * reach
        let out = side * sin(a) + axis * cos(a)
        let sweep = reach * (0.66 + 0.64 * f)
        let p = mark + out * (0.12 + sweep) + axis * (reach * 0.24)
        let drop = smooth(u, 0, 0.49 - 0.19 * f)
        let curl = smooth(u, 0.28, 0.83) * (0.25 + 0.27 * sin(k)) * f * f
        let tip = V(p.x, p.y + (0.18 - p.y) * drop + curl, p.z)
        let w = sin(.pi * f) * sin(.pi * u) * 0.132
        let width = (out * 0.53 + up) * w
        let fold = tip - out * (w * 0.62)
        if j > 0 {
          quad(last - edge, tip - width, fold, ridge, blue, white)
          quad(ridge, fold, tip + width, last + edge, white, gold)
        }
        if j == 16 || j == 18 {
          condensate(tip, up, (j == 16 ? 0.122 : 0.081) * sin(.pi * u), 0.75, view, .cloud, power)
        }
        last = tip
        edge = width
        ridge = fold
      }
    }

    // Hail and sun flecks fall out of the torn belts. Each landing
    // kicks one folded blade up along the same radial path.
    for i in 0..<18 {
      let k = Float(i)
      let a = k * 2.39996
      let out = side * cos(a) + axis * sin(a)
      let life = 9 + 9 * abs(sin(k * 3.75))
      let t = age - Float(i % 4) * 0.59
      guard t > 0, t < life + 7 else { continue }
      let v = (out + axis * 0.25) * (0.064 + 0.021 * sin(k * 1.83))
      let foot = V(mark.x, 0.078, mark.z) + v * life
      if t < life {
        let g: Float = 0.0065
        let vy = g * life - (mark.y - foot.y) / life
        let p = mark + v * t + up * (t * (vy - g * t))
        let speed = v + up * (vy - 2 * g * t)
        let r = (0.039 + 0.012 * cos(k)) * smooth(t, 0, 2)
        let stretch = 1.08 + 0.88 * (1 - smooth(t, life - 4, life))
        condensate(p, speed, r, stretch, view, i % 3 == 0 ? .amber : .cloud, 1)
      } else {
        let u = (t - life) / 7
        let spin = a + 4.8 * u
        let p = foot + v * (2.6 * u) + up * (0.76 * u * (1 - u))
        let stem = (out * cos(spin) + up * sin(spin)) * (0.092 * sin(.pi * u))
        let w = cross(out, up) * (0.30 * length(stem))
        let fold = p + cross(stem, w) * 5
        let base = C(0.061, 0.24, 0.023, 1)
        let tip = C(0.71, 0.94, 0.18, 1)
        quad(p - stem, p + w, p + stem, fold, base, tip)
        quad(p - stem, fold, p + stem, p - w, tip, base)
      }
    }
  }
}

extension BattleInk {
  private mutating func waterPulse(
    _ beat: BattleBeat, _ base: V, _ face: V, _ axis: V, _ view: V
  ) {
    let up = V(0, 1, 0)
    let side = cross(up, axis)
    let h = beat.impact
    let a = beat.age
    let t = a + max(0, h)
    let hold = beat.forecastHold
    let hit = beat.forecastDelay
    let tint = C(0.036, 0.67, 1, 1)
    let first = forecastMark(beat, face, axis, at: hit)
    guard a > 7 || h > 0 else { return }
    if h >= hit {
      illuminate(Impact(source: C(first, h - hit + 1), impulse: C(axis, 0.96), tint: tint))
    } else {
      illuminate(Impact(tint: tint))
    }

    // Five rising beads turn into a hollow pressure chamber. Pull them
    // faster as the volume comes down onto the front feet.
    let reach: Float = beat.side > 0 ? 0.79 : 1.36
    if a < 58, h < hit {
      let fill = forecastSocket(beat, base, axis, min(52, a), 0.81, reach)
      intake(base, fill, side, axis, view, a, 1 - smooth(h, 0, hit))
    }

    // Each ring leaves its own socket five ticks after the previous one.
    // Near the target the train bunches up, but the water keeps rolling.
    var fronts = [C](repeating: .zero, count: 3)
    let order = dot(axis, view) > 0 ? [2, 1, 0] : [0, 1, 2]
    for i in order {
      let k = Float(i)
      let launch = 52 + 5 * k
      let contact = hit + 5 * k
      let age = h - contact
      let chase = min(1, max(0, h / contact))
      let load = smooth(a, i == 0 ? 29 : launch - 8, launch) * hold
      let power = load + (1 - load) * smooth(chase, 0, 0.46)
      guard power > 0 else { continue }
      let start = forecastSocket(beat, base, axis, min(launch, a), 0.81, reach - 0.058 * k)
      let mark = forecastMark(beat, face, axis, at: contact)
      // Let the rings gain ground all the way through the breath.
      // The rear one takes a lower line, then rolls up through the
      // leading pair as the three compressions reach the shoulders.
      let run = min(1, max(0, (a - launch) / 58))
      let lead = 0.67 - 0.094 * k
      let coast = lead * run * (2 - run) + (1 - lead) * smooth(a, launch + 26, launch + 143)
      let phase = 0.185 * t - k * 1.64
      let waiting = mark - axis * (0.52 + k * 0.34 + 0.046 * sin(phase) * coast)
      let vault = 4 * coast * (1 - coast)
      let bow = 0.13 * coast + (0.27 - 0.18 * k) * vault
      let bank = side * (0.12 * (k - 1) * vault)
      let path = start + (waiting - start) * coast + up * bow + bank
      let travel = coast + (1 - coast) * chase
      let front = path + (mark - path) * (chase * chase)
      let split = smooth(age, 0, 11)
      let wash = front + axis * (1.34 * smooth(age, 0, 16))
      let force = (0.14 + 0.26 * travel + 0.35 * chase) * (1 - smooth(age, 1, 16))
      fronts[i] = C(wash, force * power)
      // A swell passes from the small last ring to the first. Narrow the
      // tube as its circumference grows and keep the arrival radius fixed.
      let swell = cos(0.21 * t + k * 1.31) * coast * (1 - chase)
      let span = 0.175 + (0.264 - k * 0.061) * travel + (0.032 + 0.083 * k) * chase + 0.047 * swell
      let radius = (span + 0.18 * split) * power
      let thickness = (0.04 + 0.006 * k + 0.017 * travel - 0.011 * swell) * power
      let center = front + axis * (0.39 * split) - up * (0.095 * split)
      if age < 11 {
        let ring = PulseRing(center, axis, side, beat.side, radius, thickness, phase, split)
        breaker(ring, view, power)
      }
      if age >= 0 {
        let ring = PulseRing(mark, axis, side, beat.side, span, thickness, phase - 0.185 * age, 0)
        pulseSpray(ring, axis, side, view, k, age)
      }
    }
    bend(axis, fronts[0], fronts[1], fronts[2])
  }

  private mutating func intake(
    _ base: V, _ fill: V, _ side: V, _ axis: V, _ view: V, _ age: Float, _ power: Float
  ) {
    let up = V(0, 1, 0)
    for i in 0..<5 {
      let k = Float(i)
      let u = (age - 7 - k * 3.5) / (39 - 1.1 * k)
      guard u > 0, u < 1 else { continue }
      let weight = sin(.pi * u) * power
      let deep = C(0.01, 0.10, 0.48, weight * 0.82)
      let jade = C(0.026, 0.79, 0.96, weight)
      let foam = C(0.82, 0.98, 1, weight)
      var last = V.zero
      var edge = V.zero
      var ridge = V.zero
      for j in 0...14 {
        let f = Float(j) / 14
        let v = u - min(u, 0.28) * (1 - f)
        let angle = 2.4 * k + 2.8 * v + 1.23 * v * v
        let out = side * cos(angle) + axis * sin(angle)
        let turn = cross(up, out)
        let sink = v * v * v
        let foot = base + out * (0.74 + 0.13 * sin(k)) + axis * (0.44 + 0.28 * v)
        let height = (0.083 + (1.25 + 0.43 * cos(k)) * v) * (1 - sink)
        let p = foot + (fill - foot) * sink + up * height
        let width = 0.066 * weight * f
        let w = (out * cos(v * 4) + up * sin(v * 4)) * width
        let fold = p + (out * sin(v * 4) - up * cos(v * 4)) * (width * 0.57)
        if j > 0 {
          quad(last - edge, p - w, fold, ridge, deep, jade)
          quad(ridge, fold, p + w, last + edge, jade, foam)
        }
        if j == 14 || j == 6 {
          let r = (0.087 + 0.021 * sin(k)) * weight * f
          condensate(p, p - last + turn * 0.003, r, 1.48 - 0.47 * v, view, .water, 0.94)
        }
        last = p
        edge = w
        ridge = fold
      }
    }
  }

  // Use the same rolling bore for flight, breakup and the individual
  // launch positions of the spray. The lower arc skims the blade tips.
  private struct PulseRing {
    let center, lip, x, y: V
    let radius, width, spin, split, flatten: Float

    init(
      _ center: V, _ axis: V, _ side: V, _ sign: Float,
      _ radius: Float, _ width: Float, _ phase: Float, _ split: Float
    ) {
      self.center = center
      self.radius = radius
      self.width = width
      self.split = split
      spin = phase * 0.49
      lip = normalize(axis + side * 0.23 - V(0, 0.31 * sign, 0))
      x = normalize(cross(V(0, 1, 0), lip))
      y = cross(lip, x)
      flatten = min(1, (center.y - 0.054) / (radius * 1.22 + width * 1.86))
    }

    func aboveGrass(_ p: V) -> V {
      p.y >= center.y ? p : V(p.x, center.y + (p.y - center.y) * flatten, p.z)
    }

    func section(_ a: Float) -> (rim: V, out: V, tube: Float, foam: Float) {
      let out = x * cos(a) + y * sin(a)
      let roll = 3 * a - spin * 4.3
      let tooth = 0.5 + 0.5 * cos(6 * (a - spin))
      let wave = 0.029 * sin(roll) + 0.017 * cos(5 * a + spin * 2)
      let span = radius * (1 + wave + 0.12 * split * tooth)
      let reach = width * (0.93 + 0.15 * cos(roll) + 0.18 * tooth)
      let tube = reach * (1 - split * (1 - tooth * 0.53))
      let bend = radius * (0.057 * cos(roll) + split * (0.22 - 0.57 * tooth))
      return (center + out * span + lip * bend, out, tube, tooth)
    }
  }

  // Roll a dark returning sheet under each whitecap. The cross section
  // narrows to a point at either end of a breaking wave.
  private mutating func breaker(_ ring: PulseRing, _ view: V, _ power: Float) {
    guard ring.width > 0.002 else { return }
    let sun = normalize(view + V(0.387, 0.816, -0.43))
    let fade = power * (1 - smooth(ring.split, 0.41, 1))
    let count = 10
    var row = [Vertex](repeating: Vertex(position: ring.center, color: .zero), count: count)
    var next = row
    var near = [Vertex]()
    near.reserveCapacity(6 * 7 * count * 3)
    for sector in 0..<6 {
      for j in 0...7 {
        let f = Float(j) / 7 - 0.5
        let a = (Float(sector) + f * (1 - 0.83 * ring.split)) * (.pi / 3) + ring.spin
        let s = ring.section(a)
        let tip = smooth(ring.split, 0, 0.31) * smooth(abs(f), 0.23, 0.50)
        let width = s.tube * (1 - tip)
        for l in 0..<count {
          let b = Float(l) * (2 * .pi / Float(count))
          let normal = s.out * cos(b) + ring.lip * sin(b)
          let wake = max(0, -sin(b))
          let tail = wake * wake
          let curl = cos(b) - 0.37 * tail
          let p = s.rim + (s.out * curl + ring.lip * (sin(b) - 1.05 * tail)) * width
          let sky = smooth(normal.y, -0.05, 0.88)
          let shine = smooth(dot(normal, sun), 0.93, 0.995)
          let foam = (l == 2 || l == 9) ? 0.26 + 0.74 * s.foam : 0
          let seam = l == 0 || l == 5 ? Float(1) : 0
          let sea = V(0.002, 0.042, 0.44) + V(0.013, 0.28, 0.45) * sky
          let crest = V(0.026, 0.66, 0.58) * seam + V(0.96, 0.98, 0.8) * max(foam, shine)
          let color = C(simd_min(sea + crest, V(repeating: 1)), (0.87 - 0.59 * tail) * fade)
          next[l] = Vertex(position: ring.aboveGrass(p), color: color)
        }
        if j > 0 {
          // Keep the translucent back wall under the glassy lip, even
          // where a grazing perspective ray sees past the nearest facet.
          for l in 0..<count {
            let m = (l + 1) % count
            let p = row[l]
            let q = next[l]
            let r = next[m]
            let s = row[m]
            if dot(cross(r.position - p.position, s.position - q.position), view) > 0 {
              near += [p, q, r, r, s, p]
            } else {
              vertices += [p, q, r, r, s, p]
            }
          }
        }
        swap(&row, &next)
      }
    }
    vertices += near

    // The returning sheet loses beads as it rounds the shoulder of
    // the wave. They turn back into the moving rim one sector later.
    for i in 0..<8 {
      let f = Float(i)
      let u = (0.41 * ring.spin + f * 0.618).truncatingRemainder(dividingBy: 1)
      let a = ring.spin + f * 2.39996 - 0.69 * u
      let s = ring.section(a)
      let peel = 4 * u * (1 - u)
      let clear = smooth(s.out.y, -1, -0.34)
      let rise = s.tube * 0.81 + 0.098 * peel * clear
      let p = s.rim + s.out * rise - ring.lip * (0.16 * peel * u * clear)
      let r = s.tube * (0.49 + 0.15 * sin(f)) * peel * (1 - ring.split)
      condensate(ring.aboveGrass(p), cross(ring.lip, s.out), r, 1.57, view, .water, fade)
    }
  }
}

extension BattleInk {
  // Throw the crest off along its tangent. Solve the vertical velocity
  // for a turf crossing, then turn the falling bead into a little crown.
  private mutating func pulseSpray(
    _ ring: PulseRing, _ axis: V, _ side: V, _ view: V, _ k: Float, _ age: Float
  ) {
    let up = V(0, 1, 0)
    for i in 0..<9 {
      let seed = Float(i) + 9 * k
      let life = 12 + (8 - 2.5 * k) * abs(cos(seed * 3.29))
      let t = age - Float(i % 3) * 0.68
      guard t > 0, t < life + 4 else { continue }
      let a = Float(i) * (2 * .pi / 9) + ring.spin
      let launch = ring.aboveGrass(ring.section(a).rim)
      // The shoulder sheds the front sheet sideways. Give the drops
      // drag so they land beside the plant instead of sailing past it.
      let curl = side * (0.024 * cos(a) - 0.026 * sin(a))
      let v = axis * (0.006 + 0.022 * cos(seed * 1.91)) + curl
      let r = 0.041 + 0.013 * sin(2.79 * seed) + 0.006 * k
      let floor: Float = 0.068
      if t < life {
        let g: Float = 0.0059
        let vy = g * life - (launch.y - floor) / life
        let drag = 0.44 * t / life
        let center = launch + v * (t * (1 - drag)) + up * (t * (vy - g * t))
        let velocity = v * (1 - 2 * drag) + up * (vy - 2 * g * t)
        let stretch = 1 + 8.2 * length(velocity) * (1 - smooth(t, life - 3, life))
        condensate(center, velocity, r * smooth(t, 0, 2), stretch, view, .water, 0.92)
      } else {
        let u = (t - life) / 4
        let foot = V(launch.x, floor, launch.z) + v * (0.56 * life)
        let low = C(0.019, 0.31, 0.72, 1 - u)
        let high = C(0.77, 1, 1, 1 - u)
        var prior = V.zero
        var edge = V.zero
        for j in 0...12 {
          let b = Float(j) * (.pi / 6)
          let dir = axis * cos(b) + side * sin(b)
          let base = foot + dir * (r * (0.56 + 2.41 * u))
          let rim = base + (dir * 0.65 + up * (1.34 + 0.53 * sin(5 * b))) * (r * (1 - u))
          if j > 0 { quad(prior, base, rim, edge, low, high) }
          prior = base
          edge = rim
        }
      }
    }
  }
}
