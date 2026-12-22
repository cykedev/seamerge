# Changelog

All notable changes to Seamerge are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- `seamerge resolve <file>` opens a file with conflict markers, as Git leaves it after a merge, rebase, cherry-pick or stash, as a merge of the sides between the markers, and waits until its window is closed. The headers name the sides as for `git mergetool`. Saving writes the result into the same file, and conflicts left open stay in it as conflict markers. The command ends with 0 once the file is saved, also with open conflicts, so check the file before you stage it; with 1 when it is not saved; and with 2, naming the line, when its markers are broken. Leave Unresolved (⌘.) leaves the file as it is. Before saving with open conflicts, the sheet says when lines of the resolved text look like conflict markers.
- File ▸ Resolve Conflicts in File… opens such a file without the command. A single file with conflict markers dropped on the welcome window or the Dock icon, opened with Open With ▸ Seamerge or handed to Compare with Seamerge opens as a merge at once, and the welcome window says so where you drop files. Two files stay a comparison. The file joins the recent comparisons.
- `seamerge <file>` with a single file that holds conflict markers still ends with 2, and its message now names `seamerge resolve <file>`.
- Merge ▸ Use Selected Lines (`⌘7`), also at the top of the context menu of a selection, takes the lines selected in A, Base or B into their block, so that a conflict can take a few lines of each side; Remove Selected Lines takes them out again. The block counts as chosen, each line keeps the color of its side, and the toggle of a side taken in part is filled only in a band under its letter, its help tag saying how many lines it takes. Unfinished work with lines taken in part is kept in a form that earlier versions of Seamerge leave alone.
- `⇧↓` and `⇧↑` in the pane of a side select whole lines of the current change, and `7` takes them, so that lines are taken without the mouse. The gutter marks the numbers of the lines that Use Selected Lines would take.
- A file that moved stands once in the list of files, under its new path, with R; the help tag and VoiceOver name the path it had, and the window compares the file at its old path with the file at its new one. A file that moved without a change says "Renamed without changes". In a directory diff, Seamerge asks Git which files moved; in two folders compared in the app, a deleted and an added file with the same bytes are one renamed file where no other file has these bytes; and a file that `git difftool --cached` hands over as renamed in the index is its working copy at the new path, where no file is left at the old one. The filter finds a renamed file by its old path too, and Export as Patch writes it as deleted and added.
- When the `seamerge` command reaches a Seamerge other than the app it belongs to, such as an earlier version that is still open, it says so in one line on standard error; the window opens there as before.
- Syntax colors for thirteen more languages and formats: Dart, Dockerfile, GraphQL, Groovy with Gradle build scripts, HCL as Terraform writes it, INI, Java properties, Lua, Makefile, Perl, PowerShell, Protocol Buffers and Scala. Seamerge recognizes them by their extensions, by file names such as `Dockerfile`, `Containerfile`, `Makefile`, `GNUmakefile`, `Jenkinsfile`, `.editorconfig` and `.gitconfig`, and scripts by the program their first line names after `#!`. The Syntax menu lists them with the other languages.
- In a window of several files, Find Next (`⌘G`) goes on from the last match of a file to the first match of the next file in the list that holds the search text, and Find Previous (`⇧⌘G`) from the first match to the last match of the previous such file; Return and Shift-Return in the search field do the same. The find bar stays open with its text and marks the matches of the new file, the list selects the file, and VoiceOver says the file and how many matches it holds. Only the files that the list shows are searched, with the options of the find bar, and identical files, files that cannot be read and images are passed over. After the last file of the list the search goes on with the first; where no other file holds the text, it goes round in the file in view, as before. The files are searched only when Find Next reaches the end of a file; a long search says below the list how far it is, and Escape stops it. The search also stops when you close the find bar, change the search text or the filter, go to another change or file, click into a pane, switch how the panes show the file or how it is compared, or when a sheet opens on the window; scrolling leaves it running. The arrows of the find bar still go round in the file in view.

### Changed

- A merge without a base, such as of a file that both branches added, writes its open conflicts without an empty base section (`|||||||`), as Git does in its default style. Where a line of an open conflict is itself a conflict marker, the markers around that conflict are one character longer, so that the file reads back as the same sides.
- When the `seamerge` command compares two folders, `--label-left` and `--label-right` name the sides in the headers of each file on both sides, as they do for two files. Mercurial's `hg seamerge` passes its names this way.
- Scrolling through a file with very long lines takes less work: a line that reaches beyond the window draws only the part in view.
- When a block moved with a line or two changed in it, the lines right beyond the change now also show as moved where they have at least fifteen letters and digits, such as the last line of a function and its closing bracket, so that only the changed lines show as removed and added. Before, those lines counted as moved only with twenty letters and digits of their own.

### Fixed

- Up to 1.1.0, `seamerge merge`, as `git mergetool` runs it, asked the repository for its other files with conflicts with `git diff`, which runs the filters that the configuration of the repository names, and its Git commands could fetch objects that a partial clone lacks. Seamerge now reads a repository without running the filters or other programs that its configuration names, and without reaching a remote.
- Resolve Manually on an empty block right after the last line of a file that ends without a line ending gives the block an empty line of its own; before, the empty line joined the line above it.
- Up to 1.1.0, a message of the `seamerge` command wrote a file name or an argument to the terminal as it was, so that a name with an escape sequence, such as one from an unpacked archive, could change the title, the colors or the screen of the terminal. The command now writes every character that acts on the terminal as a question mark; the messages and exit statuses are otherwise as before.
- A search that finds nothing now says so: VoiceOver hears "No matches" also when the find bar opens with such a text and for each text that still finds nothing, and the marks and overview bar lines of the search before go, also after the focus left the find bar in between.

## [1.1.0] - 2026-12-17

### Added

- Seamerge compares images: everything macOS can read except PDF, with SVG files opening as text until View ▸ Show as Image draws them. An image comparison opens in Swipe, where a divider shows the older image on one side and the newer on the other; Side by Side, Highlight, which tints changed pixels magenta by how much they changed, and Toggle are a click in the toolbar or ⌥⌘1 to ⌥⌘4 away.
- A spotlight keeps every changed area bright and dims the rest of the image, and View ▸ Spotlight Changes turns it off. Next Change steps through the changes as through text, zooming in only on changes too small to see; Fit in the footer, a double-click or Esc go back to the whole image, and a navigator shows where a zoomed image stands and where it changed.
- Tolerance in the footer leaves out small differences, such as those of a re-saved JPEG, while you drag it; it starts at 3 %, and the subtitle says when it leaves out every change. Images of different sizes can be aligned at their top-left corners or their centers. The header names size and format, and the subtitle says whether the pixels differ, only the bytes, or the size.
- Settings ▸ Images sets how strongly the spotlight dims and how opaque the magenta of Highlight is, with open windows following at once, and how a new image comparison starts: its view, the spotlight and the tolerance.
- The welcome window, the Finder and the Dock open two images as an image comparison.
- `git mergetool` on an image opens a window with the images of both sides and their base. Use A, Use Base or Use B in the header of a side takes that image as the result, and Done writes it.
- Each file in the list of a folder or Git comparison shows the icon of its kind and, at the end of the row, the letter Git uses for its state: M for modified, A for added, D for deleted, = for identical and ? for a file that cannot be read. The help tag and VoiceOver say the state in words.
- File ▸ Show Details (⌥⌘I) shows the details of the side that has the focus, the same as the ⓘ button in its header.
- Help ▸ Seamerge Help opens the user guide in the browser.
- A thin line in the focus color under the header shows which pane has the keyboard focus, also when no change is current.
- VoiceOver announces where a jump to a change or conflict lands, what a command of the View menu changed, and why an ignore rule shows a warning. Every pane has a name, panes that take no edits say read-only, and rows without a line read as such.
- While VoiceOver runs, the arrow keys move through the text of a pane, also in the result; choosing a side and jumping stay on the menu and its shortcuts.
- With keyboard navigation turned on in System Settings, Tab moves on from the last pane to the headers and the footer.

### Changed

- A build that does not come from a release names its version with `+dev`, such as 1.0.0+dev, and does not look for updates.
- When both sides of a comparison share a path, the header of each pane names the side, such as Earlier Version or Working Copy, instead of repeating the path that the window title already shows. In a folder comparison each side is named by its folder alone. The full path stays in the help tag and in the details.
- Changes other than the current one are tinted more quietly, and a thin bar in the color of their side runs at the left edge of the line numbers, so the current change stands out while the side of every other change stays visible. This looks the same in the diff, the merge, the connected view and the single column.
- The empty side of a file that was added is called Added File, the same word the file list uses.
- A toggle of the footer that is on for some files and off for others shows a dash, and its outline has more contrast.
- Seamerge refuses a pipe or a device as a file to compare, such as `seamerge <(…) file`, and says to write the content to a file first.

### Fixed

- A small patch with long lines no longer makes Seamerge build sides of hundreds of megabytes and run out of memory.
- `git mergetool` and `git difftool` keep working when Seamerge has been running for days; the app listens again if its socket was removed.
- A patch whose file names cannot be written, such as `..`, opens with names that can.
- Kept work of a merge with damaged lengths, and a rebase with a broken counter, no longer end the app or the `seamerge` command.
- Settings and open sheets follow a change of Increase Contrast, Reduce Transparency and the other display options of the system at once.
- Export as Patch replaces an existing file the way saving does, keeping its permissions and Finder tags.

### Security

- The app serves only the `seamerge` command from its own bundle, checked by its code signature, so other programs cannot ask it to copy files.
- `seamerge` runs `git` without the file system monitor that a repository may configure, and looks for `git` only in absolute folders of the path.
- A connection that sends nothing is closed after 30 seconds, and at most 64 connections wait at a time.

## [1.0.0] - 2026-12-03

Users of 0.10.0 and earlier get this version through Seamerge ▸ Check for Updates… or the automatic check. This is the first stable release: from now on, the `seamerge` command, its exit codes, its place in the app and the lines it writes into the Git configuration change only with a new major version. Seamerge now also runs on macOS 26.1, and it uses less memory and responds faster in large files.

### Added

- The user guide describes every form and option of the `seamerge` command and its exit codes, and says what stays compatible within version 1.x.
- `seamerge --help` says to put `--` before a file that is named like a command, as in `seamerge -- merge other`.

### Changed

- Seamerge requires macOS 26.1 or later, instead of macOS 27, on a Mac with Apple silicon.
- Saving a merge or a side of a comparison writes the file in the background; the window takes edits meanwhile, and they count as unsaved.
- Copying changes between the sides of a large file keeps much less memory for undo. Undo of the latest copy stays as fast as before; undoing an earlier copy compares the files again and takes about as long as the copy did.
- In large merges, menus, the context menu, Copy Block and the moves between changes respond at once, where they took up to half a second in files of 500,000 lines.
- The licenses in the About window are set in the system font.

### Fixed

- Reloading one side of a file in a window of several files no longer drops, without asking, the changes copied into the other side.
- Closing a merge window no longer leaves its column of decisions in memory.
- Comparison and merge windows no longer come back at the next launch through window restoration, since the files and the caller they belonged to may be gone.
- Showing a shorter text in a pane no longer crashes when the insertion point was in a very long line shown whole.

## [0.10.0] - 2026-11-24

Users of 0.9.0 and earlier get this version through Seamerge ▸ Check for Updates… or the automatic check. This release opens patches, says more about a comparison in its subtitle and footer, and describes how to use Seamerge with Fork and Sourcetree.

### Added

- `git diff | seamerge` and `seamerge patch [--wait] [<file> | -]` open a unified diff, as `git diff`, `git format-patch` or `diff -u` write it, in a read-only window; a patch of several files opens in one window with a list of the files. Line numbers come from the patch, and the lines between two hunks show as a bar, "N Lines Not in the Patch". A combined diff, a patch that is cut short and a patch of more than 128 MiB are refused with exit 2.
- The footer says how many lines the folded runs of unchanged lines hide, for example "51 Lines Hidden".
- The user guide describes how to set up Seamerge as the diff and merge tool of Fork and Sourcetree, checked against those programs.

### Changed

- The subtitle of a comparison counts its changes by kind, for example "4 additions · 3 changes · 1 deletion", and names the position of the file, "File 2 of 3", only when the window holds more than one file.

### Fixed

- A comparison started from a folder outside the repository, as Fork does, names the file by its path in the repository instead of nearly its whole path.
- The window title that VoiceOver reads no longer ends with a comma when the window has no subtitle.

## [0.9.0] - 2026-11-24

Users of 0.8.2 and earlier get this version through Seamerge ▸ Check for Updates… or the automatic check. This release keeps the work of a merge you leave, compares text from the clipboard, and describes how to use Seamerge with Mercurial, Jujutsu, Subversion and Perforce.

### Added

- A merge that you close before you finish it keeps its work on this Mac: the result, your decisions, the text you typed, the comparison mode, the encoding and line endings, and the block you were on. When the same merge opens again, even from other paths, the work comes back as one step of undo, and the subtitle says "Earlier work restored". Undo Restore Earlier Work (⌘Z) starts fresh. The work goes once the merge is saved without open conflicts and closed, or after Reset All Decisions; otherwise it expires after 30 days, and Seamerge keeps it for at most 100 merges.
- Edit ▸ Paste (⌘V) in the sheet Compare Files puts text from the clipboard on one side: into the field with the focus, or else the first empty one. Files on the clipboard act as if dropped, and formatted text becomes plain text. In the welcome window, Paste opens the sheet with the text on the left. The side is called Clipboard, shows its number of lines, and is never written to.
- The user guide describes how to set up Seamerge as the merge and diff tool of Mercurial, Jujutsu, Subversion and the Perforce command line, with the configuration and scripts checked against those tools.

### Changed

- Leave Unresolved (⌘.) no longer asks, since the work of the merge is kept.
- The sheet before closing an unsaved merge says that the work in the window is kept until you finish the merge.

### Fixed

- After Reload, when another program changed the result, a merge that Git or the command line waits for counts as unsaved until you save. Before, closing it reported the merge as saved, and Git took the other program's file as resolved.
- A tab or line break in a name given with `--label-…` shows as a space in the window title, as it already did in the header.

## [0.8.2] - 2026-11-23

Users of 0.8.1 and earlier get this version through Seamerge ▸ Check for Updates… or the automatic check.

### Fixed

- The pointer over an arrow or a bin at the seam between the panes is the arrow, as over any button. In 0.8.1 it showed the pointer for resizing the panes.

## [0.8.1] - 2026-11-23

Users of 0.8.0 and earlier get this version through Seamerge ▸ Check for Updates… or the automatic check.

### Fixed

- A click on an arrow or a bin at the seam between the panes now copies the change. In 0.8.0 the click did nothing; Copy to Right, Copy to Left and their keys worked.

## [0.8.0] - 2026-11-22

Users of 0.7.0 get this version through Seamerge ▸ Check for Updates… or the automatic check. This release lets a comparison change its files: copy a change from one side to the other, and save.

### Added

- Copy to Right (⌥⌘→) and Copy to Left (⌥⌘←) take the text of the current change into the other file; Copy All Changes to Right and Copy All Changes to Left in the Compare menu copy every change in one step. The seam between the panes shows a button for each change that can be copied, and in a pane above the result the arrow keys copy the current change. Undo names the copy and brings back the text and the current change.
- Only files that may be written take a copy: in a comparison from Git or Git-Tower the working copy, never a copy of a commit or of the index; in a comparison you chose, an ordinary file you may write. Copied lines keep the bytes of the source, including text the comparison ignores; in Exact mode they keep its line endings, in the other modes they take those of the target.
- Save (⌘S) writes every file of the window with copied changes, and Save and Close (⌘↩) writes them and closes the window. The header says "Edited", the close button shows a dot, and closing, Change Files… or quitting asks first. Seamerge writes beside the file and then replaces it, so a failure leaves the old file as it was. If another program changes the file, Seamerge asks whether to keep the copies or reload.
- A window of several files keeps the copied changes of each file while you go to another, and marks a file with unsaved changes by a dot at the end of its row.

### Changed

- The sidebar of a window of several files and of a folder comparison groups the files by folder: the files of the top folder first, then each folder once as a heading that stays in view while its files scroll. A long folder name is shortened in the middle, and its full path shows in the tooltip. The filter keeps a heading while a file below it matches.
- A modified file no longer shows a sign in the list; new, deleted, identical and unreadable files keep theirs.
- Next File and Previous File move to ⇧⌘] and ⇧⌘[, so that ⌥⌘→ and ⌥⌘← copy changes.
- Go to Next Change After Choosing in Settings also applies to Copy to Right and Copy to Left.

## [0.7.0] - 2026-11-20

Users of 0.6.0 get this version through Seamerge ▸ Check for Updates… or the automatic check. This release adds no features: it makes Seamerge steadier, leaner with memory and faster in large files.

### Changed

- A window of several files, a folder comparison and `git difftool --dir-diff` open at once. The chosen file is compared in the background; a large one shows "Comparing…" until its lines are ready, and switching to another file no longer waits for the one before.
- Scrolling does less work: the text of a pane is no longer prepared for text checking it never uses, the decision bars keep their symbols, and the gutter sets its help tags only when they change.
- Seamerge needs much less memory with long lines: a pane lets go of the layout of lines far from the view while it scrolls, not only once scrolling rests, and a file is no longer held in several copies as it opens.
- Searching for a common word in a large file no longer holds the window, and expanding a collapsed run of lines lays out only what comes into view.
- For contributors: `Scripts/check.sh` also runs the core tests under Address, Undefined Behavior and Thread Sanitizer, and fails on any warning of the Swift compiler. The code of folder comparisons and of the Git setup lives in modules of its own.

### Fixed

- Every change of the comparison mode kept a copy of the files for as long as the window stayed open, and a closed window could keep all the comparisons it had shown.
- A window of several files crashed when it came back to a file that had fewer changes by then than the one it had been left at.
- A window of two folders crashed when the file it was reading went from both folders and no file was left.
- A window of two folders could wait for a file with empty panes when the file's sides became equal on disk while it was read.
- When the file in view went from the folders, the window briefly showed and announced the first file of the list instead of the one that took its place.
- A file that changed on disk while it was read, or while the window opened, showed its old content until it changed once more; and a reloaded file of a collection showed its old content again after going to another file and back.

## [0.6.0] - 2026-11-17

Users of 0.5.0 get this version through Seamerge ▸ Check for Updates… or the automatic check. This release gives Seamerge a welcome window.

### Added

- A welcome window replaces the window Compare Files. On the deep blue of the website it offers Compare Files…, Compare Folders… and Merge Files…, and takes two files or folders dropped on it; on the right it lists the recent comparisons by day, with their kind, folder and time.
- File ▸ Merge Files… chooses three files to merge without Git.
- Seamerge brings its own accent color, the blue of the website. macOS uses it while the accent color in System Settings is Multicolor.

### Changed

- Files are chosen in sheets: Compare Files has two fields, Left and Right; Merge Files has three, A, Base and B. Compare Files… (⌘O) shows the welcome window with its sheet from anywhere.
- Two files dropped on the welcome window open at once, the older on the left, as the Finder service opens them.
- Recent comparisons keep the time they were opened; the list shows all ten that are kept.

## [0.5.0] - 2026-11-17

Users of 0.4.1 get this version through Seamerge ▸ Check for Updates… or the automatic check. This release is about speed: large files open, scroll, switch and search much faster.

### Changed

- Scrolling is smoother. The margins no longer redraw their symbols on every step, and the overview bar no longer walks all its marks.
- A comparison window opens before the comparison is ready. If the comparison takes longer than a moment, the window shows its headers right away, says "Comparing…" and fills in; small comparisons open filled as before.
- Changing the comparison mode, reloading, applying ignore rules and undoing a mode change are prepared in the background, so the window stays responsive.
- Long lines and large blocks are much faster: jumping to a change, showing all lines and switching the line arrangement take milliseconds instead of seconds, and syntax colors are applied without delay even to a single line of megabytes.
- Searching in large files no longer blocks the window, and closing the find bar is immediate.
- Blocks over 64 KiB get no word marks, like blocks that changed almost entirely.

### Fixed

- Searching could crash the app, most often right after changing the comparison mode in a large file.
- The edges of bands between panes now meet the lines of their blocks exactly instead of a pixel apart.
- Word marks and removal marks of a line that starts with a combining mark no longer reach into the line before.
- `Scripts/install.sh` built an app that quit at launch since the update framework was added.

## [0.4.1] - 2026-11-16

Users of 0.4.0 get this version through Seamerge ▸ Check for Updates… or the automatic check.

### Added

- `Examples/Logs` holds two build logs for trying the ignore rules.

### Changed

- With the base hidden, a merge compares A with B directly: wherever A and B differ, both sides are tinted, the bands run from one side to the other, and the changed words are marked against the other side. Blocks that both sides changed alike stay untinted. The marks in the margin still tell which side changed against the base.
- Bands whose ends lie far apart turn more gently, instead of bending sharply at their tip.

### Fixed

- With scroll bars always shown, the line numbers, the tint and the bands end above the horizontal scroll bar, instead of leaving a light frame around it.
- Switching between the pages of Settings resizes the window together with the page, not after it.

## [0.4.0] - 2026-11-16

Users of 0.3.0 get this version through Seamerge ▸ Check for Updates… or the automatic check.

### Added

- Find in a window. Find (`⌘F`) searches all panes, Find Next and Find Previous are `⌘G` and `⇧⌘G`, and Find and Replace (`⌥⌘F`) replaces in the result of a merge. Replace All is one undo step.
- Ignore rules. Settings ▸ Ignored Text holds the rules that a comparison leaves out. Timestamps, UUIDs and memory addresses come with the app, and Compare ▸ Use Ignore Rules applies the rules to a comparison.
- Export as Patch (File menu) and Copy as Patch (Edit menu) write the changes as a unified diff, which `git apply` takes.
- Terminal. Seamerge ▸ Install Command Line Tool… puts the `seamerge` command into `/usr/local/bin`, and Remove Command Line Tool… takes it out again.
- Finder. Compare with Seamerge in the Services menu compares two or three files, or two folders. Files and folders dropped on the Dock icon fill Compare Files.
- Single Column. View ▸ Single Column (`⌥⌘U`) shows a comparison in one column. A segment in the toolbar chooses between Aligned Lines, Connected Sides and Single Column.
- Homebrew. The app is available as a cask: `brew install --cask cykedev/tap/seamerge`.

### Changed

- View ▸ Aligned Lines (`⌥⌘A`) chooses the aligned arrangement instead of switching the alignment on and off. View ▸ Connected Sides is `⌥⇧⌘A`.
- The button `=` in the footer is gone. The toolbar segment replaces it.
- Settings has two pages, General and Ignored Text.
- `git difftool --dir-diff` and `seamerge` with two folders open the folder comparison, as File ▸ Compare Folders… does.

### Fixed

- Seamerge no longer crashes when a comparison is switched to another mode, or reloaded, after the last change removed the end of the newer file. The crash has been in Seamerge since 0.1.0.

## [0.3.0] - 2026-11-15

Users of 0.2.0 download 0.3.0 once by hand from [GitHub Releases](https://github.com/cykedev/seamerge/releases). Version 0.2.0 has no update check, so it cannot offer this version.

### Added

- Updates. Seamerge checks for new versions with your consent and installs one only when you choose to. It asks once, after the second start, and the question waits while a comparison or merge started by Git is in front. The answer is kept in Settings under Updates, and Seamerge ▸ Check for Updates… checks at once.
- Compare Folders (File ▸ Compare Folders…) compares two folders in one window and lists the files that differ. View ▸ Show Identical Files adds the identical files, and Filter Files (`⇧⌘F`) narrows the list by file name or folder.
- Moved blocks. A block of lines that moved to another place is recognized in a comparison and in a merge, and both ends carry an arrow, `↓` or `↑`, that points to the other end. A click on the arrow, or Go ▸ Go to Other End of Move, makes the other end the current block.

### Changed

- The tint of a changed block runs under the line numbers up to the text, so a block reads as one band. The line-number cell of the current block keeps its fill when the pane has no focus, in the color of its side.

### Fixed

- Opening or closing the find bar no longer shrinks the text of a pane, and matches below the visible part are scrolled to.
- The bars of collapsed runs end above the find bar instead of covering it.
- Typing in the find bar of the result no longer runs decision commands.

## [0.2.0] - 2026-11-15

### Added

- A Settings window (Seamerge ▸ Settings…, `⌘,`) for the font, size, line spacing and tab width of the code, and for how each new window starts: the comparison mode, syntax highlighting, line wrapping, aligned sides, invisible characters and the base. Text settings apply at once to every open window.
- Connected sides: View ▸ Align Lines (`⌥⌘A`) shows each side as continuous text and joins the sides with bands in the seams between them, in a comparison and in a merge.
- Each kind of window remembers its size and place, and a merge remembers the split above its result.
- VoiceOver rotors for the conflicts of a merge and for the changes.
- Help ▸ Keyboard Shortcuts, a window that lists the commands and their shortcuts for merges and comparisons.
- Reduce Motion: previews show as text at once.
- View ▸ Show Ignored Changes marks the places where the two files differ only in what the comparison ignores, such as the amount of whitespace.
- Lines longer than 20,000 characters are shown cut off with an ellipsis until you work in them. The text, copying and saving always use the whole line.

### Changed

- Wrap Lines and Highlight Syntax, which were remembered for all windows, are now start values in the settings. A switch in a window changes only that window.
- The zoom steps of a window run from 9 to 24 pt, the sizes that Settings offers.

### Fixed

- Panes could go empty after Wrap Lines was switched on and off again far down a long file.
- After maximizing the result, the split above it is restored when the layout is restored.
- A reloaded file is recognized anew for its language.
- The `seamerge` command opens the app again when a session meets an app that is quitting, instead of exiting without a window. It exits with status 3 and a message if the old app does not quit in time.
- Highlights in long lines are found in one pass, so that opening and editing them no longer slows down quadratically.
- The insertion point on an empty last row stays on that row.
- VoiceOver rotor items are found by their range when the table does not know them.
- The border of a file field in Compare Files, which accepts a drop, keeps a contrast of 3:1 with every accent color.

## [0.1.0] - 2026-11-14

First release. Requires macOS 27.0 or later.

### Added

- Three-way merge of files with their common base, with four panes: the two sources, the base and the result. Changes are shown row by row, aligned across the panes.
- Two-way comparison of files, also of two commits and of a file in the working tree against its copy.
- Decisions per block: take the text of one or both sources, the base, or nothing, with single-key commands, a decision column and context menus. Conflicts are resolved only by a decision or by editing the result by hand.
- The result is editable. Undo and redo cover text and decisions together. Changes on disk while a session is open are reloaded, and decisions are kept.
- Saving with the file's encoding and line endings kept, or with a chosen encoding and line-ending style. A merge that is not finished can be left unresolved, and Git then keeps the conflict.
- Navigation between conflicts and changes, an overview bar, scrolling kept in step across the panes, and a collapsed view of long unchanged runs.
- Comparison modes: exact, ignoring line endings, ignoring the amount of whitespace, and ignoring all whitespace. Lines whose differences the comparison ignores are marked. Merge strategies: optimal, guarded, diff3 and guarded diff3.
- Syntax highlighting for the most common languages, which can be switched off, and the language can be chosen in the footer.
- Line wrapping, invisible characters on request, a footer with the options, and a maximized result pane.
- Git integration: `seamerge` runs as `git mergetool` and `git difftool`. Git's side names and its conflict labels are shown in the window.
- Tower integration: Tower can open its diffs and merges in Seamerge once the integration is set up from the app.
- Setting up and removing the Git and Tower integration from the app. Removing restores the previous configuration.
- The `seamerge` command, with `--version`, for merges and comparisons from the terminal.
- Several files of one run, from Git or Tower, open in one window with a sidebar that lists them. `git difftool --dir-diff` compares two folders in one window.
- Accessibility: state changes are announced to assistive technology, and the panes and controls have labels.
