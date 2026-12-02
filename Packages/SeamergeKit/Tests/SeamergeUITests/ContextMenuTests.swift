import AppKit
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// The context menus of the panes and their headers: exactly the entries that have an effect at
/// the place, none of the text view's own, and Copy for the selection or else the block.
@MainActor
@Suite struct ContextMenuTests {
  @Test func menuOfAChangedBlockAboveDecidesJumpsAndCopies() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    let a = try #require(controller.layout.sourcePane(.a))
    let b = try #require(controller.layout.sourcePane(.b))
    // Block 4 takes A's version already; A offers only what changes it.
    let menu = try menu(of: a, inBlock: 4)
    #expect(entries(of: menu) == ["Use None", "—", "Next Conflict", "Next Change", "—", "Copy"])
    #expect(menu.items.allSatisfy { $0.keyEquivalent.isEmpty })
    #expect(
      entries(of: try self.menu(of: b, inBlock: 4)) == [
        "Use Version of b.txt", "Also Use b.txt", "Use None", "—", "Next Conflict",
        "Next Change", "—", "Copy",
      ])
  }

  @Test func menuOfAChangedBlockOfTheResultShowsTheChoicesOfTheMergeMenu() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    let result = try controller.mergeResult
    let conflict = try #require(controller.presentation.navigation.firstOpenConflict)
    #expect(
      entries(of: try menu(of: result, inBlock: conflict)) == [
        "Use A", "Use B", "Use A Then B", "Use B Then A", "Use Base", "Use None",
        "Resolve Manually", "—", "Next Conflict", "Next Change", "—", "Cut (disabled)",
        "Copy (disabled)", "Paste",
      ])

    controller.perform(.toggleSourceB)
    let decided = entries(of: try menu(of: result, inBlock: conflict))
    #expect(decided.prefix(3) == ["Use A", "Use B ✓", "Use A Then B"])
  }

  @Test func resetOffersItsReachesInASubmenuWhereMoreThanTheBlockCanBeReset() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    let result = try controller.mergeResult
    let conflicts = controller.presentation.changes.blocks.indices.filter {
      controller.presentation.changes.blocks[$0].kind == .conflict
    }
    controller.presentation.setCurrentBlock(conflicts[1])
    controller.perform(.toggleSourceA)
    controller.presentation.setCurrentBlock(conflicts[0])
    controller.perform(.toggleSourceA)

    let menu = try menu(of: result, inBlock: conflicts[0])
    #expect(
      entries(of: menu).contains(
        "Reset ▸ Reset This Change, Reopen All Conflicts, Reset All Decisions…"))
    let unchanged = entries(of: try self.menu(of: result, at: 0))
    #expect(
      unchanged == [
        "Next Conflict", "Reopen All Conflicts", "Reset All Decisions…", "—", "Cut (disabled)",
        "Copy (disabled)", "Paste", "Select All",
      ])
  }

  @Test func decisionOfAContextMenuActsOnTheBlockUnderThePointer() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    let b = try #require(controller.layout.sourcePane(.b))
    let conflict = try #require(controller.presentation.navigation.firstOpenConflict)
    let menu = try menu(of: b, inBlock: conflict)
    let use = try #require(menu.items.first { $0.title == "Use Version of b.txt" })

    try perform(use)

    let document = try controller.presentation.mergeResult.document
    #expect(document.segment(for: controller.presentation.changes.blocks[conflict]).sources == [.b])
  }

  @Test func menuOfUnchangedTextAboveJumpsAndSelects() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    let b = try #require(controller.layout.sourcePane(.b))
    let menu = try menu(of: b, at: 0)
    #expect(entries(of: menu) == ["Next Conflict", "—", "Copy (disabled)", "Select All"])
  }

  @Test func menuOfTheResultOffersCutCopyAndPasteDisabledWhereTheyHaveNoEffect() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    let result = try controller.mergeResult
    let block = try #require(
      controller.presentation.changes.blocks.indices.first {
        controller.presentation.changes.blocks[$0].kind == .changedInA
      })
    // The block takes A already; the base and B share a toggle, so Use Base would do what
    // Use B does.
    #expect(
      entries(of: try menu(of: result, inBlock: block)) == [
        "Use A ✓", "Use B", "Use A Then B", "Use B Then A", "Use None", "Resolve Manually", "—",
        "Next Conflict", "Next Change", "—", "Cut (disabled)", "Copy", "Paste",
      ])
    #expect(
      entries(of: try menu(of: result, at: 0)) == [
        "Next Conflict", "—", "Cut (disabled)", "Copy (disabled)", "Paste", "Select All",
      ])
  }

  @Test func openConflictInTheResultHasNoTextToCopy() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.helloWorld())
    let result = try controller.mergeResult
    let conflict = try #require(controller.presentation.navigation.firstOpenConflict)
    let entries = entries(of: try menu(of: result, inBlock: conflict))
    #expect(entries.suffix(3) == ["Cut (disabled)", "Copy (disabled)", "Paste"])
  }

  @Test func menuLeavesOutJumpsThatGoNowhere() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    let a = try #require(controller.layout.sourcePane(.a))
    let last = a.content.blocks.count - 1
    controller.presentation.jump(to: last)
    let entries = entries(of: try menu(of: a, inBlock: last))
    #expect(!entries.contains("Next Conflict") && !entries.contains("Next Change"))
  }

  @Test func secondaryClickMakesTheBlockUnderThePointerCurrent() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    let b = try #require(controller.layout.sourcePane(.b))
    _ = try menu(of: b, inBlock: 6)
    #expect(controller.presentation.currentBlock == 6)
    #expect(try controller.mergeResult.currentBlock == 6)
  }

  @Test func copyTakesTheSelectionOrElseTheLinesOfTheBlock() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    let a = try #require(controller.layout.sourcePane(.a))
    let block = try copyItem(of: try menu(of: a, inBlock: 0))
    #expect(block.action == SessionCommand.copyBlock.action)
    try perform(block)
    #expect(controller.pasteboard.string(forType: .string) == "line 3 from A\n")

    // With a selection, Copy is the standard command of the text, which writes to the general
    // pasteboard; the test leaves that alone.
    a.documentView.setSelectedRange(NSRange(location: 0, length: 4))
    let selection = try copyItem(of: try menu(of: a, inBlock: 0))
    #expect(selection.action == #selector(NSText.copy(_:)))
    #expect(selection.target === a.documentView)
    #expect(selection.isEnabled)
  }

  @Test func copyBlockOfTheMainMenuCopiesTheCurrentBlockOfThePaneWithTheFocus() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    let window = try #require(controller.window)
    let b = try #require(controller.layout.sourcePane(.b))
    window.makeFirstResponder(b.documentView)
    controller.presentation.jump(to: 1)
    #expect(controller.canPerform(.copyBlock))
    #expect(window.tryToPerform(SessionCommand.copyBlock.action, with: nil))
    #expect(controller.pasteboard.string(forType: .string) == "line 8 from B\n")
    // An open conflict in the result shows a preview, which is no text to copy.
    controller.enterTextMode()
    #expect(!controller.canPerform(.copyBlock))
  }

  @Test func copyBlockIsValidExactlyWhereItCopiesTextInAMerge() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.example())
    let presentation = controller.presentation
    // A conflict that takes nothing has no text in the result, a decided one has.
    let conflicts = presentation.changes.blocks.indices.filter {
      presentation.navigation.isOpenConflict[$0]
    }
    #expect(conflicts.count >= 2)
    presentation.setCurrentBlock(conflicts[0])
    controller.perform(.useNone)
    controller.endEvent()
    presentation.setCurrentBlock(conflicts[1])
    controller.perform(.useA)
    controller.endEvent()
    #expect(try copyBlockAnswers(in: controller) == [true, false])
  }

  @Test func copyBlockIsValidExactlyWhereItCopiesTextInEachArrangementOfAComparison() async throws {
    let controller = try Windows.controller(for: try await SampleDiffs.everyKindOfChange())
    var answers: Set<Bool> = []
    for arrangement in LineArrangement.allCases {
      controller.perform(arrangement.command)
      #expect(controller.presentation.lineArrangement == arrangement)
      answers.formUnion(try copyBlockAnswers(in: controller))
    }
    #expect(answers == [true, false])
  }

  @Test func copyBlockCopiesTheLinesOfThePaneWithoutItsFillerRowsInEachArrangement() async throws {
    let controller = try Windows.controller(
      for: try await SampleDiffs.diff(
        old: "one\ntwo\nthree\nfour\nfive\n", new: "one\nTWO\nTWO more\nthree\nfive\n"))
    let window = try #require(controller.window)
    var copied: [LineArrangement: [String]] = [:]
    for arrangement in LineArrangement.allCases {
      controller.perform(arrangement.command)
      for pane in controller.presentation.allPanes where pane.isShown {
        window.makeFirstResponder(pane.documentView)
        for block in pane.content.blocks.indices {
          controller.presentation.setCurrentBlock(block)
          controller.pasteboard.clearContents()
          controller.copyBlock(nil)
          copied[arrangement, default: []].append(
            controller.pasteboard.string(forType: .string) ?? "nothing")
        }
      }
    }
    // The old file's pane, then the new file's, each block by block; the single column shows
    // the old lines of a block above its new ones.
    let sideBySide = ["two\n", "four\n", "TWO\nTWO more\n", "nothing"]
    #expect(copied[.aligned] == sideBySide)
    #expect(copied[.connected] == sideBySide)
    #expect(copied[.singleColumn] == ["two\nTWO\nTWO more\n", "four\n"])
  }

  @Test func headerOffersToCopyThePathAndShowTheFileInTheFinder() async throws {
    let folder = FileManager.default.temporaryDirectory
      .appending(path: "SeamergeUITests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    var files: [String: SourceFile] = [:]
    for (name, text) in [("base", "one\n"), ("a", "one from A\n"), ("b", "one\ntwo\n")] {
      let url = folder.appending(path: "\(name).txt")
      try Data(text.utf8).write(to: url)
      files[name] = try SourceFile(contentsOf: url, label: "\(name).txt")
    }
    let resultURL = folder.appending(path: "result.txt")
    let session = try await Session.merge(
      base: files["base"], a: try #require(files["a"]), b: try #require(files["b"]))
    let workspace = WorkspaceRecorder()
    let controller = try Windows.controller(
      for: session, context: SessionContext(resultURL: resultURL), workspace: workspace)
    let sources = try #require(
      controller.layout.splitViewItems.first?.viewController as? NSSplitViewController)
    let header = try #require(
      sources.splitViewItems.last?.topAlignedAccessoryViewControllers.first?.view)
    let window = try #require(header.window)
    let event = try #require(
      NSEvent.mouseEvent(
        with: .rightMouseDown, location: header.convert(CGPoint(x: 40, y: 10), to: nil),
        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
        eventNumber: 0, clickCount: 1, pressure: 1))
    let menu = try #require(header.menu(for: event))
    #expect(entries(of: menu) == ["Copy Path", "Show in Finder"])
    for item in menu.items {
      try perform(item)
    }
    let url = try #require(files["b"]?.url)
    #expect(controller.pasteboard.string(forType: .string) == url.path(percentEncoded: false))
    #expect(workspace.revealedURLs == [url])
    // The result is not written yet, so its file cannot be shown.
    let result = try #require(controller.headerMenu(for: nil))
    #expect(entries(of: result) == ["Copy Path"])
  }

  @Test func headerOfAFileThatWasNotReadFromDiskHasNoMenu() async throws {
    let controller = try Windows.controller(for: try await SampleMerges.manyBlocks())
    #expect(controller.headerMenu(for: .a) == nil)
    #expect(controller.headerMenu(for: nil) == nil)
  }

  /// Expects Copy Block to be valid for each block of each pane in view exactly where it copies
  /// text, and returns the answers of the check that occurred.
  private func copyBlockAnswers(
    in controller: SessionWindowController, sourceLocation: SourceLocation = #_sourceLocation
  ) throws -> Set<Bool> {
    let window = try #require(controller.window)
    var answers: Set<Bool> = []
    for pane in controller.presentation.allPanes where pane.isShown {
      window.makeFirstResponder(pane.documentView)
      for block in pane.content.blocks.indices {
        controller.presentation.setCurrentBlock(block)
        controller.pasteboard.clearContents()
        let isValid = controller.canPerform(.copyBlock)
        controller.copyBlock(nil)
        let copied = controller.pasteboard.string(forType: .string)
        #expect(
          isValid == (copied != nil),
          "Block \(block) of \(pane.accessibilityLabel() ?? "the result")",
          sourceLocation: sourceLocation)
        answers.insert(isValid)
      }
    }
    return answers
  }

  /// The menu that a secondary click on the first row of `block` of `pane` opens.
  private func menu(of pane: PaneView, inBlock block: Int) throws -> NSMenu {
    try menu(of: pane, at: pane.content.blocks[block].rows.lowerBound)
  }

  /// The menu that a secondary click on `row` of `pane` opens, as the text view shows it.
  private func menu(of pane: PaneView, at row: Int) throws -> NSMenu {
    let textView = pane.documentView
    let window = try #require(textView.window)
    let point = CGPoint(
      x: 20, y: pane.verticalSpan(ofRows: row..<row + 1).lowerBound + pane.theme.rowHeight / 2)
    let event = try #require(
      NSEvent.mouseEvent(
        with: .rightMouseDown, location: textView.convert(point, to: nil), modifierFlags: [],
        timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
        clickCount: 1, pressure: 1))
    return try #require(textView.menu(for: event))
  }

  /// Sends the action of `item` to its target, as choosing it does.
  private func perform(_ item: NSMenuItem) throws {
    NSApplication.shared.sendAction(try #require(item.action), to: item.target, from: item)
  }

  private func copyItem(of menu: NSMenu) throws -> NSMenuItem {
    try #require(menu.items.first { $0.title == "Copy" })
  }

  /// The titles of the items of `menu`, a dash for a separator, a checkmark for an item that is
  /// on, the items of a submenu after an arrow, and disabled items marked; Paste goes without,
  /// since whether it has an effect depends on the general pasteboard.
  private func entries(of menu: NSMenu) -> [String] {
    menu.items.map { item in
      guard !item.isSeparatorItem else { return "—" }
      var entry = item.title + (item.state == .on ? " ✓" : "")
      if let submenu = item.submenu {
        entry += " ▸ " + entries(of: submenu).joined(separator: ", ")
      }
      if !item.isEnabled && item.title != "Paste" {
        entry += " (disabled)"
      }
      return entry
    }
  }
}
