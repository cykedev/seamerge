/// The text of an SVG document, told apart from other text before AppKit reads it.
enum SVGDocument {
  /// Whether the root element of the XML document `text` is `svg`, with or without the prefix of
  /// a namespace.
  ///
  /// Before the root element, an XML declaration, processing instructions, comments, a document
  /// type declaration and white space may come; anything else means the text is no SVG document,
  /// such as a PDF that AppKit would draw as well.
  static func hasSVGRoot(_ text: String) -> Bool {
    var rest = Substring(text)
    while true {
      rest = rest.drop { $0.isWhitespace }
      if rest.hasPrefix("<?") {
        guard let end = rest.firstRange(of: "?>") else { return false }
        rest = rest[end.upperBound...]
      } else if rest.hasPrefix("<!--") {
        guard let end = rest.firstRange(of: "-->") else { return false }
        rest = rest[end.upperBound...]
      } else if rest.hasPrefix("<!DOCTYPE") {
        guard let end = endOfDocumentType(rest) else { return false }
        rest = rest[end...]
      } else {
        break
      }
    }
    // The name of the element, perhaps with the prefix of a namespace, as in `<s:svg`.
    guard rest.hasPrefix("<") else { return false }
    let name = rest.dropFirst().prefix { !$0.isWhitespace && $0 != ">" && $0 != "/" }
    return name == "svg" || name.hasSuffix(":svg")
  }

  /// The index after the `>` that ends the document type declaration at the start of `text`,
  /// past the declarations of an internal subset in brackets.
  private static func endOfDocumentType(_ text: Substring) -> Substring.Index? {
    var inSubset = false
    for index in text.indices {
      switch text[index] {
      case "[": inSubset = true
      case "]": inSubset = false
      case ">" where !inSubset: return text.index(after: index)
      default: continue
      }
    }
    return nil
  }
}
