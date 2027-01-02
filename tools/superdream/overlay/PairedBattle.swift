import Foundation
import simd

// One cartridge cursor and four independent battler identities across switches.
final class PairedBattle {
  struct Identity: Equatable {
    let slot, species: Int32
    let personality, trainer: UInt32
  }

  struct Fighter {
    let id: Int
    let identity: Identity
    let live: BattleBattler
    let order: PairedOrder
    let card: PartyMember
    let trainer: String?  // Independent trainers in local multi battles
    var species: Int32 { live.displayedSpecies }
    var name: String { card.name }
    var condition: String {
      if let major = card.condition { return major }
      if live.status2 & 7 != 0 { return "CNF" }
      if live.status2 & 0x300 != 0 { return "BIDE" }
      if live.status2 & (1 << 20) != 0 { return "FOCUS" }
      return ""
    }
    var moves: [BattleMove] {
      [live.mon.moves.0, live.mon.moves.1, live.mon.moves.2, live.mon.moves.3]
    }

    init(_ id: Int, _ b: BattleBattler, _ order: PairedOrder, trainer: String? = nil) {
      self.id = id
      self.trainer = trainer
      live = b
      self.order = order
      let m = b.mon
      identity = Identity(slot: b.slot, species: m.species, personality: m.personality, trainer: m.trainerID)
      let nickname = Duel.text(m.nickname), species = Duel.text(m.name)
      let label = b.side == 0 && nickname != species && !nickname.isEmpty ? nickname : species.capitalized
      card = PartyMember(name: label, level: m.level, icon: UInt32(m.species),
                         hp: m.hp, maxHP: m.maxHP, status: m.status, held: m.item != 0)
    }
  }

  // The four health boxes. Only the player's own show experience.
  func card(_ id: Int) -> StageCard {
    let f = fighters[id], ally = id % 2 == 0
    var card = BattleStage.card(f.live.mon, name: f.name, ally: ally)
    if let shown = bars[id] { card.hp = shown }
    card.owner = f.trainer
    card.condition = f.card.hp == 0 ? "" : f.condition
    card.seat = (f.trainer ?? (ally ? "Ally" : "Opponent")) + (id == 0 || id == 3 ? " left" : " right")
    if f.trainer != nil && id != 0 { card.experience = nil }
    return card
  }

  struct Instance {
    let id: Int
    let species: Int32
    let pose: Pose
  }

  enum Mode { case action, moves, target, prompt, message, growth, replacement }
  enum Touch: Equatable {
    case choice(Int)
    case reorder(Int)
    case back
    case advance
  }
  struct Option: Equatable {
    let index: Int
    let title, detail: String
    let symbol: String
    var type: Int?
  }
  struct Page: Equatable {
    let mode: Mode
    let owner, cursor: Int
    let title: String
    var detail = ""
    var options = [Option]()
    var canBack = false
    var canAdvance = false
  }

  private(set) var state = PairedBattleFrame()
  private(set) var fighters = [Fighter]()
  private(set) var instances = [Instance]()
  // A moving health bar, held until the record behind it has followed.
  private var bars = [Int: Int32]()
  private(set) var page: Page?
  private(set) var generation: UInt64 = 0
  private(set) var focus: UInt32 = 0
  var active: Bool { page != nil }
  var rendersBattle: Bool { active && state.battle.valid }
  // Only run a faster clock while something in the arena is moving.
  // Input, menu ownership, text and each fighter's effects still advance
  // exactly once per cartridge frame.
  var inMotion: Bool {
    let f = state.battle
    return rendersBattle
      && (entrance != nil || effects.inMotion
        || f.rainTick > 0 || f.sunTick > 0 || f.sandTick > 0)
  }

  var selectedTarget: Int? {
    rendersBattle && state.selectedTarget >= 0 ? Int(state.selectedTarget) : nil
  }

  private var replacement: PairedReplacement?
  private var request: Touch?
  private var remaining = 0
  private var release = false
  private(set) var effects = PairEffects()
  private var motion = Array(repeating: Motion(), count: 4)
  private var entrance: Entrance?
  private var finish: MoveFinish?
  private var transfer: UInt32 = 0
  private var pan = V2.zero
  private var wide: Float = 0
  private var overhead: Float = 0
  // Android: a picture can stop in the middle of an update of the game's records. It is over a frame later.
  private var gaps = 0
  /// How tall each of the four stands at scale 1, as drawn.
  static var tall = [Float](repeating: 1.24, count: 4)
  static var half = [Float](repeating: 0.5, count: 4)

  func reset() {
    if active { generation &+= 1 }
    state = PairedBattleFrame()
    replacement = nil
    page = nil
    request = nil
    release = false
    bars.removeAll(keepingCapacity: true)
    fighters.removeAll(keepingCapacity: true)
    instances.removeAll(keepingCapacity: true)
    effects = PairEffects()
    motion = Array(repeating: Motion(), count: 4)
    entrance = nil
    finish = nil
    transfer = 0
    pan = .zero
    wide = 0
    overhead = 0
    focus = 0
  }

  private func sampleReplacement() -> Bool {
    var menu = PairedReplacement()
    guard pairedReplacementRead(&menu) else {
      if active { reset() }
      return false
    }
    var entry = PartyEntry()
    var nickname = [CChar](repeating: 0, count: 32)
    guard partyEntryRead(menu.row, &entry, &nickname) else {
      if active { reset() }
      return false
    }
    if let last = replacement, menu.owner == last.owner, menu.row == last.row,
       menu.frame &- last.frame <= 1 {
      if menu.frame == last.frame { return true }
    } else {
      reset()
      generation &+= 1
    }
    replacement = menu
    page = Page(
      mode: .replacement, owner: Int(menu.owner), cursor: Int(menu.cursor),
      title: String(cString: nickname),
      detail: "Lv. \(entry.level)  ·  \(entry.hp)/\(entry.maxHP) HP",
      options: [
        Option(index: 0, title: "Send out", detail: "", symbol: "arrow.turn.up.right"),
        Option(index: 1, title: "Summary", detail: "", symbol: "list.bullet"),
        Option(index: 2, title: "Cancel", detail: "", symbol: "xmark"),
      ], canBack: true)
    return true
  }

  @discardableResult
  func sample(available: (Int32) -> Bool) -> Bool {
    if rendersBattle, state.battle.reorder.active {
      let ticks = battleReorderWrite(&state.battle.reorder)
      if ticks > 0 {
        if ticks != transfer {
          transfer = ticks
          stage(fighters, state)
        }
        return true
      }
    }
    var next = PairedBattleFrame()
    guard pairedBattleRead(&next) else {
      if rendersBattle, !instances.isEmpty {
        let ticks = pairedBattleTransfer(&state)
        if ticks > 0 && (ticks == transfer || ticks == transfer + 1) {
          guard ticks != transfer else { return true }
          // Retire the cursor immediately. Keep the arena and its moving
          // fighters until the first live move list or field callback.
          if transfer == 0 {
            request = nil
            generation &+= 1
            page = Page(mode: .message, owner: -1, cursor: -1, title: page?.title ?? "")
          }
          transfer = ticks
          stage(fighters, state)
          return true
        }
      }
      if rendersBattle, gaps < 8, gameReadFrame()?.pointee.word(0x0300_22c4) == 0x0803_8421 {
        gaps += 1
        return true
      }
      gaps = 0
      return sampleReplacement()
    }
    gaps = 0
    let written = state.battle.reorder.active ? transfer : 0
    transfer = 0
    if replacement != nil { reset() }
    let f = next.battle
    let live = [f.battlers.0, f.battlers.1, f.battlers.2, f.battlers.3]
    guard live.allSatisfy({ $0.absent || available($0.displayedSpecies) }) else {
      if active { reset() }
      return false
    }
    let sameTrainers = f.opponent.id == state.battle.opponent.id
      && f.partner.id == state.battle.partner.id
      && f.opponentB.id == state.battle.opponentB.id && f.flags == state.battle.flags
    if active && sameTrainers && f.frame == state.battle.frame {
      return true
    }
    if active && (f.frame &- state.battle.frame &- written &- 1 > 9 || !sameTrainers) {
      reset()
    }
    if !active && next.sprites == 0 {
      guard next.trainerIntro || next.vacantReturn else { return false }
      entrance = Entrance(resending: next.vacantReturn)
    }
    if next.trainerIntro || (entrance?.resending == true && f.outcome == BattleOngoing) {
      entrance?.sample(next)
      if entrance?.resending == true && entrance?.framing == 0 { entrance = nil }
    } else {
      entrance = nil
    }

    MoveFinish.sample(f, into: &finish)
    let previous = fighters
    let orders = [next.orders.0, next.orders.1, next.orders.2, next.orders.3]
    let trainers =
      f.partner.partySize == 0
      ? nil
      : [
      "You", Duel.text(f.opponent.name).capitalized,
      Duel.text(f.partner.name).capitalized, Duel.text(f.opponentB.name).capitalized
    ]
    fighters = live.indices.map { Fighter($0, live[$0], orders[$0], trainer: trainers?[$0]) }
    for i in fighters.indices {
      let now = fighters[i].live
      if now.shownHP >= 0 {
        bars[i] = now.shownHP
      } else if !previous.indices.contains(i) || previous[i].identity != fighters[i].identity
        || previous[i].live.mon.hp != now.mon.hp {
        bars[i] = nil
      }
    }
    let changed = fighters.map(\.identity) != previous.map(\.identity)
      || f.reorder.active != state.battle.reorder.active
    let old = state
    state = next
    let menu = makePage()
    if changed || menu.mode != page?.mode || menu.owner != page?.owner ||
      menu.options != page?.options || menu.canAdvance != page?.canAdvance ||
      f.moveSlot != old.battle.moveSlot && menu.mode == .target ||
      f.levelBox.step != old.battle.levelBox.step && menu.mode == .growth ||
      f.waiting != old.battle.waiting || f.printerOwner != old.battle.printerOwner
    {
      generation &+= 1
      request = nil
    }
    page = menu
    stage(previous, old)
    return true
  }

  private func makePage() -> Page {
    let f = state.battle, owner = Int(f.owner), cursor = Int(f.cursor)
    let text = Duel.text(f.text).replacingOccurrences(of: "\n", with: " ")
      .trimmingCharacters(in: .whitespaces)
    switch Int(f.menu) {
    case BattleActionCursor:
      let titles = ["Fight", "Bag", "Pokémon", "Run"]
      let icons = ["burst.fill", "backpack.fill", "arrow.triangle.2.circlepath", "figure.run"]
      var detail = f.flags == BattlePalaceDouble ? "Fight · Auto move" : ""
      // Review only the player's committed command, never expose AI choices.
      if let partner = fighters[2].trainer, state.alive & 4 != 0 {
        detail = "With \(partner)’s \(fighters[2].name)"
      } else if owner == 2 {
        let lead = fighters[0], order = lead.order
        if order.kind == PairedAttack {
          detail = lead.name + " · " + Duel.text(lead.moves[Int(order.moveSlot)].name).capitalized
          if order.aim.nonzeroBitCount == 1 { detail += " → " + fighters[order.aim.trailingZeroBitCount].name }
        } else if order.kind == PairedSwitch {
          let incoming = withUnsafeBytes(of: f.parties.0.slots) {
            $0.loadUnaligned(fromByteOffset: Int(order.switchSlot) * MemoryLayout<BattleMon>.stride,
                             as: BattleMon.self)
          }
          detail = lead.name + " → " + Duel.text(incoming.nickname)
        }
      }
      return Page(mode: .action, owner: owner, cursor: cursor, title: fighters[owner].name,
                  detail: detail, options: titles.indices.map {
                    Option(index: $0, title: titles[$0], detail: "", symbol: icons[$0])
                  }, canBack: owner == 2 && state.alive & 1 != 0)
    case BattleMoveCursor:
      let fighter = fighters[owner]
      let moves = fighter.moves.enumerated().compactMap { i, m -> Option? in
        guard m.id != 0 else { return nil }
        return Option(index: i, title: Duel.text(m.name).capitalized, detail: "\(m.pp)/\(m.maxPP) PP",
                      symbol: "", type: Int(m.type))
      }
      var prompt = "Choose a move"
      if f.reorder.active, let held = moves.first(where: { $0.index == Int(f.moveSlot) }) {
        prompt = "Swap \(held.title) with…"
      }
      return Page(mode: .moves, owner: owner, cursor: cursor, title: fighter.name,
        detail: prompt, options: moves, canBack: true)
    case BattleTargetCursor:
      let move = fighters[owner].moves[Int(f.moveSlot)]
      let targets = [3, 1, 0, 2].filter { state.selectable & (1 << $0) != 0 }
      return Page(mode: .target, owner: owner, cursor: cursor, title: Duel.text(move.name).capitalized,
                  detail: "\(fighters[owner].name) → \(fighters[cursor].name)",
                  options: targets.map { id in
                    let position = id == 3 || id == 0 ? "Left" : "Right"
                    let ally = id % 2 == 0
                    let trainer = fighters[id].trainer ?? (ally ? "Ally" : "")
                    return Option(index: id, title: fighters[id].name,
                                  detail: trainer.isEmpty ? position : "\(trainer) · \(position)",
                                  symbol: ally ? "shield.fill" : "scope")
                  }, canBack: true)
    case BattleYesNoCursor:
      return Page(mode: .prompt, owner: owner, cursor: cursor, title: text,
        options: [
          Option(index: 0, title: "Yes", detail: "", symbol: "checkmark"),
          Option(index: 1, title: "No", detail: "", symbol: "xmark"),
        ], canBack: true)
    default:
      if let box = Duel.Growth(f) {
        let names = ["HP", "Atk", "Def", "Sp. Atk", "Sp. Def", "Speed"]
        let stats = zip(names, box.values).map { name, value in
          "\(name) \(box.totals || value < 0 ? "" : "+")\(value)"
        }
        let lines = [stats.prefix(3), stats.suffix(3)].map { $0.joined(separator: "    ") }
        return Page(mode: .growth, owner: -1, cursor: -1, title: "\(box.name)  Lv. \(box.level)",
                    detail: lines.joined(separator: "\n"), canAdvance: true)
      }
      var trainer = Duel.text(f.opponent.name).capitalized
      if f.opponentB.partySize != 0 {
        trainer += " & " + Duel.text(f.opponentB.name).capitalized
      }
      if let partner = fighters[2].trainer {
        trainer = "You & \(partner) vs. " + trainer
      }
      let recorded = f.flags & UInt32(BattleRecorded) != 0
      return Page(mode: .message, owner: -1, cursor: -1, title: text.isEmpty ? trainer : text,
        canBack: f.canStopRecord, canAdvance: !recorded && (f.waiting || f.printing))
    }
  }

  func select(_ touch: Touch) {
    guard let page else { return }
    switch touch {
    case .back: guard page.canBack else { return }
    case .advance: guard page.canAdvance else { return }
    case .reorder(let index):
      guard page.mode == .moves, page.options.count > 1, !state.battle.reorder.active,
        page.options.contains(where: { $0.index == index })
      else { return }
    case .choice(let index): guard page.options.contains(where: { $0.index == index }) else { return }
    }
    request = touch
    remaining = 18
  }

  // Read back the live cursor between edges. A cancelled, stalled or stale
  // route can never confirm the next battler's move. Physical input wins.
  func input(_ pad: Pad) -> Pad {
    if pad.keys | pad.taps | pad.digital != 0 {
      request = nil
      release = true
      return pad
    }
    if release { release = false; return pad }
    guard let page, let touch = request, remaining > 0 else { request = nil; return pad }
    // Enemy orders and a local partner choice can take multiple VBlanks.
    if page.mode == .action, battleChoosingOrders(state.alive) {
      return pad
    }
    remaining -= 1
    var result = pad
    // In Multi the first trainer throw can take several VBlanks before
    // the ROM polls B. The exit callback retires this page and request.
    if touch == .back && state.battle.canStopRecord {
      result.taps = 2
      return result
    }
    release = true
    request = nil
    switch touch {
    case .back: result.taps = 2
    case .advance: result.taps = 1
    case .choice(let goal), .reorder(let goal):
      let at = page.cursor
      if at == goal {
        result.taps = touch == .reorder(goal) ? 4 : 1
      } else {
        request = touch
        if page.mode == .target {
          result.taps = 32 // ROM cycles legal targets, skipping vacant positions
        } else if page.mode == .prompt || page.mode == .replacement {
          result.taps = at < goal ? 128 : 64
        } else if at == 1 && goal == 2 && !page.options.contains(where: { $0.index == 3 }) {
          result.taps = 32 // three moves, cross the top row first
        } else if at / 2 != goal / 2 {
          result.taps = at < goal ? 128 : 64
        } else {
          result.taps = at < goal ? 16 : 32
        }
      }
    }
    return result
  }

  // The partners are slightly staggered so a lunge passes the other lead.
  private static let grid = [V2(8.88, 16.70), V2(11.18, 13.28), V2(10.92, 16.92), V2(9.06, 13.06)]
  // A wide screen is short. There the leads stand further apart, the near pair
  // most, so every plate has clear ground over its own fighter.
  private static var spread: Float = 0
  static var marks: [V2] {
    grid.enumerated().map { i, p in
      i % 2 == 0 ? V2(10 + (p.x - 10) * (1 + spread * 1.3), p.y - spread * 0.3)
        : V2(10 + (p.x - 10) * (1 + spread * 0.5), p.y)
    }
  }
  static func home(_ i: Int) -> V2 { normalize(V2((10 - grid[i].x) * 0.46, i % 2 == 0 ? -1 : 1)) }
  private struct Motion {
    var release: Float = 0
    var exit: Float = 0
    var leaving = false
    var faint = false
    var impactAge: Float = 24
    var boost: Float = 0
    var facing: Float = 0
    var attention: Float = 0
    var burrow = Burrow()
  }

  private func stage(_ previous: [Fighter], _ old: PairedBattleFrame) {
    let f = state.battle
    let owner = Int(f.owner)
    effects.sample(state, fighters, old, previous)
    var cue = state.preview | state.aim
    // Spread damage and stat changes are serialized by the ROM. After the
    // wide move shot follow each affected controller, even for friendly fire.
    if cue == 0 && owner == -1 {
      for fighter in fighters where !fighter.live.fieldAnimation {
        switch Int(fighter.live.command) {
        case BattleHitAnimation, BattleHealthBar, BattleFaintAnimation, BattleStatusAnimation,
          BattleAnimation, BattleSwitchIn, BattleReturn:
          cue |= 1 << fighter.id
        default: break
        }
      }
    }
    if cue == 0 && owner == -1 { cue = effects.focus }
    focus = cue
    if cue == 0 && owner >= 0 { focus = 1 << owner }
    let multiple = cue.nonzeroBitCount > 1
    var aim = V2.zero
    if cue.nonzeroBitCount == 1 {
      aim = Self.grid[cue.trailingZeroBitCount] - V2(10, 15)
    } else if !multiple && owner >= 0 {
      aim = Self.grid[owner] - V2(10, 15)
    }
    pan += (aim - pan) * 0.105
    wide += ((multiple ? 1 : 0) - wide) * 0.13
    // Reveal the gap under a vault along the camera axis. Keep the same
    // aperture and pivot, including as the cartridge hands off to the bar.
    let depth = fighters.indices.compactMap { effects.direction($0) }.map { abs($0.y) }.max() ?? 0
    overhead += (smooth(depth, 0.77, 0.99) - overhead) * 0.067
    instances.removeAll(keepingCapacity: true)
    for i in fighters.indices {
      let actor = fighters[i], b = actor.live
      let prior = previous.isEmpty ? nil : previous[i]
      let same = prior?.identity == actor.identity
      let mask: UInt32 = 1 << i
      // A restore can land in the off half of Emerald's target blink.
      // Our ring carries that highlight, so keep the selected actor present.
      let seen = state.sprites & mask != 0 || selectedTarget == i
      let mark = Self.marks[i]
      let home = Self.home(i)
      var m = same ? motion[i] : Motion()
      if !same {
        m.facing = atan2(home.x, home.y)
        if previous.isEmpty && seen && state.entering & mask == 0 { m.release = 1 }
      }
      if b.absent {
        motion[i] = Motion()
        continue
      }
      if state.recalling & mask != 0 || state.fainting & mask != 0 {
        m.leaving = true
        m.faint = b.mon.hp == 0
      }
      if m.leaving {
        m.exit = min(1, m.exit + (m.faint ? 1 / 17 : 1 / 28))
      } else if m.release > 0 || (seen && (state.entering & mask != 0 || b.mon.hp > 0)) {
        // A restore can land on a blink within a hit animation. Resume
        // when the sprite becomes visible even without another send-out.
        m.release = min(1, m.release + 1 / 24)
      }

      let move = effects.direction(i)
      var facing = move ?? home
      if owner == i, let target = selectedTarget, i != target {
        facing = normalize(Self.marks[target] - mark)
      }
      let delta = atan2(facing.x, facing.y) - m.facing
      m.facing += atan2(sin(delta), cos(delta)) * 0.19
      m.attention += ((owner == i ? 1 : 0) - m.attention) * 0.14
      m.impactAge = min(24, m.impactAge + 1)
      m.boost *= 0.91
      m.burrow.advance(b, strike: effects.casting(i))
      if same, let prior {
        // HP and status changes belong to this identity. Never compare a
        // departing fighter's HP to its replacement, even in the same lane.
        if b.mon.hp < prior.live.mon.hp { m.impactAge = 0 }
        let boost =
          b.command == BattleAnimation && !b.fieldAnimation && prior.live.command != BattleAnimation
        if b.mon.hp > prior.live.mon.hp || b.mon.status != prior.live.mon.status || boost {
          m.boost = 1
        }
      }
      motion[i] = m
      guard m.release > 0, m.exit < 1 else { continue }
      let phase = Float((f.frame &+ transfer) % 7200) * (.pi / 45) + Float(i) * 1.9
      let breath = sin(phase)
      let arrive = m.release * m.release * (3 - 2 * m.release)
      let quit = m.exit * m.exit * (3 - 2 * m.exit)
      // Unattributed HP loss (weather, poison, recoil) has no attacker.
      let recoil: Float = move == nil && m.impactAge < 24
        ? sin(.pi * m.impactAge / 24) * exp(-m.impactAge * 0.11) * 2.65 : 0
      let lift = max(0, sin(.pi * arrive))
      let back = m.faint ? 0.08 * quit : 0.54 * quit
      let shift = 0.105 * m.attention - recoil * 0.14 - back - (1 - arrive) * 0.46
      var pose = Pose(position: mark + home * shift, yaw: m.facing)
      pose.scale = arrive * (1 - quit) * (1 + 0.009 * breath + 0.025 * m.attention)
      pose.lift = 0.38 * lift + (m.faint ? 0 : 0.38 * quit)
      pose.tilt = 0.018 * breath - 0.16 * recoil + (m.faint ? 0.85 * quit : 0)
      pose.flash = max(1 - arrive, 1 - m.impactAge / 7, 0.48 * m.boost, sin(.pi * quit))
      pose.action = SIMD4(recoil * 0.14, 0, 0.08 * breath, 0)
      pose.phase = phase
      pose.weight = 0.12
      effects.stage(&pose, actor, arrival: m.release, exit: m.exit, faint: m.faint)
      m.burrow.bury(&pose)
      Duel.forecast(b.forecastTick, &pose)
      instances.append(Instance(id: i, species: actor.species, pose: pose))
    }
  }

  // The text speed changes the length of the challenge. Start each toss on
  // the cartridge command, and open its ball on the actual sprite reveal.
  private struct Entrance {
    let resending: Bool
    var age: Float = 0
    var launch = [Int: Float]()
    var reveal = [Int: Float]()
    var throwAge: Float { launch[0].map { age - $0 } ?? 0 }
    var framing: Float { 1 - (resending ? smooth(throwAge, 17, 74) : smooth(throwAge, 33, 108)) }

    mutating func sample(_ next: PairedBattleFrame) {
      if age == 0 && next.entering != 0 { age = 290 }
      age += 1
      for i in 0..<4 {
        if next.entering & (1 << i) != 0 && launch[i] == nil { launch[i] = age }
        if next.sprites & (1 << i) != 0 && reveal[i] == nil { reveal[i] = age }
      }
    }
  }

  func stageThrow(_ grip: [[Float]], _ poses: inout [Int32: Pose]) {
    guard rendersBattle else { return }
    finish?.stagePair(&poses)
    guard grip.count >= 7 else { return }
    let walled = Encounter.Arena(trainer: -1, map: state.battle.origin) == .stoneArena
    let base = V2(9.55, walled ? 18 : 20.72)
    guard let entry = entrance else {
      // The short rock court keeps the player in the foreground. Keep
      // the settled pose through the menu and across checkpoint restores.
      if walled { poses[410] = Pose(position: base, yaw: 2.99, phase: 12) }
      return
    }
    // Plant the trainer just behind the pair. The camera passes the shoulder
    // as both balls separate and the near side takes its battle positions.
    // A replacement has one near-side throw and a shorter release.
    // Follow the command, even if the player advances the text early.
    let t = max(0, entry.throwAge - (entry.resending ? 0 : 16))
    let (hand, palm, drive) = Encounter.pitch(grip, base: base, angle: 2.99, t: t,
                                             clock: entry.age, poses: &poses)
    let split = state.battle.partner.partySize != 0
    let marks = Self.marks
    for i in [1, 3, 0, 2] where !entry.resending || i == 0 {
      let near = i % 2 == 0, held = i == 0 || (i == 2 && !split)
      // The shared starter mesh has three ball actors. Reuse the first
      // far ball only after the camera returns to the player for their throw.
      if i == 2 && entry.launch[0] == nil { continue }
      let slot: Int32 = near ? (i == 0 ? 401 : 402) : (i == 1 ? 402 : 403)
      guard held || entry.launch[i] != nil else { continue }
      let time = entry.age - (entry.launch[i] ?? entry.age)
      let after = entry.reveal[i].map { entry.age - $0 }
      if let after, after >= 10 { continue }

      // The two far-side commands can be simultaneous or one frame apart.
      // Their actual releases, like those of the near pair, are staggered.
      let delay: Float = entry.resending ? 30 : held ? 46 : near ? 72 : i == 1 ? 0 : 26
      if !held && time < delay && after == nil { continue }
      let duration: Float = entry.resending ? 19 : held ? (i == 0 ? 33 : 59) : near ? 33 : 20
      let u = after != nil ? 1 : min(1, max(0, time - delay) / duration)
      let target = marks[i]
      let side: Float = i == 3 ? -1 : 1
      let source = held ? hand + V2(i == 2 ? 0.12 : 0, 0)
        : target + V2(side * 2.18, near ? 1.94 : -1.16)
      let y = held ? palm - drive * 0.045 + (i == 2 ? -0.04 : 0) : 1.18
      let apex: Float = near ? (i == 0 ? 0.65 : 0.93) : 0.52
      let height = y + (0.72 - y) * u + 4 * apex * u * (1 - u)
      let open = smooth(after ?? -1, -1, 4)
      let handoff = i == 0 ? 1 : held ? smooth(time, 0, 7) : smooth(u, 0, 0.18)
      let fade = handoff * (1 - smooth(after ?? 0, 3, 10))
      let spin = (near ? 1 : -1) * u * 2 * Float.pi
      poses[slot] = Pose(position: source + (target - source) * u, lift: height,
        scale: 0.78 * fade, tilt: spin, flash: open,
        action: SIMD4<Float>(open, 0, 0, 0), yaw: spin)
    }
  }

  struct Camera {
    let eye: SIMD4<Float>
    let clip: simd_float4x4
    let viewport: CGRect
    let axis: SIMD3<Float>
    let projection: simd_float4x4

    // Rebuild a rigid view. Blending the projected matrices would shear
    // the formation and move the apparent centre on wide screens.
    func between(_ old: Camera, _ t: Float) -> Camera? {
      guard viewport == old.viewport, dot(axis, old.axis) > 0.95,
        simd_distance_squared(eye, old.eye) < 1
      else { return nil }
      let e = old.eye + (eye - old.eye) * t
      let z = normalize(old.axis + (axis - old.axis) * t)
      let x = normalize(cross(SIMD3<Float>(0, 1, 0), z))
      let y = cross(z, x)
      let origin = SIMD3(e.x, e.y, e.z)
      let view = simd_float4x4(rows: [
        SIMD4(x, -dot(x, origin)), SIMD4(y, -dot(y, origin)), SIMD4(z, -dot(z, origin)),
        SIMD4(0, 0, 0, 1),
      ])
      var lens = projection
      lens[0].x = old.projection[0].x + (projection[0].x - old.projection[0].x) * t
      lens[1].y = old.projection[1].y + (projection[1].y - old.projection[1].y) * t
      return Camera(eye: e, clip: lens * view, viewport: viewport, axis: z, projection: lens)
    }

    func project(_ p: V2, lift: Float = 0) -> CGPoint {
      let q = clip * SIMD4(p.x, lift, p.y, 1)
      return CGPoint(x: viewport.midX + viewport.width * CGFloat(q.x / q.w) * 0.5,
                     y: viewport.midY - viewport.height * CGFloat(q.y / q.w) * 0.5)
    }
  }

  // Same perspective as Frame.compose. Off-axis projection keeps the entire
  // formation in the clear space between vitals and controls, including Duo.
  func camera(in stage: CGRect, viewport: CGRect) -> Camera {
    typealias V3 = SIMD3<Float>
    typealias V4 = SIMD4<Float>
    let aspect = Float(stage.width / max(1, stage.height))
    let across = smooth(aspect, 1.5, 2.3)
    Self.spread = across
    // Longer on a wide screen, which would otherwise see past the arena.
    // The rock arena has a wall in front, so there the camera stays inside it.
    let walled = Encounter.Arena(trainer: -1, map: state.battle.origin) == .stoneArena
    var lens = 2.58 + (walled ? 0.62 : 1.62) * across
    var center = V3(10 + pan.x * 0.14, 0.46 - 0.51 * across, 15 + pan.y * 0.105)
    let rise = 0.89 - 0.24 * across + wide * 0.11 + overhead * 0.38
    var z = normalize(V3(-0.12 + 0.15 * across + pan.x * 0.065, rise, 1))
    let near = 5.75 + (walled ? 0.97 : 2.86) * across
    var distance = max(near, 6.15 / max(0.2, aspect)) + wide * 0.48
    // Android: come closer when all of them are small.
    let tallest = instances.map { Self.tall[$0.id] }.max() ?? 1.24
    distance *= 0.76 + 0.24 * smooth(tallest, 0.45, 1.3)
    if let entry = entrance, entry.framing > 0 {
      let k = entry.framing
      let pull = smooth(entry.age, 0, entry.resending ? 112 : 380)
      let draw = entry.resending ? smooth(entry.throwAge, 0, 48) : smooth(entry.age, 80, 295)
      // Push off the trainer's shoulder, then widen for both far-side arrivals.
      let depth: Float = walled ? 17.34 - 1.43 * draw : 19.97 - 2.63 * draw
      let focus = V3(9.62 + 0.38 * draw, 1.12 - 0.47 * draw, depth)
      center += (focus - center) * k
      let slope: Float = (walled ? 0.52 : 0.23) + 0.27 * draw
      let shoulder = normalize(V3(-0.56 + 0.46 * pull, slope, 1))
      z = normalize(z + (shoulder - z) * k)
      let close = (3.45 + 0.93 * across) * (1 - draw) + max(5.92, distance) * draw
      distance += (close - distance) * k
      if walled {
        // Widen the lens instead of backing through the foreground boulders.
        let room = min(1, (19.51 - center.z) / (z.z * distance))
        let zoom = 1 - smooth(k, 0, 0.4) * (1 - room)
        distance *= zoom
        lens *= zoom
      }
    }
    let x = normalize(cross(V3(0, 1, 0), z)), y = cross(z, x)
    let eye = center + z * distance
    let view = simd_float4x4(rows: [
      V4(x, -dot(x, eye)), V4(y, -dot(y, eye)), V4(z, -dot(z, eye)), V4(0, 0, 0, 1)
    ])
    // A jumping rear fighter can graze the top of a short landscape stage.
    // Ease off the lens over its outer 6%. This leaves the resting composition
    // alone and keeps both ends of the body visible through a moving shot.
    var extent: Float = 0
    for actor in instances {
      let p = actor.pose
      for lift in [p.lift, p.lift + p.scale * Self.tall[actor.id]] {
        let q = view * V4(p.position.x, lift, p.position.y, 1)
        guard q.z < -0.1 else { continue }
        extent = max(extent, abs(q.y) * lens / -q.z)
        // Android: nor may a wide one stand outside at the side.
        extent = max(extent, (abs(q.x) + 0.8 * p.scale * Self.half[actor.id]) * lens / -q.z / max(0.2, aspect))
      }
    }
    if extent > 0.94 {
      let excess = extent - 0.94
      lens *= (0.94 + 0.03 * excess / (0.05 + excess)) / extent
    }
    let w = max(1, viewport.width), h = max(1, viewport.height)
    let sx = lens * Float(stage.height / w), sy = lens * Float(stage.height / h)
    let ox = Float((viewport.midX - stage.midX) * 2 / w)
    let oy = Float((stage.midY - viewport.midY) * 2 / h)
    let projection = simd_float4x4(rows: [
      V4(sx, 0, ox, 0), V4(0, sy, oy, 0), V4(0, 0, -1.002, -0.1), V4(0, 0, -1, 0)
    ])
    return Camera(
      eye: V4(eye, 2), clip: projection * view, viewport: viewport, axis: z, projection: projection)
  }
}

// All coordinates are in the HUD's bounds. Keep the same camera aperture
// across menu changes so backing out of a target cannot jerk the framing.
struct PairedLayout {
  let field, stage, tray, heading, original, back: CGRect
  let wide, split: Bool

  init?(_ layout: Layout, safe: CGRect) {
    let screen = layout.screen.intersection(safe).insetBy(dx: 8, dy: 5)
    split = layout.mode == .book || layout.mode == .table
    let controls = split ? layout.deck.intersection(safe).insetBy(dx: 10, dy: 8) :
      safe.insetBy(dx: 9, dy: 5)
    guard controls.width >= 260, controls.height >= 140, screen.width >= 260 else { return nil }
    wide = controls.width >= 510 && controls.height < 525
    let width = min(controls.width, wide ? 748 : 510)
    let height: CGFloat = wide ? 101 : min(177, max(140, controls.height * 0.27))
    let box = CGRect(x: controls.midX - width / 2, y: controls.maxY - height,
                     width: width, height: height)
    original = CGRect(x: box.minX, y: box.minY, width: 44, height: 44)
    back = CGRect(x: box.maxX - 44, y: box.minY, width: 44, height: 44)
    heading = CGRect(x: box.minX + 46, y: box.minY, width: width - 92, height: 44)
    tray = CGRect(x: box.minX, y: box.minY + 45, width: width, height: height - 45)
    let bottom = split ? screen.maxY : min(screen.maxY, box.minY - 4)
    field = CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: bottom - screen.minY)
    guard field.height >= 150 else { return nil }
    // Leave the far pair room for the plates over their heads.
    let top = min(62, field.height * 0.2)
    let stageHeight = field.height - top - 4
    guard stageHeight >= 110 else { return nil }
    // Keep the near pair's send-out inside the bottom edge on short portrait screens.
    let stageWidth = layout.mode == .portrait ? min(field.width, stageHeight) : field.width
    stage = CGRect(x: field.midX - stageWidth / 2, y: field.minY + top,
                   width: stageWidth, height: stageHeight)
  }

  func button(_ i: Int, count: Int) -> CGRect {
    let rows = wide || count <= 2 ? 1 : 2
    let cols = (count + rows - 1) / rows
    let w = (tray.width + 5) / CGFloat(cols), h = (tray.height + 5) / CGFloat(rows)
    let centered = rows == 2 && count == 3 && i == 2
    return CGRect(x: centered ? tray.midX - (w - 5) / 2 : tray.minX + CGFloat(i % cols) * w,
                  y: tray.minY + CGFloat(i / cols) * h, width: w - 5, height: h - 5)
  }
}

#if canImport(UIKit)
import UIKit

private func pairInk(_ rgb: Int, _ alpha: CGFloat = 1) -> UIColor {
  UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
          blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

private func pairLabel(_ size: CGFloat, _ strong: Bool = false) -> UILabel {
  let label = UILabel()
  label.font = strong ? UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size)
    ?? .systemFont(ofSize: size, weight: .heavy) : .monospacedDigitSystemFont(ofSize: size, weight: .bold)
  label.adjustsFontSizeToFitWidth = true
  label.minimumScaleFactor = 0.62
  label.textColor = pairInk(0xfffae7)
  return label
}

// Slanted ink silhouettes have rectangular hit areas. The amber edge and
// notched pointer stay legible without color or motion.
private final class PairedTile: UIControl {
  private let name = pairLabel(20, true), line = pairLabel(12)
  private let icon = UIImageView()
  private var lit = false
  private var accent = 0x82f3cc
  private var choice: PairedBattle.Option?
  private var key: UInt64 = 0
  private var armed: UInt64?
  var activate: ((UInt64) -> Void)?
    var reorder: ((UInt64) -> Void)?
    let hold = UILongPressGestureRecognizer()
    @objc private func beginSwap(_ press: UILongPressGestureRecognizer) {
      guard press.state == .began, let armed else { return }
      self.armed = nil
      reorder?(armed)
    }

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    contentMode = .redraw
    isAccessibilityElement = true
    icon.contentMode = .scaleAspectFit
      hold.addTarget(self, action: #selector(beginSwap(_:)))
      addGestureRecognizer(hold)
    for v in [icon, name, line] { v.isUserInteractionEnabled = false; addSubview(v) }
    addAction(UIAction { [weak self] _ in self?.armed = self?.key }, for: .touchDown)
    addAction(UIAction { [weak self] _ in
      guard let self, let armed else { return }
      self.armed = nil
      activate?(armed)
    }, for: .touchUpInside)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func accessibilityActivate() -> Bool {
    guard isEnabled else { return false }
    activate?(key)
    return true
  }

  override var isHighlighted: Bool {
    didSet {
      guard !UIAccessibility.isReduceMotionEnabled else { return }
      UIView.animate(withDuration: isHighlighted ? 0.07 : 0.23, delay: 0,
                     options: [.allowUserInteraction, .beginFromCurrentState]) {
        self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.95, y: 0.95) : .identity
      }
    }
  }

  func show(_ item: PairedBattle.Option, selected: Bool, generation: UInt64) {
    key = generation
    guard item != choice || lit != selected else { return }
    choice = item
    let hues = [0xd8cdc0, 0xff865e, 0xa6caff, 0xdba0ff, 0xeab974, 0xefd281,
                0xd1ed73, 0xb29eff, 0xc1d7e5, 0xe0e4e8, 0xff9051, 0x77ceff,
                0x83ed97, 0xffdd58, 0xff98bd, 0x95f6ff, 0xa799ff, 0xcab1a1]
    accent = item.type.flatMap { hues.indices.contains($0) ? hues[$0] : nil }
      ?? (item.symbol == "shield.fill" ? 0x83f7d0 : 0xffcf73)
    icon.image = item.symbol.isEmpty ? nil : UIImage(systemName: item.symbol)
    icon.tintColor = pairInk(accent)
    name.text = item.title
    line.text = item.detail
    line.textColor = pairInk(accent)
    accessibilityLabel = item.title
    accessibilityValue = item.detail
    accessibilityTraits = selected ? [.button, .selected] : .button
    illuminate(selected)
  }

  private func illuminate(_ on: Bool) {
    lit = on
    name.textColor = pairInk(lit ? 0xffdc82 : 0xfffae7)
    setNeedsLayout()
    setNeedsDisplay()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let w = bounds.width, h = bounds.height
    let x: CGFloat = lit ? 17 : 12
    let d: CGFloat = icon.image == nil || w < 121 ? 0 : 21
    icon.frame = CGRect(x: x, y: (h - d) / 2, width: d, height: d)
    let start = x + (d > 0 ? d + 6 : 0)
    let detail = line.text?.isEmpty == false
    name.frame = CGRect(x: start, y: detail ? h / 2 - 20 : 0, width: w - start - 11,
                        height: detail ? 23 : h)
    line.frame = CGRect(x: start, y: h / 2 + 2, width: w - start - 11, height: 17)
  }

  override func draw(_ rect: CGRect) {
    let w = bounds.width, h = bounds.height
    let swash = UIBezierPath()
    swash.move(to: CGPoint(x: 7, y: 3))
    swash.addQuadCurve(to: CGPoint(x: w - 1, y: 1), controlPoint: CGPoint(x: w * 0.67, y: 0))
    swash.addLine(to: CGPoint(x: w - 6, y: h * 0.72))
    swash.addLine(to: CGPoint(x: w - 3, y: h * 0.66))
    swash.addLine(to: CGPoint(x: w - 9, y: h - 3))
    swash.addQuadCurve(to: CGPoint(x: 1, y: h - 1), controlPoint: CGPoint(x: w * 0.22, y: h))
    swash.addLine(to: CGPoint(x: 6, y: h * 0.27))
    swash.addLine(to: CGPoint(x: 3, y: h * 0.31))
    swash.close()
    pairInk(lit ? 0x263750 : 0x091827, 0.94).setFill()
    swash.fill()
    pairInk(lit ? 0xffcf60 : accent, lit ? 0.99 : 0.35).setStroke()
    swash.lineWidth = lit ? 1.9 : 0.8
    swash.stroke()
    if lit {
      let mark = UIBezierPath()
      mark.move(to: CGPoint(x: 7, y: h / 2 - 7))
      mark.addLine(to: CGPoint(x: 14, y: h / 2))
      mark.addLine(to: CGPoint(x: 6, y: h / 2 + 7))
      pairInk(0xffcf60).setFill()
      mark.fill()
    }
  }
}

final class PairedBattleHUD: UIView {
  var original: (() -> Void)?
  private weak var model: PairedBattle?
  private let cards = (0..<4).map { _ in StagePlate() }
  private let board = StageBoard()
  private let options = (0..<4).map { _ in PairedTile() }
  private let rings = (0..<4).map { _ in CAShapeLayer() }
  private let wash = CAGradientLayer()
  private let back = UIButton(type: .system), video = UIButton(type: .system)
  private let advance = UIButton(type: .custom)
  private let title = pairLabel(21, true), detail = pairLabel(13)
  private let feedback = UIImpactFeedbackGenerator(style: .soft)
  private var layout: PairedLayout?
  private var viewport = CGRect.zero
  private var page: PairedBattle.Page?
  private var generation: UInt64?
  private var pressed: UInt64?
  var stage: CGRect { layout?.stage ?? .zero }

  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    wash.colors = [pairInk(0x031326, 0).cgColor, pairInk(0x041523, 0.86).cgColor,
                   pairInk(0x051525, 0.97).cgColor]
    wash.locations = [0, 0.44, 1]
    layer.addSublayer(wash)
    for i in cards.indices {
      let ring = rings[i]
      ring.lineWidth = 2.4
      ring.lineCap = .round
      ring.lineDashPattern = [14, 5]
      ring.shadowRadius = 4
      ring.shadowOpacity = 0.7
      ring.shadowOffset = .zero
      ring.isHidden = true
      layer.insertSublayer(ring, at: 0)  // on the ground, under every plate
      let card = cards[i], button = options[i]
      card.press = { [weak self] in
        guard let self, let generation else { return }
        send(.choice(i), key: generation)
      }
      button.activate = { [weak self] key in
        guard let self, let page, page.options.indices.contains(i) else { return }
        send(.choice(page.options[i].index), key: key)
      }
        button.reorder = { [weak self] key in
          guard let self, let page, page.options.indices.contains(i) else { return }
          send(.reorder(page.options[i].index), key: key)
        }
      addSubview(card)
      addSubview(button)
    }
    for (item, icon, label) in [(video, "gamecontroller.fill", "Original screen"),
                                (back, "arrow.uturn.backward", "Back")] {
      item.setImage(UIImage(systemName: icon), for: .normal)
      item.accessibilityLabel = label
      item.tintColor = pairInk(0xfff4dc)
      addSubview(item)
    }
    for label in [title, detail] {
      label.textAlignment = .center
      label.numberOfLines = 2
      addSubview(label)
    }
    detail.textColor = pairInk(0x94f7ce)
    addSubview(advance)
    advance.accessibilityLabel = "Continue"
    advance.setImage(UIImage(systemName: "chevron.down"), for: .normal)
    advance.tintColor = pairInk(0xffd563)
    advance.contentHorizontalAlignment = .trailing
    advance.contentVerticalAlignment = .bottom
    video.addAction(UIAction { [weak self] _ in self?.original?() }, for: .touchUpInside)
    for button in [back, advance] {
      button.addAction(UIAction { [weak self] _ in self?.pressed = self?.generation }, for: .touchDown)
      button.addAction(UIAction { [weak self, weak button] _ in
        guard let self else { return }
        let key = UIAccessibility.isVoiceOverRunning ? generation : pressed
        if let key { send(button === back ? .back : .advance, key: key) }
        pressed = nil
      }, for: .touchUpInside)
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  var plated = false  // The touch controls show the way to the original picture
  private func send(_ touch: PairedBattle.Touch, key: UInt64) {
    guard let model, model.generation == key, generation == key else { return }
    model.select(touch)
    feedback.impactOccurred(intensity: 0.56)
  }

  @discardableResult
  func arrange(_ config: Layout, safe: CGRect) -> Bool {
    viewport = config.screen
    layout = PairedLayout(config, safe: safe)
    if layout == nil { update(nil) }
    setNeedsLayout()
    return layout != nil
  }

  func update(_ battle: PairedBattle?) {
    guard let battle, let next = battle.page, layout != nil else {
      if !isHidden {
        for ring in rings { ring.removeAllAnimations(); ring.isHidden = true }
      }
      model = nil
      isHidden = true
      generation = nil
      pressed = nil
      page = nil
      return
    }
    let entering = page?.mode != next.mode || page?.owner != next.owner
    let repaint = page != next || generation != battle.generation
    model = battle
    isHidden = false
    page = next
    generation = battle.generation
    if repaint {
      title.text = next.title
      title.textColor = pairInk(next.options.isEmpty ? 0xfffae7 : 0xffd670)
      detail.text = next.detail
      back.isHidden = !next.canBack
      advance.isHidden = !next.canAdvance
      advance.accessibilityValue = next.title
      for (i, tile) in options.enumerated() {
        tile.isHidden = !next.options.indices.contains(i)
        guard !tile.isHidden else { continue }
        let item = next.options[i]
        tile.accessibilityIdentifier = "Paired \(next.mode) \(item.index)"
          let movable =
            next.mode == .moves && !battle.state.battle.reorder.active && next.options.count > 1
          tile.hold.isEnabled = movable
          tile.accessibilityHint = movable ? "Touch and hold to reorder" : nil
        tile.show(item, selected: item.index == next.cursor, generation: battle.generation)
      }
      setNeedsLayout()
      if entering && !UIAccessibility.isReduceMotionEnabled {
        layoutIfNeeded()
        for (i, v) in ([title, detail] as [UIView] + options).enumerated() where !v.isHidden {
          let reveal = CABasicAnimation(keyPath: "transform.translation.x")
          reveal.fromValue = -22
          reveal.toValue = 0
          reveal.duration = 0.24
          reveal.timingFunction = CAMediaTimingFunction(name: .easeOut)
          let fade = CABasicAnimation(keyPath: "opacity")
          fade.fromValue = 0
          fade.toValue = 1
          fade.duration = 0.15
          let group = CAAnimationGroup()
          group.animations = [fade, reveal]
          group.duration = 0.24
          group.beginTime = CACurrentMediaTime() + Double(i) * 0.018
          group.fillMode = .backwards
          v.layer.add(group, forKey: "reveal")
        }
      }
    }
    hang(battle)
    markTargets()
  }

  private func hang(_ battle: PairedBattle) {
    guard let layout, battle.rendersBattle else {
      board.reset()
      for card in cards { card.isHidden = true }
      return
    }
    let camera = battle.camera(in: layout.stage, viewport: viewport)
    let items = cards.indices.map { i -> StageBoard.Item in
      let fighter = battle.fighters[i], card = cards[i], bit: UInt32 = 1 << i
      card.isUserInteractionEnabled = battle.state.selectable & bit != 0
      card.show(battle.card(i), identity: "\(fighter.identity)", selected: battle.focus & bit != 0)
      let mark = PairedBattle.marks[i]
      let home = PairedBattle.home(i)
      let perch = BattleStage.perch(BattleStage.resting(Int32(12000 + i), fighter.species, nil), at: mark, facing: home,
                                    size: BattleStage.sizes[Int32(12000 + i)] ?? 1, reach: 72) {
        camera.project(V2($0.x, $0.z), lift: $0.y)
      }
      let present = !fighter.live.absent && battle.instances.contains { $0.id == i }
      return StageBoard.Item(plate: card, crown: perch?.crown, face: perch?.face, body: perch?.body,
                             visible: present && (card.stirring || !battle.effects.away(i)))
    }
    board.settle(items, in: layout.field, calm: battle.effects.performer != nil, quiet: UIAccessibility.isReduceMotionEnabled)
  }

  private func markTargets() {
    guard let battle = model, let layout else { return }
    let camera = battle.camera(in: layout.stage, viewport: viewport)
    let quiet = UIAccessibility.isReduceMotionEnabled
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (i, ring) in rings.enumerated() {
      guard battle.focus & (1 << i) != 0,
            let actor = battle.instances.first(where: { $0.id == i }) else {
        ring.isHidden = true
        continue
      }
      ring.isHidden = false
      ring.frame = bounds
      let color = pairInk(battle.selectedTarget == i ? 0xffd65b : i % 2 == 0 ? 0x8cffda : 0xff8d76)
      ring.strokeColor = color.cgColor
      ring.shadowColor = color.cgColor
      ring.fillColor = color.withAlphaComponent(0.09).cgColor
      let center = camera.project(actor.pose.position)
      let edge = camera.project(actor.pose.position + V2(0.51, 0))
      let radius = max(17, abs(edge.x - center.x))
      ring.path = UIBezierPath(ovalIn: CGRect(x: center.x - radius, y: center.y - radius * 0.38,
                                             width: radius * 2, height: radius * 0.76)).cgPath
      if quiet {
        ring.removeAnimation(forKey: "orbit")
      } else if ring.animation(forKey: "orbit") == nil {
        let orbit = CABasicAnimation(keyPath: "lineDashPhase")
        orbit.fromValue = 0
        orbit.toValue = -19
        orbit.duration = 0.92
        orbit.repeatCount = .infinity
        ring.add(orbit, forKey: "orbit")
      }
    }
    CATransaction.commit()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let layout, let page else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    var shade = CGRect(x: layout.tray.minX - 10, y: layout.heading.minY - 60,
                       width: layout.tray.width + 20, height: layout.tray.height + 115)
    // On a wide screen the tray is narrower than the field. A shade cut off
    // beside it reads as a box, so carry it to both edges.
    if layout.wide && !layout.split { (shade.origin.x, shade.size.width) = (bounds.minX, bounds.width) }
    // Run off the bottom edge instead of ending in a strip of field.
    if shade.maxY > bounds.maxY - 60 { shade.size.height = max(shade.height, bounds.maxY - shade.minY) }
    wash.frame = shade
    CATransaction.commit()
    let count = page.options.count
    for i in page.options.indices {
      options[i].frame = layout.button(i, count: count)
    }
    video.frame = layout.original
    video.isHidden = plated
    back.frame = layout.back
    let box = count == 0 ? layout.tray.insetBy(dx: 15, dy: 0) : layout.heading
    if page.detail.isEmpty {
      title.frame = box
      detail.frame = .zero
    } else if page.mode == .growth {
      title.frame = layout.heading
      detail.frame = box
    } else {
      title.frame = CGRect(x: box.minX, y: box.minY, width: box.width, height: 25)
      detail.frame = CGRect(x: box.minX, y: box.minY + 24, width: box.width, height: 19)
    }
    advance.frame = layout.tray
    markTargets()
  }
}
#endif
