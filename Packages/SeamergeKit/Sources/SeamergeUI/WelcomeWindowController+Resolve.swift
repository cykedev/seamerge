import AppKit

/// File > Resolve Conflicts in File…, whose open panel hangs on the welcome window.
extension WelcomeWindowController {
  /// Shows the window in front and on it the open panel for a file with conflict markers, then
  /// opens the merge of the sides its markers set apart, which saves into the file; if the file
  /// has no conflict markers, or broken ones, a sheet on the window says why.
  ///
  /// A sheet of files gives way to the panel, as it does to a sheet of files for another
  /// purpose.
  @objc public func showResolveConflicts(_ sender: Any?) {
    guard let window, canResolveConflicts else { return }
    showWindow(nil)
    if let sheetWindow = filesSheet?.window {
      window.endSheet(sheetWindow)
    }
    guard window.attachedSheet == nil else {
      // The sheet of files lets go of the window only after it has told its delegate.
      pendingFilesSheet = { [weak self] in self?.showResolveConflicts(sender) }
      return
    }
    Task {
      guard let file = await panels.chooseFileToResolve(in: window) else { return }
      open(FileComparison(resolvingConflictsIn: file))
    }
  }

  /// Whether Resolve Conflicts in File… can show its panel: no comparison is being opened, and
  /// no sheet hangs on the window but one of files.
  var canResolveConflicts: Bool {
    guard !isOpening, let window else { return false }
    return window.attachedSheet == nil || window.attachedSheet === filesSheet?.window
  }

  /// Shows the window in front and on it why the file with conflict markers it was to open
  /// cannot be opened, until the user dismisses it.
  func showFailure(_ error: any Error) async {
    guard let window else { return }
    showWindow(nil)
    await panels.showFailure(error, in: window)
  }
}
