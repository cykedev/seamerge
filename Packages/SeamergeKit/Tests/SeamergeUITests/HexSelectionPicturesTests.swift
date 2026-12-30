import AppKit
import GitSupport
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// Pictures of selected bytes and of the sheet that goes to an offset, for the review.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HexSelectionPicturesTests {
  /// The inserted bytes of the firmware, selected in the pane on the right, then as characters,
  /// and a selection over a bar.
  @Test(arguments: Look.all)
  func selectedBytesArePictured(look: Look) async throws {
    let controller = try await firmware(options: Self.options(look))
    let window = try #require(controller.window)
    defer { window.close() }
    let hex = try #require(controller.phase.hex)
    let pane = try #require(hex.panes[.b])
    window.makeFirstResponder(pane.focusView)
    Self.select(0xAB0..<0xABC, on: .b, in: hex)
    try draw(controller, look: look, named: "hex-selected-1-insertion-\(look.name)")
    _ = hex.hexPane(pane, didMoveSelectionTo: .characters)
    try draw(controller, look: look, named: "hex-selected-2-characters-\(look.name)")
    Self.select(0x33C..<0xAC8, on: .b, in: hex)
    try draw(controller, look: look, named: "hex-selected-3-over-a-bar-\(look.name)")
  }

  /// Bytes of the file on the left, whose tint is close to the color of a selection.
  @Test(arguments: Look.all)
  func selectionInTheTintOfTheFileOnTheLeftIsPictured(look: Look) async throws {
    let controller = try await firmware(options: Self.options(look))
    let window = try #require(controller.window)
    defer { window.close() }
    let hex = try #require(controller.phase.hex)
    window.makeFirstResponder(hex.panes[.a]?.focusView)
    Self.select(0x338..<0x34C, on: .a, in: hex)
    try draw(controller, look: look, named: "hex-selected-4-on-the-left-\(look.name)")
  }

  @Test func selectionIsPicturedWithoutColorAndWithoutTransparency() async throws {
    let controller = try await firmware(
      options: DisplayOptions(
        differentiatesWithoutColor: true, reducesTransparency: true, reducesMotion: true))
    let window = try #require(controller.window)
    defer { window.close() }
    let hex = try #require(controller.phase.hex)
    window.makeFirstResponder(hex.panes[.a]?.focusView)
    Self.select(0x338..<0x34C, on: .a, in: hex)
    try draw(
      controller, look: .light, named: "hex-selected-without-color-and-transparency")
  }

  /// The sheet of Go to Offset with a range, and with an offset beyond the end.
  @Test(arguments: [Look.light, .dark])
  func offsetSheetIsPictured(look: Look) throws {
    for (name, text) in [
      ("1-empty", ""), ("2-range", "0xAB0-0xABB"), ("3-beyond-the-end", "0x4000"),
    ] {
      let sheet = OffsetSheet(fileName: "main", byteCount: 0x120C)
      sheet.field.stringValue = text
      sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
      try Rendering.write(
        try Rendering.bitmap(of: sheet.alert, in: look), named: "offset-sheet-\(name)-\(look.name)")
    }
  }

  /// Goes to the third change, or to the second for the file on the left, and selects `offsets` of
  /// the file of `side`, in this order: a jump ends the selection.
  private static func select(_ offsets: Range<Int>, on side: Side, in hex: HexPanes) {
    hex.showChange(side == .b ? 2 : 1, motion: .cut)
    hex.selection = HexSelection(
      side: side, anchor: offsets.lowerBound, head: offsets.upperBound - 1, column: .bytes)
  }

  private func firmware(options: DisplayOptions) async throws -> SessionWindowController {
    let bytes = BinaryFiles.firmware()
    return try await BinaryFiles.window(
      of: try BinaryFiles.comparison(
        old: bytes.old, new: bytes.new, label: "Firmware/sensor.bin"),
      context: SessionContext(
        difftool: DifftoolContext(
          path: "Firmware/sensor.bin", leftRole: .before, rightRole: .workingCopy,
          filePosition: FilePosition(number: 3, count: 12))), options: options,
      window: KeySessionWindow())
  }

  private static func options(_ look: Look) -> DisplayOptions {
    DisplayOptions(increasesContrast: look.increasesContrast, reducesMotion: true)
  }

  /// Draws the window of `controller` in `look` at `size`.
  private func draw(
    _ controller: SessionWindowController, look: Look,
    size: CGSize = CGSize(width: 1280, height: 640), named name: String
  ) throws {
    let window = try #require(controller.window)
    Rendering.prepare(window, size: size, appearance: look.appearance)
    controller.layout.placeDividers()
    controller.stateDidChange()
    window.contentView?.layoutSubtreeIfNeeded()
    try Rendering.write(Rendering.bitmap(of: window), named: name)
  }
}
