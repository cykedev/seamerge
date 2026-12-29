import Darwin
import Foundation
import System

/// A file open for reading, which closes with its last reference.
final class OpenFile: Sendable {
  /// What tells whether a file was written to: its length and when it was modified.
  private struct State: Equatable {
    let count: Int
    let seconds: Int
    let nanoseconds: Int
  }

  private let descriptor: FileDescriptor
  private let state: State

  /// How many bytes the file had when it was opened.
  var count: Int { state.count }

  /// Opens the file at `url`.
  init(_ url: URL) throws(ByteCompareError) {
    guard let path = FilePath(url) else { throw .notARegularFile }
    let descriptor: FileDescriptor
    do {
      // Opening a pipe would otherwise wait for someone to write into it.
      descriptor = try .open(path, .readOnly, options: [.closeOnExec, .nonBlocking])
    } catch {
      throw .cannotOpen(Self.errno(of: error))
    }
    do throws(ByteCompareError) {
      state = try Self.state(of: descriptor)
    } catch {
      try? descriptor.close()
      throw error
    }
    self.descriptor = descriptor
  }

  deinit {
    // Nothing was written, so a failure to close loses nothing.
    try? descriptor.close()
  }

  /// Fills `buffer` with the bytes from `offset` on.
  func read(into buffer: UnsafeMutableRawBufferPointer, from offset: Int) throws(ByteCompareError) {
    var filled = 0
    while filled < buffer.count {
      let count: Int
      do {
        count = try descriptor.read(
          fromAbsoluteOffset: Int64(offset + filled),
          into: UnsafeMutableRawBufferPointer(rebasing: buffer[filled...]))
      } catch {
        throw .cannotRead(Self.errno(of: error))
      }
      guard count > 0 else { throw .changedWhileReading }
      filled += count
    }
  }

  /// Checks that nothing was written to the file since it was opened.
  func checkUnchanged() throws(ByteCompareError) {
    guard try Self.state(of: descriptor) == state else { throw .changedWhileReading }
  }

  private static func state(of descriptor: FileDescriptor) throws(ByteCompareError) -> State {
    var status = stat()
    guard fstat(descriptor.rawValue, &status) == 0 else {
      throw .cannotRead(Errno(rawValue: Darwin.errno))
    }
    guard status.st_mode & S_IFMT == S_IFREG else { throw .notARegularFile }
    return State(
      count: Int(status.st_size), seconds: status.st_mtimespec.tv_sec,
      nanoseconds: status.st_mtimespec.tv_nsec)
  }

  /// The error number of `error`, which the calls of `FileDescriptor` throw as an `Errno`.
  private static func errno(of error: any Error) -> Errno {
    error as? Errno ?? .ioError
  }
}
