import AppKit
import UniformTypeIdentifiers

/// The icons of the kinds of files in a list, as the system shows them, each asked of the
/// system once.
///
/// An icon is found from the extension of a name, never from the file on disk, so that a list of
/// thousands of files scrolls without reading the disk; files of one kind share an icon.
@MainActor
struct FileIcons {
  private let workspace: NSWorkspace
  private var iconsByExtension: [String: NSImage] = [:]

  /// Creates the icons that `workspace` gives.
  init(workspace: NSWorkspace = .shared) {
    self.workspace = workspace
  }

  /// The icon of a file at `path`, by the extension of its name; a file without a known
  /// extension gets the icon of a plain document.
  mutating func icon(forPath path: String) -> NSImage {
    let pathExtension = (path as NSString).pathExtension.lowercased()
    if let icon = iconsByExtension[pathExtension] {
      return icon
    }
    let type = pathExtension.isEmpty ? .data : UTType(filenameExtension: pathExtension) ?? .data
    let icon = workspace.icon(for: type)
    iconsByExtension[pathExtension] = icon
    return icon
  }
}
