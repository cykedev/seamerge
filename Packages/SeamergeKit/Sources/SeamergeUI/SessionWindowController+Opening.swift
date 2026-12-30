public import AppKit
public import MergeModel
import PaneKit
public import SessionStorage
import Synchronization

/// The comparison of the files of a window that opens before it is ready, which the window
/// waits for with the headers of its files and empty panes.
typealias PendingComparison = Task<Result<Session, SessionLoadingError>, Never>

extension SessionWindowController {
  /// Opens a window for the merge of `a` and `b`, with `base` if there is one, read and merged in
  /// the comparison mode `mode`, as a window for ``init(session:context:undoManager:settings:)``,
  /// that keeps its work in `workStore`.
  ///
  /// The files are read before the window opens. A merge that is ready soon opens as it is. A
  /// longer one opens with the headers of the files and empty panes, which fill once it is
  /// ready; should it then fail, the window says why in place of the lines.
  ///
  /// If `workStore` holds work of a merge of the same contents, from whatever paths, the window
  /// merges in the comparison mode of the work and puts the work back as it opens, as a step of
  /// undo that takes it back to the merge as loaded.
  ///
  /// The window asks about the file of the result if another app changed it while the window
  /// opened. It knows the file by `resultFile`, as it was before the sides are read, or where
  /// these were read from that very file, by the bytes they were read from; `nil` for a merge
  /// without such a file.
  ///
  /// - Throws: ``SessionLoadingError`` with the file that cannot be read or is not text, or why
  ///   the files cannot be merged if that is known before the window opens;
  ///   ``SessionLoadingError/imageMergeWithoutResult`` for images, which only a merge with a
  ///   result can take a side of.
  public static func openMerge(
    base: SessionFile?, a: SessionFile, b: SessionFile, mode: ComparisonMode,
    context: SessionContext, resultFile: FoundResultFile?, undoManager: UndoManager,
    settings: UserSettings, workStore: MergeWorkStore
  ) async throws(SessionLoadingError) -> SessionWindowController {
    try await openMerge(
      base: base, a: a, b: b, mode: mode, context: context, resultFile: resultFile,
      undoManager: undoManager, settings: settings, workKeeper: MergeWorkKeeper(store: workStore))
  }

  /// Opens a window for the merge of `a` and `b`, with `base` if there is one, as
  /// ``openMerge(base:a:b:mode:context:resultFile:undoManager:settings:workStore:)`` does,
  /// whose work `workKeeper` keeps.
  static func openMerge(
    base: SessionFile?, a: SessionFile, b: SessionFile, mode: ComparisonMode,
    context: SessionContext, resultFile: FoundResultFile?, undoManager: UndoManager,
    settings: UserSettings, workKeeper: MergeWorkKeeper
  ) async throws(SessionLoadingError) -> SessionWindowController {
    let files = Session.Inputs(base: base, a: a, b: b)
    do {
      return try await open(
        files, kind: .merge, mode: mode, context: context, resultFile: resultFile,
        undoManager: undoManager, settings: settings, workKeeper: workKeeper
      ) { read, mode throws(SessionLoadingError) in
        do throws(MergeModelError) {
          return try await Session.merge(
            base: read.base, a: read.a, b: read.b, options: ComparisonOptions(mode: mode))
        } catch {
          throw SessionLoadingError(error, files: files)
        }
      }
    } catch .binaryFile(let url) {
      // A merge of images takes one of them as a whole and saves it to the result, which only
      // git mergetool names; without one, saying so beats calling the images no text.
      guard context.resultURL == nil, await ImageSides.areImages([base, a, b].compactMap(\.self))
      else { throw .binaryFile(url) }
      throw .imageMergeWithoutResult
    }
  }

  /// Opens a window for the comparison of the older file `old` with the newer file `new`, read
  /// and compared in the comparison mode `mode` without the text that the enabled rules of
  /// `rules` match, as a window for ``init(session:context:undoManager:settings:)``.
  ///
  /// The files are read before the window opens. A comparison that is ready soon opens as it is.
  /// A longer one opens with the headers of the files and empty panes, which fill once it is
  /// ready; should it then fail, the window says why in place of the lines. Files that are not
  /// text but images, or an image and a missing file, open as images, compared pixel by pixel,
  /// and any other files that are not text as their bytes, wherever the comparison comes from: the
  /// welcome window, the Finder, the Dock or the command line.
  ///
  /// - Throws: ``SessionLoadingError`` with the file that cannot be read, or why the files cannot
  ///   be compared if that is known before the window opens.
  public static func openDiff(
    old: SessionFile, new: SessionFile, mode: ComparisonMode, ignoring rules: [IgnoreRule] = [],
    context: SessionContext, undoManager: UndoManager, settings: UserSettings
  ) async throws(SessionLoadingError) -> SessionWindowController {
    let files = Session.Inputs(a: old, b: new)
    do {
      return try await open(
        files, kind: .diff, mode: mode, context: context, undoManager: undoManager,
        settings: settings
      ) { read, mode throws(SessionLoadingError) in
        do throws(MergeModelError) {
          return try await Session.diff(old: read.a, new: read.b, mode: mode, ignoring: rules)
        } catch {
          throw SessionLoadingError(error, files: files)
        }
      }
    } catch .binaryFile(let url) {
      guard let images = await ImageSides.read(old: old, new: new) else {
        return try await openHex(
          old: old, new: new, mode: mode, context: context, undoManager: undoManager,
          settings: settings)
      }
      return try await SessionWindowController(
        images: images,
        comparison: UnavailableComparison(old: old, new: new, reason: .binaryFile(url)),
        mode: mode, context: context, undoManager: undoManager, settings: settings)
    }
  }

  /// Reads `files` and opens a window for the session of `kind` that `compare` makes of them in
  /// the comparison mode `mode`.
  ///
  /// The window waits for the comparison with the headers of the files and empty panes. A
  /// comparison that is there within `wait` seconds, ``comparisonWait`` unless told otherwise,
  /// fills the window before it returns, so that it shows filled; otherwise the window returns
  /// to show while it waits.
  ///
  /// With a `workKeeper`, the window keeps its work; if the store of the keeper holds work of
  /// the files read, `compare` gets the comparison mode of the work in place of `mode`, and the
  /// window puts the work back once it is filled.
  ///
  /// The window knows the file of the result, if the context names one, by `resultFile`, as it
  /// was before the files are read.
  static func open(
    _ files: Session.Inputs<SessionFile>, kind: Session.Kind, mode: ComparisonMode,
    context: SessionContext, resultFile: FoundResultFile? = nil, undoManager: UndoManager,
    settings: UserSettings, waitingAtMost wait: TimeInterval = comparisonWait,
    workKeeper: MergeWorkKeeper? = nil,
    compare:
      @escaping @Sendable (Session.Inputs<SourceFile>, ComparisonMode)
      async throws(SessionLoadingError) -> Session
  ) async throws(SessionLoadingError) -> SessionWindowController {
    let start = ContinuousClock.now
    let readSince = Date()
    let read = try await Session.read(files)
    let earlierWork = workKeeper?.lookUpEarlierWork(of: read)
    // The comparison may end while the window is made, before anyone can wait for it. It runs
    // detached, so that it notes its outcome the moment it is there, not once the main actor,
    // which makes the window meanwhile, is free.
    let arrived = Mutex<Result<Session, SessionLoadingError>?>(nil)
    let comparison = PendingComparison.detached(priority: .userInitiated) {
      let outcome: Result<Session, SessionLoadingError>
      let mode = await earlierWork?.value.work?.mode ?? mode
      do throws(SessionLoadingError) {
        outcome = .success(try await compare(read, mode))
      } catch {
        outcome = .failure(error)
      }
      arrived.withLock { $0 = outcome }
      return outcome
    }
    let controller = SessionWindowController(
      session: try await emptySession(of: files, kind: kind, mode: mode),
      content: .pending(comparison, keepingWorkIn: workKeeper), context: context,
      undoManager: undoManager, settings: settings, environment: .standard)
    controller.foundResultFile = resultFile
    controller.diskWatch.lookIfModified(since: readSince)
    var outcome = arrived.withLock { $0 }
    let waited = (ContinuousClock.now - start) / .seconds(1)
    if outcome == nil, waited < wait {
      outcome = await Self.outcome(of: comparison, within: wait - waited)
    }
    if let outcome {
      // The window of files that cannot be compared does not show; the caller tells why.
      if case .failure(let reason) = outcome {
        throw reason
      }
      await controller.phase.filling?.value
    }
    return controller
  }

  /// How long a window that opens waits for the comparison of its files before it shows
  /// without their lines, in seconds.
  ///
  /// A window that showed empty and filled a moment later would flash at every small
  /// comparison; one that waits much longer keeps the user waiting for nothing to show. With
  /// the time it takes to draw, the window shows within about 150 ms either way.
  static let comparisonWait: TimeInterval = 0.08

  /// The outcome of `comparison` if it is there within `delay` seconds, or `nil`.
  static func outcome<Outcome: Sendable>(
    of comparison: Task<Outcome, Never>, within delay: TimeInterval
  ) async -> Outcome? {
    let first = FirstOutcome<Outcome>()
    return await withCheckedContinuation { continuation in
      first.continuation = continuation
      let timeout = Task {
        do {
          try await Task.sleep(for: .seconds(delay))
        } catch {
          // The outcome came first.
          return
        }
        first.resume(with: nil)
      }
      // Waiting for the value of a task does not end when the waiting task is cancelled, so the
      // wait for the comparison is not raced against the timeout in a task group: once the
      // timeout has resumed, this wait goes on until the comparison ends, and goes unheard.
      Task {
        let outcome = await comparison.value
        timeout.cancel()
        first.resume(with: outcome)
      }
    }
  }

  /// The session that names the files of `files` in the headers of a window of `kind` without
  /// their lines, while their comparison in the comparison mode `mode` is under way.
  ///
  /// - Throws: ``SessionLoadingError/comparisonFailed`` if even that fails.
  static func emptySession(
    of files: Session.Inputs<SessionFile>, kind: Session.Kind, mode: ComparisonMode
  ) async throws(SessionLoadingError) -> Session {
    let empty = files.mapValues { SourceFile(bytes: Data(), label: $0.label, url: $0.location) }
    do {
      switch kind {
      case .merge:
        return try await Session.merge(
          base: empty.base, a: empty.a, b: empty.b, options: ComparisonOptions(mode: mode))
      case .diff:
        return try await Session.diff(old: empty.a, new: empty.b, mode: mode)
      }
    } catch {
      throw .comparisonFailed
    }
  }

  /// Whether the window waits for the comparison of its files, with their headers and empty
  /// panes.
  var waitsForComparison: Bool {
    phase.filling != nil
  }

  /// Waits for `comparison` with the headers of the files and empty panes, which say so to
  /// VoiceOver; once the comparison has taken a moment, the toolbar says so too.
  func wait(for comparison: PendingComparison) {
    beginWaiting(
      filling: Task { [weak self] in
        let outcome = await comparison.value
        await self?.fill(with: outcome)
      })
  }

  /// Waits with the headers of the files and empty panes, which say so to VoiceOver, while
  /// `filling` gets the lines ready; once that has taken a moment, the toolbar says so too.
  ///
  /// The window takes no command of the lines until ``endWaiting()``. A wait that begins while
  /// another goes on takes its place. Where `percents` tell how far the comparison is, the toolbar
  /// says that as well.
  func beginWaiting(filling: Task<Void, Never>, following percents: AsyncStream<Int>? = nil) {
    for pane in presentation.allPanes {
      pane.documentView.setAccessibilityPlaceholderValue(SessionToolbar.comparingText)
    }
    // The result has no line yet, and no format; an empty result would number its first.
    layout.resultPane?.setContent(.empty, collapsedRuns: [])
    if var header = layout.resultHeader {
      header.format = nil
      layout.show(header)
    }
    phase = .loading(filling)
    comparisonProgress.begin(after: ComparisonProgress.waitingDelay, following: percents) {
      [weak self] in self?.stateDidChange()
    }
    sessionDidChange()
  }

  /// Ends the wait for the lines, which are there now or cannot be; the window shows the lines
  /// until it says why it cannot.
  func endWaiting() {
    for pane in presentation.allPanes {
      pane.documentView.setAccessibilityPlaceholderValue(nil)
    }
    phase = .ready
    comparisonProgress.end()
  }

  /// Shows the outcome of the comparison the window waited for: the session in every pane, from
  /// its first open conflict or change, or why the files cannot be compared in place of the
  /// lines; VoiceOver hears which, unless the window does not show yet.
  ///
  /// A window that closed meanwhile shows nothing and makes nothing ready.
  private func fill(with outcome: Result<Session, SessionLoadingError>) async {
    guard !hasFinished else { return }
    let found = foundResultFile
    foundResultFile = nil
    // What the window says once the files cannot be compared, which VoiceOver hears as well.
    var failure: String?
    var unavailable: UnavailableComparison?
    var lookedUpWork: EarlierWork?
    switch outcome {
    case .success(let session):
      lookedUpWork = await workKeeper?.earlierWork?.value
      guard !hasFinished else { return }
      presentation.show(SideHeader.headers(of: session, context: context))
      let prepared = await presentation.prepareLoaded(session)
      guard !hasFinished else { return }
      fadeInTheLines()
      presentation.showLoaded(prepared)
      saving = presentation.result.map {
        ResultSaving(result: $0, session: session, url: context.resultURL, found: found)
      }
      detectedLanguage = SessionSyntax.language(of: session, context: context)
      syntaxPath = SessionSyntax.path(of: session, context: context)
      presentation.colorSyntax(as: syntaxLanguage)
    case .failure(let reason):
      let session = presentation.changes.session
      // A side that lies in no file of its own is named by the file the merge saves into.
      guard let old = Self.file(session.inputs.a, orAt: context.resultURL),
        let new = Self.file(session.inputs.b, orAt: context.resultURL)
      else { return }
      let comparison = UnavailableComparison(old: old, new: new, reason: reason)
      unavailable = comparison
      let title =
        session.kind == .merge
        ? String(
          localized:
            "Seamerge can’t merge “\(context.resultURL?.lastPathComponent ?? new.label)”",
          bundle: .module,
          comment: "Merge window: the files cannot be merged, such as “Settings.swift”.")
        : comparison.title
      layout.showInPlaceOfTheLines(
        UnavailableComparisonView(title: title, message: comparison.message(in: context)))
      failure = title
    }
    endWaiting()
    if let unavailable {
      phase = .unavailable(unavailable)
    } else if let lookedUpWork {
      restore(lookedUpWork)
    } else {
      workKeeper?.keepWork(of: presentation.changes.session.inputs)
    }
    sessionDidChange()
    showResultFormat()
    watchFiles()
    stateDidChange()
    diskWatch.lookAgainIfAsked()
    if found != nil {
      looksAtResultFileOnceShown = true
      lookAtResultFileOnceShown()
    }
    followIgnoreRules()
    // A window that fills before it shows says nothing: VoiceOver reads it as it appears, and
    // hears of earlier work once it shows.
    guard window?.isVisible == true else { return }
    if restoredWorkNote.hasAnnouncement {
      announceRestoredWorkOnce()
    } else {
      presentation.announce(failure ?? comparedAnnouncement)
    }
  }

  /// What VoiceOver hears once the files of a window that showed without their lines are
  /// compared: that they are, and how many changes or open conflicts they have.
  var comparedAnnouncement: String {
    let count =
      switch toolbarCount {
      case .changes(_, let total): SessionToolbar.countText(currentChange: nil, changeCount: total)
      default: SessionToolbar.countText(toolbarCount)
      }
    return String(
      localized: "Files compared. \(count)", bundle: .module,
      comment:
        "VoiceOver once the files of a window that showed without their lines are compared, such as Files compared. 12 Changes."
    )
  }

  /// The file of the window that `file` of the session without lines names, at its path, or at
  /// `place` if it has none; `nil` without either.
  static func file(_ file: SourceFile, orAt place: URL? = nil) -> SessionFile? {
    (file.url ?? place).map { SessionFile(url: $0, label: file.label) }
  }

  /// Lets the lines fade in where the empty panes stood, unless movement is reduced or the
  /// window does not show yet.
  func fadeInTheLines() {
    guard !displayOptions.reducesMotion, window?.isVisible == true, let layer = layout.view.layer
    else { return }
    let transition = CATransition()
    transition.type = .fade
    transition.duration = Self.fadeDuration
    layer.add(transition, forKey: nil)
  }

  /// How long the lines take to fade in, in seconds.
  private static let fadeDuration: CFTimeInterval = 0.15
}

/// The first of two outcomes, which resumes the one waiting for it; the later one goes unheard.
@MainActor
private final class FirstOutcome<Outcome: Sendable> {
  var continuation: CheckedContinuation<Outcome?, Never>?

  func resume(with outcome: Outcome?) {
    continuation?.resume(returning: outcome)
    continuation = nil
  }
}
