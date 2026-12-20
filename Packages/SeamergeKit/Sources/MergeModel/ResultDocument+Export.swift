import TextBasics

extension ResultDocument {
  /// The content of the merged file: the result text with conflict markers in place of the
  /// preview of every open conflict.
  ///
  /// The markers follow the `diff3` style of Git, with the own side first, or without a base,
  /// its `merge` style, which leaves out the base section:
  ///
  /// ```
  /// <<<<<<< (label of B)
  /// (lines of B)
  /// ||||||| (label of the base)
  /// (lines of the base)
  /// =======
  /// (lines of A)
  /// >>>>>>> (label of A)
  /// ```
  ///
  /// Each marker starts a line, and each marker and each side ends with a line ending. Markers
  /// are seven characters long, unless a line of a side would count as one of them. Without
  /// hand edits, the content has the same bytes as the engine's merged text. `ConflictFile`
  /// reads the sides back from the content.
  ///
  /// - Parameter text: The result text, as long as the segments together.
  public func exportText(of text: String, labels: ConflictLabels) -> String {
    var content = ""
    for (index, segmentText) in split(text).enumerated() {
      if segments[index].state == .open {
        // Hand edits may have removed the line ending before the preview; a marker is only
        // recognized at the start of a line.
        if !content.isEmpty && !SegmentTexts.endsWithLineEnding(content) {
          content += texts.lineEnding
        }
        content += conflictMarkers(around: session.blocks[index], labels: labels)
      } else {
        content += segmentText
      }
    }
    return content
  }

  /// The sides of a conflict between conflict markers, the base only if the merge has one.
  ///
  /// The markers are as long as it takes for no line of the sides to count as one of them:
  /// seven characters, as Git writes them, or more where a side holds such a line, so that the
  /// file reads back as the same sides.
  private func conflictMarkers(around block: Block, labels: ConflictLabels) -> String {
    let lineEnding = texts.lineEnding
    let hasBase = session.inputs.base != nil
    let (a, base, b) = (
      texts.text(of: .a, in: block), texts.text(of: .base, in: block), texts.text(of: .b, in: block)
    )
    let length = ConflictMarkup.markerLength(avoidingLinesOf: hasBase ? [a, base, b] : [a, b])
    let marker = { (character: Character) in String(repeating: character, count: length) }
    let baseSection = hasBase ? ["\(marker("|")) \(labels.base)\(lineEnding)", base] : []
    return texts.joined(
      ["\(marker("<")) \(labels.b)\(lineEnding)", b] + baseSection + [
        "\(marker("="))\(lineEnding)", a, "\(marker(">")) \(labels.a)\(lineEnding)",
      ],
      followedByText: false)
  }
}
