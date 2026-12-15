public import Foundation
public import MergeModel
import TextIO

/// A merge of a file that is not text, such as an image, which Seamerge cannot merge line by
/// line: its window offers to take one side as a whole, or to leave the file unresolved.
public struct BinaryMerge: Sendable {
  /// The incoming side.
  public let a: SessionFile

  /// The own side.
  public let b: SessionFile

  /// The file that Git reads the result from.
  public let output: URL

  /// Describes the merge of `a` and `b` into `output`.
  public init(a: SessionFile, b: SessionFile, output: URL) {
    self.a = a
    self.b = b
    self.output = output
  }

  /// A comparison of the two sides without their contents, which gives the window its headers.
  ///
  /// - Throws: ``SessionLoadingError/comparisonFailed`` if even that fails.
  func emptySession() async throws(SessionLoadingError) -> Session {
    do {
      return try await Session.diff(
        old: SourceFile(bytes: Data(), label: a.label),
        new: SourceFile(bytes: Data(), label: b.label), mode: .windowDefault)
    } catch {
      throw .comparisonFailed
    }
  }

  /// The name of the file as the window and its sheet show it.
  var name: String {
    output.lastPathComponent
  }

  /// Writes the bytes of the file of `side` to ``output``.
  ///
  /// The output is replaced atomically, so that a failure leaves it as it was, and keeps its
  /// permissions.
  ///
  /// - Throws: The error of the file system if the side cannot be read or the output cannot be
  ///   written.
  func take(_ side: Side) throws {
    let source = side == .a ? a.url : b.url
    try FileReplacement.replace(output) { try FileManager.default.copyItem(at: source, to: $0) }
  }
}

extension BinaryMerge {
  /// What the window says first: that the file is not text.
  var title: String {
    String(
      localized: "“\(name)” is a binary file.", bundle: .module,
      comment: "Merge of a file that is not text, such as “logo.png” is a binary file.")
  }

  /// What the window and its sheet say below the title: what Seamerge cannot do, and what the
  /// user can.
  static var message: String {
    String(
      localized:
        "Seamerge can’t merge the contents of this file. Use one side as a whole, or leave it unresolved.",
      bundle: .module, comment: "Merge of a file that is not text: what can be done.")
  }
}
