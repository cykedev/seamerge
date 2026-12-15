import Foundation
import SessionStorage

/// Text pasted from the clipboard into a field of the sheet Compare Files, kept as a file so
/// that it is compared as one.
///
/// The text is fixed as it was pasted: later changes of the clipboard do not reach it. Its copy
/// lies in a folder of its own, which goes with the window that compares it, or with the sheet
/// if no window took it. Such a side is called Clipboard; it is never written, and no list of
/// recent comparisons keeps it.
public struct PastedText: Sendable, Hashable {
  /// The copy of the text that the cache keeps.
  let copy: PastedTextCopy

  /// The file that holds the text, in UTF-8.
  var url: URL {
    copy.url
  }

  /// The name of a side that holds pasted text.
  static var name: String {
    String(
      localized: "Clipboard", bundle: .module,
      comment: "The name of a side that holds text pasted from the clipboard.")
  }

  /// The name of the side in a header, a title and for VoiceOver: Clipboard, with the time it was
  /// pasted if `withTime`, which tells two such sides apart.
  func name(withTime: Bool) -> String {
    guard withTime else { return Self.name }
    return String(
      localized: "Clipboard \(time)", bundle: .module,
      comment:
        "The name of a side with text pasted from the clipboard while the other side holds such text as well, with the time it was pasted, such as Clipboard 14:32."
    )
  }

  /// What a field says below the name: the number of lines and the time it was pasted.
  var details: String {
    String(
      localized: "\(copy.lineCount) lines · \(time)", bundle: .module,
      comment: "Compare Files: below Clipboard in a field, such as 12 lines · 14:32.")
  }

  /// What VoiceOver says for a field that holds the text.
  var spokenValue: String {
    String(
      localized: "Clipboard, \(copy.lineCount) lines", bundle: .module,
      comment:
        "VoiceOver: a field with text pasted from the clipboard, such as Clipboard, 12 lines.")
  }

  private var time: String {
    copy.date.formatted(date: .omitted, time: .shortened)
  }

  /// Removes the copy of the text with its folder.
  func remove() {
    copy.remove()
  }
}
