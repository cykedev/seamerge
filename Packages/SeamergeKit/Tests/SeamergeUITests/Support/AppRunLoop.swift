import Foundation

/// Turns the run loop of the main thread as the app does: every turn in an autorelease pool of
/// its own.
///
/// The main thread of a test process turns a bare run loop, without a pool around its turns.
/// What the system autoreleases there, outside the jobs of the main actor, then stays until the
/// process ends: the views of the visible lines, as a window is displayed or as a deferred block
/// of AppKit lets go of a text view, with their lines and all that these hold.
@MainActor
final class AppRunLoop {
  private var isOver = false

  /// Carries out `body` while the run loop turns as in the app.
  static func turning(during body: () async throws -> Void) async rethrows {
    let runLoop = AppRunLoop()
    // The main queue, and with it the main actor, goes on in a run loop that a block of the run
    // loop turns; in one that a job of the main actor turns, it would stand still.
    RunLoop.main.perform {
      MainActor.assumeIsolated { runLoop.turnUntilOver() }
    }
    defer { runLoop.isOver = true }
    try await body()
  }

  private func turnUntilOver() {
    while !isOver {
      autoreleasepool {
        _ = CFRunLoopRunInMode(.defaultMode, 0.1, true)
      }
    }
  }
}
