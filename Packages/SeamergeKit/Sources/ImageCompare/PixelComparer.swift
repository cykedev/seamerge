import Foundation

/// Finds the pixels in which two decoded images of the same size differ, drawing both in tiles
/// into the common format of ``DecodedImage``.
///
/// A tile takes at most ``tileByteCount`` bytes per image, however wide the image is, so the
/// memory beyond the decoded images stays small: the tiles under way and one bit for each pixel.
/// Tiles are compared on all cores but one, so that other work of the app finds a thread, and
/// each worker lets other tasks run between its tiles.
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

  /// The pixels that differ.
  ///
  /// Two pixels are the same if ``samePixel(_:_:)`` says so. Each worker hands on the bits of a
  /// tile as soon as it is compared, so that only the mask of the whole image and the tiles under
  /// way take memory.
  ///
  /// - Throws: ``ImageCompareError/undrawableImage`` if a tile cannot be drawn, or
  ///   `CancellationError` if the task is cancelled.
  func changedPixels() async throws -> PixelMask {
    let columns = (size.width + tileSize.width - 1) / tileSize.width
    let rows = (size.height + tileSize.height - 1) / tileSize.height
    let tileCount = columns * rows
    let workerCount = max(min(tileCount, ProcessInfo.processInfo.activeProcessorCount - 1), 1)
    let (tiles, delivery) = AsyncThrowingStream.makeStream(of: TileMask.self)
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
      var mask = PixelMask(size: size)
      var received = 0
      for try await tile in tiles {
        mask.insert(tile)
        received += 1
        if received == tileCount { break }
      }
      try Task.checkCancellation()
      return mask
    }
  }

  /// Whether two pixels in the common format are the same: each channel has the same value or
  /// the same bits, so that an unchanged pixel that is not a number stays unchanged, or both are
  /// fully transparent, whatever their colors.
  static func samePixel(_ old: SIMD4<Float>, _ new: SIMD4<Float>) -> Bool {
    if old.w == 0, new.w == 0 { return true }
    return (0..<4).allSatisfy { old[$0] == new[$0] || old[$0].bitPattern == new[$0].bitPattern }
  }

  /// Compares the tiles `tiles`, numbered row by row in a grid `columns` wide, each drawn into
  /// memory of this worker's own, and hands the bits of each to `delivery`.
  private func compareTiles(
    _ tiles: StrideTo<Int>, columns: Int,
    delivering delivery: AsyncThrowingStream<TileMask, any Error>.Continuation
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
        TileMask(old: oldPixels, new: newPixels, columns: tileColumns, rows: tileRows))
      await Task.yield()
    }
  }
}

extension TileMask {
  /// The bits of the pixels in which `old` and `new` of `columns` and `rows`, one row of
  /// `columns` after the other, differ; no words if none does.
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
      columns: cellColumns, rows: cellRows, words: [])
    let bytesPerRow = columns.count * DecodedImage.bytesPerPixel
    let oldPixels = old.assumingMemoryBound(to: SIMD4<Float>.self)
    let newPixels = new.assumingMemoryBound(to: SIMD4<Float>.self)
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
        if words.isEmpty {
          words = Array(repeating: 0, count: cellColumns * cellRows)
        }
        let cell = index / side * cellColumns + (x - columns.lowerBound) / side
        words[cell] |= PixelMask.bit(x: x, y: row)
      }
    }
  }
}

/// `value` rounded up to a multiple of `step`.
private func roundedUp(_ value: Int, to step: Int) -> Int {
  (value + step - 1) / step * step
}
