import Foundation
import MergeModel
import Testing

/// What the result writes with open conflicts, `ConflictFile` reads back as the sides of the merge.
struct ConflictRoundTripTests {
  static let labels = ConflictLabels(a: "feature", base: "a1b2c3d", b: "main")

  /// Merges where both sides have the same text in every block that is not a conflict, so that
  /// the text with all conflicts open holds each side whole.
  static let roundTrips: [(name: String, base: String?, a: String, b: String)] = [
    ("with a base", "u\nx\nv\ny\nw\n", "u\nxa\nv\nya\nw\n", "u\nxb\nv\nyb\nw\n"),
    ("without a base", nil, "u\na\nv\n", "u\nb\nv\n"),
    ("CRLF", "u\r\nx\r\nv\r\n", "u\r\na\r\nv\r\n", "u\r\nb\r\nv\r\n"),
    ("CRLF without a base", nil, "u\r\na\r\nv\r\n", "u\r\nb\r\nv\r\n"),
    ("no line ending at the end", "u\nx\nv", "u\na\nv", "u\nb\nv"),
    ("empty side", "u\nx\nv\n", "u\nv\n", "u\ny\nv\n"),
    ("empty side without a base", nil, "u\nv\n", "u\ny\nv\n"),
    ("conflicts at the start and the end", "x\nm\ny\n", "xa\nm\nya\n", "xb\nm\nyb\n"),
    ("only a conflict", nil, "a\n", "b\n"),
  ]

  @Test(arguments: roundTrips.indices)
  func whatTheResultWritesWithOpenConflictsReadsBackAsItsSides(index: Int) async throws {
    let trip = Self.roundTrips[index]
    let session = try await merge(base: trip.base, a: trip.a, b: trip.b)
    // Without a base, lines both sides share count as changed alike.
    let kinds: [Block.Kind] = [.conflict, .unchanged, .changedInBoth]
    try #require(session.blocks.allSatisfy { kinds.contains($0.kind) })
    let document = ResultDocument(session: session)

    let exported = document.exportText(of: document.initialText, labels: Self.labels)
    let file = try ConflictFile(bytes: Data(exported.utf8))

    #expect(file.a.text == trip.a, Comment(rawValue: trip.name))
    #expect(file.b.text == trip.b, Comment(rawValue: trip.name))
    #expect(file.base?.text == trip.base, Comment(rawValue: trip.name))
  }

  @Test func resultInUTF16WithAByteOrderMarkReadsBackAsItsSides() async throws {
    func utf16(_ text: String) throws -> Data {
      var bytes = Data([0xFF, 0xFE])
      bytes.append(try #require(text.data(using: .utf16LittleEndian)))
      return bytes
    }
    let (a, b) = (try utf16("Grüße\na\nv\n"), try utf16("Grüße\nb\nv\n"))
    let session = try await Session.merge(
      base: nil, a: SourceFile(bytes: a, label: "a"), b: SourceFile(bytes: b, label: "b"),
      options: ComparisonOptions(mode: .exact))
    let document = ResultDocument(session: session)
    let format = ResultFormat(resultOf: session)

    let written = try format.encode(
      document.exportText(of: document.initialText, labels: Self.labels))
    let file = try ConflictFile(bytes: written)

    #expect(file.a == a)
    #expect(file.b == b)
  }

  /// Lines of a side that are markers of seven characters, of every kind, alone and with a name.
  static let markerLines = [
    "<<<<<<<", "<<<<<<< x", "|||||||", "||||||| x", "=======", "======= x", ">>>>>>>", ">>>>>>> x",
  ]

  /// Where a marker line stands in a merge whose blocks are each unchanged or a conflict.
  enum Place: CaseIterable {
    case a, b, base
  }

  /// The merge with `line` in the conflict of the side `place`, with line endings `lineEnding`.
  static func sides(holding line: String, in place: Place, lineEnding: String) -> (
    base: String?, a: String, b: String
  ) {
    let text = { (middle: String) in ["u", middle, "v", ""].joined(separator: lineEnding) }
    return switch place {
    case .a: (nil, text(line), text("b"))
    case .b: (text("x"), text("a"), text(line))
    case .base: (text(line), text("a"), text("b"))
    }
  }

  @Test(arguments: markerLines, [false, true])
  func lineOfASideThatIsAMarkerGetsLongerMarkersAroundItsConflict(
    line: String, crlf: Bool
  ) async throws {
    for place in Place.allCases {
      let trip = Self.sides(holding: line, in: place, lineEnding: crlf ? "\r\n" : "\n")
      let document = ResultDocument(session: try await merge(base: trip.base, a: trip.a, b: trip.b))

      let exported = document.exportText(of: document.initialText, labels: Self.labels)
      let file = try ConflictFile(bytes: Data(exported.utf8))

      let context = Comment(
        rawValue: "\(line.debugDescription) in \(place): \(exported.debugDescription)")
      #expect(exported.hasPrefix("u\(crlf ? "\r\n" : "\n")<<<<<<<< main"), context)
      #expect(file.a.text == trip.a, context)
      #expect(file.b.text == trip.b, context)
      #expect(file.base?.text == trip.base, context)
    }
  }

  @Test func sidesWithMarkersOfSevenAndEightCharactersGetMarkersOfNine() async throws {
    let (a, b) = ("u\n========\nv\n", "u\n=======\nv\n")
    let document = ResultDocument(session: try await merge(base: nil, a: a, b: b))

    let exported = document.exportText(of: document.initialText, labels: Self.labels)
    let file = try ConflictFile(bytes: Data(exported.utf8))

    #expect(exported.contains("\n=========\n"))
    #expect(file.a.text == a && file.b.text == b)
  }

  @Test func sidesWithoutMarkerLinesKeepMarkersOfSevenCharacters() async throws {
    let document = ResultDocument(
      session: try await merge(base: "u\nx\nv\n", a: "u\n======== a\nv\n", b: "u\n<<<<<<b\nv\n"))

    let exported = document.exportText(of: document.initialText, labels: Self.labels)

    #expect(
      exported
        == "u\n<<<<<<< main\n<<<<<<b\n||||||| a1b2c3d\nx\n=======\n======== a\n>>>>>>> feature\nv\n"
    )
  }

  /// A file whose markers are longer, as Git writes them with the attribute
  /// `conflict-marker-size`, reads back as the same sides once Seamerge wrote it.
  @Test func fileWithLongerMarkersReadsBackAfterItIsWrittenAgain() async throws {
    let original = "u\n<<<<<<<<< ours\nb\n=========\na\n>>>>>>>>> theirs\nv\n"
    let sides = try ConflictFile(bytes: Data(original.utf8))
    let session = try await Session.merge(
      base: nil, a: SourceFile(bytes: sides.a, label: "a"),
      b: SourceFile(bytes: sides.b, label: "b"),
      options: ComparisonOptions(mode: .exact))
    let document = ResultDocument(session: session)

    let exported = document.exportText(of: document.initialText, labels: Self.labels)
    let again = try ConflictFile(bytes: Data(exported.utf8))

    #expect(exported == "u\n<<<<<<< main\nb\n=======\na\n>>>>>>> feature\nv\n")
    #expect(again.a == sides.a && again.b == sides.b)
  }
}

extension Data {
  /// The bytes as UTF-8 text.
  fileprivate var text: String { String(decoding: self, as: UTF8.self) }
}
