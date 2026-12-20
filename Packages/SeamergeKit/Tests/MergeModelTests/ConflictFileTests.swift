import Foundation
import MergeModel
import RandomTestSupport
import Testing
import TextBasics

struct ConflictFileTests {
  @Test func sidesAreTheTextOutsideTheConflictsWithTheLinesOfEachSide() throws {
    let text = """
      u
      <<<<<<< main
      b1
      ||||||| a1b2c3d
      x1
      =======
      a1
      >>>>>>> feature
      v
      <<<<<<< main
      ||||||| a1b2c3d
      x2
      =======
      a2
      >>>>>>> feature
      w

      """

    let file = try ConflictFile(bytes: Data(text.utf8))

    #expect(file.a.text == "u\na1\nv\na2\nw\n")
    #expect(file.base?.text == "u\nx1\nv\nx2\nw\n")
    #expect(file.b.text == "u\nb1\nv\nw\n")
    #expect(file.conflictCount == 2)
  }

  @Test func conflictsWithoutABaseSectionGiveNoBase() throws {
    let file = try ConflictFile(
      bytes: Data("<<<<<<< HEAD\nb\n=======\na\n>>>>>>> feature\nv\n".utf8))

    #expect(file.base == nil)
    #expect(file.a.text == "a\nv\n")
    #expect(file.b.text == "b\nv\n")
  }

  @Test func fileWithoutConflictsGivesNoSides() {
    #expect(throws: ConflictFileError.noConflictMarkers) {
      try ConflictFile(bytes: Data("Title\n=======\n".utf8))
    }
    #expect(throws: ConflictFileError.noConflictMarkers) {
      try ConflictFile(bytes: Data([0x3C, 0x00, 0x01, 0x02]))
    }
  }

  @Test func brokenMarkersGiveTheirLineAndProblem() {
    #expect(
      throws: ConflictFileError.malformedMarkers(
        ConflictMarkupError(line: 3, problem: .unclosedConflict))
    ) {
      try ConflictFile(bytes: Data("u\nv\n<<<<<<< HEAD\nb\n=======\na\n".utf8))
    }
  }

  @Test func sidesKeepTheEncodingByteOrderMarkAndLineEndingsOfTheFile() throws {
    let text = "Grüße\r\n<<<<<<< HEAD\r\nb\r\n=======\r\na\r\n>>>>>>> feature\r\nend\r\n"
    var bytes = Data([0xFF, 0xFE])
    bytes.append(try #require(text.data(using: .utf16LittleEndian)))

    let file = try ConflictFile(bytes: bytes)

    var expected = Data([0xFF, 0xFE])
    expected.append(try #require("Grüße\r\na\r\nend\r\n".data(using: .utf16LittleEndian)))
    #expect(file.a == expected)
  }

  @Test func readingTheSameFileTwiceGivesTheSameMergeKey() throws {
    let bytes = Data("<<<<<<< HEAD\nb\n||||||| o\nx\n=======\na\n>>>>>>> f\n".utf8)

    let keys = try (0..<2).map { _ in
      let file = try ConflictFile(bytes: bytes)
      return MergeKey(
        Session.Inputs(
          base: file.base.map { SourceFile(bytes: $0, label: "base") },
          a: SourceFile(bytes: file.a, label: "a"), b: SourceFile(bytes: file.b, label: "b")))
    }

    #expect(keys[0] == keys[1])
  }

  /// The base Git merges in each style below; the two sides add a shared line before lines of
  /// their own.
  static let gitBase = "a\nb\nc\n"
  static let ours = "a\nshared\nours\nc\n"
  static let theirs = "a\nshared\ntheirs\nc\n"

  @Test(arguments: [
    ([], nil as String?),
    (["--diff3"], "a\nb\nc\n"),
    // The shared line stands outside the markers, so the base gains it.
    (["--zdiff3"], "a\nshared\nb\nc\n"),
  ])
  func filesGitMergesInEachConflictStyleGiveTheSidesItMerged(
    style: [String], base: String?
  ) async throws {
    let merged = try Git.run(
      ["merge-file", "-p"] + style + ["-L", "HEAD", "-L", "base", "-L", "feature"]
        + ["ours", "base", "theirs"],
      files: ["base": Self.gitBase, "ours": Self.ours, "theirs": Self.theirs])
    try #require(merged.status == 1, "\(merged.output)")

    let file = try ConflictFile(bytes: Data(merged.output.utf8))

    #expect(file.a.text == Self.theirs)
    #expect(file.b.text == Self.ours)
    #expect(file.base?.text == base)
    let session = try await Session.merge(
      base: file.base.map { SourceFile(bytes: $0, label: "base") },
      a: SourceFile(bytes: file.a, label: "a"), b: SourceFile(bytes: file.b, label: "b"),
      options: ComparisonOptions(mode: .exact))
    var buffer = ResultBuffer(session)
    buffer.perform(buffer.document.planResolvingOpenConflicts(with: [.a]))
    let theirs = try Git.run(
      ["merge-file", "-p", "--theirs", "ours", "base", "theirs"],
      files: ["base": Self.gitBase, "ours": Self.ours, "theirs": Self.theirs])
    #expect(buffer.text == theirs.output)
  }

  @Test(arguments: [UInt64(31), 32, 33])
  func randomTextNeitherCrashesNorHangsAndWhatReadsHasConsistentSides(seed: UInt64) throws {
    var generator = SplitMix64(seed: seed)
    let lines = [
      "<<<<<<< ours", "<<<<<<<", "<<<<<<<< long", "||||||| base", "|||||||", "=======",
      "========", ">>>>>>> theirs", ">>>>>>>", " =======", "text", "", "ä",
    ]
    let endings = ["\n", "\r\n", "\r", ""]
    var readCount = 0
    for run in 0..<2000 {
      let count = Int.random(in: 0...14, using: &generator)
      let text = (0..<count).map { _ in
        (lines.randomElement(using: &generator) ?? "")
          + (endings.randomElement(using: &generator) ?? "\n")
      }.joined()
      let context = Comment(rawValue: "seed \(seed), run \(run), \(text.debugDescription)")
      do {
        let file = try ConflictFile(bytes: Data(text.utf8))
        readCount += 1
        // The text outside the conflicts is in every side, so no side outgrows the file.
        #expect(file.a.count <= text.utf8.count && file.b.count <= text.utf8.count, context)
        #expect(file.conflictCount > 0, context)
      } catch .malformedMarkers(let error) {
        #expect(error.line >= 1 && error.line <= count, context)
      } catch {
        #expect(error == .noConflictMarkers, context)
      }
    }
    #expect(readCount > 0, "seed \(seed)")
  }

  /// Four times the lines and conflicts take well under eight times as long, where quadratic time
  /// would take sixteen; the times of the fastest of three runs are printed with the test.
  @Test func largeFileIsReadInLinearTime() throws {
    let small = try Self.timeReading(lines: 20_000)
    let large = try Self.timeReading(lines: 80_000)

    print("20 000 lines read in \(small), 80 000 in \(large)")
    #expect(large < small * 8)
  }

  /// The processor time of the fastest of three readings of a file of `lines` lines with a
  /// conflict in every 1 250th, as the test repository `big` has them.
  private static func timeReading(lines: Int) throws -> Duration {
    var text = ""
    for line in 1...lines {
      if line % 1250 == 0 {
        text += "<<<<<<< HEAD\nline \(line) from main\n=======\nline \(line) from feature\n"
        text += ">>>>>>> feature\n"
      } else {
        text += "line \(line)\n"
      }
    }
    let bytes = Data(text.utf8)
    var file: ConflictFile?
    var fastest = Duration.seconds(Int64.max)
    for _ in 0..<3 {
      let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
      file = try ConflictFile(bytes: bytes)
      fastest = min(fastest, .nanoseconds(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start))
    }
    #expect(file?.conflictCount == lines / 1250)
    return fastest
  }
}

extension Data {
  /// The bytes as UTF-8 text.
  fileprivate var text: String { String(decoding: self, as: UTF8.self) }
}
