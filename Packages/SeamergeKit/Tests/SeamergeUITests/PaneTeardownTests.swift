import AppKit
import MergeModel
import Testing

@testable import PaneKit
@testable import SeamergeUI

/// A pane lets go of its text and of the layout of it, which AppKit may keep alive once the text
/// view is gone, as its window closes, while the view is still whole rather than as it is
/// deallocated.
@MainActor
@Suite struct PaneTeardownTests {
  @Test func closedPaneLeavesItsContentStorageWithoutTextOrLayout() {
    let text = (0..<600).map { "line \($0)" }.joined(separator: "\n")
    let pane = PaneView()
    pane.content = PaneContent(text: text, lineNumbers: (0..<600).map { Int32($0) }, blocks: [])
    let storage = pane.textView.contentStorage
    #expect(storage.textLayoutManagers.count == 1)
    #expect(storage.textStorage?.length == text.utf16.count)

    pane.close()

    #expect(storage.textLayoutManagers.isEmpty)
    #expect(storage.textStorage?.length == 0)
    #expect(pane.content.lineNumbers.count == 1)
  }

  /// Tokens that were lexed while the window closed find a pane without rows to color; they
  /// colored rows of the text it had, which was gone.
  @Test func closedPaneTakesTokensLexedMeanwhile() {
    let text = (0..<600).map { "let line\($0) = \($0)" }.joined(separator: "\n")
    let pane = PaneView()
    pane.content = PaneContent(text: text, lineNumbers: (0..<600).map { Int32($0) }, blocks: [])
    let tokens = KeywordAtStart()

    pane.close()
    pane.syntaxProvider = tokens

    #expect(pane.textView.contentStorage.textStorage?.length == 0)
  }

  /// Every pane of a closed window has let go, the one of the single column too, which is not
  /// in the window while the panes side by side show; the text views are held here, so none of
  /// them has gone yet.
  @Test func closingAComparisonEmptiesEveryPaneWhileItsViewsLive() async throws {
    let controller = try Windows.controller(for: try await SampleDiffs.greeting())
    let window = try #require(controller.window)
    let panes = controller.presentation.allPanes
    #expect(panes.count == 3)
    #expect(panes.allSatisfy { $0.textView.contentStorage.textLayoutManagers.count == 1 })

    window.close()

    for pane in panes {
      #expect(pane.textView.contentStorage.textLayoutManagers.isEmpty)
      #expect(pane.textView.contentStorage.textStorage?.length == 0)
    }
  }

  /// The panes side by side, which the single column takes out of the window, let go as well.
  @Test func closingAComparisonInASingleColumnEmptiesThePanesSideBySide() async throws {
    let controller = try Windows.controller(for: try await SampleDiffs.greeting())
    let window = try #require(controller.window)
    controller.showSingleColumn(nil)
    let sides = controller.layout.sourcePanes.map(\.pane)
    #expect(sides.allSatisfy { $0.window == nil })

    window.close()

    for pane in controller.presentation.allPanes {
      #expect(pane.textView.contentStorage.textLayoutManagers.isEmpty)
      #expect(pane.textView.contentStorage.textStorage?.length == 0)
    }
  }

  /// A switch of the comparison mode that ends once the window has closed shows nothing: the
  /// panes stay without rows, which tokens lexed meanwhile would color in a text that is gone.
  @Test func comparisonThatEndsOnceTheWindowClosedLeavesThePanesEmpty() async throws {
    let controller = try Windows.controller(for: try await SampleDiffs.greeting())
    let window = try #require(controller.window)
    let switching = Task { await controller.switchComparison(to: ComparisonOptions(mode: .exact)) }

    window.close()
    await switching.value

    for pane in controller.presentation.allPanes {
      #expect(pane.content.lineNumbers.count == 1)
    }
  }

  /// A copy that ends once the window has closed shows nothing either.
  @Test func copyThatEndsOnceTheWindowClosedLeavesThePanesEmpty() async throws {
    let controller = try Windows.controller(for: try await WritableComparisons.greeting())
    let window = try #require(controller.window)
    controller.presentation.jump(to: 0)
    controller.copyToRight(nil)
    let copying = try #require(controller.comparisonSwitcher.copying)

    window.close()
    await copying.value

    for pane in controller.presentation.allPanes {
      #expect(pane.content.lineNumbers.count == 1)
    }
  }

  /// Emptying the result as the window closes is no edit of the merge.
  @Test func closingAMergeEmptiesItsResultWithoutEditingIt() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.helloWorld())
    let window = try #require(controller.window)
    let result = try #require(controller.layout.resultPane)
    let resultText = try #require(controller.presentation.result?.text)

    window.close()

    #expect(result.textView.contentStorage.textLayoutManagers.isEmpty)
    #expect(result.textView.contentStorage.textStorage?.length == 0)
    #expect(controller.presentation.result?.text == resultText)
  }
}

/// The keyword at the start of every line.
@MainActor
private final class KeywordAtStart: PaneSyntaxProvider {
  func tokens(inLine line: Int) -> [PaneToken] {
    [PaneToken(range: 0..<3, kind: .keyword)]
  }
}
