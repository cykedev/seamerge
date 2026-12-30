import AppKit
import FolderCompare
import FolderCompareTestSupport
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// The toolbar: the number of open conflicts with arrows that follow the jumps, and Done, which acts only with a responder that saves and stands out once no
/// conflict is open.
@MainActor
@Suite struct ToolbarTests {
  @Test func toolbarHasTheConflictsAndDoneAndMoreToDragIn() throws {
    let toolbar = SessionToolbar(kind: .merge, doneStyle: .standard)
    let defaults = toolbar.toolbarDefaultItemIdentifiers(toolbar.toolbar)
    #expect(
      defaults == [
        .conflictCount, .conflictNavigation, .flexibleSpace, .lineArrangement, .imageView, .done,
      ])
    #expect(toolbar.toolbar.centeredItemIdentifiers == [.conflictCount, .conflictNavigation])
    let allowed = toolbar.toolbarAllowedItemIdentifiers(toolbar.toolbar)
    #expect(allowed.contains(.changeNavigation))
    #expect(allowed.contains(.comparison))
    #expect(!defaults.contains(.changeNavigation))
    #expect(toolbar.toolbar.allowsUserCustomization)
  }

  @Test func countSaysHowManyConflictsAreLeft() {
    #expect(
      SessionToolbar.countText(openConflictCount: 2, hasConflicts: true) == "2 Conflicts Left")
    #expect(SessionToolbar.countText(openConflictCount: 1, hasConflicts: true) == "1 Conflict Left")
    #expect(
      SessionToolbar.countText(openConflictCount: 0, hasConflicts: true) == "All Conflicts Resolved"
    )
    #expect(SessionToolbar.countText(openConflictCount: 0, hasConflicts: false) == "No Conflicts")
  }

  @Test func arrowsFollowTheConflictJumpsAndGoOnceAllAreResolved() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    let items = try toolbarItems(of: controller)
    let navigation = try #require(items[.conflictNavigation] as? NSToolbarItemGroup)
    let (previous, next) = (navigation.subitems[0], navigation.subitems[1])
    #expect(previous.action == SessionCommand.previousConflict.action)
    #expect(next.action == SessionCommand.nextConflict.action)
    #expect(!previous.isEnabled)
    #expect(next.isEnabled)
    #expect(previous.toolTip == "Go back to the open conflict before this one")
    #expect(next.toolTip == SessionCommand.nextConflict.help)
    #expect(previous.image?.accessibilityDescription == "Previous Conflict")
    controller.selectLastChange(nil)
    #expect(previous.isEnabled)
    #expect(!next.isEnabled)
    #expect(!navigation.isHidden)
    #expect(countLabel(of: controller)?.hasSuffix("Conflicts Left") == true)

    controller.resolveOpenConflicts(with: [.b])
    #expect(navigation.isHidden)
    #expect(countLabel(of: controller) == "All Conflicts Resolved")
  }

  @Test func doneSavesAndClosesAndStandsOutWhenNoConflictIsOpen() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.helloWorld())
    let done = try #require(try toolbarItems(of: controller)[.done])
    #expect(done.action == SessionCommand.saveAndClose.action)
    #expect(done.toolTip == "Save and close")
    #expect(done.title == "Done")
    // VoiceOver and the palette say what it does, as the menu does.
    #expect(done.label == "Save and Close")
    #expect(done.paletteLabel == "Save and Close")
    #expect(done.isEnabled)
    #expect(done.style == .plain)

    controller.resolveOpenConflicts(with: [.a])
    #expect(done.style == .prominent)
  }

  @Test func checkmarkStandsAtTheEnd() throws {
    let toolbar = SessionToolbar(kind: .merge, doneStyle: .checkmark)
    let defaults = toolbar.toolbarDefaultItemIdentifiers(toolbar.toolbar)
    #expect(defaults.last == .done)
    let done = try #require(
      toolbar.toolbar(
        toolbar.toolbar, itemForItemIdentifier: .done, willBeInsertedIntoToolbar: false))
    #expect(done.image?.accessibilityDescription == "Save and Close")
    #expect(done.label == "Save and Close")
  }

  @Test func comparisonModeCanBeDraggedInWithTheCommandsOfTheCompareMenu() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.helloWorld())
    let comparison = try #require(
      controller.toolbar.toolbar(
        controller.toolbar.toolbar, itemForItemIdentifier: .comparison,
        willBeInsertedIntoToolbar: false))
    #expect(comparison.image?.accessibilityDescription == "Comparison")
    let menu = try #require((comparison as? NSMenuToolbarItem)?.menu)
    let actions = menu.items.filter { !$0.isSeparatorItem }.compactMap(\.action)
    #expect(actions == SessionCommand.groups(in: .compare).joined().map(\.action))
  }

  @Test func countShowsThatAComparisonIsUnderWay() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.helloWorld())
    controller.comparisonProgress.show()
    controller.stateDidChange()
    #expect(countLabel(of: controller) == "Comparing…")
  }

  @Test func subtitleEndsBeforeTheNumberOfConflicts() async throws {
    let scenario = try #require(Scenario.merges.first { $0.name == "rebase" })
    let (session, context) = try await scenario.load()
    let controller = try Windows.controller(for: session, context: context)
    let window = try #require(controller.window)
    let summary = SessionSummary(
      changes: controller.presentation.changes, context: context,
      arrangement: controller.presentation.arrangement, startMode: .windowDefault,
      ignoredDifferences: nil)
    window.setContentSize(CGSize(width: 1280, height: 800))
    #expect(window.subtitle == summary.fullSubtitle)
    window.setContentSize(CGSize(width: 900, height: 800))
    window.contentView?.superview?.layoutSubtreeIfNeeded()
    controller.windowDidResize(Notification(name: NSWindow.didResizeNotification))
    #expect(window.subtitle != summary.fullSubtitle)
    let font = NSFont.preferredFont(forTextStyle: .subheadline)
    let width = (window.subtitle as NSString).size(withAttributes: [.font: font]).width
    let end = try #require(controller.toolbar.countMinX)
    #expect(WindowMetrics.titlebarControlsWidth + width <= end)
  }

  /// The toolbar gives the count its new place only after its text changed, as when a window
  /// opens; the subtitle then gives way without a change of the size of the window.
  @Test(.timeLimit(.minutes(1))) func subtitleGivesWayOnceTheCountHasMovedCloser() async throws {
    let scenario = try #require(Scenario.merges.first { $0.name == "rebase" })
    let (session, context) = try await scenario.load()
    let controller = try Windows.controller(for: session, context: context)
    let window = try #require(controller.window)
    defer { window.close() }
    let frameView = try #require(window.contentView?.superview)
    let setWidth = { (width: CGFloat) in
      window.setContentSize(CGSize(width: width, height: 800))
      frameView.layoutSubtreeIfNeeded()
      controller.windowDidResize(Notification(name: NSWindow.didResizeNotification))
    }
    // Without the arrows, the count of a resolved merge stands further from the subtitle.
    controller.toolbar.update(
      count: .conflicts(open: 0, hadAny: true), isComparing: false, percent: nil,
      lineArrangement: .aligned,
      showsImages: false, showsBytes: false, canShow: { _ in true }, imageView: nil,
      isValid: { _ in true })
    let whole = controller.summary.fullSubtitle
    let tooNarrow = stride(from: CGFloat(1400), to: 700, by: -4).first { width in
      setWidth(width)
      return window.subtitle != whole
    }
    setWidth(try #require(tooNarrow) + 4)
    try #require(window.subtitle == whole)

    controller.stateDidChange()
    #expect(countLabel(of: controller) == "1 Conflict Left")
    frameView.layoutSubtreeIfNeeded()
    while window.subtitle == whole, !Task.isCancelled {
      await Task.yield()
    }

    let font = NSFont.preferredFont(forTextStyle: .subheadline)
    let width = (window.subtitle as NSString).size(withAttributes: [.font: font]).width
    let end = try #require(controller.toolbar.countMinX)
    #expect(WindowMetrics.titlebarControlsWidth + width <= end)
  }

  /// Beside a sidebar, the title starts further to the right than after the buttons of the
  /// window; whatever the width of the window, the title bar cuts nothing off the subtitle.
  @Test(arguments: [true, false])
  func subtitleBesideTheSidebarIsNeverCutOff(showsList: Bool) async throws {
    let folders = try SampleFolders()
    let controller = try await window(of: folders, showsList: showsList)
    let window = try #require(controller.window)
    defer { window.close() }
    var subtitles: Set<String> = []

    for width in stride(from: CGFloat(1300), through: 860, by: -20) + [900] {
      try await setWidth(width, of: controller)
      let field = try #require(try subtitleField(of: window))
      #expect(field.frame.width >= field.intrinsicContentSize.width, "\(width): \(window.subtitle)")
      subtitles.insert(window.subtitle)
    }

    // The widths reach from the whole subtitle to a shorter one.
    #expect(subtitles.contains(controller.summary.fullSubtitle))
    #expect(subtitles.count > 1)
  }

  @Test(.timeLimit(.minutes(1))) func subtitleGivesWayToAWiderSidebar() async throws {
    let folders = try SampleFolders()
    let controller = try await window(of: folders, showsList: true)
    let window = try #require(controller.window)
    defer { window.close() }
    let whole = controller.summary.fullSubtitle
    var width: CGFloat = 1300
    while window.subtitle == whole || width == 1300, width > 800 {
      width -= 4
      try await setWidth(width, of: controller)
    }
    try await setWidth(width + 4, of: controller)
    try #require(window.subtitle == whole)

    controller.collectionLayout?.splitView.setPosition(
      WindowMetrics.maximumSidebarWidth, ofDividerAt: 0)
    while window.subtitle == whole, !Task.isCancelled {
      await Task.yield()
    }

    #expect(window.subtitle != whole)
  }

  /// The window of `folders`, filled with files, that shows the first of them, with or without
  /// its list; the folders go from the disk, and from the window, with `folders`.
  private func window(
    of folders: borrowing SampleFolders, showsList: Bool
  ) async throws -> SessionWindowController {
    try folders.fillWithProject()
    let settings = UserSettings.private()
    settings.showsFileList = showsList
    let controller = try await Windows.controller(
      for: await FileCollection.compared(folders), settings: settings)
    // The subtitle counts the changes only once the file is read.
    await controller.fileLoad?.value
    #expect(controller.collectionLayout?.sidebarItem.isCollapsed == !showsList)
    return controller
  }

  /// Gives the content of the window `width` and lays the window out, as dragging its edge does,
  /// and lets the subtitle be fitted again as the layout asks for it.
  private func setWidth(_ width: CGFloat, of controller: SessionWindowController) async throws {
    let window = try #require(controller.window)
    window.setContentSize(CGSize(width: width, height: 800))
    window.contentView?.superview?.layoutSubtreeIfNeeded()
    controller.windowDidResize(Notification(name: NSWindow.didResizeNotification))
    for _ in 0..<20 {
      await Task.yield()
    }
    window.contentView?.superview?.layoutSubtreeIfNeeded()
  }

  /// The field of the title bar that shows the subtitle of `window`.
  private func subtitleField(of window: NSWindow) throws -> NSTextField? {
    let content = try #require(window.contentView)
    var views = [try #require(content.superview)]
    while let view = views.popLast() {
      if let field = view as? NSTextField, field.stringValue == window.subtitle { return field }
      views += view.subviews.filter { $0 !== content }
    }
    return nil
  }

  @Test(arguments: [Session.Kind.diff, .merge])
  func everyItemOfTheToolbarStaysInViewInTheSmallestWindow(kind: Session.Kind) async throws {
    let session =
      switch kind {
      case .diff: try await SampleDiffs.greeting()
      case .merge: try await SampleMerges.merge(base: nil, a: "a\n", b: "b\n")
      }
    let controller = try Windows.controller(for: session, context: SampleDiffs.gitContext)
    let window = try #require(controller.window)
    Rendering.prepare(window, size: window.contentMinSize, appearance: Look.light.appearance)
    window.contentView?.superview?.layoutSubtreeIfNeeded()

    let toolbar = controller.toolbar.toolbar
    let visible = Set((toolbar.visibleItems ?? []).map(\.itemIdentifier))
    let shown = toolbar.items.filter { !$0.isHidden }.map(\.itemIdentifier)
    #expect(Set(shown).isSubset(of: visible), "\(kind): \(visible)")
    #expect(window.contentMinSize.width >= WindowMetrics.minimumToolbarWidth)
  }

  /// The items of the toolbar of the window, by their identifiers.
  private func toolbarItems(
    of controller: SessionWindowController
  ) throws -> [NSToolbarItem.Identifier: NSToolbarItem] {
    let toolbar = try #require(controller.window?.toolbar)
    return Dictionary(toolbar.items.map { ($0.itemIdentifier, $0) }) { first, _ in first }
  }

  private func countLabel(of controller: SessionWindowController) -> String? {
    controller.toolbar.toolbar.items.first { $0.itemIdentifier == .conflictCount }?.view?
      .accessibilityLabel()
  }
}
