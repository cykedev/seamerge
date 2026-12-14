import Foundation
import Testing
import TextIO

struct FileReplacementTests {
  /// An error that a test's own writing throws.
  struct WritingFailed: Error {}

  static func permissions(of url: URL) throws -> Int? {
    try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))[
      .posixPermissions] as? Int
  }

  static func setPermissions(_ permissions: Int, of url: URL) throws {
    try FileManager.default.setAttributes(
      [.posixPermissions: permissions], ofItemAtPath: url.path(percentEncoded: false))
  }

  static func fileNames(in directory: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
      .sorted()
  }

  @Test(arguments: [0o755, 0o751, 0o600])
  func bytesKeepThePermissionsOfTheFileTheyReplace(permissions: Int) throws {
    try withTemporaryDirectory { directory in
      let url = directory.appending(path: "script.sh")
      try Data("#!/bin/sh\necho old\n".utf8).write(to: url)
      try Self.setPermissions(permissions, of: url)

      try FileReplacement.replace(url, with: Data("#!/bin/sh\necho new\n".utf8))

      #expect(try Self.permissions(of: url) == permissions)
      #expect(try Data(contentsOf: url) == Data("#!/bin/sh\necho new\n".utf8))
    }
  }

  @Test func aCopiedFileTakesThePermissionsOfTheFileItReplacesNotOfItsSource() throws {
    try withTemporaryDirectory { directory in
      let source = directory.appending(path: "source.png")
      let url = directory.appending(path: "tool")
      try Data([0x89, 0x50, 0x4E, 0x47]).write(to: source)
      try Self.setPermissions(0o600, of: source)
      try Data([0x00]).write(to: url)
      try Self.setPermissions(0o755, of: url)

      try FileReplacement.replace(url) { try FileManager.default.copyItem(at: source, to: $0) }

      #expect(try Self.permissions(of: url) == 0o755)
      #expect(try Data(contentsOf: url) == Data([0x89, 0x50, 0x4E, 0x47]))
    }
  }

  @Test func aLinkStaysAndTheFileItLeadsToIsReplaced() throws {
    try withTemporaryDirectory { directory in
      let target = directory.appending(path: "target.txt")
      let link = directory.appending(path: "link.txt")
      try Data("old\n".utf8).write(to: target)
      try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

      try FileReplacement.replace(link, with: Data("new\n".utf8))

      #expect(
        try FileManager.default.destinationOfSymbolicLink(atPath: link.path(percentEncoded: false))
          == target.path(percentEncoded: false))
      #expect(try Data(contentsOf: target) == Data("new\n".utf8))
    }
  }

  @Test func finderTagsAndOtherExtendedAttributesStay() throws {
    try withTemporaryDirectory { directory in
      var url = directory.appending(path: "tagged.txt")
      try Data("old\n".utf8).write(to: url)
      var tags = URLResourceValues()
      tags.tagNames = ["Red", "Review"]
      try url.setResourceValues(tags)
      let name = "app.eiden.seamerge.test"
      let value = Array("kept".utf8)
      let setResult = url.withUnsafeFileSystemRepresentation {
        setxattr($0, name, value, value.count, 0, 0)
      }
      try #require(setResult == 0)

      try FileReplacement.replace(url, with: Data("new\n".utf8))

      url.removeAllCachedResourceValues()
      #expect(try url.resourceValues(forKeys: [.tagNamesKey]).tagNames == ["Red", "Review"])
      var readBack = [UInt8](repeating: 0, count: 16)
      let length = url.withUnsafeFileSystemRepresentation {
        getxattr($0, name, &readBack, readBack.count, 0, 0)
      }
      #expect(length >= 0 && Array(readBack.prefix(length)) == value)
      #expect(try Data(contentsOf: url) == Data("new\n".utf8))
    }
  }

  @Test func aMissingFileIsCreated() throws {
    try withTemporaryDirectory { directory in
      let url = directory.appending(path: "new.txt")

      try FileReplacement.replace(url, with: Data("Grüße\n".utf8))

      #expect(try Data(contentsOf: url) == Data("Grüße\n".utf8))
      #expect(try Self.fileNames(in: directory) == ["new.txt"])
    }
  }

  @Test func replacingLeavesNoOtherFileBehind() throws {
    try withTemporaryDirectory { directory in
      let url = directory.appending(path: "file.txt")
      try Data("old\n".utf8).write(to: url)

      try FileReplacement.replace(url, with: Data("new\n".utf8))

      #expect(try Self.fileNames(in: directory) == ["file.txt"])
    }
  }

  @Test func aFailureWhileWritingLeavesTheFileAsItWas() throws {
    try withTemporaryDirectory { directory in
      let url = directory.appending(path: "file.txt")
      try Data("old\n".utf8).write(to: url)
      try Self.setPermissions(0o640, of: url)

      #expect(throws: WritingFailed.self) {
        try FileReplacement.replace(url) { replacement in
          try Data("half of the n".utf8).write(to: replacement)
          throw WritingFailed()
        }
      }

      #expect(try Data(contentsOf: url) == Data("old\n".utf8))
      #expect(try Self.permissions(of: url) == 0o640)
      #expect(try Self.fileNames(in: directory) == ["file.txt"])
    }
  }

  @Test func aFailureWhileWritingCreatesNoMissingFile() throws {
    try withTemporaryDirectory { directory throws in
      let url = directory.appending(path: "new.txt")

      #expect(throws: WritingFailed.self) {
        try FileReplacement.replace(url) { _ in throw WritingFailed() }
      }

      #expect(try Self.fileNames(in: directory).isEmpty)
    }
  }
}
