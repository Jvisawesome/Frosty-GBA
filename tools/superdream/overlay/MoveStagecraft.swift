import simd

// Directed status moves. The rig, footwork and ink all listen to the used-line
// clock. A clap or a checked step never implies a cartridge damage edge.
private func gesture(_ t: Float, _ a: Float, _ b: Float, _ c: Float, _ d: Float) -> Float {
  smooth(t, a, b) * (1 - smooth(t, c, d))
}

private func strutStep(_ t: Float, _ plant: Float) -> Float {
  let u = min(1, max(0, (t - plant + 18) / 18))
  return 4 * u * (1 - u)
}

private let applause: [(open: Float, clap: Float, end: Float)] = [
  (31, 54, 65), (65, 75, 92), (92, 110, 133),
]

private func tormentGrip(_ t: Float) -> Float {
  gesture(t, 81, 91, 94, 109) + gesture(t, 116, 124, 130, 151)
}

extension BattleBeat {
  var stagecraftVoice: Float {
    if missed { return 0 }
    switch move {
    case .swagger: return gesture(age, 74, 86, 108, 141) * 0.68
    case .encore:
      return applause.reduce(Float(0)) { voice, stroke in
        let t = age - stroke.clap
        return voice + 0.44 * gesture(t, -6, 0, 1, 11)
      }
    case .torment: return gesture(age, 43, 52, 65, 95) * 0.84
    case .flatter: return gesture(age, 41, 58, 66, 91) * 0.35
    default: return 0
    }
  }

  var stagecraftResponse: Float {
    if missed { return 0 }
    switch move {
    case .swagger: return gesture(age, 91, 101, 117, 150) * 0.48
    case .torment: return gesture(age, 85, 91, 122, 164) * 0.77
    default: return 0
    }
  }

  private func stagecraftPlant(_ p: inout Pose, _ pitch: Float, _ bank: Float) {
    p.tilt += pitch
    p.action.z += bank
    p.lift += 0.19 * abs(sin(pitch)) + 0.12 * abs(sin(bank))
  }

  func swaggerStrut(_ p: inout Pose, _ f: V2, _ casting: Bool) {
    let t = age
    let across = V2(-f.y, f.x)
    if casting {
      // Two long high steps. The shoulders oppose the leading foot, then
      // hang back over the second plant while the chest comes through.
      let first = strutStep(t, 43)
      let second = strutStep(t, 73)
      let set = gesture(t, 12, 25, 26, 36)
      let stamp = gesture(t, 40, 45, 46, 54) + gesture(t, 70, 75, 77, 86)
      let proud = gesture(t, 74, 87, 119, 152)
      let chin = gesture(t, 77, 85, 88, 105)
      let lead = gesture(t, 26, 43, 151, 171) + gesture(t, 56, 73, 137, 154)
      let roll = gesture(t, 18, 36, 44, 60) - gesture(t, 48, 67, 78, 105)
      p.position += f * (0.16 * lead - 0.075 * set) + across * (0.126 * roll)
      p.lift += 0.115 * first + 0.15 * second
      p.lift += 0.062 * strutStep(t, 154) + 0.039 * strutStep(t, 171)
      p.yaw += 0.52 * roll + 0.39 * proud
      p.action.x += 0.14 * set + 0.18 * stamp
      p.action.y += 0.66 * proud
      stagecraftPlant(&p, 0.17 * stamp - 0.22 * proud - 0.12 * chin, -0.16 * roll)
    } else {
      // Bristle, surge forward, then lose the line of sight on the return.
      let bristle = gesture(t, 91, 101, 108, 121)
      let rush = gesture(t, 109, 121, 130, 166)
      let wobble = gesture(t, 124, 139, 145, 167) - 0.62 * gesture(t, 153, 172, 174, 198)
      p.position += f * (0.27 * rush - 0.12 * bristle) + across * (0.114 * wobble)
      p.yaw += 0.48 * wobble
      p.action.x += 0.23 * bristle
      p.action.y += 0.54 * rush
      stagecraftPlant(&p, 0.19 * rush - 0.13 * bristle, -0.17 * wobble)
    }
  }

  func encoreCurtainCall(_ p: inout Pose, _ f: V2, _ casting: Bool) {
    let t = age
    if casting {
      // Rock into the pair, then draw back for one emphatic call.
      let rock = gesture(t, 16, 41, 48, 65) - gesture(t, 52, 67, 73, 93)
      let gather = gesture(t, 79, 98, 101, 110)
      let finish = gesture(t, 103, 111, 116, 139)
      p.yaw += 0.32 * rock + 0.38 * gather - 0.16 * finish
      p.action.x += 0.17 * gather
      p.position += V2(-f.y, f.x) * (0.085 * rock)
      stagecraftPlant(&p, 0.09 * finish - 0.12 * gather, -0.11 * rock)
      for (_, clap, _) in applause {
        let wind = gesture(t, clap - 16, clap - 7, clap - 5, clap)
        let close = gesture(t, clap - 5, clap, clap + 1, clap + 10)
        p.position += f * (0.086 * close - 0.053 * wind)
        p.action.x += 0.13 * wind
        p.action.y += 0.62 * close
        stagecraftPlant(&p, 0.145 * close - 0.11 * wind, 0)
      }
    } else {
      // A modest bow. Halfway upright the last clap calls for a deeper one.
      let notice = gesture(t, 53, 63, 66, 79)
      let first = gesture(t, 67, 84, 90, 114)
      let second = gesture(t, 115, 132, 148, 177)
      let bow = 0.63 * first + second
      let rise = gesture(t, 98, 111, 114, 123) + gesture(t, 158, 178, 181, 199)
      p.position += f * (0.09 * bow)
      p.yaw += 0.18 * first - 0.22 * second
      p.action.x += 0.16 * bow
      p.action.y += 0.34 * rise
      stagecraftPlant(&p, 0.47 * bow - 0.105 * rise - 0.14 * notice, 0.09 * first - 0.13 * second)
    }
  }

  func tormentCheck(_ p: inout Pose, _ f: V2, _ casting: Bool) {
    let t = age
    if casting {
      let coil = gesture(t, 10, 35, 43, 53)
      let cut = gesture(t, 43, 52, 68, 107)
      let stare = gesture(t, 58, 80, 132, 183)
      let lock = tormentGrip(t)
      let scalar20: Float = 0.23 * cut - 0.11 * coil + 0.05 * stare + 0.065 * lock
      p.position += f * scalar20
      p.yaw += 0.72 * coil - 0.49 * cut + 0.19 * lock
      p.action.x += 0.21 * coil + 0.11 * stare
      p.action.y += 0.68 * cut
      stagecraftPlant(&p, 0.26 * cut + 0.09 * stare + 0.11 * lock, 0.18 * (coil - cut))
    } else {
      // Start to answer twice. The second attempt dies before the foot lifts.
      let tryStep = gesture(t, 66, 83, 85, 94) + 0.55 * gesture(t, 108, 118, 119, 125)
      let stop = gesture(t, 85, 92, 95, 111) + gesture(t, 119, 124, 130, 154)
      let fold = gesture(t, 87, 102, 144, 194)
      p.position += f * (0.18 * tryStep - 0.12 * fold - 0.077 * stop)
      p.yaw += 0.24 * tryStep - 0.43 * fold
      p.action.x += 0.18 * stop + 0.12 * fold
      stagecraftPlant(&p, 0.21 * tryStep - 0.27 * stop + 0.13 * fold, 0.15 * fold)
    }
  }

  func flatterSalute(_ p: inout Pose, _ f: V2, _ casting: Bool) {
    let t = age
    if casting {
      let flourish = gesture(t, 8, 32, 37, 59)
      let offer = gesture(t, 38, 55, 61, 85)
      let bow = gesture(t, 34, 59, 96, 145)
      let peek = gesture(t, 89, 104, 120, 154)
      p.position += V2(-f.y, f.x) * (0.19 * flourish) + f * (0.15 * bow)
      p.yaw += 0.59 * flourish - 0.29 * bow + 0.26 * peek
      p.action.x += 0.13 * bow
      p.action.y += 0.38 * flourish + 0.44 * offer
      stagecraftPlant(&p, 0.51 * bow - 0.21 * peek - 0.12 * flourish, -0.14 * bow)
    } else {
      // Follow the compliment up, preen, then overbalance as it slips away.
      let bask = gesture(t, 78, 112, 135, 159)
      let tip = gesture(t, 131, 151, 155, 177)
      let catchStep = gesture(t, 154, 163, 166, 196)
      p.position += V2(-f.y, f.x) * (0.17 * tip - 0.075 * catchStep)
      p.lift += 0.057 * strutStep(t, 164)
      p.yaw += 0.46 * bask - 0.51 * tip + 0.145 * catchStep
      p.action.y += 0.72 * bask
      p.action.x += 0.2 * catchStep
      stagecraftPlant(&p, -0.23 * bask + 0.17 * catchStep, -0.22 * tip + 0.095 * catchStep)
    }
  }
}

extension BattleInk {
  mutating func swaggerTemper(_ t: Float, _ root: V, _ target: V, _ axis: V, _ r: V, _ v: V) {
    let view = cross(r, v)
    let stamp = gesture(t, 41, 44, 45, 58) + gesture(t, 71, 74, 75, 94)
    if stamp > 0 {
      let heel = root + axis * 0.12
      bend(axis, C(heel, stamp * 0.58))
      if ground.sod { resolveSod(heel, -axis, t < 60 ? t - 42 : t - 72, 0.53) }
    }
    let boast = gesture(t, 69, 82, 88, 99)
    if boast > 0 {
      let crown = root + V(0, 1.15, 0) + axis * 0.34 + view * 0.27
      let lean = smooth(t, 74, 94)
      let side: Float = dot(axis, r) > 0 ? 1 : -1
      let glint = crown + r * (side * (0.24 - 0.38 * lean)) + v * (0.32 * lean)
      sealGleam(glint, view, 0.31 * boast)
    }

    // Four bent strokes pull apart like a throbbing vein.
    let show = gesture(t, 91, 98, 128, 148)
    guard show > 0 else { return }
    let pulse = gesture(t, 96, 101, 102, 110) + gesture(t, 110, 116, 117, 129)
    let first = vertices.count
    let center = target + v * (0.91 + 0.091 * pulse) - axis * 0.24 + view * 0.29
    let radius = show * (0.183 + 0.059 * pulse)
    arcLight(center, view, 0.51, C(1, 0.09, 0.031, 0.31 * pulse))
    for i in 0..<4 {
      let a = Float(i) * (.pi / 2) + 0.19 * pulse
      let x = r * cos(a) + v * sin(a)
      let y = v * cos(a) - r * sin(a)
      let corner = center + (x + y) * (0.24 * radius)
      let hook = corner + (x + y) * (0.13 * radius)
      let w = radius * 0.32
      let line = [
        corner + x * radius, hook + x * (0.23 * radius), corner,
        hook + y * (0.23 * radius), corner + y * radius,
      ]
      let width: [V] = [.zero, y * w, (x + y) * (w * 0.76), x * w, .zero]
      let cast = line.map { $0 - v * 0.039 }
      strip(cast, width.map { $0 * 1.24 }, C(0.34, 0.011, 0.008, show), 0)
      strip(line, width, C(1, 0.16, 0.032, show), 1)
      strip(line, width.map { $0 * 0.29 }, C(1, 0.67, 0.21, show), 2)
    }
    anchorPlates(from: first, at: target)
  }

  mutating func encoreClaps(_ t: Float, _ root: V, _ axis: V, _ r: V, _ v: V) {
    let view = cross(r, v)
    guard t > 31, t < 133 else { return }
    let palm = root + V(0, 1.34, 0) + axis * 1.09 + view * 0.31
    for (open, clap, end) in applause {
      let u = t - clap
      // Pass the open hands to the next stroke without respawning them.
      // The previous sound wave can still be expanding during the handoff.
      guard t >= open, u < 23 else { continue }
      let first = vertices.count
      let shut = smooth(u, clap == 110 ? -11 : -8, 0)
      let ring = smooth(u, 1, min(14, end - clap))
      let spread = 1 - shut + ring
      let gather = gesture(t, 76, 94, 99, 110)
      let gap = 0.11 + 0.32 * spread + 0.12 * gather
      let fade = t < end ? gesture(t, 31, 46, 114, 130) : 0
      let sweep = v * (0.16 * gather - 0.18 * spread) - axis * (0.14 * spread)
      for side: Float in [-1, 1] {
        let x = r * side
        let edge = palm + sweep + x * gap
        if fade > 0.01 {
          // The heel of each hand leads the fold. The fingers finish
          // opening a few frames after the two palms spring apart.
          let angle = 0.39 * spread + 0.12 * gather
          let finger = v * cos(angle) + x * sin(angle)
          let across = x * cos(angle) - v * sin(angle)
          let ivory = MoveSculpt.Skin(
            V(0.39, 0.13, 0.11), V(1, 0.83, 0.55), V(1, 0.97, 0.87), 0.12, fade)
          let cuff = MoveSculpt.Skin(
            V(0.25, 0.027, 0.07), V(0.9, 0.16, 0.14), V(1, 0.58, 0.29), 0.21, fade)
          var glove = MoveSculpt(view)
          let width = across * fade
          let depth = view * fade
          let along = finger * fade
          let wrist = edge - along * 0.19 + width * 0.042
          glove.ball(wrist, width * 0.12, along * 0.047, depth * 0.11, cuff, 8, 4)
          glove.ball(edge - along * 0.04, width * 0.122, along * 0.161, depth * 0.089, ivory, 8, 5)
          let thumb = edge - width * 0.094 + depth * 0.056 - along * 0.029
          glove.ball(
            thumb, width * 0.056, along * 0.104 - width * 0.044, depth * 0.052, ivory, 7, 4)
          for i in -1...1 {
            let n = Float(i)
            let rise = 0.17 - 0.031 * abs(n)
            let knuckle = edge + along * rise + width * (n * (0.072 + 0.015 * spread))
            let tip = along * (rise - 0.021) + width * (n * 0.02)
            glove.ball(knuckle, width * 0.042, tip, depth * 0.053, ivory, 7, 4)
          }
          glove.paint(&self)
        }
        let echo = gesture(u, 0, 4, 9, 23)
        if echo > 0 {
          let distance = smooth(u, 0, 23)
          var line = [V]()
          var span = [V]()
          for i in 0...12 {
            let f = Float(i) / 12
            let a = (f - 0.5) * 2.49
            let ray = x * cos(a) + v * sin(a)
            let radius = (0.13 + distance * 0.71) * (clap == 110 ? 1.22 : 1)
            line.append(palm + ray * radius + axis * (distance * 0.41))
            span.append(ray * (0.069 * echo * sin(.pi * f)))
          }
          strip(line, span, C(1, 0.71, 0.23, echo), 1)
          sealGleam(line[10], view, 0.14 * echo)
        }
      }
      let snap = gesture(u, -2, 0, 1, 9)
      if snap > 0 {
        let spark = palm + v * 0.27 + view * 0.16
        sealGleam(spark, view, 0.26 * snap)
        arcLight(spark, view, 0.33, C(1, 0.58, 0.11, 0.37 * snap))
      }
      anchorPlates(from: first, at: palm)
    }
  }

  mutating func tormentVise(_ t: Float, _ root: V, _ target: V, _ axis: V, _ r: V, _ v: V) {
    let show = gesture(t, 49, 60, 133, 157)
    guard show > 0 else { return }
    let travel = smooth(t, 52, 85)
    let start = root + V(0, 0.78, 0) + axis * 0.48
    let pinch = tormentGrip(t)
    let height = 0.56 * travel + 0.24 * sin(.pi * travel) - 0.12 * pinch
    let center = start + (target - start) * travel + v * height + cross(r, v) * (0.39 * travel)
    // Opposed barbs hook inward on each aborted step.
    for sign: Float in [-1, 1] {
      let x = r * sign
      let heel = center + x * (0.23 + 0.49 * travel - 0.24 * pinch)
      let hook = heel + v * 0.17 - x * 0.16
      let tip = hook - v * (0.18 + 0.08 * pinch) - x * 0.085
      let tail = heel - v * 0.34 + x * (0.075 + 0.16 * pinch)
      let ridge = heel - x * 0.072
      let edge = C(0.96, 0.14, 0.35, show)
      let shade = C(0.23, 0.025, 0.24, show)
      quad(heel, tail, heel + x * 0.063, hook, shade, edge)
      quad(ridge, hook, tip, tip + x * 0.018, edge, shade)
      quad(ridge, tail, heel, hook, edge, C(1, 0.48 + 0.39 * pinch, 0.59, show))
    }
  }

  mutating func flatterLaurel(_ t: Float, _ root: V, _ target: V, _ axis: V, _ r: V, _ v: V) {
    guard t > 47, t < 174 else { return }
    let start = root + V(0, 0.73, 0) + axis * 0.41
    let fade = gesture(t, 47, 62, 145, 174)
    // One silk thread leaves the bow. Its tail catches up to form a tilted
    // circlet, which spills down one side as the recipient tries to keep it.
    let lean: Float = dot(axis, r) > 0 ? -1 : 1
    var points = [V]()
    var widths = [V]()
    // Close the seam before the wreath tips as one piece.
    let lag = 18 * (1 - smooth(t, 95, 118))
    for i in 0...24 {
      let u = Float(i) / 24
      let tick = t - lag * (1 - u)
      guard tick >= 47 else { continue }
      let flight = smooth(tick, 47, 94)
      let slip = smooth(tick, 121, 156)
      let a = u * 2 * .pi + (t - 94) * 0.045
      let across = r * cos(a) + cross(v, r) * sin(a)
      let drift = r * (lean * (0.19 + 0.26 * slip)) - v * (0.48 * slip * slip)
      let tilt = lean * (0.08 - 0.32 * slip) * cos(a) + 0.115 * sin(a)
      let rim = across * 0.43 + v * tilt
      let end = target + v * 0.88 + (rim + drift) * smooth(tick, 76, 101)
      let sweep = v * 0.54 + r * (lean * 0.42 * cos(.pi * flight))
      let p = start + (end - start) * flight + sweep * sin(.pi * flight)
      points.append(p)
      widths.append(v * (0.081 * fade * sin(.pi * u)))
      guard i > 0, i.isMultiple(of: 2), tick > 68 else { continue }
      // Gilt leaves catch light in sequence. As the circlet tips, each
      // leaf turns on the wire, exposing its matte reverse side.
      let first = vertices.count
      let view = cross(r, v)
      let live = smooth(tick, 68, 98) * fade
      let tangent = cross(v, across)
      let rise = v * (0.17 + 0.06 * cos(a)) + r * (lean * 0.16 * slip)
      let tip = p + (rise + tangent * 0.147 + across * 0.073) * live
      let rib = p + (tip - p) * 0.49 + v * 0.02
      let edge = (tangent - v * 0.32) * (0.078 * live)
      let shade = C(0.77, 0.28, 0.029, live)
      let gold = C(1, 0.76, 0.12, live)
      quad(p, rib - edge, tip, rib, shade, gold)
      quad(p, rib, tip, rib + edge, gold, C(1, 0.94, 0.54, live))
      sealGleam(tip, view, 0.16 * live * max(0, cos(a - 0.16 * tick)))
      anchorPlates(from: first, at: p)
    }
    strip(points, widths, C(1, 0.72, 0.31, fade * 0.94), 1)
  }
}
