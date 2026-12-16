import AppKit
import MergeModel
import PaneKit
import SwiftUI
import Testing

@testable import SeamergeUI

/// Two images in a single column: one side at a time, the other one on Space and Show Other
/// Side, at once and at the same place, with the header naming the side that shows.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct ImageColumnTests {
  /// The window of a pair of images of `width` by `height` pixels, or of a new image for an `old`
  /// of `/dev/null`, with what VoiceOver hears.
  private static func window(
    old: URL? = nil, width: Int = 640, height: Int = 480
  ) async throws -> (SessionWindowController, ImagePanes, Announcements) {
    let folder = try SampleImages.folder()
    let (pairOld, new) = try SampleImages.pair(width: width, height: height, in: folder)
    let controller = try await SampleImages.controller(old: old ?? pairOld, new: new)
    let images = try #require(controller.phase.images)
    let announcements = Announcements()
    controller.presentation.announce = { announcements.texts.append($0) }
    return (controller, images, announcements)
  }

  /// What VoiceOver hears.
  private final class Announcements {
    var texts: [String] = []
  }

  @Test func spaceShowsTheOtherSideOnlyInASingleColumn() async throws {
    let (controller, images, announcements) = try await Self.window()
    let window = try #require(controller.window)
    let left = try #require(images.panes[.a])
    let right = try #require(images.panes[.b])
    #expect(!controller.canPerform(.showOtherSide))
    try press(SessionCommand.space, in: controller)
    #expect(images.shownInColumn == .b)
    #expect(left.window === window && right.window === window)

    controller.showSingleColumn(nil)
    #expect(right.window === window && left.window == nil)
    #expect(window.firstResponder === right)
    #expect(controller.canPerform(.showOtherSide))

    try press(SessionCommand.space, in: controller)
    #expect(images.shownInColumn == .a)
    #expect(left.window === window && right.window == nil)
    #expect(window.firstResponder === left)
    #expect(announcements.texts.last == "Showing Earlier Version")

    controller.showOtherSide(nil)
    #expect(images.shownInColumn == .b && right.window === window)
    #expect(announcements.texts.last == "Showing Working Copy")
  }

  @Test func otherSideShowsAtTheSameZoomAndPlace() async throws {
    let (controller, images, _) = try await Self.window(width: 2400, height: 1800)
    let left = try #require(images.panes[.a])
    let right = try #require(images.panes[.b])
    controller.showSingleColumn(nil)
    controller.actualSize(nil)
    controller.zoomIn(nil)
    right.scrollView.contentView.scroll(to: CGPoint(x: 120, y: 80))
    #expect(right.visibleOrigin == CGPoint(x: 120, y: 80))

    controller.showOtherSide(nil)
    #expect(left.magnification == right.magnification)
    #expect(left.visibleOrigin == CGPoint(x: 120, y: 80))

    // Back side by side, the other image stands where the shown one stood.
    left.scrollView.contentView.scroll(to: CGPoint(x: 60, y: 40))
    controller.showAlignedLines(nil)
    #expect(right.window != nil)
    #expect(right.magnification == left.magnification)
    #expect(right.visibleOrigin == CGPoint(x: 60, y: 40))
  }

  @Test func spaceTypesWhereTextHasTheFocus() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(width: 640, height: 480, in: folder)
    let controller = try await SampleImages.windowOfSeveralFiles(old: old, new: new)
    let window = try #require(controller.window)
    defer { window.close() }
    let images = try #require(controller.phase.images)
    controller.showSingleColumn(nil)
    controller.filterFiles(nil)
    #expect(window.firstResponder is NSText)

    try press(SessionCommand.space, in: controller)
    #expect(images.shownInColumn == .b)
  }

  @Test func newImageShowsItsEmptyOtherSideAndSpaceComesBack() async throws {
    let (controller, images, _) = try await Self.window(old: URL(filePath: "/dev/null"))
    let window = try #require(controller.window)
    controller.showSingleColumn(nil)
    try press(SessionCommand.space, in: controller)
    #expect(images.shownInColumn == .a)
    #expect(window.firstResponder === images.panes[.a])
    try press(SessionCommand.space, in: controller)
    #expect(images.shownInColumn == .b)
  }

  @Test func headerOfTheColumnNamesTheShownSide() async throws {
    let (controller, _, _) = try await Self.window()
    controller.showSingleColumn(nil)
    #expect(controller.layout.columnHeaderRole == .b)
    controller.showOtherSide(nil)
    #expect(controller.layout.columnHeaderRole == .a)
    controller.showAlignedLines(nil)
    controller.showSingleColumn(nil)
    #expect(controller.layout.columnHeaderRole == .a)
  }

  @Test func headerOfTheColumnOfLinesNamesBothSides() async throws {
    let text = try Windows.controller(for: try await SampleDiffs.greeting())
    text.showSingleColumn(nil)
    #expect(text.layout.columnHeaderRole == nil)
  }

  @Test func showOtherSideIsAViewCommandForImagesInASingleColumnOnly() async throws {
    #expect(SessionCommand.groups(in: .view).contains { $0.contains(.showOtherSide) })
    #expect(SessionCommand.showOtherSide.title == "Show Other Side")
    #expect(SessionCommand.showOtherSide.keyEquivalent(in: .diff) == nil)
    #expect(SessionCommand.showOtherSide.blockModeKeys(in: .diff) == [Keystroke(" ")])
    #expect(SessionCommand.showOtherSide.blockModeKeys(in: .merge).isEmpty)
    let entries = ShortcutOverview(kind: .diff).groups.flatMap(\.entries)
    #expect(entries.first { $0.command == .showOtherSide }?.singleKeys == "Space")

    let text = try Windows.controller(for: try await SampleDiffs.greeting())
    text.showSingleColumn(nil)
    #expect(!text.canPerform(.showOtherSide))
    try press(SessionCommand.space, in: text)
    #expect(text.presentation.lineArrangement == .singleColumn)
  }

  @Test(arguments: Look.all)
  func badgeOfTheOtherSideKeepsTheColorAndContrastOfABadge(look: Look) async throws {
    let theme = DisplayOptions(increasesContrast: look.increasesContrast).theme
    let header = try #require(
      SideHeader.headers(of: try await SampleDiffs.greeting(), context: SessionContext())[.a])
    let host = NSHostingView(rootView: OtherSideHint(other: header, theme: theme))
    host.appearance = look.appearance
    host.frame.size = host.fittingSize
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    let fill = try #require(Contrast.resolve(theme.chosenFill(for: .a), in: look.appearance))
    let letter = try #require(
      Contrast.resolve(theme.chosenSignColor(for: .a), in: look.appearance))
    // Somewhere along the middle the badge shows its fill at full strength, opaque on whatever
    // the header stands on, and its letter keeps the contrast of the badges of the headers.
    let row = bitmap.pixelsHigh / 2
    let shows = (0..<bitmap.pixelsWide).contains { x in
      guard let color = bitmap.colorAt(x: x, y: row)?.usingColorSpace(.sRGB) else { return false }
      return color.alphaComponent > 0.99
        && abs(color.redComponent - fill.redComponent) < 0.03
        && abs(color.greenComponent - fill.greenComponent) < 0.03
        && abs(color.blueComponent - fill.blueComponent) < 0.03
    }
    #expect(shows, "\(look.name)")
    #expect(Contrast.ratio(Contrast.over(letter, fill), fill) >= 3)
  }

  @Test func singleColumnOfImagesSaysWhatItDoesInItsHelpTag() {
    #expect(
      LineArrangement.singleColumn.help(showingImages: true) == "Show both images in one place")
    #expect(
      LineArrangement.singleColumn.help(showingImages: false)
        == LineArrangement.singleColumn.help)
    #expect(LineArrangement.aligned.help(showingImages: true) == LineArrangement.aligned.help)
  }
}
