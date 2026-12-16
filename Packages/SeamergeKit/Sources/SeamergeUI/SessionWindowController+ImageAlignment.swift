import AppKit

extension SessionWindowController {
  /// Lines up images of different sizes at their top-left corners.
  @objc func alignTopLeftCorners(_ sender: Any?) {
    align(.topLeft)
  }

  /// Lines up images of different sizes at their centers.
  @objc func alignCenters(_ sender: Any?) {
    align(.center)
  }

  /// Lines up the images as the segment of the footer that sends it says.
  @objc func chooseImageAlignment(_ sender: Any?) {
    guard let control = sender as? NSSegmentedControl,
      ImageAlignment.allCases.indices.contains(control.selectedSegment)
    else {
      updateFooter()
      return
    }
    align(ImageAlignment.allCases[control.selectedSegment])
  }

  /// Lines up images of different sizes as `alignment` says, from now on for every image of the
  /// window, keeps the divider of Swipe in the middle of the images until the user moved it, and
  /// says so.
  private func align(_ alignment: ImageAlignment) {
    guard canPerform(alignment.command), let images = phase.images,
      alignment != imageDisplay.alignment
    else {
      stateDidChange()
      return
    }
    imageDisplay.alignment = alignment
    images.alignment = alignment
    if images.showsDivider, let divider = images.divider, divider.handle.keepsToTheImages {
      divider.centerOnTheImages()
    }
    stateDidChange()
    presentation.announce(alignment.command.title)
  }
}
