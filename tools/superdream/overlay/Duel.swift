import simd
import Foundation

// This presentation only takes ownership of ordinary singles when both
// appearances and the menu state are known. Use original video for everything else.
struct Duel {
  struct Growth: Equatable {
    let name: String
    let level: Int32
    let totals: Bool
    let values: [Int]

    init?(_ frame: BattleFrame) {
      let box = frame.levelBox
      guard box.ready, box.slot >= 0, box.slot < frame.parties.0.count else { return nil }
      let lead = withUnsafeBytes(of: frame.parties.0.slots) {
        $0.loadUnaligned(fromByteOffset: Int(box.slot) * MemoryLayout<BattleMon>.stride,
                         as: BattleMon.self)
      }
      let label = Duel.text(lead.nickname)
      name = label.isEmpty ? Duel.text(lead.name) : label
      level = lead.level
      totals = box.step == 8
      let old = withUnsafeBytes(of: box.before) { Array($0.bindMemory(to: UInt16.self)) }
      let new = withUnsafeBytes(of: box.after) { Array($0.bindMemory(to: UInt16.self)) }
      // In-memory order places Speed before Special Attack, unlike the two-column display.
      values = [0, 1, 2, 4, 5, 3].map { Int(new[$0]) - (box.step == 8 ? 0 : Int(old[$0])) }
    }
  }
  var growth: Growth?
  var arena: (judgment: ArenaJudgment, outcome: Int32)?
  var allyStatus: UInt32 = 0, foeStatus: UInt32 = 0
  struct Attack: Equatable {
    let id, pp: Int32
    let name: String
    init(_ m: BattleMove) {
      id = m.id
      pp = m.pp
      name = Duel.text(m.name).capitalized
    }
  }
  // Metronome, Assist, Sleep Talk and copied moves can start a second
  // attack without changing the four PP slots. Resolve its name on the
  // core thread, at the start of the new attack, before queuing any art.
  static func calledMove(_ id: Int32) -> String? {
    var action = BattleMove()
    guard battleReadMove(id, &action) else { return nil }
    return text(action.name)
  }

  static func text<T>(_ value: T) -> String {
    withUnsafeBytes(of: value) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
  }
  // Fold the old silhouette into a bright seed and unfurl the new one
  // through the other half of the same turn. Tick is the ROM's ramp.
  static func forecast(_ tick: UInt8, _ pose: inout Pose) {
    guard tick > 0 else { return }
    let t = Float(tick) / 91
    let arc = sin(t * .pi)
    let charge = arc * arc
    let focus = charge * charge * charge * charge
    let tilt = sin(t * (2 * .pi)) * charge
    pose.yaw += 2 * .pi * t * t * (3 - 2 * t)
    pose.tilt += 0.39 * tilt
    pose.scale *= 1 - 0.79 * focus + 0.14 * max(0, -tilt)
    pose.lift += 0.35 * charge + 0.39 * focus
    pose.flash = max(pose.flash, min(1, 1.45 * focus))
  }
  static let builtIn: Set<Int32> = [277, 280, 283, 288]
  static var directory: URL { content.appendingPathComponent("dex", isDirectory: true) }
  #if EMERALD_PACKAGE
  private static let installedCache = GenerationValue(loadInstalled)
  static var installed: Set<Int32> { installedCache.value(at: directory) }
  #else
  static let installed = loadInstalled(directory)
  #endif
  private static func loadInstalled(_ directory: URL) -> Set<Int32> {
    let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    return builtIn.union(files.compactMap { Int32($0) })
  }
  #if EMERALD_PACKAGE
    // Keep one load per mount. The game thread alone looks up individual
    // appearances. A worker may decode the index while a battle approaches.
    private final class AppearanceIndex {
      private let directory: URL
      private let lock = NSLock()
      private lazy var catalog = SpeciesAppearance.Catalog(directory: directory)
      init(_ directory: URL) { self.directory = directory }
      func read() -> SpeciesAppearance.Catalog? { lock.withLock { catalog } }
    }
    private static let appearances = GenerationValue(AppearanceIndex.init)
    static var catalog: SpeciesAppearance.Catalog? { appearances.value(at: directory).read() }

    static func prepareAppearances() {
      let index = appearances.value(at: directory)
      DispatchQueue.global(qos: .userInitiated).async { [weak index] in _ = index?.read() }
    }
  #else
  static let catalog = SpeciesAppearance.Catalog(directory: directory)
  #endif
  var failed = Set<URL>()
  private(set) var foeCopied = false
  private(set) var bodies: (Int32, Int32) = (0, 0)
  private(set) var costumes = [Int32: SpeciesAppearance]()

  // Keep the rescue actors' custom bindings for their regular colors.
  static func slots(_ ally: Int32, _ foe: Int32) -> (Int32, Int32) {
    // Keep the existing starter sockets. Isolate the legacy bag, trainer
    // and throw props, and always separate two instances of one species.
    let own = (400...410).contains(ally) ? 13000 + ally : ally
    let other = (400...410).contains(foe) || ally == foe ? 14000 + foe : foe
    return (own, other)
  }

  #if EMERALD_PACKAGE
    // Fill the ordinary game-thread caches. The real battler still decides
    // the form, slot, palette and even species when it arrives.
    static func prepareLead(_ mon: BattleMon) {
      let shiny = SpeciesAppearance.isShiny(personality: mon.personality, trainerID: mon.trainerID)
      if builtIn.contains(mon.species), !shiny {
        _ = BattleStage.body(mon.species, nil)
      } else if let appearance = catalog?.lookup(mon) {
        _ = BattleStage.body(mon.species, appearance)
      }
    }
  #endif

  private mutating func select(_ live: BattleBattler, slot: Int32) -> Bool {
    let mon = live.mon
    let id = live.displayedSpecies
    let shiny = SpeciesAppearance.isShiny(personality: mon.personality, trainerID: mon.trainerID)
    if Self.builtIn.contains(id), !shiny, Self.catalog?.owns(id) != true {
      costumes.removeValue(forKey: slot)
      return true
    }
    guard let catalog = Self.catalog else {
      // Legacy geometry-only packs have no form index.
      return Self.installed.contains(id) && ![201, 386].contains(mon.national)
        && live.visualForm == 0
        && !shiny && !failed.contains(Self.directory.appendingPathComponent(String(id)))
    }
    guard let appearance = catalog.lookup(live),
      !failed.contains(appearance.directory) else { return false }
    costumes[slot] = appearance
    return true
  }
  private(set) var recorded = false, canStopRecord = false
  var safari: SafariBattle?
  var active = false
  private(set) var cards: (StageCard, StageCard)?
  var allyName = "", foeName = "", trainer = "", page = ""
  var moves = [Attack]()
  var cursor: Int32 = -1
  private var reorder = BattleReorder()
  var reorderFrom: Int? { active && reorder.active ? Int(reorder.from) : nil }
  var attacker: Float?
  // Retain the live identity only while this script can still report damage.
  private(set) var damagingMove: Int32 = 0
  private(set) var cue = StrikeCue()
  private(set) var attacks = ([Attack](), [Attack]())  // near and far, by name
  var waiting = false
  var choices = false
  var palace = false
  private(set) var terrain: Int32 = 0
  private(set) var sunTick: UInt8 = 0
  private(set) var sandTick: UInt8 = 0
  private(set) var rainTick: UInt8 = 0
  var lesson: TutorialFrame?
  var capture: Capture?
  var finish: MoveFinish?
  private(set) var rare = (RareArrival(), RareArrival())  // near and far
  private(set) var breach = Breach()
  private(set) var court: Encounter.Arena?
  private var met = false  // this battle has been on screen since it was last left
  private var recall: Float = 0
  private var coach: Float = 0
  private var forecastTick: (UInt8, UInt8) = (0, 0)
  private(set) var substitutes = (Substitute(), Substitute())
  private var burrows = (Burrow(), Burrow())

  /// The rare surface of one battler, nil for ordinary colours.
  func shine(_ id: Int32, ally: Int32?, foe: Int32?) -> (clock: Float, tall: Float, long: Bool)? {
    guard active else { return nil }
    return id == ally ? rare.0.shine : id == foe ? rare.1.shine : nil
  }

  // Once per battle frame, after the beat of that frame is known.
  mutating func burrow(_ beat: BattleBeat?) {
    var f = BattleFrame()
    if active, reorder.active, battleReorderWrite(&reorder) > 0 { return }
    guard active, battleRead(&f), f.count == 2 else {
      burrows = (Burrow(), Burrow())
      substitutes = (Substitute(), Substitute())
      return
    }
    substitutes.0.advance(f.battlers.0, casting: beat.flatMap { $0.side > 0 ? $0 : nil })
    substitutes.1.advance(f.battlers.1, casting: beat.flatMap { $0.side < 0 ? $0 : nil })
    burrows.0.advance(f.battlers.0, strike: beat.flatMap { $0.side > 0 ? $0 : nil })
    burrows.1.advance(f.battlers.1, strike: beat.flatMap { $0.side < 0 ? $0 : nil })
  }

  // Wally owns the buttons here. The visible cursor is his demonstration.
  mutating func stage(_ poses: inout [Int32: Pose], ally: Int32, foe: Int32, pitchAvailable: Bool = false) {
    for (slot, tick) in [(ally, forecastTick.0), (foe, forecastTick.1)] where tick > 0 {
      if var body = poses[slot] {
        Self.forecast(tick, &body)
        poses[slot] = body
      }
    }
    for (slot, burrow) in [(ally, burrows.0), (foe, burrows.1)] where burrow.depth > 0 {
      if var body = poses[slot] {
        burrow.bury(&body)
        poses[slot] = body
      }
    }
    if var body = poses[foe] {
      breach.stage(&body)
      poses[foe] = body
    }
    if let lesson {
      if lesson.phase == TutorialSetup {
        poses.removeValue(forKey: ally)
        poses.removeValue(forKey: foe)
        return
      }
      if recall > 0 {
        if var p = poses[ally], recall < 1 {
          p.scale *= 1 - recall
          p.flash = sin(.pi * recall)
          p.lift += recall * 0.54
          p.position += V2(-0.84, 0.55) * recall
          poses[ally] = p
        } else { poses[ally] = nil }
      }
      if coach > 0 {
        let walk = smooth(coach, 0, 1)
        poses[8135] = Pose(position: V2(8.78, 15.83) + V2(-2, 1.5) * (1 - walk),
                           graphic: 135, scale: 1.05, yaw: 2.215, phase: walk * 10,
                           weight: sin(walk * .pi))
      }
    }
    let pitch = pitchAvailable && capture?.wally == true
    capture?.wallyPitch = pitch ? poses[8135].flatMap(WallyThrow.init) : nil
    safari?.stage(&poses, foe: foe)
    capture?.stage(&poses, ally: ally, foe: foe)
  }
  mutating func sample() -> Int32 {
    if active, reorder.active, battleReorderWrite(&reorder) > 0 { return 5 }
    var f = BattleFrame()
    active = false
    recorded = false
    canStopRecord = false
    forecastTick = (0, 0)
    defer {
      if !active {
        safari = nil
        capture = nil
        lesson = nil
        finish = nil
        rare = (RareArrival(), RareArrival())
        breach = Breach()
        met = false
        recall = 0
        coach = 0
      }
    }
    if battleRead(&f) {
      lesson = nil
      recall = 0
      coach = 0
    } else {
      var t = TutorialFrame()
      guard tutorialRead(&t), t.phase != TutorialSetup else { return 0 }
      f = t.battle
      lesson = t
      let recalled = t.phase >= TutorialBagSetup || t.coaching || t.actionStep >= 4
      if f.battlers.0.command == BattleReturn || recalled {
        recall = recalled ? 1 : min(1, recall + 1.0 / 30)
      }
      if recall >= 0.8 { coach = min(1, coach + 1.0 / 38) }
    }
    return present(f)
  }

  mutating func present(_ f: BattleFrame) -> Int32 {
    guard !f.rescue, f.count == 2, f.menu != BattleTargetCursor else { return 0 }
    terrain = f.terrain
    sunTick = f.sunTick
    sandTick = f.sandTick
    rainTick = f.rainTick
    let a = f.battlers.0.mon
    let b = f.battlers.1.mon
    safari = SafariBattle(f, after: safari)
    guard safari != nil || a.maxHP > 0, b.maxHP > 0 else { return 0 }
    foeCopied = f.battlers.1.copiedSpecies != 0
    bodies = (f.battlers.0.displayedSpecies, f.battlers.1.displayedSpecies)
    let slots = Self.slots(bodies.0, bodies.1)
    guard safari != nil || select(f.battlers.0, slot: slots.0), select(f.battlers.1, slot: slots.1)
    else { return 0 }
    func known(_ mon: BattleMon) -> [Attack] {
      [mon.moves.0, mon.moves.1, mon.moves.2, mon.moves.3].prefix { $0.id > 0 }.map(Attack.init)
    }
    let options = known(a)
    if f.menu == BattleMoveCursor && !options.indices.contains(Int(f.cursor)) { return 0 }
    guard Capture.sample(f, into: &capture) else { return 0 }
    forecastTick = (a.species == 385 ? f.battlers.0.forecastTick : 0, b.species == 385 ? f.battlers.1.forecastTick : 0)
    MoveFinish.sample(f, into: &finish)
    rare.0.advance(f.battlers.0, frame: f.frame)
    rare.1.advance(f.battlers.1, frame: f.frame)
    if !met {
      court = Encounter.Arena(trainer: f.trainer ? f.opponent.id : -1, map: f.origin)
    }
    breach.advance(f, strand: court == .strandArena)
    // A fight that is not just opening was only left for a menu, such as the bag.
    let near = f.battlers.0
    let resumed =
      !met && near.command != BattleTrainerIntro
      && !(near.command == BattlePrint && near.stringID == 0)
    met = true
    if f.menu != BattleNoCursor || resumed {
      breach.settle()
      rare.0.settle(f.battlers.0.mon)
      rare.1.settle(f.battlers.1.mon)
    }
    moves = options
    allyName = Self.text(a.nickname)
    if allyName.isEmpty || allyName == Self.text(a.name) {
      allyName = Self.text(a.name).capitalized
    }
    foeName = Self.text(b.name).capitalized
    trainer = f.trainer ? Self.text(f.opponent.name).capitalized : ""
    page = Self.text(f.text).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(
      in: .whitespaces)
    // Returning from the nickname keyboard, Emerald retains the old prompt
    // in the print buffer for a few ticks after it has closed the cursor.
    if battleWildSingle(f.flags) || safari != nil, f.menu == BattleNoCursor, !f.printing,
      [0x082d_bdc2, 0x082d_bdc3, 0x082d_bdc9].contains(f.script)
    {
      let prefix = cartridgeText(0x085c_bfdb, until: 0xfe)
      if !prefix.isEmpty && page.hasPrefix(prefix) { page = "" }
    }
    cursor = f.cursor
    reorder = f.reorder
    growth = Growth(f)
    arena = f.flags & ~UInt32(BattleRecorded) == BattleArenaSingle ? (f.judgment, f.outcome) : nil
    cards = (BattleStage.card(a, name: allyName, ally: true), BattleStage.card(b, name: foeName, ally: false))
    allyStatus = a.status
    foeStatus = b.status
    palace = f.flags == BattlePalaceSingle
    choices = f.menu == BattleYesNoCursor
    waiting = f.waiting
    // Miss, immunity and failed move are separate flags in BPEE.
    damagingMove = (f.resultFlags & 0x29) == 0 ? f.move : 0
    // TutorialFrame has its own decoder. Its commands do not carry a
    // regular strike clock, so keep using the measured HP edge there.
    cue = lesson == nil ? StrikeCue(f) : StrikeCue()
    attacks = (options, known(b))
    attacker = f.attacker == 0 ? 1 : f.attacker == 1 ? -1 : nil
    canStopRecord = f.canStopRecord
    recorded = f.flags & UInt32(BattleRecorded) != 0
    active = true
    return f.menu == BattleActionCursor ? 4 : f.menu == BattleMoveCursor ? 5 : 3
  }
}

extension Duel {
  mutating func rehearse(_ a: Int32, _ b: Int32) {
    active = true
    let slots = Self.slots(a, b)
    costumes = [:]
    for (slot, id) in [(slots.0, a), (slots.1, b)] where !Self.builtIn.contains(id) || Self.catalog?.owns(id) == true {
      if let look = Self.catalog?.lookup(id) { costumes[slot] = look }
    }
  }
}
