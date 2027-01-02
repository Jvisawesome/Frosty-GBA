import simd
import Foundation

// The cartridge owns flags, berry timers and collision. This pass adds the
// presentation for its current object templates, including off-screen ones.
enum PropCatalog {
  private static var directory: URL { content.appendingPathComponent("props", isDirectory: true) }
  #if EMERALD_PACKAGE
  private static let packsCache = GenerationValue(loadPacks)
  private static var packs: [String: URL] { packsCache.value(at: directory) }
  #else
  private static let packs = loadPacks(directory)
  #endif
  private static func loadPacks(_ directory: URL) -> [String: URL] {
    let fm = FileManager.default
    let children =
      (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
    var result = [String: URL]()
    for child in children
    where fm.fileExists(atPath: child.appendingPathComponent("scene.json").path)
      && fm.fileExists(atPath: child.appendingPathComponent("scene.bin").path)
    {
      result[child.lastPathComponent] = child
    }
    return result
  }
  // Each stem is authored with its hanging point in props.mjs. Front and
  // back alternate, so even a tree yielding one berry reads from the path.
  #if EMERALD_PACKAGE
  private static let branchesCache = GenerationValue(loadBranches)
  private static var branches: [[Float]] { branchesCache.value(at: directory) }
  #else
  private static let branches = loadBranches(directory)
  #endif
  private static func loadBranches(_ directory: URL) -> [[Float]] {
    guard let data = try? Data(contentsOf: directory.appendingPathComponent("branches.json")),
      let points = try? JSONDecoder().decode([[Float]].self, from: data)
    else { return [] }
    return Array(points.filter { $0.count == 4 && $0.allSatisfy(\.isFinite) }.prefix(15))
  }

  // The gym reads its own turntable state. Here the ordinary cartridge
  // actor poses supply motion and visibility, including during a push.
  static func puzzleStatues(in map: Region?, poses: [Int32: Pose]) -> [V2] {
    guard let map, map.id == 0x091d else { return [] }
    return poses.compactMap { key, pose -> V2? in
      guard (1001...1064).contains(key), pose.graphic == 224,
        map.graphics?[String(key - 1000)] == 224 else { return nil }
      return pose.position
    }
  }

  // Live graphic IDs belong to regional object poses, not to the player,
  // field partners or terrain aliases. A sparse older pack may lack these.
  static func liveProp(_ actor: Int32, graphic: Int32) -> String? {
    guard (1001...1064).contains(actor) else { return nil }
    switch graphic {
    case 140: return "liner"
    case 199: return "fossil"
    case 233: return "puzzle"
    default: return nil
    }
  }

  // The authored Slateport dock leaves an open slip for event 5. It has
  // no static hull or human alias. All other ports opt in via the pack.
  static func liveBerths(_ map: Region) -> [String: Int32]? {
    if map.fieldModels == true { return map.berths }
    if map.id == 0x0909, map.graphics?["5"] == 140, map.actors["5"] == 0 { return ["5": -1] }
    return nil
  }

  static func missingProp(_ name: String?, actor: Int32, in map: Region?) -> Bool {
    guard let name, let map else { return false }
    guard map.fieldModels == true || (name == "liner" && liveBerths(map) != nil) else {
      return false
    }
    guard packs[name] != nil else { return true }
    // Mixing an old map with new models must not drop its ship silently.
    if name == "liner" {
      let local = String(actor - 1000)
      guard map.graphics?[local] == 140, let sea = liveBerths(map)?[local],
        sea == 1 || sea == -1 else { return true }
    }
    return false
  }

  private static let leagueDoor: Int32 = 9400

  static func instances(in map: Region, poses: inout [Int32: Pose]) -> [Int32: URL] {
    let packs = Self.packs
    var result = [Int32: URL]()
    if map.id == 0x1a00, poses[MirageTower.relic] != nil {
      result[MirageTower.relic] = packs["fossil"]
    }
    if map.id == Circuit.map, let switches = map.circuit?.switches {
      for i in switches.indices { result[Circuit.key(i)] = packs["dynamo-key"] }
    }
    if let species = poses[FieldBreak.partner]?.graphic, (1...411).contains(species) {
      result[FieldBreak.partner] = Duel.directory.appendingPathComponent(String(species))
    }
    if let species = poses[SurfRide.mount]?.graphic {
      result[SurfRide.mount] = Duel.directory.appendingPathComponent(String(species))
    }
    // The event occupies the inner water tile. Centre the beam over both
    // rows and keep the hull broadside when an interaction turns the event.
    // The same pose drives its scene draw and shadow.
    if let berths = liveBerths(map), let liner = packs["liner"] {
      for (local, sea) in berths {
        guard let id = Int32(local), (1...64).contains(id), sea == -1 || sea == 1,
          map.graphics?[local] == 140, var pose = poses[1000 + id], pose.graphic == 140
        else { continue }
        pose.position.y += Float(sea) * 0.5
        pose.yaw = sea > 0 ? 0 : .pi
        pose.scale = 1
        poses[1000 + id] = pose
        result[1000 + id] = liner
      }
    }
    if poses[Ferry.vessel] != nil { result[Ferry.vessel] = packs["launch"] }
    if poses[CableRide.cabin] != nil {
      result[CableRide.cabin] = packs["gondola"]
      if poses[CableRide.opposite] != nil { result[CableRide.opposite] = packs["gondola"] }
      for id in CableRide.panels where poses[id] != nil { result[id] = packs["gondola-door"] }
    }
    // The Elite Four's north doors. Beating the trainer clears the door tile
    // in the live grid, also after a save, so no flag has to be read here.
    let room = map.id >> 8
    if map.id & 255 == 16, (0...3).contains(room), regionTileSolid(map.id, 6, 2),
      let door = packs["league-door-\(room)"]
    {
      result[leagueDoor] = door
      poses[leagueDoor] = Pose(position: V2(6, 2), yaw: 0)
    }
    // Both fossils and the puzzle piece can move or disappear in a script.
    // Preserve the live sub-tile position and lift. A facing change is not
    // a turn of the object, and the default character scale does not apply.
    for (id, live) in poses where map.fieldModels == true {
      guard let graphic = live.graphic, graphic == 199 || graphic == 233,
        let name = liveProp(id, graphic: graphic), let pack = packs[name] else { continue }
      var pose = live
      pose.scale = 1
      pose.yaw = 0
      poses[id] = pose
      result[id] = pack
    }
    // Strength changes the live event coordinates while the original template
    // can remain on the starting tile. Preserve sub-tile translation and the
    // last distant pose. A fixed facing avoids spinning when its push ends.
    if let boulder = packs["boulder"] {
      for (id, live) in poses where (1001...1064).contains(id) && live.graphic == 87 {
        let x = live.position.x, z = live.position.y
        let dx = abs(x - x.rounded()), dz = abs(z - z.rounded())
        let heave = sin(Float.pi * max(dx, dz))
        poses[id] = Pose(position: live.position, graphic: 87, lift: 0.021 * heave,
                         tilt: 0.052 * heave, yaw: Float(id % 8) * 0.7853982)
        result[id] = boulder
      }
    }
    // A nil list means an older scene may already contain baked objects.
    // Zero-alias smash rocks share the ordinary save-template path. Include
    // even hidden IDs so stale actor poses disappear before visible props
    // are drawn, and keep Strength on its independent live-pose path above.
    guard var ids = map.propIDs else { return result }
    for (key, alias) in map.actors where alias == 0 && map.graphics?[key] == 86 {
      if let id = Int32(key), (1...64).contains(id), !ids.contains(id) {
        ids.append(id)
      }
    }
    guard !ids.isEmpty else { return result }
    var objects = [FieldProp](repeating: FieldProp(), count: 64)
    let count = Int(regionProps(map.id, &objects, 64))
    if let lab = LabProps.instances(in: map, objects: objects.prefix(count), poses: &poses, packs: packs) {
      return lab
    }
    for id in ids where (1...64).contains(id) {
      let key = 1000 + id
      // Each entrant briefly places the ball on stage. The script spawns
      // the live event without clearing its hidden template flag.
      if id == 13, HumanCatalog.contestHall(map.id), poses[key]?.graphic == 59 {
        poses[key]?.scale = 1
        poses[key]?.yaw = 0
        result[key] = packs["item"]
        continue
      }
      if map.id == MovingTruck.map, map.graphics?[String(id)] == 113 {
        // The required carton pack spans two unit bays, pivoted on the left
        // bay. Center the stack on the live event with a small margin.
        if var pose = poses[key], pose.graphic == 113, let pack = packs["lab-cartons"] {
          pose.scale = 0.48
          pose.yaw = 0
          pose.position.x -= pose.scale * 0.5
          poses[key] = pose
          result[key] = pack
        }
        continue
      }
      poses.removeValue(forKey: key)
    }
    for object in objects.prefix(count)
    where ids.contains(object.id)
      && (0..<map.width).contains(Int(object.x)) && (0..<map.height).contains(Int(object.z))
    {
      let position = V2(Float(object.x), Float(object.z))
      let key = 1000 + object.id
      let name: String
      switch object.graphic {
      case 59: name = "item"
      case 82: name = "sapling"
      case 86: name = "smash"
      case 60:
        BerryPlant.draw(
          object, motion: berryMotion(map.id, object), packs: packs,
          branches: branches, poses: &poses, result: &result)
        continue
      default: continue
      }
      guard let pack = packs[name] else { continue }
      let impact = poses.removeValue(forKey: FieldBreak.object(object.id))
      if let impact, impact.scale < 0.01 { continue }
      result[key] = pack
      poses[key] = impact ?? Pose(position: position, yaw: 0)
    }
    return result
  }
}
