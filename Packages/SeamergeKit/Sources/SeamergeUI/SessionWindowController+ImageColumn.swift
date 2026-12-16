import AppKit
import MergeModel

extension SessionWindowController {
  /// Shows the image of the other side in place of the one in the single column, at once, at
  /// the same zoom and place, and says which side shows now.
  @objc func showOtherSide(_ sender: Any?) {
    guard canPerform(.showOtherSide), let images = phase.images,
      let leaving = images.panes[images.shownInColumn]
    else { return }
    let hadFocus = window?.firstResponder === leaving
    images.shownInColumn = images.shownInColumn == .a ? .b : .a
    guard let coming = images.panes[images.shownInColumn] else { return }
    images.move {
      layout.showInPlaceOfThePanes(images.panes, columnRole: images.shownInColumn)
      layout.view.layoutSubtreeIfNeeded()
    }
    images.take(placeOf: leaving, in: coming)
    if hadFocus {
      window?.makeFirstResponder(coming)
    }
    showFocus()
    guard let header = presentation.headers[images.shownInColumn] else { return }
    presentation.announce(
      String(
        localized: "Showing \(header.headline)", bundle: .module,
        comment:
          "VoiceOver: the single column shows the image of a side now, such as Showing Later Version."
      ))
  }

  /// Has the image the single column shows lead after `arrange` arranged the panes anew: the
  /// other one, back side by side, stands where it stands while they are coupled; with
  /// `focus`, it takes the focus.
  func arrangeImages(_ images: ImagePanes, focus: Bool, by arrange: () -> Void) {
    images.move {
      arrange()
      layout.view.layoutSubtreeIfNeeded()
    }
    guard let shown = images.panes[images.shownInColumn] else { return }
    if !layout.showsSingleColumn, images.isCoupled,
      let other = images.panes[images.shownInColumn == .a ? .b : .a]
    {
      images.take(placeOf: shown, in: other)
    }
    if focus {
      window?.makeFirstResponder(shown)
    }
  }

  /// Whether Show Other Side has an effect: the single column shows the image of a side.
  var showsImageInSingleColumn: Bool {
    phase.images != nil && layout.showsSingleColumn
  }
}
