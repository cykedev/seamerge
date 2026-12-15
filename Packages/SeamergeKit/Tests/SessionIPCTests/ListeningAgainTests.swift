import Foundation
import SessionIPC
import Testing

/// A server whose socket file is gone, as when the system clears a folder, listens at a new one
/// when asked, while the sessions of the former one go on.
@Suite(.timeLimit(.minutes(1)))
struct ListeningAgainTests {
  @Test func serverListensAgainOnceItsSocketFileIsGone() async throws {
    try await withSocketURL { url in
      var server = try RunningServer(at: url)
      async let waiting = SessionClient(socketURL: url).perform(.sample("before"))
      let session = try await server.nextConnection()
      #expect(try !server.server.listenAgainIfSocketIsGone())

      try FileManager.default.removeItem(at: url)
      await #expect(throws: SessionError.serverUnreachable(path: url.path)) {
        try await SessionClient(socketURL: url, connectionTimeout: .zero).perform(.sample())
      }

      #expect(try server.server.listenAgainIfSocketIsGone())
      async let outcome = SessionClient(socketURL: url).perform(.sample("after"))
      let connection = try await server.nextConnection()
      #expect(connection.request == .sample("after"))
      try await connection.send(.closed(.saved))
      #expect(try await outcome == .closed(.saved))
      try await session.send(.closed(.cancelled))
      #expect(try await waiting == .closed(.cancelled))
      await server.stop()
      #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    }
  }

  @Test func stoppedServerDoesNotListenAgain() async throws {
    try await withSocketURL { url in
      let server = try RunningServer(at: url)
      await server.stop()

      #expect(try !server.server.listenAgainIfSocketIsGone())
      #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    }
  }
}
