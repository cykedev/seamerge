import AppKit
import PaneKit
import SyntaxKit

/// The footer of a session window: on the leading side the comparison mode and the language the
/// code is colored as, each in a pop-up button, beside them the toggles of how the panes show
/// the files, and after them how many lines are collapsed.
///
/// The pop-up button of the language also chooses what the files show as, where there is a choice:
/// plain text needs no control of its own for that. Beside images and bytes, the choice is all that
/// it holds.
///
/// While the window shows images, it shows only what acts on them: the toggle of the spotlight
/// on their changes, the slider of the tolerance with its name and value, and at the trailing end
/// how images of different sizes line up and how large they show with the buttons of the zoom.
///
/// While the window shows bytes, it shows how they line up in place of the comparison mode, the
/// toggle that collapses equal rows and how many bytes they hide.
///
/// It answers how the files are compared and shown now, and changes that quickly. Every entry
/// sends the action of a command of the window, which the main menu offers with its key
/// equivalent as well; the footer keeps no state of its own and shows what the window tells it.
///
/// The footer stands in the bottom border of the window, which the system draws; it has no
/// surface of its own. When the window gets narrow, the number of collapsed lines goes first, then
/// the pop-up button shortens its title; the symbols stay.
@MainActor
final class SessionFooterView: NSView {
  /// What the footer shows: the comparison mode, the state of each toggle and the number of
  /// collapsed lines.
  struct State: Equatable {
    /// The command of the comparison mode in effect, or beside bytes of how they line up.
    var mode: SessionCommand

    /// Whether the choice of `mode` can change now.
    var canChangeMode: Bool

    /// The tolerance of the comparison of images in effect, from 0 to 1, which the footer offers
    /// with a slider, or `nil` while the window does not highlight the changed pixels of images.
    var imageTolerance: Float?

    /// How large the images show, in percent of their actual size, which the zoom at the trailing
    /// end of the footer shows with its buttons, or `nil` while the window shows no images; while
    /// it shows images, the footer hides what acts on text alone, which keeps its state.
    var imageZoom: Int?

    /// Whether the images show the spotlight on their changes, which a toggle at the leading end
    /// switches, or `nil` while the window shows no compared images.
    var imageSpotlight: Bool?

    /// The commands of the zoom of images that can act now.
    var validZoomCommands: Set<SessionCommand> = []

    /// How images of different sizes line up, which a choice before the zoom offers, or `nil`
    /// while the window shows no images of different sizes together.
    var imageAlignment: ImageAlignment?

    /// The state of each toggle of the footer, and whether it can act now.
    var toggles: [FooterToggle: Toggle]

    /// Whether the footer shows any control of images.
    var showsAnyImageControl: Bool {
      imageZoom != nil || imageTolerance != nil || imageSpotlight != nil || imageAlignment != nil
    }

    /// The choice of the language in effect.
    var syntaxChoice: SyntaxChoice

    /// The language the code is colored as, which the pop-up button shows as its title.
    var language: String

    /// The title of Automatic, with the language the window recognized.
    var automaticTitle: String

    /// Whether a language can be chosen now.
    var canChooseSyntax: Bool

    /// What the files show as, or `nil` while the window shows none of them.
    var shownView: FileView?

    /// What the files can show as, which the pop-up button of the language offers if it is more
    /// than one.
    var offeredViews: Set<FileView> = []

    /// Whether there is a choice of what the files show as.
    var offersOtherViews: Bool { offeredViews.count > 1 }

    /// Whether the window shows a single column, in which some toggles cannot act.
    var showsSingleColumn: Bool

    /// What the bars of unchanged lines or bytes hide, in all.
    var hidden: Hidden

    /// The number of lines or bytes that bars hide.
    enum Hidden: Equatable {
      /// Lines of the files, which the window shows.
      case lines(Int)

      /// Bytes of the files, which the window shows in place of their lines.
      case bytes(Int)
    }

    /// Whether the window shows bytes, on which of the toggles only that of the collapsed runs
    /// acts.
    var showsBytes: Bool {
      if case .bytes = hidden { true } else { false }
    }

    /// The state of a toggle.
    struct Toggle: Equatable {
      /// On, off, or mixed for the collapsed lines while some runs are expanded.
      var state: NSControl.StateValue

      /// Whether a click acts now.
      var isEnabled: Bool
    }
  }

  /// The commands of the comparison modes, in the order the pop-up button lists them.
  static let modeCommands: [SessionCommand] = [
    .compareExactly, .ignoreLineEndings, .ignoreWhitespaceChanges, .ignoreAllWhitespace,
  ]

  /// The commands of how bytes line up, which the pop-up button lists beside bytes.
  private static let alignmentCommands: [SessionCommand] = [.alignInsertedBytes, .compareByOffset]

  private let comparisonButton = NSPopUpButton(frame: .zero, pullsDown: false)

  /// The commands that the pop-up button lists now.
  private var listedCommands: [SessionCommand] = []

  /// The controls of images, once the footer has made them.
  ///
  /// The footer makes them the first time it shows images or is asked for one of them: most
  /// windows show only text, and making the controls would hold up each of them as it opens.
  private var madeImageControls: ImageControls?
  private let syntaxButton = NSPopUpButton(frame: .zero, pullsDown: false)

  /// The width of the pop-up button of the language: room for the longest name of a language,
  /// so that its width does not change with the language.
  private(set) var syntaxButtonWidth: CGFloat = 0

  /// The width of the same button beside images and bytes, room for the longest name of a view.
  private var viewButtonWidth: CGFloat = 0

  /// Whether the footer shows the controls of bytes: how they line up, and the toggle of the
  /// collapsed runs.
  private var showsByteControls = false

  /// The items of the pop-up button of the language that choose one, with the separators between
  /// them, and the items below them that choose what the files show as, with their heading.
  private var languageItems: [NSMenuItem] = []
  private var viewHeadingItems: [NSMenuItem] = []
  private var viewItems: [(view: FileView, item: NSMenuItem)] = []

  /// The item whose title the pop-up button of the language shows: the language in effect, also
  /// while Automatic is chosen, whose own title is longer.
  private let syntaxTitleItem = NSMenuItem()
  private let toggleButtons: [(toggle: FooterToggle, button: FooterToggleButton)]

  /// The number of collapsed lines, which the footer carries as its value for VoiceOver too.
  private let hiddenLinesLabel = NSTextField(labelWithString: "")

  /// The color of the number of collapsed lines: quieter than the controls, and still 4.5 : 1 on
  /// the bottom border of the window.
  var quietTextColor = NSColor.secondaryLabelColor {
    didSet { hiddenLinesLabel.textColor = quietTextColor }
  }

  /// The theme of the panes, whose outline of the toggles the mixed state takes.
  var theme = Theme() {
    didSet {
      for (_, button) in toggleButtons {
        button.outlineColor = theme.toggleOutlineColor
      }
    }
  }

  /// Creates a footer with `toggles`, in their order.
  init(toggles: [FooterToggle]) {
    toggleButtons = toggles.map { ($0, Self.button(for: $0)) }
    super.init(frame: CGRect(x: 0, y: 0, width: 400, height: WindowMetrics.footerHeight))
    comparisonButton.controlSize = .small
    comparisonButton.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small))
    comparisonButton.setAccessibilityLabel(SessionCommand.comparisonModeLabel)
    (comparisonButton.cell as? NSPopUpButtonCell)?.lineBreakMode = .byTruncatingTail
    list(Self.modeCommands, help: SessionCommand.comparisonModeHelp)
    addSubview(comparisonButton)
    setUpSyntaxButton()
    addSubview(syntaxButton)
    for (_, button) in toggleButtons {
      addSubview(button)
    }
    setUpHiddenLinesLabel()
    addSubview(hiddenLinesLabel)
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityLabel(
      String(
        localized: "Footer", bundle: .module,
        comment: "VoiceOver: the footer with the comparison mode and the view toggles."))
  }

  /// Lists `commands` in the pop-up button of the comparison, with `help` as its help tag, unless it
  /// lists them already.
  private func list(_ commands: [SessionCommand], help: String) {
    guard commands != listedCommands else { return }
    listedCommands = commands
    comparisonButton.toolTip = help
    comparisonButton.menu?.items = commands.map { command in
      let item = NSMenuItem(title: command.title, action: command.action, keyEquivalent: "")
      item.toolTip = command.help
      return item
    }
  }

  /// The controls of images: the toggle of the spotlight, the slider of the tolerance with its
  /// name and value, the choice of the alignment, and the zoom with its value and buttons; all
  /// hidden until the footer shows them.
  @MainActor
  private struct ImageControls {
    let toleranceSlider = NSSlider(
      value: 0, minValue: 0, maxValue: Double(SessionWindowController.largestImageTolerance),
      target: nil, action: #selector(SessionWindowController.chooseImageTolerance(_:)))
    let toleranceLabel = NSTextField(labelWithString: "")
    let toleranceNameLabel = NSTextField(labelWithString: SessionCommand.imageToleranceLabel)
    let zoomLabel = NSTextField(labelWithString: "")
    let zoomButtons = SessionFooterView.zoomCommands.map { SessionFooterView.zoomButton($0) }
    let spotlightButton = SessionFooterView.spotlightToggle()
    let alignmentControl = SessionFooterView.alignmentChoice()

    /// The controls in the order in which they follow the comparison mode among the views of the
    /// footer.
    var views: [NSView] {
      [toleranceNameLabel, toleranceSlider, toleranceLabel, spotlightButton, alignmentControl]
        + [zoomLabel] + zoomButtons
    }
  }

  /// The controls of images, which the footer makes now unless it has made them before.
  private var imageControls: ImageControls {
    if let madeImageControls {
      return madeImageControls
    }
    let controls = ImageControls()
    madeImageControls = controls
    setUpToleranceSlider()
    setUpZoomLabel()
    var previous: NSView = comparisonButton
    for view in controls.views {
      addSubview(view, positioned: .above, relativeTo: previous)
      previous = view
    }
    return controls
  }

  // The controls of images by name, made on first use.
  private var toleranceSlider: NSSlider { imageControls.toleranceSlider }
  private var toleranceLabel: NSTextField { imageControls.toleranceLabel }
  private var toleranceNameLabel: NSTextField { imageControls.toleranceNameLabel }
  private var zoomLabel: NSTextField { imageControls.zoomLabel }
  private var zoomButtons: [NSButton] { imageControls.zoomButtons }
  private var spotlightButton: FooterToggleButton { imageControls.spotlightButton }
  private var alignmentControl: NSSegmentedControl { imageControls.alignmentControl }

  /// Makes the value of the zoom of images, how large they show.
  private func setUpZoomLabel() {
    zoomLabel.font = comparisonButton.font
    zoomLabel.textColor = .secondaryLabelColor
    zoomLabel.alignment = .right
    zoomLabel.isHidden = true
  }

  /// The button of the zoom of images that sends `command`, Zoom Out, Zoom In or Zoom to Fit,
  /// with its symbol, as the View menu offers them with their keys.
  private static func zoomButton(_ command: SessionCommand) -> NSButton {
    let symbol =
      switch command {
      case .zoomOut: "minus.magnifyingglass"
      case .zoomIn: "plus.magnifyingglass"
      default: "arrow.down.right.and.arrow.up.left"
      }
    let button = NSButton(
      image: NSImage(systemSymbolName: symbol, accessibilityDescription: command.title)
        ?? NSImage(),
      target: nil, action: command.action)
    button.bezelStyle = .accessoryBarAction
    button.controlSize = .small
    button.toolTip = command.help ?? command.title
    button.setAccessibilityLabel(command.title)
    button.isHidden = true
    return button
  }

  /// The toggle of the spotlight on the changes of images: a toggle of the footer, its symbol in
  /// the accent color on a gray area while it is on, that sends Spotlight Changes.
  private static func spotlightToggle() -> FooterToggleButton {
    let command = SessionCommand.toggleChangeSpotlight
    let button = FooterToggleButton(
      title: "",
      image: NSImage(systemSymbolName: "light.max", accessibilityDescription: command.title)
        ?? NSImage(),
      target: nil, action: command.action)
    button.setButtonType(.pushOnPushOff)
    button.isBordered = false
    button.controlSize = .small
    button.imagePosition = .imageOnly
    button.toolTip = command.help ?? command.title
    button.setAccessibilityLabel(command.title)
    button.isHidden = true
    return button
  }

  /// The choice of how images of different sizes line up: a segment with the symbol of each
  /// alignment, which sends its command.
  private static func alignmentChoice() -> NSSegmentedControl {
    let alignments = ImageAlignment.allCases
    let control = NSSegmentedControl(
      images: alignments.map { alignment in
        NSImage(
          systemSymbolName: alignment.symbolName,
          accessibilityDescription: alignment.command.title) ?? NSImage()
      },
      trackingMode: .selectOne, target: nil,
      action: #selector(SessionWindowController.chooseImageAlignment(_:)))
    control.controlSize = .small
    for (segment, alignment) in alignments.enumerated() {
      control.setToolTip(alignment.command.help ?? alignment.command.title, forSegment: segment)
      control.setWidth(Self.zoomButtonWidth, forSegment: segment)
    }
    control.setAccessibilityLabel(
      String(
        localized: "Alignment", bundle: .module,
        comment: "VoiceOver: the choice in the footer of how images of different sizes line up."))
    control.isHidden = true
    return control
  }

  /// The toggle of the spotlight on the changes of images.
  var imageSpotlightButton: NSButton {
    spotlightButton
  }

  /// The choice of how images of different sizes line up.
  var imageAlignmentControl: NSSegmentedControl {
    alignmentControl
  }

  /// The buttons of the zoom of images: Zoom Out, Zoom In and Zoom to Fit.
  var imageZoomButtons: [NSButton] {
    zoomButtons
  }

  /// How large the images show, next to the buttons of the zoom.
  var imageZoomField: NSTextField {
    zoomLabel
  }

  /// The commands of the buttons of the zoom of images, in their order.
  static let zoomCommands: [SessionCommand] = [.zoomOut, .zoomIn, .zoomToFit]

  /// The width of a button of the zoom.
  private static let zoomButtonWidth: CGFloat = 26

  /// The width of the value of the zoom, room for “3200 %”.
  private static let zoomLabelWidth: CGFloat = 52

  /// The width of the zoom of images: its value and its buttons, with room before them.
  private var zoomWidth: CGFloat {
    Self.zoomLabelWidth + WindowMetrics.footerToggleSpacing + zoomButtonsWidth
      + WindowMetrics.footerGroupSpacing
  }

  /// The width of the buttons of the zoom side by side.
  private var zoomButtonsWidth: CGFloat {
    CGFloat(Self.zoomCommands.count) * Self.zoomButtonWidth
      + CGFloat(Self.zoomCommands.count - 1) * WindowMetrics.footerToggleSpacing
  }

  /// The width of the choice of the alignment with the room before the zoom, if the footer shows
  /// it.
  private var alignmentWidth: CGFloat {
    alignmentControl.isHidden
      ? 0 : alignmentControl.intrinsicContentSize.width + WindowMetrics.footerGroupSpacing
  }

  /// Whether the footer shows the controls of images.
  private var showsImageControls: Bool {
    madeImageControls.map { !$0.zoomLabel.isHidden } ?? false
  }

  /// Makes the slider of the tolerance, which sends its value as it moves, and its value.
  private func setUpToleranceSlider() {
    toleranceSlider.controlSize = .small
    toleranceSlider.isContinuous = true
    toleranceSlider.toolTip = SessionCommand.imageToleranceHelp
    toleranceSlider.setAccessibilityLabel(SessionCommand.imageToleranceLabel)
    toleranceSlider.isHidden = true
    toleranceLabel.font = comparisonButton.font
    toleranceLabel.textColor = .secondaryLabelColor
    toleranceLabel.isHidden = true
    toleranceLabel.setAccessibilityElement(false)
    // The name before the slider says what it chooses; VoiceOver hears it from the slider.
    toleranceNameLabel.font = comparisonButton.font
    toleranceNameLabel.textColor = .secondaryLabelColor
    toleranceNameLabel.isHidden = true
    toleranceNameLabel.setAccessibilityElement(false)
  }

  /// Gives the pop-up button of the language the choices of the Syntax menu.
  private func setUpSyntaxButton() {
    syntaxButton.controlSize = .small
    syntaxButton.font = comparisonButton.font
    syntaxButton.setAccessibilityLabel(SyntaxChoice.menuTitle)
    guard let cell = syntaxButton.cell as? NSPopUpButtonCell, let menu = syntaxButton.menu else {
      return
    }
    cell.lineBreakMode = .byTruncatingTail
    for group in SyntaxChoice.groups {
      languageItems += (languageItems.isEmpty ? [] : [.separator()]) + group.map { $0.menuItem() }
    }
    viewHeadingItems = [
      .separator(), .sectionHeader(title: SessionCommand.fileViewLabel),
    ]
    viewItems = FileView.allCases.map { view in
      let item = NSMenuItem(
        title: view.command.title, action: view.command.action, keyEquivalent: "")
      item.toolTip = view.command.help
      return (view, item)
    }
    menu.items = languageItems + viewHeadingItems + viewItems.map(\.item)
    cell.usesItemFromMenu = false
    cell.menuItem = syntaxTitleItem
    let titles = SyntaxChoice.groups.joined().map {
      $0.languageTitle(of: $0.language(detected: .plainText))
    }
    syntaxButtonWidth = width(of: cell, forWidestOf: titles)
    viewButtonWidth = width(of: cell, forWidestOf: viewItems.map(\.item.title))
    syntaxTitleItem.title = ""
  }

  /// The width that `cell`, that of the pop-up button of the language, takes for the widest of
  /// `titles`.
  private func width(of cell: NSPopUpButtonCell, forWidestOf titles: [String]) -> CGFloat {
    Self.widestTitles(of: titles, in: syntaxButton.font).map { title in
      syntaxTitleItem.title = title
      return cell.cellSize.width.rounded(.up)
    }.max() ?? 0
  }

  /// Sets up the number of collapsed lines as quiet text in the size of the controls; VoiceOver
  /// hears it as the value of the footer rather than as text of its own.
  private func setUpHiddenLinesLabel() {
    hiddenLinesLabel.font = comparisonButton.font
    hiddenLinesLabel.textColor = quietTextColor
    hiddenLinesLabel.lineBreakMode = .byClipping
    hiddenLinesLabel.toolTip = String(
      localized: "Show them with View > Show All Lines", bundle: .module,
      comment: "Help tag of the number of collapsed lines in the footer.")
    hiddenLinesLabel.setAccessibilityElement(false)
    hiddenLinesLabel.isHidden = true
  }

  /// The titles of `titles` that come within a point of the widest in `font`.
  ///
  /// A pop-up button grows with the width of its title. It takes a moment to tell its size for
  /// one title, the text alone hardly any, so the button measures only the titles that may be
  /// the widest.
  static func widestTitles(of titles: [String], in font: NSFont?) -> [String] {
    let attributes: [NSAttributedString.Key: Any] = font.map { [.font: $0] } ?? [:]
    let widths = titles.map { NSAttributedString(string: $0, attributes: attributes).size().width }
    guard let widest = widths.max() else { return [] }
    return zip(titles, widths).filter { $0.1 >= widest - 1 }.map(\.0)
  }

  /// Footers are never archived.
  required init?(coder: NSCoder) {
    nil
  }

  /// The toggles of the footer, in their order.
  var toggles: [FooterToggle] {
    toggleButtons.map(\.toggle)
  }

  /// The button of `toggle`, if the footer has it.
  func button(of toggle: FooterToggle) -> NSButton? {
    toggleButtons.first { $0.toggle == toggle }?.button
  }

  /// The pop-up button of the comparison mode.
  var comparisonModeButton: NSPopUpButton {
    comparisonButton
  }

  /// The slider of the tolerance of images.
  var imageToleranceSlider: NSSlider {
    toleranceSlider
  }

  /// The value of the tolerance next to its slider.
  var imageToleranceField: NSTextField {
    toleranceLabel
  }

  /// The name of the tolerance before its slider.
  var imageToleranceNameField: NSTextField {
    toleranceNameLabel
  }

  /// The width of the name of the tolerance, its slider and its value, if the footer shows them.
  private var toleranceWidth: CGFloat {
    toleranceSlider.isHidden
      ? 0
      : toleranceNameWidth + WindowMetrics.footerToggleSpacing + Self.toleranceSliderWidth
        + WindowMetrics.footerToggleSpacing + Self.toleranceLabelWidth
  }

  /// The width of the name of the tolerance, as its cell measures it.
  private var toleranceNameWidth: CGFloat {
    (toleranceNameLabel.cell?.cellSize.width ?? 0).rounded(.up)
  }

  /// The width of the slider of the tolerance.
  private static let toleranceSliderWidth: CGFloat = 120

  /// The width of the value of the tolerance, room for “25 %” and “Exact”.
  private static let toleranceLabelWidth: CGFloat = 40

  /// The pop-up button of the language.
  var syntaxChoiceButton: NSPopUpButton {
    syntaxButton
  }

  /// The number of collapsed lines, hidden while none is collapsed or the footer lacks the room.
  var hiddenLinesField: NSTextField {
    hiddenLinesLabel
  }

  /// Shows `state`: the comparison mode, or how the bytes line up, and each toggle with the command
  /// a click sends now.
  func show(_ state: State) {
    if state.showsBytes {
      list(Self.alignmentCommands, help: SessionCommand.byteAlignmentHelp)
    } else {
      list(Self.modeCommands, help: SessionCommand.comparisonModeHelp)
    }
    if let index = listedCommands.firstIndex(of: state.mode),
      comparisonButton.indexOfSelectedItem != index
    {
      comparisonButton.selectItem(at: index)
    }
    comparisonButton.isEnabled = state.canChangeMode
    let showsImages = state.imageZoom != nil
    let showsLines = !showsImages && !state.showsBytes
    comparisonButton.isHidden = showsImages
    showsByteControls = state.showsBytes
    for (toggle, button) in toggleButtons {
      button.isHidden = !showsLines && !(state.showsBytes && toggle == .collapsedLines)
    }
    showLanguageAndView(state, besideLines: showsLines)
    for (toggle, button) in toggleButtons {
      let toggleState = state.toggles[toggle] ?? State.Toggle(state: .off, isEnabled: false)
      button.state = toggleState.state
      button.isEnabled = toggleState.isEnabled
      button.contentTintColor =
        toggleState.isEnabled ? Self.symbolColor(in: toggleState.state) : .disabledControlTextColor
      button.action = toggle.command(in: toggleState.state).action
      button.toolTip =
        toggleState.isEnabled
        ? toggle.help(in: toggleState.state, ofBytes: state.showsBytes)
        : toggle.disabledHelp(
          showsSingleColumn: state.showsSingleColumn, ofBytes: state.showsBytes)
      button.setAccessibilityValueDescription(
        toggle.accessibilityValue(in: toggleState.state, ofBytes: state.showsBytes))
    }
    // Controls of images that the footer has not made yet need no hiding.
    if state.showsAnyImageControl || madeImageControls != nil {
      showImageControls(state)
    }
    show(state.hidden)
    needsLayout = true
  }

  /// Shows in the pop-up button of the language the choice of one and of what the files show as,
  /// titled with the language `besideLines`, else with the view.
  private func showLanguageAndView(_ state: State, besideLines: Bool) {
    syntaxButton.isHidden = !besideLines && !state.offersOtherViews
    for item in languageItems {
      item.isHidden = !besideLines
      guard let choice = SyntaxChoice(item: item) else { continue }
      item.state = choice == state.syntaxChoice ? .on : .off
      if choice == .automatic {
        item.title = state.automaticTitle
      }
    }
    for item in viewHeadingItems {
      item.isHidden = !besideLines || !state.offersOtherViews
    }
    for (view, item) in viewItems {
      item.isHidden = !state.offersOtherViews
      item.state = view == state.shownView ? .on : .off
    }
    let title = besideLines ? state.language : state.shownView?.command.title ?? ""
    if syntaxTitleItem.title != title {
      syntaxTitleItem.title = title
      syntaxButton.synchronizeTitleAndSelectedItem()
    }
    syntaxButton.isEnabled = state.canChooseSyntax || state.offersOtherViews
    syntaxButton.toolTip =
      !besideLines
      ? SessionCommand.fileViewHelp
      : state.canChooseSyntax ? SyntaxChoice.help : SyntaxChoice.disabledHelp
    syntaxButton.setAccessibilityLabel(
      besideLines ? SyntaxChoice.menuTitle : SessionCommand.fileViewLabel)
  }

  /// Shows the controls of images as `state` says, and hides those it has no value for.
  private func showImageControls(_ state: State) {
    toleranceNameLabel.isHidden = state.imageTolerance == nil
    toleranceSlider.isHidden = state.imageTolerance == nil
    toleranceLabel.isHidden = state.imageTolerance == nil
    if let tolerance = state.imageTolerance {
      if abs(toleranceSlider.doubleValue - Double(tolerance)) > 0.0001 {
        toleranceSlider.doubleValue = Double(tolerance)
      }
      let text = SessionWindowController.toleranceText(tolerance)
      toleranceLabel.stringValue = text
      toleranceSlider.setAccessibilityValueDescription(text)
    }
    spotlightButton.isHidden = state.imageSpotlight == nil
    if let isOn = state.imageSpotlight {
      spotlightButton.state = isOn ? .on : .off
      spotlightButton.contentTintColor = Self.symbolColor(in: spotlightButton.state)
      spotlightButton.setAccessibilityValueDescription(
        isOn
          ? String(
            localized: "On", bundle: .module, comment: "VoiceOver: a footer toggle that is on.")
          : String(
            localized: "Off", bundle: .module, comment: "VoiceOver: a footer toggle that is off."))
    }
    alignmentControl.isHidden = state.imageAlignment == nil
    if let alignment = state.imageAlignment,
      let segment = ImageAlignment.allCases.firstIndex(of: alignment),
      alignmentControl.selectedSegment != segment
    {
      alignmentControl.selectedSegment = segment
    }
    zoomLabel.isHidden = state.imageZoom == nil
    for (button, command) in zip(zoomButtons, Self.zoomCommands) {
      button.isHidden = state.imageZoom == nil
      button.isEnabled = state.validZoomCommands.contains(command)
    }
    if let zoom = state.imageZoom {
      zoomLabel.stringValue = String(
        localized: "\(zoom) %", bundle: .module,
        comment: "Footer: how large images show, in percent of their actual size, such as 200 %.")
    }
  }

  /// Shows how many lines or bytes are collapsed, and nothing while none is.
  private func show(_ hidden: State.Hidden) {
    let texts: (label: String, value: String?) =
      switch hidden {
      case .lines(0), .bytes(0): ("", nil)
      case .lines(let count):
        (
          String(
            localized: "\(count) Lines Hidden", bundle: .module,
            comment:
              "Footer: how many unchanged lines the bars hide in all, such as 51 Lines Hidden."),
          String(
            localized: "\(count) lines hidden", bundle: .module,
            comment: "VoiceOver: the value of the footer, how many unchanged lines are collapsed.")
        )
      case .bytes(let count):
        (
          String(
            localized: "\(count) Bytes Hidden", bundle: .module,
            comment:
              "Footer: how many unchanged bytes the bars hide in all, such as 2,576 Bytes Hidden."),
          String(
            localized: "\(count) bytes hidden", bundle: .module,
            comment: "VoiceOver: the value of the footer, how many unchanged bytes are collapsed.")
        )
      }
    hiddenLinesLabel.stringValue = texts.label
    setAccessibilityValue(texts.value)
  }

  /// The width of the choice of what the files show as beside images and bytes, with the `room`
  /// after it, if the footer shows it.
  private func viewChoiceWidth(with room: CGFloat) -> CGFloat {
    syntaxButton.isHidden ? 0 : viewButtonWidth + room
  }

  /// The narrowest the footer gets with everything in view: the pop-up buttons at the width of
  /// their longest titles and the toggles beside them.
  var minimumWidth: CGFloat {
    guard !showsImageControls else {
      // Images: the toggle of the spotlight, the tolerance where pixels are compared, the zoom.
      let spotlightWidth =
        spotlightButton.isHidden ? 0 : toggleWidth + WindowMetrics.footerGroupSpacing
      return WindowMetrics.footerInset * 2 + viewChoiceWidth(with: WindowMetrics.footerGroupSpacing)
        + spotlightWidth + toleranceWidth + alignmentWidth + zoomWidth
    }
    guard !showsByteControls else {
      return WindowMetrics.footerInset * 2 + comparisonButton.intrinsicContentSize.width
        + viewChoiceWidth(with: WindowMetrics.footerPopUpSpacing) + WindowMetrics.footerGroupSpacing
        + toggleWidth
    }
    return WindowMetrics.footerInset * 2 + comparisonButton.intrinsicContentSize.width
      + WindowMetrics.footerPopUpSpacing + syntaxButtonWidth + WindowMetrics.footerGroupSpacing
      + togglesWidth
  }

  override func layout() {
    super.layout()
    guard !showsImageControls else {
      layOutImageControls()
      return
    }
    guard !showsByteControls else {
      layOutByteControls()
      return
    }
    var room =
      bounds.width - WindowMetrics.footerInset * 2 - WindowMetrics.footerPopUpSpacing
      - WindowMetrics.footerGroupSpacing - togglesWidth
    var x = WindowMetrics.footerInset
    // The comparison mode shortens its title first; the language keeps the width of the
    // longest name as long as it can, so that the toggles stay where they are.
    let syntaxWidth = min(
      syntaxButtonWidth, max(room - Self.shortestPopUpWidth, Self.shortestPopUpWidth))
    room -= syntaxWidth
    let popUpWidth = min(comparisonButton.intrinsicContentSize.width, max(room, 0))
    place(comparisonButton, x: x, width: popUpWidth)
    x += popUpWidth + WindowMetrics.footerPopUpSpacing
    place(
      syntaxButton, x: x, width: syntaxWidth, height: comparisonButton.intrinsicContentSize.height)
    x += syntaxWidth + WindowMetrics.footerGroupSpacing
    // The toggles take the height of the pop-up button, so that all controls share one middle
    // and one height.
    let height = comparisonButton.intrinsicContentSize.height
    for (_, button) in toggleButtons {
      place(button, x: x, width: toggleWidth, height: height)
      x += toggleWidth + WindowMetrics.footerToggleSpacing
    }
    layOutHiddenLines()
  }

  /// Places the controls of bytes: how they line up, which shortens its title where the room ends,
  /// what the files show as, the toggle of the collapsed runs, and how many bytes these hide.
  private func layOutByteControls() {
    let size = comparisonButton.intrinsicContentSize
    let viewWidth = viewChoiceWidth(with: WindowMetrics.footerPopUpSpacing)
    let room =
      bounds.width - WindowMetrics.footerInset * 2 - viewWidth - WindowMetrics.footerGroupSpacing
      - toggleWidth
    let width = min(size.width, max(room, 0))
    place(comparisonButton, x: WindowMetrics.footerInset, width: width)
    let end = WindowMetrics.footerInset + width
    if !syntaxButton.isHidden {
      place(
        syntaxButton, x: end + WindowMetrics.footerPopUpSpacing, width: viewButtonWidth,
        height: size.height)
    }
    if let button = button(of: .collapsedLines) {
      place(
        button, x: end + viewWidth + WindowMetrics.footerGroupSpacing, width: toggleWidth,
        height: size.height)
    }
    layOutHiddenLines()
  }

  /// Places the controls of images: what the files show as, the toggle of the spotlight, and the
  /// tolerance with its name and value at the leading end, and the zoom at the trailing end, where
  /// the eye looks for the size of a picture.
  private func layOutImageControls() {
    hiddenLinesLabel.isHidden = true
    let height = comparisonButton.intrinsicContentSize.height
    var leading = WindowMetrics.footerInset
    if !syntaxButton.isHidden {
      place(syntaxButton, x: leading, width: viewButtonWidth, height: height)
      leading += viewButtonWidth + WindowMetrics.footerGroupSpacing
    }
    if !spotlightButton.isHidden {
      place(spotlightButton, x: leading, width: toggleWidth, height: height)
      leading += toggleWidth + WindowMetrics.footerGroupSpacing
    }
    if !toleranceSlider.isHidden {
      let nameWidth = toleranceNameWidth
      place(
        toleranceNameLabel, x: leading, width: nameWidth,
        height: toleranceNameLabel.intrinsicContentSize.height)
      leading += nameWidth + WindowMetrics.footerToggleSpacing
      place(toleranceSlider, x: leading, width: Self.toleranceSliderWidth, height: height)
      place(
        toleranceLabel,
        x: leading + Self.toleranceSliderWidth + WindowMetrics.footerToggleSpacing,
        width: Self.toleranceLabelWidth, height: toleranceLabel.intrinsicContentSize.height)
    }
    var x = bounds.width - WindowMetrics.footerInset - zoomButtonsWidth
    let zoomLabelX = x - WindowMetrics.footerToggleSpacing - Self.zoomLabelWidth
    place(
      zoomLabel, x: zoomLabelX, width: Self.zoomLabelWidth,
      height: zoomLabel.intrinsicContentSize.height)
    if !alignmentControl.isHidden {
      let width = alignmentControl.intrinsicContentSize.width
      place(
        alignmentControl, x: zoomLabelX - WindowMetrics.footerGroupSpacing - width, width: width,
        height: height)
    }
    for button in zoomButtons {
      place(button, x: x, width: Self.zoomButtonWidth, height: height)
      x += Self.zoomButtonWidth + WindowMetrics.footerToggleSpacing
    }
  }

  /// Places the number of collapsed lines after the toggles if it fits beside the controls at
  /// their full widths, and hides it otherwise, before a pop-up button shortens its title.
  private func layOutHiddenLines() {
    let x = minimumWidth - WindowMetrics.footerInset + WindowMetrics.footerGroupSpacing
    // The intrinsic size of a label may lag behind its text; its cell measures the text as is.
    let width = (hiddenLinesLabel.cell?.cellSize.width ?? 0).rounded(.up)
    hiddenLinesLabel.isHidden =
      hiddenLinesLabel.stringValue.isEmpty
      || x + width > bounds.width - WindowMetrics.footerInset
    guard !hiddenLinesLabel.isHidden else { return }
    place(hiddenLinesLabel, x: x, width: width)
  }

  /// Places `control` at `x` with `width` and `height`, its own unless given, centered in the
  /// height of the footer, on whole points.
  private func place(_ control: NSControl, x: CGFloat, width: CGFloat, height: CGFloat? = nil) {
    let height = height ?? control.intrinsicContentSize.height
    control.frame = backingAlignedRect(
      CGRect(x: x, y: ((bounds.height - height) / 2).rounded(), width: width, height: height),
      options: .alignAllEdgesNearest)
  }

  /// The least width of a pop-up button of the footer before it gives way: room for a few
  /// letters of its title and its arrows.
  private static let shortestPopUpWidth: CGFloat = 60

  /// The width of the toggles side by side.
  private var togglesWidth: CGFloat {
    let count = CGFloat(toggleButtons.count)
    return toggleWidth * count + WindowMetrics.footerToggleSpacing * max(count - 1, 0)
  }

  /// The width of every toggle: room for the widest symbol, and no less than the standard
  /// width, so that the symbols stand evenly.
  private var toggleWidth: CGFloat {
    let widest = toggleButtons.map { $0.button.image?.size.width ?? 0 }.max() ?? 0
    let needed = widest + 2 * WindowMetrics.footerSymbolPadding
    return max(WindowMetrics.footerSymbolButtonWidth, needed.rounded(.up))
  }

  /// The color of the symbol of a toggle in `state` that can act.
  ///
  /// It is the accent color while the toggle is on, as the toggles in the bars of a window show
  /// it, and secondary while it is off or mixed. A toggle that cannot act is dimmed as any
  /// control is.
  static func symbolColor(in state: NSControl.StateValue) -> NSColor {
    state == .on ? onSymbolColor : .secondaryLabelColor
  }

  /// The accent color of the user, a shade darker in light appearances and lighter in dark
  /// ones, so that the symbol of a toggle that is on keeps 3:1 on its gray area.
  static let onSymbolColor = NSColor(name: nil) { appearance in
    var accent = NSColor.controlAccentColor
    appearance.performAsCurrentDrawingAppearance {
      accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? accent
    }
    let match = appearance.bestMatch(from: [
      .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
    ])
    let (fraction, toward): (CGFloat, NSColor) =
      switch match {
      case .darkAqua: (0.35, .white)
      case .accessibilityHighContrastDarkAqua: (0.5, .white)
      case .accessibilityHighContrastAqua: (0.3, .black)
      default: (0.15, .black)
      }
    return accent.blended(withFraction: fraction, of: toward) ?? accent
  }

  /// The button of `toggle`: a standard toggle with its symbol, which sends its command along
  /// the responder chain.
  private static func button(for toggle: FooterToggle) -> FooterToggleButton {
    let image = NSImage(
      systemSymbolName: toggle.symbolName, accessibilityDescription: toggle.accessibilityLabel)
    let button = FooterToggleButton(title: "", image: image ?? NSImage(), target: nil, action: nil)
    button.setButtonType(.pushOnPushOff)
    button.isBordered = false
    button.controlSize = .small
    button.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small))
    button.imagePosition = .imageOnly
    button.allowsMixedState = toggle == .collapsedLines
    button.setAccessibilityLabel(toggle.accessibilityLabel)
    return button
  }
}

/// A toggle of the footer: a borderless button with a quiet gray area behind its symbol while
/// it is on.
///
/// The symbol takes the accent color while the toggle is on. In the mixed state, where only
/// some of what it switches is on, an outline of the same shape stands around a secondary
/// symbol, with a dash below it as a mixed checkbox has. On, mixed and off thus differ without
/// color too: an area, an outline with a dash, nothing.
@MainActor
final class FooterToggleButton: NSButton {
  /// The color of the outline in the mixed state.
  var outlineColor = Theme().toggleOutlineColor {
    didSet { needsDisplay = true }
  }

  override func draw(_ dirtyRect: NSRect) {
    let radius = WindowMetrics.footerToggleCornerRadius
    switch state {
    case .on:
      Self.onFill.setFill()
      NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    case .mixed:
      let width = WindowMetrics.footerToggleOutlineWidth
      let outline = NSBezierPath(
        roundedRect: bounds.insetBy(dx: width / 2, dy: width / 2), xRadius: radius - width / 2,
        yRadius: radius - width / 2)
      outline.lineWidth = width
      outlineColor.setStroke()
      outline.stroke()
      drawMixedDash()
    default:
      break
    }
    super.draw(dirtyRect)
  }

  /// Draws the dash of the mixed state on the bottom edge of the outline, below the middle of
  /// the symbol, in the color of the symbol.
  private func drawMixedDash() {
    let size = WindowMetrics.footerMixedDashSize
    let inset = WindowMetrics.footerMixedDashInset
    let y = isFlipped ? bounds.maxY - inset - size.height : bounds.minY + inset
    let dash = CGRect(x: bounds.midX - size.width / 2, y: y, width: size.width, height: size.height)
    SessionFooterView.symbolColor(in: .mixed).setFill()
    NSBezierPath(roundedRect: dash, xRadius: size.height / 2, yRadius: size.height / 2).fill()
  }

  /// The gray area behind a toggle that is on.
  static var onFill: NSColor { .secondarySystemFill }
}
