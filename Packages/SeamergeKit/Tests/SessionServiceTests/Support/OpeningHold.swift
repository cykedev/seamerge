import Foundation
import SessionStorage

/// Holds the opening of merges after their files are read and before their windows fill, until the
/// test lets them go on.
///
/// A window looks up the work kept for its merge once it has read the files, and compares them
/// only then. The store of that work does one thing at a time, and here waits for the test while
/// it clears out expired work, as at launch. Meanwhile a merge shows its window without lines.
@MainActor
final class OpeningHold {
  /// The store that a coordinator in the test keeps the work of merges in.
  let store: MergeWorkStore

  private let gate: DispatchSemaphore
  private let clearing: Task<Void, Never>

  /// Makes a store in the folder of the work of `sandbox`, which waits from now on.
  init(in sandbox: ServiceSandbox) async throws {
    let folder = sandbox.folder.appending(path: "Merges", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let gate = DispatchSemaphore(value: 0)
    let (arrivals, arrival) = AsyncStream.makeStream(of: Void.self)
    let store = MergeWorkStore(folder: folder) {
      arrival.yield()
      gate.wait()
      gate.signal()
      return .now
    }
    self.gate = gate
    self.store = store
    clearing = Task { await store.removeExpired() }
    for await _ in arrivals {
      break
    }
  }

  /// Lets the merges go on, now and from now on.
  func release() {
    gate.signal()
  }
}
