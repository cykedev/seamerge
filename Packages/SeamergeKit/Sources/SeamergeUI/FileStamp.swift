import CryptoKit
import Foundation

/// What tells a file as the window saw it from the same file changed by another app, without
/// holding its bytes: a digest of them.
///
/// A file saved again unchanged has the same stamp.
struct FileStamp: Equatable, Sendable {
  /// The SHA-256 digest of the bytes of the file, or `nil` if it cannot be read.
  private let digest: SHA256.Digest?

  /// The stamp of the file as `found`, or `nil` if there was none, worked out away from the main
  /// actor.
  @concurrent
  static func of(_ found: FoundResultFile) async -> FileStamp? {
    found.bytes.map { FileStamp(digest: SHA256.hash(data: $0)) }
  }

  /// The stamp of the file at `url`, read away from the main actor, or `nil` if it does not exist.
  @concurrent
  static func read(_ url: URL) async -> FileStamp? {
    FileStamp(at: url)
  }

  private init(digest: SHA256.Digest?) {
    self.digest = digest
  }

  /// The stamp of the file at `url`, read in pieces, or `nil` if it does not exist.
  init?(at url: URL) {
    guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
      return nil
    }
    do {
      let handle = try FileHandle(forReadingFrom: url)
      var hasher = SHA256()
      while let piece = try handle.read(upToCount: Self.pieceSize), !piece.isEmpty {
        hasher.update(data: piece)
      }
      digest = hasher.finalize()
    } catch {
      digest = nil
    }
  }

  /// How many bytes a digest reads at a time.
  private static let pieceSize = 1 << 20
}
