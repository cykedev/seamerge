import MergeModel
import PaneKit
import TextBasics

/// The text of a merge result in the two forms it takes: as the file has it, with its own line
/// breaks, and as the result pane shows it, with a line feed for every line break and without the
/// line break that ends the text.
///
/// The document of the result counts offsets in the file's form, the pane in its own; this is the
/// one place that translates between them. Every change of the result passes through
/// `carryOut(_:)`, which changes the file's form and returns the edit that makes the same change
/// in the pane, so that both forms stay in step.
///
/// Offsets are UTF-16 offsets. A CRLF pair takes two units in the file and one in the pane; every
/// other line break, CR, LF, NEL, U+2028 or U+2029, takes one unit in both.
struct ResultText: Equatable {
  /// The text as the file has it.
  var string: String { units.map { String(decoding: $0, as: UTF16.self) } ?? storedString }

  /// The text while ``units`` does not hold it.
  private var storedString: String

  /// The code units of the text while many replacements change it, else `nil`.
  ///
  /// Every change of a string goes through all of it; one of an array only moves what follows.
  private var units: [UInt16]?

  /// The length of ``string`` in UTF-16 code units.
  private(set) var length: Int

  /// The offset of the carriage return of each CRLF pair in ``string``, in ascending order.
  private var pairs: [Int]

  /// The text `string`, as the file has it.
  init(_ string: String) {
    storedString = string
    let units = Array(string.utf16)
    length = units.count
    pairs = units.indices.dropLast().filter {
      units[$0] == Self.carriageReturn && units[$0 + 1] == Self.lineFeed
    }
  }

  /// The length of the text as the pane shows it.
  var paneLength: Int {
    length - pairs.count - (endsWithLineBreak ? 1 : 0)
  }

  /// Whether the text ends with a line break, which the pane does not show.
  private var endsWithLineBreak: Bool {
    Self.isLineBreak(units.map(\.last) ?? storedString.utf16.last)
  }

  /// The offset in the pane's form of `offset` of the file's form.
  ///
  /// The line break that ends the text, and the end after it, lie at the end of the pane's text.
  ///
  /// - Precondition: `offset` lies within the text and not between the units of a CRLF pair.
  func paneOffset(ofFileOffset offset: Int) -> Int {
    min(offset - pairs.partitioningIndex { $0 >= offset }, paneLength)
  }

  /// The offset in the file's form of `offset` of the pane's form.
  ///
  /// The end of the pane's text lies before the line break that ends the text.
  ///
  /// - Precondition: `offset` lies within the pane's text.
  func fileOffset(ofPaneOffset offset: Int) -> Int {
    // The line feed of the pair at `index` lies at `pairs[index] - index` in the pane.
    offset + pairs.indices.partitioningIndex { pairs[$0] - $0 >= offset }
  }

  /// The replacement of the file's form that makes `edit` of the pane's form, which the user is
  /// about to make.
  ///
  /// Each line break of the edit's text becomes the line break of the line the edit starts in,
  /// or of the line before it where that one has none, as the pane takes it for the lines it
  /// breaks; without either, a line feed.
  ///
  /// - Precondition: The edit's range lies within the pane's text, and its text has line feeds
  ///   for line breaks.
  func replacement(for edit: PaneEdit) -> TextReplacement {
    let start = fileOffset(ofPaneOffset: edit.range.lowerBound)
    let range = start..<fileOffset(ofPaneOffset: edit.range.upperBound)
    guard edit.text.utf16.contains(Self.lineFeed) else {
      return TextReplacement(range: range, text: edit.text)
    }
    let lineBreak =
      units.map { Self.lineBreak(endingTheLineAt: start, in: $0) }
      ?? Self.lineBreak(endingTheLineAt: start, in: storedString.utf16)
    return TextReplacement(
      range: range, text: edit.text.replacing("\n", with: lineBreak))
  }

  /// Carries out `replacement` of the file's form and returns the edit that makes the same
  /// change in the pane's form, with the text that the replacement replaced in the file.
  ///
  /// - Precondition: The replacement's range lies within the text and does not start or end
  ///   between the units of a CRLF pair.
  mutating func carryOut(_ replacement: TextReplacement) -> (edit: PaneEdit, replacedText: String) {
    precondition(
      replacement.range.lowerBound >= 0 && replacement.range.upperBound <= length,
      "The replaced range \(replacement.range) is outside the text of length \(length)")
    if var units {
      // The only copy, so that the array changes in place.
      self.units = nil
      let replacedText = String(decoding: units[replacement.range], as: UTF16.self)
      let change = change(for: replacement) { units[$0] }
      units.replaceSubrange(change.range, with: change.text)
      self.units = units
      return (change.edit, replacedText)
    }
    let utf16 = storedString.utf16
    let change = change(for: replacement) { offset in
      utf16[utf16.index(utf16.startIndex, offsetBy: offset)]
    }
    let replaced =
      index(
        atOffset: replacement.range.lowerBound)..<index(
        atOffset: replacement.range.upperBound)
    // Scalars, not characters: a range may end between the parts of a character.
    let replacedText = String(storedString.unicodeScalars[replaced])
    storedString.unicodeScalars.replaceSubrange(
      index(atOffset: change.range.lowerBound)..<index(atOffset: change.range.upperBound),
      with: String(decoding: change.text, as: UTF16.self).unicodeScalars)
    return (change.edit, replacedText)
  }

  /// Carries out `replacements` of the file's form in order, each in the text that those before
  /// it left, and returns the edits that make the same changes in the pane's form, with the text
  /// that each replacement replaced in the file.
  ///
  /// - Precondition: Each replacement is one that `carryOut(_:)` takes on its own.
  mutating func carryOut(
    _ replacements: [TextReplacement]
  ) -> (edits: [PaneEdit], replacedTexts: [String]) {
    let isOneOfMany = units != nil
    if replacements.count > 1 {
      beginReplacements()
    }
    var edits: [PaneEdit] = []
    var replacedTexts: [String] = []
    for replacement in replacements {
      let (edit, replacedText) = carryOut(replacement)
      edits.append(edit)
      replacedTexts.append(replacedText)
    }
    if !isOneOfMany {
      endReplacements()
    }
    return (edits, replacedTexts)
  }

  /// Makes ready for many replacements, as when a command decides every conflict or the search
  /// replaces every match, until ``endReplacements()``.
  mutating func beginReplacements() {
    guard units == nil else { return }
    units = Array(storedString.utf16)
  }

  /// Ends what ``beginReplacements()`` began; two texts compare equal only after it.
  mutating func endReplacements() {
    guard units != nil else { return }
    storedString = string
    units = nil
  }

  /// The edit of the pane's text for `replacement`, and the range of the file's text to replace
  /// with the units `text` for it; ``length`` and ``pairs`` already count the text after it.
  ///
  /// - Parameter unitAt: Gives the unit at an offset of the file's text before the replacement.
  private mutating func change(
    for replacement: TextReplacement, unitAt: (Int) -> UInt16
  ) -> (edit: PaneEdit, range: Range<Int>, text: [UInt16]) {
    let count = length
    func unit(_ offset: Int) -> UInt16? {
      offset >= 0 && offset < count ? unitAt(offset) : nil
    }
    var lower = replacement.range.lowerBound
    var upper = replacement.range.upperBound
    var text = Array(replacement.text.utf16)
    // A carriage return and a line feed that the replacement splits apart or brings together
    // change from one line break to two or back; the edit of the pane covers the pair whole.
    let before = unit(lower - 1)
    let firstAfter = text.first ?? unit(upper)
    if before == Self.carriageReturn
      && (firstAfter == Self.lineFeed || unit(lower) == Self.lineFeed)
    {
      lower -= 1
      text.insert(Self.carriageReturn, at: 0)
    }
    let after = unit(upper)
    let lastBefore = text.last ?? unit(lower - 1)
    if after == Self.lineFeed
      && (lastBefore == Self.carriageReturn
        || upper > lower && unit(upper - 1) == Self.carriageReturn)
    {
      upper += 1
      text.append(Self.lineFeed)
    }

    let oldVisibleLength = length - pairs.count
    let oldPaneLength = oldVisibleLength - (Self.isLineBreak(unit(count - 1)) ? 1 : 0)
    let newLastUnit = upper < count ? unit(count - 1) : text.last ?? unit(lower - 1)
    let visibleLower = lower - pairs.partitioningIndex { $0 >= lower }
    let visibleUpper = upper - pairs.partitioningIndex { $0 >= upper }
    let visibleText = Self.visibleForm(of: text)

    let delta = text.count - (upper - lower)
    let firstAffected = pairs.partitioningIndex { $0 >= lower }
    let firstAfterwards = pairs.partitioningIndex { $0 >= upper }
    let newPairs = text.indices.dropLast().filter {
      text[$0] == Self.carriageReturn && text[$0 + 1] == Self.lineFeed
    }.map { lower + $0 }
    pairs.replaceSubrange(
      firstAffected..<pairs.count,
      with: newPairs + pairs[firstAfterwards...].map { $0 + delta })
    length += delta

    let edit = Self.paneEdit(
      replacing: visibleLower..<visibleUpper, with: visibleText,
      oldVisibleLength: oldVisibleLength, oldPaneLength: oldPaneLength,
      newPaneLength: length - pairs.count - (Self.isLineBreak(newLastUnit) ? 1 : 0))
    return (edit, lower..<upper, text)
  }

  /// Whether `unit`, the last one of a text, if it has any, is a line break.
  private static func isLineBreak(_ unit: UInt16?) -> Bool {
    unit.map(LineBreakRule.isParagraphBreak(utf16:)) ?? false
  }

  /// The index of the stored string at UTF-16 offset `offset`.
  private func index(atOffset offset: Int) -> String.Index {
    storedString.utf16.index(storedString.utf16.startIndex, offsetBy: offset)
  }

  /// The edit of the pane's text that replaces `range` of the visible text by `text`: the
  /// visible text is the file's text with a line feed for every line break, of which the pane
  /// shows all but the line break that ends the text.
  ///
  /// Only an edit that reaches the end of the visible text changes whether the text ends with a
  /// line break, and with it the end of the pane's text; it then covers that end.
  private static func paneEdit(
    replacing range: Range<Int>, with text: [UInt16], oldVisibleLength: Int, oldPaneLength: Int,
    newPaneLength: Int
  ) -> PaneEdit {
    guard range.upperBound == oldVisibleLength else {
      return PaneEdit(range: range, text: String(decoding: text, as: UTF16.self))
    }
    // The pane's text up to the start of the edit stays, unless the edit starts after the
    // line break that ended the text, or leaves a line break at the new end that the pane does
    // not show; either is the single line feed before the start.
    let lower = min(range.lowerBound, oldPaneLength, newPaneLength)
    let inserted = Array(repeating: Self.lineFeed, count: range.lowerBound - lower) + text
    return PaneEdit(
      range: lower..<oldPaneLength,
      text: String(decoding: inserted.prefix(newPaneLength - lower), as: UTF16.self))
  }

  /// The line break that ends the line of `units` in which `offset` lies, or else the one that
  /// ends the line before it, or else a line feed; a line break the pane shows as a line feed
  /// counts as one.
  private static func lineBreak<Units: BidirectionalCollection<UInt16>>(
    endingTheLineAt offset: Int, in units: Units
  ) -> String {
    var index = units.index(units.startIndex, offsetBy: offset)
    while index < units.endIndex {
      if LineBreakRule.isParagraphBreak(utf16: units[index]) {
        return lineBreak(at: index, in: units)
      }
      index = units.index(after: index)
    }
    index = units.index(units.startIndex, offsetBy: offset)
    while index > units.startIndex {
      index = units.index(before: index)
      if LineBreakRule.isParagraphBreak(utf16: units[index]) {
        // The line feed of a CRLF pair that ends the line before.
        if units[index] == lineFeed, index > units.startIndex,
          units[units.index(before: index)] == carriageReturn
        {
          return "\r\n"
        }
        return lineBreak(at: index, in: units)
      }
    }
    return "\n"
  }

  /// The line break of `units` that starts at `index`: CRLF, CR, or a line feed for any other.
  private static func lineBreak<Units: BidirectionalCollection<UInt16>>(
    at index: Units.Index, in units: Units
  ) -> String {
    guard units[index] == carriageReturn else { return "\n" }
    let next = units.index(after: index)
    return next < units.endIndex && units[next] == lineFeed ? "\r\n" : "\r"
  }

  /// `text` with a line feed for every line break.
  static func visibleForm(of text: String) -> String {
    String(decoding: visibleForm(of: Array(text.utf16)), as: UTF16.self)
  }

  /// `units` with a line feed for every line break.
  private static func visibleForm(of units: [UInt16]) -> [UInt16] {
    var result: [UInt16] = []
    result.reserveCapacity(units.count)
    for (index, unit) in units.enumerated() {
      if unit == lineFeed && index > 0 && units[index - 1] == carriageReturn { continue }
      result.append(LineBreakRule.isParagraphBreak(utf16: unit) ? lineFeed : unit)
    }
    return result
  }

  private static let lineFeed = UInt16(ASCII.lineFeed)
  private static let carriageReturn = UInt16(ASCII.carriageReturn)
}
