/// What the arguments of the command ask for.
enum Invocation {
  /// A three-way merge: `seamerge merge …`.
  case merge(MergeArguments)

  /// A file with conflict markers to resolve in place: `seamerge resolve …`.
  case resolve(ResolveArguments)

  /// A comparison: `seamerge diff …`, or the short form `seamerge <old> <new>`.
  case diff(DiffArguments)

  /// A patch: `seamerge patch …`, or the short form `seamerge` with a patch on standard input.
  case patch(PatchArguments)

  /// No argument and no patch on standard input: the help, as for a wrong invocation.
  case usage

  /// `--help`.
  case help

  /// `--version`.
  case version

  /// Reads the arguments that follow the name of the command.
  ///
  /// An option takes the next argument as its value, even one that starts with a dash such as
  /// `--help`; after `--`, every argument is a file. Anywhere else, `--help` and `--version` win
  /// over every other argument, including wrong ones.
  ///
  /// - Parameter patchOnStandardInput: Whether standard input is a pipe or a file, which makes
  ///   the command without arguments read a patch from it.
  /// - Throws: ``CommandError`` with a usage case if the arguments do not form a valid invocation.
  init(arguments: [String], patchOnStandardInput: Bool) throws(CommandError) {
    guard let first = arguments.first else {
      self =
        patchOnStandardInput ? .patch(PatchArguments(file: nil, waitsForWindow: false)) : .usage
      return
    }
    let scanned =
      switch first {
      case "merge":
        Self.scan(
          arguments.dropFirst(), options: Option.merge, flags: Flag.merge, filesFollow: false)
      case "diff":
        Self.scan(
          arguments.dropFirst(), options: Option.diff, flags: Flag.diff, filesFollow: true)
      case "patch":
        Self.scan(arguments.dropFirst(), options: [], flags: Flag.patch, filesFollow: true)
      case "resolve":
        Self.scan(arguments.dropFirst(), options: [], flags: [], filesFollow: true)
      default:
        Self.scan(arguments[...], options: Option.diff, flags: Flag.diff, filesFollow: true)
      }
    if scanned.asksForHelp {
      self = .help
    } else if scanned.asksForVersion {
      self = .version
    } else if let error = scanned.firstError {
      throw error
    } else if first == "merge" {
      self = .merge(try MergeArguments(scanned))
    } else if first == "patch" {
      self = .patch(try PatchArguments(scanned))
    } else if first == "resolve" {
      self = .resolve(try ResolveArguments(scanned))
    } else {
      self = .diff(try DiffArguments(scanned))
    }
  }

  /// Splits arguments into the values of `options`, the `flags` given and the remaining
  /// operands.
  ///
  /// The scan goes on after a wrong argument, so that `--help` further on still counts.
  ///
  /// - Parameter filesFollow: Whether files follow the options, so that a file whose name starts
  ///   with a dash may be taken for an unknown option.
  private static func scan(
    _ arguments: ArraySlice<String>, options: [Option], flags: [Flag], filesFollow: Bool
  ) -> ScannedArguments {
    var scanned = ScannedArguments()
    var remaining = arguments.makeIterator()
    var acceptsOptions = true
    while let argument = remaining.next() {
      if !acceptsOptions || !argument.hasPrefix("-") || argument == "-" {
        scanned.operands.append(argument)
      } else if argument == "--" {
        acceptsOptions = false
      } else if argument == "--help" {
        scanned.asksForHelp = true
      } else if argument == "--version" {
        scanned.asksForVersion = true
      } else if let flag = flags.first(where: { $0.rawValue == argument }) {
        if !scanned.flags.insert(flag).inserted { scanned.record(.repeatedOption(argument)) }
      } else if let option = options.first(where: { $0.rawValue == argument }) {
        if let value = remaining.next() {
          if scanned.values[option] != nil { scanned.record(.repeatedOption(argument)) }
          scanned.values[option] = value
        } else {
          scanned.record(.missingValue(option: argument))
        }
      } else {
        scanned.record(filesFollow ? .unknownOptionOrFile(argument) : .unknownOption(argument))
      }
    }
    return scanned
  }
}

/// An option that takes a value.
enum Option: String {
  case base = "--base"
  case local = "--local"
  case remote = "--remote"
  case output = "--output"
  case baseLabel = "--label-base"
  case localLabel = "--label-local"
  case remoteLabel = "--label-remote"
  case path = "--path"
  case leftLabel = "--label-left"
  case rightLabel = "--label-right"

  /// The options of `seamerge merge`.
  static let merge: [Option] = [
    .base, .local, .remote, .output, .baseLabel, .localLabel, .remoteLabel,
  ]

  /// The options of `seamerge diff`.
  static let diff: [Option] = [.path, .leftLabel, .rightLabel]
}

/// An option that takes no value.
enum Flag: String {
  case fromGit = "--from-git"
  case collect = "--collect"
  case wait = "--wait"

  /// The flags of `seamerge merge`.
  static let merge: [Flag] = [.fromGit]

  /// The flags of `seamerge diff`.
  static let diff: [Flag] = [.collect]

  /// The flags of `seamerge patch`.
  static let patch: [Flag] = [.wait]
}

/// The arguments of one form of the command, split into option values and operands.
struct ScannedArguments {
  /// The value of each option that was given.
  var values: [Option: String] = [:]

  /// The flags that were given.
  var flags: Set<Flag> = []

  /// The arguments that are not options or their values, in their order.
  var operands: [String] = []

  /// Whether `--help` stands where an option may stand.
  var asksForHelp = false

  /// Whether `--version` stands where an option may stand.
  var asksForVersion = false

  /// The first thing wrong with the arguments, if any.
  private(set) var firstError: CommandError?

  /// Notes what is wrong, unless something before it was wrong already.
  mutating func record(_ error: CommandError) {
    if firstError == nil { firstError = error }
  }

  /// The value of an option that must be given.
  ///
  /// - Throws: ``CommandError/missingOption(_:)`` if it was not given.
  func requiredValue(of option: Option) throws(CommandError) -> String {
    guard let value = values[option] else { throw .missingOption(option.rawValue) }
    return value
  }
}

/// The arguments of `seamerge merge`, as they were given.
struct MergeArguments {
  /// The path of the common ancestor; `nil` or empty for a merge without one.
  var base: String?

  /// The path of `LOCAL`, shown on the right.
  var local: String

  /// The path of `REMOTE`, shown on the left.
  var remote: String

  /// The path the result is saved to.
  var output: String

  /// The name for the base given on the command line.
  var baseLabel: String?

  /// The name for `LOCAL` given on the command line.
  var localLabel: String?

  /// The name for `REMOTE` given on the command line.
  var remoteLabel: String?

  /// Whether Git runs the command and waits for it.
  var isFromGit: Bool

  fileprivate init(_ scanned: ScannedArguments) throws(CommandError) {
    if let operand = scanned.operands.first { throw .unexpectedArgument(operand) }
    isFromGit = scanned.flags.contains(.fromGit)
    base = scanned.values[.base]
    local = try scanned.requiredValue(of: .local)
    remote = try scanned.requiredValue(of: .remote)
    output = try scanned.requiredValue(of: .output)
    baseLabel = scanned.values[.baseLabel]
    localLabel = scanned.values[.localLabel]
    remoteLabel = scanned.values[.remoteLabel]
  }
}

/// The arguments of `seamerge diff`, as they were given.
struct DiffArguments {
  /// The path of the older file, shown on the left.
  var left: String

  /// The path of the newer file, shown on the right.
  var right: String

  /// The path to show for both files, such as the path of the file in the repository.
  var path: String?

  /// The name for the left file given on the command line.
  var leftLabel: String?

  /// The name for the right file given on the command line.
  var rightLabel: String?

  /// Whether the comparison may join the comparisons of the same run of Git in one window, and
  /// the command end as soon as the app has taken the files over.
  var isCollecting: Bool

  fileprivate init(_ scanned: ScannedArguments) throws(CommandError) {
    switch scanned.operands.count {
    case 0: throw .missingFiles
    case 1: throw .missingSecondFile(first: scanned.operands[0])
    case 2: break
    default: throw .unexpectedArgument(scanned.operands[2])
    }
    left = scanned.operands[0]
    right = scanned.operands[1]
    path = scanned.values[.path]
    leftLabel = scanned.values[.leftLabel]
    rightLabel = scanned.values[.rightLabel]
    isCollecting = scanned.flags.contains(.collect)
  }
}

/// The arguments of `seamerge patch`, as they were given.
struct PatchArguments {
  /// The path of the patch, or `nil` for standard input, which `-` names too.
  var file: String?

  /// Whether the command waits until the window closes, rather than ending once it shows.
  var waitsForWindow: Bool

  init(file: String?, waitsForWindow: Bool) {
    self.file = file
    self.waitsForWindow = waitsForWindow
  }

  fileprivate init(_ scanned: ScannedArguments) throws(CommandError) {
    if scanned.operands.count > 1 { throw .unexpectedArgument(scanned.operands[1]) }
    let file = scanned.operands.first
    self.init(file: file == "-" ? nil : file, waitsForWindow: scanned.flags.contains(.wait))
  }
}

/// The arguments of `seamerge resolve`, as they were given.
struct ResolveArguments {
  /// The path of the file with conflict markers.
  var file: String

  fileprivate init(_ scanned: ScannedArguments) throws(CommandError) {
    guard let file = scanned.operands.first else { throw .missingConflictFile }
    if scanned.operands.count > 1 { throw .unexpectedArgument(scanned.operands[1]) }
    self.file = file
  }
}
