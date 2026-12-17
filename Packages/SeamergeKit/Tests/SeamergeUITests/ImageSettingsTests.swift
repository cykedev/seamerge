import AppKit
import ImageCompare
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import SeamergeUI

/// The page Images of Settings: the spotlight and the tolerance that a new window starts with,
/// which the controls of a window change only for that window, and the dimming of the spotlight
/// and the opacity of the highlight, which every open window shows at once.
@MainActor
@Suite(.timeLimit(.minutes(1))) struct ImageSettingsTests {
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

  /// Two images of 64 by 48 pixels that differ by a shade of red everywhere, less than 3 %.
  private static func slightlyDifferentPair() throws -> (old: URL, new: URL) {
    let folder = try SampleImages.folder()
    let old = try SampleImages.write(width: 64, height: 48, named: "old.png", in: folder) {
      $0.setFillColor(CGColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1))
      $0.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
    }
    let new = try SampleImages.write(width: 64, height: 48, named: "new.png", in: folder) {
      $0.setFillColor(CGColor(srgbRed: 0.51, green: 0.5, blue: 0.5, alpha: 1))
      $0.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
    }
    return (old, new)
  }

  private static let edit = [PixelRect(x: 96, y: 80, width: 16, height: 16)]

  /// `share` in whole percent, as the settings keep it.
  private static func percent(_ share: Double) -> Int {
    Int((share * 100).rounded())
  }

  @Test func imageSettingsStartAtTheirStandards() {
    let settings = UserSettings.private()

    #expect(settings.showsImageSpotlight)
    #expect(settings.imageDimming == 0.25)
    #expect(settings.imageHighlightOpacity == 0.6)
    #expect(settings.imageTolerance == 0.03)
    // The standards draw as the windows drew before the settings existed.
    let colors = ImageColors(settings: settings, options: DisplayOptions())
    #expect(colors.shade.alphaComponent == 0.25)
    #expect(colors.overlayOpacity == .standard)
    #expect(colors.overlayOpacity.weakest == 0.2 && colors.overlayOpacity.strongest == 0.6)
    let increased = ImageColors(
      settings: settings, options: DisplayOptions(increasesContrast: true))
    #expect(abs(increased.shade.alphaComponent - 0.35) < 0.0001)
    #expect(increased.overlayOpacity == .increased)
    #expect(abs(increased.overlayOpacity.weakest - 0.35) < 0.0001)
    #expect(abs(increased.overlayOpacity.strongest - 0.75) < 0.0001)
  }

  /// The values outlast a launch under the names of the user defaults that are part of the
  /// interface of the app from 1.1.0 on, Exact included, which is no missing value.
  @Test func imageSettingsOutlastALaunchUnderTheirNames() {
    let defaults = UserDefaults.privateSuite()
    let settings = UserSettings(defaults: defaults)

    settings.showsImageSpotlight = false
    settings.imageDimming = 0.4
    settings.imageHighlightOpacity = 0.8
    settings.imageTolerance = 0.07

    #expect(defaults.bool(forKey: "HidesImageSpotlight"))
    #expect(Self.percent(defaults.double(forKey: "ImageDimming")) == 40)
    #expect(Self.percent(defaults.double(forKey: "ImageHighlightOpacity")) == 80)
    #expect(Self.percent(defaults.double(forKey: "ImageTolerance")) == 7)
    let relaunched = UserSettings(defaults: defaults)
    #expect(!relaunched.showsImageSpotlight)
    #expect(relaunched.imageDimming == settings.imageDimming)
    #expect(relaunched.imageHighlightOpacity == settings.imageHighlightOpacity)
    #expect(relaunched.imageTolerance == settings.imageTolerance)

    settings.imageTolerance = 0
    #expect(UserSettings(defaults: defaults).imageTolerance == 0)
  }

  /// A value that is no number reads as the standard, also for the tolerance, where the 0 that
  /// `double(forKey:)` makes of it would be Exact.
  @Test func imageValuesThatAreNoNumberReadAsTheStandard() {
    let defaults = UserDefaults.privateSuite()
    defaults.set("abc", forKey: "ImageTolerance")
    defaults.set("abc", forKey: "ImageDimming")
    defaults.set(Date(), forKey: "ImageHighlightOpacity")

    let settings = UserSettings(defaults: defaults)
    #expect(settings.imageTolerance == 0.03)
    #expect(settings.imageDimming == 0.25)
    #expect(settings.imageHighlightOpacity == 0.6)

    // `defaults write` without a type stores the number as text, which still counts.
    defaults.set("0", forKey: "ImageTolerance")
    #expect(UserSettings(defaults: defaults).imageTolerance == 0)
    defaults.set("0.05", forKey: "ImageTolerance")
    #expect(UserSettings(defaults: defaults).imageTolerance == 0.05)
    defaults.set(0, forKey: "ImageTolerance")
    #expect(UserSettings(defaults: defaults).imageTolerance == 0)
  }

  @Test func imageValuesBeyondTheirRangeBecomeTheNearestOrTheStandard() {
    let defaults = UserDefaults.privateSuite()
    defaults.set(0.9, forKey: "ImageDimming")
    defaults.set(0.1, forKey: "ImageHighlightOpacity")
    defaults.set(0.5, forKey: "ImageTolerance")
    let settings = UserSettings(defaults: defaults)
    #expect(settings.imageDimming == 0.25)
    #expect(settings.imageHighlightOpacity == 0.6)
    #expect(settings.imageTolerance == 0.03)

    settings.imageDimming = 0.95
    #expect(settings.imageDimming == 0.6)
    settings.imageDimming = 0
    #expect(settings.imageDimming == 0.1)
    settings.imageDimming = 0.333
    #expect(settings.imageDimming == 0.33)
    settings.imageHighlightOpacity = 2
    #expect(settings.imageHighlightOpacity == 0.9)
    settings.imageTolerance = 0.4
    #expect(settings.imageTolerance == 0.25)
    settings.imageTolerance = 0.034
    #expect(settings.imageTolerance == 0.03)
    settings.imageTolerance = -1
    #expect(settings.imageTolerance == 0)
  }

  /// The page Images follows General and Ignored Text, and its sliders say their values.
  @Test func settingsHaveAPageOfImagesWhoseSlidersSayTheirValues() throws {
    let controller = SettingsWindowController(
      settings: .private(), updates: nil, displayOptions: DisplayOptions(reducesMotion: true))
    defer { controller.close() }
    let pages = controller.tabs.tabViewItems
    #expect(pages.map(\.label) == ["General", "Ignored Text", "Images"])
    #expect(pages.allSatisfy { $0.image != nil })

    #expect(ImageSettingsView.percentText(0.25) == "25 %")
    #expect(ImageSettingsView.percentText(0.6) == "60 %")
    #expect(ImageSettingsView.dimmingLabel == "Spotlight Dimming")
    #expect(ImageSettingsView.highlightOpacityLabel == "Highlight Opacity")
    let settings = UserSettings.private()
    let view = ImageSettingsView(settings: settings)
    #expect(view.toleranceSelection.wrappedValue == CGFloat(Float(0.03)))
    view.toleranceSelection.wrappedValue = 0.05
    #expect(settings.imageTolerance == 0.05)
    view.toleranceSelection.wrappedValue = 0
    #expect(settings.imageTolerance == 0)
    #expect(SessionWindowController.toleranceText(settings.imageTolerance) == "Exact")
  }

  @Test func aNewWindowStartsWithTheToleranceAndTheSpotlightOfSettings() async throws {
    let (old, new) = try Self.pair()
    let settings = UserSettings.private()
    settings.imageTolerance = 0.02
    settings.showsImageSpotlight = false

    let controller = try await SampleImages.controller(old: old, new: new, settings: settings)
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.stateDidChange()

    #expect(controller.imageDisplay.tolerance == 0.02)
    #expect(images.changes?.areas == Self.edit)
    let footer = controller.content.footer
    #expect(footer.imageToleranceField.stringValue == "2 %")
    #expect(footer.imageSpotlightButton.state == .off)
    #expect(images.panes.values.allSatisfy { !$0.highlight.showsSpotlight })
    let item = NSMenuItem(
      title: "", action: SessionCommand.toggleChangeSpotlight.action, keyEquivalent: "")
    #expect(controller.validateUserInterfaceItem(item) && item.state == .off)
  }

  /// With the standard of 3 %, images that differ only below it open saying so, in the subtitle,
  /// the toolbar and to VoiceOver, never that they have no changes.
  @Test func aNewWindowSaysWhatTheStandardToleranceLeavesOut() async throws {
    let (old, new) = try Self.slightlyDifferentPair()
    let controller = try await SampleImages.controller(old: old, new: new, settings: .private())
    var announcements: [String] = []
    controller.presentation.announce = { announcements.append($0) }
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    controller.stateDidChange()

    #expect(images.outcome == .compared(.changesWithinTolerance(0.03)))
    #expect(images.subtitle == "No changes above 3 % tolerance")
    #expect(SessionToolbar.countText(controller.toolbarCount) == "No Changes Above 3 %")
    #expect(controller.content.footer.imageToleranceField.stringValue == "3 %")
    #expect(!announcements.contains { $0.contains("No visible changes") || $0 == "No changes" })

    // Images with the same pixels still have no visible changes at any tolerance.
    let folder = try SampleImages.folder()
    let same = try SampleImages.write(width: 64, height: 48, named: "same.png", in: folder) {
      $0.setFillColor(CGColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1))
      $0.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
    }
    let reencoded = try SampleImages.write(
      width: 64, height: 48, as: .tiff, named: "same.tiff", in: folder
    ) {
      $0.setFillColor(CGColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1))
      $0.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
    }
    let unchanged = try await SampleImages.controller(
      old: same, new: reencoded, settings: .private())
    let unchangedImages = try #require(unchanged.phase.images)
    await unchangedImages.waitForComparison()
    #expect(unchangedImages.subtitle == "No visible changes")
  }

  /// The slider, the menu commands and the switch of a window change that window only; Settings
  /// and the next window keep their own.
  @Test func theControlsOfAWindowLeaveSettingsAlone() async throws {
    let (old, new) = try Self.pair()
    let settings = UserSettings.private()
    let controller = try await SampleImages.controller(old: old, new: new, settings: settings)
    await controller.phase.images?.waitForComparison()
    controller.showHighlight(nil)
    let slider = controller.content.footer.imageToleranceSlider

    slider.doubleValue = 0.1
    controller.chooseImageTolerance(slider)
    controller.increaseTolerance(nil)
    controller.toggleChangeSpotlight(nil)
    #expect(controller.imageDisplay.tolerance == 0.11 && !controller.imageDisplay.showsSpotlight)
    controller.compareExactPixels(nil)
    #expect(controller.imageDisplay.tolerance == 0)

    #expect(settings.imageTolerance == 0.03)
    #expect(settings.showsImageSpotlight)
    let next = try await SampleImages.controller(old: old, new: new, settings: settings)
    #expect(next.imageDisplay.tolerance == 0.03 && next.imageDisplay.showsSpotlight)
  }

  /// Every open window of images, a comparison and a merge, draws the new dimming and opacity
  /// as soon as Settings change them, with the step of increased contrast on top.
  @Test func openWindowsFollowTheDimmingAndTheOpacityAtOnce() async throws {
    let (old, new) = try Self.pair()
    let settings = UserSettings.private()
    let comparison = try await SampleImages.controller(old: old, new: new, settings: settings)
    let contrasted = try await SampleImages.controller(
      old: old, new: new,
      options: DisplayOptions(increasesContrast: true, reducesMotion: true), settings: settings)
    let merge = try await ImageMerges.controller(
      try ImageMerges.write(in: try SampleImages.folder()), settings: settings)
    let windows = [comparison, contrasted, merge]
    func panes(_ controller: SessionWindowController) throws -> [ImagePaneView] {
      Array(try #require(controller.phase.images).panes.values)
    }
    #expect(try panes(merge).count == 3)

    settings.imageDimming = 0.4
    settings.imageHighlightOpacity = 0.75

    for controller in windows {
      let contrast = controller === contrasted
      for pane in try panes(controller) {
        #expect(abs(pane.highlight.shade.alphaComponent - (contrast ? 0.5 : 0.4)) < 0.0001)
        let opacity = pane.highlight.overlayOpacity
        #expect(abs(opacity.strongest - (contrast ? 0.9 : 0.75)) < 0.0001)
        #expect(abs(opacity.weakest - (contrast ? 0.4 : 0.25)) < 0.0001)
      }
    }

    // Increased contrast adds its step only up to 90 % of magenta and 70 % of dimming, so that
    // the changed pixel and the image around it stay readable at the strongest settings.
    settings.imageHighlightOpacity = 0.9
    settings.imageDimming = 0.6
    for pane in try panes(contrasted) {
      #expect(abs(pane.highlight.overlayOpacity.strongest - 0.9) < 0.0001)
      #expect(abs(pane.highlight.overlayOpacity.weakest - 0.45) < 0.0001)
      #expect(abs(pane.highlight.shade.alphaComponent - 0.7) < 0.0001)
    }
    settings.imageHighlightOpacity = 0.8
    for pane in try panes(contrasted) {
      #expect(abs(pane.highlight.overlayOpacity.strongest - 0.9) < 0.0001)
    }
  }

  @Test func theViewOfANewWindowOutlastsALaunchUnderItsName() {
    let defaults = UserDefaults.privateSuite()
    let settings = UserSettings(defaults: defaults)
    #expect(settings.imageView == .swipe)

    for view in ImageView.allCases {
      settings.imageView = view
      #expect(UserSettings(defaults: defaults).imageView == view)
    }
    #expect(defaults.string(forKey: "ImageView") == "toggle")
    settings.imageView = .sideBySide
    #expect(defaults.string(forKey: "ImageView") == "sideBySide")

    defaults.set("blink", forKey: "ImageView")
    #expect(UserSettings(defaults: defaults).imageView == .swipe)
  }

  /// A comparison opens in the view of Settings, and a merge in Highlight if Settings choose it.
  ///
  /// Else a merge shows its images side by side; images that cannot be compared pixel by pixel
  /// show Swipe for Highlight. A view chosen in a window leaves Settings alone.
  @Test func aNewWindowOpensInTheViewOfSettings() async throws {
    let (old, new) = try Self.pair()
    let settings = UserSettings.private()
    for view in ImageView.allCases {
      settings.imageView = view
      let controller = try await SampleImages.controller(
        old: old, new: new, settings: settings, view: nil)
      let images = try #require(controller.phase.images)
      #expect(controller.imageDisplay.view == view)
      #expect(images.showsOverlay == (view == .highlight), "\(view)")
      #expect(images.showsDivider == (view == .swipe), "\(view)")
      #expect(images.showsInOnePlace == view.usesSingleColumn, "\(view)")
    }

    let files = try ImageMerges.write(in: try SampleImages.folder())
    for (view, shown) in [(ImageView.highlight, ImageView.highlight), (.swipe, .sideBySide)] {
      settings.imageView = view
      let merge = try await ImageMerges.controller(files, settings: settings)
      let images = try #require(merge.phase.images)
      #expect(images.showsOverlay == (shown == .highlight), "\(view)")
      #expect(!images.showsInOnePlace)
    }

    settings.imageView = .highlight
    let folder = try SampleImages.folder()
    let small = try SampleImages.write(width: 20, height: 20, named: "small.png", in: folder) {
      $0.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
    }
    let large = try SampleImages.write(width: 40, height: 30, named: "large.png", in: folder) {
      $0.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
    }
    let resized = try await SampleImages.controller(
      old: small, new: large, settings: settings, view: nil)
    await resized.phase.images?.waitForComparison()
    #expect(resized.phase.images?.showsDivider == true)
    #expect(resized.phase.images?.showsOverlay == false)

    let controller = try await SampleImages.controller(
      old: old, new: new, settings: settings, view: nil)
    controller.showToggle(nil)
    #expect(controller.imageDisplay.view == .toggle)
    #expect(settings.imageView == .highlight)
  }

  /// A merge whose sides changed the base only below the tolerance says so, not that neither
  /// side changed it.
  @Test func aMergeSaysWhatTheToleranceLeavesOut() async throws {
    let folder = try SampleImages.folder()
    func gray(_ red: CGFloat, named name: String) throws -> URL {
      try SampleImages.write(width: 64, height: 48, named: name, in: folder) {
        $0.setFillColor(CGColor(srgbRed: red, green: 0.5, blue: 0.5, alpha: 1))
        $0.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
      }
    }
    let files = ImageMerges.Files(
      base: try gray(0.5, named: "base.png"), a: try gray(0.51, named: "a.png"),
      b: try gray(0.5, named: "b.png"), output: try gray(0.5, named: "logo.png"))
    let controller = try await ImageMerges.controller(files, settings: .private())
    let images = try #require(controller.phase.images)
    await images.waitForComparison()

    #expect(images.subtitle == "No changes above 3 % tolerance")
    controller.compareExactPixels(nil)
    await images.waitForTolerance()
    #expect(images.subtitle.hasPrefix("1 change from A"))
  }
}
