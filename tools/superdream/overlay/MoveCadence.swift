import simd

extension BattleBeat {
  // The ribs open before anything leaves the mouth. Let the rig read the
  // same breath as the root, including the little catch between exhalations.
  var cadenceBreath: Float {
    switch move {
    case .sing:
      return timeline.envelope(.announce, 38, 66, 112, 163) * (0.9 + 0.1 * cos((age - 66) * 0.14))
    case .grassWhistle: return timeline.envelope(.announce, 61, 76, 99, 130)
    case .metalSound: return timeline.envelope(.announce, 53, 68, 91, 126)
    default: return timeline.envelope(.announce, 114, 149, 213, 256) * (1 - smooth(impact, 1, 22))
    }
  }

  var cadenceResponse: Float {
    if missed { return 0 }
    switch move {
    case .sing: return timeline.envelope(.announce, 116, 148, 166, 209)
    case .grassWhistle: return timeline.envelope(.announce, 123, 140, 157, 204)
    case .metalSound:
      return timeline.envelope(.announce, 106, 112, 117, 136)
        + 0.8 * timeline.envelope(.announce, 130, 135, 146, 185)
    default: return timeline.envelope(.hit, 0, 5, 10, 31)
    }
  }

  func poseCadence(_ p: inout Pose, forward: V2, casting: Bool) -> Bool {
    let across = V2(-forward.y, forward.x)
    let t = age
    if casting {
      let voice = cadenceBreath
      p.action.y = voice
      switch move {
      case .sing:
        let dip = timeline.envelope(.announce, 5, 32, 36, 60)
        let sway = sin((t - 43) * 0.055) * timeline.envelope(.announce, 13, 54, 131, 184)
        p.position += across * (0.102 * sway) - forward * (0.046 * dip)
        p.yaw += 0.27 * sway
        p.tilt = 0.19 * dip - 0.23 * voice + 0.08 * timeline.envelope(.announce, 136, 158, 161, 188)
        p.action.x = 0.16 * dip
        p.action.z = -0.16 * sway
      case .grassWhistle:
        // Pluck low on the outside foot and draw the blade up to the lip.
        let reach = timeline.envelope(.announce, 6, 36, 40, 69)
        let turn = timeline.envelope(.announce, 39, 77, 84, 147)
        p.position += across * (0.14 * reach) + forward * (0.11 * reach + 0.07 * voice)
        p.yaw += 0.52 * reach - 0.21 * turn
        p.tilt =
          0.42 * reach - 0.10 * turn + 0.12 * timeline.envelope(.announce, 108, 131, 134, 168)
        p.action.x = 0.24 * reach
        p.action.y *= 0.43
      case .metalSound:
        let wind = timeline.envelope(.announce, 8, 47, 53, 69)
        let rake = timeline.envelope(.announce, 56, 69, 75, 91)
        let back = timeline.envelope(.announce, 80, 92, 99, 146)
        let twist = 0.48 * wind - 0.41 * rake + 0.23 * back
        p.yaw += twist
        p.position += across * (0.24 * twist) + forward * (0.15 * rake - 0.09 * back)
        p.action.x = 0.19 * wind + 0.12 * back
        p.action.z = -0.42 * twist
        p.tilt = 0.21 * wind - 0.14 * rake + 0.11 * back
      default:
        let load = timeline.envelope(.announce, 9, 72, 83, 129)
        let arch = timeline.envelope(.announce, 69, 117, 121, 151)
        let release = 1 - smooth(impact, 0, 17)
        let recoil = timeline.envelope(.hit, 0, 6, 7, 23)
        let catchFoot = timeline.envelope(.hit, 8, 19, 20, 36)
        let push: Float = (0.19 * voice - 0.16 * arch - 0.07 * load) * release - 0.17 * recoil
        p.position += forward * push
        p.tilt =
          (0.31 * load - 0.33 * arch + 0.17 * voice) * release - 0.19 * recoil + 0.09 * catchFoot
        p.action.x = 0.27 * load * release + 0.14 * catchFoot
        p.action.z = -0.16 * arch * release
      }
    } else {
      let feel = cadenceResponse
      switch move {
      case .sing:
        let listen = timeline.envelope(.announce, 109, 124, 125, 145)
        let nod = timeline.envelope(.announce, 132, 160, 166, 202)
        p.tilt = -0.12 * listen + 0.31 * nod
        p.yaw += 0.14 * feel + 0.09 * listen
        p.action.z = -0.12 * nod
        p.action.x = 0.13 * nod
        p.position += forward * (0.07 * nod)
      case .grassWhistle:
        let follow = timeline.envelope(.announce, 104, 130, 135, 161)
        p.yaw += 0.33 * follow - 0.18 * feel
        p.position -= across * (0.11 * feel)
        p.action.z = 0.21 * feel
        p.tilt = -0.09 * follow + 0.21 * feel
        p.action.x = 0.18 * timeline.envelope(.announce, 145, 165, 168, 199)
      case .metalSound:
        let shear = feel * (1 - 2 * smooth(t, 117, 134))
        p.position -= forward * (0.14 * feel) + across * (0.13 * shear)
        p.yaw += 0.32 * shear
        p.action.z = -0.19 * shear
        p.tilt = -0.22 * feel + 0.11 * timeline.envelope(.announce, 156, 175, 178, 201)
        p.action.x = 0.17 * feel
      default:
        // The chest yields first. Feet skid only after the cartridge blink.
        let skid = timeline.envelope(.hit, 1, 11, 16, 36)
        let plant = timeline.envelope(.hit, 11, 17, 18, 32)
        p.position -= forward * (0.57 * skid)
        p.tilt = -0.45 * feel + 0.32 * plant
        p.action.x = 0.23 * feel + 0.18 * plant
        p.action.z = -0.25 * skid
        p.lift = 0.19 * timeline.envelope(.hit, 2, 7, 8, 15)
        p.flash = 0.25 * timeline.envelope(.hit, 0, 2, 3, 10)
        if knockout {
          p.flash += smooth(impact, 32, 61)
          p.lift += smooth(impact, 33, 78) * 0.57
          p.scale *= 1 - smooth(impact, 50, 78)
        }
      }
    }
    return true
  }
}

extension BattleInk {
  mutating func cadence(_ b: BattleBeat, _ root: V, _ target: V, _ axis: V, _ view: V) {
    let up = V(0, 1, 0)
    let side = cross(axis, up)
    let lip = root + up * 0.56 + axis * (b.side < 0 ? 0.68 : 0.39)
    switch b.move {
    case .sing:
      lullaby(b.age, lip, target, side, up, view)
    case .grassWhistle:
      reed(b.age, lip, target, axis, side, up, view)
    case .metalSound:
      scrape(b.age, lip, target, axis, up, view)
    default:
      soundBarrier(b, lip, target, axis, side, up)
    }
  }

  // Alternate high and low notes, easing into a fall at each shoulder.
  private mutating func lullaby(
    _ t: Float, _ lip: V, _ target: V, _ side: V, _ up: V, _ view: V
  ) {
    for i in 0..<3 {
      let u = (t - [Float(55), 78, 97][i]) / 97
      guard u > 0 && u < 1 else { continue }
      let sign: Float = i == 1 ? -1 : 1
      let light = smooth(u, 0, 0.12) * (1 - smooth(u, 0.69, 1))
      let right = normalize(cross(up, view))
      let vertical = cross(view, right)
      let hue = i == 1 ? V(1, 0.43, 0.63) : V(0.46, 0.48, 1)
      func path(_ f: Float) -> V {
        let flight = min(1, f / 0.72)
        let travel = flight * (1.55 - flight * (0.10 + 0.45 * flight))
        let settle = smooth(f, 0.55, 1)
        var p = lip + (target - lip) * travel
        let crest: Float = i == 1 ? 0.32 : 0.68
        p += up * (crest * sin(.pi * f) + 0.18 * travel - 0.31 * settle)
        p += side * (sign * 0.24 * sin(2 * .pi * f))
        p += right * (sign * 0.52 * smooth(f, 0.43, 0.81))
        p += view * (0.29 * settle)
        return p
      }
      var points = [V]()
      var widths = [V]()
      for j in 0...12 {
        let f = Float(j) / 12
        let q = u - min(u, 0.29) * (1 - f)
        let point = path(q)
        points.append(point)
        let normal = cross(view, path(q + 0.01) - point)
        widths.append(normal * (0.083 * sin(.pi * f) / max(0.004, length(normal))))
      }
      strip(points, widths, C(hue, 0.65 * light), 1)
      let p = path(u)
      // The stem rocks back as the note loses speed over the shoulder.
      let lean = 0.29 * cos(5 * u + Float(i))
      let r = (right - vertical * lean) * (0.106 * light)
      let h = cross(view, r)
      let ink = C(hue, 0.93 * light)
      let head = p + view * 0.012
      strip(
        [head - r, head - r * 0.6, head, head + r * 0.6, head + r],
        [.zero, h * 0.56, h * 0.73, h * 0.56, .zero], ink, 0)
      let neck = head + r * 0.78
      let tip = neck + h * 2.55
      strip([neck, tip], [r * 0.16, r * 0.16], ink, 0)
      strip(
        [tip - h * 0.25, tip + r * 0.72 - h * 0.63, tip + r - h * 1.32],
        [h * 0.25, (r + h) * 0.21, .zero], ink, 0)
    }
  }

  private mutating func reed(
    _ t: Float, _ lip: V, _ target: V, _ axis: V, _ side: V, _ up: V, _ view: V
  ) {
    let pick = smooth(t, 34, 65)
    let carry = smooth(t, 86, 147)
    let drift = smooth(t, 137, 182)
    let life = smooth(t, 21, 38) * (1 - drift)
    guard life > 0 else { return }
    let foot = lip - up * 0.48 + side * 0.22
    var center = foot + (lip - foot) * pick + (target - lip) * carry
    center += up * (0.52 * sin(.pi * carry) + 0.19 * carry - 0.53 * drift)
    center += side * (0.49 * sin(5 * carry) - 0.16 * drift)
    center += view * (0.32 * smooth(carry, 0.69, 1))
    let turn = 1.18 * pick + carry * 4.9 + drift * 2
    let spine = up * cos(turn) + side * sin(turn)
    let fold = side * cos(turn) - up * sin(turn)
    let tint = C(0.55, 0.86, 0.15, life)
    let tip = center + spine * 0.29 + axis * 0.064
    let stem = center - spine * 0.15
    let ridge = center + axis * 0.045
    quad(stem, center + fold * 0.091, tip, ridge, C(0.05, 0.29, 0.11, life), tint)
    quad(stem, ridge, tip, center - fold * 0.073, tint, C(0.93, 1, 0.41, life))
    let breath = smooth(t, 65, 79) * (1 - smooth(t, 97, 125))
    bend(axis, C(foot, 0.39 * pick * (1 - smooth(t, 47, 81))), C(center, 0.32 * breath))
    // Two fine threads peel away from the fold, faster than the blade.
    for i in 0...1 {
      let u = (t - 69 - 14 * Float(i)) / 77
      guard u > 0 && u < 1 else { continue }
      let sign: Float = i == 0 ? 1 : -1
      var points = [V]()
      var widths = [V]()
      let span = min(u, 0.48) * (1 - smooth(u, 0.74, 1))
      for j in 0...20 {
        let f = Float(j) / 20
        let q = u - (1 - f) * span
        let travel = q * (1.19 - 0.19 * q)
        let wrap = smooth(q, 0.58, 1)
        let angle = 7 * q + 2.3 * wrap
        let curl = up * cos(angle) + side * sin(angle)
        let p = lip + (target - lip) * travel + up * (0.27 * travel)
        points.append(p + curl * (sign * (0.04 + 0.32 * q + 0.14 * wrap)))
      }
      for j in points.indices {
        let tangent = points[min(20, j + 1)] - points[max(0, j - 1)]
        let normal = cross(view, tangent)
        let width: Float = i == 0 ? 0.074 : 0.048
        widths.append(normal * (width * sin(.pi * Float(j) / 20) / max(0.005, length(normal))))
      }
      let hue = i == 0 ? V(0.81, 1, 0.22) : V(0.23, 1, 0.59)
      let strength = smooth(u, 0, 0.24) * (1 - smooth(u, 0.74, 1))
      strip(points, widths, C(hue, 0.79 * strength), 1)
    }
  }

  // Two opposed strokes like sprung steel. The creases run out from the
  // middle. On arrival the wings hinge down and clamp past each other.
  private mutating func scrape(
    _ t: Float, _ lip: V, _ target: V, _ axis: V, _ up: V, _ view: V
  ) {
    let right = normalize(cross(up, view))
    let vertical = cross(view, right)
    for i in 0...1 {
      let u = (t - 63 - Float(i) * 23) / 72
      guard u > 0 && u < 1 else { continue }
      let sign: Float = i == 0 ? 1 : -1
      // Keep the teeth broadside even when looking straight down the lane.
      let pinch = smooth(u, 0.56, 0.71)
      let ring = smooth(u, 0.71, 1)
      let a = sign * (0.87 - 0.57 * pinch - 0.51 * ring)
      let rail = right * cos(a) + vertical * sin(a)
      let normal = vertical * cos(a) - right * sin(a)
      let travel = min(1, u * (1.23 + 0.52 * u))
      let center = lip + (target - lip) * travel + view * (0.41 * pinch)
      let life = smooth(u, 0, 0.14) * (1 - ring)
      let span = 0.19 + 0.39 * travel + 0.24 * pinch
      let gap = (0.08 + 0.29 * travel) * (1 - 1.28 * pinch) - 0.32 * ring
      for wing: Float in [-1, 1] {
        var points = [V]()
        var widths = [V]()
        for j in 0...10 {
          let f = Float(j) / 10
          let tooth: Float = j % 2 == 0 ? 0.068 : -0.068
          let x = span * (2 * f - 1)
          let edge = gap + tooth * (1 - 0.68 * pinch) + abs(x) * (0.21 - 0.34 * pinch)
          let p = center + rail * x + normal * (wing * edge)
          points.append(p - axis * (0.32 * abs(x) * (1 - pinch)))
          widths.append(normal * (0.085 * sin(.pi * f)))
        }
        let hue = wing > 0 ? V(0.29, 0.75, 1) : V(0.75, 0.41, 1)
        strip(points, widths, C(hue, life * 0.87), 1)
      }
    }
  }

  // A single convex pressure front. Split the grazing edge into a cold
  // leading lip and warm trailing rim, with a nearly clear pane between.
  private mutating func soundBarrier(
    _ b: BattleBeat, _ lip: V, _ target: V, _ axis: V, _ side: V, _ up: V
  ) {
    let h = b.impact
    let power = b.cadenceBreath
    let crush = b.timeline.envelope(.hit, 0, 3, 4, 10)
    let split = smooth(h, 3, 17)
    let u = min(1, max(0, (b.age - 135) / 65))
    let travel = (0.31 * u + 0.69 * u * u) * 0.92
    let through = smooth(h, 0, 5)
    let center = lip + (target - lip) * (travel + (1 - travel) * through) + axis * (0.55 * split)
    let radius = 0.105 + 0.65 * u - 0.16 * crush + 0.34 * split
    if h >= 0 && h < 19 {
      illuminate(
        Impact(
          source: C(target, h + 1), impulse: C(axis, 0.82 * (1 - smooth(h, 1, 19))),
          tint: C(0.49, 0.85, 1, 1)))
    }
    guard power > 0 else { return }
    // The trailing pressure catches the leading edge at the blink. The
    // shoulders then tear apart, dragging the grass out past either foot.
    let spread = side * (0.49 * split)
    let wake = power * split * 0.85
    bend(
      axis, C(center, power * (0.23 + 0.73 * u)),
      C(center + spread, wake), C(center - spread, wake))
    let spacing = (0.09 + 0.43 * sin(.pi * u)) * (1 - through) + 0.38 * split
    for wing: Float in [-1, 1] {
      var front = [V]()
      var rear = [V]()
      var widths = [V]()
      for j in 0...24 {
        let f = Float(j) / 24
        let a = (f - 0.5) * (2.89 - 1.34 * split)
        let out = side * (wing * cos(a)) + up * (0.78 * sin(a))
        let curve = sin(.pi * f)
        let bow = radius * (0.22 + 0.47 * (1 - curve)) * (1 - 0.84 * crush)
        let p = center + out * radius + spread * wing - axis * bow
        let bevel = (out - axis * 1.36) * (curve * (0.034 + 0.109 * u + 0.054 * crush))
        front.append(p)
        rear.append(p + bevel * 1.18 - axis * (spacing * curve))
        widths.append(bevel * 0.71)
        if j > 0 {
          let pane = C(0.12, 0.34, 0.57, (0.115 + 0.23 * crush) * power * curve)
          quad(front[j - 1], rear[j - 1], rear[j], p, pane, pane)
        }
      }
      strip(front, widths, C(0.16, 0.81, 1, power), 1)
      strip(rear, widths, C(1, 0.39, 0.21, 0.64 * power), 1)
    }
  }
}
