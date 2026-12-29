import Testing

@testable import ByteCompare

struct ByteChangeListTests {
  @Test func changesKeepToTheLimitWithTheClosestJoined() {
    var list = ByteChangeList(limit: 3)
    for start in [0, 100, 5000, 5100, 20_000] {
      list.add(ByteChange(old: start..<start + 1, new: start..<start + 1))
    }
    list.joinToLimit()

    #expect(list.isCoarse)
    #expect(list.changes.map(\.old) == [0..<101, 5000..<5101, 20_000..<20_001])
  }

  /// Within a change as long in both files, the bytes that differ can still be told.
  @Test func changesThatShiftTheBytesAfterThemJoinLast() {
    var list = ByteChangeList(limit: 2)
    list.add(ByteChange(old: 0..<0, new: 0..<5))
    list.add(ByteChange(old: 40..<41, new: 45..<46))
    list.add(ByteChange(old: 3000..<3001, new: 3005..<3006))
    list.joinToLimit()

    #expect(
      list.changes == [
        ByteChange(old: 0..<0, new: 0..<5), ByteChange(old: 40..<3001, new: 45..<3006),
      ])
  }

  @Test func moreChangesThanTwiceTheLimitJoinWhileTheyAreAdded() {
    var list = ByteChangeList(limit: 10)
    for number in 0..<1000 {
      list.add(ByteChange(old: number * 50..<number * 50 + 1, new: number * 50..<number * 50 + 1))
      #expect(list.changes.count < 20)
    }
  }

  @Test func asManyChangesAsTheLimitStayApart() {
    var list = ByteChangeList(limit: 2)
    list.add(ByteChange(old: 0..<1, new: 0..<1))
    list.add(ByteChange(old: 50..<50, new: 50..<50))
    list.add(ByteChange(old: 100..<101, new: 100..<101))
    list.joinToLimit()

    #expect(!list.isCoarse && list.changes.count == 2)
  }
}
