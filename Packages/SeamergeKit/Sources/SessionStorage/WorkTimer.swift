import Foundation

/// Runs an action once after a delay, on the main actor: the pace at which a merge window keeps
/// its work on disk.
@MainActor
package protocol WorkTimer {
  /// Calls `action` once, `delay` from now.
  func schedule(after delay: Duration, _ action: @escaping @MainActor () -> Void)
}

/// The timer of the app, a task on the main actor that sleeps for the delay; it wakes also while
/// a menu is open or the user drags, since the main actor runs in those modes of the run loop.
struct SleepingWorkTimer: WorkTimer {
  func schedule(after delay: Duration, _ action: @escaping @MainActor () -> Void) {
    Task {
      do {
        try await Task.sleep(for: delay)
      } catch {
        // Nothing cancels the task.
        return
      }
      action()
    }
  }
}
