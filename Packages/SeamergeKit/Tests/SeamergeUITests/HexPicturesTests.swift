import AppKit
import FolderCompareTestSupport
import Foundation
import GitSupport
import MergeModel
import PaneKit
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Pictures of windows that show the bytes of files, for the review.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct HexPicturesTests {
  /// Files whose windows are pictured.
  enum Sample: String, CaseIterable {
    case database
    case firmware
    case archive
    case added
    case identical

    /// The bytes of the old and the new file.
    @MainActor var bytes: (old: Data?, new: Data?) {
      switch self {
      case .database: BinaryFiles.stations()
      case .firmware: BinaryFiles.firmware()
      case .archive:
        (BinaryFiles.database(4_000), Data(BinaryFiles.database(4_100).reversed()))
      case .added: (nil, BinaryFiles.stations().new)
      case .identical: (BinaryFiles.stations().old, BinaryFiles.stations().old)
      }
    }

    var label: String {
      switch self {
      case .database, .added, .identical: "Data/stations.sqlite"
      case .firmware: "Firmware/sensor.bin"
      case .archive: "Reports/report.zip"
      }
    }
  }

  @Test(arguments: Sample.allCases, Look.all)
  func filesArePictured(sample: Sample, look: Look) async throws {
    try await picture(sample, look: look, named: "hex-\(sample.rawValue)-\(look.name)")
  }

  @Test(arguments: [Sample.firmware, .archive], [Look.light, .dark])
  func smallestWindowIsPictured(sample: Sample, look: Look) async throws {
    try await picture(
      sample, look: look, size: nil, named: "hex-\(sample.rawValue)-smallest-\(look.name)")
  }

  @Test(arguments: [Look.light, .dark])
  func changesDifferWithoutColor(look: Look) async throws {
    try await picture(
      .firmware, look: look, options: DisplayOptions(differentiatesWithoutColor: true),
      named: "hex-without-color-\(look.name)"
    ) { controller in
      controller.selectNextChange(nil)
      controller.selectNextChange(nil)
    }
  }

  /// The database in a directory diff: the first change, then the last, both without a glide.
  @Test(arguments: [Look.light, .dark])
  func databaseBesideTheListIsPictured(look: Look) async throws {
    let commit = try BinaryFiles.commitWithDatabase()
    for (step, commands) in [("1-opened", 0), ("2-last-change", 2)] {
      try await Windows.picture(
        FileCollection(files: commit.files), look: look,
        options: DisplayOptions(reducesMotion: true),
        named: "hex-in-collection-\(step)-\(look.name)"
      ) { controller in
        controller.showFile(at: commit.database)
        await controller.fileLoad?.value
        for _ in 0..<commands {
          controller.selectNextChange(nil)
        }
      }
    }
  }

  /// Another app writes to the file on the right, whose rows stay empty until it is at rest.
  @Test(arguments: [Look.light, .dark])
  func fileThatIsBeingWrittenIsPictured(look: Look) async throws {
    let quiet = QuietTime()
    let old = BinaryFiles.database(600_000)
    let files = try BinaryFiles.comparison(
      old: old, new: BinaryFiles.edited(old), label: Sample.database.label)
    let controller = try await BinaryFiles.window(
      of: files, pauseBetweenLooks: { try await quiet.wait() })
    let window = try #require(controller.window)
    defer { window.close() }
    Rendering.prepare(
      window, size: CGSize(width: 1280, height: 640), appearance: look.appearance)
    controller.layout.placeDividers()
    controller.showAllLines(nil)
    try BinaryFiles.write(Data(repeating: 0xEE, count: 64), at: 500_000, into: files.new.url)
    controller.phase.hex?.panes[.a]?.scroll(toTopRow: 31_240)
    _ = try Rendering.bitmap(of: window)
    try await Polling.until(
      { controller.showsComparisonProgress }, remaining: "the word of the comparison")
    window.contentView?.layoutSubtreeIfNeeded()
    try Rendering.write(
      Rendering.bitmap(of: window), named: "hex-being-written-\(look.name)")
  }

  /// Draws the window of `sample` in `look`, at its least size for `nil`, after `prepare`.
  private func picture(
    _ sample: Sample, look: Look, options: DisplayOptions = DisplayOptions(),
    size: CGSize? = CGSize(width: 1280, height: 640), named name: String,
    prepare: (SessionWindowController) -> Void = { _ in }
  ) async throws {
    let bytes = sample.bytes
    var options = options
    options.increasesContrast = look.increasesContrast
    options.reducesMotion = true
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: bytes.old, new: bytes.new, label: sample.label),
      context: SessionContext(
        difftool: DifftoolContext(
          path: sample.label, leftRole: .before, rightRole: .workingCopy,
          filePosition: FilePosition(number: 3, count: 12))),
      options: options)
    let window = try #require(controller.window)
    defer { window.close() }
    Rendering.prepare(window, size: size ?? window.contentMinSize, appearance: look.appearance)
    controller.layout.placeDividers()
    controller.stateDidChange()
    prepare(controller)
    window.contentView?.layoutSubtreeIfNeeded()
    try Rendering.write(Rendering.bitmap(of: window), named: name)
  }
}
