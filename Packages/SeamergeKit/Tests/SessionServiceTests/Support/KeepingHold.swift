import FolderCompare
import Foundation
import SessionService

/// Keeps copies of the files of a collection as the app does, but holds the next keeping before
/// it copies, until the test lets it go on.
///
/// The copy is made only once the hold ends, so that it lands after whatever the test did
/// meanwhile, as the copy of a large file does when its window closes while it is copied.
@MainActor
final class KeepingHold {
  /// The news that a keeping is held, which the test waits for.
  private let held: AsyncStream<Void>
  private let sayHeld: AsyncStream<Void>.Continuation

  /// What the keeping held next waits for: its end, as the test lets it go on.
  private var goOn: AsyncStream<Void>?
  private var letGoOn: AsyncStream<Void>.Continuation?

  /// Whether a keeping is held now: from the news that it is until it goes on.
  private(set) var isHolding = false

  init() {
    (held, sayHeld) = AsyncStream.makeStream(of: Void.self)
  }

  /// Keeps a copy of the sides of a file, after waiting while the test holds this keeping.
  var keepFile: SessionCoordinator.Keeping {
    { [self] cache, file, collectionFolder, workingTree throws(CollectionCacheError) in
      await waitWhileHeld()
      return try await cache.keep(file, in: collectionFolder, workingTree: workingTree)
    }
  }

  /// Holds the next keeping before it copies.
  func holdNext() {
    (goOn, letGoOn) = AsyncStream.makeStream(of: Void.self)
  }

  /// Returns once the keeping held next waits.
  func untilHeld() async {
    for await _ in held {
      break
    }
  }

  /// Lets the held keeping go on.
  func release() {
    letGoOn?.finish()
    letGoOn = nil
  }

  private func waitWhileHeld() async {
    guard let goOn else { return }
    self.goOn = nil
    isHolding = true
    sayHeld.yield()
    for await _ in goOn {}
    isHolding = false
  }
}
