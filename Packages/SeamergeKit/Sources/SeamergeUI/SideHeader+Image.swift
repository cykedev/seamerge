import Foundation
import ImageCompare
import UniformTypeIdentifiers

extension SideHeader {
  /// What VoiceOver says after the name of the side whose file a merge of images takes as its
  /// result, or `nil` for any other side.
  var spokenResultMark: String? {
    resultChoice == .taken
      ? String(
        localized: "chosen as the result", bundle: .module,
        comment: "VoiceOver: the image of a side that a merge takes as its result, after its name."
      ) : nil
  }

  /// What the header says quietly about the image of the side, where it says the encoding of a
  /// text: its size in its own units and its format, such as “1024 × 768 · PNG”.
  var imageSummary: String? {
    image.map { image in
      String(
        localized: "\(image.sizeText) · \(image.formatName)", bundle: .module,
        comment:
          "Header of an image: its width and height, and its format, such as 1024 × 768 · PNG.")
    }
  }

  /// What VoiceOver says about the image of the side after its name, such as “1024 by 768
  /// pixels, PNG”.
  var spokenImageSummary: String? {
    image.map { image in
      String(
        localized:
          "\(String(image.unitSize.width)) by \(String(image.unitSize.height)) pixels, \(image.formatName)",
        bundle: .module,
        comment: "VoiceOver: the size and format of an image, such as 1024 by 768 pixels, PNG.")
    }
  }
}

extension ImageInfo {
  /// The size of the image in the units of its file: its pixels, or for an SVG document the
  /// units it is drawn in, which the compared image doubles.
  var unitSize: PixelSize {
    PixelSize(width: pixelSize.width / scale, height: pixelSize.height / scale)
  }

  /// The width and height of the image, such as “1024 × 768”, its numbers without separators,
  /// as sizes of images are written.
  var sizeText: String {
    String(
      localized: "\(String(unitSize.width)) × \(String(unitSize.height))", bundle: .module,
      comment: "The width and height of an image in pixels, such as 1024 × 768.")
  }

  /// The short name of the format, as its file extension in capitals, such as PNG and HEIC.
  var formatName: String {
    format.preferredFilenameExtension?.uppercased() ?? format.localizedDescription
      ?? format.identifier
  }

  /// The name of the format as the system describes it, such as “PNG image”.
  var formatDescription: String {
    format.localizedDescription ?? formatName
  }

  /// The length of the file, such as “48 KB”.
  var fileSizeText: String {
    ByteCountFormatter.string(fromByteCount: Int64(fileSize), countStyle: .file)
  }

  /// The depth of the channels, such as “8 bits per channel”.
  var depthText: String {
    String(
      localized: "\(bitsPerComponent) bits per channel", bundle: .module,
      comment: "Details of an image: the depth of its colors, such as 8 bits per channel.")
  }

  /// Whether the image has an alpha channel, in words.
  var alphaText: String {
    hasAlpha
      ? String(localized: "Yes", bundle: .module, comment: "Details of an image: it has alpha.")
      : String(localized: "No", bundle: .module, comment: "Details of an image: it has no alpha.")
  }

  /// Which of several images of the file shows, such as “24 frames, first shown”, or `nil` for a
  /// file of one image.
  var compositionText: String? {
    switch composition {
    case .single:
      nil
    case .animation(let frameCount):
      String(
        localized: "\(frameCount) frames, first shown", bundle: .module,
        comment: "Details of an animated image: how many frames it has; the first one shows.")
    case .imageSet(let imageCount, _):
      String(
        localized: "\(imageCount) images, largest shown", bundle: .module,
        comment: "Details of a file of several images, such as an icon: the largest one shows.")
    }
  }
}
