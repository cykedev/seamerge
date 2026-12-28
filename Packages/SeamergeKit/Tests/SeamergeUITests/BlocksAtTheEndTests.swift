import AppKit
import FolderCompareTestSupport
import MergeModel
import PaneKit
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Changed blocks at the end of the text that have no row there, such as lines that one side
/// deleted: their place lies behind the last row, and the current block goes to it and away from
/// it as with any other.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct BlocksAtTheEndTests {
  /// A side that deleted the last lines, and whether the files end with a line break.
  struct Variant: Sendable, CustomTestStringConvertible {
    var side: Side
    var endsWithLineBreak: Bool

    static let all = [Side.a, .b].flatMap { side in
      [true, false].map { Variant(side: side, endsWithLineBreak: $0) }
    }

    var testDescription: String {
      "\(side)\(endsWithLineBreak ? "" : ", no line break at the end")"
    }

    /// The window of a merge of `base` with `changed`, the text of the side, and `other`, that of
    /// the other side.
    @MainActor
    func window(
      base: [String], changed: [String], other: [String]
    ) async throws -> SessionWindowController {
      let text = { (lines: [String]) in
        lines.joined(separator: "\n") + (endsWithLineBreak && !lines.isEmpty ? "\n" : "")
      }
      let (a, b) = side == .a ? (changed, other) : (other, changed)
      return try Windows.controller(
        for: try await SampleMerges.merge(base: text(base), a: text(a), b: text(b)))
    }
  }

  @Test(arguments: Variant.all)
  func mergeOpensWhereOneSideDeletedTheLastLine(variant: Variant) async throws {
    let base = ["one", "two", "three"]
    let controller = try await variant.window(
      base: base, changed: ["one", "two"], other: base)
    #expect(controller.presentation.changes.blocks.count == 1)
    #expect(controller.presentation.currentBlock == 0)
    #expect(try controller.mergeResult.content.blocks[0].rows.isEmpty)
  }

  @Test(arguments: Variant.all)
  func currentBlockGoesToDeletedLastLinesAndBack(variant: Variant) async throws {
    let base = ["one", "two", "three", "four", "five"]
    let controller = try await variant.window(
      base: base, changed: ["ONE", "two", "three"], other: base)
    #expect(try controller.mergeResult.content.blocks[1].rows.isEmpty)
    try Self.checkGoingToTheLastChangeAndBack(in: controller)
  }

  @Test(arguments: Variant.all)
  func currentBlockGoesAwayFromAConflictThatTakesNothing(variant: Variant) async throws {
    let controller = try await variant.window(
      base: ["one", "two", "three"], changed: ["ONE", "two", "changed"],
      other: ["one", "two", "other"])
    controller.presentation.setCurrentBlock(1)
    controller.perform(.useNone)
    controller.endEvent()
    #expect(try controller.mergeResult.content.blocks[1].rows.isEmpty)
    controller.perform(.previousChange)
    try Self.checkGoingToTheLastChangeAndBack(in: controller)
  }

  @Test(arguments: Variant.all)
  func currentBlockGoesAwayFromAConflictDecidedForTheSideWithoutLines(
    variant: Variant
  ) async throws {
    let controller = try await variant.window(
      base: ["one", "two", "three"], changed: ["ONE", "two"], other: ["one", "two", "other"])
    controller.presentation.setCurrentBlock(1)
    controller.perform(variant.side == .a ? .useA : .useB)
    controller.endEvent()
    #expect(try controller.mergeResult.content.blocks[1].rows.isEmpty)
    controller.perform(.previousChange)
    try Self.checkGoingToTheLastChangeAndBack(in: controller)
  }

  @Test(arguments: Variant.all)
  func mergeOpensWhereOneSideDeletedEveryLine(variant: Variant) async throws {
    let controller = try await variant.window(base: ["one"], changed: [], other: ["one"])
    let presentation = controller.presentation
    #expect(presentation.currentBlock == 0)
    #expect(try controller.mergeResult.content.text.isEmpty)
    for block in [nil, 0] {
      presentation.setCurrentBlock(block)
      #expect(try controller.mergeResult.currentBlock == block)
    }
  }

  /// A window of several files shows each comparison in the same panes, in every arrangement.
  @Test func currentBlockGoesToDeletedLastLinesInAWindowOfSeveralFiles() async throws {
    let folder = try SampleCollections.folder()
    let old = "one\ntwo\nthree\nfour\nfive\n"
    let files = try ["first.txt", "second.txt"].map {
      try SampleCollections.file($0, old: old, new: "ONE\ntwo\nthree\n", in: folder)
    }
    let controller = try await Windows.controller(for: FileCollection(files: files))
    defer { controller.window?.close() }
    for index in files.indices {
      controller.showFile(at: index)
      await controller.fileLoad?.value
      for arrangement in [LineArrangement.connected, .singleColumn, .aligned] {
        controller.show(arrangement)
        try Self.checkGoingToTheLastChangeAndBack(in: controller)
      }
    }
  }

  /// Checks that the commands go from the first of two changes to the last and back.
  private static func checkGoingToTheLastChangeAndBack(
    in controller: SessionWindowController
  ) throws {
    let presentation = controller.presentation
    try #require(presentation.changes.blocks.count == 2)
    try #require(presentation.currentBlock == 0)
    controller.perform(.nextChange)
    #expect(presentation.currentBlock == 1)
    controller.perform(.previousChange)
    #expect(presentation.currentBlock == 0)
    #expect(presentation.allPanes.allSatisfy { $0.currentBlock == 0 })
  }
}
