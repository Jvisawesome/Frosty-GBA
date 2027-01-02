import Foundation
import simd
var content: URL { EmeraldGeneration.root }
typealias V2 = SIMD2<Float>
let directions: [(SIMD2<Int32>, Int32)] = [
  (.init(0, 1), 128), (.init(0, -1), 64), (.init(-1, 0), 32), (.init(1, 0), 16),
]

struct Pad {
  var keys: Int32 = 0, taps: Int32 = 0
  var stick = V2.zero
  var digital: Int32 {
    guard simd_length(stick) > 0.42 else { return 0 }
    return abs(stick.x) > abs(stick.y) ? (stick.x > 0 ? 16 : 32) : (stick.y > 0 ? 128 : 64)
  }
}

enum Presentation {
  case original
  case town(V2, [Int32: Pose])
}
protocol GameProfile: AnyObject {
  var presentation: Presentation { get }
  var areaName: String? { get }
  func sample()
  func tick(_ pad: Pad, original: Bool)
}
extension GameProfile { var areaName: String? { nil } }
