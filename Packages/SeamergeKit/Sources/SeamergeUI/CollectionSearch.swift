import Foundation
import MergeModel
import PaneKit

/// The search of a window of several files through the other files of its list, once Find Next
/// or Find Previous has reached the last or the first match of the file in view: which search
/// runs, how far it is, and the match to find in the file it found once that file shows.
///
/// The search reads the files only as it reaches them, one after the other, away from the main
/// actor, and stops at the first that holds a match; the window then shows that file. One search
/// runs at a time: another that begins, another file to show, a change of the files listed and
/// closing the window end it. It tells how far it is once it has taken a moment.
@MainActor
final class CollectionSearch {
  /// A file of the collection as the search reads it.
  struct SearchedFile: Sendable {
    /// Where the file stands in the collection, which names it.
    var path: String

    /// The texts of the file.
    var source: Source
  }

  /// Where the texts of a file come from.
  enum Source: Sendable {
    /// The sides as the window read them already, or as it holds them with copied changes.
    case read([SourceFile])

    /// The sides on disk, read as the window reads the file to show it.
    case onDisk(Session.Inputs<SessionFile>)
  }

  /// Tells whether a file holds a match of a pattern, away from the main actor; `false` for a
  /// file that cannot be read as text.
  typealias Searching = @Sendable (SearchPattern, SearchedFile) async -> Bool

  /// Where a search began: what it searches for, which way, from which selection and current
  /// block, whether the find bar showed, and how the window showed the file.
  ///
  /// A search whose window no longer stands there ends, as after the user closed the find bar,
  /// typed, went to another change, clicked into a pane, or switched how the panes show the
  /// file or how it is compared. Scrolling is reading and leaves the search alone, and so do the
  /// switches that change neither the lines nor where they stand, such as the colors of the
  /// syntax and the size of the text.
  struct Start: Equatable {
    var pattern: SearchPattern
    var isForward: Bool
    var selection: NSRange
    var currentBlock: Int?
    var showsFindBar: Bool

    /// What the panes show and how: their arrangement, lined up or connected, the base, the
    /// single column and the ignored changes.
    var paneSetup: PaneSetup
    var wrapsLines: Bool
    var showsInvisibles: Bool
    var comparisonOptions: ComparisonOptions
  }

  /// How far a search is: which of the files it goes through it searches, counted from 1, and
  /// how many there are.
  struct Progress: Equatable {
    var file: Int
    var count: Int
  }

  /// How long a search runs before the window tells how far it is: a search through the files
  /// of a commit ends well before.
  static let progressDelay = Duration.milliseconds(500)

  /// Waits until a search has taken a moment, ``progressDelay`` by default, and throws once the
  /// wait is cancelled.
  var waitForMoment: @MainActor () async throws -> Void = {
    try await Task.sleep(for: CollectionSearch.progressDelay)
  }

  /// Called whenever the progress to show changes.
  var progressDidChange: @MainActor () -> Void = {}

  /// Called once the progress of a search shows, with the progress.
  var progressDidAppear: @MainActor (Progress) -> Void = { _ in }

  /// The search under way, its number, which tells it from the searches before, and where it
  /// began.
  private var running: (number: Int, task: Task<Void, Never>, start: Start)?

  /// The number of the last search begun.
  private var lastNumber = 0

  /// How far the search under way is, once it has taken a moment; `nil` before, and while no
  /// search runs.
  private(set) var shownProgress: Progress?

  /// How far the search under way is.
  private var progress = Progress(file: 1, count: 0)

  /// The wait for the moment of the search under way.
  private var moment: Task<Void, Never>?

  /// The match to find in a file that the search found, once the window shows the file: its
  /// path, whether to find the first match or the last, and the pattern.
  private var matchToFind: (path: String, forward: Bool, pattern: SearchPattern)?

  /// Whether a search runs.
  var isSearching: Bool { running != nil }

  /// Where the search under way began, if one runs.
  var start: Start? { running?.start }

  /// Whether the window is about to show a file that a search found, and to find its match.
  var waitsToFindMatch: Bool { matchToFind != nil }

  /// The search under way, which ends once it has found a file and the window began to show it,
  /// or found none.
  var task: Task<Void, Never>? { running?.task }

  /// Begins a search from `start` through `count` files that `work` carries out, in place of any
  /// under way, and returns its number, which ``isCurrent(_:)`` and ``end(_:)`` take.
  func begin(
    from start: Start, count: Int, _ work: @escaping @MainActor (Int) async -> Void
  ) -> Int {
    cancel()
    lastNumber += 1
    let number = lastNumber
    progress = Progress(file: 1, count: count)
    let wait = waitForMoment
    moment = Task { [weak self] in
      do {
        try await wait()
      } catch {
        return
      }
      guard !Task.isCancelled, let self, running?.number == number else { return }
      shownProgress = progress
      progressDidChange()
      progressDidAppear(progress)
    }
    running = (number, Task { await work(number) }, start)
    return number
  }

  /// Whether the search with `number` is the one under way.
  func isCurrent(_ number: Int) -> Bool {
    running?.number == number && !Task.isCancelled
  }

  /// Notes that the search with `number` searches its file `file` now, counted from 1.
  func searches(file: Int, in number: Int) {
    guard running?.number == number else { return }
    progress.file = file
    if shownProgress != nil {
      shownProgress = progress
      progressDidChange()
    }
  }

  /// Ends the search with `number`, if it is the one under way.
  func end(_ number: Int) {
    guard running?.number == number else { return }
    running = nil
    endProgress()
  }

  /// Ends the search under way, if any, and forgets the match to find.
  func cancel() {
    matchToFind = nil
    guard let running else { return }
    running.task.cancel()
    self.running = nil
    endProgress()
  }

  /// Finds the first match of `pattern` in the file at `path`, or the last if not `forward`,
  /// once the window shows it.
  func findMatch(of pattern: SearchPattern, forward: Bool, inFileAt path: String) {
    matchToFind = (path, forward, pattern)
  }

  /// Takes the match to find once the file at `path` shows, if it is the file that the search
  /// found: whether to find the first match or the last, and the pattern; forgets it either way.
  func takeMatchToFind(inFileAt path: String) -> (forward: Bool, pattern: SearchPattern)? {
    defer { matchToFind = nil }
    guard let matchToFind, matchToFind.path == path else { return nil }
    return (matchToFind.forward, matchToFind.pattern)
  }

  /// What the line below the list says while a search through the files takes a while: which
  /// of how many files it searches.
  static func progressText(_ file: Int, of count: Int) -> String {
    String(
      localized: "Searching \(file.formatted()) of \(count.formatted()) Files…",
      bundle: .module,
      comment:
        "Sidebar: how many files Find Next has searched for the next match, such as Searching 1,200 of 5,000 Files…."
    )
  }

  private func endProgress() {
    moment?.cancel()
    moment = nil
    guard shownProgress != nil else { return }
    shownProgress = nil
    progressDidChange()
  }

  /// Whether `file` holds a match of `pattern` on either side, away from the main actor; `false`
  /// for a file that cannot be read as text, such as an image.
  @concurrent
  static func search(_ pattern: SearchPattern, in file: SearchedFile) async -> Bool {
    let sides: [SourceFile]
    switch file.source {
    case .read(let files):
      sides = files
    case .onDisk(let files):
      do {
        sides = try await Session.read(files).values
      } catch {
        return false
      }
    }
    return sides.contains { side in side.text.map(pattern.occurs(in:)) ?? false }
  }
}
