import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// Draws the line below the header of the pane with the keyboard focus in every look: a merge
/// with the focus in B and in the result, two equal files, which have no current block, with the
/// focus on the right, and the single column.
@MainActor
@Suite(.serialized) struct FocusLinePicturesTests {
  @Test(arguments: Look.all)
  func lineIsPicturedInEveryLook(look: Look) async throws {
    let options = DisplayOptions(increasesContrast: look.increasesContrast)
    let merge = try await SampleMerges.helloWorld()
    let text = SampleDiffs.greetingNew
    let equal = try await SampleDiffs.diff(old: text, new: text)
    let diff = try await SampleDiffs.greeting()
    let scenes: [(String, Session, SessionContext, (SessionWindowController) -> PaneView?)] = [
      ("merge-b", merge, SampleMerges.helloWorldContext, { $0.layout.sourcePane(.b) }),
      ("merge-result", merge, SampleMerges.helloWorldContext, { $0.layout.resultPane }),
      ("equal", equal, SessionContext(), { $0.layout.sourcePane(.b) }),
      (
        "column", diff, SessionContext(),
        { controller in
          controller.show(.singleColumn)
          return controller.layout.columnPane
        }
      ),
    ]
    for (name, session, context, pane) in scenes {
      try Windows.picture(
        session, context: context, look: look, options: options, actsAsKey: true,
        named: "focus-line-\(name)-\(look.name)"
      ) { controller in
        controller.window?.makeFirstResponder(pane(controller)?.documentView)
      }
    }
  }
}
