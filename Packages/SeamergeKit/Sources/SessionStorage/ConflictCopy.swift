public import Foundation
public import MergeModel
import os

/// The sides of a file with conflict markers that a window merges, kept as files, each in a
/// folder of its own.
///
/// The window saves its result into the file the markers came from, never into the copies,
/// which go with the window.
public struct ConflictCopy: Sendable, Hashable {
  /// The folder that holds the copy.
  package let folder: URL

  /// The file with the conflict markers, which the result is saved into.
  public let file: URL

  /// The copy of the other side, `REMOTE` in Git's terms.
  public let a: URL

  /// The copy of the base, or `nil` if the conflicts have no base section.
  public let base: URL?

  /// The copy of the own side, `LOCAL` in Git's terms.
  public let b: URL

  /// The number of conflicts the file held.
  public let conflictCount: Int

  private static let logger = Logger(category: "SessionStorage")

  /// Whether the file at `url` is a side of the copy.
  public func holds(_ url: URL) -> Bool {
    let folder = folder.standardizedFileURL.pathComponents
    let components = url.standardizedFileURL.pathComponents
    return components.count > folder.count && components.starts(with: folder)
  }

  /// Where the copy keeps `sides` once ``replacingSides(with:)`` has written them: the same
  /// places as now, and a place for a base that the copy has no file of yet.
  public func places(of sides: ConflictFile) -> ConflictCopy {
    ConflictCopy(
      folder: folder, file: file, a: a,
      base: sides.base.map { _ in Self.place("base", of: file, in: folder) },
      b: b, conflictCount: sides.conflictCount)
  }

  /// The place of the copy of `side`, a folder name, of `file` in `folder`.
  private static func place(_ side: String, of file: URL, in folder: URL) -> URL {
    folder.appending(path: side, directoryHint: .isDirectory)
      .appending(path: file.lastPathComponent, directoryHint: .notDirectory)
  }

  /// Puts `sides`, which the file holds now, in place of the sides that the copy keeps, at the
  /// same places, away from the main actor, and returns the copy that holds them; a base that the
  /// file no longer has goes, one that it has now comes.
  ///
  /// - Throws: ``ConflictCacheError/writingFailed(reason:)`` if the copy cannot be written; the
  ///   sides it holds are then undefined, and the copy still goes with its window.
  @concurrent
  public func replacingSides(with sides: ConflictFile) async throws(ConflictCacheError)
    -> ConflictCopy
  {
    if sides.base == nil, let base {
      Self.remove(base.deletingLastPathComponent())
    }
    return try Self.write(sides, of: file, into: folder)
  }

  /// Writes each of `sides` of `file` into a folder of its own in `folder`, under the name of the
  /// file, and returns the copy that holds them.
  static func write(
    _ sides: ConflictFile, of file: URL, into folder: URL
  ) throws(ConflictCacheError) -> ConflictCopy {
    do {
      let write = { (bytes: Data, side: String) throws -> URL in
        let url = place(side, of: file, in: folder)
        try FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url)
        return url
      }
      return ConflictCopy(
        folder: folder, file: file, a: try write(sides.a, "a"),
        base: try sides.base.map { try write($0, "base") }, b: try write(sides.b, "b"),
        conflictCount: sides.conflictCount)
    } catch {
      logger.error("Cannot keep the sides of a file: \(error, privacy: .public)")
      throw .writingFailed(reason: error.localizedDescription)
    }
  }

  /// Removes the copy with its folder, as the window that merges it does when it closes; for a
  /// copy that no window takes.
  public func remove() {
    Self.remove(folder)
  }

  /// Removes the folder of a copy, if it is there.
  static func remove(_ folder: URL) {
    guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { return }
    do {
      try FileManager.default.removeItem(at: folder)
    } catch {
      logger.error("Cannot remove the copy of the sides of a file: \(error, privacy: .public)")
    }
  }
}
