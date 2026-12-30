import AppKit
import ByteCompare
import FolderCompare
import GitSupport
import MergeModel
import PaneKit
import os

/// Reading files anew that show something else than their lines: their images, their bytes, or
/// why they cannot be compared.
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
      byteAlignment: byteAlignment)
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
    endReadingAnew()
    let reading = RunningComparison<CollectedComparison?> {
      [readingOptions, compareBytes] report in
      do {
        return try await CollectedComparison(
          old: files.old, new: files.new, options: readingOptions, comparingBytesWith: compareBytes,
          reporting: report)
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
    guard let read = await reading.value else {
      if readingAnew?.task == reading.task {
        endReadingAnew()
        stateDidChange()
      }
      return false
    }
    let lines = await presentation.prepareLoaded(read.session)
    guard readingAnew?.task == reading.task else { return false }
    endReadingAnew()
    if let collectionNavigator, let file, let generation {
      collectionNavigator.keep(read, of: file, readIn: generation)
    }
    guard read.unavailable == nil || read.unavailable?.reason != phase.unavailable?.reason else {
      stateDidChange()
      return false
    }
    show(read, lines: lines)
    return true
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

  /// Shows `read`, the files in view read anew, whose panes show `lines` if they are text, with the
  /// focus on the side that has it.
  private func show(_ read: CollectedComparison, lines: PreparedSession) {
    let focusedRole = focusedHexSide?.role ?? focusedImageSide?.role
    if let unavailable = read.unavailable {
      showUnavailable(unavailable)
    } else if let images = read.images {
      showImages(images)
    } else if let hex = read.hex {
      showHex(hex, at: phase.hex?.place)
    } else {
      showLines(lines)
    }
    if let focusedRole, phase.unavailable == nil {
      focus(focusedRole)
    }
    sessionDidChange()
    stateDidChange()
  }

  /// Shows `lines`, those of files that were not text before, from their first change.
  private func showLines(_ lines: PreparedSession) {
    let session = lines.changes.session
    phase = .ready
    layout.showLinesAgain()
    restoreLineArrangement()
    presentation.showLoaded(lines)
    presentation.show(SideHeader.headers(of: session, context: context))
    detectedLanguage = SessionSyntax.language(of: session, context: context)
    syntaxPath = SessionSyntax.path(of: session, context: context)
    presentation.colorSyntax(as: syntaxLanguage)
  }

  /// Gives the focus to the side `role` as the window shows it now, or to the pane that stands for
  /// both sides.
  private func focus(_ role: Role) {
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
