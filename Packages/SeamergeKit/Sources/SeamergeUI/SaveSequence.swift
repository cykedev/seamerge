import SessionStorage

/// The saves of a window, one after another: a save that begins while another runs waits until
/// it has ended, so that no two of them write at the same time and the later one writes last.
@MainActor
final class SaveSequence {
  private let saves = SerialTasks<Bool>()

  /// Whether a save runs or waits to run.
  var isUnderWay: Bool {
    saves.isUnderWay
  }

  /// Runs `save` once every save handed over before has ended, and returns whether it saved.
  func run(_ save: @escaping @MainActor () async -> Bool) async -> Bool {
    await saves.run(save).value
  }

  /// Waits until every save handed over so far, and every one handed over meanwhile, has ended.
  func waitUntilDone() async {
    await saves.waitUntilDone()
  }
}
