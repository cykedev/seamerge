import ByteCompare
import Foundation
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// The rows of bytes that collapse, the names of the changes and their marks in the overview bar.
@Suite struct HexLayoutTests {
  /// The comparison of `old` with `new`.
  private static func compare(_ old: Data, _ new: Data) async throws -> ByteComparison {
    try await ByteComparison.compare(ByteSource(old), ByteSource(new))
  }

  /// `count` bytes with no two stretches alike.
  private static func bytes(_ count: Int) -> Data {
    Data((0..<count).map { UInt8(truncatingIfNeeded: $0 / 256 &+ $0 &* 7) })
  }

  /// Around the changes, three rows stay in view, as in text; at the ends of the file, none.
  @Test func longRunsCollapseBesideThreeRowsOfContext() async throws {
    let old = Self.bytes(1_024)
    var new = old
    new[512] ^= 1
    new[560] ^= 1

    let layout = HexLayout(try await Self.compare(old, new), width: 16)

    #expect(layout.rows.count == 64)
    #expect(layout.runs.map(\.rows) == [0..<29, 39..<64])
    #expect(layout.runs.map(\.changesBefore) == [0, 2])
    #expect(layout.runs.map(\.byteCount) == [464, 400])
  }

  @Test func sameFilesCollapseWhole() async throws {
    let layout = HexLayout(try await Self.compare(Self.bytes(1_000), Self.bytes(1_000)), width: 16)

    #expect(layout.runs.map(\.rows) == [0..<63])
    #expect(layout.runs.map(\.byteCount) == [1_000])
  }

  @Test func expandedRunStaysExpandedAsTheRowsGetNarrower() async throws {
    let old = Self.bytes(1_024)
    var new = old
    new[512] ^= 1
    let comparison = try await Self.compare(old, new)
    let (wide, narrow) = (HexLayout(comparison, width: 16), HexLayout(comparison, width: 8))
    var collapsing = HexCollapsing()

    collapsing.expand(wide.runs[0])

    #expect(narrow.runs.map(collapsing.hides) == [false, true])
    collapsing.expandAll()
    #expect(narrow.runs.map(collapsing.hides) == [false, false])
    collapsing.collapseAll()
    #expect(narrow.runs.map(collapsing.hides) == [true, true])
  }

  @Test func namesSayPlaceKindAndFirstBytes() {
    let text = HexChangeText(changes: [
      ByteChange(old: 0x10..<0x12, new: 0x10..<0x12),
      ByteChange(old: 0xAB0..<0xAB0, new: 0xAB0..<0xABC),
      ByteChange(old: 0xC00..<0xC01, new: 0xC0C..<0xC0C),
      ByteChange(old: 0xD00..<0xD0C, new: 0xD0B..<0xD0D),
    ])
    let bytes = { (range: Range<Int>) in range.map { UInt8(truncatingIfNeeded: $0) } }

    let names = text.changes.indices.map { text.name(of: $0, oldBytes: bytes, newBytes: bytes) }

    #expect(
      names == [
        "Change 1 of 4, offset 1 0, 2 bytes changed: 1 0, 1 1 to 1 0, 1 1",
        "Change 2 of 4, offset A B 0, 12 bytes added: B 0, B 1, B 2, B 3, and 8 more",
        "Change 3 of 4, offset C 0 0, 1 byte removed: 0 0",
        "Change 4 of 4, offset D 0 0, 12 bytes replaced by 2: 0 0, 0 1, 0 2, 0 3, and 8 more to 0 B, 0 C",
      ])
    #expect(
      text.name(of: 1, oldBytes: bytes) { _ in nil }
        == "Change 2 of 4, offset A B 0, 12 bytes added")
  }

  /// More changes than the bar has places share marks, each of which leads to its first change.
  @Test func overviewKeepsFewMarksHoweverManyChanges() async throws {
    let old = Self.bytes(1_000_000)
    var new = old
    for offset in stride(from: 0, to: old.count, by: 64) {
      new[offset] ^= 1
    }
    let layout = HexLayout(try await Self.compare(old, new), width: 16)
    try #require(layout.changes.count == 15_625)

    let overview = HexOverview(
      layout, leadingStyle: .tinted(.a), trailingStyle: .tinted(.b),
      text: HexChangeText(changes: layout.changes))

    #expect(overview.marks.count <= 2 * 2_017)
    #expect(overview.block(ofChange: 0) == 0)
    let last = overview.block(ofChange: 15_624)
    #expect(last == overview.marks.last?.block)
    #expect(overview.change(ofBlock: last) <= 15_624)
    #expect(overview.marks.allSatisfy { !$0.rows.isEmpty })
    #expect(
      (0..<15_625).allSatisfy { change in
        overview.marks[2 * overview.block(ofChange: change)].rows.contains(
          layout.rows.rows(ofChange: change).lowerBound)
      })
  }
}
