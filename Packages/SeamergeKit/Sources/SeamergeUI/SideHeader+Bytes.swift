import Foundation

extension SideHeader {
  /// What the header says quietly about the bytes of the side, where it says the encoding of a
  /// text: how large the file is, such as “2.6 MB”.
  var sizeSummary: String? {
    byteCount.map { Self.formatter.string(fromByteCount: Int64($0)) }
  }

  /// How large the file of the side is to the byte, such as “2,580,492 bytes”, for the details.
  var exactSize: String? {
    byteCount.map { byteCount in
      let formatter = Self.formatter
      formatter.allowedUnits = .useBytes
      return formatter.string(fromByteCount: Int64(byteCount))
    }
  }

  private static var formatter: ByteCountFormatter {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    // Otherwise, an empty file has “Zero KB”.
    formatter.allowsNonnumericFormatting = false
    return formatter
  }
}
