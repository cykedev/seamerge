import Foundation
import Testing

@testable import MergeModel

/// A file that is opened only by a path without links, and copied as it was opened.
@Suite(.timeLimit(.minutes(1)))
struct LinkFreeFileTests {
  /// A link as the file itself or anywhere in its path, a folder and a pipe, which would hold up
  /// the app until someone writes to it.
  @Test(arguments: ["link.txt", "alias/a.txt", "real", "pipe"])
  func onlyARegularFileByAPathWithoutLinksIsOpened(path: String) throws {
    try Self.withFolder { folder in
      #expect(throws: LinkFreeFile.OpeningError.self) {
        _ = try LinkFreeFile(at: folder.appending(path: path)).size
      }
      let size = try LinkFreeFile(at: folder.appending(path: "real/a.txt")).size
      #expect(size == 4)
    }
  }

  @Test func missingFileSaysWhy() throws {
    try Self.withFolder { folder in
      do {
        _ = try LinkFreeFile(at: folder.appending(path: "gone.txt")).size
        Issue.record("A file that is not there was opened")
      } catch let error as LinkFreeFile.OpeningError {
        #expect(error.reason == String(cString: strerror(ENOENT)))
      }
    }
  }

  /// Once it is open, the file is read and copied whatever its path leads to by then; a copy,
  /// made where the file system makes no clone, as across volumes, keeps the permissions.
  @Test func openFileIsReadAndCopiedWhateverItsPathLeadsToByThen() throws {
    try Self.withFolder { folder in
      let source = folder.appending(path: "real/a.txt")
      try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: source.path)
      let cloned = try LinkFreeFile(at: source)
      let copied = try LinkFreeFile(at: source)
      let read = try LinkFreeFile(at: source)
      try FileManager.default.moveItem(
        at: folder.appending(path: "real"), to: folder.appending(path: "former"))
      try FileManager.default.createDirectory(
        at: folder.appending(path: "real"), withIntermediateDirectories: true)
      try Data("another file\n".utf8).write(to: source)
      let (clone, copy) = (folder.appending(path: "clone"), folder.appending(path: "copy"))

      let contents = try read.contents()
      #expect(contents == Data("old\n".utf8))
      try copied.copy(to: copy)
      // Whether there is a clone is up to the file system of the temporary folder.
      for made in cloned.clone(to: clone) ? [clone, copy] : [copy] {
        #expect(try String(contentsOf: made, encoding: .utf8) == "old\n")
        let attributes = try FileManager.default.attributesOfItem(atPath: made.path)
        #expect(attributes[.posixPermissions] as? Int == 0o640)
      }
    }
  }

  @Test func fileWithAHardLinkHasOtherNames() throws {
    try Self.withFolder { folder in
      let file = folder.appending(path: "real/a.txt")
      let alone = try LinkFreeFile(at: file).hasOtherNames
      try FileManager.default.linkItem(at: file, to: folder.appending(path: "real/b.txt"))
      let linked = try LinkFreeFile(at: file).hasOtherNames

      #expect(!alone)
      #expect(linked)
    }
  }

  /// A link that leads nowhere in the place of a copy would make the file elsewhere.
  @Test func neitherCloneNorCopyFollowsALinkAtItsPlace() throws {
    try Self.withFolder { folder in
      let place = folder.appending(path: "copy")
      let elsewhere = folder.appending(path: "elsewhere.txt")
      try FileManager.default.createSymbolicLink(at: place, withDestinationURL: elsewhere)
      let file = try LinkFreeFile(at: folder.appending(path: "real/a.txt"))

      let isCloned = file.clone(to: place)
      #expect(throws: POSIXError.self) { try file.copy(to: place) }

      #expect(!isCloned)
      #expect(!FileManager.default.fileExists(atPath: elsewhere.path))
    }
  }

  /// Runs `body` with a folder that holds the file real/a.txt, the links link.txt and alias to
  /// the file and its folder, and a pipe, and that goes afterwards.
  private static func withFolder(_ body: (URL) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "LinkFreeFileTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(
      at: folder.appending(path: "real"), withIntermediateDirectories: true)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    try Data("old\n".utf8).write(to: folder.appending(path: "real/a.txt"))
    for (link, target) in [("link.txt", "real/a.txt"), ("alias", "real")] {
      try FileManager.default.createSymbolicLink(
        atPath: folder.appending(path: link).path, withDestinationPath: target)
    }
    try #require(mkfifo(folder.appending(path: "pipe").path, 0o600) == 0)
    try body(folder)
  }
}
