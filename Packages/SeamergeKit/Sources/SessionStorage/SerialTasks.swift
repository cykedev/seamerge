/// Tasks that run one after another on the main actor: each one handed over begins once every
/// one handed over before has ended, so that their work never overlaps and ends in the order it
/// was handed over.
///
/// A window saves through it, and keeps the work of a merge through it; work that leaves the main
/// actor inside a task, such as writing a file, still ends before the next task begins.
@MainActor
package final class SerialTasks<Success: Sendable> {
  /// The task handed over last, while it runs or waits to run; it ends once every task before
  /// has ended.
  package private(set) var last: Task<Success, Never>?

  /// The number of tasks handed over so far, which tells whether one that ends is the last.
  private var count = 0

  /// Creates a sequence that has run nothing yet.
  package init() {}

  /// Whether a task runs or waits to run.
  package var isUnderWay: Bool {
    last != nil
  }

  /// Runs `operation` once every task handed over before has ended.
  ///
  /// - Returns: The task of `operation`, which ends with its outcome.
  @discardableResult
  package func run(
    _ operation: @escaping @MainActor () async -> Success
  ) -> Task<Success, Never> {
    let previous = last
    count += 1
    let number = count
    let task = Task { [weak self] in
      _ = await previous?.value
      let outcome = await operation()
      if let self, count == number {
        last = nil
      }
      return outcome
    }
    last = task
    return task
  }

  /// Waits until every task handed over so far, and every one handed over meanwhile, has ended.
  package func waitUntilDone() async {
    while let last {
      _ = await last.value
    }
  }
}
