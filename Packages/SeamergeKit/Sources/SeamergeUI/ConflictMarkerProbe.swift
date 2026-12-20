import Darwin
import Foundation
import TextBasics

/// Tells whether a file holds a whole conflict, reading as little of it as it can.
///
/// The marker that opens a conflict is a run of `<` at the start of a line, and every encoding a
/// file is read in writes it as the same bytes wherever it stands: UTF-8 and the single-byte
/// encodings as ASCII, UTF-16 and UTF-32 as units of the order their byte order mark gives. So
/// the probe first searches the bytes, a piece at a time, for seven `<` at the start of a line;
/// a file without them holds no conflict, whatever else it holds. Only from the first such line
/// on does it decode the text, in growing stretches that end at a line break, and ask
/// `ConflictMarkup` whether a whole conflict follows. That is the one rule of a marker line; the
/// search before it only skips lines that cannot open a conflict, since no line before the first
/// opening marker changes what that rule reads.
///
/// A file without a byte order mark of UTF-16 or UTF-32 and with a NUL byte in its first 8 KiB is
/// binary, as a comparison takes it, and holds no conflict.
struct ConflictMarkerProbe {
  /// The bytes read at a time while searching.
  let pieceSize: Int

  /// The bytes decoded at first from the line that opens a conflict; the stretch doubles until
  /// the conflict closes, the file ends or ``longestStretch`` is reached.
  let firstStretch: Int

  /// The longest stretch decoded to find the end of the first conflict; a conflict longer than
  /// that counts as none, which leaves the file to the way any file goes.
  static let longestStretch = 64 << 20

  /// The bytes at the start of a file that tell a binary file by a NUL byte.
  private static let binaryPrefix = 8 << 10

  /// Creates a probe that reads `pieceSize` bytes at a time and decodes at first `firstStretch`
  /// bytes from the line that opens a conflict.
  init(pieceSize: Int = 1 << 20, firstStretch: Int = 64 << 10) {
    precondition(pieceSize > 0 && firstStretch > 0, "A probe reads at least a byte at a time")
    self.pieceSize = pieceSize
    self.firstStretch = firstStretch
  }

  /// Whether the file at `url` holds a whole conflict; a look that goes on while `isOver` says
  /// it is over ends with `false`.
  ///
  /// `isOver` is asked only once the first piece is searched and the first stretch decoded, so
  /// that a file of up to that size is always looked at whole, however late the look begins.
  ///
  /// - Throws: The error of the file system if the file cannot be read.
  func holdsConflict(in url: URL, endingWhen isOver: () -> Bool) throws -> Bool {
    let file = try FileHandle(forReadingFrom: url)
    defer {
      do {
        try file.close()
      } catch {
        // Only read from; there is nothing to lose.
      }
    }
    let prefix = try file.read(upToCount: Self.binaryPrefix) ?? Data()
    guard let layout = Layout(prefix: prefix) else { return false }
    guard let start = try firstOpeningLine(in: file, layout: layout, endingWhen: isOver) else {
      return false
    }
    return try conflictFollows(start, in: file, layout: layout, endingWhen: isOver)
  }

  /// The offset of the first line that starts with seven `<`, or `nil` if there is none or the
  /// look ends first.
  private func firstOpeningLine(
    in file: FileHandle, layout: Layout, endingWhen isOver: () -> Bool
  ) throws -> UInt64? {
    let marker = layout.encode(Array("<<<<<<<".utf8))
    let unit = layout.unitSize
    // The bytes kept from the piece before, so that a marker that the end of a piece cuts is
    // found whole, with the unit before it.
    let kept = marker.count + unit
    try file.seek(toOffset: UInt64(layout.start))
    var buffer = Data()
    var bufferStart = UInt64(layout.start)
    var isFirst = true
    while isFirst || !isOver() {
      isFirst = false
      // Each piece goes before the next is read, also where no pool of the caller drains it.
      let found = try autoreleasepool { () throws -> UInt64?? in
        guard let piece = try file.read(upToCount: pieceSize), !piece.isEmpty else {
          return .some(nil)
        }
        // A marker that lay whole in the bytes before was looked at already.
        let searchFrom = max(buffer.count - marker.count + 1, 0)
        buffer.append(piece)
        for index in Self.starts(of: marker, in: buffer, from: searchFrom) {
          let offset = bufferStart + UInt64(index)
          guard (offset - UInt64(layout.start)) % UInt64(unit) == 0 else { continue }
          if offset == UInt64(layout.start) || layout.isLineBreak(buffer, unitAt: index - unit) {
            return .some(offset)
          }
        }
        let dropped = max(buffer.count - kept, 0)
        buffer = Data(buffer.suffix(kept))
        bufferStart += UInt64(dropped)
        return nil
      }
      if let found {
        return found
      }
    }
    return nil
  }

  /// Whether a whole conflict follows the line at `start`, decoded in growing stretches that end
  /// at a line break.
  private func conflictFollows(
    _ start: UInt64, in file: FileHandle, layout: Layout, endingWhen isOver: () -> Bool
  ) throws -> Bool {
    var length = firstStretch
    while length == firstStretch || !isOver() {
      let (holds, reachesEnd) = try autoreleasepool {
        try file.seek(toOffset: start)
        let bytes = try file.read(upToCount: length) ?? Data()
        let reachesEnd = bytes.count < length
        let stretch = reachesEnd ? bytes : layout.upToLastLineBreak(bytes)
        let holds = layout.decode(stretch).map { ConflictMarkup.firstConflictLabels(in: $0) != nil }
        return (holds ?? false, reachesEnd)
      }
      if holds {
        return true
      }
      guard !reachesEnd, length < Self.longestStretch else { return false }
      length = min(length * 2, Self.longestStretch)
    }
    return false
  }

  /// The start of every occurrence of `pattern` in `bytes` at or after `from`.
  private static func starts(of pattern: Data, in bytes: Data, from: Int) -> [Int] {
    bytes.withUnsafeBytes { raw in
      pattern.withUnsafeBytes { needle in
        guard let base = raw.baseAddress, let needleBase = needle.baseAddress else { return [] }
        var found: [Int] = []
        var index = from
        while index + needle.count <= raw.count,
          let hit = memmem(base + index, raw.count - index, needleBase, needle.count)
        {
          let position = base.distance(to: UnsafeRawPointer(hit))
          found.append(position)
          index = position + 1
        }
        return found
      }
    }
  }
}

/// How the text of a file lies in its bytes: where it starts after a byte order mark, the size
/// of its units and their order.
private struct Layout {
  let start: Int
  let unitSize: Int
  let isBigEndian: Bool

  /// The layout that the first bytes of a file tell, or `nil` for a binary file.
  init?(prefix: Data) {
    let marks: [([UInt8], Int, Bool)] = [
      ([0xFF, 0xFE, 0x00, 0x00], 4, false), ([0x00, 0x00, 0xFE, 0xFF], 4, true),
      ([0xFF, 0xFE], 2, false), ([0xFE, 0xFF], 2, true), ([0xEF, 0xBB, 0xBF], 1, false),
    ]
    if let (mark, unitSize, isBigEndian) = marks.first(where: { prefix.starts(with: $0.0) }) {
      start = mark.count
      self.unitSize = unitSize
      self.isBigEndian = isBigEndian
      return
    }
    guard !prefix.contains(0) else { return nil }
    start = 0
    unitSize = 1
    isBigEndian = false
  }

  /// The units of the ASCII characters `ascii`.
  func encode(_ ascii: [UInt8]) -> Data {
    var data = Data()
    for byte in ascii {
      var unit = [UInt8](repeating: 0, count: unitSize)
      unit[isBigEndian ? unitSize - 1 : 0] = byte
      data.append(contentsOf: unit)
    }
    return data
  }

  /// Whether the unit at `index` of `bytes` is a line feed or a carriage return.
  func isLineBreak(_ bytes: Data, unitAt index: Int) -> Bool {
    guard index >= 0, index + unitSize <= bytes.count else { return false }
    let first = bytes.index(bytes.startIndex, offsetBy: index)
    let unit = bytes[first..<bytes.index(first, offsetBy: unitSize)]
    return unit == encode([0x0A]) || unit == encode([0x0D])
  }

  /// `bytes` up to and with their last line break, or all of them if they have none.
  func upToLastLineBreak(_ bytes: Data) -> Data {
    var index = bytes.count - bytes.count % unitSize - unitSize
    while index >= 0 {
      if isLineBreak(bytes, unitAt: index) {
        return bytes.prefix(index + unitSize)
      }
      index -= unitSize
    }
    return bytes
  }

  /// The text of `bytes`; ASCII stays ASCII in every single-byte encoding, so the bytes of one
  /// are read as UTF-8, with what is not valid there replaced.
  func decode(_ bytes: Data) -> String? {
    switch (unitSize, isBigEndian) {
    case (1, _): String(decoding: bytes, as: UTF8.self)
    case (2, false): String(data: bytes, encoding: .utf16LittleEndian)
    case (2, true): String(data: bytes, encoding: .utf16BigEndian)
    case (_, false): String(data: bytes, encoding: .utf32LittleEndian)
    case (_, true): String(data: bytes, encoding: .utf32BigEndian)
    }
  }
}
