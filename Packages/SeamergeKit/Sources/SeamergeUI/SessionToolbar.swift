import AppKit
import MergeModel

/// The toolbar of a session window: in the middle the number of open conflicts with the arrows
/// that jump between them, at the trailing end the choice of how the lines are laid out and the
/// button that saves and closes.
///
/// A comparison of two files has no conflicts and nothing to save: in the middle it says which
/// change is current, with the arrows that jump between changes, and at the trailing end the
/// choice of how the lines are laid out, which offers a single column besides. How the files
/// are compared stands in the footer of the window.
///
/// The toolbar can be customized, for each kind of window on its own; in a merge, the arrows
/// between changes can be dragged in, and in both the choice of the comparison mode, but they
/// are not there by default. Every item sends the action of a
/// command of the window, which the main menu offers as well. The toolbar does not validate its
/// items itself: the window tells it when they change.
@MainActor
final class SessionToolbar: NSObject {
  /// How the button that saves and closes shows itself.
  enum DoneStyle {
    /// A checkmark.
    case checkmark

    /// The word Done.
    case word

    /// How a window shows the button.
    static let standard = DoneStyle.word
  }

  /// What the toolbar counts in its middle.
  enum Count: Equatable {
    /// The conflicts of a merge: how many are open, and whether the merge had any.
    case conflicts(open: Int, hadAny: Bool)

    /// The one conflict of a merge that takes a file as a whole, as one of images, and whether
    /// it is resolved; there is nothing to step to, so the arrows do not show.
    case wholeFile(isResolved: Bool)

    /// The changes of a comparison: the index of the current one, if any, and how many there
    /// are.
    case changes(current: Int?, total: Int)

    /// No changes of images above `tolerance`, from 0 to 1, which leaves out every pixel that
    /// differs.
    case changesWithinTolerance(Float)

    /// Nothing, for a comparison whose files cannot be compared.
    case nothing

    /// Nothing yet, while the window waits for the comparison of its files; the arrows stay
    /// where they will be, without effect.
    case waiting
  }

  /// The toolbar of the window.
  let toolbar: NSToolbar

  private let kind: Session.Kind
  private let doneStyle: DoneStyle

  /// The arrangements that the choice in the toolbar offers, in its order.
  let arrangements: [LineArrangement]

  /// The views of images that the choice in the toolbar offers, in its order.
  let imageViews: [ImageView]
  private let hasSidebar: Bool
  private let countLabel = NSTextField(labelWithString: "")
  private let progressIndicator = NSProgressIndicator()
  private let countView: NSStackView
  private var items: [NSToolbarItem.Identifier: NSToolbarItem] = [:]

  /// Creates the toolbar of a window of `kind`, with the button that saves and closes in
  /// `doneStyle` if it has one.
  init(kind: Session.Kind, doneStyle: DoneStyle, hasSidebar: Bool = false) {
    self.kind = kind
    self.doneStyle = doneStyle
    arrangements = LineArrangement.choices(inMerge: kind == .merge)
    imageViews = ImageView.choices(inMerge: kind == .merge)
    self.hasSidebar = hasSidebar
    toolbar = NSToolbar(
      identifier: kind == .merge
        ? "SessionToolbar" : hasSidebar ? "CollectionToolbar" : "ComparisonToolbar")
    progressIndicator.style = .spinning
    progressIndicator.controlSize = .small
    progressIndicator.isDisplayedWhenStopped = false
    countLabel.font = Self.countFont
    countLabel.textColor = .labelColor
    countView = NSStackView(views: [progressIndicator, countLabel])
    countView.spacing = WindowMetrics.headerSpacing
    super.init()
    toolbar.delegate = self
    toolbar.displayMode = .iconOnly
    toolbar.allowsUserCustomization = true
    toolbar.autosavesConfiguration = true
    toolbar.centeredItemIdentifiers =
      kind == .merge ? [.conflictCount, .conflictNavigation] : [.changeCount, .changeNavigation]
    countView.postsFrameChangedNotifications = true
    NotificationCenter.default.addObserver(
      self, selector: #selector(countFrameDidChange(_:)), name: NSView.frameDidChangeNotification,
      object: countView)
  }

  /// Called as the toolbar gives the count in its middle a new width, as after the window opened
  /// or for another count; the count moves to its place in the same pass of the layout.
  var countDidResize: () -> Void = {}

  /// The left edge of the count in the middle in the coordinates of the window, once the
  /// toolbar has laid it out.
  var countMinX: CGFloat? {
    guard countView.window != nil, countView.frame.width > 0 else { return nil }
    return countView.convert(countView.bounds, to: nil).minX
  }

  @objc private func countFrameDidChange(_ notification: Notification) {
    countDidResize()
  }

  /// What the toolbar says while the files are being compared, which empty panes tell
  /// VoiceOver as well.
  static var comparingText: String {
    String(
      localized: "Comparing…", bundle: .module,
      comment: "Toolbar, and empty panes for VoiceOver: the files are being compared.")
  }

  /// What the toolbar says while the files are being compared, with how far that is in `percent`, if
  /// the comparison tells it.
  static func comparingText(percent: Int?) -> String {
    guard let percent else { return comparingText }
    return String(
      localized: "Comparing… \(percent) %", bundle: .module,
      comment: "Toolbar: how far the comparison of two large files is, such as Comparing… 42 %.")
  }

  /// The font of the count, and the same with digits of one width for the percents of a
  /// comparison, which would move the count to and fro as they change.
  private static let countFont = NSFont.preferredFont(forTextStyle: .headline)
  private static let percentFont = NSFont.monospacedDigitSystemFont(
    ofSize: countFont.pointSize, weight: .bold)

  /// Shows the state of the window: the count in the middle, which arrows lead anywhere and
  /// whether the button that saves and closes can act, whether a comparison is under way, and
  /// whether that button is the one to press.
  ///
  /// - Parameters:
  ///   - count: The conflicts or changes to count.
  ///   - isComparing: Whether the files are being compared for long enough to say so.
  ///   - percent: How far that comparison is, if it tells it.
  ///   - lineArrangement: How the lines are laid out now.
  ///   - showsImages: Whether the window shows images in place of the lines, which the help tag of
  ///     the single column names.
  ///   - showsBytes: Whether the window shows bytes in place of the lines, which have a single
  ///     arrangement, so that the choice hides.
  ///   - canShow: Whether the lines can be laid out in an arrangement now.
  ///   - imageView: How the window shows its images, or `nil` while it shows lines; the choice
  ///     of the view of images then takes the place of the choice of the arrangement.
  ///   - isValid: Whether a command can act now.
  func update(
    count: Count, isComparing: Bool, percent: Int?, lineArrangement: LineArrangement,
    showsImages: Bool, showsBytes: Bool, canShow: (LineArrangement) -> Bool, imageView: ImageView?,
    isValid: (SessionCommand) -> Bool
  ) {
    countLabel.font = isComparing && percent != nil ? Self.percentFont : Self.countFont
    countLabel.stringValue =
      isComparing ? Self.comparingText(percent: percent) : Self.countText(count)
    countView.setAccessibilityLabel(countLabel.stringValue)
    if isComparing {
      progressIndicator.startAnimation(nil)
    } else {
      progressIndicator.stopAnimation(nil)
    }
    switch count {
    case .conflicts(let open, _): items[.conflictNavigation]?.isHidden = open == 0
    case .wholeFile: items[.conflictNavigation]?.isHidden = true
    case .changes(_, let total): items[.changeNavigation]?.isHidden = total == 0
    case .changesWithinTolerance, .nothing: items[.changeNavigation]?.isHidden = true
    case .waiting: break
    }
    for item in [items[.conflictNavigation], items[.changeNavigation]] {
      for subitem in (item as? NSToolbarItemGroup)?.subitems ?? [] {
        subitem.isEnabled = SessionCommand(action: subitem.action).map(isValid) ?? false
      }
    }
    let viewGroup = items[.imageView] as? NSToolbarItemGroup
    viewGroup?.isHidden = imageView == nil
    if let viewGroup, let imageView {
      viewGroup.selectedIndex = imageViews.firstIndex(of: imageView) ?? -1
      for (subitem, view) in zip(viewGroup.subitems, imageViews) {
        subitem.isEnabled = isValid(view.command)
      }
    }
    if let group = items[.lineArrangement] as? NSToolbarItemGroup {
      // The choice of the view of images stands in for the arrangement while it is there.
      group.isHidden = showsBytes || imageView != nil && viewGroup != nil
      group.selectedIndex = arrangements.firstIndex(of: lineArrangement) ?? -1
      for (subitem, arrangement) in zip(group.subitems, arrangements) {
        subitem.isEnabled = canShow(arrangement)
        subitem.toolTip = arrangement.help(showingImages: showsImages)
      }
    }
    if let done = items[.done] {
      done.isEnabled = isValid(.saveAndClose)
      let isResolved =
        switch count {
        case .conflicts(open: 0, _), .wholeFile(isResolved: true): true
        default: false
        }
      done.style = isResolved ? .prominent : .plain
    }
  }

  /// What the toolbar says in its middle.
  static func countText(_ count: Count) -> String {
    switch count {
    case .wholeFile(let isResolved):
      countText(openConflictCount: isResolved ? 0 : 1, hasConflicts: true)
    case .conflicts(let open, let hadAny):
      countText(openConflictCount: open, hasConflicts: hadAny)
    case .changes(let current, let total):
      countText(currentChange: current, changeCount: total)
    case .changesWithinTolerance(let tolerance):
      String(
        localized: "No Changes Above \(SessionWindowController.toleranceText(tolerance))",
        bundle: .module,
        comment:
          "Toolbar: the pixels of two images differ, but none by more than the tolerance, such as No Changes Above 3 %."
      )
    case .nothing, .waiting:
      ""
    }
  }

  /// What the toolbar of a comparison says about the changes: which one is current, counted
  /// from 1, or how many there are while none is.
  static func countText(currentChange: Int?, changeCount: Int) -> String {
    guard changeCount > 0 else {
      return String(
        localized: "No Changes", bundle: .module,
        comment: "Toolbar: the two files are equal under the comparison mode.")
    }
    guard let currentChange else {
      return String(
        localized: "\(changeCount) Changes", bundle: .module,
        comment: "Toolbar: the changes of a comparison while none is current, such as 12 Changes.")
    }
    return String(
      localized: "Change \(currentChange + 1) of \(changeCount)", bundle: .module,
      comment: "Toolbar: the current change of a comparison, such as Change 4 of 12.")
  }

  /// What the toolbar says about the conflicts.
  static func countText(openConflictCount: Int, hasConflicts: Bool) -> String {
    if openConflictCount > 0 {
      return String(
        localized: "\(openConflictCount) Conflicts Left", bundle: .module,
        comment: "Toolbar: how many conflicts are still open, such as 2 Conflicts Left.")
    }
    return hasConflicts
      ? String(
        localized: "All Conflicts Resolved", bundle: .module,
        comment: "Toolbar: every conflict is resolved.")
      : String(
        localized: "No Conflicts", bundle: .module, comment: "Toolbar: the merge had no conflict.")
  }

  /// The label of the count of the open conflicts and of the buttons that go through them.
  ///
  /// Both items take one string, so that the string catalog keeps one comment for it.
  private static var conflictsLabel: String {
    String(
      localized: "Conflicts", bundle: .module,
      comment:
        "Toolbar items: the count of the open conflicts and the buttons that go through them.")
  }

  /// The label of the place of the current change and of the buttons that go through the changes.
  private static var changesLabel: String {
    String(
      localized: "Changes", bundle: .module,
      comment: "Toolbar items: the current change and the buttons that go through the changes.")
  }

  private func makeItem(_ identifier: NSToolbarItem.Identifier) -> NSToolbarItem? {
    switch identifier {
    case .conflictCount:
      let item = NSToolbarItem(itemIdentifier: identifier)
      item.view = countView
      item.isBordered = false
      item.label = Self.conflictsLabel
      item.paletteLabel = item.label
      return item
    case .changeCount:
      let item = NSToolbarItem(itemIdentifier: identifier)
      item.view = countView
      item.isBordered = false
      item.label = Self.changesLabel
      item.paletteLabel = item.label
      return item
    case .conflictNavigation:
      return group(
        identifier, label: Self.conflictsLabel,
        paletteLabel: String(
          localized: "Previous and Next Conflict", bundle: .module,
          comment: "Toolbar item in the customization sheet."),
        commands: [.previousConflict, .nextConflict])
    case .changeNavigation:
      return group(
        identifier, label: Self.changesLabel,
        paletteLabel: String(
          localized: "Previous and Next Change", bundle: .module,
          comment: "Toolbar item in the customization sheet."),
        commands: [.previousChange, .nextChange])
    case .comparison:
      let item = NSMenuToolbarItem(itemIdentifier: identifier)
      item.label = SessionCommand.comparisonModeLabel
      item.image = NSImage(
        systemSymbolName: "equal.square", accessibilityDescription: item.label)
      item.paletteLabel = item.label
      item.toolTip = SessionCommand.comparisonModeHelp
      item.menu = Self.menu(of: SessionCommand.groups(in: .compare))
      return item
    case .lineArrangement:
      return arrangementGroup()
    case .imageView:
      return imageViewGroup()
    case .done:
      let item = NSToolbarItem(itemIdentifier: identifier)
      let title = String(
        localized: "Done", bundle: .module, comment: "Toolbar button: save and close.")
      // VoiceOver says what the button does in the words of the menu, since the find bar has a
      // Done of its own that only closes the bar.
      let label = SessionCommand.saveAndClose.title
      switch doneStyle {
      case .checkmark:
        item.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: label)
      case .word:
        item.title = title
      }
      item.label = label
      item.paletteLabel = label
      item.toolTip = SessionCommand.saveAndClose.help
      item.action = SessionCommand.saveAndClose.action
      item.autovalidates = false
      item.isEnabled = false
      return item
    default:
      return nil
    }
  }

  /// A pair of arrows that send `commands`, the one going up and the one going down.
  private func group(
    _ identifier: NSToolbarItem.Identifier, label: String, paletteLabel: String,
    commands: [SessionCommand]
  ) -> NSToolbarItemGroup {
    let symbols = ["chevron.up", "chevron.down"]
    let subitems = zip(commands, symbols).enumerated().map { index, pair in
      let (command, symbol) = pair
      let item = NSToolbarItem(
        itemIdentifier: NSToolbarItem.Identifier("\(identifier.rawValue).\(index)"))
      item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: command.title)
      item.label = command.title
      item.toolTip = command.help
      item.action = command.action
      item.autovalidates = false
      return item
    }
    let group = NSToolbarItemGroup(itemIdentifier: identifier)
    group.subitems = subitems
    group.label = label
    group.paletteLabel = paletteLabel
    group.autovalidates = false
    return group
  }

  /// The choice of how the lines are laid out: one segment for each arrangement, with its
  /// symbol, of which the one in effect is selected.
  ///
  /// A click sends ``SessionWindowController/chooseLineArrangement(_:)`` with the group, whose
  /// selected segment names the arrangement; the View menu offers the same arrangements in the
  /// same words.
  private func arrangementGroup() -> NSToolbarItemGroup {
    let group = NSToolbarItemGroup(
      itemIdentifier: .lineArrangement,
      images: arrangements.map { arrangement in
        NSImage(
          systemSymbolName: arrangement.symbolName, accessibilityDescription: arrangement.title)
          ?? NSImage()
      },
      selectionMode: .selectOne, labels: arrangements.map(\.title), target: nil,
      action: #selector(SessionWindowController.chooseLineArrangement(_:)))
    for (subitem, arrangement) in zip(group.subitems, arrangements) {
      subitem.toolTip = arrangement.help
      subitem.autovalidates = false
    }
    group.label = Self.arrangementLabel
    group.paletteLabel = Self.arrangementLabel
    group.autovalidates = false
    return group
  }

  /// The choice of how images show: one segment for each view the window offers, with its symbol,
  /// of which the one in effect is selected.
  ///
  /// A click sends ``SessionWindowController/chooseImageView(_:)`` with the group, whose selected
  /// segment names the view; the View menu offers the same views in the same words.
  private func imageViewGroup() -> NSToolbarItemGroup {
    let views = imageViews
    let group = NSToolbarItemGroup(
      itemIdentifier: .imageView,
      images: views.map { view in
        NSImage(systemSymbolName: view.symbolName, accessibilityDescription: view.command.title)
          ?? NSImage()
      },
      selectionMode: .selectOne, labels: views.map(\.command.title), target: nil,
      action: #selector(SessionWindowController.chooseImageView(_:)))
    for (subitem, view) in zip(group.subitems, views) {
      subitem.toolTip = view.command.help
      subitem.autovalidates = false
    }
    group.label = Self.imageViewLabel
    group.paletteLabel = Self.imageViewLabel
    group.autovalidates = false
    group.isHidden = true
    return group
  }

  /// The label of the choice of how images show.
  static var imageViewLabel: String {
    String(
      localized: "Image View", bundle: .module,
      comment: "Toolbar: the choice of how images show, Side by Side, Highlight, Swipe or Toggle.")
  }

  /// The view whose segment is selected in `group`, the choice of the toolbar, if any.
  func imageView(chosenIn group: NSToolbarItemGroup) -> ImageView? {
    imageViews.indices.contains(group.selectedIndex) ? imageViews[group.selectedIndex] : nil
  }

  /// The label of the choice of how the lines are laid out.
  static var arrangementLabel: String {
    String(
      localized: "Arrangement", bundle: .module,
      comment: "Toolbar item: the choice of how the lines of the files are laid out.")
  }

  /// The arrangement whose segment is selected in `group`, the choice of the toolbar, if any.
  func arrangement(chosenIn group: NSToolbarItemGroup) -> LineArrangement? {
    arrangements.indices.contains(group.selectedIndex) ? arrangements[group.selectedIndex] : nil
  }

  /// A menu of `groups` of commands, with a separator between groups.
  private static func menu(of groups: [[SessionCommand]]) -> NSMenu {
    let menu = NSMenu()
    for (index, group) in groups.enumerated() {
      if index > 0 {
        menu.addItem(.separator())
      }
      for command in group {
        let item = NSMenuItem(title: command.title, action: command.action, keyEquivalent: "")
        item.toolTip = command.help
        menu.addItem(item)
      }
    }
    return menu
  }
}

extension SessionToolbar: NSToolbarDelegate {
  func toolbar(
    _ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
    willBeInsertedIntoToolbar flag: Bool
  ) -> NSToolbarItem? {
    let item = makeItem(itemIdentifier)
    if flag {
      items[itemIdentifier] = item
    }
    return item
  }

  /// The elements of a merge: the conflicts in the middle and Done at the end; those of a
  /// comparison: the changes in the middle.
  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    let sidebarItems: [NSToolbarItem.Identifier] =
      hasSidebar ? [.toggleSidebar, .sidebarTrackingSeparator] : []
    return switch kind {
    case .merge:
      [.conflictCount, .conflictNavigation, .flexibleSpace, .lineArrangement, .imageView, .done]
    case .diff:
      sidebarItems + [
        .changeCount, .changeNavigation, .flexibleSpace, .lineArrangement, .imageView,
      ]
    }
  }

  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    switch kind {
    case .merge:
      [
        .conflictCount, .conflictNavigation, .changeNavigation, .lineArrangement, .imageView,
        .comparison, .done, .flexibleSpace, .space,
      ]
    case .diff:
      (hasSidebar ? [.toggleSidebar, .sidebarTrackingSeparator] : [])
        + [
          .changeCount, .changeNavigation, .lineArrangement, .imageView, .comparison,
          .flexibleSpace, .space,
        ]
    }
  }

  /// Adds the choice of the arrangement to the toolbar once, if a configuration that the user
  /// saved before the choice existed leaves it out, before the button that saves and closes or at
  /// the end; the rest of the configuration stays.
  ///
  /// Each kind of toolbar does so once, as `settings` remember, so that a user who removes the
  /// choice later does not get it back.
  func insertArrangementOnce(rememberingIn settings: UserSettings) {
    let identifier = toolbar.identifier
    guard !settings.toolbarsWithArrangement.contains(identifier) else { return }
    settings.toolbarsWithArrangement.insert(identifier)
    let identifiers = toolbar.items.map(\.itemIdentifier)
    guard !identifiers.contains(.lineArrangement) else { return }
    toolbar.insertItem(
      withItemIdentifier: .lineArrangement,
      at: identifiers.firstIndex(of: .done) ?? identifiers.count)
  }

  /// Adds the choice of the view of images to the toolbar once, if a configuration that the user
  /// saved before the choice existed leaves it out: after the choice of the arrangement, else
  /// before the button that saves and closes or at the end; the rest of the configuration stays.
  ///
  /// Each kind of toolbar does so once, as `settings` remember, so that a user who removes the
  /// choice later does not get it back.
  func insertImageViewChoiceOnce(rememberingIn settings: UserSettings) {
    let identifier = toolbar.identifier
    guard !settings.toolbarsWithImageViews.contains(identifier) else { return }
    settings.toolbarsWithImageViews.insert(identifier)
    let identifiers = toolbar.items.map(\.itemIdentifier)
    guard !identifiers.contains(.imageView) else { return }
    let index =
      identifiers.firstIndex(of: .lineArrangement).map { $0 + 1 }
      ?? identifiers.firstIndex(of: .done) ?? identifiers.count
    toolbar.insertItem(withItemIdentifier: .imageView, at: index)
  }

  /// Shows the button that shows and hides the sidebar, or hides it while the window has too
  /// few files for a list.
  func showsSidebarButton(_ shows: Bool) {
    for item in toolbar.items where item.itemIdentifier == .toggleSidebar {
      item.isHidden = !shows
    }
  }

  func toolbarDidRemoveItem(_ notification: Notification) {
    guard let item = notification.userInfo?["item"] as? NSToolbarItem else { return }
    items[item.itemIdentifier] = nil
  }
}

extension NSToolbarItem.Identifier {
  static let conflictCount = Self("conflictCount")
  static let changeCount = Self("changeCount")
  static let conflictNavigation = Self("conflictNavigation")
  static let changeNavigation = Self("changeNavigation")
  static let comparison = Self("comparison")
  static let lineArrangement = Self("lineArrangement")
  static let imageView = Self("imageView")
  static let done = Self("done")
}
