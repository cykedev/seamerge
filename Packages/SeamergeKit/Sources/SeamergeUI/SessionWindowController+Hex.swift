import AppKit
import ByteCompare
import GitSupport
import MergeModel
import PaneKit

/// The comparison of the bytes of two files that a window waits for with the headers of the files
/// above empty panes.
typealias PendingHex = Task<Result<HexSides, SessionLoadingError>, Never>

extension SessionWindowController {
  /// The commands that have an effect while the window shows bytes, as far as their requirements
  /// hold: going through the changes and the panes, sizing the text, collapsing equal rows,
  /// putting the sides the other way round, opening the file in an editor and showing the
  /// details of a side.
  static let commandsOfHex: Set<SessionCommand> = [
    .nextChange, .previousChange, .firstChange, .lastChange, .nextPane, .previousPane, .zoomIn,
    .zoomOut, .actualSize, .showAllLines, .collapseUnchangedLines, .swapSides, .openInEditor,
    .showDetails,
  ]

  /// Opens a window for the comparison of the bytes of `old` and `new`, files that are neither
  /// text nor images.
  ///
  /// A comparison that is ready soon opens as it is. A longer one opens with the headers of the
  /// files and empty panes, which fill once it is ready; should it then fail, the window says why.
  /// Closing the window ends the comparison.
  ///
  /// - Throws: ``SessionLoadingError`` if a file cannot be read, as far as that is known before the
  ///   window opens.
  static func openHex(
    old: SessionFile, new: SessionFile, context: SessionContext, undoManager: UndoManager,
    settings: UserSettings
  ) async throws(SessionLoadingError) -> SessionWindowController {
    let files = UnavailableComparison(old: old, new: new, reason: .binaryFile(new.url))
    let readSince = Date()
    let comparison = PendingHex.detached(priority: .userInitiated) {
      await HexSides.reading(old: old, new: new)
    }
    let controller = SessionWindowController(
      session: try await files.emptySession(keepingLocations: true),
      content: .hex(comparison, of: files), context: context, undoManager: undoManager,
      settings: settings, environment: .standard)
    controller.diskWatch.lookIfModified(since: readSince)
    if let outcome = await outcome(of: comparison, within: comparisonWait) {
      // The window of files that cannot be read does not show; the caller tells why.
      if case .failure(let reason) = outcome {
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
      })
  }

  /// Shows the bytes of `files` as `outcome` compared them, from the first change, or why they
  /// cannot be compared; VoiceOver hears which, unless the window does not show yet.
  private func fill(
    with outcome: Result<HexSides, SessionLoadingError>, of files: UnavailableComparison
  ) {
    guard !hasFinished else { return }
    endWaiting()
    fadeInTheLines()
    show(outcome, of: files)
    diskWatch.lookAgainIfAsked()
    announceComparedBytes()
  }

  /// Shows the bytes of `files` as `outcome` compared them, at `place`, or why they cannot be
  /// compared.
  private func show(
    _ outcome: Result<HexSides, SessionLoadingError>, of files: UnavailableComparison,
    at place: HexPlace? = nil
  ) {
    switch outcome {
    case .success(let sides):
      showHex(sides, at: place)
    case .failure(let reason):
      showUnavailable(UnavailableComparison(old: files.old, new: files.new, reason: reason))
    }
    sessionDidChange()
    stateDidChange()
  }

  /// Tells VoiceOver how many changes the bytes have, or why they cannot be compared, unless the
  /// window does not show yet.
  private func announceComparedBytes() {
    guard window?.isVisible == true else { return }
    presentation.announce(phase.unavailable?.title ?? comparedAnnouncement)
  }

  /// Compares the files of `hex` anew if one of them is another one on disk since, and shows them
  /// where they stood, as far as the place is still there; or says why they cannot be compared, as
  /// when a file is gone or another app does not stop writing to it.
  ///
  /// The comparison ends if the window shows something else meanwhile.
  func reloadChangedBytes(of hex: HexPanes) async {
    guard let files = comparedFiles,
      hex.hasFailed || !hex.sides.areCurrent(old: files.old, new: files.new)
    else { return }
    collectionNavigator?.shownFileChangedOnDisk()
    sayThatBytesAreComparedAnew()
    let comparison = Task { [compareBytes] in
      await HexSides.reading(old: files.old, new: files.new, comparing: compareBytes)
    }
    hex.comparingAnew = comparison
    let outcome = await comparison.value
    guard phase.hex === hex, !hasFinished else { return }
    let role = focusedHexSide?.role
    show(outcome, of: files, at: hex.place)
    if let role, let pane = phase.hex?.panes[role] {
      window?.makeFirstResponder(pane.focusView)
    }
    if phase.hex?.sides.comparison != hex.sides.comparison {
      announceComparedBytes()
    }
  }

  /// Shows the bytes of the files of `images`, one of which is no image any more, or says why they
  /// cannot be compared.
  func showBytes(inPlaceOf images: ImagePanes) async {
    guard let files = comparedFiles else { return }
    let outcome = await HexSides.reading(old: files.old, new: files.new)
    guard phase.images === images, !hasFinished else { return }
    show(outcome, of: files)
  }

  /// The files whose bytes or images the window showed until one of them could not be read, as while
  /// a build writes it anew, or `nil`.
  var unreadableFiles: UnavailableComparison? {
    guard case .unreadableFile = phase.unavailable?.reason,
      presentation.changes.session.kind == .diff
    else { return nil }
    return comparedFiles
  }

  /// Shows `files`, one of which could not be read, if both can be again: their images, or else
  /// their bytes.
  func showFilesThatAreBack(_ files: UnavailableComparison) async {
    let images = await ImageSides.read(old: files.old, new: files.new)
    let outcome =
      images == nil ? await HexSides.reading(old: files.old, new: files.new) : nil
    guard unreadableFiles?.new.url == files.new.url, !hasFinished else { return }
    if let images {
      showImages(images)
      sessionDidChange()
      stateDidChange()
    } else if let outcome {
      if case .failure(.unreadableFile) = outcome { return }
      show(outcome, of: files)
      announceComparedBytes()
    }
  }

  /// The files of the comparison, which are not text; `nil` for sides that lie in no file.
  private var comparedFiles: UnavailableComparison? {
    let inputs = presentation.changes.session.inputs
    guard let old = Self.file(inputs.a), let new = Self.file(inputs.b) else { return nil }
    return UnavailableComparison(old: old, new: new, reason: .binaryFile(new.url))
  }

  /// Says in the toolbar that the bytes are being compared anew, once that takes a moment, until
  /// the window shows them or something else.
  private func sayThatBytesAreComparedAnew() {
    comparisonProgress.begin(after: ComparisonProgress.comparingAnewDelay) { [weak self] in
      self?.stateDidChange()
    }
  }

  /// Shows the bytes of `sides` side by side in place of the lines of the files: at `place`, where
  /// the window left them, or at their first change.
  func showHex(_ sides: HexSides, at place: HexPlace? = nil) {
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
    } else if let first = hex.navigation.firstChange {
      hex.showChange(first, motion: .cut)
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
      hex.panes, note: hex.sides.note.map(HexNoteView.init(text:)))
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
    guard let files = comparedFiles else { return }
    let comparison = UnavailableComparison(
      old: files.old, new: files.new,
      reason: .unreadableFile((side == .a ? files.old : files.new).url))
    showUnavailable(comparison)
    sessionDidChange()
    stateDidChange()
    presentation.announce(comparison.title)
  }
}
