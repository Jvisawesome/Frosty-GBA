import Foundation

extension BattleBattler {
  // Transform changes the model only when the cartridge swaps its
  // graphic. Team identity, status card and caught name still use mon.
  var displayedSpecies: Int32 { copiedSpecies > 0 ? copiedSpecies : mon.species }
}

// One dex catalog per installed bundle. Duel.sample can resolve both live mons
// before taking the frame. Keep the rescue rigs only for their regular defaults.
// Cache TownAssets (including failures) by directory, never species or actor.
// Only scene.bin may be shared by geometry. Bind the rig by pack.actor and the
// pose by battler, so e.g. Deoxys never addresses the pitcher's slot 410.
struct SpeciesAppearance {
  private static let forecast = ["normal", "sun", "rain", "hail"]
  private static let deoxys = ["normal", "attack", "defense", "speed"]

  struct Pack: Decodable, Equatable {
    let key, form, source, geometry: String
    let species, national: Int32
    let actor: UInt32
    let shiny: Bool
    let heightDm, joints: Int
    var motion: String?  // of a model the player imported: "joints" or "species"
    let baseGeometry: String?  // mesh identity of the base for derived costumes
    fileprivate var bounds: [[Float]]?

    // Read the installed mesh, including alternate forms. The Pokédex
    // length in decimetres is a poor guide for coils and folded wings.
    var standingHeight: Float {
      guard let bounds, bounds.count == 2, bounds[1].count == 3 else { return 0 }
      return bounds[1][1] * Stature.of(species)
    }

    // Each member of a pair has one stance lane, even when a broad leaf or
    // spread wings dwarf the body. Use bind extents before the animated pose.
    var pairScale: Float {
      guard let bounds, bounds.count == 2, bounds.allSatisfy({ $0.count == 3 }) else { return 1 }
      let diameter = max(bounds[1][0] - bounds[0][0], bounds[1][2] - bounds[0][2])
      return min(1, 1.63 / max(0.1, diameter), 1.56 / max(0.1, bounds[1][1]))
    }

    // Reject a mislabeled export even if its folder has the requested key.
    // The two numbered Unown files each depict exactly one different glyph.
    var usesPackRig: Bool {
      source == "appearance-v4/\(species)"
    }

    fileprivate var matchesSource: Bool {
      if usesPackRig { return (6...64).contains(joints) }
      if national == 201 && form != (shiny ? "o" : "f") { return false }
      if national == 386 && form != "normal" {
        guard let i = deoxys.firstIndex(of: form) else { return false }
        return source == (shiny ? "multiShinyForm/Deoxys_\(form.capitalized)_Form.glb"
          : "multiform/386-\(i).glb")
      }
      return source == (shiny ? "shiny/" : "regular/") + "\(national).glb"
    }
  }

  let pack: Pack
  let directory: URL
  let materials: [Material]

  // scene.chunks[].tex is local and one-based. Zero uses vertex colors.
  func material(for texture: Int) -> Material? {
    guard texture > 0, texture <= materials.count else { return nil }
    return materials[texture - 1]
  }

  static func isShiny(personality: UInt32, trainerID: UInt32) -> Bool {
    let value = personality ^ trainerID
    return ((value & 0xffff) ^ (value >> 16)) < 8
  }

  // Owned by the game thread. Only the first hit per key reads pack metadata.
  final class Catalog {
    private struct Index: Decodable {
      let version: Int
      let nationalToInternal, internalToNational: [Int32?]
      let unownForms: String
      var packs: [String: Pack]
      var templates: [String: Pack]?

      var valid: Bool {
        guard version == 1, unownForms == "abcdefghijklmnopqrstuvwxyz!?",
          nationalToInternal.count == 387, internalToNational.count == 440,
          nationalToInternal[0] == nil else { return false }
        for (id, n) in internalToNational.enumerated() {
          switch id {
          case 0, 252...276, 412: guard n == nil else { return false }
          case 413...439: guard n == 201 else { return false }
          default:
            guard let n, (1...386).contains(n), nationalToInternal[Int(n)] == Int32(id),
              id > 251 || n == Int32(id) else { return false }
          }
        }
        return true
      }
    }

    private let directory: URL
    // The player's own models live beside the pack, so that they outlast it.
    private let home: URL
    private var own = Set<String>()
    private struct Imports: Decodable { let packs: [String: Pack] }
    func owns(_ id: Int32) -> Bool { own.contains(String(id)) }
    private let index: Index
    private let letters: [String]
    // A missing file also stays unavailable for the lifetime of this bundle.
    private var loaded = [String: SpeciesAppearance?]()

    convenience init?(directory: URL) {
      guard let data = try? Packs.data(directory.appendingPathComponent("manifest.json"))
      else { return nil }
      self.init(directory: directory, manifest: data)
    }

    init?(directory: URL, manifest: Data) {
      guard var index = try? JSONDecoder().decode(Index.self, from: manifest), index.valid
      else { return nil }
      home = directory.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("own")
      if let list = portRead(home.appendingPathComponent("manifest.json")),
        let imports = try? JSONDecoder().decode(Imports.self, from: list) {
        for (key, pack) in imports.packs {
          guard let original = index.packs[key], original.species == pack.species, original.form == pack.form,
            original.shiny == pack.shiny, pack.motion != nil else { continue }
          if original.usesPackRig { index.templates = (index.templates ?? [:]).merging([key: original]) { a, _ in a } }
          index.packs[key] = pack
          own.insert(key)
        }
      }
      self.directory = directory
      self.index = index
      letters = index.unownForms.map(String.init)
    }

    // Display IDs override personality, which in turn overrides an explicit
    // letter. Missing personality is distinct from zero (A).
    func unownForm(_ id: Int32, personality: UInt32?, form: String? = nil) -> String? {
      if (413...439).contains(id) { return letters[Int(id - 412)] }
      guard id == 201 else { return nil }
      guard let p = personality else {
        guard let form, letters.contains(form) else { return nil }
        return form
      }
      let bits = ((p >> 18) & 192) | ((p >> 12) & 48) | ((p >> 6) & 12) | (p & 3)
      return letters[Int(bits % 28)]
    }

    // Only a live battler owns a display form. Never infer it from a
    // party slot, the move being used or the type currently taking damage.
    func lookup(_ live: BattleBattler) -> SpeciesAppearance? {
      if live.copiedSpecies > 0 {
        var body = live.mon
        body.species = live.copiedSpecies
        return lookup(body)
      }
      guard live.mon.species == 385 && live.visualForm != 0 else {
        return lookup(live.mon, weather: Int(live.visualForm))
      }
      let value = Int(live.visualForm)
      guard live.mon.national == 351, forecast.indices.contains(value), let base = lookup(live.mon),
        base.pack.species == 385 else { return nil }
      // Original roster costumes are indexed, including both shiny states.
      // Keep the external Forecast contract exclusive to the supplied mesh.
      if base.pack.usesPackRig { return lookup(live.mon, weather: value) }
      guard base.pack.key == "385" else { return nil }
      // Legacy costumes live separately and must match their regular bind.
      let label = forecast[value], key = "385-" + label
      let forecastKey = "forecast/" + label
      if let hit = loaded[forecastKey] { return hit }
      var hit: SpeciesAppearance?
      defer { loaded.updateValue(hit, forKey: forecastKey) }
      let dir = directory.deletingLastPathComponent().appendingPathComponent(forecastKey)
      guard FileManager.default.fileExists(atPath: dir.path) else {
        // An optional overlay may ship just the regular weather model.
        // A missing private weather costume inherits the matching public
        // one. Do not hide a corrupt installed costume under a fallback.
        hit = lookup(live.mon, weather: value)
        return hit
      }
      guard let data = try? Packs.data(dir.appendingPathComponent("manifest.json")),
        let pack = try? JSONDecoder().decode(Pack.self, from: data), pack.key == key,
        pack.species == 385, pack.actor == 385, pack.national == 351, !pack.shiny,
        pack.form == label, pack.source == base.pack.source + "+BPEE/" + String(value),
        pack.joints == base.pack.joints, pack.baseGeometry == base.pack.geometry,
        pack.geometry != base.pack.geometry else { return nil }
      hit = SpeciesAppearance(pack: pack, directory: dir)
      return hit
    }

    // Use f.battlers.i.mon, including its original trainer, even during switches.
    func lookup(_ mon: BattleMon, weather: Int? = nil, form: String? = nil) -> SpeciesAppearance? {
      let shiny = SpeciesAppearance.isShiny(personality: mon.personality, trainerID: mon.trainerID)
      return lookup(mon.species, personality: mon.personality, weather: weather, shiny: shiny, form: form)
    }

    // dexIds.lookup. The weather argument is the Castform *form index* (0...3).
    // Omission means normal. Stay on cartridge video while that state is unknown.
    func lookup(_ id: Int32, personality: UInt32? = nil, weather: Int? = nil,
                shiny: Bool = false, form: String? = nil) -> SpeciesAppearance? {
      guard index.internalToNational.indices.contains(Int(id)),
        let n = index.internalToNational[Int(id)], let species = index.nationalToInternal[Int(n)]
      else { return nil }
      let standard = n == 386 ? "speed" : "normal"
      let selected: String
      switch n {
      case 201:
        if let letter = unownForm(id, personality: personality, form: form) {
          selected = letter
        } else {
          // A numeric roster preview has its own unlettered dial. Never
          // substitute it for an invalid request or a missing live glyph.
          guard id == 201, personality == nil, form == nil,
            index.packs["201"]?.usesPackRig == true else { return nil }
          selected = standard
        }
      case 351:
        let value = weather ?? 0
        guard forecast.indices.contains(value),
          value == 0 || (index.templates?["385"] ?? index.packs["385"])?.usesPackRig == true,
          form == nil || form == forecast[value] else { return nil }
        selected = forecast[value]
      case 386:
        selected = form ?? standard
        guard deoxys.contains(selected) else { return nil }
      default:
        guard form == nil || form == standard else { return nil }
        selected = standard
      }
      // Keep the glyph in Pack.form. NativeArchive forbids ! and ? in paths.
      let tag = selected == "!" ? "exclamation" : selected == "?" ? "question" : selected
      let plain = String(species) + (selected == standard ? "" : "-" + tag)
      // Without a shiny of their own, imported models keep their usual colours.
      let borrowed = shiny && own.contains(plain) && !own.contains(plain + "-shiny")
      let key = plain + (shiny && !borrowed ? "-shiny" : "")
      if let hit = loaded[key] { return hit }
      guard let pack = index.packs[key], pack.key == key, pack.species == species,
        pack.national == n, pack.form == selected, pack.shiny == (shiny && !borrowed), pack.matchesSource,
        pack.actor == ((277..<400).contains(species) ? UInt32(species) : 256)
      else { return nil }
      // A derived v4 pack must belong to this exact installed base. Keep
      // private file checks separate, including the two supplied glyphs.
      if n == 351 && selected != standard && !pack.usesPackRig { return nil }
      if pack.usesPackRig && (shiny || selected != standard) {
        let root = String(species)
        guard let base = index.templates?[root] ?? index.packs[root], base.usesPackRig,
          base.key == String(species), base.species == species, base.national == n,
          !base.shiny, base.form == standard, base.actor == pack.actor,
          base.joints == pack.joints, base.geometry == pack.baseGeometry,
          pack.geometry != base.geometry else { return nil }
      }
      let hit = SpeciesAppearance(pack: pack, directory: (own.contains(key) ? home : directory).appendingPathComponent(key))
      loaded.updateValue(hit, forKey: key)
      return hit
    }
  }

  struct Atlas: Decodable {
    let file: String
    let source: Int  // GLB image index, independent of the packed texture slot
    let name: String?
    let materials: [String]
    let width, height: Int
  }

  struct Material {
    let texture: Int
    let url: URL
    let atlas: Atlas
    let tiles: Tiles?
    // Separate iris decals require lid/iris rig coordination on a blink.
    var isIris: Bool { atlas.name?.contains("_Iris") == true || atlas.materials.contains("LIris") }
  }

  private struct Detail: Decodable { let atlases: [Atlas] }
  private struct Scene: Decodable {
    struct Chunk: Decodable { let actor: UInt32, tex: Int }
    let textures, bytes: Int
    let chunks: [Chunk]
  }

  init?(pack: Pack, directory: URL) {
    let decoder = JSONDecoder(), files = FileManager.default
    let binary = directory.appendingPathComponent("scene.bin")
    // Bounds live in the catalog alone. Compare all shared identity fields.
    var identity = pack
    identity.bounds = nil
    guard let data = try? Packs.data(directory.appendingPathComponent("manifest.json")),
      (try? decoder.decode(Pack.self, from: data)) == identity,
      let detail = try? decoder.decode(Detail.self, from: data),
      let draw = try? Packs.data(directory.appendingPathComponent("scene.json")),
      let scene = try? decoder.decode(Scene.self, from: draw),
      scene.textures == detail.atlases.count + 1, !scene.chunks.isEmpty,
      scene.chunks.allSatisfy({ $0.actor == pack.actor && (0..<scene.textures).contains($0.tex) }),
      scene.bytes > 0,  // The phone's packs are smaller. Whoever loads one checks what comes out.
      let size = try? binary.resourceValues(forKeys: [.fileSizeKey]).fileSize, (1...scene.bytes).contains(size)
    else { return nil }
    var bindings = [Material]()
    for (i, atlas) in detail.atlases.enumerated() {
      let url = directory.appendingPathComponent(atlas.file)
      guard atlas.file == "t\(i + 1).png", atlas.width > 0, atlas.height > 0,
        atlas.source >= 0, files.isReadableFile(atPath: url.path) else { return nil }
      bindings.append(Material(texture: i + 1, url: url, atlas: atlas,
                               tiles: Tiles.layout(pack, atlas)))
    }
    self.pack = pack
    self.directory = directory
    materials = bindings
  }
}

extension SpeciesAppearance {
  // Row-major cells in the packed PNG. Offset the original UVs, including
  // negative and split pairs across U=1. Never clamp, flip or rescale them.
  // A separate UV delta keeps expression independent of skinning.
  struct Tiles {
    enum Feature { case eyes, mouth }
    enum Expression { case rest, focus, narrow, closed, happy, worried, wince, open }
    let feature: Feature
    let columns, rows, rest: Int
    let originU: Float  // First logical column starts at -1/4 for split eye pairs.
    let frames: [Expression: Int]

    func offset(for expression: Expression) -> SIMD2<Float> {
      guard let cell = frames[expression] else { return .zero }
      return SIMD2(Float(cell % columns - rest % columns) / Float(columns),
                   Float(cell / columns - rest / columns) / Float(rows))
    }

    private init(_ feature: Feature, _ columns: Int, _ rows: Int, rest: Int, originU: Float = 0,
                 _ frames: [Expression: Int]) {
      self.feature = feature
      self.columns = columns
      self.rows = rows
      self.rest = rest
      self.originU = originU
      self.frames = frames
    }

    // Standard paired-eye sheets have seven expressions. Cell 7 is often
    // solid red. Mouth sheets have a different order and additional blanks.
    private static let eyes = Tiles(.eyes, 2, 4, rest: 0, [
      .focus: 1, .narrow: 2, .happy: 3, .closed: 4, .worried: 5, .wince: 6,
    ])
    private static let flippedEyes = Tiles(.eyes, 2, 4, rest: 6, [
      .focus: 7, .narrow: 4, .happy: 5, .closed: 2, .worried: 3, .wince: 0,
    ])

    fileprivate static func layout(_ pack: Pack, _ atlas: Atlas) -> Tiles? {
      guard atlas.materials.count == 1, atlas.height % 4 == 0, atlas.width % 2 == 0
      else { return nil }
      let material = atlas.materials[0], name = atlas.name ?? ""
      if pack.usesPackRig { return material == "eyes" ? eyes : nil }
      // Use the image name even when the exporter calls the material "Material #...".
      // Defense Deoxys has its eye pair in t2, the other forms in t3.
      if name.hasPrefix(String(format: "pm%04d_", pack.national)) {
        let stem = name.hasSuffix(".png") ? String(name.dropLast(4)) : name
        if pack.national == 386 && ["_Eye1", "_Eye_col", "_Eye_col_rare"].contains(where: stem.hasSuffix) {
          // Only the Speed sheets are repainted with every expression.
          if pack.form == "speed" {
            return Tiles(.eyes, 2, 4, rest: 0, [.focus: 1, .narrow: 2, .happy: 3, .closed: 4, .worried: 5, .wince: 6])
          }
          return Tiles(.eyes, 2, 4, rest: 0, [.narrow: 2, .closed: 4])
        }
        if stem.hasSuffix("_Mouth1") { return Tiles(.mouth, 2, 4, rest: 0, [.open: 1]) }
        // Kakuna's Eye1 is a single untiled texture.
        if pack.national != 14 && ["_Eye1", "_EyeA1", "_EyeB1"].contains(where: stem.hasSuffix) {
          // These islands reach or cross the column boundary. The last row
          // would sample the red spare cell, especially under mip filtering.
          if [21, 22, 44, 45, 52, 53, 56, 58, 72, 73].contains(pack.national) {
            return Tiles(.eyes, 2, 4, rest: 0, eyes.frames.filter { $0.key != .wince })
          }
          return eyes
        }
      }
      // Other layouts are specific to these exports. In particular the
      // shiny Bulbasaur has a different atlas order and a separate iris.

      // The original and double-resolution face sheets use the same four rows.
      if pack.national == 25 && (atlas.width == 128 || atlas.width == 256)
        && atlas.height == 2 * atlas.width
      {
        if name == "Image_1" && material == "material" {
          return Tiles(.eyes, 1, 4, rest: 0, [.focus: 1, .narrow: 1, .closed: 2])
        }
        if name == "Image_2" && material == "Mouth" {
          return Tiles(.mouth, 1, 4, rest: 0, [.open: 2])
        }
      }
      guard !pack.shiny, pack.form == "normal" else { return nil }
      switch (pack.national, material) {
      case (6, "Material_12"):
        return eyes
      case (40, "material"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 6, .narrow: 6, .closed: 5, .happy: 7, .worried: 1, .wince: 0])
      case (40, "mouth"):
        return Tiles(.mouth, 4, 2, rest: 4, [.open: 6])
      case (60, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 6, .closed: 5, .happy: 7, .worried: 1, .wince: 0])
      case (60, "mouth_mat"):
        return Tiles(.mouth, 4, 2, rest: 4, [.open: 1])
      case (83, "material"):
        return flippedEyes
      case (89, "Eye"):
        return Tiles(.eyes, 1, 4, rest: 0, [.narrow: 1, .closed: 2])
      case (90, "Eye_mat_002"):
        return flippedEyes
      case (91, "assets_textures_pm0091_00_Eye1-material-material"):
        return flippedEyes
      case (91, "assets_textures_pm0091_00_Mouth1-material-material"):
        return Tiles(.mouth, 2, 4, rest: 4, [.open: 2])
      case (96, "Eye_mat_003"):
        return flippedEyes
      case (98, "Eye_mat"):
        return flippedEyes
      case (99, "Eye01_mat_001"):
        return Tiles(.eyes, 2, 4, rest: 6, originU: -0.25, flippedEyes.frames)
      case (102, "AEye_mat"), (102, "BEye_mat"), (102, "CEye_mat"):
        return Tiles(.eyes, 2, 4, rest: 6, [.narrow: 4, .closed: 2])
      case (106, "Eye_mat"):
        return flippedEyes
      case (108, "Eye_mat_001"):
        return flippedEyes
      case (113, "Eye_mat"):
        return flippedEyes
      case (113, "Mouth_mat"):
        return Tiles(.mouth, 2, 4, rest: 6, [.open: 4])
      case (117, "Eye_mat"):
        return flippedEyes
      case (119, "Eye_mat"):
        return Tiles(.eyes, 2, 4, rest: 6, originU: -0.25, flippedEyes.frames)
      case (134, "material"):
        return Tiles(.eyes, 1, 4, rest: 3, [.focus: 2, .narrow: 2, .closed: 1])
      case (134, "Mouth"):
        return Tiles(.mouth, 1, 4, rest: 3, [.open: 1])
      case (135, "material"):
        return Tiles(.eyes, 1, 4, rest: 3, [.focus: 2, .narrow: 2, .closed: 1])
      case (164, "Eye_004-material"):
        return flippedEyes
      case (165, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 6, .narrow: 1, .closed: 5, .happy: 7, .worried: 1, .wince: 0])
      case (165, "mouth_mat"):
        return Tiles(.mouth, 4, 2, rest: 4, [.open: 6])
      case (166, "mouth_mat"):
        return Tiles(.mouth, 4, 2, rest: 4, [.open: 1])
      case (174, "Eye_001-material"):
        return flippedEyes
      case (174, "Mouth_001-material"):
        return Tiles(.mouth, 2, 4, rest: 6, [.open: 2])
      case (185, "pm0185_00_Eye_tga"):
        return Tiles(.eyes, 2, 1, rest: 0, [.closed: 1])
      case (190, "EipamEyeDh"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 0, .narrow: 5, .closed: 6, .happy: 1, .worried: 2, .wince: 7])
      case (192, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 6, .closed: 5, .happy: 7, .worried: 1, .wince: 0])
      case (192, "mouth_mat"):
        return Tiles(.mouth, 4, 2, rest: 4, [.open: 0])
      case (202, "mouth_mat"):
        return Tiles(.mouth, 4, 2, rest: 4, [.open: 1])
      case (204, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 1, .narrow: 1, .closed: 5, .wince: 0, .happy: 7, .worried: 6])
      case (205, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 6, .narrow: 6, .closed: 5, .wince: 0, .happy: 7, .worried: 1])
      case (207, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 6, .narrow: 1, .closed: 5, .wince: 0, .happy: 7, .worried: 1])
      case (209, "pm0209_00_Eye_tga"):
        return Tiles(.eyes, 2, 1, rest: 0, [.closed: 1])
      case (210, "Eye"):
        return Tiles(.eyes, 1, 4, rest: 0, [.focus: 1, .narrow: 1, .closed: 2])
      case (216, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 6, .narrow: 6, .closed: 5, .wince: 0, .happy: 7, .worried: 1])
      case (222, "Eye_mat_001-material"):
        return flippedEyes
      case (223, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 6, .narrow: 1, .closed: 5, .happy: 7, .worried: 1, .wince: 0])
      case (224, "OkutankEyeDh"):
        return Tiles(.eyes, 2, 4, rest: 6, [.focus: 7, .narrow: 4, .closed: 2, .happy: 0, .worried: 3, .wince: 5])
      case (228, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 6, .narrow: 1, .closed: 5, .happy: 7, .worried: 1, .wince: 0])
      case (250, "Material_50"):
        return Tiles(.eyes, 2, 4, rest: 6, [.narrow: 4, .closed: 2])
      case (298, "RuririEyeDh"):
        return flippedEyes
      case (298, "RuririMouthDh"):
        return Tiles(.mouth, 1, 4, rest: 3, [.open: 2])
      case (313, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 1, .narrow: 1, .closed: 5, .happy: 7, .wince: 0])
      case (313, "mouth_mat"):
        return Tiles(.mouth, 4, 2, rest: 4, [.open: 1])
      case (314, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 6, .narrow: 1, .closed: 5, .happy: 7, .wince: 0])
      case (314, "mouth_mat"):
        return Tiles(.mouth, 4, 2, rest: 4, [.open: 1])
      case (331, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 6, .narrow: 1, .closed: 5, .happy: 7, .worried: 1, .wince: 0])
      case (331, "mouth_mat"):
        return Tiles(.mouth, 4, 2, rest: 4, [.open: 1])
      case (345, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 6, .narrow: 2, .closed: 5, .happy: 7, .worried: 1, .wince: 0])
      case (346, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 6, .narrow: 1, .closed: 5, .happy: 7, .worried: 1, .wince: 0])
      case (348, "material"):
        return Tiles(.eyes, 1, 4, rest: 3, [.focus: 2, .narrow: 2, .closed: 1, .wince: 0])
      case (360, "Eye"):
        return Tiles(.eyes, 2, 4, rest: 6, [.focus: 7, .worried: 3])
      case (374, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.closed: 5, .happy: 7])
    case (373, "BohmanderEyeDh"):
      return Tiles(.eyes, 1, 4, rest: 3, [.focus: 2, .narrow: 2, .closed: 1, .wince: 0, .happy: 0])
      case (1, "001Eye1"):
        return Tiles(.eyes, 2, 4, rest: 0, originU: -0.25, eyes.frames)
      case (118, "Eye_mat_001"):
        return Tiles(.eyes, 2, 4, rest: 6, [.focus: 7, .narrow: 4, .happy: 5, .closed: 2, .worried: 3, .wince: 0, .open: 1])
      case (252, "Material__367"):
        return Tiles(.eyes, 2, 4, rest: 6, [.narrow: 4, .closed: 0, .focus: 7])
      case (261, "pm0261_00_Eye1.tga.001"):
        return Tiles(.eyes, 2, 4, rest: 6, originU: -0.25, flippedEyes.frames)
      case (276, "SubameEyeDh"), (278, "CamomeEyeDh"),
           (279, "PelipperEyeDh"), (283, "AmetamaEyeNl"), (309, "pm0309_00_Eye1"),
           (42, "GolbatEyeDh"), (217, "RingumaEyeDh"), (114, "Eye_mat"), (336, "material"),
           (382, "Material_35"), (382, "Material_51"):
        return flippedEyes
      case (265, "material") where atlas.source == 1:
        return Tiles(.eyes, 2, 4, rest: 0, originU: -0.25, [.focus: 2, .narrow: 2, .closed: 4, .happy: 4, .wince: 4])
      case (270, "HassbohEyeDh"):
        return Tiles(.eyes, 2, 4, rest: 6, [.focus: 7, .narrow: 4, .closed: 2, .wince: 0])
      case (270, "HassbohMouthDh"), (290, "Mouth"):
        return Tiles(.mouth, 1, 4, rest: 3, [.open: 1])
      case (285, "KinococoEyeDh"):
        return Tiles(.eyes, 2, 4, rest: 6, [.narrow: 4, .closed: 2, .happy: 7, .wince: 0])
      case (290, "material"):
        return Tiles(.eyes, 1, 4, rest: 3, [.closed: 1, .happy: 2, .wince: 1])
      case (253, "material") where atlas.source == 1:
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 1, .narrow: 6, .closed: 0, .happy: 7])
      case (299, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.narrow: 1, .wince: 0, .happy: 7])
      case (266, "eye_mat"), (268, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.narrow: 6, .closed: 0, .happy: 7])
      case (300, "eye_mat"): return Tiles(.eyes, 4, 2, rest: 4, [.wince: 2])
      case (269, "mouth_mat"), (300, "mouth_mat"), (301, "mouth_mat"):
        return Tiles(.mouth, 4, 2, rest: 4, [.open: 1])
      case (287, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 0, [.closed: 1, .happy: 3, .wince: 4])
      case (287, "mouth_mat"), (296, "mouth.003"):
        return Tiles(.mouth, 4, 2, rest: 0, [.open: 2])
      case (219, "MagcargotEyeDh"):
        return Tiles(.eyes, 2, 4, rest: 6, [.focus: 3, .narrow: 4, .happy: 5, .closed: 2, .worried: 7, .wince: 0])
      case (340, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 6, .narrow: 1, .closed: 5, .happy: 7, .worried: 1, .wince: 0])
      case (367, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 1, .narrow: 1, .closed: 5, .wince: 0, .happy: 7, .worried: 6])
      case (294, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 1, .narrow: 6, .closed: 5, .happy: 7, .wince: 0])
      case (171, "mat24.002"):
        return Tiles(.eyes, 4, 1, rest: 0, [.focus: 1, .narrow: 1, .closed: 2, .happy: 2, .wince: 3])
      case (301, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 1, .narrow: 6, .closed: 5, .happy: 7, .wince: 0])
      case (368, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 1, .narrow: 1, .closed: 7, .wince: 0, .happy: 5, .worried: 6, .open: 3])
      case (364, "Eye"):
        return Tiles(.eyes, 1, 4, rest: 0, [.narrow: 1, .closed: 2, .focus: 3])
      case (365, "Eye"):
        return Tiles(.eyes, 1, 4, rest: 0, [.focus: 1, .narrow: 1, .closed: 2, .wince: 3])
      case (295, "Eye"):
        return Tiles(.eyes, 1, 4, rest: 0, [.focus: 1, .narrow: 1, .closed: 2, .wince: 3])
      case (305, "eye_mat"):
        return Tiles(.eyes, 4, 2, rest: 4, [.focus: 6, .narrow: 1, .closed: 0, .happy: 5, .worried: 3, .wince: 7])
      case (315, "material"):
        return flippedEyes
      case (315, "Mouth"):
        return Tiles(.mouth, 2, 4, rest: 6, [.open: 2, .happy: 4])
      default: return nil
      }
    }
  }
}
