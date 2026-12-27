import Darwin
package import Foundation

/// A regular file, open for reading, whose path led through no symbolic link as it was opened.
///
/// Whoever asks for a comparison names its files, and the helper checks that it can read them
/// itself; the app, which may read more, opens them only later. Were a link put into a path in
/// between, the app would copy a file that nobody checked. So a file that the app copies to
/// where other programs can read it is opened without following a link anywhere in its path,
/// and copied from the open file, whatever its path leads to by then.
package struct LinkFreeFile: ~Copyable {
  /// Why a file was not opened.
  package enum OpeningError: Error {
    /// It is no regular file, or its path leads through a link.
    case notARegularFile

    /// The system could not open it, for the error number given.
    case failed(errno: Int32)

    /// The reason in the words of the system.
    package var reason: String {
      switch self {
      case .notARegularFile: String(cString: strerror(EFTYPE))
      case .failed(let code): String(cString: strerror(code))
      }
    }
  }

  /// The size of the file in bytes.
  package let size: Int64

  /// Whether the file has names besides the one it was opened by, as a hard link gives it: any of
  /// them may lie where the program that asks for the file could not have read it.
  package let hasOtherNames: Bool

  private let descriptor: Int32

  /// Opens the file at `url`, the path the helper checked; only the links of macOS itself, as
  /// `resolvingSystemLinks` names them, may be left in it.
  package init(at url: URL) throws(OpeningError) {
    // Without O_NONBLOCK, opening a pipe would wait until someone writes to it.
    let descriptor = open(
      url.resolvingSystemLinks.path(percentEncoded: false),
      O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
    guard descriptor >= 0 else {
      let code = errno
      // A socket cannot be opened at all.
      throw code == ELOOP || code == EOPNOTSUPP ? .notARegularFile : .failed(errno: code)
    }
    var status = stat()
    guard fstat(descriptor, &status) == 0 else {
      let code = errno
      close(descriptor)
      throw .failed(errno: code)
    }
    guard status.st_mode & S_IFMT == S_IFREG else {
      close(descriptor)
      throw .notARegularFile
    }
    self.descriptor = descriptor
    size = Int64(status.st_size)
    hasOtherNames = status.st_nlink > 1
  }

  deinit {
    close(descriptor)
  }

  /// The bytes of the file; to be called once.
  package func contents() throws -> Data {
    try FileHandle(fileDescriptor: descriptor, closeOnDealloc: false).readToEnd() ?? Data()
  }

  /// Makes a clone of the file at `destination`, which writes none of its bytes, and tells
  /// whether the file system did, which it does not across volumes, nor where something is at
  /// `destination` already, be it a link that leads nowhere.
  package func clone(to destination: URL) -> Bool {
    fclonefileat(
      descriptor, AT_FDCWD, destination.path(percentEncoded: false), UInt32(CLONE_NOFOLLOW)) == 0
  }

  /// Copies the bytes and the attributes of the file to a new file at `destination`.
  package func copy(to destination: URL) throws(POSIXError) {
    let target = open(
      destination.path(percentEncoded: false), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
    guard target >= 0 else { throw Self.lastError }
    defer { close(target) }
    guard fcopyfile(descriptor, target, nil, copyfile_flags_t(COPYFILE_ALL)) == 0 else {
      throw Self.lastError
    }
  }

  private static var lastError: POSIXError {
    POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
  }
}

extension URL {
  /// The URL with the links that macOS keeps at the root of the file system resolved: /etc, /tmp
  /// and /var, which lead into /private and which no program can change.
  ///
  /// Foundation takes /private off a path that it standardizes, so that even the path of a file
  /// that was found without any link comes to lead through one of these.
  package var resolvingSystemLinks: URL {
    let path = path(percentEncoded: false)
    let isBehindSystemLink = ["/etc", "/tmp", "/var"].contains { link in
      path == link || path.hasPrefix(link + "/")
    }
    return isBehindSystemLink ? URL(filePath: "/private" + path) : self
  }
}
