import AppKit
import ImageCompare
import MergeModel
import os

/// What the image panes of a window tell the window.
@MainActor
protocol ImagePanesDelegate: AnyObject {
  /// The comparison of the pixels ended, which changes what the window says.
  func imagePanesDidCompare(_ panes: ImagePanes)

  /// The image of `role` cannot be decoded in full, or the images cannot be compared, for
  /// `nil`; the window says so in place of the images.
  func imagePanes(_ panes: ImagePanes, cannotShowImageOf role: Role?)
}

/// The two images of a comparison as a window shows them: a pane for each side, their zoom,
/// which starts fitted and stays so until the user zooms, the coupling of their zoom and
/// scrolling, and the comparison of their pixels, which runs once they show.
///
/// While the panes are coupled, both show the same pixel of their images at their top-left
/// corners at the same magnification, so that images of different sizes stand in the same scale
/// and their difference in size stays visible.
@MainActor
final class ImagePanes {
  /// How far the comparison of the pixels has come.
  enum Outcome: Equatable {
    /// The pixels are being compared.
    case comparing

    /// The pixels were compared.
    case compared(ImageComparison)

    /// The pixels are not compared, as when one side is missing.
    case notCompared
  }

  /// The images of both sides.
  let sides: ImageSides

  /// The pane of each side, by role.
  let panes: [Role: ImagePaneView]

  /// How far the comparison of the pixels has come.
  private(set) var outcome: Outcome {
    didSet { showChanges() }
  }

  /// The changed areas as changes of the window, once the pixels are compared and differ in
  /// areas, with the current one.
  private(set) var changes: ImageChanges?

  /// The glide to the change the panes jump to, while it is on its way.
  private(set) var glide: ImageGlide?

  /// Whether the images are fitted in their panes, which they stay as the panes change size,
  /// until the user zooms.
  private(set) var isFitted = true

  /// The side whose image the single column shows, which Show Other Side switches.
  var shownInColumn: Role

  /// Whether the panes zoom and scroll together.
  var isCoupled: Bool {
    didSet {
      guard isCoupled != oldValue else { return }
      if isFitted {
        fit()
      } else if isCoupled, let leading = shownPanes.first {
        follow(leading)
      }
    }
  }

  /// Receives the end of the comparison; the panes do not retain it.
  weak var delegate: (any ImagePanesDelegate)?

  /// Whether the panes went away: they compare and decode nothing more.
  private(set) var isClosed = false

  private var comparing: Task<Void, Never>?
  private var isFollowing = false

  /// Whether the window moves the panes, as into or out of the single column, during which
  /// neither follows the other nor fits anew.
  private var isMoving = false

  /// Creates the panes of `sides`, with the checkerboard and the outlines in `colors`, coupled if
  /// `isCoupled`, of which a single column shows the side of `shownInColumn`; with
  /// `comparison`, the outcome of an earlier comparison of the same files, which they do not
  /// compare again.
  init(
    sides: ImageSides, colors: ImageColors, isCoupled: Bool, shownInColumn: Role,
    comparison: ImageComparison? = nil
  ) {
    self.sides = sides
    self.isCoupled = isCoupled
    self.shownInColumn = shownInColumn
    panes = [
      .a: ImagePaneView(image: sides.old, role: .a, colors: colors),
      .b: ImagePaneView(image: sides.new, role: .b, colors: colors),
    ]
    outcome =
      if let comparison {
        .compared(comparison)
      } else {
        sides.old != nil && sides.new != nil ? .comparing : .notCompared
      }
    for pane in panes.values {
      pane.delegate = self
    }
    showChanges()
  }

  /// Takes the changed areas of the comparison as changes, none current, and outlines them.
  private func showChanges() {
    guard case .compared(.changed(let areas)) = outcome, let image = sides.old ?? sides.new else {
      changes = nil
      for pane in panes.values {
        pane.show(nil)
      }
      return
    }
    let changes = ImageChanges(
      areas: areas, pixelSize: image.info.pixelSize, scale: image.info.scale)
    self.changes = changes
    for pane in panes.values {
      pane.show(changes)
    }
  }

  /// Where the jumps of the Go menu lead from the current change; nowhere while the images have
  /// no changed areas.
  var navigation: BlockNavigation {
    changes?.navigation ?? BlockNavigation(isOpenConflict: [], current: nil)
  }

  /// The panes that show an image.
  private var shownPanes: [ImagePaneView] {
    [Role.a, .b].compactMap { panes[$0] }.filter { $0.image != nil && $0.window != nil }
  }

  /// Compares the pixels of both images, once, unless they were compared before.
  ///
  /// The delegate hears when it ends, or that they cannot be compared. The image of a new or a
  /// deleted file is decoded once in full instead, which tells whether it can be shown.
  func compare() {
    guard !isClosed, comparing == nil else { return }
    switch (sides.old, sides.new) {
    case (let old?, let new?):
      guard outcome == .comparing else { return }
      comparing = Task { [weak self] in
        let comparison: ImageComparison
        do {
          comparison = try await ImageComparison.compare(old.file, new.file)
        } catch is CancellationError {
          return
        } catch {
          Self.logger.error("Cannot compare the images: \(String(describing: error))")
          let role = await Self.undecodableRole(of: [.a: old, .b: new])
          guard let self, !Task.isCancelled else { return }
          outcome = .notCompared
          delegate?.imagePanes(self, cannotShowImageOf: role)
          return
        }
        // A comparison that ends before decoding has not seen whether the images are whole;
        // images too large to decode in full are checked subsampled.
        let subsampled: Bool? =
          switch comparison {
          case .sizeChanged: false
          case .tooLarge: true
          case .identical, .noVisibleChanges, .changed: nil
          }
        if let subsampled,
          let role = await Self.undecodableRole(of: [.a: old, .b: new], subsampled: subsampled)
        {
          guard let self, !Task.isCancelled else { return }
          outcome = .notCompared
          delegate?.imagePanes(self, cannotShowImageOf: role)
          return
        }
        guard let self, !Task.isCancelled else { return }
        outcome = .compared(comparison)
        delegate?.imagePanesDidCompare(self)
      }
    case (let image?, nil), (nil, let image?):
      let role: Role = sides.old == nil ? .b : .a
      comparing = Task { [weak self] in
        let decodes = await Self.decodesInFull(image)
        guard !decodes, let self, !Task.isCancelled else { return }
        delegate?.imagePanes(self, cannotShowImageOf: role)
      }
    case (nil, nil):
      return
    }
  }

  /// Whether `image` decodes in full, decoded away from the main actor.
  @concurrent
  private static func decodesInFull(_ image: ShownImage) async -> Bool {
    image.file.decodesInFull()
  }

  /// The side of `images` whose image does not decode in full, or `nil` if both do; with
  /// `subsampled`, as images too large to decode in full are checked.
  @concurrent
  private static func undecodableRole(
    of images: [Role: ShownImage], subsampled: Bool = false
  ) async -> Role? {
    [Role.a, .b].first { role in
      images[role].map { !$0.file.decodesInFull(subsampled: subsampled) } ?? false
    }
  }

  /// Waits for the comparison of the pixels to end.
  func waitForComparison() async {
    await comparing?.value
  }

  /// Stops comparing and decoding, as the panes go away.
  func close() {
    isClosed = true
    comparing?.cancel()
    glide?.stop()
    for pane in panes.values {
      pane.close()
    }
  }

  /// The zoom of `pane`: fitted to its own image, or while coupled to the larger of both in the
  /// smaller of the panes.
  private func zoom(of pane: ImagePaneView) -> ImageZoom? {
    guard let backingScale = pane.window?.backingScaleFactor else { return nil }
    guard isCoupled else {
      return ImageZoom(
        pixelSizes: [pane.pixelSize].compactMap(\.self), paneSize: pane.roomForImage,
        backingScale: backingScale)
    }
    let shown = shownPanes
    let rooms = shown.map(\.roomForImage)
    return ImageZoom(
      pixelSizes: shown.compactMap(\.pixelSize),
      paneSize: CGSize(
        width: rooms.map(\.width).min() ?? pane.roomForImage.width,
        height: rooms.map(\.height).min() ?? pane.roomForImage.height),
      backingScale: backingScale)
  }

  /// Fits the images in their panes, their top-left corners in view, and keeps them fitted.
  func fit() {
    glide?.stop()
    isFitted = true
    isFollowing = true
    defer { isFollowing = false }
    for pane in shownPanes {
      guard let zoom = zoom(of: pane) else { continue }
      pane.allowMagnifications(from: zoom.minimumMagnification, to: zoom.maximumMagnification)
      pane.show(magnification: zoom.fitMagnification, origin: Self.topLeft)
    }
  }

  /// The pane that the zoom commands start from: the one with the focus, else the first with an
  /// image.
  private func leadingPane(focused: ImagePaneView?) -> ImagePaneView? {
    focused.flatMap { shownPanes.contains($0) ? $0 : nil } ?? shownPanes.first
  }

  /// The magnification that Zoom In reaches from the pane with the focus, or `nil` if it is at
  /// the largest.
  func zoomedIn(focused: ImagePaneView?) -> CGFloat? {
    guard let pane = leadingPane(focused: focused), let zoom = zoom(of: pane) else { return nil }
    return zoom.zoomedIn(from: pane.magnification)
  }

  /// The magnification that Zoom Out reaches, or `nil` if the pane is at the smallest.
  func zoomedOut(focused: ImagePaneView?) -> CGFloat? {
    guard let pane = leadingPane(focused: focused), let zoom = zoom(of: pane) else { return nil }
    return zoom.zoomedOut(from: pane.magnification)
  }

  /// Whether the pane with the focus shows another size than Actual Size.
  func canShowActualSize(focused: ImagePaneView?) -> Bool {
    guard let pane = leadingPane(focused: focused), let zoom = zoom(of: pane) else { return false }
    return !ImageZoom.isSame(pane.magnification, as: zoom.actualSize)
  }

  /// How large the image of the pane with the focus shows, in percent of its actual size,
  /// rounded, or `nil` if no pane shows an image.
  func percentOfActualSize(focused: ImagePaneView?) -> Int? {
    guard let pane = leadingPane(focused: focused), let zoom = zoom(of: pane) else { return nil }
    return Int((pane.magnification / zoom.actualSize * 100).rounded())
  }

  /// Whether Zoom to Fit has an effect: the images are no longer fitted.
  var canFit: Bool {
    !isFitted
  }

  /// Zooms the pane with the focus to `magnification` around the middle of its view, and the
  /// other with it while they are coupled; the images are no longer fitted.
  func zoom(to magnification: CGFloat, focused: ImagePaneView?) {
    guard let pane = leadingPane(focused: focused) else { return }
    glide?.finish()
    isFitted = false
    pane.zoom(to: magnification)
    follow(pane)
  }

  /// Zooms the pane with the focus to Actual Size.
  func showActualSize(focused: ImagePaneView?) {
    guard let pane = leadingPane(focused: focused), let zoom = zoom(of: pane) else { return }
    self.zoom(to: zoom.actualSize, focused: pane)
  }

  /// Makes change `index` current and brings it to the middle of the panes, zoomed in until it
  /// fills at most half of the room for the image in either direction, never smaller than
  /// fitted; the panes glide there if `glides`, else they cut.
  ///
  /// Both panes show the change, coupled or not: the images have the same size where they
  /// differ in areas.
  func showChange(_ index: Int, focused: ImagePaneView?, glides: Bool) {
    guard var changes, changes.areas.indices.contains(index),
      let pane = leadingPane(focused: focused), let zoom = zoom(of: pane)
    else { return }
    changes.current = index
    self.changes = changes
    for each in panes.values {
      each.show(changes)
    }
    let area = changes.rect(of: index)
    let room = pane.roomForImage
    let filling = min(
      room.width * Self.shareOfRoom / max(area.width, 1),
      room.height * Self.shareOfRoom / max(area.height, 1))
    let end = ImageGlide.Place(
      magnification: zoom.magnification(showingAtMost: filling),
      center: CGPoint(x: area.midX, y: area.midY))
    glide?.stop()
    glide = nil
    isFitted = false
    guard glides else {
      show(end, leading: pane)
      return
    }
    for shown in shownPanes {
      shown.decode(toShowAt: end.magnification)
    }
    let start = ImageGlide.Place(magnification: pane.magnification, center: pane.visibleCenter)
    glide = ImageGlide(from: start, to: end, pacedBy: pane) { [weak self, weak pane] place in
      guard let self, let pane, !isClosed else { return }
      show(place, leading: pane)
    }
  }

  /// Shows `place` in `leading`, and in the other panes, coupled or not, what it shows.
  private func show(_ place: ImageGlide.Place, leading: ImagePaneView) {
    isFollowing = true
    defer { isFollowing = false }
    leading.show(magnification: place.magnification, center: place.center)
    for other in shownPanes where other !== leading {
      other.show(magnification: leading.magnification, origin: leading.visibleOrigin)
    }
  }

  /// Lets `move` move the panes, as into or out of the single column, without either following
  /// the other or fitting anew meanwhile, then fits them anew while they are fitted.
  func move(_ move: () -> Void) {
    glide?.finish()
    isMoving = true
    move()
    isMoving = false
    if isFitted {
      fit()
    }
  }

  /// Has `pane` show what `other` shows, the pane that it stands in place of now, unless the
  /// images are fitted.
  func take(placeOf other: ImagePaneView, in pane: ImagePaneView) {
    guard !isFitted else { return }
    pane.show(magnification: other.magnification, origin: other.visibleOrigin)
    follow(pane)
  }

  /// Has the other panes show what `pane` shows, while they are coupled.
  private func follow(_ pane: ImagePaneView) {
    guard isCoupled, !isFollowing, !isMoving else { return }
    isFollowing = true
    defer { isFollowing = false }
    for other in shownPanes where other !== pane {
      other.show(magnification: pane.magnification, origin: pane.visibleOrigin)
    }
  }

  /// The origin that puts the top-left corner of an image at the top-left of its pane: the
  /// smallest there is, which the pane moves to the start of its margin.
  private static let topLeft = CGPoint(x: -farAway, y: -farAway)

  /// A distance in pixels beyond the edge of any image.
  private static let farAway: CGFloat = 1e9

  /// The share of the room for the image that a change fills at most after a jump to it.
  private static let shareOfRoom: CGFloat = 0.5

  private static let logger = Logger(category: "SeamergeUI")
}

extension ImagePanes: ImagePaneViewDelegate {
  func imagePaneDidScroll(_ pane: ImagePaneView) {
    // The user scrolling while the panes glide takes over from the glide.
    if !isFollowing && !isMoving {
      glide?.stop()
    }
    follow(pane)
  }

  func imagePaneDidMagnify(_ pane: ImagePaneView) {
    glide?.stop()
    isFitted = false
    follow(pane)
  }

  func imagePaneDidResize(_ pane: ImagePaneView) {
    guard isFitted, !isFollowing, !isMoving else { return }
    fit()
  }

  func imagePane(_ pane: ImagePaneView, didChangeBackingScaleFrom oldScale: CGFloat) {
    guard !isClosed, let newScale = pane.window?.backingScaleFactor, newScale != oldScale else {
      return
    }
    if isFitted {
      fit()
    } else {
      // The image keeps its share of the actual size, which a pixel of the display sets.
      pane.zoom(to: pane.magnification * oldScale / newScale)
      follow(pane)
    }
  }

  func percentOfActualSize(of pane: ImagePaneView) -> Int? {
    percentOfActualSize(focused: pane)
  }

  func imagePaneCannotDecode(_ pane: ImagePaneView) {
    guard !isClosed, let role = panes.first(where: { $0.value === pane })?.key else { return }
    comparing?.cancel()
    delegate?.imagePanes(self, cannotShowImageOf: role)
  }
}
