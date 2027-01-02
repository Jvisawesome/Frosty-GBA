import simd

// Leave the last handspan open until the blink. On a short script the
// unfinished part of the cast plays through those same four frames.
private struct Meniscus {
  let t, h, live, weight: Float
  init(_ beat: BattleBeat, body: Bool = false) {
    h = beat.missed ? -1 : beat.impact
    live = beat.running
    let age = beat.missed ? beat.age * 2.24 : beat.performanceAge
    // On a shortened script unwind from the actual stance. Fast-forwarding
    // a loaded body through the full kick in four frames would snap it back.
    t = body ? age : age + max(0, 200 - age) * smooth(h, 0, 4)
    let rest = body ? smooth(h, 0, 13) : smooth(h, 4, 24)
    weight = (1 - smooth(age, 215, 262)) * (1 - rest)
  }

  func cue(_ a: Float, _ b: Float, _ c: Float, _ d: Float) -> Float {
    smooth(t, a, b) * (1 - smooth(t, c, d)) * weight
  }
  func hit(_ a: Float, _ b: Float, _ c: Float, _ d: Float) -> Float {
    smooth(h, a, b) * (1 - smooth(h, c, d))
  }
  var seal: Float { smooth(h, 0, 4) }
  static let breaths: [Float] = [43, 74, 96]
}

extension BattleBeat {
  func poseMeniscus(_ p: inout Pose, forward: V2, casting: Bool) -> Bool {
    let m = Meniscus(self, body: true)
    if casting {
      let short = (1 - smooth(m.t, 116, 148)) * m.hit(0, 5, 6, 15)
      switch move {
      case .bubble:
        // A deep breath divided into three smaller, higher puffs.
        let fill = m.cue(6, 35, 39, 112)
        var puff = 0.52 * short
        for a in Meniscus.breaths { puff += m.cue(a - 6, a + 4, a + 6, a + 17) }
        let follow = m.cue(94, 120, 154, 208)
        p.tilt += 0.13 * fill - 0.16 * puff - 0.08 * follow
        p.position += forward * (0.084 * puff - 0.06 * fill + 0.04 * follow)
        p.action.x += 0.12 * fill - 0.05 * puff
        p.action.y += 0.69 * puff
        p.lift += 0.034 * puff
      case .octazooka:
        // Sight down the lane, lock the feet, then take the kick backwards.
        let brace = m.cue(9, 92, 114, 138)
        let aim = m.cue(69, 116, 123, 142)
        let kick = m.cue(126, 141, 145, 187) + 0.44 * short
        let catchUp = m.cue(157, 184, 190, 224)
        p.position += forward * (0.12 * aim - 0.21 * kick + 0.035 * catchUp)
        p.tilt += 0.20 * brace - 0.32 * kick + 0.09 * catchUp
        p.action.x += 0.28 * brace + 0.12 * catchUp
        p.action.y += 0.89 * m.cue(113, 127, 138, 165)
        p.lift += 0.066 * kick
      case .acid:
        // Wind across the back foot and sling a mouthful off one cheek.
        let turn = m.cue(6, 68, 75, 110)
        let sling = m.cue(78, 108, 119, 174)
        let sink = m.cue(112, 135, 141, 197) + 0.43 * short
        p.yaw += side * (0.52 * turn - 0.41 * sling + 0.08 * sink)
        p.tilt += -0.17 * turn + 0.29 * sling + 0.11 * sink
        p.position += forward * (0.17 * sling - 0.10 * turn)
        p.action.x += 0.12 * turn + 0.20 * sink
        p.action.y += 0.76 * m.cue(76, 91, 121, 148)
      default: return false
      }
    } else {
      let sting = m.hit(4, 7, 8, 14)
      switch move {
      case .bubble:
        let bob = m.hit(4, 11, 12, 22)
        let plant = m.hit(17, 22, 23, 33)
        p.lift += 0.116 * bob
        p.tilt += -0.16 * sting + 0.09 * plant
        p.position -= forward * (0.10 * bob)
        p.action.x += 0.14 * plant
        p.yaw += side * (0.18 * bob - 0.10 * plant)
      case .octazooka:
        let skid = m.hit(4, 11, 15, 35)
        let wipe = m.hit(12, 18, 19, 34)
        p.position -= forward * (0.30 * skid)
        p.tilt += -0.29 * sting - 0.11 * skid + 0.24 * wipe
        p.action.x += 0.20 * wipe
        p.yaw += side * (0.20 * skid - 0.49 * wipe + 0.13 * m.hit(21, 26, 27, 35))
        p.lift += 0.075 * sting
      case .acid:
        let fold = m.hit(5, 14, 17, 36)
        p.position -= forward * (0.12 * fold)
        p.yaw -= side * (0.38 * fold - 0.16 * m.hit(17, 24, 25, 36))
        p.tilt += 0.23 * fold - 0.16 * sting
        p.action.x += 0.26 * fold
        p.action.z += side * 0.13 * fold
      default: return false
      }
      p.flash += 0.18 * sting
      if knockout && m.h >= 0 {
        p.flash += smooth(m.h, 30, 59)
        p.lift += 0.35 * smooth(m.h, 27, 70)
        p.scale *= 1 - smooth(m.h, 46, 76)
      }
    }
    return true
  }
}

extension BattleInk {
  // A solid drop with a drawn-out rear pole. Shade only the visible skin.
  private mutating func meniscusDrop(
    _ center: V, _ along: V, _ radius: Float, _ length: Float, _ dye: V, _ view: V
  ) {
    guard radius > 0.002 else { return }
    let x = normalize(cross(along, abs(along.y) < 0.9 ? V(0, 1, 0) : V(1, 0, 0)))
    let y = cross(along, x)
    let n = radius > 0.08 ? 12 : 6
    func sample(_ i: Int, _ a: Float, _ r: Float) -> Vertex {
      let angle = Float(i) * (2 * .pi / Float(n))
      let radial = x * cos(angle) + y * sin(angle)
      let normal = normalize(radial * r + along * a)
      let sky = max(0, normal.y)
      let gloss = powf(max(0, dot(normal, normalize(view + V(-0.4, 1, 0.2)))), 12)
      let color = dye * (0.57 + 0.43 * sky) + V(0.43, 0.73, 0.83) * gloss
      return Vertex(
        position: center + along * (length * a) + radial * (radius * r), color: C(color, 0.98))
    }
    func face(_ a: Vertex, _ b: Vertex, _ c: Vertex) {
      if dot(cross(b.position - a.position, c.position - a.position), view) > 0 {
        vertices.append(contentsOf: [a, b, c])
      }
    }
    let tip = sample(0, 1, 0)
    let tail = sample(0, -1, 0)
    var a = sample(0, -0.34, 0.72)
    var b = sample(0, 0.38, 1)
    for i in 1...n {
      let c = sample(i, -0.34, 0.72)
      let d = sample(i, 0.38, 1)
      face(tail, c, a)
      face(a, c, d)
      face(a, d, b)
      face(b, d, tip)
      a = c
      b = d
    }
  }

  mutating func bubbleBreaths(
    _ beat: BattleBeat, _ root: V, _ target: V, _ axis: V, _ right: V, _ vertical: V
  ) {
    let m = Meniscus(beat)
    let up = V(0, 1, 0)
    let lip = root + axis * (beat.side > 0 ? 0.40 : 0.64) + up * 0.55
    let cheek = target - axis * (beat.side > 0 ? 0.48 : 0.32)
    for (i, start) in Meniscus.breaths.enumerated() {
      let f = Float(i)
      let pop = m.h - 4 - 3 * f
      guard m.t > start, pop < 10 else { continue }
      let u = min(1, (m.t - start) / (200 - start))
      let drift = u + 0.048 * sin(2 * .pi * u)
      let bob = sin(m.live * 0.083 + f * 2.3)
      let spread = (1 - f) * (0.23 + 0.22 * sin(.pi * u))
      let end = cheek - axis * (0.19 * (1 - smooth(m.h, 0, 4 + f * 3)))
      var p = lip + (end - lip) * drift + right * (beat.side * spread * u)
      let scalar13: Float = 0.16 * sin(.pi * u) + (0.28 - f * 0.20 + 0.052 * bob) * u
      p += up * scalar13
      let squash = smooth(pop, -2, 1) * m.seal
      let size: Float = i == 1 ? 0.211 : i == 0 ? 0.148 : 0.107
      let r = size * smooth(m.t, start, start + 14) * m.weight
      if pop < 1 {
        // Meadow's thin-film brush supplies the transparent belly and sky arc.
        let stretch = 1 + 0.072 * bob + 0.24 * squash
        func film(_ x: Float, _ y: Float) -> Vertex {
          let q = p + right * (x * r / stretch) + vertical * (y * r * stretch)
          return Vertex(position: q, color: C(0.32, 0.87, 1, 0.92), brush: C(x, y, 12, 0))
        }
        let a = film(-1, -1)
        let b = film(1, -1)
        let c = film(1, 1)
        let d = film(-1, 1)
        vertices.append(contentsOf: [a, b, c, c, d, a])
      } else {
        // Two torn arcs recoil along the circumference and drain away.
        let v = (pop - 1) / 9
        for sign: Float in [-1, 1] {
          var points = [V]()
          var widths = [V]()
          for j in -3...3 {
            let a = Float(j) * 0.42 * (1 - v) + f
            let radial = (right * cos(a) + vertical * sin(a)) * sign
            points.append(p + radial * (r * (1 + v)) - up * (0.10 * v * v))
            widths.append(radial * (0.026 * (1 - v) * (1 - abs(Float(j)) / 3)))
          }
          strip(points, widths, C(0.48, 0.89, 1, 1 - v), 1)
        }
      }
    }
  }

  mutating func octazookaSlug(_ beat: BattleBeat, _ root: V, _ target: V, _ axis: V, _ view: V) {
    let m = Meniscus(beat)
    guard m.t > 93, m.h < 31 else { return }
    let up = V(0, 1, 0)
    let across = cross(axis, up)
    let ink = V(0.11, 0.075, 0.25)
    let lip = root + axis * (beat.side > 0 ? 0.45 : 0.68) + up * 0.61
    let mark = target - axis * (beat.side > 0 ? 0.43 : 0.32) + up * 0.09
    let u = min(1, max(0, (m.t - 126) / 74))
    let run = u * (1.28 - 0.28 * u)
    let nose = mark - axis * (0.30 * (1 - m.seal))
    let p = lip + (nose - lip) * run + up * (0.47 * u * (1 - u))
    let squash = smooth(m.h, 3, 7)
    let mass = smooth(m.t, 93, 124) * m.weight
    let jet = sin(.pi * u)
    let radius = (0.15 - 0.038 * jet + 0.135 * squash) * mass
    meniscusDrop(p, axis, radius, (0.17 + 0.17 * jet - 0.13 * squash) * mass, ink, view)
    // A narrow neck pinches off behind the slug.
    let neck = m.cue(126, 146, 163, 198)
    meniscusDrop(p - axis * (0.21 + 0.29 * u), axis, 0.052 * neck, 0.15 * neck, ink, view)
    guard m.h > 4 else { return }
    let v = min(1, (m.h - 4) / 20)
    for i in 0..<5 {
      let a = Float(i) * 1.257 + 0.35
      let ray = across * cos(a) + up * sin(a)
      let reach = 0.14 + (0.43 + 0.08 * cos(3 * a)) * v * (2 - v)
      var q = mark + ray * reach - up * (0.42 * v * v)
      q.y = max(0.045, q.y)
      let size = (0.066 + 0.023 * sin(2 * a)) * m.hit(4, 7, 14, 27 + Float(i))
      meniscusDrop(q, normalize(ray - up * (1.7 * v) - axis * 0.15), size, size * 1.55, ink, view)
    }
    bend(axis, C(V(mark.x, 0, mark.z), 0.48 * m.hit(4, 10, 12, 26)))
  }

  mutating func acidSling(_ beat: BattleBeat, _ root: V, _ target: V, _ axis: V, _ view: V) {
    let m = Meniscus(beat)
    guard m.t > 66, m.h < 36 else { return }
    let up = V(0, 1, 0)
    let across = cross(axis, up)
    let dye = V(0.83, 0.32, 0.69)
    let lip = root + axis * (beat.side > 0 ? 0.39 : 0.64) + up * 0.55
    let near = dot(across, view) > 0 ? across : -across
    let mark = target - axis * (beat.side > 0 ? 0.48 : 0.43) + near * 0.09
    let head = min(1, max(0, (m.t - 88) / 112))
    let tail = smooth(m.t, 117, 215)
    let width = m.cue(66, 94, 199, 213) * (1 - smooth(m.h, 4, 10))
    func stream(_ u: Float) -> V {
      let arc = 4 * u * (1 - u)
      let end = mark - axis * (0.17 * (1 - m.seal))
      return lip + (end - lip) * u + up * (0.37 * arc) + across * (0.32 * arc - 0.13 * (1 - u))
    }
    if width > 0 {
      // Pull a curved filament from the cheek. The middle thins before
      // the trailing bead catches the leading one.
      let tension = smooth(head, 0, 0.55) * (1 - smooth(head, 0.63, 1))
      let rim = C(1, 0.76, 0.48, 0.93)
      let base = C(dye, 0.93)
      var last = stream(tail)
      var edge = V.zero
      for i in 1...12 where head > tail {
        let f = Float(i) / 12
        let u = tail + (head - tail) * f
        let q = stream(u)
        let span = 0.055 * (1 - 0.78 * tension * sin(.pi * f)) * width
        let normal = cross(view, stream(u + 0.01) - stream(u - 0.01))
        let w = (length_squared(normal) > 0.000001 ? normalize(normal) : up) * span
        quad(last - edge, q - w, q + w, last + edge, base, rim)
        last = q
        edge = w
      }
      meniscusDrop(last, normalize(axis - up * head), 0.094 * width, 0.13 * width, dye, view)
      meniscusDrop(stream(tail), axis, 0.057 * tension * width, 0.071 * width, dye, view)
    }
    guard m.h > 4 else { return }
    // Cling, stretch under gravity, then hiss out in small blisters at the feet.
    let foot = V(mark.x, 0.043, mark.z)
    let spread = smooth(m.h, 4, 11)
    let peel = m.hit(4, 6, 10, 17)
    for i in -1...1 {
      let f = Float(i)
      let v = min(1, max(0, (m.h - 7 - 3 * f) / 13))
      // The same three beads flatten against the cheek, draw out threads
      // as the defender twists away and break free under their own weight.
      let out = near * (0.31 * f) - axis * (0.25 - 0.11 * f * f)
      let edge = mark + out * spread + up * (0.22 * f * peel)
      let q = edge + (foot - mark) * (v * v)
      let r = (0.089 - 0.016 * abs(f)) * m.hit(4, 8, 22, 32 + f * 3)
      if peel > 0 {
        let chin = mark + up * (0.104 * peel) + near * (0.044 * f)
        let mid = 0.5 * (q + chin) + up * (0.11 * peel) - axis * (0.04 * spread)
        let w = (up - near * (0.45 * f)) * (0.097 * peel)
        quad(chin - w, mid - w * 0.64, mid + w * 0.64, chin + w, C(dye * 0.6, 0.91), C(dye, 1))
        quad(mid - w * 0.64, q, q + w * 0.58, mid + w * 0.64, C(dye, 1), C(1, 0.76, 0.58, 1))
      }
      let fizz = m.h - 20 - 3 * f
      let flatten = smooth(fizz, -2, 1)
      let long = (1 + 1.5 * v) * (1 - flatten) + 0.46 * flatten
      meniscusDrop(q, -up, r * (1 + 0.9 * flatten), r * long, dye, view)
      if fizz > 0 {
        let air = r * 0.87 * smooth(fizz, 0, 3) * (1 - smooth(fizz, 6, 9))
        meniscusDrop(q + up * (0.036 * fizz), up, air, air, V(1, 0.78, 0.29), view)
      }
    }
    bend(axis, C(foot, 0.23 * m.hit(16, 22, 23, 34)))
  }
}
