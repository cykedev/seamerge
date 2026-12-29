import SyntaxKit
import Testing

/// Lexing a text whose tokens nobody needs any longer, as once its window has closed: it ends
/// early, which the tests tell by how many lines it asked for.
struct CancelledLexingTests {
  private let swift = LanguageDescription(fileName: "a.swift")

  @Test func lexingEndsWithTheLineAtWhichItsTaskIsCancelled() async {
    let language = swift
    let (asked, lexed) = await Task {
      var asked = 0
      let lines = sequence(first: 1) { $0 < 100_000 ? $0 + 1 : nil }.lazy.map { line in
        asked = line
        if line == 1000 {
          withUnsafeCurrentTask { $0?.cancel() }
        }
        return "let a = \(line)"
      }
      let lexed = LexedText(language: language, lines: lines)
      return (asked, lexed.lineCount)
    }.value

    #expect(asked == 1000)
    #expect(lexed == 999)
  }

  /// Typing lexes at once, whatever becomes of the task it runs in: a text that is shown keeps
  /// the tokens of all its lines.
  @Test func changedLinesAreLexedInACancelledTaskToo() async {
    let language = swift
    let relexed = await Task {
      var lines = ["let a = 1", "let b = 2", "let c = 3"]
      var lexed = LexedText(language: language, lines: lines)
      withUnsafeCurrentTask { $0?.cancel() }
      lines[0] = "/* let a = 1"
      let range = lexed.replaceLines(in: 0..<1, withLineCount: 1) { lines[$0] }
      return (range, lexed.lineCount)
    }.value

    #expect(relexed.0 == 0..<3)
    #expect(relexed.1 == 3)
  }
}
