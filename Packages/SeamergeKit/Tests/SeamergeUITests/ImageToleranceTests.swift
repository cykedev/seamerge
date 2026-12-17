import AppKit
import ImageCompare
import MergeModel
import Testing

@testable import SeamergeUI

/// The tolerance of Highlight: a slider in the footer, exact as the window opens, and Exact
/// Pixels, Increase Tolerance and Decrease Tolerance in the Compare menu; moving it thins out the
/// changes from the differences of the one comparison, without comparing the images again.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct ImageToleranceTests {
  /// Two images of 320 by 240 pixels, the newer one a shade lighter everywhere, as after saving
  /// again, and with a dark square of 16 pixels at 96, 80 from the top left.
  private static func pair() throws -> (old: URL, new: URL) {
    let folder = try SampleImages.folder()
    let old = try SampleImages.write(width: 320, height: 240, named: "old.png", in: folder) {
      $0.setFillColor(CGColor(srgbRed: 0.85, green: 0.85, blue: 0.85, alpha: 1))
      $0.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
    }
    let new = try SampleImages.write(width: 320, height: 240, named: "new.png", in: folder) {
      $0.setFillColor(CGColor(srgbRed: 0.86, green: 0.86, blue: 0.86, alpha: 1))
      $0.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
      $0.setFillColor(CGColor(srgbRed: 0.1, green: 0.1, blue: 0.1, alpha: 1))
      // The origin lies at the bottom left: 240 - 80 - 16.
      $0.fill(CGRect(x: 96, y: 144, width: 16, height: 16))
    }
    return (old, new)
  }

  private static let whole = [PixelRect(x: 0, y: 0, width: 320, height: 240)]
  private static let edit = [PixelRect(x: 96, y: 80, width: 16, height: 16)]

  @Test func toleranceLeavesOutWhatMovesLessWithoutComparingAgain() async throws {
    let (old, new) = try Self.pair()
    let controller = try await SampleImages.controller(old: old, new: new)
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.showHighlight(nil)
    controller.stateDidChange()
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    #expect(images.changes?.areas == Self.whole)
    let exact = try #require(images.exactComparison)
    let footer = controller.content.footer
    let slider = footer.imageToleranceSlider
    #expect(!slider.isHidden && footer.comparisonModeButton.isHidden)
    #expect(footer.imageToleranceField.stringValue == "Exact")
    #expect(!controller.canPerform(.decreaseTolerance) && controller.canPerform(.increaseTolerance))

    // The slider sends its value as it moves; each value is a threshold over the differences.
    slider.doubleValue = 0.02
    controller.chooseImageTolerance(slider)
    await images.waitForTolerance()
    #expect(images.changes?.areas == Self.edit)
    #expect(images.exactComparison == exact)
    #expect(SessionToolbar.countText(controller.toolbarCount) == "1 Change")
    #expect(footer.imageToleranceField.stringValue == "2 %")
    #expect(images.panes[.b]?.highlight.areas == [CGRect(x: 96, y: 80, width: 16, height: 16)])
    controller.selectNextChange(nil)
    #expect(images.changes?.current == 0)

    controller.decreaseTolerance(nil)
    controller.decreaseTolerance(nil)
    #expect(announcements.last == "Exact")
    await images.waitForTolerance()
    #expect(images.changes?.areas == Self.whole)

    controller.increaseTolerance(nil)
    #expect(announcements.last == "1 %")
    controller.compareExactPixels(nil)
    #expect(announcements.last == "Exact")
    await images.waitForTolerance()
    #expect(images.changes?.areas == Self.whole)
    let item = NSMenuItem(
      title: "", action: SessionCommand.compareExactPixels.action, keyEquivalent: "")
    #expect(controller.validateUserInterfaceItem(item) && item.state == .on)
  }

  /// Images that differ only by what the tolerance leaves out have no changes above it, which the
  /// subtitle, the toolbar and VoiceOver say, rather than that nothing changed.
  @Test func aToleranceAboveEveryDifferenceSaysThatItLeavesTheChangesOut() async throws {
    let folder = try SampleImages.folder()
    let old = try SampleImages.write(width: 64, height: 48, named: "old.png", in: folder) {
      $0.setFillColor(CGColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1))
      $0.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
    }
    let new = try SampleImages.write(width: 64, height: 48, named: "new.png", in: folder) {
      $0.setFillColor(CGColor(srgbRed: 0.51, green: 0.5, blue: 0.5, alpha: 1))
      $0.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
    }
    let controller = try await SampleImages.controller(old: old, new: new)
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.showHighlight(nil)
    for _ in 1...3 {
      controller.increaseTolerance(nil)
    }
    await images.waitForTolerance()
    controller.stateDidChange()
    #expect(images.outcome == .compared(.changesWithinTolerance(0.03)))
    #expect(SessionToolbar.countText(controller.toolbarCount) == "No Changes Above 3 %")
    #expect(images.subtitle == "No changes above 3 % tolerance")
    #expect(controller.window?.subtitle.hasPrefix("No changes above 3 % tolerance ·") == true)
    #expect(images.panes[.b]?.highlight.pixels == nil)
    #expect(!controller.canPerform(.nextChange))

    // Exact again, the pixels that differ count.
    controller.compareExactPixels(nil)
    await images.waitForTolerance()
    #expect(images.subtitle == "1 change")
  }

  /// The tolerance governs the count, the spotlight and the overlay in every view, so the slider
  /// shows it in every view of compared images, and the Compare menu changes it there.
  @Test func toleranceShowsInEveryViewAndStandsInTheCompareMenu() async throws {
    #expect(
      SessionCommand.groups(in: .compare).contains([
        .compareExactPixels, .increaseTolerance, .decreaseTolerance,
      ]))
    #expect(SessionCommand.increaseTolerance.title == "Increase Tolerance")
    let (old, new) = try Self.pair()
    let controller = try await SampleImages.controller(old: old, new: new)
    await controller.phase.images?.waitForComparison()
    controller.showHighlight(nil)
    controller.increaseTolerance(nil)
    let footer = controller.content.footer
    for view in [SessionCommand.showSwipe, .showSideBySide, .showToggle] {
      _ = NSApp.sendAction(view.action, to: controller, from: nil)
      #expect(!footer.imageToleranceSlider.isHidden)
      #expect(footer.imageToleranceField.stringValue == "1 %")
      // The slider carries its name before it, so that it says what it chooses without a
      // help tag; VoiceOver hears the name from the slider itself.
      footer.layoutSubtreeIfNeeded()
      let name = footer.imageToleranceNameField
      #expect(!name.isHidden && name.stringValue == "Tolerance")
      #expect(name.frame.maxX <= footer.imageToleranceSlider.frame.minX)
      #expect(name.frame.minX >= footer.imageSpotlightButton.frame.maxX)
      #expect(!name.isAccessibilityElement())
      #expect(footer.imageToleranceSlider.accessibilityLabel() == "Tolerance")
      #expect(
        controller.canPerform(.increaseTolerance) && controller.canPerform(.decreaseTolerance))
    }

    let text = try Windows.controller(for: try await SampleDiffs.greeting())
    #expect(!text.canPerform(.compareExactPixels))
    #expect(text.content.footer.imageToleranceSlider.isHidden)
    #expect(text.content.footer.imageToleranceNameField.isHidden)
    #expect(!text.content.footer.comparisonModeButton.isHidden)
  }

  /// Images of different sizes are not compared pixel by pixel, so neither the spotlight nor the
  /// tolerance has anything to act on: the footer leaves them out, as it leaves out the choice of
  /// the alignment where it has no effect, and the menus disable them.
  @Test func imagesOfDifferentSizesOfferNeitherSpotlightNorTolerance() async throws {
    let folder = try SampleImages.folder()
    let old = try SampleImages.write(width: 256, height: 256, named: "old.png", in: folder) {
      $0.setFillColor(CGColor(gray: 0.5, alpha: 1))
      $0.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
    }
    let new = try SampleImages.write(width: 320, height: 320, named: "new.png", in: folder) {
      $0.setFillColor(CGColor(gray: 0.5, alpha: 1))
      $0.fill(CGRect(x: 0, y: 0, width: 320, height: 320))
    }
    // The window was left in Highlight, which has nothing to show here: it shows Swipe.
    let controller = try await SampleImages.controller(old: old, new: new, view: .highlight)
    let images = try #require(controller.phase.images)
    let footer = controller.content.footer
    // Not even while the comparison runs: images of different sizes are never compared.
    #expect(footer.imageSpotlightButton.isHidden && footer.imageToleranceSlider.isHidden)
    #expect(controller.shownImageView == .swipe)
    await images.waitForComparison()
    controller.stateDidChange()
    #expect(images.outcome == .compared(.sizeChanged))
    #expect(!images.comparesPixels)
    try Self.expectNeitherSpotlightNorTolerance(in: controller)

    // Images of the same size keep both.
    let (same, other) = try Self.pair()
    let compared = try await SampleImages.controller(old: same, new: other)
    #expect(compared.phase.images?.comparesPixels == true)
    #expect(!compared.content.footer.imageSpotlightButton.isHidden)
    #expect(!compared.content.footer.imageToleranceSlider.isHidden)
  }

  /// Images too large to compare are treated as images of different sizes: no spotlight, no
  /// tolerance, no Highlight; a window in Highlight shows them in Swipe.
  @Test func imagesTooLargeToCompareOfferNeitherSpotlightNorTolerance() async throws {
    let (old, new) = try Self.pair()
    let controller = try await SampleImages.controller(old: old, new: new, view: .highlight)
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.stateDidChange()
    #expect(controller.shownImageView == .highlight)
    #expect(images.showsOverlay && !images.showsDivider)

    // The window of several files keeps how two images compared, and shows them as such.
    controller.showImages(images.sides, compared: .tooLarge)
    controller.stateDidChange()
    let shown = try #require(controller.phase.images)
    #expect(shown.outcome == .compared(.tooLarge) && !shown.comparesPixels)
    #expect(controller.shownImageView == .swipe)
    #expect(!shown.showsOverlay && shown.showsDivider)
    #expect(shown.subtitle == "Too large to compare pixels")
    try Self.expectNeitherSpotlightNorTolerance(in: controller)
  }

  /// Expects the window to offer neither the spotlight nor the tolerance nor Highlight, in the
  /// footer, the menus and the toolbar, in every view it can show.
  private static func expectNeitherSpotlightNorTolerance(
    in controller: SessionWindowController
  ) throws {
    let footer = controller.content.footer
    let group = try #require(
      controller.window?.toolbar?.items.first { $0.itemIdentifier == .imageView }
        as? NSToolbarItemGroup)
    for view in [SessionCommand.showSideBySide, .showSwipe, .showToggle] {
      _ = NSApp.sendAction(view.action, to: controller, from: nil)
      #expect(controller.shownImageView?.command == view)
      #expect(footer.imageSpotlightButton.isHidden, "\(view)")
      #expect(footer.imageToleranceSlider.isHidden && footer.imageToleranceField.isHidden)
      #expect(footer.imageToleranceNameField.isHidden)
      #expect(!footer.imageZoomField.isHidden)
      #expect(group.subitems.map(\.isEnabled) == [true, false, true, true])
    }
    for command in [
      SessionCommand.showHighlight, .toggleChangeSpotlight, .compareExactPixels,
      .increaseTolerance, .decreaseTolerance,
    ] {
      let item = NSMenuItem(title: command.title, action: command.action, keyEquivalent: "")
      #expect(!controller.validateUserInterfaceItem(item), "\(command)")
    }
  }
}
