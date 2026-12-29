import Foundation
import RandomTestSupport
import Testing

@testable import ByteCompare

@Suite(.timeLimit(.minutes(1)))
struct ByteComparisonTests {
  // MARK: Any two files

  /// The new file follows from the old one and the changes, the changes keep their distance, and
  /// the bytes counted as equal are.
  @Test(arguments: 0..<12, [ByteAlignment.insertedBytes, .offset])
  func newFileFollowsFromTheOldOneAndTheChanges(seed: UInt64, alignment: ByteAlignment) async throws
  {
    var random = SplitMix64(seed: seed)
    for round in 0..<25 {
      let pair = SamplePairs.random(using: &random)
      let comparison = try await compare(pair, alignment: alignment)
      try check(comparison, of: pair, "seed \(seed), round \(round)")
    }
  }

  /// Each byte faces the one at the same offset: a change begins and ends with bytes that differ,
  /// or with the rest of the longer file.
  @Test(arguments: 0..<12)
  func changesByOffsetAreThoseFoundByteByByte(seed: UInt64) async throws {
    var random = SplitMix64(seed: seed)
    for round in 0..<100 {
      let pair = SamplePairs.random(using: &random, longest: 60)
      let common = min(pair.old.count, pair.new.count)
      var expected: [ByteChange] = []
      func add(_ change: ByteChange) {
        if let last = expected.last, change.old.lowerBound - last.old.upperBound < 16 {
          expected[expected.count - 1] = ByteChange(
            old: last.old.lowerBound..<change.old.upperBound,
            new: last.new.lowerBound..<change.new.upperBound)
        } else {
          expected.append(change)
        }
      }
      for offset in 0..<common where pair.old[offset] != pair.new[offset] {
        add(ByteChange(old: offset..<offset + 1, new: offset..<offset + 1))
      }
      if pair.old.count != pair.new.count {
        add(ByteChange(old: common..<pair.old.count, new: common..<pair.new.count))
      }

      let comparison = try await compare(pair, alignment: .offset)

      #expect(comparison.changes == expected, "seed \(seed), round \(round)")
    }
  }

  /// With room for a few anchors only, the alignment may be coarser, but never wrong.
  @Test(arguments: [1, 2, 7])
  func fewAnchorsStillGiveTheNewFile(anchorCount: Int) async throws {
    var limits = ByteComparison.Limits()
    limits.anchorCount = anchorCount
    var random = SplitMix64(seed: UInt64(anchorCount))
    for round in 0..<40 {
      let pair = SamplePairs.random(using: &random)
      try check(
        try await compare(pair, limits: limits), of: pair, "\(anchorCount) anchors, round \(round)")
    }
  }

  @Test func filesLongerThanWhatIsReadAtOnce() async throws {
    var random = SplitMix64(seed: 1)
    let old = SamplePairs.noise(700_000, using: &random)
    var new = old
    new[650_000] ^= 1
    new.removeSubrange(400_000..<400_100)
    new.insert(contentsOf: SamplePairs.noise(300_000, using: &random), at: 262_140)

    let pair = SamplePair(old: old, new: new)
    let comparison = try await compare(pair)

    try check(comparison, of: pair)
    #expect(
      comparison.changes == [
        ByteChange(old: 262_140..<262_140, new: 262_140..<562_140),
        ByteChange(old: 400_000..<400_100, new: 700_000..<700_000),
        ByteChange(old: 650_000..<650_001, new: 949_900..<949_901),
      ])
  }

  // MARK: Files as they occur

  @Test(arguments: [ByteAlignment.insertedBytes, .offset])
  func identicalFilesHaveNoChanges(alignment: ByteAlignment) async throws {
    for bytes in [[], [1, 2, 3], SamplePairs.records(1000)] {
      let comparison = try await compare(
        SamplePair(old: bytes, new: bytes), alignment: alignment)
      #expect(comparison.changes.isEmpty)
      #expect(comparison.unchangedByteCount == bytes.count)
      #expect(!comparison.changesCoverAlmostEverything)
    }
  }

  @Test func emptyFileGainsAllBytes() async throws {
    let comparison = try await compare(SamplePair(old: [], new: SamplePairs.records(10)))
    #expect(comparison.changes == [ByteChange(old: 0..<0, new: 0..<320)])
    #expect(!comparison.changesCoverAlmostEverything)
  }

  @Test func byteInsertedAtTheStartIsOneChange() async throws {
    var random = SplitMix64(seed: 2)
    let old = SamplePairs.noise(50_000, using: &random)
    let pair = SamplePair(old: old, new: [old[0] ^ 1] + old)

    #expect(try await compare(pair).changes == [ByteChange(old: 0..<0, new: 0..<1)])
    let byOffset = try await compare(pair, alignment: .offset)
    #expect(byOffset.changes == [ByteChange(old: 0..<50_000, new: 0..<50_001)])
    #expect(byOffset.changesCoverAlmostEverything)
  }

  @Test func bytesInsertedAndRemovedAreTwoChangesInAFileOfTheSameLength() async throws {
    var random = SplitMix64(seed: 3)
    let old = SamplePairs.noise(60_000, using: &random)
    var new = old
    new.removeSubrange(40_000..<40_012)
    new.insert(contentsOf: [UInt8](repeating: 0, count: 12), at: 10_000)

    #expect(
      try await compare(SamplePair(old: old, new: new)).changes == [
        ByteChange(old: 10_000..<10_000, new: 10_000..<10_012),
        ByteChange(old: 40_000..<40_012, new: 40_012..<40_012),
      ])
  }

  @Test func changedRecordsOfATableAreAChangeEach() async throws {
    let old = SamplePairs.records(4000)
    var new = old
    for record in [100, 2000, 3999] {
      new.replaceSubrange(record * 32 + 10..<record * 32 + 14, with: "ABCD".utf8)
    }

    #expect(
      try await compare(SamplePair(old: old, new: new)).changes.map(\.old)
        == [3210..<3214, 64_010..<64_014, 127_978..<127_982])
  }

  @Test func movedStretchIsRemovedAndInserted() async throws {
    var random = SplitMix64(seed: 4)
    let old = SamplePairs.noise(90_000, using: &random)
    let new = Array(old[..<10_000] + old[30_000..<70_000] + old[10_000..<30_000] + old[70_000...])
    let pair = SamplePair(old: old, new: new)
    let comparison = try await compare(pair)

    try check(comparison, of: pair)
    #expect(comparison.changes.count == 2)
    #expect(comparison.unchangedByteCount == 70_000)
  }

  @Test func byteInsertedIntoARepeatingTableIsOneChange() async throws {
    let old = (0..<100_000).map { UInt8($0 % 128) }
    var new = old
    new.insert(200, at: 50_003)

    #expect(
      try await compare(SamplePair(old: old, new: new)).changes
        == [ByteChange(old: 50_003..<50_003, new: 50_003..<50_004)])
  }

  /// Five equal stretches lie between six insertions, each shorter than a shift costs, so that
  /// one division of the gap finds one of them; the next ones find all but the last, which is not
  /// worth another one.
  @Test func shortStretchesBetweenInsertionsAreFoundOneAfterTheOther() async throws {
    var random = SplitMix64(seed: 21)
    let old = SamplePairs.noise(10_000, using: &random)
    var new = Array(old[..<5000])
    for start in stride(from: 5000, to: 5144, by: 24) {
      new += SamplePairs.noise(3, using: &random) + old[start..<start + 24]
    }
    new += old[5144...]
    let pair = SamplePair(old: old, new: new)
    let comparison = try await compare(pair)

    try check(comparison, of: pair)
    #expect(
      comparison.changes.map(\.old) == [
        5000..<5000, 5024..<5024, 5048..<5048, 5072..<5072, 5096..<5120,
      ])
  }

  /// A file in an archive of blocks of 512 bytes grew: its length in the header, its text, and the
  /// zeros after it differ, and the files after it are found.
  @Test func grownFileInAnArchiveLeavesTheFilesAfterItEqual() async throws {
    var random = SplitMix64(seed: 5)
    let files = (0..<3).map { _ in SamplePairs.noise(20_480, kinds: 90, using: &random) }
    func archive(_ text: [UInt8]) -> [UInt8] {
      [files[0], text, files[1], files[2]].flatMap { content in
        let header = "file \(content.count)".utf8.map(\.self)
        let padding = 512 - content.count % 512
        return header + [UInt8](repeating: 0, count: 512 - header.count) + content
          + [UInt8](repeating: 0, count: padding)
      }
    }
    let text = SamplePairs.noise(3000, kinds: 90, using: &random)
    let added = SamplePairs.noise(800, kinds: 90, using: &random)
    let pair = SamplePair(old: archive(text), new: archive(text + added))
    let comparison = try await compare(pair)

    try check(comparison, of: pair)
    #expect(comparison.changes.count <= 4)
    #expect(comparison.unchangedByteCount > pair.old.count - 600)
  }

  @Test func changesInZerosAreFound() async throws {
    let old = [UInt8](repeating: 0, count: 200_000)
    var changed = old
    changed[123_456] = 1
    var grown = old
    grown.insert(contentsOf: [UInt8](repeating: 0, count: 12), at: 0)

    #expect(
      try await compare(SamplePair(old: old, new: changed)).changes
        == [ByteChange(old: 123_456..<123_457, new: 123_456..<123_457)])
    #expect(try await compare(SamplePair(old: old, new: grown)).changes.map(\.new.count) == [12])
  }

  /// Hardly any block of zeros occurs once, so one shift for the whole file has to tell how the
  /// files lie.
  @Test func changesInZerosStayFewAfterInsertedBytes() async throws {
    var random = SplitMix64(seed: 13)
    let old = [UInt8](repeating: 0, count: 300_000)
    var new = old
    for _ in 0..<60 {
      new[Int.random(in: new.indices, using: &random)] = 1
    }
    new.insert(contentsOf: [7, 7, 7, 7, 7], at: 150_050)
    let pair = SamplePair(old: old, new: new)
    let comparison = try await compare(pair)

    try check(comparison, of: pair)
    #expect(comparison.changes.count <= 61)
    #expect(comparison.unchangedByteCount >= 299_900)
  }

  /// Every record changed, so that hardly any block of the old file is left in the new one, and
  /// one was inserted.
  @Test func recordsThatAllChangedFaceTheirSuccessorsAfterAnInsertedOne() async throws {
    let old = SamplePairs.records(4000)
    var new = SamplePairs.records(4000, from: 1 << 40, step: 3)
    new.insert(contentsOf: [UInt8](repeating: 0xFF, count: 32), at: 2000 * 32)
    let pair = SamplePair(old: old, new: new)
    let comparison = try await compare(pair)

    try check(comparison, of: pair)
    #expect(comparison.unchangedByteCount > old.count * 7 / 10)
  }

  @Test func filesComparedByOffsetDifferWhereTheirBytesDoAndInTheRestOfTheLongerOne() async throws {
    var random = SplitMix64(seed: 16)
    let old = SamplePairs.noise(3000, using: &random)
    var new = old + SamplePairs.noise(500, using: &random)
    new[1000] ^= 1

    let comparison = try await compare(SamplePair(old: old, new: new), alignment: .offset)

    #expect(comparison.alignment == .offset)
    #expect(
      comparison.changes == [
        ByteChange(old: 1000..<1001, new: 1000..<1001),
        ByteChange(old: 3000..<3000, new: 3000..<3500),
      ])
  }

  // MARK: Changes that cover almost everything

  /// An archive with one compressed file, whose text begins with another word.
  @Test(arguments: [ByteAlignment.insertedBytes, .offset])
  func changesOfAnArchiveCoverItAfterASmallEdit(alignment: ByteAlignment) async throws {
    func archive(_ first: String) throws -> [UInt8] {
      var random = SplitMix64(seed: 6)
      let words = ["table", "of", "prices", "for", "each", "region", "and", "year"]
      let text = (0..<40_000).map { _ in
        "\(words.randomElement(using: &random) ?? "") \(Int.random(in: 0..<900, using: &random))"
      }
      let data = Data(([first] + text).joined(separator: " ").utf8)
      return [0x50, 0x4B, 3, 4] + Array(try (data as NSData).compressed(using: .zlib) as Data)
        + "PK prices.txt".utf8
    }
    let pair = SamplePair(old: try archive("one"), new: try archive("another"))
    let comparison = try await compare(pair, alignment: alignment)

    try check(comparison, of: pair)
    #expect(comparison.changesCoverAlmostEverything)
  }

  @Test func filesWithNothingInCommonAreOneChange() async throws {
    var random = SplitMix64(seed: 7)
    let pair = SamplePair(
      old: SamplePairs.noise(100_000, using: &random),
      new: SamplePairs.noise(120_000, using: &random))
    let comparison = try await compare(pair)

    #expect(comparison.changes == [ByteChange(old: 0..<100_000, new: 0..<120_000)])
    #expect(comparison.changesCoverAlmostEverything)
  }

  /// In each record of eight bytes one byte changed, and a record was added: most bytes are the
  /// same, but too few in a row to lie between two changes.
  @Test(arguments: [ByteAlignment.insertedBytes, .offset])
  func changesOfATableWithAnEditInEveryRecordCoverIt(alignment: ByteAlignment) async throws {
    var random = SplitMix64(seed: 8)
    let old = SamplePairs.noise(80_000, using: &random)
    let changed = old.enumerated().map {
      $0.offset.isMultiple(of: 8) ? $0.element ^ 1 : $0.element
    }
    let pair = SamplePair(old: old, new: changed + SamplePairs.noise(8, using: &random))
    let comparison = try await compare(pair, alignment: alignment)

    try check(comparison, of: pair)
    #expect(comparison.changes == [ByteChange(old: 0..<80_000, new: 0..<80_008)])
    #expect(comparison.changesCoverAlmostEverything)
  }

  /// The smaller file counts, whichever it is: a sixth of it lies between the changes, a sixtieth
  /// of the other one.
  @Test func changesOfAFileThatGrewDoNotCoverIt() async throws {
    var random = SplitMix64(seed: 17)
    let small = SamplePairs.noise(6000, using: &random)
    let large =
      SamplePairs.noise(30_000, using: &random) + small[2000..<3000]
      + SamplePairs.noise(29_000, using: &random)
    let extended = small + SamplePairs.noise(90_000, using: &random)

    for (old, new) in [(small, large), (large, small)] {
      #expect(try await !compare(SamplePair(old: old, new: new)).changesCoverAlmostEverything)
    }
    for alignment in [ByteAlignment.insertedBytes, .offset] {
      let comparison = try await compare(
        SamplePair(old: small, new: extended), alignment: alignment)
      #expect(comparison.changes == [ByteChange(old: 6000..<6000, new: 6000..<96_000)])
      #expect(!comparison.changesCoverAlmostEverything)
    }
  }

  @Test func filesOfAFewBytesAreTooShortToSaySo() async throws {
    var random = SplitMix64(seed: 18)
    let other = SamplePairs.noise(9000, using: &random)
    for (count, covers) in [(1, false), (255, false), (256, true)] {
      let old = SamplePairs.noise(count, using: &random)
      for alignment in [ByteAlignment.insertedBytes, .offset] {
        let comparison = try await compare(SamplePair(old: old, new: other), alignment: alignment)
        #expect(comparison.changesCoverAlmostEverything == covers, "\(count) bytes, \(alignment)")
      }
    }
    #expect(
      try await !compare(SamplePair(old: [1], new: [2])).changesCoverAlmostEverything)
  }

  // MARK: Large files

  @Test func filesLongerThanTheLimitAreComparedByOffset() async throws {
    var limits = ByteComparison.Limits()
    limits.alignableByteCount = 1000
    var random = SplitMix64(seed: 19)
    let bytes = SamplePairs.noise(1000, using: &random)
    let longer = [bytes[0] ^ 1] + bytes

    let aligned = try await compare(
      SamplePair(old: bytes, new: Array(longer.dropLast())), limits: limits)
    #expect(aligned.alignment == .insertedBytes)
    for pair in [SamplePair(old: bytes, new: longer), SamplePair(old: longer, new: bytes)] {
      #expect(try await compare(pair, limits: limits).alignment == .offset)
    }
  }

  /// A byte in every 64 changed: joined, the changes cover the whole file, of which most is the
  /// same, so that only their number tells something.
  @Test(arguments: [ByteAlignment.insertedBytes, .offset])
  func joinedChangesNeverCoverAlmostEverything(alignment: ByteAlignment) async throws {
    var limits = ByteComparison.Limits()
    limits.changeCount = 10
    var random = SplitMix64(seed: 22)
    let old = SamplePairs.noise(64_000, using: &random)
    let new = old.enumerated().map { $0.offset % 64 == 5 ? $0.element ^ 1 : $0.element }
    let comparison = try await compare(
      SamplePair(old: old, new: new), alignment: alignment, limits: limits)

    #expect(comparison.joinsNearbyChanges && comparison.unchangedByteCount < 6400)
    #expect(!comparison.changesCoverAlmostEverything)
  }

  /// The blocks of a table in a new order fill the list of anchors before the long content that
  /// follows them is met, which is worth more than all of them.
  @Test func contentBehindMoreShortStretchesThanTheLimitIsStillFound() async throws {
    var limits = ByteComparison.Limits()
    limits.anchorCount = 50
    var random = SplitMix64(seed: 23)
    let content = SamplePairs.noise(20_000, using: &random)
    let blocks = (0..<500).map { _ in SamplePairs.noise(16, using: &random) }
    let pair = SamplePair(
      old: content + blocks.flatMap(\.self),
      new: blocks.shuffled(using: &random).flatMap(\.self) + content)
    let comparison = try await compare(pair, limits: limits)

    try check(comparison, of: pair)
    #expect(
      comparison.changes == [
        ByteChange(old: 0..<0, new: 0..<8000),
        ByteChange(old: 20_000..<28_000, new: 28_000..<28_000),
      ])
  }

  @Test func moreChangesThanTheLimitJoinTheClosest() async throws {
    var limits = ByteComparison.Limits()
    limits.changeCount = 3
    var random = SplitMix64(seed: 20)
    let old = SamplePairs.noise(5000, using: &random)
    var new = old
    for offset in [100, 2000, 4000] { new[offset] ^= 1 }

    for alignment in [ByteAlignment.insertedBytes, .offset] {
      let apart = try await compare(
        SamplePair(old: old, new: new), alignment: alignment, limits: limits)
      #expect(!apart.joinsNearbyChanges && apart.changes.count == 3)
    }
    new[4040] ^= 1
    for alignment in [ByteAlignment.insertedBytes, .offset] {
      let joined = try await compare(
        SamplePair(old: old, new: new), alignment: alignment, limits: limits)
      #expect(joined.joinsNearbyChanges)
      #expect(!joined.changesCoverAlmostEverything)
      #expect(joined.changes.map(\.old) == [100..<101, 2000..<2001, 4000..<4041])
    }
  }

  // MARK: Where changes lie

  @Test(arguments: [1, 15, 16, 17])
  func changesWithFewerThanSixteenEqualBytesBetweenThemAreOne(distance: Int) async throws {
    var random = SplitMix64(seed: 9)
    let old = SamplePairs.noise(1000, using: &random)
    var new = old
    new[500] ^= 1
    new[501 + distance] ^= 1

    for alignment in [ByteAlignment.insertedBytes, .offset] {
      let changes = try await compare(SamplePair(old: old, new: new), alignment: alignment).changes
      #expect(changes.count == (distance < 16 ? 1 : 2), "\(alignment)")
    }
  }

  @Test(arguments: [true, false])
  func insertionThatFitsInSeveralPlacesTakesTheRoundestOffset(isInsertion: Bool) async throws {
    var random = SplitMix64(seed: 10)
    let (head, tail) = (
      SamplePairs.noise(1000, using: &random), SamplePairs.noise(1000, using: &random)
    )
    let short = head + [UInt8](repeating: 0, count: 100) + tail
    let long = head + [UInt8](repeating: 0, count: 140) + tail
    let pair = isInsertion ? SamplePair(old: short, new: long) : SamplePair(old: long, new: short)

    let change = try #require(try await compare(pair).changes.first)

    // Between 1000 and 1100, 1024 has the most trailing zeros.
    #expect(change.old.lowerBound == 1024 && change.new.lowerBound == 1024)
  }

  /// Between changes at 1010 and 1200, an insertion that fits anywhere in the zeros there keeps
  /// its distance to both, although 1024 would be the roundest offset.
  @Test(arguments: [(found: 1100, placed: 1152), (found: 1170, placed: 1152)])
  func insertionMovesNoCloserToOtherChangesThanSixteenBytes(found: Int, placed: Int) throws {
    let old = [UInt8](repeating: 0, count: 2000)
    var new = old
    new[1010] = 1
    new.insert(contentsOf: [0, 0, 0, 0, 0], at: found)
    new[1205] = 1
    let changes = [
      ByteChange(old: 1010..<1011, new: 1010..<1011),
      ByteChange(old: found..<found, new: found..<found + 5),
      ByteChange(old: 1200..<1201, new: 1205..<1206),
    ]
    let placer = InsertionPlacer(
      pair: BytePair(old: ByteSource(Data(old)), new: ByteSource(Data(new))))

    #expect(try placer.placed(changes).map(\.old) == [1010..<1011, placed..<placed, 1200..<1201])
  }

  /// In zeros, an insertion at 5000 moves up to 4096 bytes: as far as 8192, but not back to zero,
  /// the roundest offset of all.
  @Test func insertionMovesUpToFourKilobytes() throws {
    let pair = BytePair(old: ByteSource(Data(count: 20_000)), new: ByteSource(Data(count: 20_005)))
    let insertion = ByteChange(old: 5000..<5000, new: 5000..<5005)

    #expect(
      try InsertionPlacer(pair: pair).placed([insertion])
        == [ByteChange(old: 8192..<8192, new: 8192..<8197)])
  }

  /// In a file of a fixed layout, bytes that are the same by chance elsewhere do not pull a field
  /// off the offset at which it stands in both files.
  @Test func fieldKeepsItsOffsetAgainstEqualBytesElsewhere() async throws {
    var random = SplitMix64(seed: 15)
    var old = SamplePairs.noise(6000, using: &random)
    var new = old
    new.replaceSubrange(3000..<3200, with: SamplePairs.noise(200, using: &random))
    new[10] ^= 1
    new[5990] ^= 1
    let elsewhere = SamplePairs.noise(30, using: &random)
    old.replaceSubrange(3010..<3040, with: elsewhere)
    new.replaceSubrange(3100..<3130, with: elsewhere)
    new.replaceSubrange(3060..<3080, with: old[3060..<3080])
    let pair = SamplePair(old: old, new: new)
    let comparison = try await compare(pair)

    try check(comparison, of: pair)
    #expect(
      comparison.changes.map(\.old) == [10..<11, 3000..<3060, 3080..<3200, 5990..<5991])
    #expect(comparison.changes.map(\.old) == comparison.changes.map(\.new))
  }

  /// A block that occurs once in the old file and everywhere in the new one finds no place for
  /// itself, and the blocks around it still find theirs.
  @Test func blockThatTheNewFileRepeatsEverywhereLeavesTheOthersTheirPlaces() async throws {
    var random = SplitMix64(seed: 11)
    let old =
      SamplePairs.noise(5000, using: &random) + [UInt8](repeating: 0, count: 24)
      + SamplePairs.noise(5000, using: &random)
    let zeros = [UInt8](repeating: 0, count: 40)
    let new = (0..<1000).flatMap { [UInt8(truncatingIfNeeded: $0) | 1] + zeros } + old
    let pair = SamplePair(old: old, new: new)
    let comparison = try await compare(pair)

    try check(comparison, of: pair)
    #expect(comparison.changes == [ByteChange(old: 0..<0, new: 0..<41_000)])
  }

  // MARK: Ending early

  @Test func cancelledComparisonEndsWithoutAResult() async throws {
    var random = SplitMix64(seed: 12)
    let old = ByteSource(Data(SamplePairs.noise(400_000, using: &random)))
    let new = ByteSource(Data(SamplePairs.noise(400_000, using: &random)))
    let comparison = Task { try await ByteComparison.compare(old, new) }
    comparison.cancel()

    await #expect(throws: CancellationError.self) { _ = try await comparison.value }
  }

  // MARK: Checks

  private func compare(
    _ pair: SamplePair, alignment: ByteAlignment = .insertedBytes,
    limits: ByteComparison.Limits = .standard
  ) async throws -> ByteComparison {
    try await ByteComparison.compare(
      ByteSource(Data(pair.old)), ByteSource(Data(pair.new)), alignment: alignment, limits: limits)
  }

  /// Checks all that holds for the comparison of any `pair`.
  private func check(
    _ comparison: ByteComparison, of pair: SamplePair, _ comment: Comment? = nil,
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    var rebuilt: [UInt8] = []
    var unchangedCount = 0
    var end = 0
    for (index, change) in comparison.changes.enumerated() {
      try #require(
        !change.old.isEmpty || !change.new.isEmpty, comment, sourceLocation: sourceLocation)
      let distance = change.old.lowerBound - end
      try #require(distance >= (index == 0 ? 0 : 16), comment, sourceLocation: sourceLocation)
      rebuilt += pair.old[end..<change.old.lowerBound]
      try #require(rebuilt.count == change.new.lowerBound, comment, sourceLocation: sourceLocation)
      rebuilt += pair.new[change.new]
      unchangedCount += distance
      end = change.old.upperBound
    }
    rebuilt += pair.old[end...]
    unchangedCount += pair.old.count - end
    #expect(rebuilt == pair.new, comment, sourceLocation: sourceLocation)
    #expect(
      comparison.unchangedByteCount == unchangedCount, comment, sourceLocation: sourceLocation)
  }
}
