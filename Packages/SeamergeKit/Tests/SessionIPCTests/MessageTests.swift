import Foundation
import SessionIPC
import Testing

struct MessageTests {
  @Test func mergeRequestSurvivesEncodingAndDecoding() throws {
    let request = SessionRequest.merge(
      .init(
        base: URL(filePath: "/tmp/base 1"),
        local: URL(filePath: "/tmp/ä/local"),
        remote: URL(filePath: "/tmp/%20/remote"),
        output: URL(filePath: "/repository/file.txt"),
        context: .init(
          operation: .rebase,
          remote: .init(
            name: .commit(abbreviatedHash: "1a2b3c4", subject: "Fix it", branch: "feature"),
            role: .yourCommit,
            commit: .init(
              hash: "1a2b3c4d5e6f708192a3b4c5d6e7f8091a2b3c4d", abbreviatedHash: "1a2b3c4",
              subject: "Fix it", authorName: "Ada",
              authorDate: Date(timeIntervalSince1970: 1_700_000_000))),
          local: .init(name: .reference("main"), role: .rebaseTarget),
          base: .init(name: .stash),
          rebaseProgress: .init(targetName: .reference("main"), commitNumber: 2, commitCount: 3),
          remainingConflictedFileCount: 4)))

    #expect(try roundTrip(request) == request)
  }

  @Test func mergeWithoutBaseOrContextSurvivesEncodingAndDecoding() throws {
    let request = SessionRequest.merge(
      .init(
        base: nil, local: URL(filePath: "/l"), remote: URL(filePath: "/r"),
        output: URL(filePath: "/o")))

    #expect(try roundTrip(request) == request)
  }

  @Test func diffRequestSurvivesEncodingAndDecoding() throws {
    let request = SessionRequest.diff(
      .init(
        left: URL(filePath: "/tmp/left"),
        right: URL(filePath: "/dev/null"),
        displayPath: "Sources/a b.swift",
        leftLabel: "HEAD",
        rightLabel: "working copy",
        context: .init(
          leftRole: .before, rightRole: .workingCopy,
          filePosition: .init(number: 3, count: 12))))

    #expect(try roundTrip(request) == request)
  }

  @Test(arguments: [
    SessionEvent.opened, .accepted, .closed(.saved), .closed(.cancelled),
    .rejected(.unsupportedVersion),
    .rejected(.malformedRequest), .rejected(.unsupportedRequest), .rejected(.quitting),
  ])
  func eventSurvivesEncodingAndDecoding(_ event: SessionEvent) throws {
    #expect(try roundTrip(event) == event)
  }

  @Test func collectedDiffSurvivesEncodingAndDecoding() throws {
    let request = SessionRequest.diff(
      .init(
        left: URL(filePath: "/tmp/git-blob-a/a.swift"), right: URL(filePath: "/repo/a.swift"),
        displayPath: "a.swift",
        context: .init(filePosition: .init(number: 2, count: 40)),
        origin: .init(repository: "/repo", run: .init(processID: 4711, startTime: 1_700_000_000))))

    #expect(try roundTrip(request) == request)
  }

  @Test func foldersSurviveEncodingAndDecoding() throws {
    for isFromGit in [true, false] {
      let request = SessionRequest.folders(
        .init(
          left: URL(filePath: "/tmp/git-difftool.x/left"),
          right: URL(filePath: "/tmp/git-difftool.x/right"), repository: URL(filePath: "/repo"),
          isFromGit: isFromGit))

      #expect(try roundTrip(request) == request)
    }
  }

  @Test func foldersOfAHelperThatDoesNotTellCountAsNamedByTheUser() throws {
    let folders = try JSONDecoder().decode(
      SessionRequest.Folders.self,
      from: Data(#"{"left":"/a","right":"/b","repository":"/repo"}"#.utf8))

    #expect(!folders.isFromGit)
    #expect(folders.repository == URL(filePath: "/repo"))
  }

  /// Versions up to 1.1.0 name no checked files, and read a request that names some as before.
  @Test func checkedFilesOfFoldersAreReadAndIgnoredByEarlierVersions() throws {
    /// The folders as 1.1.0 reads them.
    struct EarlierFolders: Decodable, Equatable {
      let left: String
      let right: String
      let repository: String?
      let isFromGit: Bool?
    }
    var folders = SessionRequest.Folders(
      left: URL(filePath: "/a"), right: URL(filePath: "/b"), repository: URL(filePath: "/repo"),
      isFromGit: true)
    for files in [nil, [], [URL(filePath: "/repo/ä b.txt"), URL(filePath: "/repo/c.txt")]] {
      folders.checkedFiles = files
      #expect(try roundTrip(folders) == folders)
      #expect(
        try JSONDecoder().decode(EarlierFolders.self, from: JSONEncoder().encode(folders))
          == EarlierFolders(left: "/a", right: "/b", repository: "/repo", isFromGit: true))
    }

    let earlier = #"{"left":"/a","right":"/b","repository":"/repo","isFromGit":true}"#
    let read = try JSONDecoder().decode(SessionRequest.Folders.self, from: Data(earlier.utf8))
    #expect(read.isFromGit)
    #expect(read.checkedFiles == nil)
    let relative = #"{"left":"/a","right":"/b","isFromGit":true,"checkedFiles":["c.txt"]}"#
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(SessionRequest.Folders.self, from: Data(relative.utf8))
    }
  }

  @Test func namesOfTheSidesOfFoldersGoAlongOnlyWhereGiven() throws {
    let unnamed = SessionRequest.Folders(left: URL(filePath: "/a"), right: URL(filePath: "/b"))
    var named = unnamed
    named.leftLabel = "Last release"
    named.rightLabel = "Line\tbreak\n"

    // Without names, the line is the one an app of an earlier version knows.
    #expect(try json(unnamed) == #"{"isFromGit":false,"left":"/a","right":"/b"}"#)
    #expect(
      try json(named)
        == #"{"isFromGit":false,"left":"/a","leftLabel":"Last release","right":"/b","#
        + #""rightLabel":"Line\tbreak\n"}"#)
    #expect(try roundTrip(named) == named)
    var leftOnly = unnamed
    leftOnly.leftLabel = "base"
    #expect(try roundTrip(leftOnly) == leftOnly)
  }

  @Test func foldersOfAHelperOfAnEarlierVersionNameNoSide() throws {
    let folders = try JSONDecoder().decode(
      SessionRequest.Folders.self,
      from: Data(#"{"isFromGit":false,"left":"/a","right":"/b"}"#.utf8))

    #expect(folders.leftLabel == nil)
    #expect(folders.rightLabel == nil)
  }

  @Test func acceptedEndsWithSuccess() throws {
    #expect(try json(SessionEvent.accepted) == #"{"event":"accepted","version":2}"#)
    #expect(SessionReply.accepted.exitStatus == 0)
    #expect(SessionReply.closed(.cancelled).exitStatus == 1)
  }

  @Test func eventsAreWrittenAsTheProtocolDescribesThem() throws {
    #expect(try json(SessionEvent.opened) == #"{"event":"opened","version":2}"#)
    #expect(
      try json(SessionEvent.closed(.saved))
        == #"{"event":"closed","exit":0,"outcome":"saved","version":2}"#)
    #expect(
      try json(SessionEvent.closed(.cancelled))
        == #"{"event":"closed","exit":1,"outcome":"cancelled","version":2}"#)
    #expect(
      try json(SessionEvent.rejected(.unsupportedRequest))
        == #"{"event":"rejected","reason":"unsupportedRequest","version":2}"#)
    #expect(
      try json(SessionEvent.rejected(.quitting))
        == #"{"event":"rejected","reason":"quitting","version":2}"#)
  }

  @Test func requestIsWrittenWithPlainPathsAndNamedFields() throws {
    let request = SessionRequest.merge(
      .init(
        base: nil, local: URL(filePath: "/a b/ä"), remote: URL(filePath: "/r"),
        output: URL(filePath: "/o"),
        context: .init(
          remote: .init(
            name: .reference("feature"), role: .incoming,
            commit: .init(
              hash: "1a2b3c4d", abbreviatedHash: "1a2b3c4", subject: "Add", authorName: "Ada",
              authorDate: Date(timeIntervalSince1970: 0))),
          base: .init(name: .stash))))

    #expect(
      try json(request)
        == #"{"merge":{"context":{"base":{"name":{"stash":{}}},"local":{},"#
        + #""remote":{"commit":{"abbreviatedHash":"1a2b3c4","authorDate":"1970-01-01T00:00:00Z","#
        + #""authorName":"Ada","hash":"1a2b3c4d","subject":"Add"},"name":{"reference":{"name":"feature"}},"#
        + #""role":"incoming"}},"local":"/a b/ä","output":"/o","remote":"/r"},"version":2}"#)
  }

  @Test func commitDateIsWrittenInISO8601WhateverTheEncoderSays() throws {
    let commit = SessionRequest.Commit(
      hash: "1", abbreviatedHash: "1", subject: "s", authorName: "a",
      authorDate: Date(timeIntervalSince1970: 1_700_000_000))
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .secondsSince1970

    let text = String(decoding: try encoder.encode(commit), as: UTF8.self)

    #expect(text.contains(#""authorDate":"2023-11-14T22:13:20Z""#))
  }

  @Test func eventOfAnotherVersionIsRefused() {
    #expect(throws: SessionError.unsupportedVersion(1)) {
      try decode(SessionEvent.self, from: #"{"event":"opened","version":1}"#)
    }
  }

  @Test func versionIsCheckedBeforeTheContent() {
    #expect(throws: SessionError.unsupportedVersion(0)) {
      try decode(SessionRequest.self, from: #"{"version":0}"#)
    }
  }

  @Test func messageWithoutVersionIsRefused() {
    #expect(throws: DecodingError.self) {
      try decode(SessionEvent.self, from: #"{"event":"opened"}"#)
    }
  }

  @Test func exitStatusThatContradictsTheOutcomeIsRefused() {
    #expect(throws: DecodingError.self) {
      try decode(
        SessionEvent.self, from: #"{"event":"closed","exit":0,"outcome":"cancelled","version":2}"#)
    }
  }

  @Test func relativePathIsRefused() {
    #expect(throws: DecodingError.self) {
      try decode(
        SessionRequest.self,
        from: #"{"diff":{"context":{"leftRole":"before","rightRole":"after"},"left":"a","#
          + #""right":"/b"},"version":2}"#)
    }
  }

  @Test(arguments: [
    #"{"version":2}"#,
    #"{"diff":{"context":{"leftRole":"before","rightRole":"after"},"left":"/a","right":"/b"},"#
      + #""merge":{"context":{"base":{},"local":{},"remote":{}},"local":"/l","output":"/o","#
      + #""remote":"/r"},"version":2}"#,
  ])
  func requestWithoutExactlyOneOperationIsRefused(_ json: String) {
    #expect(throws: DecodingError.self) { try decode(SessionRequest.self, from: json) }
  }

  @Test func mergeThatGitRunsSaysSoAndAnyOtherSaysNothing() throws {
    let url = { (path: String) in URL(filePath: path) }
    let byHand = SessionRequest.Merge(
      base: nil, local: url("/l"), remote: url("/r"), output: url("/o"))
    var fromGit = byHand
    fromGit.isRunByGit = true

    #expect(try !json(byHand).contains("runByGit"))
    #expect(try json(fromGit).contains(#""runByGit":true"#))
    #expect(try roundTrip(fromGit).isRunByGit)
    #expect(try !roundTrip(byHand).isRunByGit)
  }

  private func roundTrip<Message: Codable>(_ message: Message) throws -> Message {
    try JSONDecoder().decode(Message.self, from: JSONEncoder().encode(message))
  }

  private func json(_ message: some Encodable) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try encoder.encode(message), as: UTF8.self)
  }

  @discardableResult
  private func decode<Message: Decodable>(_ type: Message.Type, from json: String) throws -> Message
  {
    try JSONDecoder().decode(type, from: Data(json.utf8))
  }
}
