import AppKit
import GitSupport
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// Pictures of files shown as something else than what they open as, for the review.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ShowAsPicturesTests {
  /// A file of settings before and after an edit that puts a no-break space into a line, which looks
  /// the same as before.
  private static func settings() async throws -> Session {
    var old = """
      # Weather stations
      [display]
      units = metric
      refresh = 300
      title = Kahler Asten
      theme = system

      [stations]

      """.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    old += (1...40).map { "station.\($0) = https://weather.example/v1/stations/\($0)" }
    var new = old
    new[3] = "refresh = 120"
    new[4] = "title = Kahler\u{A0}Asten"
    new[30] = "station.23 = https://weather.example/v2/stations/23"
    return try await SampleDiffs.diff(
      old: old.joined(separator: "\n"), new: new.joined(separator: "\n"),
      label: "Config/stations.ini")
  }

  private static func context(_ path: String) -> SessionContext {
    SessionContext(
      difftool: DifftoolContext(
        path: path, leftRole: .before, rightRole: .workingCopy,
        filePosition: FilePosition(number: 3, count: 12)))
  }

  /// The use case of two lines that look the same: the lines, their bytes, and the lines again.
  @Test(arguments: Look.all)
  func linesThatLookTheSameArePictured(look: Look) async throws {
    let controller = try Windows.controller(
      for: try await Self.settings(), context: Self.context("Config/stations.ini"),
      options: Self.options(look), window: KeySessionWindow())
    let window = try #require(controller.window)
    defer { window.close() }
    try draw(controller, look: look, named: "show-as-1-text-\(look.name)")
    try await controller.choose(.hex)
    try draw(controller, look: look, named: "show-as-2-hex-\(look.name)")
    try await controller.choose(.text)
    try draw(controller, look: look, named: "show-as-3-text-again-\(look.name)")
  }

  @Test(arguments: [Look.light, .dark])
  func smallestWindowIsPictured(look: Look) async throws {
    let controller = try Windows.controller(
      for: try await Self.settings(), context: Self.context("Config/stations.ini"),
      options: Self.options(look))
    let window = try #require(controller.window)
    defer { window.close() }
    try await controller.choose(.hex)
    try draw(
      controller, look: look, size: window.contentMinSize,
      named: "show-as-hex-smallest-\(look.name)")
  }

  /// The use case of a text with a NUL byte: the bytes with the reason above them, then the text.
  @Test(arguments: Look.all)
  func textWithANULByteIsPictured(look: Look) async throws {
    let old = (1...60).map { "station \($0): ok" }.joined(separator: "\n")
    let new = old.replacing("station 30: ok", with: "station 30:\0ok")
    let controller = try await BinaryFiles.window(
      of: try BinaryFiles.comparison(
        old: Data(old.utf8), new: Data(new.utf8), label: "Logs/stations.log"),
      context: Self.context("Logs/stations.log"), options: Self.options(look))
    let window = try #require(controller.window)
    defer { window.close() }
    try draw(controller, look: look, named: "hex-nul-1-bytes-\(look.name)")
    try draw(
      controller, look: look, size: window.contentMinSize,
      named: "hex-nul-smallest-\(look.name)")
    try await controller.choose(.text)
    try draw(controller, look: look, named: "hex-nul-2-text-\(look.name)")
  }

  /// The choice of the view in the footer beside images.
  @Test(arguments: [Look.light, .dark])
  func imageIsPicturedWithItsChoice(look: Look) async throws {
    let (old, new) = try SampleImages.pair(in: try SampleImages.folder())
    let controller = try await SampleImages.controller(old: old, new: new)
    let window = try #require(controller.window)
    defer { window.close() }
    await controller.phase.images?.waitForComparison()
    try draw(controller, look: look, named: "show-as-image-\(look.name)")
    try draw(
      controller, look: look, size: window.contentMinSize,
      named: "show-as-image-smallest-\(look.name)")
  }

  private static func options(_ look: Look) -> DisplayOptions {
    DisplayOptions(increasesContrast: look.increasesContrast, reducesMotion: true)
  }

  /// Draws the window of `controller` in `look` at `size`.
  private func draw(
    _ controller: SessionWindowController, look: Look,
    size: CGSize = CGSize(width: 1280, height: 640), named name: String
  ) throws {
    let window = try #require(controller.window)
    Rendering.prepare(window, size: size, appearance: look.appearance)
    controller.layout.placeDividers()
    controller.stateDidChange()
    window.contentView?.layoutSubtreeIfNeeded()
    try Rendering.write(Rendering.bitmap(of: window), named: name)
  }
}
