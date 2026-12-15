/// An error in comparing the pixels of two images.
package enum ImageCompareError: Error, Sendable, Hashable {
  /// The pixels of an image could not be decoded, although its file was read as an image.
  case undecodableImage

  /// The pixels of an image could not be drawn for comparison.
  case undrawableImage
}
