extension LanguageDescription {
  /// Protocol Buffers in the syntax of proto2, proto3 and the editions, whose scalar types are
  /// keywords.
  static let protocolBuffers = LanguageDescription(
    name: "Protocol Buffers", fileExtensions: ["proto"],
    syntax: .code(
      CodeSyntax(
        keywords: [
          "bool", "bytes", "double", "enum", "extend", "extensions", "false", "fixed32", "fixed64",
          "float", "import", "int32", "int64", "map", "message", "oneof", "option", "optional",
          "package", "repeated", "required", "reserved", "returns", "rpc", "service", "sfixed32",
          "sfixed64", "sint32", "sint64", "string", "syntax", "true", "uint32", "uint64",
        ],
        lineComments: ["//"],
        blockComments: [BlockCommentSyntax(open: "/*", close: "*/")],
        strings: [StringSyntax("\""), StringSyntax("'")])))
}
