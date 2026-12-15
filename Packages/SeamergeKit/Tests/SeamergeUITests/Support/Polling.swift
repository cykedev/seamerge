/// Waits for what a test has no task to await, without a time limit of its own, so that the
/// time limit of the suite decides how long is too long.
@MainActor
enum Polling {
  /// Returns once `condition` holds, looking every `interval`.
  ///
  /// A wait that lasts beyond two seconds prints once what `remaining` says is still missing,
  /// so that a test whose time limit ends the wait tells what it waited for.
  static func until(
    _ condition: () -> Bool, lookingEvery interval: Duration = .milliseconds(10),
    remaining: @autoclosure () -> String
  ) async throws {
    let clock = ContinuousClock()
    let report = clock.now + .seconds(2)
    var hasReported = false
    while !condition() {
      if !hasReported, clock.now >= report {
        print("Still waiting after two seconds for \(remaining())")
        hasReported = true
      }
      try await Task.sleep(for: interval)
    }
  }
}
