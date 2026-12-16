import AppKit
import MergeModel
import PaneKit
import SwiftUI
import Testing

@testable import SeamergeUI

/// Two images in a single column: one side at a time, the other one on Space, Show Other Side and
/// the segmented control in the header, at once and at the same place, with the header naming the
/// side that shows.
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

  /// The window of a pair of images in a single column, once they are compared, with what
  /// VoiceOver hears.
  private static func column() async throws -> (SessionWindowController, ImagePanes, Announcements)
  {
    let (controller, images, announcements) = try await window()
    await images.waitForComparison()
    controller.showToggle(nil)
    return (controller, images, announcements)
  }

  /// The segmented control in the header of the single column of `controller`.
  private static func segments(of controller: SessionWindowController) throws
    -> NSSegmentedControl
  {
    let view = try #require(controller.window?.contentView)
    controller.layout.view.layoutSubtreeIfNeeded()
    return try #require(Self.descendants(of: view).compactMap { $0 as? NSSegmentedControl }.first)
  }

  private static func descendants(of view: NSView) -> [NSView] {
    view.subviews + view.subviews.flatMap(descendants)
  }

  /// Clicks segment `index` of `control`, as the system does.
  private static func click(_ index: Int, of control: NSSegmentedControl) throws {
    control.selectedSegment = index
    let action = try #require(control.action)
    #expect(NSApp.sendAction(action, to: control.target, from: control))
  }

  @Test func segmentsSpaceAndTheMenuShowTheSameSide() async throws {
    let (controller, images, announcements) = try await Self.column()
    let control = try Self.segments(of: controller)
    #expect(control.segmentCount == 2 && control.selectedSegment == 1)
    #expect(controller.layout.columnHeaderImages == .side(.b))

    try Self.click(0, of: control)
    #expect(images.columnImages == .side(.a))
    #expect(controller.layout.columnHeaderImages == .side(.a))
    #expect(announcements.texts.last == "Showing Earlier Version")
    #expect(try Self.segments(of: controller).selectedSegment == 0)

    try press(SessionCommand.space, in: controller)
    #expect(images.columnImages == .side(.b))
    #expect(try Self.segments(of: controller).selectedSegment == 1)
  }

  @Test func segmentsHaveHelpTagsAndNamesForVoiceOver() async throws {
    let (controller, _, _) = try await Self.column()
    let control = try Self.segments(of: controller)
    #expect(control.toolTip(forSegment: 0) == "Show Earlier Version")
    #expect(control.toolTip(forSegment: 1) == "Show Working Copy")
    #expect(control.image(forSegment: 0)?.accessibilityDescription?.hasPrefix("A, ") == true)
    #expect(control.image(forSegment: 1)?.accessibilityDescription?.hasPrefix("B, ") == true)
    #expect(control.accessibilityLabel() == "Shown Image")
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

    controller.showToggle(nil)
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
    controller.showToggle(nil)
    controller.actualSize(nil)
    controller.zoomIn(nil)
    right.scrollView.contentView.scroll(to: CGPoint(x: 120, y: 80))
    #expect(right.visibleOrigin == CGPoint(x: 120, y: 80))

    controller.showOtherSide(nil)
    #expect(left.magnification == right.magnification)
    #expect(left.visibleOrigin == CGPoint(x: 120, y: 80))

    // Back side by side, the other image stands where the shown one stood.
    left.scrollView.contentView.scroll(to: CGPoint(x: 60, y: 40))
    controller.showSideBySide(nil)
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
    controller.showToggle(nil)
    controller.filterFiles(nil)
    #expect(window.firstResponder is NSText)

    try press(SessionCommand.space, in: controller)
    #expect(images.shownInColumn == .b)
  }

  /// A new image has no other image to toggle to: Toggle stays off, and Space does nothing.
  @Test func newImageHasNoOtherSideToToggleTo() async throws {
    let (controller, images, _) = try await Self.window(old: URL(filePath: "/dev/null"))
    #expect(!controller.canPerform(.showToggle) && !controller.canPerform(.showSwipe))
    controller.showToggle(nil)
    #expect(controller.shownImageView == .sideBySide)
    let shown = images.shownInColumn
    try press(SessionCommand.space, in: controller)
    #expect(images.shownInColumn == shown)
    #expect(!controller.layout.showsSingleColumn)
  }

  @Test func headerOfTheColumnNamesTheShownSide() async throws {
    let (controller, _, _) = try await Self.window()
    controller.showToggle(nil)
    #expect(controller.layout.columnHeaderImages == .side(.b))
    controller.showOtherSide(nil)
    #expect(controller.layout.columnHeaderImages == .side(.a))
    controller.showSideBySide(nil)
    controller.showToggle(nil)
    #expect(controller.layout.columnHeaderImages == .side(.a))
  }

  @Test func headerOfTheColumnOfLinesNamesBothSides() async throws {
    let text = try Windows.controller(for: try await SampleDiffs.greeting())
    text.showSingleColumn(nil)
    #expect(text.layout.columnHeaderImages == nil)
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
  func badgeInTheSegmentKeepsTheColorAndContrastOfABadge(look: Look) async throws {
    let theme = DisplayOptions(increasesContrast: look.increasesContrast).theme
    let badge = ColumnImagesControl.badge(of: .a, theme: theme, spokenName: "A, old.png")
    #expect(badge.accessibilityDescription == "A, old.png")
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(badge.size.width) * 2,
        pixelsHigh: Int(badge.size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
        bitsPerPixel: 0))
    bitmap.size = badge.size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    look.appearance.performAsCurrentDrawingAppearance {
      badge.draw(in: CGRect(origin: .zero, size: badge.size))
    }
    NSGraphicsContext.restoreGraphicsState()
    let fill = try #require(Contrast.resolve(theme.chosenFill(for: .a), in: look.appearance))
    let letter = try #require(
      Contrast.resolve(theme.chosenSignColor(for: .a), in: look.appearance))
    // Somewhere along the middle the badge shows its fill at full strength, opaque on whatever
    // the segment stands on, in the colors of the appearance in which it is drawn, and its
    // letter keeps the contrast of the badges of the headers.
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
