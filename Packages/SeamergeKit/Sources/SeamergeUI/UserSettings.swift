public import AppKit
public import MergeModel
import Observation

/// The settings of the app and what its windows remember, kept in the user defaults; the only
/// place that reads or writes them for the windows.
///
/// The settings say how the code and the changes of images are drawn, how each new window
/// starts, and which text the comparisons of two files leave out. The text settings, the look of
/// the changes of images and the ignore rules take effect at once in every open window; the
/// others are where a new window starts, and the controls of a window change only that window.
/// What a window remembers for every window, its footer, sidebar, size and split, is kept here
/// as well, without a place in Settings.
///
/// Values that the user defaults hold out of range, or that name what no longer exists, read as
/// the standard.
@MainActor
@Observable
public final class UserSettings {
  /// Posted, with the settings as the object, after the font, its size, the line spacing or the
  /// tab width changed.
  ///
  /// Windows learn of the change by this notification rather than by observing the properties,
  /// so that each draws anew before the setter returns, once for every change; `Observations`
  /// would hand them the changes later, at the next turn of the main actor, and only the last of
  /// several in a row.
  static let textDidChangeNotification = Notification.Name(
    "app.eiden.seamerge.UserSettingsTextDidChange")

  /// Posted, with the settings as the object, after an ignore rule was added, removed or
  /// changed, or switched on or off.
  static let ignoreRulesDidChangeNotification = Notification.Name(
    "app.eiden.seamerge.UserSettingsIgnoreRulesDidChange")

  /// Posted, with the settings as the object, after the dimming of the spotlight or the opacity
  /// of the highlight of images changed.
  static let imageLookDidChangeNotification = Notification.Name(
    "app.eiden.seamerge.UserSettingsImageLookDidChange")

  /// Posted, with the settings as the object, after the footer was hidden or shown.
  static let footerVisibilityDidChangeNotification = Notification.Name(
    "app.eiden.seamerge.UserSettingsFooterVisibilityDidChange")

  /// The user defaults that keep the values.
  @ObservationIgnored let defaults: UserDefaults

  /// The family of the font of the code, or `nil` for the monospaced system font.
  public var fontFamily: String? {
    didSet {
      guard fontFamily != oldValue else { return }
      defaults.set(fontFamily, forKey: Key.fontFamily)
      textDidChange()
    }
  }

  /// The size of the code, in points; a size beyond ``fontSizes`` becomes the nearest within.
  public var fontSize: CGFloat {
    get { storedFontSize }
    set {
      let size = min(max(newValue, Self.fontSizes.lowerBound), Self.fontSizes.upperBound)
      guard size != storedFontSize else { return }
      storedFontSize = size
      defaults.set(Double(size), forKey: Key.fontSize)
      textDidChange()
    }
  }

  /// How far apart the lines of the code are.
  public var lineSpacing: LineSpacing {
    didSet {
      guard lineSpacing != oldValue else { return }
      defaults.set(lineSpacing.storedName, forKey: Key.lineSpacing)
      textDidChange()
    }
  }

  /// The width of a tab, in characters; a width beyond ``tabWidths`` becomes the nearest within.
  public var tabWidth: Int {
    get { storedTabWidth }
    set {
      let width = min(max(newValue, Self.tabWidths.lowerBound), Self.tabWidths.upperBound)
      guard width != storedTabWidth else { return }
      storedTabWidth = width
      defaults.set(width, forKey: Key.tabWidth)
      textDidChange()
    }
  }

  private var storedFontSize: CGFloat
  private var storedTabWidth: Int

  /// How a new window compares lines.
  public var comparisonMode: ComparisonMode {
    didSet { defaults.set(comparisonMode.storedName, forKey: Key.comparisonMode) }
  }

  /// Whether a new merge window shows the pane of the base.
  public var showsBase: Bool {
    didSet { defaults.set(!showsBase, forKey: Key.hidesBase) }
  }

  /// Whether a new window colors its code by its syntax.
  public var highlightsSyntax: Bool {
    didSet { defaults.set(!highlightsSyntax, forKey: Key.highlightsNoSyntax) }
  }

  /// Whether a new window wraps long lines at the width of its panes.
  public var wrapsLines: Bool {
    didSet { defaults.set(wrapsLines, forKey: Key.wrapsLines) }
  }

  /// Whether a new window lines up the lines of its panes side by side, rather than showing
  /// the lines of each file as they are and connecting their changes with bands.
  public var alignsLines: Bool {
    didSet { defaults.set(!alignsLines, forKey: Key.connectsChanges) }
  }

  /// Whether a new window of a comparison of two files shows both files in a single column; a
  /// merge, which has no single column, lines up its lines as ``alignsLines`` says, as does a
  /// comparison when the user leaves the single column.
  public var showsSingleColumn: Bool {
    didSet { defaults.set(showsSingleColumn, forKey: Key.showsSingleColumn) }
  }

  /// The toolbars, by their identifiers, that have shown the choice of the arrangement once, by
  /// default or added to a configuration the user saved before it existed; the user may remove it
  /// from them for good.
  var toolbarsWithArrangement: Set<String> {
    didSet { defaults.set(toolbarsWithArrangement.sorted(), forKey: Key.toolbarsWithArrangement) }
  }

  /// The toolbars, by their identifiers, that have shown the choice of the view of images once,
  /// by default or added to a configuration the user saved before it existed; the user may remove
  /// it from them for good.
  var toolbarsWithImageViews: Set<String> {
    didSet { defaults.set(toolbarsWithImageViews.sorted(), forKey: Key.toolbarsWithImageViews) }
  }

  /// Whether a new window shows spaces, tabs and line endings.
  public var showsInvisibles: Bool {
    didSet { defaults.set(showsInvisibles, forKey: Key.showsInvisibles) }
  }

  /// Whether choosing the text of an open conflict goes on to the next open conflict, and
  /// copying a change of a comparison to the next change.
  public var goesToNextChange: Bool {
    didSet { defaults.set(!goesToNextChange, forKey: Key.staysOnDecidedConflict) }
  }

  /// The view in which a new window shows images; a merge, which offers only Side by Side and
  /// Highlight, shows them side by side unless this is Highlight.
  var imageView: ImageView {
    didSet { defaults.set(imageView.storedName, forKey: Key.imageView) }
  }

  /// Whether a new window shows images with the spotlight on their changes.
  public var showsImageSpotlight: Bool {
    didSet { defaults.set(!showsImageSpotlight, forKey: Key.hidesImageSpotlight) }
  }

  /// How strongly the spotlight dims images around their changes, as the opacity of its shade.
  ///
  /// A value beyond ``imageDimmings`` becomes the nearest within, in whole percent. Every open
  /// window draws a new value at once; increased contrast dims a step more.
  public var imageDimming: CGFloat {
    get { storedImageDimming }
    set {
      let dimming = Self.wholePercent(Self.nearest(to: newValue, in: Self.imageDimmings))
      guard dimming != storedImageDimming else { return }
      storedImageDimming = dimming
      defaults.set(Double(dimming), forKey: Key.imageDimming)
      imageLookDidChange()
    }
  }

  /// How opaque the magenta of Highlight lies over a pixel that changed by a real edit.
  ///
  /// Over a slight difference it lies a third as opaque. A value beyond
  /// ``imageHighlightOpacities`` becomes the nearest within, in whole percent. Every open window
  /// draws a new value at once; increased contrast lays the magenta a step more opaque.
  public var imageHighlightOpacity: CGFloat {
    get { storedImageHighlightOpacity }
    set {
      let opacity = Self.wholePercent(Self.nearest(to: newValue, in: Self.imageHighlightOpacities))
      guard opacity != storedImageHighlightOpacity else { return }
      storedImageHighlightOpacity = opacity
      defaults.set(Double(opacity), forKey: Key.imageHighlightOpacity)
      imageLookDidChange()
    }
  }

  /// How far the channels of a pixel may move before it counts as changed in a new window, in
  /// whole percent from 0 to 25 %; a value beyond ``imageTolerances`` becomes the nearest within.
  public var imageTolerance: Float {
    get { storedImageTolerance }
    set {
      let tolerance = Self.wholePercent(min(max(newValue, 0), Self.imageTolerances.upperBound))
      guard tolerance != storedImageTolerance else { return }
      storedImageTolerance = tolerance
      defaults.set(Double(tolerance), forKey: Key.imageTolerance)
    }
  }

  private var storedImageDimming: CGFloat
  private var storedImageHighlightOpacity: CGFloat
  private var storedImageTolerance: Float

  /// The rules that come with the app and are switched on.
  public var enabledBuiltInIgnoreRules: Set<BuiltInIgnoreRule> {
    didSet {
      guard enabledBuiltInIgnoreRules != oldValue else { return }
      defaults.set(
        BuiltInIgnoreRule.allCases.filter(enabledBuiltInIgnoreRules.contains).map(\.storedName),
        forKey: Key.enabledBuiltInIgnoreRules)
      ignoreRulesDidChange()
    }
  }

  /// The user's own ignore rules, in the order Settings lists them.
  public var customIgnoreRules: [IgnoreRule] {
    didSet {
      guard customIgnoreRules != oldValue else { return }
      defaults.set(
        customIgnoreRules.map { rule in
          [
            RuleKey.name: rule.name, RuleKey.pattern: rule.pattern,
            RuleKey.isEnabled: rule.isEnabled,
          ] as [String: Any]
        }, forKey: Key.customIgnoreRules)
      ignoreRulesDidChange()
    }
  }

  /// Every ignore rule as Settings lists it: those that come with the app, then the user's own.
  ///
  /// A comparison uses those that are switched on, while its window uses ignore rules.
  public var ignoreRules: [IgnoreRule] {
    BuiltInIgnoreRule.allCases.map { $0.rule(isEnabled: enabledBuiltInIgnoreRules.contains($0)) }
      + customIgnoreRules
  }

  /// Whether the windows show their footer, as the user last chose in any of them.
  var showsFooter: Bool {
    didSet {
      guard showsFooter != oldValue else { return }
      defaults.set(!showsFooter, forKey: Key.hidesFooter)
      NotificationCenter.default.post(
        name: Self.footerVisibilityDidChangeNotification, object: self)
    }
  }

  /// Whether a window of several files shows their list, as the user last chose in any of them.
  var showsFileList: Bool {
    didSet { defaults.set(!showsFileList, forKey: Key.hidesFileList) }
  }

  /// Whether a window of two folders lists their identical files too, as the user last chose in
  /// any of them.
  var showsIdenticalFiles: Bool {
    didSet { defaults.set(showsIdenticalFiles, forKey: Key.showsIdenticalFiles) }
  }

  /// The share of the height that the panes above the result took in the last merge window that
  /// closed, or `nil` before the first.
  var sourcesFraction: CGFloat? {
    get {
      let fraction = CGFloat(defaults.double(forKey: Key.sourcesFraction))
      return Self.sourcesFractions.contains(fraction) ? fraction : nil
    }
    set { defaults.set(newValue.map(Double.init), forKey: Key.sourcesFraction) }
  }

  /// Where the last window of `kind` that closed was and how large, as the window describes its
  /// frame, or `nil` before the first.
  func windowFrame(
    of kind: SessionWindowKind
  ) -> NSWindow.PersistableFrameDescriptor? {
    defaults.string(forKey: kind.frameKey)
  }

  /// Remembers `frame` as where the last window of `kind` was.
  func setWindowFrame(_ frame: NSWindow.PersistableFrameDescriptor, of kind: SessionWindowKind) {
    defaults.set(frame, forKey: kind.frameKey)
  }

  /// Reads the settings from `defaults` and keeps every change there.
  public init(defaults: UserDefaults) {
    self.defaults = defaults
    fontFamily = defaults.string(forKey: Key.fontFamily).flatMap { family in
      Self.monospacedFamilies.contains(family) ? family : nil
    }
    let sizeInDefaults = CGFloat(defaults.double(forKey: Key.fontSize))
    storedFontSize =
      Self.fontSizes.contains(sizeInDefaults) ? sizeInDefaults : Self.standardFontSize
    lineSpacing =
      defaults.string(forKey: Key.lineSpacing).flatMap(LineSpacing.init(storedName:)) ?? .standard
    let widthInDefaults = defaults.integer(forKey: Key.tabWidth)
    storedTabWidth =
      Self.tabWidths.contains(widthInDefaults) ? widthInDefaults : Self.standardTabWidth
    comparisonMode =
      defaults.string(forKey: Key.comparisonMode).flatMap(ComparisonMode.init(storedName:))
      ?? .windowDefault
    showsBase = !defaults.bool(forKey: Key.hidesBase)
    highlightsSyntax = !defaults.bool(forKey: Key.highlightsNoSyntax)
    wrapsLines = defaults.bool(forKey: Key.wrapsLines)
    alignsLines = !defaults.bool(forKey: Key.connectsChanges)
    showsSingleColumn = defaults.bool(forKey: Key.showsSingleColumn)
    toolbarsWithArrangement = Set(defaults.stringArray(forKey: Key.toolbarsWithArrangement) ?? [])
    toolbarsWithImageViews = Set(defaults.stringArray(forKey: Key.toolbarsWithImageViews) ?? [])
    showsInvisibles = defaults.bool(forKey: Key.showsInvisibles)
    imageView =
      defaults.string(forKey: Key.imageView).flatMap(ImageView.init(storedName:)) ?? .swipe
    showsImageSpotlight = !defaults.bool(forKey: Key.hidesImageSpotlight)
    storedImageDimming = Self.value(
      of: Key.imageDimming, in: defaults, within: Self.imageDimmings,
      standard: Self.standardImageDimming)
    storedImageHighlightOpacity = Self.value(
      of: Key.imageHighlightOpacity, in: defaults, within: Self.imageHighlightOpacities,
      standard: Self.standardImageHighlightOpacity)
    storedImageTolerance = Self.wholePercent(
      Self.value(
        of: Key.imageTolerance, in: defaults, within: Self.imageTolerances,
        standard: Self.standardImageTolerance))
    goesToNextChange = !defaults.bool(forKey: Key.staysOnDecidedConflict)
    showsFooter = !defaults.bool(forKey: Key.hidesFooter)
    showsFileList = !defaults.bool(forKey: Key.hidesFileList)
    showsIdenticalFiles = defaults.bool(forKey: Key.showsIdenticalFiles)
    let enabledNames = Set(defaults.stringArray(forKey: Key.enabledBuiltInIgnoreRules) ?? [])
    enabledBuiltInIgnoreRules = Set(
      BuiltInIgnoreRule.allCases.filter { enabledNames.contains($0.storedName) })
    customIgnoreRules = (defaults.array(forKey: Key.customIgnoreRules) ?? []).compactMap { entry in
      guard let entry = entry as? [String: Any], let pattern = entry[RuleKey.pattern] as? String
      else { return nil }
      return IgnoreRule(
        name: entry[RuleKey.name] as? String ?? "", pattern: pattern,
        isEnabled: entry[RuleKey.isEnabled] as? Bool ?? true)
    }
  }

  /// The font of the code at `size` points: the chosen family, or the monospaced system font.
  func codeFont(ofSize size: CGFloat) -> NSFont {
    fontFamily.flatMap {
      NSFontManager.shared.font(withFamily: $0, traits: [], weight: Self.regularWeight, size: size)
    } ?? .monospacedSystemFont(ofSize: size, weight: .regular)
  }

  /// The families of fonts of fixed width installed on the system, by name, without the
  /// monospaced system font, which Settings offers by itself.
  public static var monospacedFamilies: [String] {
    let families = NSFontManager.shared.availableFontNames(with: .fixedPitchFontMask)?.compactMap {
      NSFont(name: $0, size: standardFontSize)?.familyName
    }
    // Hidden families start with a period, as the system font does; SF Mono may also be
    // installed by name, which would offer the system font twice.
    return Set(families ?? []).filter { !$0.hasPrefix(".") && $0 != systemFontFamilyName }
      .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
  }

  /// The sizes the code can have, in points.
  public static let fontSizes: ClosedRange<CGFloat> = 9...24

  /// The widths a tab can have, in characters.
  public static let tabWidths: ClosedRange<Int> = 2...8

  /// How strongly the spotlight may dim images: never so little that the changes do not stand
  /// out, never so much that the rest of the image is hard to read.
  public static let imageDimmings: ClosedRange<CGFloat> = 0.1...0.6

  /// How opaque the magenta of Highlight may lie over a real edit: never so faint that a slight
  /// difference, at a third of it, disappears, never so strong that the pixel below is gone.
  public static let imageHighlightOpacities: ClosedRange<CGFloat> = 0.3...0.9

  /// The tolerances a new window can start with, as in the footer: from exact to 25 %.
  public static let imageTolerances: ClosedRange<Float> = 0...0.25

  /// The dimming of the spotlight unless the user chooses another.
  nonisolated static let standardImageDimming: CGFloat = 0.25

  /// The opacity of Highlight over a real edit unless the user chooses another.
  nonisolated static let standardImageHighlightOpacity: CGFloat = 0.6

  /// The tolerance of a new window unless the user chooses another: 3 %, which leaves out the
  /// noise that saving an image again leaves, but not an edit one can see.
  static let standardImageTolerance: Float = 0.03

  /// The size of the code unless the user chooses another.
  static let standardFontSize: CGFloat = 13

  private static let standardTabWidth = 4

  /// The shares of the height above the result that a new window takes over; others leave too
  /// little of the panes above the result or of the result itself.
  private static let sourcesFractions: ClosedRange<CGFloat> = 0.1...0.9

  private static let systemFontFamilyName = "SF Mono"

  /// The weight of a regular font in the scale of the font manager.
  private static let regularWeight = 5

  /// `value` kept within `range`.
  private static func nearest(to value: CGFloat, in range: ClosedRange<CGFloat>) -> CGFloat {
    min(max(value, range.lowerBound), range.upperBound)
  }

  /// `share`, from 0 to 1, rounded to whole percent, as the sliders show it.
  private static func wholePercent<Share: BinaryFloatingPoint>(_ share: Share) -> Share {
    (share * 100).rounded() / 100
  }

  /// The share that `defaults` hold for `key`, or `standard` if they hold none, no number, or one
  /// beyond `range`.
  private static func value<Share: BinaryFloatingPoint>(
    of key: String, in defaults: UserDefaults, within range: ClosedRange<Share>, standard: Share
  ) -> Share {
    // A number, or text of one as `defaults write` stores it without a type; other text and
    // other types, which `double(forKey:)` reads as 0, are none.
    let stored: Double? =
      switch defaults.object(forKey: key) {
      case let number as NSNumber: number.doubleValue
      case let text as String: Double(text)
      default: nil
      }
    guard let stored else { return standard }
    let value = Share(stored)
    return range.contains(value) ? value : standard
  }

  private func imageLookDidChange() {
    NotificationCenter.default.post(name: Self.imageLookDidChangeNotification, object: self)
  }

  private func ignoreRulesDidChange() {
    NotificationCenter.default.post(name: Self.ignoreRulesDidChangeNotification, object: self)
  }

  private func textDidChange() {
    NotificationCenter.default.post(name: Self.textDidChangeNotification, object: self)
  }

  /// The names of the values in the user defaults.
  ///
  /// Wrapping and syntax coloring keep the names under which the windows remembered them before
  /// they became settings, so that what a window remembered is where new windows start.
  private enum Key {
    static let fontFamily = "CodeFontFamily"
    static let fontSize = "CodeFontSize"
    static let lineSpacing = "LineSpacing"
    static let tabWidth = "TabWidth"
    static let comparisonMode = "ComparisonMode"
    static let hidesBase = "HidesBase"
    static let highlightsNoSyntax = "HighlightsNoSyntax"
    static let wrapsLines = "WrapsLines"
    static let connectsChanges = "ConnectsChanges"
    static let showsSingleColumn = "ShowsSingleColumn"
    static let toolbarsWithArrangement = "ToolbarsWithArrangement"
    static let toolbarsWithImageViews = "ToolbarsWithImageViews"
    static let showsInvisibles = "ShowsInvisibles"
    static let staysOnDecidedConflict = "StaysOnDecidedConflict"
    static let imageView = "ImageView"
    static let hidesImageSpotlight = "HidesImageSpotlight"
    static let imageDimming = "ImageDimming"
    static let imageHighlightOpacity = "ImageHighlightOpacity"
    static let imageTolerance = "ImageTolerance"
    static let hidesFooter = "HidesFooter"
    static let hidesFileList = "HidesFileList"
    static let showsIdenticalFiles = "ShowsIdenticalFiles"
    static let sourcesFraction = "SourcesFraction"
    static let enabledBuiltInIgnoreRules = "EnabledBuiltInIgnoreRules"
    static let customIgnoreRules = "IgnoreRules"
  }

  /// The names of the values of one of the user's own ignore rules, a dictionary in the array of
  /// ``Key/customIgnoreRules``.
  private enum RuleKey {
    static let name = "Name"
    static let pattern = "Pattern"
    static let isEnabled = "Enabled"
  }
}

/// The kinds of session window, each of which opens where the last one of its kind closed.
enum SessionWindowKind {
  /// A merge, with the result below its inputs.
  case merge

  /// A comparison of two files.
  case comparison

  /// A comparison of several files, with their list in a sidebar.
  case collection

  fileprivate var frameKey: String {
    switch self {
    case .merge: "MergeWindowFrame"
    case .comparison: "ComparisonWindowFrame"
    case .collection: "CollectionWindowFrame"
    }
  }
}

/// How far apart the lines of the code are, as a multiple of the font size.
public enum LineSpacing: Sendable, CaseIterable {
  /// Lines 1.3 times the font size apart.
  case compact

  /// Lines 1.5 times the font size apart.
  case standard

  /// Lines 1.7 times the font size apart.
  case spacious

  /// The height of a row as a multiple of the font size.
  var multiple: CGFloat {
    switch self {
    case .compact: 1.3
    case .standard: 1.5
    case .spacious: 1.7
    }
  }

  fileprivate var storedName: String {
    switch self {
    case .compact: "compact"
    case .standard: "standard"
    case .spacious: "spacious"
    }
  }

  fileprivate init?(storedName: String) {
    guard let spacing = Self.allCases.first(where: { $0.storedName == storedName }) else {
      return nil
    }
    self = spacing
  }
}

extension ImageView {
  fileprivate var storedName: String {
    switch self {
    case .sideBySide: "sideBySide"
    case .highlight: "highlight"
    case .swipe: "swipe"
    case .toggle: "toggle"
    }
  }

  fileprivate init?(storedName: String) {
    guard let view = Self.allCases.first(where: { $0.storedName == storedName }) else {
      return nil
    }
    self = view
  }
}

extension ComparisonMode {
  fileprivate var storedName: String {
    switch self {
    case .exact: "exact"
    case .ignoreLineEndings: "ignoreLineEndings"
    case .ignoreWhitespaceAmount: "ignoreWhitespaceAmount"
    case .ignoreAllWhitespace: "ignoreAllWhitespace"
    }
  }

  fileprivate init?(storedName: String) {
    guard let mode = Self.allCases.first(where: { $0.storedName == storedName }) else {
      return nil
    }
    self = mode
  }
}
