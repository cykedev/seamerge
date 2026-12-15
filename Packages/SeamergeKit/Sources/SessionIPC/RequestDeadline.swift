import Synchronization

/// The time a connection has to send its request.
///
/// Once the time is over, the connection reads no further, so that its reader sees the end of the
/// lines, unless the request has arrived before. The time counts only while the Mac is awake: a
/// request that the Mac went to sleep in the middle of still arrives in time.
final class RequestDeadline: Sendable {
  private enum State {
    case waiting
    case met
    case passed
  }

  private let state = Mutex(State.waiting)

  /// Waits for `timeout`, then stops reading from `connection` unless the request has arrived;
  /// returns at once when the calling task is cancelled.
  func enforce(on connection: LineConnection, after timeout: Duration) async {
    do {
      try await Task.sleep(for: timeout, clock: .suspending)
    } catch {
      return
    }
    let passes = state.withLock { state in
      guard state == .waiting else { return false }
      state = .passed
      return true
    }
    if passes {
      connection.stopReading()
    }
  }

  /// Records that the reading of the request has ended, and tells whether it ended in time.
  func meet() -> Bool {
    state.withLock { state in
      guard state == .waiting else { return false }
      state = .met
      return true
    }
  }
}
