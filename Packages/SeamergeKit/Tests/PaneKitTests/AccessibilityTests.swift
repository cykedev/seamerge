import AppKit
import PaneKit
import Testing

/// Checks that VoiceOver finds every mark of the gutter, with a role, a name and its line.
@MainActor
@Suite struct AccessibilityTests {
  @Test func fillerRowReadsAsNoLineWhileAnEmptyLineOfTheFileReadsAsIt() {
    let pane = PaneView()
    // A filler row at offset 6, an empty line of the file at 7.
    pane.content = PaneContent(text: "first\n\n\nsecond", lineNumbers: [0, -1, 1, 2])
    let window = Rendering.host(pane, size: CGSize(width: 300, height: 100))
    defer { window.close() }
    let text = pane.documentView

    #expect(text.accessibilityString(for: NSRange(location: 6, length: 1)) == "No line here")
    #expect(text.accessibilityString(for: NSRange(location: 6, length: 0)) == "No line here")
    #expect(
      text.accessibilityAttributedString(for: NSRange(location: 6, length: 1))?.string
        == "No line here")
    #expect(text.accessibilityString(for: NSRange(location: 7, length: 1)) == "\n")
    #expect(text.accessibilityString(for: NSRange(location: 0, length: 7)) == "first\n\n")
    // The offsets that VoiceOver moves by stay those of the text.
    #expect(text.accessibilityValue() == "first\n\n\nsecond")
  }

  @Test func gutterNamesEveryVisibleMarkWithItsLine() throws {
    let provider = Removals()
    let pane = PaneView()
    pane.content = PaneContent(
      text: "let a = 1\nlet b = 2\n\n\nlet c = 3\nlet d = 4",
      lineNumbers: [0, 1, -1, -1, 2, 3],
      blocks: [
        PaneBlock(rows: 0..<1, style: .tinted(.a), marker: .changed),
        PaneBlock(rows: 2..<4, style: .tinted(.a), marker: .removed),
        PaneBlock(rows: 4..<5, style: .tinted(.a), marker: .added, conflict: .open),
      ],
      ignoredDifferenceRows: [5])
    pane.highlightProvider = provider
    let window = Rendering.host(pane, size: CGSize(width: 300, height: 200))
    defer { window.close() }
    let gutter = try #require(
      pane.subviews.first { $0.accessibilityLabel() == "Change markers" })
    #expect(gutter.isAccessibilityElement())
    #expect(gutter.accessibilityRole() == .group)
    let marks = try #require(gutter.accessibilityChildren() as? [NSAccessibilityElement])
    let described = marks.map {
      "\($0.accessibilityLabel() ?? ""), \($0.accessibilityValue() as? String ?? "")"
    }
    #expect(
      described == [
        "Changed, Line 1", "Removed, After line 2", "Added, Line 3", "Open conflict, Line 3",
        "Ignored difference, Line 4",
        "Removed text, Line 1",
      ])
    #expect(marks.allSatisfy { $0.accessibilityRole() == .image })
    // VoiceOver would call them dimmed otherwise.
    #expect(gutter.isAccessibilityEnabled() && marks.allSatisfy { $0.isAccessibilityEnabled() })
  }

  /// VoiceOver, in a process of its own, cannot hold the elements that it was told of: the gutter
  /// does, and gives the same ones again until they would say something else.
  @Test func elementsOfTheGutterLiveWithoutAnyoneElseHoldingThem() throws {
    func content(_ secondMarker: Marker) -> PaneContent {
      PaneContent(
        text: "let a = 1\nlet b = 2\nlet c = 3", lineNumbers: [0, 1, 2],
        blocks: [
          PaneBlock(rows: 0..<1, style: .tinted(.a), marker: .changed),
          PaneBlock(rows: 2..<3, style: .tinted(.a), marker: secondMarker),
        ])
    }
    let pane = PaneView()
    pane.content = content(.changed)
    let window = Rendering.host(pane, size: CGSize(width: 300, height: 200))
    defer { window.close() }
    let gutter = try #require(
      pane.subviews.first { $0.accessibilityLabel() == "Change markers" })
    func identities() throws -> [ObjectIdentifier] {
      try #require(gutter.accessibilityChildren() as? [NSAccessibilityElement]).map(
        ObjectIdentifier.init)
    }
    weak var element: NSAccessibilityElement?
    let first = try autoreleasepool {
      element = gutter.accessibilityChildren()?.first as? NSAccessibilityElement
      return try identities()
    }

    #expect(first.count == 2)
    #expect(element != nil && element?.accessibilityLabel() == "Changed")
    #expect(try identities() == first)
    pane.content = content(.added)
    let later = try identities()
    #expect(later[0] == first[0] && later[1] != first[1])

    // A mark that stands elsewhere has another element, whose frame is where it stands.
    let frame = try #require(element).accessibilityFrameInParentSpace()
    pane.theme = Theme(font: .monospacedSystemFont(ofSize: 24, weight: .regular))
    pane.layoutSubtreeIfNeeded()
    let moved = try #require(gutter.accessibilityChildren()?.first as? NSAccessibilityElement)
    #expect(moved.accessibilityFrameInParentSpace() != frame)
  }

  @Test func everyMarkOfTheGutterExplainsItselfInAHelpTagAndToVoiceOver() throws {
    let pane = PaneView()
    pane.content = PaneContent(
      text: "let a = 1\nlet b = 2\n\n\nlet c = 3\nlet d = 4\nlet e = 5",
      lineNumbers: [0, 1, -1, -1, 2, 3, 4],
      blocks: [
        PaneBlock(rows: 0..<1, style: .tinted(.a), marker: .changed),
        PaneBlock(rows: 2..<4, style: .tinted(.a), marker: .removed),
        PaneBlock(rows: 4..<5, style: .tinted(.a), marker: .added, conflict: .open),
        PaneBlock(rows: 6..<7, style: .tinted(.b), marker: .changed, conflict: .resolved),
      ],
      ignoredDifferenceRows: [5])
    let window = Rendering.host(pane, size: CGSize(width: 300, height: 200))
    defer { window.close() }
    let gutter = try #require(
      pane.subviews.first { $0.accessibilityLabel() == "Change markers" })
    let owner = try #require(gutter as? any NSViewToolTipOwner)
    let marks = try #require(gutter.accessibilityChildren() as? [NSAccessibilityElement])
    var helps: [String] = []
    for mark in marks {
      let frame = mark.accessibilityFrameInParentSpace()
      let help = owner.view(
        gutter, stringForToolTip: 0, point: CGPoint(x: frame.midX, y: frame.midY), userData: nil)
      #expect(mark.accessibilityHelp() == help)
      #expect(help.count <= 75)
      helps.append(help)
    }
    #expect(
      helps == [
        "Differs on this side", "Lacks lines here that the other side has",
        "Appears only on this side", "Differs on both sides; choose what the result takes",
        "Differs only in whitespace or line endings, which this comparison ignores",
        "Differs on this side", "Differed on both sides; the result takes what you chose",
      ])
  }

  @Test func removalAtTheEndOfTheTextIsMarkedOnce() throws {
    // The paragraph "let a" is laid out together with the empty row after its line feed.
    let provider = Removals(at: [6])
    let pane = PaneView()
    pane.content = PaneContent(
      text: "let a\n", lineNumbers: [0, 1],
      blocks: [PaneBlock(rows: 0..<2, style: .tinted(.b))])
    pane.highlightProvider = provider
    let window = Rendering.host(pane, size: CGSize(width: 300, height: 100))
    defer { window.close() }
    let gutter = try #require(
      pane.subviews.first { $0.accessibilityLabel() == "Change markers" })
    let marks = try #require(gutter.accessibilityChildren() as? [NSAccessibilityElement])
    #expect(marks.map { $0.accessibilityValue() as? String } == ["Line 2"])
  }
}

/// Marks removed text at fixed offsets of the first block.
@MainActor
private final class Removals: PaneHighlightProvider {
  private let offsets: [Int]

  init(at offsets: [Int] = [4]) {
    self.offsets = offsets
  }

  func highlights(forBlock block: Int) -> [Range<Int>] {
    block == 0 ? offsets.map { $0..<$0 } : []
  }
}
