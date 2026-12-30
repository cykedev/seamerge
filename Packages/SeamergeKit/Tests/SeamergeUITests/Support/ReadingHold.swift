@testable import SeamergeUI

/// Reads the files of a collection as the app does, but holds the next reading of a file that
/// the window is about to show once the file is read, until the test lets it go on.
///
/// A window waits with the headers of a file above empty panes only until it has the file,
/// which may be at once, as for a file read ahead. The window cannot have the file while its
/// reading is held, so it waits for as long as the test holds the reading; the file is read
/// before, so that only the hold keeps the window waiting.
@MainActor
final class ReadingHold {
  /// The news that a reading is held, which the test waits for.
  private let held: AsyncStream<Void>
  private let sayHeld: AsyncStream<Void>.Continuation

  /// What the reading held next waits for: its end, as the test lets it go on.
  private var goOn: AsyncStream<Void>?
  private var letGoOn: AsyncStream<Void>.Continuation?

  /// Whether a reading is held now: from the news that it is until it goes on.
  private(set) var isHolding = false

  init() {
    (held, sayHeld) = AsyncStream.makeStream(of: Void.self)
  }

  /// Reads a file, and hands it over after waiting while the test holds this reading.
  var readFile: CollectionNavigator.Reading {
    { [self] navigator, file, options, report in
      let read = await navigator.comparison(of: file, options: options, reporting: report)
      await waitWhileHeld()
      return read
    }
  }

  /// Holds the next reading of a file before it hands the file over.
  func holdNext() {
    (goOn, letGoOn) = AsyncStream.makeStream(of: Void.self)
  }

  /// Returns once the reading held next waits.
  func untilHeld() async {
    for await _ in held {
      break
    }
  }

  /// Lets the held reading go on.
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
