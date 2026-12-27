/// Tells VoiceOver how many matches the search found, once they have stayed as they are for a
/// moment.
///
/// The search reports no matches as it begins and its matches as the finder hands them over, in
/// parts for a long text. Said at once, every search that finds something would first be heard
/// as one that finds nothing; only the last report of a quick series is said, and that there are
/// no matches only once it is certain.
@MainActor
final class SearchAnnouncer {
  /// How long the matches stay as they are before VoiceOver hears them: the finder hands over the
  /// first matches of a file of 400 000 lines after about 110 ms, and a search that finds
  /// nothing is heard about 0.4 s after the last key.
  static let quietTime = Duration.milliseconds(400)

  /// Waits until the matches have stayed as they are long enough, ``quietTime`` by default, and
  /// throws once the wait is cancelled.
  var waitForQuiet: @MainActor () async throws -> Void = {
    try await Task.sleep(for: SearchAnnouncer.quietTime)
  }

  /// What the announcer says once the wait is over.
  private let announce: (String) -> Void

  /// The announcement that waits for the matches to stay as they are, if any.
  private(set) var waiting: Task<Void, Never>?

  /// Creates an announcer that says its announcements with `announce`.
  init(announce: @escaping (String) -> Void) {
    self.announce = announce
  }

  isolated deinit {
    cancel()
  }

  /// Says what `text` gives once nothing else is to be said for ``quietTime``, in place of what
  /// waits; says nothing if it gives `nil`, as for a search that is still under way.
  func say(_ text: @escaping @MainActor () async -> String?) {
    waiting?.cancel()
    let wait = waitForQuiet
    waiting = Task { [weak self] in
      do {
        try await wait()
      } catch {
        return
      }
      guard !Task.isCancelled else { return }
      let text = await text()
      guard !Task.isCancelled, let self else { return }
      waiting = nil
      if let text {
        announce(text)
      }
    }
  }

  /// Says nothing of what waits.
  func cancel() {
    waiting?.cancel()
    waiting = nil
  }
}
