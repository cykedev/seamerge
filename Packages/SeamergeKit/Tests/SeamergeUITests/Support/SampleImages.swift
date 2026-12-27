import AppKit
import FolderCompareTestSupport
import Foundation
import GitSupport
import ImageIO
import MergeModel
import Testing
import UniformTypeIdentifiers

@testable import FolderCompare
@testable import SeamergeUI

/// Images on disk for the tests and pictures of image comparisons, in a folder of their own that
/// goes with the folder of the process.
enum SampleImages {
  /// A folder of its own for the files of one test.
  static func folder() throws -> URL {
    let folder = processFolder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  /// The folder of the process, which goes when the process exits.
  private static let processFolder: URL = {
    atexit { try? FileManager.default.removeItem(at: SampleImages.processFolder) }
    return FileManager.default.temporaryDirectory.appending(
      path: "SeamergeImages-\(UUID().uuidString)", directoryHint: .isDirectory)
  }()

  /// Writes an image of `width` by `height` pixels, in sRGB with alpha, as `type` to `name` in
  /// `folder`, after `draw` drew into it; its origin lies at the bottom left.
  @discardableResult
  static func write(
    width: Int, height: Int, as type: UTType = .png, named name: String, in folder: URL,
    draw: (CGContext) -> Void
  ) throws -> URL {
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    draw(context)
    let image = try #require(context.makeImage())
    let url = folder.appending(path: name)
    let destination = try #require(
      CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    try #require(CGImageDestinationFinalize(destination))
    return url
  }

  /// A pair of images of `width` by `height` pixels, gray on white, whose newer one has a dark
  /// square of `changedSide` pixels at `changedAt`, from the top left; with `transparentBorder`,
  /// both are transparent at their edges.
  static func pair(
    width: Int = 64, height: Int = 48, changedAt: CGPoint = CGPoint(x: 8, y: 8),
    changedSide: Int = 8, transparentBorder: Bool = false, in folder: URL
  ) throws -> (old: URL, new: URL) {
    func base(_ context: CGContext) {
      let border = transparentBorder ? CGFloat(4) : 0
      context.setFillColor(CGColor(gray: 0.85, alpha: 1))
      context.fill(
        CGRect(x: 0, y: 0, width: width, height: height).insetBy(dx: border, dy: border))
    }
    let old = try write(width: width, height: height, named: "old.png", in: folder, draw: base)
    let new = try write(width: width, height: height, named: "new.png", in: folder) { context in
      base(context)
      context.setFillColor(CGColor(gray: 0.1, alpha: 1))
      context.fill(
        CGRect(
          x: changedAt.x, y: CGFloat(height) - changedAt.y - CGFloat(changedSide),
          width: CGFloat(changedSide), height: CGFloat(changedSide)))
    }
    return (old, new)
  }

  /// A small SVG document, a circle in a square of `side` units, filled with `color`.
  static func svg(side: Int = 40, color: String = "#3366cc") -> String {
    """
    <svg xmlns="http://www.w3.org/2000/svg" width="\(side)" height="\(side)" \
    viewBox="0 0 \(side) \(side)">
      <circle cx="\(side / 2)" cy="\(side / 2)" r="\(side / 3)" fill="\(color)"/>
    </svg>

    """
  }

  /// The images of `old` and `new`, either of which may be `/dev/null`.
  static func sides(old: URL, new: URL) async throws -> ImageSides {
    try #require(
      await ImageSides.read(
        old: SessionFile(url: old, label: old.lastPathComponent),
        new: SessionFile(url: new, label: new.lastPathComponent)))
  }

  /// The controller of a window that compares the images `old` and `new`, as `git difftool`
  /// opens it, laid out at its standard size without a screen, with `options` and `settings`,
  /// in `window`, showing them in `view`: Side by Side unless a test asks for another, so that
  /// both panes show, or for `nil` the view that `settings` choose.
  ///
  /// Unless a test passes its own settings, the window compares the pixels exactly.
  @MainActor
  static func controller(
    old: URL, new: URL, label: String = "Images/logo.png",
    options: DisplayOptions = DisplayOptions(reducesMotion: true),
    settings: UserSettings = .exactImages(), workspace: WorkspaceRecorder = WorkspaceRecorder(),
    window: SessionWindow = SessionWindow(), view: ImageView? = .sideBySide
  ) async throws -> SessionWindowController {
    WindowAnimations.turnOff()
    TransparentWindows.turnOn()
    let comparison = UnavailableComparison(
      old: SessionFile(url: old, label: label), new: SessionFile(url: new, label: label),
      reason: .binaryFile(new))
    let sides = try await self.sides(old: old, new: new)
    let controller = SessionWindowController(
      session: try await comparison.emptySession(keepingLocations: true), content: .images(sides),
      context: context(path: label), undoManager: UndoManager(), settings: settings,
      environment: .recording(
        options: options, workspace: workspace, window: window, imageView: view))
    try #require(controller.window).contentView?.layoutSubtreeIfNeeded()
    return controller
  }

  /// The controller of a window of two files, the images `old` and `new` and a text file,
  /// that shows the images, with `options`, with the list of the files and its field that
  /// filters them.
  @MainActor
  static func windowOfSeveralFiles(
    old: URL, new: URL, options: DisplayOptions = DisplayOptions(reducesMotion: true)
  ) async throws -> SessionWindowController {
    let collection = FileCollection(files: [
      CollectedFile(
        old: SessionFile(url: old, label: "logo.png"),
        new: SessionFile(url: new, label: "logo.png"),
        difftool: DifftoolContext(
          path: "logo.png", filePosition: FilePosition(number: 1, count: 2))),
      try SampleCollections.file(
        "notes.txt", old: "one\n", new: "two\n", number: 2, count: 2, in: try folder()),
    ])
    let controller = try await Windows.controller(
      for: collection, options: options, settings: .exactImages())
    await controller.fileLoad?.value
    controller.showFile(at: 0)
    await controller.fileLoad?.value
    return controller
  }

  /// The size in pixels of the image that `pane` draws now, or `nil` while it draws none.
  @MainActor
  static func drawnSize(in pane: ImagePaneView) -> CGSize? {
    // The image lies in its frame, the document of the scroll view.
    guard let contents = pane.scrollView.documentView?.subviews.first?.layer?.contents,
      CFGetTypeID(contents as CFTypeRef) == CGImage.typeID
    else { return nil }
    // The type ID says it is an image, which Swift cannot check for a type of Core Foundation.
    let image = unsafeDowncast(contents as AnyObject, to: CGImage.self)
    return CGSize(width: image.width, height: image.height)
  }

  /// The context of `git difftool` comparing the file at `path`, before the change on the left
  /// and the working copy on the right.
  static func context(path: String) -> SessionContext {
    SessionContext(
      difftool: DifftoolContext(
        path: path, leftRole: .before, rightRole: .workingCopy,
        filePosition: FilePosition(number: 2, count: 5)))
  }
}
