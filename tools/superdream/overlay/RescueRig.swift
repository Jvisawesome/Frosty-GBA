import simd

struct RescueJoint: Decodable {
  let name: String
  let parent: Int
  let pivot: SIMD3<Float>
  // Populated only after decoding the matching scene. Never serialize or
  // accept a second contact mesh from the pack.
  var surface: RigSurface? = nil
  private enum CodingKeys: String, CodingKey { case name, parent, pivot }
}

// Sole, shell and strike measurements belong to this installed actor. Two
// costumes with the same species or geometry channel must not share them.
// Keep the dominant joint for selection and all four weights for posing.
struct RigSurface {
  typealias V = SIMD3<Float>
  typealias M = simd_float4x4
  typealias Part = (vertex: Int, stride: Int, skin: Int?)

  struct Sample {
    let point: V
    let joints, weights: SIMD4<UInt8>

    @inline(__always)
    func posed(_ palette: [M]) -> V {
      let p = SIMD4(point, 1)
      var value = palette[Int(joints.x)] * p
      if weights.x != 255 {
        value *= Float(weights.x)
        for i in 1..<4 where weights[i] != 0 {
          value += (palette[Int(joints[i])] * p) * Float(weights[i])
        }
        value *= 1 / Float(255)
      }
      return V(value.x, value.y, value.z)
    }
  }

  private var groups: [[Sample]] = []
  private init() {}
  static let empty = Self()

  // Bound the work independently of the scene validator. Bytes are read
  // once, before any Metal storage is moved off the CPU. Keep no pointers.
  init?(_ parts: [Part], _ bytes: UnsafeRawBufferPointer, joints: Int) {
    guard (1...64).contains(joints) else { return nil }
    groups = Array(repeating: [], count: joints)
    var count = 0
    for part in parts {
      guard let skin = part.skin else { continue }
      let n = part.stride / 20
      guard part.vertex >= 0, part.vertex <= bytes.count, n > 0,
        part.stride.isMultiple(of: 20), part.stride <= bytes.count - part.vertex,
        skin >= 0, skin <= bytes.count, n <= (bytes.count - skin) / 8,
        n <= 65_536 - count
      else { return nil }
      count += n
      for i in 0..<n {
        let at = part.vertex + 20 * i
        let row = skin + 8 * i
        let ids = bytes.loadUnaligned(fromByteOffset: row, as: SIMD4<UInt8>.self)
        let weights = bytes.loadUnaligned(fromByteOffset: row + 4, as: SIMD4<UInt8>.self)
        let sum = Int(weights.x) + Int(weights.y) + Int(weights.z) + Int(weights.w)
        guard Int(ids.max()) < joints, sum == 255 else { return nil }
        let dominant = weights.max()
        let bone =
          weights.x == dominant
          ? ids.x : weights.y == dominant ? ids.y : weights.z == dominant ? ids.z : ids.w
        func coordinate(_ index: Int) -> Float {
          Float(bytes.loadUnaligned(fromByteOffset: at + 2 * index, as: Int16.self)) / 768
        }
        let point = V(coordinate(0), coordinate(1), coordinate(2))
        groups[Int(bone)].append(Sample(point: point, joints: ids, weights: weights))
      }
    }
    if count == 0 { return nil }
  }

  subscript(_ bone: Int) -> [Sample] {
    groups.indices.contains(bone) ? groups[bone] : []
  }

  // Direction is in bind space. For a missing or unweighted joint the
  // caller chooses the corresponding joint or its parent's pivot.
  func tip(_ bone: Int, toward direction: V, or fallback: V) -> V {
    var reach = -Float.infinity
    var tip = fallback
    for sample in self[bone] {
      let extent = dot(sample.point, direction)
      if extent > reach {
        reach = extent
        tip = sample.point
      }
    }
    return tip
  }

  func end(_ bone: Int, from pivot: V) -> V {
    var length: Float = 0
    var tip = pivot
    for sample in self[bone] {
      let squared = simd_distance_squared(sample.point, pivot)
      if squared > length {
        length = squared
        tip = sample.point
      }
    }
    return tip
  }

  func reach(
    _ bones: ClosedRange<Int>, from origin: V, toward direction: V,
    or fallback: Float = 0
  ) -> Float {
    var result = -Float.infinity
    for i in groups.indices where bones.contains(i) {
      for sample in groups[i] {
        result = max(result, dot(sample.point - origin, direction))
      }
    }
    return result.isFinite ? result : fallback
  }

  // The rolling stone rigs round the support height near changes of facet.
  func rollingHeight(from center: V, down: V) -> Float {
    let extent = reach(0...0, from: center, toward: down, or: center.y)
    var soft: Float = 0
    for sample in self[0] {
      let gap = extent - dot(sample.point - center, down)
      if gap < 0.2 { soft += exp(-60 * gap) }
    }
    return extent + min(0.030, log(max(1, soft)) / 60 * 0.45) + 0.006
  }

  // Project the posed skin onto a floor normal in the actor's own frame.
  // Limiting the joint interval lets an IK pass solve one limb in isolation.
  func low(
    _ palette: [M], _ bones: ClosedRange<Int> = 0...63,
    up: V = V(0, 1, 0), or fallback: Float = 0
  ) -> Float {
    guard let p = lowest(palette, bones, up: up) else { return fallback }
    return dot(p, up)
  }

  func lowest(_ palette: [M], _ bones: ClosedRange<Int>, up: V = V(0, 1, 0)) -> V? {
    guard palette.count >= groups.count else { return nil }
    var low = Float.infinity
    var result: V?
    for i in groups.indices where bones.contains(i) {
      for sample in groups[i] {
        let point = sample.posed(palette)
        let y = dot(point, up)
        if y < low {
          low = y
          result = point
        }
      }
    }
    return result
  }

  // Limit the rotation of the wing about its socket so no part of its
  // posed outer edge travels through the turf.
  func wingAngle(
    _ palette: [M], _ bones: ClosedRange<Int>, at socket: V,
    side: Float, clearance: Float
  ) -> Float {
    guard palette.count >= groups.count else { return 0 }
    var limit = -Float.infinity
    for i in bones {
      for sample in self[i] {
        let r = sample.posed(palette) - socket
        let span = hypot(r.x, r.y)
        guard side * r.x > 0.05, span > 0.1 else { continue }
        let angle = asin(max(-1, min(1, (clearance - socket.y) / span))) - atan2(r.y, side * r.x)
        limit = max(limit, angle)
      }
    }
    return limit.isFinite ? limit : 0
  }
}

extension Array where Element == RescueJoint {
  var surface: RigSurface { first?.surface ?? .empty }
}

// Rotations are authored as deltas in the normalized bind axes (+Z forward).
// Each parent matrix maps its rest-space children, including their pivots.
enum RescueRig {
  typealias Vec = SIMD3<Float>
  typealias Matrix = simd_float4x4
  // Solve Treecko's two links in the sagittal plane. Both segments start
  // at an angle in the bind mesh. Keep the ankle planted as the hips sink.
  private static func leg(_ down: Float, _ forward: Float) -> (Float, Float) {
    let thigh = hypotf(0.121, 0.048)
    let shin = hypotf(0.131, 0.045)
    let reach = min(thigh + shin - 0.0001, max(0.06, hypotf(down, forward)))
    let angle = atan2f(forward, down)
    let upper = angle + acosf((thigh * thigh + reach * reach - shin * shin) / (2 * thigh * reach))
    let lower = angle - acosf((shin * shin + reach * reach - thigh * thigh) / (2 * shin * reach))
    let hip = atan2f(0.048, 0.121) - upper
    return (hip, atan2f(-0.045, 0.131) - lower - hip)
  }

  #if !PILOT_ADAPTER
  static func palette(
    _ joints: [RescueJoint], _ species: Int32, _ event: Encounter, cheer: Float = 0
  ) -> [Matrix] {
    palette(joints, species, tick: event.tick, ally: event.ally.species,
      beat: event.inBattle ? event.shot : nil, cheer: cheer) { angles, offset in
        event.wallyIntro?.articulate(species, &angles, &offset)
      }
  }
  #endif

  static func palette(
    _ joints: [RescueJoint], _ species: Int32, tick: Int, ally: Int32, beat: BattleBeat?,
    cheer: Float = 0, adjust: ((inout [String: Vec], inout Vec) -> Void)? = nil
  ) -> [Matrix] {
    let hero = species == 277
    let time = Float(tick) / 60
    let attacks = (beat?.side ?? 0) == (species == ally ? 1 : -1)
    let age = beat?.performanceAge ?? 0
    let hit = beat?.impact ?? -1
    let status = beat?.ranged == true
    let rest = beat?.missed == true ? 1 - (beat?.resolve ?? 0) : 1 - smooth(hit, 7, 34)
    let swing = attacks && !status ? rest : 0
    let vocal = attacks ? (beat?.force ?? 0) * rest : 0
    let flinch = attacks ? 0 : (1 - smooth(hit, 6, 32)) * (hit < 0 ? 0 : 1)
    let landing = beat?.landing ?? 0
    let guardWeight: Float = attacks || beat?.targetsSelf == true ? 0 : 1
    let brace = guardWeight * smooth(age, 110, 170) * (1 - (beat?.resolve ?? 0)) + landing * 0.64
    let breath = sin(time * 3.9)
    let listen = sin(time * 1.9)
    var angles = [String: Vec]()
    var offset = Vec.zero
    if hero {
      // Gather over the feet, punch one hand up, then let the tail catch up.
      let victory: Float = species == ally ? cheer : 0
      let spring = sin(.pi * smooth(victory, 13, 39))
      let raise = smooth(victory, 10, 26) * (1 - smooth(victory, 46, 76))
      let crouch = sin(.pi * smooth(victory, 0, 14)) + 0.76 * sin(.pi * smooth(victory, 36, 52))
      let coil = swing * (beat?.load ?? 0)
      let air = (beat?.spring ?? 0) * swing
      let flight =
        swing * smooth(age, 106, 129) * (1 - smooth(age, 152, 177)) * (1 - smooth(hit, 0, 5))
      let snap = beat?.smash ?? 0
      let wind = swing * smooth(age, 85, 143) * (1 - snap)
      let follow = swing * smooth(hit, 0, 6)
      let drop = swing * snap
      let guardUp = attacks ? vocal : brace * 0.42 + flinch
      let catchWeight = sin(.pi * smooth(hit, 10, 24)) * (attacks ? 0 : 1)
      let sink: Float =
        0.098 * coil + 0.032 * brace + 0.054 * follow + 0.061 * catchWeight + 0.035 * landing
        + 0.067 * crouch
      offset.y = -sink
      let twist = -0.59 * coil - 0.48 * wind + 0.28 * drop + 0.34 * follow - 0.23 * raise
      let pitch =
        0.14 + 0.04 * breath + 0.55 * coil + 0.35 * follow - 0.43 * flinch + 0.21 * air + 0.27
        * catchWeight - 0.17 * raise
      angles["Chest"] = Vec(pitch, twist, 0.07 * listen - 0.16 * wind + 0.18 * follow)
      angles["Head"] = Vec(
        -pitch * 0.68 + 0.095 * breath + 0.18 * vocal, -twist * 0.74 + 0.095 * listen,
        -0.1 * listen + flinch * 0.27)
      // Let the broad tail linger at each turn while the tip catches up.
      func sway(_ phase: Float) -> Float {
        phase * (1.5 - 0.5 * phase * phase)
      }
      angles["Tail"] = Vec(
        0.09 + 0.11 * breath + 0.35 * coil + 0.14 * flight + 0.31 * follow,
        0.20 * sway(listen) - twist * 0.58 + 0.39 * sin(.pi * smooth(victory, 17, 62)), 0)
      angles["Tip"] = Vec(
        0.15 * sin(time * 3.9 - 0.8) - 0.29 * air + 0.26 * landing,
        0.16 * sway(sin(time * 1.9 - 0.74)) - 0.6 * wind, 0)
      for side in ["L", "R"] {
        let s: Float = side == "L" ? 1 : -1
        let lead = s < 0
        let hop = attacks ? sin(.pi * (beat?.returnTime ?? 0)) : sin(.pi * smooth(hit, 15, 35))
        let lift: Float = (lead ? 0.159 : 0.089) * flight + (lead ? 0.07 : 0.035) * hop
          + (lead ? 0.082 : 0.137) * spring
        let step: Float = (lead ? 0.157 : -0.195) * flight + s * 0.105 * hop - s * 0.095 * spring
        let (hip, knee) = leg(0.252 - sink - lift, 0.003 + step + 0.047 * coil)
        angles[side + "Hip"] = Vec(hip, 0, s * 0.055)
        angles[side + "Knee"] = Vec(knee, 0, 0)
        angles[side + "Foot"] = Vec(-hip - knee + 0.48 * flight + 0.27 * hop, 0.09 * s, 0)
        let ready = 0.36 + 0.08 * sin(time * 3.9 + s) + guardUp * 0.67
        // Near hand sweeps up past the shoulder and down across the body.
        let arm =
          lead
          ? 0.41 * coil - 3.11 * wind - 1.04 * drop + 0.88 * follow
          : -1.14 * coil + 0.73 * wind + 1.13 * drop
        let roll: Float = 1.29 - 0.31 * wind - 0.35 * flinch + 0.19 * drop
        angles[side + "Arm"] = Vec(arm - ready, -s * 0.12, -s * roll)
          + Vec(0.24, lead ? -0.55 : 0, lead ? -2.01 : 0.59) * raise
        angles[side + "Elbow"] = Vec(0, -s * (0.56 + 0.51 * coil - 0.48 * drop), s * 0.15)
          + Vec(0, lead ? -0.31 : -0.18, lead ? -0.31 : -0.08) * raise
        angles[side + "Hand"] = Vec(
          -0.17 * breath + 0.44 * wind - 0.22 * follow, 0.08 * s, s * 0.12)
          + Vec(0.4, 0, lead ? 0.41 : 0) * raise
      }
    } else {
      let crouch = swing * smooth(age, 16, 88) * (1 - smooth(age, 91, 111))
      let run = swing * (beat?.gallop ?? 0)
      let cycle = beat?.gait ?? 0
      let drive = swing * (beat?.smash ?? 0)
      let call = attacks ? vocal : 0
      let tuck = 0.078 * crouch + 0.045 * brace + 0.036 * landing + 0.038 * drive
      offset.y = -tuck
      angles["Hips"] = Vec(0.18 * cos(cycle) * run - 0.21 * drive, 0, 0)
      angles["Spine1"] = Vec(
        0.045 * breath + 0.15 * crouch - 0.16 * cos(cycle) * run, -0.13 * run * sin(cycle),
        0.13 * run * sin(cycle))
      angles["Spine2"] = Vec(-0.15 * flinch - 0.13 * call, 0, 0)
      angles["Neck"] = Vec(-0.08 * breath + 0.2 * crouch - 0.38 * call, 0.12 * listen, 0)
      angles["Head"] = Vec(
        0.09 * run + 0.16 * drive - 0.27 * flinch + 0.085 * sin(cycle) * run, 0.08 * sin(time * 3),
        0.11 * listen + 0.18 * flinch)
      angles["Jaw"] = Vec(0.42 * call + 0.17 * flinch + 0.055 * run, 0, 0)
      // Let the brush counterbalance one listening turn, then hang quiet.
      // Follow the neck by eight ticks and let the tip trail another eight.
      func brush(_ lag: Float) -> Float {
        smooth(sin((time - lag / 60) * 1.9), 0.5, 1)
      }
      angles["Tail1"] = Vec(
        0.13 * breath + 0.37 * crouch, 0.17 * brush(8) + 0.18 * run * sin(cycle - 0.7), 0)
      angles["Tail2"] = Vec(0.17 * listen - 0.24 * run, 0.13 * brush(16), 0)
      for side in ["L", "R"] {
        let s: Float = side == "L" ? 1 : -1
        let stride = sin(cycle + s * 0.49) * run
        let fold = (1 - cos(cycle + s * 0.49)) * 0.39 * run
        angles[side + "Arm"] = Vec(-0.86 * stride - 3.8 * tuck - fold, 0, 0)
        angles[side + "ForeArm"] = Vec(6.8 * tuck + fold * 1.6, 0, 0)
        angles[side + "Hand"] = Vec(0.55 * stride - 3 * tuck + flinch * 0.5, 0, 0)
        angles[side + "Thigh"] = Vec(0.75 * stride - 3 * tuck, 0, 0)
        angles[side + "Foot"] = Vec(5.7 * tuck + 0.51 * fold, 0, 0)
        angles[side + "Toe"] = Vec(-2.7 * tuck - 0.41 * stride, 0, 0)
        let twitch = max(0, sin(time * 3.1 + s) * 5 - 4)
        angles[side + "Ear1"] = Vec(
          -0.44 * run - 0.32 * flinch, 0, s * (0.31 * twitch - 0.22 * call))
        angles[side + "Ear2"] = Vec(-0.21 * crouch, 0, s * 0.18 * twitch)
      }
    }
    if let beat, beat.move == .tailWhip {
      let whip = BattleBeat.TailWhip(beat)
      if attacks {
        angles[hero ? "Tail" : "Tail1", default: .zero].y -= 0.41 * whip.sweep(4)
        angles[hero ? "Tip" : "Tail2", default: .zero].y -= 0.35 * whip.sweep(11)
        angles["Head", default: .zero].y += 0.32 * whip.sweep(2)
      } else {
        angles["Head", default: .zero] += Vec(0.14 * whip.tuck, 0.15 * whip.watch, 0.09 * whip.watch)
      }
    }
    adjust?(&angles, &offset)
    return transforms(joints, angles, offset)
  }

  // Event graphics 95 and 96 can share a single mounted body. Animate each
  // event from its own footsteps and work cycle, including in the shadow pass.
  static func mover(_ joints: [RescueJoint], carrying: Bool, phase: Float, weight: Float)
    -> [Matrix]?
  {
    guard !joints.isEmpty, joints.count <= 64,
      joints.enumerated().allSatisfy({
        $0.element.parent >= -1 && $0.element.parent < $0.offset
      })
    else { return nil }
    let walk = carrying ? weight : 0
    let step = sin(phase) * walk
    let lean = carrying ? 0 : weight * (0.5 - 0.5 * cos(phase))
    let rise = 0.042 * abs(step) - lean * 0.055
    let offset = Vec(step * 0.035, rise, lean * 0.085)
    var turns: [String: Vec] = [
      "Chest": Vec(0.13 + lean * 0.34, -0.13 * step, 0),
      "Head": Vec(-0.11 - lean * 0.19, 0.055 * step, 0),
    ]
    for side in ["L", "R"] {
      let sign: Float = side == "L" ? 1 : -1
      let stride = sign * step
      let knee = max(0, sign * cos(phase)) * walk
      let hip = Vec(-0.54 * stride - knee * 0.19, 0, 0)
      let shin = Vec(0.51 * knee, 0, 0)
      turns[side + "Hip"] = hip
      turns[side + "Thigh"] = hip
      turns[side + "Knee"] = shin
      turns[side + "Shin"] = shin
      turns[side + "Foot"] = -(hip + shin) * 0.75
      turns[side + "Arm"] = Vec(carrying ? 0.49 * stride : -0.85 - 0.31 * lean, -sign * 0.2, 0)
      let elbow = Vec(carrying ? -0.26 : -0.48 + 0.27 * lean, 0, 0)
      turns[side + "Elbow"] = elbow
      turns[side + "Forearm"] = elbow
    }
    return transforms(joints, turns, offset)
  }

  static func transforms(_ joints: [RescueJoint], _ angles: [String: Vec], _ offset: Vec)
    -> [Matrix]
  {
    var result = [Matrix]()
    result.reserveCapacity(joints.count)
    for joint in joints {
      let v = angles[joint.name] ?? .zero
      let x = simd_quatf(angle: v.x, axis: Vec(1, 0, 0))
      let y = simd_quatf(angle: v.y, axis: Vec(0, 1, 0))
      let z = simd_quatf(angle: v.z, axis: Vec(0, 0, 1))
      let rotation = y * x * z
      var m = Matrix(rotation)
      let translation = joint.pivot - rotation.act(joint.pivot)
      m.columns.3 = SIMD4(translation + (joint.parent < 0 ? offset : .zero), 1)
      result.append(joint.parent < 0 ? m : result[joint.parent] * m)
    }
    return result
  }
}

// Reuse the pack's joint roles for replacement bodies with different proportions.
// Fixed-index species tracks remain exclusive to their matching authored skeleton.
struct AppearanceMotion {
  typealias V = SIMD3<Float>
  typealias Matrix = simd_float4x4

  let bind: [RescueJoint]
  let links: [Link]

  init(_ joints: [RescueJoint]) {
    bind = joints
    let crab = joints.contains { $0.name == "Sway" }
    links = joints.map { Link($0, crab: crab, joints: joints) }
  }

  enum Piece {
    case fixed, torso, neck, head, jaw, tail, ear, earTip, fin, arm, elbow, grasp, wing, hip, knee, foot
    case shell, compass, cap, glove, crabLeg, claw, finger, segment
  }
  struct Link {
    let kind: Piece
    let side: Float
    let order: Float

    init(_ joint: RescueJoint, crab: Bool, joints: [RescueJoint]) {
      let key = joint.name.lowercased().filter(\.isLetter)
      side = joint.pivot.x < 0 ? -1 : 1
      order = Float(joint.name.first(where: \.isNumber)?.wholeNumberValue ?? 0)
      if key == "ore" { kind = .compass }
      else if key == "sway" || key == "roll" || key == "shell" { kind = .shell }
      else if key == "cap" { kind = .cap }
      else if key.hasSuffix("fist") { kind = .glove }
      else if key.hasSuffix("claw") { kind = .claw }
      else if key.hasSuffix("finger") { kind = .finger }
      else if key.hasSuffix("hip") && crab { kind = .crabLeg }
      // Whismur’s pleated pinnae end in fans. Other fans still flap as wings.
      else if joints.indices.contains(joint.parent),
        (joint.name == "LFan" && joints[joint.parent].name == "LEar")
          || (joint.name == "RFan" && joints[joint.parent].name == "REar") {
        kind = .earTip
      }
      else if key.contains("wing") || key.hasSuffix("fan") { kind = .wing }
      else if key.contains("tail") || key == "tip" || key == "brush" { kind = .tail }
      else if key.contains("ear") || key.contains("hackle") { kind = .ear }
      else if key.contains("crown") || key.contains("plume") || key.contains("gill")
                || key.contains("fringe") || key.contains("crest") || key.contains("leaf") {
        kind = .fin
      }
      else if key.hasSuffix("head") || key == "face" { kind = .head }
      else if key.hasSuffix("neck") { kind = .neck }
      else if key == "jaw" || key.contains("mouth") { kind = .jaw }
      else if key == "chest" || key == "ribs" || key.hasPrefix("spine")
                || key == "tuck" || key == "thorax" { kind = .torso }
      else if key.hasSuffix("forearm") || key.hasSuffix("elbow") { kind = .elbow }
      else if key.hasSuffix("arm") || key.hasSuffix("fore") { kind = .arm }
      else if key.hasSuffix("wrist") || key.hasSuffix("hand") || key.hasSuffix("grip") { kind = .grasp }
      else if key.hasSuffix("hip") || key.hasSuffix("rear") || key.hasSuffix("thigh") { kind = .hip }
      else if key.hasSuffix("knee") || key.hasSuffix("leg") || key.hasSuffix("calf") { kind = .knee }
      else if key.contains("foot") || key.hasSuffix("toe") || key.hasSuffix("paw") { kind = .foot }
      else if ["fold","back","loin","rump","breast"].contains(key) { kind = .segment }
      else { kind = .fixed }
    }
  }

  struct Signal {
    let whip: BattleBeat.TailWhip?
    let time, load, run, drive, bracing, impact, cast, rigid, phase, recoil, spin: Float
    init(_ event: Encounter, side: Float) {
      time = Float(event.tick % 36000) / 60
      // Keep the idle underneath this gesture instead of opening the jaw
      // and lifting both arms for the default ranged cast.
      let shot = event.shot
      whip = shot.flatMap { $0.move == .tailWhip && $0.side == side ? BattleBeat.TailWhip($0) : nil }
      let beat = shot.flatMap { $0.move == .tailWhip ? nil : $0 }
      let age = beat?.performanceAge ?? 0
      let t = beat?.impact ?? -1
      let attacking = beat?.side == side
      let ranged = beat?.ranged == true
      let stay = 1 - (beat?.resolve ?? 0)
      let draw = smooth(age, 24, 90) * (1 - smooth(age, 94, 145))
      load = attacking ? draw * stay : 0
      run = attacking && !ranged ? (beat?.gallop ?? 0) : 0
      drive = attacking && !ranged ? smooth(age, 94, 167) * stay : 0
      phase = beat?.gait ?? 0
      impact = attacking ? 0 : (beat?.timeline.envelope(.hit, 0, 3, 6, 20) ?? 0)
      recoil = attacking ? 0 : (beat?.timeline.envelope(.hit, 7, 16, 18, 35) ?? 0)
      bracing = attacking ? 0 : smooth(age, 67, 118) * stay * (1 - smooth(t, 0, 6))
      rigid = attacking && beat?.targetsSelf == true ? (beat?.force ?? 0) : 0
      cast = attacking && ranged ? smooth(age, 42, 99) * stay : 0
      spin = attacking && ranged ? smooth(age, 20, 151) : 0
    }
  }

  // Each section works in rest coordinates. Arm and foot axes are mirrored by
  // the actual pivot, so a right-first palette plays the same movement.
  func articulate(_ segment: Link, _ p: Signal) -> (V, V) {
    let s = segment.side
    let t = p.time
    let breath = sin(t * 3.5)
    let glance = sin(t * 1.7)
    let pace = sin(p.phase + s * 1.57) * p.run
    let counter = 0.5 * (1 - cos(p.phase + s * 1.57)) * p.run
    var tilt = V.zero
    var shift = V.zero
    switch segment.kind {
    case .torso:
      tilt.x = 0.039 * breath + 0.32 * p.load - 0.15 * p.impact + 0.12 * p.recoil
      tilt.y = (0.08 * glance - 0.21 * p.load + 0.23 * p.drive) * (1 - p.rigid)
      tilt.z = 0.04 * cos(1.28 * t) + 0.10 * p.run * sin(p.phase)
      shift.y = -0.022 * p.bracing - 0.043 * p.load + 0.014 * breath
    case .neck:
      tilt = V(-0.12 * p.load - 0.13 * p.cast, 0.08 * glance, 0.04 * breath)
    case .head:
      tilt.x = -0.05 * breath + 0.18 * p.drive - 0.27 * p.impact + 0.11 * p.bracing
      tilt.y = 0.10 * sin(2.24 * t) - 0.18 * p.drive + 0.11 * p.load
      tilt.z = 0.12 * glance + 0.14 * p.impact
    case .jaw:
      tilt.x = 0.04 * (1 + breath) + 0.33 * p.cast + 0.17 * p.impact
    case .tail:
      let lag = segment.order * 0.54
      tilt.x = 0.11 * sin(3.63 * t - lag) + 0.22 * p.drive - 0.18 * p.recoil
      tilt.y = 0.21 * sin(2.38 * t - lag) - 0.20 * p.load + 0.17 * pace
    case .ear, .fin, .earTip:
      func flick(_ time: Float) -> Float { max(0, sin(time * 2.14 + s) * 7 - 6) }
      if segment.kind == .earTip {
        // Let the rim trail the ear by four ticks, then rest with it.
        let lag = flick(t - 4.0 / 60) - flick(t)
        tilt = V(-0.21 * p.drive, -s * 0.11 * p.load, s * 0.12 * lag)
      } else {
        let flutter = sin(5.44 * t - 0.61 * segment.order + s * 0.74)
        tilt.x = 0.082 * flutter - 0.23 * p.impact - 0.28 * p.drive
        tilt.z = s * (0.18 * flick(t) + 0.09 * p.cast)
      }
    case .wing:
      let flap = sin(t * 12.1 + 0.12 * s)
      tilt = V(-0.21 * p.drive, -s * 0.11 * p.load, s * (0.23 + 0.36 * p.cast) * flap)
    case .arm, .elbow, .grasp:
      let wind = p.load * (s > 0 ? -0.42 : 0.68)
      let thrust = p.drive * (s > 0 ? 0.81 : -0.39)
      if segment.kind == .arm {
        tilt.x = 0.06 * sin(3.6 * t + s) - 0.74 * pace + wind - thrust - 0.35 * p.cast
        tilt.y = -s * (0.24 * p.drive + 0.17 * p.bracing)
        tilt.z = s * (0.11 * p.cast - 0.24 * p.impact)
      } else if segment.kind == .elbow {
        tilt = V(0.51 * counter, -s * (0.17 + 0.54 * p.load), 0.04 * breath)
      } else {
        tilt.x = 0.077 * breath + 0.12 * p.drive - 0.10 * p.cast
      }
    case .hip: tilt.x = 0.77 * pace - 0.23 * p.load
    case .knee: tilt.x = 0.26 * p.load - 0.65 * counter
    case .foot:
      tilt.x = -0.37 * pace + 0.39 * counter
      shift = V(0, 0.07 * counter, 0.08 * pace)
    case .crabLeg:
      // Tripod gait. Opposite front/rear pairs swing with the middle support.
      let stride = p.phase + .pi * segment.order + s * 1.57
      tilt.y = -s * 0.52 * sin(stride) * p.run
      tilt.z = s * 0.21 * max(0, cos(stride)) * p.run
    case .claw:
      tilt.y = -s * (0.21 + 0.38 * p.drive - 0.22 * p.load)
      tilt.x = 0.09 * breath - 0.28 * p.bracing - 0.52 * p.rigid
    case .finger:
      tilt.x = 0.15 + 0.17 * sin(2.9 * t + s) - 0.34 * p.drive
    case .shell:
      tilt = V(0.046 * breath + 0.19 * p.load, 0.16 * glance, -0.11 * p.impact)
      shift.y = 0.01 * breath - 0.028 * p.rigid - 0.018 * p.load
    case .compass:
      // The two ore tips rotate freely around the cairn's vertical axis.
      // A full revolution ends at the original bearing without unwinding.
      let turn = p.spin
      tilt.y = 0.22 * sin(1.18 * t) + 2 * .pi * turn
    case .cap:
      tilt.y = -0.13 * glance
      shift.y = 0.012 + 0.012 * sin(t * 3.56) + 0.036 * p.cast
    case .glove:
      let lag = sin(3.4 * t + 0.9 * s)
      tilt = V(-0.11 * lag, -0.21 * s * p.cast, s * (0.13 * breath + 0.39 * p.load))
      shift.y = 0.061 * lag + 0.16 * p.cast - 0.09 * p.impact
      shift.z = (s > 0 ? 0.34 : -0.17) * p.drive - 0.16 * p.load
    case .segment:
      let crawl = sin(t * 4.2 - 0.74 * segment.order)
      shift.y = 0.009 * crawl * (1 + 0.64 * p.run)
      tilt.x = 0.041 * crawl - 0.06 * p.impact
      tilt.y = 0.061 * glance
    case .fixed: break
    }
    return (tilt, shift)
  }

  func palette(_ event: Encounter, side: Float) -> [Matrix] {
    let pulse = Signal(event, side: side)
    let kick = event.shot.flatMap { beat in
      beat.side == side && beat.move == .blazeKick ? BattleBeat.BlazeKick(beat) : nil
    }
    let mash = event.shot.flatMap { beat in
      beat.side == side && beat.move == .meteorMash ? BattleBeat.MeteorMash(beat) : nil
    }
    var matrices = [Matrix]()
    matrices.reserveCapacity(bind.count)
    for (joint, link) in zip(bind, links) {
      let (idle, shift) = articulate(link, pulse)
      var angles = idle
      if let mash {
        // The near foreleg chambers and drives, the other pushes against
        // the floor. Local X is mirrored on the far side of the field.
        let front = link.side == -side
        let s = link.side
        if joint.name == "LFront" || joint.name == "RFront" {
          if front {
            angles.x -= 0.12 * mash.chamber + 1.10 * mash.fire
            angles.z -= s * (0.55 * mash.chamber + 0.29 * mash.fire)
            angles.y -= s * (0.73 * mash.chamber + 0.31 * mash.fire)
          } else {
            angles.x += 0.26 * mash.fire
          }
        } else if front && (joint.name == "LFrontKnee" || joint.name == "RFrontKnee") {
          angles.x -= 0.98 * mash.chamber + 0.39 * mash.fire
          angles.z -= s * (0.83 * mash.chamber + 0.43 * mash.fire)
        }
      }
      if let kick {
        // Drive the whole leg from its hip. The intermediate hock in
        // the public bird carries the same motion into the talons.
        let high = kick.high
        let strike = kick.extensionWeight
        if link.side > 0 {
          switch link.kind {
          case .hip:
            angles.x = idle.x * (1 - high) - 1.63 * high + 0.47 * strike
            angles.z += 0.26 * (high - strike)
          case .knee:
            angles.x = idle.x * (1 - high) + 1.49 * (high - strike)
          case .foot:
            angles.x = idle.x * (1 - high) + 1.05 * strike
          default: break
          }
        }
        if link.kind == .wing { angles.z += link.side * (0.43 * high - 0.23 * strike) }
        if link.kind == .head { angles.y -= 0.46 * high - 0.68 * strike }
      }
      if let whip = pulse.whip {
        if link.kind == .tail {
          // Use the bind chain, not digits in exported joint names.
          var depth = 0, parent = joint.parent
          while parent >= 0 && links[parent].kind == .tail && depth < 6 {
            depth += 1
            parent = bind[parent].parent
          }
          angles.y -= (0.41 / Float(depth + 1)) * whip.sweep(min(12, 4 + 3 * Float(depth)))
        } else if link.kind == .head {
          angles.y += 0.31 * whip.sweep(2)
        }
      }
      let turn = simd_quatf(angle: angles.y, axis: [0, 1, 0])
      let bend = simd_quatf(angle: angles.x, axis: [1, 0, 0])
      let bank = simd_quatf(angle: angles.z, axis: [0, 0, 1])
      let rotation = turn * bend * bank
      var local = Matrix(rotation)
      local.columns.3 = SIMD4(joint.pivot - rotation.act(joint.pivot) + shift, 1)
      matrices.append(joint.parent < 0 ? local : matrices[joint.parent] * local)
    }
    return matrices
  }
}
