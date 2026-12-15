import AppKit
import FolderCompareTestSupport
import PaneKit
import Testing
import UniformTypeIdentifiers

@testable import FolderCompare
@testable import SeamergeUI

/// The field at the end of a row of the file list: a letter as in Git and a word for each state,
/// legible in every look and in the selection, the icon of the kind of file, and what VoiceOver
/// and the help tag say.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct FileStatusTests {
  private static let unreadable = CollectedFile.Change.unreadable(reason: "No permission.")

  private static let everyChange: [CollectedFile.Change] = [
    .modified, .added, .deleted, .identical, unreadable,
  ]

  @Test func everyStateHasTheLetterOfGitAndAWordThatMatchesIt() {
    let shown = Self.everyChange.map {
      [$0.presentation.letter, $0.presentation.word]
    }
    #expect(
      shown == [
        ["M", "Modified"], ["A", "Added"], ["D", "Deleted"], ["=", "Identical"],
        ["?", "Can’t Read"],
      ])
    #expect(CollectedFile.Change.added.presentation.colorRole == .b, "The later side")
    #expect(CollectedFile.Change.deleted.presentation.colorRole == .a, "The earlier side")
    for change in [CollectedFile.Change.modified, .identical, Self.unreadable] {
      #expect(change.presentation.colorRole == nil, "\(change) is gray")
    }
    #expect(
      CollectedFile.Change.added.presentation.toolTip(for: "Sources/App.swift")
        == "Sources/App.swift (Added)")
  }

  @Test(arguments: Look.all)
  func letterOfEveryFieldIsLegibleAndTheFieldStandsOutFromTheList(look: Look) throws {
    let theme = DisplayOptions(increasesContrast: look.increasesContrast).theme
    let appearance = look.appearance
    let window = try Contrast.drawn(.windowBackgroundColor, in: appearance)
    let unemphasized = Contrast.over(
      Contrast.resolve(.unemphasizedSelectedContentBackgroundColor, in: appearance), window)
    for change in Self.everyChange {
      let role = change.presentation.colorRole
      for (ground, name) in [(window, "list"), (unemphasized, "selection without focus")] {
        let fill = Contrast.over(
          Contrast.resolve(theme.fileStatusFill(for: role), in: appearance), ground)
        let letter = Contrast.over(Contrast.resolve(theme.filledLabelColor, in: appearance), fill)
        // The letter is small text: 4.5 : 1; the field is a mark that says something: 3 : 1.
        #expect(
          Contrast.ratio(letter, fill) >= 4.5,
          "\(change) in \(look.name), \(name): \(Contrast.ratio(letter, fill))")
        #expect(
          Contrast.ratio(fill, ground) >= 3,
          "\(change) in \(look.name), \(name): \(Contrast.ratio(fill, ground))")
      }
    }
  }

  @Test(arguments: Look.all)
  func fieldInARowSelectedWithFocusIsLightWithALetterInTheColorOfTheChange(look: Look) throws {
    let theme = DisplayOptions(increasesContrast: look.increasesContrast).theme
    let appearance = look.appearance
    let selection = try Contrast.drawn(.selectedContentBackgroundColor, in: appearance)
    let field = Contrast.over(
      Contrast.resolve(Theme.emphasizedFileStatusFill, in: appearance), selection)
    #expect(Contrast.ratio(field, selection) >= 3, "\(look.name)")
    for change in Self.everyChange {
      let letter = Contrast.over(
        Contrast.resolve(
          theme.emphasizedFileStatusLetterColor(for: change.presentation.colorRole),
          in: appearance), field)
      #expect(
        Contrast.ratio(letter, field) >= 4.5,
        "\(change) in \(look.name): \(Contrast.ratio(letter, field))")
    }
  }

  @Test func fieldTurnsLightOnlyInARowSelectedInAListWithFocus() async throws {
    let collection = FileCollection(
      files: try SampleCollections.commit(in: try SampleCollections.folder()))
    let controller = try await Windows.controller(for: collection)
    defer { controller.window?.close() }
    let table = try #require(controller.collectionLayout?.fileList.tableView)
    table.selectRowIndexes([0], byExtendingSelection: false)
    let row = try #require(table.rowView(atRow: 0, makeIfNecessary: true))
    let cell = try #require(row.view(atColumn: 0) as? FileListCell)

    row.isEmphasized = true
    #expect(cell.statusField.isEmphasized)
    #expect(cell.statusField.fill == Theme.emphasizedFileStatusFill)

    row.isEmphasized = false
    #expect(!cell.statusField.isEmphasized)
    #expect(cell.statusField.fill != Theme.emphasizedFileStatusFill)
  }

  @Test func rowShowsTheIconOfItsKindAndTheFieldWhileVoiceOverReadsTheWords() async throws {
    let collection = FileCollection(
      files: try SampleCollections.commit(in: try SampleCollections.folder()))
    let controller = try await Windows.controller(for: collection)
    defer { controller.window?.close() }
    let table = try #require(controller.collectionLayout?.fileList.tableView)
    let cells = (0..<table.numberOfRows).compactMap {
      table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? FileListCell
    }

    #expect(cells.map(\.statusField.letter) == ["M", "D", "M", "A", "M"])
    #expect(cells.allSatisfy { !$0.statusField.isAccessibilityElement() })
    #expect(cells.allSatisfy { !$0.icon.isAccessibilityElement() && $0.icon.image != nil })
    #expect(cells[1].accessibilityRole() == .cell)
    #expect(cells[1].accessibilityLabel() == "prices.txt, Deleted")
    #expect(cells[1].toolTip == "prices.txt (Deleted)")
    #expect(cells[2].icon.image === cells[3].icon.image, "Two files of one kind share it")
  }

  @Test func iconsComeFromTheKindOfTheNameOnceForEachKindWithoutAFileOnDisk() throws {
    var icons = FileIcons()
    let first = icons.icon(forPath: "/nowhere/Sources/App.swift")
    let second = icons.icon(forPath: "Tests/OTHER.SWIFT")
    let other = icons.icon(forPath: "README.md")
    let plain = icons.icon(forPath: "Makefile")

    #expect(first === second)
    #expect(first !== other)
    #expect(plain === icons.icon(forPath: "LICENSE"), "Files without a kind share one icon")
    let swiftIcon = NSWorkspace.shared.icon(for: try #require(UTType(filenameExtension: "swift")))
    #expect(Self.pixels(of: first) == Self.pixels(of: swiftIcon))
  }

  /// The pixels of `image` drawn at 32 × 32 points in one scale.
  ///
  /// The images of the workspace realise their representations lazily, so their TIFF data
  /// depends on what has drawn them before; the drawing at one size does not.
  static func pixels(of image: NSImage) -> Data? {
    guard
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: bitmap)
    else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    image.draw(in: NSRect(x: 0, y: 0, width: 32, height: 32))
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.bitmapData.map { Data(bytes: $0, count: bitmap.bytesPerRow * 32) }
  }
}
