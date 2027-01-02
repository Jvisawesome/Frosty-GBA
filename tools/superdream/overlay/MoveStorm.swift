import simd

// Thunder. Thunderbolt has its own filaments in MoveBolts.
extension BattleInk {
  /// A number between 0 and 1 that belongs to `n`.
  static func spark(_ n: Float, _ salt: Float = 0) -> Float {
    let x = sin(n * 12.9898 + salt * 78.233) * 43758.547
    return x - x.rounded(.down)
  }

  /// A forked discharge. Real lightning is redrawn along nearly the same
  /// channel several times in one flash, so `beat` picks the drawing: hold it
  /// for a few frames, then hand in the next number. `reach` lets it travel.
  mutating func lightning(
    _ from: V, _ to: V, view: V, width: Float, power: Float, beat: Float,
    reach: Float = 1, forks: Int = 3, ragged: Float = 0.13,
    body: V = V(1, 0.80, 0.10), glow: V = V(0.52, 0.42, 1)
  ) {
    let span = to - from
    let long = length(span)
    guard power > 0.01, reach > 0.02, long > 0.02, width > 0.001 else { return }
    // Tempest sends four forks for the descending leader, five once
    // grounded. At contact it also publishes the original socket and
    // strike age + 1 in the scene light, before drawing the floor arcs.
    if span.y < 0, forks == 4 || (forks == 5 && impact.source.w >= 1) {
      thunderStroke(from, to, view, reach, grounded: forks == 5)
      return
    }
    let ahead = span / long
    var across = cross(ahead, view)
    guard length_squared(across) > 1e-5 else { return }
    across = normalize(across)
    let out = cross(across, ahead)
    // Keep the hanging probes distinct from the hot, rising caster sparks.
    // Hold the elbows as the tip advances, then let the white drain away.
    if forks == 2, span.y < 0 {
      let bend = across * (long * 0.115)
      let line = [from, from + span * 0.21 + bend * 0.43, from + span * 0.48 - bend,
                  from + span * 0.55 + bend * 0.54, from + span * 0.82 - bend * 0.24, to]
      ribbon(line, view, width * 0.83, power * 0.72, reach, body, glow, core: V(0.83, 0.88, 1))
      return
    }
    // The first discharge runs out under the feet during the pin.
    // Clear the floor for the kick and the existing earth fragments.
    if forks == 1, impact.source.w >= 1, abs(span.y) < 0.05 {
      let age = impact.source.w - 1
      guard age > 0, age < 6 else { return }
      let knee = V(-span.z, 0, span.x) * (0.12 + 0.09 * Self.spark(beat))
      let line = [from, from + span * 0.42 + knee, from + span * 0.58 - knee * 0.45, to]
      ribbon(line, view, width, power * (1 - smooth(age, 2, 6)), smooth(age, 0, 2), body, glow)
      return
    }
    let steps = max(5, min(17, Int(long / 0.17)))
    // The channel leans the same way at every redraw. Only its corners jump.
    var path = [from]
    for i in 1...steps {
      let u = Float(i) / Float(steps)
      if i == steps { path.append(to); break }
      let k = Float(i)
      let slack = min(1, min(u, 1 - u) * 4.5)
      let sway = (Self.spark(k * 0.37, 3) - 0.5) * 1.1 + (Self.spark(k, beat + 1) - 0.5) * 1.5
      let zig: Float = i.isMultiple(of: 2) ? 0.42 : -0.42
      let side = across * ((sway + zig) * ragged * long * slack)
      let deep = out * ((Self.spark(k, beat + 9) - 0.5) * ragged * long * slack)
      path.append(from + span * (u + (Self.spark(k, beat + 5) - 0.5) * 0.5 / Float(steps)) + side + deep)
    }
    ribbon(path, view, width, power, reach, body, glow)
    guard forks > 0 else { return }
    for i in 0..<forks {
      let k = Float(i) + beat * 7
      let at = 0.16 + 0.62 * (Float(i) + Self.spark(k, 2)) / Float(forks)
      guard at < reach else { continue }
      let root = path[min(steps - 1, max(1, Int(at * Float(steps))))]
      let sign: Float = i.isMultiple(of: 2) ? 1 : -1
      let run = long * (0.17 + 0.17 * Self.spark(k, 4)) * min(1, (reach - at) * 4)
      let end = root + (ahead * 0.75 + across * (sign * (0.5 + 0.5 * Self.spark(k, 6)))) * run
      lightning(root, end, view: view, width: width * 0.42, power: power * 0.85, beat: beat + k,
                forks: 0, ragged: 0.2, body: body, glow: glow)
    }
  }

  // One broken spine all the way through the pin, kick and afterimage.
  // Append the last stretch to earth without resampling the upper bends.
  private mutating func thunderStroke(_ top: V, _ end: V, _ view: V, _ reach: Float, grounded: Bool) {
    let source = impact.source
    let socket = grounded ? V(source.x, source.y, source.z) : end
    let span = socket - top
    let side = cross(span, view)
    guard length_squared(side) > 1e-5 else { return }
    let across = normalize(side)
    func elbow(_ u: Float, _ offset: Float) -> V { top + span * u + across * offset }
    var line = [top, elbow(0.13, -0.13), elbow(0.20, -0.08), elbow(0.41, 0.21),
                elbow(0.46, -0.11), elbow(0.58, -0.045), elbow(0.76, -0.22),
                elbow(0.81, 0.06), socket]
    let violet = V(0.52, 0.42, 1)
    let gold = V(1, 0.80, 0.10)
    let age = grounded ? source.w - 1 : 0
    if grounded {
      let leg = end - socket
      line.append(socket + leg * 0.44 + across * 0.105)
      line.append(socket + leg * 0.56 - across * 0.06)
      line.append(end)
      // The return travels from the feet back up the same wire. Leave
      // only a narrow violet trace as the body comes off the ground.
      let cool = smooth(age, 3, 11)
      let width: Float = 0.098 - 0.077 * cool
      let power = (1 - 0.66 * cool) * (1 - smooth(age, 11, 24))
      let body = gold + (violet - gold) * cool
      let white = V(1, 1, 0.94)
      ribbon(line, view, width, power, 1, body, violet,
             core: white + (V(0.69, 0.80, 1) - white) * cool, returnAge: age)
    } else {
      ribbon(line, view, 0.034, 0.88, reach, V(0.76, 0.72, 1), violet)
    }

    // Two splinters peel off in sequence. Their roots never move.
    let live = 1 - smooth(age, 0, 5)
    guard live > 0.01 else { return }
    let tint = grounded ? gold : violet
    if reach > 0.375 {
      ribbon([line[3], elbow(0.51, 0.43), elbow(0.55, 0.36), elbow(0.68, 0.57)],
             view, 0.023, live, min(1, (reach - 0.375) * 3), tint, violet)
    }
    if reach > 0.75 {
      ribbon([line[6], elbow(0.82, -0.39), elbow(0.91, -0.45)],
             view, 0.016, live, min(1, (reach - 0.75) * 4), tint, violet)
    }
  }

  // Three layers in one plane that faces the eye: light in the air, the hot
  // gas and the channel itself.
  private mutating func ribbon(
    _ path: [V], _ view: V, _ width: Float, _ power: Float, _ reach: Float, _ body: V, _ glow: V,
    core: V = V(1, 1, 0.94), returnAge: Float? = nil
  ) {
    let last = path.count - 1
    let stop = min(1, reach) * Float(last)
    var line = [V]()
    for i in 0...last {
      if Float(i) <= stop { line.append(path[i]) } else {
        let fraction = stop - Float(i - 1)
        if fraction > 0 { line.append(path[i - 1] + (path[i] - path[i - 1]) * fraction) }
        break
      }
    }
    guard line.count > 1 else { return }
    let end = line.count - 1
    func edge(_ i: Int) -> V {
      let n = cross(line[i + 1] - line[i], view)
      return length_squared(n) > 1e-9 ? normalize(n) : V(0, 1, 0)
    }
    // Mitred, so that the channel keeps its width round every corner.
    let sides = line.indices.map { i -> V in
      let a = edge(max(0, i - 1)), b = edge(min(end - 1, i))
      let sum = a + b
      guard length_squared(sum) > 0.01 else { return b }
      let n = normalize(sum)
      var scale: Float = 1
      if let age = returnAge {
        let arrival = 3 * (1 - Float(i) / Float(end))
        scale = 0.43 + 0.57 * smooth(age, arrival - 1, arrival + 1)
      }
      return n * (scale / max(0.5, dot(n, b)))
    }
    func layer(_ r: Float) -> [V] {
      line.indices.map { i in
        let u = Float(i) / Float(end)
        return sides[i] * (r * min(1, 0.55 + u * 3) * (i == end && reach < 1 ? 0.12 : 1.1 - 0.35 * u))
      }
    }
    // The light around it has no corners. Drawn along the channel it would
    // fold over itself at each of them.
    let tip = line[end], run = tip - line[0]
    let wide = cross(run, view)
    if length_squared(wide) > 1e-8 {
      let n = normalize(wide)
      let axis = (0...6).map { line[0] + run * (Float($0) / 6) }
      func spread(_ r: Float) -> [V] { (0...6).map { n * (r * (0.45 + 0.55 * sin(.pi * Float($0) / 6))) } }
      strip(axis, spread(width * 9), C(glow, 0.42 * power), 1)
      strip(axis, spread(width * 4), C(body, 0.40 * power), 1)
    }
    func solid(_ r: Float, _ color: V, _ lift: Float) {
      let w = layer(r * (0.55 + 0.45 * power))
      let tone = C(color, min(1, power * 1.6))
      for i in 0..<end {
        let a = line[i] + view * lift, b = line[i + 1] + view * lift
        quad(a - w[i], a + w[i], b + w[i + 1], b - w[i + 1], tone, tone)
      }
    }
    solid(width, body, 0.004)
    solid(width * 0.58, core, 0.008)
  }

  /// Gather a squall in three banks. A rolling shelf sags under the
  /// charged core, then separates into ragged streaks after the strike.
  mutating func thunderhead(
    _ center: V, axis: V, near: V, view: V, grown: Float, lit: Float, torn: Float, time t: Float
  ) {
    guard grown > 0.01, torn < 0.99 else { return }
    typealias Head = (at: V, r: Float, seed: Float, come: Float)
    var heads = [Head]()
    func add(_ x: Float, _ z: Float, _ y: Float, _ r: Float, _ seed: Float, _ late: Float) {
      let come = smooth(grown, late * 0.62, late * 0.62 + 0.38)
      guard come > 0.02 else { return }
      // Every head rides in along the wind and keeps turning over in place.
      let far = 1 + 0.55 * (1 - come) + 0.75 * torn * (0.6 + 0.8 * Self.spark(seed, 1))
      let bob = sin(t * 0.042 + seed * 2.1) * 0.053
      let drift = axis * (x * far + 0.05 * sin(t * 0.021 + seed)) + near * (z * far)
      let at = center + drift + V(0, y * (0.4 + 0.6 * come) + bob + 0.30 * torn, 0)
      heads.append((at, r * (0.55 + 0.45 * come) * (1 - 0.35 * torn), seed, come))
    }
    for i in 0..<13 {
      let k = Float(i), a = k * 2.39996, d = sqrtf((k + 0.5) / 13)
      let fall = 0.13 * sin(k * 1.86) - 0.13 * (1 - d)
      add(1.52 * d * cos(a), 0.86 * d * sin(a), fall, 0.51 + 0.12 * sin(k * 2.7), k, 0.8 * d)
    }
    for i in 0..<7 {
      let k = Float(i), a = k * 2.39996 + 1, d = 0.72 * sqrtf((k + 0.5) / 7)
      add(1.45 * d * cos(a), 0.68 * d * sin(a), 0.36, 0.45 + 0.07 * cos(k * 3.1), k + 20, 0.25 + 0.6 * d)
    }
    for i in 0..<3 {
      let k = Float(i)
      add(-0.34 + 0.40 * k, 0.10 * sin(k * 4), 0.70 + 0.10 * sin(k * 2), 0.38, k + 40, 0.7 + 0.1 * k)
    }
    heads.sort { dot($0.at, view) < dot($1.at, view) }
    let base = center.y - 0.32, top = center.y + 1.15
    // Draw the sheet light in towards the throat as the charge gathers.
    // The existing pulse lights adjacent lobes together, without another
    // random change of brightness on top of it.
    let throat = center + axis * 0.10
    let focus = smooth(grown, 0.35, 1)
    let across = normalize(cross(V(0, 1, 0), view))
    let vertical = cross(view, across)
    for head in heads {
      let d = length_squared(head.at - throat)
      let flash = lit * (0.15 + 0.82 / (1 + d * (0.65 + 2.2 * focus)))
      billow(head.at, head.r, head.seed + t * 0.004, view, base, top, flash,
             smooth(head.come, 0, 0.6) * (1 - smooth(torn, 0.25, 0.95)))
      let drift = 0.08 * cos(head.seed + t * 0.046)
      let lip = head.at + view * (head.r * 0.74) + vertical * drift
      let shade = V(0.029, 0.033, 0.096) + V(0.36, 0.31, 0.59) * flash
      let snow = V(0.31, 0.37, 0.61) + V(0.64, 0.57, 0.48) * flash
      let weight = head.come * (1 - torn) * 0.54
      vaporLobe(
        lip, across, vertical, V2(1.27, 0.93) * head.r, shade, snow, weight, head.seed + t * 0.007)
    }
    let fringe = focus * (1 - torn)
    guard fringe > 0 else { return }
    let core = throat - V(0, 0.24, 0) + view * 0.43
    arcLight(core, view, 0.69, C(0.56, 0.51, 1, lit * fringe))
    // A lateral filament races through the underside. The main bolt
    // stays separate and only grounds on the contact clock.
    let swing = sin(0.082 * t)
    for sign: Float in [-1, 1] {
      let ray = across * sign
      let tip = core + ray * 1.08 + vertical * (0.19 + sign * 0.21 * swing)
      lightning(
        core, tip, view: view, width: 0.021, power: (lit + 0.11) * fringe,
        beat: sign + floor(t / 12), forks: 2, body: V(0.65, 0.74, 1))
    }
  }

  private static let knobs: [V] = (0..<14).map { i in
    let y = 1 - 2 * (Float(i) + 0.5) / 14, a = Float(i) * 2.39996
    let r = sqrtf(1 - y * y)
    return V(r * cos(a), y, r * sin(a))
  }

  private mutating func billow(
    _ p: V, _ r: Float, _ seed: Float, _ view: V, _ base: Float, _ top: Float, _ lit: Float, _ alpha: Float
  ) {
    let across = 15, up = 8
    let turn = simd_quatf(angle: seed * 2.1, axis: normalize(V(sin(seed), 1.4, cos(seed * 1.7))))
    let knobs = Self.knobs.map { turn.act($0) }
    let sun = normalize(V(9, 19, -10))
    var old = [Vertex](), row = [Vertex]()
    for j in 0...up {
      let e = Float.pi * (Float(j) / Float(up) - 0.5)
      row.removeAll(keepingCapacity: true)
      for i in 0...across {
        let a = 2 * Float.pi * Float(i % across) / Float(across)
        let n = V(cos(e) * cos(a), sin(e), cos(e) * sin(a))
        var best: Float = -1
        for k in knobs { best = max(best, dot(n, k)) }
        let f = smooth(best, 0.80, 0.995)
        var q = p + n * (r * (0.82 + 0.26 * sqrtf(f)))
        // Compress the underside without clipping it to a plane.
        let shelf = base + 0.09 * sin(q.x * 4 + q.z * 3)
        q.y += max(0, shelf - q.y) * 0.42
        let facing = dot(n, view)
        let high = smooth(q.y, base, top)
        let key = max(0, dot(n, sun)) * (0.35 + 0.65 * high)
        var rgb = V(0.038, 0.044, 0.085) + V(0.095, 0.108, 0.150) * high + V(0.30, 0.32, 0.36) * key
        rgb *= 0.49 + 0.51 * f
        let scalar21: Float = lit * (0.30 + 0.70 * (1 - high)) * (0.45 + 0.55 * f)
        rgb += V(0.80, 0.70, 1) * scalar21
        row.append(Vertex(position: q, color: C(rgb, alpha * smooth(facing, 0.02, 0.50))))
      }
      if j > 0 {
        for i in 0..<across {
          let a = old[i], b = old[i + 1], c = row[i + 1], d = row[i]
          guard max(max(a.color.w, b.color.w), max(c.color.w, d.color.w)) > 0.004 else { continue }
          vertices.append(contentsOf: [a, b, c, c, d, a])
        }
      }
      swap(&old, &row)
    }
  }
}
