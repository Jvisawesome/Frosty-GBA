import simd
typealias L3 = SIMD3<Float>
typealias L4 = SIMD4<Float>
// Stand-in until the Groudon, Kyogre and Rayquaza scene is brought over.
struct LegendState {
  var seconds: Float = 0, rock: Float = 1, heat: Float = 0.8
  var waves: Float = 1, level: Float = 0.85, calm: Float = 0
  var hole = L4(31, 45.5, 0, 0), bolt = L4(31, 18, 40, 0)
  var flash: Float = 0, above: Float = 0, rain: Float = 1, mist: Float = 1, wind: Float = 1
  var dawn: Float = 0, home: Float = 0, shore: Float = 0, sea: Float = 1
}
