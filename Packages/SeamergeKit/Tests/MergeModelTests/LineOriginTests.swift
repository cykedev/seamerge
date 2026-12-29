import MergeModel
import RandomTestSupport
import Testing

struct LineOriginTests {
  @Test func linesOfASingleSourceHaveNoOriginOfTheirOwn() async throws {
    let buffer = try await ResultBuffer(MergeFixture.nineBlocks())

    #expect(buffer.document.lineOrigins(of: buffer.text).isEmpty)
  }

  @Test func eachLineOfABlockOfSeveralSourcesComesFromItsSource() async throws {
    var buffer = try await ResultBuffer(MergeFixture.nineBlocks())
    let conflict = buffer.blocks[3]
    let start = buffer.document.range(of: conflict).lowerBound

    buffer.perform(buffer.document.planChoosing([.b, .a], in: conflict))

    #expect(buffer.text(of: conflict) == "B3\nA3\n")
    let origins = buffer.document.lineOrigins(of: buffer.text)
    #expect(origins.map(\.range) == [start..<start + 3, start + 3..<start + 6])
    #expect(origins.map(\.roles) == [[.b], [.a]])
  }

  @Test func conflictResolvedByHandKeepsTheLinesOfEachSide() async throws {
    var buffer = try await ResultBuffer(MergeFixture.nineBlocks())
    let conflict = buffer.blocks[3]
    let start = buffer.document.range(of: conflict).lowerBound
    buffer.perform(buffer.document.planResolvingByHand(conflict).plan)

    buffer.type("new\n", at: start + 3)

    #expect(buffer.text(of: conflict) == "A3\nnew\nB3\n")
    let origins = buffer.document.lineOrigins(of: buffer.text)
    #expect(
      origins.map(\.range) == [start..<start + 3, start + 3..<start + 7, start + 7..<start + 10])
    #expect(origins.map(\.roles) == [[.a], [], [.b]])
  }

  @Test func onlyTheLineTypedInCountsAsHandwritten() async throws {
    let session = try await merge(
      base: "a\nb\nc\nd\nx\n", a: "a\nb\nc\nd\ny\n", b: "a\nb\nc\nd\nx\n")
    var buffer = ResultBuffer(session)
    // Line c of the large unchanged block.
    buffer.type("!", at: 5)

    #expect(buffer.text == "a\nb\nc!\nd\ny\n")
    #expect(handwritten(in: buffer) == [4..<7])
  }

  @Test func newLinesAreHandwrittenAndTheirNeighboursAreNot() async throws {
    var buffer = try await ResultBuffer(MergeFixture.nineBlocks())
    // At the end of A1, in the segment of block 1.
    buffer.type("\nnew\nlines", at: 5)

    #expect(buffer.text(of: buffer.blocks[1]) == "A1\nnew\nlines\n")
    #expect(handwritten(in: buffer) == [6..<16])
  }

  @Test func lineTypedBackWordForWordIsNoLongerHandwritten() async throws {
    var buffer = try await ResultBuffer(MergeFixture.nineBlocks())
    buffer.type("x", at: 5)
    #expect(handwritten(in: buffer) == [3..<7])

    buffer.type("", replacing: 5..<6)

    #expect(buffer.document.segment(for: buffer.blocks[1]).state == .edited)
    #expect(handwritten(in: buffer).isEmpty)
  }

  @Test func conflictResolvedByHandComparesWithASideThenB() async throws {
    var buffer = try await ResultBuffer(MergeFixture.nineBlocks())
    let conflict = buffer.blocks[3]
    buffer.perform(buffer.document.planResolvingByHand(conflict).plan)
    #expect(handwritten(in: buffer).isEmpty)

    buffer.type("+", at: 12)

    #expect(buffer.text(of: conflict) == "A3\n+B3\n")
    #expect(handwritten(in: buffer) == [12..<16])
  }

  @Test func everyLineOfABlockThatTakesNothingIsHandwritten() async throws {
    var buffer = try await ResultBuffer(MergeFixture.nineBlocks())
    buffer.perform(buffer.document.planChoosing([], in: buffer.blocks[5]))
    let start = buffer.document.range(of: buffer.blocks[5]).lowerBound

    buffer.type("one\ntwo\n", at: start)

    #expect(handwritten(in: buffer) == [start..<start + 8])
  }

  @Test func linesEndAtEveryBreakOfTheTextSystem() async throws {
    let session = try await merge(base: "a\nx\n", a: "a\ny\n", b: "a\nx\n")
    var buffer = ResultBuffer(session)

    buffer.type("1\r\n2\r3\u{2028}", at: 0)

    #expect(buffer.text == "1\r\n2\r3\u{2028}a\ny\n")
    #expect(handwritten(in: buffer) == [0..<7])
  }

  /// As many lines come from the sides as any pairing in order allows, and each has the text of
  /// the line it comes from, whatever the user types over a conflict.
  @Test func randomEditsKeepAsManyLinesOfTheSidesAsPossible() async throws {
    let seed: UInt64 = 42
    var generator = SplitMix64(seed: seed)
    var keptCount = 0
    for round in 0..<3_000 {
      let input = RandomMergeInput(using: &generator)
      var buffer = try await ResultBuffer(input.session(mode: .exact, strategy: .optimal))
      guard let conflict = buffer.blocks.first(where: { $0.kind == .conflict }) else { continue }
      var reference: [(text: String, role: Role)] = []
      for role in [Role.a, .b] {
        buffer.perform(buffer.document.planChoosing([role], in: conflict))
        reference += Self.lines(of: buffer.text(of: conflict)).map { ($0, role) }
        buffer.undo()
      }
      buffer.perform(buffer.document.planResolvingByHand(conflict).plan)
      let range = buffer.document.range(of: conflict)
      guard !range.isEmpty else { continue }
      // Lines of both sides in any order, repeated or left out, among lines of nobody; "ä" may
      // be one scalar or two.
      let vocabulary = reference.map(\.text) + ["l1", "a\u{308}3", "", "typed", "typed too"]
      let typed = (0..<Int.random(in: 1...12, using: &generator)).map { _ in
        (vocabulary.randomElement(using: &generator) ?? "")
          + (["\n", "\r\n", "\r", "\u{2028}"].randomElement(using: &generator) ?? "\n")
      }.joined()
      buffer.type(typed, replacing: range)

      let context = Comment(rawValue: "seed \(seed), round \(round), \(input), \([typed])")
      let text = buffer.text(of: conflict)
      let origins = buffer.document.lineOrigins(of: buffer.text).filter {
        buffer.document.range(of: conflict).contains($0.range.lowerBound)
      }
      let lines = Self.lines(of: text)
      try #require(origins.count == lines.count, context)
      var rest = reference[...]
      for (line, origin) in zip(lines, origins) where !origin.roles.isEmpty {
        let index = rest.firstIndex { $0.text == line && origin.roles.contains($0.role) }
        rest = try rest[(#require(index, context) + 1)...]
      }
      let kept = origins.count { !$0.roles.isEmpty }
      let removed = lines.difference(from: reference.map(\.text)).removals.count
      try #require(kept == reference.count - removed, context)
      keptCount += kept
    }
    #expect(keptCount > 1_000)
  }

  /// The lines of `text`, without their breaks.
  private static func lines(of text: String) -> [String] {
    var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    if lines.last?.isEmpty == true {
      lines.removeLast()
    }
    return lines.map(String.init)
  }

  /// The parts of the result text of `buffer` that were typed by hand, joined where they touch.
  private func handwritten(in buffer: ResultBuffer) -> [Range<Int>] {
    var ranges: [Range<Int>] = []
    for origin in buffer.document.lineOrigins(of: buffer.text) where origin.roles.isEmpty {
      if let last = ranges.last, last.upperBound == origin.range.lowerBound {
        ranges[ranges.count - 1] = last.lowerBound..<origin.range.upperBound
      } else {
        ranges.append(origin.range)
      }
    }
    return ranges
  }
}
