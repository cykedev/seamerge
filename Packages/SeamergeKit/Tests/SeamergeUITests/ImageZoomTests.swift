import Foundation
import ImageCompare
import Testing

@testable import SeamergeUI

/// The zoom of image panes: the fit, the steps of Zoom In and Zoom Out, and Actual Size.
struct ImageZoomTests {
  @Test func largeImageFitsByItsLongerSide() {
    let zoom = ImageZoom(
      pixelSizes: [CGSize(width: 4000, height: 1000)], paneSize: CGSize(width: 800, height: 600),
      backingScale: 2)
    #expect(zoom.fitMagnification.isClose(to: 0.2))
    // A hair below, so that the image never reaches past the pane by rounding.
    #expect(zoom.fitMagnification < 0.2)
  }

  @Test func coupledImagesFitTheLargerOne() {
    let zoom = ImageZoom(
      pixelSizes: [CGSize(width: 400, height: 300), CGSize(width: 1600, height: 300)],
      paneSize: CGSize(width: 800, height: 600), backingScale: 2)
    #expect(zoom.fitMagnification.isClose(to: 0.5))
  }

  @Test func smallImageFitsAtEightTimesItsActualSizeAtMost() {
    let zoom = ImageZoom(
      pixelSizes: [CGSize(width: 16, height: 16)], paneSize: CGSize(width: 800, height: 600),
      backingScale: 2)
    #expect(zoom.fitMagnification == 4)
    #expect(zoom.actualSize == 0.5)
  }

  @Test func zoomInDoublesTheActualSizeFromAnyMagnification() {
    let zoom = ImageZoom(
      pixelSizes: [CGSize(width: 4000, height: 3000)], paneSize: CGSize(width: 800, height: 600),
      backingScale: 2)
    #expect(zoom.zoomedIn(from: 0.2) == 0.25)
    #expect(zoom.zoomedIn(from: 0.25) == 0.5)
    #expect(zoom.zoomedIn(from: 0.5) == 1)
    #expect(zoom.zoomedOut(from: 0.5) == 0.25)
    #expect(zoom.zoomedOut(from: 0.3) == 0.25)
  }

  @Test func zoomEndsAtThirtyTwoTimesTheActualSize() {
    let zoom = ImageZoom(
      pixelSizes: [CGSize(width: 100, height: 100)], paneSize: CGSize(width: 800, height: 600),
      backingScale: 1)
    #expect(zoom.zoomedIn(from: 16) == 32)
    #expect(zoom.zoomedIn(from: 32) == nil)
  }

  @Test func zoomOutEndsAtAQuarterOfTheFitOrTheActualSize() {
    let zoom = ImageZoom(
      pixelSizes: [CGSize(width: 4000, height: 3000)], paneSize: CGSize(width: 800, height: 600),
      backingScale: 1)
    #expect(zoom.minimumMagnification.isClose(to: 0.05))
    #expect(zoom.zoomedOut(from: 0.0625) == nil)
    #expect(zoom.zoomedOut(from: 0.125) == 0.0625)
  }

  @Test func pixelsAreSharpFromTheActualSizeOn() {
    #expect(ImageZoom.showsSharpPixels(at: 0.5, backingScale: 2))
    #expect(!ImageZoom.showsSharpPixels(at: 0.49, backingScale: 2))
  }

  @Test func renditionTakesThePixelsOfTheDisplayAsAPowerOfTwo() {
    let size = PixelSize(width: 4000, height: 3000)
    #expect(ImageRendition.longestSide(toShow: size, at: 0.2, backingScale: 2) == 2048)
    #expect(ImageRendition.longestSide(toShow: size, at: 0.5, backingScale: 2) == 4000)
    #expect(ImageRendition.longestSide(toShow: size, at: 0.001, backingScale: 1) == 64)
  }

  @Test func jumpZoomsToTheStepAtOrBelowWhatFillsHalfThePane() {
    let zoom = ImageZoom(
      pixelSizes: [CGSize(width: 4000, height: 3000)], paneSize: CGSize(width: 800, height: 600),
      backingScale: 2)
    // 3 points per pixel lies between the steps 2 and 4.
    #expect(zoom.magnification(showingAtMost: 3) == 2)
    #expect(zoom.magnification(showingAtMost: 0.5) == 0.5)
    // A change larger than half the pane at the fit stays fitted; a tiny one stops at 800 %,
    // eight times the actual size, so that what lies around it stays in view.
    #expect(zoom.magnification(showingAtMost: 0.01) == zoom.fitMagnification)
    #expect(zoom.magnification(showingAtMost: 1000) == zoom.actualSize * 8)
    #expect(zoom.magnification(showingAtMost: 1000) < zoom.maximumMagnification)
  }

  /// A small image fitted at more than 800 % stays fitted when the window jumps to a change.
  @Test func jumpNeverZoomsBelowTheFit() {
    let zoom = ImageZoom(
      pixelSizes: [CGSize(width: 16, height: 16)], paneSize: CGSize(width: 800, height: 600),
      backingScale: 2)
    #expect(zoom.fitMagnification == zoom.actualSize * 8)
    #expect(zoom.magnification(showingAtMost: 1000) == zoom.fitMagnification)
  }
}

extension CGFloat {
  /// Whether the value is `other` but for the hair by which a fit stays below the exact one.
  fileprivate func isClose(to other: CGFloat) -> Bool {
    abs(self - other) <= other * 1e-5
  }
}
