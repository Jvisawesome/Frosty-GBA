import CoreGraphics
import Foundation
import simd

// Moves and rigs are authored on a short lane, 2.6 tiles between two marks.
// The world lane is longer. Each fighter and everything around it moves as
// one rigid piece, and only the empty ground between them is stretched. The
// attacker's own offset closes during its wind-up, so a blow still lands on
// the body it was authored against.
struct BattleStage {
  typealias V = SIMD3<Float>
  typealias C = SIMD4<Float>
  static let origin = V2(10, 15)
  static let axis = V2(0.8, -0.6)  // from the partner to the opponent
  static let mark: Float = 1.3
  static let lens: Float = 2.58  // Frame.encounterLens
  static let stand: Float = 2.05
  // The arenas have their rings painted at the authored marks.
  static var spread: Float { stand / mark }

  private(set) var tick = -1
  private(set) var live = false
  // Lane offsets of the partner and the opponent, and their authored places.
  private(set) var shift = V2.zero
  private var root = V2(-mark, mark)
  private var home = V2.zero
  private var side: Float = 1
  private var hop: Float = 0
  private var busy = false
  private struct Form { var front: Float = 0.6, back: Float = 0.6, half: Float = 0.5, height: Float = 1.2 }
  private var forms = (Form(), Form())
  private(set) var view = View()
  // How far the two skins stand out from where the effects expect them.
  private var surface = V2.zero

  private struct Strike {
    var key = ""
    var reach: Float, surface: Float
    var gap: Float = 1.2
  }
  private var strike: Strike?
  private static func key(_ event: Encounter, _ beat: BattleBeat) -> String {
    "\(event.ally.species)/\(event.foe.species)/\(beat.move.rawValue)/\(beat.side)"
  }
  private static let probe = Encounter()

  // Put both rigs into the instant of contact once, before the blow, and
  // measure them there.
  mutating func measure(_ event: Encounter, _ rigs: [Int32: (Encounter) -> [simd_float4x4]]) {
    guard live, let beat = event.shot, !beat.staged else { return }
    let key = Self.key(event, beat)
    guard strike?.key != key else { return }
    let ally = beat.side > 0
    let from = ally ? event.allySlot : event.foeSlot, to = ally ? event.foeSlot : event.allySlot
    let near = ally ? event.ally.species : event.foe.species, far = ally ? event.foe.species : event.ally.species
    let reaching = !beat.ranged && !beat.status
    let probe = Self.probe
    probe.ally = event.ally
    probe.foe = event.foe
    probe.mode = 3
    probe.releaseFrame = 170
    probe.tick = event.tick
    probe.duel.active = true
    var blow = beat
    blow.age = reaching ? 206 : 90
    // Measure the skin at full extension, after the local hit-stop lead.
    blow.contact = reaching ? beat.move.contactLead : nil
    // The struck body, standing.
    probe.beat = nil
    let still = Pose(position: .zero, yaw: 0)
    let target = Self.shape(rigs[to]?(probe.performer(to)), Self.body(far, event.duel.costumes[to]), still)
    probe.beat = blow
    var pose = still
    if reaching { blow.apply(&pose, actor: beat.side) }
    let travel = dot(pose.position, Self.axis) * beat.side
    let striker = Self.shape(rigs[from]?(probe.performer(from)), Self.body(near, event.duel.costumes[from]), pose)
    probe.beat = nil
    let height = max(0.6, target.map(\.y).max() ?? 1.2)
    func lead(_ points: [V], _ low: Float, _ high: Float) -> V? {
      let kept = points.filter { abs($0.x) < 0.75 && $0.y > low && $0.y < high }.sorted { $0.z > $1.z }
      return kept.isEmpty ? nil : kept[min(kept.count - 1, kept.count / 60)]
    }
    guard let tip = lead(striker, 0.08, height + 0.2) else { return }
    let level = min(tip.y, height - 0.25)
    let skin = lead(target, level - 0.32, level + 0.32) ?? lead(target, 0.05, height)
    strike = Strike(key: key, reach: tip.z, surface: skin?.z ?? 0.58, gap: 2 * Self.mark - travel)
  }
  // The body as posed, facing +Z, with the performance's own lean and turn.
  private static func shape(_ palette: [simd_float4x4]?, _ body: Body, _ pose: Pose) -> [V] {
    var points = palette.map { rig in body.cloud.compactMap { $0.posed(rig) } } ?? []
    if points.isEmpty { points = body.cloud.map(\.point) }
    if points.isEmpty { points = body.ridge + [V(0, body.top.y * 0.5, body.front)] }
    let turn = simd_quatf(angle: pose.yaw, axis: V(0, 1, 0)) * simd_quatf(angle: pose.tilt, axis: V(1, 0, 0))
    return points.map { turn.act($0 * pose.scale) + V(0, pose.lift, 0) }
  }

  static func lane(_ p: V2) -> Float { dot(p - origin, axis) }

  // MARK: Timing

  // When the authored performance itself moves in, and when it goes home.
  struct Approach {
    var reach = false
    var go = V2(118, 184), back = V2(9, 30)
    var leap: Float = 0
    var gap: Float = 1.2  // between the two roots at the blow
  }
  private static var approaches = [BattleBeat.Move: Approach]()
  static func approach(_ move: BattleBeat.Move) -> Approach {
    if let known = approaches[move] { return known }
    var result = Approach()
    var beat = BattleBeat(move: move, side: 1)
    result.reach = !beat.ranged && !beat.status
    guard result.reach else {
      approaches[move] = result
      return result
    }
    func travel(_ age: Float, _ contact: Float?) -> Float {
      beat.age = age
      beat.contact = contact
      var p = Pose(position: .zero, yaw: 0)
      beat.apply(&p, actor: 1)
      return dot(p.position, axis)
    }
    let ready = travel(200, nil)
    if ready > 0.45 {
      let ages = stride(from: Float(40), through: 200, by: 4)
      let first = ages.first { travel($0, nil) > ready * 0.12 } ?? 118
      let last = ages.first { travel($0, nil) > ready * 0.88 } ?? 184
      // A blink of a dash still needs time to cover the longer lane.
      let middle = (first + last) * 0.5
      let half = max(31, (last - first) * 0.5 + 7)
      result.go = V2(max(26, middle - half), min(192, middle + half))
    } else {
      // The authored lunge is all in the last few frames. Bound in first.
      result.go = V2(112, 180)
      result.leap = 0.27
    }
    beat.contact = 0
    var end: Float = 0
    while end < 160 {
      beat.contact = end
      if !beat.active { break }
      end += 1
    }
    let peak = (0...10).map { travel(200, Float($0)) }.max() ?? 1
    result.gap = 2 * mark - peak
    let leave = stride(from: Float(6), to: end, by: 1).first { travel(200, $0) < peak * 0.93 } ?? 9
    let start = min(max(7, leave - 1), end - 18)
    let settled = stride(from: start + 4, to: end, by: 1).first { travel(200, $0) < peak * 0.14 } ?? end
    result.back = V2(start, min(end - 1, max(settled, start + 19)))
    approaches[move] = result
    return result
  }

  // MARK: Actors

  // Broad bodies stand further back, so the clear ground stays the same.
  private static func setback(_ front: Float) -> Float {
    stand - mark + min(1.9, max(-0.45, front - 0.75) * 0.85)
  }

  mutating func update(_ event: Encounter, _ poses: [Int32: Pose]) {
    guard event.inBattle, event.duel.active || event.beat != nil || event.mode >= 3 else {
      live = false
      tick = -1
      return
    }
    let own = event.allySlot, other = event.foeSlot
    let front = V2(Self.resting(own, event.ally.species, event.duel.costumes[own]).front,
                   Self.resting(other, event.foe.species, event.duel.costumes[other]).front)
    let before = home
    busy = event.shot.map { $0.move != .tailWhip } ?? false
    func form(_ body: Body) -> Form {
      Form(front: min(3.2, body.front), back: min(2.6, body.back), half: min(1.7, body.half),
           height: min(4.6, body.top.y))
    }
    forms = (form(Self.resting(own, event.ally.species, event.duel.costumes[own])),
             form(Self.resting(other, event.foe.species, event.duel.costumes[other])))
    let rest = V2(-Self.setback(front.x), Self.setback(front.y))
    if !event.duel.active, tick < 0 {
      // The first battle grows out of the field without a cut.
      home = .zero
      shift = .zero
      live = true
      tick = event.tick
    }
    let ease = 0.028 * Float(min(12, max(0, event.tick - tick)))
    home = event.duel.active ? (live && tick >= 0 ? before + (rest - before) * 0.08 : rest)
      : home + simd_clamp(rest - home, V2(repeating: -ease), V2(repeating: ease))
    root = V2(poses[own].map { Self.lane($0.position) } ?? -Self.mark,
              poses[other].map { Self.lane($0.position) } ?? Self.mark)
    var goal = home
    hop = 0
    surface = .zero
    if let beat = event.shot, !beat.staged {
      side = beat.side
      if strike?.key != Self.key(event, beat) { strike = nil }
      let edge = strike ?? Strike(reach: side > 0 ? front.x : front.y, surface: side > 0 ? front.y : front.x)
      // Effects are drawn for bodies about this deep.
      surface = V2(min(1.0, max(-0.15, edge.reach - 0.6)), min(1.9, max(-0.35, edge.surface - 0.58)))
      if event.duel.capture != nil { surface = .zero }
      let plan = Self.approach(beat.move)
      if plan.reach {
        let close = Self.closing(beat, plan)
        // Land with the leading edge of one body on the surface of the other,
        // wherever this pair's own shapes put them.
        var edge = strike ?? Strike(reach: beat.side > 0 ? front.x : front.y,
                                    surface: beat.side > 0 ? front.y : front.x, gap: plan.gap)
        // Some performances time their last step differently. Trust the blow.
        if let age = beat.contact, age <= 4, abs(root.y - root.x - edge.gap) < 0.7 {
          edge.gap = root.y - root.x
          strike?.gap = edge.gap
        }
        let room = min(2.6, max(-1.9, edge.reach + edge.surface - 0.10 - edge.gap))
        let landing = beat.side > 0 ? home.y - room : home.x + room
        if beat.side > 0 {
          goal.x += (landing - home.x) * close.x
        } else {
          goal.y += (landing - home.y) * close.x
        }
        hop = close.y
      }
    }
    let dt = Float(event.tick - tick)
    if live, dt >= 0, dt < 12 {
      // A menu can cut a performance short. Walk the remainder off.
      let step = 0.17 * max(dt, 0)
      shift += simd_clamp(goal - shift, V2(repeating: -step), V2(repeating: step))
    } else {
      shift = goal
    }
    tick = event.tick
    live = true
  }

  // Closing fraction, and the height of a bound that carries it.
  private static func closing(_ beat: BattleBeat, _ plan: Approach) -> V2 {
    let t = beat.performanceAge
    if beat.collapse { return .zero }
    if beat.missed {
      return V2(0.8 * smooth(t, 52, 99) * (1 - smooth(t, 106, 143)), 0)
    }
    let u = min(1, max(0, (t - plan.go.x) / (plan.go.y - plan.go.x)))
    // Level speed through the middle, with soft ends.
    let run = 0.45 * u + 0.55 * u * u * (3 - 2 * u)
    let blow = beat.contact.map { smooth($0, 0, 4) } ?? 0
    let quit = beat.contact.map { smooth($0, plan.back.x, plan.back.y) } ?? smooth(beat.age, 232, 262)
    let done = beat.knockout ? smooth(beat.contact ?? 0, plan.back.x, plan.back.y) : quit
    return V2((0.88 * run + (1 - 0.88 * run) * blow) * (1 - done),
              plan.leap * 4 * u * (1 - u) * (beat.contact == nil ? 1 : 0))
  }

  // MARK: Field

  // Offset of a point of the lane. Each fighter's own space is rigid, the
  // skins facing each other carry their contact effects with them, and the
  // difference is taken up in the open ground.
  func offset(_ s: Float) -> Float {
    let q = s * side
    let a = side > 0 ? root.x : -root.y, b = side > 0 ? root.y : -root.x
    let from = side > 0 ? shift.x : -shift.y, to = side > 0 ? shift.y : -shift.x
    let rest = side > 0 ? home.x : -home.y
    let trail = a - 0.62
    var x = (min(-Self.mark, trail - 0.7), trail, a + 0.12, a + 0.46, a + 0.76, b - 0.76, b - 0.42, b - 0.08)
    let gap = max(0.24, b - a)
    if gap < 1.62 {
      // Closer than the two margins. Share out what there is.
      let k = gap / 1.62, left = (a + b - gap) * 0.5, right = left + gap
      x.2 = left + 0.12 * k
      x.3 = left + 0.42 * k
      x.4 = left + 0.70 * k
      x.5 = right - 0.70 * k
      x.6 = right - 0.40 * k
      x.7 = right - 0.08 * k
      x.1 = min(x.1, x.2 - 0.1)
      x.0 = min(x.0, x.1 - 0.5)
    }
    var y = (rest, from, from, from + surface.x, from + surface.x, to - surface.y, to - surface.y, to)
    // Never fold the ground over itself: every stretch keeps some length.
    let whole = x.7 - x.2
    y.7 = max(y.7, y.2 - 0.78 * whole)
    let keep = min(0.30, 0.9 * (whole + y.7 - y.2) / whole) - 1
    y.3 = max(y.3, y.2 + keep * (x.3 - x.2))
    y.4 = max(y.4, y.3 + keep * (x.4 - x.3))
    y.5 = max(y.5, y.4 + keep * (x.5 - x.4))
    y.6 = max(y.6, y.5 + keep * (x.6 - x.5))
    y.6 = min(y.6, y.7 - keep * (x.7 - x.6))
    y.5 = min(y.5, y.6 - keep * (x.6 - x.5))
    y.4 = min(y.4, y.5 - keep * (x.5 - x.4))
    y.3 = min(y.3, y.4 - keep * (x.4 - x.3))
    y.0 = min(y.0, y.1 + 0.72 * (x.1 - x.0))
    func blend(_ lo: Float, _ hi: Float, _ p: Float, _ r: Float) -> Float {
      let u = min(1, max(0, (q - lo) / max(0.001, hi - lo)))
      return p + (r - p) * (0.6 * u + 0.4 * u * u * (3 - 2 * u))
    }
    let v: Float
    if q <= x.1 { v = blend(x.0, x.1, y.0, y.1) }
    else if q <= x.3 { v = blend(x.2, x.3, y.2, y.3) }
    else if q <= x.4 { v = blend(x.3, x.4, y.3, y.4) }
    else if q <= x.5 { v = blend(x.4, x.5, y.4, y.5) }
    else if q <= x.6 { v = blend(x.5, x.6, y.5, y.6) }
    else { v = blend(x.6, x.7, y.6, y.7) }
    return side * v
  }
  func place(_ p: V2) -> V2 { live ? p + Self.axis * offset(Self.lane(p)) : p }
  func place(_ p: V) -> V {
    let q = place(V2(p.x, p.z))
    return V(q.x, p.y, q.y)
  }
  // A real joint already includes the full reach of a long arm. The
  // field warp would add it again. Invert the monotone lane stretch
  // once per emitter so a flame or cuff stays locked to the rigid skin.
  func socket(_ p: V) -> V {
    guard live else { return p }
    let at = Self.lane(V2(p.x, p.z))
    let target = at + (side > 0 ? shift.x : shift.y)
    var low = target - 5
    var high = target + 5
    for _ in 0..<14 {
      let q = (low + high) * 0.5
      if q + offset(q) < target { low = q } else { high = q }
    }
    let delta = (low + high) * 0.5 - at
    return p + V(Self.axis.x * delta, hop, Self.axis.y * delta)
  }
  private func place(_ p: C) -> C { C(place(V(p.x, p.y, p.z)), p.w) }

  func place(_ poses: [Int32: Pose], _ event: Encounter) -> [Int32: Pose] {
    guard live else { return poses }
    var result = poses
    for (id, pose) in poses {
      if id == event.allySlot {
        result[id]!.position += Self.axis * shift.x
        if side > 0 { result[id]!.lift += hop }
      } else if id == event.foeSlot {
        result[id]!.position += Self.axis * shift.y
        if side < 0 { result[id]!.lift += hop }
      } else {
        result[id]!.position = place(pose.position)
      }
    }
    return result
  }
  // The strokes are built against the authored bodies. Keep their facing.
  func eye(_ eye: V) -> V {
    guard live else { return eye }
    let slide = side > 0 ? shift.y : shift.x
    return eye - V(Self.axis.x, 0, Self.axis.y) * slide
  }
  func place(_ light: BattleInk.Impact) -> BattleInk.Impact {
    guard live, light.source.w > 0 else { return light }
    var result = light
    result.source = place(light.source)
    return result
  }
  func place(_ turf: BattleInk.Turf) -> BattleInk.Turf {
    guard live else { return turf }
    var result = turf
    withUnsafeMutableBytes(of: &result.tracks) { raw in
      let tracks = raw.bindMemory(to: C.self)
      for i in tracks.indices where tracks[i].w > 0 {
        let p = place(V2(tracks[i].x, tracks[i].y))
        tracks[i].x = p.x
        tracks[i].y = p.y
      }
    }
    result.fronts = (place(turf.fronts.0), place(turf.fronts.1), place(turf.fronts.2))
    return result
  }

  // A leaf, a spark or a thrown ball keeps its shape and travels as one.
  // Beams, trails and sheets take the stretch along their length.
  func place(_ vertices: inout [BattleInk.Vertex]) {
    guard live, !vertices.isEmpty else { return }
    BattleSolids.move(&vertices, along: Self.axis) { offset($0) }
  }

  // MARK: Camera

  // The extra ground mostly runs away from the lens on a tall screen, which
  // keeps both bodies large, and mostly across a wide one.
  func compose(
    _ event: Encounter, aspect: Float, center: inout V, theta: inout Float, slope: inout Float,
    size: inout Float
  ) {
    guard live else { return }
    let s = Self.lane(V2(center.x, center.z))
    let slide = offset(s)
    center.x += Self.axis.x * slide
    center.z += Self.axis.y * slide
    let authored = max(0.9, abs(root.y - root.x))
    let actual = max(authored, abs(root.y + shift.y - root.x - shift.x))
    let ratio = actual / authored
    // Leave the inserts on a single subject alone.
    let pair = event.shot.map { !$0.targetsSelf && $0.move != .tailWhip } ?? false
    let both = pair ? 1 : 1 - smooth(abs(s), 0.75, 1.45)
    let wide = smooth(aspect, 0.8, 1.7)
    let lane = atan2(-Self.axis.x, -Self.axis.y)
    let off = theta - lane
    let gain = 0.30 + 0.45 * wide
    let sine = min(0.985, abs(sin(off)) * (1 + (ratio - 1) * gain) / ratio)
    var turned = asin(sine)
    if abs(off) > .pi / 2 { turned = .pi - turned }
    let turn = (off < 0 ? -turned : turned) - off
    // The two inverse-sine solutions are far apart with long bodies.
    // As a shot crosses a side view, make room by pulling back instead
    // of swinging around to the opposite end of the lane.
    let orbit = smooth(abs(cos(off)), 0, 0.058)
    theta += turn * (0.35 + 0.65 * both) * orbit
    slope += min(0.3, 0.14 * (ratio - 1)) * both * (1 - 0.6 * wide)
      + (busy ? 0.10 * both * (1 - wide) : 0)
    size *= 1 + min(0.42, (ratio - 1) * (0.20 + 0.10 * wide)) * both
    // The close-up follows the ball. Fitting both battlers here shifts it below the frame.
    if event.duel.capture != nil { return }
    // Android: bodies have their real sizes. Come closer to small ones, and give large ones room.
    let tallest = max(forms.0.height, forms.1.height, 0.7 * max(forms.0.half, forms.1.half) * 2)
    let duo = 0.64 + 0.36 * smooth(tallest, 0.35, 1.45) + 0.14 * max(0, min(3, tallest - 2.1))
    let one = s < 0 ? forms.0 : forms.1
    let solo = min(1.9, max(0.5, max(one.height, 1.1 * one.half * 2) / 1.3))
    let near = duo * both + solo * (1 - both)
    size *= near
    center.y *= 0.35 + 0.65 * near
    fit(aspect, both, lane, orbit, &center, &theta, slope, &size)
  }

  // Keep both whole. On a tall screen the near one stands low, the far one
  // high, and the blow travels up between them. Swing behind the lane first,
  // then slide, and only then step back.
  private func fit(
    _ aspect: Float, _ both: Float, _ lane: Float, _ orbit: Float, _ center: inout V,
    _ theta: inout Float,
    _ slope: Float, _ size: inout Float
  ) {
    let tall = 1 - smooth(aspect, 0.7, 1.15)
    guard busy || tall < 1, both > 0.01 else { return }
    // Once they meet, look at the blow from the side, not over a shoulder.
    let near = 1 - smooth(abs(root.y + shift.y - root.x - shift.x), 1.9, 3.3)
    // A broad back needs a wider berth to see past.
    let hides = smooth(forms.0.half - forms.1.half, 0.25, 0.55)
    let broad = 0.22 * smooth(forms.0.half, 0.6, 0.95) * (1 - near) + 0.70 * hides
    let open = 0.36 + 0.55 * near + broad
    let across = V2(-Self.axis.y, Self.axis.x)
    var points = [V]()
    for (s, way, form) in [(root.x + shift.x, Float(1), forms.0), (root.y + shift.y, Float(-1), forms.1)] {
      let foot = Self.origin + Self.axis * s
      for (z, x) in [(form.front, Float(0)), (-form.back, 0), (0.1, form.half), (0.1, -form.half)] {
        let p = foot + Self.axis * (z * way) + across * x
        points.append(V(p.x, 0, p.y))
        points.append(V(p.x, z < 0 ? form.height * 0.5 : form.height, p.y))
      }
    }
    var turn = theta, focus = center, half = size
    let lean = atan2(sin(theta - lane), cos(theta - lane))
    // Android: a giant must not hide a small one between moves either.
    if busy || hides > 0, near + broad > 0, abs(sin(lean)) < sin(open) {
      let side = lean < 0 ? -Float(1) : 1
      turn = theta + side * (abs(lean) > .pi / 2 ? .pi - open : open) - lean
    }
    let limit: Float = 0.92
    let level: Float = -0.24
    for _ in 0..<14 {
      let back = V(sin(turn), slope, cos(turn)) * (half * Self.lens)
      let z = normalize(back), x = normalize(cross(V(0, 1, 0), z)), y = cross(z, x)
      var lo = V2(repeating: 9), hi = V2(repeating: -9)
      for p in points {
        let d = p - focus
        let w = Self.lens / max(0.5, length(back) - dot(d, z))
        let q = V2(dot(d, x) * w / aspect, dot(d, y) * w)
        lo = simd_min(lo, q)
        hi = simd_max(hi, q)
      }
      if tall < 1 {
        // A wide screen is short. Leave room over the heads for the plates.
        let high: Float = 0.40
        let room = high + 0.16 * (1 - smooth(aspect, 1.45, 1.9))
        if hi.y > room { focus += y * ((hi.y - room) * half * 0.8 * (1 - tall)) }
        if hi.y - lo.y > 1.35 { half *= 1 + (min(1.08, (hi.y - lo.y) / 1.35) - 1) * (1 - tall) }
        if lo.y < -0.95 { half *= 1 + (min(1.08, (room - lo.y) / (room + 0.95)) - 1) * (1 - tall) }
        if !busy {
          // Android: between moves too, neither may stand outside the picture.
          let span = hi.x - lo.x
          if span > 2 * limit { half *= min(1.10, span / (2 * limit)) }
          let slide = span > 2 * limit ? (lo.x + hi.x) * 0.5 : max(0, hi.x - limit) + min(0, lo.x + limit)
          focus += x * (slide * half * aspect)
          continue
        }
      }
      let span = hi.x - lo.x
      if span > 2 * limit {
        let off = turn - lane
        // From straight behind, the near one would hide the far one.
        let least = open
        if abs(off) > least + 0.01, abs(off) < .pi - least {
          let sine = max(sin(least), abs(sin(off)) * max(0.8, 2 * limit / span))
          let next = abs(off) > .pi / 2 ? .pi - asin(sine) : asin(sine)
          let adjusted = lane + (off < 0 ? -next : next)
          if orbit < 1 {
            turn += (adjusted - turn) * orbit
            half *= 1 + (1 - orbit) * min(0.10, span / (2 * limit) - 1)
          } else {
            turn = adjusted
          }
        } else {
          half *= min(1.10, span / (2 * limit))
        }
      }
      // And no smaller than they need to be.
      let full = max(span / (1.62 * limit), (hi.y - lo.y) / 1.25)
      if tall > 0, full < 1, half > size * 0.70 { half *= 1 - (1 - max(0.92, full)) * tall }
      if hi.y - lo.y > 1.5 { half *= min(1.08, (hi.y - lo.y) / 1.5) }
      let middle = (lo.x + hi.x) * 0.5
      let slide = span > 2 * limit ? middle : max(0, hi.x - limit) + min(0, lo.x + limit)
      focus += x * (slide * half * aspect)
      focus += y * (((lo.y + hi.y) * 0.5 - level) * half * 0.8 * tall)
    }
    theta += (turn - theta) * both
    center += (focus - center) * both
    size += (half - size) * both
  }

  // MARK: Screen

  struct View {
    var clip = matrix_identity_float4x4
    var ready = false
    // Unit coordinates of the whole window, from the top left.
    func project(_ p: V) -> CGPoint? {
      let q = clip * C(p, 1)
      guard ready, q.w > 0.05 else { return nil }
      return CGPoint(x: CGFloat(0.5 + 0.5 * q.x / q.w), y: CGFloat(0.5 - 0.5 * q.y / q.w))
    }
  }
  mutating func frame(_ clip: simd_float4x4) {
    view = View(clip: clip, ready: live)
  }
  // Off its mark, in the middle of a strike.
  func away(ally: Bool) -> Bool {
    let place = ally ? root.x + shift.x + Self.mark - home.x : root.y + shift.y - Self.mark - home.y
    return abs(place) > 0.5
  }
  // Where a fighter stands between actions, never where a lunge carries it.
  func post(ally: Bool) -> V2 {
    Self.origin + Self.axis * (ally ? home.x - Self.mark : home.y + Self.mark)
  }

  // The top of a resting body and the box around its face, in window units.
  typealias Perch = (crown: CGPoint, face: CGRect, body: CGRect)
  func perch(ally: Bool, _ event: Encounter) -> Perch? {
    let species = ally ? event.ally.species : event.foe.species
    let costume = event.duel.costumes[ally ? event.allySlot : event.foeSlot]
    let slot = ally ? event.allySlot : event.foeSlot
    return Self.perch(Self.resting(slot, species, costume), at: post(ally: ally),
                      facing: Self.axis * (ally ? 1 : -1), reach: 0.17, view.project)
  }
  static func perch(
    _ body: Body, at place: V2, facing: V2, size: Float = 1, reach: CGFloat, _ project: (V) -> CGPoint?
  ) -> Perch? {
    func world(_ point: V) -> V {
      let v = point * size
      let p = place + facing * v.z + V2(facing.y, -facing.x) * v.x
      return V(p.x, v.y + 0.012, p.y)
    }
    guard var crown = project(world(body.top)) else { return nil }
    // A long back seen from the front rises behind its own head.
    var whole = CGRect(origin: crown, size: .zero)
    for point in body.ridge {
      guard let p = project(world(point)) else { continue }
      whole = whole.union(CGRect(origin: p, size: .zero))
      if let foot = project(world(V(point.x, 0.05, point.z))) {
        whole = whole.union(CGRect(origin: foot, size: .zero))
      }
      guard abs(p.x - crown.x) < reach else { continue }
      crown.y = min(crown.y, p.y)
    }
    var box = CGRect.null
    for x in [body.face.0.x, body.face.1.x] {
      for y in [body.face.0.y, body.face.1.y] {
        for z in [body.face.0.z, body.face.1.z] {
          guard let p = project(world(V(x, y, z))) else { return nil }
          box = box.union(CGRect(origin: p, size: .zero))
        }
      }
    }
    return (crown, box, whole)
  }

  // MARK: Bodies

  struct Body {
    var front: Float = 0.6, back: Float = 0.6, half: Float = 0.5
    var top = V(0, 1.2, 0.2)
    var ridge = [V]()        // the back, nose to tail
    var face = (V(-0.25, 0.7, 0.2), V(0.25, 1.1, 0.6))
    fileprivate var crest = [Pin](), eyes = [Pin](), cloud = [Pin]()

    var low = V.zero, high = V.zero, grown: Float = 1
    fileprivate mutating func grow(_ s: Float) {
      guard s != 1 else { return }
      grown = s
      front *= s; back *= s; half *= s; top *= s; low *= s; high *= s
      ridge = ridge.map { $0 * s }
      face = (face.0 * s, face.1 * s)
      func up(_ p: Pin) -> Pin { var q = p; q.point *= s; q.grown = s; return q }
      crest = crest.map(up); eyes = eyes.map(up); cloud = cloud.map(up)
      tail = tail.map(up)
      lips = lips.map { (up($0.0), up($0.1)) }
      leerEyes = leerEyes.map { (up($0.0), up($0.1)) }
      forefeet = (forefeet.left.map(up), forefeet.right.map(up))
    }

    fileprivate var tail: Pin?
    fileprivate var lips: (Pin, Pin)?
    fileprivate var leerEyes: (Pin, Pin)?
    fileprivate var forefeet = (left: Optional<Pin>.none, right: Optional<Pin>.none)

    func rearPoint(_ bones: [simd_float4x4]?) -> V {
      if let bones, let point = tail?.posed(bones) { return point }
      return tail?.point ?? ridge.first ?? V(0, 0.39, -back)
    }

    func forefoot(_ bones: [simd_float4x4]?, left: Bool) -> V? {
      guard let bones else { return nil }
      return (left ? forefeet.left : forefeet.right)?.posed(bones)
    }

    func leerOrigin(_ bones: [simd_float4x4]?, ally: Bool) -> V {
      if let bones, let leerEyes,
        let eye = (ally ? leerEyes.0 : leerEyes.1).posed(bones) { return eye }
      let middle = (face.0 + face.1) * 0.5
      return V(middle.x, middle.y, face.1.z)
    }

    func howlOrigin(_ bones: [simd_float4x4]?) -> V {
      if let bones, let lips, let upper = lips.0.posed(bones), let lower = lips.1.posed(bones) {
        return (upper + lower) * 0.5
      }
      return V((face.0.x + face.1.x) * 0.5, face.0.y, face.1.z)
    }
  }
  fileprivate struct Pin {
    var point: V
    let joints: SIMD4<UInt8>
    let weights: SIMD4<Float>
    var grown: Float = 1
    func posed(_ palette: [simd_float4x4]) -> V? {
      var p = C.zero
      for i in 0..<4 where weights[i] > 0 {
        guard palette.indices.contains(Int(joints[i])) else { return nil }
        p += palette[Int(joints[i])] * C(point / grown, 1) * weights[i]
      }
      return V(p.x, p.y, p.z)
    }
  }
  private static var tock = 0
  // A pair is drawn to fit its lanes.
  static private(set) var sizes = [Int32: Float]()
  private static var postures = [Int32: (key: String, species: Int32, body: Body)]()

  // Few species stand the way their mesh was bound. Follow the pose they
  // rest in, slowly enough that breathing never reaches the plate, and keep
  // the last one through an action.
  static func observe(
    _ slot: Int32, _ species: Int32, _ costume: SpeciesAppearance?, _ palette: [simd_float4x4],
    size: Float = 1, hold: Bool
  ) {
    sizes[slot] = size
    let key = costume?.pack.key ?? String(species)
    let old = postures[slot].flatMap { $0.key == key ? $0.body : nil }
    if hold && old != nil { return }
    let bind = body(species, costume)
    let ridge = bind.crest.compactMap { $0.posed(palette) }
    guard !ridge.isEmpty, ridge.count == bind.crest.count,
      ridge.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else { return }
    var now = bind
    now.ridge = ridge
    let eyes = bind.eyes.compactMap { $0.posed(palette) }
    if let first = eyes.first {
      let lo = eyes.reduce(first) { simd_min($0, $1) }, hi = eyes.reduce(first) { simd_max($0, $1) }
      now.face = (lo - V(0.05, 0.12, 0.05), hi + V(0.05, 0.06, 0.12))
      now.top = V((lo.x + hi.x) * 0.5, hi.y, (lo.z + hi.z) * 0.5)
    } else {
      let head = zip(bind.crest, ridge).filter { $0.0.point.z > bind.top.z - 0.35 }.map { $0.1 }
      now.top = head.max { $0.y < $1.y } ?? now.top
      let drop = now.top - bind.top
      now.face = (bind.face.0 + drop, bind.face.1 + drop)
    }
    if let old, old.ridge.count == ridge.count {
      func ease(_ a: V, _ b: V) -> V { a + (b - a) * 0.05 }
      now.ridge = zip(old.ridge, now.ridge).map { ease($0, $1) }
      now.top = ease(old.top, now.top)
      now.face = (ease(old.face.0, now.face.0), ease(old.face.1, now.face.1))
    }
    if old == nil || slot.isMultiple(of: 2) == (tock % 2 == 0) {
      let lead = bind.cloud.compactMap { $0.posed(palette) }.filter { abs($0.x) < 0.7 }.map(\.z).sorted()
      if !lead.isEmpty {
        let reach = lead[lead.count - 1 - lead.count / 50]
        now.front = old.map { $0.front + (reach - $0.front) * 0.06 } ?? reach
      }
    } else if let old { now.front = old.front }
    tock &+= 1
    postures[slot] = (key, species, now)
  }
  static func resting(_ slot: Int32, _ species: Int32, _ costume: SpeciesAppearance?) -> Body {
    if let known = postures[slot], known.species == species,
      costume == nil || costume?.pack.key == known.key { return known.body }
    return body(species, costume)
  }

  private static var bodies = [String: Body]()
  #if EMERALD_PACKAGE
  static func resetSession() {
    bodies.removeAll()
    postures.removeAll()
    sizes.removeAll()
    tock = 0
  }
  #endif

  // +Z faces the other fighter. Read from the installed mesh, once each.
  static func body(_ species: Int32, _ costume: SpeciesAppearance?) -> Body {
    let key = costume?.pack.key ?? String(species)
    if let known = bodies[key] { return known }
    let root = costume?.directory ?? Duel.directory.appendingPathComponent(key)
    var result = measure(root) ?? Body()
    // Android: as tall as the Pokédex says.
    let id = costume?.pack.species ?? species
    let pack = costume?.pack ?? Duel.catalog?.lookup(species)?.pack
    let small: [Int32: (Int, Int32)] = [277: (5, 252), 280: (4, 255), 283: (4, 258), 288: (4, 263)]
    let (dm, national) = pack.map { ($0.heightDm, $0.national) } ?? small[species] ?? (0, 0)
    let s = Stature.scale(dm, national: national, crown: result.top.y, low: result.low, high: result.high)
    result.grow(s)
    Stature.known[id] = s
    bodies[key] = result
    return result
  }
  static func front(_ species: Int32, _ costume: SpeciesAppearance?) -> Float {
    body(species, costume).front
  }
  private static func measure(_ root: URL) -> Body? {
    struct Chunk: Decodable { let vertex, start, stride, poses, tex: Int; let skin: Int? }
    struct Scene: Decodable { let chunks: [Chunk] }
    struct Atlas: Decodable { let name: String?; let materials: [String]? }
    struct Pack: Decodable { let atlases: [Atlas]? }
    func read(_ name: String) -> Data? {
      try? Packs.data(root.appendingPathComponent(name))
    }
    let decoder = JSONDecoder()
    guard let mesh = read("scene.bin"), let index = read("scene.json"),
      let scene = try? decoder.decode(Scene.self, from: index) else { return nil }
    let atlases = read("manifest.json").flatMap { try? decoder.decode(Pack.self, from: $0) }?.atlases ?? []
    var points = [V](), eyes = [V](), pins = [Pin](), eyePins = [Pin]()
    mesh.withUnsafeBytes { raw in
      for chunk in scene.chunks {
        let end = min(raw.count, chunk.vertex + chunk.stride)
        let atlas = atlases.indices.contains(chunk.tex - 1) ? atlases[chunk.tex - 1] : nil
        let eye = ([atlas?.name ?? ""] + (atlas?.materials ?? [])).contains {
          $0.lowercased().contains("eye")
        }
        for (n, at) in Swift.stride(from: chunk.vertex, to: end - 19, by: 20).enumerated() {
          func value(_ i: Int) -> Float {
            Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: at + i * 2, as: Int16.self))) / 768
          }
          let p = V(value(0), value(1), value(2))
          points.append(p)
          if eye { eyes.append(p) }
          if let skin = chunk.skin, skin + n * 8 + 8 <= raw.count {
            func byte(_ i: Int) -> UInt8 { raw[skin + n * 8 + i] }
            let w = C(Float(byte(4)), Float(byte(5)), Float(byte(6)), Float(byte(7)))
            let pin = Pin(point: p, joints: SIMD4(byte(0), byte(1), byte(2), byte(3)),
                          weights: w / max(1, w.sum()))
            pins.append(pin)
            if eye { eyePins.append(pin) }
          }
        }
      }
    }
    guard let first = points.first else { return nil }
    let lo = points.reduce(first) { simd_min($0, $1) }, hi = points.reduce(first) { simd_max($0, $1) }
    let long = max(0.01, hi.z - lo.z), half = max(0.2, 0.35 * hi.x)
    var body = Body()
    body.front = hi.z
    body.back = -lo.z
    body.half = hi.x
    (body.low, body.high) = (lo, hi)
    var slices = [V?](repeating: nil, count: 10)
    var top: V?
    for p in points where abs(p.x) < half {
      let i = min(9, Int((p.z - lo.z) / long * 10))
      if p.y > slices[i]?.y ?? -1 { slices[i] = p }
      // Fans, flukes and tails behind the shoulders are not the head.
      if p.z > -0.05 * long, p.y > top?.y ?? -1 { top = p }
    }
    body.ridge = slices.compactMap { $0 }
    // The highest skin in each cell of a coarse plan of the body.
    var cells = [Int: Pin]()
    for pin in pins where abs(pin.point.x) < half * 1.4 {
      let i = min(11, Int((pin.point.z - lo.z) / long * 12)) * 5
        + min(4, max(0, Int((pin.point.x / (half * 1.4) + 1) * 2.5)))
      if pin.point.y > cells[i]?.point.y ?? -1 { cells[i] = pin }
    }
    let step = max(1, pins.count / 420)
    body.cloud = Swift.stride(from: 0, to: pins.count, by: step).map { pins[$0] }
    // Use the hindmost raised patch for the light source. Ignore ground
    // contact, where a hind foot can reach back past the end of a tail.
    for pin in pins {
      if pin.point.y > 0.12 * hi.y, pin.point.z < (body.tail?.point.z ?? 0) {
        body.tail = pin
      }
      // Cache the forward toe of each foot in bind space. It remains the
      // same vertex as legs cross. No joint indices depend on a model pack.
      guard pin.point.y < 0.18 * hi.y else { continue }
      if pin.point.x > 0.055, pin.point.z > (body.forefeet.left?.point.z ?? 0) {
        body.forefeet.left = pin
      } else if pin.point.x < -0.055, pin.point.z > (body.forefeet.right?.point.z ?? 0) {
        body.forefeet.right = pin
      }
    }
    body.crest = cells.keys.sorted().compactMap { cells[$0] }
    body.top = top ?? V(0, hi.y, 0)
    body.top.x *= 0.5
    if let seed = eyes.first {
      let a = eyes.reduce(seed) { simd_min($0, $1) }, b = eyes.reduce(seed) { simd_max($0, $1) }
      // On narrow heads the eyes can span the whole width (Ekans).
      if b.y - a.y < 0.5 * hi.y, b.z - a.z < 0.75 * long {
        // Pick the lit eye once per side. Keep the same skin point as the camera crosses.
        func iris(_ side: Float) -> Pin? {
          let center = (a + b) * 0.5
          let aim = V(center.x + side * (b.x - a.x) * 0.33, center.y, b.z)
          return eyePins.min { distance_squared($0.point, aim) < distance_squared($1.point, aim) }
        }
        if let near = iris(-1), let far = iris(1) { body.leerEyes = (near, far) }
      }
      if b.x - a.x < 1.6 * hi.x, b.y - a.y < 0.5 * hi.y {
        body.face = (a - V(0.05, 0.12, 0.05), b + V(0.05, 0.06, 0.12))
        for i in 0..<3 {
          if let low = eyePins.min(by: { $0.point[i] < $1.point[i] }),
            let high = eyePins.max(by: { $0.point[i] < $1.point[i] }) { body.eyes += [low, high] }
        }
        // Sample the skin above and below the mouth once in bind space.
        // No named bones or species assumptions. Limit reach to exclude
        // outstretched wings and use the face box on unskinned bodies.
        let y = max(0.2, (a.y + b.y) * 0.5)
        let tip = min(hi.z, b.z + 0.32 * y)
        func lip(_ drop: Float, _ inset: Float) -> Pin? {
          let aim = V(0, y - drop * y, tip - inset * y)
          return body.cloud.min { distance_squared($0.point, aim) < distance_squared($1.point, aim) }
        }
        if let upper = lip(0.13, 0.02), let lower = lip(0.32, 0.14) { body.lips = (upper, lower) }
        return body
      }
    }
    let z = min(body.top.z, hi.z - 0.1), wide = min(0.3, hi.x * 0.5)
    body.face = (V(-wide, body.top.y * 0.6, z - 0.1), V(wide, body.top.y * 0.95, min(hi.z, z + 0.45)))
    return body
  }
}

// Triangles that share corners belong to one solid. Rebuilt per frame from
// the vertex list alone, so no effect has to declare its parts.
enum BattleSolids {
  static var table = [Int32]()
  static var parent = [Int32]()
  static var low = [Float](), high = [Float]()

  static func move(
    _ vertices: inout [BattleInk.Vertex], along axis: V2, _ offset: (Float) -> Float
  ) {
    let ax = axis.x, az = axis.y
    let count = vertices.count
    var size = 1024
    while size < count * 2 { size *= 2 }
    table = [Int32](repeating: -1, count: size)
    parent = [Int32](repeating: 0, count: count)
    low = [Float](repeating: .infinity, count: count)
    high = [Float](repeating: -.infinity, count: count)
    vertices.withUnsafeMutableBufferPointer { v in
      table.withUnsafeMutableBufferPointer { table in
        parent.withUnsafeMutableBufferPointer { parent in
          low.withUnsafeMutableBufferPointer { low in
            high.withUnsafeMutableBufferPointer { high in
              func find(_ x: Int32) -> Int32 {
                var i = x
                while parent[Int(i)] != i {
                  parent[Int(i)] = parent[Int(parent[Int(i)])]
                  i = parent[Int(i)]
                }
                return i
              }
              let mask = size - 1
              for i in 0..<count {
                let p = v[i].position
                parent[i] = Int32(i)
                var h = Int(truncatingIfNeeded: UInt64(p.x.bitPattern) &* 0x9E3779B1
                  ^ UInt64(p.y.bitPattern) &* 0x85EBCA77 ^ UInt64(p.z.bitPattern) &* 0xC2B2AE3D)
                h = (h ^ (h >> 15)) & mask
                while true {
                  let k = table[h]
                  if k < 0 { table[h] = Int32(i); break }
                  if v[Int(k)].position == p { parent[i] = find(k); break }
                  h = (h + 1) & mask
                }
                if i % 3 == 2 {
                  let a = find(Int32(i - 2)), b = find(Int32(i - 1)), c = find(Int32(i))
                  let r = min(a, b, c)
                  parent[Int(a)] = r
                  parent[Int(b)] = r
                  parent[Int(c)] = r
                }
              }
              for i in 0..<count {
                let r = Int(find(Int32(i)))
                let p = v[i].position
                let s = (p.x - 10) * ax + (p.z - 15) * az
                low[r] = min(low[r], s)
                high[r] = max(high[r], s)
              }
              for i in 0..<count {
                let r = Int(find(Int32(i)))
                let p = v[i].position
                let s = (p.x - 10) * ax + (p.z - 15) * az
                let extent = high[r] - low[r]
                let loose = smooth(extent, 0.75, 1.35)
                var d: Float = 0
                // Double Team and Agility name the lane point they stand on.
                if v[i].brush.w < -50 {
                  d = offset(-100 - v[i].brush.w)
                } else if loose < 1 { d += offset((low[r] + high[r]) * 0.5) * (1 - loose) }
                if v[i].brush.w >= -50, loose > 0 { d += offset(s) * loose }
                v[i].position.x += ax * d
                v[i].position.z += az * d
              }
            }
          }
        }
      }
    }
  }
}

extension BattleStage {
  static func card(_ mon: BattleMon, name: String, ally: Bool) -> StageCard {
    var marks = BattleStageMarks()
    _ = battleStageMarks(mon.species, mon.personality, mon.experience, mon.level, &marks)
    // The cartridge leaves the sign off when the name already carries it.
    let named = name.hasSuffix("♂") || name.hasSuffix("♀")
    return StageCard(name: name, gender: named ? 0 : marks.gender, level: mon.level, hp: mon.hp,
                     maxHP: mon.maxHP, condition: StageCard.condition(mon.status),
                     experience: ally ? marks.progress : nil, ally: ally)
  }
}
