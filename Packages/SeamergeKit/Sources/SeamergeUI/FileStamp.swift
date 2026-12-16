import CryptoKit
import Foundation

/// What tells a file as the window saw it from the same file changed by another app, without
/// holding its bytes: its size, when it was modified, and a digest of its bytes once computed.
struct FileStamp: Equatable, Sendable {
  /// The size of the file in bytes.
  let size: Int

  /// When the file was modified last.
  let modified: Date

  /// The SHA-256 digest of the bytes of the file, or `nil` until it is computed.
  let digest: SHA256.Digest?

  /// The size and the date of modification of the file at `url`, read at once without its
  /// bytes, or `nil` if it does not exist.
  static func quick(_ url: URL) -> FileStamp? {
    let attributes: [FileAttributeKey: Any]
    do {
      attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
    } catch {
      return nil
    }
    guard let size = attributes[.size] as? Int,
      let modified = attributes[.modificationDate] as? Date
    else { return nil }
    return FileStamp(size: size, modified: modified, digest: nil)
  }

  /// The stamp of the file at `url` with the digest of its bytes, read in pieces away from the
  /// main actor, or `nil` if it cannot be read.
  @concurrent
  static func read(_ url: URL) async -> FileStamp? {
    guard let quick = quick(url) else { return nil }
    let handle: FileHandle
    do {
      handle = try FileHandle(forReadingFrom: url)
    } catch {
      return nil
    }
    defer {
      do {
        try handle.close()
      } catch {
        // Closing a file that was only read loses nothing.
      }
    }
    var hasher = SHA256()
    do {
      while let piece = try handle.read(upToCount: pieceSize), !piece.isEmpty {
        hasher.update(data: piece)
      }
    } catch {
      return nil
    }
    return FileStamp(size: quick.size, modified: quick.modified, digest: hasher.finalize())
  }

  /// Whether `other` stamps the same bytes as this stamp: the same size, and the same date of
  /// modification or, where both digests are known, the same digest, so that a file saved again
  /// unchanged counts as the same.
  func isSame(as other: FileStamp?) -> Bool {
    guard let other, size == other.size else { return false }
    if let digest, let otherDigest = other.digest {
      return digest == otherDigest
    }
    return modified == other.modified
  }

  /// How many bytes a digest reads at a time.
  private static let pieceSize = 1 << 20
}
