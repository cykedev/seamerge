package import System

/// Why the bytes of two files cannot be compared.
package enum ByteCompareError: Error, Sendable, Hashable {
  /// The file cannot be opened, as when it is gone or may not be read.
  case cannotOpen(Errno)

  /// The path names no file with bytes, but a folder or a device.
  case notARegularFile

  /// The bytes of the open file cannot be read, as when its volume is gone.
  case cannotRead(Errno)

  /// The file was written to or cut short while it was read, so that what was read mixes old and
  /// new bytes; a comparison that begins anew reads the new ones.
  case changedWhileReading
}
