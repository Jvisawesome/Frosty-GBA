// Embedded colors and sampler transforms. Never open external images.
import Foundation
import simd

extension GLB {
  public struct Texture {
    public let image: Int
    public let mirrorX, mirrorY: Bool
    let cutoff: Float?
    public fileprivate(set) var materials = [String]()

    func matches(_ other: Texture) -> Bool {
      image == other.image && mirrorX == other.mirrorX && mirrorY == other.mirrorY
        && cutoff == other.cutoff
    }

    // Exclude paths, URIs and arbitrary importer metadata.
    public static func label(_ text: String?) -> String? {
      guard let text, (1...128).contains(text.utf8.count),
        text.first != ".", !text.contains(".."),
        text.utf8.allSatisfy({ byte in
          switch byte {
          case 48...57, 65...90, 97...122, 32, 35, 45, 46, 95: return true
          default: return false
          }
        })
      else { return nil }
      return text
    }
  }

  struct Surface {
    var slot = 0
    var tint = XYZ(repeating: 1)
    var offset = SIMD2<Float>.zero
    var scale = SIMD2<Float>(repeating: 1)
    var angle: Float = 0
    var wrap = SIMD2<Int32>(repeating: 10497)

    func uv(_ raw: SIMD2<Float>) -> SIMD2<Float> {
      if slot == 0 { return .zero }
      let p = raw * scale
      var result =
        offset
        + SIMD2(
          p.x * cos(angle) - p.y * sin(angle), p.y * cos(angle) + p.x * sin(angle))
      for axis in 0..<2 {
        if wrap[axis] == 33648 { result[axis] *= 0.5 }
        if wrap[axis] == 33071 { result[axis] = min(1023 / 1024, max(0, result[axis])) }
      }
      return result
    }
  }

  public struct Pixels {
    public let width, height: Int
    public var rgba: [UInt8]

    public init(width: Int, height: Int, rgba: [UInt8]) {
      self.width = width
      self.height = height
      self.rgba = rgba
    }

    // The runtime accepts only RGB(A)8 PNGs without embedded profiles or
    // metadata. Emit one bounded zlib stream with the sRGB transfer function.
    public func png() throws -> Data {
      var size: Int32 = 0
      guard let bytes = rgba.withUnsafeBufferPointer({ sdImageWrite($0.baseAddress, Int32(width), Int32(height), &size) })
      else { throw Failure("Reduce the texture resolution to fit the PNG limit.") }
      return Data(bytesNoCopy: bytes, count: Int(size), deallocator: .free)
    }

    public func color(_ x: Int, _ y: Int) -> SIMD4<Float> {
      let i = 4 * ((y % height) * width + x % width)
      return SIMD4(
        Self.linear[Int(rgba[i])], Self.linear[Int(rgba[i + 1])],
        Self.linear[Int(rgba[i + 2])], Float(rgba[i + 3]) / 255)
    }

    static let linear: [Float] = (0...255).map { n in
      let v = Float(n) / 255
      return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }

    public func sample(_ uv: SIMD2<Float>) -> SIMD4<Float> {
      let x = (uv.x - floor(uv.x) + 1) * Float(width) - 0.5
      let y = (uv.y - floor(uv.y) + 1) * Float(height) - 0.5
      let i = Int(x)
      let j = Int(y)
      let fx = x - floor(x)
      let fy = y - floor(y)
      let a = color(i, j) * (1 - fx) + color(i + 1, j) * fx
      let b = color(i, j + 1) * (1 - fx) + color(i + 1, j + 1) * fx
      return a * (1 - fy) + b * fy
    }
  }
}

extension GLB.Builder {
  mutating func surface(_ part: GLB.Document.Primitive) throws -> GLB.Surface {
    typealias Failure = GLB.Failure
    var surface = GLB.Surface()
    guard let index = part.material else { return surface }
    let m = try GLB.get(doc.materials, index, "material")
    let pbr = m.pbrMetallicRoughness
    let tint = pbr?.baseColorFactor ?? [1, 1, 1, 1]
    guard tint.count == 4, tint.allSatisfy({ (0...1).contains($0) }) else {
      throw Failure("Invalid base color.")
    }
    surface.tint = SIMD3(tint[0], tint[1], tint[2])
    let mode = m.alphaMode ?? "OPAQUE"
    // The native actor material cuts out alpha rather than compositing
    // translucent objects. Keep binary opacity from exported BLEND textures.
    guard mode == "OPAQUE" || (["MASK", "BLEND"].contains(mode) && tint[3] == 1) else {
      throw Failure("Bake partial transparency into a cutout base-color texture.")
    }
    guard let color = pbr?.baseColorTexture else { return surface }
    let transform = color.extensions?.textureTransform
    guard (transform?.texCoord ?? color.texCoord ?? 0) == 0, part.attributes["TEXCOORD_0"] != nil
    else {
      throw Failure("Map the base color to the first UV set.")
    }
    let texture = try GLB.get(doc.textures, color.index, "base color texture")
    guard let image = texture.extensions?.webP?.source ?? texture.source else {
      throw Failure("Missing base-color image.")
    }
    if let index = texture.sampler {
      let sampler = try GLB.get(doc.samplers, index, "sampler")
      let s = sampler.wrapS ?? 10497
      let t = sampler.wrapT ?? 10497
      let modes = [10497, 33648, 33071]
      guard modes.contains(s), modes.contains(t) else {
        throw Failure("Invalid sampler wrap mode.")
      }
      surface.wrap = SIMD2(Int32(s), Int32(t))
    }
    let offset = transform?.offset ?? [0, 0]
    let scale = transform?.scale ?? [1, 1]
    guard offset.count == 2, scale.count == 2 else { throw Failure("Invalid UV transform.") }
    surface.offset = SIMD2(offset[0], offset[1])
    surface.scale = SIMD2(scale[0], scale[1])
    surface.angle = transform?.rotation ?? 0
    let atlas = GLB.Texture(
      image: image, mirrorX: surface.wrap.x == 33648, mirrorY: surface.wrap.y == 33648,
      cutoff: mode == "MASK" ? m.alphaCutoff ?? 0.5 : nil)
    if let slot = result.textures.firstIndex(where: { $0.matches(atlas) }) {
      surface.slot = slot + 1
    } else {
      guard result.textures.count < 63 else { throw Failure("Use up to 63 base-color textures.") }
      result.textures.append(atlas)
      surface.slot = result.textures.count
    }
    // Preserve whether the texture has a unique material. Bound the
    // material list even when many primitives reuse a texture.
    let supplied = GLB.Texture.label(m.name) ?? "surface"
    let label = supplied.hasPrefix("Material #") ? supplied : "surface"
    let slot = surface.slot - 1
    if result.textures[slot].materials.count < 2 && !result.textures[slot].materials.contains(label)
    {
      result.textures[slot].materials.append(label)
    }
    return surface
  }
}

extension GLB.Input {
  public func label(for texture: GLB.Texture) throws -> String? {
    let image = try GLB.get(doc.images, texture.image, "image")
    return GLB.Texture.label(image.name)
  }

  public func pixels(_ texture: GLB.Texture, allowance: Int) throws -> GLB.Pixels {
    typealias Failure = GLB.Failure
    let image = try GLB.get(doc.images, texture.image, "image")
    guard let i = image.bufferView, let mime = image.mimeType,
      let uti = [
        "image/png": "public.png", "image/jpeg": "public.jpeg",
        "image/webp": "org.webmproject.webp",
      ][mime]
    else { throw Failure("Use embedded PNG, JPEG or WebP base colors.") }
    let block = try range(i)
    guard block.count <= 24 * GLB.mib else { throw Failure("Image exceeds 24 MiB.") }
    _ = uti
    var w: Int32 = 0, h: Int32 = 0
    let decoded = data.withUnsafeBytes { raw in
      sdImageRead(raw.bindMemory(to: UInt8.self).baseAddress! + block.lowerBound, Int32(block.count), &w, &h)
    }
    guard let decoded else { throw Failure("Use a still image with each side at most 4096 pixels.") }
    defer { free(decoded) }
    return try assemble(decoded, Int(w), Int(h), texture, allowance)
  }

  private func assemble(_ decoded: UnsafeMutablePointer<UInt8>, _ w: Int, _ h: Int, _ texture: GLB.Texture, _ allowance: Int) throws -> GLB.Pixels {
    typealias Failure = GLB.Failure
    let width = w * (texture.mirrorX ? 2 : 1)
    let height = h * (texture.mirrorY ? 2 : 1)
    guard max(width, height) <= 4096, width * height <= allowance else {
      throw Failure("Reduce the atlas sizes. This model exceeds the texture budget.")
    }
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    pixels.withUnsafeMutableBytes { memory in
      for y in 0..<h { memcpy(memory.baseAddress! + y * width * 4, decoded + y * w * 4, w * 4) }
    }
    for y in 0..<height {
      if y % 128 == 0 { try Task.checkCancellation() }
      for x in 0..<width {
        let dest = (y * width + x) * 4
        if x >= w || y >= h {
          let source = ((y >= h ? 2 * h - 1 - y : y) * width + (x >= w ? 2 * w - 1 - x : x)) * 4
          for k in 0..<4 { pixels[dest + k] = pixels[source + k] }
        } else {
          let alpha = Int(pixels[dest + 3])
          if let cutoff = texture.cutoff {
            pixels[dest + 3] = Float(alpha) / 255 < cutoff ? 0 : 255
          }
        }
      }
    }
    return GLB.Pixels(width: width, height: height, rgba: pixels)
  }
}
