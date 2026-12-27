/// How long a window of two folders waits before it shows a file that the user did not choose.
///
/// The files whose change shows without reading them are known first, wherever they stand in the
/// list, and a deleted and an added file may turn out to be one file that moved. So the first
/// file of the list is certain only once the folders are compared, which takes a moment for most
/// folders. The window waits for that and shows one file, rather than one after the other; where
/// the comparison takes longer, it shows the first file known by then.
@MainActor
final class FirstFileWait {
  /// How long the window waits at most from the first file it knows of.
  static let limit = Duration.seconds(1)

  /// Waits until ``limit`` has passed, and throws once the wait is cancelled.
  var waitForLimit: @MainActor () async throws -> Void = {
    try await Task.sleep(for: FirstFileWait.limit)
  }

  /// Whether the limit has passed.
  private(set) var isOver = false

  /// The wait under way, if any.
  private(set) var waiting: Task<Void, Never>?

  /// Begins the wait, unless one is under way, and calls `end` once it is over.
  func begin(_ end: @escaping @MainActor () -> Void) {
    guard waiting == nil else { return }
    let wait = waitForLimit
    waiting = Task { [weak self] in
      do {
        try await wait()
      } catch {
        return
      }
      guard !Task.isCancelled, let self else { return }
      waiting = nil
      isOver = true
      end()
    }
  }

  /// Ends the wait without a word, as the window shows a file, knows all of them or closes.
  func cancel() {
    waiting?.cancel()
    waiting = nil
  }
}
