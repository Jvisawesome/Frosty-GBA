import Foundation
import simd

extension BattleBeat {
  // Hold the crouch through printing. The first swing takes due below
  // the measured span. On a rejected repeat, unwind without throwing.
  mutating func holdDoom(_ currentMove: Int32, _ due: Float) -> Bool {
    guard !missed, scriptMove != 0, age <= 34,
      let span = StrikeClock.lengths[.doomDesire], due > span
    else { return false }
    if currentMove == scriptMove {
      age = min(34, age + 1)
    } else {
      age = age > 2 ? age - 2 : statusDuration
    }
    return true
  }

  // The second page names the recipient, even if the original caster has
  // switched out. The ROM owns the intervening turns and the eventual blink.
  static func doomArrival(_ text: String) -> BattleBeat? {
    guard text.hasSuffix(" took the DOOM DESIRE attack!") else { return nil }
    let far = text.hasPrefix("Wild ") || text.hasPrefix("Foe ")
    var reveal = BattleBeat(move: .doomDesire, side: far ? 1 : -1)
    reveal.doomCasting = false
    return reveal
  }

  static func doomBlink(_ f: BattleFrame) -> Bool {
    guard f.move == 0, f.target == 1 - f.attacker else { return false }
    let target = f.target == 1 ? f.battlers.1 : f.battlers.0
    guard
      target.command == BattleHitAnimation
        || (target.command == BattleHealthBar && target.barDamage > 0)
    else { return false }
    let page = Duel.text(f.text).replacingOccurrences(of: "\n", with: " ")
    return doomArrival(page)?.side == (f.attacker == 0 ? 1 : -1)
  }

  func poseNightfall(_ p: inout Pose, forward: V2, casting: Bool) -> Bool {
    let h = missed ? -1 : impact
    let clock = timeline
    let across = V2(-forward.y, forward.x)
    let wait = (1 - smooth(age, 220, 261)) * (1 - smooth(h, 0, 7))
    switch move {
    case .nightShade:
      if casting {
        // Spill the shadow off the outside foot. Unwind against its rise.
        let sink = clock.envelope(.announce, 8, 42, 47, 77) * wait
        let sweep = clock.envelope(.announce, 45, 78, 91, 145) * wait
        let tower = smooth(age, 96, 169) * wait
        let cut = clock.envelope(.hit, 0, 5, 7, 24)
        p.position += across * (0.09 * sink - 0.14 * sweep)
        p.position += forward * (0.19 * sweep + 0.12 * cut)
        p.yaw += 0.43 * sink - 0.37 * sweep + 0.13 * tower
        p.tilt += 0.25 * sink - 0.18 * tower + 0.26 * cut
        p.action.x += 0.21 * sink + 0.16 * cut
        p.action.y += 0.36 * tower
      } else {
        let fold = clock.envelope(.hit, 2, 6, 9, 22)
        let twist = clock.envelope(.hit, 4, 11, 13, 33)
        p.action.x += 0.32 * fold
        p.tilt += 0.29 * fold - 0.16 * twist
        p.yaw -= 0.31 * twist
        p.position += across * (0.13 * twist)
        p.flash += 0.19 * fold
      }
    case .dreamEater:
      if casting {
        let inhale = clock.envelope(.announce, 6, 39, 44, 71) * wait
        let reach = smooth(age, 42, 89) * wait
        let draw = smooth(age, 118, 192) * wait
        let tug = clock.envelope(.hit, 1, 9, 11, 23)
        let catchBack = clock.envelope(.hit, 23, 28, 29, 37)
        let swallow = clock.envelope(.hit, 27, 31, 32, 37)
        let scalar14: Float = 0.28 * reach - 0.16 * draw - 0.14 * tug - 0.09 * catchBack
        p.position += forward * scalar14
        p.tilt += -0.21 * inhale + 0.27 * reach - 0.22 * draw - 0.29 * tug + 0.17 * swallow
        p.yaw += 0.18 * reach - 0.27 * draw
        p.action.y += 0.42 * reach + 0.36 * tug
        p.action.x += 0.19 * swallow
        p.lift += 0.065 * catchBack
        p.flash += 0.16 * catchBack
      } else {
        // Lift towards the thief, then slip free and drop back into sleep.
        let pluck = clock.envelope(.hit, 0, 8, 9, 19)
        let slump = clock.envelope(.hit, 14, 19, 21, 35)
        p.position += forward * (0.19 * pluck - 0.054 * slump)
        p.lift += 0.15 * pluck
        p.tilt -= 0.23 * pluck - 0.22 * slump
        p.action.x += 0.23 * slump
        p.flash += 0.13 * pluck
      }
    case .doomDesire:
      if casting && doomCasting {
        let kneel = clock.envelope(.announce, 6, 34, 38, 53)
        let throwUp = clock.envelope(.announce, 37, 54, 58, 84)
        let plant = clock.envelope(.announce, 73, 84, 86, 115)
        p.tilt += 0.29 * kneel - 0.35 * throwUp + 0.14 * plant
        p.yaw += 0.29 * kneel - 0.16 * throwUp
        p.lift += 0.24 * throwUp
        p.action.x += 0.24 * kneel + 0.18 * plant
        p.action.y += 0.51 * throwUp
      } else if !casting && !doomCasting {
        let pin = clock.envelope(.hit, 3, 6, 10, 22)
        let bounce = clock.envelope(.hit, 10, 16, 17, 26)
        let settle = clock.envelope(.hit, 21, 26, 27, 37)
        p.position -= forward * (0.16 * pin + 0.23 * bounce + 0.1 * settle)
        p.action.x += 0.41 * pin + 0.16 * settle
        p.tilt += 0.27 * pin - 0.22 * bounce + 0.09 * settle
        p.lift += 0.18 * bounce
        p.flash += 0.33 * pin
      }
    default: return false
    }
    if !casting && knockout && h >= 0 {
      p.flash += smooth(h, 32, 61)
      p.lift += 0.57 * smooth(h, 33, 78)
      p.scale *= 1 - smooth(h, 50, 78)
    }
    return true
  }
}

extension BattleInk {
  mutating func nightfall(
    _ beat: BattleBeat, _ root: V, _ target: V, _ axis: V,
    _ view: V, _ right: V, _ vertical: V
  ) {
    let t = beat.age
    let h = beat.impact
    let up = V(0, 1, 0)
    let flank = V(-axis.z, 0, axis.x)
    let fade = 1 - smooth(t, 220, 261)
    switch beat.move {
    case .nightShade:
      // A single pool runs past the feet and turns upright on the far lip.
      // Its two torn hems lag the crown as it pitches over the shoulders.
      let dark = smooth(t, 17, 48) * fade * (1 - smooth(h, 5, 18))
      guard dark > 0 else { return }
      let floor = V(target.x, 0.034, target.z)
      let run = smooth(t, 46, 117)
      let high = smooth(t, 94, 166)
      let fall = smooth(h, 0, 8)
      let foot = V(root.x, 0.034, root.z)
      let rise = high * (1 - fall)
      let rim = foot + (floor - foot) * run + axis * (0.32 + 0.16 * run)
      let base = rim - right * (beat.side * (0.24 * rise + 0.062 * run))
      let sway = sin(beat.running * 0.072)
      for i in -1...1 {
        let s = Float(i)
        var line = [V]()
        var widths = [V]()
        for j in 0...12 {
          let u = Float(j) / 12
          let curl = u * u
          let height = (1.61 - 0.34 * abs(s)) * rise * u
          let trail = (1 - rise) * (0.59 + 0.88 * sin(.pi * run) + 0.7 * fall)
          let drift = 0.12 * sin(6 * u - beat.running * 0.084) * u
          let x = s * (0.21 + 0.17 * rise) + drift + 0.15 * sway * curl
          let z = trail * (u - 0.23) + curl * (0.39 * rise + fall * 0.51)
          // First the crown buckles, then the torn hems rake the near
          // shoulder and pull the shadow back across the victim's feet.
          let hook = sin(.pi * fall) * curl
          let clutch = (view * 0.49 - axis * 0.28 + up * 0.23) * hook
          line.append(base + flank * x - axis * z + up * height + clutch)
          let width = (0.26 - 0.09 * abs(s)) * sin(.pi * u) * dark
          widths.append(flank * width)
        }
        strip(line, widths, C(0.065, 0.028, 0.14, dark * 0.84), 0)
        if i != 0 {
          let edge = zip(line, widths).map { $0 + $1 * s }
          strip(edge, widths.map { $0 * 0.31 }, C(0.51, 0.17, 0.93, dark * 0.78), 1)
        }
      }
      let gaze = smooth(t, 145, 171) * (1 - smooth(h, 0, 4)) * fade
      if gaze > 0 {
        let brow = base - axis * 0.32 + up * (1.18 * rise) + flank * (0.09 * sway)
        for s: Float in [-1, 1] {
          let eye = brow + right * (s * 0.14) + view * 0.21
          let slant = right * (s * 0.108) + vertical * 0.06
          arcLight(eye, view, 0.16, C(1, 0.018, 0.28, 0.68 * gaze))
          strip(
            [eye - slant, eye, eye + slant], [.zero, vertical * (0.087 * gaze), .zero],
            C(1, 0.17, 0.48, gaze), 1)
        }
      }
      let rake = MoveSculpt.arc(h, 1, 16)
      if rake > 0 {
        // Two curling hooks close like a trap, leaving the head readable.
        let pull = smooth(h, 1, 14)
        for s: Float in [-1, 1] {
          var hook = [V]()
          var span = [V]()
          for j in 0...14 {
            let u = Float(j) / 14
            let a = u * 2.75 + pull * 1.84
            let side = right * (s * (0.43 * sin(a) + 0.089)) - view * (0.44 * cos(a))
            let y = (1 - u) * (1 - pull) + 0.24 * sin(.pi * u)
            hook.append(floor + side + up * (0.14 + y))
            span.append(vertical * (0.115 * sin(.pi * u) * rake))
          }
          strip(hook, span, C(0.078, 0.009, 0.17, 0.84 * rake), 0)
          let lip = zip(hook, span).map { $0 + $1 }
          strip(lip, span.map { $0 * 0.42 }, C(0.74, 0.105, 1, rake), 1)
        }
      }
      bend(-axis, C(base - axis * fall, dark * (0.26 + 0.52 * fall)))
    case .dreamEater:
      let mouth = root + axis * 0.32 + up * 0.61
      let pillow = target - axis * 0.34 + up * 0.23
      // A hooked filament skims low and curls round the sleeper. Only the
      // blink detaches a pearl. Its high return cuts across the old path.
      let close = smooth(h, 0, 5)
      let reach = smooth(t, 39, 144) * (1 - close) + close
      let thread = smooth(t, 26, 52) * fade * (1 - smooth(h, 2, 13))
      if thread > 0 {
        var path = [V]()
        var widths = [V]()
        for i in 0...24 {
          let f = Float(i) / 24
          let u = f * reach
          let travel = min(1, u * 1.55)
          let angle = max(0, u - 0.645) * 14
          let bow = sin(.pi * travel)
          var point = mouth + (pillow - mouth) * travel
          point += flank * (0.29 * bow + 0.34 * sin(angle))
          point += axis * (0.24 * (1 - cos(angle)))
          let scalar15: Float = 0.35 * (u - bow) + 0.054 * sin(8 * u - beat.running * 0.09)
          point += up * scalar15
          path.append(point)
          let scalar16: Float = 0.058 + 0.107 * f
          widths.append(vertical * scalar16 * sin(.pi * f))
        }
        strip(path, widths, C(0.78, 0.24, 0.75, thread * 0.76), 1)
        // A pulse travels down the hook and coalesces over the sleeper.
        let dream = path[24]
        let gather = smooth(t, 77, 143) * thread
        arcLight(dream, view, 0.21 * gather, C(0.65, 0.27, 1, 0.62 * gather))
        sealGleam(dream, view, gather * (0.126 + 0.036 * sin(beat.running * 0.14)))
      }
      guard h > 0 && h < 31 else { return }
      func flight(_ frame: Float) -> V {
        let u = smooth(frame, 6, 27)
        let loft = smooth(frame, 0, 10) * (1 - smooth(frame, 11, 26))
        let turn = sin(.pi * u)
        return pillow + (mouth - pillow) * u + up * (0.66 * loft) - flank * (0.38 * turn)
      }
      let pearl = flight(h)
      let size = smooth(h, 0, 7) * (1 - smooth(h, 23, 29))
      var path = [V]()
      var widths = [V]()
      for i in 0...10 {
        let u = Float(i) / 10
        path.append(flight(h - 9 * (1 - u)))
        widths.append(vertical * (0.14 * u * (1 - smooth(h, 24, 31))))
      }
      strip(path, widths, C(0.24, 0.86, 0.91, 0.77), 1)
      // The stolen pearl turns over inside a waxing crescent. Let the
      // crescent close around the mouth as the colour warms on the catch.
      let catchLight = smooth(h, 19, 26)
      let tint = V(0.21, 0.85, 1) + V(0.48, 0.15, -0.63) * catchLight
      arcLight(pearl, view, 0.375 * size, C(tint, 0.78 * size))
      let r = 0.114 * size
      var jewel = MoveSculpt(view)
      let ice = MoveSculpt.Skin(V(0.17, 0.11, 0.52), tint, V(0.72, 0.96, 1), 1)
      jewel.ball(pearl, right * r, vertical * (1.21 * r), view * r, ice)
      jewel.paint(&self)
      var rim = [V]()
      var span = [V]()
      for j in 0...18 {
        let u = Float(j) / 18
        let angle = 4.12 * u + h * 0.164
        let ray = right * cos(angle) + vertical * sin(angle)
        rim.append(pearl + ray * (0.215 * size))
        span.append(ray * (0.066 * sin(.pi * u) * size))
      }
      strip(rim, span, C(tint, size), 1)
      sealGleam(rim[17], view, 0.093 * size)
      let sip = MoveSculpt.arc(h, 20, 31)
      if sip > 0 {
        illuminate(Impact(source: C(mouth, 100.51), impulse: C(up, 0.61 * sip), tint: C(tint, 1)))
      }
    case .doomDesire:
      doomStar(beat, root, target, axis, right, vertical)
    default: break
    }
  }

  private mutating func doomStar(
    _ b: BattleBeat, _ root: V, _ target: V,
    _ axis: V, _ right: V, _ vertical: V
  ) {
    let up = V(0, 1, 0)
    let t = b.age
    let h = b.impact
    let cast = b.doomCasting
    let rise = smooth(t, 39, 83)
    let drop = smooth(h, 0, 4)
    // The reveal has its own long controller animation. Hoist the star,
    // turn it edge-on and lower it into line before the blink unlocks it.
    let aim = smooth(t, 184, 294)
    let open =
      cast
      ? smooth(t, 12, 39) * (1 - smooth(t, 56, 90))
      : smooth(t, 28, 98) * (1 - smooth(t, 363, 397)) * (1 - drop)
    let height: Float = cast ? 1.06 : 0.68 + 0.59 * smooth(t, 34, 162) - 0.34 * aim
    let crown = target + up * height - axis * 0.24
    if open > 0 {
      let socket = root + axis * 0.39 + up * 0.74
      let mark = cast ? socket + (crown - socket) * rise + up * (0.39 * sin(.pi * rise)) : crown
      let turn = cast ? 1.57 * rise : -1.57 * (1 - smooth(t, 28, 152)) + 1.57 * aim
      let fold: Float = cast ? 1 : 1 - 0.82 * aim
      for i in 0..<4 {
        let a = turn + Float(i) * .pi / 2
        let spoke =
          right * (cos(a) * fold) + vertical * sin(a) + axis * (cos(a) * (1 - fold) * 0.42)
        let edge = vertical * cos(a) - right * sin(a)
        let inner = mark + spoke * (0.055 * open)
        let hinge = mark + spoke * (0.19 * open) - axis * (0.17 * (1 - open))
        let tip = mark + spoke * (0.45 * open)
        let bevel = edge * (0.087 * open)
        quad(
          inner, hinge - bevel, tip, hinge + bevel,
          C(0.52, 0.26, 0.09, open), C(1, 0.88, 0.51, open))
        strip([inner, hinge, tip], [.zero, bevel * 0.39, .zero], C(1, 0.84, 0.41, open), 1)
      }
    }
    guard !cast, h > 0, h < 22 else { return }
    let floor = V(target.x, 0.04, target.z)
    let point = crown + (floor - crown) * drop
    let tail = crown + (floor - crown) * smooth(h, 5, 12)
    let hot = 1 - smooth(h, 5, 12)
    if hot > 0 {
      let mid = tail + (point - tail) * 0.6
      strip(
        [tail, mid, point], [.zero, right * 0.21, right * 0.05],
        C(1, 0.68, 0.19, hot), 1)
    }
    let press = smooth(h, 3, 5) * (1 - smooth(h, 7, 22))
    if press > 0 {
      let flank = V(-axis.z, 0, axis.x)
      let r = 0.16 + 0.81 * (1 - powf(1 - smooth(h, 3, 22), 3))
      for s: Float in [-1, 1] {
        let end = floor + flank * (s * r)
        strip(
          [floor, (floor + end) * 0.5, end], [.zero, axis * (0.16 * press), .zero],
          C(1, 0.78, 0.32, press), 1)
      }
      bend(axis, C(floor, press))
    }
  }
}
