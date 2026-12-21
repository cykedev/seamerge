import AppKit
import ImageCompare
import MergeModel
import PaneKit
import UniformTypeIdentifiers

extension SessionWindowController {
  /// The commands that have an effect while the window shows images, as far as their
  /// requirements hold: zooming, arranging and coupling the panes, drawing SVG files, opening
  /// the file in an editor and showing the details of a side.
  static let commandsOfImages: Set<SessionCommand> = [
    .zoomIn, .zoomOut, .actualSize, .zoomToFit, .toggleScrollSynchronization, .showAsImage,
    .openInEditor, .showDetails,
    .nextChange, .previousChange, .firstChange, .lastChange, .nextPane, .previousPane, .swapSides,
    .showOtherSide, .showSideBySide, .showHighlight, .showSwipe, .showToggle,
    .toggleChangeSpotlight, .moveDividerLeft, .moveDividerRight, .alignTopLeftCorners,
    .alignCenters, .compareExactPixels, .increaseTolerance, .decreaseTolerance,
  ]

  /// Shows `sides` in place of the lines of the files: each image in place of the pane of its
  /// side, fitted, while their pixels are compared, unless `comparison`, an exact comparison from
  /// before, tells already how they differ; the tolerance of the window applies to either.
  func showImages(_ sides: ImageSides, compared comparison: ImageComparison? = nil) {
    let images = ImagePanes(
      sides: sides, colors: imageColors,
      isCoupled: presentation.scrollSync.isEnabled,
      shownInColumn: presentation.arrangement.trailingRole,
      tolerance: imageDisplay.tolerance, alignment: imageDisplay.alignment,
      comparison: comparison)
    phase = .images(images)
    placeImages(images)
    takeImages(images)
  }

  /// Puts each image of `images` in place of the pane of its side, as the view of the window
  /// shows them, and keeps the focus on the image that had it.
  func placeImages(_ images: ImagePanes) {
    let focused = focusedImageSide?.view
    images.move {
      applyImageView(to: images)
      layout.view.layoutSubtreeIfNeeded()
    }
    if let focused, focused.window != nil {
      window?.makeFirstResponder(focused)
    }
  }

  /// What the toolbar counts while the window shows `images`: their changed areas and the current
  /// one, no changes where the pixels are the same, none above the tolerance where it leaves out
  /// every change, and nothing where they are not compared.
  static func count(of images: ImagePanes) -> SessionToolbar.Count {
    switch images.outcome {
    case .comparing: .waiting
    case .notCompared, .compared(.sizeChanged), .compared(.tooLarge): .nothing
    case .compared(.identical), .compared(.noVisibleChanges): .changes(current: nil, total: 0)
    case .compared(.changesWithinTolerance(let tolerance)): .changesWithinTolerance(tolerance)
    case .compared(.changed(let pixels)):
      .changes(current: images.changes?.current, total: pixels.areas.count)
    }
  }

  /// Takes `images`, which the window shows now: hears when their comparison ends, compares
  /// them, and gives the focus to the first image in view, from the left, if a pane of the
  /// window had it.
  func takeImages(_ images: ImagePanes) {
    images.delegate = self
    images.compare()
    guard let window else { return }
    let shown = presentation.arrangement.sourceRoles.compactMap { images.panes[$0] }.filter {
      $0.window != nil
    }
    let leading = shown.first { $0.image != nil } ?? shown.first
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
  /// whether a merge of images takes it as its result, and each image pane its name for
  /// VoiceOver.
  func showImageInfoInHeaders() {
    var headers = presentation.headers
    for role in Array(headers.keys) {
      headers[role]?.image = phase.images?.sides[role]?.info
      headers[role]?.resultChoice = imageMerge.map { $0.chosen == role ? .taken : .offered }
    }
    presentation.show(headers)
    guard let images = phase.images else { return }
    for (role, view) in images.panes {
      guard let header = headers[role] else { continue }
      view.setAccessibilityLabel(
        [header.spokenName, header.spokenImageSummary, header.spokenResultMark]
          .compactMap(\.self).joined(separator: ", "))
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

  /// Draws the SVG files of the window as images, or shows their text again, as the window
  /// shows them now.
  @objc func toggleImageView(_ sender: Any?) {
    guard canPerform(.showAsImage) else { return }
    if phase.images != nil {
      imageDisplay.showsDrawingsAsImages = false
      showTextOfDrawings()
    } else {
      imageDisplay.showsDrawingsAsImages = true
      drawShownFiles()
    }
  }

  /// Whether the window shows an SVG file, as text or as an image.
  var showsDrawing: Bool {
    if let images = phase.images {
      return images.sides.old?.isDrawing == true || images.sides.new?.isDrawing == true
    }
    guard case .ready = phase, presentation.changes.session.kind == .diff else { return false }
    return presentation.changes.session.inputs.values.contains { file in
      Self.isDrawingName(file.label) || file.url.map { Self.isDrawingName($0.path) } == true
    }
  }

  /// Whether the file name or path `name` ends in the extension of SVG files.
  private static func isDrawingName(_ name: String) -> Bool {
    let pathExtension = (name as NSString).pathExtension
    return UTType(filenameExtension: pathExtension)?.conforms(to: .svg) == true
  }

  /// Draws the files in view as images, if they are SVG documents, once they are drawn; files
  /// that cannot be drawn stay text, and so do files with copied changes that are not saved,
  /// which an image could not show.
  func drawShownFiles() {
    guard case .ready = phase, showsDrawing, changedSides.shownChanges == nil else { return }
    let session = presentation.changes.session
    imageDisplay.drawing?.cancel()
    imageDisplay.drawing = Task { [weak self] in
      let sides = await ImageSides.drawings(of: session)
      guard let self, !Task.isCancelled, case .ready = phase,
        presentation.changes.session.holdsTheSameFiles(as: session)
      else { return }
      guard let sides else {
        presentation.announce(
          String(
            localized: "Can’t draw this file", bundle: .module,
            comment: "VoiceOver: an SVG file cannot be drawn as an image and stays text."))
        NSSound.beep()
        return
      }
      showImages(sides)
      sessionDidChange()
      stateDidChange()
    }
  }

  /// Shows the text of the SVG files in view again, in place of their images.
  func showTextOfDrawings() {
    imageDisplay.drawing?.cancel()
    guard phase.images != nil else { return }
    let hadFocus = focusedImageSide != nil
    phase = .ready
    layout.showLinesAgain()
    restoreLineArrangement()
    if hadFocus, let pane = presentation.leadingPane {
      window?.makeFirstResponder(pane.documentView)
    }
    sessionDidChange()
    stateDidChange()
  }
}

extension SessionWindowController: ImagePanesDelegate {
  /// Shows in the footer how large the images show now.
  func imagePanesDidZoom(_ panes: ImagePanes) {
    guard phase.images === panes else { return }
    updateFooter()
  }

  /// Says how the images differ, and tells VoiceOver once the window shows; a window of several
  /// files keeps how they differ for when it shows them again.
  func imagePanesDidCompare(_ panes: ImagePanes) {
    if let comparison = panes.exactComparison, let collectionNavigator,
      let file = collectionNavigator.shownFile
    {
      collectionNavigator.keep(comparison, ofImagesOf: file)
    }
    if phase.images === panes {
      followTheImageView(of: panes)
    }
    sessionDidChange()
    stateDidChange()
    let subtitle = panes.subtitle(isRenamed: context.previousPath != nil)
    guard window?.isVisible == true, !subtitle.isEmpty else { return }
    presentation.announce(subtitle)
  }

  /// Says in place of the images that the image of `role` cannot be decoded in full, or for
  /// `nil` that the images cannot be compared, and tells VoiceOver once the window shows.
  func imagePanes(_ panes: ImagePanes, cannotShowImageOf role: Role?) {
    guard phase.images === panes else { return }
    if let imageMerge {
      showWhyTheImagesCannotShow(of: imageMerge.merge)
      return
    }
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
  /// Tells whether the window shows images of pixels, which it reloads so; SVG documents shown as
  /// images reload as text.
  func reloadChangedImages() async -> Bool {
    if let imageMerge {
      await reloadChangedImages(of: imageMerge.merge)
      return true
    }
    guard let images = phase.images, !images.sides.areDrawings else { return false }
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

extension SessionWindowController {
  /// Reads the images of `merge` anew and shows them if they changed, keeping the choice; says
  /// in their place why they cannot show if one of them is no image any more.
  private func reloadChangedImages(of merge: BinaryMerge) async {
    let images = phase.images
    let reread = await ImageSides.read(merge)
    guard phase.images === images, !hasFinished else { return }
    guard let reread else {
      showWhyTheImagesCannotShow(of: merge)
      return
    }
    if let images, reread.holdsTheSameFiles(as: images.sides) {
      return
    }
    let hadFocus = focusedImageSide != nil
    showImages(reread)
    if hadFocus, let leading = phase.images?.panes[presentation.arrangement.leadingRole] {
      window?.makeFirstResponder(leading)
    }
    sessionDidChange()
    stateDidChange()
  }

  /// Says in place of the images of `merge` that they cannot show, as the merge of any other
  /// binary file does; a side can still be chosen.
  private func showWhyTheImagesCannotShow(of merge: BinaryMerge) {
    let hadFocus = focusedImageSide != nil
    phase.images?.close()
    phase = .unavailable(
      UnavailableComparison(old: merge.a, new: merge.b, reason: .binaryFile(merge.output)))
    layout.showInPlaceOfTheLines(
      UnavailableComparisonView(title: merge.title, message: BinaryMerge.message))
    if hadFocus, let window {
      window.makeFirstResponder(window)
    }
    sessionDidChange()
    stateDidChange()
    guard window?.isVisible == true else { return }
    presentation.announce(merge.title)
  }
}

extension Session {
  /// Whether `other` compares the same files with the same bytes.
  fileprivate func holdsTheSameFiles(as other: Session) -> Bool {
    inputs.a.url == other.inputs.a.url && inputs.b.url == other.inputs.b.url
      && inputs.a.bytes == other.inputs.a.bytes && inputs.b.bytes == other.inputs.b.bytes
  }
}
