import CoreGraphics
import Foundation
import ImageCompare
import ImageIO
import Testing
import UniformTypeIdentifiers

/// The changed pixels that a comparison finds: exactly the pixels that differ, each in one of the
/// areas the comparison steps through, and drawn coarser so that each stays visible.
///
/// The limit catches a comparison that never ends. It leaves room for the thread sanitizer, under
/// which comparing images of a few megapixels takes about a minute.
@Suite(.timeLimit(.minutes(3)))
struct ChangedPixelsTests {
  /// Pixels spread by a fixed rule over an image wider than one tile and taller than one strip,
  /// some side by side, some alone, some at the edges.
  private static func scattered(width: Int, height: Int, count: Int) -> Set<[Int]> {
    var pixels: Set<[Int]> = [[0, 0], [width - 1, height - 1], [width - 1, 0], [5, 6], [6, 6]]
    var value: UInt64 = 0x9E37_79B9_7F4A_7C15
    while pixels.count < count {
      value = value &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      pixels.insert([Int(value >> 33) % width, Int(value >> 13 & 0xF_FFFF) % height])
    }
    return pixels
  }

  @Test func exactlyTheChangedPixelsAreSet() async throws {
    let changed = Self.scattered(width: 1_100, height: 300, count: 400)

    let pixels = try await changedPixels(
      TestImages.gray(width: 1_100, height: 300),
      TestImages.gray(width: 1_100, height: 300, red: changed))

    #expect(pixels.count == changed.count)
    var found: Set<[Int]> = []
    for y in 0..<300 {
      for x in 0..<1_100 where pixels.contains(x: x, y: y) {
        found.insert([x, y])
      }
    }
    #expect(found == changed)
  }

  /// A wide image is compared in tiles side by side; the pixels are set in the tile they lie in.
  @Test func pixelsInTilesSideBySideAreSetWhereTheyAre() async throws {
    let changed: Set<[Int]> = [[16_383, 3], [16_384, 3], [19_999, 15]]

    let pixels = try await changedPixels(
      TestImages.gray(width: 20_000, height: 16),
      TestImages.gray(width: 20_000, height: 16, red: changed))

    #expect(pixels.count == 3)
    #expect(changed.allSatisfy { pixels.contains(x: $0[0], y: $0[1]) })
    #expect(!pixels.contains(x: 16_382, y: 3) && !pixels.contains(x: 19_999, y: 14))
  }

  /// Every changed pixel lies in an area, and every area holds one: the pixels and the areas tell
  /// the same story.
  @Test func everyAreaHoldsChangedPixelsAndEveryChangedPixelLiesInAnArea() async throws {
    let changed = Self.scattered(width: 800, height: 600, count: 900)

    let pixels = try await changedPixels(
      TestImages.gray(width: 800, height: 600),
      TestImages.gray(width: 800, height: 600, red: changed))

    #expect(pixels.areas.count <= 50)
    #expect(changed.allSatisfy { pixels.rects.cover(x: $0[0], y: $0[1]) })
    for area in pixels.areas {
      let rect = area.rect
      let holdsOne = changed.contains {
        rect.x <= $0[0] && $0[0] < rect.x + rect.width && rect.y <= $0[1]
          && $0[1] < rect.y + rect.height
      }
      #expect(holdsOne)
    }
  }

  /// The bits of one changed pixel in an image of three megapixels take one word, not the image.
  @Test func pixelsTakeOneBitForEachPixelOfTheirAreasOnly() async throws {
    let one = try await changedPixels(
      TestImages.gray(width: 2_000, height: 1_500),
      TestImages.gray(width: 2_000, height: 1_500, red: [[1_001, 749]]))
    #expect(one.byteCount == 8)

    let all = try await changedPixels(
      TestImages.gray(width: 256, height: 128),
      try TestImages.image(width: 256, height: 128) { _, _ in [0, 0, 255, 255] })
    #expect(all.count == 256 * 128)
    #expect(all.byteCount == 256 * 128 / 8)
  }

  @Test func coverageOfFactorOneIsThePixels() async throws {
    let changed: Set<[Int]> = [[9, 9], [10, 9], [12, 14]]
    let pixels = try await changedPixels(
      TestImages.gray(width: 32, height: 32), TestImages.gray(width: 32, height: 32, red: changed))

    let coverage = pixels.coverage(of: 0, poolingBy: 1)

    #expect(coverage.rect == PixelRect(x: 8, y: 8, width: 8, height: 8))
    for y in 0..<8 {
      for x in 0..<8 {
        let isChanged = changed.contains([x + 8, y + 8])
        #expect((coverage.bytes[y * 8 + x] != 0) == isChanged)
      }
    }
  }

  /// Zoomed out, a square of the coarser grid holds a changed pixel whenever any of its pixels
  /// changed, so a single pixel stays one square, never less.
  @Test func coarserCoverageKeepsEverySinglePixel() async throws {
    let changed: Set<[Int]> = [[1_000, 700], [3, 2], [3, 3], [999, 701]]
    let pixels = try await changedPixels(
      TestImages.gray(width: 1_024, height: 768),
      TestImages.gray(width: 1_024, height: 768, red: changed))

    for factor in [2, 4, 8, 16, 64] {
      var squares: Set<[Int]> = []
      for index in pixels.areas.indices {
        let coverage = pixels.coverage(of: index, poolingBy: factor)
        #expect(coverage.factor == factor)
        for (offset, byte) in coverage.bytes.enumerated() where byte != 0 {
          squares.insert([
            coverage.rect.x + offset % coverage.rect.width,
            coverage.rect.y + offset / coverage.rect.width,
          ])
        }
      }
      #expect(squares == Set(changed.map { [$0[0] / factor, $0[1] / factor] }))
    }
  }

  /// A square of the coverage carries how much its pixels changed: a slight change a low code,
  /// a strong one a high code; zoomed out, a square takes its strongest pixel, wherever it lies
  /// among slight ones, so that a strong change never fades among them.
  @Test func coverageCarriesHowMuchEachSquareChanged() async throws {
    let old = try TestImages.gray(width: 64, height: 64)
    // The strong pixel comes first in its cell, slight ones after it, in the same square of
    // every grid up to a cell and beyond.
    let new = try TestImages.image(width: 64, height: 64) { x, y in
      switch (x, y) {
      case (9, 9): [255, 0, 0, 255]
      case (10, 10), (12, 9), (14, 14), (17, 9): [134, 128, 128, 255]
      default: [128, 128, 128, 255]
      }
    }
    let pixels = try await changedPixels(old, new)
    #expect(pixels.areas.count == 1)

    let fine = pixels.coverage(of: 0, poolingBy: 1)
    func code(_ x: Int, _ y: Int) -> UInt8 {
      fine.bytes[(y - fine.rect.y) * fine.rect.width + x - fine.rect.x]
    }
    let (strong, slight) = (code(9, 9), code(12, 9))
    #expect(slight > 0 && slight < 12, "slight \(slight)")
    #expect(strong > 120, "strong \(strong)")
    #expect(fine.bytes.filter { $0 != 0 }.count == 5)

    for factor in [2, 4, 16, 32] {
      let coarse = pixels.coverage(of: 0, poolingBy: factor)
      let square = (9 / factor - coarse.rect.y) * coarse.rect.width + 9 / factor - coarse.rect.x
      #expect(coarse.bytes[square] == strong, "factor \(factor)")
      #expect(coarse.bytes.allSatisfy { $0 == 0 || $0 == strong || $0 == slight })
    }
  }

  /// The tiles of a comparison come back in any order; the differences sort their cells, so that
  /// the codes of each cell are found and two comparisons of the same images are equal.
  @Test func differencesOfTheSameImagesAreEqualWhateverTheOrderOfTheTiles() async throws {
    let changed = Self.scattered(width: 1_100, height: 1_200, count: 600)
    let old = try TestImages.gray(width: 1_100, height: 1_200)
    let new = try TestImages.gray(width: 1_100, height: 1_200, red: changed)

    let first = try await changedPixels(old, new)
    let second = try await changedPixels(old, new)

    #expect(first.differences == second.differences)
    for pixel in changed.prefix(50) {
      let coverage = (0..<first.areas.count).lazy.map { first.coverage(of: $0, poolingBy: 1) }
        .first { [$0.rect].cover(x: pixel[0], y: pixel[1]) }
      let square = try #require(coverage)
      let byte = square.bytes[
        (pixel[1] - square.rect.y) * square.rect.width + pixel[0] - square.rect.x]
      #expect(byte > 120, "\(pixel)")
    }
  }

  @Test func imagesWithoutChangesHaveNoPixels() async throws {
    let image = try TestImages.gray(width: 40, height: 40)
    let comparison = try await ImageComparison.compare(
      TestImages.imageFile(TestImages.png(image)),
      TestImages.imageFile(TestImages.png(image, properties: [:])))

    #expect(comparison.changedAreas == nil)
  }

  /// A photo saved again as JPEG at another quality differs a little almost everywhere: exactly
  /// compared, most of it changed; with a tolerance over the differences of the same comparison,
  /// only the real edit is left.
  @Test func toleranceLeavesOnlyTheRealEditOfAReencodedJPEG() async throws {
    func photo(edited: Bool) throws -> CGImage {
      try TestImages.image(width: 256, height: 192) { x, y in
        if edited, (120..<152).contains(x), (80..<112).contains(y) { return [255, 0, 0, 255] }
        let ripple = Int(40 * sin(Double(x) / 9) * cos(Double(y) / 13))
        return [90 + x / 4 + ripple, 120 + y / 3, 200 - x / 3 - ripple / 2, 255]
      }
    }
    let quality = kCGImageDestinationLossyCompressionQuality
    let old = try TestImages.imageFile(
      TestImages.file([photo(edited: false)], as: .jpeg, imageProperties: [[quality: 0.95]]))
    let new = try TestImages.imageFile(
      TestImages.file([photo(edited: true)], as: .jpeg, imageProperties: [[quality: 0.7]]))

    let exact = try await ImageComparison.compare(old, new)
    guard case .changed(let everywhere) = exact else {
      Issue.record("Expected changes, got \(exact)")
      return
    }
    let tolerant = everywhere.differences.changes(tolerance: 0.1)
    guard case .changed(let edit) = tolerant else {
      Issue.record("Expected the edit, got \(tolerant)")
      return
    }
    // The differences take a byte for each pixel of the cells in which a pixel differs, and
    // five for each such cell.
    #expect(everywhere.differences.byteCount <= 256 * 192 + 256 * 192 / 64 * 5)
    #expect(everywhere.count > 256 * 192 / 2)
    #expect(edit.contains(x: 136, y: 96))
    // What is left lies at the edit, with the ringing of the JPEG around its edges.
    #expect(edit.rects.allSatisfy { $0.x >= 104 && $0.y >= 64 && $0.x + $0.width <= 168 })
    #expect(edit.rects.allSatisfy { $0.y + $0.height <= 128 })
  }

  /// A tolerance above every difference leaves no change, and says that it left them out rather
  /// than that the pixels are the same; exact again, they count.
  @Test func toleranceAboveEveryDifferenceSaysThatItLeavesThemOut() async throws {
    let old = try TestImages.image(width: 32, height: 24) { _, _ in [128, 128, 128, 255] }
    let new = try TestImages.image(width: 32, height: 24) { _, _ in [130, 128, 128, 255] }
    let pixels = try await changedPixels(old, new)

    #expect(pixels.differences.changes(tolerance: 0.03) == .changesWithinTolerance(0.03))
    guard case .changed = pixels.differences.changes(tolerance: 0) else {
      Issue.record("Exact, the pixels that differ count")
      return
    }
  }

  /// The changed pixels of `old` and `new`, which must differ.
  private func changedPixels(_ old: CGImage, _ new: CGImage) async throws -> ChangedPixels {
    let comparison = try await ImageComparison.compare(
      TestImages.imageFile(TestImages.png(old)), TestImages.imageFile(TestImages.png(new)))
    guard case .changed(let pixels) = comparison else {
      throw UnexpectedComparison(comparison: comparison)
    }
    return pixels
  }

  /// A comparison that found no changed pixels where the test made some.
  private struct UnexpectedComparison: Error {
    let comparison: ImageComparison
  }
}
