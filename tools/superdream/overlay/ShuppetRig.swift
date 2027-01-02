import simd

// A sulk with a sheet over it. Nothing here has bones or feet: the horn does
// the listening, the head does the thinking and the gown finds out last.
// Author in packed units and degrees. Positive X is the nearer side of the
// battle camera. Every link of cloth replays where the head was a few ticks
// ago, so it streams, overtakes, wraps and settles without a clock of its own.
enum ShuppetRig {
  private typealias V = SIMD3<Float>
  private typealias Q = simd_quatf
  private typealias M = simd_float4x4
  private static let x = V(1, 0, 0), y = V(0, 1, 0), z = V(0, 0, 1)
  private static let rad = Float.pi / 180
  private static let still = Q(angle: 0, axis: V(0, 1, 0))
  private static let lagTicks = 3, samples = 9
  // First joints of each chain in skin353.mjs.
  private static let horn = 2, tongue = 5, lids = 9, gown = 13

  private static func turn(_ a: V) -> Q {
    Q(angle: a.y * rad, axis: y) * Q(angle: a.x * rad, axis: x) * Q(angle: a.z * rad, axis: z)
  }

  private static func pulse(_ t: Float, _ a: Float, _ b: Float, _ c: Float, _ d: Float) -> Float {
    smooth(t, a, b) * (1 - smooth(t, c, d))
  }

  private static func bow(_ t: Float) -> Float { 4 * t * (1 - t) }

  private static func soft(_ v: Float, _ limit: Float) -> Float { limit * tanh(v / limit) }

  // Whole turns are free. The cloth only cares about the short way round.
  private static func wrap(_ a: Float) -> Float { a - 360 * (a / 360).rounded() }

  private struct Tongue {
    // Degrees forward of a dead hang, extra per link, sideways per link.
    var lift: Float = 0, curl: Float = 0, side: Float = 0
    var long: Float = 1, out: Float = 1
  }

  private struct Motion {
    var path = V.zero
    // Height of the hem above the turf, and the pose of the round head.
    var hover: Float = 92
    var drift: Float = 0
    var look = V.zero
    var spin: Float = 0
    var tall: Float = 1
    // The horn leans, kinks at each link and stretches.
    var horn = V.zero
    var prick: Float = 1
    var tongue = Tongue()
    // Shut is 1, startled is below 0. Glare drops the inner corners.
    var shut = SIMD2<Float>.zero
    var glare: Float = 0
    // Degrees the skirt opens, a wave running round the hem, and how far
    // the cloth has lost whatever was holding it up.
    var flare: Float = 0, ruffle: Float = 1, limp: Float = 0
    var wave: Float = 0

    // Nine seconds alone with a grudge: it scents something, tips over to
    // look at it sideways, pulls a face, pirouettes, then nods off until
    // the hem brushes the grass and the touch wakes it.
    init(_ frame: Int, _ free: Float, _ near: Float) {
      let t = Float(((frame % 547) + 547) % 547)
      let f = Float(frame % 100_000)
      wave = f
      // A sheet floats up slowly and slides down the far side of each rise.
      let a = f * 0.0437
      let swell = sin(a + 0.55 * sin(a))
      hover += 15 * swell
      drift = 13 * sin(f * 0.0191) * free
      flare = -5 * cos(a + 0.55 * sin(a) - 0.5)
      look = V(1.5 - 2 * swell, 0, 3 * sin(f * 0.0191 + 0.8) * free)

      let scent = pulse(t, 18, 42, 98, 122)
      let sniff = pulse(t, 40, 45, 46, 55) + 0.8 * pulse(t, 56, 61, 62, 72) + 1.2 * pulse(t, 80, 86, 88, 101)
      let tip = pulse(t, 128, 157, 201, 219)
      let face = pulse(t, 228, 247, 300, 317)
      let flap = sin((t - 247) * 0.37) * pulse(t, 249, 258, 288, 300)
      let gather = pulse(t, 334, 356, 361, 374)
      let whirl = smooth(t, 358, 409)
      let open = pulse(t, 384, 407, 414, 446)
      let nod = pulse(t, 452, 507, 510, 516)
      let wake = pulse(t, 509, 515, 517, 540)
      hover += (13 * scent - 9 * tip + 7 * face - 34 * gather + 41 * bow(whirl) - 158 * nod + 34 * wake) * free
      look += V(-9 * scent + 5 * sniff, 17 * scent, 0) * free
      look += V(5 * tip, -9 * tip, 31 * tip) * free
      look += V(13 * face - 11 * pulse(t, 244, 250, 252, 262), 0, -7 * face) * free
      look += V(9 * gather - 13 * open + 27 * nod - 17 * wake, 0, -11 * nod + 5 * wake) * free
      horn = V(9 * scent - 19 * sniff - 9 * open + 23 * nod - 27 * wake, 0, 7 * sniff - 9 * tip - 8 * nod) * free
      prick = 1 + (0.05 * scent + 0.09 * sniff - 0.10 * nod + 0.10 * wake) * free
      tall = 1 + (0.03 * sniff - 0.04 * gather + 0.05 * bow(whirl) - 0.05 * nod + 0.07 * wake) * free
      spin = wrap(360 * whirl) * free
      tongue.lift = (4 * swell * 0.5 + 34 * face + 9 * open) * free
      tongue.curl = (7 * face + 9 * abs(flap)) * free
      tongue.side = 15 * flap * free
      tongue.long = 1 + (0.44 * face - 0.13 * scent) * free
      tongue.out = 1 - 0.72 * scent * free
      let blink = pulse(t, 8, 11, 11, 16) + pulse(t, 122, 125, 125, 130) + pulse(t, 222, 225, 225, 231)
        + pulse(t, 325, 328, 328, 333) + 0.8 * pulse(t, 335, 338, 338, 343)
      shut = SIMD2(repeating: blink + 0.38 * scent - 0.4 * sniff + 0.93 * nod - 0.5 * wake) * free
      shut += SIMD2(0.13, 0.72) * (tip * free) + SIMD2(1, -0.3) * (face * free)
      glare = (9 * scent + 6 * face) * free
      flare += (9 * sniff - 11 * gather + 15 * open + 13 * wake) * free
      ruffle = 1 + (0.7 * open - 0.55 * scent) * free
    }

    // Out of the ball as an empty sheet, flat on the grass. The horn finds
    // the middle, props it up like a tent pole, and the head inflates below.
    mutating func enter(_ t: Float) {
      let flat = 1 - smooth(t, 24, 39)
      let peak = pulse(t, 13, 24, 27, 38)
      let slump = 1 - smooth(t, 27, 45)
      let pop = pulse(t, 33, 41, 43, 55)
      let settle = pulse(t, 45, 53, 55, 68)
      hover += (-420 - hover) * flat
      hover += 71 * pop - 32 * settle
      tall += -0.67 * flat + 0.26 * peak + 0.17 * pop - 0.07 * settle
      look += V(-6 * slump + 15 * peak - 13 * pop, 0, -3 * slump)
      horn += V(47 * (1 - smooth(t, 11, 25)) - 15 * pop, 0, 31 * (1 - smooth(t, 13, 27)))
      prick += 0.28 * peak + 0.12 * pop
      limp = max(limp, flat)
      spin += 300 * (1 - smooth(t, 27, 58))
      flare += 27 * pop - 6 * settle
      ruffle += 0.8 * pop
      tongue.out *= smooth(t, 38, 47)
      tongue.long += 0.38 * pulse(t, 40, 47, 50, 61)
      tongue.lift += 27 * pulse(t, 40, 47, 50, 61)
      shut += SIMD2(repeating: slump) - SIMD2(repeating: 0.5 * pop)
    }

    // Glide in low and hang just short of the target until the cartridge
    // writes HP. Astonish keeps its back turned until that tick. Heavy
    // blows level the horn like a lance. Everything else is the tongue.
    mutating func lunge(_ beat: BattleBeat, _ weight: Float) {
      let t = beat.performanceAge
      let scare = beat.move == .astonish
      let lance = [.headbutt, .tackle, .facade, .strength, .peck, .rockSmash].contains(beat.move)
      let tick = beat.contact ?? 0
      let late: Float = beat.move == .pound ? 4 : beat.move == .tackle && beat.side < 0 ? 5 : 0
      let hit = max(4, collision(beat) + late)
      let ends: Float = 32
      let open = smooth(tick, 0, hit)
      let close = smooth(tick, max(0, hit - 5), hit)
      let ret = smooth(tick, hit + 7, ends)
      let hold = weight * (1 - open)
      let drive = close * (1 - ret)
      let leap = bow(open)
      let home = bow(ret)
      let sink = pulse(t, 4, 27, 33, 53) * hold
      let stalk = smooth(t, 31, 87)
      let near = stalk * hold
      let after = pulse(tick, hit, hit + 5, hit + 7, hit + 17)
      let jolt = pulse(tick, hit - 1, hit + 1, hit + 2, hit + 7)
      let breath = sin(t * 0.083) * near
      hover += -47 * sink + 19 * bow(stalk) * hold + 5 * breath
      path = V(-0.17 * near, 0, 0.66 * near)
      path.y = 0.09 * leap + 0.33 * home + 0.24 * bow(weight) * (1 - open)
      if scare {
        // It drifts closer by accident, a small sad cloth facing the other
        // way. Then the whole gown goes off like an umbrella.
        let boo = max(drive, 0.8 * after)
        path.z += 1.47 * open * (1 - ret)
        path.y += 0.13 * drive
        let away = smooth(t, 26, 61) * weight * (1 - smooth(tick, 0, hit + 2))
        spin -= 154 * away - 21 * jolt
        look += V(29 * near - 33 * boo + 9 * leap, 8 * breath, 12 * near + 5 * breath)
        horn += V(31 * near - 37 * boo, 0, 15 * near)
        prick += -0.12 * near + 0.31 * boo
        tall += -0.09 * near + 0.17 * boo
        flare += -13 * near + 61 * boo
        ruffle += 1.7 * boo
        tongue.out *= 1 - near
        tongue.long += 0.85 * boo
        tongue.lift += 51 * boo
        tongue.curl += 13 * boo
        tongue.side += 12 * boo * sin(tick * 0.7)
        shut += SIMD2(repeating: 0.75 * near - 1.1 * boo)
      } else if lance {
        let aim = min(1, near + leap)
        path.z += (1.43 - 0.13 * jolt) * open * (1 - ret) - 0.12 * pulse(tick, 0, 1, 1, 4)
        look += V(56 * aim + 63 * drive - 71 * after, -5 * near, 5 * breath)
        look.x -= 27 * sink
        horn += V(-13 * near - 5 * drive + 27 * jolt - 17 * after, 0, 0)
        prick += 0.12 * near + 0.21 * leap - 0.22 * jolt
        tall += 0.05 * leap - 0.13 * jolt + 0.05 * after
        flare += -9 * near + 13 * after
        tongue.out *= 1 - 0.85 * min(1, near + leap + drive)
        shut += SIMD2(repeating: 0.32 * near + 0.7 * drive - 0.3 * after)
        glare += 19 * near + 17 * drive
        hover += 25 * near + 16 * drive
        // The turf-side hem is dragged off the ground by its own momentum.
        spin += 360 * smooth(tick, hit + 6, ends + 3)
      } else {
        // Wind the sheet up, roll the tongue away, then crack it across
        // the target as the body unwinds. One full turn carries it home.
        let across = smooth(tick, hit - 3, hit + 7)
        path.z += 1.22 * open * (1 - ret)
        spin += -83 * near - 24 * leap + 360 * smooth(tick, hit, ends + 1)
        look += V(-13 * near + 7 * drive, 0, -15 * near + 21 * drive - 9 * after)
        horn += V(11 * near - 17 * drive, 0, 9 * near - 19 * after)
        tall += 0.05 * near + 0.05 * drive
        flare += -10 * near + 9 * drive
        tongue.out *= 1 - 0.8 * near
        tongue.long += 1.05 * drive
        tongue.lift += 83 * max(drive, leap)
        tongue.curl += 3 * drive
        tongue.side += 19 * (1 - 2 * across) * max(leap, drive)
        shut += SIMD2(0.12, 0.3) * near - SIMD2(repeating: 0.25 * drive) + SIMD2(repeating: 0.5 * after)
        glare += 13 * near + 9 * drive
      }
      // Blown home backwards. The skirt gets there last and folds under.
      look += V(-11 * home, 0, 9 * home)
      flare += 7 * home
      let land = pulse(tick, ends - 5, ends + 1, ends + 2, ends + 12)
      hover -= 41 * land
      tall -= 0.05 * land
    }

    // MovePhantom brews the seed under the chin, lifts it before the face
    // at 44...68 and drifts it down the lane until the hit. Lick it into
    // shape, then conduct it from the tip of the horn.
    mutating func hurl(_ beat: BattleBeat, _ weight: Float) {
      let t = beat.performanceAge, h = beat.impact
      let prep = weight * (1 - smooth(h, 0, 8))
      let brew = pulse(t, 5, 31, 45, 66) * prep
      let raise = smooth(t, 45, 69) * prep
      let steer = smooth(t, 67, 101) * prep
      let press = pulse(t, 54, 73, 90, 124) * prep
      let snap = pulse(h, 0, 4, 6, 17)
      let recoil = pulse(h, 9, 18, 20, 35)
      let stir = (t - 9) * 0.21
      let sway = sin(t * 0.087)
      path = .zero
      path.z = -0.13 * brew - 0.07 * raise + 0.19 * snap - 0.10 * recoil
      hover += 31 * brew + 27 * raise + 7 * sway * steer - 17 * snap + 21 * recoil
      look += V(31 * brew - 15 * raise + 41 * snap - 25 * recoil, 5 * sin(stir) * brew + 9 * sway * steer, 7 * cos(stir) * brew)
      horn += V(17 * brew + 21 * steer + 33 * snap - 25 * recoil + 7 * cos(t * 0.17) * steer, 0,
                12 * sin(t * 0.17) * steer)
      prick += 0.15 * steer + 0.13 * snap
      tall += -0.05 * brew + 0.07 * press - 0.05 * snap
      tongue.long += 0.35 * brew - 0.25 * steer
      tongue.lift += 25 * brew + (13 + 11 * cos(stir)) * brew + 9 * snap
      tongue.side += 13 * sin(stir) * brew
      tongue.out *= 1 - 0.85 * steer
      shut += SIMD2(repeating: 0.45 * brew + 0.30 * steer - 0.55 * snap + 0.6 * recoil)
      glare += 9 * raise + 12 * steer
      flare += -7 * brew + 17 * press + 9 * steer - 13 * snap + 9 * recoil
      ruffle += 0.8 * steer
      spin += 11 * steer * sway
    }

    // Swallow, swell, and let two shrieks out from under the skirt. The
    // loud beats match the rings that MoveShriek sends.
    mutating func scream(_ beat: BattleBeat) {
      let t = beat.age * (215 / beat.statusDuration)
      let gulp = pulse(t, 6, 41, 57, 68)
      let voice = pulse(t, 62, 74, 118, 158)
      let high = pulse(t, 64, 73, 75, 88)
      let low = pulse(t, 82, 91, 95, 114)
      let spent = pulse(t, 137, 159, 164, 194)
      let rattle = sin(t * 1.21) * voice * (1 - smooth(t, 106, 148))
      path = .zero
      path.z = -0.09 * gulp + 0.11 * voice
      hover += -35 * gulp + 33 * high + 15 * low - 41 * spent
      tall += -0.13 * gulp + 0.19 * high + 0.10 * low + 0.025 * rattle - 0.06 * spent
      look += V(23 * gulp - 19 * high + 7 * low + 17 * spent, 3 * rattle, -9 * gulp + 3 * rattle)
      horn += V(21 * gulp - 26 * high - 9 * low + 25 * spent, 0, 9 * rattle)
      prick += -0.12 * gulp + 0.26 * high + 0.13 * low
      tongue.out *= 1 - 0.93 * gulp
      tongue.long += 0.62 * high + 0.4 * low
      tongue.lift += 72 * high + 61 * low + 21 * voice
      tongue.curl += 11 * rattle - 5 * voice
      tongue.side += 6 * rattle
      flare += -11 * gulp + 43 * high + 33 * low + 5 * rattle
      ruffle += 1.2 * voice
      shut += SIMD2(repeating: 0.62 * gulp + 0.75 * voice - 0.2 * high + 0.4 * spent)
      glare += 21 * voice
    }

    // The horn is a dowsing rod for spite. It finds the target, tugs, and
    // the body turns under it like a sheet caught on a nail. One nod ends it.
    mutating func hex(_ beat: BattleBeat, _ weight: Float) {
      let t = beat.age, h = beat.impact
      let prep = weight * (1 - smooth(h, 1, 11))
      let crouch = pulse(t, 3, 24, 30, 47) * prep
      let rise = smooth(t, 29, 60) * prep
      let work = smooth(t, 51, 80) * prep
      let lock = pulse(t, 84, 98, 129, 157) * prep
      let fire = pulse(h, 0, 4, 6, 19)
      let relax = pulse(h, 14, 24, 26, 38)
      let turn = (t - 51) * 0.113
      let tug = pulse(t, 60, 66, 68, 78) + pulse(t, 88, 94, 97, 107) + pulse(t, 116, 122, 125, 136)
      path = .zero
      path.y = 0.10 * rise
      path.z = -0.06 * rise + 0.12 * lock + 0.17 * fire
      hover += -43 * crouch + 9 * sin(turn * 0.5) * work - 25 * fire - 15 * relax
      look += V(19 * crouch + 9 * rise + 9 * lock + 27 * fire - 13 * relax, 9 * cos(turn) * work, 11 * sin(turn) * work)
      horn += V(27 * crouch + 15 * rise + 15 * cos(turn - 0.8) * work + 11 * tug * work + 27 * fire - 15 * relax, 0,
                -21 * sin(turn - 0.8) * work)
      prick += 0.17 * rise + 0.11 * tug * work - 0.1 * relax
      tall += 0.05 * rise - 0.04 * crouch - 0.05 * fire
      tongue.out *= 1 - 0.9 * rise
      tongue.lift += 41 * relax
      tongue.long += 0.3 * relax
      shut += SIMD2(repeating: 0.5 * crouch + 0.42 * rise - 0.6 * lock - 0.4 * fire)
      glare += 15 * rise
      flare += -9 * crouch + 13 * rise + 15 * fire
      spin += 27 * sin(turn - 1.3) * work
      ruffle += 1.1 * rise
    }

    // Wrap up in its own hem, go round twice with both eyes shut, and
    // let whatever it was thinking about bloom.
    mutating func cocoon(_ beat: BattleBeat, _ weight: Float) {
      let t = beat.age
      let wrap = pulse(t, 5, 37, 83, 101) * weight
      let bloom = pulse(t, 89, 106, 129, 163) * weight
      let round = smooth(t, 21, 113)
      path = .zero
      path.y = 0.05 * wrap + 0.15 * bloom
      hover += -31 * pulse(t, 4, 21, 27, 45) * weight
      spin += 720 * round
      look += V(17 * wrap - 21 * bloom, 0, 0)
      horn += V(23 * wrap - 27 * bloom, 0, 0)
      prick += -0.08 * wrap + 0.21 * bloom
      tall += 0.09 * wrap + 0.05 * bloom
      tongue.out *= 1 - 0.95 * wrap
      tongue.lift += 19 * bloom
      shut += SIMD2(repeating: wrap - 0.35 * bloom)
      flare += -27 * wrap + 47 * bloom
      ruffle += -0.6 * wrap + 1.1 * bloom
    }

    // Its own miss goes straight past and gets the gown over its head.
    // The foe's goes through a fold that is no longer occupied.
    mutating func miss(_ beat: BattleBeat, _ attacking: Bool) {
      let t = beat.age
      let load = pulse(t, 14, 39, 46, 63)
      let go = smooth(t, 46, 82), home = smooth(t, 98, 139)
      let out = go * (1 - home)
      if attacking {
        let tumble = pulse(t, 70, 84, 92, 116)
        path = V(-0.15, 0, 0.97) * out
        path.y = 0.11 * bow(go) + 0.25 * bow(home)
        look += V(-19 * load + 27 * bow(go), 0, 13 * tumble)
        spin += 360 * smooth(t, 78, 129)
        horn += V(25 * tumble, 0, 17 * tumble)
        flare += 25 * tumble
        tongue.long += 0.4 * out
        tongue.lift += 47 * bow(go)
        shut += SIMD2(0.9, 0.6) * tumble
      } else {
        // Thin as a curtain, sideways, and rude about it.
        path = V(0.52, 0, -0.15) * out
        path.y = 0.17 * bow(go) + 0.09 * bow(home)
        tall += 0.13 * bow(go)
        spin += 63 * out
        look += V(4 * out, 0, -27 * out)
        horn += V(0, 0, 19 * out)
        let jeer = pulse(t, 80, 88, 100, 112)
        tongue.long += 0.5 * jeer
        tongue.lift += 43 * jeer
        tongue.side += 13 * sin(t * 0.6) * jeer
        shut += SIMD2(-0.3, 0.8) * jeer
      }
      hover -= 27 * load
    }

    mutating func react(_ beat: BattleBeat, _ weight: Float) {
      let h = beat.impact
      let t = h - collision(beat)
      path.y *= smooth(path.y, 0.022, 0.095)
      if beat.status { path = .zero }
      let ready = smooth(beat.performanceAge, 21, beat.ranged ? 76 : 98)
      let brace = ready * weight * (1 - smooth(t, -1, 3))
      let fear = min(1, beat.pressure) * weight * (1 - smooth(h, 0, 12))
      let quake = fear * sin(beat.age * 0.79)
      let dent = pulse(t, 0, 2, 3, 8)
      let whip = pulse(t, 2, 7, 9, 20)
      let flop = pulse(t, 10, 18, 20, 33)
      let alive: Float = beat.knockout ? 0 : 1
      // Nothing solid to brace. It shrinks, squints and waits for it.
      hover += -21 * brace - 37 * fear + 19 * whip - 31 * flop * alive
      path.z -= 0.09 * dent
      look += V(11 * brace + 27 * dent - 29 * whip + 17 * flop * alive + 19 * fear, 7 * brace - 23 * whip + 5 * quake,
                -9 * brace - 21 * whip + 13 * flop * alive + 5 * quake)
      tall += -0.05 * brace - 0.29 * dent + 0.13 * whip - 0.06 * flop * alive - 0.11 * fear
      horn += V(15 * brace + 41 * dent - 47 * whip + 29 * flop * alive + 39 * fear, 0, -17 * whip + 11 * quake)
      prick -= 0.09 * brace + 0.18 * dent + 0.15 * fear
      tongue.out *= 1 - 0.9 * max(brace, fear)
      tongue.lift += 61 * whip
      tongue.long += 0.35 * whip
      tongue.side += 15 * whip
      let squeeze: Float = 0.33 * brace + 1.1 * dent + 0.9 * whip + 0.5 * flop * alive
      shut += SIMD2<Float>(repeating: squeeze)
      shut += SIMD2<Float>(0.85, 0.6) * fear
      glare -= 15 * max(whip, fear)
      flare += -7 * brace - 11 * fear + 17 * dent
      spin -= 25 * whip * alive
      if beat.knockout {
        // The air goes out. Hem, chin and horn come down in that order and
        // the sheet pools around them. Then only the horn is lifted, and
        // everything else comes up off the grass below it.
        let drop = smooth(t, 8, 21), sag = smooth(t, 13, 25), wilt = smooth(t, 17, 31)
        let puff = pulse(t, 20, 23, 24, 31)
        let taken = smooth(h, 38, 57)
        path.y *= 1 - drop * (1 - taken)
        hover += (-345 + 420 * taken - hover) * drop
        tall += (0.5 + 0.55 * taken - tall) * sag - 0.05 * puff
        look += (V(-3 + 7 * taken, 13, -9) - look) * sag
        horn += (V(-23 + 14 * taken, 0, -83 + 79 * taken) - horn) * wilt
        prick += (0.88 + 0.30 * taken - prick) * wilt
        limp = max(limp, drop * (1 - 0.8 * taken))
        flare += (-9 * taken - flare) * sag
        ruffle *= 1 - 0.8 * sag
        tongue.out = max(tongue.out, sag)
        tongue.long += (0.98 - tongue.long) * sag
        tongue.lift += (24 * (1 - taken) - tongue.lift) * sag
        tongue.side *= 1 - sag
        shut += (SIMD2(1, 1) - shut) * sag
        spin *= 1 - taken
      }
    }

    // One backwards loop for the pleasure of it, then the raspberry.
    mutating func win(_ t: Float, held: Bool) {
      let load = pulse(t, 0, 9, 12, 21)
      let loop = smooth(t, 11, 41)
      let burst = pulse(t, 35, 44, 47, 58)
      let gloat = smooth(t, 42, 55) * (held ? 1 : 1 - smooth(t, 63, 80))
      let buzz = held ? 0.3 * sin(wave * 0.19) : sin(t * 1.05) * pulse(t, 46, 52, 62, 73)
      path.y = 0.34 * bow(loop)
      path.z -= 0.17 * sin(.pi * 2 * loop)
      hover += -43 * load + 15 * burst + 13 * gloat
      look += V(21 * load - 360 * loop - 11 * burst + 9 * gloat, 11 * gloat, 25 * gloat + 4 * buzz)
      horn += V(19 * load - 21 * burst, 0, -17 * gloat + 5 * buzz)
      prick += 0.17 * bow(loop) + 0.13 * burst
      tall += -0.09 * load + 0.07 * burst + 0.018 * buzz
      flare += -8 * load + 35 * burst + 8 * gloat
      ruffle += 0.9 * burst + 0.4 * gloat
      tongue.out *= 1 - 0.9 * pulse(t, 2, 12, 31, 40)
      tongue.out = max(tongue.out, gloat)
      tongue.long += 0.55 * gloat + 0.3 * burst
      tongue.lift += 41 * gloat + 23 * burst
      tongue.curl += 9 * buzz
      tongue.side += 7 * buzz
      shut += SIMD2(repeating: 0.4 * load - 0.3 * burst) + SIMD2(0.95, 0.12) * gloat
      glare += 6 * gloat
    }
  }

  private static func matrix(_ joint: RescueJoint, _ q: Q, _ s: V, at target: V) -> M {
    let r = simd_float3x3(q) * simd_float3x3(diagonal: s)
    var m = matrix_identity_float4x4
    for c in 0..<3 { m[c] = SIMD4(r[c], 0) }
    m.columns.3 = SIMD4(target - r * joint.pivot, 1)
    return m
  }

  private static func point(_ m: M, _ p: V) -> V {
    let v = m * SIMD4(p, 1)
    return V(v.x, v.y, v.z)
  }

  // Bend a direction only as far as needed to come to rest on the turf.
  private static func rest(_ d: V, _ length: Float, from base: V, above floor: Float, out: V) -> V {
    let need = min(0.9, (floor - base.y) / length)
    guard d.y < need else { return d }
    var flat = V(d.x, 0, d.z) + out * 0.04
    flat = length_squared(flat) > 0.0001 ? normalize(flat) : out
    return normalize(flat * sqrt(1 - need * need) + y * need)
  }

  private struct Head {
    var q: Q, neck: Q, tilt: Q, size: V, at: V, waist: V
  }

  // Volume stays in the head: what it loses in height it gains in width.
  private static func head(_ joints: [RescueJoint], _ m: Motion, _ near: Float) -> Head {
    let tall = max(0.3, m.tall), wide = 1 / sqrt(tall + 0.55 * max(0, 0.8 - tall))
    let size = V(wide, tall, wide)
    let heading = Q(angle: near * m.spin * rad, axis: y)
    let q = heading * turn(m.look * V(1, near, near))
    var at = joints[0].pivot + V(near * m.drift, m.hover, 0) / 768
    // Rest the round head on whatever cloth is left under it.
    let up = V(q.act(x).y, q.act(y).y, q.act(z).y)
    let low = length(up * V(294, 230, 293) * size) / 768
    let ground = low + 0.05 - m.path.y
    at.y = at.y < ground + 0.06 ? ground + 0.06 * exp((at.y - ground - 0.06) / 0.06) : at.y
    // The neck is a fold of cloth. It follows only part of a nod.
    let tilt = simd_slerp(still, heading.inverse * q, 0.42)
    let waist = at + q.act(size * (joints[1].pivot - joints[0].pivot))
    return Head(q: q, neck: heading * tilt, tilt: tilt, size: size, at: at, waist: waist)
  }

  private static func pose(_ joints: [RescueJoint], _ past: [Motion], _ near: Float,
                           _ undo: Q, _ offset: V) -> [M] {
    let m = past[0]
    var palette = Array(repeating: matrix_identity_float4x4, count: joints.count)
    let mirror = V(near, 1, 1)
    let floor = -m.path.y
    let trail = past.map { head(joints, $0, near) }
    let body = trail[0]
    palette[0] = matrix(joints[0], body.q, body.size, at: body.at)

    // Velocities in the lane, in tiles per tick.
    let crown = zip(past, trail).map { $0.path * mirror + $1.at + $1.q.act(V(0, 0.36, 0.1)) }
    let waist = zip(past, trail).map { $0.path * mirror + $1.waist }
    let chin = zip(past, trail).map { $0.path * mirror + $1.at + $1.q.act(V(0, -0.2, 0.4)) }
    func speed(_ p: [V], _ k: Int) -> V {
      let j = min(k, p.count - 2)
      return (p[j] - p[j + 1]) / Float(lagTicks)
    }

    // The horn trails the crown and whips past it on a stop.
    var hold = body.q
    for k in 0..<3 {
      let i = horn + k
      let v = body.q.inverse.act(speed(crown, k))
      let was = past[k]
      let share: Float = [0.26, 0.36, 0.42][k]
      hold = hold * turn(V(share * was.horn.x - soft(v.z * 120, 15), 0,
                           share * near * was.horn.z + soft(v.x * 120, 15)))
      let reach = 1 + (max(0.5, m.prick) - 1) * 1.15, slim = 1 / sqrt(reach)
      let s = V(slim, reach, slim) * (k == 0 ? body.size : V(repeating: 1) + (body.size - 1) * 0.4)
      var at = point(palette[i == horn ? 0 : i - 1], joints[i].pivot)
      let thick = 0.09 - 0.022 * Float(k)
      at.y = max(at.y, floor + thick)
      let tip: V = k < 2 ? joints[i + 1].pivot - joints[i].pivot : V(0, 74, 12) / 768
      let d = hold.act(s * tip)
      let flat = rest(normalize(d), length(d), from: at, above: floor + thick - 0.022, out: normalize(V(d.x, 0, d.z) + body.q.act(z) * 0.01))
      hold = Q(from: normalize(d), to: flat) * hold
      palette[i] = matrix(joints[i], hold, s, at: at)
    }

    // Two lids per eye, turning about the middle of the head toward each
    // other over the painted outline.
    for k in 0..<2 {
      let s: Float = k == 0 ? 1 : -1
      let shut = min(1, max(-0.32, s == near ? m.shut.x : m.shut.y))
      let facing = Q(angle: s * 43 * rad, axis: y)
      let across = facing.act(x), out = facing.act(z)
      let slant = Q(angle: s * soft(m.glare, 17) * (1 - 0.7 * max(0, shut)) * rad, axis: out)
      let upper = slant * Q(angle: 17 * shut * rad, axis: across)
      let lower = Q(angle: -14 * shut * rad, axis: across)
      for (n, lid) in [upper, lower].enumerated() {
        let i = lids + 2 * k + n
        let r = simd_float3x3(body.q) * simd_float3x3(diagonal: body.size) * simd_float3x3(lid)
        var w = matrix_identity_float4x4
        for c in 0..<3 { w[c] = SIMD4(r[c], 0) }
        w.columns.3 = SIMD4(body.at - r * joints[i].pivot, 1)
        palette[i] = w
      }
    }

    // A wet tongue hangs from the lip. It can swing away from the chin but
    // never through it, and rolls up inside the head when it is not wanted.
    let out = min(1, max(0, m.tongue.out))
    let reach = max(0.13, out * m.tongue.long), wide = (0.5 + 0.5 * out) / pow(max(1, m.tongue.long), 0.35)
    var root = palette[0] * SIMD4(joints[tongue].pivot - V(0, 0, 0.27 * (1 - smooth(out, 0, 0.5))), 1)
    var last = SIMD2<Float>(0, 0)
    for k in 0..<4 {
      let i = tongue + k, old = trail[min(k + 1, samples - 1)], then = past[k].tongue
      let g = old.q.inverse.act(-y)
      let v = old.q.inverse.act(speed(chin, k))
      let step = Float(k)
      // Muscle answers at once at the root and a little later at the tip.
      let lift = m.tongue.lift + 0.5 * (then.lift - m.tongue.lift)
      let curl = m.tongue.curl + 0.5 * (then.curl - m.tongue.curl)
      let side = m.tongue.side + 0.7 * (then.side - m.tongue.side)
      // Gravity, as seen by the face, fades as the muscle takes over.
      let slack = 1 - 0.8 * smooth(abs(lift) + abs(curl), 6, 60)
      let hang = atan2(g.z, max(0.12, -g.y)) / rad * slack
      var ahead = max(k == 0 ? 2 : -7, 4 + (0.5 + 0.17 * step) * hang + lift + curl * step
        - soft(v.z * 190, 34) * (0.4 + 0.3 * step))
      var aside = soft(asin(min(1, max(-1, g.x))) / rad * slack, 48) * (0.35 + 0.2 * step)
        + near * side * (0.35 + 0.55 * step) - soft(v.x * 190, 34) * (0.3 + 0.3 * step)
      if k > 0 {
        ahead = last.x + soft(ahead - last.x, 34)
        aside = last.y + soft(aside - last.y, 30)
      }
      last = SIMD2<Float>(ahead, aside)
      var q = body.q * turn(V(-min(150, ahead), 0, 0)) * turn(V(0, 0, aside))
      let thin = 1 - 0.1 * step * smooth(m.tongue.long, 1, 2)
      let s = V(wide * thin, reach, wide)
      let next = k < 3 ? joints[i + 1].pivot : V(22, 173, 355) / 768
      let bone = s * (next - joints[i].pivot)
      let d = q.act(bone)
      let base = V(root.x, max(root.y, floor + 0.035), root.z)
      let flat = rest(normalize(d), length(d), from: base, above: floor + 0.035, out: normalize(body.q.act(z) * V(1, 0, 1) + V(0, 0, 0.001)))
      q = Q(from: normalize(d), to: flat) * q
      palette[i] = matrix(joints[i], q, s, at: base)
      root = SIMD4(base + q.act(bone), 1)
    }

    // The waist. Its orientation is the anchor of all ten pleats.
    let girth = V(body.size.x, 1, body.size.z) * 0.5 + 0.5
    var hip = body.waist
    hip.y = max(hip.y, floor + 0.16)
    palette[1] = matrix(joints[1], body.neck, girth, at: hip)

    for j in 0..<10 {
      let a = Float(j) * .pi / 5
      let radial = V(sin(a), 0, cos(a))
      var base = point(palette[1], joints[gown + 3 * j].pivot)
      base.y = max(base.y, floor + 0.05)
      for k in 0..<3 {
        let i = gown + 3 * j + k, step = Float(k)
        let joint = joints[i]
        let next = k < 2 ? joints[i + 1].pivot : hem(j)
        let bone = next - joint.pivot
        let span = length(bone), rested = bone / span
        let was = past[k + 1], old = trail[k + 1]
        // How far this pleat was already blown open in the supplied pose,
        // relaxed most of the way back to an even, hanging bell.
        let bind = atan2(dot(rested, radial), -rested.y) / rad
        let bell: [Float] = [23, 34, 39]
        let phase = was.wave * 0.057 - 0.8 * step
        let ripple = 0.62 * sin(2 * a + phase) + 0.38 * sin(3 * a - 0.71 * phase + 1.3)
        // Cloth on a spin is thrown outward before it can catch up.
        let whirl = abs(wrap(past[k].spin - past[k + 1].spin)) / Float(lagTicks)
        var open = bell[k] + 0.30 * (bind - bell[k])
        open += was.flare * (0.45 + 0.42 * step) + soft(whirl * 3.1, 37) * (0.3 + 0.35 * step)
        open += ripple * was.ruffle * (2.5 + 4.5 * step)
        open += (4 - open) * 0.5 * was.limp * (1 - step * 0.3)
        open = min(132, max(-7 - 9 * step, open)) * rad
        // Each link remembers the heading and part of the lean above it.
        // Past a point the twist is pulled along instead of wringing the neck.
        let late = soft(wrap(was.spin - m.spin), 24 + 17 * step)
        let heading = Q(angle: near * (m.spin + late) * rad, axis: y)
        let lean = heading * simd_slerp(still, old.tilt, 0.72 - 0.24 * step)
        var d = lean.act(radial * sin(open) - y * cos(open))
        let v = speed(waist, k)
        let gain = 3.1 + 1.9 * step
        d -= V(soft(v.x * gain, 1.1), soft(v.y * gain * 0.9, 0.95), soft(v.z * gain, 1.35))
        d = normalize(d)
        let outward = body.neck.act(radial)
        let ahead = normalize(V(outward.x, 0.0001, outward.z))
        // The windward side was modeled folded over. Its lip needs more room.
        let lip: Float = j > 3 && j < 9 ? 0.045 * was.limp : 0
        // An empty sheet lies down along the grass.
        let down = min(0.95, max(-0.95, (floor + 0.024 + lip - base.y) / span))
        d = normalize(d + (ahead * sqrt(1 - down * down) + y * down - d) * min(1, 1.3 * was.limp))
        d = rest(d, span, from: base, above: floor + 0.026 - 0.004 * step + lip, out: ahead)
        let frame = simd_slerp(body.neck, heading, 0.3 + 0.3 * step)
        let q = Q(from: frame.act(rested), to: d) * frame
        palette[i] = matrix(joint, q, V(repeating: 1), at: base)
        base += d * span
      }
    }

    var stage = M(undo)
    stage.columns.3 = SIMD4(undo.act(offset), 1)
    return palette.map { stage * $0 }
  }

  // Hem of each pleat in skin353.mjs as (radius, height).
  private static let hems: [SIMD2<Float>] = [
    SIMD2(245, 10), SIMD2(178, 20), SIMD2(221, 8), SIMD2(235, 41), SIMD2(306, 88),
    SIMD2(353, 179), SIMD2(345, 200), SIMD2(347, 209), SIMD2(337, 184), SIMD2(237, 55),
  ]
  private static func hem(_ j: Int) -> V {
    let a = Float(j) * .pi / 5
    return V(20 + hems[j].x * sin(a), hems[j].y, -4 + hems[j].x * cos(a)) / 768
  }

  // Ticks between the HP write and the visible contact of each effect.
  private static func collision(_ beat: BattleBeat) -> Float {
    let t = beat.performanceAge
    switch beat.move {
    case .scratch, .cut:
      let cut = beat.move == .cut
      let ready = smooth(t, cut ? 70 : 94, cut ? 146 : 171) * (1 - smooth(beat.age, 217, 262))
      return (cut ? 3 : 2) + (cut ? 6 : 10) * (1 - ready)
    case .pursuit, .furyCutter:
      let cut = beat.move == .furyCutter
      let ready = smooth(t, 32, cut ? 69 : 81) * (1 - smooth(beat.age, 211, 262))
      return (cut ? 6 : 7) + 3 * (1 - ready)
    case .shadowBall:
      return 4 + (4 * (1 - smooth(t, 68, 138) * (1 - smooth(beat.age, 216, 263)))).rounded()
    case .astonish: return 3
    case .rockSmash: return 8
    case .headbutt, .spark, .armThrust, .rockSlide: return 6
    case .facade, .poisonSting, .rollout, .lowKick, .dig: return 7
    case .bite, .thunderShock: return 4
    default: return 0
    }
  }

  // Everything below is a pure function of the clocks. Evaluate it again
  // with each of them wound back to find where the cloth is coming from.
  private static func motion(_ event: Encounter, hero: Bool, near: Float, beat current: BattleBeat?,
                             back lag: Int) -> (Motion, Pose) {
    let d = Float(lag)
    let frame = event.tick + (hero ? 0 : 211) - lag
    let entry = (hero ? event.throwTime - 52 : Float(event.foeThrow ?? 100) - 32) - d
    let held = event.inBattle && !hero && event.finish?.won == false
    let shown = event.inBattle && hero ? event.finish?.cheer ?? 0 : 0
    let cheer = max(0, shown - d)
    var beat = current
    beat?.age = max(0, (current?.age ?? 0) - d)
    if let contact = current?.contact { beat?.contact = contact > d ? contact - d : nil }
    var busy: Float = held ? 1 : pulse(cheer, 0, 10, 59, 80)
    var weight: Float = 0
    if let b = beat {
      let duration: Float = b.status ? b.statusDuration : b.move == .absorb ? 426
        : b.move == .rockThrow || b.move == .rockTomb ? 382 : 264
      weight = 1 - smooth(b.age, duration - 48, duration - 1)
      let active = max(smooth(b.age, 0, 23) * weight, smooth(b.impact, 0, 5))
      let end: Float = b.knockout ? (b.move == .absorb ? 134 : 89) : 40
      let rest = b.missed ? b.resolve : smooth(b.impact, end - 14, end)
      busy = max(busy, active * (1 - rest))
    } else if event.inBattle && current == nil && entry >= -30 {
      busy = max(busy, 1 - smooth(entry, 38, 62))
    }
    var m = Motion(frame, 1 - busy, near)
    var stage = Pose(position: .zero, yaw: 0)
    if let b = beat {
      let attacking = b.side == -near
      b.apply(&stage, actor: -near)
      m.path = V(dot(stage.position, SIMD2(0.6, 0.8)), stage.lift,
                 dot(stage.position, SIMD2(0.8, -0.6)) * -near)
      if b.missed {
        m.miss(b, attacking)
      } else if !attacking {
        m.react(b, weight)
      } else {
        switch b.move {
        case .faintAttack: break  // Its shadow carries the body: keep the stock path.
        case .shadowBall: m.hurl(b, weight)
        case .screech, .roar, .growl, .supersonic: m.scream(b)
        default:
          if b.targetsSelf { m.cocoon(b, weight) }
          else if b.ranged { m.hex(b, weight) }
          else { m.lunge(b, weight) }
        }
        if b.knockout && (!hero || event.finish == nil) && b.impact > 34 {
          m.win((b.impact - 34) * 1.48, held: held)
        }
      }
    } else if event.inBattle {
      if entry >= -30 { m.enter(max(0, entry)) }
      if held { m.win(81, held: true) }
    }
    if cheer > 0 { m.win(cheer, held: false) }
    if shown > 0 && lag == 0 {
      let jump = sin(Float.pi * smooth(shown, 13, 39))
      let dip = sin(Float.pi * smooth(shown, 0, 15)) + 0.7 * sin(Float.pi * smooth(shown, 37, 52))
      stage.tilt += 0.12 * (dip - jump)
      stage.lift += 0.28 * jump
    }
    return (m, stage)
  }

  static func palette(_ joints: [RescueJoint], _ species: Int32, _ event: Encounter)
    -> [simd_float4x4]
  {
    guard joints.count == 43, joints[1].name == "Cape", joints[horn].name == "Horn0",
      joints[tongue].name == "Tongue0", joints[lids].name == "LUpper", joints[42].name == "Pleat9c"
    else { return Array(repeating: matrix_identity_float4x4, count: joints.count) }
    let hero = event.ally.species == species
    let near: Float = hero ? -1 : 1
    var beat = event.inBattle ? event.shot : nil
    if let b = beat, b.side == near && b.targetsSelf && !b.missed { beat = nil }
    let (now, stage) = motion(event, hero: hero, near: near, beat: beat, back: 0)
    var past = [now]
    for i in 1..<samples {
      past.append(motion(event, hero: hero, near: near, beat: beat, back: i * lagTicks).0)
    }
    let undo = Q(angle: -stage.tilt, axis: x) * Q(angle: -stage.yaw, axis: y)
    let actual = V(dot(stage.position, SIMD2(0.6, 0.8)) * near, stage.lift,
                   dot(stage.position, SIMD2(0.8, -0.6)) * -near)
    let delta = (now.path * V(near, 1, 1) - actual) / max(0.001, stage.scale)
    return pose(joints, past, near, undo, delta)
  }
}
