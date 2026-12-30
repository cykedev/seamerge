import MergeModel
import Testing

@testable import SeamergeUI

/// What Copy makes of bytes and offsets.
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

  @Test func offsetsAreHexadecimalNumbers() {
    #expect(HexText.offset(of: 0xA84..<0xA85) == "0xA84")
    #expect(HexText.offset(of: 0xA84..<0xA86) == "0xA84-0xA85")
    #expect(HexText.offset(of: 0xA84..<0xA90) == "0xA84-0xA8F")
  }
}
