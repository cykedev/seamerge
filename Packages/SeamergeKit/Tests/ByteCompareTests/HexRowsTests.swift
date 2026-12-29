import Foundation
import RandomTestSupport
import Testing

@testable import ByteCompare

@Suite(.timeLimit(.minutes(1)))
struct HexRowsTests {
  /// Rows as the rules say them, laid out cell by cell.
  private func rowsCellByCell(
    changes: [ByteChange], oldCount: Int, newCount: Int, width: Int
  ) -> [[[Int?]]] {
    var cells: [(old: Int?, new: Int?)] = []
    var (old, new) = (0, 0)
    for change in changes + [ByteChange(old: oldCount..<oldCount, new: newCount..<newCount)] {
      while old < change.old.lowerBound {
        cells.append((old, new))
        (old, new) = (old + 1, new + 1)
      }
      for offset in 0..<max(change.old.count, change.new.count) {
        cells.append(
          (
            offset < change.old.count ? old + offset : nil,
            offset < change.new.count ? new + offset : nil
          ))
      }
      (old, new) = (change.old.upperBound, change.new.upperBound)
    }
    var rows: [[[Int?]]] = []
    var row: [[Int?]] = [[], []]
    for cell in cells {
      row[0].append(cell.old)
      row[1].append(cell.new)
      if row[0].count == width || cell.old.map({ ($0 + 1).isMultiple(of: width) }) == true {
        rows.append(row)
        row = [[], []]
      }
    }
    return row[0].isEmpty ? rows : rows + [row]
  }

  @Test(arguments: 0..<20, [8, 16])
  func rowsOfRandomChangesAreThoseLaidOutCellByCell(seed: UInt64, width: Int) {
    var random = SplitMix64(seed: seed)
    for round in 0..<20 {
      var changes: [ByteChange] = []
      var (old, new) = (0, 0)
      for _ in 0..<Int.random(in: 0...8, using: &random) {
        let equal = Int.random(in: changes.isEmpty ? 0...60 : 16...60, using: &random)
        let start = (old: old + equal, new: new + equal)
        old = start.old + Int.random(in: 0...40, using: &random)
        new = start.new + Int.random(in: old == start.old ? 1...40 : 0...40, using: &random)
        changes.append(ByteChange(old: start.old..<old, new: start.new..<new))
      }
      let tail = Int.random(in: 0...50, using: &random)
      let expected = rowsCellByCell(
        changes: changes, oldCount: old + tail, newCount: new + tail, width: width)

      let rows = HexRows(
        changes: changes, oldCount: old + tail, newCount: new + tail, width: width)

      #expect(rows.count == expected.count, "seed \(seed), round \(round)")
      #expect(
        (0..<rows.count).map { [rows[$0].old, rows[$0].new] } == expected,
        "seed \(seed), round \(round)")
    }
  }

  @Test func rowAfterAnInsertionIsShortSoThatTheNextBeginAtRoundOffsets() async throws {
    let old = Data((0..<48).map { UInt8($0) })
    let new = old[..<16] + Data([90, 91, 92, 93]) + old[16...]
    let rows = HexRows(
      try await ByteComparison.compare(ByteSource(old), ByteSource(new)), width: 16)

    #expect(rows.count == 4)
    #expect(rows[1].old == [nil, nil, nil, nil] + (16..<28).map { $0 })
    #expect(rows[1].new == (16..<32).map { $0 })
    #expect(rows[2].old == (28..<32).map { $0 })
    #expect(rows[3].old == (32..<48).map { $0 })
  }

  /// The last rows of a terabyte are found at once, without a row before them.
  @Test func filesLongerThanAnyMemoryHaveRows() {
    let count = 1 << 40
    let rows = HexRows(
      changes: [ByteChange(old: 5..<5, new: 5..<6)], oldCount: count, newCount: count + 1,
      width: 16)

    #expect(rows.count == count / 16 + 1)
    #expect(rows[rows.count - 1].old.first == count - 16)
    #expect(rows[rows.count - 1].new.last == count)
  }

  @Test func emptyFilesHaveNoRows() {
    #expect(HexRows(changes: [], oldCount: 0, newCount: 0, width: 16).count == 0)
  }
}
