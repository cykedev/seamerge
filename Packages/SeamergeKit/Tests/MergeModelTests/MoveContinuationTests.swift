import MergeModel
import Testing

/// Checks that a move continues past a few changed lines in its blocks, and only there.
struct MoveContinuationTests {
  static let second = MovedLinesTests.second
  static let third = MovedLinesTests.third

  /// The start of a function, with enough letters and digits to move on its own.
  static let head = "func longer() {\n  let value = compute(1)\n"

  /// The end of the function, with too few letters and digits to move on its own, but enough
  /// to continue a move.
  static let tail = "  return value + more\n}\n"

  /// `count` lines that only one file has, each named after `name`.
  static func lines(_ count: Int, named name: String) -> String {
    (0..<count).map { "  let \(name)\($0) = \(name)(\($0))\n" }.joined()
  }

  @Test(arguments: zip([1, 2, 0, 1, 2, 0, 2, 1], [1, 2, 1, 0, 0, 2, 1, 2]))
  func moveContinuesPastAtMostTwoChangedLinesOnEachSide(removed: Int, added: Int) async throws {
    let session = try await diff(
      Self.head + Self.lines(removed, named: "removed") + Self.tail + Self.second + Self.third,
      Self.second + Self.third + Self.head + Self.lines(added, named: "added") + Self.tail)

    #expect(
      MovedLinesTests.movedLines(of: session) == [
        [0..<2, 8..<10], [2 + removed..<4 + removed, 10 + added..<12 + added],
      ])
  }

  @Test(arguments: zip([3, 3, 0, 3, 1], [3, 0, 3, 1, 3]))
  func threeChangedLinesOnASideEndAMove(removed: Int, added: Int) async throws {
    let session = try await diff(
      Self.head + Self.lines(removed, named: "removed") + Self.tail + Self.second + Self.third,
      Self.second + Self.third + Self.head + Self.lines(added, named: "added") + Self.tail)

    #expect(MovedLinesTests.movedLines(of: session) == [[0..<2, 8..<10]])
  }

  @Test(
    arguments: zip(["  return total + more\n}\n", "  return total + one\n}\n"], [true, false]))
  func restContinuesAMoveFromFifteenLettersAndDigits(rest: String, continues: Bool) async throws {
    let session = try await diff(
      Self.head + "  let a = 1\n" + rest + Self.second + Self.third,
      Self.second + Self.third + Self.head + "  let a = 2\n" + rest)

    let continued: [[Range<Int>]] = continues ? [[3..<5, 11..<13]] : []
    #expect(MovedLinesTests.movedLines(of: session) == [[0..<2, 8..<10]] + continued)
  }

  @Test func moveContinuesBeforeTheLinesItMovedWith() async throws {
    let body = "  let value = compute(1)\n  let other = compute(2)\n  return value + other\n}\n"
    let session = try await diff(
      "init(width: Double) {\n" + "  let old = 1\n" + body + Self.second + Self.third,
      Self.second + Self.third + "init(width: Double) {\n" + "  let new = 2\n" + body)

    #expect(MovedLinesTests.movedLines(of: session) == [[0..<1, 8..<9], [2..<6, 10..<14]])
  }

  @Test func linesBetweenTwoMovesContinueBothAsOne() async throws {
    let (first, last) = ("let firstAnchor = compute(100)\n", "let lastAnchor = compute(200)\n")
    let middle = "  let middle = value(300)\n"
    let session = try await diff(
      first + "  let x = 1\n" + middle + "  let y = 1\n" + last + Self.second + Self.third,
      Self.second + Self.third + first + "  let x = 2\n" + middle + "  let y = 2\n" + last)

    #expect(
      MovedLinesTests.movedLines(of: session) == [
        [0..<1, 8..<9], [2..<3, 10..<11], [4..<5, 12..<13],
      ]
    )
  }

  @Test func linesThatTwoMovesPairDifferentlyContinueNeither() async throws {
    let (first, last) = ("let firstAnchor = compute(100)\n", "let lastAnchor = compute(200)\n")
    let middle = "  let middle = value(300)\n"
    let session = try await diff(
      first + "  let x = 1\n" + middle + "  let y = 1\n" + last + Self.second + Self.third,
      Self.second + Self.third + first + middle + "  let z = 2\n" + middle + last)

    #expect(MovedLinesTests.movedLines(of: session) == [[0..<1, 8..<9], [4..<5, 12..<13]])
  }

  /// A line with enough letters and digits to move on its own, and 12 cases that changed, each
  /// with a line of its own that did not.
  static func cases(_ name: String, closingEachWith closing: String) -> String {
    "switch selectedCommand {\n"
      + (0..<12).map { "  case .\(name)\($0): handle\(name)(\($0))\n" + closing }.joined()
  }

  /// Six functions that stay in place, more lines than the closing lines of the cases.
  static let unmoved = (0..<6).map {
    "func unmoved\($0)() {\n  let item = compute(\($0))\n  return item\n}\n"
  }
  .joined()

  @Test(arguments: ["    break\n", "    return nil\n"])
  func continuationDoesNotContinueInTurn(closing: String) async throws {
    let session = try await diff(
      Self.cases("old", closingEachWith: closing) + Self.unmoved,
      Self.unmoved + Self.cases("new", closingEachWith: closing))

    #expect(MovedLinesTests.movedLines(of: session) == [[0..<1, 24..<25]])
  }

  @Test func endsOfTwoDifferentFunctionsDoNotPairUp() async throws {
    let first = MovedLinesTests.first
    let session = try await diff(
      first + "func g() {\n  step(one)\n  return nil\n}\n" + Self.second + Self.third,
      Self.second + Self.third + first + "func h() {\n  other(three)\n  return nil\n}\n")

    #expect(MovedLinesTests.movedLines(of: session) == [[0..<4, 8..<12]])
  }

  @Test func moveDoesNotContinuePastLinesThatStayedInPlace() async throws {
    // The marker stays where it is, so the end of the function lies in a block of its own.
    let marker = "let marker = 1\n"
    let session = try await diff(
      Self.head + "  let more = compute(11)\n" + Self.tail + Self.second + Self.third + marker,
      Self.second + Self.third + Self.head + marker + Self.tail)

    #expect(session.blocks.filter { !$0.b.isEmpty && $0.a.isEmpty }.count == 2)
    #expect(MovedLinesTests.movedLines(of: session) == [[0..<2, 8..<10]])
  }

  @Test func moveDoesNotContinuePastTheLinesOfAnotherMove() async throws {
    let other = "  let elsewhere = somewhereElse(42)\n"
    let session = try await diff(
      Self.head + other + Self.tail + Self.second + Self.third,
      Self.second + other + Self.third + Self.head + Self.tail)

    #expect(MovedLinesTests.movedLines(of: session) == [[0..<2, 9..<11], [2..<3, 4..<5]])
  }

  @Test func linesThatPairUpEitherWayDoNotContinueAMove() async throws {
    let (left, right) = ("  moveLeft(byPoints: 10)\n", "  moveRight(byPoints: 20)\n")
    let session = try await diff(
      Self.head + left + right + Self.second + Self.third,
      Self.second + Self.third + Self.head + right + left)

    #expect(MovedLinesTests.movedLines(of: session) == [[0..<2, 8..<10]])
  }
}
