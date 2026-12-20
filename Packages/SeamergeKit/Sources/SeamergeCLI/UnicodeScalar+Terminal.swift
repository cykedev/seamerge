extension Unicode.Scalar {
  /// Whether the scalar is a control or format character, or a line or paragraph separator:
  /// written to a terminal, such a character may move the cursor, change the colors or the
  /// direction of the text, or start a command of the terminal, rather than show itself.
  var actsOnTheTerminal: Bool {
    switch properties.generalCategory {
    case .control, .format, .lineSeparator, .paragraphSeparator: true
    default: false
    }
  }
}
