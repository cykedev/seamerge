import AppKit
import ByteCompare
import FolderCompare
import GitSupport
import MergeModel
import PaneKit
import os

/// Reading files anew that show something else than their lines, their images, their bytes, or
/// why they cannot be compared, and comparing the bytes of the lines that the window holds.
extension SessionWindowController {
  /// The files of the comparison, which are not text; `nil` for a merge and for sides that lie in
  /// no file.
  var filesInPlaceOfTheLines: UnavailableComparison? {
    let session = presentation.changes.session
    guard session.kind == .diff, let old = Self.file(session.inputs.a),
      let new = Self.file(session.inputs.b)
    else { return nil }
    return UnavailableComparison(old: old, new: new, reason: .binaryFile(new.url))
  }

  /// How the window compares the files that it reads now.
  var readingOptions: ReadingOptions {
    ReadingOptions(
      mode: comparisonOptions.mode, ignoreRules: requestedIgnoreRules,
      byteAlignment: byteAlignment, chosenViews: chosenViews)
  }

  /// Whether the window holds the lines of its files, which it shows, or whose bytes or drawing it
  /// shows in their place.
  var holdsLines: Bool {
    switch phase {
    case .ready: true
    case .hex(let hex): hex.sides.holdsLines
    case .images(let images): images.sides.areDrawings
    case .loading, .unavailable, .placeholder: false
    }
  }

  /// Compares the files of `hex` anew if one of them is another one on disk since.
  func reloadChangedBytes(of hex: HexPanes) async {
    guard let files = filesInPlaceOfTheLines,
      hex.hasFailed || !hex.sides.areCurrent(old: files.old, new: files.new)
    else { return }
    await reloadInPlaceOfTheLines()
  }

  /// Reads the files anew after one of them changed on disk, and tells VoiceOver what became of
  /// them, unless their bytes differ as before.
  func reloadInPlaceOfTheLines() async {
    let comparison = phase.hex?.sides.comparison
    guard await readFilesAnew() else { return }
    if comparison == nil || comparison != phase.hex?.sides.comparison {
      announceComparedFiles()
    }
  }

  /// Reads the files anew, which show no lines, and shows them as a window that opens with them
  /// does: their lines if they are text by now, or their images, or their bytes, where they stood
  /// as far as the place is still there; or says why they cannot be compared, as when a file is
  /// gone or another app does not stop writing to it.
  ///
  /// Tells whether the window shows anything new. It does not if it is to show something else
  /// meanwhile, if it closes or if it reads the files once more, each of which ends the reading, nor
  /// if the files cannot be compared for the same reason as before. With `announcesComparing`,
  /// VoiceOver hears that the files are being compared once that takes a moment, as after a command.
  func readFilesAnew(announcesComparing: Bool = false) async -> Bool {
    guard let files = filesInPlaceOfTheLines else { return false }
    let file = collectedFileInView
    collectionNavigator?.shownFileChangedOnDisk()
    if let file {
      collectionNavigator?.forgetReading(at: file.path)
    }
    let generation = collectionNavigator?.diskGeneration
    let outcome = await outcomeOfReading(announcesComparing: announcesComparing) {
      [readingOptions, compareBytes, shownPath] report in
      try await CollectedComparison(
        old: files.old, new: files.new, at: shownPath, options: readingOptions,
        comparingBytesWith: compareBytes, reporting: report)
    }
    guard let (read, reading) = outcome else { return false }
    let lines = await presentation.prepareLoaded(read.session)
    let offsets = await offsetsOfLines(in: read)
    guard readingAnew?.task == reading.task else { return false }
    endReadingAnew()
    if let collectionNavigator, let file, let generation {
      collectionNavigator.keep(read, of: file, readIn: generation)
    }
    guard read.unavailable == nil || read.unavailable?.reason != phase.unavailable?.reason else {
      stateDidChange()
      return false
    }
    show(read, lines: lines, beginningAt: offsets)
    return true
  }

  /// Compares the bytes of the lines that the window holds, copied changes included, and shows them:
  /// in place of the lines at the current change, or in place of the bytes before where these
  /// stood.
  ///
  /// Tells whether the window shows them, as ``readFilesAnew(announcesComparing:)`` does.
  func compareBytesOfLines(announcesComparing: Bool = false) async -> Bool {
    while holdsLines {
      let session = presentation.changes.session
      let outcome = await outcomeOfReading(announcesComparing: announcesComparing) {
        [byteAlignment, compareBytes] report in
        var held = CollectedComparison(session: session, unavailable: nil)
        try await held.compareBytesOfLines(
          alignment: byteAlignment, with: compareBytes, reporting: report)
        return held
      }
      guard let (read, _) = outcome, let sides = read.hex else { return false }
      endReadingAnew()
      // A change may have been copied meanwhile, which the bytes lack.
      guard Self.haveSameContent(session.inputs, presentation.changes.session.inputs) else {
        continue
      }
      let focusedRole = roleWithFocus
      if let place = phase.hex?.place {
        showHex(sides, at: place)
      } else {
        showHex(
          sides, change: presentation.currentBlock.flatMap { self.change(ofBlock: $0, in: sides) })
      }
      if let focusedRole {
        focus(focusedRole)
      }
      sessionDidChange()
      stateDidChange()
      return true
    }
    return false
  }

  /// Runs `read` away from the main actor in place of any reading before, and tells its outcome
  /// with the reading itself; `nil` if it failed, or if it ended early, as it does once the window
  /// reads something else, shows something else or closes.
  ///
  /// Once the reading takes a moment, the toolbar says that the files are being compared, and with
  /// `announcesComparing` VoiceOver does too.
  private func outcomeOfReading(
    announcesComparing: Bool,
    _ read:
      @escaping @Sendable (_ report: @escaping @Sendable (Int) -> Void) async throws ->
      CollectedComparison
  ) async -> (read: CollectedComparison, reading: RunningComparison<CollectedComparison?>)? {
    endReadingAnew()
    let reading = RunningComparison<CollectedComparison?> { report in
      do {
        return try await read(report)
      } catch is CancellationError {
        return nil
      } catch {
        Self.logger.error("Cannot read the files anew: \(error, privacy: .public)")
        return nil
      }
    }
    readingAnew = reading
    comparisonProgress.begin(
      after: ComparisonProgress.comparingAnewDelay, following: reading.percents
    ) { [weak self] in
      guard let self else { return }
      stateDidChange()
      if announcesComparing {
        presentation.announce(SessionToolbar.comparingText)
      }
    }
    let outcome = await reading.value
    guard readingAnew?.task == reading.task else { return nil }
    guard let outcome else {
      endReadingAnew()
      stateDidChange()
      return nil
    }
    return (outcome, reading)
  }

  /// Where the lines of `read` begin in the bytes in view, which the lines take the place of; `nil`
  /// where the window shows no bytes, or `read` no lines.
  private func offsetsOfLines(in read: CollectedComparison) async -> LineOffsets? {
    guard phase.hex != nil, read.hex == nil, read.images == nil, read.unavailable == nil else {
      return nil
    }
    return await LineOffsets(read.session)
  }

  /// The file of the collection that the window shows; the navigator is on its way to the next one
  /// before that is ready to show.
  private var collectedFileInView: CollectedFile? {
    collection?.files.first { $0.path == context.difftool?.path }
  }

  /// Ends the reading of the files anew, if one runs, whose outcome no one waits for any more.
  func endReadingAnew() {
    guard let readingAnew else { return }
    readingAnew.cancel()
    self.readingAnew = nil
    comparisonProgress.end()
  }

  /// The side whose lines, image or bytes have the keyboard focus.
  var roleWithFocus: Role? {
    focusedHexSide?.role ?? focusedImageSide?.role
      ?? layout.sourcePanes.first { $0.pane.isShown && $0.pane.holdsFocus }?.role
  }

  /// Shows `read`, the files in view read anew, whose panes show `lines` if they are text, with the
  /// focus on the side that has it; in place of bytes, the lines show from the change at which the
  /// bytes stood, as `offsets`, where the lines begin in these, tell it.
  private func show(
    _ read: CollectedComparison, lines: PreparedSession, beginningAt offsets: LineOffsets?
  ) {
    let focusedRole = roleWithFocus
    if holdsLines || read.hex?.holdsLines == true {
      take(lines)
    }
    if let unavailable = read.unavailable {
      showUnavailable(unavailable)
    } else if let images = read.images {
      showImages(images)
    } else if let hex = read.hex {
      showHex(hex, at: phase.hex?.place)
    } else {
      let hex = phase.hex
      showLines(lines)
      if let hex, let offsets {
        goToChange(of: hex, amongLinesAt: offsets)
      }
    }
    if let focusedRole, phase.unavailable == nil {
      focus(focusedRole)
    }
    sessionDidChange()
    stateDidChange()
  }

  /// Shows `lines`, those of files that were not text before, from their first change.
  private func showLines(_ lines: PreparedSession) {
    phase = .ready
    layout.showLinesAgain()
    restoreLineArrangement()
    take(lines)
  }

  /// Takes `lines`, as the files on disk have them, in place of those that the window holds, which
  /// are those of the files as they were before.
  ///
  /// The steps of undo go, as when the window shows another file: they would bring back copied
  /// changes of files that the window no longer knows.
  private func take(_ lines: PreparedSession) {
    let session = lines.changes.session
    takeAsOnDisk(session.inputs.values)
    sessionUndoManager.removeAllActions()
    comparisonSwitcher.forgetShownBefore()
    presentation.showLoaded(lines)
    presentation.show(SideHeader.headers(of: session, context: context))
    detectedLanguage = SessionSyntax.language(of: session, context: context)
    syntaxPath = SessionSyntax.path(of: session, context: context)
    presentation.colorSyntax(as: syntaxLanguage)
  }

  /// Gives the focus to the side `role` as the window shows it now, or to the pane that stands for
  /// both sides.
  func focus(_ role: Role) {
    let view: NSView? =
      if let hex = phase.hex {
        hex.panes[role]?.focusView
      } else if let images = phase.images {
        images.panes[role].flatMap { $0.window == nil ? images.panes[images.shownInColumn] : $0 }
      } else {
        layout.showsSingleColumn
          ? layout.columnPane?.documentView : layout.sourcePane(role)?.documentView
      }
    window?.makeFirstResponder(view)
  }

  /// Tells VoiceOver how many changes the files have, or why they cannot be compared, unless the
  /// window does not show yet; images tell it themselves once their pixels are compared.
  func announceComparedFiles() {
    guard window?.isVisible == true, phase.images == nil else { return }
    presentation.announce(phase.unavailable?.title ?? comparedAnnouncement)
  }
}
