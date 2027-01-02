// How bodies fight. superdream's AppearanceMotion sways every body much alike; this gives each kind of
// move its own performance, for any skeleton whose joints can be told apart by name.
import Foundation
import simd

struct BodyMotion {
  typealias V = SIMD3<Float>
  typealias Matrix = simd_float4x4

  enum Style { case punch, slam, kick, bite, ram, tail, wing, stomp, spin, breath, cast, throwing, voice, power, trick }
  private enum Part { case root, torso, neck, head, jaw, tail, wing, arm, elbow, hand, hip, knee, foot, other }
  private struct Limb {
    var part = Part.other
    var side: Float = 1
    var share: Float = 1      // of a chain that bends as one
    var depth: Float = 0
    var rest = V(0, -1, 0)    // where the bone points
  }

  private let base: AppearanceMotion
  private let joints: [RescueJoint]
  private let limbs: [Limb]
  private let fourLegs: Bool, hasArms: Bool, hasWings: Bool, hasTail: Bool

  init(_ joints: [RescueJoint]) {
    base = AppearanceMotion(joints)
    self.joints = joints
    var limbs = joints.map { joint -> Limb in
      var l = Limb()
      l.part = Self.part(joint.name)
      l.side = joint.name.hasPrefix("R") || (!joint.name.hasPrefix("L") && joint.pivot.x < -0.02) ? -1 : 1
      if abs(joint.pivot.x) > 0.03 { l.side = joint.pivot.x < 0 ? -1 : 1 }
      return l
    }
    // Names of legs differ a lot, their order doesn't: what hangs on a shoulder is an elbow, and then a hand.
    let limb = joints.map { Self.limb($0.name) }
    for i in joints.indices {
      guard let front = limb[i] else { continue }
      var n = 0, p = joints[i].parent
      while p >= 0 {
        if limb[p] == front { n += 1 }
        p = joints[p].parent
      }
      limbs[i].part = front ? (n == 0 ? .arm : n == 1 ? .elbow : .hand) : (n == 0 ? .hip : n == 1 ? .knee : .foot)
    }
    if let first = joints.firstIndex(where: { $0.parent < 0 }) { limbs[first].part = .root }
    // On all fours: the hands are down where the feet are, and well in front of them.
    func points(_ parts: Part...) -> [V] { joints.indices.filter { parts.contains(limbs[$0].part) }.map { joints[$0].pivot } }
    let arms = points(.arm, .elbow, .hand), legs = points(.hip, .knee, .foot), shoulders = points(.arm), hips = points(.hip)
    if let low = arms.map(\.y).min(), let foot = legs.map(\.y).min(), !shoulders.isEmpty, !hips.isEmpty {
      let tall = max(0.05, (joints.map(\.pivot.y).max() ?? 1) - foot)
      let ahead = shoulders.map(\.z).reduce(0, +) / Float(shoulders.count) - hips.map(\.z).reduce(0, +) / Float(hips.count)
      fourLegs = low - foot < 0.20 * tall && ahead > 0.15 * tall
    } else { fourLegs = false }
    for i in joints.indices {
      // A bone points at what hangs on it.
      let children = joints.indices.filter { joints[$0].parent == i }
      if let c = children.max(by: { simd_distance(joints[$0].pivot, joints[i].pivot) < simd_distance(joints[$1].pivot, joints[i].pivot) }),
        simd_distance(joints[c].pivot, joints[i].pivot) > 0.02 {
        limbs[i].rest = simd_normalize(joints[c].pivot - joints[i].pivot)
      } else if joints[i].parent >= 0, [.hand, .elbow, .foot, .knee].contains(limbs[i].part) {
        let way = joints[i].pivot - joints[joints[i].parent].pivot
        if simd_length(way) > 0.02 { limbs[i].rest = simd_normalize(way) }
      } else if limbs[i].part == .arm || limbs[i].part == .wing {
        limbs[i].rest = simd_normalize(V(limbs[i].side * 0.8, -0.6, 0.1))
      }
      var p = joints[i].parent
      while p >= 0 {
        if limbs[p].part == limbs[i].part { limbs[i].depth += 1 }
        p = joints[p].parent
      }
    }
    for part in [Part.torso, .neck, .tail, .wing] {
      let most = limbs.filter { $0.part == part }.map(\.depth).max() ?? 0
      for i in limbs.indices where limbs[i].part == part { limbs[i].share = 1 / (most + 1) }
    }
    self.limbs = limbs
    hasArms = limbs.contains { $0.part == .arm }
    hasWings = limbs.contains { $0.part == .wing }
    hasTail = limbs.contains { $0.part == .tail }
  }

  /// Whether enough is known of this body to lead it.
  var able: Bool {
    let known = limbs.filter { ![.other, .root].contains($0.part) }.count
    return known >= 2
  }

  /// True for front limbs, false for hind ones, nil for anything else.
  private static func limb(_ name: String) -> Bool? {
    let key = name.lowercased().filter(\.isLetter)
    func has(_ list: String...) -> Bool { list.contains { key.contains($0) } }
    if has("finger", "thumb", "head", "armor", "wing", "tail", "ribs", "chest", "fringe", "fur", "leaf") { return nil }
    if has("hind", "rear", "thigh", "leg") || key.hasSuffix("hip") || has("hipl", "hipr") { return false }
    if has("fore", "front", "arm") { return true }
    return nil
  }

  private static func part(_ name: String) -> Part {
    let key = name.lowercased().filter(\.isLetter)
    func has(_ list: String...) -> Bool { list.contains { key.contains($0) } }
    if has("finger", "thumb", "crown", "crest", "plume", "hair", "feeler", "gill", "fringe", "leaf", "shell", "cap") && !has("forearm") { return .other }
    if key == "root" || key == "hips" { return .root }
    if has("jaw", "mouth") || key == "lip" { return .jaw }
    if has("wing", "flight") { return .wing }
    if has("tail", "brush") { return .tail }
    if has("head") || key == "face" { return .head }
    if has("neck") { return .neck }
    if has("foreknee", "forebend", "frontknee", "forearm", "elbow") { return .elbow }
    if has("forepaw", "forefoot", "frontpaw", "frontfoot", "hand", "wrist", "palm", "fist", "grip", "hook", "claw") { return .hand }
    if has("knee", "shin", "calf", "hindbend") { return .knee }
    if has("foot", "hock", "heel", "ankle", "paw", "toe") { return .foot }
    if has("hip", "thigh", "hind", "rear", "leg") { return .hip }
    if has("arm", "fore", "front") { return .arm }
    if has("chest", "ribs", "spine", "thorax", "torso", "abdomen", "belly") { return .torso }
    return .other
  }

  static func style(_ m: BattleBeat.Move, _ b: BattleBeat) -> Style {
    switch m {
    case .bite, .crunch, .hyperFang, .superFang, .poisonFang, .leechLife, .lick, .peck, .drillPeck, .furyAttack, .hornDrill, .megahorn, .hornAttack:
      return .bite
    case .headbutt, .tackle, .takeDown, .doubleEdge, .bodySlam, .skullBash, .quickAttack, .extremeSpeed, .voltTackle, .spark, .facade, .returnHit,
      .frustration, .strength, .waterfall, .dive, .flail, .struggle, .pursuit, .faintAttack, .astonish, .rage, .covet, .thief:
      return .ram
    case .blazeKick, .jumpKick, .hiJumpKick, .megaKick, .rollingKick, .lowKick, .doubleKick, .tripleKick: return .kick
    case .tailWhip, .ironTail, .poisonTail, .slam, .wrap, .constrict: return .tail
    case .wingAttack, .aerialAce, .steelWing, .gust, .whirlwind, .airCutter, .fly, .skyAttack, .aeroblast, .silverWind, .twister: return .wing
    case .stomp, .earthquake, .magnitude, .fissure, .rockSlide, .ancientPower, .bounce: return .stomp
    case .rapidSpin, .rollout, .flameWheel, .iceBall, .petalDance, .outrage, .thrash: return .spin
    case .crossChop, .superpower, .dynamicPunch, .submission, .vitalThrow, .seismicToss, .guillotine, .viceGrip, .clamp, .boneClub: return .slam
    case .pound, .scratch, .cut, .slash, .metalClaw, .dragonClaw, .crushClaw, .furySwipes, .furyCutter, .falseSwipe, .cometPunch, .megaPunch,
      .firePunch, .icePunch, .thunderPunch, .machPunch, .meteorMash, .dizzyPunch, .focusPunch, .karateChop, .rockSmash, .brickBreak, .skyUppercut,
      .shadowPunch, .armThrust, .doubleSlap, .needleArm, .leafBlade, .crabhammer, .knockOff, .fakeOut, .smellingSalt, .reversal, .revenge,
      .endeavor, .counter: return .punch
    case .flamethrower, .fireBlast, .ember, .overheat, .hydroPump, .waterGun, .bubble, .bubbleBeam, .iceBeam, .blizzard, .powderSnow, .icyWind,
      .hyperBeam, .solarBeam, .dragonBreath, .dragonRage, .auroraBeam, .signalBeam, .acid, .sludge, .sludgeBomb, .smog, .poisonGas, .smokescreen,
      .mudShot, .octazooka, .hydroCannon, .blastBurn, .heatWave, .eruption, .waterSpout, .triAttack, .stringShot, .spiderWeb, .fireSpin, .whirlpool,
      .waterPulse, .zapCannon, .spitUp, .yawn: return .breath
    case .roar, .howl, .growl, .screech, .uproar, .hyperVoice, .sing, .perishSong, .snore, .supersonic, .metalSound, .grassWhistle, .healBell:
      return .voice
    case .razorLeaf, .magicalLeaf, .vineWhip, .bulletSeed, .rockThrow, .rockTomb, .rockBlast, .barrage, .bonemerang, .boneRush, .payDay, .present,
      .eggBomb, .spikes, .leechSeed, .sandAttack, .mudSlap, .swift, .icicleSpear, .pinMissile, .spikeCannon, .poisonSting, .twineedle, .beatUp:
      return .throwing
    default: return b.ranged ? .cast : b.status || b.targetsSelf ? (b.targetsSelf ? .power : .trick) : .ram
    }
  }

  private struct Act {
    var wind: Float = 0, hit: Float = 0, run: Float = 0, gait: Float = 0, leap: Float = 0
    var hurt: Float = 0, guarding: Float = 0, limp: Float = 0, turn: Float = 0, shake: Float = 0
    var style = Style.ram
    var acting = false
  }

  private func act(_ event: Encounter, _ side: Float) -> Act {
    var a = Act()
    guard let beat = event.shot else { return a }
    let age = beat.performanceAge, impact = beat.impact
    a.style = Self.fit(Self.style(beat.move, beat), self)
    if beat.side == side {
      a.acting = true
      let stay = 1 - beat.resolve
      if beat.ranged || beat.status || beat.targetsSelf {
        a.wind = smooth(age, 20, 72) * (1 - smooth(age, 88, 102)) * stay
        a.hit = smooth(age, 90, 106) * stay
        a.shake = a.hit * sin(age * 0.9)
      } else {
        a.wind = smooth(age, 26, 80) * (1 - smooth(age, 142, 164)) * stay
        a.hit = smooth(age, 146, 167) * (1 - smooth(impact, 10, 32)) * stay
        a.run = beat.gallop * (1 - smooth(age, 138, 156))
        a.gait = beat.gait
        a.leap = smooth(age, 126, 148) * (1 - smooth(impact, 0, 8)) * stay
        if a.style == .spin { a.turn = 4 * .pi * smooth(age, 96, 172) }
        if a.style == .tail { a.turn = 2 * .pi * smooth(age, 132, 184) }
      }
    } else {
      a.guarding = smooth(age, 92, 140) * (1 - beat.resolve) * (impact < 0 ? 1 : 0)
      if impact >= 0 && !beat.status {
        a.hurt = exp(-impact / 11) * cos(0.30 * impact)
        if beat.knockout { a.limp = smooth(impact, 12, 42) }
      }
    }
    return a
  }

  /// Nobody kicks without legs or flaps without wings.
  private static func fit(_ style: Style, _ body: BodyMotion) -> Style {
    switch style {
    case .punch, .slam: return body.hasArms ? style : .ram
    case .throwing: return body.hasArms && !body.fourLegs ? style : body.hasTail ? .ram : .cast
    case .kick: return body.limbs.contains { $0.part == .hip } ? style : .ram
    case .tail: return body.hasTail ? style : .ram
    case .wing: return body.hasWings ? style : .cast
    default: return style
    }
  }

  private static func toward(_ rest: V, _ aim: V, _ weight: Float) -> simd_quatf {
    let w = max(0, min(1, weight))
    let to = simd_normalize(aim), c = simd_dot(rest, to)
    if w < 0.001 || c > 0.9999 { return simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) }
    var axis = simd_cross(rest, to)
    if simd_length(axis) < 0.001 { axis = V(1, 0, 0) }
    return simd_quatf(angle: acos(max(-1, min(1, c))) * w, axis: simd_normalize(axis))
  }
  private static func turned(_ a: V) -> simd_quatf {
    simd_quatf(angle: a.y, axis: [0, 1, 0]) * simd_quatf(angle: a.x, axis: [1, 0, 0]) * simd_quatf(angle: a.z, axis: [0, 0, 1])
  }

  // Forward is +z, up +y. Turning about +x leans forward.
  private func pose(_ l: Limb, _ a: Act, _ t: Float) -> (simd_quatf, V)? {
    let s = l.side, lead = s > 0     // the left side strikes
    let calm = 1 - max(a.wind, a.hit, a.run, a.leap, a.guarding, abs(a.hurt), a.limp)
    let breath = sin(t * 2.6)
    var e = V.zero, shift = V.zero
    switch l.part {
    case .root:
      e.z = 0.018 * sin(t * 1.3) * calm
      e.y = a.turn
      e.x = -0.10 * a.wind + 0.12 * a.hit - 0.26 * a.hurt + 0.10 * a.limp
      switch a.style {
      case .stomp where a.acting: e.x = -0.55 * a.wind + 0.16 * a.hit
      case .kick where a.acting: e.x = 0.10 * a.wind - 0.34 * a.hit
      case .ram where a.acting: e.x = -0.16 * a.wind + 0.30 * a.hit + 0.10 * a.run
      case .power where a.acting: e.x = 0.10 * a.wind - 0.08 * a.hit
      default: break
      }
      if fourLegs, a.run > 0 { e.x += 0.11 * sin(a.gait) * a.run }
      if fourLegs, e.x > 0 { e.x *= 0.35 }   // its head is already down in front
      shift.y = 0.016 * (fourLegs || !hasArms ? 1 : 0.6) * abs(sin(a.gait * 0.5)) * a.run
      return (Self.turned(e), shift)
    case .torso:
      e.x = 0.035 * breath * calm - 0.40 * a.hurt + 0.34 * a.limp + 0.20 * a.guarding
      e.y = 0.05 * sin(t * 0.9) * calm
      if a.acting {
        switch a.style {
        case .punch: e += V(-0.10 * a.wind + 0.26 * a.hit, 0.62 * a.wind - 0.74 * a.hit, 0)
        case .slam: e.x += -0.42 * a.wind + 0.62 * a.hit
        case .kick: e.x += 0.20 * a.wind - 0.30 * a.hit
        case .bite, .ram: e.x += -0.24 * a.wind + 0.40 * a.hit
        case .tail, .spin: e.y += 0.36 * a.wind - 0.30 * a.hit
        case .wing: e.x += -0.30 * a.wind + 0.34 * a.hit
        case .breath, .voice: e.x += -0.38 * a.wind + 0.26 * a.hit + 0.02 * a.shake
        case .cast, .throwing: e += V(-0.18 * a.wind + 0.20 * a.hit, 0.34 * a.wind - 0.40 * a.hit, 0)
        case .power: e.x += 0.34 * a.wind - 0.24 * a.hit + 0.02 * a.shake
        case .trick: e.x += 0.22 * a.hit
        case .stomp: e.x += -0.20 * a.wind + 0.30 * a.hit
        }
      }
      if fourLegs, e.x > 0 { e.x *= 0.40 }
      shift.y = 0.006 * breath * calm
    case .neck, .head:
      let k: Float = l.part == .head ? 0.6 : 0.5
      e = V(-0.04 * breath, 0.13 * sin(t * 0.83 + 0.6) * max(0, sin(t * 0.37)), 0.05 * sin(t * 1.1)) * calm
      e += V(-0.62 * a.hurt + 0.75 * a.limp, 0.30 * a.hurt, 0.22 * a.hurt) * k
      e.x += 0.28 * a.guarding * k
      if a.acting {
        switch a.style {
        case .bite: e.x += (-0.85 * a.wind + 0.62 * a.hit) * k
        case .ram: e.x += (0.10 * a.wind + 0.80 * a.hit) * k
        case .breath: e.x += (-0.90 * a.wind + 0.42 * a.hit) * k + 0.02 * a.shake
        case .voice: e += V((-0.20 * a.wind - 0.70 * a.hit) * k, 0, 0.05 * a.shake)
        case .punch, .kick, .slam, .throwing, .cast: e.y += (-0.45 * a.wind + 0.40 * a.hit) * k
        case .power: e.x += (0.50 * a.wind - 0.50 * a.hit) * k
        case .trick: e += V(0.24 * a.hit, 0.10 * a.shake, 0.24 * a.hit) * k
        default: e.x += (-0.25 * a.wind + 0.30 * a.hit) * k
        }
      }
      if fourLegs, e.x > 0 { e.x *= 0.55 }
    case .jaw:
      var open: Float = 0.03 * (1 + breath) * calm + 0.30 * max(0, a.hurt) + 0.18 * a.limp
      if a.acting {
        switch a.style {
        case .bite: open += 0.75 * max(a.wind * 0.7, a.leap) * (1 - a.hit) + 0.05 * a.hit
        case .breath: open += 0.12 * a.wind + 0.62 * a.hit
        case .voice: open += 0.70 * a.hit + 0.06 * a.shake
        default: open += 0.22 * a.hit
        }
      }
      e.x = open
      return (Self.turned(e), shift)
    case .tail:
      let lag = l.depth * 0.6
      e = V(0.16 * sin(2.1 * t - lag), 0.42 * sin(1.7 * t - lag), 0) * calm
      e += V(-0.30 * a.hurt + 0.20 * a.limp + 0.24 * a.wind - 0.20 * a.hit, 0.34 * sin(a.gait - lag) * a.run, 0)
      if a.acting, a.style == .tail { e.y += 1.10 * a.wind - 1.50 * a.hit }
      let most = 1 / max(0.01, l.share)
      return (Self.turned(e * (min(most, 1 + 0.35 * (most - 1)) / most)), shift)
    case .wing:
      let beat = l.depth == 0 ? sin(t * 7.5) : 0.6 * sin(t * 7.5 - 0.8)
      var lift: Float = 0.30 * beat * (calm + 0.5 * a.run) + 0.50 * a.guarding - 0.6 * a.hurt - 0.5 * a.limp
      var fold: Float = 0
      if a.acting {
        if a.style == .wing { lift += 1.05 * a.wind - 0.95 * a.hit; fold = -0.30 * a.wind + 0.75 * a.hit }
        else { lift += 0.55 * a.wind + 0.15 * a.hit; fold = -0.30 * a.hit }
      }
      let k: Float = l.depth == 0 ? 0.7 : 0.45
      return (Self.turned(V(0, -s * fold, s * lift) * k), shift)
    case .arm, .elbow:
      let upper = l.part == .arm
      var q = Self.turned(V(0.05 * sin(t * 1.6 + s), 0, s * 0.04 * breath) * calm)
      func go(_ aim: V, _ w: Float) { q = Self.toward(l.rest, aim, w) * q }
      if fourLegs {
        if a.run > 0 { q = Self.turned(V((upper ? -0.62 : 0.34) * sin(a.gait + 0.5 * s) * a.run, 0, 0)) * q }
        if a.acting, a.style == .stomp { go(V(0, upper ? -0.25 : -0.7, 1), 0.8 * a.wind) }
        else if a.acting, a.style == .punch { if lead { go(V(s * 0.2, 0.25, 1), 0.85 * a.wind); go(V(-s * 0.25, -0.45, 1), 0.8 * a.hit) } }
        else if a.leap > 0, a.run < 0.5 { go(V(0, -0.5, 0.9), 0.55 * a.leap * (1 - a.hit)) }
        if a.limp > 0 { go(V(s * 0.9, -0.5, 0.3), 0.5 * a.limp) }
        return (q, shift)
      }
      if a.run > 0 { go(V(s * 0.25, upper ? -0.9 : -0.2, (upper ? 0.75 : 0.9) * (upper ? sin(a.gait + (s > 0 ? 0 : .pi)) : 1)), 0.7 * a.run) }
      if a.guarding > 0 { go(upper ? V(s * 0.35, -0.35, 0.8) : V(-s * 0.35, 0.9, 0.5), 0.62 * a.guarding) }
      if abs(a.hurt) > 0.01 { go(V(s, 0.25, 0.35), 0.55 * max(0, a.hurt)) }
      if a.limp > 0 { go(V(s * 0.25, -1, 0.15), 0.8 * a.limp) }
      if a.acting {
        switch a.style {
        case .punch:
          if lead { go(upper ? V(s * 0.75, 0.35, -0.75) : V(s * 0.3, 0.9, 0.5), 0.9 * a.wind); go(V(-s * 0.30, 0.02, 1), a.hit) }
          else { go(upper ? V(s * 0.45, -0.5, 0.6) : V(-s * 0.3, 0.8, 0.6), 0.7 * max(a.wind, a.hit)) }
        case .slam: go(V(s * 0.25, 1, -0.15), 0.95 * a.wind); go(V(s * 0.12, -0.35, 1), a.hit)
        case .throwing:
          if lead { go(upper ? V(s * 0.6, 0.8, -0.6) : V(s * 0.2, 0.9, -0.3), 0.95 * a.wind); go(V(-s * 0.1, -0.1, 1), a.hit) }
          else { go(V(s * 0.3, 0.05, 1), 0.7 * a.wind) }
        case .cast, .trick: go(upper ? V(s * 0.5, -0.5, 0.5) : V(-s * 0.5, 0.35, 0.8), 0.8 * a.wind); go(V(s * 0.30, 0.18 + 0.05 * a.shake, 1), 0.95 * a.hit)
        case .power: go(upper ? V(s * 0.7, -0.5, 0.4) : V(-s * 0.5, 0.1, 0.9), 0.85 * a.wind); go(upper ? V(s, 0.35, 0.05) : V(s * 0.35, 1, 0.1), 0.9 * a.hit)
        case .breath, .voice: go(V(s * 0.6, -0.6, -0.7), 0.6 * max(a.wind, a.hit))
        case .stomp: go(V(s * 0.4, 1, 0), 0.8 * a.wind); go(V(s * 0.3, -0.9, 0.3), 0.8 * a.hit)
        case .spin: go(V(s, 0.1, 0), 0.9 * max(a.wind, a.hit))
        default: go(V(s * 0.45, -0.5, -0.8), 0.6 * max(a.wind, a.hit))
        }
      }
      return (q, shift)
    case .hand:
      e.x = 0.05 * breath * calm - 0.35 * a.wind + 0.25 * a.hit + 0.3 * a.limp
    case .hip, .knee, .foot:
      let phase = a.gait + (s > 0 ? 0 : fourLegs ? 0.5 : .pi)
      if l.part == .hip { e.x = -0.72 * sin(phase) * a.run + (fourLegs ? 0.35 * a.leap * (1 - a.hit) : 0) - 0.16 * a.wind }
      if l.part == .knee { e.x = 0.80 * max(0, cos(phase)) * a.run + 0.30 * a.wind + 0.35 * a.limp }
      if l.part == .foot { e.x = -0.28 * max(0, cos(phase)) * a.run - 0.14 * a.wind }
      var q = Self.turned(e)
      if a.acting, a.style == .kick, lead, l.part != .foot {
        q = Self.toward(l.rest, l.part == .hip ? V(0, -0.45, 0.9) : V(0, -0.8, -0.65), 0.85 * a.wind) * q
        q = Self.toward(l.rest, V(-s * 0.1, 0.28, 1), a.hit) * q
      }
      return (q, shift)
    case .other: return nil
    }
    return (Self.turned(e * l.share), shift)
  }

  func palette(_ event: Encounter, side: Float) -> [Matrix] {
    let a = act(event, side)
    let t = Float(event.tick % 36000) / 60 + (side > 0 ? 0 : 1.9)
    let pulse = AppearanceMotion.Signal(event, side: side)
    var matrices = [Matrix]()
    matrices.reserveCapacity(joints.count)
    for (i, joint) in joints.enumerated() {
      let rotation: simd_quatf, shift: V
      if let p = pose(limbs[i], a, t) { (rotation, shift) = p }
      else {
        let (angles, s) = base.articulate(base.links[i], pulse)
        (rotation, shift) = (Self.turned(angles), s)
      }
      var local = Matrix(rotation)
      local.columns.3 = SIMD4(joint.pivot - rotation.act(joint.pivot) + shift, 1)
      matrices.append(joint.parent < 0 ? local : matrices[joint.parent] * local)
    }
    return matrices
  }
}
