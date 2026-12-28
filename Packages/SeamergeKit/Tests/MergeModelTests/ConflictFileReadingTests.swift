import Foundation
import MergeModel
import Testing

/// The sides of a file with conflict markers as they are read from disk: behind which links, and
/// why not.
@Suite(.timeLimit(.minutes(1)))
struct ConflictFileReadingTests {
  private static let conflict = "<<<<<<< HEAD\nb\n=======\na\n>>>>>>> f\n"

  /// Another program may put a link into the path of a file after the helper checked it, which is
  /// then not read; only a file that the user chose in the app may lie behind one.
  @Test func fileBehindALinkGivesItsSidesOnlyWhereTheUserChoseIt() async throws {
    try await Self.withFolder { folder in
      let elsewhere = folder.appending(path: "elsewhere", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
      try Data(Self.conflict.utf8).write(to: elsewhere.appending(path: "story.txt"))
      let checked = folder.appending(path: "checked")
      try FileManager.default.createSymbolicLink(
        atPath: checked.path, withDestinationPath: elsewhere.path)
      let file = checked.appending(path: "story.txt")

      await #expect(throws: ConflictFileError.self) {
        try await ConflictFile.read(file, checkedAt: file)
      }
      #expect(try await ConflictFile.read(file).a == Data("a\n".utf8))
    }
  }

  /// The helper read the file itself, whatever other names it has, so it gives its sides.
  @Test func fileWithAnotherNameGivesItsSides() async throws {
    try await Self.withFolder { folder in
      let file = folder.appending(path: "story.txt")
      try Data(Self.conflict.utf8).write(to: file)
      try FileManager.default.linkItem(at: file, to: folder.appending(path: "other.txt"))

      #expect(try await ConflictFile.read(file, checkedAt: file).b == Data("b\n".utf8))
    }
  }

  @Test func fileThatCannotBeReadOrHasNoConflictsSaysWhy() async throws {
    try await Self.withFolder { folder in
      let plain = folder.appending(path: "plain.txt")
      try Data("Title\n=======\n".utf8).write(to: plain)
      let gone = folder.appending(path: "gone.txt")

      for checked in [nil, plain] {
        await #expect(throws: ConflictFileError.noConflictMarkers) {
          try await ConflictFile.read(plain, checkedAt: checked)
        }
      }
      for checked in [nil, gone] {
        await #expect {
          try await ConflictFile.read(gone, checkedAt: checked)
        } throws: { error in
          if case ConflictFileError.unreadableFile = error { true } else { false }
        }
      }
    }
  }

  /// Runs `body` with a folder of its own, removed afterwards.
  private static func withFolder(_ body: (URL) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "ConflictFileReadingTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    try await body(folder)
  }
}
