import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// Draws the pictures of taking some lines of a side: a merge of two lists of imports, in which
/// one line of A goes into the conflict, then all of B; step by step, and the end in every look.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct SelectedLinesPicturesTests {
  /// What A and B did to the imports: A added Auth, B added Metrics and moved to os.log.
  static let base = "import Foundation\nimport Logging\nimport Network\n\nstruct App {}\n"
  static let a =
    "import Foundation\nimport Auth\nimport Logging\nimport Network\n\nstruct App {}\n"
  static let b =
    "import Foundation\nimport Metrics\nimport os.log\nimport Network\n\nstruct App {}\n"

  /// How far the merge has come in a picture.
  enum Step: Int, CaseIterable {
    /// The line of A is selected.
    case selected = 1
    /// The line of A is taken.
    case taken
    /// All of B is taken after it.
    case bothSides
  }

  /// Draws the merge at `step`, in `look` with `options` at `size`.
  private static func picture(
    _ step: Step, look: Look, options: DisplayOptions = DisplayOptions(),
    size: CGSize? = WindowMetrics.defaultContentSize, named name: String
  ) async throws {
    let session = try await SampleMerges.merge(base: base, a: a, b: b)
    try Windows.picture(
      session, context: SessionContext(), look: look, options: options, size: size, named: name
    ) { controller in
      let blocks = controller.presentation.changes.blocks
      guard let conflict = blocks.indices.first(where: { blocks[$0].kind == .conflict }),
        let pane = controller.layout.sourcePane(.a)
      else {
        Issue.record("The imports have no conflict")
        return
      }
      controller.presentation.setCurrentBlock(conflict)
      let row = pane.content.blocks[conflict].rows.lowerBound
      pane.window?.makeFirstResponder(pane.documentView)
      pane.documentView.setSelectedRange(pane.textRange(ofRows: row..<row + 1))
      guard step != .selected else { return }
      controller.perform(.useSelectedLines)
      controller.endEvent()
      #expect(
        controller.presentation.result?.document.takenLines(of: .a, in: blocks[conflict]) == [0])
      guard step == .bothSides else { return }
      controller.perform(.toggleSourceB)
      controller.endEvent()
    }
  }

  @Test(arguments: Step.allCases)
  func eachStepIsPicturedLightAndDark(step: Step) async throws {
    for look in [Look.light, .dark] {
      try await Self.picture(step, look: look, named: "lines-\(step.rawValue)-\(look.name)")
    }
  }

  @Test(arguments: Array(Look.all.dropFirst(2)))
  func takenLinesArePicturedWithIncreasedContrast(look: Look) async throws {
    try await Self.picture(
      .bothSides, look: look, options: DisplayOptions(increasesContrast: true),
      named: "lines-3-\(look.name)")
  }

  @Test func takenLinesArePicturedWithoutColor() async throws {
    try await Self.picture(
      .bothSides, look: .light, options: DisplayOptions(differentiatesWithoutColor: true),
      named: "lines-3-without-color-light")
  }

  @Test func takenLinesArePicturedWithReducedTransparency() async throws {
    try await Self.picture(
      .bothSides, look: .light, options: DisplayOptions(reducesTransparency: true),
      named: "lines-3-reduced-transparency-light")
  }

  @Test func takenLinesArePicturedInTheSmallestWindow() async throws {
    try await Self.picture(.bothSides, look: .light, size: nil, named: "lines-3-smallest-light")
  }
}
