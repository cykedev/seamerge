import Dispatch
import Foundation

/// Returns once the process with `processID` has ended, at once if it ended before, or once the
/// task is cancelled, as at the time limit of a test.
func untilEnded(processID: pid_t) async {
  // A source cancelled before it has its handlers may never call them.
  guard !Task.isCancelled else { return }
  let exit = DispatchSource.makeProcessSource(identifier: processID, eventMask: .exit)
  await withTaskCancellationHandler {
    await withCheckedContinuation { (ended: CheckedContinuation<Void, Never>) in
      exit.setCancelHandler { ended.resume() }
      // The source also reports a process that ended, or was reaped, before it watched.
      exit.setEventHandler { exit.cancel() }
      exit.activate()
    }
  } onCancel: {
    exit.cancel()
  }
}
