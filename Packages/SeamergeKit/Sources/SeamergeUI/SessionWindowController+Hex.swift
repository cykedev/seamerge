import AppKit
import ByteCompare
import GitSupport
import MergeModel
import PaneKit

/// The comparison of the bytes of two files that a window waits for with the headers of the files
/// above empty panes.
typealias PendingHex = RunningComparison<Result<HexSides, SessionLoadingError>>

extension SessionWindowController {
  /// The commands that have an effect while the window shows bytes, as far as their requirements
  /// hold: going through the changes and the panes and to an offset, choosing how the bytes line
  /// up, sizing the text, collapsing equal rows, putting the sides the other way round, copying the
  /// offset of selected bytes, opening the file in an editor and showing the details of a side.
  static let commandsOfHex: Set<SessionCommand> = [
    .nextChange, .previousChange, .firstChange, .lastChange, .nextPane, .previousPane, .zoomIn,
    .zoomOut, .actualSize, .showAllLines, .collapseUnchangedLines, .swapSides, .openInEditor,
    .showDetails, .alignInsertedBytes, .compareByOffset, .goToLine, .copyOffset,
  ]

  /// Opens a window for the comparison of the bytes of `old` and `new`, files that are neither
  /// text nor images.
  ///
  /// A comparison that is ready soon opens as it is. A longer one opens with the headers of the
  /// files and empty panes, which fill once it is ready; should it then fail, the window says why.
  /// Closing the window ends the comparison.
  ///
  /// The window compares the files in `mode` should they become text, and their bytes with
  /// `compareBytes` until it shows.
  ///
  /// - Throws: ``SessionLoadingError`` if a file cannot be read, as far as that is known before the
  ///   window opens.
  static func openHex(
    old: SessionFile, new: SessionFile, mode: ComparisonMode, context: SessionContext,
    undoManager: UndoManager, settings: UserSettings,
    comparing compareBytes: @escaping HexSides.Comparing = HexSides.standardComparing
  ) async throws(SessionLoadingError) -> SessionWindowController {
    let files = UnavailableComparison(old: old, new: new, reason: .binaryFile(new.url))
    let readSince = Date()
    let comparison = PendingHex { report in
      await HexSides.reading(old: old, new: new, comparing: compareBytes, reporting: report)
    }
    let controller = SessionWindowController(
      session: try await files.emptySession(keepingLocations: true, mode: mode),
      content: .hex(comparison, of: files), context: context, undoManager: undoManager,
      settings: settings, environment: .standard)
    controller.diskWatch.lookIfModified(since: readSince)
    if let outcome = await outcome(of: comparison.task, within: comparisonWait) {
      // The window of files that cannot be read does not show; the caller tells why. That of a file
      // that another app keeps writing to does, since it compares the file once that is at rest.
      if case .failure(let reason) = outcome, reason != .filesKeepChanging {
        throw reason
      }
      await controller.phase.filling?.value
    }
    return controller
  }

  /// Waits for `comparison`, that of the bytes of `files`, with the headers of the files and empty
  /// panes; the comparison ends with the wait.
  func wait(for comparison: PendingHex, of files: UnavailableComparison) {
    beginWaiting(
      filling: Task { [weak self] in
        let outcome = await withTaskCancellationHandler {
          await comparison.value
        } onCancel: {
          comparison.cancel()
        }
        self?.fill(with: outcome, of: files)
      }, following: comparison.percents)
  }

  /// Shows the bytes of `files` as `outcome` compared them, from the first change, or why they
  /// cannot be compared; VoiceOver hears which, unless the window does not show yet.
  private func fill(
    with outcome: Result<HexSides, SessionLoadingError>, of files: UnavailableComparison
  ) {
    guard !hasFinished else { return }
    endWaiting()
    fadeInTheLines()
    switch outcome {
    case .success(let sides):
      showHex(sides)
    case .failure(let reason):
      showUnavailable(UnavailableComparison(old: files.old, new: files.new, reason: reason))
    }
    sessionDidChange()
    stateDidChange()
    diskWatch.lookAgainIfAsked()
    announceComparedFiles()
  }

  /// Says in the toolbar that the bytes are being compared anew, once that takes a moment, until
  /// the window shows them or something else.
  private func sayThatBytesAreComparedAnew() {
    comparisonProgress.begin(after: ComparisonProgress.comparingAnewDelay) { [weak self] in
      self?.stateDidChange()
    }
  }

  /// Shows the bytes of `sides` side by side in place of the lines of the files: at `place`, where
  /// the window left them, or at `change`, or else at their first change.
  func showHex(_ sides: HexSides, at place: HexPlace? = nil, change: Int? = nil) {
    // The bar hands its focus to a pane, from which it goes on to the bytes.
    presentation.hideFindBar()
    let hadFocus = presentation.allPanes.contains { $0.isShown && $0.holdsFocus }
    let hex = HexPanes(
      sides: sides, leadingSide: presentation.arrangement.leadingSide,
      theme: displayOptions.theme(settings: settings, fontSize: fontSize))
    hex.delegate = self
    phase = .hex(hex)
    if layout.showsSingleColumn {
      layout.showsSingleColumn = false
    }
    placeHexPanes(of: hex)
    if let place {
      hex.show(place)
    } else if let change = change ?? hex.navigation.firstChange {
      hex.showChange(change, motion: .cut)
    }
    guard let window else { return }
    let leading = hex.panes[presentation.arrangement.leadingRole]?.focusView
    window.initialFirstResponder = leading
    if hadFocus || window.firstResponder === window {
      window.makeFirstResponder(leading)
    }
  }

  /// Puts each pane of `hex` in place of the pane of its side, below the line that explains its
  /// changes, if there is one, and keeps the focus in the pane that had it.
  func placeHexPanes(of hex: HexPanes) {
    let focused = focusedHexSide.flatMap { hex.panes[$0.role]?.focusView }
    layout.showInPlaceOfThePanes(
      hex.panes, note: hex.sides.note.map(HexNoteView.init))
    layout.view.layoutSubtreeIfNeeded()
    if let focused {
      window?.makeFirstResponder(focused)
    }
  }

  /// Says in place of the lines, the images or the bytes of the files why `comparison` cannot be
  /// shown, and moves the focus to the list if a pane had it.
  func showUnavailable(_ comparison: UnavailableComparison) {
    let hadFocus = focusedHexSide != nil || focusedImageSide != nil
    phase = .unavailable(comparison)
    layout.showInPlaceOfTheLines(
      UnavailableComparisonView(
        title: comparison.title,
        message: comparison.message(in: collectionNavigator == nil ? context : SessionContext())))
    if hadFocus, let window {
      window.makeFirstResponder(collectionLayout?.fileList.tableView ?? window)
    }
  }

  /// The side whose bytes have the keyboard focus, with the pane of its lines, whose header names
  /// it.
  var focusedHexSide: (role: Role, pane: PaneView)? {
    guard let hex = phase.hex, let window,
      let role = hex.panes.first(where: { $0.value.focusView === window.firstResponder })?.key
    else { return nil }
    return layout.sourcePane(role).map { (role, $0) }
  }

  /// Finds the bytes that were inserted or removed in the files of the window that are not text.
  @objc func alignInsertedBytes(_ sender: Any?) {
    lineUpBytes(by: .alignInsertedBytes)
  }

  /// Compares each byte of the files of the window that are not text with the one at the same
  /// offset.
  @objc func compareByOffset(_ sender: Any?) {
    lineUpBytes(by: .compareByOffset)
  }

  /// Lines up the bytes of the files of the window as `command` says, and compares those in view
  /// anew, which stay as they are meanwhile; the byte at the top stays there, and the current change
  /// is the one at its place.
  ///
  /// Another choice takes the place of one whose comparison still runs.
  private func lineUpBytes(by command: SessionCommand) {
    guard canPerform(command), let hex = phase.hex, let alignment = command.byteAlignment,
      alignment != byteAlignment
    else { return }
    byteAlignment = alignment
    let areCurrent =
      hex.sides.holdsLines
      || filesInPlaceOfTheLines.map { hex.sides.areCurrent(old: $0.old, new: $0.new) } == true
    if hex.sides.areLinedUp(as: alignment), areCurrent {
      // The bytes in view are the ones that the user came back to.
      endReadingAnew()
      stateDidChange()
      return
    }
    Task {
      // Another choice may have come before the task began, also to show the files as text, or the
      // window reads the files anew, which lines the bytes up as chosen.
      guard byteAlignment == alignment, canPerform(command), await compareBytesAnew() else {
        return
      }
      if phase.hex == nil {
        announceComparedFiles()
      } else {
        announceOutcome(of: command)
      }
    }
    stateDidChange()
  }

  /// Compares the bytes in view anew, of the lines that the window holds or of the files on disk;
  /// tells whether the window shows anything new.
  private func compareBytesAnew() async -> Bool {
    holdsLines
      ? await compareBytesOfLines(announcesComparing: true)
      : await readFilesAnew(announcesComparing: true)
  }

  /// Whether the window shows bytes, or waits for a comparison of them, which alone tells how far it
  /// is; it then offers what acts on bytes rather than on lines.
  var showsOrAwaitsBytes: Bool {
    phase.hex != nil || waitsForComparison && comparisonProgress.percent != nil
  }

  /// How the bytes in view line up, or will once they are compared as the user chose: files that are
  /// too large for more, always by offset.
  var shownByteAlignment: ByteAlignment {
    phase.hex?.sides.areTooLargeToAlign == true ? .offset : byteAlignment
  }

  /// Moves the bytes to the change that `jump` lands on, and names it for VoiceOver.
  func jumpToChange(of hex: HexPanes, by jump: BlockNavigation.Jump) {
    guard let index = hex.navigation.target(of: jump) else { return }
    hex.showChange(
      index, motion: displayOptions.reducesMotion ? .cut : .glideWithinAWindowHeight)
    stateDidChange()
    presentation.announce(hex.name(ofChange: index))
  }
}

extension SessionWindowController: HexPanesDelegate {
  func hexPanesDidChange(_ panes: HexPanes) {
    stateDidChange()
  }

  /// Has a file that another app wrote to compared anew once it is at rest; of any other, says in
  /// place of the bytes that the file of `side` cannot be read, and tells VoiceOver.
  func hexPanes(_ panes: HexPanes, cannotReadBytesOf side: Side, because error: ByteCompareError) {
    guard phase.hex === panes, !hasFinished else { return }
    guard error != .changedWhileReading else {
      sayThatBytesAreComparedAnew()
      diskWatch.filesMayHaveChanged()
      return
    }
    guard let files = filesInPlaceOfTheLines else { return }
    let comparison = UnavailableComparison(
      old: files.old, new: files.new,
      reason: .unreadableFile((side == .a ? files.old : files.new).url))
    showUnavailable(comparison)
    sessionDidChange()
    stateDidChange()
    presentation.announce(comparison.title)
  }
}
