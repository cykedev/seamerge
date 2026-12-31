import AppKit
import MergeModel

extension SessionWindowController {
  /// Shows the sheet that asks which side to take, for the merge of a file that is not text, as
  /// the window shows.
  func askWhichSideToTakeAsItShows() {
    guard sheetMerge != nil, saves.state != .asking, !hasFinished else { return }
    Task { await askWhichSideToTake() }
  }

  /// Asks which side of the binary file to take as a whole and writes it, which reports the
  /// session as saved, or leaves the file unresolved; asks again after writing failed.
  ///
  /// If another app changed the file since the window opened, a sheet asks first whether to save
  /// over it, and declining leads back to the sides. Asking and writing are one question of the
  /// window, which ends once the window closes.
  func askWhichSideToTake() async {
    guard let merge = sheetMerge, let window else { return }
    await saves.ask { await askWhichSideToTake(of: merge, in: window) }
  }

  /// Asks in `window` which side of `merge` to take until it is written or left unresolved.
  private func askWhichSideToTake(of merge: BinaryMerge, in window: NSWindow) async {
    let headers = presentation.headers
    var known = merge.outputStamp
    while !hasFinished {
      let choice = await prompts.chooseSide(
        ofBinaryFile: merge.name, a: headers[.a]?.distinctName ?? Role.a.letter,
        b: headers[.b]?.distinctName ?? Role.b.letter, in: window)
      guard !hasFinished else { return }
      guard let side = choice else {
        cancel()
        return
      }
      guard await canWriteOutput(of: merge, knownAs: &known, in: window) else { continue }
      do {
        try merge.take(side.role)
      } catch {
        await prompts.reportFailedSaving(
          merge.name, reason: error.localizedDescription, in: window)
        continue
      }
      finish(.saved)
      close()
    }
  }

  /// Tells whether the file that `merge` writes may be written, which `known` stamps as the
  /// window knows it: asks in `window` first whether to save over it if another app changed it.
  ///
  /// Reading the file takes a moment, in which the window may close; it then writes nothing any
  /// more, since it has reported how the merge ended.
  ///
  /// An answer is about the file as it was when the window asked, which `known` stamps then: one
  /// that changed again meanwhile is asked about again. There is nothing to save over in a file
  /// that is not there.
  func canWriteOutput(
    of merge: BinaryMerge, knownAs known: inout FileStamp?, in window: NSWindow
  ) async -> Bool {
    while let onDisk = await FileStamp.read(merge.output), onDisk != known, !hasFinished {
      guard
        await prompts.confirmOverwritingChangedFile(
          merge.name, caller: context.waitingCaller, in: window)
      else { return false }
      known = onDisk
    }
    return !hasFinished
  }
}
