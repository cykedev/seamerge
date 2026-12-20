import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// Draws taking some lines of each side with the keyboard alone, step by step: two lines of B
/// selected with Shift-Down Arrow, taken with 7, then a line of A after them.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct LineSelectionKeyPicturesTests {
  /// How far the merge has come in a picture.
  enum Step: Int, CaseIterable {
    /// Two lines of B are selected.
    case selectedInB = 1
    /// They are taken.
    case takenFromB
    /// The first line of A is selected.
    case selectedInA
    /// It is taken after the lines of B.
    case takenFromA
  }

  /// Draws the merge of the imports at `step` in `look`, in a key window, so that the focus
  /// shows.
  private static func picture(
    _ step: Step, look: Look, options: DisplayOptions = DisplayOptions(),
    size: CGSize? = WindowMetrics.defaultContentSize, named name: String
  ) async throws {
    let session = try await SampleMerges.merge(
      base: SelectedLinesPicturesTests.base, a: SelectedLinesPicturesTests.a,
      b: SelectedLinesPicturesTests.b)
    try Windows.picture(
      session, context: SessionContext(), look: look, options: options, actsAsKey: true, size: size,
      named: name
    ) { controller in
      let blocks = controller.presentation.changes.blocks
      guard let conflict = blocks.indices.first(where: { blocks[$0].kind == .conflict }),
        let a = controller.layout.sourcePane(.a), let b = controller.layout.sourcePane(.b)
      else {
        Issue.record("The imports have no conflict")
        return
      }
      controller.presentation.setCurrentBlock(conflict)
      b.window?.makeFirstResponder(b.documentView)
      send(SessionCommand.downArrow, .shift, to: controller)
      send(SessionCommand.downArrow, .shift, to: controller)
      guard step != .selectedInB else { return }
      send("7", to: controller)
      controller.endEvent()
      guard step != .takenFromB else { return }
      a.window?.makeFirstResponder(a.documentView)
      send(SessionCommand.downArrow, .shift, to: controller)
      guard step != .selectedInA else { return }
      send("7", to: controller)
      controller.endEvent()
      #expect(
        controller.presentation.result?.document.takenLines(of: .a, in: blocks[conflict]) == [0])
    }
  }

  /// Hands a key press to block mode, as the window does.
  private static func send(
    _ key: String, _ modifiers: NSEvent.ModifierFlags = [], to controller: SessionWindowController
  ) {
    guard let window = controller.window,
      let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
        windowNumber: window.windowNumber, context: nil, characters: key,
        charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)
    else {
      Issue.record("No key event for \(key)")
      return
    }
    #expect(controller.handleKeyDown(event))
  }

  @Test(arguments: Step.allCases)
  func eachStepIsPicturedLightAndDark(step: Step) async throws {
    for look in [Look.light, .dark] {
      try await Self.picture(step, look: look, named: "keys-\(step.rawValue)-\(look.name)")
    }
  }

  /// The selection in A, whose lines the gutter marks, with increased contrast.
  @Test(arguments: Array(Look.all.dropFirst(2)))
  func markedLinesArePicturedWithIncreasedContrast(look: Look) async throws {
    try await Self.picture(
      .selectedInA, look: look, options: DisplayOptions(increasesContrast: true),
      named: "keys-3-\(look.name)")
  }

  /// The selection in A, whose lines the gutter marks, in the smallest window.
  @Test func markedLinesArePicturedInTheSmallestWindow() async throws {
    try await Self.picture(.selectedInA, look: .light, size: nil, named: "keys-3-smallest-light")
  }

  /// The selection in A, whose lines the gutter marks, without color to tell things apart.
  @Test func markedLinesArePicturedWithoutColor() async throws {
    try await Self.picture(
      .selectedInA, look: .light, options: DisplayOptions(differentiatesWithoutColor: true),
      named: "keys-3-without-color-light")
  }

  /// Lines selected in A and in B, with the focus in one of them: only that pane, whose
  /// selection the command takes, marks its selected lines.
  @Test(arguments: [Role.a, .b])
  func selectionsInBothSidesAreMarkedOnlyWhereTheFocusIs(focused: Role) async throws {
    let session = try await SampleMerges.merge(
      base: SelectedLinesPicturesTests.base, a: SelectedLinesPicturesTests.a,
      b: SelectedLinesPicturesTests.b)
    for look in [Look.light, .dark] {
      try Windows.picture(
        session, context: SessionContext(), look: look, actsAsKey: true,
        named: "marks-two-sides-focus-\(focused.letter.lowercased())-\(look.name)"
      ) { controller in
        let blocks = controller.presentation.changes.blocks
        guard let conflict = blocks.indices.first(where: { blocks[$0].kind == .conflict }),
          let a = controller.layout.sourcePane(.a), let b = controller.layout.sourcePane(.b),
          let focusedPane = controller.layout.sourcePane(focused)
        else {
          Issue.record("The imports have no conflict")
          return
        }
        controller.presentation.setCurrentBlock(conflict)
        for (pane, rows) in [(a, 0..<1), (b, 0..<2)] {
          let first = pane.content.blocks[conflict].rows.lowerBound
          pane.window?.makeFirstResponder(pane.documentView)
          pane.documentView.setSelectedRange(
            pane.textRange(ofRows: first + rows.lowerBound..<first + rows.upperBound))
        }
        focusedPane.window?.makeFirstResponder(focusedPane.documentView)
        #expect(controller.selectedLines?.role == focused)
      }
    }
  }

  /// A selection made with the mouse in A over two conflicts, with the focus moved on from A out
  /// of the panes: the gutter of A, whose selection the command still takes, marks the selected
  /// lines on the cells of the current block without focus, and on the tint of the other
  /// conflict.
  @Test func marksArePicturedWithoutFocusAndBesideTheCurrentBlock() async throws {
    let session = try await SampleMerges.merge(
      base: "1\nx\nx2\n2\n3\ny\ny2\n4\n", a: "1\nxa\nxa2\n2\n3\nya\nya2\n4\n",
      b: "1\nxb\nxb2\n2\n3\nyb\nyb2\n4\n")
    for look in [Look.light, .dark] {
      try Windows.picture(
        session, context: SessionContext(), look: look, actsAsKey: true,
        named: "marks-without-focus-\(look.name)"
      ) { controller in
        let blocks = controller.presentation.changes.blocks
        let conflicts = blocks.indices.filter { blocks[$0].kind == .conflict }
        guard conflicts.count == 2, let a = controller.layout.sourcePane(.a) else {
          Issue.record("The merge has not two conflicts")
          return
        }
        controller.presentation.setCurrentBlock(conflicts[0])
        // From the second line of the first conflict to the first line of the second.
        let first = a.content.blocks[conflicts[0]].rows.lowerBound + 1
        let last = a.content.blocks[conflicts[1]].rows.lowerBound
        a.window?.makeFirstResponder(a.documentView)
        a.documentView.setSelectedRange(a.textRange(ofRows: first..<last + 1))
        a.window?.makeFirstResponder(nil)
        #expect(controller.selectedLines?.role == .a)
        #expect(
          a.selectedLinesByBlock == [conflicts[0]: IndexSet([2]), conflicts[1]: IndexSet([5])])
      }
    }
  }
}
