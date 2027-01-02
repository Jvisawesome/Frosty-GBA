// How big they are. The packs draw every species at nearly the same size; here each one stands as tall
// as the Pokédex says, next to the other. Only the smallest and the largest are drawn in a little.
import Foundation
import simd

enum Stature {
  typealias V = SIMD3<Float>
  /// What a species was scaled by, once its model has been measured.
  nonisolated(unsafe) static var known = [Int32: Float]()
  static func of(_ species: Int32) -> Float { known[species] ?? 1 }

  // For these the Pokédex gives the length. Coiled or reared up, this much of it is height. By national number.
  private static let coiled: [Int32: Float] = [
    23: 0.40, 24: 0.50, 95: 0.50, 130: 0.55, 147: 0.40, 148: 0.50, 162: 0.50, 208: 0.48, 264: 1, 336: 0.45, 350: 0.45,
    367: 0.60, 368: 0.60, 384: 0.60, 131: 0.90, 206: 0.50, 211: 1, 249: 0.95,
  ]
  // And these are measured from end to end.
  private static let long: Set<Int32> = [
    86, 87, 118, 119, 134, 170, 171, 226, 318, 319, 321, 339, 340, 349, 369, 380, 381, 382,
  ]

  /// Metres as units of the scene. The player's own figure is 1.5 m and about 1.6 units.
  static func units(_ metres: Float) -> Float {
    let m = metres <= 2.2 ? metres : 2.2 + 1.35 * log(metres / 2.2)
    return (1.08 * 1.08 * m * m + 0.30 * 0.30).squareRoot()
  }

  static func scale(_ heightDm: Int, national: Int32, crown: Float, low: V, high: V) -> Float {
    let size = high - low
    guard heightDm > 0, size.y > 0.05 else { return 1 }
    let metres = Float(heightDm) / 10
    // Wings and fins over the head are not part of the height.
    let tall = max(0.6 * size.y, min(size.y, crown - low.y))
    var s: Float
    if long.contains(national) { s = units(metres) / max(size.x * 0.9, size.y, size.z) }
    else { s = units(metres * (coiled[national] ?? 1)) / tall }
    // Flat and long bodies: what the Pokédex calls height is then closer to their length.
    if !long.contains(national), coiled[national] == nil { s = min(s, 1.75 * units(metres) / max(size.x, size.z)) }
    // Both have to fit their side of the field.
    s = min(s, 5.2 / max(size.x, 0.1), 5.2 / max(size.z, 0.1))
    return min(4, max(0.2, s))
  }

  static func grow(_ bones: [simd_float4x4], _ s: Float) -> [simd_float4x4] {
    if s == 1 { return bones }
    let m = simd_float4x4(diagonal: SIMD4(s, s, s, 1))
    return bones.map { m * $0 }
  }
}
