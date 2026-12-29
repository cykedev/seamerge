import AppKit
import Testing

@testable import SeamergeUI

/// Draws the pictures of a merge of images: with its conflict open and with a side chosen, in
/// every look, without color, with reduced transparency, in the smallest window and without a
/// base.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct ImageMergePicturesTests {
  /// Draws the window that merges the icons in `look` with `options` at `size`, or its least
  /// size for `nil`, as the window in front if `isActive`, once the images are compared, after
  /// `prepare`, once they are decoded.
  private static func picture(
    look: Look, options: DisplayOptions, size: CGSize? = CGSize(width: 1200, height: 560),
    withBase: Bool = true, isActive: Bool = false, named name: String,
    prepare: (SessionWindowController) -> Void = { _ in }
  ) async throws {
    let files = try ImageMerges.write(withBase: withBase, in: try SampleImages.folder())
    let controller = try await ImageMerges.controller(
      files, options: options, window: isActive ? ActiveSessionWindow() : SessionWindow())
    let window = try #require(controller.window)
    defer { window.close() }
    Rendering.prepare(window, size: size ?? window.contentMinSize, appearance: look.appearance)
    if isActive {
      // What a window hears as it comes to the front, which SwiftUI draws its controls after.
      NotificationCenter.default.post(name: NSWindow.didBecomeMainNotification, object: window)
      NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
    }
    controller.layout.placeDividers()
    window.contentView?.layoutSubtreeIfNeeded()
    let images = try #require(controller.phase.images)
    await images.waitForComparison()
    prepare(controller)
    window.contentView?.layoutSubtreeIfNeeded()
    for pane in images.panes.values {
      await pane.waitForRendition()
      pane.highlight.displayIfNeeded()
      await pane.highlight.waitForMasks()
    }
    controller.stateDidChange()
    try Rendering.write(Rendering.bitmap(of: window), named: name)
  }

  @Test(arguments: Look.all)
  func openMergeIsPicturedInEveryLook(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(increasesContrast: look.increasesContrast),
      named: "image-merge-open-\(look.name)")
  }

  @Test(arguments: Look.all)
  func chosenSideIsPicturedInEveryLook(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(increasesContrast: look.increasesContrast),
      named: "image-merge-chosen-\(look.name)"
    ) { controller in
      controller.perform(.useA)
    }
  }

  @Test(arguments: [Look.light, .dark])
  func mergeIsPicturedInHighlight(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(), named: "image-merge-highlight-\(look.name)"
    ) { controller in
      controller.showHighlight(nil)
    }
  }

  @Test(arguments: [Look.light, .dark])
  func chosenSideIsPicturedWithoutColor(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(differentiatesWithoutColor: true),
      named: "image-merge-without-color-\(look.name)"
    ) { controller in
      controller.perform(.useB)
    }
  }

  @Test func chosenSideIsPicturedWithReducedTransparency() async throws {
    try await Self.picture(
      look: .light, options: DisplayOptions(reducesTransparency: true),
      named: "image-merge-reduced-transparency-light"
    ) { controller in
      controller.perform(.useBase)
    }
  }

  @Test(arguments: [Look.light, .dark])
  func mergeIsPicturedInTheSmallestWindow(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(), size: nil, named: "image-merge-smallest-\(look.name)"
    ) { controller in
      controller.perform(.useA)
    }
  }

  @Test(arguments: [Look.light, .dark])
  func mergeWithoutABaseIsPictured(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(), withBase: false,
      named: "image-merge-without-base-\(look.name)")
  }

  @Test(arguments: Look.all)
  func chosenSideIsPicturedInTheWindowInFront(look: Look) async throws {
    try await Self.picture(
      look: look, options: DisplayOptions(increasesContrast: look.increasesContrast),
      isActive: true, named: "image-merge-chosen-active-\(look.name)"
    ) { controller in
      controller.perform(.useA)
    }
  }

  /// The sheets draw in the colors of the system.
  @Test(arguments: [Look.light, .dark])
  func sheetsOfTheMergeArePictured(look: Look) throws {
    let closing = SessionSheets.closingAlert(imageMerge: "AppIcon.png", caller: .git)
    try Rendering.write(
      try Rendering.bitmap(of: closing, in: look), named: "image-merge-closing-sheet-\(look.name)")
    let leaving = SessionSheets.leavingUnresolvedAlert(
      imageMerge: "AppIcon.png", discardingChoice: true, caller: .git)
    try Rendering.write(
      try Rendering.bitmap(of: leaving, in: look),
      named: "image-merge-leaving-unresolved-sheet-\(look.name)")
    let overwriting = SessionSheets.overwritingChangedFileAlert("AppIcon.png", caller: .git)
    try Rendering.write(
      try Rendering.bitmap(of: overwriting, in: look),
      named: "image-merge-overwriting-sheet-\(look.name)")
    #expect(closing.buttons.map(\.title) == ["Save", "Don’t Save", "Cancel"])
    #expect(leaving.buttons.map(\.title) == ["Cancel", "Leave Unresolved"])
  }
}
