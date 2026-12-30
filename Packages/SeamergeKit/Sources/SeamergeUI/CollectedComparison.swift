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

  /// How the bytes of files that are neither text nor images line up.
  var byteAlignment = ByteAlignment.insertedBytes
}

/// The two files of a comparison as a window read them: their comparison as text, or the empty one
/// of files that are not text, with their images, their bytes or the reason why they cannot be
/// compared.
struct CollectedComparison {
  var session: Session
  var unavailable: UnavailableComparison?

  /// The images of files that are images, which the window shows in place of lines.
  var images: ImageSides?

  /// The bytes of files that are neither text nor images, which the window shows in place of
  /// lines.
  var hex: HexSides?

  /// How the pixels of the images differ, once the window compared them.
  var imageComparison: ImageComparison?

  /// When the window began to read the files, or `nil` if it did not read them.
  var readSince: Date?

  /// Reads `old` and `new` and compares them as `options` say: their text, or as images, or else
  /// their bytes with `compareBytes`; files that cannot be compared get an empty comparison that
  /// names them, and the reason. `report` hears the percents that a comparison of bytes has done;
  /// any other cannot tell.
  ///
  /// - Throws: ``SessionLoadingError/comparisonFailed`` if not even the empty comparison can be
  ///   made, or `CancellationError` if the task is cancelled while it compares bytes.
  init(
    old: SessionFile, new: SessionFile, options: ReadingOptions,
    comparingBytesWith compareBytes: @escaping HexSides.Comparing = HexSides.standardComparing,
    reporting report: @escaping @Sendable (Int) -> Void = { _ in }
  ) async throws {
    readSince = Date()
    do {
      session = try await Session.loadDiff(
        old: old, new: new, mode: options.mode, ignoring: options.ignoreRules)
    } catch {
      let unavailable = UnavailableComparison(old: old, new: new, reason: error)
      guard case .binaryFile = error else {
        session = try await unavailable.emptySession(mode: options.mode)
        self.unavailable = unavailable
        return
      }
      session = try await unavailable.emptySession(
        keepingLocations: true, mode: options.mode)
      images = await ImageSides.read(old: old, new: new)
      guard images == nil else { return }
      do {
        hex = try await HexSides.read(
          old: old, new: new, alignment: options.byteAlignment, comparing: compareBytes,
          reporting: report)
      } catch let reason as SessionLoadingError {
        self.unavailable = UnavailableComparison(old: old, new: new, reason: reason)
      }
    }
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
