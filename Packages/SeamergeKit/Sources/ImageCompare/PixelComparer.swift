import Foundation

/// Finds the cells in which two decoded images of the same size differ, drawing both in tiles
/// into the common format of ``DecodedImage``.
///
/// A tile takes at most ``tileByteCount`` bytes per image, however wide the image is, so the
/// memory beyond the decoded images stays small. Tiles are compared on all cores but one, so
/// that other work of the app finds a thread, and each worker lets other tasks run between its
/// tiles.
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

  /// The cells of the grid of ``ChangedAreas/cellSize`` in which a pixel differs.
  ///
  /// Two pixels are the same if ``samePixel(_:_:)`` says so.
  ///
  /// - Throws: ``ImageCompareError/undrawableImage`` if a tile cannot be drawn, or
  ///   `CancellationError` if the task is cancelled.
  func changedCells() async throws -> ChangedCells {
    let columns = (size.width + tileSize.width - 1) / tileSize.width
    let rows = (size.height + tileSize.height - 1) / tileSize.height
    let tileCount = columns * rows
    let workerCount = max(min(tileCount, ProcessInfo.processInfo.activeProcessorCount - 1), 1)
    return try await withThrowingTaskGroup(of: ChangedCells.self) { group in
      for worker in 0..<workerCount {
        group.addTask {
          try await changedCells(
            inTiles: stride(from: worker, to: tileCount, by: workerCount), columns: columns)
        }
      }
      var cells = emptyCells()
      for try await part in group {
        cells.formUnion(part)
      }
      return cells
    }
  }

  /// Whether two pixels in the common format are the same: each channel has the same value or
  /// the same bits, so that an unchanged pixel that is not a number stays unchanged, or both are
  /// fully transparent, whatever their colors.
  static func samePixel(_ old: SIMD4<Float>, _ new: SIMD4<Float>) -> Bool {
    if old.w == 0, new.w == 0 { return true }
    return (0..<4).allSatisfy { old[$0] == new[$0] || old[$0].bitPattern == new[$0].bitPattern }
  }

  /// The changed cells in the tiles `tiles`, numbered row by row in a grid `columns` wide, each
  /// drawn into memory of this worker's own.
  private func changedCells(inTiles tiles: StrideTo<Int>, columns: Int) async throws
    -> ChangedCells
  {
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

    var cells = emptyCells()
    for tile in tiles {
      try Task.checkCancellation()
      let firstColumn = tile % columns * tileSize.width
      let firstRow = tile / columns * tileSize.height
      let tileColumns = firstColumn..<min(firstColumn + tileSize.width, size.width)
      let tileRows = firstRow..<min(firstRow + tileSize.height, size.height)
      try old.draw(columns: tileColumns, rows: tileRows, into: oldPixels, scratch: scratch)
      try new.draw(columns: tileColumns, rows: tileRows, into: newPixels, scratch: scratch)
      cells.insertChanges(
        old: oldPixels, new: newPixels, columns: tileColumns, rows: tileRows)
      await Task.yield()
    }
    return cells
  }

  /// A grid of cells over the images with none changed.
  private func emptyCells() -> ChangedCells {
    let cellSize = ChangedAreas.cellSize
    return ChangedCells(
      columns: roundedUp(size.width, to: cellSize) / cellSize,
      rows: roundedUp(size.height, to: cellSize) / cellSize)
  }
}

extension ChangedCells {
  /// Marks the cells in which the pixels `old` and `new` of `columns` and `rows`, one row of
  /// `columns` after the other, differ.
  fileprivate mutating func insertChanges(
    old: UnsafeMutableRawPointer,
    new: UnsafeMutableRawPointer,
    columns: Range<Int>,
    rows: Range<Int>
  ) {
    let cellSize = ChangedAreas.cellSize
    let bytesPerRow = columns.count * DecodedImage.bytesPerPixel
    let oldPixels = old.assumingMemoryBound(to: SIMD4<Float>.self)
    let newPixels = new.assumingMemoryBound(to: SIMD4<Float>.self)
    for (index, row) in rows.enumerated() {
      let offset = index * columns.count
      let byteOffset = offset * DecodedImage.bytesPerPixel
      guard memcmp(old + byteOffset, new + byteOffset, bytesPerRow) != 0 else { continue }
      for x in columns where !contains(column: x / cellSize, row: row / cellSize) {
        let pixel = offset + x - columns.lowerBound
        if !PixelComparer.samePixel(oldPixels[pixel], newPixels[pixel]) {
          insert(column: x / cellSize, row: row / cellSize)
        }
      }
    }
  }
}

/// `value` rounded up to a multiple of `step`.
private func roundedUp(_ value: Int, to step: Int) -> Int {
  (value + step - 1) / step * step
}
