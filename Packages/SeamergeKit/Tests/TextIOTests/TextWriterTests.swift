import Foundation
import Testing
import TextBasics
import TextIO

struct TextWriterTests {
  @Test(arguments: LineEnding.allCases)
  func everyLineBreakBecomesTheChosenLineEnding(lineEnding: LineEnding) throws {
    let writer = TextWriter(encoding: .utf8, writesByteOrderMark: false, lineEnding: lineEnding)

    let bytes = try writer.encode("a\r\nb\nc\rd\n\re")

    let ending = lineEnding.string
    #expect(bytes == Data("a\(ending)b\(ending)c\(ending)d\(ending)\(ending)e".utf8))
  }

  @Test func finalLineBreakIsNeitherAddedNorRemoved() throws {
    let writer = TextWriter(encoding: .utf8, writesByteOrderMark: false, lineEnding: .crlf)

    #expect(try writer.encode("a\nb") == Data("a\r\nb".utf8))
    #expect(try writer.encode("a\nb\n") == Data("a\r\nb\r\n".utf8))
  }

  @Test(arguments: TextEncoding.unicodeEncodings)
  func byteOrderMarkPrecedesTheText(encoding: TextEncoding) throws {
    let writer = TextWriter(encoding: encoding, writesByteOrderMark: true, lineEnding: .lf)

    #expect(try writer.encode("😀\n") == fileBytes("😀\n", in: encoding, byteOrderMark: true))
    #expect(try writer.encode("") == Data(encoding.expectedByteOrderMark))
  }

  @Test func unrepresentableCharacterIsAnError() {
    let cases: [(TextEncoding, String)] = [
      (.windows1252, "Smile 😀"), (.isoLatin1, "5 €"), (.macRoman, "東京"),
    ]
    for (encoding, text) in cases {
      let writer = TextWriter(encoding: encoding, writesByteOrderMark: false, lineEnding: .lf)

      #expect(throws: TextIOError.unrepresentableText(encoding)) { try writer.encode(text) }
    }
  }
}
