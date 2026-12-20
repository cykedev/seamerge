public import Foundation

/// A copy of Seamerge as each side of a session names itself to the other: its version, its build
/// number and the app it belongs to.
///
/// The command-line tool and the app can come from different copies: another version that runs
/// already, or a build of another clone. Each message names the copy that sent it, so that either
/// side can tell when the other is not its own. A message of a version that names no copy is from
/// an earlier copy and still understood.
public struct SeamergeCopy: Sendable, Hashable, CustomStringConvertible {
  /// The version, as `CFBundleShortVersionString` states it, such as 1.1.0 or 1.2.0+dev.
  public var version: String

  /// The build number, as `CFBundleVersion` states it.
  public var buildNumber: String

  /// The path of the app bundle, with symbolic links resolved; for the command-line tool, of the
  /// app it lies in.
  public var appPath: String

  /// Creates the description of the copy of version `version` and build `buildNumber` whose app
  /// is at `app`.
  public init(version: String, buildNumber: String, app: URL) {
    self.version = version
    self.buildNumber = buildNumber
    appPath = app.resolvingSymlinksInPath().standardizedFileURL.path(percentEncoded: false)
    while appPath.count > 1, appPath.hasSuffix("/") {
      appPath.removeLast()
    }
  }

  /// The copy of the app in `bundle`, or `nil` if the bundle states no version or build number.
  public init?(appIn bundle: Bundle) {
    guard let version = bundle.infoDictionary?["CFBundleShortVersionString"] as? String,
      let buildNumber = bundle.infoDictionary?["CFBundleVersion"] as? String
    else { return nil }
    self.init(version: version, buildNumber: buildNumber, app: bundle.bundleURL)
  }

  /// How the copy is named in a line of text: its version, build number and app, such as
  /// `1.1.0 (15) at /Applications/Seamerge.app`.
  public var description: String {
    "\(version) (\(buildNumber)) at \(appPath)"
  }

  /// The longest version and build number another side may name: a version such as
  /// 1.2.0-beta.1+dev is far shorter, and the name ends up on a terminal.
  static let maximumNameLength = 32

  /// The longest app path another side may name, in bytes: `PATH_MAX`, which no path a program
  /// can open exceeds.
  static let maximumPathLength = Int(PATH_MAX)

  /// Whether `name` may be a version or build number named by another side: 1 to
  /// ``maximumNameLength`` printable ASCII characters without spaces.
  static func isPlausibleName(_ name: String) -> Bool {
    (1...maximumNameLength).contains(name.utf8.count)
      && name.utf8.allSatisfy { (0x21...0x7E).contains($0) }
  }
}

extension SeamergeCopy: Codable {
  private enum CodingKeys: String, CodingKey {
    case version, build, app
  }

  /// Decodes a copy as the other side named it, without looking at the file system.
  ///
  /// - Throws: `DecodingError` unless version and build number are short printable names and the
  ///   app is named by an absolute path no longer than a path can be, since anything that listens
  ///   at the socket can name itself as it likes.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    version = try container.decode(String.self, forKey: .version)
    buildNumber = try container.decode(String.self, forKey: .build)
    appPath = try container.decodeFileURL(forKey: .app).path(percentEncoded: false)
    guard Self.isPlausibleName(version), Self.isPlausibleName(buildNumber) else {
      throw DecodingError.dataCorruptedError(
        forKey: .version, in: container,
        debugDescription: "A version and a build number are short printable names.")
    }
    guard appPath.utf8.count <= Self.maximumPathLength else {
      throw DecodingError.dataCorruptedError(
        forKey: .app, in: container, debugDescription: "The path of the app is too long.")
    }
  }

  /// Encodes a copy with the path of its app.
  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(version, forKey: .version)
    try container.encode(buildNumber, forKey: .build)
    try container.encode(appPath, forKey: .app)
  }
}
