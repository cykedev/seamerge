import AppKit

/// The message that a menu is about to send the action of one of its items, for a click as for a
/// key equivalent, posted by the menu.
///
/// AppKit brings messages of its own for this notification and for the one below only from macOS 27
/// on.
struct MenuWillSendActionMessage: NotificationCenter.MainActorMessage {
  typealias Subject = NSMenu

  static var name: Notification.Name { NSMenu.willSendActionNotification }

  static func makeMessage(_ notification: Notification) -> Self? { Self() }
}

/// The message that a menu sent the action of one of its items.
struct MenuDidSendActionMessage: NotificationCenter.MainActorMessage {
  typealias Subject = NSMenu

  static var name: Notification.Name { NSMenu.didSendActionNotification }

  static func makeMessage(_ notification: Notification) -> Self? { Self() }
}
