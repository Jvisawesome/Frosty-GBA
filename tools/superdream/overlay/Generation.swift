#if EMERALD_PACKAGE
import Foundation

enum EmeraldGeneration {
  // Only the session owner binds a generation. The file importer cannot
  // replace the root under the active renderer.
  private static let lock = NSLock()
  nonisolated(unsafe) private static var binding: (root: URL, session: UInt64)?
  static var root: URL {
    lock.withLock {
      guard let binding else { preconditionFailure("No active session") }
      return binding.root
    }
  }
  static func portSession(_ root: URL) {
    lock.withLock { binding = (root, (binding?.session ?? 0) &+ 1) }
    BattleStage.resetSession()
  }
  fileprivate static var session: UInt64 { lock.withLock { binding?.session ?? 0 } }

  /// On the game thread after a successful mount, before constructing the controller.
  /// This also retires mutable render state when the same root is opened again.
  @MainActor static func beginSession(in root: URL) {
    lock.withLock { binding = (root, (binding?.session ?? 0) &+ 1) }
    BattleStage.resetSession()
  }
}

/// One lazily loaded snapshot per catalog, including empty and nil results.
/// Like the mounted root, these slots belong to the game thread. Workers get
/// the resolved values or URLs, never a reference back to a slot.
final class GenerationValue<Value> {
  private let load: (URL) -> Value
  private let lock = NSLock()
  private var entry: (root: URL, session: UInt64, value: Value)?

  init(_ load: @escaping (URL) -> Value) { self.load = load }

  func value(at root: URL) -> Value {
    let session = EmeraldGeneration.session
    return lock.withLock {
      if let entry, entry.session == session, entry.root == root { return entry.value }
      let value = load(root)
      entry = (root, session, value)
      return value
    }
  }
}
#endif
