/// A comparison of files that runs away from the main actor while a window waits for it, and tells
/// how far it is.
struct RunningComparison<Outcome: Sendable>: Sendable {
  /// The comparison itself.
  let task: Task<Outcome, Never>

  /// The percents of its work that the comparison has done, of those told before anyone follows them
  /// only the last; none for a comparison that cannot tell.
  let percents: AsyncStream<Int>

  /// Begins the comparison `compare`, which may call the function it is given with the percents of
  /// its work that it has done.
  init(
    _ compare: @escaping @Sendable (_ report: @escaping @Sendable (Int) -> Void) async -> Outcome
  ) {
    let (percents, continuation) = AsyncStream.makeStream(
      of: Int.self, bufferingPolicy: .bufferingNewest(1))
    self.percents = percents
    task = Task.detached(priority: .userInitiated) {
      defer { continuation.finish() }
      return await compare { continuation.yield($0) }
    }
  }

  /// The outcome of the comparison, once it ends.
  var value: Outcome {
    get async { await task.value }
  }

  /// Whether the comparison was cancelled.
  var isCancelled: Bool { task.isCancelled }

  /// Ends the comparison, whose outcome no one waits for any more.
  func cancel() {
    task.cancel()
  }
}
