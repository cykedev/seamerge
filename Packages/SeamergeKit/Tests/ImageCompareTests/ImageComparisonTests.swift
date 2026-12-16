import CoreGraphics
import Foundation
import ImageCompare
import ImageIO
import Testing
import UniformTypeIdentifiers

@Suite(.timeLimit(.minutes(1)))
struct ImageComparisonTests {
  @Test func sameBytesAreIdentical() async throws {
    let bytes = try TestImages.png(TestImages.gray(width: 20, height: 20))

    let comparison = try await ImageComparison.compare(
      TestImages.imageFile(bytes), TestImages.imageFile(bytes))

    #expect(comparison == .identical)
  }

  /// The same pixels under a profile of the same colors with another name, compressed in
  /// another format, are other bytes with nothing to see.
  @Test func samePixelsUnderAnotherProfileAndCompressionHaveNoVisibleChanges() async throws {
    let pixel: (Int, Int) -> [Int] = { x, y in [x * 8, y * 8, 255 - x * 4, 255] }
    let old = try TestImages.imageFile(
      TestImages.png(TestImages.image(width: 32, height: 32, pixel: pixel)))
    let new = try TestImages.imageFile(
      TestImages.file(
        [
          TestImages.image(
            width: 32, height: 32, colorSpace: TestImages.renamedSRGB(), pixel: pixel)
        ],
        as: .tiff,
        imageProperties: [
          [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFCompression: 5]]
        ]))

    let comparison = try await ImageComparison.compare(old, new)

    #expect(old.info.colorProfile != new.info.colorProfile)
    #expect(old.info.format != new.info.format)
    #expect(comparison == .noVisibleChanges)
  }

  @Test func changedMetadataAloneHasNoVisibleChanges() async throws {
    let image = try TestImages.gray(width: 20, height: 20)
    let old = try TestImages.imageFile(TestImages.png(image))
    let new = try TestImages.imageFile(
      TestImages.png(
        image,
        properties: [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGDescription: "A gray."]]))

    #expect(try await ImageComparison.compare(old, new) == .noVisibleChanges)
  }

  @Test func oneChangedPixelIsOneArea() async throws {
    let comparison = try await compare(
      TestImages.gray(width: 100, height: 60),
      TestImages.gray(width: 100, height: 60, red: [[37, 21]]))

    #expect(comparison.changedAreas == [PixelRect(x: 32, y: 16, width: 8, height: 8)])
  }

  @Test func twoDistantChangesAreTwoAreas() async throws {
    let comparison = try await compare(
      TestImages.gray(width: 200, height: 100),
      TestImages.gray(width: 200, height: 100, red: [[190, 5], [3, 90]]))

    #expect(
      comparison.changedAreas
        == [
          PixelRect(x: 184, y: 0, width: 8, height: 8),
          PixelRect(x: 0, y: 88, width: 8, height: 8),
        ])
  }

  /// Cells with one unchanged cell between them belong to one area; two unchanged cells keep
  /// them apart.
  @Test func changesOneCellApartAreOneArea() async throws {
    let joined = try await compare(
      TestImages.gray(width: 64, height: 64),
      TestImages.gray(width: 64, height: 64, red: [[0, 0], [16, 16]]))
    let apart = try await compare(
      TestImages.gray(width: 64, height: 64),
      TestImages.gray(width: 64, height: 64, red: [[0, 0], [24, 0]]))

    #expect(joined.changedAreas == [PixelRect(x: 0, y: 0, width: 24, height: 24)])
    #expect(
      apart.changedAreas
        == [
          PixelRect(x: 0, y: 0, width: 8, height: 8), PixelRect(x: 24, y: 0, width: 8, height: 8),
        ])
  }

  /// An area at the edge of an image whose size is no multiple of a cell ends at the edge.
  @Test func areaEndsAtTheEdgeOfTheImage() async throws {
    let comparison = try await compare(
      TestImages.gray(width: 21, height: 13),
      TestImages.gray(width: 21, height: 13, red: [[20, 12]]))

    #expect(comparison.changedAreas == [PixelRect(x: 16, y: 8, width: 5, height: 5)])
  }

  /// Groups whose rectangles would overlap are one area: here an L around a pixel that is more
  /// than one cell away from it.
  @Test func overlappingAreasAreJoined() async throws {
    var changed: Set<[Int]> = [[100, 100]]
    for step in 0..<20 {
      changed.insert([60 + step * 8, 60])
      changed.insert([60, 60 + step * 8])
    }

    let comparison = try await compare(
      TestImages.gray(width: 256, height: 256),
      TestImages.gray(width: 256, height: 256, red: changed))

    #expect(comparison.changedAreas == [PixelRect(x: 56, y: 56, width: 160, height: 160)])
  }

  @Test func colorUnderFullTransparencyDoesNotCount() async throws {
    func image(hiddenColor: Int) throws -> CGImage {
      try TestImages.image(width: 16, height: 16, premultiplied: false) { x, _ in
        x < 8 ? [hiddenColor, 255 - hiddenColor, 40, 0] : [10, 20, 30, 255]
      }
    }

    let comparison = try await compare(image(hiddenColor: 0), image(hiddenColor: 200))

    #expect(comparison == .noVisibleChanges)
  }

  @Test(arguments: [
    (channel: 0, value: 65_534), (channel: 1, value: 30_000), (channel: 2, value: 100),
    (channel: 3, value: 65_534),
  ])
  func oneStepOfSixteenBitsCounts(channel: Int, value: Int) async throws {
    func image(step: Int) throws -> CGImage {
      try TestImages.image(width: 16, height: 16, bitsPerComponent: 16) { x, y in
        var pixel = [20_000, 20_000, 20_000, 65_535]
        pixel[channel] = value + (x == 9 && y == 3 ? step : 0)
        return pixel
      }
    }

    let comparison = try await compare(image(step: 0), image(step: 1))

    #expect(comparison.changedAreas == [PixelRect(x: 8, y: 0, width: 8, height: 8)])
  }

  @Test func differenceBeyondWhiteCounts() async throws {
    func exr(brightness: Float) throws -> ImageFile {
      try TestImages.imageFile(
        TestImages.file(
          [
            TestImages.floatImage(width: 16, height: 16) { x, y in
              x == 2 && y == 2 ? [brightness, 1, 1] : [0.5, 0.5, 0.5]
            }
          ],
          as: #require(UTType("com.ilm.openexr-image"))))
    }

    let comparison = try await ImageComparison.compare(exr(brightness: 3), exr(brightness: 3.5))

    #expect(comparison.changedAreas == [PixelRect(x: 0, y: 0, width: 8, height: 8)])
  }

  @Test func unchangedNotANumberIsNoChange() async throws {
    func exr(changed: Bool) throws -> ImageFile {
      try TestImages.imageFile(
        TestImages.file(
          [
            TestImages.floatImage(width: 64, height: 8) { x, _ in
              x == 2 ? [.nan, 1, 1] : x == 40 && changed ? [2, 2, 2] : [0.5, 0.5, 0.5]
            }
          ],
          as: #require(UTType("com.ilm.openexr-image"))))
    }

    let comparison = try await ImageComparison.compare(exr(changed: false), exr(changed: true))

    #expect(comparison.changedAreas == [PixelRect(x: 40, y: 0, width: 8, height: 8)])
  }

  /// An image wider than a tile is compared in tiles side by side; a change in the second tile is
  /// found where it is.
  @Test func changesInTilesSideBySideAreFound() async throws {
    let comparison = try await compare(
      TestImages.gray(width: 20_000, height: 16),
      TestImages.gray(width: 20_000, height: 16, red: [[16_383, 3], [19_999, 15]]))

    #expect(
      comparison.changedAreas
        == [
          PixelRect(x: 16_376, y: 0, width: 8, height: 8),
          PixelRect(x: 19_992, y: 8, width: 8, height: 8),
        ])
  }

  @Test func differentSizesAreSizeChanged() async throws {
    let comparison = try await compare(
      TestImages.gray(width: 20, height: 20), TestImages.gray(width: 20, height: 21))

    #expect(comparison == .sizeChanged)
  }

  @Test func manyChangesAreAtMostFiftyAreasThatCoverEveryChange() async throws {
    var changed: Set<[Int]> = []
    for x in stride(from: 3, to: 800, by: 24) {
      for y in stride(from: 5, to: 600, by: 24) {
        changed.insert([x, y])
      }
    }

    let comparison = try await compare(
      TestImages.gray(width: 800, height: 600),
      TestImages.gray(width: 800, height: 600, red: changed))

    guard let areas = comparison.changedAreas else {
      Issue.record("Expected changed areas, got \(comparison)")
      return
    }
    #expect(areas.count <= 50)
    #expect(changed.allSatisfy { areas.cover(x: $0[0], y: $0[1]) })
  }

  /// Rows on both sides of the border of two strips, and in the last, shorter strip, are
  /// compared: an image 1 024 pixels wide is drawn 128 rows at a time.
  @Test func changesAcrossStripsAreFound() async throws {
    let comparison = try await compare(
      TestImages.gray(width: 1024, height: 300),
      TestImages.gray(width: 1024, height: 300, red: [[500, 127], [500, 128], [1023, 299]]))

    #expect(
      comparison.changedAreas
        == [
          PixelRect(x: 496, y: 120, width: 8, height: 16),
          PixelRect(x: 1016, y: 296, width: 8, height: 4),
        ])
  }

  @Test func animationIsComparedByItsFirstFrame() async throws {
    func gif(_ frames: [CGImage]) throws -> ImageFile {
      try TestImages.imageFile(
        TestImages.file(
          frames, as: .gif,
          imageProperties: Array(
            repeating: [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]],
            count: frames.count)))
    }
    let first = try TestImages.gray(width: 16, height: 16)
    let changed = try TestImages.gray(width: 16, height: 16, red: [[1, 1]])

    let laterFrameChanged = try await ImageComparison.compare(
      gif([first, first]), gif([first, changed]))
    let firstFrameChanged = try await ImageComparison.compare(
      gif([first, first]), gif([changed, first]))

    #expect(laterFrameChanged == .noVisibleChanges)
    #expect(firstFrameChanged.changedAreas == [PixelRect(x: 0, y: 0, width: 8, height: 8)])
  }

  @Test func ofSeveralImagesTheLargestIsCompared() async throws {
    let small = try TestImages.gray(width: 16, height: 16)
    let large = try TestImages.gray(width: 32, height: 32)

    let smallChanged = try await ImageComparison.compare(
      TestImages.imageFile(TestImages.file([small, large], as: .tiff)),
      TestImages.imageFile(
        TestImages.file([TestImages.gray(width: 16, height: 16, red: [[0, 0]]), large], as: .tiff)))

    #expect(smallChanged == .noVisibleChanges)
  }

  /// The file stores its pixels turned or mirrored and says so; compared is the upright image,
  /// as Finder and Preview show it.
  @Test(arguments: 1...8)
  func imagesAreComparedUpright(orientation: UInt32) async throws {
    let width = 24
    let height = 16
    let upright: (Int, Int) -> [Int] = { x, y in [x * 10, y * 15, (x + y) % 7 * 30, 255] }
    let turned = try #require(CGImagePropertyOrientation(rawValue: orientation))
    let stored = try TestImages.image(
      width: turned.isQuarterTurn ? height : width, height: turned.isQuarterTurn ? width : height
    ) { column, row in
      let (x, y) = turned.uprightPosition(column: column, row: row, width: width, height: height)
      return upright(x, y)
    }

    let comparison = try await ImageComparison.compare(
      TestImages.imageFile(
        TestImages.png(TestImages.image(width: width, height: height, pixel: upright))),
      TestImages.imageFile(
        TestImages.file(
          [stored], as: .tiff,
          imageProperties: [[kCGImagePropertyOrientation: orientation]])))

    #expect(comparison == .noVisibleChanges)
  }

  /// A turned or mirrored image wider than a tile is put upright tile by tile.
  @Test(arguments: 2...8)
  func wideImagesAreComparedUprightAcrossTiles(orientation: UInt32) async throws {
    let width = 20_000
    let height = 16
    let upright: (Int, Int) -> [Int] = { x, y in [x % 251, y * 15, x / 251 % 256, 255] }
    let turned = try #require(CGImagePropertyOrientation(rawValue: orientation))
    let stored = try TestImages.image(
      width: turned.isQuarterTurn ? height : width, height: turned.isQuarterTurn ? width : height
    ) { column, row in
      let (x, y) = turned.uprightPosition(column: column, row: row, width: width, height: height)
      return upright(x, y)
    }

    let comparison = try await ImageComparison.compare(
      TestImages.imageFile(
        TestImages.png(TestImages.image(width: width, height: height, pixel: upright))),
      TestImages.imageFile(
        TestImages.file(
          [stored], as: .tiff,
          imageProperties: [[kCGImagePropertyOrientation: orientation]])))

    #expect(comparison == .noVisibleChanges)
  }

  /// A rotation is a change: it turns a square image, and changes the size of any other.
  @Test func changedRotationAloneIsAChange() async throws {
    func file(_ image: CGImage, _ orientation: CGImagePropertyOrientation) throws -> ImageFile {
      try TestImages.imageFile(
        TestImages.file(
          [image], as: .tiff, imageProperties: [[kCGImagePropertyOrientation: orientation.rawValue]]
        ))
    }
    let square = try TestImages.gray(width: 16, height: 16, red: [[0, 0]])
    let wide = try TestImages.gray(width: 24, height: 16)

    let squareTurned = try await ImageComparison.compare(file(square, .up), file(square, .right))
    let wideTurned = try await ImageComparison.compare(file(wide, .up), file(wide, .right))

    #expect(squareTurned.changedAreas == [PixelRect(x: 0, y: 0, width: 16, height: 8)])
    #expect(wideTurned == .sizeChanged)
  }

  @Test func imagesBeyondTheLimitAreTooLarge() async throws {
    let old = try TestImages.imageFile(ClaimedSizeTIFF.claiming(width: 60_000, height: 50_000))
    let new = try TestImages.imageFile(
      ClaimedSizeTIFF.claiming(width: 60_000, height: 50_000, variant: 1))

    #expect(try await ImageComparison.compare(old, new) == .tooLarge)
  }

  @Test func cancelledComparisonStops() async throws {
    let old = try TestImages.imageFile(TestImages.png(TestImages.gray(width: 64, height: 64)))
    let new = try TestImages.imageFile(
      TestImages.png(TestImages.gray(width: 64, height: 64, red: [[1, 1]])))

    let task = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try await ImageComparison.compare(old, new)
    }

    await #expect(throws: CancellationError.self) { try await task.value }
  }

  private func compare(_ old: CGImage, _ new: CGImage) async throws -> ImageComparison {
    try await ImageComparison.compare(
      TestImages.imageFile(TestImages.png(old)), TestImages.imageFile(TestImages.png(new)))
  }
}

extension CGImagePropertyOrientation {
  /// Whether the stored pixels are turned by a quarter, so that width and height swap.
  var isQuarterTurn: Bool {
    rawValue >= 5
  }

  /// The position in the upright image of `width` by `height` pixels of the stored pixel at
  /// `column` and `row`, as the orientation tag of TIFF and Exif defines it by where the first
  /// stored row and column lie.
  func uprightPosition(column: Int, row: Int, width: Int, height: Int) -> (x: Int, y: Int) {
    switch self {
    case .up: (column, row)
    case .upMirrored: (width - 1 - column, row)
    case .down: (width - 1 - column, height - 1 - row)
    case .downMirrored: (column, height - 1 - row)
    case .leftMirrored: (row, column)
    case .right: (width - 1 - row, column)
    case .rightMirrored: (width - 1 - row, height - 1 - column)
    case .left: (row, height - 1 - column)
    @unknown default: (column, row)
    }
  }
}
