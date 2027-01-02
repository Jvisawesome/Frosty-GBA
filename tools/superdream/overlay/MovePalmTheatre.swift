import simd

extension BattleBeat.Move {
  // Called moves in doubles need not occupy one of the user's four slots.
  static func palmTheatre(_ id: Int32) -> Self? {
    switch id {
    case 271: return .trick
    case 272: return .rolePlay
    case 289: return .snatch
    default: return nil
    }
  }
}

extension BattleBeat {
  // The script can rewrite both live item slots before the props have landed.
  mutating func pocketTrick(_ own: Int32, _ other: Int32) {
    trickPockets = (own != 0, other != 0)
    if own == 0 && other == 0 { missed = true }
  }

  func posePocketTrick(_ p: inout Pose, _ forward: V2, _ casting: Bool) {
    // The bow is a misdirection. Flick the wrist on the way up, then
    // look down into the other pocket a beat after the catch.
    let bow = timeline.envelope(.announce, 14, 54, 59, 73)
    let flick = timeline.envelope(.announce, 57, 74, 78, 113)
    let watch = timeline.envelope(.announce, 38, 76, 85, 114)
    let catchAt: Float = casting ? 121 : 127
    let take = casting ? trickPockets.other : trickPockets.own
    let dip =
      take ? timeline.envelope(.announce, catchAt - 4, catchAt + 5, catchAt + 7, catchAt + 24) : 0
    let check = timeline.envelope(.announce, 135, 153, 164, 198)
    let turn = casting ? 0.43 * bow - 0.52 * flick : -0.24 * watch
    p.yaw += turn + 0.31 * check
    p.tilt += (casting ? 0.28 * bow - 0.16 * flick : -0.13 * watch) + 0.18 * check
    p.position += forward * ((casting ? 0.14 * flick - 0.07 * bow : 0.07 * watch) - 0.058 * dip)
    p.action.x += 0.21 * dip + (casting ? 0.18 * bow : 0)
    p.action.y += casting ? 0.32 * flick : 0.13 * watch
    p.action.z += 0.23 * turn
  }

  func poseUnderstudy(_ p: inout Pose, _ forward: V2, _ casting: Bool) {
    // Study the model. Repeat its two-part head cock, then hold the
    // second pose in unison. Neither performer loses anything.
    let read = casting ? timeline.envelope(.announce, 9, 44, 72, 99) : 0
    let cue = MoveTimeline(age: age - (casting ? 41 : 0), hit: -1)
    let cock = cue.envelope(.announce, 26, 48, 55, 72)
    let chin = cue.envelope(.announce, 58, 81, 113, 151)
    let nod = cue.envelope(.announce, 49, 62, 63, 78)
    p.position += forward * (0.12 * read - 0.046 * chin)
    p.yaw += 0.37 * cock - 0.21 * chin
    p.tilt += 0.19 * read + 0.12 * nod - 0.17 * chin
    p.action.x += 0.13 * nod
    p.action.y += 0.25 * chin
    p.action.z += 0.18 * cock - 0.08 * chin
  }

  func poseSleeveSnatch(_ p: inout Pose, _ forward: V2) {
    let coil = timeline.envelope(.announce, 12, 53, 60, 76)
    let reach = timeline.envelope(.announce, 59, 76, 79, 95)
    let tuck = timeline.envelope(.announce, 78, 96, 99, 122)
    let wait = timeline.envelope(.announce, 92, 115, 158, 202)
    let scalar17: Float = -0.12 * coil + 0.29 * reach - 0.085 * tuck + 0.06 * wait
    p.position += forward * scalar17
    let scalar18: Float = 0.13 * coil + 0.071 * reach
    p.position += V2(-forward.y, forward.x) * scalar18
    p.tilt += 0.23 * coil + 0.31 * reach - 0.12 * tuck + 0.18 * wait
    p.yaw += 0.54 * coil - 0.29 * reach + 0.26 * tuck + 0.14 * wait
    p.action.x += 0.26 * coil + 0.23 * tuck + 0.11 * wait
    p.action.y += 0.31 * reach
    p.action.z += 0.21 * coil - 0.14 * reach
  }
}

extension BattleInk {
  mutating func pocketTrickInk(
    _ b: BattleBeat, _ root: V, _ target: V, _ axis: V, _ right: V, _ vertical: V
  ) {
    let up = V(0, 1, 0)
    let near = root + up * 0.55 + axis * 0.54
    let far = target - axis * 0.54
    for own in [true, false] {
      guard own ? b.trickPockets.own : b.trickPockets.other else { continue }
      let start: Float = own ? 64 : 70
      let end: Float = own ? 127 : 121
      let show = b.timeline.envelope(.announce, start - 20, start, end, end + 9)
      guard show > 0 else { continue }
      // A high toss and a low underpass. Let the silk knot trail the
      // weight of the purse as it swings through the apex.
      let u = min(1, max(0, (b.age - start) / (end - start)))
      let arc = 4 * u * (1 - u)
      let from = own ? near : far
      let to = own ? far : near
      let center = from + (to - from) * u + up * (arc * (own ? 0.87 : 0.32))
      let angle = (own ? b.side : -b.side) * (0.64 - 1.28 * u)
      let x = (right * cos(angle) + vertical * sin(angle)) * (0.12 * show)
      let y = (vertical * cos(angle) - right * sin(angle)) * (0.12 * show)
      let silk = own ? C(0.85, 0.13, 0.23, show) : C(0.16, 0.57, 0.89, show)
      let seam = C(1, 0.81, 0.33, show)
      let foot = center - y * 0.82
      let neck = center + y * 0.67
      quad(
        foot - x * 0.52, foot + x * 0.52, center + x, center - x, silk * C(0.42, 0.42, 0.42, 1),
        silk)
      quad(center - x, center + x, neck + x * 0.38, neck - x * 0.38, silk, seam)
      quad(
        neck - x * 0.26, neck + x * 0.26, neck + y * 0.56 + x * 0.65, neck + y * 0.56 - x * 0.65,
        seam, silk)
    }
  }

  mutating func understudyInk(
    _ b: BattleBeat, _ root: V, _ target: V, _ axis: V, _ right: V, _ vertical: V
  ) {
    // Two identical curling brows. The original stays visible as the
    // caster traces its own copy from the bridge out to the temples.
    for copy in [false, true] {
      let t = b.age - (copy ? 41 : 0)
      let open = smooth(t, 32, 75)
      let alpha = open * (1 - smooth(b.age, copy ? 149 : 125, copy ? 183 : 157))
      guard alpha > 0 else { continue }
      let pivot = copy ? root + axis * 0.53 + V(0, 0.93, 0) : target - axis * 0.53 + V(0, 0.41, 0)
      let tilt = 0.29 * (1 - smooth(t, 52, 78))
      let x = right * cos(tilt) + vertical * sin(tilt)
      let y = vertical * cos(tilt) - right * sin(tilt)
      for sign: Float in [-1, 1] {
        var path = [V]()
        var widths = [V]()
        for i in 0...12 {
          let f = Float(i) / 12
          let u = f * open
          let rise = 0.073 * sin(2 * .pi * u) + 0.15 * u * u
          path.append(pivot + x * (sign * (0.015 + 0.33 * u)) + y * rise)
          widths.append(y * (0.047 * sin(.pi * f)))
        }
        strip(path, widths, C(0.92, 0.68, 1, alpha), 1)
      }
      let jewel = pivot + y * 0.092
      let a = x * (0.041 * open)
      let d = y * (0.071 * open)
      quad(
        jewel - d, jewel + a, jewel + d, jewel - a, C(0.63, 0.31, 0.91, alpha),
        C(1, 0.96, 0.73, alpha))
    }
  }

  mutating func sleeveSnatchInk(_ b: BattleBeat, _ root: V, _ axis: V) {
    // Set an empty hook. Its point whips shut and hides under the
    // caster's guard. The later stolen move belongs to the cartridge.
    let show = b.timeline.envelope(.announce, 37, 68, 97, 132)
    guard show > 0 else { return }
    let reach = b.timeline.envelope(.announce, 49, 76, 78, 98)
    let shut = smooth(b.age, 76, 95)
    let up = V(0, 1, 0)
    let across = cross(axis, up)
    let snap = b.timeline.envelope(.announce, 74, 82, 86, 99)
    // Project the crook out past the leading wrist. As the arm turns back
    // in, the point folds over the ribbon and trails the closing fist.
    let reveal = b.side > 0 ? reach : 0
    let lead = root + axis * (0.29 + 0.19 * reach) + across * (0.19 * reveal)
    let wrist = lead + up * (0.31 - 0.085 * shut)
    let first = vertices.count
    var path = [V]()
    var widths = [V]()
    for i in 0...26 {
      let f = Float(i) / 26
      let curl = smooth(f, 0.69, 1)
      let a = -1.41 + 2.65 * f + (0.84 + 0.83 * snap) * curl
      let radius = 0.34 + reach * 0.13 - shut * 0.17
      let radial = axis * cos(a) + across * sin(a)
      let height = f * (0.26 + reach * 0.33) - curl * (0.21 + 0.095 * snap)
      // From behind, the sleeve must go round the shoulder rather than
      // vanish under the head. It closes onto the same guard on both sides.
      let sweep = across * (0.31 * sin(a) * reveal)
      path.append(wrist + radial * radius + sweep + up * height)
      let cut = sin(.pi * f) * (0.53 + f) + 0.31 * MoveSculpt.arc(f, 0.74, 1)
      widths.append((up - radial * (0.59 - 1.26 * f)) * (0.113 * show * cut))
    }
    strip(path, widths, C(0.077, 0.027, 0.19, 0.91 * show), 0)
    let edge = zip(path, widths).map { $0 + $1 * 0.86 }
    strip(edge, widths.map { $0 * 0.36 }, C(1, 0.29, 0.67, show), 1)
    // One reflection races along the edge. Keep the inside dark.
    let light = smooth(b.age, 47, 88)
    let edgeWidths = widths.enumerated().map { i, w in
      w * (0.46 * MoveSculpt.arc(Float(i) / 26, light - 0.19, light + 0.19))
    }
    strip(edge, edgeWidths, C(1, 0.95, 0.72, show), 2)
    anchorPlates(from: first, at: wrist)
    bend(-axis, C(wrist + axis * 0.24, 0.25 * snap))
  }
}
