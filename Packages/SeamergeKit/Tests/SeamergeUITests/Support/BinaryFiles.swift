import AppKit
import Foundation
import GitSupport
import MergeModel
import RandomTestSupport

@testable import FolderCompare
@testable import SeamergeUI

/// Files that are neither text nor images, and what the windows of their comparisons say.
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
        path: path, filePosition: FilePosition(number: number, count: count)))
  }

  /// What `view` says, from the top.
  static func texts(of view: UnavailableComparisonView) -> [String] {
    fields(of: view).map(\.stringValue)
  }

  /// The fields of `view` that show, from the top.
  static func fields(of view: UnavailableComparisonView) -> [NSTextField] {
    descendants(of: view).compactMap { $0 as? NSTextField }.filter { !$0.isHidden }
  }

  private static func descendants(of view: NSView) -> [NSView] {
    view.subviews + view.subviews.flatMap(descendants)
  }
}
