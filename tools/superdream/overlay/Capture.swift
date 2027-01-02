import Foundation
import Meadow
import simd

// English Emerald. See ios/Tools/capture.py --host. One sample on the game
// thread per BattleFrame, including frames on which no draw takes place.
struct Capture {
  typealias V = SIMD3<Float>
  typealias C = SIMD4<Float>

  // Time zero is the ordinary throw command. The tutorial adds 25 frames
  // of windup. Keep the print, the command and the later result separate:
  // the success animation finishes well before BattleCaught (and nickname).
  private enum Phase {
    case ready, ball(Int32), escape(Int32), caught
  }
  private var phase: Phase
  private var frame: UInt32
  private var origin: UInt32
  private let target: UInt32
  private let kind: Float  // item number of the ball: 1 Master, 2 Ultra, 3 Great, 4 the plain one
  private var contact = Self.landing(on: SurfaceEnvironment(), at: Self.patch, time: 0)
  private var offshore: Bool { contact.floats }
  private let height: Float
  let wally: Bool
  private let safari: Bool
  let returning: Bool
  var safariHand: V?
  var safariPitch: Float? { safari && throwing ? t + 27 : nil }
  var wallyPitch: WallyThrow?
  /// Where the player's own throw lets go. Set by Encounter.stageThrow.
  var hand: V?
  static let stand = V2(6.86, 16.42)
  /// The player's swing on Encounter.pitch's clock: gather while the line
  /// prints, let go at 30, two frames after the cartridge's throw command.
  var swing: Float? {
    guard !wally, !safari, !returning else { return nil }
    switch phase {
    case .ready: return 28 * smooth(elapsed, 0, 26)
    case .ball, .escape: return 28 + t
    case .caught: return nil
    }
  }
  private var launch: Float { hand == nil ? 3 : 2 }

  var throwing: Bool {
    if case .ball = phase { return true }
    return false
  }

  // Only for the existing brush banner. The controller and script own the
  // animation even if the visible line is empty or has an unfamiliar format.
  func banner(_ line: String) -> (who: String, item: String, opacity: Float)? {
    guard throwing, t < 46, line.hasSuffix("!"), let used = line.range(of: " used ") else {
      return nil
    }
    let item = line[used.upperBound...].dropLast()
    return (String(line[..<used.lowerBound]), String(item), 1 - smooth(t, 22, 46))
  }

  #if EMERALD_PACKAGE
  private static let heightsCache = GenerationValue(loadHeights)
  private static var heights: [Int32: Float] { heightsCache.value(at: Duel.directory) }
  #else
  private static let heights = loadHeights(Duel.directory)
  #endif
  static func height(_ species: Int32) -> Float { (heights[species] ?? 1.12) * Stature.of(species) }
  private static func loadHeights(_ directory: URL) -> [Int32: Float] {
    struct Pack: Decodable { let bounds: [[Float]] }
    struct Index: Decodable { let packs: [String: Pack] }
    var result: [Int32: Float] = [277: 1.38, 280: 1.14, 283: 1.21, 288: 1.02]
    let path = directory.appendingPathComponent("manifest.json")
    if let data = try? Packs.data(path),
      let index = try? JSONDecoder().decode(Index.self, from: data)
    {
      for (key, pack) in index.packs {
        guard let id = Int32(key), result[id] == nil, pack.bounds.count == 2,
          pack.bounds[1].count == 3, (0.05...2.66).contains(pack.bounds[1][1])
        else { continue }
        result[id] = pack.bounds[1][1]
      }
    }
    return result
  }

  private init(_ f: BattleFrame, _ phase: Phase) {
    self.phase = phase
    frame = f.frame
    origin = f.frame
    target = f.battlers.1.mon.personality
    kind = f.flags == 0x204 || f.flags == BattleSafari ? 4 : Float(f.item)
    height = Self.heights[f.battlers.1.mon.species] ?? 1.12
    wally = f.flags == 0x204
    safari = f.flags == BattleSafari
    returning = f.captureReturn
  }

  // False requests cartridge video. In particular a restore inside command
  // 13 has no known release edge. Never start a second throw halfway through.
  static func sample(_ f: BattleFrame, into state: inout Capture?) -> Bool {
    let old = state
    state = nil
    guard f.valid, f.count == 2, !f.trainer, !f.rescue,
      battleWildSingle(f.flags) || f.flags == BattleSafari || f.flags == 0x204, !f.battlers.1.absent
    else { return true }
    let wally = f.flags == 0x204
    let safari = f.flags == BattleSafari
    let pc = f.script
    let player = f.battlers.0
    let same = old.map {
        $0.safari == safari && $0.wally == wally && $0.target == f.battlers.1.mon.personality
          && f.frame &- $0.frame <= 1
    } ?? false

    // These are the "used ball" printers waiting on the throw opcode.
    // A frame of idle dispatch separates the last glyph from command 13.
    // Safari refreshes the ball count between the printer and the throw.
    let ready =
      safari
      ? (pc == 0x082d_bd81 || pc == 0x082d_bd83)
      : pc == (wally ? 0x082d_bd7d : 0x082d_bd79) && f.opcode == 0xef
    if ready,
      player.command == BattlePrint || player.command == BattleIdle
    {
      var next = Capture(f, .ready)
      if same, let old, case .ready = old.phase {
        (next.origin, next.hand) = (old.origin, old.hand)
      }
      state = next
      return true
    }
    if player.command == BattleThrowBall {
      let code = player.argument
      guard same, var next = old, f.executing & 1 != 0, f.attacker == 0, f.target == 1,
        f.menu == BattleNoCursor, f.outcome == BattleOngoing, (0...4).contains(code),
        pc == (code == 4 ? (wally ? 0x082dbdca : 0x082dbd84) : 0x082dbdd4)
      else { return false }
      switch next.phase {
      case .ready:
        guard f.frame == next.frame &+ 1 else { return false }
        next.origin = f.frame
        next.phase = .ball(code)
      case .ball(let prior) where prior == code: break
      default: return false
      }
      next.frame = f.frame
      state = next
      return true
    }

    // Re-enter safely after the original Pokédex or naming screen. Only
    // the cartridge's success branch can keep the foe off the field.
    let success = wally ? (pc == 0x082dbdca || pc == 0x082dbdcd || pc == 0x082dbdd3)
      : (0x082dbd84...0x082dbdc9).contains(pc)
    if success || f.outcome == BattleCaught {
      var next = Capture(f, .caught)
      if same, let old, case .caught = old.phase { next.origin = old.origin }
      state = next
    } else if same, var next = old, pc == 0x082dbdd4 || pc == 0x082dbdd9 {
      switch next.phase {
      case .ball(let code), .escape(let code):
        next.phase = .escape(code)
        next.frame = f.frame
        if next.breakAge < 54 { state = next }
      default: break
      }
    }
    return true
  }

  private var elapsed: Float { Float(frame &- origin) }
  private var t: Float {
    switch phase {
    case .ready: return -26
    case .caught: return 448 + min(120, elapsed)
    default: return elapsed - (wally || safari ? 25 : 0)
    }
  }
  private var code: Int32 {
    switch phase {
    case .ball(let c), .escape(let c): return c
    case .ready: return -1
    case .caught: return 4
    }
  }
  private var breakAge: Float { (0...3).contains(code) ? t - (206 + 59 * Float(code)) : -100 }
  private var lockAge: Float { code == 4 ? t - 352 : -1 }

  private var pull: Float { smooth(t, 48, 78) }

  // Measured floor contacts and shake windows. Three shakes are ambiguous:
  // the controller can still order an escape after the third one.
  private static let contacts: [Float] = [107, 133, 155, 174]
  private var shake: Float {
    let i = Int(floor((t - 205) / 59))
    guard i >= 0, i < min(3, Int(code)) else { return 0 }
    let age = t - 205 - 59 * Float(i)
    let lean = smooth(age, 0, 8) - 1.77 * smooth(age, 9, 22) + 0.77 * smooth(age, 22, 28)
    return (i == 1 ? -1 : 1) * lean
  }

  private static let mark = V(11.04, 0, 14.22)
  private static let forward = V(0.8, 0, -0.6)
  private static let up = V(0, 1, 0)
  private static let scale: Float = 1.13
  // Field.metal adds .012 to every actor root. Match the rescue shell's
  // .115 radius and the four nested cylinders on its +Z face.
  private static let radius = 0.115 * scale
  private static let rootBias: Float = 0.012
  private static let patch = V2(mark.x - 0.13, mark.z + 0.24)
  private static func landing(on environment: SurfaceEnvironment, at point: V2, time: Float)
    -> SphereContact
  {
    SphereContact(
      environment.sample(at: point, time: time), radius: radius, buoyantCenter: 0.026,
      clearance: 0.003)
  }
  private var apex: Float { max(0.97, height + 0.17) }
  // The capsule closes over the target. Gravity changes only its height.
  private var rest: V {
    V(Self.patch.x, contact.restingHeight - Self.rootBias, Self.patch.y)
  }
  private var hit: V { Self.mark + V(-0.21, height + 0.025, 0.22) }

  private func flight(_ age: Float) -> V {
    if let wallyPitch { return wallyPitch.flight(age, to: hit) }
    let start = safariHand ?? hand ?? (wally ? V(7.26, 1.12, 16.29) : V(7.34, 1.38, 16.33))
    let u = min(1, max(0, (age - launch) / (38 - launch)))
    let arc = 4 * u * (1 - u)
    return start + (hit - start) * u + V(0.13, wally ? 0.74 : 0.82, 0.24) * arc
  }

  private func center(_ age: Float) -> V {
    if age < 38 { return flight(age) }
    let high = V(rest.x, apex, rest.z)
    let release: Float = offshore ? 78 : 90
    if age < release {
      let lift = smooth(age, 38, 55)
      let bob = sin(.pi * smooth(age, 38, 50))
      return hit + (high - hit) * lift + V(-0.12, 0.13, 0.08) * bob
    }
    // The cartridge supplies contact times. Solve gravity from the free fall,
    // then use the same acceleration for each successively smaller rebound.
    let fall = Self.contacts[0] - release
    if offshore {
      // First contact is the bottom of the shell, equilibrium is just above its seam.
      let depth = contact.compression
      let u = age - Self.contacts[0]
      if u < 0 {
        let f = (age - release) / fall
        return V(rest.x, apex - (apex - rest.y - depth) * f * f, rest.z)
      }
      let plunge = contact.plunge(age: u, damping: 0.22, entryRate: 1.38)
      let rebound = 0.082 * exp(-0.022 * u) * sin(0.195 * (u - 14)) * smooth(u, 8, 20)
      let swell = 0.016 * sin(0.105 * u) * smooth(u, 20, 60)
      return rest + Self.up * (plunge + rebound + swell)
    }
    let halfG = (apex - rest.y) / (fall * fall)
    let elapsed = min(age - release, fall)
    var y = apex - halfG * elapsed * elapsed
    for i in 1..<Self.contacts.count {
      let a = Self.contacts[i - 1]
      let b = Self.contacts[i]
      if age >= a && age <= b {
        y = rest.y + halfG * (age - a) * (b - age)
      }
    }
    return V(rest.x, y, rest.z)
  }

  private var ball: Pose {
    let e = breakAge
    let rock = shake
    let spin = min(1, max(0, (t - launch) / (38 - launch)))
    let lid = smooth(t, 38, 47) * (1 - smooth(t, 79, 88))
    let shut = sin(.pi * smooth(t, 82, 94))
    let toss = smooth(e, 0, 15)
    let yaw = -0.83 + 0.39 * smooth(t, 85, 174) - 0.17 * rock
    var position = center(t)
    let tilt = rock * 0.78
    if !offshore { position += V(sin(yaw), 0, cos(yaw)) * (Self.radius * tilt) }
    position += V(0.29, 0.09, -0.21) * toss
    position.y += 0.38 * sin(.pi * toss)
    var pitch = -2 * Float.pi * (1 - spin) + 0.35 * lid - 0.085 * shut + tilt
    if (90..<174).contains(t) {
      pitch += 0.46 * sin((t - 90) * 0.22) * (1 - smooth(t, 90, 174))
    }
    let pop = smooth(e, 0, 5)
    let sparkle = sin(.pi * smooth(lockAge, 36, 53))
    let scale =
      Self.scale
      * (safari
        ? smooth(t, -25, -19) : hand != nil ? 0.7 + 0.3 * smooth(t, 2, 14) : smooth(t, 2, 7))
      * (1 - smooth(e, 6, 15))
    let flash = 0.38 * lid + 0.65 * shut + 0.24 * sparkle + 0.81 * pop
    return Pose(
      position: V2(position.x, position.z), lift: position.y, scale: scale,
      tilt: pitch - 1.7 * toss, flash: flash,
      action: C(lid + pop, kind, offshore ? -1 : 0, 0), yaw: yaw + 2.7 * toss)
  }

  // Resolve the contact once on the final, extended lane. Keep the trajectory
  // in authored coordinates like the other strokes; the stage places it once.
  mutating func stageBall(
    _ poses: inout [Int32: Pose], on environment: SurfaceEnvironment = SurfaceEnvironment(),
    place: (V2) -> V2 = { $0 }
  ) {
    guard !returning else { return }
    let world = place(Self.patch)
    contact = Self.landing(on: environment, at: world, time: Float(frame) / 60)
    if t > (safari ? -25 : wallyPitch == nil ? 2 : -24), breakAge < 15 { poses[401] = ball }
    wallyPitch?.stage(&poses, at: t, ready: elapsed, shake: shake, full: Self.scale)
  }

  func stage(_ poses: inout [Int32: Pose], ally: Int32, foe: Int32) {
    if returning {
      poses[ally] = nil
      poses[401] = nil
      if safari { poses[410] = nil }
      return
    }
    // A missing grip pack preserves the off-camera throw.
    if wally { poses[ally] = nil }
    guard var p = poses[foe] else { return }
    let e = breakAge
    if t >= 78 && e <= 0 {
      poses[foe] = nil
      return
    }
    let forward = V2(Self.forward.x, Self.forward.z)
    if e > 0 {
      // Reconstitute from the latch, rise past the original mark, then
      // catch weight on the near foot before handing back to idle.
      let grow = smooth(e, 0, 18)
      let air = max(0, 1 - (e - 14) * (e - 14) / 196)
      let land = sin(.pi * smooth(e, 25, 39))
      let settle = 1 - smooth(e, 18, 49)
      p.position +=
        V2(rest.x - Self.mark.x, rest.z - Self.mark.z) * (1 - grow) + forward * (0.19 * air)
      p.scale *= grow
      p.lift += rest.y * (1 - grow) + 0.37 * air
      p.tilt += 0.28 * land - 0.24 * air
      p.yaw += 0.47 * settle - 0.63 * air
      p.action.x += 0.19 * land
      p.action.z += 0.13 * air
      p.flash = 1 - smooth(e, 7, 22)
    } else {
      let flinch = sin(.pi * smooth(t, 37, 55))
      let watch = smooth(t, 12, 36) * (1 - smooth(t, 38, 56))
      let draw = pull
      let high = center(t)
      let delta = V2(high.x, high.z) - p.position
      p.position += forward * (0.117 * flinch) + delta * draw
      p.position += V2(0.6, 0.8) * (0.1 * sin(.pi * draw))
      p.lift += 0.068 * flinch + (high.y - 0.035) * draw
      p.scale *= 1 - draw
      p.tilt -= 0.15 * watch + 0.22 * flinch
      p.yaw += 0.13 * watch + 1.12 * draw
      p.action.x += 0.14 * flinch
      p.action.z += 0.28 * sin(.pi * draw)
      p.flash = 0.48 * flinch + smooth(t, 46, 62)
    }
    poses[foe] = p
  }

  func track(_ p: Pose) -> C {
    if offshore { return .zero }
    let ground = 1 - smooth(p.lift, rest.y, 0.32)
    return C(p.position.x, p.position.y, ground, 0.37)
  }

  func shadow(_ p: Pose) -> C {
    if offshore { return .zero }
    let altitude = max(0, p.lift - rest.y)
    let width = 0.14 * p.scale + 0.09 * altitude
    return C(p.position.x, p.position.y, 1 / max(0.001, width * width), 0.77 / (1 + 7 * altitude))
  }
}

extension Capture {
  // Evaluated just before BattleLens.follow. Keep the ball and its landing
  // patch together through the fall. The eye sinks only after the rebounds.
  func compose(
    _ aspect: Float, _ center: inout SIMD3<Float>, _ theta: inout Float,
    _ slope: inout Float, _ roll: inout Float, _ size: inout Float
  ) {
    let aim: Float
    if case .ready = phase { aim = smooth(elapsed, 0, 38) } else { aim = 1 }
    let flight = smooth(t, 2, 42)
    let rise = sin(.pi * flight)
    let close = smooth(t, 28, 68)
    let drop = offshore ? smooth(t, 76, 111) : smooth(t, 82, 113)
    let low = offshore ? Curve.glide(t, 157, 203) : smooth(t, 110, 190)
    let pressure = smooth(t, 150, 200)
    let hit = sin(.pi * smooth(t, 37, 51))
    let e = breakAge
    // The cartridge pauses on the failed shake for 32 frames before
    // opening. Give the returning subject headroom during that held beat.
    let widen = smooth(e, -12, 15)
    let settle = smooth(lockAge, 66, 138)
    let star = smooth(lockAge, 22, 47)
    let base = max(1.22, 1.09 * height)
    let halfHeight = max(base, max(1.45, 2.01 / aspect))
    let near = max(base, 1.04 / aspect)
    let macro = max(0.48, 0.53 / aspect) * (1 - 0.20 * pressure)
    let framing = macro + max(0.24, 0.19 / aspect) * star + 0.20 * settle
    let windup: Float = wally ? 1 - smooth(t, -25, 4) : 0
    var focus = V(9.65, 0.94, 15.25)
    focus += V(0.97, -0.28, -0.72) * windup
    focus += (Self.mark + V(-0.05, 0.68 * height, 0.12) - focus) * flight
    if offshore {
      let align = Curve.glide(t, 38, 70)
      focus.x += (rest.x - focus.x) * align
      focus.z += (rest.z - focus.z) * align
    }
    focus.y += 0.58 * rise + 0.14 * close
    focus += (rest + V(0, (offshore ? 0.12 : 0.24) * apex, 0) - focus) * drop
    focus += (rest + V(0, 0.032 + 0.135 * star, 0) - focus) * low
    focus += (Self.mark + V(0, 0.57 * height + 0.12, 0) - focus) * widen
    let pan = aim * (1 - smooth(e, 18, 52))
    var zoom = halfHeight + (near - halfHeight) * max(close, windup)
    if offshore {
      let bounceFrame = max(0.82, 0.31 * apex)
      zoom += (bounceFrame - zoom) * Curve.glide(t, 95, 134)
    }
    zoom += (framing - zoom) * low
    zoom += (near - zoom) * widen
    let orbit = Curve.glide(t, 45, 77)
    var angle = -0.12 + 0.24 * flight - 0.53 * orbit + 0.22 * star
    var pitch = 0.32 + 0.17 * close - 0.23 * low + 0.10 * settle
    wallyPitch?.compose(t, aspect, &focus, &angle, &pitch, &zoom)
    center += (focus - center) * pan
    theta += (angle - theta) * pan
    slope += (pitch - slope) * pan
    roll += pan * (0.056 * rise - 0.026 * hit)
    size += (zoom * (1 - 0.045 * hit) - size) * pan
  }

  // Ball, trail, travelling light and the pressure on the turf all use
  // the same analytic path. Nothing here depends on the previous draw.
  func paint(_ ink: inout BattleInk, _ p: Pose, _ eye: SIMD3<Float>) {
    let point = V(p.position.x, p.lift + Self.rootBias, p.position.y)
    let view = normalize(eye - point)
    let right = normalize(cross(Self.up, view))
    let up = cross(view, right)
    let face = V(sin(p.yaw) * cos(p.tilt), -sin(p.tilt), cos(p.yaw) * cos(p.tilt))
    let stud = point + face * (0.139 * p.scale)
    let amber = C(1, 0.50, 0.07, 1)
    let red = C(1, 0.065, 0.085, 1)
    let ice = C(0.16, 0.78, 1, 1)

    if t > launch && t < 46 {
      let fade = 1 - smooth(t, 38, 46)
      for strand in 0...1 {
        var path = [V](), widths = [V]()
        for j in 0...12 {
          let u = Float(j) / 12
          let age = max(launch, min(38, t - 9 * (1 - u)))
          let head = flight(age)
          let tangent = flight(min(38, age + 0.3)) - flight(max(launch, age - 0.3))
          let side = normalize(cross(view, tangent))
          let s = sin(u * .pi)
          let offset: Float = strand == 0 ? 0 : -0.075 * s
          path.append(head + side * offset)
          widths.append(side * (s * (strand == 0 ? 0.049 : 0.013)))
        }
        var tint = strand == 0 ? amber : red
        tint.w = fade * smooth(t, 3, 9)
        ink.strip(path, widths, tint, 1)
      }
    }
    if (38..<91).contains(t) {
      // Three ribbons converge on the open shell, following the subject upward.
      let core = point + face * 0.076
      let from = Self.mark + V(0, 0.35 * height, 0)
      let strength = smooth(t, 40, 51) * (1 - smooth(t, 76, 85))
      let dir = normalize(core - from)
      let x = normalize(cross(dir, view)), z = cross(x, dir)
      for strand in 0...2 {
        var path = [V](), widths = [V]()
        for j in 0...24 {
          let u = Float(j) / 24
          let h = pull + (1 - pull) * u
          let angle = h * 5.1 + Float(strand) * 2.094 - (t - 38) * 0.16
          let r = (0.49 * (1 - h) + 0.031) * strength
          let radial = x * sin(angle) + z * cos(angle)
          path.append(from + (core - from) * h + radial * r)
          widths.append((radial + dir * 0.51) * (0.063 * strength * sin(.pi * u)))
        }
        ink.strip(path, widths, C(1, 0.059, 0.16, strength), 1)
      }
      let lift = from + (core - from) * pull
      ink.bend(Self.forward, C(lift, 0.82 * strength))
      let snap = t >= 84
      let age = snap ? t - 84 : t - 38
      ink.illuminate(.init(source: C(core, age + 1), impulse: C(dir, snap ? 0.48 : 0.79), tint: red))
      let size = 0.12 * strength + 0.21 * sin(.pi * smooth(t, 78, 90))
      ink.catchGlint(core, right, up, size, red)
    }
    // A few torn blades and a diminishing warm impact on each contact.
    if offshore && t >= Self.contacts[0] && breakAge < 0 {
      let age = t - Self.contacts[0]
      let surface = V(rest.x, contact.surface.height, rest.z)
      let first = ink.vertices.count
      var mesh = FloodSurface(view, surface)
      let light = FloodSurface.Light(view)
      if age < 26 {
        let u = age / 26
        mesh.grid(6, 64) { i, j in
          let h = Float(i) / 6
          let a = Float(j) * .pi / 32
          let radial = V(cos(a), 0, sin(a))
          let lip = 0.68 + 0.22 * sin(9 * a) + 0.13 * cos(17 * a)
          let y = 0.53 * lip * h * 4 * u * (1 - u)
          let r = 0.10 + 0.36 * u + 0.13 * h * h
          let tint = light.water(
            normalize(radial + Self.up * (1 - h)), 0.25 + 0.72 * h * h,
            0.9 * (1 - smooth(u, 0.52, 1)))
          return FloodSurface.Vertex(position: surface + radial * r + Self.up * y, color: tint)
        }
      }
      if age < 50 {
        for i in 0..<64 {
          let a = Float(i) * 2.4
          let radial = V(cos(a), 0, sin(a))
          let speed = 0.7 + 1.3 * abs(sin(13 * a))
          let climb = 1.6 + 2.5 * abs(cos(5 * a))
          let dt = (age - Float(i % 5)) / 60
          let y = dt * (climb - 5.4 * dt)
          guard y > 0 else { continue }
          let velocity = radial * speed + Self.up * (climb - 10.8 * dt)
          mesh.bead(
            surface + radial * (0.11 + speed * dt) + Self.up * y, normalize(velocity),
            0.012 + 0.011 * abs(sin(a)), 1.6, 0.9, foam: 0.7)
        }
      }
      // A shallow curved meniscus and a dark contact patch follow the
      // intersection of the floating sphere with the surface.
      let radius = contact.intersectionRadius(at: point.y)
      if radius > 0.001 {
        mesh.grid(8, 64) { i, j in
          let a = Float(j) * .pi / 32
          let u = Float(i) / 8
          let ripple = sin(a * 5 + age * 0.12) + 0.45 * cos(a * 9 - age * 0.09)
          let r = radius * (0.90 + u * (1.16 + 0.12 * ripple))
          let lift = (0.020 + 0.004 * ripple) * (1 - u) * (1 - u)
          let pos = surface + V(cos(a) * r, lift, sin(a) * r)
          let crest = exp(-130 * (u - 0.24) * (u - 0.24))
          let alpha = 0.85 * (1 - smooth(u, 0.34, 1))
          let color = V(0.02, 0.29, 0.33) + V(0.8, 0.68, 0.66) * crest
          return FloodSurface.Vertex(position: pos, color: C(color, alpha))
        }
      }
      mesh.draw(&ink)
      for born: Float in [0, 10, 29, 58, 98, 141, 164, 223, 282] {
        let dt = age - born
        guard dt >= 0 && dt < 55 else { continue }
        let fade = (1 - dt / 55) * (born < 30 ? 0.95 : 0.43)
        var rim = [V]()
        var widths = [V]()
        for j in 0...48 {
          let a = Float(j) * .pi / 24
          let radial = V(cos(a), 0, sin(a))
          rim.append(
            surface + radial * (0.115 + dt * (born < 30 ? 0.023 : 0.009)) + Self.up * 0.004)
          widths.append(radial * (0.012 * fade))
        }
        ink.strip(rim, widths, C(0.64, 0.96, 1, fade), 1)
      }
      // A broad ring must not stretch across the gap between the fighters.
      ink.anchorPlates(from: first, at: surface)
    }
    for (index, time) in Self.contacts.enumerated() where !offshore {
      let age = t - time
      guard age >= 0, age < 17 else { continue }
      let contact = center(time)
      let power = 1 - Float(index) * 0.21
      ink.illuminate(.init(
        source: C(contact, age + 1), impulse: C(Self.forward, power * 0.27), tint: amber))
      for j in 0..<9 {
        let seed = Float(j) * 2.4 + time
        let radial = V(cos(seed), 0, sin(seed))
        let u = min(1, age / (14 + 3 * sin(seed)))
        let size = 0.038 * (1 - u) * power
        let rise = 4 * u * (1 - u) * power * (0.12 + 0.05 * sin(3 * seed))
        var leaf = contact + radial * (0.09 + power * u * 0.46)
        leaf.y = 0.048 + rise
        let tip = (Self.up * cos(seed + 6 * u) + radial * sin(seed + 6 * u)) * size
        let edge = cross(view, tip) * 0.32
        ink.quad(leaf - tip, leaf + edge, leaf + tip, leaf - edge,
          C(0.17, 0.34, 0.04, 1 - u), C(0.84, 0.89, 0.19, 1 - u))
      }
    }
    if breakAge >= 0 {
      let b = breakAge
      let source = rest + V(0, 0.09, 0)
      ink.illuminate(.init(source: C(source, b + 1), impulse: C(Self.up, 0.84), tint: ice))
      let open = smooth(b, 0, 15)
      ink.spiral(source + Self.up * (open * 0.46), axis: Self.up, progress: open,
        radius: 0.09 + 0.73 * open, pitch: 0.55, tint: ice, count: 3)
      for j in 0..<17 {
        let seed = Float(j) * 2.4
        let dir = normalize(right * cos(seed) + up * (0.32 + abs(sin(seed))) + view * (0.38 * sin(7 * seed)))
        let u = smooth(b, 0, 12 + 3 * cos(seed))
        let span = dir * (0.7 + 0.37 * sin(4 * seed))
        let width = cross(dir, view) * (0.041 * sin(.pi * u))
        ink.strip([source + span * u * u, source + span * u, source + span * (1.27 * u)],
          [.zero, width, .zero], C(0.21, 0.79, 1, 1 - u), 2)
      }
    }
    if lockAge >= 0 {
      let age = lockAge
      let latch = smooth(age, 1, 9) * (1 - smooth(age, 10, 31))
      ink.catchGlint(stud, right, up, latch * 0.091, amber)
      if age >= 40 && age < 72 {
        ink.illuminate(.init(source: C(stud, age - 39), impulse: C(right, 0.37), tint: amber))
        ink.catchStars(point, right, up, view, age - 40)
      }
    }
  }
}

extension BattleInk {
  fileprivate mutating func catchGlint(_ point: V, _ x: V, _ y: V, _ size: Float, _ tint: C) {
    guard size > 0.0001 else { return }
    let a = x * size, b = y * size
    strip([point - a, point, point + a], [.zero, b * 0.18, .zero], tint, 1)
    strip([point - b, point, point + b], [.zero, a * 0.13, .zero], tint, 1)
    strip([point - a, point, point + a], [.zero, b * 0.66, .zero], C(tint.x, tint.y, tint.z, 0.36), 1)
  }

  // Three solid, rotating gold stars with a raised cream facet. The dark
  // undersides keep their silhouettes readable over sunlit grass.
  fileprivate mutating func catchStars(_ point: V, _ x: V, _ y: V, _ view: V, _ t: Float) {
    for i in -1...1 {
      let s = Float(i)
      let u = min(1, t / (i == 0 ? 28 : 24))
      let weight = smooth(u, 0, 0.22) * (1 - smooth(u, 0.62, 1))
      guard weight > 0 else { continue }
      let dir = x * s * 0.46 + y * (i == 0 ? 0.51 : 0.35)
      let arc = point + y * 0.07 + view * 0.098
      let head = arc + dir * (u * (2 - u)) - y * (u * u * 0.19)
      let tail = arc + dir * u - y * (u * u * 0.19)
      let r = (i == 0 ? 0.082 : 0.069) * weight
      strip([tail, (tail + head) * 0.5, head], [.zero, x * r * 0.26, .zero], C(1, 0.42, 0.03, weight), 1)
      let turn = (s == 0 ? 1 : s) * (u - 0.45) * 2.2
      let normal = x * cos(turn) + view * (0.32 * sin(6 * u))
      var rim = [V]()
      for j in 0..<10 {
        let angle = Float(j) * .pi / 5
        let spoke = normal * sin(angle + turn) + y * cos(angle + turn)
        rim.append(head + spoke * (j.isMultiple(of: 2) ? r : 0.48 * r))
      }
      for j in 0..<10 {
        let color = j.isMultiple(of: 2) ? C(1, 0.78, 0.14, 1) : C(0.95, 0.29, 0.022, 1)
        vertices.append(Vertex(position: head + view * (0.28 * r), color: C(1, 1, 0.75, 1)))
        vertices.append(Vertex(position: rim[j], color: color))
        vertices.append(Vertex(position: rim[(j + 1) % 10], color: color))
      }
      catchGlint(head + view * (r * 0.34), x, y, 1.55 * r, C(1, 0.71, 0.12, weight))
    }
  }
}
