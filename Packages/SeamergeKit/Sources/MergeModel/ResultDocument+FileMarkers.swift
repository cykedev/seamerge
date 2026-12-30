import TextBasics

extension ResultDocument {
  /// The line, counted from 1, of the first conflict marker in `fileText`, which another app wrote
  /// to the file of the result, that the result does not have; `nil` if there is none.
  ///
  /// While `git mergetool` waits, the file holds the markers that Git wrote. Taken over as text,
  /// they would stand in the result as lines of it. A marker that the result has as well, as in a
  /// text about Git, is text; it is the same one only if the whole conflict it opens is the same,
  /// since the markers of all conflicts of a merge look alike. When in doubt, a marker counts: the
  /// window then says why it keeps its version, while a marker taken for text goes unseen.
  ///
  /// - Parameter text: The result text, as long as the segments together. The previews of open
  ///   conflicts in it are no text of the result.
  public func firstForeignMarkerLine(in fileText: String, besides text: String) -> Int? {
    let marks = ConflictMarkup.marks(in: fileText)
    guard !marks.isEmpty else { return nil }
    let ownText = zip(segments, split(text)).filter { $0.0.state != .open }.map(\.1).joined()
    var ownCounts = Dictionary(
      ConflictMarkup.marks(in: ownText).map { ($0.text, 1) }, uniquingKeysWith: +)
    return marks.first { mark in
      ownCounts[mark.text, default: 0] -= 1
      return ownCounts[mark.text, default: 0] < 0
    }?.line
  }
}
