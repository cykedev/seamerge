/// The saves of a window, one after another: a save that begins while another runs waits until
/// it has ended, so that no two of them write at the same time and the later one writes last.
@MainActor
final class SaveSequence {
  /// The last save handed over, while it runs or waits to run.
  private var last: Task<Bool, Never>?

  /// The number of saves handed over so far, which tells whether one that ends is the last.
  private var count = 0

  /// Whether a save runs or waits to run.
  var isUnderWay: Bool {
    last != nil
  }

  /// Runs `save` once every save handed over before has ended, and returns whether it saved.
  func run(_ save: @escaping @MainActor () async -> Bool) async -> Bool {
    let previous = last
    count += 1
    let number = count
    let task = Task { [weak self] in
      _ = await previous?.value
      let isSaved = await save()
      if let self, count == number {
        last = nil
      }
      return isSaved
    }
    last = task
    return await task.value
  }

  /// Waits until every save handed over so far, and every one handed over meanwhile, has ended.
  func waitUntilDone() async {
    while let last {
      _ = await last.value
    }
  }
}
