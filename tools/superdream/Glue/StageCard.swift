import Foundation

// What the cartridge prints in one health box.
struct StageCard: Equatable {
  var name = ""
  var owner: String?       // named only when four trainers share the field
  var gender: Int32 = 0
  var level: Int32 = 1, hp: Int32 = 1, maxHP: Int32 = 1
  var condition = ""
  var experience: Float?   // the player's own fighters
  var ally = true
  var seat: String?        // spoken place in a double battle

  static func condition(_ status: UInt32) -> String {
    if status & 7 != 0 { return "SLP" }
    if status & 0x88 != 0 { return "PSN" }
    if status & 16 != 0 { return "BRN" }
    if status & 32 != 0 { return "FRZ" }
    if status & 64 != 0 { return "PAR" }
    return ""
  }
  var spokenValue: String {
    var parts = [seat ?? (ally ? "Ally" : "Opponent")]
    if gender > 0 { parts.append(gender == 1 ? "male" : "female") }
    parts.append("level \(level)")
    parts.append("\(hp) of \(maxHP) HP")
    let words = ["SLP": "asleep", "PSN": "poisoned", "BRN": "burned", "FRZ": "frozen", "PAR": "paralyzed",
                 "CNF": "confused", "BIDE": "biding", "FOCUS": "focused"]
    if !condition.isEmpty { parts.append(words[condition] ?? condition) }
    if let experience { parts.append("\(Int(experience * 100)) percent to the next level") }
    return parts.joined(separator: ", ")
  }
}

