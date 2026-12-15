# Architecture

This document describes how Seamerge is built: its modules and their dependencies, the path of a file from the command line to the window, the editing model of a merge result, and the parts that depend on TextKit 2. It describes the code in this repository. Paths are relative to the repository root.

## Packages and targets

The repository has two Swift packages.

- `Packages/MergeEngine` wraps the diff and merge engine. It contains the vendored Perforce code (`Sources/CMergeEngine/Vendor/Perforce`), an adapter that replaces the Perforce interfaces it depends on (`Sources/CMergeEngine/Adapter`), a C bridge (`Sources/CMergeEngine/include`), the Swift API (`Sources/MergeEngine`) and a small command-line tool, `mergecli`. The package also has its own tests. See `Packages/MergeEngine/VENDORING.md` for the vendored files and the changes made to them.
- `Packages/SeamergeKit` holds the Swift modules of the app and of the `seamerge` command. Its module graph is declared as a table in `Packages/SeamergeKit/Package.swift`. Every module has a test target next to it.
- `App/` holds the Xcode project and the app-level code: the app (`App/Seamerge`), the `seamerge` command-line executable (`App/SeamergeTool`), code both share (`App/Shared`), the build settings (`App/Config`) and the app tests (`App/SeamergeTests`).

The packages require Swift tools 6.2 and macOS 26.1, and the app is built for Apple silicon only. Warnings are errors in every target except the vendored Perforce code. Both packages turn on `InternalImportsByDefault` and `MemberImportVisibility`: an import is internal unless a public or package interface needs the module, which the file marks with `public import` or `package import`, and a file imports every module whose members it uses.

## Modules

| Module | Depends on | Responsibility |
|---|---|---|
| `TextBasics` | nothing | The vocabulary of text that the other modules share: line endings (`LineEnding`, `LineEndingCounts`, `LineEndingStyle`), where a line ends (`LineBreakRule`), the table of where lines start (`LineStarts`) and the binary searches `partitioningIndex(where:)` and `lastIndex(holding:)`. |
| `TextIO` | `TextBasics` | Reading and writing text files with their encoding and line endings, and replacing a file atomically (`FileReplacement`). |
| `MergeModel` | `MergeEngine`, `TextBasics`, `TextIO` | The model of a session, the files to read for it (`SessionFile`), its blocks, the lines that moved, the ignore rules, the single-column layout, the result document and its editing rules. |
| `GitSupport` | nothing | Running `git`, reading the context of a merge or comparison, and writing the Git and Git-Tower configuration. |
| `SessionIPC` | nothing | The socket between the command and the app: requests, events, the client and the server. |
| `SyntaxKit` | nothing | Language descriptions and lexers for syntax highlighting. |
| `PaneKit` | `TextBasics` | The text panes, the row grid that aligns them, the connected layout (seams, bands and the common scroll track), the decision column and the overview bar. |
| `SeamergeCLI` | `SessionIPC`, `GitSupport`, `TextIO` | The logic of the `seamerge` command: arguments, file checks, starting the app, the exit code. |
| `FolderCompare` | `MergeModel`, `GitSupport` | The files that one window compares (`FileCollection`, `CollectedFile`): those of the calls of a run of Git, or those of two folders, which it pairs, compares and watches on disk; and the cache of the temporary files of Git (`CollectionCache`). |
| `Integration` | `GitSupport` | What Seamerge changes outside itself: the settings of Git and Git-Tower that make it their tool (`SystemIntegrationStore`, `IntegrationStatus`), the link of the `seamerge` command (`CommandLineToolStatus`, `CommandLineToolChange`), the shell that changes the link with the rights of an administrator (`AdministratorShell`), and the texts of the sheets that offer these changes. |
| `SessionStorage` | `MergeModel`, `TextBasics` | What sessions keep on disk and watch there, without a window: the work of unfinished merges (`MergeWorkStore`, `MergeWorkKeeper`), the copies of text pasted from the clipboard and of patches in the caches folder (`PastedTextCache`, `PatchCache`), and the watcher of a single file (`FileWatcher`). |
| `SeamergeUI` | `PaneKit`, `MergeModel`, `SyntaxKit`, `GitSupport`, `TextBasics`, `TextIO`, `FolderCompare`, `Integration`, `SessionStorage` | The windows: the session window with its toolbar and menus, the list of a collection, the settings (`UserSettings`), the keyboard shortcut window, the welcome window with its sheets of files, and the sheets of the Git integration and the `seamerge` command. |

The arrows point one way. The user interface knows the model, and the model knows the engine. `FolderCompare`, `Integration` and `SessionStorage` sit below the windows: they show none and know nothing of the panes, so a change to a window compiles none of them. Only `PaneKit`, `SeamergeUI` and `Integration` import AppKit; `Integration` uses it only to ask `NSWorkspace` whether Git-Tower is installed. A module that is not in the table cannot be imported, which the compiler enforces.

`PaneKit` does not depend on `MergeModel`. The panes show rows and text; the window decides what they show.

`LineBreakRule` (`TextBasics/LineBreakRule.swift`) is the one place that says where a line ends. `lineEndings(breaksAtLoneCR:)` splits a file as the comparison does: at LF and CRLF, and in every mode but the exact one at a CR that no LF follows; with that CR, these are also the line endings a file is read and written with. `paragraphs` adds NEL, LS and PS, where the text system of the panes breaks lines. Both scan UTF-8, and `isParagraphBreak(utf16:)` gives the paragraph rule for text in UTF-16.

The package exports `SeamergeUI`, `FolderCompare`, `Integration`, `SessionStorage`, `MergeModel`, `SeamergeCLI`, `SessionIPC` and `GitSupport` as libraries, the modules that the app and the command link. `PaneKit`, `SyntaxKit` and `TextIO` are used only within the package, so their declarations are `package` rather than `public`. Of `FolderCompare`, `Integration` and `SessionStorage`, only what the app uses is `public`, such as `FileCollection`, `CollectionCache`, `SystemIntegrationStore`, `MergeWorkStore`, `PastedTextCache` and `PatchCache`; what the windows use is `package`. The errors of `SessionStorage` carry no text for the user: `SeamergeUI` turns them into the messages its alerts show, as `SessionLoadingError(_:)` does for `PatchCacheError`. `TextBasics` makes public only the three line ending types, which appear in the interface of `MergeModel` and `SeamergeUI`; apart from the cases of `LineEnding` and `LineEndingStyle`, their members and the rest of the module are `package`.

## App

- `App/Seamerge/main.swift` starts the app.
- `AppDelegate` builds the main menu, creates the one `UserSettings` from the defaults, starts the session coordinator and shows the welcome window when the app has nothing else to do.
- `SessionCoordinator` opens one window for each session and gives it the settings. Sessions come from the socket (`SessionServer`) or from the welcome window. Every session window has its own undo manager.
- `App/SeamergeTool` is the `seamerge` executable. It calls `SeamergeCLI` and starts the app through `WorkspaceAppLauncher` when the app is not running.
- `App/Shared/HelperLaunch.swift` holds the argument `--for-session` that the command passes when it starts the app, so that the app shows no window of its own at start.

## Data flow: from Git to the window

1. Git starts `seamerge` as its mergetool or difftool. The commands Git runs are written by `GitConfiguration` (`Packages/SeamergeKit/Sources/GitSupport/GitConfiguration.swift`): `seamerge merge --from-git --base … --local … --remote … --output …` for a merge and `seamerge diff --collect --path … -- …` for a comparison. The `--collect` option asks for the collection described below.
2. `SeamergeCommand` (`Packages/SeamergeKit/Sources/SeamergeCLI/SeamergeCommand.swift`) checks the files (`FileCheck`), reads what Git is doing (`GitContext`, `DifftoolContext` in `GitSupport`), and turns the result into a `SessionRequest` (`SessionIPC/SessionRequest.swift`). The app's `GitContext+SessionRequest.swift` carries the Git values over into the window's own types, so the app and the command share only the protocol.
3. `AppLauncher` opens the app if it is not running, and brings a running app to the front. `SessionClient` connects to the socket and retries for a while, because the app may still be starting.
4. The socket is `seamerge.sock` in a `Seamerge` folder inside the folder that macOS keeps for the user's own programs, `confstr(_CS_DARWIN_USER_DIR)` below `/var/folders` (`SessionIPC/SessionSocket.swift`). The path is short and does not depend on the home folder, and it is found without the environment, which Git may change. The temporary folder next to it would not do: macOS removes files there that are older than three days. Should the file go anyway, the app binds a new socket when it becomes active, which the command makes it before every attempt to connect, and before each answer it sends (`SessionServer.listenAgainIfSocketIsGone()`); sessions on the former socket go on.
5. `SessionServer` (in the app) accepts the connection and first checks the program at the other end, before it reads anything: it takes the audit token of the connection (`LOCAL_PEERTOKEN`), finds the code of that process with `SecCodeCopyGuestWithAttributes` and checks it against a code requirement that it gets when it is created (`SessionIPC/ClientRequirement.swift`). A program that does not meet it gets a `rejected` event with the reason `untrustedClient`, and the command exits with status 3. The app derives the requirement from its own signature (`App/Seamerge/HelperRequirement.swift`): a release signed with a Developer ID serves `anchor apple generic and certificate leaf[subject.OU] = "<team of the app>" and identifier "app.eiden.seamerge.tool"`, so that the command of an update reaches a copy of the app that still runs; a build signed ad hoc, as from Xcode and the copy that `Scripts/check.sh` launches, serves only the command of its own bundle, by `cdhash`, read once at launch. Tests create the server or the app with the requirement of the test process instead, since their clients run in that process. A connection then has 30 seconds to send its request, counted while the Mac is awake, or it gets `rejected` with `timedOut`; the command encodes the request before it connects. At most 64 connections wait for their requests at a time; the next one gets `rejected` with `busy`. Requests that cannot be read never reach the handler; the client gets a `rejected` event.
6. `SessionCoordinator` opens a window for the request. The session itself is built in the background (`MergeModel/Session.swift`): `EngineAdapter` is the only code that calls the engine. It translates the engine's blocks and line splits into the types of `MergeModel`, so a change of the engine interface stays in that file.
7. The window (`SeamergeUI/SessionWindowController.swift`) shows the panes from `PaneKit`, the decision column and the toolbar. Edits to the result go through `ResultDocument`.
8. When the user saves or closes the window, the window reports a `SessionEvent` back to the client. The command maps the outcome to an exit code. For a merge, Git treats exit status 0 as resolved and anything else as unresolved (`mergetool.<name>.trustExitCode`).

A comparison that Git starts for several files of one run joins them in one window, as described below. The command then waits only until the app has taken the files over.

While the app is quitting, `SessionCoordinator` rejects new sessions with `SessionRejection.quitting`. `SeamergeCLI` then waits for the old process to end (`AppLauncher.waitUntilAppQuits(within:)`) and opens the app again. If the old process does not end in time, the command exits with status 3 and prints one line.

## Editing model

A merge is one `Session` with its blocks and one `ResultDocument`.

A session holds its files as `Session.Inputs` (`MergeModel/Session+Inputs.swift`): A and B always, the base only in a merge that has one. The window holds what it shows as `ShownSession` (`SeamergeUI/ShownSession.swift`): a comparison, or a merge with its result, whose session is the session of the result, since only a merge has one.

- A **block** (`MergeModel/Block.swift`) is a region of the inputs with its lines in each input. The blocks cover every input completely and in order. A block is unchanged, changed on one side, changed identically on both sides, in conflict, or, in a comparison, different. Blocks are numbered by position.
- A **segment** (`MergeModel/Segment.swift`) is the part of the result that belongs to one block. The segments lie back to back in the order of the blocks. Each segment records how it got its text: unchanged, taken from a source, chosen by the user, edited by hand, or an open conflict.
- A **toggle** (`MergeModel/Toggle.swift`) switches the text of one or more inputs into a block. Inputs with identical text in a block share a toggle. Whitespace differences that the comparison ignores still get their own toggle, because the bytes differ. Switching on a toggle that has no text removes the block's text and switches the other toggles off.
- A **plan** (`MergeModel/EditPlan.swift`) is what the result pane has to do for an edit or a command: the replacements in the text, in order, and the changes to the segments. The result pane carries the plan out and hands it back to `ResultDocument.apply(_:replacedTexts:)`, which returns an **undo step** (`MergeModel/UndoStep.swift`). Undo and redo restore text and segments together.

`ResultDocument` (`MergeModel/ResultDocument.swift`) enforces three rules:

1. Every block has exactly one segment, which may be empty.
2. Choosing sources always works, and replaces whatever the segment holds.
3. An open conflict is resolved only by a decision, never by typing beside it. Typing in a conflict's preview first resolves it by hand (`MergeModel/ManualResolution.swift`).

The decisions themselves are commands in `SeamergeUI` (`SessionCommand.swift`). The keys for them are in `SessionCommand+Keys.swift`. The menus and the keyboard shortcut window (`ShortcutOverview.swift`) both read these tables, so the overview cannot disagree with the menus. The VoiceOver rotors for conflicts and changes are in `BlockRotors.swift`; they find blocks by their text and leave the current block where it is.

## Keeping unfinished merges

A merge that is closed before it is finished keeps its work, so that the same merge can start from it again. The work is stored per merge, under a key that depends only on the contents of the three inputs.

- **Key.** `MergeKey` (`MergeModel/MergeKey.swift`) is the SHA-256 digest, computed with CryptoKit, of the raw bytes of the base, A and B. Each input is preceded by its length as an eight-byte little-endian number. Without a base, the length is `UInt64.max` and no bytes follow. The key is 64 hexadecimal digits and also the name of the file. Paths do not enter it, so the same contents in other folders give the same key.
- **Work.** `MergeWork` (`MergeModel/MergeWork.swift`, encoding in `MergeWork+Codable.swift`) holds the format version, the key, the time of saving, the comparison mode, the `ResultFormat` (encoding, byte order mark, line endings), the fingerprint of the blocks, the current block, and the text of the result without the previews of open conflicts. For each block that differs from the loaded merge it holds the length and the decision, with the byte ranges of its sources in base, A and B. An open conflict has no length and is never stored as a decision. Decoding checks the version, the names, the sum of the lengths and the ranges.
- **Fingerprint.** SHA-256 over the number of blocks and, for each block, a code for its kind and its byte ranges. Line numbers do not enter it, unlike the fingerprint that `ModeSwitch` uses.
- **Restoring.** `ResultDocument.planRestoring(_:)` (`MergeModel/ResultDocument+Restore.swift`) returns a `WorkRestoration`, which is applied as one undo step. With a matching fingerprint, the text and the table come back section by section, and the previews are built anew. Otherwise the decisions move to the blocks with the same byte ranges, through `planCarrying(_:to:)`, which `ModeSwitch` shares. A decision whose sources do not take part in the new blocks counts as restarted. The method returns `nil` when a block already differs from the loaded merge, and then nothing is restored.
- **Storing.** `MergeWorkKeeper` (`SessionStorage/MergeWorkKeeper.swift`) follows each session window, which it knows only by the closure that takes the snapshot of its work. After a step, the main actor takes a `WorkSnapshot`, and `MergeWork(capturing:)` and the write run in the background, one at a time per window. Saves happen at most once per second and within a second of the last step; `keepNow()` saves at once. `MergeWorkStore` (`SessionStorage/MergeWorkStore.swift`) is an actor that writes each file atomically to `~/Library/Application Support/Seamerge/Merges/`. The name of a file gives its format version: `<key>.json` is format 1, and a later format would write files of another name. At launch and after each write, the store removes work whose file was last written more than 30 days ago, by the modification date of the file, and everything beyond the 100 newest; it reads no file to date it. Files of any other name are left alone and do not count. The JSON keys stay sorted, as versions 1.0.x expect: they date a file by the fields before its segments.
- **Opening.** The keeper looks up the work of the merge as the window reads its files (`lookUpEarlierWork(of:)`) and holds the lookup; the comparison waits for it to take the comparison mode of the work. Once the comparison is shown, the window puts the work back through `restore(_:by:)`, during which the keeper counts no step as a change, so that nothing is kept before the user acts. What the window says about the work, the note in its subtitle until the first step of the user and the announcement for VoiceOver once it shows, is `RestoredWorkNote` (`SeamergeUI/RestoredWorkNote.swift`).
- **Finishing.** `SessionWindowController+Work.swift` removes the work of a merge that is saved, has a path, is not edited and has no open conflicts, and removes it on Reset All Decisions. The window answers the caller, Git or the command line, only after the write or the removal has finished. The app holds one `MergeWorkStore` and waits for every window to write before it quits.

## Why there is no NSDocument

Seamerge does not use `NSDocument`. A merge or a comparison belongs to the call that opened it: the `seamerge` command, which Git runs, waits until its window is closed and reports the outcome as its exit status. A window has no life of its own beyond that call, and it is not restored at the next launch (`SessionWindow` sets `isRestorable` to false). The files of a merge are Git's: Git hands over copies of the inputs and reads the result from the output file it names, so a window has no file of its own to save except that result.

What outlives a window is the unfinished work, not the window. It is kept per merge, as described in Keeping unfinished merges.

## Saving and background work

Saving checks on the main actor that a file has not changed on disk since it was read, then exports, encodes and writes the files in the background (`ResultSaving`, `SessionWindowController+Saving.swift`). `SaveSequence` (`SeamergeUI/SaveSequence.swift`) runs the saves of a window one after another, so no two write at once and the later save writes last. It runs them through `SerialTasks` (`SessionStorage/SerialTasks.swift`), a queue of tasks on the main actor in which each task begins once the one before has ended; `MergeWorkKeeper` writes and removes the work of a merge through the same type. `SaveSequence` also asks the questions about saving and closing, such as whether to save before the window closes or which side of a binary file to take, and its `state` tells which of the three the window does: nothing (`idle`), `asking`, or `writing`. A question waits until the saves have ended and is the only one at a time; while it is open, no save begins. The commands of the window read their validity from this state. Editing continues while a save runs; text changed meanwhile counts as unsaved.

Work that is due later, such as the storing of unfinished merges, is scheduled through the `WorkTimer` protocol. `SleepingWorkTimer` sleeps in a `Task` on the main actor rather than in a run loop timer. The loggers of `SeamergeUI` share the subsystem of the app and each name a category of their own, through `Logger(category:)` in `SeamergeUI/Logger+Subsystem.swift`.

## The session window

`SessionWindowController` (`SeamergeUI/SessionWindowController.swift`) carries out the commands of a window and validates them. The parts of the window that keep state of their own are types of their own, which the controller owns:

- `DiskWatch` (`SeamergeUI/DiskWatch.swift`) watches the files of the session and the file of the result. It joins a burst of changes into one look at the files, holds back while the window saves or compares and looks afterwards, and remembers the bytes the window has seen of each file, so that it asks about them only once. The window reloads through `DiskWatchDelegate`.
- `ResultUndo` (`SeamergeUI/ResultUndo.swift`) registers the steps of the result in the undo manager of the window, its only owner. A command is one step. A run of typing is one step until a pause, a move of the insertion point, a command of a menu or any other step of undo ends it. A replacement of the search is one step of its own.
- `CollectionNavigator` (`SeamergeUI/CollectionNavigator.swift`) knows which file of a window that compares several files is in view, which files the list shows through its filter, the place the window showed in each file, and the files the window has read: the one in view and those beside it, which it reads ahead so that Next File and Previous File show at once. A reading that began before the files of the folders changed on disk is not kept. The window shows the files and asks the navigator which.
- `ComparisonSwitcher` (`SeamergeUI/ComparisonSwitcher.swift`) runs one comparison of the files anew at a time, a switch of the comparison mode or of the ignore rules, and has the window say so once it takes a moment. It holds the task of the copy of changes that began last until the window shows its outcome. It registers the return to the comparison shown before as a step of undo, and brings it back by making the panes ready away from the main actor; until they show, the window takes no edit, no command of the lines and no undo or redo. The comparison shown before keeps the texts of its panes, so that undo is quick; older ones let go of theirs. The window decides what to compare and shows the outcome, and the switcher reaches it through `ComparisonSwitcherDelegate`.
- `ChangedSides` (`SeamergeUI/ChangedSides.swift`) holds what the window knows of the files of a comparison with copied changes, and writes them, as Copying changes between the sides describes. The window asks it about the comparison in view as it asks `CollectionNavigator` about its files.
- `SaveSequence` (`SeamergeUI/SaveSequence.swift`) holds whether the window asks a question about saving or closing, writes, or neither, as Saving and background work describes.
- `SessionPhase` (`SeamergeUI/SessionPhase.swift`) is what the window shows of the lines of its files: the headers above empty panes while it waits for the lines, why the files cannot be compared, why a window of several files shows none of them, or the lines. Only while it shows the lines, and brings back no earlier comparison, does the window take the commands of the lines.

The single keys of block mode reach the controller through `SessionWindow.sendEvent(_:)`, before the responder chain, while a pane above the result has the focus; so does Escape, which leaves text mode in the result unless text is being composed there. Such a key is a command of the window, not of the pane: it moves through the blocks of all panes or decides in the result, and one that is no command must neither type nor beep, so each pane's `keyDown` would only hand every key back to the window. Each of these commands is also an item of the menus, where VoiceOver and the other ways of input find it.

## Settings

`UserSettings` (`SeamergeUI/UserSettings.swift`) is the only type that reads the defaults of the windows. It is `@Observable`, and `SettingsWindowController` edits it.

- **Text settings** (font, size, line spacing, tab width) apply to every open window at once. The settings post a notification for them, and each window redraws its panes and keeps the line at the reading line in place.
- **Start values** (comparison mode, syntax highlighting, line wrapping, aligned or connected sides, invisible characters, the base, and Go to Next Change After Choosing) are read when a window opens. A switch in a window's footer changes only that window; its value is not written back to the settings.
- A value outside its range, or an unknown name, reads as its default. A size or tab width outside its range is clamped to the nearest value and saved clamped.
- Window placement is kept per kind of window (merge, comparison, several files) when a window closes, including when the app quits (`SessionWindowController+Place.swift`). A window of that kind opens there, offset when another window already stands at that place. The split above the result is kept for a merge, and not when the result is maximized.

## Panes and rows

The panes (`PaneKit`) show the inputs side by side, aligned on a row grid. The grid, not TextKit, decides where row *r* lies: `PaneTextView` places each row at its display row times the row height, in every pane, so that the panes line up. Rows that wrap take the height of the most wrapped pane they line up with. A collapsed run takes one row of room, its bar.

The overview bar, the gutter marks and the decision column read the same grid. The grid applies to the aligned layout only; the connected layout below does without it.

The tint of a changed row runs under the gutter as well. `RowShading` describes the fill and the hairlines of a row, and `PaneTextView.shading(atRow:)` is the only place that decides them. `RowLayoutFragment` and `GutterView` both draw from it, so the text and the gutter cannot disagree.

Ignored differences are marked in the panes only. `IgnoredDifferences.places(in:of:)` in `MergeModel` finds the places in each differing line by comparing tokens. `PaneContent.ignoredDifferencePlaces` passes them to the panes, which fill them with `Theme.ignoredDifferenceFill`. `SessionCommand.toggleIgnoredChanges` is in the View menu only, and it is enabled while there are places.

Lines longer than 20,000 UTF-16 units are cut for display by `LongLine` (`PaneKit`) at a character boundary, followed by an ellipsis. A line is shown whole while the insertion point or a selection lies in it. The cut affects display only: the text, copying and saving use the whole line. Row widths and wrap counts use the part that is shown.

## Connected sides

The arrangement Connected Sides (`LineArrangement`, `SeamergeUI/LineArrangement.swift`) replaces the row grid of Aligned Lines with the connected layout. Each pane then shows its own lines as continuous text, and the panes are linked along one common track. The switch is in `SessionPresentation+LineAlignment.swift`.

- `RowLayout.lineText(for:)` in `MergeModel` gives the text of one side without filler rows. `ScrollMap` maps a position in one side to the matching position in another, in blocks and lines, from the starts of the blocks in both sides.
- `PaneKit/ScrollTrack.swift` is the common track, and it measures collapsed runs and wrapped lines in the heights of the panes. It consists of stretches that alternate between unchanged lines and changed blocks. Each stretch is as long on the track as in the pane that shows it highest. A pane takes each place on the track to a place of its own, moving more slowly across a stretch that it shows lower, and standing still across a stretch without rows. `ScrollSync.setTrack(for:)` installs the track in place of the row mapping. `ScrollTrack(panes:)` returns `nil` when the panes do not have the same number of blocks, and the panes then stay still rather than follow a track measured from mixed content.
- A pane that is scrolled by hand moves the track, and the other panes follow it. A pane that scrolls to a place, such as a jump or the insertion point, sets the track to that place. `ScrollSync.align(to:)` brings the panes together again after new content, collapsing or a switch.
- `PaneKit/PaneSeam.swift` draws the bands in the seam between two neighboring panes, which is 28 pt wide (`Theme.seamWidth`). A band runs between the edges of one block in both panes and fades from one tint to the other. The seam only draws: it takes no clicks, and it is hidden from VoiceOver. `SeamSplitView` in `SeamergeUI/SessionSplitViewController.swift` makes room for it and keeps the divider draggable.
- `PaneContent.marksBlocksWithoutRows` draws a hairline for a block that has no rows in one pane.
- In a merge, `SessionPresentation+LineAlignment.swift` links A, the base, B and the result on one track. Without the base, A and B share one seam. `SessionChanges.blocksWithoutDifference(between:and:)` gives the blocks that get no band, because their panes do not differ.

## TextKit 2

The text views use TextKit 2. Points that differ from a plain `NSTextView`:

- Never access `textView.layoutManager`. Reading it switches the text view back to TextKit 1 for good, and the rest of the code assumes TextKit 2.
- `PaneContentStorage` (`PaneKit/PaneContentStorage.swift`) hides the paragraphs of collapsed runs from TextKit. Without it, TextKit enumerates every hidden paragraph after each layout, which is slow in long files with runs collapsed.
- `RowLayoutFragment` (`PaneKit/RowLayoutFragment.swift`) draws each row: the full-width fill, the highlights of changed runs, the text and the marks of removed text. TextKit keeps fragments across layout changes, so the fragment asks its painter what to draw at each draw, and the pane redraws the rows after a change.
- The selection is drawn by the fragment, translucent and above the row fills, because AppKit's own selection is opaque and would hide the row tints.
- A change of row heights that leaves the text as it is, such as turning Wrap Lines on or off or a row growing beside a neighbor's wrap, must discard the paragraph elements from the first changed row on (`PaneTextView.setWrappedRows`, `PaneContentStorage.discardElements`, located by `WrappedRows.firstRow(differingFrom:)`). Invalidating the layout is not enough: TextKit keeps the frames of the fragments above, and far down a long file it then looks for the visible rows at the wrong place, and the panes show nothing.
## Moved lines

The engine reports a moved run as a removal in one place and an insertion in another, so `MergeModel` finds moves after each engine run and leaves the engine unchanged.

- `MoveDetection.swift` finds the moves of a comparison. It splits a changed block at the edges of each moved run, so that a moved run is a block of its own.
- `MoveDetection+Merge.swift` finds, for each side of a merge, the contributions to a block that moved against the base. Merge blocks are never split, because decisions attach to them.
- Equality is the engine's. `EngineAdapter.equalLines(_:_:mode:)` and `EngineAdapter.linesAreEqual(_:_:mode:)` are the only definitions of equal lines. A checksum index per comparison mode only selects candidates; the engine must find both runs equal, and an equal stretch counts only with a unique anchor line.
- A run is a move only if it occurs once on each side and has at least twenty letters and digits, counted as Unicode letters and digits. A run that occurs twice is no move.
- `Session` computes the moves when it is built, so a change of mode and a reload compute them again. `Session.moves` lists them by source block. `Session.move(endingIn:on:readingFrom:)` returns the move that ends in a block on a pane, reversed when the sides are swapped.
- `Move` has two ends (`Move.source` and `Move.destination`), each with its block, its pane role and its lines.

- PaneKit shows an end of a move as a mark in the gutter (`MoveMark`), an arrow typed in the code font that points up or down to the other end, with its help text and VoiceOver name in `MarkHelp`. A click on the mark reaches the window through the pane's delegate.
- In SeamergeUI, `SessionChanges` counts each end as a change, and the command Go to Other End of Move (`SessionCommand`) makes the other end the current block. The panes take the marks from `Session.move(endingIn:on:readingFrom:)`, so swapping the sides needs no rule of its own.

## Ignore rules

Ignore rules (`IgnoreRule.swift`) are patterns whose matches the comparison disregards. They work by masking, so the engine is not changed. `IgnoreMask` builds a masked copy of each file, line by line, and the engine compares the masked copies. `ComparedFile` keeps the real text for display and the masked text for comparison, and move detection reads only the masked text.

- `RuleMatcher` finds the matches per line with a time limit of one second per rule and file. A rule that is too slow has no effect on that file, and `Session.ignoreRuleProblems` reports why a rule had no effect.
- Lines that a rule matches entirely are removed from the edges of changed blocks and become unchanged blocks (`EntirelyMatchedLines.swift`). `IgnoredDifferences` marks the matched places for the panes.
- `Session.diff(old:new:mode:ignoring:)` takes the rules. `Session.merge` takes none, so a merge compares all text.

The window's **Use Ignore Rules** command (`SeamergeUI/SessionWindowController+IgnoreRules.swift`) passes the switched-on rules to `Session.loadDiff(old:new:mode:ignoring:)`; the same file bundles the logic that a change of the rules in Settings triggers. The rules are kept in `UserSettings.ignoreRules`, with the built-in rules first, and the built-in patterns are in `BuiltInIgnoreRule.swift`. The Ignored Text page of Settings (`IgnoredTextViewController`) edits them. `IgnoreRule.trial(on:mode:)` (`MergeModel/IgnoreRule+Trial.swift`) applies the same mask as a comparison to sample text, for the trial field; it returns the matched UTF-16 ranges or the problem with the rule.

## Single-column layout

`SingleColumnLayout` (`MergeModel/SingleColumnLayout.swift`) arranges a comparison in one column. An unchanged pair of lines appears once, with the text of the second side. A changed block shows the lines of the first side, then those of the second. The layout is derived from `Session.blocks`, and it maps rows to blocks and lines in both directions by binary search (`place(atRow:)`, `row(ofLine:in:)`).

`PaneKit` draws two line-number columns for it (`SideLineNumbers`) and the second part of a block as its own `PaneBlockPart`.

The window offers the layout as the arrangement Single Column. `LineArrangement` (`SeamergeUI/LineArrangement.swift`) names the three arrangements, Aligned Lines, Connected Sides and Single Column, with one set of titles for the toolbar segment, the View menu and Settings. `SessionSplitViewController.columnPane` shows the column with its own header, and `SessionPresentation+SingleColumn.swift` switches the arrangement while it keeps the current block and the reading line. The column maps its rows to the grid of the other arrangements with `gridRow(ofColumnRow:)` and `columnRow(ofGridRow:)`; collapsing, search, jumps and reloading all go through these mappings.

## Search across panes

The window has one find bar, the standard `NSTextFinder` bar in the container `SessionContentController` above the footer. The panes have no bar of their own. `SessionWindowController+Search` owns the commands Find, Find and Replace, Replace All, Find Next and Find Previous, and Use Selection for Find, which work regardless of which pane has the focus.

`PaneSearch` (`PaneKit`) runs one finder over several pane views. Its owner gives the sections and their order. `SessionPresentation+Search.swift` gives the sections of a window: for each stretch, the unchanged lines before a block, then the block, with the base left out while it is hidden and a maximized result searched alone. The sections are set again after each show, change of alignment, base, maximizing and file change, and only when they differ. Filler rows and previews are not searched.

The finder receives parts of at most 65,536 characters per section, not one part per line. Lines inside a part are separated by line feeds, so a match cannot reach across a line break; a match that holds one belongs to no pane, and Find Next moves to its end. `PaneSearch` keeps the matches while the finder drops them on losing focus, and drops them on a change of the text.

`SearchText` is an immutable snapshot of a pane's text, kept behind a `Mutex`. Only the main thread replaces the snapshot, as a whole, and `string(at:)` may be called on the finder's threads. Replacing goes through `PaneEditingDelegate` of the pane that is editable, and a replace-all forms one undo step named Replace All, which `ResultUndo` collects from the steps of the replacement. `PaneSearch.close()` removes the find indicator and detaches the finder from the window; the window calls it when it closes and in its deinit, because the finder otherwise uses a released indicator. `OverviewBar.matchRows` marks the matches in the overview bar.

## Updates

Seamerge checks for updates with Sparkle, which only the app target links. The packages and the `seamerge` command do not import it.

- `SparkleUpdater` (`App/Seamerge/SparkleUpdater.swift`) owns the `SPUUpdater`. It uses a subclass of `SPUStandardUserDriver`, which hands a found version or the consent question to `QuestionGate`. The gate holds them while `Updater` reports that a session window is in front.
- `Updater` (`App/Seamerge/Updater.swift`) holds the rules. It starts with the app, also when Git starts the app. It shows a held question or version when a window without a session becomes key. While a `seamerge` helper waits for the app (`SessionCoordinator.isServingHelper`), it does not relaunch, and an installation waits until the app quits. Sparkle's request to quit is refused only while a helper waits.
- `SoftwareUpdater` is the part of Sparkle that `Updater` uses. Tests replace it with `SoftwareUpdaterDouble`.
- `AutomaticUpdateSetting` (`SeamergeUI`) is the setting that the settings window edits. The Updates group is the last group of its form.
- `App/Config/Info.plist` holds the feed URL, `https://www.seamerge.app/appcast.xml`, and the public key. The feed is the `appcast.xml` attached to the latest GitHub release, and the website redirects to it. Automatic installation is off.
- The build phase "Keep English Only in Sparkle" removes the translations of Sparkle. The script sandbox allows only declared paths, so its outputs are listed in `App/Config/SparkleTranslations.xcfilelist`.
- `Scripts/release.sh` builds from `git archive HEAD`, signs Sparkle from the inside out, notarizes the app, and writes the appcast with `generate_appcast`, taking the release notes from `CHANGELOG.md`.

## Git and Git-Tower

`GitSupport` runs `git` with an argument list and never through a shell (`Git.swift`). Each command has a time limit.

`GitIntegration` (`GitSupport/GitIntegration.swift`) makes Seamerge the Git diff and merge tool. It writes only the entries of `GitConfiguration` into the global configuration, remembers the values it replaces so that removing restores them, and leaves a value that the user changed since as it is. `TowerConfiguration` (`GitSupport/TowerConfiguration.swift`) adds a launch script to Git-Tower's compare tools folder and leaves the other entries in the list alone.

`Git.installed` (`GitSupport/Git+Installation.swift`) does not count `/usr/bin/git` as installed unless the developer directory is present.

`Integration` reads and changes these settings for the welcome window. `SystemIntegrationStore` (`Integration/IntegrationStore.swift`) runs `GitIntegration` and `TowerConfiguration` away from the main actor and reports an `IntegrationStatus`, whose texts the sheet in `SeamergeUI/GitIntegrationSheet.swift` shows. The link of the `seamerge` command goes to `/usr/local/bin`. `CommandLinePlace` (`Integration/CommandLineToolStatus.swift`) tells what lies there, and `AppleScriptShell` (`Integration/AdministratorShell.swift`) runs the script of `CommandLineToolChange` behind the dialog of macOS for an administrator's password, through `osascript`, whose errors it reads as they arrive. `SeamergeUI/CommandLineTool.swift` shows the sheet of the command.

## Collecting files and directory diffs

Git and Git-Tower start one `difftool` call for each file of a run, and each call may open a window of its own. The app joins the calls of one run into one window with a sidebar, the collection.

- **When files are collected.** The command sends the origin of the call with `--collect` (`Packages/SeamergeKit/Sources/SeamergeCLI/SeamergeCommand.swift`). Only a run that Git numbers is collected: Git gives the count of files with `GIT_DIFF_PATH_TOTAL`, and the run is found by its process, which `ProcessRun` identifies by process ID and start time and which skips shells (`Packages/SeamergeKit/Sources/GitSupport/ProcessRun.swift`). Without a numbered run, each call opens its own window.
- **Origin and request.** The origin and the run travel with the diff request (`SessionIPC/SessionRequest.swift`, `SessionIPC/SessionRequest+Origin.swift`). A folder comparison has its own request, `SessionRequest+Folders.swift`.
- **Joining.** `App/Seamerge/SessionCoordinator.swift` lets a call join the collection of its origin, accept it, or reject it. From the second file of a run on, the command does not activate the app again.
- **Ordering and end of receiving.** `FolderCompare/FileCollection.swift` keeps the files in the order of Git's numbers, or by path, and records when the files of the run are complete. The sidebar shows the progress while files still come.
- **Copies.** `FolderCompare/CollectionCache.swift` copies every side that is not in the working tree, because Git and Git-Tower delete their temporary files when the call ends. It copies only regular files (`lstat`) of at most 2 GiB, the largest input a comparison takes; a link, a pipe, a device or a larger file stays where it is, and the window says that it cannot read it once Git has removed it. The copies go when the window closes, and a crash's leftovers go when the app next starts.
- **Sidebar.** `SeamergeUI/CollectionSplitViewController.swift` and `SeamergeUI/FileListViewController.swift` show the sidebar; View ▸ Show Sidebar (`⌃⌘S`) is in `App/Seamerge/MainMenu.swift`. Go ▸ Next File and Previous File are `SessionCommand` cases with keys in `SeamergeUI/SessionCommand+Keys.swift`.
- **Groups.** The folder groups of the list are a pure value, `FileGroups` (`SeamergeUI/FileGroups.swift`): the files at the top first, then one group per folder, ordered by each folder's first file in Git's order or by path. `CollectionNavigator` builds the groups once per change of the files, filters them, and answers Next File and Previous File in the order the list shows. `FileListViewController` shows the groups and keeps no order of its own.
- **Renames.** There is no renamed state. Git's difftool does not pass renames on, so a renamed file appears as a deleted file and a new file.

**Directory diff.** `git difftool --dir-diff` gives two folders, and the helper compares them in one window. `SeamergeCLI` sets `SessionRequest.Folders.isFromGit` when the command runs with `--collect` or `--path`; a missing key means the folders are not from Git. `SessionCoordinator.serveFolders` opens the window with `FileCollection(comparing:linkFolder:workingTree:)`, the same window as File ▸ Compare Folders…, and answers `.saved` when it closes. `FolderCompare/FolderComparer.swift` pairs the files of the two folders by their path: a file only on the right is new, one only on the left is deleted. Under Git, a file of the working tree is linked by Git instead of copied, and the link is followed, so that the side is the working copy (`FolderItem.Kind.workingCopy`); `FileCollection.namingFolders` is `nil` then, and the sides take Git's names. Any other link is compared by its target and never followed. Two folders always count as a directory diff, even without `--collect`. If no file differs, the command opens no window and exits with 0.

Git-Tower passes two folders to the launch script when its setting "Perform directory diff" is on. The script is written by `GitSupport/TowerConfiguration.swift`.

## Copying changes between the sides

A copy is a value, `ChangeCopy` (`MergeModel/ChangeCopy.swift`): the changed block or every changed block of a comparison, and the side whose text is taken, a `Side` (`MergeModel/Side.swift`), A or B, so that a copy never starts from a base. The other side is the target. The window takes the source from `PaneArrangement` (`SeamergeUI/PaneArrangement.swift`), which holds the sides at its edges as `Side` values, with the base between them in a merge; a binary merge takes the chosen side as a `Side` as well.

- `Session.file(after:)` (`MergeModel/Session+ChangeCopy.swift`) returns the target as it is after the copy. Bytes outside the copied blocks are kept. The copied lines are the lines of the source as its file holds them, not the text the comparison saw, so ignored whitespace and ignored text come along. Line endings follow the comparison mode, and the target keeps its location, label, encoding and byte order mark. The text is encoded with `TextEncoding.encode(utf8:withByteOrderMark:)`, which leaves line endings alone; `TextWriter` would normalize them.
- `Session.copying(_:)` returns the comparison of the new target. It runs `Session.diff` again with the same mode and ignore rules, so the comparison is never edited in place, and `EngineAdapter` stays the only caller of the engine. Undo keeps the old session: restoring it is the undo step.
- `WritableSides` (`SeamergeUI/WritableSides.swift`) decides once, as the window opens its files, which files may be written. It names them by role, so Swap Sides moves the value along with the files. A comparison that Git or Git-Tower starts allows only the working copy. A comparison of two folders allows a file only inside its folder. Any file must be an ordinary file once symbolic links are resolved, writable by the user, and on a volume that is not read-only. A missing side (`/dev/null`) is never written.
- The window keeps the copy commands in `SessionWindowController+Copying.swift`, and the state of saving them in `ChangedSides` (`SeamergeUI/ChangedSides.swift`): which files may be written, the sides of the comparison in view whose bytes in the window differ from the bytes on disk (`editedSides`, a set of `Side`), which `FilesOnDisk` (`SeamergeUI/FilesOnDisk.swift`) records, the files of the window with changes, and writing them. It checks before writing that another app has not changed a file since the window read it. The sheets it needs while it writes, and reloading a side of the comparison in view, go through `ChangedSidesDelegate`; the window marks the headers, the close button and the list (`SessionWindowController+ChangedFiles.swift`). `FilesOnDisk` records the bytes on disk before the first copy, when a file is loaded again, at Change Files, at saving and at Keep My Version. It does not record them at a copy, an undo or a change of mode, so an undo past the saved state marks the side edited again.
- Writing goes through `FileReplacement` (`TextIO/FileReplacement.swift`), the one way to replace a file. The new content is written beside the file on the same volume and swapped in with `replaceItemAt`, after symbolic links are resolved; a missing file is moved into place. The permissions of the replaced file are kept, and so are its extended attributes, such as Finder tags. A failure leaves the old file as it was. The result of a merge (`ResultFormat.write`) and `BinaryMerge` use the same path. Replacing breaks hard links and makes the saving user the owner.
- A window of several files keeps the changed comparisons of the files it is not showing in `CollectionNavigator.changedFiles`, by path, as `ChangedComparison` values with the changed sides as a set of `Side`. When another app writes a side of such a file and the user reloads it while saving, the navigator compares the file anew with the side from disk and keeps the copies of the other side, unless the window kept other copies of the file meanwhile. A file whose copies are kept leaves the collection, or whose sides become other files, takes its copies with it.
- The outcome of a comparison is `SessionOutcome`: `.saved` reports status 0, `.cancelled` status 1. `GitConfiguration` sets `difftool.trustExitCode`, so Git stops the run after a window that reports status 1. Skip Remaining Files and quitting report `.cancelled`.

## Patches

`MergeModel/UnifiedDiff.swift` and `UnifiedDiff+File.swift` write a unified diff. Each pair of files is compared again with `EngineAdapter.diff(… mode: .exact)`, on the raw bytes and not on the decoded text, so the patch records every byte whatever the comparison mode of the window. Hunks, headers and quoting are only the formatting; there is no second diff logic. `UnifiedDiff.data(of:)` returns bytes, and `text(of:)` returns the text with each file in its detected encoding.

- `SeamergeUI/PatchContent.swift` reads, compares and writes outside the main actor (`@concurrent`). `SessionWindowController+Patch.swift` and `SessionSheets+Patch.swift` hold the commands Export as Patch and Copy as Patch, the save panel and the failure sheet. The commands are valid only where the bytes of a file pair differ.
- New and deleted files get `new file mode 100644` or `deleted file mode 100644` lines, because `git apply` rejects `/dev/null` under `diff --git` without them. The patch therefore carries no file mode, and an executable file comes out as 644.
- The patch uses the paths Git would quote. The `patch` of macOS does not read quoted paths, but `git apply` does.

Opening a patch goes the other way. `MergeModel/PatchFile.swift` builds the two sides of each file from its hunks, and `SessionStorage/PatchCache.swift` writes them in UTF-8 to the caches folder, under the last part of the path; a part that names no file, such as `..` or `/`, becomes `file`, a slash or NUL becomes `_`, and a name longer than 255 bytes is shortened. The label keeps the path of the patch. The lines a patch passes over stand as one placeholder line on each side: the midline ellipsis `⋯` followed by one to three characters of the Private Use Area, the first such text that no line of the file reads as in any comparison mode, so that the comparison pairs the placeholders with each other alone. The placeholder is at most 12 bytes long whatever the patch holds, so the sides take at most a few times the size of the patch.

## Finder service and Dock

`App/Config/Info.plist` declares the service **Compare with Seamerge** (`NSServices`, message `compareWithSeamerge`) for public data and folders, and a document type Folder with rank None, so Seamerge takes files and folders from the Dock without becoming their default app.

- `App/Seamerge/AppDelegate+Service.swift` reads the file URLs from the pasteboard and brings the app to the front. `AppDelegate` is the `servicesProvider`.
- `App/Seamerge/ServiceSelection.swift` sorts a selection into one entry, two files, two folders, three files or other. Two files open at once through `SessionCoordinator.open`, the older on the left; an error opens the sheet of the files on the welcome window with the reason. Other selections say so in the sheet Compare Files.
- `registerServiceIfInstalled()` calls `NSUpdateDynamicServices` only for an app in `/Applications` or `~/Applications`, at each start, so an update refreshes the entry.
- At launch, the welcome window appears only if neither the service nor an open event arrived in time (`hasReceivedTask`) and no session window is open (`startWindowTask`).
- Files and folders dropped on the Dock icon fill the sheet Compare Files, or Merge Files for three files, and open nothing.

## Known limits

- The run of the engine cannot be cancelled. A comparison or a merge that has started runs to its end, and the window waits for it.

## Tests

- Each module has a test target next to its sources, which may also import the modules its module depends on. The sample folders and files of collections that the tests of `FolderCompare` and of `SeamergeUI` share are in the target `FolderCompareTestSupport` (`Packages/SeamergeKit/Tests/FolderCompareTestSupport`), which only test targets import. The seeded random generator of the fuzz tests is in the target `RandomTestSupport` (`Packages/SeamergeKit/Tests/RandomTestSupport`), so every test target draws the same sequence from the same seed. The folder of work with a timer that the test fires by hand, which the tests of `SessionStorage` and of the windows share, is in the target `SessionStorageTestSupport`.
- `App/SeamergeTests` tests the app. `SystemIntegrationStore` takes the bundle, the home folder and the environment as parameters, so the tests run in a sandbox folder and do not touch the real configuration. `App/SeamergeTests/Support/AppSandbox.swift` sets that up.
- `Scripts/check.sh` runs the format check, the build and the tests of every package and of the app. It is the only check of the repository. Two checks take turns through two locks: one in `.build`, which a check holds from its first build to its last test, and one in the temporary folder, which each step that runs tests holds, so that the tests of two checks on one Mac never run at once. The tests of PaneKit and of SeamergeUI share the main actor and run one at a time, each in a step of its own, so that a test waits for its own work only and not for the main actor against its time limit.
- The same script runs the tests of the engine and of the core modules a second time under the sanitizers: address and undefined behaviour for the engine with its bridge to C++, for TextBasics, TextIO, SyntaxKit and MergeModel and for the search of PaneKit; thread for FolderCompare, GitSupport, Integration, SessionIPC, SessionStorage, SeamergeCLI and the search of PaneKit. Tests that show windows are left out.
