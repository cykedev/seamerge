/// Why the cache of pasted text could not keep a copy.
package enum PastedTextCacheError: Error, Sendable, Hashable {
  /// The copy could not be written, for the reason the file system gives.
  case writingFailed(reason: String)
}
