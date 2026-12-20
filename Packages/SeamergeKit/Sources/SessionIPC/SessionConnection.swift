/// The connection of one command-line tool to the app, from the side of the app.
public final class SessionConnection: Sendable {
  /// What the tool asked for.
  public let request: SessionRequest

  /// The copy of Seamerge the tool belongs to, as its request names it; `nil` for a tool that
  /// names none it can read, as one of an earlier version names none.
  public let tool: SeamergeCopy?

  private let app: SeamergeCopy?
  private let connection: LineConnection
  private let endOfInput: Task<Void, Never>

  init(
    request: SessionRequest, tool: SeamergeCopy?, app: SeamergeCopy?, connection: LineConnection,
    endOfInput: Task<Void, Never>
  ) {
    self.request = request
    self.tool = tool
    self.app = app
    self.connection = connection
    self.endOfInput = endOfInput
  }

  /// Sends an event to the tool, naming the copy of Seamerge the server belongs to.
  ///
  /// - Throws: ``SessionError/disconnected`` if the tool is gone.
  public func send(_ event: SessionEvent) async throws(SessionError) {
    try await connection.write(MessageCoding.line(for: event, sentBy: app, as: .app))
  }

  /// Returns once the connection has ended.
  ///
  /// The connection ends when the tool closes it, for example because the user stopped it, when it
  /// sends anything after its request, and when the server stops.
  public func waitUntilDisconnected() async {
    await endOfInput.value
  }
}
