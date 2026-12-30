import AppKit
import FolderCompareTestSupport
import GitSupport
import MergeModel
import PaneKit
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// The bytes of files as VoiceOver finds and reads them.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HexVoiceOverTests {
  /// The window of a firmware before and after 12 bytes were inserted at 0xAB0.
  private func firmware() async throws -> (SessionWindowController, HexPanes) {
    let bytes = BinaryFiles.firmware()
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(
        old: bytes.old, new: bytes.new, label: "Firmware/sensor.bin"))
    return (controller, try #require(controller.phase.hex))
  }

  /// The labels of the elements in the pane of `role`, from the top down.
  private func labels(in role: Role, of hex: HexPanes) throws -> [String] {
    try #require(hex.panes[role]).focusView.accessibilityChildren().map { children in
      children.compactMap { ($0 as? any NSAccessibilityProtocol)?.accessibilityLabel() }
    } ?? []
  }

  private func pane(_ role: Role, of hex: HexPanes) throws -> HexPaneView {
    try #require(hex.panes[role])
  }

  private func rotor(in role: Role, of hex: HexPanes) throws -> NSAccessibilityCustomRotor {
    let rotors = try #require(hex.panes[role]).focusView.accessibilityCustomRotors()
    #expect(rotors.map(\.label) == ["Changes"])
    return try #require(rotors.first)
  }

  private func search(
    _ rotor: NSAccessibilityCustomRotor, after item: NSAccessibilityCustomRotor.ItemResult?,
    direction: NSAccessibilityCustomRotor.SearchDirection = .next, filter: String = ""
  ) -> NSAccessibilityCustomRotor.ItemResult? {
    let parameters = NSAccessibilityCustomRotor.SearchParameters()
    parameters.currentItem = item
    parameters.searchDirection = direction
    parameters.filterString = filter
    return rotor.itemSearchDelegate?.rotor(rotor, resultFor: parameters)
  }

  private static let insertion =
    "Change 3 of 4, offset A B 0, 12 bytes added: 5 F, 0 0, 5 F, 0 5, and 8 more"

  /// The use case: with nothing but VoiceOver, go to the third change of a firmware and understand
  /// that and which bytes were inserted.
  @Test func insertionIsFoundInTheRotorAndReadRowByRow() async throws {
    let (controller, hex) = try await firmware()
    defer { controller.window?.close() }
    #expect(controller.summary.accessibilityTitle.contains("4 changes"))
    #expect(
      hex.panes[.b]?.focusView.accessibilityLabel()?.hasPrefix("B, ") == true)
    let rotor = try rotor(in: .b, of: hex)

    let first = try #require(search(rotor, after: nil))
    let second = try #require(search(rotor, after: first))
    let third = try #require(search(rotor, after: second))
    #expect(third.customLabel == Self.insertion)
    // Listing the changes moves nothing.
    #expect(hex.visibleRows.first?.row == 0)

    let token = try #require(third.itemLoadingToken)
    let row = try #require(
      rotor.itemLoadingDelegate?.accessibilityElement(withToken: token) as? HexRowElement)

    #expect(
      row.accessibilityLabel()
        == "Change 3 of 4. Offset A B 0, 12 bytes added: 5 F, 0 0, 5 F, 0 5, 5 F, 0 A, 5 F, 0 F, 5 F, 1 4, 5 F, 1 9; unchanged: 5 E, 0 1, 5 5, 6 D"
    )
    let pane = try #require(hex.panes[.b])
    let visible = NSAccessibility.screenRect(fromView: pane, rect: pane.bounds)
    #expect(visible.contains(row.accessibilityFrame()) && !row.accessibilityFrame().isEmpty)
    // Reading a change leaves the current one as it is, as in text.
    #expect(hex.current == 0)

    // The rows around it, on both sides.
    let new = try labels(in: .b, of: hex)
    let index = try #require(new.firstIndex { $0 == row.accessibilityLabel() })
    #expect(new[index - 1].hasPrefix("Offset A A 0, unchanged: "))
    #expect(new[index + 1].hasPrefix("Offset A C 0, unchanged: "))
    #expect(
      try labels(in: .a, of: hex)[index]
        == "Change 3 of 4. Offset A B 0, 12 bytes missing; unchanged: 5 E, 0 1, 5 5, 6 D")
    #expect(new.contains { $0.contains("unchanged bytes in B") && $0.hasSuffix("collapsed") })
  }

  /// A change far out of view comes into view on both sides as VoiceOver goes to it.
  @Test func rotorLeadsToAChangeOutOfView() async throws {
    let old = BinaryFiles.database(200_000)
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: old, new: BinaryFiles.edited(old)))
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)
    controller.showAllLines(nil)
    let rotor = try rotor(in: .b, of: hex)
    let last = try #require(search(rotor, after: nil, direction: .previous))

    let element = try rotor.itemLoadingDelegate?.accessibilityElement(
      withToken: #require(last.itemLoadingToken))

    let row = try #require(element as? HexRowElement)
    #expect(row.accessibilityLabel()?.hasPrefix("Change 6 of 6. Offset 3 0 D 4 0, ") == true)
    #expect(!row.accessibilityFrame().isEmpty)
    #expect(hex.visibleRows.contains { $0.row == row.row })
    #expect(try pane(.a, of: hex).topRow == pane(.b, of: hex).topRow)
    #expect(try labels(in: .b, of: hex).contains { $0 == row.accessibilityLabel() })
  }

  @Test func rotorGoesBothWaysAndFilters() async throws {
    let (controller, hex) = try await firmware()
    defer { controller.window?.close() }
    let rotor = try rotor(in: .a, of: hex)

    let last = try #require(search(rotor, after: nil, direction: .previous))
    #expect(last.customLabel?.hasPrefix("Change 4 of 4") == true)
    #expect(search(rotor, after: last) == nil)
    #expect(search(rotor, after: last, direction: .previous)?.customLabel == Self.insertion)
    #expect(search(rotor, after: nil, filter: "added")?.customLabel == Self.insertion)
    #expect(search(rotor, after: nil, filter: "removed") == nil)
    let changed = search(rotor, after: last, direction: .previous, filter: "changed")
    #expect(changed?.customLabel?.hasPrefix("Change 2 of 4") == true)
  }

  /// Every jump names its change, digit by digit, since “5F” may be read as a word and “10” as ten.
  @Test func jumpNamesTheChange() async throws {
    let (controller, _) = try await firmware()
    defer { controller.window?.close() }
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }

    controller.selectNextChange(nil)
    controller.selectNextChange(nil)

    #expect(announcements.last == Self.insertion)
  }

  /// Bytes hold no insertion point that the arrow keys could move while VoiceOver runs, so they go
  /// from change to change as ever.
  @Test func arrowKeysJumpWhileVoiceOverRuns() async throws {
    let (controller, hex) = try await firmware()
    let window = try #require(controller.window)
    defer { window.close() }
    controller.displayOptions.runsVoiceOver = true
    window.makeFirstResponder(hex.panes[.a]?.focusView)

    try press(SessionCommand.downArrow, modifiers: [.function, .numericPad], in: controller)
    #expect(hex.current == 1)
    try press(SessionCommand.upArrow, modifiers: [.function, .numericPad], in: controller)
    #expect(hex.current == 0)
  }

  /// A row says which of its bytes changed, and which way as its side stands.
  @Test func rowsSayWhatChangedInThem() async throws {
    let old = BinaryFiles.database(1_000)
    var new = old
    for offset in [0x40, 0x42, 0x52] { new[offset] ^= 0xFF }
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: old, new: new))
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)

    let rows = try labels(in: .a, of: hex)
    let first = try #require(rows.firstIndex { $0.hasPrefix("Change 1 of 1") })
    let digits = (0x40..<0x60).map { HexRowText.spelled([old[$0]]) }
    #expect(
      rows[first]
        == "Change 1 of 1. Offset 4 0, 1 byte changed: \(digits[0]); unchanged: \(digits[1]); 1 byte changed: \(digits[2]); unchanged: "
        + digits[3..<16].joined(separator: ", "))
    #expect(
      rows[first + 1].hasPrefix(
        "Offset 5 0, unchanged: \(digits[16]), \(digits[17]); 1 byte changed: \(digits[18]); "))

    let firmware = try await self.firmware().0
    defer { firmware.window?.close() }
    firmware.swapSides(nil)
    firmware.selectNextChange(nil)
    firmware.selectNextChange(nil)
    let swapped = try labels(in: .b, of: try #require(firmware.phase.hex))
    #expect(swapped.contains { $0.contains(". Offset A B 0, 12 bytes removed: 5 F") })
    let facing = try labels(in: .a, of: try #require(firmware.phase.hex))
    #expect(facing.contains { $0.contains("12 bytes missing") })
  }

  /// The rows of the other side, or of other width, read as they stand now.
  @Test func rowsReadAsTheyStandAfterTheyChanged() async throws {
    let (controller, hex) = try await firmware()
    let window = try #require(controller.window)
    defer { window.close() }
    #expect(try labels(in: .b, of: hex).contains { $0.contains("12 bytes added") })

    controller.swapSides(nil)
    let swapped = try labels(in: .b, of: hex)
    #expect(swapped.contains { $0.contains("12 bytes removed") })
    #expect(!swapped.contains { $0.contains("added") })

    window.setContentSize(CGSize(width: 800, height: 600))
    window.contentView?.layoutSubtreeIfNeeded()
    try #require(pane(.b, of: hex).grid.bytesPerRow == 8)
    #expect(try labels(in: .b, of: hex)[1].hasPrefix("Offset 8, unchanged: "))
  }

  /// The missing side of a new file says so once, the other one reads as added.
  @Test func newFileReadsAsAdded() async throws {
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: nil, new: BinaryFiles.stations().new))
    defer { controller.window?.close() }
    let hex = try #require(controller.phase.hex)

    #expect(try labels(in: .a, of: hex) == ["Change 1 of 1. No bytes"])
    let new = try labels(in: .b, of: hex)
    #expect(new[0].hasPrefix("Change 1 of 1. Offset 0, 16 bytes added: 5 3, 5 1, 4 C, 6 9"))
    #expect(new[1].hasPrefix("Offset 1 0, 16 bytes added: "))
  }

  @Test func filesWithoutChangesHaveNoRotor() async throws {
    let bytes = BinaryFiles.stations().old
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: bytes, new: bytes))
    defer { controller.window?.close() }

    let hex = try #require(controller.phase.hex)
    #expect(hex.panes.values.allSatisfy { $0.focusView.accessibilityCustomRotors().isEmpty })
  }

  /// A window that showed before its bytes were compared says how many changes there are.
  @Test func openingAndChoosingTheAlignmentTellTheCount() async throws {
    let bytes = BinaryFiles.firmware()
    let files = try BinaryFiles.comparison(old: bytes.old, new: bytes.new)
    let (goesOn, end) = AsyncStream.makeStream(of: Never.self)
    let controller = try Windows.controller(
      for: try await files.emptySession(keepingLocations: true),
      content: .hex(
        PendingHex { report in
          for await _ in goesOn {}
          return await HexSides.reading(old: files.old, new: files.new, reporting: report)
        }, of: files))
    defer { controller.window?.close() }
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    controller.window?.orderFront(nil)
    let pane = try #require(controller.presentation.leadingPane)
    #expect(pane.documentView.accessibilityPlaceholderValue() == "Comparing…")

    end.finish()
    await controller.phase.filling?.value
    #expect(announcements == ["Files compared. 4 Changes"])
    let hex = controller.phase.hex
    controller.compareByOffset(nil)
    try await Polling.until({ controller.phase.hex !== hex }, remaining: "the bytes by offset")
    #expect(announcements.last == "Compare by Offset. 3 Changes")
  }
}
