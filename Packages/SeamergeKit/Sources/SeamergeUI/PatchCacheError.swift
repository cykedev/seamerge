/// Why the cache of patches could not keep a copy of a patch.
public enum PatchCacheError: Error, Sendable, Hashable {
  /// The text is not a unified diff of two sides.
  case unreadablePatch

  /// The copy could not be written, for the reason the file system gives.
  case writingFailed(reason: String)
}
