import Foundation
import Testing

@testable import ImageCompare
@testable import SeamergeUI

/// The changed areas of images as changes: where the jumps lead, what VoiceOver says for each,
/// and the glide to one.
struct ImageChangesTests {
  /// The changes of `areas`, whose pixels these tests leave out.
  private static func changes(_ areas: [PixelRect], scale: Int = 1) -> ImageChanges {
    ImageChanges(
      pixels: ChangedPixels(
        areas: areas.map { ChangedPixels.Area(rect: $0, columns: 0, words: []) },
        differences: PixelDifferences(size: PixelSize(width: 300, height: 300))),
      pixelSize: PixelSize(width: 300, height: 300), scale: scale)
  }

  @Test func jumpsLeadFromChangeToChangeAndStopAtTheEnds() {
    var changes = Self.changes([
      PixelRect(x: 0, y: 0, width: 8, height: 8), PixelRect(x: 100, y: 0, width: 8, height: 8),
      PixelRect(x: 200, y: 200, width: 8, height: 8),
    ])
    #expect(changes.navigation.nextChange == 0)
    #expect(changes.navigation.previousChange == nil)
    #expect(changes.navigation.lastChange == 2)
    changes.current = 1
    #expect(changes.navigation.nextChange == 2)
    #expect(changes.navigation.previousChange == 0)
    changes.current = 2
    #expect(changes.navigation.nextChange == nil)
    #expect(changes.navigation.lastChange == nil)
    #expect(changes.navigation.firstChange == 0)
  }

  @Test func voiceOverNamesEachChangeByNumberSizeAndPlace() {
    let changes = Self.changes([
      PixelRect(x: 10, y: 10, width: 40, height: 12),
      PixelRect(x: 140, y: 140, width: 8, height: 8),
      PixelRect(x: 290, y: 150, width: 8, height: 8),
      PixelRect(x: 120, y: 280, width: 8, height: 8),
    ])
    #expect(changes.spokenName(of: 0) == "Change 1 of 4, 40 by 12 pixels, top left")
    #expect(changes.spokenPlace(of: 1) == "center")
    #expect(changes.spokenPlace(of: 2) == "right")
    #expect(changes.spokenPlace(of: 3) == "bottom")
  }

  @Test func changesOfADrawingAreSizedInTheUnitsOfItsFile() {
    let changes = Self.changes([PixelRect(x: 0, y: 0, width: 40, height: 12)], scale: 2)
    #expect(changes.spokenName(of: 0).hasPrefix("Change 1 of 1, 20 by 6 pixels"))
  }

  @Test func glideZoomsByTheSameFactorAndMovesInAStraightLine() {
    let start = ImageGlide.Place(magnification: 0.25, center: CGPoint(x: 0, y: 0))
    let end = ImageGlide.Place(magnification: 4, center: CGPoint(x: 100, y: 40))
    #expect(ImageGlide.place(from: start, to: end, at: 0) == start)
    #expect(ImageGlide.place(from: start, to: end, at: 1) == end)
    let middle = ImageGlide.place(from: start, to: end, at: 0.5)
    // Halfway the zoom has grown by the same factor as it has left to grow.
    #expect(abs(middle.magnification - 1) < 0.0001)
    #expect(middle.center == CGPoint(x: 50, y: 20))
  }
}
