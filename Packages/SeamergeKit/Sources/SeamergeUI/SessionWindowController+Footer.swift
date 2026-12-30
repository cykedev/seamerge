import AppKit
import ByteCompare
import MergeModel

extension SessionWindowController {
  /// Hides the footer of every session window, or shows it again.
  @objc func toggleFooter(_ sender: Any?) {
    settings.showsFooter.toggle()
  }

  /// Shows or hides the footer as the user last chose, in whichever window.
  func observeFooterVisibility() {
    NotificationCenter.default.addObserver(
      self, selector: #selector(footerVisibilityDidChange(_:)),
      name: UserSettings.footerVisibilityDidChangeNotification, object: settings)
  }

  @objc private func footerVisibilityDidChange(_ notification: Notification) {
    guard content.showsFooter != settings.showsFooter else { return }
    content.showsFooter = settings.showsFooter
    window?.contentMinSize = minimumContentSize
    updateFooter()
  }

  /// Shows in the footer the comparison mode, how the bytes line up or the tolerance of images, the
  /// state of each toggle and the number of collapsed lines as they are now.
  func updateFooter() {
    let footer = content.footer
    guard footer.superview != nil, !footer.isHidden else { return }
    let mode =
      showsOrAwaitsBytes
      ? shownByteAlignment == .offset ? .compareByOffset : .alignInsertedBytes
      : SessionFooterView.modeCommands.first { $0.comparisonMode == comparisonOptions.mode }
        ?? .compareExactly
    var toggles: [FooterToggle: SessionFooterView.State.Toggle] = [:]
    for toggle in footer.toggles {
      let state = footerState(of: toggle)
      toggles[toggle] = SessionFooterView.State.Toggle(
        state: state, isEnabled: canPerform(toggle.command(in: state)))
    }
    let language = syntaxChoice.language(detected: detectedLanguage)
    footer.show(
      SessionFooterView.State(
        mode: mode,
        canChangeMode: canPerform(showsOrAwaitsBytes ? .compareByOffset : .compareExactly),
        imageTolerance: canChangeTolerance(by: .compareExactPixels) ? imageDisplay.tolerance : nil,
        imageZoom: phase.images?.percentOfActualSize(focused: focusedImageSide?.view),
        imageSpotlight: canPerform(.toggleChangeSpotlight) ? imageDisplay.showsSpotlight : nil,
        validZoomCommands: Set(SessionFooterView.zoomCommands.filter(canPerform)),
        imageAlignment: canPerform(.alignCenters) ? imageDisplay.alignment : nil,
        toggles: toggles,
        syntaxChoice: syntaxChoice, language: syntaxChoice.languageTitle(of: language),
        automaticTitle: SyntaxChoice.automatic.title(detected: detectedLanguage),
        canChooseSyntax: canChooseSyntax, shownView: shownView, offeredViews: offeredViews,
        showsSingleColumn: presentation.lineArrangement == .singleColumn,
        hidden: showsOrAwaitsBytes
          ? .bytes(phase.hex?.hiddenByteCount ?? 0) : .lines(presentation.hiddenLineCount)))
  }

  /// The state of `toggle`, as the main menu shows it with a checkmark or a title.
  private func footerState(of toggle: FooterToggle) -> NSControl.StateValue {
    switch toggle {
    case .invisibles: isSwitchedOn(.toggleInvisibles) ? .on : .off
    case .lineWrapping: isSwitchedOn(.toggleLineWrapping) ? .on : .off
    case .scrollSynchronization: isSwitchedOn(.toggleScrollSynchronization) ? .on : .off
    case .base: layout.showsBase ? .on : .off
    case .collapsedLines:
      switch (canPerform(.showAllLines), canPerform(.collapseUnchangedLines)) {
      case (true, true): .mixed
      case (true, false): .on
      default: .off
      }
    }
  }
}
