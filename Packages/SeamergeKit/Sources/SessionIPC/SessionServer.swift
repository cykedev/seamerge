public import Foundation
import Synchronization
import os

/// The side of the app: accepts the connections of command-line tools and serves each with a
/// handler of its own.
///
/// Each tool sends one request and then waits; the handler answers it with events and returns when
/// the session is over. Only a program whose code meets the requirement the server was made with
/// is served; any other gets a ``SessionEvent/rejected(_:)`` event before anything it sent is
/// read. Requests that cannot be read never reach the handler either: the tool gets a rejection
/// instead, as does a tool that sends nothing for too long, or one that connects while too many
/// others wait for their requests to be read.
public final class SessionServer: Sendable {
  private let socketURL: URL
  private let clientRequirement: ClientRequirement
  private let requestTimeout: Duration
  private let waitingConnectionLimit: Int
  private let app: SeamergeCopy?

  /// A request that was read, the copy of Seamerge its tool names, and the rest of the
  /// connection.
  private typealias ReceivedRequest = (
    request: SessionRequest, tool: SeamergeCopy?, reader: LineReader
  )

  /// How many connections wait for their requests to be read.
  private let waitingConnectionCount = Mutex(0)

  /// The listener at the socket, until the server stops.
  private let listener: Mutex<SocketListener?>

  /// The connections that the listeners accepted, in the order they arrived.
  private let connections: AsyncStream<SocketDescriptor>
  private let accepted: AsyncStream<SocketDescriptor>.Continuation

  /// Creates the socket at `socketURL` and starts accepting connections.
  ///
  /// Tools can connect as soon as this returns; their requests wait until ``run(handler:)`` is
  /// called. A socket file left behind by a server that ended without removing it is replaced.
  ///
  /// - Parameters:
  ///   - socketURL: Where the socket is created.
  ///   - clientRequirement: The code a program must run to be served, in the language of code
  ///     requirements, such as `identifier "app.eiden.seamerge.tool" and anchor apple generic`.
  ///     A program that does not meet it is refused with ``SessionRejection/untrustedClient``.
  ///   - requestTimeout: How long a connection may take to send its request, counted while the
  ///     Mac is awake; the tool sends it as soon as it is connected. A connection that takes longer
  ///     is refused with ``SessionRejection/timedOut``.
  ///   - waitingConnectionLimit: How many connections may wait for their requests to be read at
  ///     the same time; any further one is refused with ``SessionRejection/busy``.
  ///   - app: The copy of Seamerge the server belongs to, which every event names, rejections
  ///     included, or `nil` to name none, as an earlier version did.
  /// - Throws: ``SessionError/invalidClientRequirement(_:)`` if `clientRequirement` is no code
  ///   requirement, ``SessionError/socketInUse(path:)`` if another server listens on the socket,
  ///   ``SessionError/socketPathOccupied(path:)`` if another kind of file is in its place, and
  ///   other ``SessionError`` cases if the socket cannot be set up.
  public init(
    socketURL: URL = SessionSocket.defaultURL, clientRequirement: String,
    requestTimeout: Duration = .seconds(30), waitingConnectionLimit: Int = 64,
    app: SeamergeCopy? = nil
  ) throws(SessionError) {
    self.socketURL = socketURL
    self.clientRequirement = try ClientRequirement(clientRequirement)
    self.requestTimeout = requestTimeout
    self.waitingConnectionLimit = waitingConnectionLimit
    self.app = app
    let (connections, accepted) = AsyncStream.makeStream(of: SocketDescriptor.self)
    self.listener = Mutex(try SocketListener(url: socketURL) { accepted.yield($0) })
    self.connections = connections
    self.accepted = accepted
  }

  /// Listens at a new socket file if the file of the socket is gone, as when something cleared
  /// it away, and tells whether it did; connections to the former socket are served as before.
  ///
  /// A server that has stopped does nothing.
  ///
  /// - Throws: ``SessionError/socketInUse(path:)`` if another server listens at the place of the
  ///   socket by now, and other ``SessionError`` cases if the socket cannot be set up; the
  ///   server then goes on as before.
  public func listenAgainIfSocketIsGone() throws(SessionError) -> Bool {
    try listener.withLock { (listener) throws(SessionError) -> Bool in
      guard let current = listener, !current.isSocketFileInPlace else { return false }
      listener = try SocketListener(url: socketURL) { [accepted] in accepted.yield($0) }
      current.close()
      return true
    }
  }

  /// Serves connections until the calling task is cancelled.
  ///
  /// Every connection runs its handler in a task of its own, so handlers run at the same time.
  /// When the task is cancelled, the server removes its socket, cancels the handlers and closes
  /// their connections, and returns once every handler has returned. A server runs once.
  ///
  /// - Parameter handler: Called with each connection whose request could be read. The connection
  ///   is closed when the handler returns.
  public func run(handler: @escaping @Sendable (SessionConnection) async -> Void) async {
    await withDiscardingTaskGroup { group in
      for await descriptor in connections {
        let mayWait = waitingConnectionCount.withLock { count in
          guard count < waitingConnectionLimit else { return false }
          count += 1
          return true
        }
        group.addTask {
          guard mayWait else {
            let connection = LineConnection(descriptor: descriptor)
            await self.reject(connection, because: .tooManyConnections)
            connection.close()
            return
          }
          await self.serve(descriptor, handler: handler)
        }
      }
      listener.withLock { listener in
        listener?.close()
        listener = nil
      }
      accepted.finish()
    }
  }

  private func serve(
    _ descriptor: SocketDescriptor, handler: @Sendable (SessionConnection) async -> Void
  ) async {
    let connection = LineConnection(descriptor: descriptor)
    defer { connection.close() }
    let received: ReceivedRequest?
    do {
      received = try await readRequest(from: connection, of: descriptor)
    } catch {
      await reject(connection, because: error)
      return
    }
    guard let received else {
      Logger.sessionIPC.notice("A session connection ended before its request")
      return
    }
    let (request, tool, reader) = received

    let endOfInput = Task { [reader] in
      var reader = reader
      do {
        if try await reader.nextLine() != nil {
          Logger.sessionIPC.error("A session connection sent more than its request")
        }
      } catch {
        Logger.sessionIPC.error("A session connection sent an overlong message after its request")
      }
      connection.close()
    }
    let session = SessionConnection(
      request: request, tool: tool, app: app, connection: connection, endOfInput: endOfInput)
    await withTaskCancellationHandler {
      await handler(session)
    } onCancel: {
      connection.close()
    }
    connection.close()
    await endOfInput.value
  }

  /// Checks the program at the other end of `connection`, then reads its request within the time
  /// it has.
  ///
  /// Returns no request if the connection ended before one arrived, and with the request the copy
  /// of Seamerge the tool names, if it names one. The connection counts as waiting for its
  /// request until this returns.
  private func readRequest(
    from connection: LineConnection, of descriptor: SocketDescriptor
  ) async throws(SessionError) -> ReceivedRequest? {
    defer { waitingConnectionCount.withLock { $0 -= 1 } }
    try clientRequirement.check(peerOf: descriptor)
    var reader = connection.makeLineReader()
    let deadline = RequestDeadline()
    let line = await withTaskGroup(of: Void.self, returning: Result<Data?, SessionError>.self) {
      group in
      group.addTask { [requestTimeout] in
        await deadline.enforce(on: connection, after: requestTimeout)
      }
      defer { group.cancelAll() }
      do throws(SessionError) {
        return .success(
          try await reader.nextLine(maximumLength: MessageCoding.maximumRequestLength))
      } catch {
        return .failure(error)
      }
    }
    guard deadline.meet() else { throw .requestTimedOut }
    guard let line = try line.get() else { return nil }
    let (request, tool) = try MessageCoding.decode(
      SessionRequest.self, sentFrom: line, as: .tool)
    return (request, tool, reader)
  }

  private func reject(_ connection: LineConnection, because error: SessionError) async {
    Logger.sessionIPC.error("Rejecting a session request: \(String(describing: error))")
    let reason: SessionRejection =
      switch error {
      case .unsupportedVersion: .unsupportedVersion
      case .untrustedClient: .untrustedClient
      case .tooManyConnections: .busy
      case .requestTimedOut: .timedOut
      default: .malformedRequest
      }
    do {
      try await connection.write(
        MessageCoding.line(for: SessionEvent.rejected(reason), sentBy: app, as: .app))
    } catch {
      Logger.sessionIPC.notice("The rejected session connection ended before the answer")
    }
  }
}
