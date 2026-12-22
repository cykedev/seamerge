import PaneKit

@testable import SeamergeUI

/// Searches the files of a collection as the app does, notes the path of each file it searched,
/// and holds the next search of a file once the file is searched, until the test lets it go on.
///
/// A window searches its files only while it is told of no other search, file or pattern; the
/// search of the file held, the window cannot go on, so that the test can change what the
/// window shows meanwhile and see what becomes of the search.
@MainActor
final class FileSearchHold {
  /// The paths of the files searched, in order.
  private(set) var searchedPaths: [String] = []

  /// The news that a search of a file is held, which the test waits for.
  private let held: AsyncStream<Void>
  private let sayHeld: AsyncStream<Void>.Continuation

  /// What the search held next waits for: its end, as the test lets it go on.
  private var goOn: AsyncStream<Void>?
  private var letGoOn: AsyncStream<Void>.Continuation?

  /// Whether a search of a file is held now: from the news that it is until it goes on.
  private(set) var isHolding = false

  init() {
    (held, sayHeld) = AsyncStream.makeStream(of: Void.self)
  }

  /// Searches a file, notes its path, and hands over whether it holds a match after waiting
  /// while the test holds this search.
  nonisolated var searchFile: CollectionSearch.Searching {
    { [self] pattern, file in
      let found = await CollectionSearch.search(pattern, in: file)
      await didSearch(file.path)
      return found
    }
  }

  /// Holds the next search of a file before it hands over whether the file holds a match.
  func holdNext() {
    (goOn, letGoOn) = AsyncStream.makeStream(of: Void.self)
  }

  /// Returns once the search held next waits.
  func untilHeld() async {
    for await _ in held {
      break
    }
  }

  /// Lets the held search go on.
  func release() {
    letGoOn?.finish()
    letGoOn = nil
  }

  private func didSearch(_ path: String) async {
    searchedPaths.append(path)
    guard let goOn else { return }
    self.goOn = nil
    isHolding = true
    sayHeld.yield()
    for await _ in goOn {}
    isHolding = false
  }
}
