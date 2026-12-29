import Foundation

/// What the file system tells of a file without reading it, which changes as another app writes
/// or replaces the file.
struct FileState: Equatable {
  /// The number of bytes of the file.
  let size: Int64

  private let modificationSeconds: Int
  private let modificationNanoseconds: Int
  private let device: dev_t
  private let inode: ino_t

  /// The state of the file at `url`, or `nil` if there is none.
  init?(of url: URL) {
    var status = stat()
    guard stat(url.path(percentEncoded: false), &status) == 0 else { return nil }
    size = status.st_size
    modificationSeconds = status.st_mtimespec.tv_sec
    modificationNanoseconds = status.st_mtimespec.tv_nsec
    device = status.st_dev
    inode = status.st_ino
  }
}
