import AppKit
import MergeModel

extension SessionWindowController {
  /// Shows the sheet that asks which side to take, for the merge of a file that is not text, as
  /// the window shows.
  func askWhichSideToTakeAsItShows() {
    guard binaryMerge != nil, saves.state != .asking, !hasFinished else { return }
    Task { await askWhichSideToTake() }
  }

  /// Asks which side of the binary file to take as a whole and writes it, which reports the
  /// session as saved, or leaves the file unresolved; asks again after writing failed.
  ///
  /// Asking and writing are one question of the window, which ends once the window closes.
  func askWhichSideToTake() async {
    guard let merge = binaryMerge, let window else { return }
    await saves.ask { await askWhichSideToTake(of: merge, in: window) }
  }

  /// Asks in `window` which side of `merge` to take until it is written or left unresolved.
  private func askWhichSideToTake(of merge: BinaryMerge, in window: NSWindow) async {
    let headers = presentation.headers
    while !hasFinished {
      let choice = await prompts.chooseSide(
        ofBinaryFile: merge.name, a: headers[.a]?.distinctName ?? Role.a.letter,
        b: headers[.b]?.distinctName ?? Role.b.letter, in: window)
      guard let side = choice else {
        cancel()
        return
      }
      do {
        try merge.take(side)
      } catch {
        await prompts.reportFailedSaving(
          merge.name, reason: error.localizedDescription, in: window)
        continue
      }
      finish(.saved)
      close()
    }
  }
}
