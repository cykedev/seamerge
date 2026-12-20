public import Foundation
import os

/// The side of the command-line tool: hands a request to the app and waits for its outcome.
public struct SessionClient: Sendable {
  /// How long the client waits between two attempts to connect.
  private static let retryInterval = Duration.milliseconds(100)

  /// The socket the app listens on.
  public var socketURL: URL

  /// How long the client keeps trying to connect, for example while the app is starting.
  public var connectionTimeout: Duration

  /// The copy of Seamerge the tool belongs to, which each request names, or `nil` to name none.
  public var tool: SeamergeCopy?

  /// Creates a client for the app listening on `socketURL` that names `tool` as the copy it
  /// belongs to.
  public init(
    socketURL: URL = SessionSocket.defaultURL, connectionTimeout: Duration = .seconds(10),
    tool: SeamergeCopy? = nil
  ) {
    self.socketURL = socketURL
    self.connectionTimeout = connectionTimeout
    self.tool = tool
  }

  /// Sends `request` to the app and returns how the session ended.
  ///
  /// The client connects, retrying until ``connectionTimeout`` has passed while there is no
  /// socket or nothing listens on it, sends the request, and waits for the window to close; only
  /// until the app has taken over the files of a comparison with an origin, and until the window
  /// of a patch shows unless the tool waits for it, which then counts as accepted.
  /// Cancelling the calling task closes the connection; the app sees that the tool is gone.
  ///
  /// - Parameters:
  ///   - request: What the app is asked to open.
  ///   - whenAnswered: Called once with the copy of Seamerge that the first answer of the app
  ///     names, before the client waits on; `nil` for an app that names none it can read, as one
  ///     of an earlier version names none. Not called for the refusal of an app that quits, which serves no session.
  /// - Throws: ``SessionError/serverUnreachable(path:)`` if no server accepted the connection in
  ///   time, ``SessionError/disconnected`` if the app closed the connection before the session
  ///   ended, ``SessionError/rejected(_:)`` if the app refused the request,
  ///   ``SessionError/cancelled`` if the task was cancelled, and other ``SessionError`` cases if
  ///   the socket or a message is broken.
  public func perform(
    _ request: SessionRequest, whenAnswered: (SeamergeCopy?) -> Void = { _ in }
  ) async throws(SessionError) -> SessionReply {
    // Encoding a large patch takes a while, which the app should not count as the time the tool
    // takes to send its request.
    let line = MessageCoding.line(for: request, sentBy: tool, as: .tool)
    let connection = try await connect()
    defer { connection.close() }
    do {
      try await connection.write(line)
    } catch {
      // The app refuses a program it does not serve before it reads the request, and closes the
      // connection while a long request is still being written; its answer waits to be read.
      Logger.sessionIPC.notice("The app closed the connection before it had the whole request")
    }
    var reader = connection.makeLineReader()
    var isAnswered = false
    while let line = try await reader.nextLine() {
      let (event, app) = try MessageCoding.decode(SessionEvent.self, sentFrom: line, as: .app)
      // An app that quits sends the tool to the copy that is opened next, which answers for
      // the session.
      if !isAnswered, event != .rejected(.quitting) {
        isAnswered = true
        whenAnswered(app)
      }
      switch event {
      case .opened:
        Logger.sessionIPC.info("The app opened the session")
        if case .patch(let patch) = request, !patch.waitsForWindow { return .accepted }
      case .accepted: return .accepted
      case .closed(let outcome): return .closed(outcome)
      case .rejected(let reason): throw .rejected(reason)
      }
    }
    throw Task.isCancelled ? .cancelled : .disconnected
  }

  private func connect() async throws(SessionError) -> LineConnection {
    let address = try SocketAddress(path: socketURL.path(percentEncoded: false))
    let clock = ContinuousClock()
    let deadline = clock.now + connectionTimeout
    while true {
      let descriptor = try SocketDescriptor.makeUnixStream()
      do {
        try descriptor.connect(to: address)
        return LineConnection(descriptor: descriptor)
      } catch .socketCallFailed(_, let code) where code == ENOENT || code == ECONNREFUSED {
        guard clock.now < deadline else { throw .serverUnreachable(path: address.path) }
      }
      // The app creates the socket some time after it was launched, and nothing announces that
      // moment to another process, so the client asks again until it is there.
      do {
        try await clock.sleep(until: min(clock.now + Self.retryInterval, deadline))
      } catch {
        throw .cancelled
      }
    }
  }
}
