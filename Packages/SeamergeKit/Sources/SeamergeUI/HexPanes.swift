import AppKit
import ByteCompare
import MergeModel
import PaneKit
import TextBasics

/// What the panes of bytes of a window tell the window.
@MainActor
protocol HexPanesDelegate: AnyObject {
  /// The current change or the collapsed runs changed, which changes what the window says.
  func hexPanesDidChange(_ panes: HexPanes)

  /// The selection changed by `step` of a key or by moving to the other column, which VoiceOver
  /// tells.
  func hexPanesDidMoveSelection(_ panes: HexPanes)

  /// The context menu for the bytes of `side` that are selected.
  func hexPanes(_ panes: HexPanes, menuForSelectionOf side: Side) -> NSMenu?

  /// The bytes of `side` can no longer be read for `error`: the file is another one since, and has
  /// to be compared anew, or the window says why it cannot show them.
  func hexPanes(_ panes: HexPanes, cannotReadBytesOf side: Side, because error: ByteCompareError)
}

/// The bytes of the two files of a comparison as a window shows them: a pane for each side, their
/// common rows and scroll position, the current change, the collapsed runs of equal rows and the
/// overview bar beside the pane on the right.
///
/// The rows hold 16 bytes where both panes have the room, else 8; the byte at the top stays there
/// as that changes. The file on the left is the ruler that the rows begin at round offsets of.
@MainActor
final class HexPanes {
  /// The bytes of the sides and how they differ.
  let sides: HexSides

  /// The pane of each side, by role.
  let panes: [Role: HexPaneView]

  /// The side on the left.
  private(set) var leadingSide: Side

  /// Learns what changes; the panes do not retain it.
  weak var delegate: (any HexPanesDelegate)?

  /// The index of the current change, if there is one.
  private(set) var current: Int?

  /// Where the change began that was current before the bytes were compared anew, or `nil` once
  /// another change became current: the current one may have taken it in with others, and the way
  /// back to a comparison that tells them apart leads to the same one again.
  private var placeInCurrent: BytePlace?

  /// How the bytes differ, with the leading side as the old one.
  private var comparison: ByteComparison

  /// The rows as the panes show them now.
  private(set) var layout: HexLayout

  /// The bytes that the user selected, if any, which stay the same however the rows change.
  var selection: HexSelection? {
    didSet {
      if selection != oldValue {
        showSelection()
      }
    }
  }

  /// Which runs of equal rows are collapsed.
  private var collapsing = HexCollapsing()

  /// The runs of the layout that hide behind bars now, found once for each change of the rows
  /// rather than whenever a menu or the footer asks, since a file may have a million.
  private var hiddenRuns: [HexLayout.Run] = []

  /// How many equal bytes the bars hide in all.
  private(set) var hiddenByteCount = 0

  private let overviewBar = OverviewBar()
  private var overview: HexOverview

  /// The rows of each side, which its pane draws.
  private(set) var rows: [Side: HexSideRows] = [:]

  /// The bytes of each side that has a file, as they are read for the rows in view.
  let windows: [Side: ByteWindow]

  /// The rotors through the changes that the panes offer VoiceOver.
  private var rotors: [HexChangeRotor] = []

  /// No change is ever a conflict; kept once, since a file may have a million changes.
  private let isOpenConflict: [Bool]

  /// Whether a pane follows the other, or both move to new rows, during which neither leads.
  private var isMoving = false

  /// Whether bytes in view could not be read, which the window hears once; their rows stay empty,
  /// since bytes that another app wrote belong to no comparison yet.
  private(set) var hasFailed = false

  /// Creates the panes of `sides` with `leadingSide` on the left, drawn with `theme`.
  init(sides: HexSides, leadingSide: Side, theme: Theme) {
    self.sides = sides
    self.leadingSide = leadingSide
    panes = Dictionary(
      uniqueKeysWithValues: Side.allCases.map { ($0.role, HexPaneView(theme: theme)) })
    windows = Dictionary(
      uniqueKeysWithValues: Side.allCases.compactMap { side in
        sides[side].map { (side, ByteWindow($0)) }
      })
    isOpenConflict = Array(repeating: false, count: sides.comparison.changes.count)
    comparison = leadingSide == .a ? sides.comparison : sides.comparison.swapped
    layout = Self.layout(
      of: sides, as: comparison, leadingSide: leadingSide, width: HexLayouts.widths.narrow)
    overview = Self.overview(of: layout, leadingSide: leadingSide)
    overviewBar.theme = theme
    overviewBar.delegate = self
    for pane in panes.values {
      pane.delegate = self
    }
    takeSides()
    if changeCount > 0 {
      offerRotors()
    }
  }

  /// Offers VoiceOver the changes in a rotor of each pane.
  private func offerRotors() {
    rotors = Side.allCases.map { side in
      let rotor = HexChangeRotor(of: side, in: self)
      panes[side.role]?.focusView.setAccessibilityCustomRotors([rotor.rotor])
      return rotor
    }
  }

  // MARK: Rows

  /// The rows of `sides`, which `comparison` compares with `leadingSide` as the old one, of `width`
  /// cells: those that came with the sides, or for the other order laid out now.
  private static func layout(
    of sides: HexSides, as comparison: ByteComparison, leadingSide: Side, width: Int
  ) -> HexLayout {
    guard leadingSide == .a else { return HexLayout(comparison, width: width) }
    return width == HexLayouts.widths.wide ? sides.layouts.wide : sides.layouts.narrow
  }

  private static func overview(of layout: HexLayout, leadingSide: Side) -> HexOverview {
    HexOverview(
      layout, leadingStyle: .tinted(leadingSide.role.colorRole),
      trailingStyle: .tinted(leadingSide.other.role.colorRole),
      text: HexChangeText(changes: layout.changes))
  }

  /// Gives each side its rows, as it stands on the left or the right, and the pane on the right the
  /// overview bar.
  private func takeSides() {
    rows = Dictionary(
      uniqueKeysWithValues: Side.allCases.map { side in
        let rows = HexSideRows(
          layout: layout, isLeading: side == leadingSide, style: .tinted(side.role.colorRole),
          own: windows[side], other: windows[side.other],
          didFail: { [weak self] in self?.reportFailure(of: side, because: $0) })
        return (side, rows)
      })
    panes[leadingSide.role]?.overviewBar = nil
    panes[leadingSide.other.role]?.overviewBar = overviewBar
    showRows()
  }

  /// Shows the rows of the layout in both panes, with the runs that are collapsed now, and the
  /// changes in the overview bar.
  private func showRows() {
    hiddenRuns = layout.runs.filter(collapsing.hides)
    hiddenByteCount = hiddenRuns.reduce(0) { $0 + $1.byteCount }
    let grid = HexRowGrid(
      rowCount: layout.rows.count, bytesPerRow: layout.width,
      largestOffset: max(sides.comparison.oldCount, sides.comparison.newCount) - 1,
      collapsedRuns: hiddenRuns.map { CollapsedRun(rows: $0.rows) })
    isMoving = true
    defer { isMoving = false }
    for (side, rows) in rows {
      rows.layout = layout
      rows.current = current
      panes[side.role]?.show(rows, on: grid)
    }
    showSelection()
    overviewBar.marks = overview.marks
    overviewBar.currentBlock = current.map(overview.block(ofChange:))
  }

  /// Lays the rows out in the width that both panes have the room for, and lets them scroll
  /// sideways as far as the narrower one needs.
  private func fitRows() {
    let shown = panes.values.filter { $0.bounds.width > 0 }
    guard shown.count == panes.count else { return }
    let fits = shown.allSatisfy { $0.overhang(ofRowsWith: HexLayouts.widths.wide) == 0 }
    let width = fits ? HexLayouts.widths.wide : HexLayouts.widths.narrow
    if width != layout.width {
      keepingThePlace {
        layout = Self.layout(of: sides, as: comparison, leadingSide: leadingSide, width: width)
        overview = Self.overview(of: layout, leadingSide: leadingSide)
        showRows()
      }
    }
    let range = shown.map { $0.overhang(ofRowsWith: layout.width) }.max() ?? 0
    for pane in shown {
      pane.horizontalScrollRange = range
    }
  }

  /// Draws the panes with `theme`, the byte at their top where it is.
  func apply(_ theme: Theme) {
    keepingThePlace {
      overviewBar.theme = theme
      for pane in panes.values {
        pane.theme = theme
      }
      fitRows()
    }
  }

  /// Puts the panes the other way round, with `side` on the left as the ruler of the rows.
  func putOnTheLeft(_ side: Side) {
    guard side != leadingSide else { return }
    keepingThePlace {
      leadingSide = side
      comparison = comparison.swapped
      layout = Self.layout(
        of: sides, as: comparison, leadingSide: side, width: layout.width)
      overview = Self.overview(of: layout, leadingSide: side)
      takeSides()
    }
  }

  // MARK: Place

  /// The pane that leads as the window moves the panes; the other one follows.
  private var leadingPane: HexPaneView? {
    panes[leadingSide.role]
  }

  /// `place` of the files as they stand from left to right as a place in the old and the new one,
  /// or the other way round.
  private func turned(_ place: BytePlace) -> BytePlace {
    leadingSide == .a ? place : place.swapped
  }

  /// The byte at the top of the panes, and how far they begin below the upper edge of its row, or
  /// `nil` for empty files.
  private var top: (place: BytePlace, fraction: Double)? {
    guard let leadingPane, layout.rows.count > 0 else { return nil }
    let position = leadingPane.topRow
    let row = min(max(Int(position.rounded(.down)), 0), layout.rows.count - 1)
    return (turned(layout.rows.place(ofRow: row)), position - Double(row))
  }

  /// Where the panes stand now, or `nil` for empty files.
  var place: HexPlace? {
    top.map { top in
      let current = current.map { placeInCurrent ?? turned(Self.start(of: layout.changes[$0])) }
      return HexPlace(
        states: sides.states, current: current,
        rowsAboveCurrent: current.flatMap(rowsInView(above:)), top: top.place,
        fraction: top.fraction,
        collapsesUnchangedRows: collapsing.collapsesUnchangedRows,
        expandedRuns: layout.runs.filter { collapsing.expandedRuns.contains($0.changesBefore) }
          .map { turned(layout.rows.place(ofRow: $0.rows.lowerBound)) })
    }
  }

  /// Goes to `place`, where a window stood in the files before.
  ///
  /// The files may have changed since, or their bytes line up in another way. The offsets in the
  /// file on the left, the ruler of the rows, tell where the place lies now, or those in the other
  /// one if only that is the same as then, however many bytes came or went before the place; if
  /// both files changed, about as many bytes of both lie before it as did then. The current change
  /// is the first one that reaches as far as it did, or else the last one, and the top is the last
  /// row if there is no more. If the place in the current change was in view, it stays at its height
  /// rather than the top, so that the view and the current change go together.
  func show(_ place: HexPlace) {
    let place = currentPlace(of: place)
    let changes = layout.changes
    current = place.current.flatMap { current in
      let index = changes.partitioningIndex { Self.end(of: $0) >= turned(current) }
      return changes.isEmpty ? nil : min(index, changes.count - 1)
    }
    placeInCurrent = place.current.flatMap { start in
      let holds = current.map { index in
        Self.start(of: changes[index]) <= turned(start)
          && turned(start) <= Self.end(of: changes[index])
      }
      return holds == true ? start : nil
    }
    collapsing = HexCollapsing(
      collapsesUnchangedRows: place.collapsesUnchangedRows,
      expandedRuns: Set(
        place.expandedRuns.map { run in
          changes.partitioningIndex { Self.start(of: $0) > turned(run) }
        }))
    showRows()
    if let start = place.current, let rowCount = place.rowsAboveCurrent, let current {
      scroll(to: start, rowsBelowTheTop: rowCount)
      // Where the change went, the next one is the current one, wherever it lies.
      if !isInView(current) {
        bringIntoView(current, motion: .cut)
      }
    } else {
      scroll(to: place.top, fraction: place.fraction)
    }
  }

  /// Where `place` lies in the files as they are and line up now, as far as the offsets in one of
  /// them tell it.
  private func currentPlace(of place: HexPlace) -> HexPlace {
    switch sides.unchangedSide(since: place.states, preferring: leadingSide) {
    case .a:
      return place.moved(by: sides.comparison.currentPlace)
    case .b:
      let comparison = sides.comparison.swapped
      return place.moved { comparison.currentPlace(of: $0.swapped).swapped }
    case nil:
      return place
    }
  }

  private static func start(of change: ByteChange) -> BytePlace {
    BytePlace(old: change.old.lowerBound, new: change.new.lowerBound)
  }

  private static func end(of change: ByteChange) -> BytePlace {
    BytePlace(old: change.old.upperBound, new: change.new.upperBound)
  }

  /// How many rows stand between the top of the view and the row that holds `place`, if that is in
  /// view as a whole.
  private func rowsInView(above place: BytePlace) -> Double? {
    guard let leadingPane else { return nil }
    let row = layout.rows.row(at: turned(place))
    let span = leadingPane.verticalSpan(ofRows: row..<row + 1)
    let visible = leadingPane.scrollView.contentView.bounds
    guard span.lowerBound >= visible.minY, span.upperBound <= visible.maxY else { return nil }
    return Double((span.lowerBound - visible.minY) / leadingPane.theme.rowHeight)
  }

  /// Whether a row of the change at `index` is in view.
  func isInView(_ index: Int) -> Bool {
    guard let leadingPane else { return false }
    let span = leadingPane.verticalSpan(ofRows: layout.rows.rows(ofChange: index))
    let visible = leadingPane.scrollView.contentView.bounds
    return span.lowerBound < visible.maxY && span.upperBound > visible.minY
  }

  /// Moves the panes at once so that the row that holds `place` stands `rowCount` rows below the top
  /// of the view, as far as the rows reach.
  private func scroll(to place: BytePlace, rowsBelowTheTop rowCount: Double) {
    guard let leadingPane, layout.rows.count > 0 else { return }
    let row = layout.rows.row(at: turned(place))
    let y = leadingPane.verticalSpan(ofRows: row..<row + 1).lowerBound
    leadingPane.scroll(
      to: CGPoint(
        x: leadingPane.scrollView.contentView.bounds.minX,
        y: (y - CGFloat(rowCount) * leadingPane.theme.rowHeight).rounded()))
    // Where the leading pane stood there already, the other one may not have moved along.
    hexPaneDidScroll(leadingPane)
  }

  /// Moves the panes at once so that they begin `fraction` of a row below the upper edge of the
  /// row that holds `top`.
  private func scroll(to top: BytePlace, fraction: Double) {
    guard let leadingPane, layout.rows.count > 0 else { return }
    leadingPane.scroll(toTopRow: Double(layout.rows.row(at: turned(top))) + fraction)
    // Where the leading pane stood there already, the other one may not have moved along.
    hexPaneDidScroll(leadingPane)
  }

  /// Keeps the byte at the top of the panes there while `body` changes their rows.
  private func keepingThePlace(_ body: () -> Void) {
    let top = top
    body()
    if let top {
      scroll(to: top.place, fraction: top.fraction)
    }
  }

  // MARK: Changes

  /// How many changes the files have.
  var changeCount: Int {
    isOpenConflict.count
  }

  /// Where the jumps of the Go menu lead from the current change.
  var navigation: BlockNavigation {
    BlockNavigation(isOpenConflict: isOpenConflict, current: current)
  }

  /// Makes the change at `index` current and moves its start to the reading line with `motion`, as
  /// far as the rows allow.
  ///
  /// The selection goes, as an arrow key ends it in text, so that keys select from the change on.
  func showChange(_ index: Int, motion: PaneView.ScrollMotion) {
    selection = nil
    setCurrent(index)
    bringIntoView(index, motion: motion)
  }

  /// The first row of the change at `index` on `side` for VoiceOver, which goes to it: the panes
  /// move there at once, and the current change stays as it is.
  func elementOfFirstRow(ofChange index: Int, on side: Side) -> HexRowElement? {
    bringIntoView(index, motion: .cut)
    return panes[side.role]?.accessibilityElement(
      ofRow: layout.rows.rows(ofChange: index).lowerBound)
  }

  /// Moves the start of the change at `index` to the reading line with `motion`, as far as the rows
  /// allow.
  private func bringIntoView(_ index: Int, motion: PaneView.ScrollMotion) {
    bringToReadingLine(row: layout.rows.rows(ofChange: index).lowerBound, motion: motion)
  }

  /// Moves `row` to the reading line with `motion`, as far as the rows allow.
  func bringToReadingLine(row: Int, motion: PaneView.ScrollMotion) {
    guard let leadingPane else { return }
    let scrollView = leadingPane.scrollView
    let start = leadingPane.verticalSpan(ofRows: row..<row + 1).lowerBound
    let y = start - Theme.readingLine * scrollView.contentView.bounds.height
    scrollView.move(
      to: CGPoint(
        x: scrollView.contentView.bounds.minX,
        y: min(max(y, 0), leadingPane.verticalScrollRange).rounded()),
      motion: motion)
  }

  func setCurrent(_ index: Int?) {
    guard index != current else { return }
    current = index
    placeInCurrent = nil
    for rows in rows.values {
      rows.current = index
    }
    for pane in panes.values {
      pane.redrawRows()
    }
    overviewBar.currentBlock = index.map(overview.block(ofChange:))
  }

  /// The place and the kind of the change at `index`, without its bytes.
  func summary(ofChange index: Int) -> String {
    HexChangeText(changes: layout.changes).summary(of: index)
  }

  /// What VoiceOver says for the change at `index`, such as “Change 3 of 4, offset A B 0, 12 bytes
  /// added: 5 F, 0 0, 5 F, 0 5, and 8 more”.
  func name(ofChange index: Int) -> String {
    func bytes(of side: Side) -> (Range<Int>) -> [UInt8]? {
      { [windows] range in
        do {
          return try range.map { try windows[side]?.byte(at: $0) ?? 0 }
        } catch {
          return nil
        }
      }
    }
    return HexChangeText(changes: layout.changes).name(
      of: index, oldBytes: bytes(of: leadingSide), newBytes: bytes(of: leadingSide.other))
  }

  // MARK: Collapsing

  /// Whether a run of equal rows is collapsed, which Show All Lines expands.
  var canExpandRuns: Bool {
    !hiddenRuns.isEmpty
  }

  /// Whether a run of equal rows is expanded, which Collapse Unchanged Lines collapses.
  var canCollapseRuns: Bool {
    hiddenRuns.count < layout.runs.count
  }

  /// Shows every row.
  func expandAllRuns() {
    changeCollapsing { $0.expandAll() }
  }

  /// Shows the rows of the run that hides `row`, if one does.
  func expandRun(hiding row: Int) {
    guard let index = leadingPane?.grid.collapsedRun(hiding: row) else { return }
    let run = hiddenRuns[index]
    changeCollapsing { $0.expand(run) }
  }

  /// Hides every long run of equal rows behind its bar.
  func collapseAllRuns() {
    changeCollapsing { $0.collapseAll() }
  }

  private func changeCollapsing(_ change: (inout HexCollapsing) -> Void) {
    keepingThePlace {
      change(&collapsing)
      showRows()
    }
    delegate?.hexPanesDidChange(self)
  }

  /// Tells the window once, after the drawing that met it, why the bytes of `side` cannot be read.
  func reportFailure(of side: Side, because error: ByteCompareError) {
    guard !hasFailed else { return }
    hasFailed = true
    Task { delegate?.hexPanes(self, cannotReadBytesOf: side, because: error) }
  }
}

extension HexPanes: HexPaneViewDelegate {
  /// Moves the other pane to where `pane` stands now.
  func hexPaneDidScroll(_ pane: HexPaneView) {
    guard !isMoving else { return }
    isMoving = true
    defer { isMoving = false }
    for other in panes.values where other !== pane {
      other.scroll(to: pane.scrollView.contentView.bounds.origin)
    }
  }

  func hexPaneDidResize(_ pane: HexPaneView) {
    fitRows()
  }

  /// Makes the change that `row` belongs to current; the panes stay where they are.
  func hexPane(_ pane: HexPaneView, didClickRow row: Int) {
    guard let change = layout.rows[row].change?.index, change != current else { return }
    setCurrent(change)
    delegate?.hexPanesDidChange(self)
  }

  func hexPane(_ pane: HexPaneView, didAskToExpandRun index: Int) {
    let run = hiddenRuns[index]
    changeCollapsing { $0.expand(run) }
  }
}

extension HexPanes: OverviewBarDelegate {
  /// Makes the change of the mark current; the bar has scrolled there already.
  func overviewBar(_ overviewBar: OverviewBar, didSelectBlock block: Int) {
    selection = nil
    setCurrent(overview.change(ofBlock: block))
    delegate?.hexPanesDidChange(self)
  }
}
