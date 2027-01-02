import simd

/// One continuous performance even as the ROM exchanges its sleeping
/// object for the awake one. The event still owns the tile path, shake,
/// disappearance and cut to battle. Only the rendered copy changes.
struct FieldLegend {
  typealias V = SIMD3<Float>
  typealias M = simd_float4x4
  typealias Performance = (pose: Pose, bones: [M])

  let appearance: SpeciesAppearance
  let id: Int32
  private let species: Int32
  private let base: Pose
  private let t: Float
  private let awake: Bool
  private let clock: Float

  init?(map: Int32, poses: [Int32: Pose], event: Awakening) {
    let key: Int32
    switch map {
    case 0x2418, 0x5b18:
      let ocean = map == 0x2418
      if poses[1001]?.graphic == (ocean ? 197 : 198) {
        key = 1001
      } else if poses[1007]?.graphic == (ocean ? 205 : 206) {
        key = 1007
      } else {
        return nil
      }
      species = ocean ? 404 : 405
      // A single slot keeps interpolation and shadow history through the swap.
      id = 1001
    case Awakening.summitMap:
      if poses[1001]?.graphic == 207 {
        key = 1001
      } else if poses[1002]?.graphic == 41 {
        key = 1002
      } else {
        return nil
      }
      species = 406
      id = key
    default: return nil
    }
    guard let pose = poses[key], let look = Duel.catalog?.lookup(species) else { return nil }
    appearance = look
    base = pose
    awake = species == 406 ? key == 1002 : key == 1001 && !event.active
    t = event.active ? Float(event.frame) : (awake ? 1000 : 0)
    clock = event.active ? Float(event.frame) : pose.phase * 32
  }

  func replace(in poses: inout [Int32: Pose], with pose: Pose) {
    if species != 406, poses[1007]?.graphic == (species == 404 ? 205 : 206) {
      poses.removeValue(forKey: 1007)
    }
    poses[id] = pose
  }

  private func rise(_ a: Float, _ b: Float) -> Float { smooth(t, a, b) }
  private func pulse(_ a: Float, _ b: Float, _ c: Float) -> Float {
    rise(a, b) * (1 - rise(b, c))
  }
  private var roar: Float {
    if species == 406 {
      return awake ? pulse(1000, 1017, 1040) : pulse(311, 350, 395) + 0.68 * pulse(359, 390, 414)
    }
    return rise(438, 465) * (1 - rise(504, 564))
  }

  var expression: [V2] {
    let waking: Float = species == 406 ? 116 : 155
    let iris = appearance.materials.contains(where: { $0.isIris })
    return [.zero]
      + appearance.materials.map { material in
        guard let eye = material.tiles, !(iris && eye.feature == .eyes) else { return .zero }
        if eye.feature == .mouth { return roar > 0.33 ? eye.offset(for: .open) : .zero }
        if t < waking { return eye.offset(for: .closed) }
        if t < waking + 8 { return eye.offset(for: .narrow) }
        return roar > 0.3 ? eye.offset(for: .focus) : .zero
      }
  }

  func perform(_ joints: [RescueJoint]) -> Performance? {
    let original = LegendMesh.supports(Int(species), joints)
    guard original || appearance.pack.usesPackRig,
      !joints.isEmpty, joints.count <= 64,
      joints.enumerated().allSatisfy({ $0.element.parent >= -1 && $0.element.parent < $0.offset })
    else { return nil }
    var p = base
    p.weight = 0
    p.action = SIMD4(0, 0, -29, 0)
    p.tilt = 0
    if species == 406 { return pillar(p, joints) }
    let stand = rise(140, 213)
    let inhale = pulse(389, 430, 462)
    let wind = pulse(546, 609, 641)
    let dive = awake ? 0 : rise(625, 656)
    if t <= 140 || awake { p.yaw = 0 }
    if species == 405 {
      let left = pulse(254, 271, 288)
      let right = pulse(333, 350, 367)
      var m = LegendTitan()
      m.clock = clock
      m.crouch = 0.81 * (1 - stand) + 0.51 * wind + 0.20 * inhale
      let sit: Float = 1 - stand
      m.lean = 0.29 * sit + 0.23 * inhale
      m.lean += 0.34 * wind - 0.28 * roar
      m.step = V2(left, right)
      m.twist = (right - left) * 0.32 + 0.14 * sin(clock * 0.035) * stand
      m.jaw = 0.83 * roar + 0.24 * pulse(169, 202, 235)
      m.nod = 0.22 * sit - 0.24 * stand
      m.nod += 0.13 * wind - 0.06 * roar
      m.look = (0.16 * sin(clock * 0.024) - 0.15 * pulse(162, 282, 422)) * stand
      let lift = 0.05 + 0.9 * roar - 0.15 * inhale + 0.24 * stand
      m.arm = V2(lift + 0.45 * right, lift + 0.45 * left)
      m.open = V2(repeating: 0.06 + 0.36 * roar + 0.12 * stand)
      m.claw = 0.25 + 0.38 * wind - 0.26 * roar
      m.tail = -0.17 - 0.38 * wind
      m.sway = 0.28 * sin(clock * 0.024) + (left - right) * 0.49
      p.scale = original ? 1.09 : 0.9
      p.lift = -0.36 * (1 - stand) - 0.16 * wind + 0.12 * pulse(609, 625, 637)
      p.lift -= 4.17 * dive * dive
      if original { return (p, m.pose(joints)) }
      var angles = [
        "Chest": V(m.lean * 0.68, m.twist * 0.6, 0),
        "Head": V(m.nod - 0.3 * m.jaw, m.look, 0),
        "Jaw": V(m.jaw, 0, 0), "Tail": V(m.tail, m.sway, 0),
      ]
      for (i, side) in ["L", "R"].enumerated() {
        let spread = m.open[i] * 0.83
        angles[side + "Shoulder"] = V(-m.arm[i] * 0.52, 0, i == 0 ? spread : -spread)
        angles[side + "Elbow"] = V(-m.arm[i] * 0.27, 0, 0)
        angles[side + "Hip"] = V(-0.55 * m.step[i] - 0.47 * m.crouch, 0, 0)
        angles[side + "Hock"] = V(0.67 * m.step[i] + 0.86 * m.crouch, 0, 0)
      }
      return (p, RescueRig.transforms(joints, angles, V(0, -0.25 * m.crouch, 0)))
    }

    p.scale = original ? 1.03 : 1.12
    p.tilt = 0.12 * inhale - 0.22 * roar + 0.56 * dive
    let breath = sin(clock * 0.047)
    p.lift = (original ? -0.15 : -0.39) + 0.41 * stand + 0.09 * breath
    p.lift += 0.61 * roar - 2.52 * dive * dive
    if original {
      return (
        p,
        KyogreRig.scene(joints) { lag in
          var m = KyogreRig.Scene()
          m.clock = clock - lag
          m.stroke = 0.08 + 0.62 * stand
          m.jaw = 0.57 * roar + 0.1 * inhale
          m.nod = 0.12 * inhale - 0.12 * roar
          m.arch = 0.08 * sin(m.clock * 0.041) + 0.14 * roar
          m.lift = 0.36 * roar + 0.26 * pulse(143 + lag, 183 + lag, 220 + lag)
          m.curl = -0.24 * (1 - stand) + 0.14 * sin(m.clock * 0.048)
          m.fluke = 0.18 * sin(m.clock * 0.044) + 0.39 * dive
          m.lash = 0.18 * cos(m.clock * 0.039)
          m.splay = 0.44 * roar
          return m
        }
      )
    }
    let fin = (0.11 + 0.23 * stand) * breath + 0.42 * roar
    return (
      p,
      RescueRig.transforms(
        joints,
        [
          "Head": V(-0.2 * roar, 0, 0), "Jaw": V(0.65 * roar, 0, 0),
          "LArm": V(0, 0, fin), "RArm": V(0, 0, -fin),
          "LWing": V(0, 0, 0.2 * breath), "RWing": V(0, 0, -0.2 * breath),
          "Tail": V(0.25 * breath, 0.14 * sin(clock * 0.041), 0), "Fluke": V(0.18 * breath, 0, 0),
        ], .zero)
    )
  }

  // The head pulls the rest of the spine out of the spiral. Sample by
  // arc length, with the individual lengths from the mounted skeleton.
  private func pillar(_ initial: Pose, _ joints: [RescueJoint]) -> Performance? {
    guard let rig = RideSkeleton(406, joints) else { return nil }
    let original = rig == .dragon
    let chain = original ? Array(0..<36) : Array((0...7).reversed()) + Array(8...18)
    var p = initial
    // The later encounter stays coiled on the stone, looking down at the player.
    // Only the earlier story event takes off.
    if awake && original {
      p.scale *= 1.48
      p.yaw += 0.31
      p.position.y -= 0.26
      guard
        let bones = RayquazaRig.summit(
          joints, phase: base.phase, awake: 1, roar: roar, charge: 0, launch: 0
        )
      else { return nil }
      return (p, bones)
    }
    p.scale = original ? 1.46 : 1.12
    let look = rise(128, 181)
    let stand = rise(176, 269)
    let coil = awake ? 0 : pulse(456, 496, 518)
    let launch = awake ? 0 : rise(494, 531)
    let flight = awake ? 0 : rise(507, 537)
    p.lift = 0
    p.yaw = -0.12 * pulse(130, 195, 257) + 0.17 * roar + 1.72 * launch
    let breath = 0.033 * sin(clock * 0.042)
    let curl = 0.44 + 0.44 * look + 1.46 * stand + 0.36 * roar - 0.54 * coil
    let y = original ? curl : curl + 2.68 * launch + 8.8 * flight * flight
    if original { p.lift = 9.2 * flight * flight }
    let x = 0.15 + 0.16 * sin(clock * 0.026) * look
    let z = 0.65 - 0.15 * stand - 0.75 * launch
    let points: [V] = [
      V(x, y + breath, z),
      V(x + 0.06, y + 0.03 - 0.15 * roar - 0.53 * launch, z - 0.47 + 0.35 * launch),
      V(0.26, y * 0.81 + 0.09, -0.41),
      V(0.73, y * 0.54 + 0.13, -0.61),
      V(1.04, y * 0.26 + 0.18, 0.15),
      V(1.31, 0.33 + 0.22 * stand, 0.95),
      V(0.26, 0.26, 1.47), V(-0.97, 0.25, 1.17),
      V(-1.45, 0.24, 0.27), V(-1.2, 0.22, -0.8),
      V(-0.14, 0.2, -1.38), V(1.41, 0.27, -0.93), V(1.58, 0.19, 0.36),
    ]
    let track = LegendTrack(points, steps: 9)
    var nodes = [points[0] / p.scale]
    var arc: Float = 0
    for i in 1..<chain.count {
      let step =
        original
        ? RayquazaRig.spacing
        : length(joints[chain[i]].pivot - joints[chain[i - 1]].pivot)
      arc += step * p.scale
      let target = track.point(arc) / p.scale
      let delta = target - nodes[i - 1]
      guard length_squared(delta) > 0.0000001 else { return nil }
      nodes.append(nodes[i - 1] + step * normalize(delta))
    }
    let up = V(0, 1, 0)
    if original {
      RayquazaRig.uncoil(&nodes, launch: launch)
      var f = RayquazaRig.Flight()
      f.jaw = 0.93 * roar + 0.18 * launch
      f.pitch = 0.19 * stand - 0.39 * roar - 0.17 * launch
      f.yaw = 0.14 * sin(clock * 0.027) * look
      f.lift = 0.17 * stand + 0.54 * roar
      f.reach = -0.32 + 0.29 * roar - 0.28 * launch
      f.elbow = 0.54 - 0.29 * roar
      f.crest = 0.29 + 0.43 * launch
      f.splay = 0.54 * roar
      f.whisk = 0.18 * sin(clock * 0.067)
      f.claw = 0.34 - 0.16 * roar
      let back = nodes.map { up + V($0.x, 0, $0.z) * (stand * 0.56) - V(0, 0, 0.78 * launch) }
      return (p, RayquazaRig.fly(joints, nodes, back: back, f))
    }
    func frame(_ axis: V, _ back: V) -> simd_quatf {
      let z = normalize(axis)
      let x = normalize(cross(back, z))
      return simd_quatf(simd_float3x3(x, cross(z, x), z))
    }
    var bones = Array(repeating: matrix_identity_float4x4, count: joints.count)
    for (i, index) in chain.enumerated() {
      let a = max(0, i - 1)
      let b = min(chain.count - 1, i + 1)
      let tangent = nodes[a] - nodes[b]
      let facing = up - V(0, 0, launch * 0.44)
      guard length_squared(tangent) > 0.0000001 else { return nil }
      let front = frame(
        tangent, length_squared(cross(facing, tangent)) > 0.0000001 ? facing : V(0, 0, -1))
      let bind = frame(joints[chain[a]].pivot - joints[chain[b]].pivot, up)
      let turn = i == 0 ? front : front * bind.inverse
      var m = M(turn)
      m.columns.3 = SIMD4(nodes[i] - turn.act(joints[index].pivot), 1)
      bones[index] = m
    }
    for index in 19..<joints.count where joints[index].parent >= 0 {
      bones[index] = bones[joints[index].parent]
      if joints[index].name == "Jaw" {
        let turn = simd_quatf(angle: 0.72 * roar, axis: V(1, 0, 0))
        var hinge = M(turn)
        let pivot = joints[index].pivot
        hinge.columns.3 = SIMD4(pivot - turn.act(pivot), 1)
        bones[index] *= hinge
      }
    }
    return (p, bones)
  }
}
