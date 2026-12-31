import AppKit
import PDFKit
import Testing

@testable import PaneKit

/// Checks that the fragments of a text far wider than the pane draw only around the part in
/// view, while what shows stays the same: the rows filled across the view and the text where the
/// user scrolls sideways, glyph for glyph as TextKit draws the whole line, at a cost that does
/// not grow with the length of the line.
@MainActor
@Suite struct WideTextDrawingTests {
  /// A pane of 40 lines of 2 000 characters, every fifth row in a block, in a window 600 wide.
  private static func widePane() -> (PaneView, NSWindow) {
    let pane = PaneView()
    let blocks = stride(from: 0, to: 40, by: 5).map {
      PaneBlock(rows: $0..<$0 + 1, style: .tinted(.b))
    }
    pane.content = CodeRows.content(count: 40, length: 2_000, blocks: blocks)
    let window = Rendering.host(pane, size: CGSize(width: 600, height: 300))
    return (pane, window)
  }

  /// The fragments that TextKit has laid out for the part of `textView` in view.
  private static func fragmentsInView(of textView: PaneTextView) throws -> [NSTextLayoutFragment] {
    let manager = try #require(textView.textLayoutManager)
    let viewport = try #require(manager.textViewportLayoutController.viewportRange)
    var fragments: [NSTextLayoutFragment] = []
    manager.enumerateTextLayoutFragments(from: viewport.location) { fragment in
      guard let range = fragment.textElement?.elementRange,
        range.location.compare(viewport.endLocation) == .orderedAscending
      else { return false }
      fragments.append(fragment)
      return true
    }
    return fragments
  }

  @Test func fragmentsOfLongLinesDrawAroundThePartInViewOnly() throws {
    let (pane, window) = Self.widePane()
    defer { window.close() }
    let textView = pane.textView
    let visible = textView.visibleRect
    #expect(textView.bounds.width > 10 * visible.width)
    let fragments = try Self.fragmentsInView(of: textView)
    #expect(!fragments.isEmpty)
    for fragment in fragments {
      // The part in view and as much again on either side, with the reach of the marks.
      #expect(fragment.renderingSurfaceBounds.width <= 3 * visible.width + 20)
    }
  }

  @Test func fragmentsOfAShortTextDrawAcrossTheWholeView() throws {
    let pane = PaneView()
    pane.content = CodeRows.content(count: 40, length: 80)
    let window = Rendering.host(pane, size: CGSize(width: 600, height: 300))
    defer { window.close() }
    let textView = pane.textView
    for fragment in try Self.fragmentsInView(of: textView) {
      let surface = fragment.renderingSurfaceBounds.offsetBy(
        dx: fragment.layoutFragmentFrame.minX + textView.textContainerOrigin.x, dy: 0)
      #expect(surface.minX <= 0 && surface.maxX >= textView.bounds.width)
    }
  }

  @Test func fragmentsDrawThePartInViewAfterScrollingFarSideways() throws {
    let (pane, window) = Self.widePane()
    defer { window.close() }
    let textView = pane.textView
    for x in [textView.bounds.width / 2, textView.bounds.width - textView.visibleRect.width] {
      textView.scroll(CGPoint(x: x, y: 0))
      window.contentView?.layoutSubtreeIfNeeded()
      let visible = textView.visibleRect
      let fragments = try Self.fragmentsInView(of: textView)
      #expect(!fragments.isEmpty)
      for fragment in fragments {
        let surface = fragment.renderingSurfaceBounds.offsetBy(
          dx: fragment.layoutFragmentFrame.minX + textView.textContainerOrigin.x, dy: 0)
        #expect(surface.minX <= visible.minX && surface.maxX >= visible.maxX, "at \(x)")
      }
    }
  }

  @Test func textFarToTheRightIsDrawn() throws {
    let (pane, window) = Self.widePane()
    defer { window.close() }
    let textView = pane.textView
    textView.scroll(CGPoint(x: textView.bounds.width - 2 * textView.visibleRect.width, y: 0))
    let picture = try Rendering.bitmap(of: pane)
    // Each row is a line of filler words, so ink lies on every row across the part in view.
    let inked = stride(from: 0, to: picture.pixelsWide, by: 2).count { column in
      (0..<picture.pixelsHigh).contains { row in
        (picture.colorAt(x: column, y: row)?.brightnessComponent ?? 1) < 0.5
      }
    }
    #expect(inked > picture.pixelsWide / 4)
  }

  /// A pane of 40 colored lines of `length` characters that hold `mix` among their code,
  /// scrolled to the middle of their width, with the provider of its colors, which the pane
  /// holds weakly.
  private static func coloredPane(
    length: Int, mix: LineMix = .tabsWideAndHebrew,
    appearance: NSAppearance? = NSAppearance(named: .aqua)
  ) -> (PaneView, NSWindow, AnyObject) {
    let lines = (0..<40).map { row in
      var line = CodeRows.line(row: row, length: length)
      for (text, every) in mix.insertions {
        for offset in stride(from: every, to: length - 8, by: every) {
          let index = line.index(line.startIndex, offsetBy: offset)
          line.replaceSubrange(index..<line.index(after: index), with: text)
        }
      }
      return mix.start + line
    }
    return coloredPane(lines: lines, appearance: appearance)
  }

  /// A pane of `lines`, colored, scrolled to the middle of their width, with the provider of its
  /// colors, which the pane holds weakly; with `wrapsLines`, its lines wrap.
  private static func coloredPane(
    lines: [String], wrapsLines: Bool = false,
    appearance: NSAppearance? = NSAppearance(named: .aqua)
  ) -> (PaneView, NSWindow, AnyObject) {
    let pane = PaneView()
    pane.wrapsLines = wrapsLines
    pane.content = PaneContent(
      text: lines.joined(separator: "\n"), lineNumbers: (0..<lines.count).map(Int32.init))
    // A token every few characters, as code colored by its syntax has, in each of the colors.
    let length = lines.map { ($0 as NSString).length }.max() ?? 0
    let kinds: [PaneToken.Kind] = [.keyword, .string, .number, .comment]
    let tokens = stride(from: 0, to: max(length - 4, 0), by: 7).map { start in
      PaneToken(range: start..<start + 4, kind: kinds[start / 7 % kinds.count])
    }
    let provider = EveryLine(tokens)
    pane.syntaxProvider = provider
    let window = Rendering.host(pane, size: CGSize(width: 600, height: 300), appearance: appearance)
    let textView = pane.textView
    textView.scroll(CGPoint(x: (textView.bounds.width / 2).rounded(), y: 0))
    window.contentView?.layoutSubtreeIfNeeded()
    return (pane, window, provider)
  }

  /// Draws `fragment` of `textView` as the text view draws it, into a bitmap of the part of the
  /// view from `left` to `right`, while the text view's fragments draw across `drawnSpan`.
  private static func picture(
    of fragment: NSTextLayoutFragment, in textView: PaneTextView, from left: CGFloat,
    to right: CGFloat, drawnSpan: Range<CGFloat>
  ) throws -> Data {
    let kept = textView.drawnSpan
    textView.drawnSpan = drawnSpan
    defer { textView.drawnSpan = kept }
    let scale: CGFloat = 2
    let height = fragment.layoutFragmentFrame.height
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int((right - left) * scale),
        pixelsHigh: Int(height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    let graphics = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
    let context = graphics.cgContext
    context.translateBy(x: 0, y: height * scale)
    context.scaleBy(x: scale, y: -scale)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    textView.effectiveAppearance.performAsCurrentDrawingAppearance {
      let origin = textView.textContainerOrigin.x + fragment.layoutFragmentFrame.minX
      fragment.draw(at: CGPoint(x: origin - left, y: 0), in: context)
    }
    NSGraphicsContext.restoreGraphicsState()
    return Data(bytes: try #require(bitmap.bitmapData), count: bitmap.bytesPerPlane)
  }

  @Test(arguments: LineMix.allCases, [NSAppearance.Name.aqua, .darkAqua])
  func aLongLineDrawsWithinItsSpanAsTheWholeLineDraws(
    mix: LineMix, appearance: NSAppearance.Name
  ) throws {
    let (pane, window, colors) = Self.coloredPane(
      length: 2_000, mix: mix, appearance: NSAppearance(named: appearance))
    defer { withExtendedLifetime(colors) { window.close() } }
    let textView = pane.textView
    let span = textView.drawnSpan
    #expect(span.lowerBound > 0 && span.upperBound < textView.bounds.width)
    let fragments = try Self.fragmentsInView(of: textView)
    #expect(!fragments.isEmpty)
    for fragment in fragments.prefix(4) {
      // The lines reach beyond the span on both sides, so a part draws in place of each,
      // unless it would draw them otherwise.
      let start = textView.textContainerOrigin.x + fragment.layoutFragmentFrame.minX
      for line in fragment.textLineFragments {
        let left = start + line.typographicBounds.minX
        let part = LinePart(of: line, across: span.lowerBound - left..<span.upperBound - left)
        #expect((part != nil) == mix.drawsParts)
      }
      let part = try Self.picture(
        of: fragment, in: textView, from: span.lowerBound, to: span.upperBound, drawnSpan: span)
      let whole = try Self.picture(
        of: fragment, in: textView, from: span.lowerBound, to: span.upperBound,
        drawnSpan: 0..<textView.bounds.width)
      #expect(part == whole)
    }
  }

  @Test func wrappedLinesDrawAsTheWholeLineDrawsAcrossAnySpan() throws {
    let words = (0..<60).map { "word\($0)" }
    let tabbed: [String] = words.enumerated().map { index, word in
      index % 5 == 4 ? "\t" + word : word
    }
    let rightToLeft: [String] = (0..<40).map { $0 % 6 == 5 ? "latin\($0)" : "שלום\($0)" }
    let leftToRight: [String] = (0..<40).map { $0 % 6 == 5 ? "שלום\($0)" : "latin\($0)" }
    let lines: [String] = [
      // A word wider than the pane, which TextKit breaks within it.
      String(repeating: "x", count: 300) + " end",
      // Tabs on the lines that a wrapped line continues on.
      tabbed.joined(separator: " "),
      // A paragraph from right to left with words from left to right, and the other way round.
      rightToLeft.joined(separator: " "),
      leftToRight.joined(separator: " "),
      // Indented, with spaces that hang beyond the edge where the line wraps.
      "        " + words.joined(separator: "       "),
    ]
    let (pane, window, colors) = Self.coloredPane(lines: lines, wrapsLines: true)
    defer { withExtendedLifetime(colors) { window.close() } }
    let textView = pane.textView
    let visible = textView.visibleRect
    // A span narrower than the lines, as the fragments of a wide text draw.
    let span =
      (visible.minX + visible.width / 3)
      .rounded()..<(visible.maxX - visible.width / 3)
      .rounded()
    let manager = try #require(textView.textLayoutManager)
    manager.ensureLayout(for: manager.documentRange)
    var fragments: [NSTextLayoutFragment] = []
    manager.enumerateTextLayoutFragments(from: manager.documentRange.location) { fragment in
      fragments.append(fragment)
      return true
    }
    #expect(fragments.count == lines.count)
    for fragment in fragments {
      let start = textView.textContainerOrigin.x + fragment.layoutFragmentFrame.minX
      let lineCount = fragment.textLineFragments.count { $0.characterRange.length > 0 }
      #expect(lineCount > 1)
      // A line of a wrapped paragraph is never drawn as a part.
      for line in fragment.textLineFragments {
        let left = start + line.typographicBounds.minX
        #expect(LinePart(of: line, across: span.lowerBound - left..<span.upperBound - left) == nil)
      }
      let part = try Self.picture(
        of: fragment, in: textView, from: span.lowerBound, to: span.upperBound, drawnSpan: span)
      let whole = try Self.picture(
        of: fragment, in: textView, from: span.lowerBound, to: span.upperBound,
        drawnSpan: 0..<textView.bounds.width)
      #expect(part == whole)
    }
  }

  @Test func aLongLineWithAnEmojiFarOutOfViewIsNotTypesetForAPart() throws {
    let length = 15_000
    // The emoji stands near the end, far to the right of the part in view.
    let lines = (0..<40).map { CodeRows.line(row: $0, length: length - 10) + " 👍 end" }
    let (pane, window, colors) = Self.coloredPane(lines: lines)
    defer { withExtendedLifetime(colors) { window.close() } }
    let textView = pane.textView
    let span = textView.drawnSpan
    let fragment = try #require(try Self.fragmentsInView(of: textView).first)
    let line = try #require(fragment.textLineFragments.first)
    let left =
      textView.textContainerOrigin.x + fragment.layoutFragmentFrame.minX
      + line.typographicBounds.minX
    // The fastest of several runs of `work`, in processor time.
    func fastest(_ work: () -> Void) -> Duration {
      var fastest = Duration.seconds(60)
      for _ in 0..<5 {
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        work()
        fastest = min(
          fastest, .nanoseconds(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start))
      }
      return fastest
    }
    var part: LinePart?
    let attempt = fastest {
      part = LinePart(of: line, across: span.lowerBound - left..<span.upperBound - left)
    }
    let typesetting = fastest { _ = CTLineCreateWithAttributedString(line.attributedString) }
    #expect(part == nil)
    #expect(
      attempt < typesetting / 10, "trying for a part: \(attempt), typesetting: \(typesetting)")
  }

  @Test func drawingThePartOfALongLineInViewDrawsAFractionOfItsGlyphs() throws {
    let length = 15_000
    let (pane, window, colors) = Self.coloredPane(length: length)
    defer { withExtendedLifetime(colors) { window.close() } }
    let textView = pane.textView
    let span = textView.drawnSpan
    let fragment = try #require(try Self.fragmentsInView(of: textView).first)
    // While the fragments draw across the whole view, TextKit draws the whole line.
    let whole = try Self.drawnCharacterCount(
      of: fragment, in: textView, drawnSpan: 0..<textView.bounds.width)
    let part = try Self.drawnCharacterCount(of: fragment, in: textView, drawnSpan: span)
    #expect(whole > length / 2)
    // The span is as wide as three views, some 250 characters.
    #expect(part > 0 && part < whole / 20, "\(part) of \(whole) characters")
  }

  /// The number of characters whose glyphs `fragment` of `textView` draws while the text view's
  /// fragments draw across `drawnSpan`, wherever they lie, counted in a PDF page as wide as the
  /// text.
  private static func drawnCharacterCount(
    of fragment: NSTextLayoutFragment, in textView: PaneTextView, drawnSpan: Range<CGFloat>
  ) throws -> Int {
    let kept = textView.drawnSpan
    textView.drawnSpan = drawnSpan
    defer { textView.drawnSpan = kept }
    let height = fragment.layoutFragmentFrame.height
    var page = CGRect(x: 0, y: 0, width: textView.bounds.width, height: height)
    let data = NSMutableData()
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &page, nil))
    context.beginPDFPage(nil)
    context.translateBy(x: 0, y: height)
    context.scaleBy(x: 1, y: -1)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    textView.effectiveAppearance.performAsCurrentDrawingAppearance {
      let left = textView.textContainerOrigin.x + fragment.layoutFragmentFrame.minX
      fragment.draw(at: CGPoint(x: left, y: 0), in: context)
    }
    NSGraphicsContext.restoreGraphicsState()
    context.endPDFPage()
    context.closePDF()
    let document = try #require(PDFDocument(data: data as Data))
    return try #require(document.page(at: 0)).numberOfCharacters
  }
}

/// What long lines hold among their code: a start, and texts every so many characters.
enum LineMix: CaseIterable, Sendable, CustomTestStringConvertible {
  case tabsWideAndHebrew
  case emoji
  case combiningAndLigatures
  case controlsAndInvisibles
  case arabic
  case hebrewAtStart
  case tabsAtStartAndDense
  case beyondTheBasicPlane

  var start: String {
    switch self {
    case .hebrewAtStart: "שלום עולם "
    case .tabsAtStartAndDense: "\t\t"
    default: ""
    }
  }

  var insertions: [(text: String, every: Int)] {
    switch self {
    case .tabsWideAndHebrew: [("\t", 301), ("字", 457), ("שלום", 613)]
    case .emoji: [("👨‍👩‍👧", 211), ("🇨🇭", 337), ("👍🏽", 499)]
    case .combiningAndLigatures: [("e\u{0301}", 97), ("a\u{0308}\u{0323}", 233), ("ffi fl", 151)]
    case .controlsAndInvisibles:
      [
        ("\u{0}", 131), ("\u{200B}", 173), ("\u{202E}x\u{202C}", 389), ("\u{7F}", 241),
        ("\u{FEFF}", 307),
      ]
    case .arabic: [("مرحبا بالعالم", 197), ("١٢٣", 331)]
    case .hebrewAtStart: [("עברית", 257)]
    case .tabsAtStartAndDense: [("\t", 23), ("\t\t", 101)]
    case .beyondTheBasicPlane: [("𠀋𪚥", 211), ("𝔸𝕓𝒞", 337)]
    }
  }

  /// Whether a part draws in place of the whole line: not with glyphs in color.
  var drawsParts: Bool { self != .emoji }

  var testDescription: String { "\(self)" }
}

/// Gives every line the same tokens.
private final class EveryLine: PaneSyntaxProvider {
  private let tokens: [PaneToken]

  init(_ tokens: [PaneToken]) {
    self.tokens = tokens
  }

  func tokens(inLine line: Int) -> [PaneToken] {
    tokens
  }
}
