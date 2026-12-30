import Testing

@testable import TextBasics

struct ConflictMarkupTests {
  @Test func conflictWithABaseSetsApartTheLinesOfEachSideAndTheirLabels() throws {
    let text = "u\n<<<<<<< HEAD\nb\n||||||| 80d696f\nx\n=======\na\n>>>>>>> feature\nv\n"

    let conflict = try #require(try ConflictMarkup(text: text).conflicts.only)

    #expect(text.utf8[conflict.local] == "b\n")
    #expect(text.utf8[try #require(conflict.base)] == "x\n")
    #expect(text.utf8[conflict.remote] == "a\n")
    #expect(text.utf8[conflict.range] == text.dropFirst(2).dropLast(2))
    #expect(conflict.localLabel == "HEAD")
    #expect(conflict.baseLabel == "80d696f")
    #expect(conflict.remoteLabel == "feature")
    #expect(conflict.line == 2)
  }

  @Test func conflictWithoutABaseHasNoBaseSection() throws {
    let markup = try ConflictMarkup(text: "<<<<<<< HEAD\nb\n=======\na\n>>>>>>> feature\n")

    #expect(!markup.hasBase)
    #expect(try #require(markup.conflicts.only).base == nil)
  }

  @Test func emptySidesAndAnUnlabelledBaseAreAllowed() throws {
    let text = "<<<<<<<\n|||||||\nx\n=======\n>>>>>>>\n"

    let conflict = try #require(try ConflictMarkup(text: text).conflicts.only)

    #expect(conflict.local.isEmpty)
    #expect(conflict.remote.isEmpty)
    #expect(text.utf8[try #require(conflict.base)] == "x\n")
    #expect(conflict.localLabel == nil && conflict.baseLabel == nil && conflict.remoteLabel == nil)
  }

  @Test func textWithoutAnOpeningMarkerHasNoConflicts() throws {
    #expect(try ConflictMarkup(text: "").conflicts.isEmpty)
    #expect(try ConflictMarkup(text: "plain\ntext").conflicts.isEmpty)
  }

  @Test func markdownHeadingUnderlinedWithEqualSignsOutsideAConflictIsText() throws {
    let text = "Title\n=======\n\nSubtitle\n|||||||\n>>>>>>> quote\n"

    #expect(try ConflictMarkup(text: text).conflicts.isEmpty)
  }

  @Test(arguments: [" <<<<<<< HEAD", "\t<<<<<<< HEAD", "text <<<<<<< HEAD", "<<<<<<<HEAD"])
  func markerThatDoesNotStartItsLineFollowedByASpaceIsText(line: String) throws {
    #expect(try ConflictMarkup(text: "\(line)\nb\n=======\na\n>>>>>>> x\n").conflicts.isEmpty)
  }

  @Test func indentedMarkerWithinAConflictIsALineOfItsSide() throws {
    let text = "<<<<<<< HEAD\n  =======\nb\n=======\n  >>>>>>> x\na\n>>>>>>> feature\n"

    let conflict = try #require(try ConflictMarkup(text: text).conflicts.only)

    #expect(text.utf8[conflict.local] == "  =======\nb\n")
    #expect(text.utf8[conflict.remote] == "  >>>>>>> x\na\n")
  }

  @Test func longerMarkersOfARecursiveMergeInTheBaseAreLinesOfTheBase() throws {
    let base =
      "<<<<<<<<< Temporary merge branch 1\nx\n=========\ny\n"
      + ">>>>>>>>> Temporary merge branch 2\n"
    let text =
      "<<<<<<< HEAD\nb\n||||||| merged common ancestors\n\(base)=======\na\n>>>>>>> feature\n"

    let conflict = try #require(try ConflictMarkup(text: text).conflicts.only)

    #expect(text.utf8[try #require(conflict.base)] == base)
  }

  @Test func markersOfAGreaterConflictMarkerSizeOpenAndCloseAConflict() throws {
    let text = "<<<<<<<<< ours\nb\n=========\n=======\n>>>>>>>>> theirs\n"

    let conflict = try #require(try ConflictMarkup(text: text).conflicts.only)

    #expect(text.utf8[conflict.remote] == "=======\n")
    #expect(conflict.localLabel == "ours" && conflict.remoteLabel == "theirs")
  }

  @Test func everyLineEndingEndsALineOfMarkers() throws {
    for lineEnding in ["\n", "\r\n", "\r"] {
      let text = ["<<<<<<< HEAD", "b", "=======", "a", ">>>>>>> feature", ""]
        .joined(separator: lineEnding)

      let conflict = try #require(try ConflictMarkup(text: text).conflicts.only)

      #expect(text.utf8[conflict.local] == "b\(lineEnding)")
      #expect(conflict.localLabel == "HEAD")
      #expect(conflict.remoteLabel == "feature")
    }
  }

  @Test func closingMarkerOnTheLastLineWithoutALineBreakEndsTheConflict() throws {
    let text = "<<<<<<< HEAD\nb\n=======\na\n>>>>>>> feature"

    let conflict = try #require(try ConflictMarkup(text: text).conflicts.only)

    #expect(conflict.range == 0..<text.utf8.count)
  }

  @Test func labelLosesTheBlanksAroundIt() throws {
    let text = "<<<<<<<  Updated upstream \t\nb\n=======\na\n>>>>>>> Stashed changes\n"

    let conflict = try #require(try ConflictMarkup(text: text).conflicts.only)

    #expect(conflict.localLabel == "Updated upstream")
    #expect(conflict.remoteLabel == "Stashed changes")
  }

  @Test(arguments: [
    ("<<<<<<< a\nb\n=======\na\n", ConflictMarkupError(line: 1, problem: .unclosedConflict)),
    ("x\n<<<<<<< a\nb\n>>>>>>> c\n", ConflictMarkupError(line: 4, problem: .missingSeparator)),
    (
      "<<<<<<< a\n<<<<<<< b\n=======\n>>>>>>> c\n",
      ConflictMarkupError(line: 2, problem: .nestedConflict)
    ),
    (
      "<<<<<<< a\n=======\n||||||| b\n>>>>>>> c\n",
      ConflictMarkupError(line: 3, problem: .misplacedBase)
    ),
    (
      "<<<<<<< a\n||||||| b\n||||||| b\n=======\n>>>>>>> c\n",
      ConflictMarkupError(line: 3, problem: .misplacedBase)
    ),
    (
      "<<<<<<< a\n=======\n=======\n>>>>>>> c\n",
      ConflictMarkupError(line: 3, problem: .repeatedSeparator)
    ),
    (
      "<<<<<<< a\n||||||| o\n=======\n>>>>>>> c\nx\n<<<<<<< a\n=======\n>>>>>>> c\n",
      ConflictMarkupError(line: 6, problem: .baseInSomeConflicts)
    ),
    (
      "<<<<<<< a\n=======\n>>>>>>> c\n<<<<<<< a\n||||||| o\n=======\n>>>>>>> c\n",
      ConflictMarkupError(line: 4, problem: .baseInSomeConflicts)
    ),
  ])
  func brokenMarkersAreReportedWithTheirLine(text: String, error: ConflictMarkupError) {
    #expect(throws: error) { try ConflictMarkup(text: text) }
  }

  @Test func linesAreCountedAcrossEveryLineEnding() {
    #expect(throws: ConflictMarkupError(line: 4, problem: .unclosedConflict)) {
      try ConflictMarkup(text: "a\r\nb\rc\n<<<<<<< x\n")
    }
  }

  @Test func markersAvoidTheLengthsOfEveryLineOfTheSidesThatIsAMarker() {
    #expect(ConflictMarkup.markerLength(avoidingLinesOf: ["a\n", "<<<<<<b\n========x\n"]) == 7)
    #expect(ConflictMarkup.markerLength(avoidingLinesOf: ["a\r\n>>>>>>> x\r\n"]) == 8)
    #expect(ConflictMarkup.markerLength(avoidingLinesOf: ["|||||||", "========\n"]) == 9)
    #expect(ConflictMarkup.markerLength(avoidingLinesOf: [" =======\n", "x =======\n"]) == 7)
  }

  /// Whole conflicts are one place each, with all their lines; what is left of others is a place
  /// of its own.
  @Test func marksAreWholeConflictsAndWhatOthersLeftBehind() {
    let text =
      "<<<<<<< a\n<<<<<<< b\r\nx\n=======\r>>>>>>> c\n=======\n  ||||||| d\n\t>>>>>>>\n<<<<<<<"

    let marks = ConflictMarkup.marks(in: text)

    #expect(
      marks == [
        ConflictMarkup.Mark(line: 1, text: "<<<<<<< a"),
        ConflictMarkup.Mark(line: 2, text: "<<<<<<< b\nx\n=======\n>>>>>>> c"),
        ConflictMarkup.Mark(line: 7, text: "  ||||||| d"),
        ConflictMarkup.Mark(line: 8, text: "\t>>>>>>>"),
        ConflictMarkup.Mark(line: 9, text: "<<<<<<<"),
      ])
  }

  /// A `<<<<<<<` that nothing closes does not hide the markers after it.
  @Test func marksAfterAnOpeningThatNothingClosesCount() {
    let marks = ConflictMarkup.marks(in: "<<<<<<< a\n||||||| b\nx\n<<<<<<< c\n||||||| d\n")
    #expect(marks.map(\.line) == [1, 2, 4, 5])
    #expect(marks.map(\.text) == ["<<<<<<< a", "||||||| b", "<<<<<<< c", "||||||| d"])
  }

  @Test func firstConflictLabelsLookPastMarkersThatSetApartNoConflict() throws {
    let text = "<<<<<<< stray\n>>>>>>> early\n<<<<<<< HEAD\nb\n=======\n||||||| late\n>>>>>>> f\n"

    let labels = try #require(ConflictMarkup.firstConflictLabels(in: text))

    #expect(labels.local == "HEAD" && labels.base == nil && labels.remote == "f")
  }
}

extension Array {
  /// The only element, or `nil` unless there is exactly one.
  fileprivate var only: Element? { count == 1 ? first : nil }
}

extension String.UTF8View {
  /// The text of the UTF-8 offsets `range`.
  fileprivate subscript(range: Range<Int>) -> Substring {
    let start = index(startIndex, offsetBy: range.lowerBound)
    let end = index(startIndex, offsetBy: range.upperBound)
    return Substring(self[start..<end])
  }
}
