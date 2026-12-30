import Foundation

extension SessionCommand {
  /// A menu of the main menu that holds commands of a session window.
  public enum Menu: CaseIterable, Sendable {
    /// The File menu.
    case file

    /// The Edit menu.
    case edit

    /// The View menu.
    case view

    /// The Go menu.
    case go

    /// The Compare menu.
    case compare

    /// The Merge menu.
    case merge
  }

  /// The commands of a session window in `menu`, in order, each group between separators.
  ///
  /// The menus hold more than these, such as Save and Copy; the commands stand where the
  /// concept of the menus puts them among those.
  public static func groups(in menu: Menu) -> [[SessionCommand]] {
    switch menu {
    case .file:
      [
        [.changeFiles], [.openInEditor, .showDetails], [.save, .saveAs, .saveAndClose],
        [.exportPatch],
        [.leaveUnresolved, .skipRemainingFiles],
      ]
    case .edit:
      [
        [.copyBlock, .copyOffset, .copyPatch],
        [.find, .findAndReplace, .replaceAll, .findNext, .findPrevious, .useSelectionForFind],
        [.filterFiles],
      ]
    case .view:
      [
        [.toggleBase, .toggleResultMaximized],
        fileViews,
        [.showAlignedLines, .showConnectedSides, .showSingleColumn],
        [.showSideBySide, .showHighlight, .showSwipe, .showToggle],
        [.toggleChangeSpotlight, .showOtherSide, .moveDividerLeft, .moveDividerRight],
        [.alignTopLeftCorners, .alignCenters],
        [
          .toggleScrollSynchronization, .toggleSyntaxHighlighting, .toggleInvisibles,
          .toggleLineWrapping, .toggleIgnoredChanges, .showAllLines, .collapseUnchangedLines,
        ],
        [.zoomIn, .zoomOut, .actualSize, .zoomToFit],
        [.toggleFooter],
        [.toggleIdenticalFiles],
      ]
    case .go:
      [
        [.nextConflict, .previousConflict],
        [.nextChange, .previousChange, .firstChange, .lastChange, .goToOtherEndOfMove],
        [.nextFile, .previousFile], [.nextPane, .previousPane], [.goToLine],
      ]
    case .compare:
      [
        [.compareExactly, .ignoreLineEndings, .ignoreWhitespaceChanges, .ignoreAllWhitespace],
        [.alignInsertedBytes, .compareByOffset],
        [.compareExactPixels, .increaseTolerance, .decreaseTolerance], [.toggleIgnoreRules],
        [.swapSides],
        [.copyToRight, .copyToLeft, .copyAllChangesToRight, .copyAllChangesToLeft],
      ]
    case .merge:
      [
        [
          .useA, .useBase, .useB, .useAThenB, .useBThenA, .useNone, .useSelectedLines,
          .toggleSourceA, .toggleSourceBase, .toggleSourceB, .resolveManually,
        ],
        [.resetChange, .reopenAllConflicts, .resetAllDecisions],
        [.resolveAllWithA, .resolveAllWithB],
      ]
    }
  }

  /// The commands of the submenu Show As, which choose what the files show as.
  public static let fileViews: [SessionCommand] = [.showAsText, .showAsImage, .showAsHex]

  /// The name of the choice of what the files show as: the submenu of the View menu, and the part of
  /// the pop-up button in the footer.
  static var fileViewLabel: String {
    String(
      localized: "Show As", bundle: .module,
      comment: "View menu and footer: the choice of what a file shows as: Text, Image or Hex.")
  }

  /// The help tag of the choice of what the files show as in the footer.
  static var fileViewHelp: String {
    String(
      localized: "Choose what the files show as", bundle: .module,
      comment: "Help tag of the pop-up button in the footer beside images and bytes.")
  }

  /// The name of the choice of the tolerance of images, the slider in the footer.
  static var imageToleranceLabel: String {
    String(
      localized: "Tolerance", bundle: .module,
      comment: "Footer and VoiceOver: the name of the slider of how far a pixel may change.")
  }

  /// The help tag of the choice of the tolerance of images.
  static var imageToleranceHelp: String {
    String(
      localized: "Choose how far a pixel may change before it counts", bundle: .module,
      comment: "Help tag of the slider of the tolerance of images in the footer.")
  }

  /// The name of the choice of the comparison mode, where the toolbar or the footer offers the
  /// commands of the Compare menu that choose it.
  static var comparisonModeLabel: String {
    String(
      localized: "Comparison", bundle: .module,
      comment:
        "The choice of the comparison mode: a toolbar item and the pop-up button of the footer.")
  }

  /// The help tag of the choice of the comparison mode.
  static var comparisonModeHelp: String {
    String(
      localized: "Choose how lines are compared", bundle: .module,
      comment: "Help tag of the choice of the comparison mode in the toolbar and the footer.")
  }

  /// The help tag of the choice of how bytes line up, which the footer offers in place of the
  /// comparison mode.
  static var byteAlignmentHelp: String {
    String(
      localized: "Choose how bytes line up", bundle: .module,
      comment: "Help tag of the choice in the footer beside the bytes of files that are not text.")
  }

  /// The jumps that the context menu offers, on a changed block or on unchanged text, as far as
  /// each has an effect there.
  static func contextMenuJumps(onChangedBlock: Bool) -> [SessionCommand] {
    onChangedBlock ? [.nextConflict, .nextChange] : [.nextConflict]
  }
}
