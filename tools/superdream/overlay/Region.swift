import Darwin
import Foundation
import Metal
import simd

// Files are independent so adding a newly authored map needs no central
// registry edits. Coordinates are tile centres. The ID matches SaveBlock1.
struct Region: Decodable {
  static let town: Int32 = 0x900, route: Int32 = 0x1000
  static var directory: URL { content.appendingPathComponent("regions", isDirectory: true) }
  static var farDirectory: URL { content.appendingPathComponent("far", isDirectory: true) }
  // An earlier session's writer may still be running when the renderer registers again.
  private static let packsLock = NSLock()
  nonisolated(unsafe) private static var unpacker: Unpacking.Type?
  /// Set by the renderer (Packs.swift). Nil in the replay tools, which read raw packs.
  static var packs: Unpacking.Type? {
    get { packsLock.withLock { unpacker } }
    set { packsLock.withLock { unpacker = newValue } }
  }
  protocol Unpacking {
    /// The raw pack, if it was unpacked and kept earlier.
    static func kept(_ file: URL, _ bytes: Int) -> URL?
    /// The raw pack in fresh memory of the app. Nil if the file is raw already.
    static func pages(_ file: URL, _ bytes: Int, _ length: Int) -> UnsafeMutableRawPointer?
    /// Writes it out, so that the next mapping costs the app no memory.
    static func keep(_ file: URL, _ pages: UnsafeRawPointer, _ bytes: Int) -> Bool
  }
  struct Link: Decodable {
    let id: Int32
    let x, z: Float
  }
  let id: Int32
  let name: String
  let width, height, bytes: Int
  let indoor: Bool
  let actors: [String: Int32]
  let graphics: [String: Int32]?
  // Legacy regions may already contain the static ship or loose pickups.
  // Only a region built for live props should require or draw a second mesh.
  let fieldModels: Bool?
  // Open-water direction for live passenger ships. No object coordinates.
  let berths: [String: Int32]?
  // Alias zero leaves the field outfit entirely to the live object. Older
  // packs with an explicit town fallback keep that existing fallback.
  func requiresLiveOutfit(_ localID: Int32) -> Bool {
    let key = String(localID)
    guard actors[key] == 0, let raw = graphics?[key] else { return false }
    return (240...255).contains(raw)
  }
  // Omitted by older packs, which baked these objects into the terrain.
  let propIDs: [Int32]?
  let circuit: Circuit.Layout?
  let relief: LedgeRelief?
  /// A light version, for the distance. See Horizon.swift.
  let light: Bool?
  private(set) var ground: Bool?
  /// The full map, its light version and the ground under it share an ID.
  var key: Int32 { ground == true ? id + (1 << 21) : light == true ? id + (1 << 20) : id }
  let chunks: [RegionChunk]
  let links: [Link]
  let buildings: [[Float]]
  // Where this map lies in the whole land, for patterns that cross its borders.
  let at: [Float]?
  // The stream, light packs and disk writer can all outlive the mount.
  private var packDirectory: URL?
  var file: URL {
    let directory = packDirectory ?? (ground == true ? Self.farDirectory.appendingPathComponent("base")
      : light == true ? Self.farDirectory : Self.directory)
    return directory.appendingPathComponent("\(id & 255).\(id >> 8).bin", isDirectory: false)
  }
  // The connected views of a live field all use the same immutable mesh.
  // Construct the metadata once per origin without serializing mesh records
  // through JSON or retaining any file path in the installed pack.
  static func live(
    id: Int32, name: String, width: Int, height: Int, bytes: Int, indoor: Bool,
    actors: [String: Int32], propIDs: [Int32], chunks: [RegionChunk],
    links: [Link], buildings: [[Float]]
  ) -> Region? {
    let region = Region(
      id: id, name: name, width: width, height: height, bytes: bytes, indoor: indoor,
      actors: actors, graphics: nil, fieldModels: nil, berths: nil, propIDs: propIDs,
      circuit: nil, relief: nil, light: nil, ground: nil, chunks: chunks, links: links,
      buildings: buildings, at: [0, 0], packDirectory: nil)
    return region.valid ? region : nil
  }
  private static func read(_ file: URL, in directory: URL, ground: Bool) -> Self? {
    guard let data = try? Data(contentsOf: file),
      var region = try? JSONDecoder().decode(Self.self, from: data), region.valid
    else { return nil }
    region.ground = ground
    region.packDirectory = directory
    return FileManager.default.fileExists(atPath: region.file.path) ? region : nil
  }
  static func catalog(_ directory: URL = Self.directory, ground: Bool = false) -> [Int32: Self] {
    let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
    var result: [Int32: Self] = [:]
    for file in files where file.pathExtension == "json" {
      if let region = read(file, in: directory, ground: ground) { result[region.id] = region }
    }
    return result
  }
  #if EMERALD_PACKAGE
  /// The installer already checked every filename against its map ID. Decode
  /// only maps that enter the view or its prefetch list, once per mount.
  final class Catalog: @unchecked Sendable {
    private let directory: URL
    private let ground: Bool
    private let files: Set<String>
    private let lock = NSLock()
    private var loaded: [Int32: Region] = [:]

    init(_ directory: URL, ground: Bool = false) {
      self.directory = directory
      self.ground = ground
      files = Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
    }

    subscript(_ id: Int32) -> Region? {
      if let known = lock.withLock({ loaded[id] }) { return known }
      // A crossing need not wait for a worker decoding another map.
      let name = "\(id & 255).\(id >> 8).json"
      guard files.contains(name),
        let map = Region.read(directory.appendingPathComponent(name), in: directory, ground: ground),
        map.id == id
      else { return nil }
      lock.withLock { loaded[id] = map }
      return map
    }
  }
  #endif
  // A layout-only swap borrows the event aliases of the active header.
  func withEvents(from source: Region) -> Region {
    Region(
      id: id, name: name, width: width, height: height, bytes: bytes, indoor: indoor,
      actors: source.actors, graphics: source.graphics, fieldModels: source.fieldModels,
      berths: source.berths, propIDs: source.propIDs, circuit: circuit, relief: relief,
      light: light, ground: ground, chunks: chunks, links: links, buildings: buildings,
      at: at, packDirectory: packDirectory)
  }
  private var valid: Bool {
    (1...1024).contains(width) && (1...1024).contains(height)
      && (width + 15) * (height + 14) <= 10240 && (1...134_217_728).contains(bytes)
      && (at == nil || at?.count == 2)
      && !chunks.isEmpty && chunks.allSatisfy { $0.valid(bytes) }
  }
}

struct RegionChunk: Decodable {
  let start, count, vertex: Int
  let material: UInt32
  let tex: Int
  let x, z, top, radius, yaw, scale: Float
  let y: Float?  // a tree on the rise behind a ledge
  func valid(_ bytes: Int) -> Bool {
    // Archive.geometry writes 20-byte vertices, then UInt32 triangles.
    // Only the span is a multiple of 20. Instances may share the same span.
    vertex >= 0 && vertex % 4 == 0 && start > vertex && start <= bytes
      && (start - vertex) % 20 == 0 && count > 0 && count % 3 == 0 && count <= (bytes - start) / 4
  }
}

// Keep the compiler's exact file layout. Only the VM range handed to Metal
// includes the zero-filled tail of the final page. All geometry is immutable.
private final class RegionMapping: @unchecked Sendable {
  static func length(_ bytes: Int) -> Int {
    let page = Int(getpagesize())
    return (bytes + page - 1) / page * page
  }

  private let base: UnsafeMutableRawPointer
  private let bytes, length: Int
  private let packs = Region.packs
  /// Memory of the app, not pages of a file.
  var unpacked: Bool { file == nil }
  private let file: URL?
  #if REGION_STREAM_TEST
    private let lifetime = MappingLifetime()
  #endif

  init?(_ map: Region) {
    let source = map.file
    // A writer can evict the cached name between lookup and open. Once
    // opened, the descriptor pins the right file even if its name goes away.
    let cached = packs?.kept(source, map.bytes).flatMap { url -> (URL, Int32)? in
      let fd = open(url.path, O_RDONLY | O_CLOEXEC)
      return fd < 0 ? nil : (url, fd)
    }
    if cached == nil, let room = packs?.pages(source, map.bytes, Self.length(map.bytes)) {
      (base, bytes, length, self.file) = (room, map.bytes, Self.length(map.bytes), nil)
      return
    }
    let (file, fd) = cached ?? (source, open(source.path, O_RDONLY | O_CLOEXEC))
    self.file = file
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    var info = stat()
    guard fstat(fd, &info) == 0, info.st_size == map.bytes,
      info.st_mode & S_IFMT == S_IFREG
    else { return nil }
    bytes = map.bytes
    length = Self.length(bytes)
    let mapped: UnsafeMutableRawPointer? = mmap(nil, length, PROT_READ | PROT_WRITE, MAP_PRIVATE, fd, 0)
    guard let address = mapped, Int(bitPattern: address) != -1 else { return nil }
    base = address
  }

  /// Asks for the file, not for the mapping: madvise would copy every page of a private,
  /// writable mapping into memory of the app.
  func readAhead() {
    guard let file else { return }
    let fd = open(file.path, O_RDONLY | O_CLOEXEC)
    guard fd >= 0 else { return }
    posix_fadvise(fd, 0, off_t(bytes), POSIX_FADV_WILLNEED)
    close(fd)
  }

  private static let writer = DispatchQueue(label: "region.keep", qos: .utility)
  func keep(_ map: Region, then: @escaping @Sendable () -> Void) {
    guard unpacked else { return }
    Self.writer.async { [self] in
      if packs?.keep(map.file, base, bytes) == true { then() }
    }
  }

  func buffer(_ device: MTLDevice) -> MTLBuffer? {
    // Command buffers can outlive both the visible set and the stream.
    // Keep a single owner of munmap even if Metal declines the mapping.
    device.makeBuffer(bytesNoCopy: base, length: length, options: .storageModeShared) {
      [self] _, _ in withExtendedLifetime(self) {}
    } ?? device.makeBuffer(bytes: base, length: bytes, options: .storageModeShared)
  }

  deinit {
    let status = munmap(base, length)
    assert(status == 0)
  }
}

// One replaceable list, even if crossings outpace the disk. No I/O under
// the lock. A cold selection can map immediately without waiting in line.
private final class RegionPrefetch: @unchecked Sendable {
  private let queue = DispatchQueue(label: "region.prefetch", qos: .utility)
  private let lock = NSLock()
  private var pending: [Region] = []
  private var ready: [Int32: RegionMapping] = [:]
  private var running = false
  private var kept: Set<Int32> = []

  /// Writes an unpacked map out. After that it can be mapped instead.
  func keep(_ map: Region, _ mapping: RegionMapping) {
    mapping.keep(map) { [weak self] in
      guard let self, let light = RegionMapping(map), !light.unpacked else { return }
      light.readAhead()
      lock.withLock {
        if self.ready[map.id] != nil { self.ready[map.id] = light }
        self.kept.insert(map.id)
      }
    }
  }
  func takeKept() -> Set<Int32> {
    lock.withLock {
      defer { kept = [] }
      return kept
    }
  }

  #if REGION_STREAM_TEST
    func drain() -> Set<Int32> { queue.sync { Set(ready.keys) } }
  #endif

  func retarget(_ maps: [Region]) -> [Int32: RegionMapping] {
    lock.lock()
    let previous = ready
    ready = previous.filter { id, _ in maps.contains { $0.id == id } }
    pending = maps.filter { ready[$0.id] == nil }
    let start = !running && !pending.isEmpty
    if start { running = true }
    lock.unlock()
    if start {
      queue.async { [weak self] in
        while self?.step() == true {}
      }
    }
    return previous
  }

  private func step() -> Bool {
    lock.lock()
    guard let map = pending.first else {
      running = false
      lock.unlock()
      return false
    }
    lock.unlock()
    let mapping = RegionMapping(map)
    lock.lock()
    guard let index = pending.firstIndex(where: { $0.id == map.id }) else {
      lock.unlock()
      return true
    }
    pending.remove(at: index)
    ready[map.id] = mapping
    lock.unlock()
    // Publish before read-ahead so an early crossing can use this mapping.
    mapping?.readAhead()
    if let mapping { keep(map, mapping) }
    return true
  }
}

final class RegionStream {
  #if EMERALD_PACKAGE
  private static let maps = GenerationValue { Region.Catalog($0.appendingPathComponent("regions")) }
  static var catalog: Region.Catalog { maps.value(at: content) }
  #else
  static let catalog = Region.catalog()
  #endif
  struct Loaded {
    let map: Region
    let vertices: MTLBuffer
    let offset: V2
  }
  private(set) var current: Int32?
  private(set) var loaded: [Loaded] = []
  private(set) var townOffset: V2?
  private var device: MTLDevice?
  private var reverse: [Int32: MTLBuffer] = [:]
  private let prefetch = RegionPrefetch()
  /// For maps out of view. Unpacked ones are memory of the app, so phones with 4 GB keep less.
  private static let budget = (ProcessInfo.processInfo.physicalMemory > 5 << 30 ? 96 : 48) << 20
  /// When memory is short: what is out of view goes, and is read again if it is needed.
  func trim() {
    reverse = [:]
    _ = prefetch.retarget([])
  }

  #if REGION_STREAM_TEST
    func drainPrefetch() -> Set<Int32> { prefetch.drain() }
  #endif

  static func links(_ id: Int32) -> [Region.Link] {
    links(id) { catalog[$0] }
  }
  static func links(_ id: Int32, read: (Int32) -> Region?) -> [Region.Link] {
    if id != Region.town { return read(id)?.links ?? [] }
    guard let route = read(Region.route) else { return [] }
    return [Region.Link(id: route.id, x: 0, z: -Float(route.height))]
  }

  private var expected: Int32?
  /// Return true once for a newly announced warp to a different map.
  @discardableResult
  func expect(_ id: Int32) -> Bool {
    guard id >= 0, id != expected else { return false }
    let first = expected == nil  // left over from before the game was opened
    expected = id
    guard !first, id != current else { return false }
    let here = Set(loaded.map(\.map.id))
    let maps = ([id] + Self.links(id).map(\.id)).filter { !here.contains($0) && reverse[$0] == nil }
    _ = prefetch.retarget(maps.compactMap { Self.catalog[$0] })
    return true
  }

  /// What was unpacked for this visit and is on disk by now: draw it from there, and the
  /// memory is free as soon as the last frame that used it is done. Not during the flip to
  /// 3D, which knows the pieces of a map by their buffer.
  func lighten() {
    guard let device else { return }
    let kept = prefetch.takeKept()
    guard !kept.isEmpty else { return }
    func light(_ map: Region) -> MTLBuffer? {
      guard kept.contains(map.id), let mapping = RegionMapping(map), !mapping.unpacked else { return nil }
      return mapping.buffer(device)
    }
    for i in loaded.indices {
      if let buffer = light(loaded[i].map) {
        loaded[i] = Loaded(map: loaded[i].map, vertices: buffer, offset: loaded[i].offset)
      }
    }
    for id in reverse.keys {
      if let map = Self.catalog[id], let buffer = light(map) { reverse[id] = buffer }
    }
  }

  func select(_ id: Int32, device: MTLDevice) {
    guard id != current || self.device !== device else { return }
    if self.device !== device {
      self.device = device
      loaded = []
      reverse = [:]
    }
    let links = Self.links(id)
    let placements = [Region.Link(id: id, x: 0, z: 0)] + links
    let visible = Set(placements.map(\.id))
    var buffers = reverse.filter { visible.contains($0.key) }
    reverse = [:]

    // The renderer needs every map in view on this frame. The previous edge
    // is kept whole for a U-turn: at most three more maps, 130 MiB of clean
    // file pages today. Only reading ahead has a budget, after what that took.
    var seen = visible
    var slots = 5
    var bytes = Self.budget
    let crossed = loaded.contains { $0.map.id == id } || links.contains { $0.id == current }
    for part in loaded {
      if visible.contains(part.map.id) {
        buffers[part.map.id] = part.vertices
      } else if crossed, seen.insert(part.map.id).inserted {
        reverse[part.map.id] = part.vertices
        slots -= 1
        bytes -= RegionMapping.length(part.map.bytes)
      }
    }
    func reserve(_ map: Region) -> Bool {
      let length = RegionMapping.length(map.bytes)
      guard slots > 0, length <= bytes, seen.insert(map.id).inserted else { return false }
      slots -= 1
      bytes -= length
      return true
    }
    loaded = []
    var next: [Region] = []
    for link in links {
      for exit in Self.links(link.id) {
        if let map = Self.catalog[exit.id], reserve(map) { next.append(map) }
      }
    }
    let mapped = prefetch.retarget(next)
    current = id
    townOffset = nil
    loaded = placements.compactMap { link in
      let key = link.id
      let offset = V2(link.x, link.z)
      if key == Region.town {
        townOffset = offset
        return nil
      }
      guard let map = Self.catalog[key] else { return nil }
      if let buffer = buffers[key] {
        return Loaded(map: map, vertices: buffer, offset: offset)
      }
      guard let mapping = mapped[key] ?? RegionMapping(map),
        let buffer = mapping.buffer(device)
      else { return nil }
      buffers[key] = buffer
      if mapped[key] == nil { prefetch.keep(map, mapping) }
      return Loaded(map: map, vertices: buffer, offset: offset)
    }
  }
}
