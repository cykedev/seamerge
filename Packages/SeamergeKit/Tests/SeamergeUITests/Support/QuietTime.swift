import Testing

@testable import SeamergeUI

/// The time that a window waits for something to stay as it is, the matches of the search or the
/// files on disk, passed by the test rather than by a clock.
///
/// Each wait ends once the test calls ``pass()``, or with an error once its task
/// is cancelled.
@MainActor
final class QuietTime {
  /// The waits under way, by the number they began with.
  private var waits: [Int: CheckedContinuation<Void, any Error>] = [:]

  /// How many waits began so far, which numbers them.
  private var begun = 0

  /// A test waiting for a wait to begin while a condition holds, with what resumes it.
  private var waiter: (condition: () -> Bool, continuation: CheckedContinuation<Void, Never>)?

  /// Has `announcer` wait for this time.
  func install(in announcer: SearchAnnouncer) {
    announcer.waitForQuiet = { [weak self] in try await self?.wait() }
  }

  /// Ends every wait under way, as if the time had passed.
  func pass() {
    let ending = waits.values
    waits = [:]
    for wait in ending {
      wait.resume()
    }
  }

  /// Returns once a wait begins while `condition` holds, or at once if one is under way and it
  /// holds, or once the test is cancelled.
  func waitForWait(until condition: @escaping () -> Bool) async {
    guard waits.isEmpty || !condition() else { return }
    await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        waiter = (condition, continuation)
      }
    } onCancel: {
      Task { @MainActor in self.resumeWaiter() }
    }
  }

  /// Waits until the test passes the time.
  func wait() async throws {
    // A wait cancelled before it began is no wait to pass.
    try Task.checkCancellation()
    begun += 1
    let number = begun
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        waits[number] = continuation
        if let waiter, waiter.condition() {
          resumeWaiter()
        }
      }
    } onCancel: {
      Task { @MainActor in self.cancel(number) }
    }
  }

  private func cancel(_ number: Int) {
    waits.removeValue(forKey: number)?.resume(throwing: CancellationError())
  }

  private func resumeWaiter() {
    let continuation = waiter?.continuation
    waiter = nil
    continuation?.resume()
  }
}
