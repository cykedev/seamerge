import Darwin
package import Testing

extension Trait where Self == ConditionTrait {
  /// Marks a test that runs its body in a process of its own, as one that changes the
  /// environment does, and leaves it out under the thread sanitizer: that process starts without
  /// the interceptors of the sanitizer, which ends it before the body begins.
  package static var inAChildProcess: Self {
    // The runtime of the sanitizer is loaded only into a process built with it.
    let allImages = UnsafeMutableRawPointer(bitPattern: -2)
    let isThreadSanitized = dlsym(allImages, "__tsan_init") != nil
    return .disabled(if: isThreadSanitized, "A child process aborts under the thread sanitizer")
  }
}
