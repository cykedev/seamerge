import Foundation
import SeamergeCLI
import SessionIPC
import Testing

/// The commands in the code blocks of the user guide that run the helper, each passed on as the
/// program the guide writes it for passes it: every one is an invocation the helper takes, with
/// the files and names in the roles the guide gives them.
@Suite("User guide", .timeLimit(.minutes(1)))
struct UserGuideTests {
  @Test func everyCommandOfTheGuideIsTakenByTheHelper() async throws {
    let commands = try GuideCommand.all(in: fileInRepository("Documentation/UserGuide.md"))
    #expect(
      commands.map { "\($0.section): \($0.form)" } == [
        "Opening a patch: patch", "Opening a patch: patch", "Opening a patch: patch",
        "Fork: merge", "Fork: diff", "Sourcetree: diff", "Sourcetree: merge", "Mercurial: merge",
        "Mercurial: diff", "Jujutsu: merge", "Jujutsu: diff", "Jujutsu: merge", "Subversion: diff",
        "Subversion: merge", "Perforce: diff", "Perforce: merge",
      ])
    try await withSandbox { sandbox in
      var app = try ScriptedApp(at: sandbox.socketURL) { request in
        if case .patch(let patch) = request, !patch.waitsForWindow { .open } else { .close(.saved) }
      }
      for command in commands {
        let arguments = try command.arguments(in: sandbox)
        let standardInput =
          command.readsStandardInput
          ? try Self.pipe(GuideCommand.patch) : StandardInput(.nullDevice)
        let result = await sandbox.run(arguments, standardInput: standardInput)
        #expect(result == CommandResult(exitStatus: 0), "\(command.section): \(arguments)")
        guard result.exitStatus == 0 else { continue }
        try command.expectRoles(in: try await app.nextRequest())
      }
      await app.stop()
    }
  }

  /// The guide quotes the help of the command word for word, as an indented block after the
  /// sentence that says so.
  @Test func guideQuotesTheHelpOfTheCommand() async throws {
    let guide = try String(
      contentsOf: fileInRepository("Documentation/UserGuide.md"), encoding: .utf8)
    let lines = guide.split(separator: "\n", omittingEmptySubsequences: false)
    let start = try #require(
      lines.firstIndex { $0.contains("The text is the output of `seamerge --help`:") })
    let block = lines[(start + 2)...].prefix { $0.isEmpty || $0.hasPrefix("    ") }
      .map { $0.dropFirst(4) }.joined(separator: "\n")
    try await withSandbox { sandbox in
      let result = await sandbox.run(["--help"])
      #expect(
        block.trimmingCharacters(in: .newlines)
          == result.output.trimmingCharacters(in: .newlines))
    }
  }

  /// Standard input from a pipe that holds `text` and then ends.
  private static func pipe(_ text: String) throws -> StandardInput {
    let pipe = Pipe()
    try pipe.fileHandleForWriting.write(contentsOf: Data(text.utf8))
    try pipe.fileHandleForWriting.close()
    return StandardInput(pipe.fileHandleForReading)
  }
}

/// A command of the user guide that runs the helper: the words after the helper, with the
/// variables of the program that runs it, such as `$LOCAL` or `$1`, in place of the files.
private struct GuideCommand {
  /// The heading of the part of the guide the command stands in.
  var section: String

  /// The words the helper gets.
  var words: [String]

  /// Whether the helper reads a patch from a pipe.
  var readsStandardInput = false

  /// The path of the helper in the app, as every entry of the guide names it.
  static let helper = "/Applications/Seamerge.app/Contents/Helpers/seamerge"

  /// A patch for the commands that open one.
  static let patch = """
    diff --git a/notes.txt b/notes.txt
    --- a/notes.txt
    +++ b/notes.txt
    @@ -1 +1 @@
    -first
    +1st

    """

  /// The form of the command: `merge`, `resolve`, `diff` or `patch`.
  var form: String {
    switch words.first {
    case "merge": "merge"
    case "resolve": "resolve"
    case "patch", nil: "patch"
    default: "diff"
    }
  }

  /// The words with a file of the sandbox for each variable and each patch they name; the value of
  /// a label stays as the guide writes it.
  func arguments(in sandbox: Sandbox) throws -> [String] {
    var arguments: [String] = []
    for (index, word) in words.enumerated() {
      let isLabel = index > 0 && words[index - 1].hasPrefix("--label-")
      if !isLabel, word.hasPrefix("$") {
        arguments.append(try sandbox.makeFile(Self.fileName(of: word)).path)
      } else if word.hasSuffix(".patch") {
        arguments.append(try sandbox.makeFile(word, text: Self.patch).path)
      } else {
        arguments.append(word)
      }
    }
    return arguments
  }

  /// Checks that the files and names of the command reach the app in their roles.
  func expectRoles(in request: SessionRequest) throws {
    let place = "\(section): \(words)"
    switch request {
    case .merge(let merge):
      #expect(merge.local.lastPathComponent == fileName(after: "--local"), "\(place)")
      #expect(merge.remote.lastPathComponent == fileName(after: "--remote"), "\(place)")
      #expect(merge.output.lastPathComponent == fileName(after: "--output"), "\(place)")
      #expect(merge.base?.lastPathComponent == fileName(after: "--base"), "\(place)")
      for (option, side) in [
        ("--label-base", merge.context.base), ("--label-local", merge.context.local),
        ("--label-remote", merge.context.remote),
      ] {
        if let label = value(after: option) {
          #expect(side.name == .reference(label), "\(place): \(option)")
        }
      }
      #expect(form == "merge", "\(place)")
    case .diff(let diff):
      let files = words.suffix(2).map(Self.fileName(of:))
      #expect([diff.left.lastPathComponent, diff.right.lastPathComponent] == files, "\(place)")
      #expect(diff.leftLabel == value(after: "--label-left"), "\(place)")
      #expect(diff.rightLabel == value(after: "--label-right"), "\(place)")
      #expect(form == "diff", "\(place)")
    case .patch(let patch):
      #expect(patch.waitsForWindow == words.contains("--wait"), "\(place)")
      #expect(form == "patch", "\(place)")
    case .resolve(let resolve):
      #expect(resolve.file.lastPathComponent == words.last.map(Self.fileName(of:)), "\(place)")
      #expect(form == "resolve", "\(place)")
    case .folders:
      Issue.record("\(place) compares two folders")
    }
  }

  private func value(after option: String) -> String? {
    words.firstIndex(of: option).flatMap { $0 + 1 < words.count ? words[$0 + 1] : nil }
  }

  private func fileName(after option: String) -> String? {
    value(after: option).map(Self.fileName(of:))
  }

  private static func fileName(of word: String) -> String {
    word.hasPrefix("$") ? word.filter { $0.isLetter || $0.isNumber } : word
  }
}

extension GuideCommand {
  /// The commands in the code blocks of the guide at `url`, in their order.
  static func all(in url: URL) throws -> [GuideCommand] {
    var commands: [GuideCommand] = []
    var section = ""
    var block: (language: String, lines: [String])?
    for line in try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n") {
      if let open = block {
        if line.hasPrefix("```") {
          commands += try blockCommands(open.lines, language: open.language)
            .map { GuideCommand(section: section, words: $0.words, readsStandardInput: $0.pipe) }
          block = nil
        } else {
          block?.lines.append(line)
        }
      } else if line.hasPrefix("```") {
        block = (String(line.dropFirst(3)), [])
      } else if line.hasPrefix("#") {
        section = String(line.drop { $0 == "#" }).trimmingCharacters(in: .whitespaces)
      }
    }
    return commands
  }

  /// The words after the helper of each command in a code block, and whether a pipe feeds it.
  ///
  /// Each program has its own way to name the helper and its words: Jujutsu a table with the
  /// program and arrays of words, Mercurial keys beside the one that names the helper, Fork and
  /// Sourcetree a line of arguments below the one that names it, and a shell the command itself.
  private static func blockCommands(
    _ lines: [String], language: String
  ) throws -> [(words: [String], pipe: Bool)] {
    if language == "toml" {
      return try tableCommands(lines).map { ($0, false) }
    }
    let settings = lines.compactMap(setting(in:))
    if let tool = settings.first(where: { $0.key.hasSuffix(".executable") && $0.value == helper }) {
      let prefix = tool.key.dropLast(".executable".count)
      return settings.filter { ["\(prefix).args", "\(prefix).diffargs"].contains($0.key) }
        .map { (shellWords($0.value), false) }
    }
    if lines.contains(where: { $0.hasPrefix("Arguments:") }) {
      return zip(lines, lines.dropFirst()).compactMap { line, next in
        guard line.split(separator: ":", maxSplits: 1).last?.trimmed == helper,
          next.hasPrefix("Arguments:")
        else { return nil }
        return (shellWords(String(next.dropFirst("Arguments:".count))), false)
      }
    }
    return shellCommands(lines)
  }

  /// The arrays of words of the tables whose program is the helper; an empty array runs nothing.
  private static func tableCommands(_ lines: [String]) throws -> [[String]] {
    var commands: [[String]] = []
    var program: String?
    var arrays: [[String]] = []
    var pendingArray: String?
    func endTable() {
      if program == helper { commands += arrays.filter { !$0.isEmpty } }
      program = nil
      arrays = []
    }
    for line in lines {
      if let pending = pendingArray {
        pendingArray = pending + line
      } else if line.hasPrefix("[") {
        endTable()
      } else if let setting = setting(in: line) {
        if setting.key == "program" {
          program = try JSONDecoder().decode(String.self, from: Data(setting.value.utf8))
        } else if setting.key.hasSuffix("-args") {
          pendingArray = setting.value
        }
      }
      if let array = pendingArray, array.contains("]") {
        arrays.append(try JSONDecoder().decode([String].self, from: Data(array.utf8)))
        pendingArray = nil
      }
    }
    endTable()
    return commands
  }

  /// The commands of a shell that run the helper, by its path or by the name of the link in
  /// `/usr/local/bin`, and the variables that name it with its first words, such as `P4DIFF`, to
  /// which the program adds the two files.
  private static func shellCommands(_ lines: [String]) -> [(words: [String], pipe: Bool)] {
    var commands: [(words: [String], pipe: Bool)] = []
    var logicalLine = ""
    for line in lines where !line.hasPrefix("#") {
      if line.hasSuffix("\\") {
        logicalLine += line.dropLast() + " "
        continue
      }
      let words = shellWords(logicalLine + line)
      logicalLine = ""
      if let index = words.firstIndex(where: { $0 == helper || $0 == "seamerge" }) {
        commands.append(
          (Array(words[(index + 1)...]), index > 0 && words[index - 1] == "|"))
      } else if let value = words.first?.split(separator: "=", maxSplits: 1).last,
        value.hasPrefix(helper + " ")
      {
        commands.append((Array(shellWords(String(value)).dropFirst()) + ["$1", "$2"], false))
      }
    }
    return commands
  }

  /// The key and the value of a line `key = value`.
  private static func setting(in line: String) -> (key: String, value: String)? {
    let parts = line.split(separator: "=", maxSplits: 1)
    guard parts.count == 2 else { return nil }
    return (parts[0].trimmed, parts[1].trimmed)
  }

  /// The words of `line` as a POSIX shell splits it, without expanding variables, which keep
  /// their `$`.
  private static func shellWords(_ line: String) -> [String] {
    var words: [String] = []
    var word: String?
    var quote: Character?
    var isEscaped = false
    for character in line {
      if isEscaped {
        word = (word ?? "") + String(character)
        isEscaped = false
      } else if character == "\\", quote != "'" {
        isEscaped = true
      } else if let open = quote {
        if character == open { quote = nil } else { word = (word ?? "") + String(character) }
      } else if character == "'" || character == "\"" {
        quote = character
        word = word ?? ""
      } else if character.isWhitespace {
        if let finished = word { words.append(finished) }
        word = nil
      } else {
        word = (word ?? "") + String(character)
      }
    }
    if let finished = word { words.append(finished) }
    return words
  }
}

extension StringProtocol {
  /// The text without spaces at either end.
  fileprivate var trimmed: String { trimmingCharacters(in: .whitespaces) }
}
