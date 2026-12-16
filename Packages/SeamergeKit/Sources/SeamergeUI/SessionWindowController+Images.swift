import AppKit
import ImageCompare
import MergeModel
import PaneKit

extension SessionWindowController {
  /// The commands that have an effect while the window shows images, as far as their
  /// requirements hold: zooming, arranging and coupling the panes, opening the file in an
  /// editor and showing the details of a side.
  static let commandsOfImages: Set<SessionCommand> = [
    .zoomIn, .zoomOut, .actualSize, .zoomToFit, .toggleScrollSynchronization, .showAlignedLines,
    .showConnectedSides, .showSingleColumn, .openInEditor, .showDetails,
  ]

  /// Shows `sides` in place of the lines of the files: each image in place of the pane of its
  /// side, fitted, while their pixels are compared, unless `comparison` tells already how they
  /// differ.
  func showImages(_ sides: ImageSides, compared comparison: ImageComparison? = nil) {
    let images = ImagePanes(
      sides: sides, colors: ImageColors(displayOptions),
      isCoupled: presentation.scrollSync.isEnabled, comparison: comparison)
    phase = .images(images)
    layout.showInPlaceOfThePanes(
      images.panes, columnRole: presentation.arrangement.trailingRole)
    takeImages(images)
  }

  /// Takes `images`, which the window shows now: hears when their comparison ends, compares
  /// them, and gives the focus to the image on the left if a pane of the window had it.
  func takeImages(_ images: ImagePanes) {
    images.delegate = self
    images.compare()
    guard let window else { return }
    let leading = images.panes[presentation.arrangement.leadingRole]
    window.initialFirstResponder = leading
    let focusIsInAPane =
      window.firstResponder === window
      || presentation.allPanes.contains {
        window.firstResponder === $0.documentView
      }
    if focusIsInAPane {
      window.makeFirstResponder(leading)
    }
  }

  /// The side whose image has the keyboard focus, with its image pane and the pane of its lines,
  /// whose header names it; in a single column, that pane.
  var focusedImageSide: (role: Role, view: ImagePaneView, pane: PaneView)? {
    guard let images = phase.images, let window else { return nil }
    for (role, view) in images.panes where window.firstResponder === view {
      let pane = layout.showsSingleColumn ? layout.columnPane : layout.sourcePane(role)
      return pane.map { (role, view, $0) }
    }
    return nil
  }

  /// Gives each header the facts of the image of its side, while the window shows images, and
  /// each image pane its name for VoiceOver.
  func showImageInfoInHeaders() {
    var headers = presentation.headers
    for role in Array(headers.keys) {
      headers[role]?.image = phase.images?.sides[role]?.info
    }
    presentation.show(headers)
    guard let images = phase.images else { return }
    for (role, view) in images.panes {
      guard let header = headers[role] else { continue }
      view.setAccessibilityLabel(
        [header.spokenName, header.spokenImageSummary].compactMap(\.self).joined(separator: ", "))
    }
  }

  /// Fits the images in their panes, as they are when they open.
  @objc func zoomToFit(_ sender: Any?) {
    guard canPerform(.zoomToFit), let images = phase.images else { return }
    images.fit()
    announceImageZoom(by: .zoomToFit)
  }

  /// Zooms the images as `command` asks, Zoom In, Zoom Out or Actual Size, and says so; tells
  /// whether the window shows images.
  func zoomImages(by command: SessionCommand) -> Bool {
    guard let images = phase.images else { return false }
    let focused = focusedImageSide?.view
    switch command {
    case .zoomIn:
      guard let magnification = images.zoomedIn(focused: focused) else { return true }
      images.zoom(to: magnification, focused: focused)
    case .zoomOut:
      guard let magnification = images.zoomedOut(focused: focused) else { return true }
      images.zoom(to: magnification, focused: focused)
    case .actualSize:
      guard images.canShowActualSize(focused: focused) else { return true }
      images.showActualSize(focused: focused)
    default:
      return true
    }
    announceImageZoom(by: command)
    return true
  }

  /// Tells VoiceOver how large the images show after `command`, as a share of their actual
  /// size, such as “Zoom In, 200 percent”.
  private func announceImageZoom(by command: SessionCommand) {
    guard let percent = phase.images?.percentOfActualSize(focused: focusedImageSide?.view) else {
      return
    }
    presentation.announce(
      String(
        localized: "\(command.title), \(percent) percent", bundle: .module,
        comment: "VoiceOver after a command that zooms images, such as Zoom In, 200 percent."))
  }
}

extension SessionWindowController: ImagePanesDelegate {
  /// Says how the images differ, and tells VoiceOver once the window shows; a window of several
  /// files keeps how they differ for when it shows them again.
  func imagePanesDidCompare(_ panes: ImagePanes) {
    if case .compared(let comparison) = panes.outcome, let collectionNavigator,
      let file = collectionNavigator.shownFile
    {
      collectionNavigator.keep(comparison, ofImagesOf: file)
    }
    sessionDidChange()
    stateDidChange()
    guard window?.isVisible == true, !panes.subtitle.isEmpty else { return }
    presentation.announce(panes.subtitle)
  }

  /// Says in place of the images that the image of `role` cannot be decoded in full, or for
  /// `nil` that the images cannot be compared, and tells VoiceOver once the window shows.
  func imagePanes(_ panes: ImagePanes, cannotShowImageOf role: Role?) {
    guard phase.images === panes else { return }
    let session = presentation.changes.session
    guard let old = Self.file(session.inputs.a), let new = Self.file(session.inputs.b) else {
      return
    }
    let url = role.flatMap { session.inputs[$0]?.url }
    let comparison = UnavailableComparison(
      old: old, new: new, reason: url.map(SessionLoadingError.undecodableImage) ?? .comparisonFailed
    )
    let hadFocus = focusedImageSide != nil
    phase = .unavailable(comparison)
    layout.showInPlaceOfTheLines(
      UnavailableComparisonView(
        title: comparison.title,
        message: comparison.message(in: collectionNavigator == nil ? context : SessionContext())))
    if hadFocus, let window {
      window.makeFirstResponder(collectionLayout?.fileList.tableView ?? window)
    }
    sessionDidChange()
    stateDidChange()
    guard window?.isVisible == true else { return }
    presentation.announce(comparison.title)
  }
}

extension SessionWindowController {
  /// Shows the images of the files anew if one of them changed on disk, as Open in Editor and
  /// another app may have saved it: reads both sides again, and keeps the image in view if its
  /// bytes are the same.
  ///
  /// Tells whether the window shows images, which it reloads so.
  func reloadChangedImages() async -> Bool {
    guard let images = phase.images else { return false }
    let session = presentation.changes.session
    guard let old = Self.file(session.inputs.a), let new = Self.file(session.inputs.b) else {
      return true
    }
    let reread = await ImageSides.read(old: old, new: new)
    guard phase.images === images else { return true }
    guard let reread else {
      // One side is no image any more, or cannot be read: the window says why, as it would
      // have when it opened.
      let comparison = UnavailableComparison(old: old, new: new, reason: .binaryFile(new.url))
      phase = .unavailable(comparison)
      layout.showInPlaceOfTheLines(
        UnavailableComparisonView(
          title: comparison.title,
          message: comparison.message(in: collectionNavigator == nil ? context : SessionContext()))
      )
      sessionDidChange()
      stateDidChange()
      return true
    }
    guard !reread.holdsTheSameFiles(as: images.sides) else { return true }
    collectionNavigator?.shownFileChangedOnDisk()
    let hadFocus = focusedImageSide != nil
    showImages(reread)
    if hadFocus, let leading = phase.images?.panes[presentation.arrangement.leadingRole] {
      window?.makeFirstResponder(leading)
    }
    sessionDidChange()
    stateDidChange()
    return true
  }
}
