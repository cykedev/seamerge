import CryptoKit
import Foundation
import os

/// Finds the files that moved without a change between two folders: a deleted file and an added
/// file that hold the same bytes, where no other deleted or added file holds them.
///
/// Only files of the same size are read, and each of those at most twice: once for a digest
/// where more than two files share a size, once to compare the two files of a pair byte by byte.
/// Empty files never pair, as in Git: they hold nothing that tells them apart.
struct SameBytesRenames: RenameSearch {
  private typealias Candidate = RenameSearchCandidate

  private static let chunkSize = 64 * 1024
  private static let logger = Logger(category: "FolderCompare")

  func renames(
    deleted: [RenameSearchCandidate], added: [RenameSearchCandidate], scratchFolder: URL
  ) -> [RenamePairing.Rename] {
    let (renames, bytesRead) = search(deleted: deleted, added: added)
    Self.logger.debug(
      "Read \(bytesRead) bytes of \(deleted.count) deleted and \(added.count) added files to find \(renames.count) moved"
    )
    return renames
  }

  /// A file of the same size as `moved` might share its bytes, so that the rename is no longer
  /// the only one.
  func mayPairOtherwise(
    _ moved: RenameSearchCandidate, given changed: [RenameSearchCandidate]
  ) -> Bool {
    guard let size = Self.size(of: moved) else { return true }
    return changed.contains { Self.size(of: $0) == size }
  }

  /// The size of `file` if it is a regular file, else `nil`.
  private static func size(of file: Candidate) -> Int64? {
    var info = stat()
    guard lstat(file.url.path(percentEncoded: false), &info) == 0,
      info.st_mode & S_IFMT == S_IFREG
    else { return nil }
    return Int64(info.st_size)
  }

  /// The renames among `deleted` and `added` files, each from a deleted file to the one added
  /// file that alone shares its bytes, and how many bytes the search read.
  func search(
    deleted: [RenameSearchCandidate], added: [RenameSearchCandidate]
  ) -> (renames: [RenamePairing.Rename], bytesRead: Int64) {
    var reader = Reader()
    let addedBySize = Self.bySize(added)
    var renames: [RenamePairing.Rename] = []
    for (size, deletedFiles) in Self.bySize(deleted) {
      guard let addedFiles = addedBySize[size] else { continue }
      if deletedFiles.count == 1, addedFiles.count == 1 {
        if reader.holdSameBytes(deletedFiles[0], addedFiles[0]) {
          renames.append(RenamePairing.Rename(from: deletedFiles[0].path, to: addedFiles[0].path))
        }
        continue
      }
      var byDigest: [SHA256.Digest: (deleted: [Candidate], added: [Candidate])] = [:]
      for file in deletedFiles {
        if let digest = reader.digest(of: file) {
          byDigest[digest, default: ([], [])].deleted.append(file)
        }
      }
      for file in addedFiles {
        if let digest = reader.digest(of: file) {
          byDigest[digest, default: ([], [])].added.append(file)
        }
      }
      for group in byDigest.values where group.deleted.count == 1 && group.added.count == 1 {
        if reader.holdSameBytes(group.deleted[0], group.added[0]) {
          renames.append(
            RenamePairing.Rename(from: group.deleted[0].path, to: group.added[0].path))
        }
      }
    }
    return (renames, reader.bytesRead)
  }

  /// `files` by their size in bytes, without empty files and without files that are not regular
  /// files.
  private static func bySize(_ files: [Candidate]) -> [Int64: [Candidate]] {
    var bySize: [Int64: [Candidate]] = [:]
    for file in files {
      guard let size = size(of: file), size > 0 else { continue }
      bySize[size, default: []].append(file)
    }
    return bySize
  }

  /// Reads the files of a search and counts the bytes it read.
  private struct Reader {
    private(set) var bytesRead: Int64 = 0

    /// The digest of the bytes of `file`, or `nil` if it cannot be read.
    mutating func digest(of file: Candidate) -> SHA256.Digest? {
      do {
        let handle = try FileHandle(forReadingFrom: file.url)
        defer { close(handle) }
        var hasher = SHA256()
        while true {
          let chunk = try autoreleasepool {
            try handle.read(upToCount: SameBytesRenames.chunkSize) ?? Data()
          }
          guard !chunk.isEmpty else { return hasher.finalize() }
          bytesRead += Int64(chunk.count)
          hasher.update(data: chunk)
        }
      } catch {
        SameBytesRenames.logger.error(
          "Cannot read \(file.path, privacy: .public): \(error, privacy: .public)")
        return nil
      }
    }

    /// Whether `first` and `second`, files of the same size, hold the same bytes, read only up to
    /// the first that differs; `false` if either cannot be read.
    mutating func holdSameBytes(_ first: Candidate, _ second: Candidate) -> Bool {
      do {
        let firstHandle = try FileHandle(forReadingFrom: first.url)
        defer { close(firstHandle) }
        let secondHandle = try FileHandle(forReadingFrom: second.url)
        defer { close(secondHandle) }
        while true {
          let (firstChunk, secondChunk) = try autoreleasepool {
            (
              try firstHandle.read(upToCount: SameBytesRenames.chunkSize) ?? Data(),
              try secondHandle.read(upToCount: SameBytesRenames.chunkSize) ?? Data()
            )
          }
          bytesRead += Int64(firstChunk.count + secondChunk.count)
          guard firstChunk == secondChunk else { return false }
          if firstChunk.isEmpty {
            return true
          }
        }
      } catch {
        SameBytesRenames.logger.error(
          "Cannot compare \(first.path, privacy: .public) with \(second.path, privacy: .public): \(error, privacy: .public)"
        )
        return false
      }
    }

    private func close(_ handle: FileHandle) {
      do {
        try handle.close()
      } catch {
        SameBytesRenames.logger.error("Cannot close a compared file: \(error, privacy: .public)")
      }
    }
  }
}
