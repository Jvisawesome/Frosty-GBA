// Convert standard accessors and Draco primitives into the same world-space
// bind pose. Indices stay local to each draw. Skin rows share one joint order.
import Foundation
import simd

#if canImport(DracoBridge)
  internal import DracoBridge
#endif

extension GLB.Input {
  public func model() throws -> GLB.Mesh {
    var builder = GLB.Builder(input: self)
    return try builder.build()
  }
}

extension GLB {
  struct Builder {
    typealias Matrix = simd_float4x4
    typealias Normal = simd_float3x3
    let input: Input
    var doc: Document { input.doc }
    var world = [Int: Matrix]()
    var parents = [Int: Int]()
    var order = [Int]()
    var joints = [Int: Int]()
    var active = Set<Int>()
    var result = Mesh()
    var budget = 8 * mib

    func matrix(_ values: [Float], _ start: Int = 0) throws -> Matrix {
      guard values.count - start >= 16 else { throw Failure("Incomplete node matrix.") }
      func column(_ i: Int) -> SIMD4<Float> {
        let n = start + 4 * i
        return SIMD4(values[n], values[n + 1], values[n + 2], values[n + 3])
      }
      return Matrix(columns: (column(0), column(1), column(2), column(3)))
    }

    func transform(_ node: Document.Node) throws -> Matrix {
      if let elements = node.matrix {
        guard elements.count == 16 else { throw Failure("Invalid node matrix.") }
        return try matrix(elements)
      }
      let t = node.translation ?? [0, 0, 0]
      let q = node.rotation ?? [0, 0, 0, 1]
      let s = node.scale ?? [1, 1, 1]
      guard t.count == 3, q.count == 4, s.count == 3 else {
        throw Failure("Invalid node transform.")
      }
      let rotation = simd_quatf(ix: q[0], iy: q[1], iz: q[2], r: q[3])
      guard rotation.length.isFinite, rotation.length > 0 else {
        throw Failure("Invalid node rotation.")
      }
      var m = Matrix(rotation.normalized)
      for axis in 0..<3 { m[axis] *= s[axis] }
      m[3] = SIMD4(t[0], t[1], t[2], 1)
      return m
    }

    func normalMatrix(_ m: Matrix) -> Normal {
      let a = Normal(columns: (m[0].xyz, m[1].xyz, m[2].xyz))
      return a.determinant == 0 ? matrix_identity_float3x3 : a.inverse.transpose
    }

    mutating func visit(_ i: Int, parent: Int, transform base: Matrix, depth: Int) throws {
      guard depth < 128, world[i] == nil else {
        throw Failure("The GLB contains a cyclic or nested node graph.")
      }
      let node = try get(doc.nodes, i, "node")
      guard node.extensions?.gpuInstancing == nil else {
        throw Failure("Convert instances to ordinary meshes first.")
      }
      let current = try base * transform(node)
      world[i] = current
      parents[i] = parent
      order.append(i)
      for child in node.children ?? [] {
        try visit(child, parent: i, transform: current, depth: depth + 1)
      }
    }

    // Retain scene order, including non-deforming parents shared across skins.
    mutating func skeleton() throws {
      var used = Set<Int>()
      for i in order {
        guard let index = doc.nodes[i].skin else { continue }
        let skin = try get(doc.skins, index, "skin")
        guard (1...512).contains(skin.joints.count), Set(skin.joints).count == skin.joints.count
        else {
          throw Failure("Expected a skin with up to 512 unique joints.")
        }
        for joint in skin.joints {
          guard world[joint] != nil else {
            throw Failure("A skin joint is missing from this scene.")
          }
          var here = joint
          while here >= 0 && used.insert(here).inserted { here = parents[here] ?? -1 }
        }
      }
      // Native skin indices are bytes. Bake larger skeletons in their full
      // bind pose without publishing truncated joint IDs to an animator.
      guard used.count <= 256 else { return }
      var names = Set<String>()
      for i in order where used.contains(i) {
        // Some tools put a prefix such as "mixamorig:" before every name.
        let raw = (doc.nodes[i].name ?? "").split(whereSeparator: { ":|/\\".contains($0) }).last.map(String.init) ?? ""
        var name = raw
        if raw.isEmpty || raw.utf8.count > 120 || raw.contains("/") || raw.contains("\\")
          || raw.contains(":")
          || raw.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        {
          name = "joint_\(i)"
        }
        let base = name
        var suffix = 0
        while !names.insert(name).inserted {
          suffix += 1
          name = "\(base)_\(suffix)"
        }
        guard let current = world[i] else { throw Failure("Missing joint matrix.") }
        joints[i] = result.joints.count
        result.joints.append(
          Joint(name: name, parent: joints[parents[i] ?? -1] ?? -1, point: current[3].xyz, node: i))
      }
    }

    // Keep the complete path from every influence to its root. Exporters
    // also include unused control bones far outside the actual model.
    mutating func trimUnusedJoints() {
      for i in result.joints.indices.reversed() where active.contains(i) {
        let parent = result.joints[i].parent
        if parent >= 0 { active.insert(parent) }
      }
      if active.count == result.joints.count { return }
      var map = [Int](repeating: 0, count: result.joints.count)
      var rig = [Joint]()
      for (i, joint) in result.joints.enumerated() where active.contains(i) {
        map[i] = rig.count
        rig.append(
          Joint(
            name: joint.name, parent: joint.parent < 0 ? -1 : map[joint.parent], point: joint.point, node: joint.node)
        )
      }
      result.joints = rig
      for i in result.parts.indices where result.parts[i].skinned {
        for j in result.parts[i].vertices.indices {
          var skin = result.parts[i].vertices[j].skin
          for k in 0..<4 { skin[k] = UInt8(map[Int(skin[k])]) }
          result.parts[i].vertices[j].skin = skin
        }
      }
    }

    struct Binding {
      let index: UInt8?
      let transform: Matrix
      let normal: Normal
    }

    func binding(_ index: Int?) throws -> [Binding] {
      guard let index else { return [] }
      let skin = try get(doc.skins, index, "skin")
      var matrices = [Float]()
      if let i = skin.inverseBindMatrices {
        let a = try get(doc.accessors, i, "inverse bind matrices")
        guard a.componentType == 5126, a.type == "MAT4", a.count == skin.joints.count else {
          throw Failure("Invalid inverse bind matrices.")
        }
        matrices = try values(a, width: 16)
      }
      return try skin.joints.enumerated().map { slot, node in
        guard let m = world[node] else {
          throw Failure("Missing bone in the scene.")
        }
        let pose = matrices.isEmpty ? m : try m * matrix(matrices, slot * 16)
        return Binding(
          index: joints[node].map { UInt8($0) }, transform: pose, normal: normalMatrix(pose))
      }
    }

    func normalized(_ v: Float, _ a: Document.Accessor) throws -> Float {
      guard v.isFinite else { throw Failure("A mesh value isn’t finite.") }
      guard a.normalized == true else { return v }
      switch a.componentType {
      case 5120: return max(-1, v / 127)
      case 5121: return v / 255
      case 5122: return max(-1, v / 32767)
      case 5123: return v / 65535
      default: throw Failure("Unsupported normalized attribute.")
      }
    }

    func values(_ a: Document.Accessor, width: Int) throws -> [Float] {
      var result: [Float]
      if let view = a.bufferView {
        result = try read(a, width: width, view: view)
      } else {
        // glTF accessors without a bufferView start at zero. This is common
        // for rigid attachments with a single bone and sparse joint lists.
        guard a.byteOffset ?? 0 == 0 else { throw Failure("Offset on an empty accessor.") }
        result = [Float](repeating: 0, count: a.count * width)
      }
      guard let sparse = a.sparse else { return result }
      let indices = sparse.indices
      let values = sparse.values
      guard sparse.count > 0, sparse.count <= a.count,
        [5121, 5123, 5125].contains(indices.componentType)
      else { throw Failure("Invalid sparse accessor.") }
      let keys = try read(
        .init(
          count: sparse.count, componentType: indices.componentType, type: "SCALAR",
          bufferView: indices.bufferView, byteOffset: indices.byteOffset, normalized: false,
          sparse: nil),
        width: 1, view: indices.bufferView)
      let changes = try read(
        .init(
          count: sparse.count, componentType: a.componentType, type: a.type,
          bufferView: values.bufferView, byteOffset: values.byteOffset, normalized: a.normalized,
          sparse: nil),
        width: width, view: values.bufferView)
      var previous = -1
      for (slot, value) in keys.enumerated() {
        guard let key = Int(exactly: value), key > previous, key < a.count else {
          throw Failure("Invalid sparse vertex index.")
        }
        previous = key
        for k in 0..<width { result[width * key + k] = changes[width * slot + k] }
      }
      return result
    }

    func read(_ a: Document.Accessor, width: Int, view i: Int) throws -> [Float] {
      let bytes: Int
      switch a.componentType {
      case 5120, 5121: bytes = 1
      case 5122, 5123: bytes = 2
      case 5125, 5126: bytes = 4
      default: throw Failure("Unsupported GLB component type.")
      }
      let range = try input.range(i)
      let step = doc.bufferViews[i].byteStride ?? (bytes * width)
      let base = a.byteOffset ?? 0
      guard (bytes * width...252).contains(step), step % bytes == 0,
        base >= 0, a.count > 0, base <= range.count - bytes * width,
        a.count - 1 <= (range.count - base - bytes * width) / step
      else { throw Failure("Invalid GLB accessor range.") }
      return try input.data.withUnsafeBytes { (data: UnsafeRawBufferPointer) in
        var out = [Float](repeating: 0, count: a.count * width)
        for vertex in 0..<a.count {
          let start = range.lowerBound + base + step * vertex
          for axis in 0..<width {
            let p = start + bytes * axis
            let value: Float
            switch a.componentType {
            case 5120: value = Float(Int8(bitPattern: data[p]))
            case 5121: value = Float(data[p])
            case 5122: value = Float(data.loadUnaligned(fromByteOffset: p, as: Int16.self))
            case 5123: value = Float(data.loadUnaligned(fromByteOffset: p, as: UInt16.self))
            case 5125: value = Float(data.loadUnaligned(fromByteOffset: p, as: UInt32.self))
            default: value = data.loadUnaligned(fromByteOffset: p, as: Float.self)
            }
            out[vertex * width + axis] = try normalized(value, a)
          }
        }
        return out
      }
    }

    // Agrees with the Draco decoder bridge. Every attribute is converted
    // to numeric float components before applying glTF normalization.
    static let fields = [
      ("POSITION", 0, 3), ("NORMAL", 3, 3), ("TEXCOORD_0", 6, 2),
      ("COLOR_0", 8, 3), ("JOINTS_0", 12, 4), ("WEIGHTS_0", 16, 4),
    ]

    func unpack(_ p: Document.Primitive, count: Int, indices: Int) throws -> ([Float], [UInt32]) {
      let draco = p.extensions?.draco
      var ids = [Int32](repeating: -1, count: Self.fields.count)
      var rows = [Float](repeating: 0, count: count * 20)
      var faces = [UInt32](repeating: 0, count: indices)
      var attrs = [(Document.Accessor, Int, Int, Bool)]()
      for (slot, field) in Self.fields.enumerated() {
        let (semantic, offset, components) = field
        guard let index = p.attributes[semantic] else { continue }
        let a = try get(doc.accessors, index, semantic)
        let width = semantic == "COLOR_0" && a.type == "VEC4" ? 4 : components
        guard a.count == count, a.type == "VEC\(width)",
          [5120, 5121, 5122, 5123, 5126].contains(a.componentType)
        else { throw Failure("Wrong \(semantic) format or vertex count.") }
        if semantic == "JOINTS_0"
          && (a.normalized == true || ![5121, 5123].contains(a.componentType))
        {
          throw Failure("Invalid joint indices.")
        }
        if let id = draco?.attributes[semantic] {
          guard let unique = Int32(exactly: id), unique >= 0, a.sparse == nil else {
            throw Failure("Invalid Draco attribute.")
          }
          ids[slot] = unique
        }
        attrs.append((a, offset, width, ids[slot] >= 0))
      }
      if let draco {
        let range = try input.range(draco.bufferView)
        guard ids[0] >= 0, range.count <= 32 * mib else { throw Failure("Invalid Draco geometry.") }
        let ok = input.data.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
          personalDracoDecode(
            source.bindMemory(to: UInt8.self).baseAddress?.advanced(by: range.lowerBound),
            Int32(range.count), Int32(count), Int32(indices), ids, &rows, &faces)
        }
        guard ok == 1 else { throw Failure("The Draco geometry couldn’t be decoded.") }
      } else if let index = p.indices {
        let a = try get(doc.accessors, index, "triangle indices")
        let raw = try values(a, width: 1)
        for (i, value) in raw.enumerated() {
          guard let key = UInt32(exactly: value) else { throw Failure("Invalid triangle index.") }
          faces[i] = key
        }
      } else {
        for i in faces.indices { faces[i] = UInt32(i) }
      }
      guard faces.allSatisfy({ $0 < count }) else {
        throw Failure("A triangle references an absent vertex.")
      }
      for (a, offset, width, compressed) in attrs {
        let raw = compressed ? [] : try values(a, width: width)
        for v in 0..<count {
          for k in 0..<width {
            let index = v * 20 + offset + k
            rows[index] = compressed ? try normalized(rows[index], a) : raw[v * width + k]
          }
        }
      }
      return (rows, faces)
    }

    mutating func append(_ primitive: Document.Primitive, world: Matrix, bones: [Binding]) throws {
      let attrs = primitive.attributes
      guard (primitive.mode ?? 4) == 4, (primitive.targets ?? []).isEmpty,
        attrs["JOINTS_1"] == nil, attrs["WEIGHTS_1"] == nil,
        let position = attrs["POSITION"], (attrs["JOINTS_0"] != nil) == !bones.isEmpty,
        (attrs["WEIGHTS_0"] != nil) == !bones.isEmpty
      else { throw Failure("Use triangles with up to four bone weights and no morph targets.") }
      let count = try get(doc.accessors, position, "vertex positions").count
      var indices = count
      if let i = primitive.indices {
        let a = try get(doc.accessors, i, "triangle indices")
        guard a.type == "SCALAR", a.normalized != true, a.sparse == nil,
          [5121, 5123, 5125].contains(a.componentType)
        else { throw Failure("Unsupported triangle indices.") }
        indices = a.count
      }
      let stride = bones.isEmpty ? 20 : 28
      guard result.parts.count < 256, (3...419430).contains(count),
        (3...2_097_150).contains(indices),
        indices % 3 == 0, count * stride + indices * 4 <= budget
      else { throw Failure("Reduce the model to 256 draws and an 8 MiB game mesh.") }
      budget -= count * stride + indices * 4
      let surface = try surface(primitive)
      let (values, faces) = try unpack(primitive, count: count, indices: indices)
      let sourceNormals = attrs["NORMAL"] != nil
      let colors = attrs["COLOR_0"] != nil
      var vertices = [Vertex]()
      vertices.reserveCapacity(count)
      let rotation = normalMatrix(world)
      for i in 0..<count {
        let offset = i * 20
        func vector(_ j: Int) -> XYZ {
          XYZ(values[offset + j], values[offset + j + 1], values[offset + j + 2])
        }
        let xyz = SIMD4(vector(0), 1)
        let local = vector(3)
        var point = XYZ.zero
        var normal = XYZ.zero
        var skin = SIMD8<UInt8>(repeating: 0)
        if bones.isEmpty {
          point = (world * xyz).xyz
          normal = rotation * local
        } else {
          let weights = SIMD4(
            values[offset + 16], values[offset + 17], values[offset + 18], values[offset + 19])
          let sum = weights.sum()
          guard weights.min() >= 0, weights.max() <= 1.001, sum > 0, sum.isFinite else {
            throw Failure("Invalid skin weights.")
          }
          var cumulative: Float = 0
          var previous = 0
          for k in 0..<4 {
            let weight = weights[k] / sum
            if weight > 0 {
              guard let joint = Int(exactly: values[offset + 12 + k]), bones.indices.contains(joint)
              else {
                throw Failure("A skin weight references a missing joint.")
              }
              let bone = bones[joint]
              point += (bone.transform * xyz).xyz * weight
              normal += (bone.normal * local) * weight
              if let index = bone.index {
                active.insert(Int(index))
                skin[k] = index
              }
            }
            cumulative += weight
            let next = k == 3 ? 255 : min(255, Int((cumulative * 255).rounded()))
            skin[4 + k] = UInt8(next - previous)
            previous = next
          }
        }
        guard point.x.isFinite, point.y.isFinite, point.z.isFinite else {
          throw Failure("A vertex transform exceeds the game’s range.")
        }
        let uv = surface.uv(SIMD2(values[offset + 6], values[offset + 7]))
        let color = surface.tint * (colors ? vector(8) : XYZ(repeating: 1))
        guard color.min() >= 0, color.max() <= 1.001 else {
          throw Failure("Invalid vertex colors.")
        }
        result.low = simd_min(result.low, point)
        result.high = simd_max(result.high, point)
        vertices.append(Vertex(point: point, normal: normal, uv: uv, color: color, skin: skin))
      }
      if !sourceNormals {
        for p in Swift.stride(from: 0, to: faces.count, by: 3) {
          let a = Int(faces[p])
          let b = Int(faces[p + 1])
          let c = Int(faces[p + 2])
          let origin = vertices[a].point
          let n = simd_cross(vertices[b].point - origin, vertices[c].point - origin)
          vertices[a].normal += n
          vertices[b].normal += n
          vertices[c].normal += n
        }
      }
      for i in vertices.indices {
        let normal = vertices[i].normal
        let length = simd_length(normal)
        vertices[i].normal = length.isFinite && length > 0 ? normal / length : XYZ(0, 1, 0)
      }
      result.parts.append(
        Part(
          vertices: vertices, indices: faces, skinned: !bones.isEmpty && !joints.isEmpty,
          texture: surface.slot))
    }

    mutating func build() throws -> Mesh {
      let scene = try get(doc.scenes, doc.scene ?? 0, "scene")
      for node in scene.nodes ?? [] {
        try visit(node, parent: -1, transform: matrix_identity_float4x4, depth: 0)
      }
      try skeleton()
      for node in order {
        let item = doc.nodes[node]
        guard let meshID = item.mesh, let transform = world[node] else { continue }
        let mesh = try get(doc.meshes, meshID, "mesh")
        let bones = try binding(item.skin)
        for p in mesh.primitives {
          try Task.checkCancellation()
          // Standalone points and wire guides contribute no triangle surfaces.
          if let mode = p.mode, (0...3).contains(mode) { continue }
          try append(p, world: transform, bones: bones)
        }
      }
      guard !result.parts.isEmpty else { throw Failure("No triangle meshes in this scene.") }
      trimUnusedJoints()
      return result
    }
  }
}

extension SIMD4 where Scalar == Float {
  fileprivate var xyz: SIMD3<Float> { SIMD3(x, y, z) }
}
