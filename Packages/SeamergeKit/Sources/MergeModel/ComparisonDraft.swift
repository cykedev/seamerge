import Foundation
public import TextBasics

/// A comparison of two files whose text the user is changing: the text of both sides as it stands
/// after each edit, and the row grid that keeps up with it.
///
/// A draft begins with a ``Session`` and takes edits of either side. An edit changes only the rows
/// it needs, and none above it: the lines it left alone stay next to the lines they were next to,
/// even where the files would line up otherwise by now. Every edit returns what the panes have to
/// change, and the step that takes it back.
///
/// The bytes of every line that no edit touched stay as they are, and so do the encoding and the
/// byte order mark of the file. A new line ends as its neighbor does.
public struct ComparisonDraft: Sendable {
  /// The text of the file of each side.
  private(set) var texts: Session.Inputs<DraftText>

  /// The blocks on the row grid.
  private(set) var grid: DraftGrid

  /// Begins with the files and the blocks of `session`.
  ///
  /// - Precondition: The session is a comparison of two files.
  public init(_ session: Session) {
    precondition(session.kind == .diff, "Only a comparison of two files has text to edit")
    let files = session.files
    let mode = session.options.mode
    texts = Session.Inputs(
      a: DraftText(files.a, comparedWith: files.b, mode: mode),
      b: DraftText(files.b, comparedWith: files.a, mode: mode))
    grid = DraftGrid(blocks: session.blocks, moves: session.moves)
  }

  /// The blocks in input order; their ``Block/id`` is their position.
  ///
  /// They cover the lines of both files as those of a session do, and lie on the grid as its
  /// blocks do on a ``RowLayout``: a side shows its lines first and free rows after them.
  public var blocks: [Block] { grid.rows.blocks }

  /// The runs of lines that moved, as the session found them, without those that an edit touched.
  public var moves: [Move] { grid.moves }

  /// The number of rows.
  public var rowCount: Int { grid.rows.rowCount }

  /// The rows of a block.
  ///
  /// - Precondition: `block` is one of ``blocks``.
  public func rows(of block: Block) -> Range<Int> {
    grid.rows.rows(of: block)
  }

  /// The number of lines of the file of `side`.
  ///
  /// A line break typed at the end of a file that ends without one makes a last line without a
  /// byte, which counts here until the user edits anything else.
  public func lineCount(on side: Side) -> Int {
    texts[side].lineCount
  }

  /// The line of the file of `side` that a row shows, or `nil` for a free row.
  ///
  /// - Precondition: `row` lies within `0..<rowCount`.
  public func line(atRow row: Int, on side: Side) -> Int? {
    grid.rows.line(atRow: row, in: side.role)
  }

  /// The text of a line as a row shows it, like ``DisplayText``, and the line ending after it.
  ///
  /// - Precondition: `line` lies within `0..<lineCount(on: side)`.
  public func shownLine(_ line: Int, on side: Side) -> (text: String, lineEnding: LineEnding?) {
    let lines = texts[side].lines
    let content = lines.contentByteRange(ofLine: line)
    let text = lines.utf8.withUnsafeBytes { bytes in
      var shown: [UInt8] = []
      DisplayText.appendShowingLineBreaks(bytes[content], to: &shown)
      return String(decoding: shown, as: UTF8.self)
    }
    let lineEnding = LineBreakRule.lineEndings(breaksAtLoneCR: true).lineBreak(
      endingAt: lines.lineStarts[line + 1], notBefore: content.upperBound, in: lines.utf8
    )?.lineEnding
    return (text, lineEnding)
  }

  /// The file of `side` with its text as it stands, to save it or to compare it anew.
  ///
  /// If the encoding of the file cannot represent a character of the text, the file is in UTF-8
  /// without a byte order mark; it is in its own encoding again once the character is gone.
  /// Encoding takes time in proportion to the size of the file.
  public func file(on side: Side) -> SourceFile {
    texts[side].file()
  }

  /// Makes `changes` in the text of `side`, each of which refers to the text before and after all
  /// of them, with the insertion point at `place` afterwards, and returns the rows that changed;
  /// the file is in `form` from then on.
  mutating func carryOut(
    _ changes: [ByteReplacement], on side: Side, movingInsertionPointTo place: DraftText.Place,
    form: DraftText.Form
  ) -> PaneChanges {
    let replacements = texts[side].replacements(making: changes, movingInsertionPointTo: place)
    switch side {
    case .a: texts.a.form = form
    case .b: texts.b.form = form
    }
    let previous = grid.rows
    let reached = replaceLines(replacements, on: side)
    return PaneChanges(
      from: previous, to: grid.rows,
      of: Session.Inputs(a: side == .a ? replacements : [], b: side == .b ? replacements : []),
      in: reached)
  }

  /// Replaces lines in the text of `side` and on the grid.
  private mutating func replaceLines(
    _ replacements: [LineReplacement], on side: Side
  ) -> ReachedRows {
    switch side {
    case .a: texts.a.countLineEndings(of: replacements)
    case .b: texts.b.countLineEndings(of: replacements)
    }
    var reached = ReachedRows(in: grid.rows)
    // From the last to the first, so that each leaves the lines of those still to come as they
    // were.
    for replacement in replacements.reversed() {
      switch side {
      case .a: texts.a.replaceLines(replacement.oldLines, with: replacement.new)
      case .b: texts.b.replaceLines(replacement.oldLines, with: replacement.new)
      }
      reached.add(
        grid.replaceLines(replacement.oldLines, with: replacement.new.lineCount, on: side))
    }
    return reached
  }
}
