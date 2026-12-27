import Foundation
import Testing

@testable import SessionIPC

@Suite(.timeLimit(.minutes(1)))
struct ResolveRequestTests {
  @Test func fileWithConflictMarkersSurvivesEncodingAndDecodingWithItsContext() throws {
    let request = SessionRequest.resolve(
      .init(
        file: URL(filePath: "/link/Login.swift"),
        checkedFile: URL(filePath: "/repository/ä b/Login.swift"),
        context: .init(
          operation: .rebase, remote: .init(name: .reference("feature"), role: .yourCommit),
          local: .init(name: .reference("main"), role: .rebaseTarget),
          rebaseProgress: .init(targetName: .reference("main"), commitNumber: 2, commitCount: 5),
          remainingConflictedFileCount: 1)))

    #expect(
      try JSONDecoder().decode(SessionRequest.self, from: JSONEncoder().encode(request))
        == request)
  }

  /// An app that knows only the earlier kinds finds none of them in the request and refuses it
  /// as unreadable, which the tool reports as another version of Seamerge.
  @Test func requestNamesNoKindThatAnEarlierAppKnows() throws {
    let request = SessionRequest.resolve(.init(file: URL(filePath: "/r/a.txt")))
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]

    let json = String(decoding: try encoder.encode(request), as: UTF8.self)

    #expect(
      json == #"{"resolve":{"context":{"base":{},"local":{},"remote":{}},"file":"/r/a.txt"},"#
        + #""version":2}"#)
  }

  @Test(arguments: [
    #"{"resolve":{"context":{"base":{},"local":{},"remote":{}},"file":"a.txt"},"version":2}"#,
    #"{"resolve":{"context":{"base":{},"local":{},"remote":{}},"file":"/a.txt"},"#
      + #""patch":{"text":""},"version":2}"#,
  ])
  func requestWithARelativePathOrASecondKindIsRefused(_ json: String) {
    #expect(throws: (any Error).self) {
      try JSONDecoder().decode(SessionRequest.self, from: Data(json.utf8))
    }
  }

  @Test func toolWaitsUntilTheWindowCloses() async throws {
    try await withSocketURL { url in
      var server = try RunningServer(at: url)
      let client = SessionClient(socketURL: url)
      let request = SessionRequest.resolve(.init(file: URL(filePath: "/r/a.txt")))
      async let reply = client.perform(request)

      let connection = try await server.nextConnection()
      #expect(connection.request == request)
      try await connection.send(.opened)
      try await connection.send(.closed(.cancelled))

      #expect(try await reply == .closed(.cancelled))
      await server.stop()
    }
  }
}
