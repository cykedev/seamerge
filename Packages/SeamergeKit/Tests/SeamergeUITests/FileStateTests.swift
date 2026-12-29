import Foundation
import Testing

@testable import SeamergeUI

/// What tells a file from the same one changed without reading it.
struct FileStateTests {
  /// Calls `body` with a file of a few bytes, last modified at `date`, in a folder of its own.
  private static func withFile(
    modifiedAt date: Date, _ body: (URL) throws -> Void
  ) throws {
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "FileStateTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let url = folder.appending(path: "file.txt")
    try write("one\n", to: url, modifiedAt: date)
    try body(url)
  }

  private static func write(_ text: String, to url: URL, modifiedAt date: Date) throws {
    try Data(text.utf8).write(to: url)
    try FileManager.default.setAttributes(
      [.modificationDate: date], ofItemAtPath: url.path(percentEncoded: false))
  }

  private static let date = Date(timeIntervalSinceReferenceDate: 800_000_000)

  @Test func fileLeftAloneHasTheSameState() throws {
    try Self.withFile(modifiedAt: Self.date) { url in
      #expect(FileState(of: url) == FileState(of: url))
      #expect(FileState(of: url)?.size == 4)
      #expect(FileState(of: url.appending(path: "missing")) == nil)
    }
  }

  /// As many bytes, written half a second later within the same second, or a second later.
  @Test(arguments: [0.5, 1])
  func fileWrittenAgainWithAsManyBytesHasAnotherState(delay: TimeInterval) throws {
    try Self.withFile(modifiedAt: Self.date) { url in
      let before = try #require(FileState(of: url))
      try Self.write("two\n", to: url, modifiedAt: Self.date + delay)
      #expect(FileState(of: url) != before)
    }
  }

  /// As many bytes with the same date in another file, as a tool that keeps dates puts in place.
  @Test func fileReplacedByAnotherOneOfTheSameSizeAndDateHasAnotherState() throws {
    try Self.withFile(modifiedAt: Self.date) { url in
      let before = try #require(FileState(of: url))
      let replacement = url.deletingLastPathComponent().appending(path: "replacement.txt")
      try Self.write("two\n", to: replacement, modifiedAt: Self.date)
      #expect(rename(replacement.path, url.path) == 0)
      #expect(FileState(of: url) != before)
    }
  }
}
