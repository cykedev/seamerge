import CoreGraphics
import Foundation
import ImageCompare
import ImageIO
import Testing
import TextIO
import UniformTypeIdentifiers

/// Files cut short never compare as the same: either they are no image, or their comparison fails.
@Suite(.timeLimit(.minutes(1)))
struct CutFileTests {
  /// Two different images, both cut at the same share of their length.
  @Test(arguments: TestImages.formatsCheckedByStructure + [.jpeg], [50, 90, 99])
  func differentImagesCutShortAreNeverCompared(type: UTType, percent: Int) async throws {
    let files = try [1, 2].map { seed in
      let bytes = try TestImages.file(
        [TestImages.noise(width: 256, height: 256, seed: seed)], as: type)
      return try ImageFile(file: LoadedFile(bytes: bytes.prefix(bytes.count * percent / 100)))
    }
    guard let old = files[0], let new = files[1] else { return }

    await #expect(throws: ImageCompareError.undecodableImage) {
      try await ImageComparison.compare(old, new)
    }
  }

  /// Two different TIFF files with their directories in front, cut in their pixels.
  @Test(arguments: [50, 90, 99])
  func tiffsWithTheirDirectoriesInFrontCutShortAreNeverCompared(percent: Int) async throws {
    let files = try [1, 2].map { seed in
      let bytes = DirectoryFirstTIFF.noise(width: 64, height: 64, seed: seed)
      return try ImageFile(file: LoadedFile(bytes: bytes.prefix(bytes.count * percent / 100)))
    }
    guard let old = files[0], let new = files[1] else { return }

    await #expect(throws: ImageCompareError.undecodableImage) {
      try await ImageComparison.compare(old, new)
    }
  }

  /// A JPEG cut in its coded data keeps its header; its decoder finds the cut.
  @Test func jpegCutInItsCodedDataFailsToDecode() async throws {
    let whole = try TestImages.file([TestImages.noise(width: 256, height: 256)], as: .jpeg)
    let cut = try #require(try ImageFile(file: LoadedFile(bytes: whole.prefix(whole.count / 2))))

    await #expect(throws: ImageCompareError.undecodableImage) {
      try await ImageComparison.compare(TestImages.imageFile(whole), cut)
    }
  }

  /// Some encoders leave out the marker that ends a JPEG; the decoder finds every pixel anyway.
  @Test func jpegWithoutItsEndMarkerIsAnImage() async throws {
    let whole = try TestImages.file([TestImages.noise(width: 64, height: 64)], as: .jpeg)
    let unended = try #require(try ImageFile(file: LoadedFile(bytes: whole.dropLast(2))))

    let comparison = try await ImageComparison.compare(TestImages.imageFile(whole), unended)

    #expect(comparison == .noVisibleChanges)
  }

  /// Bytes after the last box of a HEIF file that are no box do not make it cut short.
  @Test func heifWithBytesAfterItsLastBoxIsAnImage() async throws {
    let whole = try TestImages.file([TestImages.noise(width: 64, height: 64)], as: .heic)
    let padded = try #require(
      try ImageFile(file: LoadedFile(bytes: whole + Data(count: 100))))

    let comparison = try await ImageComparison.compare(TestImages.imageFile(whole), padded)

    #expect(comparison == .noVisibleChanges)
  }
}
