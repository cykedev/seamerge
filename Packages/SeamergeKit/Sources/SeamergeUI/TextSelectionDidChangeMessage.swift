import AppKit

/// The message that the selection of a text view changed, posted by the text view.
///
/// AppKit brings a message of its own for the notification only from macOS 27 on.
struct TextSelectionDidChangeMessage: NotificationCenter.MainActorMessage {
  typealias Subject = NSTextView

  static var name: Notification.Name { NSTextView.didChangeSelectionNotification }

  static func makeMessage(_ notification: Notification) -> Self? { Self() }
}
