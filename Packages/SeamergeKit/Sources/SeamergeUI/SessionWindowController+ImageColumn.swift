import AppKit
import MergeModel

extension SessionWindowController {
  /// Shows both images side by side as they are.
  @objc func showSideBySide(_ sender: Any?) {
    show(.sideBySide)
  }

  /// Lays the overlay over the changed pixels.
  @objc func showHighlight(_ sender: Any?) {
    show(.highlight)
  }

  /// Shows both images in one place across the divider.
  @objc func showSwipe(_ sender: Any?) {
    show(.swipe)
  }

  /// Shows one image at a time in one place.
  @objc func showToggle(_ sender: Any?) {
    show(.toggle)
  }

  /// Brightens the changed areas of the images and shades the rest faintly, for every image of
  /// the window, or shows the images as they are, and says which.
  @objc func toggleChangeSpotlight(_ sender: Any?) {
    guard canPerform(.toggleChangeSpotlight) else {
      stateDidChange()
      return
    }
    imageDisplay.showsSpotlight.toggle()
    phase.images?.showsSpotlight = imageDisplay.showsSpotlight
    stateDidChange()
    announceOutcome(of: .toggleChangeSpotlight)
  }

  /// Moves the divider of Swipe a step to the left, as the Left Arrow does on it.
  @objc func moveDividerLeft(_ sender: Any?) {
    moveDivider(by: -1)
  }

  /// Moves the divider of Swipe a step to the right, as the Right Arrow does on it.
  @objc func moveDividerRight(_ sender: Any?) {
    moveDivider(by: 1)
  }

  /// Moves the divider a step in `direction`, -1 to the left or 1 to the right, if it shows.
  private func moveDivider(by direction: CGFloat) {
    guard canPerform(direction < 0 ? .moveDividerLeft : .moveDividerRight),
      let handle = phase.images?.divider?.handle
    else { return }
    handle.step(by: direction, fine: false)
  }

  /// Shows the images as the choice of the toolbar that sends it says.
  @objc func chooseImageView(_ sender: Any?) {
    guard let group = sender as? NSToolbarItemGroup, let view = toolbar.imageView(chosenIn: group)
    else {
      stateDidChange()
      return
    }
    show(view)
  }

  /// Shows the images of the window as `view` shows them, from now on for every image of the
  /// window, and says so.
  func show(_ view: ImageView) {
    guard canPerform(view.command), let images = phase.images, view != shownImageView else {
      stateDidChange()
      return
    }
    let focused = focusedImageSide?.view
    let hadFocus = focused != nil || window?.firstResponder === images.divider?.handle
    let leading = images.panes[images.shownInColumn]
    imageDisplay.view = view
    arrangeImages(images, focus: false) {
      applyImageView(to: images)
    }
    if let leading {
      for pane in images.panes.values where pane !== leading {
        images.take(placeOf: leading, in: pane)
      }
    }
    if view == .swipe {
      images.divider?.centerOnTheImages()
    }
    // The focus stays on the image it was on while that image stays in view, else it goes to
    // the divider of Swipe or to the image in view.
    if hadFocus {
      let stays = view != .swipe && focused?.window != nil
      window?.makeFirstResponder(
        stays
          ? focused : view == .swipe ? images.divider?.handle : images.panes[images.shownInColumn])
    }
    showFocus()
    updateMinimumSize()
    stateDidChange()
    presentation.announce(view.command.title)
  }

  /// Whether the window can show its images as `view` shows them: Side by Side always, Highlight
  /// where pixels are compared, not for images of different sizes or too large to compare,
  /// Swipe and Toggle with two images of a comparison, which the divider stands between; with
  /// one image, there is no other to swipe or toggle to.
  func canShow(_ view: ImageView) -> Bool {
    guard let images = phase.images else { return false }
    switch view {
    case .sideBySide: return true
    case .highlight: return images.comparesPixels
    case .swipe, .toggle: return images.divider != nil && layout.hasSingleColumn
    }
  }

  /// The view in which the window shows its images, or `nil` while it shows none.
  var shownImageView: ImageView? {
    phase.images.map(effectiveView)
  }

  /// The view in which the window shows `images`: the one chosen, or where the chosen one cannot
  /// show them Side by Side, as for a new file in Highlight or a merge in Swipe; Highlight of
  /// images whose pixels are not compared gives way to Swipe, the view two images open in, where
  /// the window offers it.
  ///
  /// The choice stays, so that the next images of the window show in it again.
  private func effectiveView(of images: ImagePanes) -> ImageView {
    let chosen = imageDisplay.view
    if canShow(chosen) { return chosen }
    return chosen == .highlight && canShow(.swipe) ? .swipe : .sideBySide
  }

  /// Lays out `images` anew if the view they show in changed under them, as when Highlight gives
  /// way once their comparison finds them too large to compare.
  func followTheImageView(of images: ImagePanes) {
    let view = effectiveView(of: images)
    guard images.showsOverlay != (view == .highlight) || images.showsDivider != (view == .swipe)
    else { return }
    let hadFocus = focusedImageSide != nil
    arrangeImages(images, focus: false) {
      applyImageView(to: images)
    }
    if view == .swipe {
      images.divider?.centerOnTheImages()
    }
    if hadFocus, focusedImageSide == nil {
      window?.makeFirstResponder(
        view == .swipe ? images.divider?.handle : images.panes[images.shownInColumn])
    }
    showFocus()
    updateMinimumSize()
  }

  /// Lays out `images` as the view of the window shows them: side by side or in one place, with
  /// or without the overlay and the divider, and with the spotlight if the window shows it.
  func applyImageView(to images: ImagePanes) {
    let view = effectiveView(of: images)
    images.showsOverlay = view == .highlight
    images.showsDivider = view == .swipe
    images.showsSpotlight = imageDisplay.showsSpotlight
    let usesColumn = view.usesSingleColumn && layout.hasSingleColumn
    if layout.showsSingleColumn != usesColumn {
      layout.showsSingleColumn = usesColumn
    }
    images.showsInOnePlace = usesColumn
    layout.columnOffersSides = view == .toggle
    placeImagesInPanes(images)
    images.updateNavigators()
  }

  /// Shows the image of the other side in place of the one in Toggle, at once, at the same zoom
  /// and place, and says which side shows now.
  @objc func showOtherSide(_ sender: Any?) {
    guard canPerform(.showOtherSide), let images = phase.images else { return }
    showInColumn(.side(images.shownInColumn == .a ? .b : .a), of: images)
  }

  /// Shows in Toggle the side its header asks for, as View ▸ Show Other Side does.
  func showColumnImages(_ shown: ColumnImages) {
    guard canPerform(.showOtherSide), let images = phase.images, images.columnImages != shown
    else {
      // The control keeps showing what the column shows.
      showImageInfoInHeaders()
      return
    }
    showInColumn(shown, of: images)
  }

  /// Shows `shown` of `images` in the single column, at once, at the same zoom and place, keeps
  /// the focus in the column if it was there, and says what shows now.
  private func showInColumn(_ shown: ColumnImages, of images: ImagePanes) {
    guard case .side(let role) = shown else { return }
    let leaving = images.panes[images.shownInColumn]
    let hadFocus = window?.firstResponder === leaving
    images.shownInColumn = role
    images.move {
      placeImagesInPanes(images)
      layout.view.layoutSubtreeIfNeeded()
    }
    if let leaving, let coming = images.panes[role] {
      images.take(placeOf: leaving, in: coming)
    }
    if hadFocus {
      window?.makeFirstResponder(images.panes[role])
    }
    showFocus()
    let headline = presentation.headers[role]?.headline ?? ""
    presentation.announce(
      String(
        localized: "Showing \(headline)", bundle: .module,
        comment:
          "VoiceOver: the single column shows the image of a side now, such as Showing Later Version."
      ))
  }

  /// Puts each image of `images` in place of the pane of its side, and the single column what
  /// it shows of them: the image of one side, or both across the divider.
  func placeImagesInPanes(_ images: ImagePanes) {
    layout.showInPlaceOfThePanes(
      images.panes, column: images.columnImages, divider: images.divider)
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
    if !layout.showsSingleColumn || images.showsDivider,
      images.isCoupled || images.showsDivider,
      let other = images.panes[images.shownInColumn == .a ? .b : .a]
    {
      images.take(placeOf: shown, in: other)
    }
    if focus {
      window?.makeFirstResponder(shown)
    }
  }

  /// Lays the lines out again as the window shows text, after images, which a view of images may
  /// have shown in a single column.
  func restoreLineArrangement() {
    layout.columnOffersSides = false
    let usesColumn = presentation.lineArrangement == .singleColumn
    if layout.showsSingleColumn != usesColumn {
      layout.showsSingleColumn = usesColumn
    }
  }

  /// Whether the single column shows an image.
  var showsImageInSingleColumn: Bool {
    phase.images != nil && layout.showsSingleColumn
  }
}
