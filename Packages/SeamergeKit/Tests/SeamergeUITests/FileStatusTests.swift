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
  private static let renamed = CollectedFile.Change.renamed(from: "Sources/Cart.swift")

  private static let everyChange: [CollectedFile.Change] = [
    .modified, .added, .deleted, .identical, renamed, unreadable,
  ]

  @Test func everyStateHasTheLetterOfGitAndAWordThatMatchesIt() {
    let shown = Self.everyChange.map {
      [$0.presentation.letter, $0.presentation.word]
    }
    #expect(
      shown == [
        ["M", "Modified"], ["A", "Added"], ["D", "Deleted"], ["=", "Identical"],
        ["R", "Renamed"], ["?", "Can’t Read"],
      ])
    #expect(CollectedFile.Change.added.presentation.colorRole == .b, "The later side")
    #expect(CollectedFile.Change.deleted.presentation.colorRole == .a, "The earlier side")
    for change in [CollectedFile.Change.modified, .identical, Self.renamed, Self.unreadable] {
      #expect(change.presentation.colorRole == nil, "\(change) is gray")
    }
    #expect(
      CollectedFile.Change.added.presentation.toolTip(for: "Sources/App.swift")
        == "Sources/App.swift (Added)")
    #expect(
      Self.renamed.presentation.toolTip(for: "Sources/Shop/Cart.swift")
        == "Sources/Shop/Cart.swift (Renamed from Sources/Cart.swift)")
    #expect(Self.renamed.presentation.state == "Renamed from Sources/Cart.swift")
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
    let workspace = IconRecordingWorkspace()
    var icons = FileIcons(workspace: workspace)
    let first = icons.icon(forPath: "/nowhere/Sources/App.swift")
    let second = icons.icon(forPath: "Tests/OTHER.SWIFT")
    let other = icons.icon(forPath: "README.md")
    let plain = icons.icon(forPath: "Makefile")

    #expect(first === second)
    #expect(first !== other)
    #expect(plain === icons.icon(forPath: "LICENSE"), "Files without a kind share one icon")
    let markdown = try #require(UTType(filenameExtension: "md"))
    #expect(workspace.askedKinds == [.swiftSource, markdown, .data])
    #expect(workspace.icons == [first, other, plain])
  }
}

/// A workspace that gives a new icon each time it is asked for the icon of a kind of file, and
/// records the kinds and the icons.
private final class IconRecordingWorkspace: NSWorkspace {
  private(set) var askedKinds: [UTType] = []
  private(set) var icons: [NSImage] = []

  override func icon(for contentType: UTType) -> NSImage {
    let icon = NSImage(size: CGSize(width: 16, height: 16))
    askedKinds.append(contentType)
    icons.append(icon)
    return icon
  }
}
