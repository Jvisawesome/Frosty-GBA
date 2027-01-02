import simd

// One intake. Stop the shoulders before the last flecks settle, then
// plant, open and hold the line of sight through the glint.
private struct FocusBreath {
  let load, push, stamp, still: Float
  var crouch: Float { load + 0.32 * stamp }
  var advance: Float { -0.096 * crouch + 0.12 * push + 0.066 * still }

  init(_ clock: MoveTimeline) {
    load = clock.envelope(.announce, 8, 92, 114, 130)
    stamp = clock.envelope(.announce, 108, 115, 116, 124)
    push = clock.envelope(.announce, 116, 130, 132, 148)
    still = clock.envelope(.announce, 125, 145, 158, 196)
  }
}

extension BattleBeat {
  // Leave room for a late HP write. If there is none, let go before the
  // announcement expires. Age stops at contact but the pendulum must not.
  fileprivate var confusionPull: Float {
    timeline.envelope(.announce, 76, 119, 220, 260)
  }

  // One broad swing, then arrest the turn with the torso still wound up.
  fileprivate var confusionTurn: Float {
    let t = age + max(0, impact)
    return 1.32 * smooth(t, 79, 117) - 2.36 * smooth(t, 117, 180)
  }

  func posePsyche(_ p: inout Pose, forward: V2, casting: Bool) -> Bool {
    switch move.rawValue {
    case "focus energy":
      guard casting else { return true }
      let breath = FocusBreath(timeline)
      let crouch = breath.crouch
      let reach = breath.push
      let lock = breath.still
      p.action.x = 0.26 * crouch
      p.action.y = 0.69 * reach + 0.17 * lock
      p.tilt = 0.16 * crouch - 0.18 * reach + 0.073 * lock
      p.yaw += 0.21 * breath.load - 0.12 * reach - 0.15 * lock
      p.position += forward * breath.advance
      p.lift = 0.012 * crouch + 0.071 * reach + 0.016 * lock
      p.flash = 0.08 * reach + 0.15 * timeline.envelope(.announce, 128, 132, 133, 142)
    case "confusion":
      let h = impact
      let hold = confusionPull * (1 - smooth(h, 1, 11))
      if casting {
        let gather = timeline.envelope(.announce, 6, 39, 45, 63) * (1 - smooth(h, 0, 9))
        let cast = timeline.envelope(.announce, 44, 64, 70, 104) * (1 - smooth(h, 0, 12))
        let stride = timeline.envelope(.announce, 45, 90, 220, 260) * (1 - smooth(h, 12, 30))
        let release = timeline.envelope(.hit, 0, 6, 7, 18)
        let catchWeight = timeline.envelope(.hit, 10, 18, 20, 32)
        let scalar19: Float = -0.085 * gather + 0.41 * stride + 0.06 * cast - 0.05 * release
        p.position += forward * scalar19
        p.tilt = -0.14 * gather + 0.19 * cast - 0.085 * hold - 0.21 * release + 0.09 * catchWeight
        p.yaw += 0.32 * gather - 0.18 * cast + 0.12 * release
        p.lift = 0.045 * gather + 0.14 * cast + 0.03 * hold + 0.067 * release + 0.074 * catchWeight
        p.action.x = 0.19 * gather + 0.12 * catchWeight
        p.action.y = 0.74 * cast + 0.33 * hold
        p.flash = 0.21 * cast
      } else if !missed {
        // Draw the feet off the turf, turn the shoulders against the pull,
        // then whip back through the other side when the knot breaks.
        let phase = confusionTurn
        let sway = sin(phase) * hold
        let pinch = timeline.envelope(.hit, 0, 3, 4, 10)
        let flight = min(1, max(0, (h - 2) / 14))
        let arc = 4 * flight * (1 - flight)
        let back = smooth(h, 17, 34)
        let catchWeight = timeline.envelope(.hit, 12, 17, 18, 26)
        let step = 4 * back * (1 - back)
        let drag = confusionPull * (1 - smooth(h, 4, 17))
        let thrown = smooth(h, 6, 17) - back
        let flank = V2(forward.y, -forward.x)
        p.position += forward * (0.68 * drag + 0.055 * pinch - 0.16 * thrown)
        p.position += flank * (0.083 * sway - 0.13 * arc + 0.043 * step)
        p.lift = (0.24 + 0.061 * cos(phase)) * hold + 0.29 * arc + 0.113 * step
        p.tilt = 0.18 * sway + 0.19 * pinch - 0.29 * arc + 0.10 * step
        p.yaw += -0.37 * sway - 0.23 * pinch + 0.49 * arc - 0.14 * step
        p.action.z = 0.14 * sway - 0.23 * arc + 0.083 * step
        p.action.x = 0.24 * pinch + 0.22 * catchWeight
        p.flash = 0.28 * timeline.envelope(.hit, 0, 3, 5, 11)
        if knockout {
          p.lift += 0.47 * smooth(h, 33, 77)
          p.flash += smooth(h, 30, 59)
          p.scale *= 1 - smooth(h, 50, 78)
        }
      }
    default: return false
    }
    return true
  }
}

extension BattleInk {
  mutating func drawPsyche(
    _ beat: BattleBeat, root: V, target: V, view: V, right: V, vertical: V, axis: V
  ) -> Bool {
    switch beat.move.rawValue {
    case "confusion":
      if !beat.missed { confusion(beat, root, target, axis, view) }
    case "focus energy":
      if !beat.missed { focusEnergy(beat, root, axis, view) }
    default: return false
    }
    return true
  }

  // The supplied target is the pitched, translated .52 socket. Recover
  // its position at the HP edge so the light and fragments don't skate
  // backwards with the victim. This also works when a display tick skips 0.
  private func confusionContact(_ beat: BattleBeat, _ target: V, _ axis: V) -> V {
    guard beat.impact > 0 else { return target }
    func offset(_ sample: BattleBeat) -> V {
      var p = Pose(position: .zero, yaw: atan2(-axis.x, -axis.z))
      _ = sample.posePsyche(&p, forward: V2(-axis.x, -axis.z), casting: false)
      let reach = 0.52 * sin(p.tilt)
      let foot = V(p.position.x, p.lift, p.position.y)
      return foot + V(sin(p.yaw) * reach, 0.52 * cos(p.tilt), cos(p.yaw) * reach)
    }
    var start = beat
    start.contact = 0
    return target + (offset(start) - offset(beat))
  }

  private mutating func confusion(
    _ beat: BattleBeat, _ root: V, _ target: V, _ axis: V, _ view: V
  ) {
    let t = beat.age
    let h = beat.impact
    guard h < 35 else { return }
    let up = V(0, 1, 0)
    let side = cross(axis, up)
    let time = t + max(0, h)
    let flight = smooth(t, 47, 99)
    let close = smooth(h, 0, 4)
    let travel = flight + (1 - flight) * close
    let arch = 4 * travel * (1 - travel)
    // As the hold runs out the loop slips off the front of the body.
    // A late hit still releases it, with less energy left in the shards.
    let spent = smooth(t, 217, 259)
    let bloom = smooth(t, 14, 48) * (1 - spent)
    let weight = bloom + (1 - bloom) * close
    let from = root + axis * 0.54 + up * 0.84
    let socket = confusionContact(beat, target, axis) + up * 0.155
    let to = socket - axis * (0.17 + 0.35 * spent)
    let middle = from + (to - from) * travel + up * (0.24 * arch)
    let tint = C(0.72, 0.085, 1, 1)
    let breakaway = smooth(h, 3, 22)
    if h >= 0 {
      let strike = normalize(axis - up * 0.32)
      illuminate(
        Impact(source: C(socket - axis * 0.27, h + 1), impulse: C(strike, 0.94), tint: tint))
    } else if weight > 0 {
      illuminate(Impact(tint: tint))
    }
    let tug = beat.confusionPull
    let twist = beat.confusionTurn
    let wave = middle + side * (0.16 * sin(twist) * tug)
    let kick = beat.timeline.envelope(.hit, 2, 7, 9, 27)
    let ground = V(to.x, 0.048, to.z)
    bend(
      axis, C(wave, weight * (0.095 + 0.37 * arch) * (1 - close)),
      C(to + axis * (1.16 * breakaway), 0.39 * kick), C(ground, 0.11 * tug * (1 - close)))
    guard weight > 0 else { return }

    // The loose grass hangs in the same field as the victim. Release the
    // blades in sequence so the last ones fall after the feet come down.
    for i in 0..<11 {
      let k = Float(i)
      let fall = min(1, max(0, (h - 2 - k * 0.53) / (19 + 6 * cos(k))))
      let lift = smooth(tug, 0.031 * k, 0.65 + 0.032 * k)
      guard lift > 0 && fall < 1 else { continue }
      let angle = k * 2.4 - 0.53 * twist + 0.78 * fall
      let ray = side * sin(angle) + axis * cos(angle)
      let rise = lift * (0.31 + 0.17 * sin(k + angle)) * (1 - fall * fall)
      let p = ground + ray * (0.51 + 0.14 * fall) + up * rise
      let spin = angle * 2.7 + 6 * fall
      let size = 0.076 * lift * (1 - smooth(fall, 0.72, 1))
      let blade = (ray * cos(spin) + up * sin(spin)) * size
      let edge = cross(up, ray) * (size * 0.29)
      let rib = p + (up * cos(spin) - ray * sin(spin)) * (size * 0.22)
      let sun = C(0.66, 0.92, 0.13, 1)
      let shade = C(0.085, 0.26, 0.049, 1)
      quad(p - blade, p + edge, p + blade, rib, shade, sun)
      quad(p - blade, rib, p + blade, p - edge, sun, shade)
    }

    // A saddle curve crosses itself only in projection. Two light pulses
    // chase one another around the undulations. Draw the distant half first
    // since ink tests against the scene but doesn't write its own depth.
    let size = weight * (1 - 0.53 * close) * (1 - 0.38 * spent)
    let span = (0.45 + 0.11 * travel + 0.32 * arch) * size
    let depth = (0.32 + 0.24 * travel) * size
    // Counter-rotate the high and low folds about the suspended body.
    // The long lobe winds past the short one before the pinch reverses it.
    let wind = 0.68 * twist + 0.71 * close
    let bank = 0.17 * sin(wind)
    let turn = 0.065 * min(time, 112) + wind + 0.018 * max(0, time - 112)
    let step = Float.pi / 8
    var ridge = [V]()
    var widths = [V]()
    for i in 0..<16 {
      let k = Float((i + (dot(side, view) > 0 ? 8 : 0)) % 16)
      let mid = (k + 0.5) * step
      let out = axis * cos(mid) + side * sin(mid)
      let tangent = side * cos(mid) - axis * sin(mid)
      // Each segment keeps its portion of the curve through the pinch,
      // then spins off on its own tangent, losing height under gravity.
      let u = max(0, (h - 3) / (23 + 7 * sin(k * 4.1)))
      guard u < 1 else { continue }
      let fly = u * (2 - u) * (1 - 0.35 * spent)
      let cut = smooth(u, 0, 0.38)
      let toss = u * (1.43 + 0.36 * cos(k * 2.4) - 1.35 * u)
      let sweep = 0.43 + 0.19 * cos(mid - wind)
      let drift = (out * 0.53 + tangent * sweep - axis * 0.09) * fly + up * toss
      let alpha = weight * (1 - smooth(u, 0.42, 1))
      let spin = mid + 8 * u
      let shard = tangent * cos(spin) + up * sin(spin)
      let peak = cos(2 * (mid - turn))
      let shine = smooth(peak, 0.28, 1)
      let pink = 0.5 + 0.5 * sin(mid - turn)
      let shadow = C(0.16 + 0.44 * pink, 0.013, 0.49, alpha * 0.91)
      let bright = C(0.25 + 0.75 * pink, 0.18 + 0.49 * shine, 1 - 0.24 * pink, alpha)
      let frost = C(0.89, 0.87, 1, alpha)
      ridge.removeAll(keepingCapacity: true)
      widths.removeAll(keepingCapacity: true)
      var lo = V.zero
      var hi = V.zero
      for j in 0...6 {
        let f = Float(j) / 6
        let a = mid + (f - 0.5) * step * (1 - cut)
        let radial = axis * cos(a) + side * sin(a)
        let fold = sin(2 * a - wind)
        let lobe = 1 + 0.17 * travel * cos(a + wind)
        let rise = size * (0.32 * fold + bank * cos(a) + 0.084 * sin(a + wind))
        let along = axis * (span * cos(a) * lobe)
        let across = side * (depth * sin(a) * lobe)
        let shear = (side * cos(a) - axis * sin(a)) * (0.16 * wind * fold * size)
        let ring = along + across + up * rise + shear
        let p = middle + ring + drift + shard * ((f - 0.5) * 0.29 * cut)
        let roll = a + 0.64 * sin(turn)
        let width = up * cos(roll) + radial * sin(roll)
        let bevel = radial * cos(roll) - up * sin(roll)
        let taper = 1 - cut * abs(2 * f - 1)
        let edge = width * ((0.062 + 0.019 * cos(2 * (a - turn))) * taper * alpha)
        let crest = p + bevel * (0.036 * taper * alpha)
        if let prev = ridge.last {
          quad(lo, p - edge, crest, prev, shadow, bright)
          quad(prev, crest, p + edge, hi, frost, bright)
        }
        lo = p - edge
        hi = p + edge
        ridge.append(crest)
        widths.append(edge * 1.22)
      }
      if shine > 0 {
        strip(ridge, widths, C(0.24, 0.77, 1, shine * alpha), 1)
      }
    }
  }

  private mutating func focusEnergy(_ beat: BattleBeat, _ root: V, _ axis: V, _ view: V) {
    let t = beat.age
    guard t > 12 && t < 154 else { return }
    let up = V(0, 1, 0)
    let side = cross(axis, up)
    let right = normalize(cross(up, view))
    let vertical = cross(view, right)
    let breath = FocusBreath(beat.timeline)
    let foot = V(root.x, 0.049, root.z) - axis * breath.advance
    let amber = C(1, 0.37, 0.022, 1)
    let heel = t - 115
    let stamp = heel >= 0 && heel < 19 ? C(foot + up * 0.07, heel + 1) : C.zero
    illuminate(Impact(source: stamp, impulse: C(up, 0.46), tint: amber))

    // The grass uses horizontal distance. Keep the reverse front below
    // ground so its negative light cannot darken the caster.
    let inhale = beat.timeline.envelope(.announce, 14, 78, 107, 122)
    let offset = axis * (0.97 - 0.69 * breath.load)
    let gust = smooth(heel, 0, 24)
    let snap = beat.timeline.envelope(.announce, 127, 132, 133, 143)
    let sight = axis * 0.64 + up * 0.94
    let brow = root + sight + view * (0.38 + max(0, -dot(axis, view)) * 0.58)
    bend(
      axis, C(foot - offset, 0.29 * inhale), C(foot + offset - up * 1.48, -0.25 * inhale),
      C(foot + axis * (0.92 * gust), 1.28 * gust * (1 - gust)))

    // Each fleck draws a short gold wake along its own path. As the
    // caster holds still the wakes contract into upright needles.
    for i in 0..<6 {
      let k = Float(i)
      let a = k * (.pi / 3) + 0.36
      let ray = axis * cos(a) + side * sin(a)
      let across = cross(up, ray)
      let near = smooth(dot(ray, view), 0.15, 0.95)
      let start = 14 + 7 * k
      let settle = 94 + 2 * k
      let gain = smooth(t, start, start + 16) * (1 - smooth(t, 122, 131))
      guard gain > 0 else { continue }
      let height = (0.76 + 0.24 * cos(3 * a) + 0.09 * sin(a)) * (1 - 0.45 * near)
      let align = smooth(t, 76, settle)
      let pull = smooth(t, 114 + k, 132)
      func point(_ tick: Float) -> V {
        let draw = smooth(tick, start, settle)
        let rise = smooth(tick, start + 21, settle)
        let radius = 1.18 - 0.71 * draw
        let sweep = across * (0.34 * (1 - draw))
        let point = foot + ray * radius + sweep + up * (0.06 + height * rise)
        return point + (brow - point) * smooth(tick, 114 + k, 132)
      }
      let light = gain * (0.54 + 0.34 * align)
      let gold = C(1, 0.48, 0.022, light)
      let hot = C(1, 0.96, 0.59, light)
      var line = [V]()
      var widths = [V]()
      for j in 0...8 {
        let f = Float(j) / 8
        let delay = (1 - f) * (16 - 10 * align)
        let p = point(t - delay) - up * (0.14 * align * (1 - f) * (1 - pull))
        let direction = point(t - delay + 1) - point(t - delay) + up * (0.022 * align)
        let normal = cross(view, direction)
        let width = (0.026 + 0.013 * align) * gain * 4 * f * (1 - f)
        line.append(p)
        widths.append(normal * (width / max(0.001, length(normal))))
      }
      strip(line, widths, gold, 1)
      let p = point(t)
      let tip = vertical * (0.045 * gain)
      let edge = right * (0.022 * gain)
      quad(p - tip, p + edge, p + tip, p - edge, gold, hot)
    }

    // A short, lens-facing glint keeps the core visible from either side.
    let core = beat.timeline.envelope(.announce, 124, 132, 134, 153)
    guard core > 0 else { return }
    let long = right * 0.985 + vertical * 0.17
    let short = cross(view, long)
    for ray in [long, -long, short, -short] {
      let reach: Float = abs(dot(ray, long)) > 0.5 ? 0.49 : 0.26
      let tip = brow + ray * (0.062 * core + reach * snap)
      let edge = cross(view, ray) * (0.047 * core)
      let warm = C(1, 0.52, 0.035, core)
      let white = C(1, 1, 0.88, core)
      quad(brow - edge, brow - ray * (0.042 * core), brow + edge, tip, warm, white)
      strip([brow, tip], [edge * 2, .zero], C(1, 0.81, 0.17, core), 1)
    }
  }
}
