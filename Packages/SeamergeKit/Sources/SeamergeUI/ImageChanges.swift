import CoreGraphics
import Foundation
import ImageCompare

/// The changed areas of two images as changes of the window: the toolbar counts them, the
/// commands of the Go menu step through them, and VoiceOver names each by its place.
///
/// The areas are in pixels of the upright images, which have the same size where they differ in
/// areas, from the top-left corner, in the order of reading.
struct ImageChanges: Equatable {
  /// The changed pixels, area by area.
  let pixels: ChangedPixels

  /// The changed areas.
  let areas: [PixelRect]

  /// The size of the images in pixels.
  let pixelSize: PixelSize

  /// How many pixels of the images make one unit of their files: 2 for an SVG document, which
  /// is compared drawn at twice its size, else 1.
  let scale: Int

  /// The index of the current change, which the last jump went to, or `nil` before any.
  var current: Int?

  /// The changes of images of `pixelSize` and `scale` that differ in `pixels`, one for each of
  /// their areas, none current.
  init(pixels: ChangedPixels, pixelSize: PixelSize, scale: Int) {
    self.pixels = pixels
    areas = pixels.rects
    self.pixelSize = pixelSize
    self.scale = max(scale, 1)
  }

  /// Where the jumps of the Go menu lead from the current change: every area is a change, none
  /// a conflict.
  var navigation: BlockNavigation {
    BlockNavigation(isOpenConflict: Array(repeating: false, count: areas.count), current: current)
  }

  /// The area of change `index` in pixels of the images.
  func rect(of index: Int) -> CGRect {
    let area = areas[index]
    return CGRect(x: area.x, y: area.y, width: area.width, height: area.height)
  }

  /// What VoiceOver says for change `index`: its number, its size in the units of the files
  /// and where it lies, such as “Change 2 of 3, 40 by 12 pixels, top left”.
  func spokenName(of index: Int) -> String {
    let area = areas[index]
    let width = String(max(area.width / scale, 1))
    let height = String(max(area.height / scale, 1))
    return String(
      localized:
        "Change \(index + 1) of \(areas.count), \(width) by \(height) pixels, \(spokenPlace(of: index))",
      bundle: .module,
      comment:
        "VoiceOver: a changed area of an image, its size and where it lies, such as Change 2 of 3, 40 by 12 pixels, top left."
    )
  }

  /// Where the middle of change `index` lies in the images, in thirds of their width and height,
  /// such as “top left” or “center”.
  func spokenPlace(of index: Int) -> String {
    let rect = rect(of: index)
    let column = Self.third(of: rect.midX, in: CGFloat(pixelSize.width))
    let row = Self.third(of: rect.midY, in: CGFloat(pixelSize.height))
    return switch (row, column) {
    case (0, 0):
      String(localized: "top left", bundle: .module, comment: "VoiceOver: place in an image.")
    case (0, 1):
      String(localized: "top", bundle: .module, comment: "VoiceOver: place in an image.")
    case (0, _):
      String(localized: "top right", bundle: .module, comment: "VoiceOver: place in an image.")
    case (1, 0):
      String(localized: "left", bundle: .module, comment: "VoiceOver: place in an image.")
    case (1, 1):
      String(localized: "center", bundle: .module, comment: "VoiceOver: place in an image.")
    case (1, _):
      String(localized: "right", bundle: .module, comment: "VoiceOver: place in an image.")
    case (_, 0):
      String(localized: "bottom left", bundle: .module, comment: "VoiceOver: place in an image.")
    case (_, 1):
      String(localized: "bottom", bundle: .module, comment: "VoiceOver: place in an image.")
    default:
      String(localized: "bottom right", bundle: .module, comment: "VoiceOver: place in an image.")
    }
  }

  /// In which third of `length` the point `position` lies: 0, 1 or 2.
  private static func third(of position: CGFloat, in length: CGFloat) -> Int {
    guard length > 0 else { return 1 }
    return min(max(Int(position / length * 3), 0), 2)
  }
}
