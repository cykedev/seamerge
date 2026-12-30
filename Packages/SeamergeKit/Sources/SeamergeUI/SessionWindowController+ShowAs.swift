import AppKit
import ByteCompare
import GitSupport
import MergeModel
import TextBasics

/// What the files show as, their lines, images or bytes: the choice of View > Show As.
extension SessionWindowController {
  /// Shows the lines of the files.
  @objc func showAsText(_ sender: Any?) {
    show(as: .text)
  }

  /// Shows the files as images; of SVG files, all in the window.
  @objc func showAsImage(_ sender: Any?) {
    show(as: .image)
  }

  /// Shows the bytes of the files.
  @objc func showAsHex(_ sender: Any?) {
    show(as: .hex)
  }

  /// The path under which the window keeps the view chosen for the files that it shows; empty for
  /// files that Git does not name.
  var shownPath: String {
    context.difftool?.path ?? ""
  }

  /// What the files show as now, or `nil` while the window shows none of them.
  var shownView: FileView? {
    switch phase {
    case .ready: .text
    case .images: .image
    case .hex: .hex
    case .loading, .unavailable, .placeholder: nil
    }
  }

  /// What the files can show as, the view in use included; nothing in a merge, and while the files
  /// are compared anew, whose outcome decides what shows.
  ///
  /// The sides of a patch hold no bytes of the files, only the lines that the patch tells.
  var offeredViews: Set<FileView> {
    let inputs = presentation.changes.session.inputs
    guard presentation.changes.session.kind == .diff, imageMerge == nil, sheetMerge == nil,
      comparisonSwitcher.bringingBack == nil, !comparisonSwitcher.isComparing,
      inputs.a.patchSide == nil, inputs.b.patchSide == nil
    else { return [] }
    let ofLines: Set<FileView> =
      showsDrawing && changedSides.shownChanges == nil ? [.text, .image, .hex] : [.text, .hex]
    switch phase {
    case .ready: return ofLines
    case .images(let images): return images.sides.areDrawings ? ofLines : [.image, .hex]
    case .hex(let hex):
      switch hex.sides.contents {
      case .binary: return [.hex]
      case .images: return [.image, .hex]
      case .textWithNULBytes: return [.text, .hex]
      case .lines: return ofLines
      }
    // The bytes of an image that cannot be decoded are there all the same.
    case .unavailable(let comparison):
      if case .undecodableImage = comparison.reason { return [.hex] }
      return []
    case .loading, .placeholder: return []
    }
  }

  /// Shows the files as `view`, at the change at which they stand, as far as it has a counterpart
  /// there, and keeps the choice for the file as long as the window is open.
  ///
  /// The window goes on holding the lines while it shows the bytes or the drawing of them, with
  /// their copied changes and steps of undo; any other files it reads anew.
  private func show(as view: FileView) {
    guard canPerform(view.command) else { return }
    chosenViews[shownPath] = view
    // Whatever the files were about to show as is no longer wanted.
    endReadingAnew()
    imageDisplay.drawing?.cancel()
    if showsDrawing, view != .hex {
      imageDisplay.showsDrawingsAsImages = view == .image
    }
    guard view != shownView else {
      stateDidChange()
      return
    }
    switch view {
    case .text where phase.images != nil:
      showTextOfDrawings()
      announceOutcome(of: .showAsText)
    case .text where holdsLines:
      showLinesOfBytes()
      announceOutcome(of: .showAsText)
    case .image where holdsLines:
      showLinesOfBytes()
      drawShownFiles()
    case .text, .image, .hex:
      readFiles(afterChoosing: view.command)
    }
  }

  /// Reads what the files show after `command`, away from the main actor, and shows it; the window
  /// shows what it did meanwhile.
  private func readFiles(afterChoosing command: SessionCommand) {
    // The reading begins before the action returns, so that the next choice ends it.
    Task.immediate {
      let shows =
        holdsLines
        ? await compareBytesOfLines(announcesComparing: true)
        : await readFilesAnew(announcesComparing: true)
      guard shows else { return }
      if phase.unavailable != nil {
        announceComparedFiles()
      } else {
        announceOutcome(of: command)
      }
    }
  }

  /// Shows the lines again whose bytes the window shows, if it shows bytes: as they stood, unless
  /// the user went on to another change among the bytes, which then becomes the current one.
  private func showLinesOfBytes() {
    guard let hex = phase.hex, case .lines(let offsets) = hex.sides.contents else { return }
    let focusedRole = roleWithFocus
    phase = .ready
    layout.showLinesAgain()
    restoreLineArrangement()
    goToChange(of: hex, amongLinesAt: offsets)
    if let focusedRole {
      focus(focusedRole)
    }
    sessionDidChange()
    stateDidChange()
    // The rules of Settings may have changed while the lines were out of view.
    followIgnoreRules()
  }

  // MARK: Changes of lines and of bytes

  /// The change of the bytes in `sides` at which `block`, a change of their lines, begins, or `nil`
  /// if the files have none.
  func change(ofBlock block: Int, in sides: HexSides) -> Int? {
    guard case .lines(let offsets) = sides.contents else { return nil }
    return change(
      ofBlock: presentation.changes.blocks[block], among: sides.comparison.changes, at: offsets)
  }

  /// The first of `changes` that reaches past the start of `block`, whose lines begin at `offsets`,
  /// or the last one.
  private func change(
    ofBlock block: Block, among changes: [ByteChange], at offsets: LineOffsets
  ) -> Int? {
    let start = offsets.place(of: block)
    let index = changes.partitioningIndex { change in
      BytePlace(old: change.old.upperBound, new: change.new.upperBound) > start
    }
    return changes.isEmpty ? nil : min(index, changes.count - 1)
  }

  /// Makes the change of the lines current that holds the current change of `hex`, whose lines
  /// begin at `offsets`, and brings it into view; nothing moves where it is current already.
  ///
  /// Where the lines count no change, as one that the comparison mode ignores, its line comes into
  /// view.
  func goToChange(of hex: HexPanes, amongLinesAt offsets: LineOffsets) {
    guard let current = hex.current else { return }
    let changes = hex.sides.comparison.changes
    let blocks = presentation.changes.blocks
    let holdsCurrent = { [self] (block: Int) in
      change(ofBlock: blocks[block], among: changes, at: offsets) == current
    }
    if let block = presentation.currentBlock, holdsCurrent(block) { return }
    let next = blocks.partitioningIndex { block in
      change(ofBlock: block, among: changes, at: offsets).map { $0 >= current } ?? true
    }
    if blocks.indices.contains(next), holdsCurrent(next) {
      presentation.setCurrentBlock(next)
      presentation.showCurrentBlock()
    } else if let pane = presentation.leadingPane {
      let arrangement = presentation.arrangement
      // The single column counts its lines in the file on the right.
      let side = layout.showsSingleColumn ? arrangement.trailingSide : arrangement.leadingSide
      let offset = side == .a ? changes[current].old.lowerBound : changes[current].new.lowerBound
      presentation.go(toLine: offsets.line(at: offset, in: side), in: pane)
    }
  }
}
