import AppKit
import GitSupport
import MergeModel
import PaneKit
import os

extension SessionWindowController {
  /// Hides the pane of the base, or shows it again; without a base it does nothing.
  @objc func toggleBase(_ sender: Any?) {
    guard canPerform(.toggleBase) else { return }
    let showsBase = !layout.showsBase
    let baseHadFocus =
      window?.firstResponder === layout.sourcePane(.base)?.documentView
      || focusedImageSide?.role == .base
    presentation.keepingTheLineOfBInPlace {
      layout.showsBase = showsBase
      presentation.showSourcesAgain()
    }
    if baseHadFocus, let image = phase.images?.panes[.b] {
      window?.makeFirstResponder(image)
    } else if baseHadFocus, let b = layout.sourcePane(.b) {
      window?.makeFirstResponder(b.documentView)
    }
    updateMinimumSize()
    updateFooter()
    announceOutcome(of: .toggleBase)
  }

  /// Gives the result the whole window, or restores the layout; without a result it does
  /// nothing.
  @objc func toggleResultMaximized(_ sender: Any?) {
    guard canPerform(.toggleResultMaximized) else { return }
    let wasInBlockMode = isInBlockMode
    layout.maximizesResult.toggle()
    presentation.resultDidChangeMaximized()
    if layout.maximizesResult && wasInBlockMode {
      enterTextMode()
    }
    updateMinimumSize()
    updateFooter()
    announceOutcome(of: .toggleResultMaximized)
  }

  /// Turns the coupling of the panes while they scroll off or on.
  @objc func toggleScrollSynchronization(_ sender: Any?) {
    guard canPerform(.toggleScrollSynchronization) else { return }
    presentation.scrollSync.isEnabled.toggle()
    phase.images?.isCoupled = presentation.scrollSync.isEnabled
    updateFooter()
    announceOutcome(of: .toggleScrollSynchronization)
  }

  /// Lines up the lines of the panes side by side.
  @objc func showAlignedLines(_ sender: Any?) {
    show(.aligned)
  }

  /// Shows the lines of the files side by side as they are, with bands between their changes.
  @objc func showConnectedSides(_ sender: Any?) {
    show(.connected)
  }

  /// Shows both files of a comparison in a single column.
  @objc func showSingleColumn(_ sender: Any?) {
    show(.singleColumn)
  }

  /// Lays out the lines as `arrangement` says, as its command in the View menu and the choice of
  /// the toolbar do, keeping the current block, the block at the reading line and the selection;
  /// the focus moves along to the pane that shows what the pane with it showed.
  func show(_ arrangement: LineArrangement) {
    guard arrangement != presentation.lineArrangement, canShow(arrangement) else { return }
    let hadFocus = presentation.allPanes.contains { $0.isShown && $0.holdsFocus }
    let hadImageFocus = focusedImageSide != nil
    if arrangement != .singleColumn {
      presentation.setAlignsLines(arrangement == .aligned)
    }
    var paneWithFocus: PaneView?
    if let images = phase.images {
      arrangeImages(images, focus: hadImageFocus) {
        paneWithFocus = presentation.setShowsSingleColumn(arrangement == .singleColumn)
      }
    } else {
      paneWithFocus = presentation.setShowsSingleColumn(arrangement == .singleColumn)
    }
    if hadFocus, let paneWithFocus {
      window?.makeFirstResponder(paneWithFocus.documentView)
    }
    announce(arrangement)
    updateMinimumSize()
    stateDidChange()
  }

  /// Lays out the lines as the choice of the toolbar that sends it says.
  @objc func chooseLineArrangement(_ sender: Any?) {
    guard let group = sender as? NSToolbarItemGroup,
      let arrangement = toolbar.arrangement(chosenIn: group), canShow(arrangement)
    else {
      stateDidChange()
      return
    }
    show(arrangement)
  }

  /// Whether the lines can be laid out as `arrangement` says, as its command can.
  func canShow(_ arrangement: LineArrangement) -> Bool {
    canPerform(arrangement.command)
  }

  /// Tells VoiceOver which arrangement the panes show now, in the words of its command.
  private func announce(_ arrangement: LineArrangement) {
    presentation.announce(arrangement.title)
  }

  /// Shows spaces, tabs and line endings as quiet symbols, or hides them.
  @objc func toggleInvisibles(_ sender: Any?) {
    let showsInvisibles = !isSwitchedOn(.toggleInvisibles)
    for pane in presentation.allPanes {
      pane.showsInvisibles = showsInvisibles
    }
    updateFooter()
    announceOutcome(of: .toggleInvisibles)
  }

  /// Highlights the places where lines differ in a way that the comparison ignores, or stops.
  @objc func toggleIgnoredChanges(_ sender: Any?) {
    guard canPerform(.toggleIgnoredChanges) else { return }
    presentation.showsIgnoredChanges.toggle()
    announceOutcome(of: .toggleIgnoredChanges)
  }

  /// Wraps long lines at the width of their panes, or lets them run on.
  @objc func toggleLineWrapping(_ sender: Any?) {
    presentation.keepingTheLineOfBInPlace {
      presentation.wrapsLines.toggle()
      layout.view.layoutSubtreeIfNeeded()
    }
    updateFooter()
    announceOutcome(of: .toggleLineWrapping)
  }

  /// Shows every line or byte of every pane.
  @objc func showAllLines(_ sender: Any?) {
    if let hex = phase.hex {
      hex.expandAllRuns()
    } else {
      presentation.showAllRows()
    }
    announceOutcome(of: .showAllLines)
  }

  /// Collapses long runs of unchanged lines or bytes again, except where the result is worked on
  /// and the run of the insertion point.
  @objc func collapseUnchangedLines(_ sender: Any?) {
    if let hex = phase.hex {
      hex.collapseAllRuns()
    } else {
      presentation.collapseUnchangedRows(caretLine: caretLineInTextMode)
    }
    announceOutcome(of: .collapseUnchangedLines)
  }

  /// The line of the result that the insertion point is on in text mode, or `nil` in block
  /// mode.
  var caretLineInTextMode: Int? {
    guard isInTextMode, let result = layout.resultPane else { return nil }
    return result.row(containingOffset: result.documentView.selectedRange().location)
  }

  /// Makes the text larger, by a step of the font sizes, or zooms into the images.
  @objc func zoomIn(_ sender: Any?) {
    guard !zoomImages(by: .zoomIn) else { return }
    zoom(to: Self.fontSizes.first { $0 > fontSize } ?? fontSize, by: .zoomIn)
  }

  /// Makes the text smaller, by a step of the font sizes, or zooms out of the images.
  @objc func zoomOut(_ sender: Any?) {
    guard !zoomImages(by: .zoomOut) else { return }
    zoom(to: Self.fontSizes.last { $0 < fontSize } ?? fontSize, by: .zoomOut)
  }

  /// Shows the text at the size of the settings, or each pixel of the images on a pixel of the
  /// display.
  @objc func actualSize(_ sender: Any?) {
    guard !zoomImages(by: .actualSize) else { return }
    zoom(to: settings.fontSize, by: .actualSize)
  }

  /// Shows the text at `size` and says so, as `command` asks; at the size it has, as at the end
  /// of the steps, nothing changes and nothing is said.
  private func zoom(to size: CGFloat, by command: SessionCommand) {
    guard size != fontSize else { return }
    fontSize = size
    announceOutcome(of: command)
  }

  /// Draws the code anew whenever Settings change its font, size, line spacing or tab width.
  func observeTextSettings() {
    NotificationCenter.default.addObserver(
      self, selector: #selector(textSettingsDidChange(_:)),
      name: UserSettings.textDidChangeNotification, object: settings)
  }

  /// Takes over the new size of the settings, which ends a zoom of the window, or else draws
  /// with the new font, line spacing or tab width at the size the window has.
  @objc private func textSettingsDidChange(_ notification: Notification) {
    guard settings.fontSize == settingsFontSize else {
      settingsFontSize = settings.fontSize
      fontSize = settings.fontSize
      return
    }
    presentation.keepingTheLineOfBInPlace { applyTheme() }
    updateMinimumSize()
  }

  /// Asks in a sheet for a line and jumps to it in the pane with the focus; beside bytes, asks for
  /// an offset.
  @objc func goToLine(_ sender: Any?) {
    guard let window else { return }
    if let hex = phase.hex {
      goToOffset(in: hex, window: window)
      return
    }
    let field = NSTextField(string: "")
    field.placeholderString = String(
      localized: "Line Number", bundle: .module, comment: "Placeholder of the field of Go to Line.")
    field.frame.size.width = WindowMetrics.lineFieldWidth
    let alert = NSAlert()
    alert.messageText = String(
      localized: "Go to Line", bundle: .module, comment: "Title of the sheet of Go to Line.")
    alert.accessoryView = field
    alert.addButton(
      withTitle: String(localized: "Go", bundle: .module, comment: "Button: jump to the line."))
    alert.addButton(
      withTitle: String(
        localized: "Cancel", bundle: .module, comment: "Button: close the sheet and do nothing."))
    alert.window.initialFirstResponder = field
    let pane = focusedPane
    // The sheet opens before the action returns, as the next key press expects.
    Task.immediate { [weak self] in
      let response = await alert.beginSheetModal(for: window)
      guard response == .alertFirstButtonReturn, let line = Int(field.stringValue) else { return }
      self?.go(toLine: line, in: pane)
    }
  }

  /// Opens the file that the result is written to in the app the system has for its type.
  @objc func openInEditor(_ sender: Any?) {
    guard let url = editableFileURL else { return }
    if !workspace.open(url) {
      Self.logger.error("The workspace did not open \(url.path(percentEncoded: false))")
    }
  }

  /// Opens the details of the side in the pane with the focus at the header of the pane, as its
  /// button ⓘ does.
  @objc func showDetails(_ sender: Any?) {
    guard let (role, pane) = sideWithFocus else { return }
    layout.showDetails(of: role, at: pane)
  }

  /// The side whose details Show Details opens, with the pane whose header shows them: the input
  /// of the pane with the focus, or in the single column the side of the line where its
  /// selection starts; `nil` while the focus is elsewhere, as in the result.
  var sideWithFocus: (role: Role, pane: PaneView)? {
    if let image = focusedImageSide {
      return (image.role, image.pane)
    }
    if let hex = focusedHexSide {
      return hex
    }
    guard let pane = presentation.allPanes.first(where: { $0.isShown && $0.holdsFocus }) else {
      return nil
    }
    if pane === layout.columnPane {
      return presentation.sideAtSelection(of: pane).map { ($0, pane) }
    }
    return layout.sourcePanes.first { $0.pane === pane }.map { ($0.role, pane) }
  }

  /// Jumps to `line`, counted from 1 as the gutter shows it, in `pane`, and puts the insertion
  /// point at its start if the pane is the result and has the focus.
  func go(toLine line: Int, in pane: PaneView) {
    let row = presentation.go(toLine: line - 1, in: pane)
    if pane === layout.resultPane && isInTextMode {
      let textView = pane.documentView
      textView.setSelectedRange(NSRange(location: pane.content.offset(ofRow: row), length: 0))
    }
  }

  /// The real file behind the window, which Open in Editor opens, if it exists on disk: the file
  /// the result of a merge is written to, or the side of a comparison that is the working copy.
  var editableFileURL: URL? {
    guard let url = context.resultURL ?? workingCopyURL,
      FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    else { return nil }
    return url
  }

  /// The file of the side of a comparison that `git difftool` names the working copy.
  private var workingCopyURL: URL? {
    guard let difftool = context.difftool else { return nil }
    let sides: [(Role, DiffSideRole)] = [(.b, difftool.rightRole), (.a, difftool.leftRole)]
    let role = sides.first { $0.1 == .workingCopy }?.0
    return role.flatMap { presentation.changes.session.inputs[$0]?.url }
  }

  /// Lets the window get no smaller than the panes in view need.
  func updateMinimumSize() {
    layout.updateMinimumWidths()
    window?.contentMinSize = minimumContentSize
  }

  /// The least size of the content of the window: what the panes in view and the footer need,
  /// and no narrower than the toolbar needs to keep its count and arrows in view.
  ///
  /// In a window that compares several files, the list in the sidebar adds its least width while
  /// it shows, and the toolbar its height, since the content reaches up under it.
  var minimumContentSize: CGSize {
    let footerWidth = content.showsFooter ? content.footer.minimumWidth : 0
    let size = CGSize(
      width: max(layout.minimumWidth, WindowMetrics.minimumToolbarWidth, footerWidth),
      height: layout.minimumHeight + content.footerHeightInView)
    guard let collectionLayout, let window else { return size }
    collectionLayout.minimumContentWidth = size.width
    let titlebarHeight = window.contentView.map {
      $0.frame.height - window.contentLayoutRect.height
    }
    return CGSize(
      width: size.width
        + (collectionLayout.sidebarItem.isCollapsed ? 0 : WindowMetrics.minimumSidebarWidth),
      height: size.height + max(titlebarHeight ?? 0, 0))
  }

  /// The sizes of the code that Zoom In and Zoom Out step through, within the sizes that the
  /// settings offer.
  static let fontSizes: [CGFloat] = [9, 10, 11, 12, 13, 14, 16, 18, 20, 24]
}
