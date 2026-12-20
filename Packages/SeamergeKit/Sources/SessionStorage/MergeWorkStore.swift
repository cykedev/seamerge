public import Foundation
import MergeModel
import os

/// The folder that keeps the work of unfinished merges, one file for each merge, named by its
/// key, so that a merge opened again finds its work.
///
/// Work lasts 30 days after its file was last written, and the folder keeps at most the 100
/// newest; the store removes the rest after each write and whenever asked, the oldest first. A
/// file named `<key>.json` holds work of format version 1, or of version 2 where the work takes
/// some lines of a version, which only version 2 holds. Earlier versions of the app pass over a
/// file of version 2 and leave it, until they keep work of the same merge themselves, which
/// replaces it. The store never touches a file of another name: other files stay where they are
/// and do not count. Every file operation runs on the store's own executor, off the main actor
/// and one after another.
public actor MergeWorkStore {
  /// How long work is kept after its file was last written.
  static let lifetime: TimeInterval = 30 * 24 * 60 * 60

  /// How many merges the folder keeps work for.
  static let capacity = 100

  /// The largest file of work the store reads, in bytes: 4 GiB, twice the largest input a
  /// comparison takes.
  ///
  /// Work holds the text of a result, which is about as long as the inputs it
  /// is made of, and JSON writes it with an escape before each quote and backslash; a larger file
  /// holds no work that the app wrote, and reading it would only fill the memory.
  static let largestFileSize = 4 << 30

  /// The folder that holds a file for each merge.
  let folder: URL

  /// The current time, by which the age of work counts.
  private let now: @Sendable () -> Date

  private static let logger = Logger(category: "SessionStorage")

  /// Creates a store in `folder`, which it creates when it first writes.
  ///
  /// - Parameter now: The clock by which the age of work counts.
  public init(folder: URL, now: @escaping @Sendable () -> Date = { Date() }) {
    self.folder = folder
    self.now = now
  }

  /// The folder of the user: `Seamerge/Merges` in Application Support, because the work belongs
  /// to the user and the system may empty the caches.
  public static var standardFolder: URL {
    URL.applicationSupportDirectory.appending(path: "Seamerge/Merges", directoryHint: .isDirectory)
  }

  /// Writes `work` in place of any earlier work of its merge, then removes expired work.
  ///
  /// The file is replaced atomically, so that a failure or a crash leaves the earlier work as it
  /// was.
  ///
  /// - Throws: ``MergeWorkStoreError/writingFailed(reason:)`` if the file cannot be written.
  func write(_ work: MergeWork) throws(MergeWorkStoreError) {
    do {
      let encoder = JSONEncoder()
      // Versions 1.0.x date a file by the fields before its segments, which sorted keys put
      // first, so that they keep reading and removing the work that this version writes.
      encoder.outputFormatting = .sortedKeys
      let data = try encoder.encode(work)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try data.write(to: fileURL(for: work.key), options: .atomic)
    } catch {
      Self.logger.error("Cannot keep the work of a merge: \(error, privacy: .public)")
      throw .writingFailed(reason: error.localizedDescription)
    }
    removeExpired()
  }

  /// The work of the merge with `key`, or `nil` if there is none.
  ///
  /// - Throws: ``MergeWorkStoreError/unknownFormatVersion(_:)`` for work that another version of
  ///   the app wrote, or ``MergeWorkStoreError/unreadable(reason:)`` for a file that holds no work
  ///   of this merge or is larger than ``largestFileSize``; the file stays either way.
  func read(_ key: MergeKey) throws(MergeWorkStoreError) -> MergeWork? {
    let url = fileURL(for: key)
    let data: Data
    do {
      let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
      guard size <= Self.largestFileSize else {
        throw MergeWorkStoreError.unreadable(
          reason: "The file is larger than \(Self.largestFileSize >> 30) GB.")
      }
      data = try Data(contentsOf: url)
    } catch let error as MergeWorkStoreError {
      throw error
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
      return nil
    } catch {
      throw .unreadable(reason: error.localizedDescription)
    }
    let work: MergeWork
    do {
      work = try JSONDecoder().decode(MergeWork.self, from: data)
    } catch {
      throw Self.versionError(in: data, decodingFailedWith: error)
    }
    guard work.key == key else { throw .unreadable(reason: "The file holds another merge.") }
    return work
  }

  /// Removes the work of the merge with `key`, if there is any.
  ///
  /// - Throws: ``MergeWorkStoreError/removingFailed(reason:)`` if the file stays.
  func remove(_ key: MergeKey) throws(MergeWorkStoreError) {
    do {
      try FileManager.default.removeItem(at: fileURL(for: key))
    } catch let error as CocoaError where error.code == .fileNoSuchFile {
      return
    } catch {
      Self.logger.error("Cannot remove the work of a merge: \(error, privacy: .public)")
      throw .removingFailed(reason: error.localizedDescription)
    }
  }

  /// Removes work whose file was last written longer than ``lifetime`` ago, and all but the
  /// ``capacity`` newest, the oldest first.
  ///
  /// Only files named like the work of a merge count; every other file stays.
  public func removeExpired() {
    let urls: [URL]
    do {
      urls = try FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
        options: .skipsHiddenFiles)
    } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
      return
    } catch {
      Self.logger.error("Cannot list the work of merges: \(error, privacy: .public)")
      return
    }

    var files: [(url: URL, writtenAt: Date)] = []
    for url in urls where Self.isNamedLikeWork(url) {
      do {
        guard
          let writtenAt = try url.resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate
        else { continue }
        files.append((url, writtenAt))
      } catch {
        Self.logger.error("Cannot date a file of work: \(error, privacy: .public)")
      }
    }
    files.sort { $0.writtenAt > $1.writtenAt }

    let oldest = now().addingTimeInterval(-Self.lifetime)
    for (index, file) in files.enumerated()
    where index >= Self.capacity || file.writtenAt < oldest {
      do {
        try FileManager.default.removeItem(at: file.url)
      } catch {
        Self.logger.error("Cannot remove expired work: \(error, privacy: .public)")
      }
    }
  }

  /// The file of the work of the merge with `key`.
  private func fileURL(for key: MergeKey) -> URL {
    folder.appending(path: "\(key.rawValue).json", directoryHint: .notDirectory)
  }

  /// Whether the file at `url` is named like the work of a merge.
  private static func isNamedLikeWork(_ url: URL) -> Bool {
    url.pathExtension == "json"
      && MergeKey(rawValue: url.deletingPathExtension().lastPathComponent) != nil
  }

  /// The error for a file that holds no work this version can read, which decoding it failed
  /// with: the format version it names, if that is another one, or that it is unreadable.
  private static func versionError(
    in data: Data, decodingFailedWith error: any Error
  ) -> MergeWorkStoreError {
    do {
      let version = try JSONDecoder().decode(FormatVersion.self, from: data).formatVersion
      return MergeWork.readableFormatVersions.contains(version)
        ? .unreadable(reason: error.localizedDescription) : .unknownFormatVersion(version)
    } catch {
      return .unreadable(reason: error.localizedDescription)
    }
  }

  /// The field that every format version has.
  private struct FormatVersion: Decodable {
    let formatVersion: Int
  }
}

/// Why the work of a merge could not be kept, read or removed.
enum MergeWorkStoreError: Error, Hashable {
  /// The file could not be written, for the reason the file system gives.
  case writingFailed(reason: String)

  /// The file holds no work of the merge in the format of this version of the app.
  case unreadable(reason: String)

  /// The file holds work in a format version that this version of the app does not know.
  case unknownFormatVersion(Int)

  /// The file could not be removed, for the reason the file system gives.
  case removingFailed(reason: String)
}
