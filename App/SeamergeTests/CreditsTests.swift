import AppKit
import Testing

/// The credits that the about window shows: the licenses of all code in the app word for word,
/// a section for each part, and a setting that follows the system.
///
/// Every test reads the credits from the built app, so that it checks what ships rather than a
/// copy. The licenses come from their sources: the license of the Perforce code in the
/// repository, and the license of each package that `Package.resolved` names from its checkout,
/// which Xcode keeps next to the built products.
@MainActor
struct CreditsTests {
  @Test func creditsHoldTheLicenseOfThePerforceCodeWordForWordInItsSection() throws {
    let license = try String(
      contentsOf: Self.repository.appending(
        path: "Packages/MergeEngine/Sources/CMergeEngine/Vendor/Perforce/LICENSE"),
      encoding: .utf8)
    // The license file is written as a comment block; the marks are not part of the text.
    let text = license.split(separator: "\n", omittingEmptySubsequences: false)
      .map { $0.hasPrefix("#") ? $0.dropFirst() : $0 }.joined(separator: "\n")

    let section = try Self.section("Perforce Helix Core")
    #expect(Self.words(of: section).contains(Self.words(of: text)))
  }

  @Test func creditsHoldTheLicenseOfEachResolvedPackageWordForWordInItsSection() throws {
    let checkouts = try Self.checkouts()

    for package in try Self.resolvedPackages() {
      let checkout = checkouts.appending(path: package.name)
      try #require(
        FileManager.default.fileExists(atPath: checkout.path),
        "No checkout of \(package.name) at \(checkout.path)")
      let head = try String(contentsOf: checkout.appending(path: ".git/HEAD"), encoding: .utf8)
      try #require(
        head.trimmingCharacters(in: .whitespacesAndNewlines) == package.revision,
        "The checkout of \(package.name) is not at the revision in Package.resolved")
      let license = try String(contentsOf: checkout.appending(path: "LICENSE"), encoding: .utf8)
      let section = try Self.section(package.name)
      #expect(
        Self.words(of: section).contains(Self.words(of: license)), "License of \(package.name)")
    }
  }

  @Test func creditsHaveASectionForSeamergeThePerforceCodeAndEachResolvedPackage() throws {
    let packages = try Self.resolvedPackages().map(\.name)
    #expect(try Self.sections().map(\.heading) == ["Seamerge", "Perforce Helix Core"] + packages)
  }

  @Test func creditsAreSetInTheSystemFontWithoutAFixedColor() throws {
    let credits = try Self.credits()
    let regular = NSFont.systemFont(ofSize: 11)
    let bold = NSFont.boldSystemFont(ofSize: 11)
    let whole = NSRange(location: 0, length: credits.length)

    credits.enumerateAttribute(.font, in: whole) { font, range, _ in
      let font = font as? NSFont
      #expect(font == regular || font == bold, "Font at \(range): \(String(describing: font))")
    }
    credits.enumerateAttribute(.foregroundColor, in: whole) { color, range, _ in
      guard let color = color as? NSColor else { return }
      #expect(color.type == .catalog, "Fixed color at \(range): \(color)")
    }
  }

  /// A package that `Package.resolved` pins.
  private struct ResolvedPackage {
    /// The name of its repository, which is also the name of its checkout.
    let name: String
    let revision: String
  }

  /// The root of the repository.
  private static let repository = URL(filePath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

  /// The text of `text` as its words, separated by single spaces, so that line breaks and
  /// indentation do not count.
  private static func words(of text: String) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  /// The app that the scheme builds next to the tests.
  private static func builtApp() throws -> URL {
    let app = Bundle(for: AppDelegate.self).bundleURL.deletingLastPathComponent()
      .appending(path: "Seamerge.app")
    try #require(FileManager.default.fileExists(atPath: app.path), "No app at \(app.path)")
    return app
  }

  /// The sections of the credits: each heading, a paragraph set in bold throughout, with the
  /// text up to the next heading.
  private static func sections() throws -> [(heading: String, text: String)] {
    let credits = try credits()
    var sections: [(heading: String, text: String)] = []
    let text = credits.string as NSString
    text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: .byParagraphs)
    { paragraph, range, _, _ in
      guard let paragraph, range.length > 0 else { return }
      var bold = true
      credits.enumerateAttribute(.font, in: range) { font, _, stop in
        if (font as? NSFont)?.fontDescriptor.symbolicTraits.contains(.bold) != true {
          bold = false
          stop.pointee = true
        }
      }
      if bold {
        sections.append((paragraph, ""))
      } else if !sections.isEmpty {
        sections[sections.count - 1].text += paragraph + "\n"
      }
    }
    return sections
  }

  /// The text of the section under `heading`.
  private static func section(_ heading: String) throws -> String {
    let section = try #require(
      sections().first { $0.heading == heading }, "No section \(heading) in the credits")
    return section.text
  }

  /// The credits in the built app.
  private static func credits() throws -> NSAttributedString {
    try NSAttributedString(
      url: builtApp().appending(path: "Contents/Resources/Credits.rtf"), options: [:],
      documentAttributes: nil)
  }

  /// The folder in which Xcode checks out the packages: next to `Build/Products/<configuration>`
  /// in the derived data of the project.
  private static func checkouts() throws -> URL {
    let folder = try builtApp().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "SourcePackages/checkouts")
    try #require(
      FileManager.default.fileExists(atPath: folder.path),
      "No checkouts of packages at \(folder.path); the derived data has another layout")
    return folder
  }

  /// The packages that `Package.resolved` of the project pins.
  private static func resolvedPackages() throws -> [ResolvedPackage] {
    struct Resolved: Decodable {
      struct Pin: Decodable {
        struct State: Decodable { let revision: String }
        let location: URL
        let state: State
      }
      let pins: [Pin]
    }
    let file = repository.appending(
      path: "App/Seamerge.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved")
    return try JSONDecoder().decode(Resolved.self, from: Data(contentsOf: file)).pins.map {
      ResolvedPackage(
        name: $0.location.deletingPathExtension().lastPathComponent, revision: $0.state.revision)
    }
  }
}
