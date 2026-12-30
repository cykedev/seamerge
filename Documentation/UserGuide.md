# Seamerge user guide

This guide is for people who use Seamerge to compare files and to resolve Git merge conflicts. For installing and setting up Git, see the [README](../README.md#install).

- [Merge in five minutes](#merge-in-five-minutes)
- [Reading the window](#reading-the-window)
- [The decision bar](#the-decision-bar)
- [Comparing files](#comparing-files)
- [Comparing images](#comparing-images)
- [Comparing other files](#comparing-other-files)
- [Comparing text from the clipboard](#comparing-text-from-the-clipboard)
- [Copying changes between the sides](#copying-changes-between-the-sides)
- [Resolving a conflict](#resolving-a-conflict)
- [Taking some lines of a side](#taking-some-lines-of-a-side)
- [A file with conflict markers](#a-file-with-conflict-markers)
- [Moved blocks](#moved-blocks)
- [Collapsing unchanged lines](#collapsing-unchanged-lines)
- [Line arrangements](#line-arrangements)
- [The footer](#the-footer)
- [Finding and replacing](#finding-and-replacing)
- [Ignore rules](#ignore-rules)
- [Export as patch](#export-as-patch)
- [Opening a patch](#opening-a-patch)
- [Terminal and Finder](#terminal-and-finder)
- [Other Git programs](#other-git-programs)
- [Other version control systems](#other-version-control-systems)
- [Saving and closing](#saving-and-closing)
- [Picking up an unfinished merge](#picking-up-an-unfinished-merge)
- [Settings](#settings)
- [Updates](#updates)
- [Accessibility](#accessibility)
- [Keyboard shortcuts](#keyboard-shortcuts)
- [Questions](#questions)

## Merge in five minutes

![A merge in Seamerge](Images/merge-light.png)

1. Start a merge that stops with conflicts, for example with `git merge`. Then run `git mergetool`. Seamerge opens the file.
2. The window shows four panes: A, the base, B and the result. A is the incoming side, B your side, and the base is their common ancestor. In a rebase it is the other way round, since Git replays your commits onto the other branch: A is your commit, and B the branch you rebase onto. The headers name both. Hide the base with **Hide Base** (`⌥⌘B`); A and B are then compared with each other directly, as in a merge without a base. The result is what Git saves.
3. A block that is marked as a conflict has no obvious winner. Look at A and B, then take one side with the decision bar, or take both, or edit the result by hand.
4. Continue with the next conflict. The toolbar counts the conflicts that are still open, and `⌥⌘↓` moves to the next one.
5. Save with **Save and Close** (`⌘↩`). Git then continues with the next file.

A block that was changed on one side only is already decided: its change is taken. You only see it in the result, and you can still change it.

## Reading the window

![The toolbar with the count of open conflicts](Images/toolbar-light.png)

- **Panes** show the sources side by side. Rows that line up across the panes are the same place in the files.
- **Tints** mark the changed text: the lines that differ are shaded, and the words that differ are highlighted within them. The tint of a block runs under the line numbers up to the text, so a block reads as one band. Blocks other than the current one are tinted more quietly and carry a thin bar in the color of their side at the left edge of the line numbers, so the current block stands out and the side of every other block stays visible.
- **Gutter marks** at the edge of each pane show where a block starts, and explain their meaning in a tooltip.
- **Overview bar** at the edge of the window shows where the changes are in the whole file.
- **Toolbar** shows the number of open conflicts or changes, the navigation controls and the options.
- **Pane headers** name each side. When both sides of a comparison share a name, the header names each side by its role instead, such as Earlier Version or Working Copy, and in a folder comparison by its folder; the name stays in the help tag and in the details. Otherwise a side is named after its file, or by its letter where the file name tells nothing.
- **Subtitle** under the title of a comparison counts its changes by kind, one per block, for example `4 additions · 3 changes · 1 deletion`; only the kinds that occur are named. A comparison of several files adds the position of the file, as in `File 2 of 3`. Identical files read `No changes`. While the first comparison runs, the subtitle names no count.
- **File ▸ Show Details** (`⌥⌘I`) shows where the side with the focus comes from, as the ⓘ in its header does.

## The decision bar

![The decision column between the panes](Images/pill-column-light.png)

The decision column between the panes holds one decision bar for each block. The decision bar, also called the pill, is a capsule with three toggles: A, Base and B. Sources with the same text share a toggle.

- Click a toggle to take that source's text into the block, or to take it out again. The text is added in the order you switch the toggles on.
- **Use A** (`⌘1`), **Use Base** (`⌘2`) and **Use B** (`⌘3`) take one source. **Use None** (`⌘6`) takes nothing, which deletes the block's text and resolves a conflict.
- Switching off the last toggle of a conflict reopens it.
- The option keys `⌥⌘1`, `⌥⌘2` and `⌥⌘3` switch the toggles A, Base and B on or off without the other toggles.
- A toggle whose lines the block takes only in part is filled only in a band under its letter. Its help tag and VoiceOver say how many, such as 2 of 5 lines. Clicking it takes all its lines; see [Taking some lines of a side](#taking-some-lines-of-a-side).

Open conflicts show their preview of A and B until you decide. You cannot type in a conflict's preview.

## Comparing files

Seamerge compares two files with `git difftool`, from Git-Tower, or from the welcome window in the app.

- **File ▸ Compare Files…** (`⌘O`) shows the sheet Compare Files; see [The welcome window](#the-welcome-window).
- **File ▸ Compare Folders…** compares two folders in one window; see [Comparing folders in the app](#comparing-folders-in-the-app).
- Under **Compare** you choose how the files are compared:
  - **Exact** compares every byte.
  - **Ignore Line Endings** treats LF, CRLF and CR as the same.
  - **Ignore Whitespace Changes** ignores differences in the amount of whitespace.
  - **Ignore All Whitespace** ignores all differences in whitespace.
- **Swap Sides** exchanges the left and the right file.
- **Next File** (`⇧⌘]`) and **Previous File** (`⇧⌘[`) move through the files of a collection. After the last change of a file, **Next Change** (`⌥⌘↓`) goes on to the next file, and before the first, **Previous Change** (`⌥⌘↑`) to the previous one.
- **Show Sidebar** (`⌃⌘S`) shows or hides the list of files.

### The welcome window

The welcome window appears when Seamerge starts without a task, and when you click its Dock icon while no window is open.

- **Compare Files…** (`⌘O`) shows a sheet with two fields, Left and Right, for two files or two folders. Two images open as images (see [Comparing images](#comparing-images)); an image and a file that is no image show their bytes (see [Comparing other files](#comparing-other-files)).
- **Compare Folders…** shows the same sheet and asks for the left folder first.
- **Merge Files…** shows a sheet with three fields, A, Base and B. Images are merged only from `git mergetool`, which names the file to save the chosen image to; three images chosen here say so, and two of them can be compared instead.
- Drop a file on a field, or click **Choose…** in it. **Swap Sides** exchanges the outer fields. **Compare** or **Merge** opens the files in the roles shown.
- Two files or two folders dropped on the window open at once. Three files fill the sheet Merge Files. One file fills the left field of the sheet Compare Files; a file with conflict markers opens as a merge instead (see [A file with conflict markers](#a-file-with-conflict-markers)).
- The list shows the recent comparisons under **Today** and **Earlier**, each with its kind, its folder, and the time or the day. A double click or Return opens one. A comparison whose files are gone is left out.
- The line at the bottom says whether Git uses Seamerge, with **Set Up Git Integration…** when it does not.

If the files cannot be opened, the sheet says why and keeps them.

### Several files in one window

![Several files in one window, with the sidebar](Images/hero-collection-light.png)

When Git or Git-Tower compares several files in one run, Seamerge puts them into one window, and the sidebar lists the files, grouped by folder. The files of the top folder come first, then one group for each folder. Folders follow the order of Git, where each folder stands at its first file. Each file shows the icon of its kind and, at the end of the row, the letter that Git uses for its state: M for modified, A for added, D for deleted, R for renamed, = for identical and ? for a file that cannot be read. The help tag and VoiceOver say the state in words, and for a renamed file the path it had. A file with copied changes that are not saved has a dot before the letter. The window receives the files as Git hands them over, and the sidebar says when it is still receiving. Seamerge collects the files only when Git numbers them, which `git difftool` and Git-Tower do. Otherwise each file opens its own window. The window opens at once; a large file shows "Comparing…" until its lines are ready, and you can choose another file in the meantime.

A renamed file stands once, under its new path, with R. The window compares the file at its old path with the file at its new one, and the headers name both paths; a file that moved without a change says "Renamed without changes". Seamerge shows a rename where it is certain: in a directory diff, Git says which files moved; and where `git difftool --cached` hands over a file renamed in the index as its file in the working tree, as it does while that file matches the index, the working copy names the new path, as long as no file is left at the old path; a copy is not a rename. Otherwise, as for `git difftool` with two commits, Git hands over the file under the path it had, and Seamerge shows it there as modified.

### Directory diff

`git difftool --dir-diff` compares two folders in one window. Seamerge pairs the files of the two folders by their path. A file only on one side is added or deleted. Links to files of the working tree are followed, so that the working copy is shown. Other links are compared by their target. Seamerge asks Git which deleted files moved to which added files, as `git diff` finds renames, and shows each as one renamed file; it runs no filter or other program that a configuration names for this. If Git gives no answer, they stay deleted and added. With more than 1,000 deleted or added files, or where the files would have to be copied in full, as from another disk, beyond 64 MiB, only files that kept their bytes show as renamed. The same holds for a file that is added while the window is open, and for one with hard links. If no file differs, no window opens. If one of the folders, or a file that only one of them has, cannot be read, the command says so and exits with 2.

In Git-Tower, turn on **Perform directory diff** to compare folders.

### Comparing folders in the app

**File ▸ Compare Folders…** compares two folders in one window, without Git or Git-Tower. Choose **Compare Folders…** in the welcome window or in the File menu, or drop two folders on the welcome window. The list shows the files that are added, deleted, modified, renamed, identical, or cannot be read. A deleted file and an added file with the same bytes are one renamed file, as long as no other added or deleted file has these bytes; a file that moved and changed stays deleted and added. A file that cannot be read stays in the list with the reason. The progress of the comparison is shown above the filter. The window opens with the first file of the list once the folders are compared, or, where that takes longer than a second, with the first one found by then; you can choose another file in the meantime. **View ▸ Show Identical Files** adds the identical files to the list. Links are not followed; their targets are compared as text.

The list groups the files by folder, as in a window of several files. **Filter Files** (`⇧⌘F`) narrows the list. Type in the field at the foot of the sidebar, and the list keeps the files whose name or folder contains the text, ignoring case and accents; a renamed file is found by its old path too. Escape clears the field. **Next File** and **Previous File** follow the filtered list.

### Ignored changes

**View ▸ Show Ignored Changes** marks the places where the two files differ only in what the comparison ignores, such as the amount of whitespace. Each place gets a pale fill, and the whitespace in it is drawn with symbols, even when invisible characters are hidden. The menu item is enabled only when there are such places, and it changes to **Hide Ignored Changes** while they are shown. The result pane does not mark them.

### Large files

Files of up to about 100,000 lines open in about a third of a second. Jumping between changes then takes a few milliseconds, and switching the line arrangement or the comparison mode, or copying a change, a fraction of a second. Files of around 500,000 lines, about 27 MB each, open in 0.8 to 1.4 seconds. Switching the comparison mode or the arrangement then takes up to about 1.1 seconds, copying up to 1.3 seconds, and Seamerge may use 1.0 to 1.5 GB of memory. Searching takes a fraction of a second in 100,000 lines and up to about 1.1 seconds in 500,000. Very long lines are the costlier case: from about 2,000 characters per line, scrolling and searching become noticeably slower.

Scrolling is smooth in practice in files of up to 100,000 lines. In a large merge, and in files with very long lines, it is not always smooth: in a merge of 50,000 lines with 40 conflicts, a few scroll steps in a hundred stutter, and in files with very long lines clearly more, though fewer in Single Column. On a display with 120 Hz, more steps come late than on one with 60 Hz. These times were measured on a Mac with an M2 Pro.

### Long lines

A line longer than 20,000 characters is shown cut off at a character boundary, followed by an ellipsis in the color of the preview. The line is shown whole as soon as the insertion point or a selection lies in it, so you can work in it. The text, copying and saving always use the whole line.

## Comparing images

Seamerge compares two images the way it compares text. A file is compared as an image when macOS reads its content as one, whatever its name. The formats are those that macOS reads, such as PNG, JPEG, HEIC, AVIF, WebP, GIF, TIFF, ICO and ICNS, so they depend on the version of macOS. PDF files are not compared as images.

The window shows the images in one of four views, which the toolbar offers in place of the arrangement of text and the View menu with **Side by Side** (`⌥⌘1`), **Highlight** (`⌥⌘2`), **Swipe** (`⌥⌘3`) and **Toggle** (`⌥⌘4`). The view holds for every image of the window. Two images open in the view chosen under **Open Comparisons In** on the page **Images** of Settings, Swipe unless you change it; a new or deleted image opens Side by Side, and a merge of images opens in Highlight if that is chosen there, else Side by Side. Choosing another view in a window changes only that window. Images of different sizes are shown at the same scale, so the difference in size stays visible, and they line up at their top left corners. **View ▸ Align Centers** lines them up at their centers instead, as for an icon drawn again at a new size, and **View ▸ Align Top-Left Corners** goes back; while images of different sizes show, the footer offers the same choice before the zoom. While **Synchronize Scrolling** (`⌥⌘Y`) is on, the zoom and the position of the images side by side are linked; in Swipe and Toggle they always are.

- **Side by Side** shows both images side by side.
- **Highlight** shows both images side by side, and on the newer one every changed pixel under magenta, as strong as the pixel changed: faint over a slight difference, such as one a compression leaves, strong over a real edit, and never so faint that a changed pixel disappears.
- **Swipe** shows both images in one place: A to the left of a vertical line and B to the right of it, at the same zoom and position. Drag the line to move it; it stays in the middle of the images until you do. Tab reaches the line after the images; with the line selected, the Left and Right arrow keys move it in steps of 5 %, and with the Option key in steps of 1 %. **View ▸ Move Divider Left** and **Move Divider Right** move it in steps of 5 % wherever the focus is. Scrolling, zooming and double-clicks on the line act on the images. VoiceOver reads the line as a slider, such as `Divider, 50 percent`.
- **Toggle** shows one image at a time in one place, the newer one first. Click A or B at the end of the header, or press Space while no text has the focus, or choose **View ▸ Show Other Side**, to show the other one at once, at the same zoom and position.

In every view, **View ▸ Spotlight Changes**, or the button with the light at the start of the footer, keeps the places that changed bright and dims the rest of the images a little, with a soft rounded edge around each place. Only the images are dimmed, not the empty space around them. In a merge, the base is dimmed the same way, with the places that A or B changed bright. It is on when a window opens, unless **Spotlight Changes** is off on the page **Images** of Settings; switched off, the images show exactly as they are, apart from the magenta of Highlight. **Spotlight Dimming** in Settings sets how strongly the rest is dimmed, 25 % unless you change it, and **Highlight Opacity** how strong the magenta of Highlight is, 60 % over a real edit; every open window follows at once. With **Increase Contrast** on, both are a little stronger. Images of different sizes are not compared pixel by pixel, so the footer then offers neither this button nor the tolerance, and the menu commands are unavailable. The current change, after a jump, also has a fine rim in the accent color of the system; with **Reduce motion** on, the rim appears without fading in.

A comparison of pixels starts at the tolerance set under **Tolerance** on the page **Images** of Settings, 3 % unless you change it, which leaves out the faint noise of an image saved again. At **Exact**, every pixel that differs at all counts, and a re-encoded JPEG usually differs everywhere and shows as one change over the whole image. In every view, the **Tolerance** slider in the footer leaves out small differences, from **Exact** up to 25 %, for that window only: a pixel then counts as changed only where one of its channels moves by more than that, measured on a scale close to the way sRGB stores colors, so that light and dark colors weigh alike. The count, the bright places, the magenta of Highlight and the jumps follow the slider as it moves, without comparing the images again, and the tolerance holds for every image of the window. **Compare ▸ Exact Pixels**, **Increase Tolerance** and **Decrease Tolerance** set it without the mouse, in steps of 1 %.

- **Zoom.** Pinch on the trackpad, or use **Zoom In** (`⌘+`), **Zoom Out** (`⌘-`), **Actual Size** (`⌘0`), where one image pixel covers one screen pixel, and **Zoom to Fit** (`⌘9`). An image opens fitted, in the middle of its pane, and a small image is enlarged up to eight times. A fitted image stays fitted when the window grows, until you zoom yourself. From 100 % the pixels are sharp; below that they are smoothed. The footer shows how large the images show, with buttons to zoom out, zoom in and fit them. A double-click on an image fits the images, and a second double-click goes back to the zoom before; Escape fits them while they are zoomed.
- **Navigator.** When an image is zoomed beyond its pane, a small picture of the whole image appears in the top right corner. A frame shows the part in view, and magenta dots mark the changes, the current one with a ring. Click in it to show that place, or drag the frame. It fades out after a moment and comes back when you scroll, zoom or move the pointer over the image; with **Show scroll bars: Always** in System Settings it stays. When the current change lies under it, it moves to the bottom right corner.
- **Transparency.** Where an image is transparent, a faint checkerboard shows behind it.
- **Changed pixels.** In Highlight, zoomed out, a single changed pixel still covers at least one screen pixel, and a change too small to see at the zoom gets a magenta dot instead, until zooming in shows it. In a merge of images, A and B each show what they changed in the base; a merge offers Side by Side and Highlight, and the toolbar shows only these two.
- **Changes.** Nearby changed pixels form a change. The toolbar counts the changes, as in `3 Changes`, and shows the current one, as in `Change 2 of 3`. **Next Change** (`⌥⌘↓`), **Previous Change** (`⌥⌘↑`), **First Change**, **Last Change** and the **Changes** rotor of VoiceOver move from one change to the next. A jump keeps the zoom and brings the change into view; only a change too small to see is zoomed in on, as far as it takes and at most to 800 %. The current change has a fine rim in the accent color while **Spotlight Changes** is on. The jump glides for a quarter of a second, unless Reduce Motion is on. Scrolling or zooming by hand stops the glide.
- **Subtitle.** The subtitle under the title says what the comparison found. `3 changes`: the places where the pixels differ. `No visible changes`: the pixels are the same, and the files differ only in other bytes, such as metadata or compression. `No changes above 3 % tolerance`: pixels differ, but none by more than the tolerance; the toolbar says `No Changes Above 3 %`, and **Compare ▸ Exact Pixels** shows them. `Size changed`: the sizes differ; no pixels are highlighted, the footer leaves out the spotlight and the tolerance, Highlight is not available, and a window in Highlight shows Swipe; the header of each side names its size. `Too large to compare pixels`: the images are shown, but not compared, with the same limits as `Size changed`. An animated image compares its first frame only, and `No visible changes in the first frame` says that only the later frames differ.
- **Header.** The header shows the size and the format, such as `1024 × 768 · PNG`. The ⓘ button lists the file size, the color profile, the bit depth and whether the image has alpha. For an animation, or a file with several images, it also says which one is shown.
- **SVG files.** An SVG file opens as text. **View ▸ Show As ▸ Image** draws the SVG files of the window as images, and **View ▸ Show As ▸ Text** shows them as text again. The choice applies to all SVG files of the window. Image is available only when no changes are unsaved. SVG files are drawn and compared at twice the resolution.
- **Large images.** A very large image is shown at the size that the zoom needs. The window opens at once, the pixels follow, and the highlights of the changed pixels come last.
- **Not for images.** Copy to Right, Copy to Left, Find, Go to Line and editing do not apply to images. The footer's comparison mode, invisible characters, collapsing, line wrapping and syntax colors are off, and keep their state for the next text file. Swap Sides works on images. **View ▸ Show As ▸ Hex** shows the bytes of an image. Copy as Patch and Export as Patch are not available for images, as for other binary files.

An image beside a file that is not an image shows the bytes of both; see [Comparing other files](#comparing-other-files). A new or deleted image stands on its own side, and the other side is empty.

With VoiceOver, an image is read with its size and format, such as `640 by 480 pixels, PNG`. Each change is an element of its own, with its size and place, such as `Change 2 of 3, 40 by 12 pixels, top left`. With Reduce Motion on, a jump is a cut; changing the side is always a cut.

## Comparing other files

A file that is neither text nor an image, such as a database or a program, shows its bytes side by side. Each row begins with the offset of its first byte, counted from the start of the file in hexadecimal digits. Then come its bytes, two digits each, and at the end the characters that they stand for in ASCII, with a dot for every other byte. A row holds 16 bytes, or 8 where the panes are too narrow.

The window opens at the first change. **Next Change** (`⌥⌘↓`), **Previous Change** (`⌥⌘↑`), **First Change** and **Last Change** work as in text, and so do the arrow keys while a pane has the focus. The bytes that differ are bold on a stronger tint. Seamerge finds bytes that were inserted or removed: the other side shows a hatched gap, and after it equal bytes face each other again. The rows follow the file on the left, so that its offsets stay round; after an insertion, one row is shorter. Changes with fewer than 16 equal bytes between them count as one.

**Selecting and copying.** Click a byte to select it, or drag over several. A click with `⇧` and `⇧` with the arrow keys extend the selection, and **Select All** (`⌘A`) takes the whole file. Without a selection, `⇧` with an arrow key begins at the current change; a jump to another change and `Esc` end the selection. The other side shows the same place in gray. **Copy** (`⌘C`) copies what you selected: from the bytes `5F 00 5F`, from the characters their text, with a dot for what is no text. `←` and `→` move the selection between the two. Gaps are left out, and bytes behind a bar between the ends are copied too. **Edit ▸ Copy Offset** copies where the selection stands, such as `0xA84`, or `0xA84-0xA8F` for several bytes. Both are also in the context menu. Copy is not available for more than 1 MB.

**Going to an offset.** **Go ▸ Go to Offset…** (`⌘L`) takes an offset or a range such as `0xA84-0xA8F`, and selects these bytes. Numbers are hexadecimal, as beside the bytes, with or without `0x`: `3000` and `0x3000` are the same place. The offset counts in the file of the pane with the focus.

**How the bytes line up.** The menu in the footer and the Compare menu offer two ways. **Align Inserted Bytes**, the standard, finds bytes that were inserted or removed. **Compare by Offset** compares each byte with the one at the same offset, which suits files of a fixed structure, such as an image of a disk or a table of settings; after inserted bytes, all others then count as changed. The bytes of the change you are at stay where they are when you switch, and switching back leads to the same change. The choice holds for every such file in the window, until you close it.

Large files take a moment. The window opens at once, and the toolbar says how far the comparison is, such as `Comparing… 42 %`. You can choose another file or close the window in the meantime, which ends the comparison.

Long runs of equal bytes are collapsed behind a bar that says how many it hides. Click it to show them, or use **Show All Lines** (`⇧⌘L`) and **Collapse Unchanged Lines** (`⌥⇧⌘L`). In a window of several files, Seamerge keeps your place in each file.

The header of each side says how large the file is; ⓘ gives the size to the byte. A line above the bytes says when a comparison may show more changes than were made:

- `The changes cover almost the whole file`: at most a tenth of the smaller file lies between the changes. A compressed or encrypted file, such as a ZIP archive or an Office document, can look like this after even a small edit, since every byte after it may be new. So does a table with a small edit in every record, although most of its bytes are the same. Files of less than 256 bytes never say so. With Compare by Offset, the line does not appear, since inserted bytes alone have this effect there.
- `Too large to align. Compared by offset.`: one of the files is larger than 1 GB. Seamerge then compares by offset, whatever you chose, and Align Inserted Bytes is not available.

With more than a million changes, the subtitle says `Over 1,000,000 changes`, and changes close to each other count as one.

If another app writes to a file while the window shows it, Seamerge compares the files again once the file is at rest. The window keeps your place by the file that did not change, however many bytes came or went before it in the other one. If both files changed, the place is about as far into them as before. Until then, rows whose bytes it would have to read again stay empty, so that it never shows bytes that belong to no comparison. If a file changes each time Seamerge reads it, as a log or a busy database may, the window says `Another app keeps writing to the file` in place of the bytes, and compares it again by itself once the file has been at rest for a few seconds. If a file is gone, as while a build writes it anew, the window says that it can’t read it, and shows the bytes from the first change once the file is back. If the files have become text or images meanwhile, the window shows them as such.

With VoiceOver, each row in view is read with its offset, what changed in it, and its bytes, digit by digit, such as `Offset A B 0, 2 bytes added: 5 F, 0 0; unchanged: 5 E, 0 1`. Bars of collapsed bytes are buttons among the rows. The selection is read as it changes, such as `12 bytes selected, offset A B 0 to A B B`. A jump says the change and its first bytes, and the rotor **Changes** goes through all changes without moving the current one. The arrow keys go from change to change here even while VoiceOver runs.

The bytes are for reading only. Copy to Right, Copy to Left, Find, the comparison modes, the arrangements and Synchronize Scrolling do not apply to them; both sides always scroll together, and the find bar closes. A merge does not show bytes: it takes one of the files as a whole.

### Any file as hex

**View ▸ Show As ▸ Hex** shows the bytes of any file, also of text and of images; **Text** and **Image** lead back. The menu of the language in the footer offers the same choice. It holds for the file, as long as the window is open, and what a file cannot show as is dimmed.

This helps where two lines look the same but count as changed: in Hex, the window opens at the same change, and a plain space, `20`, stands beside a no-break space, `C2 A0`. Show As ▸ Text leads back to where the lines stood, or to the change that you went on to among the bytes. Changes that you copied and have not saved stay as they are; Hex shows the bytes that saving would write, and Undo, Redo and Save work there too. If another app turns the file into one that is no text, the window shows its bytes, after asking if you have copied changes in it, and the steps of Undo end there. In a merge, Show As is not available.

A file of text with a NUL byte in its first 8 KB counts as binary and shows its bytes. If it is text in UTF-8 otherwise, a line above them says so, such as `This file is UTF-8 text with 1 NUL byte.`, and **Show as Text** shows its lines.

## Comparing text from the clipboard

The sheet Compare Files takes text as well as files. Copy the text, then choose **Edit ▸ Paste** (`⌘V`) in the sheet:

- The text goes into the field that has the focus. If no field has the focus, it goes into the first empty field. If every field is full and none has the focus, Paste is unavailable.
- Files on the clipboard are taken as files, as a drop takes them. Formatted text is taken as plain text. Text that is already in a field does not change when the clipboard changes later.
- If the clipboard holds empty text, Paste still works, but Seamerge only gives the warning sound and adds nothing.
- A field with clipboard text shows **Clipboard**, the number of lines and the time, for example `12 lines · 14:32`. VoiceOver reads it as "Clipboard, 12 lines".
- Merge Files and Change Files take only files. Text is pasted in Compare Files only.
- In the welcome window, Paste puts the text on the left and opens the sheet with the focus on the right side.

The comparison window is named **Clipboard**. Two texts pasted in the same minute have the same name, and the header tells them apart as Earlier Version and Later Version. The text cannot be saved from its window: a change can be copied out of it into a file, but nothing can be copied into it, and Open in Editor is not available. The window does not appear in **Open Recent**.

The copy of the text is removed when its window closes. If Seamerge quit while such a window was open, the copy is removed the next time Seamerge starts.

## Copying changes between the sides

In a comparison, a changed block can be copied from one file to the other. In a merge, the decision bar chooses the text of each block instead, and nothing is copied between the sides.

- **Copy to Right** (`⌥⌘→`) takes the text of the left file at the current change into the right file. **Copy to Left** (`⌥⌘←`) does the reverse.
- **Copy All Changes to Right** and **Copy All Changes to Left** copy every change of the comparison in one step. They are in the Compare menu and have no shortcut.

The seam between two panes shows a button for each change that can be copied toward a file that may be written: an arrow toward that file, or a bin where the source has no lines and the copy removes the lines of the file. The button names its change, for example "Copy Change 3 to Right". Copy to Right and Copy to Left are also in the context menu of a pane, and in a pane above the result the arrow keys `→` and `←` copy the current change. In Single Column there are no buttons, but the commands work.

**Which file can change.** A comparison that Git or Git-Tower starts writes only the side that is the working copy, if it has one. The other sides are copies of a commit or of the index, which the next run replaces, so Seamerge does not copy into them. In a comparison of two files that you chose, each file may be written if it is an ordinary file, you may write it, and its volume is not read-only. Symbolic links are followed. In a comparison of two folders, a file must lie inside its folder. A file that cannot be written has no button, and its commands are not offered.

**What is copied.** The lines of the change in the target are replaced by the lines of the source, as its file holds them. That includes text the comparison ignores, such as whitespace or text that an ignore rule matches. The other bytes of the target stay as they are, and so do its encoding and byte order mark.

**Line endings.** In Exact mode, copied lines keep the line endings of the source, so the change is gone after the copy. In the other modes, each copied line break takes the line ending that the target uses most, unless the target has no line break. Exact mode reads a file whose line breaks are all CR as if they were LF. Lines copied from such a file take LF where the target keeps LF, and lines copied into such a file take CR where the target keeps CR.

**Characters the target cannot hold.** If the encoding of the target cannot represent a character of the copied text, the target takes the copy in UTF-8 without a byte order mark, and Save offers UTF-8 first.

**Undo.** `⌘Z` undoes a copy and names it, for example "Undo Copy to Right". It brings back the text, the current change and the collapsed runs of the window. Copy All Changes is one step.

**Saving.** A file with copied changes counts as edited until it is saved. The window header says "Edited", the file's row in the list ends with a dot, and the close button shows a dot. Undoing back past the saved state makes the file edited again. Save (`⌘S`) writes every changed file of the window, and Save and Close (`⌘↩`) writes them and closes the window. Seamerge writes the new content beside the file and then takes its place, so a failure leaves the old file as it was. Permissions stay. A symbolic link is followed, and the file it points to is written. Replacing a file breaks its hard links and makes the saving user its owner.

**Closing with changes.** Closing the window, choosing **Change Files…** or quitting with changes that are not saved asks first: Save, Don’t Save or Cancel. Quitting asks for each window that has changes.

**Changes by another program.** If another program changes a file that has copied changes, Seamerge asks first: **Keep My Version** keeps the copies, and **Reload** takes the file from disk, which is one undo step. Seamerge asks in the same way before it writes a file that another program has changed since the copy.

**What Git is told.** Git reads the outcome of each window. Closing the window after saving, or after Don’t Save, reports success, and Git goes on with the next file. **Skip Remaining Files** (`⌘.`) and quitting report failure, and Git compares no further files of the run.

## Resolving a conflict

![A conflict after a choice](Images/pill-after-choosing-light.png)

1. **Jump to the next open conflict** with `⌥⌘↓`, or to the previous one with `⌥⌘↑`. In a pane above the result, `N` and `⇧N` do the same. The toolbar counts the open conflicts.
2. **Read A and B** in their panes. The base shows what both sides changed from.
3. **Choose a source in the pill.** Use A (`⌘1`), Use Base (`⌘2`), Use B (`⌘3`) or Use None (`⌘6`). The block is resolved.
4. **Take both sides** with Use A Then B (`⌘4`) or Use B Then A (`⌘5`). The text comes in the order given. Click the pill's toggles to add or remove a source later.
5. **Take only some lines of a side.** Select them in the pane of A, Base or B and choose **Use Selected Lines** (`⌘7`); see [Taking some lines of a side](#taking-some-lines-of-a-side).
6. **Type by hand.** Press Return in a pane above the result, or choose **Resolve Manually** in the Merge menu. The block's preview becomes text you can edit in the result, and the block is now edited. A later choice from the pill, such as Use B, replaces what you typed with that source's text, so take care before you choose. Switching off the last toggle reopens the conflict.
7. **Resolve many at once.** The Merge menu has **Resolve All Open Conflicts with A** and **Resolve All Open Conflicts with B**. They resolve every open conflict with that side and leave edited blocks alone. Use **Reopen All Conflicts** to turn resolved conflicts back into open ones.
8. **Undo a mistake** with `⌘Z`, and redo with `⇧⌘Z`. Undo names the step, such as Use A. If the change is out of view, the result scrolls to it; if some of it is in view, nothing moves. The change that Undo or Redo affects is the current one again, so after a wrong Use A you press `⌘Z` and then the right choice. A step that affected several changes, such as Resolve All Open Conflicts with A, leaves the current change as it is. **Reset This Change** (`⌥⌘⌫`) and **Reset All Decisions** (`⌥⇧⌘⌫`) bring blocks back to how the merge loaded them. Reset All Decisions asks first if hand-typed text would be lost.
9. **Finish with Done.** The toolbar's **Done** button, and **Save and Close** (`⌘↩`) in the File menu, save the result and close the window. Git then takes the file as resolved and continues. **Save** (`⌘S`) saves and keeps the window open.
10. **Close without saving** with **Leave Unresolved** (`⌘.`). The window reports the merge as not done, and Git keeps the file as a conflict. `git mergetool` then reports the file as unresolved.

## Taking some lines of a side

A conflict often needs a few lines of each side, such as one new import from A and two from B. **Use Selected Lines** (`⌘7`) in the Merge menu takes the lines selected in the pane of A, Base or B into their block, without typing.

**With the mouse.** Select the lines in the pane of a side, then choose **Use Selected Lines**, or right-click the selection and choose it at the top of the menu. Each line the selection touches counts whole, in every changed block it reaches.

**From the keyboard.** Move the focus into the pane of a side, such as with `Tab`, and press `⇧↓`: it selects the first line of the current change, and each further `⇧↓` one more line, never past the change; `⇧↑` takes a line back off. Started with `⇧↑`, the selection grows upward from the last line of the change, and a selection you made within the change grows or shrinks at its end, in whole lines. Then press `7`. Moving on to another change lets go of lines selected with the keys. While VoiceOver runs, Shift and the arrow keys select in the text as in any text.

**Which lines.** The command takes the lines selected in the pane with the focus or, while the focus is outside the panes, in the pane of a side that had it last; with the focus in the result, also in its decision column, it takes none. The numbers of those lines stand on a small capsule in the gutter of that pane; a selection in another pane has none, since the command passes over it.

**The rules.**

- The lines of a side keep their order, and sides follow each other in the order you first took them; a line you take later goes to its place among the lines of its side.
- The block counts as chosen, not edited, and each line takes the color of its side. In the pill, the toggle of a side taken in part is filled only in a band under its letter.
- The selection stays where it is, so that you can take lines of the other side next.
- Once every selected line is taken, the command is called **Remove Selected Lines** and takes them out again; taking out the last lines of a conflict opens it again.
- In a block you typed in, both replace what you typed, in one step that Undo takes back. A toggle takes all lines of its side, and Use A to Use None replace any lines taken.

## A file with conflict markers

When Git cannot merge a file, it writes both versions into the file between conflict markers. Seamerge opens such a file as a merge of the versions between the markers, also without `git mergetool`: after a merge, rebase, cherry-pick or `git stash pop` in Terminal, from a Git program that has no merge tool, or for a file that someone else sent you.

**Opening the file.**

- Choose **File ▸ Resolve Conflicts in File…** and choose the file.
- Drop the file on the welcome window or on the Seamerge icon in the Dock, choose **Open With ▸ Seamerge** in Finder or in your Git program, or choose **Compare with Seamerge** with this one file selected. If the file holds a whole conflict, the merge opens at once; any other file goes into the sheet Compare Files, as before. Two files stay a comparison, even if both hold conflict markers, and so does a file you add to a sheet that is already open.
- In Terminal, run `seamerge resolve <file>`. The command waits until the window is closed; see [The seamerge command](#the-seamerge-command).

**The sides.** A, on the left, holds the lines after `=======`: the incoming version, which Git calls theirs. B, on the right, holds the lines after `<<<<<<<`: your own version. In a rebase it is the other way round: A is your commit, and B the branch you rebase onto. The text outside the conflicts is the same in both. The headers name the sides by the names after the markers, together with what the repository says, such as the branch and the commit being rebased. If the developer tools that bring `git` are not installed, or the repository does not answer within two seconds, the names after the markers alone name the sides. Seamerge only reads the repository: it runs none of the filters, external diff or text conversion programs, file system monitor or pager that the repository's configuration names, and it fetches nothing, not even objects that a partial clone lacks.

By default, Git writes no base into the markers. Then the window merges two sides without a base, every conflict is a block, and nothing is resolved for you, since without the base no one can tell which side changed. With `git config --global merge.conflictStyle zdiff3`, Git writes the base as well (after `|||||||`), and Seamerge shows it as in any merge.

**Saving.** **Save** and **Done** write the result into the same file. Conflicts that are still open stay in the file as conflict markers, with a base if the file had one, so that the file opens with the same conflicts the next time. Seamerge does not stage the file; run `git add` yourself, or mark it resolved in your Git program. `seamerge resolve` ends with 0 also when you save with open conflicts, with **Save with Markers** in the sheet that asks first, as `seamerge merge` does, so `seamerge resolve <file> && git add <file>` stages a file that still holds conflict markers; look at the count of open conflicts before you stage it. **Leave Unresolved** (`⌘.`) closes the window and leaves the file as it is; your work in the window is kept (see [Picking up an unfinished merge](#picking-up-an-unfinished-merge)).

If the resolved text holds lines that look like conflict markers, such as an example in a text about Git, those lines would count as markers the next time the file opens. The sheet before saving with open conflicts then says so, before anything is written.

If a line of an open conflict is itself a conflict marker, such as `=======` under a heading, Seamerge writes the markers around that conflict one character longer, so that the file reads back as the same versions. `git diff --check` finds only markers of seven characters and does not report these; search the file for `<<<<<<<<` before you stage it.

**Later.** A file that you open in the app joins the recent comparisons in the welcome window and in **File ▸ Open Recent**, so that a file with many conflicts can be resolved over several days. A file that `seamerge resolve` opens does not, as nothing that the `seamerge` command opens does; run the command again to go on. If the file has no conflict markers any more, or its markers are broken, a sheet says so and, for broken markers, names the line.

If another app changes the file while the window is open, Seamerge asks whether to reload it; reloading reads the markers anew and keeps your decisions where the blocks are the same. If decisions would be lost, the question says how many. If only parts of the markers are left, such as a single `>>>>>>>`, or if every line was indented with them, Seamerge names the line of the first and keeps your version; saving replaces the file. If the file has no markers any more, because it was resolved elsewhere or changed after you saved it, reloading takes the lines that differ into the result. **Edit ▸ Undo** brings your own work back. Either way, the result takes over the line endings and the encoding of the file.

## Moved blocks

When a block of lines moved from one place to another, Seamerge marks both places, instead of showing a removal in one place and an insertion in the other as two unrelated changes.

- A move counts only for a run of lines that occurs once on each side and has at least twenty letters and digits. A closing bracket or an empty line is never a move.
- Equality follows the comparison mode you chose. A function that moved and was re-indented is a move in **Ignore Whitespace Changes**, but not in **Exact**.
- If a moved block also changed, the unchanged part is the move, and the changed lines stay removed and added.
- In a merge, a block counts as moved only when a side moved it as a whole. Blocks in a merge are never split.

At each end, a small arrow in the color of its side stands at the edge of the pane: `↓` when the other end lies further down, `↑` when it lies further up. The tooltip and VoiceOver say where the other end is, for example "Moved to line 120" or "Moved here from line 40". A click on the arrow, or **Go ▸ Go to Other End of Move**, makes the other end the current block and scrolls it into view. The command is enabled only on an end of a move. In a merge, the arrows stand only in the pane of the side that moved the block. With connected sides, each end has its own band; no band runs between the two ends. Each end counts as a change of its own. **Swap Sides** swaps the panes, and each arrow keeps pointing to where its other end now lies.

## Collapsing unchanged lines

![A run of unchanged lines, collapsed](Images/collapsed-light.png)

Long runs of unchanged lines fold into a bar. Click the bar to expand the run, and collapse it again from the gutter.

**Collapse Unchanged Lines** folds all of them at once, and **Show All Lines** opens them all.

In a merge, a bar never hides lines of the result that you have worked on. When you type beside a bar, paste, or replace text behind it, the run opens in every pane, and the line you type in stays where it is. If the text you selected takes in bars, as after `⌘A`, the first key only opens their runs, so that you see what you are about to change; press it again to change the text. If **Reload** takes lines of a changed file into the result, the runs that contain such a line open as a whole; the others stay folded. If you opened the file for its conflict markers and it still has some, it is merged anew instead, and its unchanged lines fold as in a new window. Undo leaves the runs open; **Collapse Unchanged Lines** folds them again.

## Line arrangements

![Connected sides in a merge](Images/connected-light.png)

The toolbar has a segment with three arrangements: **Aligned Lines**, **Connected Sides** and **Single Column**. In a merge, the segment offers the first two. The View menu has the same three, with a checkmark on the one in use. While a window shows images, the segment offers the four views of images in their place (see [Comparing images](#comparing-images)).

- **Aligned Lines** (`⌥⌘A`) is the default. The panes line up row by row, so a line sits at the same height in every pane, and the gaps fill with empty rows.
- **Connected Sides** (`⌥⇧⌘A`) shows each pane as continuous text with its own line numbers. The seam between two panes carries a band for each changed block. A band fades from the tint of one side to the tint of the other and ends where the block begins and ends in each pane. A block without lines in one pane is marked there by a hairline. When you scroll one pane, the others follow along the same blocks, so the block at the reading line stays at the same height in every pane.
- **Single Column** (`⌥⌘U`) shows both files of a comparison in one column. An unchanged line appears once. A changed block shows the lines of the left file first, then the lines of the right file. The column has one header that names both files, and each file's information button shows its path. Synchronize Scrolling is off in the column, and Go to Line goes to a line number of the right file. Single Column is not offered for a merge.

Changing the arrangement changes only the display: it keeps the current block, the insertion point, the selection and the expanded runs, and it is not an undo step. Under **New Windows** in Settings you choose the arrangement that a new comparison starts with; a new merge starts with Aligned Lines or Connected Sides.

## The footer

The footer at the bottom of the window holds the comparison and view options, and the syntax language of the current file. Hide or show it with **Hide Footer** or **Show Footer** (`⌘/`). The arrangement of the lines is chosen in the toolbar segment, described under [Line arrangements](#line-arrangements); the footer has no switch for it. Beside bytes, the menu of the comparison modes chooses how the bytes line up; see [Comparing other files](#comparing-other-files). The menu of the language also chooses what the file shows as, Text, Image or Hex; see [Any file as hex](#any-file-as-hex). Beside images and bytes, that choice is all it holds.

The syntax language decides the colors of comments, strings, numbers and keywords. Seamerge recognizes it by the extension or the name of the file, such as `Dockerfile` or `Makefile`, and for a script without an extension by the program that its first line names after `#!`. It knows C, C#, C++, CSS, Dart, Dockerfile, Go, GraphQL, Groovy (also Gradle), HCL (Terraform), HTML, INI, Java, Java Properties, JavaScript, JSON, Kotlin, Lua, Makefile, Markdown, Objective-C, Perl, PHP, PowerShell, Protocol Buffers, Python, Ruby, Rust, Scala, SCSS, Shell, SQL, Swift, TOML, TypeScript, XML and YAML; other files stay in one color. Choose another language, or Plain Text, from the language menu in the footer or from **View ▸ Syntax**. **View ▸ Highlight Syntax** turns the colors off and on.

After the switches, the footer shows **N Lines Hidden**: the number of lines that the folded runs of unchanged lines hide. Its tooltip says how to show them, with **View ▸ Show All Lines**. When the footer is too narrow for the number, it disappears before the mode menu is shortened. The lines between the hunks of a patch are not counted; see [Opening a patch](#opening-a-patch).

## Finding and replacing

**Find…** (`⌘F`) opens a bar above the footer that searches all panes of the window: the panes of a comparison, or A, the base, B and the result of a merge. The matches are marked as stripes in the overview bars, and VoiceOver announces the count, for example "12 matches in 3 panes", or "No matches".

- **Find Next** (`⌘G`) and **Find Previous** (`⇧⌘G`) move from match to match. In a merge they go block by block through A, the base, B and then the result, and skip a base that is hidden. In a comparison they go through the left file and then the right one. A jump makes the block of the match the current block and expands a collapsed run that holds it.
- **Use Selection for Find** (`⌘E`) searches for the selected text.
- **Find and Replace…** (`⌥⌘F`) is available in a merge. It opens the bar with a field for the replacement, and the bar replaces in the result only; A, the base and B are never changed. The checkbox **Replace** on the bar switches between replacing in the result and searching all panes. In a comparison, the command is not available.
- **Replace All** in the Edit menu, under Find, replaces every match in the result as one undo step. It has no shortcut. It is available while the bar searches the result and the last search found matches.

The magnifying glass in the search field opens the options of the search: **Ignore Case**, and whether a match **Contains** the search text, **Starts With** it at the start of a word, or is a **Full Word**. After the last match, Find Next starts again at the first, unless the window shows several files.

In a window of several files, Find Next goes on from the last match of a file to the first match of the next file in the list that holds the search text, and Find Previous from the first match to the last match of the previous one; Return and Shift-Return in the search field do the same. The find bar stays open, the list selects the file, the subtitle says which file of how many it is, and VoiceOver says the file and its number of matches, for example "OrderService.swift, 3 matches". Only the files that the list shows are searched, so the filter limits the search; identical files, files that cannot be read and images are passed over. After the last file the search goes on with the first, and where no other file holds the text, Find Next goes round in the file in view. A search through many files says below the list how far it is, for example "Searching 120 of 5,000 Files…", and Escape stops it; so do closing the find bar, changing the search text or the filter, going to another change or file, clicking into a pane, switching how the panes show the file or how it is compared, and a sheet that opens on the window. Pressing Find Next again while it searches does not start it anew. The arrows on the find bar go through the file in view only.

When you change the text of a pane, the marks of the search go away until the search text changes or you press `⌘F` again.

## Ignore rules

A comparison can leave out text that a rule matches. Where two files differ only in such text, the window does not show a difference there. **View ▸ Show Ignored Changes** marks those places, as described under [Ignored changes](#ignored-changes).

The rules are kept in **Seamerge ▸ Settings…**, on the page **Ignored Text**:

- Three rules come with the app: **Timestamps** (dates and times of day), **UUIDs** and **Memory Addresses** (such as `0x7ff8…`). Each one has a checkbox to switch it on or off.
- Add your own rule with **+**, copy one with **Duplicate**, and remove one with **−**. A rule has a name and a pattern. The pattern is a regular expression. An invalid pattern is marked with a warning sign that gives the reason, and the rule has no effect until the pattern is valid. A new rule starts switched on. An empty pattern has no effect yet and shows no warning.
- **Try the selected rule:** a field below the table takes sample text. The text that the selected rule matches is marked there, also when the rule is switched off.
- A rule that takes more than one second on one file has no effect on that file.

**Compare ▸ Use Ignore Rules** applies the switched-on rules to the window. The command is valid only when a switched-on rule takes effect, and it is off in a merge, which compares all text. Its checkmark shows the state of the window. While it is on, changing the rules in Settings compares the window again and keeps the current block. Switching it on or off is one undo step. When the rules have passed over a difference, the subtitle of the window says **Ignore rules applied**.

## Export as patch

**File ▸ Export as Patch…** saves the changes of a comparison as a unified diff in a `.patch` file. **Edit ▸ Copy as Patch** copies the same text. In a window of several files, the patch holds every changed file in the order Git gives them, whatever the list shows or the filter hides. Swap Sides turns the patch around.

The patch records every byte of the files, whatever the comparison mode. A patch of a window that ignores whitespace still produces the new file exactly. The commands are valid only where the two files differ in their bytes.

To apply a patch, run `git apply change.patch` in the repository, or use `patch -p1 < change.patch`. The `patch` that comes with macOS understands the names that Git writes for ordinary paths. It does not understand a path that Git quotes, such as one with letters outside ASCII, a quotation mark or a control character: it then finds no file. `git apply` takes those paths too. A new file is written with mode 644, so an executable file loses its executable bit.

## Opening a patch

`seamerge patch` opens a unified diff in a window that shows its changes. The diff can be a file that `git diff`, `git format-patch` or `diff -u` wrote, or the output of such a command:

```
git diff HEAD~3 | seamerge
seamerge patch change.patch
seamerge patch --wait change.patch
```

Without a file, or with `-`, `seamerge patch` reads standard input. `seamerge` alone does the same when its standard input is a pipe or a file. Run without input in a terminal, it prints its usage and exits with 2.

Without `--wait`, the command returns as soon as the window shows the patch. With `--wait`, it returns when the window is closed. A patch of several files opens in one window with a sidebar, as a comparison of several files does. The line numbers come from the hunk headers, so they are the numbers of the files the patch was made from.

The window is read-only. Copy to Left, Copy to Right, Save, Change Files, Open in Editor, Export as Patch and Copy as Patch are not available.

The lines between two hunks are not in the patch. Each gap is one bar, **N Lines Not in the Patch**, which cannot be opened. The lines of a gap are not copied or searched.

The command refuses some input:

- A combined diff, which Git writes with `--cc` for a merge commit, is refused.
- A patch that is not a unified diff, or that cannot be read, such as one cut short, is refused.
- A patch of more than 128 MiB is refused.

Each refusal exits with 2 and opens nothing. A patch without changes opens nothing either; the command says `The patch has no changes.` and exits with 0. For a binary file, Git writes only that it differs, so Seamerge says that the patch holds no lines of it.

Exit status: 0 when the window shows the patch, or when it was closed with `--wait`; 1 when the connection to Seamerge was lost while `--wait` waited; 2 when the arguments are invalid, the file cannot be read, or the patch is refused; 3 when Seamerge cannot be opened or does not answer, or cannot open the window.

## Terminal and Finder

### The seamerge command

**Seamerge ▸ Install Command Line Tool…** puts a `seamerge` command into `/usr/local/bin`. The sheet names the change and shows the commands with **Show Command**; the change needs an administrator password. If the folder `/usr/local/bin` does not exist, the commands begin with `sudo mkdir -p /usr/local/bin`. **Remove Command Line Tool…** removes the command again. A link that Homebrew made is recognized; when there is a link of Seamerge and one of Homebrew, the link of Seamerge is used. A file of someone else at that place is never replaced or removed.

Examples: `seamerge old.txt new.txt` compares two files; `seamerge <old folder> <new folder>` compares two folders in the folder window. With two folders, `--label-left` and `--label-right` name the sides in place of the folder names, in the headers of each file that is on both sides; an added or deleted file is named as before. The title keeps the folder names. A single file names no comparison and ends with status 2; if the file holds conflict markers, such as `seamerge Login.swift` after Git stopped with a conflict, the line on standard error names `seamerge resolve` for it.

The command takes the forms and options below. The text is the output of `seamerge --help`:

    Usage:
      seamerge merge [--base <file>] --local <file> --remote <file> --output <file>
                     [--label-base <name>] [--label-local <name>]
                     [--label-remote <name>] [--from-git]
      seamerge resolve [--] <file>
      seamerge diff [--path <path>] [--label-left <name>] [--label-right <name>]
                    [--collect] [--] <old> <new>
      seamerge [--] <old> <new>
      seamerge patch [--wait] [<file> | -]
      <command> | seamerge
      seamerge --version | --help

    Opens a merge or a comparison in Seamerge and waits until its window is closed.
    With resolve, a file with conflict markers, as Git leaves it, opens as a merge
    of the sides between the markers, and the result is saved into the same file.
    A collected comparison of several files only waits until Seamerge has them.
    A patch, a unified diff such as git diff writes, opens in a window that shows
    its changes; without a file or with -, it is read from standard input.

    Merge options:
      --base <file>          Common ancestor, if there is one
      --local <file>         Version Git calls LOCAL, shown on the right
      --remote <file>        Version Git calls REMOTE, shown on the left
      --output <file>        File the result is saved to
      --label-base <name>    Name shown above the base
      --label-local <name>   Name shown above LOCAL
      --label-remote <name>  Name shown above REMOTE
      --from-git             Git runs the command and waits for it

    Diff options:
      --path <path>          Path shown for both files
      --label-left <name>    Name shown above the old file or folder
      --label-right <name>   Name shown above the new file or folder
      --collect              Show the files of one Git run in one window, and end
                             as soon as Seamerge has them

    <old> and <new> may be the two folders of git difftool --dir-diff.
    If <old> is named like a command, put -- before it: seamerge -- merge other

    Patch options:
      --wait                 Wait until the window is closed, rather than ending
                             as soon as it shows

    Exit status:
      0  The merge was saved, the comparison or the patch was closed, Seamerge
         took over the files of a collected comparison, or it shows the patch;
         for resolve, also when the file has no conflict markers.
      1  The merge was not saved, or the connection to Seamerge was lost.
      2  The arguments are invalid, a file cannot be read, the patch is not
         a unified diff, or the conflict markers of the file are broken.
      3  Seamerge cannot be opened or does not answer, or cannot open the window
         of a patch.

**Another copy of Seamerge.** The command hands its files to the Seamerge that runs. If that is not the app the command belongs to, such as an earlier version that is still open or a copy in another folder, the command says so in one line on standard error, and the window opens there all the same. The line names the version, build and folder of the command's own Seamerge, and those of the running one where it tells them; Seamerge 1.1.0 and earlier do not, and the line then says that the running Seamerge does not tell its version. Quit the running Seamerge to use the one of the command.

**Compatibility.** Within version 1.x, the command, its exit codes, the output of `--version`, its place in the app (`Seamerge.app/Contents/Helpers/seamerge`), the lines that Seamerge writes into the Git configuration and its entry in Git-Tower stay as they are. New subcommands, options and settings may be added. An option that is not known keeps exiting with status 2. Settings survive an update of Seamerge.

### Compare with Seamerge in Finder

Select files or folders in Finder and choose **Compare with Seamerge** from the Services menu:

- One file opens in the sheet Compare Files, on the left; a file with conflict markers opens as a merge.
- Two files open at once in a comparison, with the older file on the left.
- Two folders open in the folder comparison.
- Three files fill the sheet Merge Files.
- Any other selection, such as four files or files mixed with folders, is not compared, and the sheet Compare Files says why.

The service is available once Seamerge is in the Applications folder or in `~/Applications` and has been started; Seamerge registers it at each start. If **Compare with Seamerge** is missing from the menu, turn it on in **System Settings ▸ Keyboard ▸ Keyboard Shortcuts… ▸ Services ▸ Files and Folders**.

### Dock

Files and folders dropped on the Seamerge icon in the Dock fill the sheet Compare Files, or Merge Files for three files. Nothing is compared until you choose the comparison, except a single file with conflict markers, which opens as a merge, and **Open With ▸ Seamerge** does the same. Seamerge accepts files and folders in the Dock but is never the default app for them.

## Other Git programs

Fork and Sourcetree can use Seamerge as their diff and merge tool. The entries below were checked with Fork 2.72.0, Sourcetree 4.2.21 and Seamerge 0.9.0, on macOS 27.2. The paths point into the app bundle.

### Fork

In **Settings ▸ Integration**, choose **Custom Tool…** (or **Edit…** once it is set) for the merge tool, and for the external diff tool:

```
Merge Tool
File Path:  /Applications/Seamerge.app/Contents/Helpers/seamerge
Arguments:  merge --base $BASE --local $LOCAL --remote $REMOTE --output $MERGED

External Diff Tool
File Path:  /Applications/Seamerge.app/Contents/Helpers/seamerge
Arguments:  diff $REMOTE $LOCAL
```

- Enter the arguments without quotation marks. Fork splits the line at the spaces and starts the command without a shell, so quotation marks reach Seamerge as part of the paths, and the command fails with exit 2. Without them, each path is one argument, also a path with spaces.
- Fork suggests `$LOCAL $REMOTE`. In Fork, `$LOCAL` is the new side, the working copy or the commit, and `$REMOTE` the old one, the index or the parent. With `$REMOTE $LOCAL`, the old file is on the left and the new one on the right, as in Git.
- Fork starts the command itself and does not wait for Git, so the arguments have no `--from-git`.
- A merge saved without conflict markers exits with 0. Fork then says that the conflicts are resolved and leaves the file unstaged until you stage it.
- A merge saved with conflict markers is refused by Fork, which shows **Merge Conflict** again; the file stays unmerged.
- Leave Unresolved, or closing without saving, exits with 1. Fork shows no message, and the conflict stays.
- Fork shows no message when the command fails. If nothing opens, check the arguments.

### Sourcetree

In **Settings ▸ Diff**, choose **Custom…** for the visual diff tool and for the merge tool, and enter:

```
Visual Diff Tool:  Custom…
Diff Command:      /Applications/Seamerge.app/Contents/Helpers/seamerge
Arguments:         diff --path "$MERGED" -- "$LOCAL" "$REMOTE"

Merge Tool:        Custom…
Merge Command:     /Applications/Seamerge.app/Contents/Helpers/seamerge
Arguments:         merge --from-git --base "$BASE" --local "$LOCAL" --remote "$REMOTE" --output "$MERGED"
```

- Sourcetree runs these entries through the shell, so the quotation marks belong there.
- `--from-git` tells Seamerge that Git waits for it.
- When the settings window closes, Sourcetree writes the entries into the global Git configuration, `~/.gitconfig`, as `difftool.sourcetree.cmd` and `mergetool.sourcetree.cmd`, with `trustExitCode = true` for the merge. This happens while Sourcetree's switch **Allow Sourcetree to modify your global Mercurial and Git configuration files** is on, which is the default. Sourcetree also adds empty `user.name` and `user.email` entries and a `commit.template` setting.
- Git trusts the exit code of the merge tool. A merge saved with conflict markers is therefore marked as resolved and staged with the markers in the file. Save the result without markers.
- Leave Unresolved, or closing without saving, exits with 1. The file keeps its conflict, and Sourcetree shows no dialog.
- Git keeps a backup beside the file, `<name>.orig`, as it does for other merge tools.

## Other version control systems

Seamerge can also be the merge tool and the diff tool of other systems. The entries below were checked with the versions named in them and the configuration shown.

The command for a merge exits with 0 when the merge was saved, with 1 when it was not saved or the connection to Seamerge was lost, with 2 when the arguments are invalid or a file cannot be read, and with 3 when Seamerge cannot be opened or does not answer. Each system reads that status in its own way, as the entries below describe.

Scripts are small files that a system runs instead of the command. Copy each one to the place named, make it executable with `chmod +x`, and change the path to Seamerge in it if you move the app.

### Mercurial

Checked with Mercurial 7.2.4 from PyPI. Add this to the Mercurial configuration:

```
[ui]
merge = seamerge
[merge-tools]
seamerge.executable = /Applications/Seamerge.app/Contents/Helpers/seamerge
seamerge.args = merge --base $base --local $local --remote $other --output $output --label-base $labelbase --label-local $labellocal --label-remote $labelother
seamerge.gui = True
seamerge.check = conflicts
seamerge.diffargs = diff --label-left $plabel1 --label-right $clabel $parent $child
[extensions]
extdiff =
[extdiff]
seamerge =
```

- Without `[extensions]` and `extdiff`, the command `hg seamerge` does not exist.
- Mercurial writes the names of the sides as `working copy`, `merge rev` and `common ancestor`. For the detailed names, set `seamerge.mergemarkers = detailed` under `[merge-tools]`.
- After a save, the file is resolved (`R`). After Leave Unresolved, or closing without saving, Mercurial reports `merging … failed!`, the file stays unresolved (`U`) and keeps your own version, and a `.orig` file lies beside it.
- After a save with conflict markers, the file stays unresolved, because `check = conflicts` finds the markers, and `hg merge` ends with 1. Continue with `hg resolve <file>`, which opens the file again, or with `hg resolve -m`.
- `hg seamerge` with one file shows two files, named `<file>@1` and `<file>`. With several files it shows two folders: the headers show the names Mercurial gives the two sides, and the title shows the folder names. Mercurial waits, and ends with 1 when there are differences, whatever status the helper returns.
- The title of the window is the name of the file in the working directory.

### Jujutsu

Checked with Jujutsu 0.47.1 from its GitHub release. Add this to the Jujutsu configuration:

```toml
[ui]
merge-editor = "seamerge"
[merge-tools.seamerge]
program = "/Applications/Seamerge.app/Contents/Helpers/seamerge"
merge-args = ["merge", "--base", "$base", "--local", "$left", "--remote", "$right",
              "--output", "$output"]
merge-tool-edits-conflict-markers = true
conflict-marker-style = "git"
diff-args = ["diff", "$left", "$right"]
diff-expected-exit-codes = [0, 1]
edit-args = []
```

- `$left` is the first parent, shown on the right, and `$right` the second, shown on the left.
- The names of the sides come from the Git markers in the file, such as `vmquxkrz 6722f4e1 "side1"`.
- After a save, the conflict is resolved. After Leave Unresolved, or closing without saving, Jujutsu reports `Tool exited with exit status: 1`, and the conflict stays.
- After a save with markers and no decision, the file is the same as at the start. Jujutsu reports `The output file is either unchanged or empty`, and the conflict stays. After a save with markers and a partial resolution, the markers that remain stay a conflict, and Jujutsu warns about unresolved conflicts.
- `jj diff --tool seamerge` shows two folders, `left` and `right`, even for one file. Jujutsu waits, and exits with 0.
- Without the script below, the title is `output_conflict file.txt`, the name of Jujutsu's temporary file.

Jujutsu's own file names can be shown in the title with a script. Copy this to `~/bin/seamerge-jj`:

```sh
#!/bin/sh
# Merge tool for Jujutsu: names the window after the file in the repository.
# Jujutsu passes base, left, right, output and the path in the repository.
dir=$(mktemp -d) || exit 2
link="$dir/${5##*/}"
ln -s "$4" "$link" || exit 2
/Applications/Seamerge.app/Contents/Helpers/seamerge merge \
  --base "$1" --local "$2" --remote "$3" --output "$link"
status=$?
rm -r "$dir"
exit $status
```

Add this configuration. It is checked under the name `seamerge-link`, and it runs with `jj resolve --tool seamerge-link`:

```toml
[merge-tools.seamerge-link]
program = "/Users/<name>/bin/seamerge-jj"
merge-args = ["$base", "$left", "$right", "$output", "$path"]
merge-tool-edits-conflict-markers = true
conflict-marker-style = "git"
```

With the script, the title shows the name of the file in the repository, and a save through the link is taken as the save of the file. If another app changes the output while the window is open, the window offers to reload it.

### Subversion

Checked with Subversion 1.15.0 from Homebrew. Add this to `~/.subversion/config`:

```
[helpers]
diff-cmd = /Users/<name>/bin/seamerge-svn-diff
merge-tool-cmd = /Users/<name>/bin/seamerge-svn-merge
```

Copy this to `~/bin/seamerge-svn-diff`:

```sh
#!/bin/sh
# Diff command for Subversion: svn passes -u or the options of -x, then
# -L <old name> -L <new name> <old file> <new file>.
left= right=
while [ $# -gt 2 ]; do
  if [ "$1" = -L ]; then
    if [ -z "$left" ]; then left=$2; else right=$2; fi
    shift
  fi
  shift
done
exec /Applications/Seamerge.app/Contents/Helpers/seamerge diff \
  --label-left "$left" --label-right "$right" -- "$1" "$2"
```

Copy this to `~/bin/seamerge-svn-merge`:

```sh
#!/bin/sh
# Merge tool for Subversion: svn passes base, theirs, mine, merged and the
# path in the working copy.
exec /Applications/Seamerge.app/Contents/Helpers/seamerge merge \
  --base "$1" --remote "$2" --local "$3" --output "$4" \
  --label-base Base --label-remote Theirs --label-local Mine
```

- The merged file is the file in the working copy, which holds Subversion's markers at the start. Its title is correct as it is.
- The merge tool gets the label `Base` for the base. Without `--label-base Base`, the base would be named `.r1`, from the marker.
- In `svn update`, answer `l` to launch the tool. Subversion then offers `(r) Mark as resolved` even after Seamerge exits with 1. Choose `r` only after a save without open conflicts. Otherwise choose `p`.
- After a save with markers and `p`, the file keeps the markers `Mine`, `Base` and `Theirs`, and its status is `C`.
- With `--accept launch` (in scripts, together with `--force-interactive`), Subversion marks the file resolved when Seamerge exits with 0, and leaves the conflict when it exits with 1. A save with markers exits with 0, so the file is marked resolved while the markers stay in its text, with the status `M`. Save without markers in that case.
- `svn diff` shows one window per file, one after another, and waits for each. The names are `conflict file.txt⇥(revision 2)` and `…⇥(working copy)`. The header shows a space where the title shows a wide gap, because the title shows the tab. The options `-x '-w --ignore-eol-style'` and `-r 1:2` are checked.
- Subversion has no folder comparison; each file opens its own window.

### Perforce

Checked with the command-line client `p4` 2026.1 against a `p4d` 2025.2 server. A server that requires a password (security level 4) was not checked. Set the two variables in the shell environment:

```
P4DIFF="/Applications/Seamerge.app/Contents/Helpers/seamerge diff"
P4MERGE=/Users/<name>/bin/seamerge-p4-merge
```

Copy this to `~/bin/seamerge-p4-merge`:

```sh
#!/bin/sh
# Merge tool for Perforce (P4MERGE): p4 passes base, theirs, yours and result.
# The result is a temporary file; a link named like yours names the window.
dir=$(mktemp -d) || exit 2
link="$dir/${3##*/}"
ln -s "$4" "$link" || exit 2
/Applications/Seamerge.app/Contents/Helpers/seamerge merge \
  --base "$1" --remote "$2" --local "$3" --output "$link" \
  --label-base Base --label-remote Theirs --label-local Yours
status=$?
rm -r "$dir"
exit $status
```

- p4 passes the base, then theirs (the depot version), then yours (the file in the workspace), then the result. The result is a temporary file named `tmp.<pid>.<address>.<n>`, which is why the link gives the window your file's name. Without the link, the title and the base carry that temporary name.
- After a merge, answer `ae` (accept edit), which accepts what you saved in Seamerge. Do not answer `am`: it accepts the proposal of the server.
- After Leave Unresolved, or closing without saving, p4 reports `Execution Failed` with `No such file or directory` and asks again. Answer `s` (skip) to leave the file open.
- After a save with markers, which exits with 0, answer `s`, not `ae`.
- `p4 diff` runs the diff command once per file and waits. The headers are `conflict file.txt, Earlier Version` and `Working Copy`. With `p4 resolve` and `d`, the command compares yours with the result.
- Perforce has no folder comparison; each file opens its own window.
- P4V is not covered here.

## Settings

Choose **Seamerge ▸ Settings…** (`⌘,`). Changes to the text and to the look of changed images apply at once to every open window. The window has three pages, **General**, **Ignored Text** and **Images**.

- **Text:** the font of the code (SF Mono by default, or another monospaced font installed on the Mac), its size from 9 to 24 pt, the line spacing and the tab width. A window keeps the zoom you chose until the size in Settings changes.
- **New Windows:** how each new window starts: the comparison mode, and whether it highlights syntax, wraps lines, shows invisible characters and shows the base, and which arrangement of the lines it uses. Switches in a window's footer change only that window.
- **Merging:** **Go to Next Change After Choosing**: whether a choice on an open conflict, or a copy with Copy to Right or Copy to Left, moves on to the next open conflict or change.
- **Ignored Text:** the rules that a comparison leaves out, see [Ignore rules](#ignore-rules).
- **Updates:** **Check for Updates Automatically**, see [Updates](#updates).
- **Images:** how strongly **Spotlight Dimming** dims the images around their changes, from 10 to 60 %, and how opaque **Highlight Opacity** lays the magenta over a real edit, from 30 to 90 %; and how a new window of images starts: the view it opens in, with **Spotlight Changes** on or off, and at which **Tolerance**. See [Comparing images](#comparing-images).

Each window opens where the last window of its kind was closed, with the size it had and, for a merge, the split above the result. Hiding the footer and the sidebar applies to all windows.

## Updates

Seamerge can check for new versions. The check needs your consent: after its second start, Seamerge asks whether it should check automatically. You can change the answer at any time in **Settings** under **Updates**, with **Check for Updates Automatically**. **Seamerge ▸ Check for Updates…** checks at once. The question waits while a comparison or merge started by Git is in front, so it does not interrupt your work.

When a new version is found, Seamerge shows it and installs it only when you choose **Install and Relaunch**. While a Git command waits for Seamerge, the app does not restart; the update is then installed when you quit.

**What is sent.** A check requests the file `appcast.xml` from `www.seamerge.app`, which redirects the request to GitHub. GitHub receives your IP address, the time, the requested file, the languages your Mac prefers, and a user agent that names the versions of Seamerge and of Sparkle, the library that performs the check. Seamerge sends no system profile, no device identifier and no cookies. Installing an update downloads it from GitHub. The [privacy policy](https://www.seamerge.app/about.html) describes this in full.

Users of version 0.2.0 have no update check, so they download version 0.3.0 once from [GitHub Releases](https://github.com/cykedev/seamerge/releases).

## Accessibility

- **VoiceOver** reads the panes, the controls and the decision bars by their labels, and announces changes of state. Each pane has the rotors **Conflicts** (in a merge) and **Changes**. They move between the blocks without moving the current block, and a decision is still taken with the decision bar or the keys.
- **Help ▸ Keyboard Shortcuts** opens a window that lists every command with its shortcut, grouped by menu. The keys without Command or Option are listed separately, with the note on when they work.
- **Reduce Motion**, turned on in System Settings, makes a preview appear as text at once.
- **Focus.** A line under the header shows the pane that has the focus, while its window is the key window. With Increase Contrast the line is thicker.
- **Arrow keys.** With VoiceOver on, the arrow keys read the text of a pane, also in the result, instead of moving between blocks. The rotors move between blocks. Beside the bytes of a file that is not text, they still go from change to change.
- **Tab.** With Keyboard navigation turned on in System Settings ▸ Keyboard, ⇥ in the last pane moves out of the panes to the footer, and ⇧⇥ in the first pane moves back out to the header. ⌃⇥ still moves between panes.
- **Announcements.** A jump announces where it lands, such as `Change 2 of 3`, and says when there is no next change. View commands such as zoom and swapping the sides are announced too.
- **Contrast.** The colors are checked against their backgrounds in light and dark mode, with and without Increase Contrast.

## Saving and closing

- **Save** (`⌘S`) writes the result and keeps the window open. In a comparison, it writes the files with copied changes.
- **Save and Close** (`⌘↩`) writes the result and closes the window. In a merge, Git then takes the result as resolved.
- **Leave Unresolved** (`⌘.`) closes the window without saving and without asking, and Git keeps the conflict. Use it when you want to resolve the file later. Your work stays kept until you finish the merge; see [Picking up an unfinished merge](#picking-up-an-unfinished-merge).
- If changes are not saved and you close the window, Seamerge asks first. For copied changes, see [Copying changes between the sides](#copying-changes-between-the-sides).
- Closing a merge that Git or the command line waits for, without saving, asks first. The sheet says: *If you don’t save, Git keeps the file unresolved. Your work in this window is kept until you finish this merge.* The command line and a merge that nothing waits for show only the second sentence.

The result keeps the encoding and line endings of the file, unless you choose others in the window.

If a file you compare changes on disk while the window is open, Seamerge reloads it and keeps your decisions; if some would be lost, it asks first. Seamerge waits until the file has stayed the same for a moment, so it does not ask about a file that a command has just emptied to write it anew. If the command pauses while it writes, Seamerge may ask about the unfinished file, and again at the end; after three seconds it asks anyway. Saving never waits: Seamerge looks at the file right before it writes. If the result file changes, Seamerge asks whether to keep your version or reload the file. **Reload** takes the file as it is when you click. Reloading takes the lines that differ into the result, marked as typed by hand, together with the line endings and encoding of the file, as one step you can undo. Every other block keeps your decision. A conflict that was still open counts as resolved, since the file holds what the other program made of it; the lines of the file lie beside it, in the block before or after. If you choose a version for that conflict afterwards, its lines are added, and no line of the file goes. Only in a merge that consists of conflicts alone, as when both sides added the file with nothing in common, do the lines belong to a conflict, and choosing a version replaces them; Undo brings them back. The window goes to the first changed line, unless one is in view. In a file with more than 500 changed places, neighboring places count as one, with the lines between them. In a merge that Git or the command line waits for, a reload leaves the merge unsaved, even after an earlier save. Closing then asks again until you save, and Don’t Save leaves the file unresolved. If the file holds copied changes that are not saved, Seamerge asks first; see [Copying changes between the sides](#copying-changes-between-the-sides). In a merge of a binary file, such as an image, there is no result to reload: before Seamerge writes the side you chose over a change by another app, it asks whether to **Keep My Version** or **Don’t Save**. **Don’t Save** leaves the file alone, and Seamerge asks again before it saves the next time. If you then leave the merge unresolved, `git mergetool` puts back the file it had before, and the change by the other app is gone. Only if you set up the tool yourself without `trustExitCode` may Git keep the change and take the file as resolved.

While `git mergetool` waits, the file holds the conflict markers that Git wrote. Seamerge does not reload a file that has a conflict marker which your result does not have, because the marker would become text. It names the line of the first one and keeps your version. If the file changed right before you save, Seamerge asks whether to save your version over it; if you don’t, and then leave the merge unresolved, Git may put back the file as it was before the window opened. Once the markers are gone, because the conflicts were resolved in the other program, Seamerge offers to reload the file. A line `=======` on its own is no marker, since it underlines headings; if one is left over from a conflict, remove it yourself.

## Picking up an unfinished merge

A merge that you close before you finish it keeps its work on this Mac. The next time the same merge opens, the work comes back.

**What is kept.** The text of the result, your decision for each block, the text you typed by hand, the comparison mode, the encoding and the line endings of the result, and the block you were on. The previews of open conflicts are not kept; they are made again from the files. The kept work holds text from your files, including the parts that you took from A, the base and B, so keep the folder as private as the files.

**When it comes back.** When a merge opens with the same base, A and B, the work comes back, even if the files have other names or lie in other folders. If one of the three files has changed, the merge opens as the files are now, and the earlier work stays where it is until it expires.

If a newer version of Seamerge splits the files into blocks differently from the way they were split when you left the merge, only the decisions on blocks with the same lines come back. The other blocks start over, and the subtitle says *Earlier work partly restored*. Otherwise the subtitle says *Earlier work restored*, with the time you left the merge. The subtitle stays until your first change, and VoiceOver announces the restored work when the window opens.

**Starting fresh.** Choose **Edit ▸ Undo Restore Earlier Work** (`⌘Z`). One step takes the merge back to the way it loaded, without the restored work. The kept work stays, so closing the merge again keeps it. **Reset All Decisions** (`⌥⇧⌘⌫`) also removes the kept work.

**When it disappears.** The kept work is removed when you finish the merge: when the result is saved and no conflict is open, with **Done** or **Save and Close**. It is also removed by **Reset All Decisions**. Otherwise it expires 30 days after it was last saved. Seamerge keeps the 100 newest merges and removes the older ones first. Expired work is removed when Seamerge starts.

The kept work is a file in `~/Library/Application Support/Seamerge/Merges/`. It stays on this Mac. Files of another format version are left alone; a merge that saves its own work with the same name replaces such a file.

## Keyboard shortcuts

Commands with a Command or Option key work in any window. Single keys, without Command or Option, such as `↓`, `N` and `1`, work while a pane has the focus, but not while you type in the result: in a pane above the result, which is where the focus stays while you read, and in the decision column. They do nothing while you type in a field, such as the search field.

| Action | Shortcut |
|---|---|
| Next or previous conflict | `⌥⌘↓`, `⌥⌘↑`; in a pane above the result `N`, `⇧N` |
| Next or previous change | `⌥⇧⌘↓`, `⌥⇧⌘↑` in a merge, `⌥⌘↓`, `⌥⌘↑` in a comparison; in a pane above the result `↓`, `↑` |
| First or last change | `Home`, `End` in a pane above the result |
| Next or previous file (collection) | `⇧⌘]`, `⇧⌘[` |
| Filter the list of files | `⇧⌘F` |
| Show or hide the sidebar | `⌃⌘S` |
| Use A, Use Base, Use B | `⌘1`, `⌘2`, `⌘3`; in a pane above the result `1`, `2`, `3` |
| Use A Then B, Use B Then A | `⌘4`, `⌘5`; in a pane above the result `4`, `5` |
| Use None | `⌘6`; in a pane above the result `6` |
| Select lines of the current change | `⇧↓`, `⇧↑` in a pane above the result |
| Use Selected Lines, Remove Selected Lines | `⌘7`; in a pane above the result `7` |
| Copy to Right, Copy to Left (comparison) | `⌥⌘→`, `⌥⌘←`; in a pane above the result `→`, `←` |
| Toggle source A, Base, B of the current block | `⌥⌘1`, `⌥⌘2`, `⌥⌘3` |
| Resolve Manually | `Return` in a pane above the result |
| Reset This Change, Reset All Decisions | `⌥⌘⌫`, `⌥⇧⌘⌫` |
| Undo, Redo | `⌘Z`, `⇧⌘Z` |
| Save, Save and Close (Done) | `⌘S`, `⌘↩` |
| Leave Unresolved | `⌘.` |
| Next or previous pane | `⌃Tab`, `⇧⌃Tab` |
| Go to Line; beside bytes, Go to Offset | `⌘L` |
| Select bytes (Hex) | `⇧` with the arrow keys; `⌘A` for all |
| Copy as bytes or as characters (Hex) | `←`, `→` with a selection, then `⌘C` |
| Select no bytes (Hex) | `Esc` |
| Show or hide the base | `⌥⌘B` |
| Aligned Lines, Connected Sides, Single Column (comparison only for Single Column) | `⌥⌘A`, `⌥⇧⌘A`, `⌥⌘U` |
| Find, Find and Replace (merge), Use Selection for Find | `⌘F`, `⌥⌘F`, `⌘E` |
| Find Next, Find Previous | `⌘G`, `⇧⌘G` |
| Maximize the result | `⌥⌘R` |
| Wrap lines | `⌥⌘L` |
| Show all lines, collapse unchanged lines | `⇧⌘L`, `⌥⇧⌘L` |
| Show or hide the footer | `⌘/` |
| Swap sides (comparison) | `⌥⌘S` |
| Synchronize scrolling | `⌥⌘Y` |
| Open in editor | `⌥⌘O` |
| Show details of the side with the focus (File ▸ Show Details) | `⌥⌘I` |
| Zoom in, zoom out, actual size (steps from 9 to 24 pt) | `⌘+`, `⌘-`, `⌘0` |
| Zoom to fit (images) | `⌘9` |
| Show the other image in Toggle, when no text has the focus | `Space` |
| Side by Side, Highlight, Swipe, Toggle (comparison of two images) | `⌥⌘1` to `⌥⌘4` |
| Move the divider between two images, when it has the focus | `←`, `→`; with `⌥` in fine steps |
| Fit zoomed images, when an image has the focus | `Esc` |
| Settings | `⌘,` |

The menus list every command with its shortcut, and **Help ▸ Keyboard Shortcuts** shows them in one window. **Help ▸ Seamerge Help** opens this guide.

## Questions

**Why can I not type in a conflict?**
Typing would mix your text with two versions of the code. Choose a source with the decision bar, or press Return to resolve the block by hand first.

**Why does Git still show the file as conflicted?**
The window was closed without saving, or with **Leave Unresolved**. Open it again with `git mergetool` and save with **Save and Close**.

**Can I use Seamerge without changing my Git configuration?**
Yes. The commands in `Examples/make-git-conflict.sh` pass their settings for one run only. The **Set Up Git Integration…** sheet changes the global configuration, and **Remove** restores it.

**Does Seamerge work with Git-Tower?**
Yes. Set up the integration in Seamerge with **Set Up Git Integration…**, and tick **Add Seamerge to Tower** in the sheet. Restart Git-Tower. In Git-Tower's settings, under Git Config, choose Seamerge as the diff tool and as the merge tool. Git-Tower then opens its diffs and merges in Seamerge, and with **Perform directory diff** turned on, it compares folders.

**Git stopped with conflicts, and no merge tool is set up?**
Open each file with conflicts in Seamerge: run `seamerge resolve <file>`, choose **File ▸ Resolve Conflicts in File…**, or drop the file on the welcome window. Save, then run `git add <file>` and go on, such as with `git rebase --continue`. To let `git mergetool` open Seamerge next time, choose **Set Up Git Integration…**; see [A file with conflict markers](#a-file-with-conflict-markers).

**Why do two lines count as changed though they look the same?**
They differ in characters that you cannot see or tell apart, such as a no-break space. Choose **View ▸ Show As ▸ Hex** to see the bytes at that change; see [Any file as hex](#any-file-as-hex).

**Does Seamerge connect to the internet?**
Only to check for updates and to download an update that you install. The check starts only with your consent; see [Updates](#updates).
