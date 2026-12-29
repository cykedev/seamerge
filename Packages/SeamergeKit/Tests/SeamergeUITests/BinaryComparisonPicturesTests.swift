import AppKit
import FolderCompareTestSupport
import Foundation
import GitSupport
import MergeModel
import Testing

@testable import FolderCompare
@testable import SeamergeUI

/// Pictures of windows of files that are neither text nor images, for the review.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct BinaryComparisonPicturesTests {
  /// Files whose windows are pictured.
  enum Sample: String, CaseIterable {
    case changed
    case comparing
    case encrypted
    case identical
    case added
    case gone

    /// The bytes of the old and the new file.
    @MainActor var bytes: (old: Data?, new: Data?) {
      // The comparison of large files goes on long enough to say so.
      let database = BinaryFiles.database(self == .comparing ? 2_621_440 : 262_144)
      return switch self {
      case .changed, .gone: (database, BinaryFiles.edited(database))
      case .comparing, .encrypted: (database, Data(database.reversed()))
      case .identical: (database, database)
      case .added: (nil, database)
      }
    }
  }

  @Test(arguments: Look.all)
  func changedFileIsPictured(look: Look) async throws {
    try await picture(.changed, look: look, size: Self.size, named: "binary-changed-\(look.name)")
  }

  @Test(arguments: Sample.allCases.filter { $0 != .changed }, [Look.light, .dark])
  func otherFindingsArePictured(sample: Sample, look: Look) async throws {
    try await picture(
      sample, look: look, size: Self.size, named: "binary-\(sample.rawValue)-\(look.name)")
  }

  @Test(arguments: [Sample.changed, .encrypted], [Look.light, .dark])
  func smallestWindowOfAFileWithALongNameIsPictured(sample: Sample, look: Look) async throws {
    try await picture(
      sample, look: look, size: nil, named: "binary-\(sample.rawValue)-smallest-\(look.name)",
      label: "Data/customer-orders-archive-2026-with-all-attachments-and-invoices.sqlite")
  }

  /// A database among the text files of a directory diff.
  @Test(arguments: [Look.light, .dark])
  func changedFileBesideTheListIsPictured(look: Look) async throws {
    let bytes = Sample.changed.bytes
    var files = try SampleCollections.commit(in: try SampleCollections.folder())
    files.append(
      BinaryFiles.collected(
        try BinaryFiles.comparison(old: bytes.old, new: bytes.new), path: "Data/catalog.sqlite",
        number: files.count + 1, of: files.count + 1))
    let index = files.count - 1
    try await Windows.picture(
      FileCollection(files: files), look: look, named: "binary-in-collection-\(look.name)"
    ) { controller in
      controller.showFile(at: index)
      await controller.fileLoad?.value
      await controller.layout.unavailableView?.comparison?.value
    }
  }

  /// The longest name a file can have leaves the header and the footer free.
  @Test func smallestWindowOfAFileWithTheLongestNameIsPictured() async throws {
    try await picture(
      .encrypted, look: .light, size: nil, named: "binary-longest-name-smallest-light",
      label: String(repeating: "a long name ", count: 20) + "end.sqlite")
  }

  /// Draws the window of `sample` once it says how its files differ, or while it compares them.
  private func picture(
    _ sample: Sample, look: Look, size: CGSize?, named name: String,
    label: String = "Data/catalog.sqlite"
  ) async throws {
    let bytes = sample.bytes
    let unavailable = try BinaryFiles.comparison(old: bytes.old, new: bytes.new, label: label)
    if sample == .gone {
      try FileManager.default.removeItem(at: unavailable.new.url)
    }
    let context = SessionContext(
      difftool: DifftoolContext(
        path: label, leftRole: .before, rightRole: .workingCopy,
        filePosition: FilePosition(number: 3, count: 12)))
    let controller = try Windows.controller(
      for: try await unavailable.emptySession(), content: .unavailable(unavailable),
      context: context,
      options: DisplayOptions(increasesContrast: look.increasesContrast))
    let window = try #require(controller.window)
    defer { window.close() }
    Rendering.prepare(window, size: size ?? window.contentMinSize, appearance: look.appearance)
    controller.layout.placeDividers()
    controller.stateDidChange()
    let view = try #require(controller.layout.unavailableView)
    if sample == .comparing {
      try await Polling.until(
        { BinaryFiles.texts(of: view)[1] == "Comparing…" }, remaining: "the word of the comparison")
    } else {
      await view.comparison?.value
    }
    try Rendering.write(Rendering.bitmap(of: window), named: name)
  }

  private static let size = CGSize(width: 1280, height: 560)
}
