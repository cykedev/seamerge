import GitSupport
import Testing

struct ConflictMarkersTests {
  @Test func labelsOfAllThreeMarkersAreRead() {
    let text = """
      before
      <<<<<<< HEAD
      ours
      ||||||| 80d696f
      base
      =======
      theirs
      >>>>>>> feature
      after
      """

    let labels = ConflictMarkers.labels(in: text)

    #expect(labels == ConflictMarkerLabels(local: "HEAD", base: "80d696f", remote: "feature"))
  }

  @Test func conflictWithoutBaseMarkerHasNoBaseLabel() {
    let text = "<<<<<<< HEAD\nours\n=======\ntheirs\n>>>>>>> da986a1 (Change line 5)\n"

    let labels = ConflictMarkers.labels(in: text)

    #expect(
      labels == ConflictMarkerLabels(local: "HEAD", base: nil, remote: "da986a1 (Change line 5)"))
  }

  @Test func onlyTheFirstConflictCounts() {
    let text =
      "<<<<<<< one\na\n=======\nb\n>>>>>>> two\n<<<<<<< three\nc\n=======\nd\n>>>>>>> four\n"

    #expect(ConflictMarkers.labels(in: text)?.local == "one")
    #expect(ConflictMarkers.labels(in: text)?.remote == "two")
  }

  @Test func carriageReturnIsNotPartOfTheLabel() {
    let text = "<<<<<<< HEAD\r\nours\r\n=======\r\ntheirs\r\n>>>>>>> feature\r\n"

    #expect(
      ConflictMarkers.labels(in: text)
        == ConflictMarkerLabels(local: "HEAD", base: nil, remote: "feature"))
  }

  @Test func markerWithoutLabelHasNoLabel() {
    let text = "<<<<<<<\nours\n|||||||\nbase\n=======\ntheirs\n>>>>>>>"

    #expect(
      ConflictMarkers.labels(in: text) == ConflictMarkerLabels(local: nil, base: nil, remote: nil))
  }

  @Test func labelKeepsInnerSpacesAndLosesOuterOnes() {
    let text = "<<<<<<<  Updated upstream \nours\n=======\ntheirs\n>>>>>>> Stashed changes\n"

    #expect(ConflictMarkers.labels(in: text)?.local == "Updated upstream")
    #expect(ConflictMarkers.labels(in: text)?.remote == "Stashed changes")
  }

  @Test(arguments: [
    "<<<<<<<< long\na\n=======\nb\n>>>>>>> end\n",
    "<<<<<< short\na\n=======\nb\n>>>>>>> end\n",
    "<<<<<<<label\na\n=======\nb\n>>>>>>> end\n",
    "text <<<<<<< inside\na\n=======\nb\n>>>>>>> end\n",
  ])
  func linesThatOnlyResembleAStartMarkerAreText(text: String) {
    #expect(ConflictMarkers.labels(in: text) == nil)
  }

  @Test func conflictWithoutEndMarkerHasNoLabels() {
    #expect(ConflictMarkers.labels(in: "<<<<<<< HEAD\nours\n=======\ntheirs\n") == nil)
  }

  @Test func endMarkerBeforeSeparatorIsText() {
    let text = "<<<<<<< HEAD\n>>>>>>> early\n=======\ntheirs\n>>>>>>> feature\n"

    #expect(ConflictMarkers.labels(in: text)?.remote == "feature")
  }

  @Test func newStartMarkerBeginsTheConflictAgain() {
    let text = "<<<<<<< stray\ntext\n<<<<<<< HEAD\nours\n=======\ntheirs\n>>>>>>> feature\n"

    #expect(ConflictMarkers.labels(in: text)?.local == "HEAD")
  }

  @Test func textWithoutMarkersHasNoLabels() {
    #expect(ConflictMarkers.labels(in: "") == nil)
    #expect(ConflictMarkers.labels(in: "=======\n>>>>>>> feature\n") == nil)
  }

  /// Git takes `=======` with anything after a space as the separator, as it does a marker of
  /// another kind.
  @Test func separatorFollowedByASpaceSeparates() {
    for separator in ["======= ", "======= x"] {
      let text = "<<<<<<< HEAD\nours\n\(separator)\ntheirs\n>>>>>>> feature\n"
      #expect(ConflictMarkers.labels(in: text)?.remote == "feature", "\(separator)")
    }
  }

  /// Markers longer than seven characters, as Git writes them with `conflict-marker-size`, give
  /// their labels when every marker of the conflict has the same length.
  @Test func markersOfAGreaterConflictMarkerSizeGiveTheirLabels() {
    let text = "<<<<<<<< ours\na\n========\nb\n>>>>>>>> theirs\n"

    #expect(
      ConflictMarkers.labels(in: text)
        == ConflictMarkerLabels(local: "ours", base: nil, remote: "theirs"))
  }

  /// Git splits lines at line feeds only; a line separator, a next line, a vertical tab or a form
  /// feed is part of a line, and so is a marker after it.
  @Test(arguments: ["\u{2028}", "\u{85}", "\u{0B}", "\u{0C}"])
  func breaksOtherThanLineEndingsDoNotStartAMarker(separator: String) {
    let text = "x\(separator)<<<<<<< HEAD\nours\n=======\ntheirs\n>>>>>>> feature\n"

    #expect(ConflictMarkers.labels(in: text) == nil)
  }
}
