import CoreGraphics
import Foundation
import ImageCompare
import ImageIO
import Testing
import TextIO
import UniformTypeIdentifiers

struct ImageRecognitionTests {
  @Test func pngIsDescribedFromItsContent() throws {
    let displayP3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
    let image = try TestImages.image(width: 40, height: 30, colorSpace: displayP3) { _, _ in
      [10, 20, 30, 200]
    }
    let bytes = try TestImages.png(image)

    let info = try TestImages.imageFile(bytes).info

    #expect(info.format == .png)
    #expect(info.pixelSize == PixelSize(width: 40, height: 30))
    #expect(info.scale == 1)
    #expect(info.fileSize == bytes.count)
    #expect(info.colorProfile == "Display P3")
    #expect(info.bitsPerComponent == 8)
    #expect(info.hasAlpha)
    #expect(info.orientation == .up)
    #expect(info.composition == .single)
  }

  @Test func depthOfSixteenBitsIsTold() throws {
    let image = try TestImages.image(width: 4, height: 4, bitsPerComponent: 16) { _, _ in
      [1000, 2000, 3000, 65535]
    }

    let info = try TestImages.imageFile(TestImages.png(image)).info

    #expect(info.bitsPerComponent == 16)
  }

  @Test func formatComesFromTheContentNotTheName() throws {
    let url = FileManager.default.temporaryDirectory.appending(
      path: "ImageRecognition-\(UUID().uuidString).png")
    let jpeg = try TestImages.file([TestImages.gray(width: 16, height: 16)], as: .jpeg)
    try jpeg.write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }

    let file = try #require(ImageFile(file: LoadedFile(contentsOf: url)))

    #expect(file.info.format == .jpeg)
  }

  @Test func textFileNamedPNGStaysText() throws {
    let url = FileManager.default.temporaryDirectory.appending(
      path: "ImageRecognition-\(UUID().uuidString).png")
    try Data("Not a picture, just words.\n".utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }

    let file = try LoadedFile(contentsOf: url)

    #expect(!file.isBinary)
    #expect(ImageFile(file: file) == nil)
  }

  @Test(arguments: [UTType.png, .jpeg, .tiff, .gif])
  func fileCutShortIsNoImage(type: UTType) throws {
    let bytes = try TestImages.file(
      [TestImages.image(width: 64, height: 64) { x, y in [x * 4, y * 4, (x ^ y) * 4, 255] }],
      as: type)

    let file = try LoadedFile(bytes: bytes.prefix(60))

    #expect(file.isBinary)
    #expect(ImageFile(file: file) == nil)
  }

  /// A cut in the pixel data leaves the header whole, and ImageIO decodes the missing part as
  /// empty; the structure of these formats tells.
  @Test(arguments: TestImages.formatsCheckedByStructure, [50, 90, 99, 100])
  func fileCutInItsPixelDataIsNoImage(type: UTType, percent: Int) throws {
    let bytes = try TestImages.file([TestImages.noise(width: 256, height: 256)], as: type)

    let file = try LoadedFile(bytes: bytes.prefix(bytes.count * percent / 100))

    #expect((ImageFile(file: file) == nil) == (percent < 100))
  }

  /// A TIFF with its directory in front of the pixels keeps the directory when it is cut in the
  /// pixels; the strips it declares tell.
  @Test(arguments: [50, 90, 99, 100])
  func tiffWithItsDirectoryInFrontCutInItsPixelsIsNoImage(percent: Int) throws {
    let bytes = DirectoryFirstTIFF.noise(width: 64, height: 64, seed: 1)

    let file = try LoadedFile(bytes: bytes.prefix(bytes.count * percent / 100))

    #expect(file.isBinary)
    #expect((ImageFile(file: file) == nil) == (percent < 100))
  }

  @Test(arguments: ["org.khronos.ktx2", "public.pvr"])
  func textureForTheGPUIsNoImage(identifier: String) throws {
    let bytes = try TestImages.file(
      [TestImages.noise(width: 64, height: 64)], as: #require(UTType(identifier)))

    #expect(try ImageFile(file: LoadedFile(bytes: bytes)) == nil)
  }

  @Test func binaryFileOfNoKnownFormatIsNoImage() throws {
    let bytes = Data((0..<4096).map { UInt8(truncatingIfNeeded: $0 &* 2_654_435_761 >> 7) })

    let file = try LoadedFile(bytes: bytes)

    #expect(file.isBinary)
    #expect(ImageFile(file: file) == nil)
  }

  @Test func pdfIsNoImage() throws {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 100, height: 100)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    context.beginPDFPage(nil)
    context.fill(CGRect(x: 10, y: 10, width: 50, height: 50))
    context.endPDFPage()
    context.closePDF()

    #expect(try ImageFile(file: LoadedFile(bytes: data as Data)) == nil)
  }

  @Test func animationShowsItsFirstFrame() throws {
    let frames = try (0..<3).map { frame in
      try TestImages.image(width: 8, height: 8) { _, _ in [frame * 100, 0, 0, 255] }
    }
    let gif = try TestImages.file(
      frames, as: .gif,
      imageProperties: Array(
        repeating: [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]],
        count: 3))
    let apng = try TestImages.file(
      frames, as: .png,
      imageProperties: Array(
        repeating: [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGDelayTime: 0.1]],
        count: 3))

    #expect(try TestImages.imageFile(gif).info.composition == .animation(frameCount: 3))
    #expect(try TestImages.imageFile(apng).info.composition == .animation(frameCount: 3))
  }

  @Test func ofSeveralImagesTheLargestIsShown() throws {
    let images = try [16, 64, 32, 64].map { side in
      try TestImages.gray(width: side, height: side)
    }
    let tiff = try TestImages.file(images, as: .tiff)

    let info = try TestImages.imageFile(tiff).info

    #expect(info.composition == .imageSet(imageCount: 4, shownIndex: 1))
    #expect(info.pixelSize == PixelSize(width: 64, height: 64))
  }

  @Test func sizeIsToldUprightAfterTheRotationOfTheFile() throws {
    let image = try TestImages.gray(width: 40, height: 20)
    let tiff = try TestImages.file(
      [image], as: .tiff,
      imageProperties: [[kCGImagePropertyOrientation: CGImagePropertyOrientation.right.rawValue]])

    let info = try TestImages.imageFile(tiff).info

    #expect(info.orientation == .right)
    #expect(info.pixelSize == PixelSize(width: 20, height: 40))
  }

  /// A file may claim any size in its header; reading it decodes nothing, so a claim far beyond
  /// what memory holds is described and not allocated.
  @Test func claimedSizeIsToldWithoutDecodingThePixels() throws {
    let tiff = try ClaimedSizeTIFF.claiming(width: 60_000, height: 50_000)

    let info = try TestImages.imageFile(tiff).info

    #expect(info.pixelSize == PixelSize(width: 60_000, height: 50_000))
  }
}
