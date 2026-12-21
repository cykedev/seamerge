import MergeModel

@testable import SeamergeUI

/// Compares the files anew as the app does, but holds the next switch of the comparison before
/// it compares, until the test lets it go on.
///
/// A switch runs as a task of its own, which a single yield does not promise has begun, nor
/// that it has not ended yet. Held here, it stays under way, waiting for its comparison away
/// from the main actor, for as long as the test acts.
@MainActor
final class ComparisonHold {
  /// The news that a switch is held, which the test waits for.
  private let held: AsyncStream<Void>
  private let sayHeld: AsyncStream<Void>.Continuation

  /// What the switch held next waits for: its end, as the test lets it go on.
  private var goOn: AsyncStream<Void>?
  private var letGoOn: AsyncStream<Void>.Continuation?

  init() {
    (held, sayHeld) = AsyncStream.makeStream(of: Void.self)
  }

  /// Compares the files anew, after waiting while the test holds this comparison.
  nonisolated var recompute: ComparisonSwitcher.Recomputing {
    { [self] session, options throws(MergeModelError) in
      await waitWhileHeld()
      return try await session.recomputed(options: options)
    }
  }

  /// Holds the next switch before it compares.
  func holdNext() {
    (goOn, letGoOn) = AsyncStream.makeStream(of: Void.self)
  }

  /// Returns once the switch held next waits.
  func untilHeld() async {
    for await _ in held {
      break
    }
  }

  /// Lets the held switch compare and go on.
  func release() {
    letGoOn?.finish()
    letGoOn = nil
  }

  private func waitWhileHeld() async {
    guard let goOn else { return }
    self.goOn = nil
    sayHeld.yield()
    for await _ in goOn {}
  }
}
