import AppKit

extension SessionWindowController {
  /// The largest tolerance of images, 25 %.
  static let largestImageTolerance: Float = 0.25

  /// The step of Increase Tolerance and Decrease Tolerance, one percent.
  static let imageToleranceStep: Float = 0.01

  /// Counts every pixel of the images that differs at all as changed.
  @objc func compareExactPixels(_ sender: Any?) {
    guard canPerform(.compareExactPixels) else { return }
    setImageTolerance(0)
  }

  /// Lets the pixels move one percent further before they count as changed.
  @objc func increaseTolerance(_ sender: Any?) {
    guard canPerform(.increaseTolerance) else { return }
    setImageTolerance(imageDisplay.tolerance + Self.imageToleranceStep)
  }

  /// Lets the pixels move one percent less before they count as changed.
  @objc func decreaseTolerance(_ sender: Any?) {
    guard canPerform(.decreaseTolerance) else { return }
    setImageTolerance(imageDisplay.tolerance - Self.imageToleranceStep)
  }

  /// Takes the tolerance that the slider of the footer shows, in whole percent, as it moves.
  @objc func chooseImageTolerance(_ sender: Any?) {
    guard let slider = sender as? NSSlider, canPerform(.compareExactPixels) else {
      updateFooter()
      return
    }
    setImageTolerance(Float((slider.doubleValue * 100).rounded()) / 100, announces: false)
  }

  /// Whether `command`, Exact Pixels, Increase Tolerance or Decrease Tolerance, can change the
  /// tolerance now: in every view of images whose pixels are compared, since it governs the
  /// count, the spotlight and the overlay alike, and not beyond 0 or the largest.
  func canChangeTolerance(by command: SessionCommand) -> Bool {
    guard showsComparedImages else { return false }
    switch command {
    case .increaseTolerance: return imageDisplay.tolerance < Self.largestImageTolerance - 0.001
    case .decreaseTolerance: return imageDisplay.tolerance > 0.001
    default: return true
    }
  }

  /// Whether the pixels of the images in view are compared, or being compared: not for a new or
  /// a deleted image, nor for images of different sizes or too large to compare.
  var showsComparedImages: Bool {
    phase.images?.comparesPixels ?? false
  }

  /// Takes `tolerance`, kept within 0 and the largest, for every image of the window from now
  /// on, and has the images show what changed with it; with `announces`, says so.
  private func setImageTolerance(_ tolerance: Float, announces: Bool = true) {
    let tolerance = min(max(tolerance, 0), Self.largestImageTolerance)
    guard let images = phase.images, tolerance != imageDisplay.tolerance else {
      updateFooter()
      return
    }
    imageDisplay.tolerance = tolerance
    images.tolerate(tolerance)
    sessionDidChange()
    stateDidChange()
    guard announces else { return }
    presentation.announce(Self.toleranceText(tolerance))
  }

  /// The colors of the images with the display options of the window and the dimming and the
  /// opacity of the highlight that Settings have.
  var imageColors: ImageColors {
    ImageColors(settings: settings, options: displayOptions)
  }

  /// Draws the images anew whenever Settings change the dimming of the spotlight or the opacity
  /// of the highlight.
  func observeImageLook() {
    NotificationCenter.default.addObserver(
      self, selector: #selector(imageLookDidChange(_:)),
      name: UserSettings.imageLookDidChangeNotification, object: settings)
  }

  @objc private func imageLookDidChange(_ notification: Notification) {
    phase.images?.take(imageColors)
  }

  /// `tolerance` as the footer and VoiceOver say it: Exact, or a share in percent, such as 2 %.
  static func toleranceText(_ tolerance: Float) -> String {
    let percent = Int((tolerance * 100).rounded())
    return percent == 0
      ? String(
        localized: "Exact", bundle: .module,
        comment: "Footer and VoiceOver: the tolerance of images is zero.")
      : String(
        localized: "\(percent) %", bundle: .module,
        comment: "Footer and VoiceOver: the tolerance of images in percent, such as 2 %.")
  }
}
