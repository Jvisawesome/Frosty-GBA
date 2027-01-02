import Foundation
import simd

// A move can have one wind-up, three recipients and several independent HP
// writes. The cartridge advances this object once per frame. Rendering never
// advances the clocks, even when drawing the same frame at another aspect.
final class PairEffects {
  typealias Fighter = PairedBattle.Fighter
  typealias V = BattleInk.V
  typealias C = BattleInk.C
  // Android: bodies have their real sizes. What the strokes' heights are multiplied with at each of the
  // four, and how far their fronts reach.
  static var rate = [Float](repeating: 1, count: 4)
  static var front = [Float](repeating: 0.57, count: 4)

  // The singles choreography is authored between two marks 2.6 tiles apart.
  // Rotate its whole coordinate system, including the eye and the pressure
  // fronts. The ground around each body stays rigid, and the length is made
  // up in the empty middle, as on the singles stage.
  private struct Lane {
    let start, forward, across, axis, lateral: V2
    let stretch, turn: Float

    init(_ from: V2, _ to: V2, _ side: Float) {
      start = from
      let d = to - from
      forward = from == to ? normalize(V2((10 - from.x) * 0.46, -side)) : normalize(d)
      across = V2(-forward.y, forward.x)
      axis = V2(0.8, -0.6) * side
      lateral = V2(-axis.y, axis.x)
      stretch = from == to ? 1 : length(d) / 2.6
      turn = atan2(forward.x, forward.y) - atan2(axis.x, axis.y)
    }

    func local(_ p: V2) -> V2 {
      let d = p - start
      return V2(10, 15) + axis * (dot(d, forward) / stretch - 1.3) + lateral * dot(d, across)
    }

    func local(_ p: Pose) -> Pose {
      var pose = p
      pose.position = local(p.position)
      pose.yaw -= turn
      return pose
    }

    func local(_ p: V) -> V {
      let q = local(V2(p.x, p.z))
      return V(q.x, p.y, q.y)
    }

    // Extra distance at a local point, given where the two roots stand now.
    func slack(_ s: Float, _ near: Float, _ far: Float) -> Float {
      let first = (near + 1.3) * (stretch - 1), last = (far + 1.3) * (stretch - 1)
      var lo = near + 0.55, hi = far - 0.55
      if hi - lo < 0.24 {
        let middle = min((lo + hi) * 0.5, far - 0.12)
        lo = middle - 0.12
        hi = middle + 0.12
      }
      let u = min(1, max(0, (s - lo) / (hi - lo)))
      return first + (last - first) * (0.4 * u + 0.6 * u * u * (3 - 2 * u))
    }
    func along(_ p: Pose) -> Float { dot(p.position - V2(10, 15), axis) }

    func world(_ p: V) -> V {
      let d = V2(p.x - 10, p.z - 15)
      let q = start + forward * (dot(d, axis) + 1.3) + across * dot(d, lateral)
      return V(q.x, p.y, q.y)
    }

    func point(_ p: C, _ near: Float, _ far: Float) -> C {
      let slide = axis * slack(dot(V2(p.x - 10, p.z - 15), axis), near, far)
      return C(world(V(p.x + slide.x, p.y, p.z + slide.y)), p.w)
    }

    func vector(_ p: C) -> C {
      let d = V2(p.x, p.z)
      let q = forward * dot(d, axis) + across * dot(d, lateral)
      return C(q.x, p.y, q.y, p.w)
    }
  }

  private final class Stroke {
    let source, target: Int
    let move, caster, receiver: Int32
    let lane: Lane
    let spread: Bool
    var beat: BattleBeat
    var ink = BattleInk()
    var waiting = 0
    private var clock: StrikeClock?
    var blinked = false  // the blow landed on the blink, its health edge follows
    var secondary = false
    var wash: Float = 0
    var returning = false
    var visible: Bool {
      if beat.move == .doubleKick || beat.move == .armThrust, beat.impact >= 30 { return false }
      return beat.active && (!secondary || beat.contact != nil)
    }
    var painting: Bool { visible || (move == 57 && secondary && wash < 17) }

    init?(_ state: PairedBattleFrame, _ user: Fighter, _ recipient: Fighter) {
      source = user.id
      move = state.move
      target = recipient.id
      caster = user.species
      receiver = recipient.species
      spread = state.aim.nonzeroBitCount > 1
      let side: Float = source % 2 == 0 ? 1 : -1
      lane = Lane(PairedBattle.marks[source], PairedBattle.marks[target], side)
      let slot = user.moves.first { $0.id == state.move }
      guard let label = slot.map({ Duel.text($0.name) }) ?? Duel.calledMove(state.move),
        let style = BattleBeat.Move.printed(label[...])
      else { return nil }
      beat = BattleBeat(move: style, side: side)
      beat.razorGathering = move == 13 && source == target
      beat.channelCurse(user.species)
      beat.missed = !spread && state.battle.resultFlags & 1 != 0
      if style == .trick { beat.pocketTrick(user.live.mon.item, recipient.live.mon.item) }
      beat.scriptMove = move
      if !beat.status { clock = StrikeClock(style) }
    }

    func advance(_ f: BattleFrame, _ animating: Bool) {
      if secondary { wash += 1 }
      if beat.contact != nil {
        beat.recover()
        return
      }
      guard !secondary else { return }
      beat.observeThicket(f.move, beat.side, animating && Int(f.attacker) == source)
      waiting = animating ? 0 : waiting + 1
      if beat.status || beat.missed || waiting > 160 || clock?.spent == true {
        beat.age += 1
        return
      }
      var cue = StrikeCue()
      cue.move = move
      cue.side = beat.side
      cue.swinging = animating
      cue.still = f.hitMarker & 0x80 != 0
      cue.saying = f.printing
      cue.left = Float(max(0, f.textLength - f.textOffset))
      let due = clock?.due(cue)
      if let due, beat.age == 0, due > BattleBeat.patience, cue.saying { return }
      beat.advanceAnnouncement(currentMove: f.move, due: due)
    }

    // Arm Thrust and Double Kick normally compress an entire combination
    // into one singles recovery. Select the library's one-strike branch per
    // HP edge. Fainting itself always belongs to the faint controller.
    var performance: BattleBeat {
      var b = beat
      if b.move == .armThrust || b.move == .doubleKick {
        b.knockout = b.contact != nil
      }
      return b
    }
  }

  private var strokes = [Stroke]()
  private var recoveries = [Stroke]()
  private var parts = [Stroke?](repeating: nil, count: 4)
  private let actors = (0..<4).map { _ in Encounter() }
  private let drawing = Encounter()
  private var substitutes = Array(repeating: Substitute(), count: 4)
  private var rainTick: UInt8 = 0
  private var sunTick: UInt8 = 0
  private var sandTick: UInt8 = 0
  private var prints = Array(repeating: [C](), count: 4)
  private var last = [Pose?](repeating: nil, count: 4)
  private var transfers = [Transfer?](repeating: nil, count: 4)
  private struct Transfer {
    let phase: Float
    let exiting, faint: Bool
  }

  // Renderer keys dex and built-in fighters by these same slots. Each rig
  // asks "am I the ally?" by species, so expose only its own side on ties.
  func actor(_ slot: Int32) -> Encounter { actors[Int(slot) - 12000] }

  func direction(_ id: Int) -> V2? {
    guard let s = parts[id] else { return nil }
    if id != s.source { return -s.lane.forward }
    if !s.spread { return s.lane.forward }
    let group = s.returning ? recoveries : strokes
    let sum = group.reduce(V2.zero) { $1.source == id ? $0 + $1.lane.forward : $0 }
    return length_squared(sum) > 0.001 ? normalize(sum) : s.lane.forward
  }

  private(set) var focus: UInt32 = 0
  func away(_ id: Int) -> Bool {
    guard parts[id]?.source == id, let pose = last[id] else { return false }
    return length(pose.position - PairedBattle.marks[id]) > 0.55
  }
  func casting(_ id: Int) -> BattleBeat? {
    parts[id].flatMap { $0.source == id ? $0.performance : nil }
  }
  var inMotion: Bool {
    strokes.contains(where: { $0.painting }) || recoveries.contains(where: { $0.painting })
      || transfers.contains(where: { $0 != nil }) || substitutes.contains(where: { $0.inMotion })
  }

  var performer: Int? {
    strokes.first { $0.visible && !$0.secondary && $0.source != $0.target && $0.beat.age > 6 }?.source
  }

  func sample(_ state: PairedBattleFrame, _ fighters: [Fighter],
              _ old: PairedBattleFrame, _ previous: [Fighter]) {
    let f = state.battle
    rainTick = f.rainTick
    sunTick = f.sunTick
    sandTick = f.sandTick
    drawing.floor = BattleGround.under(Encounter.Arena(trainer: -1, map: f.origin), terrain: f.terrain)
    var cleared = state.recalling | state.fainting
    for i in fighters.indices {
      if fighters[i].live.absent || previous.isEmpty || previous[i].identity != fighters[i].identity {
        cleared |= 1 << i
        substitutes[i] = Substitute()
        prints[i].removeAll(keepingCapacity: true)
        last[i] = nil
      }
      transfers[i] = nil
      parts[i] = nil
    }
    func cancelled(_ s: Stroke) -> Bool {
      cleared & ((1 << s.source) | (1 << s.target)) != 0 ||
        f.menu != BattleNoCursor || f.outcome != BattleOngoing
    }
    strokes.removeAll(where: cancelled)
    recoveries.removeAll { cancelled($0) || !$0.visible }
    let source = Int(state.source)
    let animating = source >= 0 && fighters.contains { $0.live.command == BattleAnimateMove }
    let start = animating && !previous.contains { $0.live.command == BattleAnimateMove }
    if source >= 0 {
      let announce = !animating && (old.source != state.source || f.textOffset < old.battle.textOffset)
      let changed = strokes.first?.source != source || strokes.first?.move != state.move
      let repeatHit = start && strokes.contains { $0.beat.contact != nil }
      let priorRound = repeatHit && !changed ? strokes.first?.beat.precedingHits : nil
      if announce || changed || repeatHit {
        // The next printer can start before the last foot has planted.
        // Finish the return without letting another HP write rearm it.
        for s in strokes where s.visible && s.beat.contact != nil {
          s.returning = true
          recoveries.append(s)
        }
        strokes.removeAll(keepingCapacity: true)
      }
      // The animated footprint supersedes an earlier target (redirection).
      // A field move has no recipient. Confine its gesture to the caster.
      let gather =
        state.move == 13
        && fighters.contains {
          $0.live.command == BattleAnimateMove && $0.live.animation == 13 && $0.live.argument == 0
        }
      let mask: UInt32 = state.aim == 0 || gather || state.move == 289 ? 1 << source : state.aim
      strokes.removeAll { mask & (1 << $0.target) == 0 }
      for i in fighters.indices where mask & (1 << i) != 0 && !fighters[i].live.absent {
        if !strokes.contains(where: { $0.target == i }),
          let stroke = Stroke(state, fighters[source], fighters[i])
        {
          if let priorRound {
            stroke.beat.precedingHits = priorRound + 1
          }
          strokes.append(stroke)
        }
      }
    }

    focus = 0
    for s in strokes {
      if f.move == s.move, f.attacker == s.source, f.resultFlags & 0x29 != 0,
        BattleBeat.Move.palmTheatre(s.move) != nil
      {
        s.beat.missed = true
      }
      s.advance(f, animating)
      let id = s.target
      // The cartridge blinks a target only when it really is hit. Coverage
      // and bar requests prove nothing.
      if !previous.isEmpty, !s.beat.status, !s.beat.missed, id != s.source,
         previous[id].identity == fighters[id].identity,
         fighters[id].live.command == BattleHitAnimation,
         previous[id].live.command != BattleHitAnimation,
         f.move == s.move, f.attacker == s.source, s.beat.contact == nil {
        s.blinked = true
        s.beat.contact = 0
        if !s.secondary {
          for other in strokes where other !== s && other.beat.contact == nil {
            other.secondary = true
          }
        }
      }
      // Retain the other lanes across intervening effectiveness/EXP pages.
      if !previous.isEmpty, !s.beat.status, !s.beat.missed, id != s.source,
         previous[id].identity == fighters[id].identity,
         previous[id].card.hp > fighters[id].card.hp,
         f.move == s.move, f.attacker == s.source, f.target == id, !s.blinked,
         s.beat.contact == nil || previous[id].live.command == BattleHealthBar {
        if s.beat.contact != nil { s.ink = BattleInk() }
        s.beat.contact = 0
        if !s.secondary {
          for other in strokes where other !== s && other.beat.contact == nil {
            other.secondary = true
          }
        }
      }
    }
    for s in strokes where s.visible {
      if !s.secondary && parts[s.source] == nil { parts[s.source] = s }
      parts[s.target] = s
      focus |= 1 << s.target
    }
    for s in recoveries {
      s.advance(f, false)
      guard s.visible else { continue }
      if !s.secondary && parts[s.source] == nil { parts[s.source] = s }
      if parts[s.target] == nil { parts[s.target] = s }
    }
    for i in fighters.indices {
      let actor = actors[i], species = fighters[i].species
      let part = parts[i]
      let other = part.map { $0.source == i ? $0.target : $0.source }
      let opposite = other.map { fighters[$0].species } ?? 0
      let partner = opposite == species ? 0 : opposite
      let ally = part.map { ($0.source == i) == ($0.beat.side > 0) } ?? (i % 2 == 0)
      actor.ally.species = ally ? species : partner
      actor.foe.species = ally ? partner : species
      actor.mode = 3
      actor.releaseFrame = 170
      actor.tick = Int(f.frame) + i * 23
      actor.beat = part?.performance
      substitutes[i].advance(fighters[i].live, casting: casting(i))
    }
  }

  // Apply the same deltas the joint solver sees. The singles stage's
  // knockout scale is deliberately separate from the ROM-controlled exit.
  func stage(_ pose: inout Pose, _ fighter: Fighter, arrival: Float, exit: Float, faint: Bool) {
    let id = fighter.id, actor = actors[id]
    if exit > 0 || arrival < 1 {
      transfers[id] = Transfer(phase: exit > 0 ? exit : arrival, exiting: exit > 0, faint: faint)
    }
    switch fighter.species {
    case 277, 280, 288: pose.eyes = actor.eyeOffset(fighter.species)
    case 283: pose.eyes = MudkipRig.eyeOffset(fighter.species, actor)
    default: break
    }
    if let s = parts[id], let b = actor.beat {
      let casting = s.source == id
      var delta = Pose(position: .zero, yaw: 0)
      b.apply(&delta, actor: casting ? b.side : -b.side)
      let lane = s.lane
      var along = dot(delta.position, lane.axis)
      var across = dot(delta.position, lane.lateral)
      if casting && !b.ranged {
        // Keep a strip of daylight between roots even on the short diagonal.
        let room = 2.6 * lane.stretch
        let gap = min(room - 0.3, max(0.45, Self.front[s.source] + Self.front[s.target]))
        along = min(along * lane.stretch, room - 1.13) * (room - gap) / max(0.3, room - 1.13)
      } else if !casting {
        along *= 0.69
        across *= 0.76
      }
      if casting && s.move == 29 { // Headbutt
        delta.tilt += 0.32 * smooth(b.age, 96, 165) * (1 - smooth(b.impact, 3, 16))
      }
      let forward = casting ? direction(id) ?? lane.forward : lane.forward
      let shift = forward * along + V2(-forward.y, forward.x) * across
      pose.position += shift
      pose.lift += delta.lift
      pose.scale *= delta.scale
      pose.tilt += delta.tilt
      pose.yaw += delta.yaw
      pose.flash = max(pose.flash, delta.flash)
      pose.action += delta.action
    }
    if let prior = last[id] {
      // Bound the last closing step and any interrupted return. This also
      // keeps a skipped animation or a sudden menu from snapping a root.
      let d = pose.position - prior.position
      let step: Float = 0.148
      if length_squared(d) > step * step { pose.position = prior.position + normalize(d) * step }
      pose.lift = min(prior.lift + 0.16, max(prior.lift - 0.16, pose.lift))
    }
    let drop = max(0, (last[id]?.lift ?? pose.lift) - pose.lift)
    let skid = length(pose.position - (last[id]?.position ?? pose.position))
    let size: Float = fighter.species == 288 ? 0.44 : 0.29
    let radius = size * pose.scale + min(0.38, drop * 3 + skid)
    let strength = (1 - smooth(pose.lift, 0.01, 0.24)) * min(1, pose.scale)
    prints[id].append(C(pose.position.x, pose.position.y, strength, radius))
    if prints[id].count > 7 { prints[id].removeFirst() }
    last[id] = pose
  }

  // The existing Metal pass accepts eight footprints, three travelling fronts
  // with a shared normal, and one radial distortion. Keep two prints per
  // battler, and let the newest impact take the lens without dropping ink.
  func paint(_ ink: inout BattleInk, _ poses: [Int32: Pose],
    _ bones: [Int32: [simd_float4x4]], _ eye: V, quiet: Bool, rainFraction: Float = 1
  ) -> BattleInk.Turf {
    ink.update(nil, [:], [:], eye)
    guard !quiet else {
      for s in recoveries + strokes { s.ink = BattleInk() }
      return ink.turf
    }
    ink.openingRain(rainTick, eye, fraction: rainFraction)
    ink.openingSun(sunTick)
    ink.openingSand(sandTick, eye)
    var tracks = [C](repeating: .zero, count: 8)
    for id in prints.indices {
      guard let p = poses[Int32(12000 + id)] else { continue }
      if substitutes[id].visible {
        ink.shelter(
          substitutes[id], at: PairedBattle.marks[id], forward: PairedBattle.home(id), eye: eye)
      }
      tracks[id] = prints[id].last ?? .zero
      if prints[id].count == 7, let last = prints[id].first {
        tracks[4 + id] = last * C(1, 1, 0.59, 1)
      }
      if let transfer = transfers[id] {
        let u = transfer.phase
        let center = V(p.position.x, p.lift + 0.52 * p.scale, p.position.y)
        let up = V(0, 1, 0)
        let color = transfer.faint ? C(0.84, 0.74, 1, 0.93) :
          transfer.exiting ? C(1, 0.21, 0.27, 0.95) : C(0.18, 0.81, 1, 1)
        let lift = transfer.faint ? u * 0.52 : 0
        ink.spiral(center + up * lift, axis: up, progress: transfer.exiting ? 1 - u : u,
                   radius: 0.12 + p.scale * 0.52, pitch: 0.56, tint: color, count: 3)
      }
    }

    var fronts = [C]()
    var direction = V.zero
    var light = ink.impact
    for s in strokes + recoveries where s.painting {
      let a = Int32(12000 + s.source), b = Int32(12000 + s.target)
      guard let actor = poses[a], let victim = poses[b] else { continue }
      let lane = s.lane
      let near = lane.along(lane.local(actor)), far = lane.along(lane.local(victim))
      if s.move == 57 && !s.beat.missed {
        s.ink.update(nil, [:], [:], eye)
        s.ink.surf(s.beat, lane: lane.axis, wash: s.secondary ? s.wash : nil)
      } else {
        // The ink library uses a species-keyed pair and Treecko's literal
        // hand/eye key. Alias only the second copy of a mirrored matchup.
        let other = s.receiver == s.caster ? b : s.receiver
        drawing.ally.species = s.beat.side > 0 ? s.caster : other
        drawing.foe.species = s.beat.side > 0 ? other : s.caster
        drawing.beat = s.performance
        drawing.mode = 3
        drawing.releaseFrame = 170
        drawing.tick = actors[s.source].tick
        var palette = [Int32: [simd_float4x4]]()
        palette[s.caster] = bones[a]
        let local = [s.caster: lane.local(actor), other: lane.local(victim)]
        s.ink.update(drawing, local, palette, lane.local(eye), casterSlot: a)
      }
      ink.vertices.reserveCapacity(ink.vertices.count + s.ink.vertices.count)
      var solids = s.ink.vertices
      let low = Self.rate[s.source], high = Self.rate[s.target]
      if abs(low - 1) > 0.05 || abs(high - 1) > 0.05 {
        for i in solids.indices {
          let p = solids[i].position
          let u = min(1, max(0, (dot(V2(p.x - 10, p.z - 15), lane.axis) - near) / max(0.4, far - near)))
          let k = low + (high - low) * u * u * (3 - 2 * u)
          solids[i].position.y = p.y < 1.6 ? max(0, p.y) * k + min(0, p.y) : 1.6 * k + (p.y - 1.6)
        }
      }
      if lane.stretch != 1 {
        BattleSolids.move(&solids, along: lane.axis) { lane.slack($0, near, far) }
      }
      for var v in solids {
        v.position = lane.world(v.position)
        ink.vertices.append(v)
      }
      let pulse = s.ink.impact
      if pulse.source.w > 0 && (light.source.w == 0 || pulse.source.w < light.source.w) {
        light = BattleInk.Impact(source: lane.point(pulse.source, near, far), impulse: lane.vector(pulse.impulse),
                                 tint: pulse.tint)
      } else if light.source.w == 0 { light.tint = pulse.tint }
      let turf = s.ink.turf
      if turf.direction.w > 0 {
        let dir = lane.vector(turf.direction)
        let waves = [turf.fronts.0, turf.fronts.1, turf.fronts.2]
        if s.spread, let crest = waves.max(by: { $0.w < $1.w }) {
          fronts.append(lane.point(crest, near, far))
        } else {
          fronts += waves.map { lane.point($0, near, far) }
        }
        direction += V(dir.x, dir.y, dir.z) * dir.w
      }
    }
    ink.illuminate(light)
    if length_squared(V2(direction.x, direction.z)) > 0.000001 {
      fronts += [.zero, .zero, .zero]
      ink.bend(normalize(direction), fronts[0], fronts[1], fronts[2])
    }
    var turf = ink.turf
    turf.tracks = (tracks[0], tracks[1], tracks[2], tracks[3],
                   tracks[4], tracks[5], tracks[6], tracks[7])
    return turf
  }
}

private extension BattleInk {
  // In pairs the caster uses the Water Gun breath. Roll the lip over a translucent
  // trough, peel off spray, then break independently on each HP edge.
  mutating func surf(_ beat: BattleBeat, lane: V2, wash: Float?) {
    let axis = V(lane.x, 0, lane.y), up = V(0, 1, 0)
    let side = cross(up, axis)
    let home = V(10, 0.06, 15) - axis * 1.3
    let h = beat.impact
    let coast = wash ?? max(0, h)
    let t = beat.age + coast
    // Surf uses the 200-age Water Gun body in pairs. Leave the lane
    // open during the line, then turn the shoulder over at the blink.
    let tide = smooth(t, 106, 200)
    let push = smooth(h, 0, 14)
    // Even a short wind-up must bring the wash to the lane mark. A
    // secondary lane spends its wash once, independently of its HP edge.
    let release = smooth(coast, 0, 3)
    let build = smooth(t, 68, 145)
    let height = (build + (1 - build) * release) * (1 - smooth(coast, 0, 17))
    let approach = 0.32 + 1.78 * tide
    let run = approach + (2.39 - approach) * release
    let front = home + axis * (run + 0.62 * smooth(coast, 3, 14))
    let tint = C(0.11, 0.61, 1, 1)
    illuminate(Impact(tint: tint))
    if height > 0 {
      let span = 0.23 + 0.62 * tide
      var foam = [V](), widths = [V]()
      var previous = [V]()
      for i in 0...32 {
        let x = Float(i) / 16 - 1
        let hollow = smooth(-x * beat.side, -0.18, 0.67)
        let envelope = height * (1 - x * x) * (1 - 0.26 * hollow)
        let chop = 0.075 * sin(13 * x + 0.11 * t) + 0.044 * cos(x * 21 - t * 0.18)
        let foot = front + side * (span * x) - axis * (0.29 * x * x)
        var section = [V]()
        for j in 0...6 {
          let u = Float(j) / 6
          let rise = (0.55 + chop) * sin(u * 2.15)
          let edge = foot + up * (rise * envelope)
          let roll = 0.88 * (u - 1) + 0.13 * sin((u - 0.8) * 6)
          let p = edge + axis * (roll * envelope)
          section.append(p)
          if i > 0 && j > 0 {
            let lo = C(0.016, 0.21 + 0.52 * u, 0.8, 0.53 * envelope)
            let hi = C(0.06 + 0.38 * u, 0.38 + 0.52 * u, 1, 0.61 * envelope)
            quad(previous[j-1], section[j-1], p, previous[j], lo, hi)
          }
        }
        previous = section
        foam.append(section[5])
        widths.append((axis + up * 0.6) * ((0.061 + chop * 0.29) * envelope))
      }
      strip(foam, widths, C(0.68, 1, 1, height), 1)
      strip(foam.map { $0 - axis * 0.13 }, widths.map { $0 * 0.42 }, C(0.21, 0.96, 1, height), 2)
    }
    let crash = smooth(h, 0, 5) * (1 - smooth(h, 6, 31))
    let mark = home + axis * 2.39
    bend(axis, C(front + up * (0.24 * height), 0.54 * height),
         C(mark + axis * push, 0.72 * crash))
    guard h >= 0 else { return }
    let spot = mark + up * 0.32
    illuminate(Impact(source: C(spot, h + 1), impulse: C(normalize(axis + up * 0.31), 0.92), tint: tint))
    let ring = smooth(h + 1, 0, 28)
    spiral(mark + up * 0.08, axis: up, progress: ring, radius: 0.22 + 0.73 * ring,
           pitch: 0.09, tint: C(0.31, 0.86, 1, 0.9), count: 3)
    for i in 0..<32 {
      let k = Float(i), a = k * 2.4
      let u = (h + 1 - 0.18 * k) / (19 + 9 * abs(cos(a * 3)))
      guard u > 0 && u < 1 else { continue }
      let out = side * sin(a) + axis * (cos(a) * 0.63 + 0.39)
      let speed = out * (0.52 + 0.34 * abs(cos(k))) + up * (1.6 + 1.3 * abs(sin(k)))
      let drop = spot + speed * u - up * (3.34 * u * u)
      let streak = (speed - up * (6.68 * u)) * 0.062
      let width = side * (0.039 * sin(.pi * u))
      strip([drop - streak, drop, drop + streak * 0.4], [.zero, width, .zero],
            C(0.48, 0.96, 1, 1 - u * u), 1)
    }
  }
}
