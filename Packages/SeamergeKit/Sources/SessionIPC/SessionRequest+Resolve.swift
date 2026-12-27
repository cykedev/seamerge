public import Foundation

extension SessionRequest {
  /// A file with conflict markers whose conflicts are to be resolved in place: the app reads the
  /// sides of the merge from the markers and saves the result into the same file.
  ///
  /// The tool waits until the window closes, as for a merge.
  public struct Resolve: Sendable, Hashable {
    /// The file with the conflict markers, as the user named it, which the result is saved into.
    public var file: URL

    /// Where the tool read the file itself, by its path without links, for the app to read it
    /// there; `nil` if the tool does not tell.
    public var checkedFile: URL?

    /// What Git is doing, as far as the markers and the repository the file lies in tell, with
    /// the names, roles and commits of the sides.
    public var context: MergeContext

    /// Describes the file `file` with conflict markers, which the tool read at `checkedFile` and
    /// of which `context` tells what Git is doing.
    public init(file: URL, checkedFile: URL? = nil, context: MergeContext = MergeContext()) {
      self.file = file
      self.checkedFile = checkedFile
      self.context = context
    }
  }
}

extension SessionRequest.Resolve: Codable {
  private enum CodingKeys: String, CodingKey {
    case file, checkedFile, context
  }

  /// Decodes the file with conflict markers.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    file = try container.decodeFileURL(forKey: .file)
    checkedFile = try container.decodeFileURLIfPresent(forKey: .checkedFile)
    context = try container.decode(SessionRequest.MergeContext.self, forKey: .context)
  }

  /// Encodes the file with conflict markers as absolute paths.
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encodeFileURL(file, forKey: .file)
    try container.encodeFileURLIfPresent(checkedFile, forKey: .checkedFile)
    try container.encode(context, forKey: .context)
  }
}
