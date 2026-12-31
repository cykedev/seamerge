import Foundation
import SessionStorage

/// Watches the files of a session window on disk and has its delegate reload them once they may
/// have changed: once for every burst of changes, and once more after the window was busy.
///
/// Another app may take a while to write a file, as `command > file` does, which empties it
/// first. The watch therefore waits until the files are at rest: two looks a moment apart find
/// them the same. It waits for so long at most, for a file that never rests, such as a log,
/// unless the window gave up on just such a file. Only
/// the question waits; saving looks at the file itself right before it writes.
///
/// The watch never reads a file. It tells its delegate when to look, remembers the bytes the
/// window has seen of each file, and holds back while the window reloads, saves or compares;
/// a change that arrives meanwhile is looked at once the window calls ``lookAgainIfAsked()``.
@MainActor
final class DiskWatch {
  /// Whether a window can reload its files now.
  enum Readiness {
    /// It shows files that it can reload.
    case ready

    /// It gave up on files that another app did not stop writing to, and reloads them once they
    /// have been at rest for a few seconds, however long that takes.
    case readyAtRest

    /// It works with its files, as while it saves or compares them; it looks at them afterwards.
    case busy

    /// It has no files to reload: it closed, or shows why its files cannot be compared.
    case nothingToReload
  }

  /// Tells whether the window can reload its files, and reloads them.
  weak var delegate: (any DiskWatchDelegate)?

  /// Waits from one look at whether the files are at rest to the next, and throws once its task
  /// is cancelled.
  typealias Pause = @MainActor () async throws -> Void

  private let pause: Pause

  private var watchers: [FileWatcher] = []

  /// The look at the files that is on its way, which the changes that arrive before it join.
  private var pendingLook: Task<Void, Never>?

  /// The files as they were at rest last: an empty file that was not empty then, or not there,
  /// is one that another app just began to write.
  private var filesAtRest: [URL: FileState] = [:]

  /// Whether the delegate reloads the files now.
  private(set) var isReloading = false

  /// Whether the files may have changed while the window was busy.
  private var looksAgainOnceFree = false

  /// The bytes of each file that the window has seen, reloaded or not.
  private var seenBytes: [URL: Data] = [:]

  /// Creates a watch that waits with `pause` between two looks at whether the files are at rest.
  init(pause: @escaping Pause = DiskWatch.standardPause) {
    self.pause = pause
  }

  /// The pause of the app: how long files stay as they are before the window looks at them.
  static func standardPause() async throws {
    try await Task.sleep(for: .milliseconds(300))
  }

  /// The files watched, in the order they were given.
  var watchedURLs: [URL] {
    watchers.map(\.url)
  }

  /// Watches the files at `urls`, each once; files watched already go on being watched.
  func watch(_ urls: [URL]) {
    let unique = urls.reduce(into: [URL]()) { unique, url in
      if !unique.contains(url) {
        unique.append(url)
      }
    }
    guard unique != watchedURLs else { return }
    filesAtRest = Self.states(of: unique)
    watchers = unique.map { url in
      FileWatcher(url: url) { [weak self] in self?.filesMayHaveChanged() }
    }
  }

  /// Stops watching, as the window closes.
  func stop() {
    watchers = []
    pendingLook?.cancel()
    pendingLook = nil
  }

  /// Looks at the files as soon as they are at rest, once for every change that arrives before;
  /// the watchers of the files call it whenever one of them may have changed.
  func filesMayHaveChanged() {
    guard let delegate, pendingLook == nil,
      delegate.readinessToReload(for: self) != .nothingToReload
    else { return }
    pendingLook = Task {
      do {
        try await waitUntilFilesRest()
      } catch {
        // The watch stopped.
        return
      }
      guard !Task.isCancelled else { return }
      await reloadChangedFiles()
    }
  }

  /// Returns once two looks at the files find them the same, none of them just emptied or created
  /// empty, or after ``mostPauses``.
  ///
  /// For a window that gave up on files that another app did not stop writing to, it returns only
  /// once they have stayed the same for ``pausesOfALongRest``: a file written every second would
  /// otherwise be compared in vain after each time.
  func waitUntilFilesRest() async throws {
    var states = Self.states(of: watchedURLs)
    var (pauseCount, quietCount) = (0, 0)
    while true {
      try await pause()
      let later = Self.states(of: watchedURLs)
      let gaveUp = delegate?.readinessToReload(for: self) == .readyAtRest
      let isBeingFilled = later.contains { url, state in
        state.size == 0 && filesAtRest[url]?.size != 0
      }
      quietCount = later == states && (gaveUp || !isBeingFilled) ? quietCount + 1 : 0
      pauseCount += 1
      states = later
      if quietCount >= (gaveUp ? Self.pausesOfALongRest : 1) { break }
      if !gaveUp, pauseCount >= Self.mostPauses { break }
    }
    filesAtRest = states
  }

  /// How often the watch waits for files to be at rest, three seconds in all in the app.
  private static let mostPauses = 10

  /// How long files rest before a window that gave up on them looks again, three seconds in the
  /// app.
  private static let pausesOfALongRest = 10

  /// The states of the files at `urls` that exist.
  private static func states(of urls: [URL]) -> [URL: FileState] {
    urls.reduce(into: [:]) { states, url in states[url] = FileState(of: url) }
  }

  /// Has the delegate reload what changed on disk, unless the window has nothing to reload;
  /// while it reloads or is busy otherwise, it looks again once it is free.
  func reloadChangedFiles() async {
    pendingLook = nil
    guard let delegate else { return }
    switch delegate.readinessToReload(for: self) {
    case .nothingToReload:
      return
    case .busy:
      looksAgainOnceFree = true
      return
    case .ready, .readyAtRest:
      guard !isReloading else {
        looksAgainOnceFree = true
        return
      }
    }
    await whileReloading { await delegate.reloadChangedFiles(for: self) }
    lookAgainIfAsked()
  }

  /// Carries out `reload`, which reloads files of the window, as the reload under way; the delegate
  /// hears when it ends.
  ///
  /// - Precondition: No other reload is under way.
  func whileReloading(_ reload: () async -> Void) async {
    precondition(!isReloading, "One reload runs at a time")
    isReloading = true
    await reload()
    isReloading = false
    delegate?.diskWatchDidReload(self)
  }

  /// Looks at the files once more if they may have changed while the window was busy; the window
  /// calls it whenever it is done with what kept it busy.
  func lookAgainIfAsked() {
    guard looksAgainOnceFree else { return }
    looksAgainOnceFree = false
    filesMayHaveChanged()
  }

  /// Looks at the files once if one of them may have been modified since `date`, when the
  /// window began to read them; a change before the watchers began goes unreported otherwise.
  ///
  /// Only the dates are read, not the files; a file whose date cannot be read is looked at.
  func lookIfModified(since date: Date) {
    let isModified = watchedURLs.contains { url in
      let attributes: [FileAttributeKey: Any]
      do {
        attributes = try FileManager.default.attributesOfItem(
          atPath: url.path(percentEncoded: false))
      } catch {
        return true
      }
      // A device such as /dev/null, the missing side of a new file, changes all the time.
      guard attributes[.type] as? FileAttributeType == .typeRegular else { return false }
      return (attributes[.modificationDate] as? Date).map {
        Self.mayHaveBeenModified(at: $0, since: date)
      } ?? true
    }
    if isModified {
      filesMayHaveChanged()
    }
  }

  /// Whether a file whose date of modification is `modified` may have changed at or after
  /// `date`.
  ///
  /// A date with a fraction of a second comes from a file system that keeps them, and is taken
  /// as it is. A date in whole seconds may be cut down to them, or to two, as HFS+, SMB and FAT
  /// do, so it counts as modified up to two seconds before. A change that keeps the date of the
  /// file, as a copy that keeps it does, or the clock of a server that lags behind, goes unseen
  /// here; the watchers tell of every change after they began.
  static func mayHaveBeenModified(at modified: Date, since date: Date) -> Bool {
    let isInWholeSeconds =
      modified.timeIntervalSinceReferenceDate.rounded(.down)
      == modified.timeIntervalSinceReferenceDate
    return modified >= (isInWholeSeconds ? date - coarseDateLeeway : date)
  }

  /// How far a date in whole seconds may lie before the moment the file changed.
  private static let coarseDateLeeway: TimeInterval = 2

  /// Whether the window has seen `bytes` as the content of the file at `url` before, reloaded
  /// or not, so that it neither reloads nor asks about them again.
  func hasSeen(_ bytes: Data, at url: URL) -> Bool {
    seenBytes[url] == bytes
  }

  /// Notes that the window has seen `bytes` as the content of the file at `url`.
  func remember(_ bytes: Data, at url: URL) {
    seenBytes[url] = bytes
  }
}
