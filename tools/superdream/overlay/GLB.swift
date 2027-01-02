import Foundation
import simd

/// A bounded, self-contained glTF reader. Raw vertices, joints and embedded
/// material images are available independently of any game's asset format.
public nonisolated enum GLB {
  struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
  }

  static let mib = 1 << 20
  static func get<T>(_ array: [T]?, _ i: Int, _ subject: String) throws -> T {
    guard let array, array.indices.contains(i) else {
      throw Failure("Missing \(subject) in the GLB.")
    }
    return array[i]
  }

  struct Document: Decodable {
    struct Asset: Decodable { let version: String }
    struct Scene: Decodable { let nodes: [Int]? }
    struct Buffer: Decodable { let uri: String?, byteLength: Int }
    struct View: Decodable {
      let buffer, byteLength: Int
      let byteOffset, byteStride: Int?
    }
    struct Accessor: Decodable {
      struct Sparse: Decodable {
        struct Indices: Decodable {
          let bufferView, componentType: Int
          let byteOffset: Int?
        }
        struct Values: Decodable {
          let bufferView: Int
          let byteOffset: Int?
        }
        let count: Int
        let indices: Indices
        let values: Values
      }
      let count, componentType: Int
      let type: String
      let bufferView, byteOffset: Int?
      let normalized: Bool?
      let sparse: Sparse?
    }
    struct Node: Decodable {
      let name: String?
      let children: [Int]?
      let mesh, skin: Int?
      let matrix, translation, rotation, scale: [Float]?
      let extensions: Extensions?
    }
    struct Skin: Decodable {
      let inverseBindMatrices: Int?
      let joints: [Int]
    }
    struct Mesh: Decodable { let primitives: [Primitive] }
    struct Primitive: Decodable {
      let attributes: [String: Int]
      let indices, material, mode: Int?
      let targets: [Unsupported]?
      let extensions: Extensions?
    }
    struct Unsupported: Decodable {}
    struct Extensions: Decodable {
      struct Draco: Decodable { let bufferView: Int, attributes: [String: Int] }
      struct WebP: Decodable { let source: Int }
      struct Transform: Decodable {
        let offset, scale: [Float]?
        let rotation: Float?
        let texCoord: Int?
      }
      private enum CodingKeys: String, CodingKey {
        case draco = "KHR_draco_mesh_compression"
        case webP = "EXT_texture_webp"
        case textureTransform = "KHR_texture_transform"
        case gpuInstancing = "EXT_mesh_gpu_instancing"
      }
      let draco: Draco?
      let webP: WebP?
      let textureTransform: Transform?
      let gpuInstancing: Unsupported?
    }
    struct Material: Decodable {
      let name: String?
      struct PBR: Decodable {
        struct Color: Decodable {
          let index: Int
          let texCoord: Int?
          let extensions: Extensions?
        }
        let baseColorFactor: [Float]?
        let baseColorTexture: Color?
      }
      let pbrMetallicRoughness: PBR?
      let alphaMode: String?
      let alphaCutoff: Float?
    }
    struct Texture: Decodable {
      let sampler, source: Int?
      let extensions: Extensions?
    }
    struct Sampler: Decodable { let wrapS, wrapT: Int? }
    // Android: the model's own animations, see Glue/Clips.swift.
    struct Animation: Decodable {
      struct Channel: Decodable {
        struct Target: Decodable { let node: Int?, path: String? }
        let sampler: Int, target: Target
      }
      struct Sampler: Decodable { let input, output: Int, interpolation: String? }
      let name: String?, channels: [Channel], samplers: [Sampler]
    }
    struct Image: Decodable { let bufferView: Int?, uri, mimeType, name: String? }
    let asset: Asset
    let extensionsRequired: [String]?
    let scene: Int?
    let scenes: [Scene]
    let nodes: [Node]
    let meshes: [Mesh]
    let skins: [Skin]?
    let accessors: [Accessor]
    let bufferViews: [View]
    let buffers: [Buffer]
    let materials: [Material]?
    let textures: [Texture]?
    let images: [Image]?
    let samplers: [Sampler]?
    let animations: [Animation]?
  }

  public struct Input {
    let doc: Document
    let data: Data
    let binary: Int

    public init(_ bytes: Data) throws {
      guard (32...128 * mib).contains(bytes.count) else {
        throw Failure("Use a self-contained GLB no larger than 128 MiB.")
      }
      let data = bytes.startIndex == 0 ? bytes : Data(bytes)
      func word(_ offset: Int) -> Int {
        Int(
          UInt32(
            littleEndian: data.withUnsafeBytes {
              $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
            }))
      }
      let header = word(12)
      let start = 20 + header
      guard word(0) == 0x4654_6c67, word(4) == 2, word(8) == data.count,
        header > 0, header % 4 == 0, header <= 8 * mib, start + 8 < data.count,
        word(16) == 0x4e4f_534a, word(start + 4) == 0x004e_4942,
        word(start) == data.count - start - 8, word(start) % 4 == 0
      else { throw Failure("Expected a complete binary glTF 2.0 file with embedded data.") }
      let doc: Document
      do { doc = try JSONDecoder().decode(Document.self, from: data.subdata(in: 20..<start)) } catch
      { throw Failure("Couldn’t read the GLB scene description.") }
      guard doc.asset.version == "2.0", doc.buffers.count == 1, doc.buffers[0].uri == nil,
        (word(start) - 3...word(start)).contains(doc.buffers[0].byteLength),
        !(doc.images ?? []).contains(where: { $0.uri != nil || $0.bufferView == nil })
      else { throw Failure("Embed all buffers and images inside a single GLB 2.0 file.") }
      let supported: Set<String> = [
        "KHR_draco_mesh_compression", "KHR_mesh_quantization", "EXT_texture_webp",
        "KHR_texture_transform", "KHR_materials_unlit",
      ]
      guard (doc.extensionsRequired ?? []).allSatisfy(supported.contains) else {
        throw Failure("Re-export this model without unsupported glTF extensions.")
      }
      // A small mesh can share its accessor table with thousands of animation
      // keys. Only read values referenced by the mesh or its inverse bind pose.
      guard doc.nodes.count <= 4096, doc.meshes.count <= 4096, doc.accessors.count <= 65_536,
        doc.bufferViews.count <= 8192, (doc.images?.count ?? 0) <= 4096
      else { throw Failure("Simplify this model before importing.") }
      self.doc = doc
      self.data = data
      self.binary = start + 8
    }

    func range(_ i: Int) throws -> Range<Int> {
      let view = try get(doc.bufferViews, i, "buffer view")
      let offset = view.byteOffset ?? 0
      let size = doc.buffers[0].byteLength
      guard view.buffer == 0, (0..<size).contains(offset), view.byteLength > 0,
        view.byteLength <= size - offset
      else { throw Failure("A GLB buffer view falls outside its embedded data.") }
      let start = binary + offset
      return start..<(start + view.byteLength)
    }
  }

  public typealias XYZ = SIMD3<Float>

  /// Skin contains four joint indices followed by four weights totaling 255.
  public struct Vertex {
    public var point: XYZ
    public var normal: XYZ
    public var uv: SIMD2<Float>
    public var color: XYZ
    public var skin: SIMD8<UInt8>

    public init(point: XYZ, normal: XYZ, uv: SIMD2<Float>, color: XYZ, skin: SIMD8<UInt8>) {
      self.point = point
      self.normal = normal
      self.uv = uv
      self.color = color
      self.skin = skin
    }
  }

  /// A zero texture index means vertex colors alone. Other indices are one-based.
  public struct Part {
    public var vertices: [Vertex]
    public let indices: [UInt32]
    public let skinned: Bool
    public let texture: Int

    public init(vertices: [Vertex], indices: [UInt32], skinned: Bool, texture: Int) {
      self.vertices = vertices
      self.indices = indices
      self.skinned = skinned
      self.texture = texture
    }
  }

  public struct Joint {
    public let name: String
    public let parent: Int
    public let point: XYZ
    public var node = -1  // in the file

    public init(name: String, parent: Int, point: XYZ, node: Int = -1) {
      self.node = node
      self.name = name
      self.parent = parent
      self.point = point
    }
  }

  public struct Mesh {
    public var parts = [Part]()
    public var joints = [Joint]()
    public var textures = [Texture]()
    public var low = XYZ(repeating: .infinity)
    public var high = XYZ(repeating: -.infinity)
    public init() {}
  }
}
