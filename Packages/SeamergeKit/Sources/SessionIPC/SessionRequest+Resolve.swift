public import Foundation

extension SessionRequest {
  /// A file with conflict markers whose conflicts are to be resolved in place: the app reads the
  /// sides of the merge from the markers and saves the result into the same file.
  ///
  /// The tool waits until the window closes, as for a merge.
  public struct Resolve: Sendable, Hashable {
    /// The file with the conflict markers, which the result is saved into.
    public var file: URL

    /// What Git is doing, as far as the markers and the repository the file lies in tell, with
    /// the names, roles and commits of the sides.
    public var context: MergeContext

    /// Describes the file `file` with conflict markers, of which `context` tells what Git is
    /// doing.
    public init(file: URL, context: MergeContext = MergeContext()) {
      self.file = file
      self.context = context
    }
  }
}

extension SessionRequest.Resolve: Codable {
  private enum CodingKeys: String, CodingKey {
    case file, context
  }

  /// Decodes the file with conflict markers.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    file = try container.decodeFileURL(forKey: .file)
    context = try container.decode(SessionRequest.MergeContext.self, forKey: .context)
  }

  /// Encodes the file with conflict markers as an absolute path.
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encodeFileURL(file, forKey: .file)
    try container.encode(context, forKey: .context)
  }
}
