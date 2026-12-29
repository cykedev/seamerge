import ByteCompare
import Foundation
import GitSupport
import MergeModel
import os

/// A comparison of two files that are neither text nor images, whose window says in how many
/// places their bytes differ and from which offset on.
struct BinaryComparison: Sendable {
  /// What the window says in place of the lines.
  struct Text: Sendable, Equatable {
    /// What it says first.
    var title: String

    /// How the files differ, or `nil` if they cannot be compared; empty until that is known, so
    /// that nothing moves once it is.
    var finding: String?

    /// What to do next, if there is anything.
    var message: String?
  }

  /// What comparing the files found out.
  enum Finding: Sendable, Equatable {
    /// There is no old file, and the new one has as many bytes.
    case added(byteCount: Int)

    /// There is no new file, and the old one had as many bytes.
    case deleted(byteCount: Int)

    /// The bytes of both files differ like this.
    case compared(ByteComparison)
  }

  /// Compares the bytes of the old and the new file.
  typealias Comparing = @Sendable (ByteSource, ByteSource) async throws -> ByteComparison

  /// How often files that another app writes to are compared anew before the window gives up.
  private static let maximumAttemptCount = 3

  /// The files, with why their lines cannot be shown.
  let files: UnavailableComparison

  /// What the window knows besides the files, which tells how to go on.
  let context: SessionContext

  /// Compares the bytes; it comes with the comparison, so that one can be made that holds while it
  /// is under way or meets a file that changes.
  var compareBytes: Comparing = { try await ByteComparison.compare($0, $1) }

  /// What the window says until the files are compared.
  var textWhileComparing: Text {
    Text(title: files.title, finding: "", message: nextStep)
  }

  /// Compares the files, away from the main actor, and returns what the window says then.
  ///
  /// Files that change meanwhile are compared anew. A file that cannot be read any more gives the
  /// reason, and so does one that goes on changing.
  ///
  /// - Throws: `CancellationError` if the task is cancelled.
  @concurrent
  func compare() async throws(CancellationError) -> Text {
    for _ in 1...Self.maximumAttemptCount {
      do {
        return text(for: try await finding())
      } catch ByteCompareError.changedWhileReading {
        continue
      } catch let error as CancellationError {
        throw error
      } catch let error as SessionLoadingError {
        return text(for: error)
      } catch {
        Self.logger.error("Cannot compare bytes: \(String(describing: error), privacy: .public)")
        return text(for: .comparisonFailed)
      }
    }
    return textOfFilesThatKeepChanging
  }

  /// What VoiceOver hears of `text`, which the window says once the files are compared: what is
  /// new in it.
  func spokenText(of text: Text) -> String {
    [text.title == files.title ? nil : text.title + ".", text.finding ?? text.message]
      .compactMap(\.self).joined(separator: " ")
  }

  /// What the window says once it knows `finding`.
  func text(for finding: Finding) -> Text {
    switch finding {
    case .added(let byteCount):
      let size = ByteComparison.sizeText(byteCount)
      return Text(
        title: files.title,
        finding: String(
          localized: "The file was added. It is \(size).", bundle: .module,
          comment:
            "Comparison window of a new file that is not text, with its size, such as 2.6 MB."
        ), message: nextStep)
    case .deleted(let byteCount):
      let size = ByteComparison.sizeText(byteCount)
      return Text(
        title: files.title,
        finding: String(
          localized: "The file was deleted. It was \(size).", bundle: .module,
          comment:
            "Comparison window of a deleted file that is not text, with its size, such as 2.6 MB."),
        message: nextStep)
    case .compared(let comparison) where comparison.changes.isEmpty:
      return Text(
        title: String(
          localized: "The files are identical", bundle: .module,
          comment: "Comparison window: two files that are not text have the same bytes."),
        finding: comparison.sizesText,
        message: UnavailableComparison.wayToTheNextFile(in: context))
    case .compared(let comparison):
      let finding = comparison.changesText + " " + comparison.sizesText
      return Text(
        title: files.title,
        finding: [finding, comparison.explanation].compactMap(\.self).joined(separator: "\n"),
        message: nextStep)
    }
  }

  /// What the window says if the files cannot be compared for `reason`.
  private func text(for reason: SessionLoadingError) -> Text {
    let comparison = UnavailableComparison(old: files.old, new: files.new, reason: reason)
    return Text(title: comparison.title, message: comparison.reasonText(in: context))
  }

  /// What the window says if another app writes to a file again and again.
  private var textOfFilesThatKeepChanging: Text {
    let reason = String(
      localized:
        "Another app keeps writing to the file. Compare it again once that app is done.",
      bundle: .module,
      comment: "Comparison window: a file changes again and again while it is read."
    )
    return Text(title: files.title, message: joinedWithTheWayOn(reason))
  }

  /// What to do to see the differences, and how to go on to the next file.
  private var nextStep: String {
    let step = String(
      localized: "Open the file in the app that made it.", bundle: .module,
      comment: "Comparison window: what to do with a file that is not text.")
    return joinedWithTheWayOn(step)
  }

  /// `text`, and how to go on to the next file if there is one.
  private func joinedWithTheWayOn(_ text: String) -> String {
    [text, UnavailableComparison.wayToTheNextFile(in: context)].compactMap(\.self)
      .joined(separator: " ")
  }

  /// Compares the bytes of the files.
  private func finding() async throws -> Finding {
    switch (try Self.bytes(of: files.old), try Self.bytes(of: files.new)) {
    case (nil, let new?): .added(byteCount: new.count)
    case (let old?, nil): .deleted(byteCount: old.count)
    case (let old?, let new?): .compared(try await compareBytes(old, new))
    case (nil, nil): throw SessionLoadingError.comparisonFailed
    }
  }

  /// The bytes of `file`, or `nil` for the missing side of a new or a deleted file.
  ///
  /// - Throws: ``SessionLoadingError/unreadableFile(_:)`` if they cannot be read.
  private static func bytes(of file: SessionFile) throws(SessionLoadingError) -> ByteSource? {
    if let contents = file.contents { return ByteSource(contents) }
    guard FileOrigin(url: file.url) != .missing else { return nil }
    do {
      return try ByteSource(contentsOf: file.url)
    } catch {
      logger.error(
        "Cannot read \(file.url.path(percentEncoded: false)): \(String(describing: error))")
      throw .unreadableFile(file.url)
    }
  }

  private static let logger = Logger(category: "SeamergeUI")
}
