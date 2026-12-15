import SessionStorage
import os

/// What a window does about saving: nothing, asking a question about saving or closing, or
/// writing, one at a time.
///
/// Saves run one after another: a save that begins while another runs waits until it has ended,
/// so that no two of them write at the same time and the later one writes last. A question waits
/// until every save has ended, so that it asks only about what they left unsaved, and there is
/// one question at a time. No save begins while a question is open; the answer decides.
@MainActor
final class SaveSequence {
  /// What the window does about saving now.
  enum State: Equatable {
    /// Neither asks nor writes.
    case idle

    /// Asks a question, such as whether to save before closing, until it is answered.
    case asking

    /// Writes, or runs a save that may still ask where or in which encoding, and any save
    /// handed over after it.
    case writing
  }

  /// What the window does about saving now.
  var state: State {
    if isAsking {
      return .asking
    }
    return saves.isUnderWay ? .writing : .idle
  }

  /// Whether a question is open.
  private var isAsking = false

  private let saves = SerialTasks<Bool>()

  private static let logger = Logger(category: "SeamergeUI")

  /// Asks `question` once every save has ended, as the one question of the window, and returns
  /// its answer; `nil` without asking if another question is open.
  @discardableResult
  func ask<Answer>(_ question: () async -> Answer) async -> Answer? {
    await waitUntilDone()
    guard state == .idle else { return nil }
    isAsking = true
    defer { isAsking = false }
    return await question()
  }

  /// Runs `save` once every save handed over before has ended, and returns whether it saved;
  /// while a question is open, saves nothing and returns `false`.
  ///
  /// No command of the window saves while a question is open; a save that begins then is a
  /// mistake of the program, which the log names.
  func run(_ save: @escaping @MainActor () async -> Bool) async -> Bool {
    guard state != .asking else {
      Self.logger.fault("A save began while the window asked a question; nothing was saved")
      return false
    }
    return await saves.run(save).value
  }

  /// Waits until every save handed over so far, and every one handed over meanwhile, has ended.
  func waitUntilDone() async {
    await saves.waitUntilDone()
  }
}
