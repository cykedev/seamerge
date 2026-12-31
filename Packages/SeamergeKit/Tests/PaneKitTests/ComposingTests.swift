import AppKit
import PaneKit
import RandomTestSupport
import Testing

/// Checks an input method that begins to compose at previews or over them: each marked text takes
/// the place of the one before, only the text it ends with stays, and it stands where typed text
/// would.
@MainActor
@Suite struct ComposingTests {
  /// The marked text goes where typed text goes: in the place of the first text that is not a
  /// preview.
  @Test(arguments: [
    (selection: NSRange(location: 2, length: 25), before: "be", after: "a one\na two\nb one\nter"),
    (selection: NSRange(location: 0, length: 30), before: "", after: "a one\na two\nb one\n"),
  ])
  func composingOverPreviewsLeavesOnlyTheTextItEndsWith(
    selection: NSRange, before: String, after: String
  ) {
    let (pane, window, recorder) = PreviewTests.pane()
    defer { window.close() }
    recorder.answerAround(pane.content.previews.map(\.range))
    let textView = pane.documentView
    textView.setSelectedRange(selection)
    for marked in ["k", "ka", "か"] {
      Self.mark(marked, in: textView)
      #expect(textView.string == before + marked + after)
      #expect(
        textView.markedRange()
          == NSRange(location: before.utf16.count, length: marked.utf16.count))
    }
    textView.insertText("火", replacementRange: Self.noReplacement)
    #expect(textView.string == before + "火" + after)
    #expect(!textView.hasMarkedText())
    #expect(pane.content.previews.map(\.range.count) == [12, 6])
    #expect(recorder.unannounced.isEmpty)
    #expect(textView.textLayoutManager != nil)
  }

  /// Whatever is selected, composing a text leaves what typing it leaves.
  @Test(arguments: 0..<12 as Range<UInt64>)
  func composedTextGoesWhereTypedTextGoes(seed: UInt64) {
    var generator = SplitMix64(seed: seed)
    var text = ""
    var previews: [PanePreview] = []
    for index in 0..<8 {
      let start = text.utf16.count
      text += String(repeating: "row \(index)\n", count: Int.random(in: 1...2, using: &generator))
      if Bool.random(using: &generator) {
        previews.append(PanePreview(range: start..<text.utf16.count, role: .a))
      }
    }
    for _ in 0..<12 {
      let start = Int.random(in: 0...text.utf16.count, using: &generator)
      let selection = NSRange(start..<Int.random(in: start...text.utf16.count, using: &generator))
      let outcomes = [false, true].map { composes -> [String] in
        let (pane, window, recorder) = PreviewTests.pane(text: text, previews: previews)
        defer { window.close() }
        recorder.answerAround(pane.content.previews.map(\.range))
        let textView = pane.documentView
        textView.setSelectedRange(selection)
        for marked in composes ? ["k", "ka"] : [] {
          Self.mark(marked, in: textView)
        }
        textView.insertText("火", replacementRange: Self.noReplacement)
        #expect(recorder.unannounced.isEmpty && !textView.hasMarkedText())
        return [
          textView.string, "\(pane.content.previews.map(\.range))", "\(textView.selectedRange())",
        ]
      }
      #expect(outcomes[0] == outcomes[1], "seed \(seed), \(selection) in \(text.debugDescription)")
    }
  }

  /// An input method may name the text that it replaces, away from the insertion point.
  @Test(arguments: [
    (NSRange(location: 25, length: 0), "before\na one\na two\nb one\n火after"),
    (NSRange(location: 6, length: 0), "before火\na one\na two\nb one\nafter"),
    (NSRange(location: 6, length: 1), "before火a one\na two\nb one\nafter"),
    (NSRange(location: 4, length: 23), "befo火a one\na two\nb one\nter"),
  ])
  func composedTextStandsWhereTheInputMethodPutsIt(range: NSRange, text: String) {
    let (pane, window, recorder) = PreviewTests.pane()
    defer { window.close() }
    recorder.answerAround(pane.content.previews.map(\.range))
    let textView = pane.documentView
    textView.setSelectedRange(NSRange(location: 3, length: 0))
    textView.setMarkedText(
      "k", selectedRange: NSRange(location: 1, length: 0), replacementRange: range)
    Self.mark("ka", in: textView)
    textView.insertText("火", replacementRange: Self.noReplacement)
    #expect(textView.string == text)
    #expect(!textView.hasMarkedText() && recorder.unannounced.isEmpty)
  }

  /// Nothing of the selection can go; the text goes beside it, as typed text does.
  @Test func composingOverNothingButAPreviewLeavesThePreview() {
    let (pane, window, recorder) = PreviewTests.pane()
    defer { window.close() }
    recorder.answerAround(pane.content.previews.map(\.range))
    let textView = pane.documentView
    textView.setSelectedRange(NSRange(location: 7, length: 18))
    Self.mark("k", in: textView)
    Self.mark("ka", in: textView)
    textView.insertText("か", replacementRange: Self.noReplacement)
    #expect(textView.string == "before\na one\na two\nb one\nかafter")
    #expect(!textView.hasMarkedText())
    #expect(recorder.unannounced.isEmpty)
  }

  /// As with any other key, the first one shows the hidden rows and changes nothing.
  @Test func composingOverABarAndAPreviewOnlyAsksToExpandTheRun() {
    let (pane, window, recorder) = PreviewTests.pane(
      text: PreviewTests.text + "\nx\ny\nz\nend")
    defer { window.close() }
    let run = CollapsedRun(rows: 5..<8)
    let expansions = Expansions()
    pane.delegate = expansions
    pane.collapsedRuns = [run]
    recorder.answerAround(PreviewTests.previews.map(\.range))
    let textView = pane.documentView
    let text = textView.string
    textView.selectAll(nil)
    Self.mark("k", in: textView)
    #expect(textView.string == text)
    #expect(!textView.hasMarkedText())
    #expect(expansions.runs == [run])
    #expect(recorder.asked.isEmpty)
  }

  /// The editing delegate may refuse to replace the selection; the text and the selection stay, as
  /// if a key had been refused.
  @Test func refusedTextLeavesTheSelectionAndComposesNothing() {
    let (pane, window, recorder) = PreviewTests.pane()
    defer { window.close() }
    recorder.answer = { _ in [] }
    let textView = pane.documentView
    let selection = NSRange(location: 2, length: 25)
    textView.setSelectedRange(selection)
    Self.mark("k", in: textView)
    #expect(recorder.asked == [PaneEdit(range: 2..<27, text: "k")])
    #expect(textView.selectedRange() == selection)
    #expect(textView.string == PreviewTests.text)
    #expect(!textView.hasMarkedText())
  }

  static let noReplacement = NSRange(location: NSNotFound, length: 0)

  /// Marks `text` in `textView` as an input method does while it composes.
  static func mark(_ text: String, in textView: NSTextView) {
    textView.setMarkedText(
      text, selectedRange: NSRange(location: text.utf16.count, length: 0),
      replacementRange: noReplacement)
  }
}
