public import Foundation

/// A file to read for a session, with the label its header shows where nothing else names its
/// side.
public struct SessionFile: Sendable, Hashable {
  /// Where the file is; for a side that comes with its ``contents``, the file it was taken from.
  public var url: URL

  /// The name of the side when nothing else names it.
  public var label: String

  /// The side of a file of a patch whose text the file holds, which the file read from it then
  /// holds too; `nil` for any other file.
  public var patchSide: PatchFile.Side?

  /// The bytes of a side that lies in no file of its own, as those that the markers of a file
  /// with conflict markers set apart; `nil` for a file that is read from ``url``.
  public var contents: Data?

  /// Where the file can be read, or `nil` for a side that lies in no file of its own.
  public var location: URL? {
    contents == nil ? url : nil
  }

  /// Names the file at `url`, which shows as `label` where nothing else names its side, and
  /// which holds `patchSide` if it is the side of a file of a patch; with `contents`, a side that
  /// was taken from the file at `url` and lies in no file of its own.
  public init(
    url: URL, label: String, patchSide: PatchFile.Side? = nil, contents: Data? = nil
  ) {
    self.url = url
    self.label = label
    self.patchSide = patchSide
    self.contents = contents
  }
}
