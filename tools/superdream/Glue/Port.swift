// Runs superdream's battle for a renderer that isn't Metal. This is the battle part of Renderer.swift,
// with the drawing itself left out: see superdream.h for what comes out.
import Foundation
import Meadow
import simd

private typealias Mat = simd_float4x4

nonisolated(unsafe) var portReader: SdReadFile?
func portRead(_ url: URL) -> Data? {
  guard let portReader else { return nil }
  var size = 0
  guard let bytes = url.path.withCString({ portReader($0, &size) }) else { return nil }
  return Data(bytesNoCopy: bytes, count: size, deallocator: .free)
}

private struct PortScene: Decodable {
  struct Chunk: Decodable {
    let skin: Int?
    let start, count, vertex, stride, poses, tex: Int
    let material, actor: UInt32
  }
  let grip: [[Float]]?
  var rigs: [String: [RescueJoint]]?
  let chunks: [Chunk]
}
private final class PortModel {
  let scene: PortScene
  let serial: Int
  private var motion: BodyMotion?
  private var clips: ClipMotion?, clipData: Data?
  nonisolated(unsafe) private static var serials = 0
  private static let lock = NSLock()
  init?(_ root: URL) {
    guard let json = try? Packs.data(root.appendingPathComponent("scene.json")),
      var scene = try? JSONDecoder().decode(PortScene.self, from: json) else { return nil }
    if scene.rigs != nil, let bytes = try? Packs.data(root.appendingPathComponent("scene.bin")) {
      for (key, joints) in scene.rigs ?? [:] where !joints.isEmpty {
        guard let id = UInt32(key) else { continue }
        let parts = scene.chunks.filter { $0.actor == id }.map { RigSurface.Part(vertex: $0.vertex, stride: $0.stride, skin: $0.skin) }
        var joints = joints
        joints[0].surface = bytes.withUnsafeBytes { RigSurface(parts, $0, joints: joints.count) }
        scene.rigs![key] = joints
      }
    }
    self.scene = scene
    clipData = try? Data(contentsOf: root.appendingPathComponent(Clips.file))
    serial = Self.lock.withLock {
      Self.serials += 1
      return Self.serials
    }
  }
  func palette(_ joints: [RescueJoint], _ event: Encounter, side: Float) -> [Mat] {
    if motion == nil { motion = BodyMotion(joints) }
    if let data = clipData {
      clipData = nil
      clips = ClipMotion(data, joints, motion!)
    }
    return clips?.palette(event, side: side) ?? motion!.palette(event, side: side)
  }
}

private func look(_ eye: V3, _ focus: V3) -> Mat {
  let z = normalize(eye - focus), x = normalize(cross(V3(0, 1, 0), z)), y = cross(z, x)
  return Mat(rows: [V4(x, -dot(x, eye)), V4(y, -dot(y, eye)), V4(z, -dot(z, eye)), V4(0, 0, 0, 1)])
}
private let sunView: Mat = {
  let origin = V3(10, 0, 15)
  return Mat(rows: [V4(2 / 17, 0, 0, 0), V4(0, 2 / 14, 0, 0), V4(0, 0, -1 / 40, 0), V4(0, 0, 0, 1)])
    * look(origin + V3(9, 19, -10), origin)
}()
private let arenas: [Encounter.Arena] = [
  .stoneArena, .dojoArena, .turbineArena, .strandArena, .cavernArena, .canopyArena, .balanceArena, .onsenArena,
  .orbitArena, .iceArena, .leagueArena, .crownArena, .quayArena, .rocketArena,
]

private final class Shelf: @unchecked Sendable {
  private let lock = NSLock()
  private var asked = Set<String>(), done = [String: PortModel?]()
  func take(_ name: String) -> PortModel?? {
    lock.withLock {
      guard let made = done.removeValue(forKey: name) else { return .none }
      asked.remove(name)
      return .some(made)
    }
  }
  func fetch(_ name: String, _ url: URL) {
    guard lock.withLock({ asked.insert(name).inserted }) else { return }
    DispatchQueue.global(qos: .userInitiated).async {
      let made = PortModel(url)
      self.lock.withLock { self.done.updateValue(made, forKey: name) }
    }
  }
}

private final class Stagehand {
  let root: URL
  let event = Encounter()
  var models = [String: PortModel?]()
  var ink = BattleInk()
  var strand: SurfaceMesh?, strandTried = false
  var drop: (owner: UInt32, attack: UInt8, start: UInt32?)?
  let out = UnsafeMutablePointer<SdBattle>.allocate(capacity: 1)
  var vertices = [SdInk]()
  var inkRoom = UnsafeMutablePointer<SdInk>.allocate(capacity: 1), inkCapacity = 1

  private let shelf = Shelf()
  private var loading = false
  var rehearsing = false

  init(_ root: URL) {
    self.root = root
    out.initialize(to: SdBattle())
    event.available = true
  }
  deinit {
    out.deallocate()
    inkRoom.deallocate()
  }

  func model(_ name: String) -> PortModel? {
    loading = false
    if let known = models[name] { return known }
    if models.count > 14 { models = models.filter { $0.key == "rescue" } }
    if !rehearsing, name != "rescue" {
      // Opening a model takes longer than a picture may. Someone else does it.
      if let made = shelf.take(name) {
        models[name] = .some(made)
        return made
      }
      loading = true
      shelf.fetch(name, root.appendingPathComponent(name))
      return nil
    }
    let made = PortModel(root.appendingPathComponent(name))
    models[name] = .some(made)
    return made
  }

  // The picture can stop in the middle of an update of the game's own records. Nothing can be read then,
  // but it is over a frame later: keep what is on screen rather than starting the scene afresh.
  private var misses = 0, showing = false
  func step(aspect: Float) -> Bool {
    if showing, misses < 8, event.duel.lesson == nil, let game = gameReadFrame(), game.pointee.word(0x0300_22c4) == 0x0803_8421 {
      var probe = BattleFrame()
      if !battleRead(&probe) {
        misses += 1
        return true
      }
    }
    misses = 0
    showing = follow(aspect)
    return showing
  }
  private func follow(_ aspect: Float) -> Bool {
    event.sample()
    if event.inBattle, event.duel.active {
      if pair.active { pair.reset() }
      return compose(aspect)
    }
    // Two against two has a reader and a stage of its own, as in Session.samplePair.
    if !event.inBattle, pair.sample(available: { Duel.builtIn.contains($0) || Duel.catalog?.lookup($0) != nil }), pair.rendersBattle {
      if let shown = composePair(aspect) { return shown }
      pair.reset()
    } else if event.inBattle, pair.active { pair.reset() }
    ink = BattleInk()
    return false
  }

  // Follows Renderer.draw line by line where a battle is on screen.
  func compose(_ aspect: Float) -> Bool {
    guard let rescue = model("rescue") else { return false }
    var poses = event.poses
    if let grip = rescue.scene.grip { event.stageThrow(grip, &poses) }
    let arena = event.arena
    let wally = event.duel.capture?.wally == true || event.wallyIntro?.usesPitch == true
    let wallyName = "humans/" + WallyThrow.directory.lastPathComponent
    let pitch = wally ? model(wallyName)?.scene.chunks.first : nil
    event.duel.stage(&poses, ally: event.allySlot, foe: event.foeSlot, pitchAvailable: pitch?.actor == 8135 && pitch?.poses == 13)
    event.wallyIntro?.stage(&poses)
    var authored = poses
    event.stage.update(event, authored)
    let floor = event.stage.live ? event.stage : nil
    let spread = floor == nil ? 1 : BattleStage.spread
    if arena == .strandArena, !strandTried { loadStrand() }
    let environment = ArenaSurface.environment(
      strand: arena == .strandArena ? strand : nil, swimmer: event.duel.breach.active, scale: spread)
    event.duel.capture?.stageBall(&authored, on: environment) { floor?.place($0) ?? $0 }
    poses = event.stage.place(authored, event)
    event.calm = false

    // Who wears what.
    var species = [Int32: Int32]()
    if event.duel.safari == nil { species[event.allySlot] = event.ally.species }
    species[event.foeSlot] = event.foe.species
    var wardrobe = [Int32: (name: String, actor: UInt32, model: PortModel)]()
    var palettes = [Int32: [Mat]](), rigs = [Int32: (Encounter) -> [Mat]]()
    for (slot, id) in species {
      let costume = event.duel.costumes[slot]
      let built = Duel.builtIn.contains(id) && costume == nil
      let directory = costume?.directory ?? Duel.directory.appendingPathComponent(String(id))
      let home = directory.deletingLastPathComponent().lastPathComponent == "own" ? "../own/" : "dex/"
      let name = built ? "rescue" : home + directory.lastPathComponent
      guard let pack = built ? rescue : model(name) else {
        if loading { return showing }   // the last picture stays until they are ready
        event.duel.failed.insert(directory)
        return false
      }
      let actor = built ? UInt32(id) : pack.scene.chunks.first?.actor ?? 0
      wardrobe[slot] = (name, actor, pack)
      guard poses[slot] != nil, let joints = pack.scene.rigs?[String(actor)], !joints.isEmpty, joints.count <= 64
      else { continue }
      let performer = event.performer(slot)
      let grown = BattleStage.body(id, costume).grown
      if built {
        defer { palettes[slot] = palettes[slot].map { Stature.grow($0, grown) } }
        switch id {
        case 283: palettes[slot] = MudkipRig.palette(joints, id, performer)
        case 280: palettes[slot] = TorchicRig.palette(joints, id, performer)
        default: palettes[slot] = RescueRig.palette(joints, id, performer, cheer: event.finish?.cheer ?? 0)
        }
        continue
      }
      if costume?.pack.usesPackRig == true || costume?.pack.motion == "joints" {
        rigs[slot] = { Stature.grow(pack.palette(joints, $0, side: $0.ally.species == id ? 1 : -1), grown) }
      } else if let rig = FighterRigs.bySpecies[id] {
        rigs[slot] = { Stature.grow(rig(joints, id, $0), grown) }
      }
      palettes[slot] = rigs[slot]?(performer)
      if let palette = palettes[slot] {
        let entering = id == 130 && slot == performer.foeSlot && performer.duel.breach.clock != nil
        BattleStage.observe(slot, id, costume,
          entering ? Stature.grow(GyaradosRig.palette(joints, id, performer, still: true), grown) : palette,
          size: 1, hold: event.shot != nil)
      }
    }
    event.stage.measure(event, rigs)

    // The lens, the strokes in the air and the trodden ground.
    var frame = MeadowFrame()
    let lens = camera(authored, aspect)
    frame.eye = V4(lens.eye, 2)
    frame.clip = lens.clip
    frame.light = sunView
    frame.player = V4(10, 15, Float(event.tick) / 60, aspect)
    let eye = lens.eye
    ink.update(event, authored, palettes, floor?.eye(eye) ?? eye)
    frame.turf = floor?.place(ink.turf) ?? ink.turf
    floor?.place(&ink.vertices)
    if floor != nil { fitStrokes(poses) }
    if let foe = poses[event.foeSlot] {
      event.duel.breach.paint(&ink, event, foe, eye, in: environment)
      if let since = event.duel.rare.1.since {
        let neck = Breach.neck(event, foe)
        RareBurst.paint(&ink, since: since, at: V3(neck.x, foe.lift, neck.y), tall: Capture.height(event.foe.species), eye: eye)
      }
    }
    frame.impact = floor?.place(ink.impact) ?? ink.impact
    event.stage.frame(frame.clip)
    contacts(&frame, poses, species)

    // Out it goes.
    let b = out
    send(frame)
    var tide = V4.zero, bather = V4.zero, sea = V4(spread, 0, 0, 0)
    if let foe = poses[event.foeSlot] {
      (sea.z, sea.w) = event.duel.rare.1.hush
      sea.z = max(sea.z, event.duel.breach.dusk)
      bather = V4(foe.position.x, foe.position.y, 0, 0)
    }
    let dojo = court(arena, Float(event.tick) / 60, room: Int32(truncatingIfNeeded: event.room))
    if arena == .strandArena {
      let wet = event.duel.breach.uniform(event, poses, in: environment)
      if wet.0 != .zero { (tide, bather) = wet }
      sea.y = environment.waterLevel ?? 0
    }
    store([dojo], &b.pointee.dojo); store([tide], &b.pointee.tide)
    store([bather], &b.pointee.bather); store([sea], &b.pointee.sea)
    b.pointee.spread = spread
    b.pointee.arena = arena.flatMap { arenas.firstIndex(of: $0) }.map(Int32.init) ?? -1
    b.pointee.tick = Int32(truncatingIfNeeded: event.tick)
    b.pointee.mode = event.mode
    let near = poses[event.allySlot]?.position ?? BattleStage.origin, far = poses[event.foeSlot]?.position ?? BattleStage.origin
    store([V4(near.x, near.y, far.x, far.y)], &b.pointee.foes)
    actors(poses, species, wardrobe, palettes, rescue, pitch == nil ? nil : wallyName)
    strokes()
    return true
  }

  // The strokes of a move are drawn for bodies about 1.25 high. Raise or lower them to the bodies they
  // start from and land on, gliding from one to the other in between.
  private func fitStrokes(_ poses: [Int32: Pose]) {
    guard let beat = event.shot, let ally = poses[event.allySlot], let foe = poses[event.foeSlot] else { return }
    switch beat.move {
    case .howl, .lick, .odorSleuth, .lusterPurge, .mistBall, .safeguard, .magicCoat, .barrier, .harden, .lockOn, .foresight: return
    default: break   // the ones above measure the body themselves
    }
    func rate(_ id: Int32, _ slot: Int32) -> Float {
      min(2.1, max(0.5, BattleStage.resting(slot, id, event.duel.costumes[slot]).top.y / 1.25))
    }
    let near = rate(event.ally.species, event.allySlot), far = rate(event.foe.species, event.foeSlot)
    if abs(near - 1) < 0.05, abs(far - 1) < 0.05 { return }
    let a = BattleStage.lane(ally.position), b = BattleStage.lane(foe.position), span = max(0.4, b - a)
    for i in ink.vertices.indices {
      let p = ink.vertices[i].position
      let u = min(1, max(0, (BattleStage.lane(V2(p.x, p.z)) - a) / span))
      let k = near + (far - near) * u * u * (3 - 2 * u)
      // What falls from far above still starts there.
      ink.vertices[i].position.y = p.y < 1.6 ? max(0, p.y) * k + min(0, p.y) : 1.6 * k + (p.y - 1.6)
    }
  }

  private func send(_ frame: MeadowFrame) {
    let b = out
    store(frame.clip, &b.pointee.clip); store(frame.light, &b.pointee.light)
    store([frame.player], &b.pointee.player); store([frame.eye], &b.pointee.eye)
    let c = frame.contacts, t = frame.turf
    store([c.0, c.1, c.2, c.3], &b.pointee.contacts)
    store([frame.impact.source], &b.pointee.source); store([frame.impact.impulse], &b.pointee.impulse)
    store([frame.impact.tint], &b.pointee.tint); store([t.direction], &b.pointee.direction)
    store([t.tracks.0, t.tracks.1, t.tracks.2, t.tracks.3, t.tracks.4, t.tracks.5, t.tracks.6, t.tracks.7], &b.pointee.tracks)
    store([t.fronts.0, t.fronts.1, t.fronts.2], &b.pointee.fronts)
  }
  private func strokes() {
    let b = out
    let strokes = ink.vertices.count
    if strokes > inkCapacity {
      inkRoom.deallocate()
      inkCapacity = strokes * 3 / 2
      inkRoom = .allocate(capacity: inkCapacity)
    }
    for (i, v) in ink.vertices.enumerated() {
      var s = SdInk()
      s.position = (v.position.x, v.position.y, v.position.z)
      s.color = (v.color.x, v.color.y, v.color.z, v.color.w)
      s.brush = (v.brush.x, v.brush.y, v.brush.z, v.brush.w)
      inkRoom[i] = s
    }
    b.pointee.ink = UnsafePointer(inkRoom)
    b.pointee.inkCount = Int32(strokes)
  }

  // MARK: Two against two

  private let pair = PairedBattle()
  private var looks = [Int32: SpeciesAppearance]()
  private var pairFailed = Set<URL>()
  private var doubles = false
  private func costume(_ slot: Int32) -> SpeciesAppearance? { doubles ? looks[slot] : event.duel.costumes[slot] }
  private func performer(_ slot: Int32) -> Encounter { doubles ? pair.effects.actor(slot) : event.performer(slot) }

  /// The same for the four of a double battle: the paired half of Renderer.draw and of Session. Nil if it can't be shown.
  func composePair(_ aspect: Float) -> Bool? {
    guard let rescue = model("rescue") else { return nil }
    doubles = true
    defer { doubles = false }
    let battle = pair.state.battle
    let arena = Encounter.Arena(trainer: -1, map: battle.origin)
    if arena == .strandArena, !strandTried { loadStrand() }

    // Who wears what.
    var species = [Int32: Int32](), wardrobe = [Int32: (name: String, actor: UInt32, model: PortModel)]()
    for fighter in pair.fighters where !fighter.live.absent {
      let slot = Int32(12000 + fighter.id), id = fighter.species, mon = fighter.live.mon
      if Duel.builtIn.contains(id), !SpeciesAppearance.isShiny(personality: mon.personality, trainerID: mon.trainerID),
        Duel.catalog?.owns(id) != true {
        looks[slot] = nil
        species[slot] = id
        wardrobe[slot] = ("rescue", UInt32(id), rescue)
        continue
      }
      guard let look = Duel.catalog?.lookup(fighter.live), !pairFailed.contains(look.directory) else { return nil }
      looks[slot] = look
      species[slot] = id
      let own = look.directory.deletingLastPathComponent().lastPathComponent == "own"
      let name = (own ? "../own/" : "dex/") + look.directory.lastPathComponent
      guard let pack = model(name) else {
        if loading { return showing }
        pairFailed.insert(look.directory)
        return nil
      }
      wardrobe[slot] = (name, pack.scene.chunks.first?.actor ?? 0, pack)
    }

    // Four share the court: the largest are held to what a lane has room for.
    var fits = [Int32: Float]()
    for (slot, id) in species {
      let i = Int(slot - 12000), body = BattleStage.body(id, looks[slot])
      let size = body.high - body.low
      let fit = min(1, 2.3 / max(size.x, size.z, 0.1), 2.7 / max(size.y, 0.1))
      fits[slot] = fit
      PairedBattle.tall[i] = body.top.y * fit
      PairedBattle.half[i] = body.half * fit
      PairEffects.front[i] = body.front * fit
      PairEffects.rate[i] = min(2.1, max(0.5, body.top.y * fit / 1.25))
    }
    var poses = [Int32: Pose]()
    for instance in pair.instances {
      let slot = Int32(12000 + instance.id)
      var pose = instance.pose
      pose.scale *= fits[slot] ?? 1
      // The game shows the chosen target by blinking it. Here it glows.
      if pair.selectedTarget == instance.id { pose.flash = max(pose.flash, 0.30 + 0.22 * sin(Float(battle.frame % 360) * .pi / 18)) }
      else if pair.page?.mode == .moves || pair.page?.mode == .target, pair.state.preview & (1 << instance.id) != 0 {
        pose.flash = max(pose.flash, 0.14 + 0.10 * sin(Float(battle.frame % 360) * .pi / 18))
      }
      poses[slot] = pose
    }
    if let grip = rescue.scene.grip { pair.stageThrow(grip, &poses) }

    var palettes = [Int32: [Mat]]()
    for (slot, wear) in wardrobe {
      guard poses[slot] != nil, let id = species[slot], let joints = wear.model.scene.rigs?[String(wear.actor)],
        !joints.isEmpty, joints.count <= 64 else { continue }
      let actor = performer(slot), look = looks[slot], grown = BattleStage.body(id, look).grown
      let bones: [Mat]?
      if wear.name == "rescue" {
        switch id {
        case 283: bones = MudkipRig.palette(joints, id, actor)
        case 280: bones = TorchicRig.palette(joints, id, actor)
        default: bones = RescueRig.palette(joints, id, actor, cheer: 0)
        }
      } else if look?.pack.usesPackRig == true || look?.pack.motion == "joints" {
        bones = wear.model.palette(joints, actor, side: actor.ally.species == id ? 1 : -1)
      } else { bones = FighterRigs.bySpecies[id]?(joints, id, actor) }
      guard let bones else { continue }
      let palette = Stature.grow(bones, grown)
      palettes[slot] = palette
      BattleStage.observe(slot, id, look, palette, size: fits[slot] ?? 1, hold: pair.effects.performer != nil)
    }

    var frame = MeadowFrame()
    // The top of the picture is left to the HP boxes, two in each corner.
    let width = CGFloat(aspect) * 1000, view = CGRect(x: 0, y: 0, width: width, height: 1000)
    let boxes = CGFloat(min(250, 20 + 140 * aspect))
    let lens = pair.camera(in: CGRect(x: 0, y: boxes, width: width, height: 955 - boxes), viewport: view)
    frame.eye = lens.eye
    frame.clip = lens.clip
    frame.light = sunView
    frame.player = V4(10, 15, Float(battle.frame) / 60, aspect)
    frame.turf = pair.effects.paint(&ink, poses, palettes, V3(lens.eye.x, lens.eye.y, lens.eye.z), quiet: false)
    // And it stands in a ring, like a target. A move that hits several shows one around each.
    let aimed = pair.page?.mode == .target || pair.page?.mode == .moves ? pair.state.preview : 0
    for i in 0..<4 where aimed & (1 << i) != 0 || pair.selectedTarget == i {
      guard let p = poses[Int32(12000 + i)] else { continue }
      let reach = max(0.34, PairedBattle.half[i] + 0.16), turn = Float(battle.frame % 90) / 90
      let tint = i % 2 == 0 ? V4(0.35, 1, 0.6, 1) : V4(1, 0.62, 0.16, 1)
      for k in 0..<2 {
        ink.spiral(V3(p.position.x, 0.06, p.position.y), axis: V3(0, 1, 0), progress: (turn + Float(k) * 0.5).truncatingRemainder(dividingBy: 1),
                   radius: reach, pitch: 0.05, tint: tint, count: 3)
      }
    }
    frame.impact = ink.impact
    func mark(_ i: Int32) -> V4 {
      guard let p = poses[12000 + i], let id = species[12000 + i], p.scale > 0.01 else { return .zero }
      let body = BattleStage.body(id, looks[12000 + i])
      let radius = min(1.3, max(0.14, 0.75 * min(body.half, max(body.front, body.back)))) * p.scale
      return V4(p.position.x, p.position.y, 1 / (radius * radius), 0.71 / (1 + 4 * max(0, p.lift)))
    }
    frame.contacts = (mark(0), mark(1), mark(2), mark(3))

    let b = out
    send(frame)
    store([court(arena, Float(battle.frame % 216000) / 60, room: battle.origin >> 8)], &b.pointee.dojo)
    store([V4.zero], &b.pointee.tide); store([V4.zero], &b.pointee.bather)
    let sea = arena == .strandArena ? ArenaSurface.environment(strand: strand, swimmer: false, scale: 1).waterLevel ?? 0 : 0
    store([V4(1, sea, 0, 0)], &b.pointee.sea)
    b.pointee.spread = 1
    b.pointee.arena = arena.flatMap { arenas.firstIndex(of: $0) }.map(Int32.init) ?? -1
    b.pointee.tick = Int32(truncatingIfNeeded: battle.frame)
    b.pointee.mode = 3
    let marks = PairedBattle.marks, near = (marks[0] + marks[2]) * 0.5, far = (marks[1] + marks[3]) * 0.5
    store([V4(near.x, near.y, far.x, far.y)], &b.pointee.foes)
    actors(poses, species, wardrobe, palettes, rescue, nil)
    strokes()
    return true
  }

  private func court(_ arena: Encounter.Arena?, _ seconds: Float, room: Int32) -> V4 {
    switch arena {
    case nil, .stoneArena: return .zero
    case .dojoArena: return V4(seconds, 0, 0, -1)
    case .turbineArena: return V4(seconds, 0, 0, -2)
    case .strandArena: return V4(seconds, 0, 0, -3)
    case .cavernArena: return V4(seconds, 0, 0, -4)
    case .onsenArena: return V4(seconds, 0, 0, -5)
    case .balanceArena: return V4(seconds, 0, 0, -6)
    case .canopyArena: return V4(seconds, 0, 0, -7)
    case .orbitArena: return V4(seconds, 0, 0, -8)
    case .rocketArena: return V4(seconds, 0, 0, -9)
    case .iceArena: return V4(seconds, 0, 0, -10)
    case .leagueArena: return V4(seconds, Float(room & 3), 0, -11)
    case .crownArena: return V4(seconds, 0, 0, -12)
    case .quayArena: return V4(seconds, 0, 0, -13)
    }
  }

  private func loadStrand() {
    strandTried = true
    let folder = root.appendingPathComponent("strandArena")
    guard let json = try? Packs.data(folder.appendingPathComponent("scene.json")),
      let scene = try? JSONDecoder().decode(PortScene.self, from: json),
      let bytes = try? Packs.data(folder.appendingPathComponent("scene.bin")) else { return }
    let patches = scene.chunks.filter { $0.actor == 0 && $0.poses == 1 }.map {
      ArenaSurface.Patch(material: $0.material, vertex: $0.vertex, stride: $0.stride, start: $0.start, count: $0.count)
    }
    strand = bytes.withUnsafeBytes { ArenaSurface.strand(patches, bytes: $0) }
  }

  private func store<T>(_ values: [V4], _ place: inout T) {
    withUnsafeMutableBytes(of: &place) { room in values.withUnsafeBytes { room.copyMemory(from: $0) } }
  }
  private func store<T>(_ m: Mat, _ place: inout T) { let c = m.columns; store([c.0, c.1, c.2, c.3], &place) }

  private func contacts(_ frame: inout MeadowFrame, _ poses: [Int32: Pose], _ species: [Int32: Int32]) {
    var spots = [V4]()
    if let capture = event.duel.capture, let ball = poses[401] { spots.append(capture.shadow(ball)) }
    for id in [event.allySlot, event.foeSlot, 8135, 410] where spots.count < 3 {
      guard let p = poses[id], p.scale > 0 else { continue }
      var radius: Float = (event.foeSlot == id && event.foe.species == 288 ? 0.57 : 0.35) * p.scale
      if let who = species[id] {
        let body = BattleStage.body(who, event.duel.costumes[id])
        radius = min(1.5, max(0.14, 0.75 * min(body.half, max(body.front, body.back)))) * p.scale
      }
      spots.append(V4(p.position.x, p.position.y, 1 / (radius * radius), 0.71 / (1 + 4 * max(0, p.lift))))
    }
    while spots.count < 3 { spots.append(.zero) }
    (frame.contacts.0, frame.contacts.1, frame.contacts.2) = (spots[0], spots[1], spots[2])
  }

  // Frame.compose and Frame.point of Renderer.swift.
  private func camera(_ poses: [Int32: Pose], _ aspect: Float) -> (clip: Mat, eye: V3) {
    if let portrait = event.capturePortrait(poses, aspect: aspect) { return point(portrait) }
    var center = V3(10, 0.61, 15)
    var theta: Float = -0.17, slope: Float = 0.46, roll: Float = 0
    var size: Float = max(1.34, 1.93 / aspect)
    let ready = V3(7.29, 1.19, 15.56)
    let readySize: Float = max(1.13, 0.94 / aspect), readyAngle: Float = 0.51
    if let intro = event.wallyIntro {
      intro.compose(aspect, false, &center, &theta, &slope, &size)
    } else if event.opponentOnly || event.sending {
      let lead = smooth(Float(event.entrance), 4, 140) * (1 - smooth(Float(event.releaseFrame), 0, 63))
      let follow = smooth(event.throwTime, 23, 54), settle = smooth(event.throwTime, 43, 85)
      let wide = V3(10.91, 0.59, 14.43)
      let rise: Float = 0.37 * sin(.pi * follow) - 0.38 * follow
      let aim = ready + (wide - ready) * lead + V3(1.66 * follow, rise, 0)
      center = aim + (center - aim) * settle
      let swell: Float = 0.49 * sin(.pi * lead) + 0.27 * sin(.pi * follow)
      let close = readySize + 0.05 * lead + swell
      size = close + (size - close) * settle
      slope = 0.10 + 0.18 * lead + 0.36 * settle
      let swing: Float = readyAngle * (1 - follow)
      theta = swing - 0.62 * lead - 0.17 * settle
    }
    event.composeBattle(poses, aspect: aspect, quiet: false, center: &center, theta: &theta, slope: &slope, roll: &roll, size: &size)
    return point(BattleLens(tick: event.tick, aspect: aspect, center: center, values: V4(theta, slope, roll, size)))
  }
  private func point(_ view: BattleLens) -> (clip: Mat, eye: V3) {
    let lens: Float = 2.58, v = view.values
    let origin = view.center + V3(sin(v.x), v.y, cos(v.x)) * (v.w * lens)
    let c = cos(v.z), s = sin(v.z)
    let clip = Mat(rows: [
      V4(c * lens / view.aspect, -s * lens / view.aspect, 0, 0), V4(s * lens, c * lens, 0, 0),
      V4(0, 0, -1.002, -0.1), V4(0, 0, -1, 0),
    ]) * look(origin, view.center)
    return (clip, origin)
  }

  private func actors(
    _ poses: [Int32: Pose], _ species: [Int32: Int32],
    _ wardrobe: [Int32: (name: String, actor: UInt32, model: PortModel)], _ palettes: [Int32: [Mat]],
    _ rescue: PortModel, _ wally: String?
  ) {
    var sample = BattleFrame()
    var falling: Float = 0
    if !doubles, battleRead(&sample) {
      let near = sample.battlers.0, owner = near.mon.personality, attack = near.stages.1
      var start = drop?.owner == owner ? drop?.start : nil
      if let old = drop, old.owner == owner, attack < old.attack, sample.battlers.1.ability == 22 { start = sample.frame }
      drop = (owner, attack, start)
      if let start, sample.frame &- start < 54 {
        let u = Float(sample.frame &- start) / 54
        falling = -10 - (1.24 - 1.48 * u) * Capture.height(near.mon.species)
      }
    }
    var count = 0
    for (slot, p) in poses.sorted(by: { $0.key < $1.key }) where count < Int(SdMaxActors) && p.scale > 0 {
      var a = SdActor()
      a.slot = slot
      var name = "rescue", model = rescue
      a.actor = UInt32(bitPattern: slot)
      if let wear = wardrobe[slot] {
        (name, a.actor, model) = wear
        a.creature = 1
      } else if slot == 8135, let wally, let pack = self.model(wally) {
        (name, model) = (wally, pack)
      } else if !rescue.scene.chunks.contains(where: { $0.actor == a.actor }) { continue }
      a.model = Int32(model.serial)
      withUnsafeMutableBytes(of: &a.path) { room in
        for (i, c) in name.utf8.prefix(39).enumerated() { room[i] = c }
      }
      (a.x, a.z, a.yaw, a.lift, a.scale, a.tilt, a.flash) = (p.position.x, p.position.y, p.yaw, p.lift, p.scale, p.tilt, p.flash)
      (a.phase, a.weight) = (p.phase, p.weight)
      a.eyes = (p.eyes.x, p.eyes.y)
      a.action = (p.action.x, p.action.y, p.action.z, p.action.w)
      if palettes[slot] == nil, let id = species[slot] { a.scale *= BattleStage.body(id, costume(slot)).grown }
      if let bones = palettes[slot] {
        a.bones = Int32(min(bones.count, Int(SdMaxBones)))
        withUnsafeMutableBytes(of: &a.palette) { room in
          bones.withUnsafeBytes { room.copyMemory(from: UnsafeRawBufferPointer(rebasing: $0.prefix(room.count))) }
        }
      }
      if !doubles, let shine = event.duel.shine(slot, ally: event.allySlot, foe: event.foeSlot) {
        a.shine = shine.clock + (shine.long ? 2048 : 0)
        a.tall = shine.tall
      }
      if !doubles, slot == event.allySlot { a.drop = falling }
      if let costume = costume(slot), let id = species[slot] {
        let actor = performer(slot), iris = costume.materials.contains(where: { $0.isIris })
        var faces = [(Float, Float, Float)](repeating: (0, 0, 0), count: 1)
        for material in costume.materials.prefix(Int(SdMaxFaces) - 1) {
          guard let tiles = material.tiles, !(iris && tiles.feature == .eyes) else { faces.append((0, 0, 0)); continue }
          if let jaw = actor.chargeMouth(id, tiles: tiles) { faces.append((1, jaw.x, jaw.y)) }
          else { let uv = actor.expression(id, tiles: tiles); faces.append((0, uv.x, uv.y)) }
        }
        a.faceCount = Int32(faces.count)
        withUnsafeMutableBytes(of: &a.faces) { room in faces.withUnsafeBytes { room.copyMemory(from: $0) } }
      }
      withUnsafeMutableBytes(of: &out.pointee.actors) { room in
        room.bindMemory(to: SdActor.self)[count] = a
      }
      count += 1
    }
    out.pointee.actorCount = Int32(count)
  }
}

nonisolated(unsafe) private var hand: Stagehand?

@_cdecl("sd_open") public func sdOpen(_ root: UnsafePointer<CChar>, _ reader: SdReadFile?) {
  portReader = reader
  let url = URL(fileURLWithPath: String(cString: root), isDirectory: true)
  EmeraldGeneration.portSession(url)
  hand = Stagehand(url)
}
/// Loads what every battle needs. May run on another thread, before the first step.
@_cdecl("sd_warm") public func sdWarm() { _ = hand?.model("rescue") }
@_cdecl("sd_close") public func sdClose() {
  hand = nil
  gameReaderSet(nil)
}
@_cdecl("sd_step") public func sdStep(_ game: UnsafePointer<GameSource>, _ aspect: Float) -> Int32 {
  gameReaderSet(game)
  return hand?.step(aspect: aspect) == true ? 1 : 0
}
@_cdecl("sd_battle") public func sdBattle() -> UnsafePointer<SdBattle>? { hand.map { UnsafePointer($0.out) } }
private let arenaNames: [UnsafeMutablePointer<CChar>?] = arenas.map { strdup($0.rawValue) }
@_cdecl("sd_arena_name") public func sdArenaName(_ i: Int32) -> UnsafePointer<CChar>? {
  arenaNames.indices.contains(Int(i)) ? arenaNames[Int(i)].map { UnsafePointer($0) } : nil
}
@_cdecl("sd_rehearse") public func sdRehearse(
  _ ally: Int32, _ foe: Int32, _ name: UnsafePointer<CChar>, _ side: Float, _ age: Int32, _ arena: Int32, _ aspect: Float
) -> Int32 {
  guard let hand else { return -1 }
  hand.rehearsing = true
  let e = hand.event
  e.rehearse(ally, foe, arena: arenas.indices.contains(Int(arena)) ? arenas[Int(arena)] : nil)
  let move = BattleBeat.Move(rawValue: String(cString: name))
  var ok = false
  for t in 0...Int(age) {
    e.tick = 400 + t
    if let move {   // 1000 + n: n ticks after the blow; 2000 + n: and it was the last one
      let after = age >= 1000
      if after, t > 210 + Int(age) % 1000 { break }
      var b = BattleBeat(move: move, side: side, knockout: age >= 2000)
      b.age = Float(t)
      if after, t >= 210 { (b.age, b.contact) = (Float(210), Float(t - 210)) }
      e.beat = b
    }
    ok = hand.compose(aspect)
  }
  return ok ? 1 : 0
}
