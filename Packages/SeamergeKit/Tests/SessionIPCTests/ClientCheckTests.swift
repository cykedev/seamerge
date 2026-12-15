import Foundation
import Testing

@testable import SessionIPC

/// The server serves only programs whose code meets its requirement and refuses every other one
/// before it reads what that one sent.
@Suite(.timeLimit(.minutes(1)))
struct ClientCheckTests {
  /// A program of the system that sends a well-formed request gets the refusal, and the test,
  /// whose code the server requires, is served afterwards.
  @Test func programWithOtherCodeIsRefusedAndTheRequiredOneServed() async throws {
    try await withSocketURL { url in
      var server = try RunningServer(at: url)
      let netcat = Process()
      netcat.executableURL = URL(filePath: "/usr/bin/nc")
      netcat.arguments = ["-U", url.path(percentEncoded: false)]
      let (input, output) = (Pipe(), Pipe())
      netcat.standardInput = input
      netcat.standardOutput = output
      try netcat.run()

      try input.fileHandleForWriting.write(
        contentsOf: MessageCoding.line(for: SessionRequest.sample("netcat")))
      try input.fileHandleForWriting.close()
      let answer = try #require(try output.fileHandleForReading.readToEnd())
      netcat.waitUntilExit()

      #expect(
        String(decoding: answer, as: UTF8.self)
          == #"{"event":"rejected","reason":"untrustedClient","version":2}"# + "\n")
      async let outcome = SessionClient(socketURL: url).perform(.sample("test"))
      let connection = try await server.nextConnection()
      #expect(connection.request == .sample("test"))
      try await connection.send(.closed(.saved))
      #expect(try await outcome == .closed(.saved))
      await server.stop()
    }
  }

  /// A client whose code is not the one required learns why it was refused, even while it is
  /// still writing a request longer than the socket holds.
  @Test(arguments: [1, 32 << 20])
  func clientWithOtherCodeLearnsThatItIsRefused(patchByteCount: Int) async throws {
    try await withSocketURL { url in
      let server = try RunningServer(
        at: url,
        clientRequirement: #"identifier "app.eiden.seamerge.tool" and anchor apple generic"#)
      let request = SessionRequest.patch(
        SessionRequest.Patch(text: Data(repeating: 0x2B, count: patchByteCount)))

      await #expect(throws: SessionError.rejected(.untrustedClient)) {
        try await SessionClient(socketURL: url).perform(request)
      }
      await server.stop()
    }
  }

  /// The check comes before anything the program sent is read: one that sends half a request
  /// and waits learns at once that it is refused, long before its time for the request is over.
  @Test func programIsRefusedBeforeItsRequestIsRead() async throws {
    try await withSocketURL { url in
      let server = try RunningServer(
        at: url,
        clientRequirement: #"identifier "app.eiden.seamerge.tool" and anchor apple generic"#,
        requestTimeout: .seconds(3_600))
      var peer = try RawPeer.connect(to: url)

      do {
        try await peer.write(#"{"version":2,"merge":"#)
      } catch SessionError.disconnected {
        // The server may refuse the program before these bytes reach it.
      }

      #expect(
        try await peer.nextLine()
          == #"{"event":"rejected","reason":"untrustedClient","version":2}"#)
      #expect(try await peer.nextLine() == nil)
      peer.close()
      await server.stop()
    }
  }

  @Test func textThatIsNoRequirementMakesNoServer() async throws {
    try await withSocketURL { url in
      #expect(throws: SessionError.invalidClientRequirement("anything goes")) {
        try SessionServer(socketURL: url, clientRequirement: "anything goes")
      }
      #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    }
  }
}
