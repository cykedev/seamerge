import Foundation
import MergeModel
import Testing

/// Lines taken in part when the comparison changes, the files reload, or work is kept and
/// restored.
struct TakenLinesWorkTests {
  /// The import lists of ``SelectedLinesTests`` with lines 1 and 3 of B, then line 0 of A taken.
  static func takenInPart() async throws -> (buffer: ResultBuffer, conflict: Block) {
    var buffer = try await SelectedLinesTests.imports()
    let conflict = try SelectedLinesTests.conflict(in: buffer)
    buffer.perform(buffer.document.planUsingLines([conflict: [1, 3]], of: .b))
    buffer.perform(buffer.document.planUsingLines([conflict: [0]], of: .a))
    try #require(buffer.text(of: conflict) == "import b2\nimport d2\nimport a1\n")
    return (buffer, conflict)
  }

  @Test func switchingTheModeKeepsTheLinesTaken() async throws {
    var (buffer, conflict) = try await Self.takenInPart()
    let lenient = try await buffer.document.session.recomputed(
      options: ComparisonOptions(mode: .ignoreWhitespaceAmount))

    let switched = buffer.document.planSwitching(to: lenient, text: buffer.text)
    buffer.perform(switched.plan)

    #expect(switched.discardedDecisionCount == 0)
    let moved = try SelectedLinesTests.conflict(in: buffer)
    #expect(buffer.text(of: moved) == "import b2\nimport d2\nimport a1\n")
    #expect(buffer.document.takenLines(of: .b, in: moved) == [1, 3])
    #expect(buffer.document.takenLines(of: .a, in: moved) == [0])
    buffer.undo()
    #expect(buffer.document.takenLines(of: .b, in: conflict) == [1, 3])
  }

  @Test func switchingToAModeThatSplitsTheLinesOtherwiseDiscardsTheLinesTaken() async throws {
    // Outside the exact mode a CR without LF ends a line, so A has two lines in the conflict.
    let lenient = try await merge(
      base: "top\nx\ry\nend\n", a: "top\na1\ra2\nend\n", b: "top\nb1\rb2\nend\n",
      mode: .ignoreLineEndings)
    var buffer = ResultBuffer(lenient)
    let conflict = try SelectedLinesTests.conflict(in: buffer)
    try #require(conflict.lines(in: .a).count == 2)
    buffer.perform(buffer.document.planUsingLines([conflict: [0]], of: .a))
    let exact = try await lenient.recomputed(options: ComparisonOptions(mode: .exact))
    let exactConflict = try #require(exact.blocks.first { $0.kind == .conflict })
    try #require(exactConflict.lines(in: .a).count == 1)
    // The block has the same bytes in both modes: a choice of the whole side moves.
    var whole = ResultBuffer(lenient)
    whole.perform(whole.document.planChoosing([.a], in: conflict))
    #expect(whole.document.planSwitching(to: exact, text: whole.text).discardedDecisionCount == 0)

    let switched = buffer.document.planSwitching(to: exact, text: buffer.text)
    buffer.perform(switched.plan)

    #expect(switched.discardedDecisionCount == 1)
    #expect(buffer.document.openConflictCount == 1)
    buffer.checkInvariants()
  }

  @Test func reloadingKeepsTheLinesTakenWhereTheBlockStays() async throws {
    var (buffer, _) = try await Self.takenInPart()

    let reload = buffer.document.planReloading(
      to: try await merge(
        base: SelectedLinesTests.importsBase, a: "new\n" + SelectedLinesTests.importsA,
        b: SelectedLinesTests.importsB),
      text: buffer.text)
    buffer.perform(reload.plan)

    #expect(reload.discardedDecisionCount == 0)
    let moved = try SelectedLinesTests.conflict(in: buffer)
    #expect(buffer.text(of: moved) == "import b2\nimport d2\nimport a1\n")
    #expect(buffer.document.segment(for: moved).state == .chosen)
  }

  @Test func reloadingAChangedBlockDiscardsTheLinesTakenAndCountsThem() async throws {
    var (buffer, _) = try await Self.takenInPart()
    let changedB = SelectedLinesTests.importsB.replacingOccurrences(of: "d2", with: "d3")

    let reload = buffer.document.planReloading(
      to: try await merge(
        base: SelectedLinesTests.importsBase, a: SelectedLinesTests.importsA, b: changedB),
      text: buffer.text)
    buffer.perform(reload.plan)

    #expect(reload.discardedDecisionCount == 1)
    #expect(buffer.document.openConflictCount == 1)
  }

  @Test func workWithoutLinesTakenInPartIsWrittenInTheFirstFormatVersion() async throws {
    var buffer = try await SelectedLinesTests.imports()
    let conflict = try SelectedLinesTests.conflict(in: buffer)
    buffer.perform(buffer.document.planUsingLines([conflict: [0, 1, 2, 3, 4]], of: .a))
    let work = try #require(try buffer.capturedWork())

    let object = try MergeWorkTests.object(of: work)

    #expect(object["formatVersion"] as? Int == 1)
    let segments = try #require(object["segments"] as? [[String: Any]])
    #expect(segments.allSatisfy { $0["lines"] == nil })
  }

  @Test func workWithLinesTakenInPartIsWrittenInTheSecondVersionAndComesBackWhole() async throws {
    let (buffer, conflict) = try await Self.takenInPart()
    let work = try #require(try buffer.capturedWork(currentBlock: conflict))

    let object = try MergeWorkTests.object(of: work)
    #expect(object["formatVersion"] as? Int == 2)
    let segments = try #require(object["segments"] as? [[String: Any]])
    let lines = try #require(segments[conflict.id]["lines"] as? [String: [[Int]]])
    #expect(lines == ["b": [[1, 2], [3, 4]], "a": [[0, 1]]])
    #expect(segments[conflict.id]["sources"] as? [String] == ["b", "a"])

    let (restored, restoration) = try ResultBuffer.restoring(
      work, into: buffer.document.session)
    #expect(restoration.restartedBlockCount == 0)
    #expect(restored.text == buffer.text)
    #expect(restored.document.segments == buffer.document.segments)
  }

  @Test func workRestoredByPlaceKeepsTheLinesTaken() async throws {
    let (buffer, conflict) = try await Self.takenInPart()
    let work = try #require(try buffer.capturedWork())
    // Another fingerprint, as after another version of the engine.
    let moved = try MergeWorkTests.decoding(work) {
      $0["blocks"] = String(repeating: "0", count: 64)
    }

    let (restored, restoration) = try ResultBuffer.restoring(
      moved, into: buffer.document.session)

    #expect(restoration.restartedBlockCount == 0)
    #expect(restored.text(of: conflict) == "import b2\nimport d2\nimport a1\n")
    #expect(restored.document.takenLines(of: .b, in: conflict) == [1, 3])
  }

  @Test func savedVersionsOfBothFormatsAreRead() async throws {
    let (buffer, conflict) = try await Self.takenInPart()
    let saved = try SavedImports(of: buffer)
    let session = buffer.document.session

    // As 1.1.0 writes it: B for the conflict, the cursor in it.
    let first = try saved.work(version: 1, text: SelectedLinesTests.fiveLinesOfB)
    let (fromFirst, firstRestoration) = try ResultBuffer.restoring(first, into: session)
    #expect(firstRestoration.restartedBlockCount == 0)
    #expect(firstRestoration.currentBlock == conflict)
    #expect(fromFirst.text(of: conflict) == SelectedLinesTests.fiveLinesOfB)
    #expect(fromFirst.document.takenLines(of: .b, in: conflict) == nil)

    let second = try saved.work(
      version: 2, text: "import b2\nimport d2\n", lines: #"{"b":[[1,2],[3,4]]}"#)
    let (fromSecond, _) = try ResultBuffer.restoring(second, into: session)
    #expect(fromSecond.text(of: conflict) == "import b2\nimport d2\n")
    #expect(fromSecond.document.takenLines(of: .b, in: conflict) == [1, 3])
  }

  @Test func linesTakenInTheFirstFormatVersionOrOutOfOrderAreNotRead() async throws {
    let saved = try SavedImports(of: try await Self.takenInPart().buffer)
    func work(_ version: Int, _ lines: String) throws -> MergeWork {
      try saved.work(version: version, text: "import b2\nimport d2\n", lines: lines)
    }

    #expect(throws: DecodingError.self) { try work(1, #"{"b":[[1,2],[3,4]]}"#) }
    #expect(throws: DecodingError.self) { try work(2, #"{"b":[[3,4],[1,2]]}"#) }
    #expect(throws: DecodingError.self) { try work(2, #"{"b":[[1,2],[2,4]]}"#) }
    #expect(throws: DecodingError.self) { try work(2, #"{"b":[[2,2]]}"#) }
    #expect(throws: DecodingError.self) { try work(2, #"{"b":[]}"#) }
    #expect(throws: DecodingError.self) { try work(2, #"{"c":[[1,2]]}"#) }
    #expect(throws: DecodingError.self) { try work(2, #"{"b":[[-1,2]]}"#) }
  }

  @Test func linesTakenThatTheBlockDoesNotHaveStartItAsLoaded() async throws {
    let (buffer, conflict) = try await Self.takenInPart()
    let saved = try SavedImports(of: buffer)

    for lines in [#"{"b":[[7,8]]}"#, #"{"b":[[0,5]]}"#, #"{"a":[[1,2]]}"#] {
      let work = try saved.work(version: 2, text: "import b2\nimport d2\n", lines: lines)
      let (restored, restoration) = try ResultBuffer.restoring(
        work, into: buffer.document.session)
      #expect(restoration.restartedBlockCount == 1, "\(lines)")
      #expect(restored.document.segment(for: conflict).state == .open, "\(lines)")
    }
  }
}

/// Work of the import lists written by hand, as a file holds it, in which the conflict takes B.
private struct SavedImports {
  /// The key of the merge.
  let key: String

  /// The fingerprint of its blocks.
  let blocks: String

  /// The bytes the conflict covers in base, A and B, as the file writes them.
  let bytes: String

  /// The parts of work captured from `buffer` that a file written by hand needs.
  init(of buffer: ResultBuffer) throws {
    let object = try MergeWorkTests.object(of: try #require(try buffer.capturedWork()))
    key = try #require(object["key"] as? String)
    blocks = try #require(object["blocks"] as? String)
    let conflict = try SelectedLinesTests.conflict(in: buffer)
    let segments = try #require(object["segments"] as? [[String: Any]])
    let ranges = try #require(segments[conflict.id]["bytes"] as? [[Int]])
    bytes = "[" + ranges.map { "[\($0[0]),\($0[1])]" }.joined(separator: ",") + "]"
  }

  /// The work of a file of format `version` whose conflict holds `text`, with `lines` as its
  /// lines taken in part, if any, and the cursor in the conflict.
  func work(version: Int, text: String, lines: String? = nil) throws -> MergeWork {
    let escaped = text.replacingOccurrences(of: "\n", with: "\\n")
    let taken = lines.map { #","lines":"# + $0 } ?? ""
    let json = """
      {"blocks":"\(blocks)","byteOrderMark":false,"currentBlock":{"bytes":\(bytes),"index":1},\
      "encoding":"utf8","formatVersion":\(version),"key":"\(key)","lineEnding":"lf",\
      "mode":"exact","savedAt":812345678,"segments":[{"length":4},{"bytes":\(bytes),\
      "length":\(text.utf16.count),"sources":["b"],"state":"chosen"\(taken)},{"length":4}],\
      "text":"top\\n\(escaped)end\\n"}
      """
    return try JSONDecoder().decode(MergeWork.self, from: Data(json.utf8))
  }
}
