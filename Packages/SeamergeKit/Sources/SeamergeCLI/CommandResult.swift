public import Foundation
import os

/// What the command writes and the status it ends with.
public struct CommandResult: Sendable, Hashable {
  /// The status the process ends with.
  ///
  /// 0 if the merge was saved or the comparison was closed; 1 if the merge was not saved or the
  /// connection to the app was lost; 2 if the arguments are invalid or a file cannot be read; 3 if
  /// the app cannot be opened or does not answer.
  public var exitStatus: Int32

  /// The text for standard output, such as the help.
  public var output: String

  /// The text for standard error: a line that says what went wrong and what to do next.
  public var errorOutput: String

  /// Creates a result.
  public init(exitStatus: Int32, output: String = "", errorOutput: String = "") {
    self.exitStatus = exitStatus
    self.output = output
    self.errorOutput = errorOutput
  }

  /// Writes the output and the error output to the given files, by default to standard output and
  /// standard error.
  public func write(
    output outputFile: FileHandle = .standardOutput,
    errorOutput errorFile: FileHandle = .standardError
  ) {
    for (text, file) in [(output, outputFile), (errorOutput, errorFile)] where !text.isEmpty {
      do {
        try file.write(contentsOf: Data(text.utf8))
      } catch {
        // There is nowhere else to say it; the exit status still tells the caller.
        Logger.seamergeCLI.error("Cannot write the output: \(String(describing: error))")
      }
    }
  }
}

extension CommandResult {
  /// A result that ends with `exitStatus` and writes `message` on standard error as the line
  /// ``errorLine(_:)`` makes of it.
  init(exitStatus: Int32, errorLine message: String) {
    self.init(exitStatus: exitStatus, errorOutput: Self.errorLine(message))
  }

  /// `message` as a line on standard error: after the name of the command, with every character
  /// that acts on the terminal replaced by a question mark.
  ///
  /// Every line the command writes on standard error is made here, since many of them hold text
  /// from elsewhere, which may hold any character: an argument, a path or the name of a file, the
  /// reason the system gives, or what the app at the socket says about itself.
  static func errorLine(_ message: String) -> String {
    "seamerge: \(shownOnTheTerminal(message))\n"
  }

  /// `text` with every character that acts on the terminal replaced by a question mark, as
  /// ``errorLine(_:)`` writes it.
  static func shownOnTheTerminal(_ text: String) -> String {
    String(String.UnicodeScalarView(text.unicodeScalars.map { $0.actsOnTheTerminal ? "?" : $0 }))
  }
}
