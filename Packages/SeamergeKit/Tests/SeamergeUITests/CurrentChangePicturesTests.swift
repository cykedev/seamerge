import CoreGraphics
import MergeModel
import PaneKit
import Testing

@testable import SeamergeUI

/// Draws the pictures of the words that differ, in the current change and in another one, for the
/// visual review: a comparison and a merge in every look, and without color.
@MainActor
@Suite(.serialized) struct CurrentChangePicturesTests {
  /// A look, and whether the app shows without color what it shows in color.
  struct Variant: Sendable, CustomTestStringConvertible {
    var look: Look
    var isWithoutColor = false

    static let all =
      Look.all.map { Variant(look: $0) }
      + [Look.light, .dark].map { Variant(look: $0, isWithoutColor: true) }

    var testDescription: String {
      look.name + (isWithoutColor ? "-without-color" : "")
    }

    var options: DisplayOptions {
      DisplayOptions(
        increasesContrast: look.increasesContrast, differentiatesWithoutColor: isWithoutColor)
    }
  }

  @Test(arguments: Variant.all)
  func wordsOfAComparisonArePictured(variant: Variant) async throws {
    try Windows.picture(
      try await SampleDiffs.diff(old: Self.text(name: "count"), new: Self.text(name: "total")),
      context: SessionContext(), look: variant.look, options: variant.options, actsAsKey: true,
      size: Self.size, named: "words-comparison-\(variant.testDescription)")
  }

  @Test(arguments: Variant.all)
  func wordsOfAMergeArePictured(variant: Variant) async throws {
    try Windows.picture(
      try await SampleMerges.merge(
        base: Self.text(name: "count"), a: Self.text(name: "total"), b: Self.text(name: "sum")),
      context: SessionContext(), look: variant.look, options: variant.options, actsAsKey: true,
      size: CGSize(width: 1280, height: 640),
      named: "words-merge-\(variant.testDescription)"
    ) { controller in
      // Base shows yellow in a resolved conflict, and red in the open one below it.
      controller.perform(.useA)
      controller.presentation.setCurrentBlock(0)
    }
  }

  private static let size = CGSize(width: 1000, height: 320)

  /// Code whose changes are one word in a line each.
  private static func text(name: String) -> String {
    """
    import Foundation

    struct Cart {
      var items: [Item] = []

      func \(name)(of kind: Kind) -> Int {
        items.filter { $0.kind == kind }.count
      }

      func summary() -> String {
        "You have \\(\(name)(of: .open)) open items"
      }
    }

    """
  }
}
