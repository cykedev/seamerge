import AppKit

/// The message that a menu sent the action of one of its items, for a click as for a key
/// equivalent, posted by the menu.
///
/// AppKit brings a message of its own for the notification only from macOS 27 on.
struct MenuDidSendActionMessage: NotificationCenter.MainActorMessage {
  typealias Subject = NSMenu

  static var name: Notification.Name { NSMenu.didSendActionNotification }

  static func makeMessage(_ notification: Notification) -> Self? { Self() }
}
