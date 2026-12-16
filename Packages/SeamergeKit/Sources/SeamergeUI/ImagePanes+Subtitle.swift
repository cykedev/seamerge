import Foundation
import ImageCompare

extension ImagePanes {
  /// How the pixels of the images differ, as the subtitle says it, such as “3 changes”: empty
  /// while they are compared or if they cannot be.
  var subtitle: String {
    guard case .compared(let comparison) = outcome else { return "" }
    return switch comparison {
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
    case .sizeChanged:
      String(
        localized: "Size changed", bundle: .module,
        comment: "Subtitle: two images differ in width or height, so their pixels are not compared."
      )
    case .tooLarge:
      String(
        localized: "Too large to compare pixels", bundle: .module,
        comment: "Subtitle: two images are too large for their pixels to be compared.")
    case .changed(let areas):
      String(
        localized: "\(areas.count) changes", bundle: .module,
        comment: "Subtitle: the areas in which the pixels of two images differ, such as 3 changes.")
    }
  }
}
