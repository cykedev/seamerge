import Foundation

/// How the text that another app wrote to the file of a result goes into the result.
public struct FileTextPlan: Sendable {
  /// The plan that makes the text the result, as a single undo step; empty if the file holds the
  /// lines of the result, or if the merge has no blocks that could take any.
  public let plan: EditPlan

  /// The number of places where the lines of the file differ from those of the result.
  public let changeCount: Int
}

extension ResultDocument {
  /// The plan that makes `fileText`, which another app wrote to the file of the result, the
  /// result.
  ///
  /// The texts are compared line by line, and only what differs is replaced, attributed to the
  /// segments as ``plan(for:)`` attributes typing: a segment whose lines are all the same keeps
  /// its state and its decision. Lines that differ only in how they end are the same, since the
  /// ``ResultFormat`` decides how the result ends them.
  ///
  /// Where lines of several blocks changed together, an unchanged block takes the new ones,
  /// rather than the first of the blocks: a decision replaces the text of its block, and must not
  /// take lines of others with it.
  ///
  /// Every open conflict is resolved, for the file holds what the other app made of it. It takes
  /// nothing, and the lines that the file has in its place belong to a block beside it, since
  /// nothing tells which of them are the conflict's own. Only in a merge of nothing but conflicts
  /// do they fall to one.
  ///
  /// - Parameters:
  ///   - fileText: The text of the file.
  ///   - text: The result text, as long as the segments together.
  /// - Throws: The error of the comparison.
  public func planTakingOver(
    _ fileText: String, replacing text: String
  ) throws(MergeModelError) -> FileTextPlan {
    guard !segments.isEmpty else { return FileTextPlan(plan: .empty, changeCount: 0) }
    let resolving = planResolvingOpenConflicts(with: [])
    let (resolvedText, previews) = Self.carryOut(resolving, in: text)
    var document = self
    document.apply(resolving, replacedTexts: previews)

    let changes = try TextChange.changes(from: resolvedText, to: fileText)
    // As the result was: the lines of a change must not decide where those of another one go.
    let onlyConflictsHaveText = document.segments.indices.allSatisfy { index in
      document.segments[index].length == 0 || session.blocks[index].kind == .conflict
    }
    var tableChanges = resolving.tableChanges
    // From the last change to the first, so that each leaves the ranges of those still to come
    // as they were.
    for change in changes.reversed() {
      let receiver = document.segmentTakingLines(
        in: change.range, whereOnlyConflictsHaveText: onlyConflictsHaveText)
      let plan = document.plan(for: change.replacement, givingTextTo: receiver)
      document.apply(plan, replacedTexts: [change.replacedText])
      tableChanges += plan.tableChanges
    }
    let replacements = TextChange.joined(changes, in: resolvedText).reversed().map(\.replacement)
    return FileTextPlan(
      plan: EditPlan(
        replacements: resolving.replacements + replacements, tableChanges: tableChanges,
        isTyping: false),
      changeCount: changes.count)
  }

  /// The segment that takes the lines put in place of `range`, or `nil` if typing decides, as it
  /// does within one block.
  ///
  /// Of several segments with text in the range, it is the first of an unchanged block, or else
  /// of a block that is no conflict. Where only a conflict would take the lines, of an insertion
  /// or where no other block has text, as after the file was empty, a segment beside it does; a
  /// line changed in a decided conflict otherwise stays with it.
  private func segmentTakingLines(
    in range: Range<Int>, whereOnlyConflictsHaveText onlyConflictsHaveText: Bool
  ) -> Int? {
    func preferred(_ indices: [Int]) -> Int? {
      indices.first { session.blocks[$0].kind == .unchanged }
        ?? indices.first { session.blocks[$0].kind != .conflict }
    }
    let starts = segmentStarts()
    if range.isEmpty {
      let typed = insertionPoint(at: range.lowerBound, starts: starts)?.segment
      guard let typed, session.blocks[typed].kind == .conflict else { return nil }
    } else {
      let withText = segments.indices.filter {
        (starts[$0]..<starts[$0 + 1]).overlaps(range)
      }
      if let segment = preferred(withText) { return segment }
      guard onlyConflictsHaveText else { return nil }
    }
    return preferred(
      segments.indices.filter {
        starts[$0] <= range.upperBound && starts[$0 + 1] >= range.lowerBound
      })
  }

  /// `text` after `plan`, whose replacements go from the last to the first, and the text that
  /// each of them replaces.
  private static func carryOut(
    _ plan: EditPlan, in text: String
  ) -> (text: String, replacedTexts: [String]) {
    var result = ""
    var replacedTexts: [String] = []
    var end = text.startIndex
    var endOffset = 0
    for replacement in plan.replacements.reversed() {
      let lower = text.utf16.index(end, offsetBy: replacement.range.lowerBound - endOffset)
      let upper = text.utf16.index(lower, offsetBy: replacement.range.count)
      result += text[end..<lower]
      result += replacement.text
      replacedTexts.append(String(text[lower..<upper]))
      (end, endOffset) = (upper, replacement.range.upperBound)
    }
    result += text[end...]
    return (result, replacedTexts.reversed())
  }
}

/// A place where whole lines of a text differ from those of another one.
private struct TextChange {
  /// The lines in the first text, in UTF-16 code units.
  var range: Range<Int>

  /// Where the lines lie in the first text.
  var indices: Range<String.Index>

  /// The lines of the first text.
  var replacedText: String

  /// The lines of the second text in their place.
  var text: String

  /// The replacement that makes the change in the first text.
  var replacement: TextReplacement { TextReplacement(range: range, text: text) }

  /// The changes that make the lines of `new` of `old`, in text order.
  static func changes(
    from old: String, to new: String
  ) throws(MergeModelError) -> [TextChange] {
    // Each change begins and ends at the start of a line, and so of a character.
    var oldEnd = (byte: 0, index: old.startIndex, utf16: 0)
    var newEnd = (byte: 0, index: new.startIndex)
    return try EngineAdapter.changes(from: Data(old.utf8), to: Data(new.utf8)).map { change in
      let oldLower = old.utf8.index(oldEnd.index, offsetBy: change.old.lowerBound - oldEnd.byte)
      let oldUpper = old.utf8.index(oldLower, offsetBy: change.old.count)
      let newLower = new.utf8.index(newEnd.index, offsetBy: change.new.lowerBound - newEnd.byte)
      let newUpper = new.utf8.index(newLower, offsetBy: change.new.count)
      let start = oldEnd.utf16 + old.utf16.distance(from: oldEnd.index, to: oldLower)
      let replacedText = String(old[oldLower..<oldUpper])
      let range = start..<start + replacedText.utf16.count
      oldEnd = (change.old.upperBound, oldUpper, range.upperBound)
      newEnd = (change.new.upperBound, newUpper)
      return TextChange(
        range: range, indices: oldLower..<oldUpper, replacedText: replacedText,
        text: String(new[newLower..<newUpper]))
    }
  }

  /// `changes` of `text`, with neighbors joined over the lines between them if they are more than
  /// ``mostReplacements``.
  static func joined(_ changes: [TextChange], in text: String) -> [TextChange] {
    let size = (changes.count + mostReplacements - 1) / mostReplacements
    guard size > 1 else { return changes }
    return stride(from: 0, to: changes.count, by: size).map { start in
      let group = changes[start..<min(start + size, changes.count)]
      return group.dropFirst().reduce(into: changes[start]) { joined, next in
        let between = text[joined.indices.upperBound..<next.indices.lowerBound]
        joined.replacedText += between + next.replacedText
        joined.text += between + next.text
        joined.range = joined.range.lowerBound..<next.range.upperBound
        joined.indices = joined.indices.lowerBound..<next.indices.upperBound
      }
    }
  }

  /// The most replacements that a plan makes of the changes.
  ///
  /// The result pane lays its text out anew for each of them, which for thousands of lines
  /// scattered over a long file would hold up the window for seconds.
  private static let mostReplacements = 500
}
