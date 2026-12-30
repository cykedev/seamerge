import AppKit
import FolderCompareTestSupport
import Foundation
import GitSupport
import MergeModel
import PaneKit
import Testing

@testable import ByteCompare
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

  /// The firmware aligned at its last change, then by offset, where the insertion and all after it
  /// are one change, and aligned again.
  @Test(arguments: Look.all)
  func choiceOfTheAlignmentIsPictured(look: Look) async throws {
    try await picture(.firmware, look: look, named: "hex-offset-1-aligned-\(look.name)") {
      $0.selectLastChange(nil)
    }
    try await picture(.firmware, look: look, named: "hex-offset-2-by-offset-\(look.name)") {
      $0.selectLastChange(nil)
      try await Self.compare(.compareByOffset, in: $0)
    }
    try await picture(.firmware, look: look, named: "hex-offset-3-back-\(look.name)") {
      $0.selectLastChange(nil)
      try await Self.compare(.compareByOffset, in: $0)
      try await Self.compare(.alignInsertedBytes, in: $0)
    }
  }

  @Test(arguments: [Look.light, .dark])
  func smallestWindowByOffsetIsPictured(look: Look) async throws {
    try await picture(
      .firmware, look: look, size: nil, named: "hex-offset-smallest-\(look.name)"
    ) { try await Self.compare(.compareByOffset, in: $0) }
  }

  @Test func offsetIsPicturedWithoutColorAndWithoutTransparency() async throws {
    try await picture(
      .firmware, look: .light,
      options: DisplayOptions(differentiatesWithoutColor: true, reducesTransparency: true),
      named: "hex-offset-without-color-and-transparency"
    ) {
      try await Self.compare(.compareByOffset, in: $0)
      $0.selectLastChange(nil)
    }
  }

  /// Files of more than a gigabyte, of which only the bytes in view are there.
  @Test(arguments: Look.all)
  func filesTooLargeToAlignArePictured(look: Look) async throws {
    let bytes = BinaryFiles.firmware()
    let changes = [5..<6, 0x340..<0x342].map { ByteChange(old: $0, new: $0) }
    let sides = HexSides(
      old: ByteSource(bytes.old), new: ByteSource(bytes.new),
      comparison: ByteComparison(
        changes: changes, oldCount: 1_200_000_000, newCount: 1_200_000_000, alignment: .offset,
        joinsNearbyChanges: false))
    try await picture(
      PendingHex { _ in .success(sides) }, look: look, named: "hex-too-large-\(look.name)")
  }

  /// Compares the bytes of the window of `controller` as `command` says, and waits for them.
  private static func compare(
    _ command: SessionCommand, in controller: SessionWindowController
  ) async throws {
    let hex = controller.phase.hex
    controller.tryToPerform(command.action, with: nil)
    try await Polling.until({ controller.phase.hex !== hex }, remaining: "the bytes")
    controller.window?.contentView?.layoutSubtreeIfNeeded()
  }

  /// Two large files: the window while it waits for their comparison, and while it compares them
  /// anew.
  @Test(arguments: Look.all)
  func progressIsPictured(look: Look) async throws {
    let opening = PendingHex { report in
      report(42)
      await Self.waitUntilCancelled()
      return .failure(.comparisonFailed)
    }
    let comparingAnew: HexSides.Comparing = { _, _, _, report in
      report(42)
      await Self.waitUntilCancelled()
      throw CancellationError()
    }
    func untilThePercentsShow(in controller: SessionWindowController) async throws {
      try await Polling.until(
        { controller.showsComparisonProgress && controller.comparisonProgress.percent == 42 },
        remaining: "the percents")
    }

    try await picture(
      opening, look: look, named: "hex-comparing-1-opening-\(look.name)", waitsForBytes: false,
      prepare: untilThePercentsShow)
    let bytes = Sample.firmware.bytes
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(
        old: bytes.old, new: bytes.new, label: Sample.firmware.label),
      context: Self.context(of: .firmware), options: Self.options(DisplayOptions(), in: look),
      compareBytes: comparingAnew)
    try await draw(
      controller, look: look, size: CGSize(width: 1280, height: 640),
      named: "hex-comparing-2-anew-\(look.name)"
    ) { controller in
      controller.compareByOffset(nil)
      try await untilThePercentsShow(in: controller)
    }
  }

  /// Returns once the task is cancelled, as a comparison without end.
  private nonisolated static func waitUntilCancelled() async {
    let (never, end) = AsyncStream.makeStream(of: Never.self)
    for await _ in never {}
    end.finish()
  }

  @Test(arguments: [Look.light, .dark])
  func fileThatKeepsChangingIsPictured(look: Look) async throws {
    try await picture(
      PendingHex { _ in .failure(.filesKeepChanging) }, look: look,
      named: "hex-keeps-changing-\(look.name)")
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
    prepare: @MainActor (SessionWindowController) async throws -> Void = { _ in }
  ) async throws {
    let bytes = sample.bytes
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(old: bytes.old, new: bytes.new, label: sample.label),
      context: Self.context(of: sample), options: Self.options(options, in: look))
    try await draw(controller, look: look, size: size, named: name, prepare: prepare)
  }

  /// Draws the window of the firmware in `look` that waits for `comparison`, once that is there
  /// unless `waitsForBytes` says otherwise, after `prepare`.
  private func picture(
    _ comparison: PendingHex, look: Look, named name: String,
    waitsForBytes: Bool = true,
    prepare: @MainActor (SessionWindowController) async throws -> Void = { _ in }
  ) async throws {
    let bytes = Sample.firmware.bytes
    let files = try BinaryFiles.comparison(
      old: bytes.old, new: bytes.new, label: Sample.firmware.label)
    let controller = try Windows.controller(
      for: try await files.emptySession(keepingLocations: true),
      content: .hex(comparison, of: files), context: Self.context(of: .firmware),
      options: Self.options(DisplayOptions(), in: look))
    if waitsForBytes {
      await controller.phase.filling?.value
    }
    try await draw(
      controller, look: look, size: CGSize(width: 1280, height: 640), named: name,
      prepare: prepare)
  }

  private static func context(of sample: Sample) -> SessionContext {
    SessionContext(
      difftool: DifftoolContext(
        path: sample.label, leftRole: .before, rightRole: .workingCopy,
        filePosition: FilePosition(number: 3, count: 12)))
  }

  /// `options` in the contrast of `look`, without movement.
  private static func options(_ options: DisplayOptions, in look: Look) -> DisplayOptions {
    var options = options
    options.increasesContrast = look.increasesContrast
    options.reducesMotion = true
    return options
  }

  /// Draws the window of `controller` in `look` at `size`, its least one for `nil`, after
  /// `prepare`.
  private func draw(
    _ controller: SessionWindowController, look: Look, size: CGSize?, named name: String,
    prepare: @MainActor (SessionWindowController) async throws -> Void
  ) async throws {
    let window = try #require(controller.window)
    defer { window.close() }
    Rendering.prepare(window, size: size ?? window.contentMinSize, appearance: look.appearance)
    controller.layout.placeDividers()
    controller.stateDidChange()
    try await prepare(controller)
    window.contentView?.layoutSubtreeIfNeeded()
    try Rendering.write(Rendering.bitmap(of: window), named: name)
  }
}
