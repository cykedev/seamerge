import Foundation
import Synchronization
import Testing

@testable import SessionIPC

/// The tool and the app name the copy of Seamerge each belongs to, and each still understands a
/// side of an earlier version that names none.
@Suite(.timeLimit(.minutes(1)))
struct CopyTests {
  private static let tool = SeamergeCopy(
    version: "1.2.0+dev", buildNumber: "16", app: URL(filePath: "/Users/me/clone/Seamerge.app"))
  private static let app = SeamergeCopy(
    version: "1.1.0", buildNumber: "15", app: URL(filePath: "/Applications/Seamerge.app"))

  /// Each side learns the copy of the other: the app from the request, the tool from the first
  /// answer, before the window closes.
  @Test func toolAndAppLearnEachOthersCopy() async throws {
    try await withSocketURL { url in
      var server = try RunningServer(at: url, app: Self.app)
      let answers = Answers()
      let client = SessionClient(socketURL: url, tool: Self.tool)
      async let outcome = client.perform(.sample()) { answers.record($0) }
      let connection = try await server.nextConnection()
      #expect(connection.tool == Self.tool)

      try await connection.send(.opened)
      try await connection.send(.closed(.saved))

      #expect(try await outcome == .closed(.saved))
      #expect(answers.copies == [Self.app])
      await server.stop()
    }
  }

  /// A tool of an earlier version sends its request without naming a copy and reads the answer
  /// with the decoder it has, which this test runs on the raw lines.
  @Test func toolOfAnEarlierVersionIsServedAndReadsTheAnswer() async throws {
    try await withSocketURL { url in
      var server = try RunningServer(at: url, app: Self.app)
      var peer = try RawPeer.connect(to: url)
      try await peer.send(.sample())
      let connection = try await server.nextConnection()
      #expect(connection.tool == nil)
      #expect(connection.request == .sample())

      try await connection.send(.closed(.cancelled))

      let line = try #require(try await peer.nextLine())
      #expect(line.contains(#""app":{"#))
      #expect(
        try JSONDecoder().decode(SessionEvent.self, from: Data(line.utf8))
          == .closed(.cancelled))
      peer.close()
      await server.stop()
    }
  }

  /// An app of an earlier version names no copy, and the session goes on as before.
  ///
  /// The tool learns that the app names none; the app reads the request with the decoder it
  /// has, which ignores the copy.
  @Test func appOfAnEarlierVersionServesTheToolThatNamesItself() async throws {
    try await withSocketURL { url in
      async let peer = RawPeer.acceptFirstConnection(at: url)
      let answers = Answers()
      let client = SessionClient(socketURL: url, tool: Self.tool)
      async let outcome = client.perform(.sample()) { answers.record($0) }
      var app = try await peer
      let request = try #require(try await app.nextLine())
      #expect(request.contains(#""tool":{"app":"/Users/me/clone/Seamerge.app""#))
      #expect(try JSONDecoder().decode(SessionRequest.self, from: Data(request.utf8)) == .sample())

      try await app.write(#"{"event":"opened","version":2}"# + "\n")
      try await app.write(#"{"event":"closed","exit":0,"outcome":"saved","version":2}"# + "\n")

      #expect(try await outcome == .closed(.saved))
      #expect(answers.copies == [nil])
      app.close()
    }
  }

  /// A refusal names the copy too, so that a tool refused by another copy can say which one.
  @Test func refusalNamesTheCopyOfTheApp() async throws {
    try await withSocketURL { url in
      let server = try RunningServer(
        at: url,
        clientRequirement: #"identifier "app.eiden.seamerge.tool" and anchor apple generic"#,
        app: Self.app)
      let answers = Answers()

      await #expect(throws: SessionError.rejected(.untrustedClient)) {
        try await SessionClient(socketURL: url, tool: Self.tool).perform(.sample()) {
          answers.record($0)
        }
      }
      #expect(answers.copies == [Self.app])
      await server.stop()
    }
  }

  /// A copy that cannot be read counts as none; the event it came with still counts.
  @Test func unreadableCopyCountsAsNone() async throws {
    try await withSocketURL { url in
      async let peer = RawPeer.acceptFirstConnection(at: url)
      let answers = Answers()
      async let outcome = SessionClient(socketURL: url, tool: Self.tool).perform(.sample()) {
        answers.record($0)
      }
      var app = try await peer
      _ = try await app.nextLine()

      try await app.write(
        #"{"app":{"app":"relative/Seamerge.app","build":"1","version":"9"},"event":"closed","#
          + #""exit":1,"outcome":"cancelled","version":2}"# + "\n")

      #expect(try await outcome == .closed(.cancelled))
      #expect(answers.copies == [nil])
      app.close()
    }
  }

  /// Anything can listen at the socket and name itself as it likes: a version or build number
  /// that is no short printable name, or a path longer than any path, counts as no copy.
  @Test(arguments: [
    #"{"app":"/A.app","build":"1","version":"1.0 now"}"#,
    #"{"app":"/A.app","build":"","version":"1.0"}"#,
    #"{"app":"/A.app","build":"1","version":"\#(String(repeating: "9", count: 33))"}"#,
    #"{"app":"/\#(String(repeating: "a", count: 1_024))","build":"1","version":"1.0"}"#,
  ])
  func implausibleCopyCountsAsNone(copy: String) throws {
    let line = Data(#"{"app":\#(copy),"event":"opened","version":2}"#.utf8)
    let (event, sender) = try MessageCoding.decode(SessionEvent.self, sentFrom: line, as: .app)
    #expect(event == .opened)
    #expect(sender == nil)
  }

  /// Message and sender come from one decoding of the line: the message is built once, and the
  /// sender from the same object.
  @Test func messageAndSenderAreReadInOnePass() throws {
    let line = MessageCoding.line(for: CountedMessage(), sentBy: Self.app, as: .app)
    CountedMessage.decodings.withLock { $0 = 0 }

    let (_, sender) = try MessageCoding.decode(
      CountedMessage.self, sentFrom: line.dropLast(), as: .app)

    #expect(sender == Self.app)
    #expect(CountedMessage.decodings.withLock { $0 } == 1)
  }

  /// The path of an app is kept without symbolic links and without a slash at its end, so that
  /// the same app compares equal however it was reached.
  @Test func appPathIsResolvedAndPlain() throws {
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "copy-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
    let app = folder.appending(path: "Seamerge.app", directoryHint: .isDirectory)
    let link = folder.appending(path: "Link.app")
    try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: app)

    let throughLink = SeamergeCopy(version: "1", buildNumber: "1", app: link)
    let direct = SeamergeCopy(version: "1", buildNumber: "1", app: app)

    #expect(throughLink == direct)
    #expect(!direct.appPath.hasSuffix("/"))
    #expect(direct.appPath.hasSuffix("/Seamerge.app"))
  }
}

/// The copies a client was told of, in order.
private final class Answers: Sendable {
  private let recorded = Mutex<[SeamergeCopy?]>([])

  func record(_ copy: SeamergeCopy?) {
    recorded.withLock { $0.append(copy) }
  }

  var copies: [SeamergeCopy?] {
    recorded.withLock { $0 }
  }
}

/// A message that counts how often it is decoded.
private struct CountedMessage: Codable {
  static let decodings = Mutex(0)

  init() {}

  init(from decoder: any Decoder) throws {
    Self.decodings.withLock { $0 += 1 }
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(true, forKey: .counted)
  }

  private enum CodingKeys: String, CodingKey {
    case counted
  }
}
