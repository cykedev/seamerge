import AppKit
import FolderCompareTestSupport
import Foundation
import GitSupport
import MergeModel
import RandomTestSupport

@testable import FolderCompare
@testable import SeamergeUI

/// Files that are neither text nor images.
@MainActor
enum BinaryFiles {
  /// `count` bytes that begin like a database and hold no text or image.
  static func database(_ count: Int) -> Data {
    var random = SplitMix64(seed: 117)
    return Data("SQLite format 3\0".utf8)
      + (16..<count).map { _ in UInt8.random(in: 0...255, using: &random) }
  }

  /// `bytes` changed in six places, the first at offset 0x1A40, and 4096 bytes longer.
  static func edited(_ bytes: Data) -> Data {
    var bytes = bytes
    for offset in stride(from: 0x1A40, to: 0x1A40 + 5 * 4096, by: 4096) {
      bytes[offset] ^= 1
    }
    return bytes + database(4096)
  }

  /// A database of weather stations before and after two were renamed and one moved: records of 64
  /// bytes, each with a name in plain text, behind a header page of zeros.
  static func stations() -> (old: Data, new: Data) {
    let names = [
      "Brocken", "Feldberg", "Fichtelberg", "Großer Arber", "Hohenpeißenberg", "Kahler Asten",
      "Wasserkuppe", "Zugspitze",
    ]
    func file(renaming: Bool) -> Data {
      var data = Data("SQLite format 3\0".utf8) + Data([0x10, 0, 1, 1, 0, 0x40, 0x20, 0x20])
      data += Data(count: 0x200 - data.count)
      for record in 0..<96 {
        var name = names[record % names.count]
        if renaming, record == 21 { name = "Kahler Berg." }
        if renaming, record == 70 { name = "Wasserkoppe" }
        let height = UInt16(truncatingIfNeeded: 700 + 37 * record)
        let row =
          Data([UInt8(record), 0x07, UInt8(name.utf8.count)]) + Data(name.utf8)
          + Data([UInt8(height >> 8), UInt8(height & 0xFF)])
          + Data([renaming && record == 40 ? 0x4B : 0x42, 0x4C, 0xCC, 0xCD])
        data += row + Data(count: 64 - row.count)
      }
      return data
    }
    return (file(renaming: false), file(renaming: true))
  }

  /// A firmware before and after 12 bytes were inserted, with a changed version, checksum and
  /// interval.
  static func firmware() -> (old: Data, new: Data) {
    var old = database(0x1200)
    old.replaceSubrange(0..<16, with: Data([0x7F, 0x53, 0x4E, 0x53, 1, 4, 0, 0]) + Data(count: 8))
    var new = old
    new[5] = 7
    new[0x340] ^= 0x18
    new[0x341] ^= 0x03
    new.replaceSubrange(0xE00..<0xE02, with: [0x01, 0x2C])
    new.insert(
      contentsOf: [0x5F, 0, 0x5F, 5, 0x5F, 0x0A, 0x5F, 0x0F, 0x5F, 0x14, 0x5F, 0x19], at: 0xAB0)
    return (old, new)
  }

  /// The comparison of files with the bytes `old` and `new` in a new folder, `nil` for the
  /// missing side of a new or a deleted file, both named `label`.
  static func comparison(
    old: Data?, new: Data?, label: String = "Data/catalog.sqlite"
  ) throws -> UnavailableComparison {
    let folder = try SampleImages.folder()
    func file(_ name: String, _ bytes: Data?) throws -> SessionFile {
      guard let bytes else { return SessionFile(url: URL(filePath: "/dev/null"), label: label) }
      let url = folder.appending(path: name)
      try bytes.write(to: url)
      return SessionFile(url: url, label: label)
    }
    let (oldFile, newFile) = (try file("old", old), try file("new", new))
    return UnavailableComparison(old: oldFile, new: newFile, reason: .binaryFile(newFile.url))
  }

  /// The file at place `number` of `count` in a collection, whose sides are those of
  /// `comparison`.
  static func collected(
    _ comparison: UnavailableComparison, path: String, number: Int, of count: Int
  ) -> CollectedFile {
    CollectedFile(
      old: comparison.old, new: comparison.new,
      difftool: DifftoolContext(
        path: path, leftRole: .before, rightRole: .workingCopy,
        filePosition: FilePosition(number: number, count: count)))
  }

  /// The files of a directory diff: a few text files and the database of the weather stations,
  /// with its index.
  static func commitWithDatabase() throws -> (files: [CollectedFile], database: Int) {
    let stations = stations()
    var files = try SampleCollections.commit(in: try SampleCollections.folder())
    let count = files.count + 1
    let database = collected(
      try comparison(old: stations.old, new: stations.new), path: "Data/catalog.sqlite",
      number: 1, of: count)
    files.insert(database, at: 0)
    return (files, 0)
  }

  /// The window of `comparison`, once it shows the bytes, laid out without a screen; it compares
  /// changed files anew with `compareBytes` once they are at rest, for which it waits with
  /// `pauseBetweenLooks`.
  static func window(
    of comparison: UnavailableComparison, context: SessionContext = SessionContext(),
    options: DisplayOptions = DisplayOptions(reducesMotion: true),
    settings: UserSettings = .private(),
    compareBytes: @escaping HexSides.Comparing = HexSides.standardComparing,
    pauseBetweenLooks: @escaping DiskWatch.Pause = {}, window: SessionWindow = SessionWindow()
  ) async throws -> SessionWindowController {
    let (old, new) = (comparison.old, comparison.new)
    let controller = try Windows.controller(
      for: try await comparison.emptySession(keepingLocations: true),
      content: .hex(
        PendingHex { await HexSides.reading(old: old, new: new, reporting: $0) }, of: comparison),
      context: context, options: options, settings: settings, compareBytes: compareBytes,
      pauseBetweenLooks: pauseBetweenLooks, window: window)
    await controller.phase.filling?.value
    controller.window?.contentView?.layoutSubtreeIfNeeded()
    return controller
  }

  /// Writes `bytes` over those from `offset` on into the file at `url`, as a database does, without
  /// putting another file in its place.
  static func write(_ bytes: Data, at offset: Int, into url: URL) throws {
    let handle = try FileHandle(forWritingTo: url)
    try handle.seek(toOffset: UInt64(offset))
    try handle.write(contentsOf: bytes)
    try handle.close()
  }
}
