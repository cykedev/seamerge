public import AppKit
import SwiftUI

/// Whether the app checks for new versions by itself, as the window Settings shows and changes
/// it; the app keeps it in step with its updater.
@MainActor
public protocol AutomaticUpdateSetting: AnyObject, Observable {
  /// Whether the app asks once a day whether a new version exists.
  var checksAutomatically: Bool { get set }
}

/// The window Settings, which the app menu opens, with three pages in its toolbar: General, the
/// form of how the code is drawn and how windows start, Ignored Text, the ignore rules, and
/// Images, the form of how the changes of images are drawn and how windows of images start.
@MainActor
public final class SettingsWindowController: NSWindowController {
  /// The settings the window shows and changes.
  public let settings: UserSettings

  /// The pages of the window.
  let tabs: SettingsTabViewController

  /// The page of the ignore rules.
  let ignoredText: IgnoredTextViewController

  /// The accessibility settings the window draws and turns its pages with.
  var displayOptions: DisplayOptions {
    didSet {
      tabs.reducesMotion = displayOptions.reducesMotion
      ignoredText.displayOptions = displayOptions
    }
  }

  /// Creates the window for `settings` and, if the app checks for updates, `updates`, which the
  /// page General shows in a group of its own below the others; it follows the accessibility
  /// settings of the system as they change.
  public convenience init(settings: UserSettings, updates: (any AutomaticUpdateSetting)? = nil) {
    self.init(settings: settings, updates: updates, displayOptions: .current(in: .shared))
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(accessibilityDisplayOptionsDidChange(_:)),
      name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
  }

  /// Creates the window for `settings` and `updates`, drawn with `displayOptions`, whatever the
  /// system's settings are.
  init(
    settings: UserSettings, updates: (any AutomaticUpdateSetting)?, displayOptions: DisplayOptions
  ) {
    self.settings = settings
    self.displayOptions = displayOptions
    let general = NSHostingController(
      rootView: SettingsView(
        settings: settings, fontFamilies: UserSettings.monospacedFamilies, updates: updates))
    general.sizingOptions = [.preferredContentSize]
    general.title = String(
      localized: "General", bundle: .module,
      comment: "Settings: the page of the font, new windows, merging and updates.")
    ignoredText = IgnoredTextViewController(settings: settings, displayOptions: displayOptions)
    let images = NSHostingController(rootView: ImageSettingsView(settings: settings))
    images.sizingOptions = [.preferredContentSize]
    images.title = String(
      localized: "Images", bundle: .module,
      comment:
        "Settings: the page of how the changes of images show and new windows of images start.")
    // The window takes the size of the page in view; with Reduce Motion, the pages cut.
    tabs = SettingsTabViewController(reducesMotion: displayOptions.reducesMotion)
    for (page, symbol) in [(general, "gearshape"), (ignoredText, "eye.slash"), (images, "photo")]
      as [(NSViewController, String)]
    {
      let item = NSTabViewItem(viewController: page)
      item.label = page.title ?? ""
      item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
      tabs.addTabViewItem(item)
    }
    let window = SettingsWindow(contentViewController: tabs)
    window.styleMask = [.titled, .closable]
    window.toolbarStyle = .preference
    window.isReleasedWhenClosed = false
    window.tabbingMode = .disallowed
    window.collectionBehavior.insert(.fullScreenNone)
    super.init(window: window)
    // The tab view controller takes the size of the form only once SwiftUI has measured it.
    window.setContentSize(general.view.fittingSize)
    window.center()
  }

  /// Settings windows are never archived.
  public required init?(coder: NSCoder) {
    nil
  }

  @objc private func accessibilityDisplayOptionsDidChange(_ notification: Notification) {
    displayOptions = .current(in: .shared)
  }
}

/// The window Settings, whose fields take text as typed, such as the pattern of an ignore rule.
private final class SettingsWindow: NSWindow {
  override func sendEvent(_ event: NSEvent) {
    if !typesTextOfFieldAsIs(event) {
      super.sendEvent(event)
    }
  }
}
