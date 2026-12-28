import AppKit

/// The content of a window that compares several files: the list of the files in a sidebar, and
/// beside it the panes and footer of the chosen file.
///
/// The sidebar shows once the window has a list, unless the user hid it, which every such window
/// remembers in the settings; before that, Show Sidebar does nothing.
@MainActor
final class CollectionSplitViewController: NSSplitViewController {
  /// The list of the files.
  let fileList: FileListViewController

  /// The item of the sidebar.
  let sidebarItem: NSSplitViewItem

  /// Whether the window has a list: from two files on, and always for two folders.
  var hasList = false {
    didSet {
      guard hasList != oldValue else { return }
      sidebarItem.isCollapsed = !(hasList && settings.showsFileList)
      sidebarDidChange()
    }
  }

  /// The least width of the panes beside the list.
  var minimumContentWidth: CGFloat {
    get { contentItem.minimumThickness }
    set { contentItem.minimumThickness = newValue }
  }

  /// Learns when the list comes into view or goes out of it.
  var sidebarDidChange: () -> Void = {}

  /// Learns when the panes beside the list have moved or changed their width, as with the divider
  /// or while the list slides in or out.
  var contentDidResize: () -> Void = {}

  /// The left edge of the panes beside the list in the coordinates of the window: that of the
  /// window while the list is hidden.
  var contentMinX: CGFloat {
    let view = contentItem.viewController.view
    return view.convert(view.bounds, to: nil).minX
  }

  private let contentItem: NSSplitViewItem
  private let settings: UserSettings

  /// The width that the list has where the window has room for it: that of a new window, or the
  /// one the user gave it with the divider.
  private var wantedSidebarWidth = WindowMetrics.sidebarWidth

  /// The width that the user is giving the list, until the divider rests.
  private var drawnSidebarWidth: CGFloat?

  /// The width of the split view as it was last laid out.
  private var laidOutWidth: CGFloat = 0

  /// Creates the content with `fileList` in the sidebar and `content` beside it; `settings`
  /// keep whether the user hid the sidebar.
  init(fileList: FileListViewController, content: NSViewController, settings: UserSettings) {
    self.fileList = fileList
    self.settings = settings
    sidebarItem = NSSplitViewItem(sidebarWithViewController: fileList)
    sidebarItem.minimumThickness = WindowMetrics.minimumSidebarWidth
    sidebarItem.maximumThickness = WindowMetrics.maximumSidebarWidth
    sidebarItem.preferredThicknessFraction = NSSplitViewItem.unspecifiedDimension
    sidebarItem.isCollapsed = true
    contentItem = NSSplitViewItem(viewController: SafeAreaController(content: content))
    super.init(nibName: nil, bundle: nil)
    addSplitViewItem(sidebarItem)
    addSplitViewItem(contentItem)
  }

  /// Split views of a window are never archived.
  required init?(coder: NSCoder) {
    nil
  }

  /// Hides the list, or shows it again, and remembers the choice for every such window.
  override func toggleSidebar(_ sender: Any?) {
    guard hasList else { return }
    let shows = sidebarItem.isCollapsed
    super.toggleSidebar(sender)
    settings.showsFileList = shows
    sidebarDidChange()
  }

  /// Notes the width that the user gives the list as the divider moves, which counts once the
  /// divider rests: on its way to collapse the list, it passes widths that nobody wants.
  ///
  /// A list as wide as the panes leave it may have given way to them, which says nothing about
  /// the width the user wants, unless it gets wider than that.
  override func splitView(
    _ splitView: NSSplitView, constrainSplitPosition proposedPosition: CGFloat,
    ofSubviewAt dividerIndex: Int
  ) -> CGFloat {
    // The superclass does not implement this optional method of the delegate.
    let width = max(proposedPosition, sidebarItem.minimumThickness)
    let room = splitView.bounds.width - minimumContentWidth
    if drawnSidebarWidth == nil {
      // The run loop leaves its default mode for as long as the user holds the divider.
      RunLoop.main.perform(inModes: [.default]) { [weak self] in
        MainActor.assumeIsolated { self?.dividerDidRest() }
      }
    }
    drawnSidebarWidth = width < room ? width : max(wantedSidebarWidth, room)
    return proposedPosition
  }

  /// Takes the width that the user gave the list for the wanted one, unless the divider
  /// collapsed the list.
  private func dividerDidRest() {
    guard let width = drawnSidebarWidth else { return }
    drawnSidebarWidth = nil
    if !sidebarItem.isCollapsed {
      wantedSidebarWidth = width
    }
  }

  /// Gives the list its width back as the window gets wider, up to what the panes leave it.
  ///
  /// The split view does so by itself, unless it has taken the width that the list has in a
  /// small window for the wanted one, as after a click on a file there.
  override func viewDidLayout() {
    super.viewDidLayout()
    dividerDidRest()
    let width = splitView.bounds.width
    defer { laidOutWidth = width }
    let sidebarWidth = min(wantedSidebarWidth, width - minimumContentWidth)
    guard width > laidOutWidth, !sidebarItem.isCollapsed,
      sidebarItem.viewController.view.frame.width < sidebarWidth
    else { return }
    splitView.setPosition(sidebarWidth, ofDividerAt: 0)
  }

  override func splitViewDidResizeSubviews(_ notification: Notification) {
    super.splitViewDidResizeSubviews(notification)
    contentDidResize()
  }

  override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
    let isValid = super.validateUserInterfaceItem(item)
    return item.action == #selector(toggleSidebar(_:)) ? isValid && hasList : isValid
  }
}

/// Keeps the panes below the toolbar, which the sidebar beside them reaches up under.
@MainActor
private final class SafeAreaController: NSViewController {
  private let content: NSViewController

  init(content: NSViewController) {
    self.content = content
    super.init(nibName: nil, bundle: nil)
    addChild(content)
  }

  required init?(coder: NSCoder) {
    nil
  }

  override func loadView() {
    let container = NSView()
    let contentView = content.view
    contentView.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(contentView)
    NSLayoutConstraint.activate([
      contentView.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor),
      contentView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
      contentView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      contentView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
    ])
    view = container
  }
}
