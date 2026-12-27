public import Foundation
import GitSupport
public import SessionIPC
import TextBasics
import TextIO
import os

/// The `seamerge` command: hands a merge, a comparison, a patch or a file with conflict markers
/// to the app and ends with its outcome.
///
/// Git runs the command as its mergetool and difftool. The command checks the files, finds out
/// what Git is doing, opens the app, sends the session and waits until the user closes the window;
/// a comparison that may join the other files of its run in one window waits only until the app
/// has taken the files over. A patch is read and checked in full before the app opens, and the
/// command ends once its window shows unless told to wait for it. The markers of a file to resolve
/// are read in full before the app opens, so that a file without conflicts or with broken
/// markers ends without a window.
public struct SeamergeCommand: Sendable {
  /// The version `--version` prints.
  public var version: String

  /// Opens the app before the session is sent.
  public var appLauncher: any AppLauncher

  /// Sends the session to the app and waits for its outcome.
  public var client: SessionClient

  /// How long each command of Git may take that finds out what Git is doing; past it, the
  /// session goes without what the command would have told.
  public var gitTimeout: Duration

  /// Takes a line that the command makes for standard error while it still runs, such as which
  /// other copy of Seamerge answered, which must not wait until the window closes.
  public var writeNotice: @Sendable (String) -> Void

  /// Creates the command.
  ///
  /// - Parameters:
  ///   - version: The version `--version` prints.
  ///   - appLauncher: Opens the app before the session is sent.
  ///   - client: Sends the session to the app; by default, over the app's socket.
  ///   - gitTimeout: How long each command of Git may take that finds out what Git is doing.
  ///   - writeNotice: Takes a line that the command makes for standard error while it runs; by
  ///     default, the line goes to the standard error of the process.
  public init(
    version: String, appLauncher: any AppLauncher, client: SessionClient = SessionClient(),
    gitTimeout: Duration = .seconds(2), writeNotice: (@Sendable (String) -> Void)? = nil
  ) {
    self.version = version
    self.appLauncher = appLauncher
    self.client = client
    self.gitTimeout = gitTimeout
    self.writeNotice = writeNotice ?? { CommandResult(exitStatus: 0, errorOutput: $0).write() }
  }

  /// The command of the helper inside the app at `app`, of version `version` and build
  /// `buildNumber`, which opens the app with `appLauncher` and sends its sessions to the default
  /// socket, naming itself as that copy of Seamerge.
  public static func helper(
    version: String, buildNumber: String, app: URL, appLauncher: any AppLauncher
  ) -> SeamergeCommand {
    SeamergeCommand(
      version: version, appLauncher: appLauncher,
      client: SessionClient(
        tool: SeamergeCopy(version: version, buildNumber: buildNumber, app: app)))
  }

  /// Runs the command with `arguments` and returns what it writes and its exit status.
  ///
  /// The command waits until the user closes the window, which may take as long as the user wants.
  ///
  /// - Parameters:
  ///   - arguments: The arguments after the name of the command.
  ///   - standardInput: Where a patch comes from that no file names.
  ///   - workingDirectory: The directory relative paths are read from; Git starts the command at
  ///     the top of the working tree.
  ///   - environment: The environment the command runs in, which `git` inherits; for the helper,
  ///     the one that ``takeEnvironment()`` returns.
  public func run(
    _ arguments: [String],
    standardInput: StandardInput,
    workingDirectory: URL = .currentDirectory(),
    environment: [String: String]
  ) async -> CommandResult {
    do {
      let request: SessionRequest
      switch try Invocation(
        arguments: arguments, patchOnStandardInput: standardInput.kind == .pipeOrFile)
      {
      case .help:
        return CommandResult(exitStatus: 0, output: HelpText.text)
      case .usage:
        return CommandResult(exitStatus: 2, errorOutput: HelpText.text)
      case .version:
        return CommandResult(exitStatus: 0, output: "seamerge \(version)\n")
      case .merge(let merge):
        request = .merge(
          try self.request(for: merge, in: workingDirectory, environment: environment))
      case .resolve(let arguments):
        let file = try FileCheck.fileForTheApp(arguments.file, option: nil, in: workingDirectory)
        guard try Self.hasConflicts(in: file) else {
          let path = file.path(percentEncoded: false)
          return CommandResult(
            exitStatus: 0, errorLine: "'\(path)' has no conflict markers. Nothing to resolve.")
        }
        request = .resolve(
          try self.request(resolving: file, in: workingDirectory, environment: environment))
      case .diff(let diff):
        request = try self.request(for: diff, in: workingDirectory, environment: environment)
      case .patch(let arguments):
        guard
          let patch = try Self.patch(
            for: arguments, from: standardInput, in: workingDirectory)
        else {
          return CommandResult(exitStatus: 0, errorLine: "The patch has no changes.")
        }
        request = .patch(patch)
      }
      return CommandResult(exitStatus: try await perform(request))
    } catch {
      let reported = Self.pointingToResolve(error, in: workingDirectory)
      return CommandResult(exitStatus: reported.exitStatus, errorLine: reported.message)
    }
  }

  /// The largest file that a comparison of one file alone looks at for conflict markers, in
  /// bytes; a larger file gets the message without the hint.
  static let largestFileLookedAtForConflicts = 64 << 20

  /// `error`, or for a comparison of one file alone that holds whole conflicts, the error that
  /// names `seamerge resolve` for it, with the same exit status.
  ///
  /// Someone whom Git left with a conflict may well name the file alone; the command still only
  /// says what to do, and does not open the file as a merge in place of the comparison asked for.
  /// A name with a character that acts on the terminal gets no hint, since the hint would write
  /// the name as it is.
  private static func pointingToResolve(
    _ error: CommandError, in directory: URL
  ) -> CommandError {
    guard case .missingSecondFile(let first) = error,
      !first.unicodeScalars.contains(where: \.actsOnTheTerminal)
    else { return error }
    do {
      let file = try FileCheck.fileForTheApp(first, option: nil, in: directory)
      let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? .max
      guard size <= largestFileLookedAtForConflicts, try hasConflicts(in: file) else {
        return error
      }
      return .missingSecondFileBesideConflicts(first: first)
    } catch {
      // A file that cannot be read, or whose markers are broken, gets the message as before.
      return .missingSecondFile(first: first)
    }
  }

  /// Opens the app, sends `request` and returns the exit status of its outcome.
  ///
  /// A comparison that joins the window of the files before it in its run goes to the app
  /// without bringing it to the front again, as long as the app listens: the window is there,
  /// and the user may have gone on working elsewhere.
  private func perform(_ request: SessionRequest) async throws(CommandError) -> Int32 {
    if case .diff(let diff) = request, diff.origin != nil,
      let number = diff.context.filePosition?.number, number > 1
    {
      do {
        var joining = client
        joining.connectionTimeout = .zero
        let reply = try await joining.perform(request, whenAnswered: tellWhetherAnotherCopy)
        Logger.seamergeCLI.info("The session ended: \(String(describing: reply))")
        return reply.exitStatus
      } catch .serverUnreachable {
        Logger.seamergeCLI.info("The app does not listen; opening it")
      } catch .rejected(.quitting) {
        Logger.seamergeCLI.info("The app is quitting; opening it again once it has quit")
        try await waitUntilAppQuits()
      } catch {
        Logger.seamergeCLI.error("The session failed: \(String(describing: error))")
        throw CommandError(error, request: request)
      }
    }
    let reply = try await performOpeningTheApp(request)
    Logger.seamergeCLI.info("The session ended: \(String(describing: reply))")
    return reply.exitStatus
  }

  /// Opens the app and sends `request`, trying to connect until the timeout of the client has
  /// passed; opens the app again while it waits, and after a copy that was quitting has gone.
  ///
  /// A copy of the app that quits stops listening a moment before it has gone, and refuses
  /// sessions until then. Opening the app once more starts a new copy as soon as the old one has
  /// gone, so that the session gets its window instead of an error.
  private func performOpeningTheApp(_ request: SessionRequest) async throws(CommandError)
    -> SessionReply
  {
    try await openApp()
    let clock = ContinuousClock()
    var deadline = clock.now + client.connectionTimeout
    while true {
      var attempt = client
      attempt.connectionTimeout = min(Self.reopeningInterval, max(.zero, deadline - clock.now))
      do {
        return try await attempt.perform(request, whenAnswered: tellWhetherAnotherCopy)
      } catch .serverUnreachable where clock.now < deadline {
        try await openApp()
      } catch .rejected(.quitting) {
        Logger.seamergeCLI.info("The app is quitting; opening it again once it has quit")
        try await waitUntilAppQuits()
        try await openApp()
        deadline = clock.now + client.connectionTimeout
      } catch {
        Logger.seamergeCLI.error("The session failed: \(String(describing: error))")
        throw CommandError(error, request: request)
      }
    }
  }

  /// Says on standard error which copy of Seamerge answered if it is not the one the command
  /// belongs to; says nothing for a command that names no copy of its own.
  private func tellWhetherAnotherCopy(_ app: SeamergeCopy?) {
    guard let tool = client.tool, let line = OtherCopyNotice.line(app: app, tool: tool) else {
      return
    }
    Logger.seamergeCLI.notice("Another copy of Seamerge answered: \(line, privacy: .public)")
    writeNotice(line)
  }

  /// How long the command tries to connect before it opens the app again.
  private static let reopeningInterval = Duration.seconds(1)

  /// Waits until the copy of the app that quits has gone, at most for the timeout of the client.
  private func waitUntilAppQuits() async throws(CommandError) {
    guard await appLauncher.waitUntilAppQuits(within: client.connectionTimeout) else {
      Logger.seamergeCLI.error("The app did not quit in time")
      throw .appStillQuitting
    }
  }

  private func openApp() async throws(CommandError) {
    do {
      try await appLauncher.openApp()
    } catch {
      Logger.seamergeCLI.error("Cannot open the app: \(String(describing: error))")
      throw .appNotOpened(reason: error.localizedDescription)
    }
  }

  /// Reads and checks the patch that `arguments` name, from a file or from `standardInput`; `nil`
  /// for a patch without changes, for which no window opens.
  private static func patch(
    for arguments: PatchArguments, from standardInput: StandardInput, in directory: URL
  ) throws(CommandError) -> SessionRequest.Patch? {
    let limit = SessionRequest.Patch.maximumByteCount
    var fileName: String?
    let read: Data?
    if let path = arguments.file {
      let url = try FileCheck.readableFile(path, option: nil, in: directory)
      fileName = url.lastPathComponent
      do {
        let handle = try FileHandle(forReadingFrom: url)
        defer {
          do {
            try handle.close()
          } catch {
            Logger.seamergeCLI.notice("Cannot close the patch: \(String(describing: error))")
          }
        }
        read = try handle.readToEnd(atMost: limit)
      } catch {
        throw .fileNotReadable(path: url.path(percentEncoded: false))
      }
    } else {
      do {
        read = try standardInput.readAll(atMost: limit)
      } catch {
        throw .standardInputNotReadable(reason: error.localizedDescription)
      }
    }
    guard let text = read else { throw .patchTooLarge }
    let patch: Patch
    do {
      patch = try Patch(reading: text)
    } catch {
      throw .unreadablePatch(error, fileName: fileName)
    }
    guard !patch.files.isEmpty else { return nil }
    return SessionRequest.Patch(
      text: text, fileName: fileName, waitsForWindow: arguments.waitsForWindow)
  }

  /// Whether the file at `url` holds conflicts whose markers the app can read, which it reads in
  /// one pass; a file that is not text has none.
  ///
  /// - Throws: ``CommandError/fileNotReadable(path:)`` if the file cannot be read,
  ///   ``CommandError/malformedConflictMarkers(_:path:)`` if its markers do not set apart whole
  ///   conflicts.
  private static func hasConflicts(in url: URL) throws(CommandError) -> Bool {
    let path = url.path(percentEncoded: false)
    let loaded: LoadedFile
    do {
      loaded = try LoadedFile(contentsOf: url)
    } catch {
      throw .fileNotReadable(path: path)
    }
    guard case .text(let text) = loaded.content else { return false }
    let markup = text.utf8.withUnsafeBytes { raw -> Result<ConflictMarkup, ConflictMarkupError> in
      do throws(ConflictMarkupError) {
        return .success(try ConflictMarkup(utf8: raw.bindMemory(to: UInt8.self)))
      } catch {
        return .failure(error)
      }
    }
    do {
      return try !markup.get().conflicts.isEmpty
    } catch {
      throw .malformedConflictMarkers(error, path: path)
    }
  }

  /// The session that resolves the conflicts in `file`, which may lie in another repository than
  /// `directory`, where the command runs, or `directory` in none.
  private func request(
    resolving file: URL, in directory: URL, environment: [String: String]
  ) throws(CommandError) -> SessionRequest.Resolve {
    let checkedFile = try FileCheck.linkFreeFile(file)
    // Git reads the paths of a repository that the environment names from the folder it runs in.
    let isRepositoryNamed = ["GIT_DIR", "GIT_WORK_TREE"].contains { environment[$0] != nil }
    let detected = GitContext.detect(
      workingDirectory: isRepositoryNamed ? directory : checkedFile.deletingLastPathComponent(),
      mergedFile: file, git: Git(environment: environment, timeout: gitTimeout))
    return SessionRequest.Resolve(
      file: file, checkedFile: checkedFile, context: SessionRequest.MergeContext(detected))
  }

  private func request(
    for arguments: MergeArguments, in directory: URL, environment: [String: String]
  ) throws(CommandError) -> SessionRequest.Merge {
    let remote = try FileCheck.fileForTheApp(arguments.remote, option: .remote, in: directory)
    let local = try FileCheck.fileForTheApp(arguments.local, option: .local, in: directory)
    var base = try FileCheck.base(arguments.base, in: directory)
    let output = try FileCheck.outputFile(arguments.output, in: directory)
    let detected = GitContext.detect(
      workingDirectory: directory, mergedFile: output,
      git: Git(environment: environment, timeout: gitTimeout))
    if !detected.hasCommonAncestor {
      // Git hands over an empty file as the base of a file both sides added.
      Logger.seamergeCLI.info("The file has no common ancestor; merging without a base")
      base = nil
    }
    var context = SessionRequest.MergeContext(detected)
    if let label = arguments.remoteLabel { context.remote.name = .reference(label) }
    if let label = arguments.localLabel { context.local.name = .reference(label) }
    if let label = arguments.baseLabel { context.base.name = .reference(label) }
    return SessionRequest.Merge(
      base: base, local: local, remote: remote, output: output, context: context,
      isRunByGit: arguments.isFromGit)
  }

  private func request(
    for arguments: DiffArguments, in directory: URL, environment: [String: String]
  ) throws(CommandError) -> SessionRequest {
    // Two folders are those of `git difftool --dir-diff` where the setup of Git or Tower runs
    // the helper, with `--collect`, or with `--path` from a setup made before `--collect`
    // existed; otherwise the user named two folders.
    if var folders = try FileCheck.folders(arguments.left, arguments.right, in: directory) {
      let isFromGit = arguments.isCollecting || arguments.path != nil
      var checkedFiles: [URL]?
      if isFromGit {
        (folders, checkedFiles) = try FileCheck.foldersOfGit(folders.left, folders.right)
      }
      let repository = Git(environment: environment, timeout: gitTimeout).topLevel(of: directory)
      return .folders(
        SessionRequest.Folders(
          left: folders.left, right: folders.right, repository: repository,
          isFromGit: isFromGit, checkedFiles: checkedFiles,
          leftLabel: arguments.leftLabel, rightLabel: arguments.rightLabel))
    }
    var diff = try self.diff(for: arguments, in: directory, environment: environment)
    // A run that compares one file has nothing to collect, and Git waits for its window as before.
    // Only a run that Git numbers is told apart from the calls of other runs: without the
    // numbers, the run found above the tool may be a shell that starts many of them.
    let total = environment["GIT_DIFF_PATH_TOTAL"].flatMap { Int($0) }
    if arguments.isCollecting, let total, total > 1 {
      diff.left = try FileCheck.linkFreeFile(diff.left)
      diff.right = try FileCheck.linkFreeFile(diff.right)
      // Git starts the tool at the top of the working tree, which saves asking it for every file.
      diff.origin = SessionRequest.Origin(
        repository: directory.standardizedFileURL.path(percentEncoded: false),
        run: ProcessRun.difftoolRun().map {
          SessionRequest.Run(processID: $0.processID, startTime: $0.startTime)
        })
    }
    return .diff(diff)
  }

  private func diff(
    for arguments: DiffArguments, in directory: URL, environment: [String: String]
  ) throws(CommandError) -> SessionRequest.Diff {
    let left = try FileCheck.fileForTheApp(arguments.left, option: nil, in: directory)
    let right = try FileCheck.fileForTheApp(arguments.right, option: nil, in: directory)
    // Git writes its copies into the temporary folder of the environment it runs the tool in.
    let temporaryDirectory =
      environment["TMPDIR"].map { URL(filePath: $0, directoryHint: .isDirectory) }
      ?? FileManager.default.temporaryDirectory
    // Tower and Fork pass no path for a change in the working tree; the side in it has the path.
    let detected: DifftoolContext? =
      if let path = arguments.path, !path.isEmpty {
        DifftoolContext.detect(
          path: path, leftFile: left, rightFile: right, workingDirectory: directory,
          environment: environment)
      } else {
        DifftoolContext.inferred(
          leftFile: left, rightFile: right, git: Git(environment: environment, timeout: gitTimeout),
          temporaryDirectory: temporaryDirectory, environment: environment)
      }
    return SessionRequest.Diff(
      left: left, right: right, displayPath: detected?.path, leftLabel: arguments.leftLabel,
      rightLabel: arguments.rightLabel,
      context: detected.map(SessionRequest.DiffContext.init) ?? SessionRequest.DiffContext())
  }
}
