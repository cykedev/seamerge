import AppKit
import MergeModel
import PaneKit
import SwiftUI

/// The panes of a session window and how they are laid out: the inputs side by side and equally
/// wide, A, Base and B in a merge, and below them in a merge the result across the full width,
/// each pane with its header; a comparison shows its two files in a single column instead, on
/// demand, in a pane of its own below a header that names both.
///
/// The headers are accessories at the top of the split view items, as the system lays them out,
/// with a hard edge, since dense code would blur under a soft one. Between the inputs lie
/// hairlines, or seams while the panes connect their changes with bands. The controller only
/// arranges; what the panes show is set from outside.
@MainActor
final class SessionSplitViewController: NSSplitViewController {
  /// The panes of the inputs from left to right, each with the input it shows now.
  private(set) var sourcePanes: [(role: Role, pane: PaneView)]

  /// The result pane, which only a merge has.
  let resultPane: PaneView?

  /// The pane that shows both files of a comparison in a single column, which only a comparison
  /// of two files has.
  let columnPane: PaneView?

  /// The pane of `role`, if the input takes part.
  func sourcePane(_ role: Role) -> PaneView? {
    sourcePanes.first { $0.role == role }?.pane
  }

  /// Supplies the context menus of the headers; the controller does not retain it.
  weak var delegate: (any SessionLayoutDelegate)?

  /// Carries out a choice of the pop-up menus of the result header.
  var chooseResultFormat: (ResultFormatChoice) -> Void = { _ in }

  /// Takes the file of a side as the result of a merge of images, as its header asks.
  var chooseSide: (Role) -> Void = { _ in }

  /// Shows in the single column what its header asks for of two images: one side, or both
  /// across the divider.
  var showColumnImages: (ColumnImages) -> Void = { _ in }

  private let sourcesController = PanesSplitViewController()

  /// The split view of the panes side by side.
  private let seamSplitView = SeamSplitView()
  private let sourcesItem: NSSplitViewItem
  private var inPlaceOfTheLines: InPlaceOfTheLines?
  private let sourceHeaderViews: [HeaderHostingView<SideHeaderView>]
  private let resultHeaderView: HeaderHostingView<ResultHeaderView>?
  private let columnItem: NSSplitViewItem?
  private let columnHeaderView: HeaderHostingView<ColumnHeaderView>?

  /// Creates the panes for the inputs of `headers`, from left to right, and for the result of
  /// `resultHeader` below them if there is one, drawn with `theme`; two inputs get a pane for the
  /// single column as well if the arrangement `offersSingleColumn`.
  init(
    headers: [SideHeader], resultHeader: ResultHeader?, offersSingleColumn: Bool, theme: Theme
  ) {
    sourcePanes = headers.map { ($0.role, PaneView(theme: theme)) }
    resultPane = resultHeader.map { _ in PaneView(theme: theme) }
    let hasColumn = offersSingleColumn && headers.count == 2
    columnPane = hasColumn ? PaneView(theme: theme) : nil
    columnHeaderView =
      hasColumn
      ? HeaderHostingView(
        rootView: ColumnHeaderView(headers: headers, theme: theme, details: HeaderDetails()),
        role: nil)
      : nil
    sourceHeaderViews = headers.map {
      HeaderHostingView(
        rootView: SideHeaderView(header: $0, theme: theme, details: HeaderDetails()),
        role: $0.role)
    }
    resultHeaderView = resultHeader.map {
      HeaderHostingView(
        rootView: ResultHeaderView(header: $0, callerIsGone: false) { _ in }, role: nil)
    }
    sourcesItem = NSSplitViewItem(viewController: sourcesController)
    columnItem = columnPane.map { NSSplitViewItem(viewController: PaneItemController(pane: $0)) }
    super.init(nibName: nil, bundle: nil)
    if let columnItem, let columnHeaderView {
      columnHeaderView.rootView.show = { [weak self] images in self?.showColumnImages(images) }
      columnItem.minimumThickness = WindowMetrics.minimumPaneHeight
      columnItem.addTopAlignedAccessoryViewController(Self.accessory(columnHeaderView))
    }
    if let resultHeaderView {
      resultHeaderView.rootView = makeResultHeaderView(
        header: resultHeaderView.rootView.header, callerIsGone: false)
    }
    for headerView in sourceHeaderViews {
      headerView.menuProvider = { [weak self] role in self?.headerMenu(for: role) }
    }
    resultHeaderView?.menuProvider = { [weak self] role in self?.headerMenu(for: role) }
    for headerView in sourceHeaderViews {
      headerView.rootView.choose = { [weak self] role in self?.chooseSide(role) }
    }
    splitView.isVertical = false
    sourcesController.splitView = seamSplitView
    sourcesController.splitView.isVertical = true
    for (headerView, (_, pane)) in zip(sourceHeaderViews, sourcePanes) {
      let item = NSSplitViewItem(viewController: PaneItemController(pane: pane))
      item.addTopAlignedAccessoryViewController(Self.accessory(headerView))
      sourcesController.addSplitViewItem(item)
    }
    // The headers of the sources lie within this item; the result's lies outside its own.
    sourcesItem.minimumThickness = WindowMetrics.minimumPaneHeight + WindowMetrics.headerHeight
    addSplitViewItem(sourcesItem)
    if let resultPane, let resultHeaderView {
      let resultItem = NSSplitViewItem(viewController: PaneItemController(pane: resultPane))
      resultItem.minimumThickness = WindowMetrics.minimumPaneHeight
      resultItem.addTopAlignedAccessoryViewController(Self.accessory(resultHeaderView))
      addSplitViewItem(resultItem)
    }
  }

  /// Shows the inputs of `headers` in the panes from left to right, each below its header; the
  /// panes keep their widths and places.
  ///
  /// - Precondition: `headers` has one header for each pane.
  func show(_ headers: [SideHeader]) {
    precondition(headers.count == sourcePanes.count, "Every pane needs a header")
    for (index, header) in headers.enumerated() {
      sourcePanes[index].role = header.role
      let headerView = sourceHeaderViews[index]
      headerView.role = header.role
      headerView.rootView = SideHeaderView(
        header: header, theme: headerView.rootView.theme, details: headerView.rootView.details,
        focusLineWidth: headerView.rootView.focusLineWidth, choose: headerView.rootView.choose)
    }
    if let columnHeaderView {
      var header = columnHeaderView.rootView
      header.headers = headers
      columnHeaderView.rootView = header
    }
  }

  /// Whether the two files of a comparison show in a single column, in place of the panes side
  /// by side, which keep their content, widths and places meanwhile.
  ///
  /// - Precondition: The window has a single column, if it is to show it.
  var showsSingleColumn: Bool {
    get { columnItem.map(splitViewItems.contains) ?? false }
    set {
      guard newValue != showsSingleColumn else { return }
      guard let columnItem else {
        // Only the window of a comparison, not that of a merge, builds the column, and only
        // there is the command that shows it valid.
        preconditionFailure("Only a comparison shows a single column")
      }
      let (shown, hidden) = newValue ? (columnItem, sourcesItem) : (sourcesItem, columnItem)
      removeSplitViewItem(hidden)
      insertSplitViewItem(shown, at: 0)
      if let inPlaceOfTheLines {
        show(inPlaceOfTheLines)
      }
      view.layoutSubtreeIfNeeded()
    }
  }

  /// What shows below the headers in place of the lines of the panes.
  private enum InPlaceOfTheLines {
    /// One view across the panes side by side, or across the single column.
    case across(NSView)

    /// A view in place of each pane, by role, of which the single column shows what `column`
    /// names: the view of a role, or `divider`, which holds the views of both.
    case perPane([Role: ImagePaneView], column: ColumnImages, divider: ImageDividerView?)

    /// A pane of bytes in place of each pane side by side, by role, below `note` across them, if
    /// there is one.
    case bytes([Role: HexPaneView], note: NSView?)

    /// Every view.
    var views: [NSView] {
      switch self {
      case .across(let view): [view]
      case .perPane(let views, _, let divider):
        views.values.map { $0 as NSView } + [divider].compactMap { $0 as NSView? }
      case .bytes(let views, let note):
        views.values.map { $0 as NSView } + [note].compactMap(\.self)
      }
    }
  }

  /// Whether the window has a single column, as a comparison of two files has.
  var hasSingleColumn: Bool {
    columnItem != nil
  }

  /// Whether the header of the single column offers the segmented control of the sides of two
  /// images, as in Toggle.
  var columnOffersSides: Bool {
    get { columnHeaderView?.rootView.offersSides ?? false }
    set {
      guard let columnHeaderView, columnHeaderView.rootView.offersSides != newValue else { return }
      columnHeaderView.rootView.offersSides = newValue
    }
  }

  /// What the header of the single column names of two images, or `nil` while the column
  /// shows the lines of both sides.
  var columnHeaderImages: ColumnImages? {
    columnHeaderView?.rootView.images
  }

  /// Shows `view` across the panes side by side, below their headers, in place of their lines,
  /// which a comparison does whose files cannot be compared.
  func showInPlaceOfTheLines(_ view: NSView) {
    show(.across(view))
  }

  /// Shows each of `views` in place of the pane of its role, below its header; the single
  /// column shows what `column` names in place of its lines: the view of a role, or `divider`,
  /// which holds the views of both roles.
  func showInPlaceOfThePanes(
    _ views: [Role: ImagePaneView], column: ColumnImages, divider: ImageDividerView? = nil
  ) {
    show(.perPane(views, column: column, divider: divider))
  }

  /// Shows each of `views` in place of the pane of its role, side by side below their headers,
  /// and `note` across them above the bytes, if there is one.
  func showInPlaceOfThePanes(_ views: [Role: HexPaneView], note: NSView?) {
    show(.bytes(views, note: note))
  }

  private func show(_ shown: InPlaceOfTheLines) {
    for view in inPlaceOfTheLines?.views ?? [] where !shown.views.contains(view) {
      view.removeFromSuperview()
    }
    inPlaceOfTheLines = shown
    let images: ColumnImages? = if case .perPane(_, let column, _) = shown { column } else { nil }
    if let columnHeaderView, columnHeaderView.rootView.images != images {
      columnHeaderView.rootView.images = images
    }
    for pane in sourcePanes.map(\.pane) + [columnPane].compactMap(\.self) {
      pane.isHidden = true
    }
    let columnContainer =
      showsSingleColumn ? columnItem.map { $0.viewController.view } : nil
    switch shown {
    case .across(let view):
      let placement: (header: NSView, container: NSView)? =
        if let columnContainer, let columnHeaderView {
          (columnHeaderView, columnContainer)
        } else {
          sourceHeaderViews.first.map { ($0, sourcesController.view) }
        }
      guard let (header, container) = placement else { return }
      place(view, in: container, below: header.bottomAnchor)
    case .perPane(let views, let column, let divider):
      if let columnContainer, column == .divider, let divider, let leading = views[.a],
        let trailing = views[.b]
      {
        place(divider, in: columnContainer, below: columnContainer.safeAreaLayoutGuide.topAnchor)
        divider.show(leading: leading, trailing: trailing)
        return
      }
      for (index, (role, _)) in sourcePanes.enumerated() {
        guard let view = views[role] else { continue }
        if let columnContainer {
          if column == .side(role) {
            place(view, in: columnContainer, below: columnContainer.safeAreaLayoutGuide.topAnchor)
          } else {
            view.removeFromSuperview()
          }
        } else {
          let container = sourcesController.splitViewItems[index].viewController.view
          place(view, in: container, below: container.safeAreaLayoutGuide.topAnchor)
        }
      }
    case .bytes(let views, let note):
      placeBytes(views, note: note)
    }
  }

  /// Puts each of `views` into the pane of its role, below `note`, which goes across the panes.
  private func placeBytes(_ views: [Role: HexPaneView], note: NSView?) {
    if let note, let header = sourceHeaderViews.first {
      let container = sourcesController.view
      note.removeFromSuperview()
      note.translatesAutoresizingMaskIntoConstraints = false
      container.addSubview(note)
      NSLayoutConstraint.activate([
        note.topAnchor.constraint(equalTo: header.bottomAnchor),
        note.leadingAnchor.constraint(equalTo: container.leadingAnchor),
        note.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      ])
    }
    for (index, (role, _)) in sourcePanes.enumerated() {
      guard let view = views[role] else { continue }
      let container = sourcesController.splitViewItems[index].viewController.view
      place(
        view, in: container, below: note?.bottomAnchor ?? container.safeAreaLayoutGuide.topAnchor)
    }
  }

  /// Puts `view` into `container` below `top`, across its width and down to its bottom.
  private func place(_ view: NSView, in container: NSView, below top: NSLayoutYAxisAnchor) {
    view.removeFromSuperview()
    view.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(view)
    NSLayoutConstraint.activate([
      view.topAnchor.constraint(equalTo: top),
      view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
      view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
    ])
  }

  /// Shows the lines in the panes again, in place of the views that stood there.
  func showLinesAgain() {
    for view in inPlaceOfTheLines?.views ?? [] {
      view.removeFromSuperview()
    }
    inPlaceOfTheLines = nil
    columnHeaderView?.rootView.images = nil
    for pane in sourcePanes.map(\.pane) + [columnPane].compactMap(\.self) {
      pane.isHidden = false
    }
  }

  /// The panes have no sidebar: Show Sidebar belongs to the split view around them, in a window
  /// that compares several files, and passes them by on its way along the responder chain.
  override func responds(to selector: Selector!) -> Bool {
    selector == #selector(toggleSidebar(_:)) ? false : super.responds(to: selector)
  }

  /// Whether the dividers between the panes side by side are seams that connect their changes
  /// with bands, wide enough to show them, rather than hairlines.
  ///
  /// The panes keep their share of the width; each seam stays a divider that can be dragged.
  /// The seams lie between the panes in view: while the base is hidden, one connects A with B.
  var showsSeams = false {
    didSet {
      if showsSeams != oldValue {
        placeSeamsBetweenShownPanes()
      }
    }
  }

  /// The sides of a comparison that changes may be copied to, which put a seam with buttons
  /// between the panes also while they line up their rows; none at first.
  var copyDirections: Set<PaneSeam.CopyDirection> = [] {
    didSet {
      if copyDirections != oldValue {
        placeSeamsBetweenShownPanes()
      }
    }
  }

  /// Gives the panes in view a seam between each two neighbors while they show seams or changes
  /// may be copied, and takes the seams away otherwise; seams that stay between the same panes
  /// stay as they are, and take how they show now.
  private func placeSeamsBetweenShownPanes() {
    let shown = zip(sourcesController.splitViewItems, sourcePanes)
      .filter { !$0.0.isCollapsed }.map(\.1.pane)
    let pairs =
      showsSeams || !copyDirections.isEmpty ? Array(zip(shown, shown.dropFirst())) : []
    let current = seamSplitView.seams
    if pairs.count != current.count
      || zip(pairs, current).contains(where: { $0.0 !== $1.leftPane || $0.1 !== $1.rightPane })
    {
      let seams = pairs.map(PaneSeam.init)
      for seam in seams {
        seam.theme = shown.first?.theme ?? Theme()
      }
      seamSplitView.seams = seams
    }
    let widths = seamSplitView.seams.map(\.width)
    for seam in seamSplitView.seams {
      seam.showsBands = showsSeams
      seam.copyDirections = copyDirections
      seam.delegate = seamDelegate
    }
    if seamSplitView.seams.map(\.width) != widths {
      seamSplitView.seamsDidChangeWidth()
    }
  }

  /// Learns which buttons the user presses at the seams; the layout does not retain it.
  weak var seamDelegate: (any PaneSeamDelegate)? {
    didSet {
      for seam in seamSplitView.seams {
        seam.delegate = seamDelegate
      }
    }
  }

  /// The seams between the panes side by side in view, from left to right, while they show
  /// seams.
  var seams: [PaneSeam] {
    seamSplitView.seams
  }

  /// Whether the pane of the base is in view; while it is hidden, A and B share its width.
  ///
  /// - Precondition: The merge has a base, if the pane is to be hidden.
  var showsBase: Bool {
    get { baseItem.map { !$0.isCollapsed } ?? false }
    set {
      guard let baseItem else {
        precondition(!newValue, "A merge without a base has no base pane to show")
        return
      }
      baseItem.isCollapsed = !newValue
      // The seams lie between the panes as they share the room anew.
      sourcesController.splitView.layoutSubtreeIfNeeded()
      placeSeamsBetweenShownPanes()
      if newValue {
        placeSourceDividers()
      }
    }
  }

  /// Whether the result has the whole window, with the panes above it collapsed.
  ///
  /// - Precondition: The window has a result, if it is to be maximized.
  ///
  /// Giving the panes above back their room puts the divider where it was before.
  var maximizesResult: Bool {
    get { resultPane != nil && splitViewItems.first?.isCollapsed == true }
    set {
      precondition(resultPane != nil || !newValue, "Only a window with a result maximizes it")
      guard newValue != maximizesResult else { return }
      let fraction = currentSourcesFraction
      splitViewItems.first?.isCollapsed = newValue
      if newValue {
        fractionBeforeMaximizing = fraction
      } else if let fractionBeforeMaximizing {
        view.layoutSubtreeIfNeeded()
        splitView.setPosition(
          (splitView.bounds.height * fractionBeforeMaximizing).rounded(), ofDividerAt: 0)
      }
    }
  }

  /// The share of the height that the panes above the result took before the result was
  /// maximized.
  private var fractionBeforeMaximizing: CGFloat?

  /// The split view item of the pane of the base, if the merge has one.
  private var baseItem: NSSplitViewItem? {
    sourcePanes.firstIndex { $0.role == .base }.map { sourcesController.splitViewItems[$0] }
  }

  /// Gives each source pane the least width its content needs, so that the dividers between
  /// them stay usable; call it once the panes have their content.
  func updateMinimumWidths() {
    for (item, (_, pane)) in zip(sourcesController.splitViewItems, sourcePanes) {
      item.minimumThickness = pane.minimumWidth
    }
  }

  /// Draws the panes and headers with `theme`.
  func apply(_ theme: Theme) {
    for (_, pane) in sourcePanes {
      pane.theme = theme
    }
    for seam in seams {
      seam.theme = theme
    }
    resultPane?.theme = theme
    columnPane?.theme = theme
    for headerView in sourceHeaderViews {
      headerView.rootView = SideHeaderView(
        header: headerView.rootView.header, theme: theme, details: headerView.rootView.details,
        choose: headerView.rootView.choose)
    }
    if let columnHeaderView {
      var header = columnHeaderView.rootView
      header.theme = theme
      columnHeaderView.rootView = header
    }
    // The line of the focus takes the thickness of the new theme.
    showFocus(in: paneWithFocus)
  }

  /// The pane whose header shows the line of the keyboard focus, if any.
  private(set) var paneWithFocus: PaneView?

  /// Shows the line below the header of `pane`, which has the keyboard focus, and below no other
  /// header; below none for `nil`.
  func showFocus(in pane: PaneView?) {
    paneWithFocus = pane
    let width = pane?.theme.focusLineWidth
    for (index, headerView) in sourceHeaderViews.enumerated() {
      let lineWidth = sourcePanes[index].pane === pane ? width : nil
      guard headerView.rootView.focusLineWidth != lineWidth else { continue }
      var rootView = headerView.rootView
      rootView.focusLineWidth = lineWidth
      headerView.rootView = rootView
    }
    if let columnHeaderView {
      let lineWidth = columnPane === pane ? width : nil
      if columnHeaderView.rootView.focusLineWidth != lineWidth {
        columnHeaderView.rootView.focusLineWidth = lineWidth
      }
    }
    if let resultHeaderView {
      let lineWidth = resultPane === pane ? width : nil
      if resultHeaderView.rootView.focusLineWidth != lineWidth {
        resultHeaderView.rootView.focusLineWidth = lineWidth
      }
    }
  }

  /// Opens the details of the side of `role` at the header of `pane`, the pane of the input or
  /// the single column, which shows the details of both sides.
  func showDetails(of role: Role, at pane: PaneView) {
    if pane === columnPane {
      columnHeaderView?.rootView.details.shownRole = role
    } else if let index = sourcePanes.firstIndex(where: { $0.pane === pane }) {
      sourceHeaderViews[index].rootView.details.shownRole = role
    }
  }

  private func headerMenu(for role: Role?) -> NSMenu? {
    delegate?.layout(self, menuForHeaderOf: role)
  }

  /// Split view controllers of a window are never archived.
  required init?(coder: NSCoder) {
    nil
  }

  /// The narrowest the panes get together: each source pane in view at its least width, with
  /// the dividers between them, and the result no narrower than it needs; the single column at
  /// its own least width while it shows.
  var minimumWidth: CGFloat {
    if showsSingleColumn, let columnPane {
      return columnPane.minimumWidth
    }
    // A collapsed pane keeps its divider, which then meets the one beside it.
    let dividers =
      sourcesController.splitView.dividerThickness * CGFloat(max(sourcePanes.count - 1, 0))
    let shown = zip(sourcesController.splitViewItems, sourcePanes).filter { !$0.0.isCollapsed }
    let panes = shown.map(\.1.pane.minimumWidth).reduce(0, +)
    return max(panes + dividers, resultPane?.minimumWidth ?? 0)
  }

  /// The least height of the panes together: the sources and the result, if there is one, each
  /// at their least height below their headers, with the divider between them.
  var minimumHeight: CGFloat {
    view.layoutSubtreeIfNeeded()
    return view.fittingSize.height
  }

  /// Shows below the result header that Git no longer waits for the merge; a comparison, which
  /// has nothing to save, does not say so.
  func showCallerIsGone() {
    guard let resultHeaderView else { return }
    resultHeaderView.rootView = makeResultHeaderView(
      header: resultHeaderView.rootView.header, callerIsGone: true)
  }

  /// The header of the result, if there is one.
  var resultHeader: ResultHeader? {
    resultHeaderView?.rootView.header
  }

  /// Shows `header` above the result.
  func show(_ header: ResultHeader) {
    guard let resultHeaderView, resultHeaderView.rootView.header != header else { return }
    resultHeaderView.rootView = makeResultHeaderView(
      header: header, callerIsGone: resultHeaderView.rootView.callerIsGone)
  }

  /// The header of the result for `header`, keeping the line of the focus it shows.
  private func makeResultHeaderView(header: ResultHeader, callerIsGone: Bool) -> ResultHeaderView {
    ResultHeaderView(
      header: header, callerIsGone: callerIsGone,
      focusLineWidth: resultHeaderView?.rootView.focusLineWidth
    ) { [weak self] choice in
      self?.chooseResultFormat(choice)
    }
  }

  /// The share of the height that the panes above the result take in a new window.
  var sourcesFraction = WindowMetrics.sourcesFraction

  /// The share of the height that the panes above the result take now, or `nil` without a
  /// result or while the result has the whole window.
  var currentSourcesFraction: CGFloat? {
    guard resultPane != nil, !maximizesResult, splitView.bounds.height > 0,
      let sources = splitView.arrangedSubviews.first
    else { return nil }
    return sources.frame.height / splitView.bounds.height
  }

  /// Places the dividers as a new window has them: the source panes equally wide, and above
  /// the result their share of the height, ``sourcesFraction``.
  ///
  /// - Precondition: The view is in its window, at the window's size.
  func placeDividers() {
    view.layoutSubtreeIfNeeded()
    if resultPane != nil {
      splitView.setPosition(
        (splitView.bounds.height * sourcesFraction).rounded(), ofDividerAt: 0)
    }
    placeSourceDividers()
  }

  /// Makes the source panes equally wide again.
  private func placeSourceDividers() {
    let sources = sourcesController.splitView
    sources.layoutSubtreeIfNeeded()
    let divider = sources.dividerThickness
    let paneWidth =
      (sources.bounds.width - divider * CGFloat(sourcePanes.count - 1))
      / CGFloat(sourcePanes.count)
    for index in 0..<sourcePanes.count - 1 {
      sources.setPosition(
        (paneWidth * CGFloat(index + 1) + divider * CGFloat(index)).rounded(), ofDividerAt: index)
    }
  }

  /// The accessory that shows `header` at the top of a split view item, with a hard edge.
  private static func accessory(_ header: NSView) -> NSSplitViewItemAccessoryViewController {
    let accessory = NSSplitViewItemAccessoryViewController()
    accessory.view = header
    // The header keeps its own height of 28 points rather than the system's taller insets.
    accessory.automaticallyAppliesContentInsets = false
    accessory.preferredScrollEdgeEffectStyle = .hard
    return accessory
  }
}

/// Supplies what the layout of a window shows on demand.
@MainActor
protocol SessionLayoutDelegate: AnyObject {
  /// The context menu of the header of the pane of `role`, or of the result for `nil`, or `nil`
  /// for none.
  func layout(_ layout: SessionSplitViewController, menuForHeaderOf role: Role?) -> NSMenu?
}

/// A header hosted in AppKit, with a context menu of its own.
@MainActor
final class HeaderHostingView<Content: View>: NSHostingView<Content> {
  /// The input of the pane below, or `nil` for the result.
  var role: Role?

  /// Supplies the context menu for the role of the header.
  var menuProvider: (Role?) -> NSMenu? = { _ in nil }

  init(rootView: Content, role: Role?) {
    self.role = role
    super.init(rootView: rootView)
  }

  required init(rootView: Content) {
    role = nil
    super.init(rootView: rootView)
  }

  required init?(coder: NSCoder) {
    nil
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    menuProvider(role)
  }
}

/// The split view of the panes side by side, which passes Show Sidebar by like the split view
/// around it.
@MainActor
private final class PanesSplitViewController: NSSplitViewController {
  override func responds(to selector: Selector!) -> Bool {
    selector == #selector(toggleSidebar(_:)) ? false : super.responds(to: selector)
  }

  override func splitViewDidResizeSubviews(_ notification: Notification) {
    super.splitViewDidResizeSubviews(notification)
    (splitView as? SeamSplitView)?.placeSeams()
  }
}

/// The split view of the panes side by side, whose dividers are hairlines, or seams that connect
/// the changes of the panes on either side.
///
/// A seam lies over its divider, as wide as ``Theme/seamWidth``, and lets clicks through, so that
/// the divider stays draggable.
@MainActor
final class SeamSplitView: NSSplitView {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    dividerStyle = .thin
    // The seams lie over the dividers; only the panes are arranged.
    arrangesAllSubviews = false
  }

  /// Split views of a window are never archived.
  required init?(coder: NSCoder) {
    nil
  }

  /// The seams over the dividers, from left to right, or none for dividers of hairlines.
  var seams: [PaneSeam] = [] {
    didSet {
      for seam in oldValue where !seams.contains(seam) {
        seam.removeFromSuperview()
      }
      for seam in seams where seam.superview !== self {
        addSubview(seam)
      }
      seamsDidChangeWidth()
    }
  }

  /// Gives the dividers the thickness of the seams anew, after a seam came, went or changed its
  /// width.
  func seamsDidChangeWidth() {
    // The split view takes the thickness of its dividers anew only when their style changes.
    dividerStyle = .thick
    dividerStyle = .thin
    adjustSubviews()
    // The panes give up the room for the seams in proportion, which may fall between points.
    for index in arrangedSubviews.indices.dropLast()
    where !isSubviewCollapsed(arrangedSubviews[index]) {
      setPosition(arrangedSubviews[index].frame.maxX.rounded(), ofDividerAt: index)
    }
    needsLayout = true
  }

  /// The seams share the room of the dividers: where the pane between two others is
  /// collapsed, its two dividers meet, each half as thick, so that one seam's width lies
  /// between the panes beside it.
  override var dividerThickness: CGFloat {
    let dividerCount = max(arrangedSubviews.count - 1, 1)
    return seams.isEmpty
      ? super.dividerThickness : seams.map(\.width).reduce(0, +) / CGFloat(dividerCount)
  }

  override func drawDivider(in rect: NSRect) {
    guard seams.isEmpty else { return }
    super.drawDivider(in: rect)
  }

  /// A click on a button of a seam goes to the button; the split view keeps the other clicks on
  /// its dividers, so that they stay draggable.
  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    for seam in seams {
      if let button = seam.hitTest(local) {
        return button
      }
    }
    return super.hitTest(point)
  }

  /// The cursor rects of a divider leave out the buttons of its seam, which show the arrow, as
  /// any button does; around them, the divider keeps its own cursor.
  override func addCursorRect(_ rect: NSRect, cursor: NSCursor) {
    let parts = cursorRects(splitting: rect)
    for part in parts.divider {
      super.addCursorRect(part, cursor: cursor)
    }
    for button in parts.buttons {
      super.addCursorRect(button, cursor: .arrow)
    }
  }

  /// `rect`, a cursor rect of a divider, split into the parts that keep the cursor of the
  /// divider and the parts under the buttons of the seams, none of the first overlapping one of
  /// the second.
  func cursorRects(splitting rect: CGRect) -> (divider: [CGRect], buttons: [CGRect]) {
    let buttons = seams.flatMap { seam in
      seam.copyButtons.map { seam.convert($0.frame, to: self).intersection(rect) }
    }.filter { !$0.isEmpty }
    guard !buttons.isEmpty else { return ([rect], []) }
    // Bands across the divider, cut at the top and the bottom of every button; in each band,
    // the divider keeps what lies beside the buttons that span it.
    let edges = Set([rect.minY, rect.maxY] + buttons.flatMap { [$0.minY, $0.maxY] }).sorted()
    var divider: [CGRect] = []
    for (bottom, top) in zip(edges, edges.dropFirst()) {
      let spans = buttons.filter { $0.minY <= bottom && $0.maxY >= top }
        .sorted { $0.minX < $1.minX }
      var x = rect.minX
      for span in spans {
        if span.minX > x {
          divider.append(CGRect(x: x, y: bottom, width: span.minX - x, height: top - bottom))
        }
        x = max(x, span.maxX)
      }
      if rect.maxX > x {
        divider.append(CGRect(x: x, y: bottom, width: rect.maxX - x, height: top - bottom))
      }
    }
    return (divider, buttons)
  }

  override func layout() {
    super.layout()
    placeSeams()
  }

  /// Lays each seam over the dividers between its panes, across the full height.
  func placeSeams() {
    for seam in seams {
      guard
        let leftPane = seam.leftPane, let rightPane = seam.rightPane,
        let left = arrangedSubviews.first(where: leftPane.isDescendant(of:)),
        let right = arrangedSubviews.first(where: rightPane.isDescendant(of:))
      else { continue }
      seam.frame = CGRect(
        x: left.frame.maxX, y: bounds.minY, width: right.frame.minX - left.frame.maxX,
        height: bounds.height)
    }
  }
}

/// The view controller of one pane in the split view: the pane fills the item below its header.
@MainActor
private final class PaneItemController: NSViewController {
  private let pane: PaneView

  init(pane: PaneView) {
    self.pane = pane
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) {
    nil
  }

  override func loadView() {
    let container = NSView()
    pane.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(pane)
    NSLayoutConstraint.activate([
      pane.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor),
      pane.bottomAnchor.constraint(equalTo: container.bottomAnchor),
      pane.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      pane.trailingAnchor.constraint(equalTo: container.trailingAnchor),
    ])
    view = container
  }
}
