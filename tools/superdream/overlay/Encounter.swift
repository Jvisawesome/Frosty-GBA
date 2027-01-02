import Foundation
import simd

// Only available while the matching BPEE adapter and rescue pack are active.
final class Encounter {
  var available = false
  var duel = Duel()
  var wallyIntro: WallyIntro?
  var mode: Int32 = 0, cursor: Int32 = 0
  var starter = 1, caption = ""
  var ally = Combatant(), foe = Combatant()
  var allySlot: Int32 { duel.active ? Duel.slots(ally.species, foe.species).0 : ally.species }
  var foeSlot: Int32 { duel.active ? Duel.slots(ally.species, foe.species).1 : foe.species }

  // Legacy rigs recognize their side by comparing species. Give the two
  // copies separate views of the performance, just as PairEffects does.
  // Keep the real battle reader and its species unchanged.
  private var mirrorAlly: Encounter?
  private var mirrorFoe: Encounter?
  func performer(_ slot: Int32) -> Encounter {
    guard duel.active, ally.species == foe.species || take != nil else { return self }
    let own = slot == allySlot
    var acted = shot
    if let take {
      let role: Role = own == (take.side > 0) ? .user : .target
      acted = take.beat(role, take.take.act(role, take.cue, takeCourt))
    }
    let view = (own ? mirrorAlly : mirrorFoe) ?? Encounter()
    if own { mirrorAlly = view } else { mirrorFoe = view }
    view.ally = ally
    view.foe = foe
    if ally.species == foe.species { if own { view.foe.species = 0 } else { view.ally.species = 0 } }
    view.duel.active = true
    view.duel.finish = finish
    view.mode = mode
    view.tick = tick
    view.starter = starter
    view.releaseFrame = releaseFrame
    view.foeThrow = foeThrow
    view.beat = acted
    return view
  }
  var tick = 0, entrance = 0
  var intent: (mode: Int32, index: Int32, expiry: Int, reorder: Bool)?
  private var starterConfirmTick: Int?
  var neutral = false
  var departure = 0
  var departing: Bool { departure > 0 }
  private var focusWeights = SIMD3<Float>(0, 1, 0)
  var throwTime: Float { max(0, Float(releaseFrame) - (trainerOpening ? 63 : 40)) }
  // The cartridge announces its send-out before it starts the animation.
  var releaseFrame = 0
  private(set) var trainerOpening = false
  private var playerOpening = false
  // BPEE's first four Rustboro Gym trainer IDs (leader and three students).
  // regionMap() has no valid field grid while the battle callback owns VRAM.
  // Keep the court between two opponents, including leader rematches.
  enum Arena: String {
    case stoneArena, dojoArena, turbineArena, strandArena, cavernArena, canopyArena, balanceArena, onsenArena, orbitArena, iceArena, leagueArena, crownArena, quayArena, rocketArena
    init?(trainer: Int32, map: Int32) {
      // Tower roster IDs overlap the story's gym trainers. Use the indoor
      // championship court for the room, including a mid-battle restore.
      if map == VerdanturfCourt || map == SlateportTentRoom || map == FallarborRing
        || map == BattleArenaRoom || map == BattleFactoryRoom
        || map == BattlePalaceRoom || battleHillFloor(map)
      {
        self = .dojoArena
        return
      }
      if map == PyramidFloorMap {
        self = .cavernArena
        return
      }
      if map == BattleTowerRoom || map == BattleTowerMultiRoom || map == BattleDomeRoom
        || map == PikeRoom || map == PyramidSummit
      {
        self = .leagueArena
        return
      }
      switch trainer {
      case 265, 320, 321, 571, 770...773: self = .stoneArena
      case 179, 266, 425, 426, 572...574, 774...777: self = .dojoArena
      case 191, 194, 267, 323, 649, 778...781, 802: self = .turbineArena
      case 268, 782...785: self = .onsenArena
      case 269, 786...789: self = .balanceArena
      case 270, 790...793: self = .canopyArena
      default:
        switch (map & 255, map >> 8) {
        case (4, 1...2): self = .onsenArena
        case (8, 1): self = .balanceArena
        case (12, 1): self = .canopyArena
        case (14, 0): self = .orbitArena
        case (15, 0...1): self = .iceArena
        case (16, 0...3): self = .leagueArena
        case (16, 4): self = .crownArena
        case (24, 23...25): self = .quayArena
        case (14, 9...10): self = .rocketArena
        case (24, 0...4), (24, 7...10), (24, 14), (24, 15...20), (24, 27...36), (24, 46...53), (24, 86...93): self = .cavernArena
        case (0, 19...24), (0, 39...49): self = .strandArena
        default: return nil
        }
      }
    }
    /// Warm this map first, then routes reachable on foot, then warp exits.
    /// Warp events store map number before group, unlike the saved map ID.
    /// Borrow the port only while reading the current map.
    static func upcoming(_ map: Int32, connections: [Int32] = []) -> [Self] {
      var hints = [Self]()
      func consider(_ id: Int32) {
        if let arena = Self(near: id), !hints.contains(arena) { hints.append(arena) }
        // The first doubles fight can start just inside the gym. Keep the
        // actual sea arena while warming its neighbor during the crossing.
        if id == 0x0600 || id == 0x2700, !hints.contains(.orbitArena) {
          hints.append(.orbitArena)
        }
      }
      consider(map)
      for neighbor in connections { consider(neighbor) }
      guard let port = gameReadFrame()?.pointee, port.advanced, port.crc32 == 0x1f1c08fb,
        regionMap() == map else { return hints }
      let events = port.word(0x0203731c)
      guard events & 3 == 0, (0x08000000...0x08fffff4).contains(events) else { return hints }
      let count = port.byte(events + 1), warps = port.word(events + 8)
      guard (1...64).contains(count), warps & 1 == 0,
        warps >= 0x08000000, warps <= 0x09000000 - count * 8 else { return hints }
      for i in 0..<count {
        consider(Int32(UInt16(truncatingIfNeeded: port.half(warps + i * 8 + 6)).byteSwapped))
      }
      return hints
    }
    /// Estimate a court during the battle transition, before trainer IDs
    /// are available. Only three gyms have no map-based battle selection.
    init?(room map: Int32) {
      switch (map & 255, map >> 8) {
      case (11, 3): self = .stoneArena
      case (3, 3): self = .dojoArena
      case (10, 0): self = .turbineArena
      default: self.init(trainer: -1, map: map)
      }
    }

    /// Shader hints also reach back to maps on the way to an arena.
    init?(near map: Int32) {
      switch (map & 255, map >> 8) {
      // Start in Petalburg Woods, or in Rustboro on a resumed approach.
      // From the gym door to the first trainer can be too short for a cold build.
      case (24, 11), (0, 3): self = .stoneArena
      // Lilycove's sea cave leads to the quay. Include the city in
      // connection hints before its own warp table is loaded.
      case (0, 5): self = .quayArena
      // Briney’s cottage has a warp from Route 104. His boat crosses Route 105.
      case (17, 0), (0, 11): self = .dojoArena
      // Jagged Pass descends to Route 112 outside Lavaridge.
      case (24, 13), (0, 12): self = .onsenArena
      // Ever Grande, the League lobby (including Continue), and the corridor.
      case (0, 8), (16, 10), (16, 9): self = .leagueArena
      default: self.init(room: map)
      }
    }
  }
  private(set) var room: Int32 = 0
  private var court: Arena?
  var arena: Arena? { inBattle && duel.active ? court : nil }
  /// Set for a double battle, whose fighters are drawn through a stand-in encounter.
  var floor: BattleGround?
  var ground: BattleGround { floor ?? BattleGround.under(arena, terrain: duel.active ? duel.terrain : 0) }
  var finish: MoveFinish? { duel.active ? duel.finish : nil }
  private(set) var foeThrow: Int?
  var foeBall: Int32 { Int32(401 + (starter + 1) % 3) }
  var opponentOnly: Bool { inBattle && !trainerOpening && releaseFrame == 0 }
  var sending: Bool { inBattle && releaseFrame > 0 && releaseFrame < 149 }
  var release: Float { smooth(throwTime, 52, 79) }
  var battleLens: BattleLens?
  var arrivalShift: Float?  // where an arrival's shot was set up
  var stage = BattleStage()

  var beat: BattleBeat?
  private var recovery: BattleBeat?
  // The cartridge's own frames to its hit, for the announced attack.
  private var clock: StrikeClock?
  // Announced, but the cartridge has more to say first.
  private var pending: (beat: BattleBeat, clock: StrikeClock)?
  // Health as last recorded. `ally` and `foe` follow the moving bar instead.
  private var record: (ally: Combatant, foe: Combatant) = (Combatant(), Combatant())
  private var bars: (Int32?, Int32?) = (nil, nil)
  // The attack whose blow has landed. Its later strikes and its health edge
  // belong to it and must not start the performance again.
  private var landed: (move: Int32, side: Float, hits: Int)?
  // The target will not get up from this blow. It falls when its bar is empty.
  private var doomed: Float?
  var shot: BattleBeat? { recovery ?? beat ?? take?.shadow }
  /// The move that is running as a staged scene, instead of a beat.
  private(set) var take: TakeRun?
  /// What has been staged in this fight: side, creature and move.
  private var staged = Set<String>()
  /// The floor of the running take, as last drawn.
  var takeCourt = Court()
  /// Set by the renderer. A take is all cuts, which reduced motion rules out.
  var calm = false
  /// The blow has landed, but the health bar still runs under the old line.
  var striking: Bool { duel.active && mode == 3 && landed != nil && caption.contains(" used ") }
  static let ids: [Int32] = [277, 280, 283]
  static var names: [String] {
    ids.enumerated().map { index, id in
      var text = [CChar](repeating: 0, count: 32)
      guard emeraldSpeciesName(id, &text) else { return "Partner \(index + 1)" }
      return String(cString: text).capitalized
    }
  }
  private(set) lazy var partners = Self.names
  private lazy var wildName: String = {
    var text = [CChar](repeating: 0, count: 32)
    guard emeraldSpeciesName(288, &text) else { return "Foe" }
    return String(cString: text).capitalized
  }()
  var name: String { duel.active ? duel.allyName : partners[starter] }
  var opponentName: String { duel.active ? duel.foeName : wildName }
  var inBattle: Bool { mode >= 3 }
  func select(_ index: Int, reorder: Bool = false) {
    if reorder {
      guard mode == 5, duel.active, duel.lesson == nil, duel.reorderFrom == nil,
        duel.moves.count > 1, duel.moves.indices.contains(index)
      else { return }
    }
    #if DEBUG
      NSLog("Touch phase %d cursor %d target %d", mode, cursor, index)
    #endif
    starterConfirmTick = nil
    intent = (mode, Int32(index), tick + (mode == 1 ? 90 : 32), reorder)
  }
  func input(_ pad: Pad) -> Int32 {
    let keys = pad.taps | pad.keys | pad.digital
    if keys != 0 {
      intent = nil
      neutral = false
      return keys
    }
    if neutral {
      neutral = false
      return 0
    }
    guard let request = intent, request.mode == mode, request.expiry > tick else {
      intent = nil
      return 0
    }
    // A recorded intro can span several VBlanks between keypad samples.
    // Hold the touch until the callback changes and clears the intent.
    if duel.active && duel.recorded && request.index == -2 {
      if duel.canStopRecord { return 2 }
      intent = nil
      return 0
    }
    // An A press advancing the last battle line can coincide with the
    // action cursor. Keep a new tap pending until the ROM sees a release.
    if mode == 4 || mode == 5, duel.active, let port = gameReadFrame()?.pointee,
      port.half(0x0300_22ec) & 0xff != 0
    {
      return 0
    }
    // A Frontier opponent may still be inside its move selection routine.
    if mode == 4 && duel.active && battleChoosingOrders(2) { return 0 }
    if mode == 1 {
      // The picker also reports mode 1 during its return animation. Wait
      // for its input task and keep A pending until that task yields.
      if !starterReady() {
        if starterConfirmTick != nil { intent = nil }
        return 0
      }
      if let sent = starterConfirmTick, tick - sent < 6 { return 0 }
      if request.index == cursor {
        starterConfirmTick = tick
        neutral = true
        return 1
      }
    }
    let goal = request.index
    neutral = true
    if goal == -1 || goal == cursor {
      intent = nil
      return request.reorder ? 4 : 1
    }
    if goal == -2 {
      intent = nil
      return 2
    }
    guard cursor >= 0, cursor <= 3 else {
      intent = nil
      return 0
    }
    if mode == 2 || (duel.active && duel.choices) { return goal > cursor ? 128 : 64 }
    if mode == 4 || mode == 5 {
      // The cartridge always uses a two-column grid, even when all four
      // buttons fit across a single row on the phone. With three moves the
      // bottom-right slot is a hole, so cross the top row first.
      if mode == 5 && duel.active && duel.moves.count == 3 && cursor == 1 && goal == 2 {
        return 32
      }
      if goal / 2 != cursor / 2 { return goal > cursor ? 128 : 64 }
    }
    return goal > cursor ? 16 : 32
  }
  #if DEBUG
    private var promptTick = 0
  #endif
  var resolving: Bool {
    guard mode == 3, !(duel.active && (duel.waiting || duel.choices)), ally.species == 277,
      recovery == nil, intent == nil
    else { return false }
    return beat != nil || caption.hasSuffix(" fell!") || BattleBeat.announcement(caption) != nil
  }
  func sample() {
    guard available else { return }
    tick += 1
    var next = rescueMode()
    if next == 0 {
      next = duel.sample()
    } else {
      duel.active = false
      duel.capture = nil
      duel.lesson = nil
      duel.finish = nil
    }
    // Latch the confirmed handoff. Battle setup briefly changes callbacks
    // before combatants are readable. Keep presenting the same scene across
    // that gap, with a bounded escape for unexpected cartridge transitions.
    let entering = mode == 2 && rescueTransition()
    if next == 0 && (entering || departing) && departure < 210 {
      departure += 1
    } else {
      departure = 0
    }
    if next != mode {
      #if DEBUG
        NSLog("Rescue phase %d after %d @ %d", next, mode, tick)
      #endif
      intent = nil
    }
    if next >= 3 && mode < 3 {
      entrance = 0
      releaseFrame = 0
      battleLens = nil
      // A checkpoint at a command menu already has both actors in play.
      // Only stage the intro when we saw the cartridge's trainer entrance.
      var intro = BattleFrame()
      let ordinary = duel.active && battleRead(&intro)
      let trainer = ordinary && intro.trainer
      let first = intro.battlers.0
      // A wild battle also opens on the trainer. A restored "Wild ... appeared!"
      // checkpoint is already partway through that opening (STRINGID_INTROMSG).
      let wild =
        battleWildSingle(intro.flags) || intro.flags == PikeWild || intro.flags == PyramidWild
      playerOpening =
        ordinary && (trainer || wild)
        && (first.command == BattleTrainerIntro
        || (!trainer && first.command == BattlePrint && first.stringID == 0))
      trainerOpening = trainer && playerOpening
      room = intro.origin >> 8
      court = ordinary ? duel.court : nil
      #if DEBUG
        if ordinary && trainer {
          NSLog("Battle court %@ trainer %d origin %d", court?.rawValue ?? "outdoor", intro.opponent.id, intro.origin)
        }
      #endif
      foeThrow = trainerOpening ? -1 : nil
      beat = nil
      recovery = nil
      clock = nil
      pending = nil
      take = nil
      staged = []
      bars = (nil, nil)
      landed = nil
      doomed = nil
      caption = ""
    }
    wallyIntro = duel.lesson.flatMap(WallyIntro.init)
    let previous = mode
    mode = next
    guard mode > 0 else { return }
    cursor = duel.active ? duel.cursor : rescueCursor(mode)
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-UITest")
        && ProcessInfo.processInfo.arguments.contains("-SendOut")
      {
        if mode != previous { promptTick = tick }
        if (mode == 1 || mode == 2) && tick - promptTick == 68 { select(0) }
        if mode == 3 && opponentOnly && caption.contains("appeared") && tick % 70 == 0 {
          select(-1)
        }
      }
    #endif
    if mode < 3 {
      releaseFrame = 0
      starter = Int(starterIndex())
      var target = SIMD3<Float>.zero
      target[starter] = 1
      focusWeights += (target - focusWeights) * (previous == 0 ? 1 : 0.17)
      return
    }
    entrance += 1
    var a = rescueCombatant(0)
    var b = rescueCombatant(1)
    if duel.active {
      if duel.bodies.0 > 0 { a.species = duel.bodies.0 }
      if duel.bodies.1 > 0 { b.species = duel.bodies.1 }
    }
    if previous < 3 { record = (a, b) }
    let same = previous >= 3 && a.species == record.ally.species && b.species == record.foe.species
    let damaged = same && (a.hp < record.ally.hp || b.hp < record.foe.hp)
    if !same {
      landed = nil
      doomed = nil
      take = nil
    }
    if recovery != nil {
      recovery?.recover()
      if recovery?.active != true { recovery = nil }
    }
    if duel.active { announce() }
    advance()
    if beat?.active != true || mode >= 4 { beat = nil }
    direct(a, b, damaged)
    if duel.active, let strike = beat, !strike.status, !strike.missed, duel.cue.struck,
      duel.cue.side == strike.side, duel.cue.move == strike.scriptMove
    {
      land(strike, on: strike.side > 0 ? b : a)
    } else if damaged, let strike = beat, !strike.status, (strike.side > 0) == (b.hp < record.foe.hp) {
      // No blink and no bar came first.
      var blow = strike
      blow.contact = 0
      blow.knockout = a.hp == 0 || b.hp == 0
      // These two empty their user first, so only the struck side counts.
      if blow.detonates { blow.knockout = blow.side > 0 ? b.hp == 0 : a.hp == 0 }
      recovery = blow
      beat = nil
    }
    let shown = follow(a, b)
    if let side = doomed, (side > 0 ? shown.foe : shown.ally).hp == 0 {
      doomed = nil
      var fall = BattleBeat(move: .tackle, side: side, age: 200, contact: 30, knockout: true)
      fall.collapse = true
      recovery = fall
    }
    if mode >= 4 {
      landed = nil
      doomed = nil
    }
    // Reserve the mark as soon as the slot is refilled. The second Geodude
    // is written 74 frames before Roxanne finishes announcing its entrance.
    // Species alone cannot distinguish consecutive members of the same team.
    if duel.active, previous >= 3, b.hp > 0, foeThrow == nil, !duel.trainer.isEmpty,
      record.foe.hp == 0 || (b.species != foe.species && !duel.foeCopied)
    {
      foeThrow = -1
    }
    record = (a, b)
    ally = shown.ally
    foe = shown.foe
    starter = Self.ids.firstIndex(of: a.species) ?? 1
    var buf = [CChar](repeating: 0, count: 112)
    rescueCaption(&buf)
    let text =
      duel.active ? duel.page : String(cString: buf).trimmingCharacters(in: .whitespacesAndNewlines)
    if mode >= 4 || (duel.active ? !playerOpening : a.hp < a.maxHP || b.hp < b.maxHP) {
      releaseFrame = 149
    }
    if text.hasPrefix("Go!") || releaseFrame > 0 { releaseFrame = min(releaseFrame + 1, 149) }
    wallyIntro?.prepare(self)
    if let age = foeThrow, age >= 0 { foeThrow = age < 112 ? age + 1 : nil }
    if mode >= 4 { foeThrow = nil }
    if text != caption {
      if duel.active {
        if text.hasSuffix("!"), text.contains(" sent out ") { foeThrow = 0 }
        // Printers emit the move a glyph at a time. Start only on the
        // completed announcement and retain its age while the page clears.
        if take == nil, text.hasSuffix("!"),
          var move = BattleBeat.announcement(text, side: duel.attacker),
          beat?.move != move.move || beat?.side != move.side || beat?.planned != true
        {
          // The core sets MOVE_RESULT_MISSED before the used-move line.
          // Read it once here, never during a later move's script.
          var frame = BattleFrame()
          if battleRead(&frame) {
            move.missed = frame.resultFlags & 1 != 0
            if move.move == .trick {
              let a = frame.battlers.0.mon.item
              let b = frame.battlers.1.mon.item
              move.pocketTrick(move.side > 0 ? a : b, move.side > 0 ? b : a)
            }
          }
          move.scriptMove = duel.damagingMove
          move.channelCurse(move.side > 0 ? ally.species : foe.species)
          let plan = move.status || duel.lesson != nil ? nil : StrikeClock(move.move)
          if let plan, StrikeClock.preface[move.move] != nil {
            beat = nil
            pending = (move, plan)
          } else {
            beat = move
            pending = nil
          }
          clock = plan
          landed = nil
        }
      } else {
        beat = BattleBeat.announcement(text)
      }
    }
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-Reel")
        && ProcessInfo.processInfo.arguments.contains("-UITest")
      {
        if mode != previous { promptTick = tick }
        if tick - promptTick == 112 && (mode == 4 || mode == 5) {
          select(mode == 5 && ProcessInfo.processInfo.arguments.contains("-Status") ? 1 : 0)
        }
      }
    #endif
    caption = text
    duel.burrow(beat)
  }
  // Begin on the first letters of the "used" line when the cartridge's hit
  // comes soon after it, so a quick move still gets its run-up. A move that
  // strikes several times repeats only its animation, never the line.
  private func announce() {
    let cue = duel.cue
    // The first turn prints a whirlwind message instead of the used-move line.
    if cue.razorGathering {
      if beat?.razorGathering != true || beat?.side != cue.side {
        beat = BattleBeat(move: .razorWind, side: cue.side)
        beat?.razorGathering = true
        clock = nil
        pending = nil
        landed = nil
      }
      return
    }
    if var next = pending {
      let due = next.clock.due(cue)
      pending = cue.move == next.beat.scriptMove && mode == 3 ? next : nil
      guard due <= BattleBeat.patience, pending != nil else { return }
      (beat, clock, pending) = (next.beat, next.clock, nil)
      return
    }
    guard cue.move > 0, cue.side != 0 else { return }
    let again = cue.swinging && landed.map { $0.move == cue.move && $0.side == cue.side } == true
    guard beat == nil, take == nil, recovery == nil || again, cue.saying || again else { return }
    let options = cue.side > 0 ? duel.attacks.0 : duel.attacks.1
    guard let name = options.first(where: { $0.id == cue.move })?.name ?? Duel.calledMove(cue.move),
      let move = BattleBeat.Move.printed(name[...]),
      StrikeClock.lengths[move] != nil
    else { return }
    guard duel.damagingMove == cue.move else { return }
    var plan = StrikeClock(move)
    let due = plan.due(cue)
    // Surf is laid out for the bath with the falls and for Milotic's body.
    let suits = move != .surf || cue.side > 0 && court == .onsenArena && ally.species == 329
    if !again, !cue.still, !calm, suits, Takes.drawable, let made = Takes.make(move), due <= made.maximumLead {
      let shown = "\(cue.side) \(cue.side > 0 ? ally.species : foe.species) \(cue.move)"
      take = TakeRun(move, made, side: cue.side, script: cue.move, due: due, again: !staged.insert(shown).inserted)
      clock = plan
      landed = nil
      return
    }
    guard due <= BattleBeat.patience else { return }
    guard var next = BattleBeat.announcement(" used " + name + "!", side: cue.side) else { return }
    if again, let landed { next.precedingHits = landed.hits }
    next.scriptMove = cue.move
    next.channelCurse(cue.side > 0 ? ally.species : foe.species)
    beat = next
    clock = plan
    landed = nil
  }
  private func advance() {
    guard beat != nil else { return }
    let due = duel.active ? clock?.due(duel.cue) : nil
    if duel.active, duel.damagingMove == 0, let move = BattleBeat.Move.palmTheatre(duel.cue.move),
      beat?.move == move, beat?.side == duel.cue.side
    {
      // Failure (including Sticky Hold) can follow the used-move line.
      beat?.missed = true
    }
    if clock?.spent == true { beat?.scriptMove = 0 }
    // Wait for the last strike to settle before winding up for the next.
    if recovery != nil, beat?.age == 0 { return }
    if duel.active { beat?.observeThicket(duel.cue.move, duel.cue.side, duel.cue.swinging) }
    beat?.advanceAnnouncement(currentMove: duel.active ? duel.damagingMove : 0, due: due)
  }
  // A take runs on a clock of its own. The cartridge gives it the blow, the
  // damage, and through them the length of the bar.
  private func direct(_ a: Combatant, _ b: Combatant, _ damaged: Bool) {
    guard take != nil else { return }
    let cue = duel.cue
    if mode >= 4 || !duel.active {
      take = nil
      return
    }
    if take!.cue.landed {
      take!.settle()
      if cue.fainting { take!.faint() }
      // The next attack is announced: clear the stage.
      let next = cue.saying && (cue.move != take!.script || cue.side != take!.side)
      if take!.over || (next && take!.cue.rest > 4) {
        // Whoever went down in the scene does not fall a second time.
        doomed = nil
        take = nil
      }
      return
    }
    let target = take!.side > 0 ? b : a, old = take!.side > 0 ? record.foe : record.ally
    let struck = cue.struck && cue.side == take!.side && cue.move == take!.script
    if struck || (damaged && target.hp < old.hp) {
      let damage = struck ? cue.damage : old.hp - target.hp
      let health = struck ? target.hp : old.hp
      // The blink takes 35 frames and the bar one per point, 48 in a small one.
      let lost = Float(min(damage, health)), full = Float(max(1, target.maxHP))
      let run = full >= 48 ? lost : lost * 48 / full
      take!.strike(damage: damage, health: health, full: target.maxHP, drain: struck ? 35 + run : 20)
      landed = (take!.script, take!.side, 1)
      clock = nil
      return
    }
    let due = clock?.due(cue) ?? 0
    if clock?.spent == true {
      take = nil
      clock = nil
      return
    }
    take!.step(due: due)
  }
  // The damage is final before the animation starts, so the outcome of the
  // blow is known as it lands, long before the health bar has run down.
  private func land(_ strike: BattleBeat, on target: Combatant) {
    let damage = duel.cue.damage
    var blow = strike
    blow.contact = 0
    if damage >= target.hp {
      // The blink takes 35 frames and the bar one per point, 48 in a small one.
      let drain = target.maxHP >= 48 ? Float(target.hp) : Float(target.hp) * 48 / Float(max(1, target.maxHP))
      let empty = 35 + drain
      if empty <= 95 {
        blow.knockout = true
        blow.tempo = min(1, max(0.5, 46 / empty))
      } else {
        doomed = strike.side
      }
    }
    recovery = blow
    beat = nil
    clock = nil
    landed = (strike.scriptMove, strike.side, strike.precedingHits + 1)
  }
  // The label drains with the cartridge's bar. The record follows a frame or
  // two after the bar has stopped, so its last value is held until then.
  private func follow(_ a: Combatant, _ b: Combatant) -> (ally: Combatant, foe: Combatant) {
    func one(_ mon: Combatant, _ old: Combatant, _ now: Int32?, _ held: inout Int32?) -> Combatant {
      if let now { held = now } else if mon.hp != old.hp || mon.species != old.species || mode >= 4 { held = nil }
      var mon = mon
      if let held { mon.hp = held }
      return mon
    }
    guard duel.active else {
      bars = (nil, nil)
      return (a, b)
    }
    return (one(a, record.ally, duel.cue.shown.0, &bars.0), one(b, record.foe, duel.cue.shown.1, &bars.1))
  }

  // This rig has a skinned muzzle but no jaw joint. Key its two deformation
  // weights to the same strike clock as the legs, including hit-stop.
  func chargeMouth(_ id: Int32, tiles: SpeciesAppearance.Tiles) -> V2? {
    guard id == 25, tiles.feature == .mouth, tiles.columns == 1, tiles.rows == 4,
      inBattle, let beat = shot, beat.move == .voltTackle, let t = beat.own,
      (id == ally.species) == (beat.side > 0)
    else { return nil }
    let set = smooth(t, -300, -268) * (1 - smooth(t, 10, 32))
    let cry = smooth(t, -149, -126) * (1 - smooth(t, -90, -53))
    return V2(set, cry)
  }

  // Alternate frames in the supplied iris atlases. Treecko shares one
  // mirrored UV island across its eyes, Zigzagoon has a left/right pair.
  func expression(_ id: Int32, tiles: SpeciesAppearance.Tiles) -> V2 {
    if let beat = shot, inBattle {
      let attacking = (id == ally.species) == (beat.side > 0)
      if tiles.feature == .mouth {
        return attacking && beat.move != .tailWhip && beat.performanceAge >= 25 && beat.impact < 8 && beat.resolve < 0.8
          ? tiles.offset(for: .open) : .zero
      }
      if attacking, id == 25, beat.move == .voltTackle, let t = beat.own {
        if (-144 ..< -132).contains(t) { return tiles.offset(for: .closed) }
        return (-280..<17).contains(t) ? tiles.offset(for: .focus) : .zero
      }
      if attacking, beat.move == .snore || beat.move == .sleepTalk { return tiles.offset(for: .closed) }
      if attacking {
        return beat.performanceAge >= 20 && beat.impact < 14 && beat.resolve < 0.88
          ? tiles.offset(for: .focus) : .zero
      }
      if beat.impact >= 0 && (beat.impact < 10 || beat.knockout) {
        return tiles.offset(for: .closed)
      }
      if (0..<19).contains(beat.impact) || beat.pressure > 0.55 { return tiles.offset(for: .narrow) }
      return .zero
    }
    if tiles.feature == .mouth { return .zero }
    let blink = (tick + Int(id) * 13) % (160 + Int(id) % 53)
    if blink < 2 || blink == 6 { return tiles.offset(for: .narrow) }
    return blink < 6 ? tiles.offset(for: .closed) : .zero
  }

  func eyeOffset(_ species: Int32) -> V2 {
    let tree = species == 277
    let shut = tree ? V2(0, -0.75) : V2(0, 0.5)
    let narrow = tree ? V2(0, -0.25) : V2(0, 0.25)
    if let beat = shot, inBattle {
      let attacking = (species == ally.species) == (beat.side > 0)
      if !attacking && beat.impact >= 0 {
        if beat.knockout || beat.impact < 9 { return shut }
        if beat.impact < 17 { return narrow }
      }
      if attacking, beat.move == .snore || beat.move == .sleepTalk { return shut }
      if attacking && beat.impact < 12 && beat.performanceAge > 31 && beat.resolve < 0.85 {
        return tree ? narrow : V2(0.5, 0)
      }
      if !attacking && beat.pressure > 0.55 { return narrow }
      return .zero
    }
    let blink = (tick + (tree ? 73 : 19)) % (tree ? 191 : 157)
    if blink < 2 || blink == 6 { return narrow }
    return blink < 6 ? shut : .zero
  }

  // Singles and doubles share the baked trainer mesh and palm socket.
  // At pose six the arm carries through while the ball leaves the hand.
  static func pitch(_ grip: [[Float]], base: V2, angle: Float, t: Float, clock: Float,
                    poses: inout [Int32: Pose]) -> (hand: V2, height: Float, drive: Float) {
    let waiting: Float = 0.42 * (1 + sin(clock * 0.046)) * (1 - smooth(t, 0, 12))
    let phase = waiting + min(12, t < 18 ? t / 6 : t < 30 ? 3 + (t - 18) / 4 : 6 + (t - 30) / 4)
    let drive = smooth(t, 14, 32) * (1 - smooth(t, 36, 58))
    poses[410] = Pose(
      position: base, action: SIMD4<Float>(drive, 0, 0, 0), yaw: angle, phase: phase)
    let a = min(5, Int(phase))
    let joint = SIMD3<Float>(grip[a])
    let local = joint + (SIMD3<Float>(grip[a + 1]) - joint) * min(1, phase - Float(a))
    let hipShift = 0.13 * drive * smooth(local.y, 0.13, 1.34)
    let hand =
      base
      + V2(
        local.x * cos(angle) + (local.z + hipShift) * sin(angle),
        (local.z + hipShift) * cos(angle) - local.x * sin(angle))
    return (hand, local.y, drive)
  }

  func stageThrow(_ grip: [[Float]], _ poses: inout [Int32: Pose]) {
    if duel.active, duel.safari != nil, grip.count >= 7 {
      duel.safariPitch(grip, Float(tick), &poses)
      return
    }
    if duel.active, grip.count >= 7, let swing = duel.capture?.swing {
      // The player throws the ball themself, from the palm the arm carries.
      // A step out from behind their own Pokemon, so nothing covers them.
      let base = Capture.stand
      let clock = Float(tick)
      let live = Self.pitch(grip, base: base, angle: 1.32, t: swing, clock: clock, poses: &poses)
      var spare = [Int32: Pose]()
      let free =
        swing <= 30
        ? live : Self.pitch(grip, base: base, angle: 1.32, t: 30, clock: clock, poses: &spare)
      duel.capture?.hand = SIMD3(free.hand.x, free.height, free.hand.y)
      if swing <= 30 {
        var ball =
          poses[401]
          ?? Pose(position: live.hand, scale: 0.79, action: SIMD4(0, 1, 0, 0), yaw: -0.83)
        ball.position = live.hand
        ball.lift = live.height
        poses[401] = ball
      }
      return
    }
    guard !duel.active || playerOpening || !duel.trainer.isEmpty, mode > 0 || departing,
      grip.count >= 7 else { return }
    if let finish, !finish.won {
      finish.receive(grip, ball: Int32(401 + starter), poses: &poses)
      return
    }
    let t = throwTime
    let (hand, palm, drive) = Self.pitch(grip, base: V2(7.24, 15.52), angle: 1.32, t: t,
                                        clock: Float(tick), poses: &poses)
    guard departing || inBattle, t < 61 else { return }
    let id = Int32(401 + starter)
    let u = max(0, min(1, (t - 30) / 22))
    let pos = hand + (V2(8.96, 15.78) - hand) * u
    let height = palm - drive * 0.045 * (1 - u) + (0.78 - palm) * u + 4 * u * (1 - u) * 0.52
    let pickup = inBattle ? 1 : smooth(Float(departure), 30, 106)
    let from = V2(10 + Float(starter - 1) * 1.61, 16.33)
    let place = from + (pos - from) * pickup
    let glow = sin(.pi * smooth(Float(departure), 4, 32))
    let open = smooth(t, 47, 54) + 0.9 * glow
    let scale = (1.62 - 0.83 * pickup) * (1 - smooth(t, 54, 61))
    poses[id] = Pose(
      position: place, lift: 0.19 + (height - 0.19) * pickup + 0.72 * sin(.pi * pickup),
      scale: scale, tilt: -0.39 * (1 - pickup) + u * 6.28, flash: max(glow, open),
      action: SIMD4<Float>(open, 0, 0, 0), yaw: pickup * 6.42 + u * 6.28)
  }
  var poses: [Int32: Pose] {
    let t = Float(tick) * 0.065
    if !inBattle {
      var group = [Int32: Pose]()
      for i in 0..<3 {

        var p = Pose(
          position: V2(10 + Float(i - 1) * 1.61, 14.7 + 0.62 * focusWeights[i]),
          yaw: Float(1 - i) * 0.33 + 0.12 * sin(t * 0.5))
        p.scale = 0.78 + 0.46 * focusWeights[i]
        // A short hop for the focused partner with a planted rest between beats.
        let hop = max(0, sin(t * 0.57 + Float(i)))
        p.lift = focusWeights[i] * hop * hop * hop * 0.09

        let absorb = smooth(Float(departure), 6, 31)
        let fade = smooth(Float(departure), 32, 60)
        let pos = V2(p.position.x, 16.33)
        if departing {
          p.position += (pos - p.position) * absorb
          p.scale *= 1 - absorb
          p.flash = sin(.pi * absorb)
          p.lift += 0.27 * sin(.pi * absorb)
        }
        if p.scale > 0.003 { group[Self.ids[i]] = p }
        group[Int32(401 + i)] = Pose(
          position: pos, lift: 0.19 - 0.44 * fade,
          scale: 1.18 + 0.44 * focusWeights[i], tilt: -0.39, flash: sin(.pi * absorb),
          yaw: 0)
      }
      group[8] = Pose(position: V2(9.04, 13.55), scale: 1.25, yaw: 0.41)
      group[400] = Pose(position: V2(10.59, 13.51), yaw: -0.2)
      return group
    }
    var result = [Int32: Pose]()
    if let age = foeThrow, (0...42).contains(age) {
      let t = Float(age)
      let u = min(1, t / 32)
      let open = smooth(t, 27, 34)
      result[foeBall] = Pose(
        position: V2(11.04, 14.22) + V2(2.68, -0.84) * (1 - u),
        lift: 0.73 + (1 - u) * (0.58 + 2.4 * u),
        scale: 0.79 * smooth(t, 0, 5) * (1 - smooth(t, 34, 42)),
        tilt: -u * 6.28, flash: open, action: SIMD4<Float>(open, 0, 0, 0), yaw: -u * 6.28)
    }
    for side in [1, -1] {
      let own = side == 1
      let materialize = own ? release : foeThrow.map { smooth(Float($0), 32, 57) } ?? 1
      if materialize == 0 { continue }
      let s = Float(side)
      let id = own ? ally.species : foe.species
      let fused = shot.map { $0.detonates && ($0.side > 0) == own } ?? false
      // In a collapse only the fallen one may still be seen without health.
      let playing = recovery.map { !$0.collapse || ($0.side > 0) != own } ?? (take != nil)
      if (own ? ally.hp : foe.hp) == 0 && !playing && !fused { continue }
      var p = Pose(position: V2(10 - s * 1.04, 15 + s * 0.78), yaw: own ? 2.215 : -0.927)
      shot?.apply(&p, actor: s)
      let slot = own ? allySlot : foeSlot
      let actor = performer(slot)
      if id == 277 || id == 280 || id == 288 { p.eyes = actor.eyeOffset(id) }
      if id == 283 { p.eyes = MudkipRig.eyeOffset(id, actor) }
      if materialize < 1 {
        p.scale = materialize * (2 - materialize)
        p.flash = 1 - materialize
        p.lift += 0.62 * sin(materialize * Float.pi)
      }
      if duel.active, let arena = duel.arena {
        let fall = own ? arena.judgment.fall.0 : arena.judgment.fall.1
        if fall >= 1 { continue }
        p.scale *= 1 - fall * fall
        p.tilt += s * fall * 0.8
        p.flash = max(p.flash, sin(.pi * fall))
      }
      result[slot] = p
    }
    shot?.run(&result, ally: allySlot, foe: foeSlot)
    finish?.stage(&result, ally: allySlot)
    return result
  }
}

// Android: the filmed takes need passes of their own. Until those exist their moves play like any other.
extension Takes { static let drawable = false }
extension Encounter {
  /// Tests only.
  func rehearse(_ a: Int32, _ b: Int32, arena: Arena?) {
    ally.species = a; foe.species = b
    ally.hp = 30; foe.hp = 30; ally.maxHP = 30; foe.maxHP = 30
    mode = 3; releaseFrame = 170; entrance = 400
    duel.rehearse(a, b)
    court = arena
  }
}
