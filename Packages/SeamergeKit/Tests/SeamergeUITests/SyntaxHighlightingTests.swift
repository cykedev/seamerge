import AppKit
import FolderCompareTestSupport
import MergeModel
import PaneKit
import RandomTestSupport
import SyntaxKit
import Testing
import TextBasics

@testable import FolderCompare
@testable import SeamergeUI

/// Coloring the code by its syntax: the window shows its lines before they are lexed, every pane
/// gets the tokens of its file in the background, and the tokens of the result follow typing and
/// commands as a full lex of its text would have them.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct SyntaxHighlightingTests {
  @Test func windowShowsItsLinesBeforeTheyAreLexed() async throws {
    let controller = try Windows.controller(for: try await SyntaxFixture.merge())

    for pane in Windows.panes(of: controller) {
      #expect(!pane.content.text.isEmpty)
      #expect(pane.syntaxProvider == nil)
    }
  }

  @Test func everyPaneGetsTheTokensOfItsFileInTheBackground() async throws {
    let controller = try Windows.controller(for: try await SyntaxFixture.merge())
    await SyntaxFixture.lexing(of: controller)

    for (role, pane) in controller.layout.sourcePanes {
      let text = try #require(controller.presentation.changes.session.inputs[role]?.text)
      try SyntaxFixture.expectTokens(of: pane, asInLexOf: text, "\(role)")
    }
    let result = try controller.mergeResult
    try SyntaxFixture.expectTokens(of: result, asInLexOf: result.content.text, "result")
    let keyword = try #require(result.syntaxProvider).tokens(inLine: 0).first
    #expect(keyword == PaneToken(range: 0..<6, kind: .keyword))
  }

  /// The line endings of Windows, throughout a file or in some of its lines, end a line for the
  /// lexer as they do for the pane.
  @Test(arguments: ["\n", "\r\n"])
  func linesOfAnyEndingKeepTheirOwnTokens(ending: String) async throws {
    let text = "import AppKit\r\nlet a = 1\(ending)// note\(ending)return\n"

    let lexed = await SessionSyntax.lex(text, as: LanguageDescription(fileName: "a.swift"))
    let tokens = SyntaxTokens(lexed)

    #expect(lexed.lineCount == 5)
    #expect(tokens.tokens(inLine: 0).first == PaneToken(range: 0..<6, kind: .keyword))
    #expect(tokens.tokens(inLine: 1).first == PaneToken(range: 0..<3, kind: .keyword))
    #expect(tokens.tokens(inLine: 2) == [PaneToken(range: 0..<7, kind: .comment)])
    #expect(tokens.tokens(inLine: 3) == [PaneToken(range: 0..<6, kind: .keyword)])
    #expect(tokens.tokens(inLine: 4).isEmpty)
  }

  /// A window that closes needs no colors any longer: its lexing is over at once, even while
  /// something still holds the window, and gives no pane tokens afterwards.
  @Test func closingTheWindowEndsTheLexingOfItsFiles() async throws {
    let controller = try Windows.controller(for: try await SyntaxFixture.merge())
    let syntax = controller.presentation.syntax
    #expect(syntax.isLexing)

    try #require(controller.window).close()

    #expect(!syntax.isLexing)
    #expect(syntax.resultTokens == nil)
  }

  /// The lexing of a text that gave way to another before it began does not lex it.
  @Test func lexingInACancelledTaskLexesNothing() async {
    let text = String(repeating: "let a = 1\n", count: 10_000)
    let lexing = Task {
      await SessionSyntax.lex(text, as: LanguageDescription(fileName: "a.swift")).lineCount
    }
    lexing.cancel()

    #expect(await lexing.value == 0)
  }

  /// The window leaves a file and comes back to it before the lexing that this ended is over:
  /// the few lines that one lexed of the same text are never taken for the tokens of the file.
  @Test func lexingOfAFileLeftAndShownAgainNeverGivesTheTokensOfItsFirstLinesAlone() async throws {
    let session = try await SyntaxFixture.merge()
    let other = try await SyntaxFixture.merge(firstLine: "import AppKit")
    let syntax = SessionSyntax(language: LanguageDescription(fileName: "a.swift"))
    var lineCounts: [Int] = []
    syntax.onLexed = { [unowned syntax] in
      lineCounts += syntax.sources.values.compactMap { $0.tokens?.lexed.lineCount }
    }

    // Nothing begins to lex before the test waits.
    syntax.lexInputs(of: session)
    let left = syntax.sources.values.compactMap(\.lexing)
    syntax.lexInputs(of: other)
    syntax.lexInputs(of: session)
    let shown = syntax.sources.values.compactMap(\.lexing)
    #expect(left.count == 3)
    #expect(shown.count == 3)
    for lexing in left + shown {
      await lexing.value
    }

    #expect(syntax.sources.values.compactMap { $0.tokens?.lexed.lineCount } == [4, 4, 4])
    #expect(Set(lineCounts) == [4])
  }

  /// The same for the result, whose lexing ends early as the user chooses another language.
  @Test func lexingOfTheResultInAFormerLanguageNeverGivesItsTokens() async throws {
    let rows = ResultPaneContent.rows(of: "import Foundation\nlet a = 1\n")
    let syntax = SessionSyntax(language: LanguageDescription(fileName: "a.swift"))
    var lineCounts: [Int] = []
    syntax.onLexed = { [unowned syntax] in
      lineCounts += [syntax.resultTokens?.lexed.lineCount].compactMap(\.self)
    }

    syntax.lexResult(rows)
    let former = try #require(syntax.resultLexing)
    syntax.language = LanguageDescription(fileName: "a.py")
    syntax.lexResult(rows)
    let current = try #require(syntax.resultLexing)
    await former.value
    await current.value

    #expect(syntax.resultTokens?.lexed.lineCount == 2)
    #expect(lineCounts == [2])
  }

  /// Going through files faster than they are lexed ends the lexing of those passed by, and
  /// never that of the file in view, also when the window comes back to it.
  @Test func filesPassedByQuicklyLeaveTheOneInViewItsColors() async throws {
    let folder = try SampleCollections.folder()
    let texts = (0..<3).map { file in
      (0..<2_000).map { "let value\($0) = \(file) // \($0)\n" }.joined()
    }
    let files = try texts.enumerated().map { index, text in
      try SampleCollections.file(
        "Sources/File\(index).swift", old: text, new: text + "return\n", number: index + 1,
        count: texts.count, in: folder)
    }
    let controller = try await Windows.controller(for: FileCollection(files: files))
    let window = try #require(controller.window)
    defer { window.close() }

    for step in [1, 1, -1, 1, -1, -1] {
      if step > 0 { controller.showNextFile(nil) } else { controller.showPreviousFile(nil) }
      await controller.fileLoad?.value
    }

    #expect(controller.collectionNavigator?.shownFile?.path == "Sources/File0.swift")
    try await Polling.until(
      { !controller.presentation.syntax.isLexing }, remaining: "the colors of the code")
    for (role, pane) in controller.layout.sourcePanes {
      let text = try #require(controller.presentation.changes.session.inputs[role]?.text)
      #expect(text.hasPrefix(texts[0]))
      try SyntaxFixture.expectTokens(of: pane, asInLexOf: text, "\(role)")
    }
  }

  @Test(arguments: Input.allCases)
  func typingInTheResultLexesItAgainAtOnce(input: Input) async throws {
    let controller = try Windows.controller(for: try await SyntaxFixture.merge())
    await SyntaxFixture.lexing(of: controller)
    let result = try controller.mergeResult
    let tokens = try #require(result.syntaxProvider)

    // An opening block comment at the start of the second line reaches to the end of the text.
    try controller.type("/*", over: 18..<18, with: input)
    #expect(result.syntaxProvider === tokens)
    try SyntaxFixture.expectTokens(of: result, asInLexOf: result.content.text, "after /*")

    try controller.type("*/\n", over: 21..<21, with: input)
    #expect(result.syntaxProvider === tokens)
    try SyntaxFixture.expectTokens(of: result, asInLexOf: result.content.text, "after */")
  }

  @Test func commandsAndUndoKeepTheTokensOfTheResult() async throws {
    let undoManager = UndoManager()
    let controller = try Windows.controller(
      for: try await SyntaxFixture.merge(), undoManager: undoManager)
    await SyntaxFixture.lexing(of: controller)
    let result = try controller.mergeResult
    let tokens = try #require(result.syntaxProvider)

    controller.resolveAllWithA(nil)
    #expect(result.syntaxProvider === tokens)
    try SyntaxFixture.expectTokens(of: result, asInLexOf: result.content.text, "resolved")

    undoManager.undo()
    #expect(result.syntaxProvider === tokens)
    try SyntaxFixture.expectTokens(of: result, asInLexOf: result.content.text, "undone")
  }

  @Test func rowsOfSeveralEditsAreThoseOfTheTextTheyLeave() throws {
    let seed: UInt64 = 1913
    var generator = SplitMix64(seed: seed)
    let pieces = ["", "x", "\n", "ab\n", "\n\n", "cd"]
    for round in 0..<300 {
      var text = (0..<6).map { _ in pieces.randomElement(using: &generator) ?? "" }.joined()
      let before = ResultPaneContent.rows(of: text + "\n").starts
      var edits: [PaneEdit] = []
      for _ in 0..<Int.random(in: 1...4, using: &generator) {
        let length = text.utf16.count
        let lower = Int.random(in: 0...length, using: &generator)
        let upper = Int.random(in: lower...min(length, lower + 4), using: &generator)
        let inserted = pieces.randomElement(using: &generator) ?? ""
        edits.append(PaneEdit(range: lower..<upper, text: inserted))
        text.replaceUTF16Range(lower..<upper, with: inserted)
      }
      let change = try #require(SessionSyntax.rowChange(of: edits, from: before))
      let after = ResultPaneContent.rows(of: text + "\n").starts
      #expect(change.starts == after, "seed \(seed), round \(round)")
      #expect(
        before.lineCount - change.oldRows.count + change.newRowCount == after.lineCount,
        "seed \(seed), round \(round)")
    }
  }

  @Test func fileOfAnUnknownLanguageHasNoTokens() async throws {
    let controller = try Windows.controller(
      for: try await SyntaxFixture.merge(named: "notes.unknown"))
    await SyntaxFixture.lexing(of: controller)

    for pane in Windows.panes(of: controller) {
      let provider = try #require(pane.syntaxProvider)
      for line in 0..<pane.content.lineNumbers.count {
        #expect(provider.tokens(inLine: line).isEmpty)
      }
    }
  }

  @Test func languageComesFromTheResultThenTheNewerFileThenItsFirstLine() async throws {
    let session = try await SyntaxFixture.merge(named: "Sample")
    #expect(SessionSyntax.language(of: session, context: SessionContext()) == .plainText)
    #expect(
      SessionSyntax.language(
        of: session, context: SessionContext(resultURL: URL(filePath: "/tmp/merged.py"))
      ).name
        == "Python")
    let script = try await SyntaxFixture.merge(named: "build", firstLine: "#!/bin/zsh")
    #expect(SessionSyntax.language(of: script, context: SessionContext()).name == "Shell")
    let swift = try await SyntaxFixture.merge()
    #expect(SessionSyntax.language(of: swift, context: SessionContext()).name == "Swift")
    // A first line of two megabytes still names its interpreter at its start.
    let long = try await SyntaxFixture.merge(
      named: "run", firstLine: "#!/usr/bin/env python3 " + String(repeating: "x", count: 2_000_000))
    #expect(SessionSyntax.language(of: long, context: SessionContext()).name == "Python")
  }
}

/// A merge of Swift code, and how the tests wait for and check its tokens.
@MainActor
enum SyntaxFixture {
  /// A merge of four lines of Swift, in files named `name`, in which A and B change the second
  /// line differently; the second line starts at offset 18 in every pane.
  static func merge(named name: String = "Sample.swift", firstLine: String = "import Foundation")
    async throws -> Session
  {
    let base = "\(firstLine)\nlet a = 1\nlet b = \"two\" // end\n"
    let a = "\(firstLine)\nlet a = 10\nlet b = \"two\" // end\n"
    let b = "\(firstLine)\nvar a = 1\nlet b = \"two\" // end\n"
    return try await Session.merge(
      base: SourceFile(bytes: Data(base.utf8), label: name),
      a: SourceFile(bytes: Data(a.utf8), label: name),
      b: SourceFile(bytes: Data(b.utf8), label: name),
      options: ComparisonOptions(mode: .windowDefault))
  }

  /// Returns once every pane of the window has its tokens.
  static func lexing(of controller: SessionWindowController) async {
    while Windows.panes(of: controller).contains(where: { $0.syntaxProvider == nil }) {
      await Task.yield()
    }
  }

  /// Records an issue for each row of `pane` whose tokens differ from those of its line in a
  /// full lex of `text`.
  static func expectTokens(
    of pane: PaneView, asInLexOf text: String, _ comment: Comment,
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let provider = try #require(pane.syntaxProvider)
    let lexed = LexedText(
      language: LanguageDescription(fileName: "Sample.swift"),
      lines: text.split(separator: "\n", omittingEmptySubsequences: false))
    for line in pane.content.lineNumbers where line >= 0 {
      let expected = lexed.tokens(inLine: Int(line)).map {
        PaneToken(range: $0.range, kind: PaneToken.Kind($0.kind))
      }
      #expect(
        provider.tokens(inLine: Int(line)) == expected, "\(comment), line \(line)",
        sourceLocation: sourceLocation)
    }
  }
}
