import AppKit
import MergeModel
import Testing

@testable import SeamergeUI

/// Images of different sizes in a frame they share while they show together, lined up at their
/// top-left corners as they open or at their centers, in every view; the changes and the
/// spotlight move with the image.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct ImageAlignmentTests {
  /// The window of an icon of 192 by 160 pixels and of a larger one of 256 by 224, once they
  /// are compared, in `view`, with what VoiceOver hears.
  private static func window(view: ImageView = .sideBySide) async throws -> (
    SessionWindowController, ImagePanes, Announcements
  ) {
    let folder = try SampleImages.folder()
    func icon(width: Int, height: Int, named name: String) throws -> URL {
      try SampleImages.write(width: width, height: height, named: name, in: folder) {
        $0.setFillColor(CGColor(srgbRed: 0.2, green: 0.45, blue: 0.9, alpha: 1))
        $0.fill(CGRect(x: 0, y: 0, width: width, height: height))
      }
    }
    let old = try icon(width: 192, height: 160, named: "old.png")
    let new = try icon(width: 256, height: 224, named: "new.png")
    let controller = try await SampleImages.controller(old: old, new: new, view: view)
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.stateDidChange()
    let announcements = Announcements()
    controller.presentation.announce = { announcements.texts.append($0) }
    return (controller, images, announcements)
  }

  /// What VoiceOver hears.
  private final class Announcements {
    var texts: [String] = []
  }

  @Test func imagesOfDifferentSizesShareAFrameAndOpenAtTheirTopLeftCorners() async throws {
    let (controller, images, _) = try await Self.window()
    let (left, right) = (try #require(images.panes[.a]), try #require(images.panes[.b]))
    #expect(left.frameSize == CGSize(width: 256, height: 224))
    #expect(right.frameSize == CGSize(width: 256, height: 224))
    #expect(left.imageOffset == .zero && right.imageOffset == .zero)
    #expect(left.magnification == right.magnification)
    #expect(controller.isSwitchedOn(.alignTopLeftCorners))
    #expect(controller.canPerform(.alignCenters) && controller.canPerform(.alignTopLeftCorners))
  }

  /// Align Centers puts each image into the middle of the frame, on whole pixels, says so, and
  /// checks itself in the menu and the footer; Align Top-Left Corners takes it back.
  @Test func alignCentersPutsEachImageInTheMiddleOfTheFrame() async throws {
    let (controller, images, announcements) = try await Self.window()
    let (left, right) = (try #require(images.panes[.a]), try #require(images.panes[.b]))
    let footer = controller.content.footer

    controller.alignCenters(nil)

    #expect(left.imageOffset == CGPoint(x: 32, y: 32))
    #expect(right.imageOffset == .zero)
    #expect(
      controller.isSwitchedOn(.alignCenters) && !controller.isSwitchedOn(.alignTopLeftCorners))
    #expect(announcements.texts.last == SessionCommand.alignCenters.title)
    #expect(!footer.imageAlignmentControl.isHidden)
    #expect(footer.imageAlignmentControl.selectedSegment == 1)
    // The middle of both images shows at the same place of the panes, the middle of each, which
    // lie within a point of each other where the panes differ in width by a point.
    let leftMiddle = try #require(left.shownImageFrame.map { CGPoint(x: $0.midX, y: $0.midY) })
    let rightMiddle = try #require(right.shownImageFrame.map { CGPoint(x: $0.midX, y: $0.midY) })
    #expect(abs(leftMiddle.x - rightMiddle.x) <= 1, "\(leftMiddle) \(rightMiddle)")
    #expect(abs(leftMiddle.y - rightMiddle.y) < 0.001)

    footer.imageAlignmentControl.selectedSegment = 0
    controller.chooseImageAlignment(footer.imageAlignmentControl)
    #expect(left.imageOffset == .zero)
    #expect(controller.isSwitchedOn(.alignTopLeftCorners))
  }

  /// The alignment holds in Swipe and in Toggle, where the images show in one place, and the
  /// fitted images keep one scale as Toggle switches between them.
  @Test func alignmentHoldsWhereTheImagesShowInOnePlace() async throws {
    let (controller, images, _) = try await Self.window()
    let (left, right) = (try #require(images.panes[.a]), try #require(images.panes[.b]))
    controller.alignCenters(nil)
    controller.toggleScrollSynchronization(nil)
    #expect(!images.isCoupled)
    // Side by side on their own, each image takes its own frame, and the alignment does nothing.
    #expect(left.frameSize == CGSize(width: 192, height: 160))
    #expect(!controller.canPerform(.alignCenters))
    #expect(controller.content.footer.imageAlignmentControl.isHidden)

    controller.showToggle(nil)
    #expect(left.frameSize == CGSize(width: 256, height: 224))
    #expect(left.imageOffset == CGPoint(x: 32, y: 32))
    #expect(controller.canPerform(.alignTopLeftCorners))
    let magnification = images.panes[images.shownInColumn]?.magnification
    controller.showOtherSide(nil)
    #expect(images.panes[images.shownInColumn]?.magnification == magnification)

    controller.showSwipe(nil)
    #expect(left.imageOffset == CGPoint(x: 32, y: 32) && right.imageOffset == .zero)
    #expect(left.frameSize == right.frameSize)
    // The divider stands in the middle of the images.
    let divider = try #require(images.divider)
    let shown = try #require(right.shownImageFrame)
    #expect(abs(divider.dividerX - shown.midX) <= 1)
  }

  /// Images of the same size, and a new file, have nothing to align.
  @Test func alignmentActsOnlyOnImagesOfDifferentSizes() async throws {
    let folder = try SampleImages.folder()
    let (old, new) = try SampleImages.pair(in: folder)
    let same = try await SampleImages.controller(old: old, new: new)
    #expect(!same.canPerform(.alignCenters) && !same.canPerform(.alignTopLeftCorners))
    #expect(same.content.footer.imageAlignmentControl.isHidden)

    let added = try await SampleImages.controller(old: URL(filePath: "/dev/null"), new: new)
    #expect(!added.canPerform(.alignCenters))
  }

  /// In a merge whose side B has another size, the changes of A against the base and the
  /// spotlight over them move with A into the middle of the frame.
  @Test func changesAndTheSpotlightMoveWithTheImage() async throws {
    let folder = try SampleImages.folder()
    let icons = try ImageMerges.write(in: folder)
    let larger = try SampleImages.write(width: 320, height: 320, named: "larger.png", in: folder) {
      $0.setFillColor(CGColor(gray: 0.5, alpha: 1))
      $0.fill(CGRect(x: 0, y: 0, width: 320, height: 320))
    }
    let files = ImageMerges.Files(base: icons.base, a: icons.a, b: larger, output: icons.output)
    let controller = try await ImageMerges.controller(files)
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.stateDidChange()
    let pane = try #require(images.panes[.a])
    #expect(pane.highlight.areas.count > 0)
    let before = pane.highlight.shownRect(of: 0)
    let openings = pane.highlight.spotlightOpenings

    controller.alignCenters(nil)

    let shift = 32 * pane.magnification
    let after = pane.highlight.shownRect(of: 0)
    #expect(abs(after.minX - before.minX - shift) < 0.5)
    #expect(abs(after.minY - before.minY - shift) < 0.5)
    #expect(pane.highlight.spotlightOpenings.count == openings.count)
    for (moved, opening) in zip(pane.highlight.spotlightOpenings, openings) {
      #expect(abs(moved.midX - opening.midX - shift) < 1)
    }
    #expect(pane.screenFrame(ofChange: 0) != .zero)
  }
}
