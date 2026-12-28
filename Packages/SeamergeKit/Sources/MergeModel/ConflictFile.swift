public import Foundation
public import TextBasics
import TextIO

/// The sides of a merge that a file with conflict markers holds, as Git writes it when it cannot
/// merge.
///
/// The file is all there is to go by: A is the text outside the conflicts together with the
/// lines of each conflict after `=======`, B the text outside together with the lines after
/// `<<<<<<<`, and the base the text outside together with the lines after `|||||||`, if every
/// conflict has a base section. Each side keeps the encoding, the byte order mark and the line
/// endings of the file; the line breaks of the markers are dropped. Reading the same file gives
/// the same bytes of each side every time.
public struct ConflictFile: Sendable {
  /// The bytes of the file that the sides were read from, which tell whether it changed since.
  public let bytes: Data

  /// The other side, which Git calls `REMOTE`: the lines after `=======`.
  public let a: Data

  /// The base: the lines after `|||||||`, or `nil` if the conflicts have no base section.
  public let base: Data?

  /// The own side, which Git calls `LOCAL`: the lines after `<<<<<<<`.
  public let b: Data

  /// The number of conflicts in the file.
  public let conflictCount: Int

  /// Reads the sides of the file with the bytes `bytes`, in one pass.
  ///
  /// The encoding is recognized as for any file that a session compares.
  ///
  /// - Throws: ``ConflictFileError/noConflictMarkers`` for a file without conflicts, binary
  ///   files included; ``ConflictFileError/malformedMarkers(_:)`` with the line and the problem
  ///   if the markers do not set apart whole conflicts.
  public init(bytes: Data) throws(ConflictFileError) {
    self.bytes = bytes
    guard case .text(let text) = LoadedFile(bytes: bytes).content else { throw .noConflictMarkers }
    let read = text.utf8.withUnsafeBytes { raw -> Result<Sides, ConflictFileError> in
      let utf8 = raw.bindMemory(to: UInt8.self)
      do throws(ConflictMarkupError) {
        let markup = try ConflictMarkup(utf8: utf8)
        guard !markup.conflicts.isEmpty else { return .failure(.noConflictMarkers) }
        return .success(Sides(of: markup, in: utf8))
      } catch {
        return .failure(.malformedMarkers(error))
      }
    }
    let sides = try read.get()
    let encode = { (utf8: [UInt8]) in
      Self.encode(utf8, as: text.encoding, withByteOrderMark: text.hasByteOrderMark)
    }
    a = encode(sides.a)
    base = sides.base.map(encode)
    b = encode(sides.b)
    conflictCount = sides.conflictCount
  }

  /// Reads the sides of the file at `url`.
  ///
  /// The file is read rather than mapped into memory, so that ``bytes`` stay what they were when
  /// another program writes into the file.
  ///
  /// Reading takes time in proportion to the size of the file, so it is best done off the main
  /// thread.
  ///
  /// - Throws: ``ConflictFileError/unreadableFile(reason:)`` if the file cannot be read, else as
  ///   ``init(bytes:)``.
  public init(contentsOf url: URL) throws(ConflictFileError) {
    let bytes: Data
    do {
      bytes = try Data(contentsOf: url)
    } catch {
      throw .unreadableFile(reason: error.localizedDescription)
    }
    try self.init(bytes: bytes)
  }

  /// Reads the sides of the file at `file`, away from the main actor and into memory alone.
  ///
  /// The app may read more files than the program that asks it to open one, so no side is
  /// written to where that program could read it. A file that the helper hands over is read at
  /// `checkedFile`, the place where the helper read it, and only if no link has been put into
  /// that path since: once the user decides something, the work kept for the merge holds its
  /// text. A file that the user chose in the app has no such place and may lie behind a link.
  ///
  /// - Throws: ``ConflictFileError`` with why the file gives no sides.
  @concurrent
  public static func read(
    _ file: URL, checkedAt checkedFile: URL? = nil
  ) async throws(ConflictFileError) -> ConflictFile {
    guard let checkedFile else { return try ConflictFile(contentsOf: file) }
    let bytes: Data
    do {
      bytes = try LinkFreeFile(at: checkedFile).contents()
    } catch let error as LinkFreeFile.OpeningError {
      throw .unreadableFile(reason: error.reason)
    } catch {
      throw .unreadableFile(reason: error.localizedDescription)
    }
    return try ConflictFile(bytes: bytes)
  }

  /// The bytes of `utf8`, text decoded from a file in `encoding`, written in that encoding.
  private static func encode(
    _ utf8: [UInt8], as encoding: TextEncoding, withByteOrderMark: Bool
  ) -> Data {
    guard encoding != .utf8 || withByteOrderMark else { return Data(utf8) }
    do {
      return try encoding.encode(utf8: utf8, withByteOrderMark: withByteOrderMark)
    } catch {
      // The sides are whole lines of text decoded from the encoding, and an encoding writes
      // every character it decodes.
      preconditionFailure("Text decoded from \(encoding) can be written in it: \(error)")
    }
  }
}

/// Why a file does not give the sides of a merge.
public enum ConflictFileError: Error, Sendable, Hashable {
  /// The file cannot be read, for the reason the file system gives.
  case unreadableFile(reason: String)

  /// The file holds no conflict, or is not text.
  case noConflictMarkers

  /// The markers do not set apart whole conflicts.
  case malformedMarkers(ConflictMarkupError)
}

/// The UTF-8 text of each side, put together from the text outside the conflicts and the lines of
/// each side within them.
private struct Sides {
  var a: [UInt8] = []
  var base: [UInt8]?
  var b: [UInt8] = []
  let conflictCount: Int

  init(of markup: ConflictMarkup, in utf8: UnsafeBufferPointer<UInt8>) {
    conflictCount = markup.conflicts.count
    if markup.hasBase {
      base = []
    }
    var outsideStart = 0
    for conflict in markup.conflicts {
      let outside = utf8[outsideStart..<conflict.range.lowerBound]
      a.append(contentsOf: outside)
      a.append(contentsOf: utf8[conflict.remote])
      b.append(contentsOf: outside)
      b.append(contentsOf: utf8[conflict.local])
      if let lines = conflict.base {
        base?.append(contentsOf: outside)
        base?.append(contentsOf: utf8[lines])
      }
      outsideStart = conflict.range.upperBound
    }
    let rest = utf8[outsideStart...]
    a.append(contentsOf: rest)
    b.append(contentsOf: rest)
    base?.append(contentsOf: rest)
  }
}
