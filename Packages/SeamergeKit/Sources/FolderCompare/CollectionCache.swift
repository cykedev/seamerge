public import Foundation
import GitSupport
import MergeModel
import os

/// The folder that keeps copies of the files of collections while their windows are open.
///
/// Git and Tower delete the temporary files they hand over as soon as the call ends, which for a
/// collection is long before its window closes; so the app copies every side that is not a file
/// of the working tree. Only regular files are copied, up to the size of the largest file a
/// comparison takes, only by a path without a link, and only files without another name; any
/// other side stays where it is. The copies go with the window, and those that a crash left
/// behind go the next time the app starts.
public struct CollectionCache: Sendable {
  /// The folder that holds a folder for each collection.
  public let folder: URL

  /// The largest file that is copied, in bytes: the largest input a comparison takes, as
  /// `MergeModelError.inputTooLarge` says.
  static let largestCopiedFileSize = Int64(Int32.max)

  private static let logger = Logger(category: "FolderCompare")

  /// Creates a cache in `folder`.
  public init(folder: URL) {
    self.folder = folder
  }

  /// The cache of the user: `Seamerge/Collections` in the caches folder.
  public static var standard: CollectionCache {
    let caches =
      FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return CollectionCache(folder: caches.appending(path: "Seamerge/Collections"))
  }

  /// A new, empty folder for the copies of one collection.
  public func makeFolder() -> URL {
    folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
  }

  /// `file` with each side that lies outside `workingTree` and is not missing replaced by a copy
  /// in `collectionFolder`; a file whose later side is the file at another path in the working
  /// tree is the working copy of a file that moved there.
  ///
  /// - Throws: ``CollectionCacheError/notARegularFile(_:)``,
  ///   ``CollectionCacheError/hasOtherNames(_:)`` or ``CollectionCacheError/tooLarge(_:)`` for a
  ///   side that is not to be copied, ``CollectionCacheError/copyFailed(_:)`` if a side cannot be
  ///   copied.
  @concurrent
  public func keep(
    _ file: CollectedFile, in collectionFolder: URL, workingTree: URL
  ) async throws(CollectionCacheError) -> CollectedFile {
    let fileFolder = collectionFolder.appending(
      path: UUID().uuidString, directoryHint: .isDirectory)
    var kept = file.movedInWorkingTree(workingTree)
    kept.old.url = try copy(
      kept.old.url, to: fileFolder.appending(path: "old"), unlessIn: workingTree)
    kept.new.url = try copy(
      kept.new.url, to: fileFolder.appending(path: "new"), unlessIn: workingTree)
    return kept
  }

  /// Removes the copies of one collection.
  public func remove(_ collectionFolder: URL) {
    removeItem(at: collectionFolder)
  }

  /// Removes the copies of every collection, as those of windows that a crash left behind.
  public func removeAll() {
    removeItem(at: folder)
  }

  private func copy(
    _ url: URL, to folder: URL, unlessIn workingTree: URL
  ) throws(CollectionCacheError) -> URL {
    let path = url.standardizedFileURL.resolvingSymlinksInPath().path
    let tree = workingTree.standardizedFileURL.resolvingSymlinksInPath().path
    guard FileOrigin(url: url) != .missing, !path.hasPrefix(tree.hasSuffix("/") ? tree : tree + "/")
    else { return url }
    // Whoever asks for a comparison names its sides, so the cache copies no more than the
    // comparison could read: no pipe it would drain, no device, no link to elsewhere.
    let file: LinkFreeFile
    do {
      file = try LinkFreeFile(at: url)
    } catch {
      switch error {
      case .notARegularFile:
        throw .notARegularFile(url)
      case .failed(let code):
        Self.logger.error("Cannot open \(path): errno \(code)")
        throw .copyFailed(url)
      }
    }
    guard !file.hasOtherNames else { throw .hasOtherNames(url) }
    guard file.size <= Self.largestCopiedFileSize else { throw .tooLarge(url) }
    let copy = folder.appending(path: url.lastPathComponent)
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      if !file.clone(to: copy) {
        try file.copy(to: copy)
      }
    } catch {
      Self.logger.error("Cannot keep a copy of \(path): \(error, privacy: .public)")
      throw .copyFailed(url)
    }
    return copy
  }

  private func removeItem(at url: URL) {
    guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return }
    do {
      try FileManager.default.removeItem(at: url)
    } catch {
      Self.logger.error("Cannot remove the copies in \(url.path): \(error, privacy: .public)")
    }
  }
}
