import Foundation

// A profile pose key, local event number and graphics ID are separate.
// Never replace a doll using the ID of a different (possibly hidden) event.
enum HumanCatalog {
  static func contestHall(_ map: Int32) -> Bool {
    map & 255 == 25 && (map >> 8 == 28 || (35...39).contains(map >> 8))
  }

  private struct ObjectMap: Decodable {
    let id: Int32
    let graphics: [String: Int32]
  }
  #if EMERALD_PACKAGE
  private static let tablesCache = GenerationValue(loadTables)
  private static var tables: [Int32: [String: Int32]] { tablesCache.value(at: content) }
  #else
  private static let tables = loadTables(content)
  #endif
  private static func loadTables(_ root: URL) -> [Int32: [String: Int32]] {
    let directory = root.appendingPathComponent("regions")
    let paths =
      (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil))
      ?? []
    var maps: [Int32: [String: Int32]] = [:]
    for path in paths where path.pathExtension == "json" {
      if let data = try? Packs.data(path),
        let map = try? JSONDecoder().decode(ObjectMap.self, from: data)
      {
        maps[map.id] = map.graphics
      }
    }
    return maps
  }
  #if EMERALD_PACKAGE
  private static let availableCache = GenerationValue(loadAvailable)
  private static var available: [Int32: URL] { availableCache.value(at: content) }
  #else
  private static let available = loadAvailable(content)
  #endif
  // The original two mover costumes include a parcel and a push cycle.
  // Older base packs filled these slots with a stock person (actor 1).
  // Use the mounted creature instead unless the event owns a real costume.
  private struct Costume: Decodable {
    struct Part: Decodable { let actor: Int32 }
    let chunks: [Part]
  }
  private static func mover(_ graphic: Int32) -> Bool { graphic == 95 || graphic == 96 }

  private static func loadAvailable(_ directory: URL) -> [Int32: URL] {
    let root = directory.appendingPathComponent("humans")
    let fm = FileManager.default
    var packs: [Int32: URL] = [:]
    let children = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
    for child in children {
      if let id = Int32(child.lastPathComponent), (0..<240).contains(id),
        fm.fileExists(atPath: child.appendingPathComponent("scene.json").path),
        fm.fileExists(atPath: child.appendingPathComponent("scene.bin").path)
      {
        if mover(id) {
          guard let data = try? Packs.data(child.appendingPathComponent("scene.json")),
            let costume = try? JSONDecoder().decode(Costume.self, from: data),
            costume.chunks.contains(where: { $0.actor == 400 + id })
          else { continue }
        }
        packs[id] = child
      }
    }
    return packs
  }
  // Match the original field graphic to the cartridge's internal species,
  // not the national index. The doll graphics use the same model in miniature.
  private static let species: [Int32: Int32] = [
    95: 365, 96: 365,
    142: 172, 143: 25, 154: 277, 155: 280, 156: 283, 162: 315, 163: 358,
    187: 407, 188: 408,
    200: 401, 201: 402, 202: 403, 203: 315, 208: 288, 209: 25, 210: 184,
    220: 286, 225: 393, 226: 362, 228: 185, 229: 151, 232: 410, 237: 249, 238: 250,
  ]
  // Reception, laboratory and nursing uniforms already in the field cast.
  private static let uniforms: [Int32: Int32] = [28: 24, 115: 46, 227: 58]

  // BPEE selects field graphics from the Contest trainer records (+21),
  // audience script and Tower facility classes. Reuse a mounted costume
  // only for these events. Keep the live ID on the pose for motion.
  private static func guest(_ actor: Int32, map: Int32, graphic: Int32) -> Int32? {
    // These special entrances use the live event graphics. A mounted
    // costume for that graphic always takes priority in url(for:map:live:).
    switch (Int(map), actor, graphic) {
    case (BattleTowerRoom, 1001, 70): return 47  // Salon Maiden
    case (BattleDomeRoom, 1015, 71): return 69  // Dome Ace
    case (BattleArenaRoom, 1007, 72): return 52  // Arena Tycoon
    case (BattlePalaceRoom, 1002, 73): return 21  // Palace Maven
    case (BattleFactoryRoom, 1002, 74): return 46  // Factory Head
    case (PikeRoom, 1001, 75): return 26  // Pike Queen
    default: break
    }
    if HumanCatalog.contestHall(map) {
      guard (1003...1012).contains(actor) || actor == 1014 else { return nil }
    } else if map == FallarborRing {
      guard actor == 1003 else { return nil }
    } else if map == SlateportTentRoom || map == 0x211a || map == 0x181a {
      guard actor == 1002 else { return nil }
    } else if map == BattleTowerRoom {
      guard actor == 1001 else { return nil }
    } else if map == 0x101a {
      guard actor == 1004 else { return nil }
    } else if map == 0x111a {
      guard actor == 1001 || actor == 1004 || actor == 1006 else { return nil }
    } else if map == 0x151a {
      guard actor == 1015 else { return nil }
    } else if map == 0x1e1a {
      guard actor == 1007 else { return nil }
    } else {
      guard map == 0x0f1a, (1002...1009).contains(actor) || (actor == 1001 && graphic == 85)
      else { return nil }
    }
    switch graphic {
    case 10: return 8  // girl
    case 11: return 7  // little boy
    case 14, 32: return 47  // older girl, picnicker
    case 17: return 19  // heavyset man
    case 27: return 49  // cook, white cap and uniform
    case 30: return 22  // elderly woman
    case 31, 51: return 35  // camper, runner in shorts
    case 33, 66: return 65  // adult men
    case 34: return 20  // woman
    case 37: return 38  // young psychic
    case 39: return 25  // collector
    case 40: return 16  // hex maniac
    case 45: return 26  // beauty
    case 48: return 116  // gentleman in a suit
    case 53: return 12  // tubers on land
    case 54: return 9
    case 56: return 1  // seated cyclists
    case 57: return 90
    case 85: return 24  // receptionist or Tower attendant
    case 216, 235: return 0  // link trainers, including Ruby/Sapphire
    case 217, 236: return 89
    default: return nil
    }
  }

  static func usesFieldModel(_ actor: Int32, graphic: Int32) -> Bool {
    (1001...1064).contains(actor) && (species[graphic] != nil || uniforms[graphic] != nil)
  }

  static func fieldModel(_ graphic: Int32) -> (directory: URL, scale: Float)? {
    let outfits = available
    if let exact = outfits[graphic] { return (exact, 1) }
    if let role = uniforms[graphic] { return outfits[role].map { ($0, 1) } }
    guard let id = species[graphic], let look = Duel.catalog?.lookup(id) else { return nil }
    // Use the actual mounted geometry bounds. A broad wing or tail must
    // still leave room for another event one tile away.
    if mover(graphic) { return (look.directory, 0.94 * look.pack.pairScale) }
    let size: Float = graphic < 200 && graphic != 187 && graphic != 188 ? 0.38 : 0.70
    return (look.directory, size * look.pack.pairScale)
  }

  static func url(for actor: Int32, map: Int32, live: Int32? = nil) -> URL? {
    let available = Self.available
    if let live, (0..<240).contains(live) {
      // RIVALS have their own field graphics IDs. Share the normal costume
      // only when no rival-specific pack exists. Bikes use separate poses.
      switch live {
      case 100: return available[live] ?? available[0]
      case 101: return available[live] ?? available[1]
      case 102: return available[live] ?? available[63]
      case 103: return available[live] ?? available[2]
      case 104: return available[live] ?? available[3]
      case 105: return available[live] ?? available[89]
      case 106: return available[live] ?? available[90]
      case 107: return available[live] ?? available[91]
      case 108: return available[live] ?? available[92]
      case 109: return available[live] ?? available[93]
      default:
        if usesFieldModel(actor, graphic: live) { return fieldModel(live)?.directory }
        return available[live] ?? guest(actor, map: map, graphic: live).flatMap { available[$0] }
      }
    }
    if actor == 255 { return available[0] }
    if map == 0x900 {
      // The original town predates region packs. Keep its variable rival,
      // trucks, and other unsupported graphics on their original meshes.
      switch actor {
      case 1: return available[6]
      case 2: return available[17]
      case 3: return available[9]
      case 4: return available[215]
      case 8: return available[64]
      default: return nil
      }
    }
    if map == 0x1000 {
      switch actor {
      case 8: return available[64]
      case 3: return available[9]
      case 1: return available[35]
      default: break
      }
    }
    guard actor >= 1000, let graphic = tables[map]?[String(actor - 1000)] else { return nil }
    if mover(graphic) { return fieldModel(graphic)?.directory }
    return available[graphic]
  }
}

extension HumanCatalog {
  private static func events(_ port: GameReadPort) -> (save: UInt32, header: UInt32, count: UInt32)? {
    guard port.advanced, port.crc32 == 0x1f1c_08fb else { return nil }
    let save = port.word(0x0300_5d8c)
    let header = port.word(0x0203_731c)
    guard save & 3 == 0, (0x0200_0000...0x0203_e000).contains(save),
      header & 3 == 0, (0x0800_0000...0x08ff_fff4).contains(header)
    else { return nil }
    let count = port.byte(header)
    return (1...64).contains(count) ? (save, header, count) : nil
  }

  private static func outfit(
    _ port: GameReadPort, _ save: UInt32, _ object: UInt32, _ outfits: [Int32: URL]
  ) -> URL? {
    let flag = port.half(object + 20)
    guard flag == 0 || (flag < 0x900 && port.byte(save + 0x1270 + flag / 8) & (1 << (flag % 8)) == 0)
    else { return nil }
    let graphic = Int32(port.byte(object + 1))
    if mover(graphic) { return fieldModel(graphic)?.directory }
    return outfits[graphic]
  }

  // The ROM header changes before the live objects. Save templates can
  // still describe the previous room while the new one is loading.
  static func arrivals() -> [URL] {
    guard let port = gameReadFrame()?.pointee, let (save, header, count) = events(port) else { return [] }
    let objects = port.word(header + 4)
    guard objects & 3 == 0, objects >= 0x0800_0000, objects <= 0x0900_0000 - count * 24 else { return [] }
    let outfits = available
    var result = [URL]()
    for i in 0..<count {
      if let url = outfit(port, save, objects + i * 24, outfits), !result.contains(url) {
        result.append(url)
      }
    }
    return result
  }

  // Read only the live event templates just beyond the object window.
  // These are hints for texture loading. Only actual poses can draw.
  static func approaching(
    _ map: Int32, at player: SIMD2<Int32>, heading: SIMD2<Int32>, skip: (URL) -> Bool
  ) -> URL? {
    guard let port = gameReadFrame()?.pointee, regionMap() == map,
      port.word(0x0300_22c4) == 0x0808_5e5d, let (save, _, count) = events(port)
    else { return nil }
    var nearest: URL?
    var limit: Int32 = 6
    let outfits = available
    for i in 0..<count {
      let object = save + 0xc70 + i * 24
      let x = Int32(Int16(truncatingIfNeeded: port.half(object + 4))) - player.x
      let z = Int32(Int16(truncatingIfNeeded: port.half(object + 6))) - player.y
      // Same asymmetric margins as townActors. Limit work to the five
      // tiles beyond them and ignore hidden events or dynamic costumes.
      let distance = max(x - 10, -9 - x, z - 9, -7 - z)
      guard distance > 0, distance < limit, x * heading.x + z * heading.y > 0 else { continue }
      guard let url = outfit(port, save, object, outfits), !skip(url) else { continue }
      (nearest, limit) = (url, distance)
    }
    return nearest
  }
}
