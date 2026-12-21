extension LanguageDescription {
  /// Java properties files, whose comments start lines and whose quotes are characters like
  /// any other.
  static let javaProperties = LanguageDescription(
    name: "Java Properties", fileExtensions: ["properties"],
    syntax: .data(
      DataSyntax(
        keywords: ["true", "false"],
        lineComments: ["#", "!"],
        commentsNeedPrecedingSpace: false,
        commentsStartLines: true,
        strings: [],
        keyValueSeparator: "=",
        separatorNeedsSpace: false,
        sequenceIndicator: nil,
        blockScalarIndicators: [])))
}
