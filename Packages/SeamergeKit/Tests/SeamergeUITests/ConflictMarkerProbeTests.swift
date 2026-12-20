import Foundation
import Testing
import TextBasics

@testable import SeamergeUI

/// The look for a whole conflict before a dropped file opens: it finds every conflict that the
/// rule of a marker line finds, in every encoding and however the file is cut into pieces, and
/// it reads a large file without markers cheaply.
@Suite(.serialized, .timeLimit(.minutes(1))) struct ConflictMarkerProbeTests {
  /// Texts with and without a whole conflict, those of the rule of a marker line among them.
  static let texts: [String] = [
    "<<<<<<< HEAD\nb\n=======\na\n>>>>>>> feature\n",
    "u\n<<<<<<< HEAD\nb\n||||||| 80d696f\nx\n=======\na\n>>>>>>> feature\nv\n",
    "<<<<<<<\n|||||||\nx\n=======\n>>>>>>>\n",
    "", "plain\ntext", "Title\n=======\n\nSubtitle\n|||||||\n>>>>>>> quote\n",
    " <<<<<<< HEAD\nb\n=======\na\n>>>>>>> x\n", "\t<<<<<<< HEAD\nb\n=======\na\n>>>>>>> x\n",
    "text <<<<<<< HEAD\nb\n=======\na\n>>>>>>> x\n", "<<<<<<<HEAD\nb\n=======\na\n>>>>>>> x\n",
    "<<<<<<< HEAD\n  =======\nb\n=======\n  >>>>>>> x\na\n>>>>>>> feature\n",
    "<<<<<<< HEAD\nb\n||||||| m\n<<<<<<<<< T1\nx\n=========\ny\n>>>>>>>>> T2\n=======\na\n"
      + ">>>>>>> feature\n",
    "<<<<<<<<< ours\nb\n=========\n=======\n>>>>>>>>> theirs\n",
    "<<<<<<< HEAD\r\nb\r\n=======\r\na\r\n>>>>>>> feature\r\n",
    "<<<<<<< HEAD\rb\r=======\ra\r>>>>>>> feature\r",
    "x\r<<<<<<< HEAD\rb\r=======\ra\r>>>>>>> feature",
    "<<<<<<< HEAD\nb\n=======\na\n>>>>>>> feature",
    "<<<<<<<  Updated upstream \t\nb\n=======\na\n>>>>>>> Stashed changes\n",
    "<<<<<<< a\nb\n=======\na\n", "x\n<<<<<<< a\nb\n>>>>>>> c\n",
    "<<<<<<< a\n<<<<<<< b\n=======\n>>>>>>> c\n", "<<<<<<< a\n=======\n||||||| b\n>>>>>>> c\n",
    "<<<<<<< stray\n>>>>>>> early\n<<<<<<< HEAD\nb\n=======\n||||||| late\n>>>>>>> f\n",
    "<<<<<<< a\n=======\n>>>>>>>>\n", "<<<<<<< a\n=======\n>>>>>>>x\n",
    String(repeating: "filler line\n", count: 40) + "<<<<<<< a\nb\n=======\nc\n>>>>>>> d\n",
    "<<<<<<< é\nb\n=======\nc\n>>>>>>> ü\n",
  ]

  /// The encodings a file is written in, each with its byte order mark if it has one.
  static let encodings: [(String, @Sendable (String) -> Data?)] = [
    ("UTF-8", { Data($0.utf8) }),
    ("UTF-8 with BOM", { Data([0xEF, 0xBB, 0xBF] + Array($0.utf8)) }),
    ("Windows-1252", { $0.data(using: .windowsCP1252) }),
    ("UTF-16", { $0.data(using: .utf16) }),
    ("UTF-16BE", { $0.data(using: .utf16BigEndian).map { Data([0xFE, 0xFF]) + $0 } }),
    ("UTF-32LE", { $0.data(using: .utf32LittleEndian).map { Data([0xFF, 0xFE, 0, 0]) + $0 } }),
    ("UTF-32BE", { $0.data(using: .utf32BigEndian).map { Data([0, 0, 0xFE, 0xFF]) + $0 } }),
  ]

  /// Whatever the encoding and the size of the pieces, the probe finds a conflict exactly where
  /// the rule of a marker line finds one in the whole text.
  @Test func probeFindsAConflictExactlyWhereTheRuleOfAMarkerLineFindsOne() throws {
    let folder = try Self.folder()
    defer { Self.remove(folder) }
    let file = folder.appending(path: "file.txt")
    for text in Self.texts {
      let expected = ConflictMarkup.firstConflictLabels(in: text) != nil
      for (name, encode) in Self.encodings {
        let bytes = try #require(encode(text), "\(name): \(text.debugDescription)")
        try bytes.write(to: file)
        for (pieceSize, firstStretch) in [(1, 1), (3, 2), (7, 16), (1 << 20, 64 << 10)] {
          let probe = ConflictMarkerProbe(pieceSize: pieceSize, firstStretch: firstStretch)
          #expect(
            try probe.holdsConflict(in: file, endingWhen: { false }) == expected,
            "\(name), pieces of \(pieceSize): \(text.debugDescription)")
        }
      }
    }
  }

  /// A NUL byte in the first 8 KiB makes a file binary, as a comparison takes it.
  @Test func binaryFileHoldsNoConflict() throws {
    let folder = try Self.folder()
    defer { Self.remove(folder) }
    let binary = folder.appending(path: "binary")
    try (Data([0]) + Data(Self.conflict.utf8)).write(to: binary)

    #expect(try !ConflictMarkerProbe().holdsConflict(in: binary, endingWhen: { false }))
  }

  /// A look that is over ends only after the first piece and the first stretch: a small file is
  /// looked at whole however late the look begins, a larger one goes its way without markers.
  @Test func lookThatIsOverStillLooksAtTheFirstPieceAndStretch() throws {
    let folder = try Self.folder()
    defer { Self.remove(folder) }
    let small = folder.appending(path: "small.txt")
    try Data(Self.conflict.utf8).write(to: small)
    let larger = folder.appending(path: "larger.txt")
    try Data((String(repeating: "filler line\n", count: 8) + Self.conflict).utf8).write(to: larger)
    let tiny = ConflictMarkerProbe(pieceSize: 8, firstStretch: 8)

    #expect(try ConflictMarkerProbe().holdsConflict(in: small, endingWhen: { true }))
    #expect(try ConflictMarkerProbe().holdsConflict(in: larger, endingWhen: { true }))
    #expect(try !tiny.holdsConflict(in: larger, endingWhen: { true }))
    #expect(try tiny.holdsConflict(in: larger, endingWhen: { false }))
  }

  /// A large text file without a line that opens a conflict is searched a piece at a time and
  /// never held or decoded whole: the memory of the process does not grow with the file.
  ///
  /// The file is sparse past its first 8 KiB of text, so that it takes no room on the disk.
  @MainActor @Test func largeFileWithoutMarkersIsSearchedInPieces() throws {
    let folder = try Self.folder()
    defer { Self.remove(folder) }
    let file = folder.appending(path: "large.log")
    let line = "2026-12-20 18:00:00 INFO request handled, nothing to report é\n"
    try Data(String(repeating: line, count: 8 << 10 / line.utf8.count + 1).utf8).write(to: file)
    let handle = try FileHandle(forWritingTo: file)
    try handle.truncate(atOffset: 150_000_000)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data("\n<<<<<<< never closed\n".utf8))
    try handle.close()
    let before = LargeFileRecorder.footprint()

    let holds = try ConflictMarkerProbe().holdsConflict(in: file, endingWhen: { false })

    let after = LargeFileRecorder.footprint()
    #expect(!holds)
    #expect(after.now - before.now < 16, "footprint grew by \(after.now - before.now) MB")
  }

  private static let conflict = "<<<<<<< a\nb\n=======\nc\n>>>>>>> d\n"

  private static func folder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "ConflictMarkerProbeTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  private static func remove(_ folder: URL) {
    do {
      try FileManager.default.removeItem(at: folder)
    } catch {
      Issue.record(error, "The files of the test could not be removed")
    }
  }
}
