import Darwin

/// The processor time of the calling thread.
///
/// Unlike the time of a clock, it leaves out the time the thread waits while the system runs
/// others, so that a busy machine does not count as work of the code under test.
enum ThreadTime {
  /// The processor time the calling thread has used since it started.
  static var now: Duration {
    .nanoseconds(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID))
  }

  /// The processor time the calling thread uses for `work`.
  static func measure(_ work: () throws -> Void) rethrows -> Duration {
    let start = now
    try work()
    return now - start
  }
}
