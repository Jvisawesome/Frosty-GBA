// The one table of superdream's ArtworkCheck.swift that its model importer needs.
enum ArtworkCheck {
  static let singleRoot: Set<Int> = [
    32, 37, 41, 63, 66, 72, 73, 74, 76, 85, 97, 111, 120, 121, 195, 203, 217, 218, 227, 234, 240, 278, 279, 281,
    286, 287, 289, 290, 295, 305, 308, 309, 310, 314, 315, 316, 317, 318, 320, 322,
    329, 331, 332, 335, 336, 337, 338, 339, 340, 342, 343, 352, 355, 356, 358, 359, 363, 364, 365, 366,
    368, 369, 371, 372, 376, 380, 383, 384, 385, 397, 404, 408, 409
  ]
  static func requiresSingleRoot(_ species: Int, count: Int) -> Bool {
    singleRoot.contains(species) || species == 410 && count == 38
      || (species == 280 || species == 283) && count == 31
  }
}
