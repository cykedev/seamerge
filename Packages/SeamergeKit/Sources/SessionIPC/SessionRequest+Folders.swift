public import Foundation

extension SessionRequest {
  /// Two folders whose files are compared: those that `git difftool --dir-diff` fills with the
  /// files it compares, or any two folders named on the command line.
  public struct Folders: Sendable, Hashable {
    /// The folder of the older files, shown on the left.
    public var left: URL

    /// The folder of the newer files, shown on the right.
    public var right: URL

    /// The top folder of the working tree, whose files Git links into a folder, or `nil` outside
    /// a repository.
    public var repository: URL?

    /// Whether Git or Tower filled the folders for a directory diff, rather than the user naming
    /// them; a helper that does not tell counts as the user.
    public var isFromGit: Bool

    /// The files of a directory diff that may have moved and that the tool opened itself, by
    /// their paths without links, so that the app may copy them to where other programs can read
    /// them: those that only one of the folders has, or that a link which only one has leads to.
    ///
    /// `nil` if the tool did not check the folders, as one up to 1.1.0, or if there are more than
    /// Git is asked about; the app then copies no file of the folders.
    public var checkedFiles: [URL]?

    /// The name given to the left side, which the headers show in place of the folder's name,
    /// or `nil` if none was given.
    public var leftLabel: String?

    /// The name given to the right side, which the headers show in place of the folder's name,
    /// or `nil` if none was given.
    public var rightLabel: String?

    /// Creates the description of a comparison of two folders.
    public init(
      left: URL, right: URL, repository: URL? = nil, isFromGit: Bool = false,
      checkedFiles: [URL]? = nil, leftLabel: String? = nil, rightLabel: String? = nil
    ) {
      self.left = left
      self.right = right
      self.repository = repository
      self.isFromGit = isFromGit
      self.checkedFiles = checkedFiles
      self.leftLabel = leftLabel
      self.rightLabel = rightLabel
    }
  }
}

extension SessionRequest.Folders: Codable {
  private enum CodingKeys: String, CodingKey {
    case left, right, repository, isFromGit, checkedFiles, leftLabel, rightLabel
  }

  /// Decodes the folders of a comparison; a request without names, as a helper of an earlier
  /// version sends it, names no side, and one without checked files checked none.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    left = try container.decodeFileURL(forKey: .left)
    right = try container.decodeFileURL(forKey: .right)
    repository = try container.decodeFileURLIfPresent(forKey: .repository)
    isFromGit = try container.decodeIfPresent(Bool.self, forKey: .isFromGit) ?? false
    checkedFiles = try container.decodeFileURLsIfPresent(forKey: .checkedFiles)
    leftLabel = try container.decodeIfPresent(String.self, forKey: .leftLabel)
    rightLabel = try container.decodeIfPresent(String.self, forKey: .rightLabel)
  }

  /// Encodes the folders as absolute paths; names and checked files only where given, so that an
  /// app of an earlier version reads the request as before.
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encodeFileURL(left, forKey: .left)
    try container.encodeFileURL(right, forKey: .right)
    try container.encodeFileURLIfPresent(repository, forKey: .repository)
    try container.encode(isFromGit, forKey: .isFromGit)
    try container.encodeIfPresent(
      checkedFiles?.map { $0.path(percentEncoded: false) }, forKey: .checkedFiles)
    try container.encodeIfPresent(leftLabel, forKey: .leftLabel)
    try container.encodeIfPresent(rightLabel, forKey: .rightLabel)
  }
}
