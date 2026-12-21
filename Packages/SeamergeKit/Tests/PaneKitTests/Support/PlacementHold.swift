@testable import PaneKit

/// Places the matches of a search as the app does, but holds the next placement once the
/// matches are placed, until the test lets it go on.
///
/// The finder hands its matches over on the main queue when it likes, and placing them may end
/// before the test looks. Held here, the placement stays under way, as the search waits for it
/// away from the main actor, for as long as the test acts; the matches are placed before, so
/// that only the hold keeps it under way.
@MainActor
final class PlacementHold {
  /// The news that a placement is held, which the test waits for.
  private let held: AsyncStream<Void>
  private let sayHeld: AsyncStream<Void>.Continuation

  /// What the placement held next waits for: its end, as the test lets it go on.
  private var goOn: AsyncStream<Void>?
  private var letGoOn: AsyncStream<Void>.Continuation?

  /// Whether a placement is held now: from the news that it is until it goes on.
  private(set) var isHolding = false

  init() {
    (held, sayHeld) = AsyncStream.makeStream(of: Void.self)
  }

  /// Places the matches, and hands them over after waiting while the test holds this placement.
  nonisolated var placing: PaneSearch.Placing {
    { [self] ranges, text, grids in
      let found = await FoundMatches.placing(ranges, in: text, grids: grids)
      await waitWhileHeld()
      return found
    }
  }

  /// Holds the next placement before it hands the matches over.
  func holdNext() {
    (goOn, letGoOn) = AsyncStream.makeStream(of: Void.self)
  }

  /// Returns once the placement held next waits.
  func untilHeld() async {
    for await _ in held {
      break
    }
  }

  /// Lets the held placement go on.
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
