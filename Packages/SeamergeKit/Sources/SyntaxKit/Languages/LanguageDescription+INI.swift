extension LanguageDescription {
  /// INI files and the formats like them of Git and EditorConfig, with comments after `;` or
  /// `#` at the start of a line and the boolean values they share.
  ///
  /// A `;` or `#` later in a line stays plain, as Python’s `configparser` reads it by default.
  static let ini = LanguageDescription(
    name: "INI", fileExtensions: ["ini"], fileNames: [".editorconfig", ".gitconfig", "setup.cfg"],
    syntax: .data(
      DataSyntax(
        keywords: ["true", "false", "yes", "no", "on", "off"],
        lineComments: [";", "#"],
        commentsNeedPrecedingSpace: false,
        commentsStartLines: true,
        strings: [StringSyntax("\"")],
        keyValueSeparator: "=",
        separatorNeedsSpace: false,
        sequenceIndicator: nil,
        blockScalarIndicators: [])))
}
