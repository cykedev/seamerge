import AppKit

extension PaneTextView {
  /// Whether `row` stands for no line of the file: a filler row, or the row of a collapsed run
  /// that stands for lines the pane does not have, as the placeholder of a gap in a patch.
  ///
  /// Copying and searching leave such rows out, and VoiceOver hears no text in them.
  func standsForNoLine(row: Int) -> Bool {
    if content.isFiller(row: row) { return true }
    guard let index = displayRows.runIndex(containingRow: row) else { return false }
    return !displayRows.runs[index].expands
  }

  /// The text of the rows of runs that stand for lines the pane does not have, without their
  /// line feeds, in order.
  private var missingLineRanges: [Range<Int>] {
    displayRows.runs.filter { !$0.expands }.flatMap { run in
      run.rows.compactMap { row -> Range<Int>? in
        guard row < grid.rowCount else { return nil }
        let line = grid.offsets(ofRow: row)
        let endsWithLineFeed =
          !line.isEmpty && (string as NSString).character(at: line.upperBound - 1) == 0x0A
        return line.lowerBound..<line.upperBound - (endsWithLineFeed ? 1 : 0)
      }
    }
  }

  /// The parts of `span` of the text that lie in rows that stand for lines the pane does not
  /// have, relative to the start of `span`.
  private func missingParts(of span: Range<Int>) -> [NSRange] {
    missingLineRanges.filter { $0.overlaps(span) }.map { range in
      let part = range.clamped(to: span)
      return NSRange(location: part.lowerBound - span.lowerBound, length: part.count)
    }
  }

  /// What VoiceOver reads for `range`: “No line here” within a filler row, the text otherwise.
  ///
  /// A filler row stands empty where only another side has lines; read as such, it does not
  /// sound like an empty line of the file. The offsets stay those of the text.
  override func accessibilityString(for range: NSRange) -> String? {
    fillerRowName(for: range) ?? super.accessibilityString(for: range)
  }

  /// What VoiceOver reads for `range` with its attributes, as ``accessibilityString(for:)``
  /// says.
  override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
    fillerRowName(for: range).map { NSAttributedString(string: $0) }
      ?? super.accessibilityAttributedString(for: range)
  }

  /// “No line here” if `range` lies within a single filler row, its line feed included.
  private func fillerRowName(for range: NSRange) -> String? {
    guard range.location != NSNotFound else { return nil }
    let row = grid.row(containingOffset: range.location)
    guard content.lineNumbers.indices.contains(row), content.isFiller(row: row),
      NSMaxRange(range) <= grid.offsets(ofRow: row).upperBound
    else { return nil }
    return String(
      localized: "No line here", bundle: .module,
      comment: "VoiceOver: a filler row, which stands where only another side has lines.")
  }

  /// The text for VoiceOver, with the characters of rows that stand for lines the pane does not
  /// have turned into spaces, so that every offset stays where it is; their bars name those
  /// lines.
  override func accessibilityValue() -> String? {
    // Most panes have no such rows; they answer without a copy of the whole text.
    guard displayRows.runs.contains(where: { !$0.expands }) else {
      return super.accessibilityValue()
    }
    let masked = NSMutableString(string: string)
    for part in missingParts(of: 0..<masked.length) {
      masked.replaceCharacters(in: part, with: String(repeating: " ", count: part.length))
    }
    return masked as String
  }
}
