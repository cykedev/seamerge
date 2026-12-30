/// Whether the toolbar of a session window says that the files are being compared, and how far that
/// is where the comparison tells it, which it does once a comparison has taken a moment, and not
/// for one that ends before.
///
/// A window says so for the comparison it waits for with the headers of its files above empty
/// panes, and for a comparison anew of the files it shows. One comparison counts at a time: one
/// that begins takes the place of the one before, and keeps the progress in view if it shows.
@MainActor
final class ComparisonProgress {
  /// Whether the comparison under way has taken a moment, so that the toolbar says so.
  private(set) var isShown = false

  /// The percents of its work that the comparison under way has done, if it has told any.
  private(set) var percent: Int?

  /// Called as the comparison under way tells percents for the first time, which only one of bytes
  /// does, and as it gets further while the progress shows.
  var percentDidChange: () -> Void = {}

  /// The wait for the moment of the comparison under way, until it has taken it or ended.
  private var moment: Task<Void, Never>?

  /// The wait for the percents of the comparison under way.
  private var percents: Task<Void, Never>?

  /// How long a window that opens without the lines of its files, or waits for the lines of
  /// another file of its collection, waits before it says that it compares them.
  ///
  /// The empty panes say so already, to the eye and to VoiceOver, so the toolbar waits longer
  /// than for a comparison anew.
  static let waitingDelay: Duration = .milliseconds(500)

  /// How long a comparison anew of the files in view runs before the window says so.
  ///
  /// The lines stay as they were until it ends, so nothing else tells that it runs.
  static let comparingAnewDelay: Duration = .milliseconds(150)

  /// Begins the comparison under way in place of any before it, whose progress `percents` tell, if
  /// it tells any, and shows the progress once it has taken `delay`, then calls `shown`.
  func begin(
    after delay: Duration, following percents: AsyncStream<Int>? = nil,
    then shown: @escaping @MainActor () -> Void
  ) {
    moment?.cancel()
    follow(percents)
    moment = Task { [weak self] in
      do {
        try await Task.sleep(for: delay)
      } catch {
        // The comparison ended before it took a moment.
        return
      }
      // It may also have ended while the task waited for the main actor.
      guard !Task.isCancelled, let self else { return }
      show()
      shown()
    }
  }

  /// Takes over the percents that the comparison under way tells from now on.
  private func follow(_ percents: AsyncStream<Int>?) {
    self.percents?.cancel()
    percent = nil
    self.percents = percents.map { percents in
      Task { [weak self] in
        for await percent in percents {
          // Another comparison may have begun while the task waited for the main actor.
          guard !Task.isCancelled, let self else { return }
          let isFirst = self.percent == nil
          self.percent = percent
          if isFirst || isShown { percentDidChange() }
        }
      }
    }
  }

  /// Says at once that the files are being compared.
  func show() {
    isShown = true
  }

  /// Ends the comparison under way: the progress no longer shows, nor will it.
  func end() {
    moment?.cancel()
    moment = nil
    follow(nil)
    isShown = false
  }
}
