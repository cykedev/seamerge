import Foundation
import TextBasics

/// Where a line of the result comes from: the inputs whose text holds it, or nobody for a line
/// typed by hand.
public struct LineOrigin: Sendable, Hashable {
  /// The line, its line break included, as a UTF-16 range of the result text.
  public let range: Range<Int>

  /// The inputs whose text holds the line, as their toggle has them, in the order base, A, B;
  /// empty for a line typed by hand.
  public let roles: [Role]
}

extension ResultDocument {
  /// Where each line of `text`, the result text, comes from, for the segments whose lines come
  /// from more than one place: segments edited by hand, and segments that take the texts of
  /// several toggles, such as A then B.
  ///
  /// A line comes from the toggle whose text has it where it stands, compared line by line with
  /// the texts of the segment's toggles in their order, of each only the lines the segment
  /// takes; a line that they do not have was typed by hand. The origins follow from the text
  /// alone, so a line typed back word for word as its source has it comes from the source
  /// again. An edited conflict without sources is compared with A's lines then B's, where
  /// resolving it by hand starts; any other segment with the texts of its sources, which have no
  /// lines if it takes nothing.
  ///
  /// - Parameter text: The result text, as long as the segments together.
  /// - Returns: The origins in the order of the lines; segments with lines from a single place
  ///   have none.
  public func lineOrigins(of text: String) -> [LineOrigin] {
    var origins: [LineOrigin] = []
    var start = 0
    for (index, segmentText) in split(text).enumerated() {
      defer { start += segments[index].length }
      let toggles = sourceToggles(ofSegment: index)
      guard segments[index].state == .edited || toggles.count > 1 else { continue }
      let reference = toggles.flatMap { toggle in
        let text = texts.text(
          of: toggle, taking: segments[index].takenLines[toggle.roles[0]],
          in: session.blocks[index])
        return Self.lines(of: text[...]).map { (text: $0.text, roles: toggle.roles) }
      }
      for (line, roles) in Self.origins(of: Self.lines(of: segmentText), in: reference) {
        origins.append(
          LineOrigin(
            range: start + line.range.lowerBound..<start + line.range.upperBound, roles: roles))
      }
    }
    return origins
  }

  /// The toggles whose texts the segment at `index` takes or started from, in order: those its
  /// sources switch on, or, for an edited conflict without sources, A's and B's.
  private func sourceToggles(ofSegment index: Int) -> [Toggle] {
    let block = session.blocks[index]
    let toggles = texts.toggles(in: block)
    let segment = segments[index]
    if segment.sources.isEmpty && segment.state == .edited && block.kind == .conflict {
      return [Role.a, .b].map { SegmentTexts.toggle(for: $0, among: toggles) }
    }
    return SegmentTexts.toggles(switchedOnBy: segment.sources, among: toggles)
  }

  /// A line of a text: its characters without the line break, and its UTF-16 range within the
  /// text with the break.
  private struct Line {
    let text: Substring
    let range: Range<Int>
  }

  /// The lines of `text`, split where the text system breaks lines: at CR, LF, CRLF, NEL,
  /// U+2028 and U+2029; a text that ends with a break has no line after it.
  private static func lines(of text: Substring) -> [Line] {
    // Unit by unit: finding the characters of a long text takes many times as long.
    let units = text.utf16
    var lines: [Line] = []
    var lineStart = units.startIndex
    var offset = 0
    var lineOffset = 0
    var index = units.startIndex
    while index < units.endIndex {
      let unit = units[index]
      var next = units.index(after: index)
      offset += 1
      if LineBreakRule.isParagraphBreak(utf16: unit) {
        if unit == UInt16(ASCII.carriageReturn), next < units.endIndex,
          units[next] == UInt16(ASCII.lineFeed)
        {
          next = units.index(after: next)
          offset += 1
        }
        lines.append(Line(text: text[lineStart..<index], range: lineOffset..<offset))
        lineStart = next
        lineOffset = offset
      }
      index = next
    }
    if lineStart < units.endIndex {
      lines.append(Line(text: text[lineStart...], range: lineOffset..<offset))
    }
    return lines
  }

  /// Each of `lines` with the roles of the line of `reference` that the comparison of both pairs
  /// it with, or no roles if it pairs it with none.
  ///
  /// Lines at the start and the end that both have in common are paired first, so that a small
  /// edit in a long segment costs little.
  private static func origins(
    of lines: [Line], in reference: [(text: Substring, roles: [Role])]
  ) -> [(Line, [Role])] {
    var prefix = 0
    while prefix < lines.count && prefix < reference.count
      && lines[prefix].text == reference[prefix].text
    {
      prefix += 1
    }
    var suffix = 0
    while suffix < lines.count - prefix && suffix < reference.count - prefix
      && lines[lines.count - 1 - suffix].text == reference[reference.count - 1 - suffix].text
    {
      suffix += 1
    }
    let pairs = pairs(
      of: lines[prefix..<lines.count - suffix].map(\.text),
      with: reference[prefix..<reference.count - suffix].map(\.text))
    return lines.enumerated().map { index, line in
      if index < prefix { return (line, reference[index].roles) }
      if index >= lines.count - suffix {
        return (line, reference[index - lines.count + reference.count].roles)
      }
      return (line, pairs[index - prefix].map { reference[prefix + $0].roles } ?? [])
    }
  }

  /// For each of `lines` the index of the line of `reference` that the comparison of both pairs
  /// it with, or `nil` if it pairs it with none.
  ///
  /// The engine compares the lines, since its work stays within bounds however much they differ,
  /// as after another app indented every line; up to ten thousand lines, it pairs as many as
  /// possible. It gets only the lines that both sides have, as no other can pair up, each as a
  /// number, so that the lines are the ones that the text system breaks and are the same if their
  /// characters are.
  private static func pairs(of lines: [Substring], with reference: [Substring]) -> [Int?] {
    var pairs = [Int?](repeating: nil, count: lines.count)
    let numbers = Dictionary(zip(reference, reference.indices), uniquingKeysWith: { $1 })
    let shared = lines.indices.compactMap { index in
      numbers[lines[index]].map { (index: index, number: $0) }
    }
    guard !shared.isEmpty else { return pairs }
    let sharedNumbers = Set(shared.map(\.number))
    let sharedReference = reference.indices.compactMap { index in
      numbers[reference[index]].flatMap { number in
        sharedNumbers.contains(number) ? (index: index, number: number) : nil
      }
    }
    func text(_ numbers: [Int]) -> Data {
      Data(numbers.map { "\($0)\n" }.joined().utf8)
    }
    do {
      let runs = try EngineAdapter.equalLines(
        text(sharedReference.map(\.number)), text(shared.map(\.number)), mode: .exact)
      for run in runs {
        for (first, second) in zip(run.first, run.second) {
          pairs[shared[second].index] = sharedReference[first].index
        }
      }
    } catch {
      // Without memory for the comparison, the lines count as typed by hand: only their tint
      // depends on it.
    }
    return pairs
  }
}
