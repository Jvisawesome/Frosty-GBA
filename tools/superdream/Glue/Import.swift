// The player's own models: superdream's converter for GLB files, and a skeleton for those that come
// without one its animations know. See sd_models_* in superdream.h.
import Foundation
import simd

func autoreleasepool<T>(_ body: () throws -> T) rethrows -> T { try body() }

private final class Importer {
  struct Entry: Decodable {
    let key: String
    let species, national, actor, heightDm: Int
    let form: String
    let shiny: Bool
    // As in superdream's EmeraldPersonal.swift.
    var source: String? {
      if national == 386, form != "normal" {
        guard let i = ["normal", "attack", "defense", "speed"].firstIndex(of: form) else { return nil }
        return shiny ? "multiShinyForm/Deoxys_\(form.capitalized)_Form.glb" : "multiform/386-\(i).glb"
      }
      guard form == (national == 201 ? (shiny ? "o" : "f") : "normal") else { return nil }
      return (shiny ? "shiny/" : "regular/") + "\(national).glb"
    }
  }
  private struct Catalog: Decodable { let packs: [String: Entry] }
  let entries: [String: Entry]
  let home: URL
  private var names = PersonalModelNames()

  init?(root: URL, home: URL, rom: UnsafeBufferPointer<UInt8>) {
    guard let data = portRead(root.appendingPathComponent("dex/manifest.json")),
      let catalog = try? JSONDecoder().decode(Catalog.self, from: data) else { return nil }
    self.home = home
    entries = catalog.packs.filter { $0.value.source != nil }
    for e in entries.values {
      names.add(key: e.key, name: Self.name(rom, e.species) ?? String(e.national), national: e.national, form: e.form, shiny: e.shiny)
    }
  }

  private static func name(_ rom: UnsafeBufferPointer<UInt8>, _ id: Int) -> String? {
    let at = 0x3185C8 + 11 * id
    guard id > 0, at + 11 <= rom.count else { return nil }
    var text = ""
    for b in rom[at..<at + 11] {
      switch b {
      case 255: return text.isEmpty ? nil : text
      case 0xBB...0xD4: text.append(Character(UnicodeScalar(b - 0xBB + 65)))
      case 0xD5...0xEE: text.append(Character(UnicodeScalar(b - 0xD5 + 97)))
      case 0xA1...0xAA: text.append(Character(UnicodeScalar(b - 0xA1 + 48)))
      case 0xB5: text.append("♂")
      case 0xB6: text.append("♀")
      case 0, 0xAD, 0xAE, 0xB4: break
      default: return nil
      }
    }
    return text
  }

  func match(_ path: String) -> [String] { names.propose(path).filter { entries[$0] != nil } }

  /// 1: stands and breathes, 2: moves its own limbs.
  func convert(_ data: Data, _ key: String) throws -> Int32 {
    guard let entry = entries[key], let source = entry.source else { throw PersonalGLB.Failure("Unknown model slot.") }
    let fm = FileManager.default
    try fm.createDirectory(at: home, withIntermediateDirectories: true)
    let staging = home.appendingPathComponent(".new-" + key), target = home.appendingPathComponent(key)
    try? fm.removeItem(at: staging)
    try fm.createDirectory(at: staging, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: staging) }
    var row: [String: Any] = [
      "key": key, "species": entry.species, "national": entry.national, "actor": entry.actor,
      "heightDm": entry.heightDm, "form": entry.form, "shiny": entry.shiny, "source": source,
    ]
    let input = try GLB.Input(data)
    var model = PersonalGLB.Model(mesh: try input.model())
    var moving: Int32 = 2
    if try PersonalGLBRetarget.prepare(&model, entry: row) {
      row["motion"] = "species"
    } else {
      // A model that brings its own animations keeps the bones they move.
      let own = input.doc.animations?.isEmpty == false && !Clips.choose(input.doc.animations!.map { $0.name ?? "" }).isEmpty
      if own, Skeleton.adopt(&model.mesh, all: true) {
        let mesh = model.mesh, size = mesh.high - mesh.low
        let tall = min(2.65, 1.12 * pow(Float(entry.heightDm) / 4, 0.43))   // as in PersonalGLB.Model.write
        let scale = min(tall / size.y, max(2.55, tall * 1.85) / max(size.x, size.z))
        let center = SIMD3((mesh.low.x + mesh.high.x) / 2, mesh.low.y, (mesh.low.z + mesh.high.z) / 2)
        if let clips = try? Clips.sample(input, mesh.joints, center: center, scale: scale), clips.count < 24 << 20 {
          try clips.write(to: staging.appendingPathComponent(Clips.file))
        }
      } else if !Skeleton.adopt(&model.mesh) {
        Skeleton.invent(&model.mesh)
        moving = 1
      }
      row["motion"] = "joints"
    }
    try model.write(input, actor: entry.actor, height: entry.heightDm, row: &row, to: staging, motion: nil)
    let body = try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys, .withoutEscapingSlashes])
    try body.write(to: staging.appendingPathComponent("selection.json"))
    try? fm.removeItem(at: target)
    try fm.moveItem(at: staging, to: target)
    return moving
  }

  /// Lists what is there for the battles. Returns how many.
  static func list(_ home: URL) -> Int32 {
    var packs = [String: Any]()
    for key in (try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? [] where !key.hasPrefix(".") {
      guard let data = try? Data(contentsOf: home.appendingPathComponent(key + "/selection.json")),
        let row = try? JSONSerialization.jsonObject(with: data) as? [String: Any], row["key"] as? String == key else { continue }
      packs[key] = row
    }
    guard let body = try? JSONSerialization.data(withJSONObject: ["packs": packs], options: [.sortedKeys, .withoutEscapingSlashes]),
      (try? body.write(to: home.appendingPathComponent("manifest.json"), options: .atomic)) != nil else { return 0 }
    return Int32(packs.count)
  }
}

/// superdream's AppearanceMotion moves any body whose joints have names it knows.
private enum Skeleton {
  typealias V = SIMD3<Float>

  /// Renames the joints an exporter wrote and lets go of those nothing moves. False if too little is left.
  static func adopt(_ mesh: inout GLB.Mesh, all: Bool = false) -> Bool {
    let old = mesh.joints
    guard old.count > 2, mesh.parts.contains(where: \.skinned) else { return false }
    var kept = [GLB.Joint](), place = [Int](repeating: 0, count: old.count), roles = [String](), used = Set<String>()
    let high = mesh.high, low = mesh.low, middle = (high + low) / 2
    kept.append(GLB.Joint(name: "Root", parent: -1, point: V(middle.x, low.y + 0.35 * (high.y - low.y), middle.z)))
    roles.append("Root")
    // With more bones than a battle can move, the least important ones at the ends go first: fingers, hair.
    var spare = Set<Int>()
    if all, old.count > 63 {
      var load = [Float](repeating: 0, count: old.count)
      for part in mesh.parts where part.skinned {
        for v in part.vertices { for k in 0..<4 where Int(v.skin[k]) < old.count { load[Int(v.skin[k])] += Float(v.skin[k + 4]) } }
      }
      for (i, j) in old.enumerated() where role(j.name) != nil { load[i] = load[i] * 4 + 1000 }
      while old.count - spare.count > 63 {
        var busy = Set<Int>()
        for (i, j) in old.enumerated() where !spare.contains(i) { busy.insert(j.parent) }
        guard let least = old.indices.filter({ !spare.contains($0) && !busy.contains($0) }).min(by: { load[$0] < load[$1] }) else { break }
        spare.insert(least)
        if old[least].parent >= 0 { load[old[least].parent] += load[least] }
      }
    }
    func above(_ i: Int, _ role: String) -> Int {   // how many of a kind lead to this one
      var n = 0, at = i
      while at > 0 {
        if roles[at] == role { n += 1 }
        at = kept[at].parent
      }
      return n
    }
    for (i, joint) in old.enumerated() {
      let parent = joint.parent < 0 ? 0 : place[joint.parent]
      place[i] = parent
      guard var (role, side) = role(joint.name) ?? (all ? ("Joint", "-") : nil), !spare.contains(i) else { continue }
      if role == "Leg" { role = above(parent, "Thigh") > 0 ? "Knee" : "Thigh" }
      let most = ["Tail": 9, "Ear": 3, "Wing": 3, "Spine": 4, "Neck": 5][role] ?? 1
      if above(parent, role) >= most {
        guard all else { continue }
        (role, side) = ("Joint", "-")
      }
      guard kept.count < 64 else { continue }
      let sided = !["Head", "Neck", "Spine", "Jaw", "Tail", "Joint"].contains(role)
      if sided, side.isEmpty { side = joint.point.x < middle.x ? "R" : "L" }
      var name = (sided ? side : "") + role
      if role == "Tail" { name += String(above(parent, role)) }
      let base = name
      var copy = 1
      while !used.insert(name).inserted {
        copy += 1
        name = base + String(repeating: "I", count: copy)   // digits would change its rhythm
      }
      // Ears, mouths and the like keep working behind such a suffix only as a prefix.
      if copy > 1 { name = String(repeating: "I", count: copy) + base; guard used.insert(name).inserted else { continue } }
      place[i] = kept.count
      kept.append(GLB.Joint(name: name, parent: parent, point: joint.point, node: joint.node))
      roles.append(role)
    }
    let kinds = Set(roles.dropFirst())
    guard kinds.contains("Head") || kinds.contains("Spine") || kinds.contains("Neck"), kinds.count >= 2 || all else { return false }
    for p in mesh.parts.indices {
      let part = mesh.parts[p]
      guard part.skinned else {   // rigid pieces follow the head or the trunk, whichever is nearer
        mesh.parts[p] = rigid(part, kept)
        continue
      }
      var vertices = part.vertices
      for i in vertices.indices {
        var sums = [(Int, Int)]()
        let row = vertices[i].skin
        for k in 0..<4 where row[k + 4] > 0 {
          let to = Int(row[k]) < place.count ? place[Int(row[k])] : 0
          if let n = sums.firstIndex(where: { $0.0 == to }) { sums[n].1 += Int(row[k + 4]) } else { sums.append((to, Int(row[k + 4]))) }
        }
        var next = SIMD8<UInt8>(repeating: 0)
        for (k, s) in sums.enumerated() {
          next[k] = UInt8(s.0)
          next[k + 4] = UInt8(min(255, s.1))
        }
        vertices[i].skin = next
      }
      mesh.parts[p] = GLB.Part(vertices: vertices, indices: part.indices, skinned: true, texture: part.texture)
    }
    mesh.joints = kept
    return true
  }

  private static func rigid(_ part: GLB.Part, _ joints: [GLB.Joint]) -> GLB.Part {
    var mean = V.zero
    for v in part.vertices { mean += v.point / Float(max(1, part.vertices.count)) }
    var best = 0, least = Float.infinity
    for (i, j) in joints.enumerated() where i == 0 || j.name == "Head" || j.name == "Spine" {
      let d = simd_distance(j.point, mean)
      if d < least { (best, least) = (i, d) }
    }
    var vertices = part.vertices
    for i in vertices.indices { vertices[i].skin = SIMD8(UInt8(best), 0, 0, 0, 255, 0, 0, 0) }
    return GLB.Part(vertices: vertices, indices: part.indices, skinned: true, texture: part.texture)
  }

  /// A statue gets a soft spine, so it breathes, looks around and leans into its moves.
  static func invent(_ mesh: inout GLB.Mesh) {
    let low = mesh.low, size = mesh.high - mesh.low, middle = (mesh.low + mesh.high) / 2
    func at(_ h: Float) -> V { V(middle.x, low.y + h * size.y, middle.z) }
    mesh.joints = [
      GLB.Joint(name: "Root", parent: -1, point: at(0.05)),
      GLB.Joint(name: "Spine", parent: 0, point: at(0.22)),
      GLB.Joint(name: "Head", parent: 1, point: at(0.62)),
    ]
    func ease(_ a: Float, _ b: Float, _ x: Float) -> Float {
      let t = max(0, min(1, (x - a) / (b - a)))
      return t * t * (3 - 2 * t)
    }
    mesh.parts = mesh.parts.map { part in
      var vertices = part.vertices
      for i in vertices.indices {
        let h = (vertices[i].point.y - low.y) / max(1e-6, size.y)
        let head = Int((255 * 0.8 * ease(0.45, 0.9, h)).rounded())
        let spine = Int((Float(255 - head) * ease(0.08, 0.42, h)).rounded())
        vertices[i].skin = SIMD8(0, 1, 2, 0, UInt8(255 - head - spine), UInt8(spine), UInt8(head), 0)
      }
      return GLB.Part(vertices: vertices, indices: part.indices, skinned: true, texture: part.texture)
    }
  }

  /// What a joint is, from the names that common tools give, and its side.
  static func role(_ raw: String) -> (String, String)? {
    var name = raw
    for noise in ["mixamorig", "Bip001", "Bip01", "Armature", "DEF-", "ORG-"] { name = name.replacingOccurrences(of: noise, with: "") }
    var side = ""
    let parts = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    for p in parts {
      if ["l", "left"].contains(p.lowercased()) { side = "L" }
      if ["r", "right"].contains(p.lowercased()) { side = "R" }
    }
    var words = parts.filter { !["l", "r", "left", "right"].contains($0.lowercased()) }.joined()
    let letters = Array(words)
    if side.isEmpty, letters.count > 1, letters[0] == "L" || letters[0] == "R", letters[1].isUppercase {
      side = String(letters[0])
      words = String(letters.dropFirst())
    }
    var key = words.lowercased()
    for (word, s) in [("left", "L"), ("right", "R")] where key.contains(word) {
      if side.isEmpty { side = s }
      key = key.replacingOccurrences(of: word, with: "")
    }
    func has(_ list: String...) -> Bool { list.contains { key.contains($0) } }
    if has("finger", "thumb", "index", "pinky", "eye", "iris", "lid", "brow", "tongue", "teeth", "tooth", "toe", "shoulder", "clavicle", "ik", "pole", "target") { return nil }
    if has("lowerbeak", "lowerjaw", "jaw", "mouth") { return ("Jaw", "") }
    if has("beak") { return nil }
    if has("wing") { return ("Wing", side) }
    if has("tail") { return ("Tail", "") }
    if key.hasPrefix("ear") || has("feeler", "antenna") { return ("Ear", side) }
    if has("hair", "crest", "leaf", "frill", "mane", "plume", "petal") { return ("Crest", side) }
    if has("head") { return ("Head", "") }
    if has("neck") { return ("Neck", "") }
    if has("forearm", "lowerarm", "elbow") { return ("Forearm", side) }
    if has("hand", "wrist", "palm") { return ("Hand", side) }
    if has("arm") { return ("Arm", side) }
    if has("thigh", "upleg", "upperleg") { return ("Thigh", side) }
    if key == "hip" { return ("Thigh", side) }
    if has("foot", "ankle", "paw") { return ("Foot", side) }
    if has("calf", "shin", "knee", "lowerleg", "leg") { return ("Leg", side) }
    if has("hips", "pelvis", "root", "waist", "origin", "trans") { return nil }
    if has("spine", "chest", "torso", "body", "abdomen") { return ("Spine", "") }
    return nil
  }
}

nonisolated(unsafe) private var importer: Importer?

@_cdecl("sd_models_open") public func sdModelsOpen(
  _ root: UnsafePointer<CChar>, _ own: UnsafePointer<CChar>, _ rom: UnsafePointer<UInt8>?, _ size: Int32, _ reader: SdReadFile?
) -> Int32 {
  if portReader == nil { portReader = reader }
  importer = Importer(
    root: URL(fileURLWithPath: String(cString: root), isDirectory: true),
    home: URL(fileURLWithPath: String(cString: own), isDirectory: true),
    rom: UnsafeBufferPointer(start: rom, count: rom == nil ? 0 : Int(size)))
  return importer == nil ? 0 : 1
}
@_cdecl("sd_models_match") public func sdModelsMatch(
  _ path: UnsafePointer<CChar>, _ out: UnsafeMutablePointer<CChar>, _ room: Int32
) -> Int32 {
  let keys = importer?.match(String(cString: path)) ?? []
  strlcpyPort(keys.joined(separator: ","), out, room)
  return Int32(keys.count)
}
@_cdecl("sd_models_convert") public func sdModelsConvert(
  _ bytes: UnsafePointer<UInt8>, _ size: Int32, _ key: UnsafePointer<CChar>, _ why: UnsafeMutablePointer<CChar>, _ room: Int32
) -> Int32 {
  strlcpyPort("", why, room)
  guard let importer else { return 0 }
  do {
    return try importer.convert(Data(bytes: bytes, count: Int(size)), String(cString: key))
  } catch {
    strlcpyPort((error as? LocalizedError)?.errorDescription ?? "This model can't be used.", why, room)
    return 0
  }
}
@_cdecl("sd_models_close") public func sdModelsClose(_ own: UnsafePointer<CChar>) -> Int32 {
  importer = nil
  return Importer.list(URL(fileURLWithPath: String(cString: own), isDirectory: true))
}
private func strlcpyPort(_ text: String, _ out: UnsafeMutablePointer<CChar>, _ room: Int32) {
  guard room > 0 else { return }
  let bytes = Array(text.utf8.prefix(Int(room) - 1))
  for (i, b) in bytes.enumerated() { out[i] = CChar(bitPattern: b) }
  out[bytes.count] = 0
}
