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
/// a deleted image.
struct ImageSides: Sendable {
  /// The image of the older file, or `nil` if the file is missing.
  let old: ShownImage?

  /// The image of the newer file, or `nil` if the file is missing.
  let new: ShownImage?

  /// Whether the images are SVG documents drawn, rather than files of pixels.
  var areDrawings: Bool {
    old?.isDrawing == true || new?.isDrawing == true
  }

  /// Whether `other` holds the same files with the same bytes on each side.
  func holdsTheSameFiles(as other: ImageSides) -> Bool {
    old?.file.bytes == other.old?.file.bytes && new?.file.bytes == other.new?.file.bytes
  }

  /// Whether either image is an animation, of which only the first frame is compared.
  var comparesFirstFramesOnly: Bool {
    [old, new].contains { image in
      if case .animation = image?.info.composition { true } else { false }
    }
  }

  /// The image of `side`, or `nil` if its file is missing.
  subscript(side: Side) -> ShownImage? {
    side == .a ? old : new
  }

  /// The image of `role`, or `nil` for a missing file and for the base, which a comparison
  /// lacks.
  subscript(role: Role) -> ShownImage? {
    switch role {
    case .a: old
    case .b: new
    case .base: nil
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
    if FileOrigin(url: file.url) == .missing { return .missing }
    let options = [kCGImageSourceShouldCache: false] as CFDictionary
    guard let source = CGImageSourceCreateWithURL(file.url as CFURL, options),
      CGImageSourceGetType(source) != nil
    else { return .other }
    let loaded: LoadedFile
    do {
      loaded = try LoadedFile(contentsOf: file.url)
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
    let loaded: LoadedFile
    do {
      loaded = try LoadedFile(bytes: file.bytes)
    } catch {
      logger.error("Cannot read a side as text to draw it: \(String(describing: error))")
      return .other
    }
    return ImageFile(svgFile: loaded).map { .image(ShownImage(file: $0)) }
      ?? .other
  }

  private static let logger = Logger(category: "SeamergeUI")
}
