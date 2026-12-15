import AppKit
import MergeModel
import PaneKit
import SwiftUI
import Testing

@testable import SeamergeUI

/// The line below the header of the pane with the keyboard focus, which shows where keys go also
/// where no current block is in view, and without color: the same above the inputs, the result
/// and the single column.
@MainActor
@Suite(.serialized) struct FocusLineTests {
  @Test func lineFollowsTheFocusFromPaneToPaneAndLeavesWithIt() async throws {
    let controller = Self.controller(try await SampleMerges.helloWorld())
    let window = try #require(controller.window)
    defer { window.close() }
    let roles = controller.layout.sourcePanes.map(\.role)

    for (index, pane) in Windows.panes(of: controller).enumerated() {
      window.makeFirstResponder(pane.documentView)
      let isResult = index == roles.count
      let expected: [CGFloat?] = roles.indices.map { $0 == index ? 2 : nil }
      #expect(Self.sideLines(of: controller) == expected)
      #expect(Self.resultLine(of: controller) == (isResult ? 2 : nil))
    }
    window.makeFirstResponder(nil)
    #expect(Self.sideLines(of: controller).allSatisfy { $0 == nil })
    #expect(Self.resultLine(of: controller) == nil)
  }

  @Test func lineShowsAboveTheSingleColumnAndAboveAComparisonWithoutACurrentBlock()
    async throws
  {
    let text = SampleDiffs.greetingNew
    let controller = Self.controller(try await SampleDiffs.diff(old: text, new: text))
    let window = try #require(controller.window)
    defer { window.close() }
    #expect(controller.presentation.currentBlock == nil)

    window.makeFirstResponder(controller.layout.sourcePane(.b)?.documentView)
    #expect(Self.sideLines(of: controller) == [nil, 2])

    controller.show(.singleColumn)
    window.makeFirstResponder(controller.layout.columnPane?.documentView)
    let column = try #require(Self.headers(ColumnHeaderView.self, of: controller).first)
    #expect(column.rootView.focusLineWidth == 2)
    #expect(Self.sideLines(of: controller).allSatisfy { $0 == nil })
  }

  @Test func lineIsThickerWithIncreasedContrast() async throws {
    let controller = Self.controller(
      try await SampleMerges.helloWorld(), options: DisplayOptions(increasesContrast: true))
    let window = try #require(controller.window)
    defer { window.close() }

    window.makeFirstResponder(controller.layout.sourcePane(.a)?.documentView)
    #expect(Self.sideLines(of: controller).first == 3)

    controller.displayOptions = DisplayOptions()
    #expect(Self.sideLines(of: controller).first == 2)
  }

  @Test func windowThatIsNotKeyShowsNoLine() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.helloWorld())
    let window = try #require(controller.window)
    defer { window.close() }

    window.makeFirstResponder(controller.layout.sourcePane(.b)?.documentView)

    #expect(Self.sideLines(of: controller).allSatisfy { $0 == nil })
  }

  /// The window of `session`, acting as the key window.
  private static func controller(
    _ session: Session, options: DisplayOptions = DisplayOptions()
  ) -> SessionWindowController {
    SessionWindowController(
      session: session, context: SessionContext(), undoManager: UndoManager(),
      displayOptions: options, pasteboard: .withUniqueName(), workspace: WorkspaceRecorder(),
      prompts: PromptRecorder(), doneStyle: .standard, settings: .private(),
      window: KeySessionWindow())
  }

  /// The thickness of the line below each header of the panes side by side, from left to right.
  private static func sideLines(of controller: SessionWindowController) -> [CGFloat?] {
    headers(SideHeaderView.self, of: controller)
      .sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
      .map(\.rootView.focusLineWidth)
  }

  /// The thickness of the line below the header of the result.
  private static func resultLine(of controller: SessionWindowController) -> CGFloat? {
    headers(ResultHeaderView.self, of: controller).first?.rootView.focusLineWidth
  }

  private static func headers<Header: View>(
    _ type: Header.Type, of controller: SessionWindowController
  ) -> [HeaderHostingView<Header>] {
    guard let root = controller.window?.contentView?.superview else { return [] }
    return descendants(of: root).compactMap { $0 as? HeaderHostingView<Header> }
  }

  private static func descendants(of view: NSView) -> [NSView] {
    view.subviews + view.subviews.flatMap(descendants(of:))
  }
}
