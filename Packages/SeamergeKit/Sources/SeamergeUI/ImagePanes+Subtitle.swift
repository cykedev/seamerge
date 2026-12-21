import Foundation
import ImageCompare
import MergeModel

extension ImagePanes {
  /// How the pixels of the images differ, as the subtitle says it, such as “3 changes”, or for a
  /// merge with a base what each side changed, such as “1 change from A · 2 from B”: empty
  /// while they are compared or if they cannot be.
  var subtitle: String {
    var comparisons: [ImageComparison] = []
    for outcome in outcomes {
      guard case .compared(let comparison) = outcome else { return "" }
      comparisons.append(comparison)
    }
    guard comparisons.count == 2 else {
      return comparisons.first.map(subtitle(of:)) ?? ""
    }
    return Self.subtitle(ofSidesChanging: comparisons[0], comparisons[1])
  }

  /// The subtitle of the images of a file that moved, as `isRenamed` tells: where their files
  /// hold the same bytes, it says that the file moved without a change.
  func subtitle(isRenamed: Bool) -> String {
    guard isRenamed, outcomes.count == 1, case .compared(.identical) = outcomes.first else {
      return subtitle
    }
    return SessionSummary.renamedWithoutChanges
  }

  /// How the images of a comparison differ, as `comparison` tells.
  private func subtitle(of comparison: ImageComparison) -> String {
    switch comparison {
    case .identical:
      SessionSummary.noChanges
    case .noVisibleChanges where sides.comparesFirstFramesOnly:
      String(
        localized: "No visible changes in the first frame", bundle: .module,
        comment: "Subtitle: two animations have the same first frame; later frames may differ.")
    case .noVisibleChanges:
      String(
        localized: "No visible changes", bundle: .module,
        comment: "Subtitle: two images have the same pixels, but their files differ.")
    case .changesWithinTolerance(let tolerance):
      Self.noChanges(above: tolerance)
    case .sizeChanged:
      String(
        localized: "Size changed", bundle: .module,
        comment: "Subtitle: two images differ in width or height, so their pixels are not compared."
      )
    case .tooLarge:
      String(
        localized: "Too large to compare pixels", bundle: .module,
        comment: "Subtitle: two images are too large for their pixels to be compared.")
    case .changed(let pixels):
      String(
        localized: "\(pixels.areas.count) changes", bundle: .module,
        comment: "Subtitle: the areas in which the pixels of two images differ, such as 3 changes.")
    }
  }

  /// What the sides of a merge changed in the base, `a` and `b`: how many areas each changed,
  /// or for each whose pixels are not compared why not.
  private static func subtitle(ofSidesChanging a: ImageComparison, _ b: ImageComparison)
    -> String
  {
    func changeCount(_ comparison: ImageComparison) -> Int? {
      switch comparison {
      case .identical, .noVisibleChanges, .changesWithinTolerance: 0
      case .changed(let pixels): pixels.areas.count
      case .sizeChanged, .tooLarge: nil
      }
    }
    if let countOfA = changeCount(a), let countOfB = changeCount(b) {
      // Neither side changed the base beyond the tolerance; where it leaves out a change, the
      // subtitle says so rather than that nothing changed.
      if countOfA == 0, countOfB == 0,
        let tolerance = [a, b].lazy.compactMap(\.leftOutTolerance).first
      {
        return noChanges(above: tolerance)
      }
      return SessionSummary.changeCounts(a: countOfA, b: countOfB)
    }
    let parts = [(Role.a, a), (Role.b, b)].map { role, comparison in
      switch comparison {
      case .sizeChanged:
        String(
          localized: "Size changed in \(role.letter)", bundle: .module,
          comment:
            "Subtitle: a side of a merge of images has another size than the base, such as Size changed in A."
        )
      case .tooLarge:
        String(
          localized: "Too large to compare pixels", bundle: .module,
          comment: "Subtitle: two images are too large for their pixels to be compared.")
      case .identical, .noVisibleChanges, .changesWithinTolerance, .changed:
        String(
          localized: "\(changeCount(comparison) ?? 0) changes from \(role.letter)",
          bundle: .module,
          comment:
            "Subtitle: the changed areas of a side of a merge of images, such as 2 changes from B."
        )
      }
    }
    return parts[0] == parts[1] ? parts[0] : parts.joined(separator: SessionSummary.separator)
  }

  /// That no pixel moved by more than `tolerance`, such as “No changes above 3 % tolerance”, as the
  /// subtitle says it where the tolerance leaves out every pixel that differs.
  private static func noChanges(above tolerance: Float) -> String {
    String(
      localized: "No changes above \(SessionWindowController.toleranceText(tolerance)) tolerance",
      bundle: .module,
      comment:
        "Subtitle: the pixels of two images differ, but none by more than the tolerance, such as No changes above 3 % tolerance."
    )
  }
}

extension ImageComparison {
  /// The tolerance that leaves out every pixel that differs, or `nil` unless it does.
  fileprivate var leftOutTolerance: Float? {
    guard case .changesWithinTolerance(let tolerance) = self else { return nil }
    return tolerance
  }
}
