import simd
import Foundation

enum BerryPlant {
  static func draw(
    _ plot: FieldProp, motion: BerryMotion, packs: [String: URL], branches: [[Float]],
    poses: inout [Int32: Pose], result: inout [Int32: URL]
  ) {
    let center = V2(Float(plot.x), Float(plot.z))
    let wet = plot.watered > 0 && plot.stage == motion.stage
    let name = "plot-\(motion.stage)" + (wet ? "-wet" : "")
    guard let model = packs[name] else { return }
    let key = 1000 + plot.id
    result[key] = model
    poses[key] = Pose(position: center, yaw: 0)

    if motion.stage == 5, plot.stage == 5, let fruit = packs["fruit-\(plot.berry)"] {
      for (i, point) in branches.prefix(Int(plot.yieldCount)).enumerated() {
        let slot = 2000 + plot.id * 16 + Int32(i)
        result[slot] = fruit
        poses[slot] = Pose(
          position: center + V2(point[0], point[2]), lift: point[1], yaw: point[3])
      }
    }

    // The small blue and gold lathed shapes already have a painted highlight.
    // Keep their instances separate from the yield and the map actor slots.
    guard motion.pour > 0 || motion.sparkle > 0 else { return }
    let pouring = motion.pour > 0
    guard let bead = packs[pouring ? "fruit-22" : "fruit-5"] else { return }
    let forward = V2(Float(motion.dx), Float(motion.dz))
    let side = V2(-forward.y, forward.x)
    for i in 0..<8 {
      let slot = -16 * plot.id - Int32(i)
      let angle = Float(i) * 2.4
      let pose: Pose
      if pouring {
        // One fan per arm stroke, falling from the player's side to the roots.
        let t = Float((Int(motion.pour) - 1 + 2 * i) % 16) / 16
        let offset = forward * (0.88 * t - 0.64) + side * (0.38 * t * sin(angle))
        let height = 0.84 + 0.51 * t - 1.25 * t * t
        pose = Pose(position: center + offset, lift: height, scale: 0.26, yaw: angle)
      } else {
        // Stagger glints around the crown while the cartridge blinks the tree.
        let t = (Float((Int(motion.sparkle) + 5 * i) % 32) + 0.5) / 32
        let reach: Float = motion.stage >= 4 ? 0.62 : 0.36
        let offset = V2(cos(angle), sin(angle)) * (reach + 0.14 * t)
        let height = reach * (0.48 + 1.8 * t)
        pose = Pose(position: center + offset, lift: height, scale: 0.4 * sin(.pi * t), yaw: angle)
      }
      result[slot] = bead
      poses[slot] = pose
    }
  }
}
