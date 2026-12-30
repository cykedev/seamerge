public import AppKit
import ByteCompare
import MergeModel
import PaneKit

/// A command of a session window: its name, the action it sends along the responder chain, its
/// key equivalent and single key, the menu and group it stands in, and what it needs to have an
/// effect.
///
/// The main menu, the context menus, the toolbar and the single keys of block mode all take the
/// commands from here and send the same action, which the window controller carries out and
/// validates; there is no second way to carry out a command. A command is valid only while it
/// can have an effect.
public enum SessionCommand: CaseIterable, Sendable {
  /// Jumps to the next open conflict.
  case nextConflict

  /// Jumps to the previous open conflict.
  case previousConflict

  /// Jumps to the next change.
  case nextChange

  /// Jumps to the previous change.
  case previousChange

  /// Jumps to the first change.
  case firstChange

  /// Jumps to the last change.
  case lastChange

  /// Jumps from one end of a move to the other: from the place lines left to the place they
  /// arrived at, or back.
  case goToOtherEndOfMove

  /// Shows the next file of a window that compares several.
  case nextFile

  /// Shows the previous file of a window that compares several.
  case previousFile

  /// Moves the focus to the next pane: from A over Base and B to the result, and back to A.
  case nextPane

  /// Moves the focus to the previous pane.
  case previousPane

  /// Compares lines byte for byte.
  case compareExactly

  /// Compares lines without their line endings.
  case ignoreLineEndings

  /// Compares lines as equal where they differ only in the amount of whitespace.
  case ignoreWhitespaceChanges

  /// Compares lines without any of their whitespace.
  case ignoreAllWhitespace

  /// Finds the bytes that were inserted or removed, so that equal bytes face each other again
  /// after them.
  case alignInsertedBytes

  /// Compares each byte with the one at the same offset.
  case compareByOffset

  /// Leaves out the text that the ignore rules of Settings match from the comparison of the
  /// window, or compares all text again.
  case toggleIgnoreRules

  /// Puts the two files of a comparison the other way round.
  case swapSides

  /// Has the file on the right take the text of the left at the current block.
  case copyToRight

  /// Has the file on the left take the text of the right at the current block.
  case copyToLeft

  /// Has the file on the right take the text of the left at every changed block, in one step.
  case copyAllChangesToRight

  /// Has the file on the left take the text of the right at every changed block, in one step.
  case copyAllChangesToLeft

  /// Hides the pane of the base, or shows it again; A and B share its width meanwhile.
  case toggleBase

  /// Gives the result the whole window, or restores the layout.
  case toggleResultMaximized

  /// Turns the coupling of the panes while they scroll off or on.
  case toggleScrollSynchronization

  /// Colors the code of every session window by its syntax, or leaves it in the color of text.
  case toggleSyntaxHighlighting

  /// Shows spaces, tabs and line endings as quiet symbols, or hides them.
  case toggleInvisibles

  /// Highlights the places where lines differ in a way that the comparison mode ignores, such
  /// as other whitespace, or stops highlighting them.
  case toggleIgnoredChanges

  /// Wraps long lines at the width of their panes in every session window, or lets them run on.
  case toggleLineWrapping

  /// Lines up the lines of the panes side by side, with filler rows where a side has fewer.
  case showAlignedLines

  /// Shows the lines of the files side by side as they are and connects their changes with
  /// bands.
  case showConnectedSides

  /// Shows both files of a comparison in a single column.
  case showSingleColumn

  /// Shows every line, the collapsed runs of unchanged lines expanded.
  case showAllLines

  /// Collapses long runs of unchanged lines again, except where the result is worked on.
  case collapseUnchangedLines

  /// Hides the footer of every session window, or shows it again.
  case toggleFooter

  /// Lists the files of two compared folders that hold the same bytes as well, or leaves them
  /// out.
  case toggleIdenticalFiles

  /// Opens the find bar and searches all panes in view.
  case find

  /// Opens the find bar with the field for replacing and limits the search to the result.
  case findAndReplace

  /// Replaces every match of the search in the result, as one step of undo.
  case replaceAll

  /// Selects the next match of the search, in the order the panes read.
  case findNext

  /// Selects the previous match of the search.
  case findPrevious

  /// Takes the selection of the pane with the focus as the text to search for.
  case useSelectionForFind

  /// Puts the focus into the field that filters the list of the files.
  case filterFiles

  /// Makes the text larger, or zooms into the images.
  case zoomIn

  /// Makes the text smaller, or zooms out of the images.
  case zoomOut

  /// Shows the text at its standard size, or a pixel of the images on a pixel of the display.
  case actualSize

  /// Fits the images in their panes, as they are when they open.
  case zoomToFit

  /// Shows the lines of the files.
  case showAsText

  /// Shows the files as images; of SVG files, all in the window.
  case showAsImage

  /// Shows the bytes of the files.
  case showAsHex

  /// Shows the image of the other side in place of the one in the single column.
  case showOtherSide

  /// Shows both images side by side as they are, without marks.
  case showSideBySide

  /// Lays a translucent color over the pixels in which the images differ.
  case showHighlight

  /// Shows both images in one place across a divider, A on its left and B on its right.
  case showSwipe

  /// Shows one image at a time in one place, the other one a click or Space away.
  case showToggle

  /// Brightens the changed areas of the images and shades the rest faintly, or shows the images
  /// as they are.
  case toggleChangeSpotlight

  /// Lines up images of different sizes at their top-left corners.
  case alignTopLeftCorners

  /// Lines up images of different sizes at their centers.
  case alignCenters

  /// Moves the divider of Swipe a step to the left, which shows more of B.
  case moveDividerLeft

  /// Moves the divider of Swipe a step to the right, which shows more of A.
  case moveDividerRight

  /// Counts every pixel of two images that differs at all as changed.
  case compareExactPixels

  /// Lets the pixels of two images move one percent further before they count as changed.
  case increaseTolerance

  /// Lets the pixels of two images move one percent less before they count as changed.
  case decreaseTolerance

  /// Asks for a line and jumps to it in the pane with the focus; beside bytes, for an offset or a
  /// range of them, which it selects.
  case goToLine

  /// Opens the file that the result is written to in the app the system has for its type.
  case openInEditor

  /// Opens the details of the side in the pane with the focus, as its button ⓘ does: where the
  /// side comes from, its commit, author and date.
  case showDetails

  /// Copies the lines of the current block in the pane with the focus, or in the pane of a
  /// context menu.
  case copyBlock

  /// Copies the offset of the bytes selected in the pane with the focus.
  case copyOffset

  /// Copies the changes of the window as a unified diff, every byte counted.
  case copyPatch

  /// Writes the changes of the window as a unified diff, every byte counted, to a file that the
  /// user chooses.
  case exportPatch

  /// Closes a comparison that `git difftool` started and tells Git to compare no further files,
  /// after asking about files with copied changes.
  case skipRemainingFiles

  /// Asks for other files in the roles of the window and compares those in its place.
  case changeFiles

  /// Writes the result to its file, after asking where the first time if it has none; in a
  /// comparison, writes every file with copied changes.
  case save

  /// Writes the result to a file that the user chooses.
  case saveAs

  /// Writes the result, or the files with copied changes, and closes the window.
  case saveAndClose

  /// Closes a merge that someone waits for without saving, which reports it as not done.
  case leaveUnresolved

  /// Takes only A's text for the current block.
  case useA

  /// Takes only the base's text for the current block.
  case useBase

  /// Takes only B's text for the current block.
  case useB

  /// Takes A's text, then B's, for the current block.
  case useAThenB

  /// Takes B's text, then A's, for the current block.
  case useBThenA

  /// Takes nothing for the current block, which leaves it empty.
  case useNone

  /// Takes the lines selected in a pane of A, the base or B into their blocks, or takes them out
  /// again once every one of them is taken.
  case useSelectedLines

  /// Adds A's text to the current block after the texts already taken, or takes it out.
  case toggleSourceA

  /// Adds the base's text to the current block after the texts already taken, or takes it out.
  case toggleSourceBase

  /// Adds B's text to the current block after the texts already taken, or takes it out.
  case toggleSourceB

  /// Turns the current block into text to edit by hand and puts the insertion point into it.
  case resolveManually

  /// Returns the current block to how it was after loading.
  case resetChange

  /// Opens every conflict again and leaves the other blocks as they are.
  case reopenAllConflicts

  /// Returns every block to how it was after loading, after asking if text typed by hand would
  /// be lost.
  case resetAllDecisions

  /// Resolves every open conflict with A's text.
  case resolveAllWithA

  /// Resolves every open conflict with B's text.
  case resolveAllWithB

  /// The name of the command in a menu.
  public var title: String {
    switch self {
    case .nextConflict:
      String(localized: "Next Conflict", bundle: .module, comment: "Go menu command.")
    case .previousConflict:
      String(localized: "Previous Conflict", bundle: .module, comment: "Go menu command.")
    case .nextChange:
      String(localized: "Next Change", bundle: .module, comment: "Go menu command.")
    case .previousChange:
      String(localized: "Previous Change", bundle: .module, comment: "Go menu command.")
    case .firstChange:
      String(localized: "First Change", bundle: .module, comment: "Go menu command.")
    case .lastChange:
      String(localized: "Last Change", bundle: .module, comment: "Go menu command.")
    case .goToOtherEndOfMove:
      String(
        localized: "Go to Other End of Move", bundle: .module,
        comment: "Go menu command: jump from lines that moved to where they came from or went.")
    case .nextFile:
      String(localized: "Next File", bundle: .module, comment: "Go menu command.")
    case .previousFile:
      String(localized: "Previous File", bundle: .module, comment: "Go menu command.")
    case .nextPane:
      String(localized: "Next Pane", bundle: .module, comment: "Go menu command.")
    case .previousPane:
      String(localized: "Previous Pane", bundle: .module, comment: "Go menu command.")
    case .compareExactly:
      String(localized: "Exact", bundle: .module, comment: "Compare menu: compare every byte.")
    case .ignoreLineEndings:
      String(localized: "Ignore Line Endings", bundle: .module, comment: "Compare menu command.")
    case .ignoreWhitespaceChanges:
      String(
        localized: "Ignore Whitespace Changes", bundle: .module, comment: "Compare menu command.")
    case .ignoreAllWhitespace:
      String(localized: "Ignore All Whitespace", bundle: .module, comment: "Compare menu command.")
    case .alignInsertedBytes:
      String(
        localized: "Align Inserted Bytes", bundle: .module,
        comment: "Compare menu and footer: find bytes inserted into a file that is not text.")
    case .compareByOffset:
      String(
        localized: "Compare by Offset", bundle: .module,
        comment: "Compare menu and footer: compare the bytes at the same offset of two files.")
    case .toggleIgnoreRules:
      String(
        localized: "Use Ignore Rules", bundle: .module,
        comment: "Compare menu, checked while the comparison leaves out what the rules match.")
    case .swapSides:
      String(
        localized: "Swap Sides", bundle: .module,
        comment: "Compare menu: swap the left and the right file.")
    case .copyToRight:
      String(
        localized: "Copy to Right", bundle: .module,
        comment: "Compare menu: the right file takes the text of the left at the current change.")
    case .copyToLeft:
      String(
        localized: "Copy to Left", bundle: .module,
        comment: "Compare menu: the left file takes the text of the right at the current change.")
    case .copyAllChangesToRight:
      String(
        localized: "Copy All Changes to Right", bundle: .module,
        comment: "Compare menu: the right file takes the text of the left at every change.")
    case .copyAllChangesToLeft:
      String(
        localized: "Copy All Changes to Left", bundle: .module,
        comment: "Compare menu: the left file takes the text of the right at every change.")
    case .toggleBase:
      String(localized: "Hide Base", bundle: .module, comment: "View menu command.")
    case .toggleResultMaximized:
      String(localized: "Maximize Result", bundle: .module, comment: "View menu command.")
    case .toggleScrollSynchronization:
      String(localized: "Synchronize Scrolling", bundle: .module, comment: "View menu command.")
    case .toggleSyntaxHighlighting:
      String(localized: "Highlight Syntax", bundle: .module, comment: "View menu command.")
    case .toggleInvisibles:
      String(localized: "Show Invisibles", bundle: .module, comment: "View menu command.")
    case .toggleIgnoredChanges:
      String(
        localized: "Show Ignored Changes", bundle: .module,
        comment: "View menu command: highlights where lines differ in ignored ways.")
    case .toggleLineWrapping:
      String(localized: "Wrap Lines", bundle: .module, comment: "View menu command.")
    case .showAlignedLines: LineArrangement.aligned.title
    case .showConnectedSides: LineArrangement.connected.title
    case .showSingleColumn: LineArrangement.singleColumn.title
    case .showAllLines:
      String(localized: "Show All Lines", bundle: .module, comment: "View menu command.")
    case .collapseUnchangedLines:
      String(localized: "Collapse Unchanged Lines", bundle: .module, comment: "View menu command.")
    case .toggleFooter:
      String(localized: "Hide Footer", bundle: .module, comment: "View menu command.")
    case .toggleIdenticalFiles:
      String(
        localized: "Show Identical Files", bundle: .module,
        comment: "View menu command, checked while the list of two folders shows equal files too.")
    case .find: String(localized: "Find…", bundle: .module, comment: "Edit > Find.")
    case .findAndReplace:
      String(
        localized: "Find and Replace…", bundle: .module,
        comment: "Edit > Find: open the find bar with the field for replacing in the result.")
    case .replaceAll:
      String(
        localized: "Replace All", bundle: .module,
        comment: "Edit > Find: replace every match of the search in the result.")
    case .findNext: String(localized: "Find Next", bundle: .module, comment: "Edit > Find.")
    case .findPrevious:
      String(localized: "Find Previous", bundle: .module, comment: "Edit > Find.")
    case .useSelectionForFind:
      String(localized: "Use Selection for Find", bundle: .module, comment: "Edit > Find.")
    case .filterFiles:
      String(
        localized: "Filter Files", bundle: .module,
        comment: "Edit > Find: put the focus into the field that filters the list of files.")
    case .zoomIn: String(localized: "Zoom In", bundle: .module, comment: "View menu command.")
    case .zoomOut: String(localized: "Zoom Out", bundle: .module, comment: "View menu command.")
    case .actualSize:
      String(localized: "Actual Size", bundle: .module, comment: "View menu command.")
    case .zoomToFit:
      String(localized: "Zoom to Fit", bundle: .module, comment: "View menu command for images.")
    case .showAsText:
      String(
        localized: "Text", bundle: .module,
        comment: "View > Show As and footer: show the lines of a file.")
    case .showAsImage:
      String(
        localized: "Image", bundle: .module,
        comment: "View > Show As and footer: show a file as an image.")
    case .showAsHex:
      String(
        localized: "Hex", bundle: .module,
        comment: "View > Show As and footer: show the bytes of a file as hexadecimal digits.")
    case .showOtherSide:
      String(
        localized: "Show Other Side", bundle: .module,
        comment: "View menu command: shows the image of the other side in the single column.")
    case .showSideBySide:
      String(
        localized: "Side by Side", bundle: .module,
        comment: "View menu and toolbar: both images side by side as they are.")
    case .showHighlight:
      String(
        localized: "Highlight", bundle: .module,
        comment: "View menu and toolbar: the changed pixels of two images under a color.")
    case .showSwipe:
      String(
        localized: "Swipe", bundle: .module,
        comment: "View menu and toolbar: both images in one place across a movable divider.")
    case .showToggle:
      String(
        localized: "Toggle", bundle: .module,
        comment: "View menu and toolbar: one image at a time in one place.")
    case .toggleChangeSpotlight:
      String(
        localized: "Spotlight Changes", bundle: .module,
        comment: "View menu and footer: the changed areas of images bright, the rest dimmed.")
    case .alignTopLeftCorners:
      String(
        localized: "Align Top-Left Corners", bundle: .module,
        comment:
          "View menu and footer: images of different sizes line up at their top-left corners.")
    case .alignCenters:
      String(
        localized: "Align Centers", bundle: .module,
        comment: "View menu and footer: images of different sizes line up at their centers.")
    case .moveDividerLeft:
      String(
        localized: "Move Divider Left", bundle: .module,
        comment: "View menu: moves the divider between two images in Swipe a step to the left.")
    case .moveDividerRight:
      String(
        localized: "Move Divider Right", bundle: .module,
        comment: "View menu: moves the divider between two images in Swipe a step to the right.")
    case .compareExactPixels:
      String(
        localized: "Exact Pixels", bundle: .module,
        comment: "Compare menu: every pixel of two images that differs at all counts.")
    case .increaseTolerance:
      String(
        localized: "Increase Tolerance", bundle: .module,
        comment: "Compare menu: pixels may move one percent further before they count as changed.")
    case .decreaseTolerance:
      String(
        localized: "Decrease Tolerance", bundle: .module,
        comment: "Compare menu: pixels may move one percent less before they count as changed.")
    case .goToLine:
      String(localized: "Go to Line…", bundle: .module, comment: "Go menu command.")
    case .openInEditor:
      String(localized: "Open in Editor", bundle: .module, comment: "File menu command.")
    case .showDetails:
      String(
        localized: "Show Details", bundle: .module,
        comment: "File menu command: opens the details of the side in the pane with the focus.")
    case .copyBlock:
      String(
        localized: "Copy Block", bundle: .module,
        comment: "Edit menu command: copy the lines of the current block.")
    case .copyOffset:
      String(
        localized: "Copy Offset", bundle: .module,
        comment: "Edit menu command: copy where the selected bytes stand in their file.")
    case .copyPatch:
      String(
        localized: "Copy as Patch", bundle: .module,
        comment: "Edit menu command: copy the changes as a unified diff.")
    case .exportPatch:
      String(
        localized: "Export as Patch…", bundle: .module,
        comment: "File menu command: save the changes as a unified diff in a file.")
    case .skipRemainingFiles:
      String(
        localized: "Skip Remaining Files", bundle: .module,
        comment: "File menu of a comparison: end the comparisons that are left of the run.")
    case .changeFiles:
      String(
        localized: "Change Files…", bundle: .module,
        comment: "File menu: choose other files for the roles of the window.")
    case .save: String(localized: "Save", bundle: .module, comment: "File menu command.")
    case .saveAs: String(localized: "Save As…", bundle: .module, comment: "File menu command.")
    case .saveAndClose:
      String(localized: "Save and Close", bundle: .module, comment: "File menu command.")
    case .leaveUnresolved:
      String(
        localized: "Leave Unresolved", bundle: .module,
        comment: "File menu: close a merge without saving it and report it as not done.")
    case .useA: String(localized: "Use A", bundle: .module, comment: "Merge menu command.")
    case .useBase: String(localized: "Use Base", bundle: .module, comment: "Merge menu command.")
    case .useB: String(localized: "Use B", bundle: .module, comment: "Merge menu command.")
    case .useAThenB:
      String(localized: "Use A Then B", bundle: .module, comment: "Merge menu command.")
    case .useBThenA:
      String(localized: "Use B Then A", bundle: .module, comment: "Merge menu command.")
    case .useNone: String(localized: "Use None", bundle: .module, comment: "Merge menu command.")
    case .useSelectedLines:
      String(
        localized: "Use Selected Lines", bundle: .module,
        comment: "Merge menu command: take the lines selected in a side into their blocks.")
    case .toggleSourceA: Role.a.letter
    case .toggleSourceBase: Role.base.letter
    case .toggleSourceB: Role.b.letter
    case .resolveManually:
      String(localized: "Resolve Manually", bundle: .module, comment: "Merge menu command.")
    case .resetChange:
      String(localized: "Reset This Change", bundle: .module, comment: "Merge menu command.")
    case .reopenAllConflicts:
      String(localized: "Reopen All Conflicts", bundle: .module, comment: "Merge menu command.")
    case .resetAllDecisions:
      String(
        localized: "Reset All Decisions…", bundle: .module,
        comment: "Merge menu command; a sheet asks first if text typed by hand would be lost.")
    case .resolveAllWithA:
      String(
        localized: "Resolve All Open Conflicts with A", bundle: .module,
        comment: "Merge menu command.")
    case .resolveAllWithB:
      String(
        localized: "Resolve All Open Conflicts with B", bundle: .module,
        comment: "Merge menu command.")
    }
  }

  /// The title of the submenu that the command stands in, for the commands that switch a source
  /// on or off or choose what the files show as, or `nil` for a command in the menu itself.
  public var submenuTitle: String? {
    switch self {
    case .toggleSourceA, .toggleSourceBase, .toggleSourceB:
      String(
        localized: "Toggle Source", bundle: .module,
        comment: "Merge menu: the submenu that adds or removes a side.")
    case .showAsText, .showAsImage, .showAsHex: Self.fileViewLabel
    default:
      nil
    }
  }

  /// What the Undo and Redo commands call the step that the command makes, or `nil` for a
  /// command that makes no step.
  var undoName: String? {
    switch self {
    case .useA, .useBase, .useB, .useAThenB, .useBThenA, .useNone, .resolveManually,
      .resetChange, .reopenAllConflicts, .resolveAllWithA, .resolveAllWithB, .copyToRight,
      .copyToLeft, .copyAllChangesToRight, .copyAllChangesToLeft:
      title
    case .toggleSourceA:
      String(
        localized: "Toggle A", bundle: .module,
        comment: "Undo menu: A was switched on or off for a block.")
    case .toggleSourceBase:
      String(
        localized: "Toggle Base", bundle: .module,
        comment: "Undo menu: the base was switched on or off for a block.")
    case .toggleSourceB:
      String(
        localized: "Toggle B", bundle: .module,
        comment: "Undo menu: B was switched on or off for a block.")
    case .resetAllDecisions:
      String(
        localized: "Reset All Decisions", bundle: .module,
        comment: "Undo menu: every block was returned to how it was loaded.")
    default:
      nil
    }
  }

  /// The roles whose texts the command takes for the current block, in order, if it is one of
  /// the commands that choose them: none for Use None.
  var chosenRoles: [Role]? {
    switch self {
    case .useA: [.a]
    case .useBase: [.base]
    case .useB: [.b]
    case .useAThenB: [.a, .b]
    case .useBThenA: [.b, .a]
    case .useNone: []
    default: nil
    }
  }

  /// The commands that choose the sources of the current block, in the order the context menu
  /// of the result lists them: one source, two in either order, the base, none.
  static let choices: [SessionCommand] = [
    .useA, .useB, .useAThenB, .useBThenA, .useBase, .useNone,
  ]

  /// The commands that choose sources, simplest first: of commands with the same effect, the
  /// one that comes first here stands for all of them.
  static let choicesBySimplicity: [SessionCommand] = [
    .useA, .useB, .useBase, .useNone, .useAThenB, .useBThenA,
  ]

  /// The side that the command copies changes to, and whether it copies every change rather
  /// than the current one, if it is one of the commands that copy.
  var copy: (direction: PaneSeam.CopyDirection, allChanges: Bool)? {
    switch self {
    case .copyToRight: (.toRight, false)
    case .copyToLeft: (.toLeft, false)
    case .copyAllChangesToRight: (.toRight, true)
    case .copyAllChangesToLeft: (.toLeft, true)
    default: nil
    }
  }

  /// The command that copies the current change in `direction`.
  static func copy(_ direction: PaneSeam.CopyDirection) -> SessionCommand {
    direction == .toRight ? .copyToRight : .copyToLeft
  }

  /// The role whose toggle the command switches, if it switches one.
  var toggledRole: Role? {
    switch self {
    case .toggleSourceA: .a
    case .toggleSourceBase: .base
    case .toggleSourceB: .b
    default: nil
    }
  }

  /// The command that switches the toggle of `role`.
  static func toggle(_ role: Role) -> SessionCommand {
    switch role {
    case .a: .toggleSourceA
    case .base: .toggleSourceBase
    case .b: .toggleSourceB
    }
  }

  /// The command that takes only the text of `role`.
  static func use(_ role: Role) -> SessionCommand {
    switch role {
    case .a: .useA
    case .base: .useBase
    case .b: .useB
    }
  }

  /// The name of the command while what it switches on is on, for a command whose name changes
  /// with it, such as Show Base after Hide Base, or with what the window shows.
  var alternateTitle: String? {
    switch self {
    case .toggleBase:
      String(
        localized: "Show Base", bundle: .module,
        comment: "View menu command, and the setting of whether a new merge shows the base.")
    case .toggleResultMaximized:
      String(localized: "Restore Layout", bundle: .module, comment: "View menu command.")
    case .toggleInvisibles:
      String(localized: "Hide Invisibles", bundle: .module, comment: "View menu command.")
    case .toggleIgnoredChanges:
      String(localized: "Hide Ignored Changes", bundle: .module, comment: "View menu command.")
    case .toggleFooter:
      String(localized: "Show Footer", bundle: .module, comment: "View menu command.")
    case .goToLine:
      String(
        localized: "Go to Offset…", bundle: .module,
        comment: "Go menu command in place of Go to Line while the window shows bytes.")
    case .useSelectedLines:
      String(
        localized: "Remove Selected Lines", bundle: .module,
        comment:
          "Merge menu command, while every selected line is taken: take them out of their blocks.")
    default:
      nil
    }
  }

  /// The help tag of the command in a menu or the toolbar, or `nil` if its name says it all.
  public var help: String? {
    switch self {
    case .nextConflict:
      String(
        localized: "Go on to the open conflict after this one", bundle: .module,
        comment: "Help tag of Next Conflict.")
    case .previousConflict:
      String(
        localized: "Go back to the open conflict before this one", bundle: .module,
        comment: "Help tag of Previous Conflict.")
    case .nextChange:
      String(
        localized: "Go on to the change after this one", bundle: .module,
        comment: "Help tag of Next Change.")
    case .previousChange:
      String(
        localized: "Go back to the change before this one", bundle: .module,
        comment: "Help tag of Previous Change.")
    case .goToOtherEndOfMove:
      String(
        localized: "Go to where these lines moved to or came from", bundle: .module,
        comment: "Help tag of Go to Other End of Move.")
    case .compareExactly:
      String(
        localized: "Count every difference, whitespace and line endings too", bundle: .module,
        comment: "Help tag of Compare > Exact.")
    case .ignoreLineEndings:
      String(
        localized: "Treat LF, CRLF and CR as equal", bundle: .module,
        comment: "Help tag of Compare > Ignore Line Endings.")
    case .ignoreWhitespaceChanges:
      String(
        localized: "Treat “a  b” as “a b”, but not as “ab”", bundle: .module,
        comment: "Help tag of Compare > Ignore Whitespace Changes, with an example.")
    case .ignoreAllWhitespace:
      String(
        localized: "Treat “a  b” and “ab” as equal", bundle: .module,
        comment: "Help tag of Compare > Ignore All Whitespace, with an example.")
    case .alignInsertedBytes:
      String(
        localized: "Find inserted and removed bytes, so that equal bytes face each other",
        bundle: .module, comment: "Help tag of Compare > Align Inserted Bytes.")
    case .compareByOffset:
      String(
        localized: "Compare each byte with the one at the same offset", bundle: .module,
        comment: "Help tag of Compare > Compare by Offset.")
    case .toggleIgnoreRules:
      String(
        localized: "Leave out the text that the rules in Settings match", bundle: .module,
        comment: "Help tag of Compare > Use Ignore Rules.")
    case .swapSides:
      String(
        localized: "Show the right file on the left and the left file on the right",
        bundle: .module, comment: "Help tag of Compare > Swap Sides.")
    case .nextFile:
      String(
        localized: "Show the file after this one", bundle: .module,
        comment: "Help tag of Go > Next File.")
    case .previousFile:
      String(
        localized: "Show the file before this one", bundle: .module,
        comment: "Help tag of Go > Previous File.")
    case .skipRemainingFiles:
      String(
        localized: "Close and compare no more files of this run", bundle: .module,
        comment: "Help tag of File > Skip Remaining Files.")
    case .toggleIdenticalFiles:
      String(
        localized: "List the files that are the same in both folders too", bundle: .module,
        comment: "Help tag of View > Show Identical Files.")
    case .filterFiles:
      String(
        localized: "Narrow the list to files whose name or folder contains a text",
        bundle: .module, comment: "Help tag of Edit > Find > Filter Files.")
    case .copyOffset:
      String(
        localized: "Copy where the selected bytes stand, such as 0xA84", bundle: .module,
        comment: "Help tag of Edit > Copy Offset.")
    case .copyPatch, .exportPatch:
      String(
        localized: "Records every byte, whatever the comparison mode", bundle: .module,
        comment: "Help tag of Copy as Patch and Export as Patch.")
    case .showAlignedLines: LineArrangement.aligned.help
    case .showConnectedSides: LineArrangement.connected.help
    case .showSingleColumn: LineArrangement.singleColumn.help
    case .saveAndClose:
      String(
        localized: "Save and close", bundle: .module,
        comment: "Help tag of Done in the toolbar and of File > Save and Close.")
    case .leaveUnresolved:
      String(
        localized: "Close without saving; the merge counts as not done", bundle: .module,
        comment: "Help tag of File > Leave Unresolved.")
    case .showDetails:
      String(
        localized: "Show where the side in the pane with the focus comes from", bundle: .module,
        comment: "Help tag of File > Show Details.")
    case .zoomToFit:
      String(
        localized: "Fit the images in their panes", bundle: .module,
        comment: "Help tag of View > Zoom to Fit.")
    case .showAsText:
      String(
        localized: "Show the lines of the files", bundle: .module,
        comment: "Help tag of View > Show As > Text.")
    case .showAsImage:
      String(
        localized: "Show the images; for SVG files, those of the whole window", bundle: .module,
        comment: "Help tag of View > Show As > Image.")
    case .showAsHex:
      String(
        localized: "Show the bytes of the files and the characters they stand for",
        bundle: .module, comment: "Help tag of View > Show As > Hex.")
    case .showOtherSide:
      String(
        localized: "Show the image of the other side in its place", bundle: .module,
        comment: "Help tag of View > Show Other Side.")
    case .showSideBySide:
      String(
        localized: "Show both images as they are", bundle: .module,
        comment: "Help tag of View > Side by Side.")
    case .showHighlight:
      String(
        localized: "Color the pixels in which the images differ", bundle: .module,
        comment: "Help tag of View > Highlight.")
    case .showSwipe:
      String(
        localized: "Show A left and B right of a divider you can drag", bundle: .module,
        comment: "Help tag of View > Swipe.")
    case .showToggle:
      String(
        localized: "Show one image at a time; Space shows the other", bundle: .module,
        comment: "Help tag of View > Toggle.")
    case .toggleChangeSpotlight:
      String(
        localized: "Brighten the changed areas and dim the rest of the images", bundle: .module,
        comment: "Help tag of View > Spotlight Changes and of its button in the footer.")
    case .alignTopLeftCorners:
      String(
        localized: "Line up images of different sizes at their top-left corners", bundle: .module,
        comment: "Help tag of View > Align Top-Left Corners and of its button in the footer.")
    case .alignCenters:
      String(
        localized: "Line up images of different sizes at their centers", bundle: .module,
        comment: "Help tag of View > Align Centers and of its button in the footer.")
    case .moveDividerLeft:
      String(
        localized: "Show more of B; the Left Arrow does so while the divider has the focus",
        bundle: .module, comment: "Help tag of View > Move Divider Left.")
    case .moveDividerRight:
      String(
        localized: "Show more of A; the Right Arrow does so while the divider has the focus",
        bundle: .module, comment: "Help tag of View > Move Divider Right.")
    case .compareExactPixels:
      String(
        localized: "Count every pixel that differs at all", bundle: .module,
        comment: "Help tag of Compare > Exact Pixels.")
    case .increaseTolerance, .decreaseTolerance:
      String(
        localized: "Leave out more or fewer small differences between the images", bundle: .module,
        comment: "Help tag of Compare > Increase Tolerance and Decrease Tolerance.")
    default:
      nil
    }
  }

  /// The arrangement of the lines that the command chooses, if it is one of the View menu.
  var lineArrangement: LineArrangement? {
    switch self {
    case .showAlignedLines: .aligned
    case .showConnectedSides: .connected
    case .showSingleColumn: .singleColumn
    default: nil
    }
  }

  /// The comparison mode that the command chooses, if it is one of the Compare menu.
  var comparisonMode: ComparisonMode? {
    switch self {
    case .compareExactly: .exact
    case .ignoreLineEndings: .ignoreLineEndings
    case .ignoreWhitespaceChanges: .ignoreWhitespaceAmount
    case .ignoreAllWhitespace: .ignoreAllWhitespace
    default: nil
    }
  }

  /// How the command lines up bytes, if it is one of the Compare menu that chooses that.
  var byteAlignment: ByteAlignment? {
    switch self {
    case .alignInsertedBytes: .insertedBytes
    case .compareByOffset: .offset
    default: nil
    }
  }

  /// The action the command sends along the responder chain.
  public var action: Selector {
    switch self {
    case .nextConflict: #selector(SessionWindowController.selectNextConflict(_:))
    case .previousConflict: #selector(SessionWindowController.selectPreviousConflict(_:))
    case .nextChange: #selector(SessionWindowController.selectNextChange(_:))
    case .previousChange: #selector(SessionWindowController.selectPreviousChange(_:))
    case .firstChange: #selector(SessionWindowController.selectFirstChange(_:))
    case .lastChange: #selector(SessionWindowController.selectLastChange(_:))
    case .goToOtherEndOfMove: #selector(SessionWindowController.goToOtherEndOfMove(_:))
    case .nextFile: #selector(SessionWindowController.showNextFile(_:))
    case .previousFile: #selector(SessionWindowController.showPreviousFile(_:))
    case .nextPane: #selector(SessionWindowController.selectNextPane(_:))
    case .previousPane: #selector(SessionWindowController.selectPreviousPane(_:))
    case .compareExactly: #selector(SessionWindowController.compareExactly(_:))
    case .ignoreLineEndings: #selector(SessionWindowController.ignoreLineEndings(_:))
    case .ignoreWhitespaceChanges: #selector(SessionWindowController.ignoreWhitespaceChanges(_:))
    case .ignoreAllWhitespace: #selector(SessionWindowController.ignoreAllWhitespace(_:))
    case .alignInsertedBytes: #selector(SessionWindowController.alignInsertedBytes(_:))
    case .compareByOffset: #selector(SessionWindowController.compareByOffset(_:))
    case .toggleIgnoreRules: #selector(SessionWindowController.toggleIgnoreRules(_:))
    case .swapSides: #selector(SessionWindowController.swapSides(_:))
    case .copyToRight: #selector(SessionWindowController.copyToRight(_:))
    case .copyToLeft: #selector(SessionWindowController.copyToLeft(_:))
    case .copyAllChangesToRight: #selector(SessionWindowController.copyAllChangesToRight(_:))
    case .copyAllChangesToLeft: #selector(SessionWindowController.copyAllChangesToLeft(_:))
    case .toggleBase: #selector(SessionWindowController.toggleBase(_:))
    case .toggleResultMaximized: #selector(SessionWindowController.toggleResultMaximized(_:))
    case .toggleScrollSynchronization:
      #selector(SessionWindowController.toggleScrollSynchronization(_:))
    case .toggleSyntaxHighlighting:
      #selector(SessionWindowController.toggleSyntaxHighlighting(_:))
    case .toggleInvisibles: #selector(SessionWindowController.toggleInvisibles(_:))
    case .toggleIgnoredChanges: #selector(SessionWindowController.toggleIgnoredChanges(_:))
    case .toggleLineWrapping: #selector(SessionWindowController.toggleLineWrapping(_:))
    case .showAlignedLines: #selector(SessionWindowController.showAlignedLines(_:))
    case .showConnectedSides: #selector(SessionWindowController.showConnectedSides(_:))
    case .showSingleColumn: #selector(SessionWindowController.showSingleColumn(_:))
    case .showAllLines: #selector(SessionWindowController.showAllLines(_:))
    case .collapseUnchangedLines: #selector(SessionWindowController.collapseUnchangedLines(_:))
    case .toggleFooter: #selector(SessionWindowController.toggleFooter(_:))
    case .toggleIdenticalFiles: #selector(SessionWindowController.toggleIdenticalFiles(_:))
    case .find: #selector(SessionWindowController.find(_:))
    case .findAndReplace: #selector(SessionWindowController.findAndReplace(_:))
    case .replaceAll: #selector(SessionWindowController.replaceAll(_:))
    case .findNext: #selector(SessionWindowController.findNext(_:))
    case .findPrevious: #selector(SessionWindowController.findPrevious(_:))
    case .useSelectionForFind: #selector(SessionWindowController.useSelectionForFind(_:))
    case .filterFiles: #selector(SessionWindowController.filterFiles(_:))
    case .zoomIn: #selector(SessionWindowController.zoomIn(_:))
    case .zoomOut: #selector(SessionWindowController.zoomOut(_:))
    case .actualSize: #selector(SessionWindowController.actualSize(_:))
    case .zoomToFit: #selector(SessionWindowController.zoomToFit(_:))
    case .showAsText: #selector(SessionWindowController.showAsText(_:))
    case .showAsImage: #selector(SessionWindowController.showAsImage(_:))
    case .showAsHex: #selector(SessionWindowController.showAsHex(_:))
    case .showOtherSide: #selector(SessionWindowController.showOtherSide(_:))
    case .showSideBySide: #selector(SessionWindowController.showSideBySide(_:))
    case .showHighlight: #selector(SessionWindowController.showHighlight(_:))
    case .showSwipe: #selector(SessionWindowController.showSwipe(_:))
    case .showToggle: #selector(SessionWindowController.showToggle(_:))
    case .toggleChangeSpotlight: #selector(SessionWindowController.toggleChangeSpotlight(_:))
    case .alignTopLeftCorners: #selector(SessionWindowController.alignTopLeftCorners(_:))
    case .alignCenters: #selector(SessionWindowController.alignCenters(_:))
    case .moveDividerLeft: #selector(SessionWindowController.moveDividerLeft(_:))
    case .moveDividerRight: #selector(SessionWindowController.moveDividerRight(_:))
    case .compareExactPixels: #selector(SessionWindowController.compareExactPixels(_:))
    case .increaseTolerance: #selector(SessionWindowController.increaseTolerance(_:))
    case .decreaseTolerance: #selector(SessionWindowController.decreaseTolerance(_:))
    case .goToLine: #selector(SessionWindowController.goToLine(_:))
    case .openInEditor: #selector(SessionWindowController.openInEditor(_:))
    case .showDetails: #selector(SessionWindowController.showDetails(_:))
    case .copyBlock: #selector(SessionWindowController.copyBlock(_:))
    case .copyOffset: #selector(SessionWindowController.copyOffset(_:))
    case .copyPatch: #selector(SessionWindowController.copyPatch(_:))
    case .exportPatch: #selector(SessionWindowController.exportPatch(_:))
    case .skipRemainingFiles: #selector(SessionWindowController.skipRemainingFiles(_:))
    case .changeFiles: #selector(SessionWindowController.changeFiles(_:))
    case .save: #selector(SessionWindowController.saveChanges(_:))
    case .saveAs: #selector(SessionWindowController.saveResultAs(_:))
    case .saveAndClose: #selector(SessionWindowController.saveAndClose(_:))
    case .leaveUnresolved: #selector(SessionWindowController.leaveUnresolved(_:))
    case .useA: #selector(SessionWindowController.useA(_:))
    case .useBase: #selector(SessionWindowController.useBase(_:))
    case .useB: #selector(SessionWindowController.useB(_:))
    case .useAThenB: #selector(SessionWindowController.useAThenB(_:))
    case .useBThenA: #selector(SessionWindowController.useBThenA(_:))
    case .useNone: #selector(SessionWindowController.useNone(_:))
    case .useSelectedLines: #selector(SessionWindowController.useSelectedLines(_:))
    case .toggleSourceA: #selector(SessionWindowController.toggleSourceA(_:))
    case .toggleSourceBase: #selector(SessionWindowController.toggleSourceBase(_:))
    case .toggleSourceB: #selector(SessionWindowController.toggleSourceB(_:))
    case .resolveManually: #selector(SessionWindowController.resolveManually(_:))
    case .resetChange: #selector(SessionWindowController.resetChange(_:))
    case .reopenAllConflicts: #selector(SessionWindowController.reopenAllConflicts(_:))
    case .resetAllDecisions: #selector(SessionWindowController.resetAllDecisions(_:))
    case .resolveAllWithA: #selector(SessionWindowController.resolveAllWithA(_:))
    case .resolveAllWithB: #selector(SessionWindowController.resolveAllWithB(_:))
    }
  }

  /// The command whose action is `action`, if any.
  init?(action: Selector?) {
    guard let command = Self.allCases.first(where: { $0.action == action }) else { return nil }
    self = command
  }
}
