import Dispatch
import Foundation
import Synchronization
import os

/// A connected socket that carries messages as lines.
///
/// Reading and writing never block a thread: a Dispatch channel waits for the socket. The channel
/// owns the descriptor until its cleanup has run, which happens once the connection is closed and
/// every pending read and write has ended. Reading starts with the reader.
final class LineConnection: Sendable {
  /// The descriptor until the connection is closed, for ending the reading on its own; the
  /// channel keeps it until its cleanup has run.
  private let openDescriptor: Mutex<SocketDescriptor?>
  private let channel: DispatchIO
  private let queue: DispatchQueue
  private let incoming: AsyncStream<Data>
  private let incomingSink: AsyncStream<Data>.Continuation

  /// Takes over a connected socket, without reading from it yet.
  ///
  /// The connection holds the descriptor until it is closed; nothing else may read from it or
  /// write to it.
  init(descriptor: SocketDescriptor) {
    let queue = DispatchQueue(label: "app.eiden.seamerge.session-connection")
    let channel = DispatchIO(
      type: .stream, fileDescriptor: descriptor.rawValue, queue: queue,
      cleanupHandler: { _ in withExtendedLifetime(descriptor) {} })
    channel.setLimit(lowWater: 1)
    (incoming, incomingSink) = AsyncStream.makeStream(of: Data.self)
    openDescriptor = Mutex(descriptor)
    self.channel = channel
    self.queue = queue
  }

  deinit {
    channel.close(flags: .stop)
  }

  /// Starts reading and returns the reader of the lines that arrive on the connection.
  ///
  /// Nothing is read before, so a connection that is refused at once leaves what the other side
  /// sent unread.
  ///
  /// - Precondition: Only one reader is made per connection.
  func makeLineReader() -> LineReader {
    channel.read(offset: 0, length: Int.max, queue: queue) { [incomingSink] done, data, error in
      if let data, !data.isEmpty { incomingSink.yield(Data(data)) }
      guard done else { return }
      if error != 0 && error != ECANCELED {
        Logger.sessionIPC.error("Reading from a session connection failed: errno \(error)")
      }
      incomingSink.finish()
    }
    return LineReader(chunks: incoming.makeAsyncIterator())
  }

  /// Writes bytes to the connection and returns once they are written.
  ///
  /// - Throws: ``SessionError/disconnected`` if the other side has closed the connection or the
  ///   connection was closed before all bytes were written.
  func write(_ bytes: Data) async throws(SessionError) {
    let data = bytes.withUnsafeBytes { DispatchData(bytes: $0) }
    let (error, isWritten): (Int32, Bool) = await withCheckedContinuation { continuation in
      channel.write(offset: 0, data: data, queue: queue) { done, unwritten, error in
        // A write whose bytes have all reached the socket still reports `ECANCELED` if the
        // connection is closed before Dispatch hands over the result, as when the other side
        // hangs up once it has read them; the bytes left unwritten tell the two apart.
        if done { continuation.resume(returning: (error, unwritten?.isEmpty == true)) }
      }
    }
    guard error == 0 || isWritten else {
      if error != EPIPE && error != ECANCELED {
        Logger.sessionIPC.error("Writing to a session connection failed: errno \(error)")
      }
      throw .disconnected
    }
  }

  /// Stops reading from the connection: the reader sees the end of the lines, while writing
  /// still works.
  func stopReading() {
    openDescriptor.withLock { descriptor in
      if let descriptor, shutdown(descriptor.rawValue, SHUT_RD) != 0 {
        Logger.sessionIPC.error(
          "Ending the reading of a session connection failed: errno \(errno)")
      }
    }
  }

  /// Closes the connection.
  ///
  /// Pending reads and writes end at once; the reader sees the end of the lines, a pending write
  /// fails. Closing again does nothing.
  func close() {
    openDescriptor.withLock { $0 = nil }
    channel.close(flags: .stop)
  }
}

/// Splits the bytes arriving on a connection into lines.
struct LineReader {
  /// The longest line a reader accepts unless told otherwise, line feed excluded.
  static let maximumLineLength = 1 << 20

  private var chunks: AsyncStream<Data>.Iterator
  private var buffer = Data()

  /// How many bytes at the start of the buffer are known to hold no line feed, so that a long
  /// line arriving in many chunks is searched once rather than once per chunk.
  private var searchedCount = 0

  fileprivate init(chunks: AsyncStream<Data>.Iterator) {
    self.chunks = chunks
  }

  /// Returns the next line without its line feed, or `nil` once the connection has ended.
  ///
  /// Bytes after the last line feed are discarded when the connection ends: they are an incomplete
  /// message. The end also comes when the waiting task is cancelled.
  ///
  /// - Parameter maximumLength: The longest line accepted, line feed excluded.
  /// - Throws: ``SessionError/messageTooLong`` if a line grows beyond `maximumLength`.
  mutating func nextLine(
    maximumLength: Int = Self.maximumLineLength
  ) async throws(SessionError) -> Data? {
    while true {
      let lineFeed = buffer[(buffer.startIndex + searchedCount)...]
        .firstIndex(of: MessageCoding.lineFeed)
      let lineLength = buffer.distance(from: buffer.startIndex, to: lineFeed ?? buffer.endIndex)
      guard lineLength <= maximumLength else { throw .messageTooLong }
      if let lineFeed {
        let line = Data(buffer[..<lineFeed])
        buffer = Data(buffer[buffer.index(after: lineFeed)...])
        searchedCount = 0
        return line
      }
      searchedCount = buffer.count
      guard let chunk = await chunks.next() else {
        if !buffer.isEmpty {
          Logger.sessionIPC.notice("A session connection ended in the middle of a message")
        }
        return nil
      }
      buffer.append(chunk)
    }
  }
}
