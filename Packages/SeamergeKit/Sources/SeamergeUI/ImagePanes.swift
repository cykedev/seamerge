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

  /// The panes zoomed, which changes how large the footer says the images show.
  func imagePanesDidZoom(_ panes: ImagePanes)
}

/// The two images of a comparison, or those of a merge, as a window shows them: a pane for each
/// side, their zoom, which starts fitted and stays so until the user zooms, the coupling of their
/// zoom and scrolling, and the comparison of their pixels, which runs once they show.
///
/// The images of a comparison are compared with each other; the newer one lays an overlay over the
/// changed pixels, and both light the current change. Each side of a merge is compared with the
/// base, and its pane lays the overlay over what it changed;
/// a merge without a base compares its sides as a comparison does.
///
/// While the panes are coupled, and while they show in one place, the images lie in a frame they
/// share, as wide as the widest and as tall as the tallest of them, each at its top-left corner or
/// at its center as the alignment says; all show the same pixel of that frame at their top-left
/// corners at the same magnification, so that images of different sizes stand in the same scale
/// and their difference in size stays visible. Where the frame is smaller than a pane, it stands
/// in the middle of the pane, as a fitted image does.
///
/// While an image is zoomed beyond its pane, a navigator in the top-right corner shows the whole
/// image and where the pane stands: one for panes that show together, at the right, and one for
/// each pane that zooms on its own.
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

  /// Two images whose pixels are compared, and the panes that highlight where they differ.
  struct Pairing: Equatable {
    /// The image that the other is compared with: the older one, or the base of a merge.
    let from: Role

    /// The image compared with it, whose pane lays the overlay over the changed pixels.
    let to: Role

    /// The sides whose panes show the changes: the light around the current one, and the
    /// changes for VoiceOver.
    let highlighted: [Role]
  }

  /// The images of the sides.
  let sides: ImageSides

  /// The pane of each side, by role.
  let panes: [Role: ImagePaneView]

  /// The images whose pixels are compared: none if a side is missing, one pairing for a
  /// comparison, and for a merge with a base one for each side.
  let pairings: [Pairing]

  /// How far the comparison of the pixels of each pairing has come, in the order of
  /// ``pairings``, with the tolerance applied; one outcome, ``Outcome/notCompared``, where
  /// nothing is compared.
  private(set) var outcomes: [Outcome] {
    didSet { showChanges() }
  }

  /// The exact comparison of each pairing, once it ended, from which the outcome at any
  /// tolerance follows; `nil` while it is under way or failed.
  private var exactComparisons: [ImageComparison?]

  /// The exact comparison of the only pairing of a comparison, which a window of several files
  /// keeps for when it shows the images again, whatever the tolerance.
  var exactComparison: ImageComparison? {
    exactComparisons.first ?? nil
  }

  /// How far the comparison of the pixels has come: that of the first pairing, the only one of
  /// a comparison.
  var outcome: Outcome {
    outcomes[0]
  }

  /// The changed areas as changes of the window, with the current one, once the pixels of the
  /// only pairing are compared and differ in areas; images of a merge with a base, compared in
  /// two pairings, have none to step through.
  private(set) var changes: ImageChanges?

  /// The glide to the change the panes jump to, while it is on its way.
  private(set) var glide: ImageGlide?

  /// Whether the images are fitted in their panes, which they stay as the panes change size,
  /// until the user zooms.
  private(set) var isFitted = true

  /// The side whose image the single column shows, which Show Other Side switches, and which
  /// leads while the column shows the divider.
  var shownInColumn: Role

  /// Whether the single column shows both images across the divider, in place of the image of
  /// one side; the images then zoom and scroll together, whether or not the panes side by side
  /// are coupled.
  var showsDivider = false {
    didSet {
      guard showsDivider != oldValue else { return }
      arrangeFrames()
    }
  }

  /// Whether the images show in one place, in the single column, one at a time or across the
  /// divider; they then zoom and scroll together, whether or not the panes side by side are
  /// coupled.
  var showsInOnePlace = false {
    didSet {
      guard showsInOnePlace != oldValue else { return }
      arrangeFrames()
    }
  }

  /// How images of different sizes line up while they show together.
  var alignment: ImageAlignment {
    didSet {
      guard alignment != oldValue else { return }
      arrangeFrames()
    }
  }

  /// Whether the pixels of the images are compared, or being compared.
  ///
  /// They are where some pairing holds two images of the same size that were not found too large
  /// to compare, or that cannot be decoded. Only then do the spotlight and the tolerance act on
  /// them.
  var comparesPixels: Bool {
    zip(pairings, outcomes).contains { pairing, outcome in
      guard let from = sides[pairing.from], let to = sides[pairing.to],
        from.info.pixelSize == to.info.pixelSize
      else { return false }
      return switch outcome {
      case .comparing, .compared(.identical), .compared(.noVisibleChanges),
        .compared(.changesWithinTolerance), .compared(.changed):
        true
      case .compared(.sizeChanged), .compared(.tooLarge), .notCompared: false
      }
    }
  }

  /// Whether the images of the window differ in width or height, so that their alignment
  /// matters.
  var haveDifferentSizes: Bool {
    Set(panes.values.compactMap { $0.pixelSize.map { [$0.width, $0.height] } }).count > 1
  }

  /// The view that shows the images of a comparison across the divider, or `nil` where there are
  /// not two images to compare.
  let divider: ImageDividerView?

  /// What the single column shows of the images.
  var columnImages: ColumnImages {
    showsDivider ? .divider : .side(shownInColumn)
  }

  /// Whether the newer image, or each side of a merge, lays the overlay over its changed pixels
  /// and dots its small changes, as Highlight shows them.
  var showsOverlay = true {
    didSet {
      guard showsOverlay != oldValue else { return }
      for (role, pane) in panes {
        pane.highlight.showsOverlay = isOverlaid(role)
      }
      updateNavigators()
    }
  }

  /// Whether the panes show the spotlight: the images shaded faintly but for an opening over each
  /// change, and a rim around the current one; without it, they show as they are.
  var showsSpotlight = true {
    didSet {
      guard showsSpotlight != oldValue else { return }
      for pane in panes.values {
        pane.highlight.showsSpotlight = showsSpotlight
      }
      updateNavigators()
    }
  }

  /// Whether the panes zoom and scroll together.
  var isCoupled: Bool {
    didSet {
      guard isCoupled != oldValue else { return }
      arrangeFrames()
      if isFitted {
        fit()
      } else if isCoupled, let leading = shownPanes.first {
        follow(leading)
      }
    }
  }

  /// Whether the panes zoom and scroll together: while they are coupled, and in one place.
  var zoomsTogether: Bool {
    isCoupled || showsDivider || showsInOnePlace
  }

  /// Receives the end of the comparison; the panes do not retain it.
  weak var delegate: (any ImagePanesDelegate)?

  /// Whether the panes went away: they compare and decode nothing more.
  private(set) var isClosed = false

  private var comparing: [Task<Void, Never>] = []
  private var isFollowing = false

  /// Whether the window moves the panes, as into or out of the single column, during which
  /// neither follows the other nor fits anew.
  private var isMoving = false

  /// How far a channel of a pixel may move before the pixel counts as changed, from 0 to 1.
  private(set) var tolerance: Float

  /// The zoom and the place before a double-click or Escape fitted the images, to which a second
  /// double-click goes back.
  private var zoomBeforeFit: (magnification: CGFloat, origin: CGPoint)?

  /// The work that applies the tolerance to the exact comparisons, while it is under way.
  private var tolerating: Task<Void, Never>?

  /// Creates the panes of `sides`, with the checkerboard and the highlights in `colors`, coupled if
  /// `isCoupled`, of which a single column shows the side of `shownInColumn`, that count a pixel
  /// as changed beyond `tolerance`, whose images of different sizes line up by `alignment`; with
  /// `comparison`, the exact comparison of the two files of a comparison from before, which they
  /// do not compare again.
  init(
    sides: ImageSides, colors: ImageColors, isCoupled: Bool, shownInColumn: Role,
    tolerance: Float = 0, alignment: ImageAlignment = .topLeft,
    comparison: ImageComparison? = nil
  ) {
    self.sides = sides
    self.tolerance = tolerance
    self.alignment = alignment
    self.isCoupled = isCoupled
    self.shownInColumn = shownInColumn
    var panes: [Role: ImagePaneView] = [
      .a: ImagePaneView(image: sides.old, role: .a, colors: colors),
      .b: ImagePaneView(image: sides.new, role: .b, colors: colors),
    ]
    if let base = sides.base {
      panes[.base] = ImagePaneView(image: base, role: .base, colors: colors)
      pairings = [
        Pairing(from: .base, to: .a, highlighted: [.a]),
        Pairing(from: .base, to: .b, highlighted: [.b]),
      ]
    } else if sides.old != nil, sides.new != nil {
      pairings = [Pairing(from: .a, to: .b, highlighted: [.a, .b])]
    } else {
      pairings = []
    }
    self.panes = panes
    divider = sides.base == nil && sides.old != nil && sides.new != nil ? ImageDividerView() : nil
    let earlier = pairings.count == 1 ? comparison : nil
    exactComparisons = pairings.map { _ in earlier }
    outcomes =
      if pairings.isEmpty {
        [.notCompared]
      } else if let earlier {
        [.compared(earlier)]
      } else {
        pairings.map { _ in .comparing }
      }
    for pane in panes.values {
      pane.delegate = self
    }
    take(divider: colors)
    arrangeFrames()
    showChanges()
    if tolerance > 0, exactComparisons.contains(where: { $0 != nil }) {
      applyTolerance()
    }
  }

  /// Takes the changed areas of each pairing as changes, none current, and highlights them in the
  /// panes of the pairing; the changes of the only pairing become those of the window.
  ///
  /// The base of a merge, compared with each side but highlighted by neither, lights the areas
  /// that the sides changed in it, so that the spotlight treats it as it treats the sides.
  private func showChanges() {
    var shown: [Role: ImageChanges] = [:]
    var lit: [Role: [CGRect]] = [:]
    for (pairing, outcome) in zip(pairings, outcomes) {
      guard case .compared(.changed(let pixels)) = outcome, let image = sides[pairing.to] else {
        continue
      }
      let changes = ImageChanges(
        pixels: pixels, pixelSize: image.info.pixelSize, scale: image.info.scale)
      for role in pairing.highlighted {
        shown[role] = changes
      }
      if !pairing.highlighted.contains(pairing.from) {
        lit[pairing.from, default: []] += changes.areas.indices.map(changes.rect(of:))
      }
    }
    changes = pairings.count == 1 ? pairings[0].highlighted.first.flatMap { shown[$0] } : nil
    for (role, pane) in panes {
      pane.show(shown[role], overlaid: isOverlaid(role))
      pane.light(lit[role] ?? [])
    }
    updateNavigators()
  }

  /// Gives the panes, the divider and the navigators `colors`, as when the display options
  /// change.
  func take(_ colors: ImageColors) {
    for pane in panes.values {
      pane.colors = colors
    }
    take(divider: colors)
  }

  /// Gives the divider and its navigator `colors`.
  private func take(divider colors: ImageColors) {
    divider?.handle.lineColor = colors.dividerLine
    divider?.handle.halo = colors.halo
    divider?.navigator.take(colors)
  }

  /// Lays each image into its frame: while the panes show together, the frame they share, the
  /// image where the alignment puts it; else the image's own.
  ///
  /// Each pane keeps the pixel of its image in view; the images fit anew while they are fitted.
  private func arrangeFrames() {
    let sizes = panes.values.compactMap(\.pixelSize)
    let shared = CGSize(
      width: sizes.map(\.width).max() ?? 0, height: sizes.map(\.height).max() ?? 0)
    let leading = shownPanes.first
    isFollowing = true
    for pane in panes.values {
      guard let size = pane.pixelSize else { continue }
      if zoomsTogether {
        pane.place(inFrameOf: shared, at: alignment.offset(of: size, in: shared))
      } else {
        pane.place(inFrameOf: size, at: .zero)
      }
    }
    isFollowing = false
    guard !isMoving else { return }
    if isFitted {
      fit()
    } else if let leading {
      follow(leading)
    }
    updateNavigators()
  }

  /// Has each navigator show its pane as it stands now, or rest where the window does not show it.
  ///
  /// Across the divider, the one above the images shows; else, while the panes show together,
  /// the one of the pane at the right, and one in each pane that zooms on its own. With
  /// `waking`, the navigators of that pane show, as when the image scrolled or zoomed.
  func updateNavigators(waking pane: ImagePaneView? = nil) {
    guard !isClosed else { return }
    let shown = shownPanes
    let trailing = shown.last
    for candidate in panes.values {
      candidate.navigator.isAllowed =
        !showsDivider && shown.contains(candidate)
        && (!zoomsTogether || candidate === trailing)
    }
    divider?.navigator.isAllowed = showsDivider
    for navigator in navigators {
      navigator.update()
    }
    guard let pane else { return }
    let woken = zoomsTogether ? navigators : navigators.filter { $0.pane === pane }
    for navigator in woken where navigator.isAllowed {
      navigator.wake()
    }
  }

  /// The navigators of the panes and the one above the divider.
  var navigators: [ImageNavigatorView] {
    panes.values.map(\.navigator) + [divider?.navigator].compactMap(\.self)
  }

  /// Whether the pane of `role` lays the overlay over the changed pixels: the newer image of a
  /// comparison, and each side of a merge, against the base.
  private func isOverlaid(_ role: Role) -> Bool {
    showsOverlay && pairings.contains { $0.to == role }
  }

  /// Where the jumps of the Go menu lead from the current change; nowhere while the images have
  /// no changed areas.
  var navigation: BlockNavigation {
    changes?.navigation ?? BlockNavigation(isOpenConflict: [], current: nil)
  }

  /// The panes that show an image, from left to right; a pane hidden with its side, as the base
  /// can be, shows none.
  private var shownPanes: [ImagePaneView] {
    [Role.a, .base, .b].compactMap { panes[$0] }.filter {
      $0.image != nil && $0.window != nil && !$0.isHiddenOrHasHiddenAncestor
    }
  }

  /// Compares the pixels of the images of each pairing, once, unless they were compared before.
  ///
  /// The delegate hears when each comparison ends, or that the images cannot be compared. The
  /// image of a new or a deleted file is decoded once in full instead, which tells whether it
  /// can be shown.
  func compare() {
    guard !isClosed, comparing.isEmpty else { return }
    guard !pairings.isEmpty else {
      let role: Role = sides.old == nil ? .b : .a
      guard let image = sides[role] else { return }
      comparing = [
        Task { [weak self] in
          let decodes = await Self.decodesInFull(image)
          guard !decodes, let self, !Task.isCancelled else { return }
          delegate?.imagePanes(self, cannotShowImageOf: role)
        }
      ]
      return
    }
    for (index, pairing) in pairings.enumerated() where outcomes[index] == .comparing {
      guard let old = sides[pairing.from], let new = sides[pairing.to] else { continue }
      comparing.append(
        Task { [weak self] in
          await self?.compare(old, new, of: pairing, at: index)
        })
    }
  }

  /// Counts a pixel as changed only beyond `tolerance` from now on.
  ///
  /// The changes follow from the exact comparisons, away from the main actor, without comparing
  /// the images again. While the user drags the slider, one derivation runs at a time and the
  /// last tolerance wins; the panes show the changes before until it ends.
  func tolerate(_ tolerance: Float) {
    guard tolerance != self.tolerance, !isClosed else { return }
    self.tolerance = tolerance
    applyTolerance()
  }

  /// Applies the tolerance to the exact comparisons, unless that is under way already, and again
  /// as long as the tolerance changed meanwhile.
  private func applyTolerance() {
    guard tolerating == nil, !isClosed else { return }
    tolerating = Task { [weak self] in
      while let self, !isClosed {
        let tolerance = self.tolerance
        let exact = exactComparisons
        let tolerated = await Self.outcomes(of: exact, tolerance: tolerance)
        guard !isClosed else { break }
        // A comparison that ended or a tolerance that moved meanwhile takes another round.
        guard tolerance == self.tolerance, exact == exactComparisons else { continue }
        for (index, outcome) in tolerated.enumerated() {
          if let outcome {
            outcomes[index] = .compared(outcome)
          }
        }
        delegate?.imagePanesDidCompare(self)
        break
      }
      self?.tolerating = nil
    }
  }

  /// The outcomes of `comparisons` with `tolerance`: changed pixels only beyond it; others as
  /// they are, `nil` where a comparison is still under way.
  @concurrent
  private static func outcomes(of comparisons: [ImageComparison?], tolerance: Float) async
    -> [ImageComparison?]
  {
    comparisons.map { comparison in
      guard case .changed(let pixels) = comparison else { return comparison }
      return pixels.differences.changes(tolerance: tolerance)
    }
  }

  /// Waits until the changes show with the tolerance in effect.
  func waitForTolerance() async {
    while let task = tolerating {
      await task.value
    }
  }

  /// Compares the pixels of `old` and `new`, the images of `pairing`, the one at `index`, and
  /// tells the delegate how they differ, or that one cannot be decoded in full.
  private func compare(_ old: ShownImage, _ new: ShownImage, of pairing: Pairing, at index: Int)
    async
  {
    let images = [pairing.from: old, pairing.to: new]
    let comparison: ImageComparison
    do {
      comparison = try await ImageComparison.compare(old.file, new.file)
    } catch is CancellationError {
      return
    } catch {
      Self.logger.error("Cannot compare the images: \(String(describing: error))")
      let role = await Self.undecodableRole(of: images, in: [pairing.from, pairing.to])
      guard !Task.isCancelled else { return }
      outcomes[index] = .notCompared
      delegate?.imagePanes(self, cannotShowImageOf: role)
      return
    }
    // A comparison that ends before decoding has not seen whether the images are whole;
    // images too large to decode in full are checked subsampled.
    let subsampled: Bool? =
      switch comparison {
      case .sizeChanged: false
      case .tooLarge: true
      case .identical, .noVisibleChanges, .changesWithinTolerance, .changed: nil
      }
    if let subsampled,
      let role = await Self.undecodableRole(
        of: images, in: [pairing.from, pairing.to], subsampled: subsampled)
    {
      guard !Task.isCancelled else { return }
      outcomes[index] = .notCompared
      delegate?.imagePanes(self, cannotShowImageOf: role)
      return
    }
    guard !Task.isCancelled else { return }
    exactComparisons[index] = comparison
    guard tolerance > 0, case .changed = comparison else {
      outcomes[index] = .compared(comparison)
      delegate?.imagePanesDidCompare(self)
      return
    }
    // The tolerance applies once the exact comparison is there.
    applyTolerance()
  }

  /// Whether `image` decodes in full, decoded away from the main actor.
  @concurrent
  private static func decodesInFull(_ image: ShownImage) async -> Bool {
    image.file.decodesInFull()
  }

  /// The first of `roles` whose image among `images` does not decode in full, or `nil` if all
  /// do; with `subsampled`, as images too large to decode in full are checked.
  @concurrent
  private static func undecodableRole(
    of images: [Role: ShownImage], in roles: [Role], subsampled: Bool = false
  ) async -> Role? {
    roles.first { role in
      images[role].map { !$0.file.decodesInFull(subsampled: subsampled) } ?? false
    }
  }

  /// Waits for the comparisons of the pixels to end and to show with the tolerance in effect.
  func waitForComparison() async {
    for task in comparing {
      await task.value
    }
    await waitForTolerance()
  }

  /// Stops comparing and decoding, as the panes go away.
  func close() {
    isClosed = true
    tolerating?.cancel()
    for task in comparing {
      task.cancel()
    }
    glide?.stop()
    for pane in panes.values {
      pane.close()
    }
    divider?.navigator.close()
  }

  /// The zoom of `pane`: fitted to its own image, or while the panes show together to the frame
  /// they share in the smallest of the panes.
  private func zoom(of pane: ImagePaneView) -> ImageZoom? {
    guard let backingScale = pane.window?.backingScaleFactor else { return nil }
    guard zoomsTogether else {
      return ImageZoom(
        pixelSizes: [pane.frameSize].compactMap(\.self), paneSize: pane.roomForImage,
        backingScale: backingScale)
    }
    let shown = shownPanes
    let rooms = shown.map(\.roomForImage)
    return ImageZoom(
      pixelSizes: shown.compactMap(\.frameSize),
      paneSize: CGSize(
        width: rooms.map(\.width).min() ?? pane.roomForImage.width,
        height: rooms.map(\.height).min() ?? pane.roomForImage.height),
      backingScale: backingScale)
  }

  /// Fits the images while they are zoomed, as a double-click or Escape does, and remembers the
  /// zoom and the place of `pane`, the one with the focus or under the pointer, for a second
  /// double-click to go back to; returns whether they were zoomed.
  @discardableResult
  func fitRememberingTheZoom(of pane: ImagePaneView?) -> Bool {
    guard !isClosed, !isFitted, let pane = leadingPane(focused: pane) else { return false }
    zoomBeforeFit = (pane.magnification, pane.visibleOrigin)
    fit()
    return true
  }

  /// Fits the images in their panes, their frames in the middle of the room for them, and keeps
  /// them fitted.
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
    if showsDivider, let divider, divider.handle.keepsToTheImages {
      divider.centerOnTheImages()
    }
    updateNavigators()
    delegate?.imagePanesDidZoom(self)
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
    delegate?.imagePanesDidZoom(self)
  }

  /// Zooms the pane with the focus to Actual Size.
  func showActualSize(focused: ImagePaneView?) {
    guard let pane = leadingPane(focused: focused), let zoom = zoom(of: pane) else { return }
    self.zoom(to: zoom.actualSize, focused: pane)
  }

  /// Makes change `index` current and brings it into view: a change large enough to see at the
  /// zoom only moves to the middle if it is not in view, a smaller one is zoomed in on until its
  /// longer side takes ``WindowMetrics/zoomedChangeSide``, at most half of the room for the image
  /// and 800 %; the panes glide there if `glides`, else they cut.
  ///
  /// Both panes show the change, coupled or not: the images have the same size where they
  /// differ in areas.
  func showChange(_ index: Int, focused: ImagePaneView?, glides: Bool) {
    guard var changes, changes.areas.indices.contains(index),
      let pane = leadingPane(focused: focused), let zoom = zoom(of: pane)
    else { return }
    changes.current = index
    self.changes = changes
    for role in pairings.first?.highlighted ?? [] {
      panes[role]?.show(changes, overlaid: isOverlaid(role))
    }
    updateNavigators()
    let area = changes.rect(of: index)
    let room = pane.roomForImage
    let filling = min(
      room.width * Self.shareOfRoom / max(area.width, 1),
      room.height * Self.shareOfRoom / max(area.height, 1))
    let current = pane.magnification
    // A change large enough to see at the zoom keeps the zoom, and the image moves only if the
    // change is not in view; a smaller one is zoomed in on as far as it takes to see it.
    let isLargeEnough = max(area.width, area.height) * current >= WindowMetrics.changeDotThreshold
    let magnification =
      isLargeEnough
      ? current
      : zoom.magnification(
        showingAtLeast: WindowMetrics.zoomedChangeSide / max(area.width, area.height),
        atMost: filling, from: current)
    let visible = pane.visibleImageRect
    if magnification == current, visible.contains(area) {
      delegate?.imagePanesDidZoom(self)
      return
    }
    let end = ImageGlide.Place(
      magnification: magnification, center: CGPoint(x: area.midX, y: area.midY))
    glide?.stop()
    glide = nil
    isFitted = isFitted && magnification == current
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
    delegate?.imagePanesDidZoom(self)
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
    guard zoomsTogether, !isFollowing, !isMoving else { return }
    isFollowing = true
    defer { isFollowing = false }
    for other in shownPanes where other !== pane {
      other.show(magnification: pane.magnification, origin: pane.visibleOrigin)
    }
  }

  /// The origin that puts the top-left corner of an image at the top-left of its pane: the
  /// smallest there is, which the pane moves to the start of its margin, or, where the image is
  /// smaller than the pane, to where the image stands in the middle.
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
    updateNavigators(waking: pane)
  }

  func imagePaneDidMagnify(_ pane: ImagePaneView) {
    glide?.stop()
    isFitted = false
    follow(pane)
    updateNavigators(waking: pane)
    delegate?.imagePanesDidZoom(self)
  }

  func imagePaneDidResize(_ pane: ImagePaneView) {
    guard isFitted, !isFollowing, !isMoving else {
      updateNavigators()
      return
    }
    fit()
  }

  func imagePanePointerDidMove(_ pane: ImagePaneView) {
    guard !isClosed else { return }
    // Only the navigators that serve the pane wake; nothing else moved.
    for navigator in navigators
    where navigator.isAllowed && (zoomsTogether || navigator.pane === pane) {
      navigator.wake()
    }
  }

  func imagePaneDidShowRendition(_ pane: ImagePaneView) {
    for navigator in navigators where navigator.pane === pane {
      navigator.update()
    }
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

  func imagePaneWasDoubleClicked(_ pane: ImagePaneView) {
    guard !isClosed else { return }
    if !fitRememberingTheZoom(of: pane), let (magnification, origin) = zoomBeforeFit {
      zoomBeforeFit = nil
      isFitted = false
      isFollowing = true
      pane.show(magnification: magnification, origin: origin)
      isFollowing = false
      follow(pane)
      delegate?.imagePanesDidZoom(self)
    }
  }

  func imagePaneCannotDecode(_ pane: ImagePaneView) {
    guard !isClosed, let role = panes.first(where: { $0.value === pane })?.key else { return }
    for task in comparing {
      task.cancel()
    }
    delegate?.imagePanes(self, cannotShowImageOf: role)
  }
}
