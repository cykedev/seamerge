# Changelog

All notable changes to Seamerge are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- Files that are neither text nor images, such as a database or a program, now show their bytes side by side: the offset of each row, its bytes as hexadecimal digits, and the characters they stand for. The window opens at the first change, and the commands and keys that go through the changes of a text go through those of the bytes. Bytes that were inserted or removed are found, so that equal bytes face each other again after them. Long runs of equal bytes are collapsed, as in text. You can also compare byte by byte at the same offset, with **Compare ▸ Compare by Offset** or in the footer, which suits files of a fixed structure. While large files are compared, the toolbar says how far that is, such as `Comparing… 42 %`. If a file changes on disk, the window compares it again and keeps your place. This holds for `git difftool`, for the files of a commit or of two folders, and for two files that you choose yourself, which Seamerge refused before.

### Changed

- **Reload** of a result file that another program changed, such as a formatter in your editor, now takes only the lines that differ. Your decisions stay, unchanged lines stay collapsed, and the window goes to the first changed line unless one is in view already. A block that contains a changed line opens as a whole, so a single line can open a long run. A conflict that was still open counts as resolved; the lines of the file lie beside it, and a version you choose there is added to them. Undo takes the reload back in one step. Before, the whole text counted as typed, and every line showed. While the file still has conflict markers, as Git writes them for `git mergetool`, Seamerge does not reload it; see the first entry under Fixed.
- **Resolve All Open Conflicts with A** and **with B**, and their undo, are much faster in long files with many conflicts.
- The find bar closes when you go to an image, which it does not search.
- **Reload** of a result file in which another program changed every line, as a formatter does that indents otherwise, no longer holds up the window in long files. Pasting over a long result is faster as well.
- **Replace All** is much faster when there are many matches, and the line at the top of the result stays there. Before, the result could move when the replacement had several lines.
- **Next Change** (`⌥⌘↓`) goes on to the first change of the next file in a window of several files once there is no change left in this one, and **Previous Change** (`⌥⌘↑`) back to the last change of the previous file. This holds for text, images and bytes. The arrow keys alone stay in the file.
- **First Change** and **Last Change** bring the change back into view when you have scrolled away from it, also if it is the current one.
- When another program changes a file that you opened for its conflict markers, the question whether to reload it says how many decisions that discards. Before, a second question followed.

### Fixed

- **Reload** no longer takes conflict markers into the result, neither under `git mergetool` nor in a file that `seamerge resolve` opened. If another program, such as a formatter in your editor, changes the file while it has conflict markers, Seamerge says so and keeps your version; your decisions and open conflicts stay, and saving replaces the file. If you want to go on in the other program instead, resolve all conflicts there: once the markers are gone, Seamerge offers to reload the file. A file that `seamerge resolve` opened is still read anew while it has whole conflicts; if only parts of them are left, such as a single `>>>>>>>`, Seamerge keeps your version as well. Before, the markers became text, the window said that all conflicts were resolved, and Git staged the file with them.
- **Reload** takes the file as it is when you click, not as it was when Seamerge asked.
- With the focus in the list of files, `⌥⌘↓` past the last change no longer jumps to the last file of the list, nor `⌥⌘↑` past the first change to the first file.
- Seamerge no longer quits unexpectedly when you type, delete, cut or paste over a selection in the result that takes in two or more bars of collapsed lines, for example after Select All (`⌘A`). The first key opens the bars, so that you see what is selected; the next one changes the text.
- When a command, a reload or **Replace** changes the result while an input method still marks the text you are composing, that text stays as typed. Before, it could disappear, the result could show something other than the merge had, and Seamerge quit unexpectedly after a replacement.
- When another program empties a file and then writes it anew, as `command > file` does, Seamerge no longer asks about the empty file. It asks once the file has stayed the same for a moment, or after three seconds. A program that pauses while it writes can still lead to a question about an unfinished file and to a second one at the end. Saving does not wait: before Seamerge writes over a change, it asks.
- A merge that you open again after reloading a shorter file shows the result and the versions above at the same place.
- Before Seamerge saves the side you chose of an image or another binary file over a change by another program, it now says what happens otherwise: Seamerge leaves the file as it is, but under `git mergetool`, Git may put back the file it had before if you leave the merge unresolved. Before, the question only said that the file stays as it is.
- When you press `⌘F` again in a find bar that shows matches and no field for replacing, and then type on at once, Seamerge finds the new text. Before, it could show no matches until you changed the text again.
- An image that another program saves as something else and then as an image again shows as an image again, and a file that has become text shows its lines. A window of several files keeps the comparison mode you chose after an image or another file that is not text.
- VoiceOver reads the change markers beside the lines. Before, it found them but could not say what they are.

## [1.2.1] - 2026-12-29

### Fixed

- **Reload** of a file that another program changed no longer makes Seamerge quit unexpectedly in a merge while unchanged lines are collapsed, as they are in every new window. Under `git mergetool`, Git then put the file with the conflicts back, and the change of the other program was lost. The same happened when you deleted a line near the end of the result, below the last change and above a bar of collapsed lines, or when you opened a merge again whose restored work contained such a change. A merge that 1.2.0 could no longer open for that reason opens again, with your work.
- Lines of the result that you have worked on no longer disappear behind a bar of collapsed lines. As soon as you change a line beside a bar, the bar opens in every pane, and the line you type in stays where it is. Before, the bar could hide a line that you had just added, or a different line than the bars in the other panes.
- A merge in which one side deleted the last lines of the file no longer makes Seamerge quit unexpectedly as it opens, or as you go to that change. The same happened after a decision that left nothing of a conflict in the last lines, such as **Use None**, once you went on to another change.
- When you open a file with conflict markers, Seamerge no longer writes the versions between the markers into its cache. In 1.2.0, they lay there while the window was open, where other programs of the same user could read them, including programs that macOS does not let into the folder of the file, such as Documents. Seamerge removes copies that a crash of 1.2.0 left behind the next time it starts. Merges that you began in 1.2.0 go on where you left them.
- If another program changes the file that a merge saves into while the window still opens, Seamerge now notices: in a merge of text it asks whether to reload the file, and no merge writes over the change without asking. When you save a file with conflict markers and choose **Reload** in that question, Seamerge reads the markers of the changed file; before, it took the whole text, markers included, as the finished result.
- When you take one side of a binary file, or save a merge of images, Seamerge asks first if another program has changed the file since the window opened. A binary file was written over without a question before. After **Don’t Save**, saving again asks again instead of writing over the change.
- If another program changes a file once more while Seamerge asks whether to keep your version or to reload it, Seamerge asks about that change as well; before, **Keep My Version** wrote over it. This holds for the result of a merge and for copied changes, there also while Seamerge offers to save in UTF-8. If you choose **Reload** and the file cannot be reloaded, for example because it is no text any more, saving asks again; before, it wrote over the file.
- When another program resolves a file with conflict markers that you have open, or changes it after you saved it, **Reload** now shows its text as the result, as one step you can undo. Before, Seamerge only offered to close the window.
- **Reload** of a result file now takes its line endings, byte order mark and encoding along with its text. Before, the next save wrote the file in its old format again.
- **Save As…** over the file that Git waits for no longer makes Seamerge ask about a change by another program.
- The words that differ are now easy to see in the current change as well, in light and dark looks and with increased contrast. Before, their highlight nearly vanished in the stronger tint of the change you were at, most of all in dark looks.
- Undo and Redo in a merge now show what they change: if it is out of view, the result scrolls there, and the panes above follow. If some of it is in view, nothing moves. The change they affect becomes the current one, so that Use B after an undone Use A decides the same conflict; before, it decided the next one.
- The sidebar takes its width back when you make a small window larger again. Before, it could stay narrow after you had chosen a file there, with the names of files cut off.
- A folder at the start of the list of files no longer stands on a bright bar before you scroll the list.
- The names of the folders in the list of files no longer fade into the sidebar, in light and dark looks.

## [1.2.0] - 2026-12-28

### Added

- **Resolve a file with conflict markers.** When Git stops with conflicts and no merge tool is set up, `seamerge resolve <file>` opens the file as a merge of the versions between its markers and saves the result into the same file. File ▸ Resolve Conflicts in File… does the same. Conflicts you leave open stay in the file as markers, and the command ends with 0 then too, so look at the count of open conflicts before you run `git add`.
- **Take only some lines of a side.** Select lines in A, Base or B and choose Merge ▸ Use Selected Lines (`⌘7`), then do the same in another side. Each line keeps the color of its side, and choosing the command again takes the lines out. Without the mouse, `⇧↓` and `⇧↑` select lines of the current change and `7` takes them.
- **Find goes on into the next file.** In a window of several files, Find Next (`⌘G`) and Return in the search field go from the last match of a file to the first match in the next file of the list; Find Previous (`⇧⌘G`) goes back the same way. The filter of the list limits the search, and Escape stops it.
- **Renamed files show once.** A directory diff lists a file that moved under its new path, with R, and compares it with the file at its old path. In two folders compared without Git, files that moved without a change are recognized. The help tag names the old path, and the filter finds it.
- Syntax colors for Dart, Dockerfile, GraphQL, Groovy and Gradle, HCL (Terraform), INI, Java properties, Lua, Makefile, Perl, PowerShell, Protocol Buffers and Scala.
- The `seamerge` command says so when another copy of Seamerge is running and opens the files, such as an earlier version that was not quit after an update.

### Changed

- A single file with conflict markers now opens as a merge at once when you drop it on the welcome window or the Dock icon, or choose Open With or Compare with Seamerge. Before, it went into the sheet Compare Files, as any other single file still does.
- In a merge without a base, such as of a file that both branches added, open conflicts are saved without an empty base section (`|||||||`), as Git writes them by default. If a line of an open conflict looks like a marker itself, the markers around that conflict are one character longer.
- `--label-left` and `--label-right` also name the sides when `seamerge` compares two folders, as `hg seamerge` does.
- With line wrapping off, a very long line draws only the part in view, so that files with such lines scroll more smoothly.

### Fixed

- Seamerge no longer runs programs that a repository names in its configuration, such as filters, and no longer fetches missing objects, when it reads the repository for a merge. Versions up to 1.1.0 could do both when `git mergetool` or `seamerge merge` opened a file.
- Names of files and arguments in messages of the `seamerge` command can no longer change the title, the colors or the screen of the terminal.
- Seamerge copies a file of `git difftool` into its cache only if it is the very file that the `seamerge` command checked, and the command exits with 2 for a folder that it cannot read. Up to 1.1.0, another program could swap a folder in the path of a file for a link in between and so have a different file copied.
- Resolve Manually on an empty block after a last line without a line ending gives the block a line of its own instead of joining the line above.
- The colors of the syntax stay on their lines in a file with the line endings of Windows. Up to 1.1.0, every line after the first such line ending took the colors of a later one, or none.
- A search that finds nothing clears the marks of the search before, and VoiceOver says "No matches" each time.
- A window that compares two folders, also from `git difftool --dir-diff`, opens with the first file of its list, unless the comparison takes longer than a second. Up to 1.1.0, it opened with the first file whose change showed without reading it, often one further down.
- The subtitle of a window is no longer cut off with "…" when the window opens or beside the list of files; where it does not fit, it leaves out whole parts.
- VoiceOver no longer says "No matches" for a search that is still under way. Up to 1.1.0, it said so before the number of matches, mostly after the first letters.
- Set Up Git Integration changes your own Git configuration also when a `git difftool` with other configuration variables, such as `GIT_CONFIG_GLOBAL`, had started Seamerge.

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
