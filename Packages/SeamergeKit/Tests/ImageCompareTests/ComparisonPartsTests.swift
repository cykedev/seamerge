import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import ImageCompare

/// The parts of a comparison that Core Graphics hides from a test through files: the rule for
/// equal pixels, the memory of a tile, and the estimate of decoded bytes.
struct ComparisonPartsTests {
  /// Core Graphics sets the color of a fully transparent pixel to 0 when it premultiplies, so
  /// only pixels built directly show that such a color does not count.
  @Test func fullyTransparentPixelsAreTheSameWhateverTheirColor() {
    #expect(PixelComparer.samePixel([0.5, 0.2, 0.1, 0], [0.9, -0.3, 2, 0]))
    #expect(!PixelComparer.samePixel([0.5, 0.2, 0.1, 0.01], [0.9, 0.2, 0.1, 0.01]))
  }

  @Test func unchangedNotANumberIsTheSame() {
    #expect(PixelComparer.samePixel([.nan, 0.2, 0.1, 1], [.nan, 0.2, 0.1, 1]))
    #expect(!PixelComparer.samePixel([.nan, 0.2, 0.1, 1], [0.4, 0.2, 0.1, 1]))
  }

  /// The difference of two pixels is the largest of their channels on the square root of linear
  /// light, close to how sRGB encodes it; a tolerance leaves out the codes up to its own.
  @Test func differencesWeighDarkAndLightAlikeAndATolerancePassesThemBy() {
    let near = PixelComparer.difference([0.5, 0.2, 0.1, 1], [0.54, 0.17, 0.1, 1])
    // The green channel moves most: from 0.2 to 0.17.
    #expect(abs(near - (Float(0.2).squareRoot() - Float(0.17).squareRoot())) < 0.0001)
    // The same step in linear light weighs more in the dark: 0.01 to 0.02 is far, 0.9 to 0.91
    // is near.
    #expect(PixelComparer.difference([0.01, 0, 0, 1], [0.02, 0, 0, 1]) > 0.04)
    #expect(PixelComparer.difference([0.9, 0, 0, 1], [0.91, 0, 0, 1]) < 0.006)
    #expect(PixelDifferences.code(0) == 1)
    #expect(PixelDifferences.code(1) == 255 && PixelDifferences.code(.nan) == 255)
    // A channel that is not a number changes fully, unless its bits stay; then the others count.
    #expect(PixelComparer.difference([.nan, 0.2, 0.1, 1], [0.4, 0.2, 0.1, 1]) == .infinity)
    let kept = PixelComparer.difference([.nan, 0.25, 0.1, 1], [.nan, 0.16, 0.1, 1])
    #expect(abs(kept - 0.1) < 0.0001)
    #expect(PixelDifferences.threshold(0) == 0)
    let code = PixelDifferences.code(0.03)
    #expect(code > PixelDifferences.threshold(0.02))
    #expect(code <= PixelDifferences.threshold(0.04))
  }

  @Test func negativeZeroIsTheSameAsZero() {
    #expect(PixelComparer.samePixel([-0.0, 0.2, 0.1, 1], [0, 0.2, 0.1, 1]))
  }

  /// A tile of an image far wider than tall stays within its memory: it is cut in width rather
  /// than kept as wide as the image.
  @Test func tileOfAVeryWideImageStaysWithinItsBytes() throws {
    let image = try DecodedImage(
      TestImages.imageFile(TestImages.png(TestImages.gray(width: 200_000, height: 8))))

    let tile = PixelComparer(old: image, new: image).tileSize

    #expect(
      tile.width * tile.height * DecodedImage.bytesPerPixel <= PixelComparer.tileByteCount)
    #expect(tile.width.isMultiple(of: ChangedAreas.cellSize))
    #expect(tile.height.isMultiple(of: ChangedAreas.cellSize))
    #expect(tile.height >= ChangedAreas.cellSize)
  }

  /// An Adobe CMYK JPEG stores its channels inverted, and the decoded image says so; the pixels
  /// the comparison holds draw exactly as the decoded image does.
  @Test func heldPixelsDrawAsTheDecodedImageDoes() throws {
    let cmyk = try #require(CGColorSpace(name: CGColorSpace.genericCMYK))
    var values = Data(count: 32 * 32 * 4)
    for index in values.indices {
      values[index] = UInt8(truncatingIfNeeded: index &* 37 >> 2)
    }
    let provider = try #require(CGDataProvider(data: values as CFData))
    let original = try #require(
      CGImage(
        width: 32, height: 32, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 128,
        space: cmyk, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    let jpeg = try TestImages.file([original], as: .jpeg)
    let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
    let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    try #require(decoded.decode != nil)
    let space = try #require(CGColorSpace(name: CGColorSpace.extendedLinearSRGB))
    let expected = try #require(
      CGContext(
        data: nil, width: 32, height: 32, bitsPerComponent: 32, bytesPerRow: 32 * 16,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
    expected.interpolationQuality = .none
    expected.setBlendMode(.copy)
    expected.draw(decoded, in: CGRect(x: 0, y: 0, width: 32, height: 32))
    let held = try DecodedImage(TestImages.imageFile(jpeg))
    let pixels = UnsafeMutableRawPointer.allocate(byteCount: 32 * 32 * 16, alignment: 16)
    defer { pixels.deallocate() }

    try held.draw(columns: 0..<32, rows: 0..<32, into: pixels, scratch: nil)

    let expectedPixels = try #require(expected.data)
    #expect(memcmp(expectedPixels, pixels, 32 * 32 * 16) == 0)
  }

  @Test func decodedBytesFollowTheDepthOfTheFile() throws {
    let eightBit = try TestImages.imageFile(TestImages.png(TestImages.gray(width: 10, height: 3)))
    let sixteenBit = try TestImages.imageFile(
      TestImages.png(
        TestImages.image(width: 10, height: 3, bitsPerComponent: 16) { _, _ in [1, 2, 3, 65_535] }
      ))
    let float = try TestImages.imageFile(
      TestImages.file(
        [TestImages.floatImage(width: 10, height: 3) { _, _ in [2, 1, 0.5] }], as: .tiff))

    #expect(eightBit.info.decodedByteCount == 30 * 4)
    #expect(sixteenBit.info.decodedByteCount == 30 * 8)
    #expect(float.info.bitsPerComponent == 32)
    #expect(float.info.decodedByteCount == 30 * 16)
  }
}
