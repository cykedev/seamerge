import ByteCompare
import Foundation
import ImageCompare
import MergeModel

/// How a window compares the files that it reads.
struct ReadingOptions {
  /// The comparison mode of text.
  var mode: ComparisonMode

  /// The rules for text that the comparison leaves out, as far as they are enabled.
  var ignoreRules: [IgnoreRule]

  /// How the bytes of the files that show them line up.
  var byteAlignment = ByteAlignment.insertedBytes

  /// The views that the user chose for files of the window, by their path; any other file shows as
  /// what it is.
  var chosenViews: [String: FileView] = [:]
}

/// The two files of a comparison as a window read them: their comparison as text, or the empty one
/// of files that are not text, with their images, their bytes or the reason why they cannot be
/// compared.
struct CollectedComparison {
  var session: Session
  var unavailable: UnavailableComparison?

  /// The images of files that are images, which the window shows in place of lines.
  var images: ImageSides?

  /// The bytes of files that are neither text nor images, or that the user wants to see so, which
  /// the window shows in place of lines.
  var hex: HexSides?

  /// The view that the files were read for, or `nil` for the one that suits what they are.
  var chosenView: FileView?

  /// How the pixels of the images differ, once the window compared them.
  var imageComparison: ImageComparison?

  /// When the window began to read the files, or `nil` if it did not read them.
  var readSince: Date?

  /// Reads `old` and `new`, the sides of the file at `path`, and compares them as `options` say:
  /// their text, or as images, or else their bytes with `compareBytes`; files that cannot be
  /// compared get an empty comparison that names them, and the reason. `report` hears the percents
  /// that a comparison of bytes has done; any other cannot tell.
  ///
  /// Where the user chose to see the file as hex, its bytes are compared whatever it is, and where
  /// as text, NUL bytes make it no less one.
  ///
  /// - Throws: ``SessionLoadingError/comparisonFailed`` if not even the empty comparison can be
  ///   made, or `CancellationError` if the task is cancelled while it compares bytes.
  init(
    old: SessionFile, new: SessionFile, at path: String, options: ReadingOptions,
    comparingBytesWith compareBytes: @escaping HexSides.Comparing = HexSides.standardComparing,
    reporting report: @escaping @Sendable (Int) -> Void = { _ in }
  ) async throws {
    readSince = Date()
    let view = options.chosenViews[path]
    chosenView = view
    do {
      session = try await Session.loadDiff(
        old: old, new: new, mode: options.mode, ignoring: options.ignoreRules,
        readingNULBytesAsText: view == .text)
    } catch {
      let unavailable = UnavailableComparison(old: old, new: new, reason: error)
      guard case .binaryFile = error else {
        session = try await unavailable.emptySession(mode: options.mode)
        self.unavailable = unavailable
        return
      }
      session = try await unavailable.emptySession(
        keepingLocations: true, mode: options.mode)
      let images = await ImageSides.read(old: old, new: new)
      guard images == nil || view == .hex else {
        self.images = images
        return
      }
      do {
        hex = try await HexSides.read(
          old: old, new: new, holding: images == nil ? nil : .images,
          alignment: options.byteAlignment, comparing: compareBytes, reporting: report)
      } catch let reason as SessionLoadingError {
        self.unavailable = UnavailableComparison(old: old, new: new, reason: reason)
      }
      return
    }
    if view == .hex {
      try await compareBytesOfLines(
        alignment: options.byteAlignment, with: compareBytes, reporting: report)
    }
  }

  /// Compares the bytes that the session, a comparison of text, holds of its files, which show in
  /// place of the lines then.
  ///
  /// - Throws: `CancellationError` if the task is cancelled meanwhile.
  mutating func compareBytesOfLines(
    alignment: ByteAlignment, with compare: @escaping HexSides.Comparing,
    reporting report: @escaping @Sendable (Int) -> Void
  ) async throws {
    hex = try await HexSides.read(
      linesOf: session, alignment: alignment, comparing: compare, reporting: report)
    chosenView = .hex
  }

  /// The same files as a window shows them that compares text in `mode`.
  ///
  /// A window takes its mode from the session in view, and so from the empty one of images and
  /// other files whose comparison does not depend on it.
  func inMode(_ mode: ComparisonMode) async throws(MergeModelError) -> CollectedComparison {
    guard session.options.mode != mode else { return self }
    var collected = self
    collected.session = try await session.recomputed(options: ComparisonOptions(mode: mode))
    return collected
  }

  /// A comparison made already: `session`, or why its files cannot be compared.
  init(session: Session, unavailable: UnavailableComparison?) {
    self.session = session
    self.unavailable = unavailable
  }
}
