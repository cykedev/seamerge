public import Foundation
public import MergeModel
import os

/// The folder that keeps the copies of the sides that files with conflict markers hold, which
/// windows merge.
///
/// Each copy lies in a folder of its own, as `<id>/a/<name>`, `<id>/b/<name>` and, if the
/// conflicts have a base section, `<id>/base/<name>`, under the name of the file and in its
/// encoding, byte order mark and line endings. A copy goes with the window that merges it; those
/// that a crash left behind go the next time the app starts.
public struct ConflictCache: Sendable {
  /// The folder that holds a folder for each copy.
  package let folder: URL

  private static let logger = Logger(category: "SessionStorage")

  /// Creates a cache in `folder`.
  public init(folder: URL) {
    self.folder = folder
  }

  /// The cache of the user: `Seamerge/Conflicts` in the caches folder.
  public static var standard: ConflictCache {
    let caches =
      FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return ConflictCache(folder: caches.appending(path: "Seamerge/Conflicts"))
  }

  /// Reads the sides of the file with conflict markers at `file` and keeps a copy of each, away
  /// from the main actor.
  ///
  /// The copies lie where other programs can read them, while the app may read more files than
  /// the program that asked for these. So a file that the helper hands over is read at
  /// `checkedFile`, the place where the helper read it, and only if no link has been put into
  /// that path since. A file that the user chose in the app has no such place and may lie behind
  /// a link.
  ///
  /// - Throws: ``ConflictCacheError/unreadable(_:)`` with why the file gives no sides,
  ///   ``ConflictCacheError/writingFailed(reason:)`` if the copy cannot be written.
  @concurrent
  public func keep(
    sidesOf file: URL, checkedAt checkedFile: URL? = nil
  ) async throws(ConflictCacheError) -> ConflictCopy {
    let sides: ConflictFile
    do {
      sides =
        if let checkedFile {
          try ConflictFile(bytes: Self.linkFreeBytes(of: checkedFile))
        } else {
          try ConflictFile(contentsOf: file)
        }
    } catch {
      throw .unreadable(error)
    }
    let copyFolder = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    do {
      return try ConflictCopy.write(sides, of: file, into: copyFolder)
    } catch {
      ConflictCopy.remove(copyFolder)
      throw error
    }
  }

  /// The bytes of the regular file at `file`, whose path leads through no link.
  private static func linkFreeBytes(of file: URL) throws(ConflictFileError) -> Data {
    let opened: LinkFreeFile
    do {
      opened = try LinkFreeFile(at: file)
    } catch {
      throw .unreadableFile(reason: error.reason)
    }
    do {
      return try opened.contents()
    } catch {
      throw .unreadableFile(reason: error.localizedDescription)
    }
  }

  /// Removes the copies that were made before `date`, as those of windows that a crash left
  /// behind; copies made since stay, as those of a window that opens already.
  @concurrent
  public func removeLeftovers(madeBefore date: Date) async {
    for error in FileManager.default.removeItems(in: folder, madeBefore: date) {
      Self.logger.error(
        "Cannot remove a leftover copy of the sides of a file: \(error, privacy: .public)")
    }
  }
}

/// Why the cache could not keep the sides of a file with conflict markers.
public enum ConflictCacheError: Error, Sendable, Hashable {
  /// The file gives no sides: it cannot be read, has no conflict markers, or its markers are
  /// broken.
  case unreadable(ConflictFileError)

  /// The copy could not be written, for the reason the file system gives.
  case writingFailed(reason: String)
}
