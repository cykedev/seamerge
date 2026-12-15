import Foundation
import Testing

@testable import SessionIPC

/// A connection that sends nothing ends once its time is over, and connections beyond the limit
/// of those waiting for their requests are refused, while the others are served.
@Suite(.timeLimit(.minutes(1)))
struct RequestLimitTests {
  @Test func connectionThatSendsNothingIsRefusedOnceItsTimeIsOver() async throws {
    try await withSocketURL { url in
      var server = try RunningServer(at: url, requestTimeout: .milliseconds(200))
      var silent = try RawPeer.connect(to: url)

      #expect(
        try await silent.nextLine()
          == #"{"event":"rejected","reason":"timedOut","version":2}"#)
      #expect(try await silent.nextLine() == nil)
      async let outcome = SessionClient(socketURL: url).perform(.sample("in time"))
      let connection = try await server.nextConnection()
      #expect(connection.request == .sample("in time"))
      try await connection.send(.closed(.saved))
      #expect(try await outcome == .closed(.saved))
      await server.stop()
    }
  }

  @Test func connectionBeyondTheLimitIsRefusedAndTheOthersServed() async throws {
    try await withSocketURL { url in
      var server = try RunningServer(at: url, waitingConnectionLimit: 2)
      var first = try RawPeer.connect(to: url)
      var second = try RawPeer.connect(to: url)
      var third = try RawPeer.connect(to: url)

      #expect(try await third.nextLine() == #"{"event":"rejected","reason":"busy","version":2}"#)
      #expect(try await third.nextLine() == nil)
      try await first.send(.sample("first"))
      try await second.send(.sample("second"))
      var requests: [SessionRequest] = []
      for _ in 0..<2 {
        let connection = try await server.nextConnection()
        requests.append(connection.request)
        try await connection.send(.closed(.saved))
      }
      #expect(Set(requests) == [.sample("first"), .sample("second")])
      let saved = #"{"event":"closed","exit":0,"outcome":"saved","version":2}"#
      #expect(try await first.nextLine() == saved)
      #expect(try await second.nextLine() == saved)
      await server.stop()
    }
  }

  /// A program that the server does not serve gives its place among the waiting connections
  /// back, so that no number of them keeps the tool out.
  @Test func refusedProgramGivesItsPlaceBack() async throws {
    try await withSocketURL { url in
      var server = try RunningServer(at: url, waitingConnectionLimit: 1)
      for _ in 0..<2 {
        let netcat = Process()
        netcat.executableURL = URL(filePath: "/usr/bin/nc")
        netcat.arguments = ["-U", url.path(percentEncoded: false)]
        let (input, output) = (Pipe(), Pipe())
        netcat.standardInput = input
        netcat.standardOutput = output
        try netcat.run()
        try input.fileHandleForWriting.close()
        let answer = try #require(try output.fileHandleForReading.readToEnd())
        netcat.waitUntilExit()
        #expect(
          String(decoding: answer, as: UTF8.self)
            == #"{"event":"rejected","reason":"untrustedClient","version":2}"# + "\n")
      }

      async let outcome = SessionClient(socketURL: url).perform(.sample("after"))
      let connection = try await server.nextConnection()
      #expect(connection.request == .sample("after"))
      try await connection.send(.closed(.saved))
      #expect(try await outcome == .closed(.saved))
      await server.stop()
    }
  }
}
