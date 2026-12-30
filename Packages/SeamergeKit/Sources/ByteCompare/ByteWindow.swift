/// A stretch of a source in memory, which moves to wherever bytes are asked for.
///
/// Two places that are read in turn take a window each, so that neither moves the other's away.
package final class ByteWindow {
  /// The most bytes asked for at once.
  static let capacity = 256 << 10

  /// How close to the window bytes lie that move it on rather than anew.
  private static let nearDistance = 4 << 10

  private let source: ByteSource
  private let didRead: (Int) -> Void
  private let buffer = UnsafeMutableRawBufferPointer.allocate(
    byteCount: ByteWindow.capacity, alignment: MemoryLayout<UInt64>.alignment)

  /// The offsets of the bytes in the buffer.
  private var loaded = 0..<0

  /// A window on the bytes of `source`, of which it reads none yet.
  package convenience init(_ source: ByteSource) {
    self.init(source, didRead: { _ in })
  }

  /// A window on the bytes of `source` that tells `didRead` how many bytes it read each time it
  /// moves.
  init(_ source: ByteSource, didRead: @escaping (Int) -> Void) {
    self.source = source
    self.didRead = didRead
  }

  deinit {
    buffer.deallocate()
  }

  /// The byte at `offset`, which the source must have, as it was when the source was made.
  ///
  /// - Throws: ``ByteCompareError/changedWhileReading`` if it has to be read anew and the file was
  ///   written to since, whichever bytes changed.
  package func byte(at offset: Int) throws(ByteCompareError) -> UInt8 {
    if !loaded.contains(offset) {
      try load(offset..<offset + 1)
      do throws(ByteCompareError) {
        try source.checkUnchanged()
      } catch {
        loaded = 0..<0
        throw error
      }
    }
    return buffer[offset - loaded.lowerBound]
  }

  /// The bytes at `range`, at most ``capacity`` of them, which stay valid until the next call.
  func bytes(at range: Range<Int>) throws(ByteCompareError) -> UnsafeRawBufferPointer {
    if range.lowerBound < loaded.lowerBound || range.upperBound > loaded.upperBound {
      try load(range)
    }
    let start = range.lowerBound - loaded.lowerBound
    return UnsafeRawBufferPointer(rebasing: buffer[start..<start + range.count])
  }

  /// The bytes from `start` on as far as the window reaches, at least `minimum` of them and none
  /// from `limit` on, which stay valid until the next call.
  func bytes(
    from start: Int, atLeast minimum: Int, upTo limit: Int
  ) throws(ByteCompareError) -> UnsafeRawBufferPointer {
    let isLoaded = start >= loaded.lowerBound && start + minimum <= loaded.upperBound
    let end = isLoaded ? loaded.upperBound : start + Self.capacity
    return try bytes(at: start..<min(end, limit))
  }

  /// Moves the window over `range`.
  ///
  /// Near the bytes read last, the next ones are likely wanted too, whichever way the reading
  /// goes, so the window fills to both sides; elsewhere it reads little more than asked for.
  private func load(_ range: Range<Int>) throws(ByteCompareError) {
    let isNear =
      range.lowerBound <= loaded.upperBound + Self.nearDistance
      && range.upperBound >= loaded.lowerBound - Self.nearDistance
    let margin = isNear ? min(Self.capacity / 4, Self.capacity - range.count) : 0
    let start = max(0, range.lowerBound - margin)
    let wanted = isNear ? Self.capacity : max(range.count, Self.nearDistance)
    let count = min(wanted, source.count - start)
    // A read that fails leaves other bytes in the buffer than before.
    loaded = 0..<0
    try source.read(into: UnsafeMutableRawBufferPointer(rebasing: buffer[..<count]), from: start)
    loaded = start..<start + count
    didRead(count)
  }
}
