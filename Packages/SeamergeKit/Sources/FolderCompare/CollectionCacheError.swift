public import Foundation

/// Why the cache of collections could not keep a copy of a file.
public enum CollectionCacheError: Error, Sendable, Hashable {
  /// The side at the URL could not be copied into the cache.
  case copyFailed(URL)

  /// The side at the URL is no regular file, such as a link, a pipe or a device, and is not
  /// copied.
  case notARegularFile(URL)

  /// The side at the URL is larger than any file a comparison takes, and is not copied.
  case tooLarge(URL)
}
