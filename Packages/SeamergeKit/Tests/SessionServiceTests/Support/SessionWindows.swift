import AppKit
import SeamergeUI

/// Waits until the merge window of `controller` takes the commands of its lines, as it does once
/// the comparison of its files is ready and shown.
@MainActor
func waitUntilFilled(_ controller: SessionWindowController) async {
  let item = NSMenuItem(title: "", action: SessionCommand.toggleBase.action, keyEquivalent: "")
  while !controller.validateUserInterfaceItem(item) {
    await Task.yield()
  }
}

/// The height the header above the result of `window` takes, which grows by a line while it
/// says that Git no longer waits.
@MainActor
func resultHeaderHeight(in window: NSWindow) -> CGFloat? {
  func find(in view: NSView) -> NSView? {
    if String(describing: type(of: view)).contains("ResultHeaderView") {
      return view
    }
    return view.subviews.lazy.compactMap(find).first
  }
  return window.contentView.flatMap(find)?.fittingSize.height
}
