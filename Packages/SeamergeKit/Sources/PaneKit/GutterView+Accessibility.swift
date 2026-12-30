import AppKit

extension GutterView {
  override func isAccessibilityElement() -> Bool {
    true
  }

  override func accessibilityRole() -> NSAccessibility.Role? {
    .group
  }

  /// A view of its own says it is disabled unless told otherwise, and VoiceOver calls it dimmed.
  override func isAccessibilityEnabled() -> Bool {
    true
  }

  override func accessibilityLabel() -> String? {
    String(
      localized: "Change markers", bundle: .module, comment: "VoiceOver: the gutter of a pane.")
  }

  /// One element for each mark beside the visible rows: change markers, warning signs, rings of
  /// ignored differences and marks of removed text, each named with the line it stands at, and a
  /// button for each arrow of a move; in a single column also one for each visible row, which
  /// names its side and its lines.
  ///
  /// An element that would say the same as before is the same one.
  override func accessibilityChildren() -> [Any]? {
    let held = heldElements
    heldElements = makeElements().map { element in
      held.first { $0.saysTheSame(as: element) } ?? element
    }
    return heldElements
  }

  private func makeElements() -> [NSAccessibilityElement] {
    let rows = visibleRows
    var children: [NSAccessibilityElement] = []
    for row in rows {
      let rowRect = rect(ofRow: row)
      for (index, entry) in marks(ofRow: row).enumerated() {
        if case .move = entry.mark { continue }
        children.append(
          element(
            named: Self.name(of: entry.mark), help: entry.help, atRow: row,
            frame: markerSlot(index, in: rowRect)))
      }
    }
    for mark in boundaryMarks {
      if case .move = mark.mark { continue }
      children.append(
        element(
          named: Self.name(of: mark.mark), help: mark.help,
          place: placeDescription(ofBoundary: mark.boundary), frame: mark.slot))
    }
    for arrow in moveArrows {
      children.append(moveElement(ofBlock: arrow.block, atRow: arrow.row, frame: arrow.target))
    }
    if let sides = content.sideLineNumbers {
      for row in rows {
        children.append(rowElement(ofRow: row, sides: sides))
      }
    }
    for index in expandedRuns.indices where rows.contains(expandedRuns[index].rows.lowerBound) {
      children.append(collapseElement(ofRun: index))
    }
    let removals = rows.isEmpty ? [] : removalRows(rows[0]..<rows[rows.count - 1] + 1)
    for row in removals where displayRows.runIndex(containingRow: row) == nil {
      children.append(
        element(
          named: String(
            localized: "Removed text", bundle: .module,
            comment: "VoiceOver: the mark where a side removed text within a line."),
          help: nil, atRow: row, frame: rect(ofRow: row)))
    }
    return children
  }

  /// The element of `row` in a single column, which names its side and its lines: removed, added
  /// or unchanged, beside the columns of line numbers.
  private func rowElement(ofRow row: Int, sides: SideLineNumbers) -> NSAccessibilityElement {
    let element = NSAccessibilityElement()
    element.setAccessibilityRole(.staticText)
    element.setAccessibilityEnabled(true)
    element.setAccessibilityLabel(sides.sideName(ofRow: row))
    element.setAccessibilityValue(sides.placeDescription(ofRow: row))
    element.setAccessibilityParent(self)
    let rowRect = rect(ofRow: row)
    element.setAccessibilityFrameInParentSpace(
      CGRect(
        x: 0, y: rowRect.minY,
        width: bounds.width - CGFloat(markerSlotCount) * Theme.markerSlotWidth,
        height: min(rowRect.height, theme.rowHeight)))
    return element
  }

  /// The button of the arrow of the move at the block at `index`, which goes to the other end:
  /// named with where the lines went or came from, beside the first row of the block or on the
  /// boundary before `row` where the block has none.
  private func moveElement(ofBlock index: Int, atRow row: Int, frame: CGRect)
    -> NSAccessibilityElement
  {
    let block = content.blocks[index]
    let element = GutterButtonElement { [weak self] in
      self?.interaction?.moveArrowWasPressed(ofBlock: index, atRow: row)
    }
    if let move = block.move {
      element.setAccessibilityLabel(MarkHelp.move(move))
    }
    element.setAccessibilityHelp(MarkHelp.followMove)
    element.setAccessibilityValue(
      block.rows.isEmpty ? placeDescription(ofBoundary: row) : placeDescription(ofRow: row))
    element.setAccessibilityParent(self)
    element.setAccessibilityFrameInParentSpace(frame)
    element.setAccessibilityIdentifier("move-\(index)-\(row)")
    return element
  }

  /// The button that collapses the expanded run at `index` again, found beside the run's first
  /// row whether or not the pointer shows its sign.
  private func collapseElement(ofRun index: Int) -> NSAccessibilityElement {
    let run = expandedRuns[index]
    let element = GutterButtonElement { [weak self] in self?.interaction?.askToCollapse(run) }
    element.setAccessibilityHelp(MarkHelp.collapseRun)
    element.setAccessibilityLabel(
      String(
        localized: "Collapse \(run.rows.count) Unchanged Lines", bundle: .module,
        comment: "VoiceOver: the sign beside an expanded run of unchanged lines that hides them."))
    element.setAccessibilityValue(placeDescription(ofRow: run.rows.lowerBound))
    element.setAccessibilityParent(self)
    element.setAccessibilityFrameInParentSpace(collapseSignRect(ofRun: index))
    element.setAccessibilityIdentifier("run-\(run.rows.lowerBound)-\(run.rows.upperBound)")
    return element
  }

  private func element(
    named name: String, help: String?, atRow row: Int, frame: CGRect
  ) -> NSAccessibilityElement {
    element(named: name, help: help, place: placeDescription(ofRow: row), frame: frame)
  }

  private func element(
    named name: String, help: String?, place: String, frame: CGRect
  ) -> NSAccessibilityElement {
    let element = NSAccessibilityElement()
    element.setAccessibilityRole(.image)
    element.setAccessibilityEnabled(true)
    element.setAccessibilityLabel(name)
    element.setAccessibilityHelp(help)
    element.setAccessibilityValue(place)
    element.setAccessibilityParent(self)
    element.setAccessibilityFrameInParentSpace(frame)
    return element
  }

  /// Where `row` is, in words: its line, or for a filler row the line it follows; in a single
  /// column its lines in both files.
  private func placeDescription(ofRow row: Int) -> String {
    if let sides = content.sideLineNumbers {
      return sides.placeDescription(ofRow: row)
    }
    if let line = content.lineNumbers[...row].last(where: { $0 >= 0 }) {
      let number = Int(line) + 1
      return content.lineNumbers[row] >= 0
        ? String(
          localized: "Line \(number)", bundle: .module, comment: "VoiceOver: where a mark is.")
        : String(
          localized: "After line \(number)", bundle: .module,
          comment: "VoiceOver: where a mark beside a filler row is.")
    }
    return String(
      localized: "Before the first line", bundle: .module,
      comment: "VoiceOver: where a mark beside filler rows at the start is.")
  }

  /// Where the boundary before `row` is, in words: after the line above it, or before the first
  /// line.
  private func placeDescription(ofBoundary row: Int) -> String {
    guard
      let line = content.lineNumbers[..<min(row, content.lineNumbers.count)].last(where: {
        $0 >= 0
      })
    else {
      return String(
        localized: "Before the first line", bundle: .module,
        comment: "VoiceOver: where a mark beside filler rows at the start is.")
    }
    return String(
      localized: "After line \(Int(line) + 1)", bundle: .module,
      comment: "VoiceOver: where a mark beside a filler row is.")
  }

  /// What VoiceOver calls `mark`.
  private static func name(of mark: GutterMark) -> String {
    switch mark {
    case .marker(let marker, _): marker.accessibilityName
    case .move(let move, _, _): MarkHelp.move(move)
    case .conflict(let conflict): name(of: conflict)
    case .ignoredDifference:
      String(
        localized: "Ignored difference", bundle: .module,
        comment: "VoiceOver: a line that differs only in what the comparison ignores.")
    }
  }

  private static func name(of conflict: ConflictMarker) -> String {
    switch conflict {
    case .open:
      String(
        localized: "Open conflict", bundle: .module,
        comment: "VoiceOver: a conflict that still needs a decision.")
    case .resolved:
      String(
        localized: "Resolved conflict", bundle: .module,
        comment: "VoiceOver: a conflict that has been decided.")
    }
  }
}

extension NSAccessibilityElement {
  /// Whether VoiceOver would hear of `other` what it hears of the element, at the same place, and a
  /// press would do the same.
  fileprivate func saysTheSame(as other: NSAccessibilityElement) -> Bool {
    accessibilityRole() == other.accessibilityRole()
      && accessibilityLabel() == other.accessibilityLabel()
      && accessibilityValue() as? String == other.accessibilityValue() as? String
      && accessibilityHelp() == other.accessibilityHelp()
      && accessibilityIdentifier() == other.accessibilityIdentifier()
      && accessibilityFrameInParentSpace() == other.accessibilityFrameInParentSpace()
  }
}

/// The element that VoiceOver finds for a sign in the gutter that does something when pressed:
/// the sign that collapses an expanded run, or the arrow of a move.
private final class GutterButtonElement: NSAccessibilityElement {
  private let press: @MainActor @Sendable () -> Void

  init(press: @escaping @MainActor @Sendable () -> Void) {
    self.press = press
    super.init()
    setAccessibilityRole(.button)
    setAccessibilityEnabled(true)
  }

  override func accessibilityPerformPress() -> Bool {
    let press = press
    // VoiceOver presses elements on the main thread.
    MainActor.assumeIsolated { press() }
    return true
  }
}
