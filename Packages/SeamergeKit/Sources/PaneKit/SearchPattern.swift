package import AppKit

/// What the find bar searches for: its text with the options of the finder, Ignore Case and how a
/// match stands to the words around it, so that any text can be searched as the finder searches
/// the panes.
///
/// The finder matches as `NSString` does without `literal`: a composed character matches its
/// decomposed form, and Ignore Case folds the case fully, so that "strasse" matches "Straße".
/// A match that starts a word lies within one word of the text and starts where it starts; a
/// full word is a whole word. The words are those that a double-click selects: `needle_x`,
/// `x.needle`, `needle's` and `日本語` are one word each, a mark such as `.` or `(` is a word of
/// its own, and a match that reaches across a space or from one word into the next is none.
package struct SearchPattern: Sendable, Equatable {
  /// The text to find, which holds no line break.
  package let text: String

  /// Whether a match may differ from ``text`` in case.
  package let ignoresCase: Bool

  /// How a match stands to the words around it.
  package let matchingType: NSTextFinder.MatchingType

  /// Creates the pattern of `text` with the options of the finder.
  ///
  /// The find bar offers no Ends With, and the finder takes it for Full Word, as the pattern
  /// does.
  ///
  /// - Returns: `nil` for an empty text or one with a line break, which matches nothing in a
  ///   single line of a pane.
  package init?(
    text: String, ignoresCase: Bool = true, matchingType: NSTextFinder.MatchingType = .contains
  ) {
    guard !text.isEmpty, !text.contains(where: \.isNewline) else { return nil }
    self.text = text
    self.ignoresCase = ignoresCase
    self.matchingType = matchingType
  }

  /// Creates the pattern of `text` with the options that the finder keeps on the find pasteboard
  /// `options`, the property list of its type `findPanelSearchOptions`; an option it lacks has
  /// the value the finder starts with, Ignore Case and Contains.
  init?(text: String, findPasteboardOptions options: [String: Any]?) {
    typealias Key = NSPasteboard.PasteboardType.TextFinderOptionKey
    let ignoresCase = options?[Key.textFinderCaseInsensitiveKey.rawValue] as? Bool ?? true
    let matchingType = (options?[Key.textFinderMatchingTypeKey.rawValue] as? Int)
      .flatMap(NSTextFinder.MatchingType.init(rawValue:))
    self.init(text: text, ignoresCase: ignoresCase, matchingType: matchingType ?? .contains)
  }

  /// Whether `string` holds a match.
  package func occurs(in string: String) -> Bool {
    let text = string as NSString
    return firstMatch(in: text, within: 0..<text.length, backwards: false) != nil
  }

  /// The number of matches in `string`, one after the other, as Find Next goes through them.
  package func matchCount(in string: String) -> Int {
    matches(in: string).count
  }

  /// The matches in the text of a search, one after the other, found away from the main actor;
  /// those found so far once the task is cancelled.
  @concurrent
  func matches(in text: SearchText) async -> [Range<Int>] {
    matches(in: text.string)
  }

  /// The matches in `string`, in UTF-16 code units, one after the other; those found so far
  /// once the task is cancelled.
  private func matches(in string: String) -> [Range<Int>] {
    let text = string as NSString
    var matches: [Range<Int>] = []
    var start = 0
    while !Task.isCancelled,
      let match = firstMatch(in: text, within: start..<text.length, backwards: false)
    {
      matches.append(match)
      start = match.upperBound
    }
    return matches
  }

  /// The first match that lies wholly within `range` of `string`, in UTF-16 code units, or the
  /// last one if `backwards`.
  func firstMatch(in string: NSString, within range: Range<Int>, backwards: Bool) -> Range<Int>? {
    var options: NSString.CompareOptions = ignoresCase ? [.caseInsensitive] : []
    if backwards {
      options.insert(.backwards)
    }
    var words: NSAttributedString?
    var searched = range
    while !searched.isEmpty {
      let found = string.range(of: text, options: options, range: NSRange(searched))
      guard let match = Range(found) else { return nil }
      if matchingType == .contains {
        return match
      }
      let textOfWords = words ?? NSAttributedString(string: string as String)
      words = textOfWords
      let word = textOfWords.doubleClick(at: match.lowerBound)
      if word.location == match.lowerBound,
        matchingType == .startsWith
          ? NSMaxRange(word) >= match.upperBound : NSMaxRange(word) == match.upperBound
      {
        return match
      }
      // Matches may overlap: the next one may start right after the start of this one, or, going
      // backwards, end right before its end.
      if backwards {
        let last = string.rangeOfComposedCharacterSequence(at: match.upperBound - 1)
        searched = searched.lowerBound..<last.location
      } else {
        let next = string.rangeOfComposedCharacterSequence(at: match.lowerBound)
        searched = NSMaxRange(next)..<searched.upperBound
      }
    }
    return nil
  }
}
