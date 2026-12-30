import Foundation
import MergeModel
import RandomTestSupport
import Testing

/// Telling whether a result file that another app changed still has conflict markers, which must
/// never come into the result as text.
///
/// In ``MergeFixture/nineBlocks()``, every block is a line; blocks 3 and 7 are conflicts.
struct FileMarkerTests {
  private static let conflict = "<<<<<<< HEAD\nB3\n=======\nA3\n>>>>>>> feature\n"

  /// The file as Git writes it for the nine blocks, with `conflict` in place of the first conflict.
  private static func file(_ conflict: String = conflict) -> String {
    "u0\nA1\nu2\n\(conflict)u4\nB5\nu6\nY7\nu8\n"
  }

  private static func line(in file: String, besides buffer: ResultBuffer) -> Int? {
    buffer.document.firstForeignMarkerLine(in: file, besides: buffer.text)
  }

  @Test(arguments: [
    (file(), 4), (file().replacing("\n", with: "\r\n"), 4),
    // With a base, longer, indented as a whole, and without `=======`.
    (file("<<<<<<< HEAD\nB3\n||||||| 1234567\nx3\n=======\nA3\n>>>>>>> feature\n"), 4),
    (file("<<<<<<<<< HEAD\nB3\n=========\nA3\n>>>>>>>>> feature\n"), 4),
    (file("\t<<<<<<< HEAD\n\tB3\n\t=======\n\tA3\n\t>>>>>>> feature\n"), 4),
    (file("<<<<<<< HEAD\nB3\n>>>>>>> feature\n"), 4),
    // What a conflict resolved by hand may leave behind.
    (file("<<<<<<< HEAD\nB3\n"), 4), (file("B3\n=======\nA3\n>>>>>>> feature\n"), 7),
    (file("B3\n||||||| 1234567\nx3\n"), 5), (file("B3\n>>>>>>>\n"), 5),
  ])
  func markersOfAConflictCount(file: String, line: Int) async throws {
    let buffer = try await ResultBuffer(MergeFixture.nineBlocks())
    #expect(Self.line(in: file, besides: buffer) == line)
  }

  /// A line `=======` alone underlines a heading, and shorter runs or runs within a line are text.
  @Test(arguments: ["B3\n", "Title\n=======\n", "<<<<<< six\n", ">>>>>>>x\n", "a <<<<<<< b\n", ""])
  func otherLinesAreText(lines: String) async throws {
    let buffer = try await ResultBuffer(MergeFixture.nineBlocks())
    #expect(Self.line(in: Self.file(lines), besides: buffer) == nil)
  }

  /// A text about Git holds markers of its own, which stay text as long as they stay the same.
  @Test func markersOfTheResultAreText() async throws {
    let example = "<<<<<<< mine\nx\n=======\ny\n>>>>>>> theirs\n<<<<<<< alone\n"
    func text(_ line: String) -> String { "\(example)\(line)v\n" }
    let buffer = try await ResultBuffer(merge(base: text("o\n"), a: text("a\n"), b: text("b\n")))

    #expect(Self.line(in: text("own\n"), besides: buffer) == nil)
    #expect(Self.line(in: text("own\n").replacing("\n", with: "\r\n"), besides: buffer) == nil)
    #expect(Self.line(in: text(Self.conflict), besides: buffer) == 7)
    #expect(Self.line(in: text(example), besides: buffer) == 7)
  }

  /// A marker left over counts also behind a `<<<<<<<` of the result that nothing closes.
  @Test func markerBehindAnOpeningOfTheResultCounts() async throws {
    let text = "<<<<<<< half\nu\nv\n"
    let buffer = try await ResultBuffer(merge(base: text, a: text, b: text))
    #expect(Self.line(in: text, besides: buffer) == nil)
    #expect(Self.line(in: text + "||||||| 1234567\n", besides: buffer) == 4)
  }

  /// The preview of an open conflict is no text of the result, also if a side has markers in it.
  @Test func markersInThePreviewOfAnOpenConflictCount() async throws {
    let base = "u\no\nv\n"
    let buffer = try await ResultBuffer(
      merge(base: base, a: "u\n\(Self.conflict)v\n", b: "u\nb\nv\n"))
    try #require(buffer.document.openConflictCount == 1)
    #expect(Self.line(in: "u\n\(Self.conflict)v\n", besides: buffer) == 2)
  }

  /// A conflict of Git counts beside one that someone committed by mistake with the same names.
  ///
  /// That holds whether the result has the committed one or not.
  @Test(arguments: [[Role.a], [.b]])
  func conflictWithTheNamesOfACommittedOneCounts(chosen: [Role]) async throws {
    let committed = "<<<<<<< HEAD\nold 1\n=======\nold 2\n>>>>>>> feature\n"
    func text(_ start: String, _ line: String) -> String { "\(start)u\nv\nw\n\(line)end\n" }
    var buffer = try await ResultBuffer(
      merge(base: text(committed, "o\n"), a: text(committed, "a\n"), b: text("", "b\n")))
    try #require(buffer.blocks.map(\.kind) == [.changedInB, .unchanged, .conflict, .unchanged])
    buffer.perform(buffer.document.planChoosing(chosen, in: buffer.blocks[0]))

    let file = text("", "<<<<<<< HEAD\nb\n=======\na\n>>>>>>> feature\n")
    #expect(Self.line(in: file, besides: buffer) == 4)
  }

  // MARK: Random files

  /// A line of a file, and whether it is a marker that Git wrote.
  private struct FileLine {
    var text: String
    var isMarker = false
  }

  /// Other apps change the file again and again, with Git's markers, some of them or none, while the
  /// user decides and types: no marker of Git comes into the result, whatever the inputs hold.
  @Test(.enabled(if: Git.executable != nil))
  func randomFilesNeverBringAMarkerIntoTheResult() async throws {
    let seed: UInt64 = 123
    var generator = SplitMix64(seed: seed)
    var takeoverCount = 0
    for round in 0..<300 {
      var input = RandomMergeInput(using: &generator)
      // Now and then a side holds a conflict that someone committed, named as those of Git.
      let committed = "<<<<<<< HEAD\nc1\n=======\nc2\n>>>>>>> feature\n"
      let holds = (0..<3).map { _ in Int.random(in: 0..<4, using: &generator) == 0 }
      input = RandomMergeInput(
        base: input.base.map { (holds[0] ? committed : "") + $0 },
        a: (holds[1] ? committed : "") + input.a, b: (holds[2] ? committed : "") + input.b)
      let style = [[], ["--diff3"], ["--zdiff3"]].randomElement(using: &generator) ?? []
      let marked = try Git.run(
        ["merge-file", "-p"] + style + ["-L", "HEAD-git", "-L", "base-git", "-L", "feature-git"]
          + ["ours", "base", "theirs"],
        files: ["ours": input.b, "base": input.base ?? "", "theirs": input.a]
      ).output
      let known = marked.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map {
        FileLine(text: String($0).replacing("-git", with: ""), isMarker: $0.hasSuffix("-git"))
      }
      var buffer = try await ResultBuffer(input.session(mode: .exact, strategy: .optimal))
      guard !buffer.blocks.isEmpty else { continue }
      var file = known
      for step in 0..<6 {
        let block = buffer.blocks[Int.random(in: 0..<buffer.blocks.count, using: &generator)]
        switch Int.random(in: 0..<4, using: &generator) {
        case 0: buffer.perform(buffer.document.planChoosing([.a], in: block))
        case 1: buffer.perform(buffer.document.planChoosing([.b], in: block))
        case 2:
          buffer.type("t\n", at: Int.random(in: 0...buffer.text.utf16.count, using: &generator))
        default: buffer.undo()
        }
        file = Self.edited(
          Int.random(in: 0..<3, using: &generator) == 0 ? known : file, using: &generator)
        let text = file.map(\.text).joined(separator: "\n")
        let context = Comment(
          rawValue: "seed \(seed), round \(round), step \(step), \([buffer.text]), \([text])")

        let hasAnyMarker = text.contains(/(?m)^[ \t]*(<{7,}|\|{7,}|>{7,})( |\r?$)/)
        guard Self.line(in: text, besides: buffer) == nil else {
          try #require(hasAnyMarker, context)
          continue
        }
        try #require(!file.contains { $0.isMarker }, context)
        buffer.perform(try buffer.document.planTakingOver(text, replacing: buffer.text).plan)
        guard buffer.checkInvariants(context) else { return }
        let lines = { (text: String) in
          text.split(omittingEmptySubsequences: false) { $0.isNewline }
        }
        try #require(lines(buffer.text) == lines(text), context)
        takeoverCount += 1
      }
    }
    #expect(takeoverCount > 300)
  }

  /// `lines` as another app may leave them: some conflicts resolved whole, or single lines indented,
  /// added or removed, markers included.
  private static func edited(
    _ lines: [FileLine], using generator: inout SplitMix64
  ) -> [FileLine] {
    var lines = lines
    if Bool.random(using: &generator) {
      lines.removeAll { $0.isMarker || $0.text == "=======" }
    }
    for _ in 0..<Int.random(in: 0...3, using: &generator) {
      let position = Int.random(in: 0..<lines.count, using: &generator)
      switch Int.random(in: 0..<3, using: &generator) {
      case 0: lines[position].text = "  " + lines[position].text
      case 1: lines.insert(FileLine(text: "l1"), at: position)
      default:
        if lines.count > 1 {
          lines.remove(at: position)
        }
      }
    }
    return lines
  }
}
