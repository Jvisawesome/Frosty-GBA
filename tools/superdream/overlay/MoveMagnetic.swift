import simd

// Magnemite's first clap is the downbeat of both calls. The hard clap
// sheds three cutting edges. The softer ones sound the forks in pairs.
private let clap: Float = 59

private struct Boom {
  let age, live, release, hit: Float

  init(_ beat: BattleBeat) {
    age = beat.age
    live = 1 - smooth(age, 224, 262)
    // Never spend the last stretch of lane on the announcement clock.
    // If HP arrives during the wind-up, borrow time from the return step.
    let loaded = smooth(age, clap - 4, 93) * live
    let cross = 3 + (6 * (1 - loaded)).rounded()
    release = smooth(beat.impact, 0, cross)
    hit = beat.impact - cross
  }

  func travel(_ i: Float) -> Float {
    let start = clap + 4 * i
    let run = min(1, max(0, (age - start) / 37))
    let squeeze = smooth(age, start + 31, start + 98)
    let coast = 0.68 * run * (1.64 - 0.64 * run) + 0.145 * squeeze
    let at = coast * (1 - 0.16 * i)
    return at + (1 - at) * release
  }
}

extension BattleBeat {
  // BattleBeat.pressure starts the foe's crest further along the lane.
  fileprivate var echoFlight: Float { side < 0 ? 48 : 56 }

  func poseMagnetic(_ p: inout Pose, forward: V2, casting: Bool) -> Bool {
    switch move.rawValue {
    case "sonic boom":
      if casting {
        boomCast(&p, forward)
      } else if !missed {
        boomRecoil(&p, forward, Boom(self).hit)
      }
    case "supersonic":
      if casting {
        echoCast(&p, forward)
      } else if !missed {
        echoRecoil(&p, forward)
      }
    default: return false
    }
    return true
  }

  private func boomCast(_ p: inout Pose, _ forward: V2) {
    let hold = 1 - smooth(impact, 0, 13)
    let low = timeline.envelope(.announce, 5, 26, 29, 48) * hold
    let wind = timeline.envelope(.announce, 21, 44, 48, clap) * hold
    let snap = timeline.envelope(.announce, 48, clap, 60, 70) * hold
    let kick = timeline.envelope(.announce, 59, 69, 71, 91) * hold
    let check = timeline.envelope(.announce, 70, 86, 88, 106) * hold
    let aim = timeline.envelope(.announce, 62, 94, 219, 262) * hold
    let back = timeline.envelope(.hit, 0, 5, 6, 15)
    let settle = timeline.envelope(.hit, 9, 18, 19, 33)
    let pitch = 0.17 * low - 0.23 * wind + 0.27 * snap - 0.15 * kick
    let scalar10: Float = -0.18 * wind + 0.21 * snap - 0.11 * kick + 0.085 * aim
    p.position += forward * scalar10
    let scalar11: Float = 0.059 * check - 0.13 * back + 0.047 * settle
    p.position += forward * scalar11
    p.yaw += side * (0.37 * wind - 0.15 * snap + 0.11 * kick - 0.068 * back)
    p.tilt += pitch + 0.096 * check - 0.18 * back + 0.13 * settle
    p.lift += 0.12 * kick + 0.096 * back + 0.041 * settle + 0.34 * abs(pitch)
    p.action.x += 0.21 * low + 0.18 * snap + 0.10 * check + 0.14 * settle
    p.action.y += 0.78 * snap + 0.21 * aim
    p.action.z += side * (0.12 * wind - 0.11 * kick)
    p.flash += 0.19 * snap
  }

  private func boomRecoil(_ p: inout Pose, _ forward: V2, _ h: Float) {
    guard h >= 0 else { return }
    // Chest folds first. The feet leave a tick later, skid on landing,
    // then spring back to the mark. Leave a fainted actor at the skid.
    let cue = MoveTimeline(age: age, hit: h)
    let fold = cue.envelope(.hit, 0, 2, 3, 7)
    let u = min(1, max(0, cue.phase(.hit, 1, 13)))
    let arc = 4 * u * (1 - u)
    let plant = cue.envelope(.hit, 11, 15, 16, 21)
    let skid = smooth(h, 13, 19)
    let step = knockout ? 0 : smooth(impact, impact - h + 18, 36)
    let hop = 4 * step * (1 - step)
    let catchHeel = knockout ? 0 : timeline.envelope(.hit, 32, 35, 35, 37)
    let shove = (0.47 * u * (1.72 - 0.72 * u) + 0.13 * skid) * (1 - step)
    let twist = side * (0.32 * arc - 0.15 * plant - 0.136 * hop)
    p.position -= forward * (shove + 0.068 * fold)
    p.position += V2(forward.y, -forward.x) * (side * (0.13 * shove + 0.052 * arc))
    p.yaw += twist
    p.tilt += 0.16 * fold - 0.34 * arc + 0.17 * plant - 0.10 * hop + 0.07 * catchHeel
    p.lift += 0.29 * arc + 0.06 * fold + 0.075 * plant + 0.115 * hop + 0.025 * catchHeel
    p.action.x += 0.29 * fold + 0.24 * plant + 0.12 * catchHeel
    p.action.z -= twist * 0.63
    p.flash += 0.41 * (1 - smooth(h, 1, 7))
    if knockout {
      let slump = timeline.envelope(.hit, 24, 34, 40, 59)
      p.tilt += 0.16 * slump
      p.action.x += 0.23 * slump
      p.lift += 0.066 * slump + 0.51 * smooth(impact, 34, 77)
      p.flash += smooth(impact, 32, 61)
      p.scale *= 1 - smooth(impact, 50, 78)
    }
  }

  private func echoCast(_ p: inout Pose, _ forward: V2) {
    let breathe = timeline.envelope(.announce, 4, 36, 44, 62)
    let rise = timeline.envelope(.announce, 37, 63, 111, 149)
    let drop = timeline.envelope(.announce, 121, 139, 142, 164)
    var pulse: Float = 0
    var rock: Float = 0
    var answer: Float = 0
    for i in 0..<3 {
      let t = clap + 24 * Float(i)
      let tap = timeline.envelope(.announce, t - 11, t, t + 1, t + 14)
      let recoil = timeline.envelope(.announce, t, t + 8, t + 9, t + 22)
      pulse += tap
      answer += recoil
      rock += (i == 1 ? -1 : 1) * (tap - 0.53 * recoil)
    }
    let lean = 0.18 * breathe - 0.13 * rise + 0.21 * pulse - 0.055 * answer
    let scalar12: Float = 0.13 * rise - 0.071 * breathe + 0.08 * pulse - 0.067 * answer
    p.position += forward * scalar12
    p.position += V2(forward.y, -forward.x) * (0.091 * rock)
    p.yaw += 0.18 * breathe - 0.26 * rock + 0.082 * drop
    p.tilt += lean + 0.099 * drop
    p.lift += 0.085 * answer + 0.32 * abs(lean) + 0.038 * drop
    p.action.x += 0.16 * breathe + 0.085 * pulse + 0.12 * drop
    p.action.y += 0.52 * rise + 0.42 * pulse
    p.action.z -= 0.14 * rock
  }

  private func echoRecoil(_ p: inout Pose, _ forward: V2) {
    // Try to track each passing pair. On the third, follow the spinning
    // overtone too far, take a wrong step, then catch the other foot.
    let t = age - clap - echoFlight
    let cue = MoveTimeline(age: t, hit: -1)
    var sway: Float = 0
    var flinch: Float = 0
    for i in 0..<3 {
      let a = 24 * Float(i)
      let turn = cue.envelope(.announce, a, a + 6, a + 8, a + 21)
      let check = cue.envelope(.announce, a + 5, a + 11, a + 13, a + 23)
      let gain = 0.61 + 0.19 * Float(i)
      sway += (i == 1 ? -gain : gain) * (turn - 0.48 * check)
      flinch += gain * (turn + 0.31 * check)
    }
    let dizzy = cue.envelope(.announce, 33, 55, 68, 91)
    let stagger = cue.envelope(.announce, 54, 66, 68, 88)
    let catchUp = cue.envelope(.announce, 71, 80, 81, 93)
    let turn = sin((t - 54) * 0.21) * dizzy
    let drag = cos((t - 54) * 0.21) * dizzy
    let pitch = -0.17 * flinch + 0.14 * stagger + 0.089 * drag - 0.091 * catchUp
    p.position -= forward * (0.081 * flinch + 0.12 * dizzy - 0.065 * catchUp)
    p.position += V2(forward.y, -forward.x) * (0.082 * sway + 0.16 * turn - 0.06 * catchUp)
    p.yaw += 0.42 * sway + 0.49 * turn - 0.17 * catchUp
    p.tilt += pitch
    p.action.z += 0.17 * drag - 0.13 * sway
    p.action.x += 0.096 * flinch + 0.19 * stagger + 0.09 * catchUp
    p.lift += 0.35 * abs(pitch) + 0.077 * catchUp + 0.042 * abs(turn)
  }
}

extension BattleInk {
  mutating func drawMagnetic(
    _ beat: BattleBeat, root: V, target: V, view: V, right: V, vertical: V, axis: V
  ) -> Bool {
    let boom: Bool
    switch beat.move.rawValue {
    case "sonic boom": boom = true
    case "supersonic": boom = false
    default: return false
    }
    guard !beat.missed else { return true }
    // MagnemiteRig.solve already replaces the caster's stage travel.
    // Remove it here too. Reconstruct the defender's resting .52 socket
    // so even a skipped first frame cannot tow an impact along the skid.
    let forward = V2(axis.x, axis.z)
    var cast = Pose(position: .zero, yaw: 0)
    var recoil = Pose(position: .zero, yaw: beat.side > 0 ? -0.927 : 2.215)
    _ = beat.poseMagnetic(&cast, forward: forward, casting: true)
    _ = beat.poseMagnetic(&recoil, forward: -forward, casting: false)
    let base = root - V(cast.position.x, cast.lift, cast.position.y)
    let face = V(sin(recoil.yaw), 0, cos(recoil.yaw))
    let foot = target - V(recoil.position.x, recoil.lift, recoil.position.y)
    var chest = foot - face * (0.52 * recoil.scale * sin(recoil.tilt))
    chest.y += 0.52 * (1 - recoil.scale * cos(recoil.tilt))
    if boom {
      sonicBoom(beat, base, chest, axis, view)
    } else {
      supersonic(beat, base, chest, target, axis, view)
    }
    return true
  }

  // Midpoints between end caps (skin81 joints 4 and 5, 503/768 out
  // along each spindle), sampled in the cast's +Z frame at mid-hover.
  // The far fork clears the shell higher in the ally view. Only the pickup
  // follows these sockets. Once airborne, sound keeps its launch position.
  private func forks(_ base: V, _ axis: V, _ t: Float) -> (V, V) {
    let hero = axis.x > 0
    let right = cross(V(0, 1, 0), axis)
    func socket(_ x: Float, _ y: Float, _ z: Float) -> V {
      base + right * x + V(0, y, 0) + axis * z
    }
    let first =
      hero
      ? (socket(-0.75, 0.73, 0.48), socket(0.91, 0.82, 0.15))
      : (socket(0.96, 0.73, 0.09), socket(-0.72, 0.65, 0.50))
    if t <= clap {
      let near = hero ? socket(-1.03, 0.71, -0.17) : socket(0.83, 0.71, -0.70)
      let far = hero ? socket(0.75, 1.22, -0.24) : socket(-0.70, 1.22, 0.22)
      // The spindle is still sweeping forward on release.
      let u = smooth(t, 47, 61) / smooth(clap, 47, 61)
      let arc = 4 * u * (1 - u)
      let bow = right * ((hero ? -1 : 1) * arc)
      let low = near + (first.0 - near) * u + bow * (hero ? 0.12 : 0.15)
      return (low - V(0, 0.03 * arc, 0), far + (first.1 - far) * u - bow * 0.10)
    }
    let rest =
      hero
      ? (socket(-0.72, 0.95, 0.72), socket(0.92, 1.26, 0.07))
      : (socket(0.95, 0.95, 0.25), socket(-0.87, 0.96, 0.63))
    let next: (V, V)
    if t <= 83 {
      next =
        hero
        ? (socket(-0.42, 0.70, 0.71), socket(0.76, 1.23, 0.23))
        : (socket(0.75, 0.70, 0.37), socket(-0.57, 0.93, 0.67))
    } else {
      next =
        hero
        ? (socket(-0.40, 0.93, 0.72), socket(0.85, 1.02, 0.30))
        : (socket(0.74, 0.93, 0.39), socket(-0.58, 0.70, 0.66))
    }
    let u = t <= 83 ? smooth(t, 73, 83) : smooth(t, 96, 107)
    return (rest.0 + (next.0 - rest.0) * u, rest.1 + (next.1 - rest.1) * u)
  }

  private mutating func sonicBoom(
    _ beat: BattleBeat, _ base: V, _ chest: V, _ axis: V, _ view: V
  ) {
    let b = Boom(beat)
    let h = b.hit
    let t = b.age + max(0, beat.impact)
    let up = V(0, 1, 0)
    let side = cross(up, axis)
    let mark = chest - axis * (beat.side > 0 ? 0.53 : 0.30)
    let tint = C(0.14, 0.68, 0.94, 1)
    if h >= 0 && h < 32 {
      illuminate(Impact(source: C(mark, h + 1), impulse: C(axis, 0.96), tint: tint))
    } else {
      illuminate(Impact(tint: tint))
    }

    // Bow both sides of the first blade between the open poles. The
    // following edges peel off the same bow four ticks apart.
    let poles = forks(base, axis, min(b.age, clap))
    let bow = 0.26 + 0.51 * (1 - smooth(b.age, 48, clap))
    let nose = (poles.0 + poles.1) * 0.5 + axis * bow
    let pickup = 1 - smooth(t, clap, clap + 10)
    let load = beat.timeline.envelope(.announce, 31, 53, clap, 67) * (1 - b.release)
    var fronts = [C.zero, C.zero, C.zero]
    for i in 0..<3 {
      let k = Float(i)
      let start = i == 0 ? 31 : clap + 4 * k - 4
      let appear = smooth(b.age, start, start + (i == 0 ? 22 : 8)) * b.live
      let power = (appear + (1 - appear) * b.release) * (1 - smooth(h, 7 + k, 18 + 2 * k))
      guard power > 0 else { continue }
      let u = b.travel(k)
      let breakTime = h - k * 1.6
      let pass = min(1, max(0, breakTime / 21))
      let run = pass * (1.76 - 0.76 * pass)
      let center = nose + (mark - nose) * u + axis * (1.57 * run)
      let split = smooth(breakTime, 0, 8)
      let roll = max(0, t - clap) * 0.043 + 0.83 * u + 1.04 * k
      let span = side * cos(roll) + up * sin(roll)
      let normal = up * cos(roll) - side * sin(roll)
      let radius = 0.23 + (0.58 - 0.071 * k) * u + 0.24 * run
      let catchPole = i == 0 ? pickup * (1 - b.release) : 0
      let force = (i == 0 ? 0.59 : 0.24) * power * (0.41 + 0.59 * u)
      fronts[i] = C(center, force * (1 - 0.56 * split))
      for sign: Float in [-1, 1] {
        let tip = sign == -beat.side ? poles.0 : poles.1
        let extent = span * (sign * radius)
        let arm = extent + (tip - center - extent) * catchPole
        let width = (0.068 + 0.116 * u + 0.03 * load) * (1 - 0.13 * k)
        let trail = u * (0.55 + 0.18 * cos(t * 0.31 + k + 1.6 * sign))
        boomWing(center, axis, arm, normal, sign, view, width, power, split, catchPole, trail)
      }
    }
    let land = smooth(h, 12, 16) * (1 - smooth(h, 18, 26))
    if land > 0 {
      let skid = chest + axis * (0.47 + 0.13 * smooth(h, 13, 19)) - side * (beat.side * 0.078)
      let foot = C(V(skid.x, 0.08, skid.z), 0.53 * land)
      fronts[2] += (foot - fronts[2]) * smooth(h, 12, 15)
    }
    bend(axis, fronts[0], fronts[1], fronts[2])
    if h >= 0 && h < 27 {
      boomWake(mark, chest, axis, side, beat.side, h)
    }
  }

  // A swept airfoil with a sharp pearly bevel, a deep blue return edge
  // and a transparent hollow behind the spine. On contact each half
  // tears away from the nose and curls past a different shoulder.
  private mutating func boomWing(
    _ center: V, _ axis: V, _ arm: V, _ normal: V, _ sign: Float, _ view: V, _ width: Float,
    _ power: Float, _ split: Float, _ pickup: Float, _ trail: Float
  ) {
    let blue = C(0.022, 0.17, 0.42, 0.92 * power)
    let ice = C(0.25, 0.87, 1, 0.91 * power)
    let pearl = C(0.95, 1, 1, power)
    let clear = C(0.17, 0.82, 1, 0)
    var prior: (nose: V, face: V, keel: V, back: V, veil: V)?
    var rim = [V]()
    var gleam = [V]()
    for j in 0...18 {
      let q = Float(j) / 18
      let f = q + (1 - q) * 0.48 * split
      let span = arm * f
      let sweep = (0.32 * length_squared(span) + 0.31 * f * f) * (1 - pickup)
      let bow = sweep + dot(span, axis) * (1 - f) * pickup
      let curl = normal * (sign * f * (1 - f) * (0.31 + 1.46 * split) * (1 - pickup))
      let nose = center + span - axis * bow + curl
      let taper = (1 - q * q) * (1 - split * (1 - smooth(q, 0, 0.35)))
      let w = width * taper
      let face = nose + (normal * 0.34 - axis * 0.49) * w
      let back = nose - (normal * 0.27 + axis * 0.41) * w
      let keel = nose - axis * (1.31 * w)
      let veil = nose - axis * ((2.18 + 2.4 * q) * w) - normal * (w * 0.35)
      // Turn the lower tip out along the grass instead of cutting it off
      // at the ground plane. Keep both facets on the same curved surface.
      func skim(_ p: V) -> V {
        guard p.y < 0.19 else { return p }
        let d = 0.19 - p.y
        return V(p.x, 0.039 + 0.151 / (1 + d / 0.151), p.z) - axis * (d * 0.48)
      }
      let s = (
        nose: skim(nose), face: skim(face), keel: skim(keel), back: skim(back), veil: skim(veil)
      )
      if let p = prior {
        quad(p.veil, s.veil, s.keel, p.keel, clear, ice)
        facet(p.keel, s.keel, s.back, p.back, blue, ice, view * sign)
        facet(s.keel, p.keel, p.face, s.face, blue, ice, view * sign)
        facet(p.back, s.back, s.nose, p.nose, ice, pearl, view * sign)
        facet(s.face, p.face, p.nose, s.nose, ice, pearl, view * sign)
      }
      // Two fine slip lines are shed from the trailing edge. The outer
      // one whips around the tip as the halves part.
      if (j == 8 || j == 15) && trail > 0 {
        let length = trail * (0.67 + 0.55 * q)
        let edge = normal * (sign * length)
        var line = [V]()
        var widths = [V]()
        var shade = clear
        for k in 0...7 {
          let u = 1 - Float(k) / 7
          let turn = u * (u * (0.35 + 0.39 * split) - 0.23)
          let p = skim(keel - axis * (u * length) + edge * turn)
          let w = (arm + normal * 0.39) * (0.054 * length * u * (1 - u))
          let color = pearl + (clear - pearl) * u
          if let prev = line.last, let v = widths.last {
            quad(prev - v, prev + v, p + w, p - w, shade, color)
          }
          shade = color
          line.append(p)
          widths.append(w)
        }
        strip(line, widths.map { $0 * 2 }, ice, 1)
      }
      rim.append(s.nose)
      gleam.append((axis + normal * 0.37) * (0.33 * w))
      prior = s
    }
    let light = (0.43 + 0.39 * abs(dot(view, normal))) * power
    strip(rim, gleam, C(0.18, 0.85, 1, light), 1)
  }

  private mutating func boomWake(
    _ mark: V, _ chest: V, _ axis: V, _ side: V, _ hand: Float, _ h: Float
  ) {
    let up = V(0, 1, 0)
    // The contact seam opens sideways. Long splinters run with the
    // wave. Short ones glance back towards the forks.
    for i in 0..<17 {
      let k = Float(i)
      let a = k * 2.4
      let u = (h - 0.19 * k) / (10 + 4 * sin(k * 3.7))
      guard u >= 0 && u < 1 else { continue }
      let spread = u * (2 - u)
      let out = side * cos(a) + up * (sin(a) * (sin(a) < 0 ? 0.4 : 1))
      let forward: Float = i.isMultiple(of: 3) ? -0.54 : 0.74
      let ray = out * (0.61 + 0.29 * cos(7 * k)) + axis * forward
      let tip = mark + ray * (0.12 + spread)
      let base = mark + ray * (u * u)
      let hinge = base + (tip - base) * 0.31
      let edge = cross(axis, out) * ((0.039 + 0.029 * cos(k)) * (1 - u))
      let peak = hinge + axis * (0.067 * (1 - u))
      let gold = C(1, 0.42, 0.047, 1 - u)
      let white = C(1, 1, 0.87, 1 - u * u)
      quad(base, hinge + edge, tip, peak, gold, white)
      quad(base, peak, tip, hinge - edge, white, gold)
    }

    // A low V of uprooted grass, then a smaller spray from the two
    // heel tracks. Spin each folded blade about its own travelling stem.
    for i in 0..<38 {
      let k = Float(i)
      let heel = i >= 22
      let sign: Float = i.isMultiple(of: 2) ? -1 : 1
      let lane = sign * (0.22 + 0.16 * sin(k * 3.3))
      let start = heel ? 13.5 + 1.4 * sin(k) : 1.4 + 7 * abs(lane)
      let u = (h - start) / ((heel ? 9 : 18) + 2.6 * cos(k))
      guard u > 0 && u < 1 else { continue }
      let flight = 4 * u * (1 - u)
      let at = heel ? chest + axis * 0.48 + side * (sign * 0.13 - 0.078 * hand) : mark + side * lane
      let scatter = axis * (0.81 + 0.42 * sin(k * 1.6)) + side * (0.37 * sign + lane)
      let p = V(at.x, 0.047, at.z) + scatter * ((heel ? 0.39 : 1) * u * (1.46 - 0.46 * u))
      let lift = (heel ? 0.16 : 0.38) * (1 + 0.58 * cos(k * 4.1))
      let center = p + up * (lift * flight)
      let angle = 8.4 * u + 2.4 * k
      let stem = axis * cos(angle) + up * sin(angle)
      let across = side * sin(k + 6 * u) + cross(stem, side) * cos(k + 6 * u)
      let size = (0.066 + 0.023 * sin(k * 5)) * flight
      let tip = center + stem * size
      let root = center - stem * size * 0.77
      let rim = across * size * 0.32
      let vein = center + cross(stem, rim) * 0.91
      let sap = C(0.77, 0.96, 0.16, 1)
      quad(root, center + rim, tip, vein, C(0.08, 0.27, 0.024, 1), sap)
      quad(root, vein, tip, center - rim, sap, C(0.23, 0.49, 0.031, 1))
    }
  }

  private mutating func supersonic(
    _ beat: BattleBeat, _ base: V, _ chest: V, _ target: V, _ axis: V, _ view: V
  ) {
    let up = V(0, 1, 0)
    let side = cross(up, axis)
    let flight = beat.echoFlight
    let mark = chest - axis * 0.32 + up * 0.26
    var fronts = [C.zero, C.zero, C.zero]
    // The three pairs each share one pressure field. No damage impulse.
    illuminate(Impact(tint: C(1, 0.54, 0.075, 1)))
    for i in 0..<3 {
      let fire = clap + 24 * Float(i)
      let age = beat.age - fire
      let h = age - flight
      let power = smooth(age, -10, 0) * (1 - smooth(h, 9, 26))
      guard age > -11, h < 47 else { continue }
      let poles = forks(base, axis, min(beat.age, fire))
      let u = min(1, max(0, age / flight))
      // Air compresses between the forks before it breaks away. Keep
      // that first knot in front of the face even on the intake.
      let midpoint = (poles.0 + poles.1) * 0.5 + axis * 0.39
      let front = midpoint + (mark - midpoint) * u + axis * (0.86 * smooth(h, 0, 24))
      fronts[i] = C(front, (0.19 + 0.26 * u) * power)
      let hand: Float = i == 1 ? -1 : 1
      for j in 0...1 {
        let sign = j == 0 ? hand : -hand
        let echo = j != 0
        let from = midpoint + (poles.0 - poles.1) * (0.082 * sign)
        let delay = echo ? Float(3) : 0
        let local = age - delay
        let touch = h - delay
        let reach = min(1, max(0, local / flight))
        let open = smooth(local, -10, 0)
        let lock = smooth(touch, 0, 13)
        let last = i == 2
        let fade = smooth(touch, last ? 21 : 7, last ? 40 : 24)
        guard open > 0, fade < 1 else { continue }
        // A single leading crest and a broken overtone behind it.
        // Fold them in opposite directions as the listener loses balance.
        let turn = reach * 5.1 + 0.76 * Float(i)
        let arc = 4 * reach * (1 - reach)
        let curl = side * (0.078 * cos(turn)) + up * (0.086 * sin(turn))
        var center = from + (mark - from) * reach + curl * (sign * arc)
        center += axis * (0.12 * arc) + up * (0.098 * arc)
        center += (target - chest + axis * 0.144) * lock
        center.y += lock * ((last ? 0.49 : 0.29) + 0.063 * sign + 0.16 * fade)
        let angle = sign * (0.14 * local + turn) + hand * 0.73
        let pitch = 0.24 * sign + 0.13 * cos(turn) + (1.44 + 0.24 * sin(angle)) * lock
        let cant = -0.23 + 0.135 * sign + 0.054 * sin(turn)
        let yaw = cant * (1 - lock) + 0.64 * sin(angle * 0.7) * lock
        let across = side * cos(yaw) + axis * sin(yaw)
        let along = axis * cos(yaw) - side * sin(yaw)
        let high = up * cos(pitch) + along * sin(pitch)
        let depth = along * cos(pitch) - up * sin(pitch)
        let flare = smooth(touch, -3, 3) * (1 - smooth(touch, 4, 13))
        let r = 0.128 + reach * 0.32 + 0.044 * lock + 0.073 * flare
        let radius = open * (r + 0.021 * sin(angle * 2)) * (echo ? 0.79 : 1)
        echoHoop(center, across, high, depth, view, radius, angle, sign, fade, flare, last, echo)
      }
    }
    bend(axis, fronts[0], fronts[1], fronts[2])
  }

  // A breathing, diamond-section torus. The ridge travels twice around
  // the hoop per turn. Unwind the hoop into the travelling highlight.
  private mutating func echoHoop(
    _ center: V, _ across: V, _ high: V, _ depth: V, _ view: V,
    _ radius: Float, _ angle: Float, _ sign: Float, _ fade: Float, _ flare: Float,
    _ last: Bool, _ echo: Bool
  ) {
    let power = (1 - fade) * (echo ? 0.76 : 1)
    let shadow = echo ? C(0.13, 0.043, 0.42, power) : C(0.51, 0.069, 0.016, power)
    let amber = echo ? C(0.61, 0.32, 0.97, power) : C(1, sign > 0 ? 0.65 : 0.39, 0.036, power)
    var prior: (inside: V, outside: V, front: V, back: V)?
    var lip = [V]()
    var light = [V]()
    let shine = smooth(radius, 0.26, 0.55)
    let width = min(0.057, 0.16 * radius) * (1 + 0.32 * flare) * (1 - 0.44 * fade)
    let steps = echo ? 16 : 32
    let span: Float = echo ? 0.39 : 1
    for j in 0...steps {
      let f = Float(j) / Float(steps)
      let a = angle - sign * 2 * .pi * f * (1 - fade) * span
      let out = across * cos(a) + high * sin(a)
      let pulse = cos(3 * a - angle)
      let node =
        center + out * (radius * (1 + 0.047 * pulse))
        + depth * (0.11 * radius * sin(2 * a - angle))
      let cut = smooth(f, 0.78, 1) * smooth(fade, 0, 0.11)
      let taper = echo ? 0.76 * sin(.pi * f) : 1 - cut
      let w = width * (1 + 0.17 * pulse) * (1 - fade * f) * taper
      let inner = node - out * w
      let outer = node + out * w
      let front = node + depth * (1.19 * w)
      let back = node - depth * (1.19 * w)
      if let p = prior {
        let sun = 0.52 + 0.31 * dot(view, out) + 0.15 * pulse
        let glint =
          echo ? C(0.92, 0.81, 1, power) : C(1, 0.79 + 0.21 * sun, 0.24 + 0.75 * sun, power)
        // Ink tests against the meadow but doesn't write depth. Omit
        // the far facets of the tube so they can't stripe its ridge.
        facet(inner, p.inside, p.back, back, shadow, glint, view * sign)
        facet(p.outside, outer, back, p.back, amber, glint, view * sign)
        facet(p.inside, inner, front, p.front, shadow, glint, view * sign)
        facet(outer, p.outside, p.front, front, amber, glint, view * sign)
      }
      prior = (inner, outer, front, back)
      if !echo, j <= 14 {
        lip.append(outer)
        light.append((out + depth * 0.45) * (w * (1.48 - 3.1 * f)))
      }
    }
    guard !echo, shine > 0 else { return }
    strip(lip, light, C(1, 0.64, 0.07, power * shine), 1)
    // A raised, spinning four-point cut catches the eye. Let the
    // last one climb above the head as the feet cross.
    let size = (0.092 + 0.069 * flare + (last ? 0.09 : 0) * shine) * shine
    let out = across * cos(angle) + high * sin(angle)
    let tangent = cross(out, depth)
    let pole = depth * cos(angle * 2) + tangent * sin(angle * 2)
    echoStar(lip[0], out, pole, size * (1 - fade * fade))
  }

  private mutating func facet(
    _ a: V, _ b: V, _ c: V, _ d: V, _ first: C, _ last: C, _ view: V
  ) {
    if dot(cross(b - a, d - a), view) >= 0 { quad(a, b, c, d, first, last) }
  }

  private mutating func echoStar(_ p: V, _ out: V, _ pole: V, _ size: Float) {
    let across = cross(pole, out)
    let facet = pole * (size * 0.43)
    var prev = p + out * size
    for i in 1...8 {
      let a = Float(i) * (.pi / 4)
      let edge = out * cos(a) + across * (0.84 * sin(a))
      let point = p + edge * (i.isMultiple(of: 2) ? size : 0.33 * size)
      let gold = C(1, i.isMultiple(of: 2) ? 0.45 : 0.73, 0.029, 1)
      quad(prev, p + facet, point, p - facet, gold, C(1, 1, 0.74, 1))
      prev = point
    }
  }
}
