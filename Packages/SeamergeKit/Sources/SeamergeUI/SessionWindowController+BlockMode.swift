import AppKit
import MergeModel
import PaneKit

/// Block mode and text mode, which follow the focus: in block mode the focus is in a pane above
/// the result, and single keys are commands; in text mode the insertion point is in the result,
/// and keys type.
extension SessionWindowController: SessionKeyHandling {
  /// Carries out the single keys of block mode and leaves text mode with Escape; every other
  /// key goes to the view with the focus.
  ///
  /// In block mode, a key without Command or Control that is no command does nothing, so that it
  /// neither types nor beeps; only the page keys scroll as they do elsewhere, and beside images
  /// and bytes the side arrows, whose copies have no effect on them. In the pane of an input of a
  /// merge, Shift-Down Arrow and Shift-Up Arrow select whole lines of the current block, a line
  /// at a time; beside bytes, Shift with any arrow key selects these, and Escape selects none.
  /// Under Keyboard Navigation, Tab moves on from the last pane to the controls around the panes.
  /// While VoiceOver runs, the arrow keys, also with Shift, go to the view with the focus
  /// instead and move through the text, as they do in any text, also beside the result, whose
  /// decision column passes them on, so that reading neither jumps, chooses nor copies; bytes hold
  /// no insertion point to move, so that the arrow keys go on jumping there. Return
  /// resolves the current block by hand, which moves into text mode, and moves into text mode
  /// where there is no block to resolve; Escape leaves text mode, and beside zoomed images fits
  /// them. Escape ends a search through the files of the list first, and Return in the search
  /// field goes on to another file at the end of the matches of the file in view.
  func handleKeyDown(_ event: NSEvent) -> Bool {
    let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
      .subtracting([.function, .numericPad, .capsLock])
    let key = event.charactersIgnoringModifiers ?? ""
    // Escape ends a search through the files of the list first, wherever the focus is.
    if key == Self.escape, modifiers.isEmpty, stopSearchingFiles() {
      return true
    }
    if goOnFromTheSearchField(with: key, modifiers: modifiers) {
      return true
    }
    // A toggle with the focus, under Keyboard Navigation, takes Space and the side arrows, as a
    // segmented control does.
    if window?.firstResponder is NSControl, modifiers.isEmpty,
      [" ", SessionCommand.leftArrow, SessionCommand.rightArrow].contains(key)
    {
      return false
    }
    if key == Self.escape, modifiers.isEmpty, let images = phase.images,
      focusedImageSide != nil || window?.firstResponder === images.divider?.handle
    {
      // Escape goes back from a zoomed image to the whole of it; fitted, it has nothing to do.
      return images.fitRememberingTheZoom(of: focusedImageSide?.view)
    }
    if key == Self.escape, modifiers.isEmpty, let focused = focusedBytes,
      focused.hex.selection != nil
    {
      focused.hex.selection = nil
      presentation.announce(
        String(
          localized: "Nothing selected", bundle: .module,
          comment: "VoiceOver: Escape ended the selection of bytes."))
      return true
    }
    // The divider takes its arrow keys; Tab and Shift-Tab move on through the images, as they do
    // from an image.
    if let handle = phase.images?.divider?.handle, window?.firstResponder === handle {
      guard [SessionCommand.tab, SessionCommand.backTab].contains(key),
        modifiers.isDisjoint(with: [.command, .control, .option])
      else { return false }
      let command = key == SessionCommand.tab ? SessionCommand.nextPane : .previousPane
      if !leavePanes(by: command) {
        perform(command)
      }
      return true
    }
    if isInTextMode {
      guard key == Self.escape, modifiers.isEmpty,
        layout.resultPane?.documentView.hasMarkedText() == false
      else { return false }
      leaveTextMode()
      return true
    }
    guard isInBlockMode, modifiers.isDisjoint(with: [.command, .control]) else { return false }
    if displayOptions.runsVoiceOver, phase.hex == nil, Self.arrowKeys.contains(key) {
      return false
    }
    if modifiers == .shift, phase.hex != nil, Self.arrowKeys.contains(key) {
      return false
    }
    if modifiers == .shift, let step = Self.lineSelectionSteps[key] {
      // In a pane of an input of a merge, Shift with Up or Down Arrow selects lines of the current
      // block for Use Selected Lines; elsewhere in block mode it does nothing.
      if phase.showsLines, presentation.changes.session.kind == .merge {
        focusedInputPane?.selectLine(step)
      }
      return true
    }
    if let command = SessionCommand(
      blockModeKey: Keystroke(key, modifiers), in: presentation.changes.session.kind)
    {
      // Beside images and bytes, the keys of commands that have no effect on them do nothing, as
      // they do beside text; only the side arrows, which copy text, scroll them instead.
      if let commands = commandsInPlaceOfTheLines, !commands.contains(command) {
        return !Self.arrowKeys.contains(key)
      }
      if [SessionCommand.tab, SessionCommand.backTab].contains(key), leavePanes(by: command) {
        return true
      }
      if comparisonSwitcher.bringingBack != nil {
        // No command acts until the comparison that undo or redo brings back shows; the key
        // sounds as an invalid command does, rather than getting lost unheard.
        NSSound.beep()
      } else if command.copy != nil, collectionNavigator?.goesToAnotherFile == true {
        // The lines in view are about to go; nor does a copy get lost unheard.
        NSSound.beep()
      } else if command == .resolveManually && !canPerform(command) {
        enterTextMode()
      } else if case .jumpTarget(let jump) = command.requirement, fileIndex(beyond: jump) != nil {
        // A key held down runs to the end of the file, not on through the others.
        presentation.announce(Self.noTargetAnnouncement(of: jump))
      } else {
        perform(command)
      }
    } else if Self.pageKeys.contains(key) {
      return false
    }
    return true
  }

  /// Under Keyboard Navigation, moves the focus on from the last pane, or back from the first,
  /// to the controls around the panes, such as the buttons ⓘ of the headers, the footer and the
  /// bars of collapsed runs, the way `command`, Next Pane or Previous Pane, goes; tells whether
  /// it did.
  ///
  /// Control-Tab still moves only from pane to pane, so that it leaves the controls aside.
  private func leavePanes(by command: SessionCommand) -> Bool {
    let views = focusableViews
    guard displayOptions.navigatesWithKeyboard, let window,
      let responder = window.firstResponder as? NSView,
      let index = views.firstIndex(where: { $0 === responder })
    else { return false }
    let forward = command == .nextPane
    guard index == (forward ? views.count - 1 : 0) else { return false }
    var visited: Set<ObjectIdentifier> = []
    var view = forward ? responder.nextValidKeyView : responder.previousValidKeyView
    while let candidate = view, visited.insert(ObjectIdentifier(candidate)).inserted {
      if !views.contains(where: { $0 === candidate }) {
        return window.makeFirstResponder(candidate)
      }
      view = forward ? candidate.nextValidKeyView : candidate.previousValidKeyView
    }
    return false
  }

  /// Moves the focus to the next pane.
  @objc func selectNextPane(_ sender: Any?) {
    focusPane(offset: 1)
  }

  /// Moves the focus to the previous pane.
  @objc func selectPreviousPane(_ sender: Any?) {
    focusPane(offset: -1)
  }

  /// Whether the focus is in a pane above the result that is in view, or in the result beside
  /// its text, as after a click on a toggle.
  ///
  /// The fields of the find bar lie below the panes and take every key, as a field does
  /// anywhere.
  var isInBlockMode: Bool {
    let isInSource =
      presentation.allPanes.contains {
        $0 !== layout.resultPane && $0.isShown && window?.firstResponder === $0.documentView
      } || focusedImageSide != nil || focusedHexSide != nil
    let isBesideResult =
      layout.resultPane.map { $0.isShown && $0.holdsFocus } == true && !isInTextMode
    return isInSource || isBesideResult
  }

  /// The pane of an input in view whose text has the focus, if any.
  private var focusedInputPane: PaneView? {
    layout.sourcePanes.map(\.pane).first {
      $0.isShown && window?.firstResponder === $0.documentView
    }
  }

  /// Whether the focus is in the text of the result.
  var isInTextMode: Bool {
    guard let resultPane = layout.resultPane else { return false }
    return window?.firstResponder === resultPane.documentView
  }

  /// The panes in view, in the order the focus moves through them: A, Base, B, the result.
  var focusablePanes: [PaneView] {
    presentation.allPanes.filter(\.isShown)
  }

  /// The views that take the focus in the panes in view, in the order the focus moves through
  /// them: the texts of the panes, or the images or bytes in place of them, from left to right,
  /// and in Swipe the divider after them.
  var focusableViews: [NSView] {
    if let hex = phase.hex {
      return presentation.arrangement.sourceRoles.compactMap { hex.panes[$0]?.focusView }
    }
    guard let images = phase.images else { return focusablePanes.map(\.documentView) }
    let panes: [NSView] = presentation.arrangement.sourceRoles.compactMap { images.panes[$0] }
      .filter { $0.window != nil && $0.acceptsFirstResponder }
    // In Swipe, the divider follows the images, as a slider follows what it acts on.
    guard let handle = images.divider?.handle, handle.window != nil else { return panes }
    return panes + [handle]
  }

  /// Carries out `command`, as its menu item does, if it can have an effect now; a jump that
  /// lands nowhere says so.
  func perform(_ command: SessionCommand) {
    guard canPerform(command) else {
      if case .jumpTarget(let jump) = command.requirement {
        presentation.announce(Self.noTargetAnnouncement(of: jump))
      }
      return
    }
    NSApplication.shared.sendAction(command.action, to: self, from: nil)
  }

  /// Moves the focus into the result, with the insertion point at the start of the current
  /// block; a comparison, which has no result, stays in block mode.
  func enterTextMode() {
    guard let result = layout.resultPane, result.isShown, let window else { return }
    window.makeFirstResponder(result.documentView)
    placeInsertionPointAtCurrentBlock()
  }

  /// Moves the focus back to the pane above the result that had it last.
  func leaveTextMode() {
    let sources = layout.sourcePanes.map(\.pane).filter(\.isShown)
    guard let pane = sources.first(where: { $0 === lastSourcePane }) ?? sources.first else {
      return
    }
    window?.makeFirstResponder(pane.documentView)
  }

  /// Moves the focus `offset` panes on from the pane that has it, around the ends; the result
  /// keeps its insertion point and selection.
  ///
  /// Under Keyboard Navigation, the focus reaches the result at the toggles of its current block,
  /// in block mode; Return then moves into its text.
  private func focusPane(offset: Int) {
    if !phase.showsLines {
      let views = focusableViews
      guard !views.isEmpty, let window else { return }
      let current = views.firstIndex { $0 === window.firstResponder }
      window.makeFirstResponder(
        views[current.map { ($0 + offset + views.count) % views.count } ?? 0])
      return
    }
    let panes = focusablePanes
    guard !panes.isEmpty, let window else { return }
    let current = panes.firstIndex(where: \.holdsFocus)
    let pane = panes[current.map { ($0 + offset + panes.count) % panes.count } ?? 0]
    if pane === layout.resultPane, displayOptions.navigatesWithKeyboard,
      let block = presentation.currentBlock,
      presentation.decisionColumn?.focusToggles(ofBlock: block) == true
    {
      return
    }
    window.makeFirstResponder(pane.documentView)
  }

  /// Puts the insertion point at the first row of the current block in the result, and brings
  /// it into view as far as needed, as the text view does for its own insertion point.
  private func placeInsertionPointAtCurrentBlock() {
    guard let result = layout.resultPane, let block = presentation.currentBlock else { return }
    let offset = result.content.offset(ofRow: result.content.blocks[block].rows.lowerBound)
    let textView = result.documentView
    textView.setSelectedRange(NSRange(location: offset, length: 0))
    textView.scrollRangeToVisible(textView.selectedRange())
  }

  private static let escape = "\u{1B}"

  /// The arrow keys, which move through the text while VoiceOver runs.
  private static let arrowKeys: Set<String> = [
    SessionCommand.upArrow, SessionCommand.downArrow, SessionCommand.leftArrow,
    SessionCommand.rightArrow,
  ]
  private static let pageKeys: Set<String> = ["\u{F72C}", "\u{F72D}"]

  /// The steps of the selection of lines, by the arrow key that takes them with Shift.
  private static let lineSelectionSteps: [String: LineSelectionStep] = [
    SessionCommand.downArrow: .down, SessionCommand.upArrow: .up,
  ]
}

extension PaneContent {
  /// The UTF-16 offset where `row` starts in the text, or the length of the text past its last
  /// row.
  func offset(ofRow row: Int) -> Int {
    var offset = 0
    var currentRow = 0
    for unit in text.utf16 {
      if currentRow == row { return offset }
      offset += 1
      if unit == UInt16(UInt8(ascii: "\n")) {
        currentRow += 1
      }
    }
    return offset
  }
}
