import CoreGraphics
import Foundation
import ImageCompare
import ImageIO
import Testing
import TextIO
import UniformTypeIdentifiers

/// The shown image as a view draws it: upright, no larger than asked for and than the image.
struct DisplayImageTests {
  @Test func rasterImageIsScaledDownToTheLongestSideAskedFor() throws {
    let png = try TestImages.file([TestImages.gray(width: 400, height: 200)], as: .png)
    let file = try TestImages.imageFile(png)

    let small = try #require(file.displayImage(longestSide: 100))
    let full = try #require(file.displayImage(longestSide: 1000))

    #expect((small.width, small.height) == (100, 50))
    #expect((full.width, full.height) == (400, 200))
  }

  @Test func rasterImageIsShownUpright() throws {
    let tiff = try TestImages.file(
      [TestImages.gray(width: 40, height: 20)], as: .tiff,
      imageProperties: [[kCGImagePropertyOrientation: CGImagePropertyOrientation.right.rawValue]])

    let image = try #require(try TestImages.imageFile(tiff).displayImage(longestSide: 40))

    #expect((image.width, image.height) == (20, 40))
  }

  @Test func svgDocumentIsDrawnAtTheSizeAskedFor() throws {
    let document =
      #"<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20"><rect width="40" height="20" fill="red"/></svg>"#
    let file = try #require(ImageFile(svgFile: LoadedFile(bytes: Data(document.utf8))))

    let small = try #require(file.displayImage(longestSide: 40))
    let full = try #require(file.displayImage(longestSide: 1000))

    #expect((small.width, small.height) == (40, 20))
    #expect((full.width, full.height) == (80, 40))
  }

  @Test func jpegCutShortIsFoundInFullAndSubsampled() throws {
    let jpeg = try TestImages.file([TestImages.noise(width: 640, height: 480)], as: .jpeg)
    let whole = try TestImages.imageFile(jpeg)
    let cut = try TestImages.imageFile(jpeg.prefix(jpeg.count * 6 / 10))

    #expect(whole.decodesInFull())
    #expect(whole.decodesInFull(subsampled: true))
    #expect(!cut.decodesInFull())
    #expect(!cut.decodesInFull(subsampled: true))
  }

  @Test func formatCheckedByItsStructureIsWholeWithoutDecodingSubsampled() throws {
    let png = try TestImages.file([TestImages.gray(width: 40, height: 20)], as: .png)

    #expect(try TestImages.imageFile(png).decodesInFull(subsampled: true))
  }
}
