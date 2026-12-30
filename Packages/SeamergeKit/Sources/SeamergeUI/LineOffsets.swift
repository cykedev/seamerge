import ByteCompare
import MergeModel
import TextBasics

/// Where the lines of the two files of a comparison of text begin in their bytes, which leads from
/// a change of the lines to one of the bytes and back.
///
/// The window holds text as UTF-8, while a file may be in another encoding and begin with a byte
/// order mark; the offsets count both.
struct LineOffsets: Sendable {
  /// The offset of each line, and where the last one ends, by side.
  private let starts: [Side: LineStarts]

  /// Finds the lines of `session`, a comparison of text, in the bytes of its files, away from the
  /// main actor, since it reads both files as a whole.
  @concurrent
  init(_ session: Session) async {
    starts = Dictionary(
      uniqueKeysWithValues: Side.allCases.map { side in
        (side, Self.starts(of: session.inputs[side], in: session.options.mode))
      })
  }

  /// The place where `block` begins in both files.
  func place(of block: Block) -> BytePlace {
    BytePlace(
      old: offset(ofLine: block.a.lowerBound, in: .a),
      new: offset(ofLine: block.b.lowerBound, in: .b))
  }

  /// The line of the file of `side` that holds the byte at `offset`.
  func line(at offset: Int, in side: Side) -> Int {
    starts[side]?.line(containing: offset) ?? 0
  }

  private func offset(ofLine line: Int, in side: Side) -> Int {
    guard let starts = starts[side] else { return 0 }
    return starts[min(line, starts.lineCount)]
  }

  private static func starts(of file: SourceFile, in mode: ComparisonMode) -> LineStarts {
    guard let text = file.text, let encoding = file.encoding else { return LineStarts([0]) }
    // As the comparison ends lines: the exact mode at a lone CR only where every line ends in one.
    let rule = LineBreakRule.lineEndings(
      breaksAtLoneCR: mode != .exact || file.lineEndingStyle == .uniform(.cr))
    var offset = file.hasByteOrderMark ? encoding.byteOrderMarkLength : 0
    var starts = [offset]
    let utf8 = Array(text.utf8)
    var index = 0
    for lineBreak in rule.lineBreaks(in: utf8) {
      while index < lineBreak.range.upperBound {
        offset += encoding.byteCount(ofUTF8Byte: utf8[index])
        index += 1
      }
      starts.append(offset)
    }
    if index < utf8.count {
      offset += utf8[index...].reduce(0) { $0 + encoding.byteCount(ofUTF8Byte: $1) }
      starts.append(offset)
    }
    return LineStarts(starts)
  }
}

extension FileEncoding {
  /// How many bytes the byte order mark of the encoding has, 0 for an encoding without one.
  fileprivate var byteOrderMarkLength: Int {
    switch self {
    case .utf8: 3
    case .utf16LittleEndian, .utf16BigEndian: 2
    case .utf32LittleEndian, .utf32BigEndian: 4
    case .windows1252, .isoLatin1, .macRoman: 0
    }
  }

  /// How many bytes the character that `byte` begins in UTF-8 takes in the encoding, and none for
  /// a byte that goes on with a character; in UTF-8 itself, every byte is one.
  fileprivate func byteCount(ofUTF8Byte byte: UInt8) -> Int {
    guard self != .utf8 else { return 1 }
    guard !UTF8.isContinuation(byte) else { return 0 }
    switch self {
    // A character that takes four bytes in UTF-8 takes a surrogate pair in UTF-16.
    case .utf16LittleEndian, .utf16BigEndian: return byte >= 0xF0 ? 4 : 2
    case .utf32LittleEndian, .utf32BigEndian: return 4
    case .utf8, .windows1252, .isoLatin1, .macRoman: return 1
    }
  }
}
