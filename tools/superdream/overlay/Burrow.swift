import simd
import Foundation

// Dig keeps its user under the field for a whole turn. The cartridge says so
// with one status bit, so nothing here has to follow the script. The second
// turn's performance digs again: stay out of sight until it is below too.
struct Burrow {
  private(set) var depth: Float = 0
  private var idle = 0, hidden = 0, owner: UInt64 = 0

  mutating func advance(_ battler: BattleBattler, strike: BattleBeat?) {
    let identity = UInt64(battler.mon.personality) << 32 | UInt64(battler.mon.trainerID)
    if identity != owner { (depth, idle, hidden, owner) = (0, 0, 0, identity) }
    let up: Float = 1 / 17
    // Doubles perform the digging on the first turn too. If that has already
    // put it below, it must not come up again only to dive a second time.
    let digging = strike?.move == .dig && strike?.missed == false && (strike?.performanceAge ?? 0) >= 49
    hidden = digging ? 60 : max(0, hidden - 1)
    if battler.mon.hp == 0 {
      depth = max(0, depth - up)
    } else if battler.status3 & 0x80 != 0 {
      depth = hidden > 0 && depth < 1 ? 1 : min(1, depth + 1 / 36)
      idle = 0
    } else if depth > 0 {
      idle += 1
      if let strike, strike.move == .dig {
        if strike.missed { depth = max(0, depth - up) } else if strike.performanceAge >= 49 { depth = 0 }
      } else if idle > 110 {
        depth = max(0, depth - up) // it never got to strike
      }
    }
  }

  // A hop, then head first through the turf.
  func bury(_ pose: inout Pose) {
    guard depth > 0 else { return }
    let dive = smooth(depth, 0.24, 0.62)
    pose.lift += 0.24 * sin(.pi * smooth(depth, 0, 0.5)) - 1.1 * smooth(depth, 0.34, 1)
    pose.tilt += 1.5 * dive
    pose.scale *= 1 - smooth(depth, 0.82, 1)
  }
}
