import Darwin
import Foundation
import GitSupport
import os

/// Asks Git which deleted files of the folders of `git difftool --dir-diff` moved to which added
/// files, as `git diff -M` finds them for the commits the folders come from.
///
/// Git compares just these files, gathered in two folders of their own, since links of Git to
/// the working tree would count as links, not as the files they lead to. A file goes there as a
/// clone, a file of its own that writes none of the bytes; only where the file system makes no
/// clones, as across volumes, is it copied, within ``Limits/copiedBytes``. The files themselves
/// are only read: a hard link would change the count of links and the change time of a file of
/// the working tree, which Git and backups take for a change. Beyond the limits,
/// the search without Git finds the files that moved with their bytes; without an answer from
/// Git, or once the search is cancelled, no file moved. The folders go before the search
/// returns.
struct GitRenames: RenameSearch {
  /// How much the search may do before it leaves Git out.
  struct Limits: Sendable {
    /// The most deleted or added files Git is asked about: without a configuration, which the
    /// call does not read, Git looks for files that moved with a change among no more than
    /// 1,000 files of each side, and beyond that only for files of the same bytes, which the
    /// search without Git finds as well, without placing any file.
    var fileCount = 1000

    /// The most bytes copied in full: copies write to the disk of the user and fill the cache,
    /// and 64 MiB is a fraction of a second on any disk of a Mac, while a folder of new assets
    /// could be gigabytes.
    var copiedBytes: Int64 = 64 * 1024 * 1024

    /// How long placing the files and asking Git may take together.
    var duration: Duration = .seconds(30)
  }

  /// What one search did.
  struct Outcome {
    /// The renames it found.
    var renames: [RenamePairing.Rename] = []

    /// Whether it asked Git.
    var askedGit = false

    /// The bytes it copied in full.
    var copiedBytes: Int64 = 0
  }

  /// Runs Git.
  let git: Git

  /// The limits of a search.
  var limits = Limits()

  private static let logger = Logger(category: "FolderCompare")

  func renames(
    deleted: [RenameSearchCandidate], added: [RenameSearchCandidate], scratchFolder: URL
  ) -> [RenamePairing.Rename] {
    search(deleted: deleted, added: added, scratchFolder: scratchFolder).renames
  }

  /// Git pairs files by how alike they are, whatever their size, so any file that came or
  /// changed might pair otherwise.
  func mayPairOtherwise(
    _ moved: RenameSearchCandidate, given changed: [RenameSearchCandidate]
  ) -> Bool {
    !changed.isEmpty
  }

  /// Finds the renames from `deleted` to `added` files, and tells what it did to find them.
  func search(
    deleted: [RenameSearchCandidate], added: [RenameSearchCandidate], scratchFolder: URL
  ) -> Outcome {
    guard deleted.count <= limits.fileCount, added.count <= limits.fileCount else {
      Self.logger.notice("Too many files to ask Git for renames: \(deleted.count), \(added.count)")
      return Outcome(renames: SameBytesRenames().search(deleted: deleted, added: added).renames)
    }
    let start = ContinuousClock.now
    let folder = scratchFolder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { Self.remove(folder) }
    let old = folder.appending(path: "old", directoryHint: .isDirectory)
    let new = folder.appending(path: "new", directoryHint: .isDirectory)
    var outcome = Outcome()
    for (files, side) in [(deleted, old), (added, new)] {
      for file in files {
        guard !Task.isCancelled, start.duration(to: .now) < limits.duration else {
          return Outcome(copiedBytes: outcome.copiedBytes)
        }
        switch place(file, in: side, copyingAtMost: limits.copiedBytes - outcome.copiedBytes) {
        case .placed(let copiedBytes):
          outcome.copiedBytes += copiedBytes
        case .overLimit:
          Self.logger.notice("Too many bytes to copy to ask Git for renames")
          return Outcome(
            renames: SameBytesRenames().search(deleted: deleted, added: added).renames,
            copiedBytes: outcome.copiedBytes)
        case .failed:
          // The file stays deleted or added.
          break
        }
      }
    }
    let remaining = limits.duration - start.duration(to: .now)
    guard !Task.isCancelled, remaining > .zero else {
      return Outcome(copiedBytes: outcome.copiedBytes)
    }
    outcome.askedGit = true
    do {
      outcome.renames = try git.limited(to: remaining).renames(from: old, to: new).map {
        RenamePairing.Rename(from: $0.oldPath, to: $0.newPath)
      }
    } catch {
      Self.logger.error("Git found no renames: \(error, privacy: .public)")
    }
    return outcome
  }

  /// How a file went into the folder of a side.
  private enum Placement {
    /// It is there, having copied the bytes given in full.
    case placed(copiedBytes: Int64)

    /// It would have to be copied in full, and is larger than the bytes left to copy.
    case overLimit

    /// It cannot be placed.
    case failed
  }

  /// Puts `file` at its path in `folder`: as a clone where the file system makes one, else as a
  /// copy of at most `bytesLeft` bytes; anything but a regular file, such as a link or a folder,
  /// is not placed.
  private func place(
    _ file: RenameSearchCandidate, in folder: URL, copyingAtMost bytesLeft: Int64
  ) -> Placement {
    let destination = folder.appending(path: file.path)
    let (source, target) = (
      file.url.path(percentEncoded: false), destination.path(percentEncoded: false)
    )
    var status = stat()
    guard lstat(source, &status) == 0, status.st_mode & S_IFMT == S_IFREG else { return .failed }
    do {
      try FileManager.default.createDirectory(
        at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    } catch {
      Self.logger.error("Cannot place \(file.path, privacy: .public): \(error, privacy: .public)")
      return .failed
    }
    if clonefile(source, target, UInt32(CLONE_NOFOLLOW)) == 0 {
      return .placed(copiedBytes: 0)
    }
    guard Int64(status.st_size) <= bytesLeft else { return .overLimit }
    do {
      try FileManager.default.copyItem(at: file.url, to: destination)
    } catch {
      Self.logger.error("Cannot copy \(file.path, privacy: .public): \(error, privacy: .public)")
      return .failed
    }
    return .placed(copiedBytes: Int64(status.st_size))
  }

  private static func remove(_ folder: URL) {
    guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { return }
    do {
      try FileManager.default.removeItem(at: folder)
    } catch {
      logger.error("Cannot remove the files placed to find renames: \(error, privacy: .public)")
    }
  }
}
