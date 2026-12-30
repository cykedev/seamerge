import Foundation
import RandomTestSupport
import Testing

@testable import ByteCompare

@Suite(.timeLimit(.minutes(3)))
struct BlockAnchorTests {
  @Test func blocksThatOccurAgainInTheOldFileAnchorNothing() throws {
    var random = SplitMix64(seed: 1)
    let bytes = SamplePairs.noise(500, using: &random)

    #expect(try anchors(from: bytes + bytes, to: bytes).isEmpty)
    #expect(try anchors(from: bytes, to: bytes + bytes).map(\.new) == [0, 500])
  }

  /// Without an end to them, the anchors of a large file of zeros would take more memory than the
  /// file.
  @Test func blockThatFillsTheNewFileAnchorsOnlyAFewPlaces() throws {
    let zeros = [UInt8](repeating: 0, count: BlockAnchor.shortestBlock)

    #expect(
      try anchors(
        from: [1] + zeros + [2], to: Array(repeating: zeros + [3], count: 5000).flatMap(\.self)
      ).count < 100)
  }

  /// Stretches of 20 to 59 bytes in the opposite order: a list for a few of them keeps the longest,
  /// wherever they lie.
  @Test(arguments: [1, 5, 10])
  func fullListKeepsTheLongestAnchors(limit: Int) throws {
    var random = SplitMix64(seed: 2)
    let stretches = (20..<60).map { SamplePairs.noise($0, using: &random) }
    let mixed = stretches.shuffled(using: &random)
    let (pair, gap) = Self.whole(mixed.flatMap(\.self), mixed.reversed().flatMap(\.self))

    #expect(try BlockAnchor.anchors(in: gap, of: pair, limit: .max, part: 0..<1).count == 40)
    let anchors = try BlockAnchor.anchors(in: gap, of: pair, limit: limit, part: 0..<1)

    #expect(anchors.count <= limit)
    #expect(anchors.map(\.new) == anchors.map(\.new).sorted())
    #expect(limit == 1 || anchors.contains { $0.count >= 59 })
  }

  /// The bytes before a block that two anchors hold on to do not keep them apart.
  @Test func anchorsThatShareBytesBeforeABlockFollowOneAnother() throws {
    let first = BlockAnchor(old: 0, new: 0, count: 100, lead: 0)
    let second = BlockAnchor(old: 80, new: 200, count: 90, lead: 30)

    #expect(try AnchorChain(of: [first, second]).anchors.map(\.new) == [0, 200])
  }

  /// Each of these walks may lead through a gigabyte, or a million places or changes.
  @Test func everyWalkThroughTheFilesEndsOnceItsTaskIsCancelled() async {
    let bytes = [UInt8](repeating: 0, count: 1000)
    await Task {
      withUnsafeCurrentTask { $0?.cancel() }
      let (pair, gap) = Self.whole(bytes, bytes)
      #expect(throws: CancellationError.self) {
        try pair.equalCount(fromOld: 0, new: 0, limit: 1000)
      }
      #expect(throws: CancellationError.self) {
        try pair.equalCount(beforeOld: 1000, new: 1000, limit: 1000)
      }
      #expect(throws: CancellationError.self) { try pair.forEachEqualStretch(in: gap) { _ in } }
      #expect(throws: CancellationError.self) {
        try BlockAnchor.anchors(in: gap, of: pair, limit: .max, part: 0..<1)
      }
      let anchor = BlockAnchor(old: 0, new: 0, count: 16, lead: 0)
      #expect(throws: CancellationError.self) { try AnchorChain(of: [anchor, anchor]) }
      let insertion = ByteChange(old: 500..<500, new: 500..<510)
      #expect(throws: CancellationError.self) {
        try InsertionPlacer(pair: pair).placed([insertion])
      }
    }.value
  }

  private func anchors(from old: [UInt8], to new: [UInt8]) throws -> [BlockAnchor] {
    let (pair, gap) = Self.whole(old, new)
    return try BlockAnchor.anchors(in: gap, of: pair, limit: .max, part: 0..<1)
  }

  /// The files `old` and `new`, and the gap that covers both as a whole.
  private static func whole(_ old: [UInt8], _ new: [UInt8]) -> (BytePair, ByteGap) {
    (
      BytePair(old: ByteSource(Data(old)), new: ByteSource(Data(new))),
      ByteGap(old: 0..<old.count, new: 0..<new.count)
    )
  }
}
