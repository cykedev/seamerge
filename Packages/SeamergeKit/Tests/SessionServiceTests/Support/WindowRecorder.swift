import SeamergeUI
import SessionService

/// A delegate of the coordinator that hands each window that opens to the test.
@MainActor
final class WindowRecorder: SessionCoordinatorDelegate {
  private var count = 0
  private var opened: [SessionWindowController] = []
  private var waiter: CheckedContinuation<Void, Never>?
  private(set) var changeCount = 0

  func sessionCoordinatorDidChangeWindows(_ coordinator: SessionCoordinator) {
    changeCount += 1
    let controllers = coordinator.windowControllers
    if controllers.count > count, let newest = controllers.last {
      opened.append(newest)
      waiter?.resume()
      waiter = nil
    }
    count = controllers.count
  }

  /// Waits for the next window that opens.
  func nextOpened() async -> SessionWindowController {
    if opened.isEmpty {
      await withCheckedContinuation { waiter = $0 }
    }
    return opened.removeFirst()
  }
}
