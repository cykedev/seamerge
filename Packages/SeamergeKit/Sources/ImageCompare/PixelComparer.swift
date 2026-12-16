import Foundation

/// Finds the pixels in which two decoded images of the same size differ, drawing both in tiles
/// into the common format of ``DecodedImage``.
///
/// A tile takes at most ``tileByteCount`` bytes per image, however wide the image is, so the
/// memory beyond the decoded images stays small: the tiles under way and a byte for each pixel of
/// the cells of eight by eight pixels in which a pixel differs. Tiles are compared on all cores
/// but one, so that other work of the app finds a thread, and each worker lets other tasks run
/// between its tiles.
struct PixelComparer: Sendable {
  /// The image compared against.
  let old: DecodedImage

  /// The image compared.
  let new: DecodedImage

  /// The size of both images.
  private let size: PixelSize

  /// The size of a tile: multiples of the cell size, so that each cell lies in one tile, except
  /// at the right and bottom edges of the image.
  let tileSize: PixelSize

  /// The most bytes one tile of one image takes.
  static let tileByteCount = 2 << 20

  /// Compares `old` and `new`.
  ///
  /// - Precondition: Both images have the same size.
  init(old: DecodedImage, new: DecodedImage) {
    precondition(old.size == new.size, "Images of different sizes are not compared pixel by pixel")
    self.old = old
    self.new = new
    size = old.size
    let cellSize = ChangedAreas.cellSize
    let pixelsPerTile = Self.tileByteCount / DecodedImage.bytesPerPixel
    // As wide as the image, unless a tile of the height of one cell would be wider.
    let width = min(roundedUp(size.width, to: cellSize), pixelsPerTile / cellSize)
    let height = pixelsPerTile / width / cellSize * cellSize
    tileSize = PixelSize(width: width, height: height)
  }

  /// The pixels that differ, each with how much: a byte per pixel of every cell of eight by eight
  /// pixels in which a pixel differs, and nothing for the other cells.
  ///
  /// Two pixels are the same if ``samePixel(_:_:)`` says so. Each worker hands on the
  /// differences of a tile as soon as it is compared, so that only the differences found and the
  /// tiles under way take memory.
  ///
  /// - Throws: ``ImageCompareError/undrawableImage`` if a tile cannot be drawn, or
  ///   `CancellationError` if the task is cancelled.
  func differences() async throws -> PixelDifferences {
    let columns = (size.width + tileSize.width - 1) / tileSize.width
    let rows = (size.height + tileSize.height - 1) / tileSize.height
    let tileCount = columns * rows
    let workerCount = max(min(tileCount, ProcessInfo.processInfo.activeProcessorCount - 1), 1)
    let (tiles, delivery) = AsyncThrowingStream.makeStream(of: TileDifferences.self)
    return try await withThrowingTaskGroup(of: Void.self) { group in
      for worker in 0..<workerCount {
        group.addTask {
          do {
            try await compareTiles(
              stride(from: worker, to: tileCount, by: workerCount), columns: columns,
              delivering: delivery)
          } catch {
            delivery.finish(throwing: error)
          }
        }
      }
      var differences = PixelDifferences(size: size)
      var received = 0
      for try await tile in tiles {
        differences.insert(tile)
        received += 1
        if received == tileCount { break }
      }
      try Task.checkCancellation()
      differences.sortCells()
      return differences
    }
  }

  /// Whether two pixels in the common format are the same: each channel has the same value or
  /// the same bits, so that an unchanged pixel that is not a number stays unchanged, or both are
  /// fully transparent, whatever their colors.
  static func samePixel(_ old: SIMD4<Float>, _ new: SIMD4<Float>) -> Bool {
    if old.w == 0, new.w == 0 { return true }
    return (0..<4).allSatisfy { old[$0] == new[$0] || old[$0].bitPattern == new[$0].bitPattern }
  }

  /// How much two pixels that are not the same differ: the largest difference of a channel on a
  /// scale close to the encoding of sRGB, the square root of linear light, which gives a
  /// difference the same weight in dark and in light colors, as the eye and the encoders of files
  /// do; in linear light, the steps between light colors are much larger.
  static func difference(_ old: SIMD4<Float>, _ new: SIMD4<Float>) -> Float {
    func perceptual(_ value: SIMD4<Float>) -> SIMD4<Float> {
      let negative = value .< 0
      let root = value.replacing(with: -value, where: negative).squareRoot()
      return root.replacing(with: -root, where: negative)
    }
    let difference = perceptual(old) - perceptual(new)
    // Only a value that is not a number differs from itself.
    guard any(difference .!= difference) else {
      return difference.replacing(with: -difference, where: difference .< 0).max()
    }
    // A channel that is not a number counts as fully changed, unless it has the same bits on
    // both sides, as ``samePixel(_:_:)`` takes it.
    var nonNumber: Float = 0
    for channel in 0..<4 where old[channel].bitPattern != new[channel].bitPattern {
      let channelDifference = Swift.abs(difference[channel])
      nonNumber = max(nonNumber, channelDifference.isNaN ? .infinity : channelDifference)
    }
    return nonNumber
  }

  /// Compares the tiles `tiles`, numbered row by row in a grid `columns` wide, each drawn into
  /// memory of this worker's own, and hands the bits of each to `delivery`.
  private func compareTiles(
    _ tiles: StrideTo<Int>, columns: Int,
    delivering delivery: AsyncThrowingStream<TileDifferences, any Error>.Continuation
  ) async throws {
    let byteCount = tileSize.width * tileSize.height * DecodedImage.bytesPerPixel
    let isUpright = old.isUpright && new.isUpright
    let buffers = (0..<(isUpright ? 2 : 3)).map { _ in
      UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: DecodedImage.bytesPerPixel)
    }
    defer {
      for buffer in buffers {
        buffer.deallocate()
      }
    }
    let oldPixels = buffers[0]
    let newPixels = buffers[1]
    let scratch = isUpright ? nil : buffers[2]

    for tile in tiles {
      try Task.checkCancellation()
      let firstColumn = tile % columns * tileSize.width
      let firstRow = tile / columns * tileSize.height
      let tileColumns = firstColumn..<min(firstColumn + tileSize.width, size.width)
      let tileRows = firstRow..<min(firstRow + tileSize.height, size.height)
      try old.draw(columns: tileColumns, rows: tileRows, into: oldPixels, scratch: scratch)
      try new.draw(columns: tileColumns, rows: tileRows, into: newPixels, scratch: scratch)
      delivery.yield(
        TileDifferences(old: oldPixels, new: newPixels, columns: tileColumns, rows: tileRows))
      await Task.yield()
    }
  }
}

extension TileDifferences {
  /// The differences of the pixels `old` and `new` of `columns` and `rows`, one row of `columns`
  /// after the other: a code for each pixel of each cell, none if no pixel differs.
  ///
  /// - Precondition: The tile starts on the corner of a cell.
  fileprivate init(
    old: UnsafeMutableRawPointer,
    new: UnsafeMutableRawPointer,
    columns: Range<Int>,
    rows: Range<Int>
  ) {
    let side = PixelMask.side
    let cellColumns = (columns.count + side - 1) / side
    let cellRows = (rows.count + side - 1) / side
    self.init(
      firstColumn: columns.lowerBound / side, firstRow: rows.lowerBound / side,
      columns: cellColumns, rows: cellRows, codes: [])
    let bytesPerRow = columns.count * DecodedImage.bytesPerPixel
    let oldPixels = old.assumingMemoryBound(to: SIMD4<Float>.self)
    let newPixels = new.assumingMemoryBound(to: SIMD4<Float>.self)
    let cellArea = side * side
    for (index, row) in rows.enumerated() {
      let offset = index * columns.count
      let byteOffset = offset * DecodedImage.bytesPerPixel
      guard memcmp(old + byteOffset, new + byteOffset, bytesPerRow) != 0 else { continue }
      for x in columns {
        let pixel = offset + x - columns.lowerBound
        let oldPixel = oldPixels[pixel]
        let newPixel = newPixels[pixel]
        guard oldPixel != newPixel, !PixelComparer.samePixel(oldPixel, newPixel) else {
          continue
        }
        if codes.isEmpty {
          codes = Array(repeating: 0, count: cellColumns * cellRows * cellArea)
        }
        let cell = index / side * cellColumns + (x - columns.lowerBound) / side
        codes[cell * cellArea + (row % side) * side + x % side] = PixelDifferences.code(
          PixelComparer.difference(oldPixel, newPixel))
      }
    }
  }
}

/// `value` rounded up to a multiple of `step`.
private func roundedUp(_ value: Int, to step: Int) -> Int {
  (value + step - 1) / step * step
}
