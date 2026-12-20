import Foundation
import MergeModel
import Testing

/// Files that a real `git merge` left with conflict markers in each conflict style: the sides
/// they give, and the merge of those sides with every conflict resolved for A.
@Suite(.timeLimit(.minutes(1)))
struct ConflictStyleTests {
  /// The lines "line 1" to "line 10", with the lines `replacing` puts in place of some of them.
  static func lines(replacing replacements: [Int: [String]] = [:]) -> String {
    (1...10).flatMap { replacements[$0] ?? ["line \($0)"] }.map { $0 + "\n" }.joined()
  }

  /// A scenario of `Scripts/make-test-repo.sh` and the sides its file `story.txt` holds.
  struct Case: Sendable, CustomTestStringConvertible {
    let scenario: String
    let a: String
    let base: String?
    let b: String

    var testDescription: String { scenario }
  }

  static let cases = [
    // The default style, which has no base.
    Case(
      scenario: "merge", a: lines(replacing: [5: ["line 5 from feature"]]), base: nil,
      b: lines(replacing: [5: ["line 5 from main"]])),
    Case(
      scenario: "diff3",
      a: lines(replacing: [4: ["line 4, changed alike"], 5: ["line 5 from feature"]]),
      base: lines(),
      b: lines(replacing: [4: ["line 4, changed alike"], 5: ["line 5 from main"]])),
    // The line changed alike stands outside the markers, so the base gains it.
    Case(
      scenario: "zdiff3",
      a: lines(replacing: [4: ["line 4, changed alike"], 5: ["line 5 from feature"]]),
      base: lines(replacing: [4: ["line 4, changed alike", "line 4"]]),
      b: lines(replacing: [4: ["line 4, changed alike"], 5: ["line 5 from main"]])),
  ]

  @Test(arguments: cases)
  func mergeInEachStyleGivesTheSidesOfTheBranchesAndAAsGitCheckoutTheirs(
    _ expected: Case
  ) async throws {
    let repository = try TestRepository(expected.scenario)
    defer { repository.remove() }

    let file = try ConflictFile(contentsOf: repository.directory.appending(path: "story.txt"))

    #expect(file.a.text == expected.a)
    #expect(file.b.text == expected.b)
    #expect(file.base?.text == expected.base)
    let session = try await Session.merge(
      base: file.base.map { SourceFile(bytes: $0, label: "base") },
      a: SourceFile(bytes: file.a, label: "a"), b: SourceFile(bytes: file.b, label: "b"),
      options: ComparisonOptions(mode: .exact))
    var buffer = ResultBuffer(session)
    buffer.perform(buffer.document.planResolvingOpenConflicts(with: [.a]))
    // The stage `git checkout --theirs` writes: the version of the branch merged in.
    #expect(buffer.text == (try repository.text(of: ":3:story.txt")))
  }
}

extension Data {
  /// The bytes as UTF-8 text.
  fileprivate var text: String { String(decoding: self, as: UTF8.self) }
}
