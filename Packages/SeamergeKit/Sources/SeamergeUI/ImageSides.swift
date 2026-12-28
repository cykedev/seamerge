import Foundation
import GitSupport
import ImageCompare
import ImageIO
import MergeModel
import TextIO
import UniformTypeIdentifiers
import os

/// The image of one side of a comparison.
struct ShownImage: Sendable {
  /// The file read as an image.
  let file: ImageFile

  /// What the image tells about itself.
  var info: ImageInfo { file.info }

  /// Whether the image is an SVG document drawn, rather than a file of pixels.
  var isDrawing: Bool { info.format == .svg }
}

/// The images of the two sides of a comparison, either of which may be missing, as for a new or
/// a deleted image, or of the sides of a merge, with the base if the merge has one.
struct ImageSides: Sendable {
  /// The image of the older file, A, or `nil` if the file is missing.
  let old: ShownImage?

  /// The image of the newer file, B, or `nil` if the file is missing.
  let new: ShownImage?

  /// The image of the base of a merge, or `nil` for a comparison and a merge without a base.
  let base: ShownImage?

  /// The images of the files `old` and `new`, and of the base of a merge, `base`.
  init(old: ShownImage?, new: ShownImage?, base: ShownImage? = nil) {
    self.old = old
    self.new = new
    self.base = base
  }

  /// Whether the images are SVG documents drawn, rather than files of pixels.
  var areDrawings: Bool {
    old?.isDrawing == true || new?.isDrawing == true
  }

  /// Whether `other` holds the same files with the same bytes on each side.
  func holdsTheSameFiles(as other: ImageSides) -> Bool {
    old?.file.bytes == other.old?.file.bytes && new?.file.bytes == other.new?.file.bytes
      && base?.file.bytes == other.base?.file.bytes
  }

  /// Whether either image is an animation, of which only the first frame is compared.
  var comparesFirstFramesOnly: Bool {
    [old, new, base].contains { image in
      if case .animation = image?.info.composition { true } else { false }
    }
  }

  /// The image of `side`, or `nil` if its file is missing.
  subscript(side: Side) -> ShownImage? {
    side == .a ? old : new
  }

  /// The image of `role`, or `nil` for a missing file and for the base that a comparison and
  /// some merges lack.
  subscript(role: Role) -> ShownImage? {
    switch role {
    case .a: old
    case .b: new
    case .base: base
    }
  }

  /// Reads `old` and `new` as images, away from the main actor; `nil` unless both are images,
  /// or one is and the other is missing.
  ///
  /// A file that is text, cannot be read, or is binary but no image makes the comparison one
  /// that cannot be shown, as before.
  @concurrent
  static func read(old: SessionFile, new: SessionFile) async -> ImageSides? {
    guard old.patchSide == nil, new.patchSide == nil else { return nil }
    let (oldImage, newImage) = (Self.read(old), Self.read(new))
    switch (oldImage, newImage) {
    case (.image(let old), .image(let new)): return ImageSides(old: old, new: new)
    case (.image(let old), .missing): return ImageSides(old: old, new: nil)
    case (.missing, .image(let new)): return ImageSides(old: nil, new: new)
    default: return nil
    }
  }

  /// Reads the sides of `merge` as images, away from the main actor; `nil` unless every file of
  /// it, the base too if it has one, is an image.
  @concurrent
  static func read(_ merge: BinaryMerge) async -> ImageSides? {
    guard case .image(let a) = Self.read(merge.a), case .image(let b) = Self.read(merge.b) else {
      return nil
    }
    guard let baseFile = merge.base else { return ImageSides(old: a, new: b) }
    guard case .image(let base) = Self.read(baseFile) else { return nil }
    return ImageSides(old: a, new: b, base: base)
  }

  /// Whether every one of `files` is an image, read away from the main actor.
  @concurrent
  static func areImages(_ files: [SessionFile]) async -> Bool {
    files.allSatisfy { file in
      if case .image = Self.read(file) { true } else { false }
    }
  }

  /// Draws the SVG documents of `session`, a comparison of text files, away from the main actor;
  /// `nil` unless both are SVG documents, or one is and the other side is missing.
  ///
  /// Drawing a document once tells whether it draws anything, which takes as long as its shapes.
  @concurrent
  static func drawings(of session: Session) async -> ImageSides? {
    let (old, new) = (Self.drawing(of: session.inputs.a), Self.drawing(of: session.inputs.b))
    switch (old, new) {
    case (.image(let old), .image(let new)): return ImageSides(old: old, new: new)
    case (.image(let old), .missing): return ImageSides(old: old, new: nil)
    case (.missing, .image(let new)): return ImageSides(old: nil, new: new)
    default: return nil
    }
  }

  /// What a side of a comparison of images holds.
  private enum Content {
    case image(ShownImage)
    case missing
    case other
  }

  /// Reads `file` as an image; a file in which ImageIO finds no type of image from its first
  /// bytes is not read in full.
  private static func read(_ file: SessionFile) -> Content {
    if file.contents == nil, FileOrigin(url: file.url) == .missing { return .missing }
    let options = [kCGImageSourceShouldCache: false] as CFDictionary
    let source =
      if let contents = file.contents {
        CGImageSourceCreateWithData(contents as CFData, options)
      } else {
        CGImageSourceCreateWithURL(file.url as CFURL, options)
      }
    guard let source,
      CGImageSourceGetType(source) != nil
    else { return .other }
    let loaded: LoadedFile
    do {
      loaded = try file.contents.map { LoadedFile(bytes: $0) } ?? LoadedFile(contentsOf: file.url)
    } catch {
      logger.error(
        "Cannot read \(file.url.path(percentEncoded: false)): \(String(describing: error))")
      return .other
    }
    return ImageFile(file: loaded).map { .image(ShownImage(file: $0)) }
      ?? .other
  }

  /// Reads the side `file` of a comparison as an SVG document.
  private static func drawing(of file: SourceFile) -> Content {
    if let url = file.url, FileOrigin(url: url) == .missing { return .missing }
    return ImageFile(svgFile: LoadedFile(bytes: file.bytes)).map { .image(ShownImage(file: $0)) }
      ?? .other
  }

  private static let logger = Logger(category: "SeamergeUI")
}
