import Foundation
import MergeModel
import Testing

/// The setup of a comparison, which compares its files anew as the session did.
struct SessionSetupTests {
  @Test func setupComparesTheFilesAnewAsTheSessionDid() async throws {
    let rules = [
      IgnoreRule(name: "Dates", pattern: #"\d{4}-\d{2}-\d{2}"#),
      IgnoreRule(name: "Off", pattern: "x", isEnabled: false),
      IgnoreRule(name: "Empty", pattern: ".*"),
    ]
    let session = try await diff(
      "one\n  two 2026-01-01\nthree\nmoved a\nmoved b\nmoved c\nfour\n",
      "one\ntwo 2026-12-02\nmoved a\nmoved b\nmoved c\nthree\nFOUR\n",
      mode: .ignoreWhitespaceAmount, ignoring: rules)

    let setup = session.setup
    let compared = try await setup.session()

    #expect(compared.blocks == session.blocks)
    #expect(compared.moves == session.moves)
    #expect(compared.options == session.options)
    #expect(compared.ignoreRules == session.ignoreRules)
    #expect(compared.ignoreRuleProblems == session.ignoreRuleProblems)
    #expect(setup.ignoreRuleProblems == session.ignoreRuleProblems)
    #expect(!session.ignoreRuleProblems.isEmpty, "the rule for empty text takes no effect")
    for role in [Role.a, .b] {
      #expect(compared.inputs[role]?.bytes == session.inputs[role]?.bytes)
      #expect(compared.inputs[role]?.label == session.inputs[role]?.label)
      #expect(compared.inputs[role]?.text == session.inputs[role]?.text)
    }
  }

  /// Bytes that are ASCII alone read as UTF-8; the file was Windows-1252 and stays so.
  @Test func fileKeepsTheEncodingItWasReadInAndItsPlace() async throws {
    let target = try #require("\u{201C}quoted\u{201D}\nsame\n".data(using: .windowsCP1252))
    let url = URL(filePath: "/tmp/Seamerge/target.txt")
    let session = try await Session.diff(
      old: SourceFile(bytes: Data("plain\nsame\n".utf8), label: "old"),
      new: SourceFile(bytes: target, label: "new", url: url))
    let copied = try await session.copying(ChangeCopy(allChangesFrom: .a))
    try #require(copied.inputs.b.bytes == Data("plain\nsame\n".utf8))
    try #require(SourceFile(bytes: copied.inputs.b.bytes, label: "new").encoding == .utf8)

    let compared = try await copied.setup.session()

    #expect(compared.inputs.b.encoding == .windows1252)
    #expect(compared.inputs.b.url == url)
    #expect(compared.inputs.a.encoding == .utf8)
    #expect(compared.blocks.allSatisfy { $0.kind == .unchanged })
  }

  @Test func sidesOfAPatchKeepTheLinesTheHunksPassOver() async throws {
    let context = (1...10).map { " c\($0)\n" }.joined()
    let text =
      "--- a\n+++ b\n@@ -1,11 +1,11 @@\n-a\n+b\n\(context)@@ -40,11 +40,11 @@\n\(context)-y\n+z\n"
    let file = try #require(try PatchFile.files(in: Data(text.utf8)).first)
    let session = try await Session.diff(
      old: SourceFile(file.old.text).holding(file.old),
      new: SourceFile(file.new.text).holding(file.new))
    try #require(!session.gapRows.isEmpty)

    let compared = try await session.setup.session()

    #expect(compared.gapRows == session.gapRows)
    #expect(compared.inputs.a.patchSide == file.old)
    #expect(compared.inputs.b.patchSide == file.new)
  }
}
