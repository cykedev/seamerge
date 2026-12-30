import MergeModel
import Testing

@testable import SeamergeUI

/// What Copy makes of bytes and offsets, and which offsets Go to Offset takes.
@Suite struct HexTextTests {
  @Test func bytesAreTwoDigitsEach() {
    #expect(HexText.digits(of: [0x5F, 0, 0x5F]) == "5F 00 5F")
    #expect(HexText.digits(of: []).isEmpty)
  }

  /// Text comes out as text, also beyond ASCII; what is none shows as the dot of the pane.
  @Test func charactersAreTheTextOfTheBytes() {
    #expect(HexText.characters(of: Array("Großer Arber\n".utf8)) == "Großer Arber\n")
    #expect(HexText.characters(of: [0x41, 0, 0x42, 0xFF, 0x43]) == "A·B·C")
    // Cut within a character.
    #expect(HexText.characters(of: Array("ß".utf8.dropFirst())) == "·")
  }

  @Test func offsetsAreWrittenAsTheyAreRead() {
    #expect(HexText.offset(of: 0xA84..<0xA85) == "0xA84")
    #expect(HexText.offset(of: 0xA84..<0xA86) == "0xA84-0xA85")
    #expect(HexText.offset(of: 0xA84..<0xA90) == "0xA84-0xA8F")
    #expect(HexText.offsets(in: HexText.offset(of: 0xA84..<0xA90)) == 0xA84...0xA8F)
  }

  @Test(arguments: [
    ("0xA84", 0xA84...0xA84), ("0XA84", 0xA84...0xA84), ("0xa84", 0xA84...0xA84),
    (" 0xA84 - 0xA8F ", 0xA84...0xA8F), ("10–20", 0x10...0x20), ("0", 0...0),
    // As the pane shows the offsets, also those of digits alone.
    ("3000", 0x3000...0x3000), ("0120", 0x120...0x120), ("A84", 0xA84...0xA84),
    ("0AB0-0ABB", 0xAB0...0xABB), ("0xAB0-ABB", 0xAB0...0xABB),
    ("0xFFFFFFFFFFFFFFFFF", Int.max...Int.max),
  ])
  func offsetsAreReadAsHexadecimalNumbers(text: String, offsets: ClosedRange<Int>) {
    #expect(HexText.offsets(in: text) == offsets)
  }

  @Test(arguments: [
    "", " ", "0x", "-5", "5-", "0xA8F-0xA84", "1-2-3", "12 34", "+5", "0x+5", "A8G", "１２",
  ])
  func anythingElseIsNoOffset(text: String) {
    #expect(HexText.offsets(in: text) == nil)
  }
}
