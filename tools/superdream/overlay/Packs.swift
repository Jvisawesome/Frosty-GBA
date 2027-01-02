import Foundation
import Metal

#if EMERALD_PACKAGE
  import Foundation
#endif

/// Installed assets can be literal or block-compressed. Development assets
/// using the older local format are decoded by Packs.c.
enum Packs {
  static func file(_ url: URL) throws -> Data {
    try Data(contentsOf: url, options: .alwaysMapped)
  }
  static func data(_ url: URL) throws -> Data {
    if let data = portRead(url) { return data }
    let data = try file(url)
    #if EMERALD_PACKAGE
      
    #endif
    let size = data.withUnsafeBytes { Int(packSize($0.baseAddress, $0.count)) }
    guard size > 0 else { return data }
    guard let room = calloc(1, size) else { throw CocoaError(.fileReadTooLarge) }
    let whole = Data(bytesNoCopy: room, count: size, deallocator: .free)
    guard unpack(data, room) else { throw CocoaError(.fileReadCorruptFile) }
    return whole
  }
  /// A buffer with the whole file, or nil unless it has exactly this many bytes.
  static func buffer(_ url: URL, _ bytes: Int, _ device: MTLDevice) -> MTLBuffer? {
    guard let data = try? file(url) else { return nil }
    let size = compactSize(data)
    guard size > 0 else {
      guard data.count == bytes else { return nil }
      return data.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: bytes, options: .storageModeShared) }
    }
    guard size == bytes, let buffer = device.makeBuffer(length: bytes, options: .storageModeShared),
      unpack(data, buffer.contents())
    else { return nil }
    return buffer
  }
  static func compactSize(_ data: Data) -> Int {
    #if EMERALD_PACKAGE
      
    #endif
    return data.withUnsafeBytes { Int(packSize($0.baseAddress, $0.count)) }
  }
  /// All cores share the work. A block takes about half a millisecond.
  static func unpack(_ pack: Data, _ room: UnsafeMutableRawPointer) -> Bool {
    #if EMERALD_PACKAGE
    #endif
    return pack.withUnsafeBytes { raw in
      nonisolated(unsafe) let raw = raw, room = room.assumingMemoryBound(to: UInt8.self)
      let failed = NSLock()
      nonisolated(unsafe) var good = true
      DispatchQueue.concurrentPerform(iterations: Int(packBlocks(raw.baseAddress))) { i in
        if !packUnpack(raw.baseAddress, raw.count, UInt32(i), room) { failed.withLock { good = false } }
      }
      return good
    }
  }
}
