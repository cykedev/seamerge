import AppKit
import MergeModel
import PaneKit
import SwiftUI
import Testing

@testable import SeamergeUI

/// Show Details, which opens the details of the side in the pane with the focus, so that the
/// keyboard reaches what the button ⓘ shows.
@MainActor
@Suite struct SideDetailsTests {
  @Test func showDetailsOpensThePopoverOfThePaneWithTheFocus() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    let window = try #require(controller.window)
    defer { window.close() }
    let base = try #require(controller.layout.sourcePane(.base))
    window.makeFirstResponder(base.documentView)
    #expect(controller.canPerform(.showDetails))

    controller.showDetails(nil)

    #expect(Self.shownDetails(of: controller) == [.base])
    Self.closeDetails(of: controller)
  }

  @Test func showDetailsInTheSingleColumnOpensTheSideOfTheSelection() async throws {
    let controller = try Windows.controller(for: try await SampleDiffs.greeting())
    let window = try #require(controller.window)
    defer { window.close() }
    controller.show(.singleColumn)
    let column = try #require(controller.layout.columnPane)
    window.makeFirstResponder(column.documentView)
    let layout = try #require(controller.presentation.columnLayout)
    let row = try #require((0..<layout.rowCount).first { layout.place(atRow: $0).side == .a })
    let start = column.textRange(ofRows: row..<row + 1).location
    column.documentView.setSelectedRange(NSRange(location: start, length: 0))

    controller.showDetails(nil)

    let header = try #require(Self.headers(ColumnHeaderView.self, of: controller).first)
    #expect(header.rootView.details.shownRole == .a)
    header.rootView.details.shownRole = nil
  }

  @Test func showDetailsHasOptionCommandI() {
    #expect(Keys.of(.showDetails, in: .merge) == Keys("i", [.option, .command]))
    #expect(Keys.of(.showDetails, in: .diff) == Keys("i", [.option, .command]))
  }

  @Test func showDetailsNeedsTheFocusInThePaneOfASide() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    let window = try #require(controller.window)
    defer { window.close() }
    window.makeFirstResponder(try controller.mergeResult.documentView)
    #expect(!controller.canPerform(.showDetails))
    window.makeFirstResponder(nil)
    #expect(!controller.canPerform(.showDetails))
  }

  /// Closes the popovers of the details, which would keep the window open otherwise.
  private static func closeDetails(of controller: SessionWindowController) {
    for header in headers(SideHeaderView.self, of: controller) {
      header.rootView.details.shownRole = nil
    }
  }

  /// The sides whose details show at the headers of the panes side by side.
  private static func shownDetails(of controller: SessionWindowController) -> [Role] {
    headers(SideHeaderView.self, of: controller).compactMap(\.rootView.details.shownRole)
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
