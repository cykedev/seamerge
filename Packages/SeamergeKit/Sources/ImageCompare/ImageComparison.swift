import Foundation

/// How two images differ in their pixels.
package enum ImageComparison: Sendable, Hashable {
  /// The files are the same, byte for byte.
  case identical

  /// The files differ, but their shown images have the same pixels, as after a change of
  /// metadata or compression.
  case noVisibleChanges

  /// The pixels differ, but none by more than the tolerance, from 0 to 1, that leaves them out.
  case changesWithinTolerance(Float)

  /// The shown images differ in width or height, so their pixels are not compared.
  case sizeChanged

  /// Decoding both images would take more memory than ``decodedByteLimit``, so their pixels are
  /// not compared.
  case tooLarge

  /// The pixels differ in these areas, at most 50 of them, from top to bottom and, at the same
  /// height, from left to right.
  case changed(ChangedPixels)

  /// The most bytes that the decoded pixels of both images may take together: 4 GiB, or a sixth
  /// of the memory of the Mac if that is less.
  ///
  /// 4 GiB are two images of 536 megapixels at 8 bits per channel, or 268 at 16 bits. Comparing
  /// takes up to half as much again while the second image is decoded, so it stays within a
  /// quarter of the memory of the Mac.
  package static let decodedByteLimit = min(
    4 << 30, Int(clamping: ProcessInfo.processInfo.physicalMemory / 6))

  /// Compares the shown images of `old` and `new` pixel by pixel, exactly, without a threshold;
  /// how much each pixel differs comes with the changed pixels, so that a tolerance applies later
  /// without a comparison anew (``PixelDifferences/changes(tolerance:)``).
  ///
  /// Both images are drawn upright into extended linear sRGB, so the same colors under profiles
  /// that describe the same colors are the same pixels. A conversion into another profile changes
  /// values and counts as a change. Colors under fully transparent pixels do not count. The work
  /// runs off the caller's actor: the images are decoded one after the other, then compared on
  /// all cores but one.
  ///
  /// - Throws: ``ImageCompareError`` if an image cannot be decoded or drawn, or
  ///   `CancellationError` if the task is cancelled.
  @concurrent
  package static func compare(_ old: ImageFile, _ new: ImageFile) async throws -> ImageComparison {
    if old.bytes == new.bytes { return .identical }
    guard old.info.pixelSize == new.info.pixelSize else { return .sizeChanged }
    let decodedByteCount = old.info.decodedByteCount.addingReportingOverflow(
      new.info.decodedByteCount)
    guard !decodedByteCount.overflow, decodedByteCount.partialValue <= decodedByteLimit else {
      return .tooLarge
    }

    // One after the other, so that only one decoder holds its working memory at a time.
    try Task.checkCancellation()
    let oldImage = try DecodedImage(old)
    try Task.checkCancellation()
    let newImage = try DecodedImage(new)
    let differences = try await PixelComparer(old: oldImage, new: newImage).differences()
    return differences.changes(tolerance: 0)
  }

  /// The changed areas, or `nil` unless the pixels differ in areas.
  package var changedAreas: [PixelRect]? {
    guard case .changed(let pixels) = self else { return nil }
    return pixels.rects
  }
}

extension ImageInfo {
  /// About how many bytes the decoded pixels take, from the size and depth the file claims; the
  /// largest integer if the product does not fit.
  ///
  /// Decoders keep up to four channels of the stored depth, rounded up to 8, 16 or 32 bits.
  var decodedByteCount: Int {
    let bytesPerPixel =
      switch bitsPerComponent {
      case ...8: 4
      case ...16: 8
      default: 16
      }
    let pixels = pixelSize.width.multipliedReportingOverflow(by: pixelSize.height)
    let bytes = pixels.partialValue.multipliedReportingOverflow(by: bytesPerPixel)
    return pixels.overflow || bytes.overflow ? .max : bytes.partialValue
  }
}
