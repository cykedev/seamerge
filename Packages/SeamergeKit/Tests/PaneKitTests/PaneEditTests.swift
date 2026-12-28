import PaneKit
import Testing

/// Where edits, one after the other, leave a text changed.
@Suite struct PaneEditTests {
  @Test func insertionAndRemovalLeaveTheirPlacesInTheTextAfterBoth() {
    let edits = [PaneEdit(range: 10..<14, text: ""), PaneEdit(range: 2..<2, text: "abc")]
    #expect(edits.changedRanges == [13..<13, 2..<5])
  }

  @Test func editsThatTouchLeaveOneRange() {
    let typing = [
      PaneEdit(range: 4..<4, text: "a"), PaneEdit(range: 5..<5, text: "b"),
      PaneEdit(range: 5..<6, text: ""), PaneEdit(range: 5..<5, text: "cd"),
    ]
    #expect(typing.changedRanges == [4..<7])
  }

  @Test func editAcrossEarlierOnesTakesThemIn() {
    let edits = [
      PaneEdit(range: 3..<4, text: "xyz"), PaneEdit(range: 20..<22, text: "q"),
      PaneEdit(range: 5..<9, text: "-"),
    ]
    #expect(edits.changedRanges == [17..<18, 3..<6])
  }

  @Test func noEditsChangeNothing() {
    #expect([PaneEdit]().changedRanges.isEmpty)
  }
}
