public import Foundation
public import MergeModel
import TextIO

/// A merge of a file that is not text, such as an image, which Seamerge cannot merge line by
/// line: its window offers to take one side as a whole, or to leave the file unresolved.
public struct BinaryMerge: Sendable {
  /// The common ancestor of the sides, or `nil` if they have none.
  public let base: SessionFile?

  /// The incoming side.
  public let a: SessionFile

  /// The own side.
  public let b: SessionFile

  /// The file that Git reads the result from.
  public let output: URL

  /// Describes the merge of `a` and `b`, changed from `base` if they have one, into `output`.
  public init(base: SessionFile? = nil, a: SessionFile, b: SessionFile, output: URL) {
    self.base = base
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

  /// A merge of the sides without their contents, whose headers name the base too and which
  /// keeps where the files are, as a window of their images shows it.
  ///
  /// - Throws: ``SessionLoadingError/comparisonFailed`` if even that fails.
  func emptyMerge() async throws(SessionLoadingError) -> Session {
    func empty(_ file: SessionFile) -> SourceFile {
      SourceFile(bytes: Data(), label: file.label, url: file.location)
    }
    do {
      return try await Session.merge(base: base.map(empty), a: empty(a), b: empty(b))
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
    try take(side.role)
  }

  /// Writes the bytes of the file of `role`, a side or the base, to ``output``, atomically and
  /// with its permissions, as taking a side does.
  ///
  /// - Precondition: The merge has a file for `role`.
  ///
  /// - Throws: The error of the file system if the file cannot be read or the output cannot be
  ///   written.
  func take(_ role: Role) throws {
    let file =
      switch role {
      case .a: a
      case .b: b
      case .base: base
      }
    guard let file else {
      // A role names the base too, which a merge may lack; the window offers only the files
      // the merge has.
      preconditionFailure("Only a file of the merge can be taken")
    }
    if let contents = file.contents {
      try FileReplacement.replace(output, with: contents)
    } else {
      try FileReplacement.replace(output) {
        try FileManager.default.copyItem(at: file.url, to: $0)
      }
    }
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
