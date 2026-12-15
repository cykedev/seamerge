package import Foundation
import os

/// The copy of text pasted from the clipboard, as the cache keeps it: a file in a folder of its
/// own, with the number of its lines and the time it was pasted.
package struct PastedTextCopy: Sendable, Hashable {
  /// The file that holds the text, in UTF-8.
  package let url: URL

  /// How many lines the text has; a last line without a line break counts.
  package let lineCount: Int

  /// When the text was pasted.
  package let date: Date

  private static let logger = Logger(category: "SessionStorage")

  /// Removes the copy with its folder.
  package func remove() {
    let folder = url.deletingLastPathComponent()
    guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { return }
    do {
      try FileManager.default.removeItem(at: folder)
    } catch {
      Self.logger.error("Cannot remove pasted text: \(error, privacy: .public)")
    }
  }
}
