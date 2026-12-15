import Foundation
import MergeModel
import Testing

struct SideTests {
  @Test func theSidesAreAAndBAndTheBaseIsNoSide() {
    #expect(Side(.a) == .a)
    #expect(Side(.b) == .b)
    #expect(Side(.base) == nil)
    #expect(Side.a.role == .a)
    #expect(Side.b.role == .b)
  }

  @Test func theOtherSideOfEachSideIsTheOneAcross() {
    #expect(Side.a.other == .b)
    #expect(Side.b.other == .a)
  }

  @Test func everyInputsHaveAValueOnEachSide() {
    let inputs = Session.Inputs(base: "base", a: "a", b: "b")

    #expect(inputs[Side.a] == "a")
    #expect(inputs[Side.b] == "b")
  }

  @Test func aCopyGoesToTheOtherSide() async throws {
    let session = try await Session.diff(
      old: SourceFile(bytes: Data("one\n".utf8), label: "old"),
      new: SourceFile(bytes: Data("two\n".utf8), label: "new"))

    #expect(ChangeCopy(allChangesFrom: .a).target == .b)
    #expect(ChangeCopy(block: session.blocks[0], from: .b).target == .a)
  }
}
