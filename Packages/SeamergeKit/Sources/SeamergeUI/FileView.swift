/// A way to show the files of a comparison, which View > Show As chooses.
enum FileView: CaseIterable {
  /// Their lines.
  case text

  /// The images that they hold or, for SVG files, draw.
  case image

  /// Their bytes.
  case hex

  /// The command that chooses the view.
  var command: SessionCommand {
    switch self {
    case .text: .showAsText
    case .image: .showAsImage
    case .hex: .showAsHex
    }
  }

  /// The view that `command` chooses, if it is one of those that do.
  init?(command: SessionCommand) {
    guard let view = Self.allCases.first(where: { $0.command == command }) else { return nil }
    self = view
  }
}
