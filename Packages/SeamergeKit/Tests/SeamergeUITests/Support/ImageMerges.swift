import AppKit
import Foundation
import GitSupport
import MergeModel
import Testing

@testable import SeamergeUI

/// Merges of images on disk for the tests and pictures of the window that merges them.
enum ImageMerges {
  /// The files of a merge of images: the base, if the merge has one, the sides, and the file
  /// that Git reads the result from.
  struct Files {
    let base: URL?
    let a: URL
    let b: URL
    let output: URL

    /// The merge of the files, named after the output, as Git names the sides, into the output
    /// as it is now.
    var merge: BinaryMerge {
      get async {
        let label = output.lastPathComponent
        return await BinaryMerge(
          base: base.map { SessionFile(url: $0, label: label) },
          a: SessionFile(url: a, label: label), b: SessionFile(url: b, label: label),
          output: output, found: FoundResultFile(at: output))
      }
    }
  }

  /// Writes the files of a merge of an icon of 256 pixels, with a base if `withBase`.
  ///
  /// The base has transparent corners; A adds a red dot at the top right, B a yellow bar at the
  /// bottom. The output holds B, as Git leaves the own side in the working tree, with
  /// permissions of its own.
  static func write(withBase: Bool = true, in folder: URL) throws -> Files {
    func icon(_ context: CGContext, dot: Bool, bar: Bool) {
      let square = CGRect(x: 16, y: 16, width: 224, height: 224)
      context.saveGState()
      context.addPath(
        CGPath(roundedRect: square, cornerWidth: 48, cornerHeight: 48, transform: nil))
      context.clip()
      let colors = [
        CGColor(srgbRed: 0.2, green: 0.45, blue: 0.9, alpha: 1),
        CGColor(srgbRed: 0.1, green: 0.2, blue: 0.5, alpha: 1),
      ]
      if let gradient = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray,
        locations: [0, 1])
      {
        context.drawLinearGradient(
          gradient, start: CGPoint(x: 0, y: 240), end: CGPoint(x: 0, y: 16), options: [])
      }
      context.setFillColor(CGColor(gray: 1, alpha: 0.9))
      context.fill(CGRect(x: 64, y: 120, width: 128, height: 16))
      context.fill(CGRect(x: 120, y: 64, width: 16, height: 128))
      if dot {
        context.setFillColor(CGColor(srgbRed: 0.9, green: 0.25, blue: 0.2, alpha: 1))
        context.fillEllipse(in: CGRect(x: 176, y: 176, width: 40, height: 40))
      }
      if bar {
        context.setFillColor(CGColor(srgbRed: 0.98, green: 0.78, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 48, y: 36, width: 160, height: 14))
      }
      context.restoreGState()
    }
    let base =
      withBase
      ? try SampleImages.write(width: 256, height: 256, named: "base.png", in: folder) {
        icon($0, dot: false, bar: false)
      } : nil
    let a = try SampleImages.write(width: 256, height: 256, named: "remote.png", in: folder) {
      icon($0, dot: true, bar: false)
    }
    let b = try SampleImages.write(width: 256, height: 256, named: "local.png", in: folder) {
      icon($0, dot: false, bar: true)
    }
    let output = folder.appending(path: "AppIcon.png")
    try FileManager.default.copyItem(at: b, to: output)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o640], ofItemAtPath: output.path(percentEncoded: false))
    return Files(base: base, a: a, b: b, output: output)
  }

  /// The controller of the window that merges `files`, as `git mergetool` opens it during a
  /// merge of `feature` into `main`, laid out at its standard size without a screen, with
  /// `options`, `prompts` and `settings`, in `window`; once the sides are read and before the
  /// window is made, `change` may write as another app does.
  @MainActor
  static func controller(
    _ files: Files, options: DisplayOptions = DisplayOptions(reducesMotion: true),
    prompts: PromptRecorder = PromptRecorder(), settings: UserSettings = .exactImages(),
    undoManager: UndoManager = UndoManager(), window: SessionWindow = SessionWindow(),
    change: () throws -> Void = {}
  ) async throws -> SessionWindowController {
    WindowAnimations.turnOff()
    TransparentWindows.turnOn()
    let merge = await files.merge
    let sides = try #require(await ImageSides.read(merge))
    try change()
    let git = GitContext(
      operation: .merge, remote: MergeSide(name: .reference("feature")),
      local: MergeSide(name: .reference("main")), hasCommonAncestor: files.base != nil)
    let controller = SessionWindowController(
      session: try await merge.emptyMerge(), content: .imageMerge(merge, sides),
      context: SessionContext(resultURL: files.output, git: git, waitingCaller: .git),
      undoManager: undoManager, settings: settings,
      environment: .recording(options: options, prompts: prompts, window: window))
    try #require(controller.window).contentView?.layoutSubtreeIfNeeded()
    return controller
  }
}

/// A session window that counts as the key and main window, as one in front on a display does,
/// so that its controls draw active without a screen.
final class ActiveSessionWindow: SessionWindow {
  override var isKeyWindow: Bool { true }
  override var isMainWindow: Bool { true }
}
