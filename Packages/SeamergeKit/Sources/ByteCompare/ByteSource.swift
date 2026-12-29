package import Foundation

/// The bytes of one side of a comparison: a file, or bytes in memory.
///
/// A file is read piece by piece rather than mapped into memory: a mapped file that is cut short
/// meanwhile can end the app, and on a network volume it may be loaded as a whole. The file stays
/// open as long as its source, so that one that is replaced meanwhile goes on giving its old
/// bytes.
package struct ByteSource: Sendable {
  private enum Storage {
    case memory(Data)
    case file(OpenFile)
  }

  private let storage: Storage

  /// How many bytes the source has.
  package let count: Int

  /// The bytes of `data`.
  package init(_ data: Data) {
    storage = .memory(data)
    count = data.count
  }

  /// The bytes of the file at `url`, of which none are read yet.
  package init(contentsOf url: URL) throws(ByteCompareError) {
    let file = try OpenFile(url)
    storage = .file(file)
    count = file.count
  }

  /// Fills `buffer` with the bytes from `offset` on, which the source must have.
  func read(into buffer: UnsafeMutableRawBufferPointer, from offset: Int) throws(ByteCompareError) {
    switch storage {
    case .memory(let data):
      let start = data.startIndex + offset
      data.copyBytes(to: buffer, from: start..<start + buffer.count)
    case .file(let file):
      try file.read(into: buffer, from: offset)
    }
  }

  /// Checks that the bytes are still those the source had when it was made.
  ///
  /// - Throws: ``ByteCompareError/changedWhileReading`` if the file was written to since.
  func checkUnchanged() throws(ByteCompareError) {
    if case .file(let file) = storage {
      try file.checkUnchanged()
    }
  }
}
