import AppKit
import Foundation
package import TextIO
import UniformTypeIdentifiers

/// The drawing of SVG documents, the one part of comparing images that needs AppKit: ImageIO
/// does not read SVG, but `NSImage` draws it.
enum SVGDrawing {
  /// The pixels of the drawn image per unit of the document's own size.
  static let scale = 2

  /// The longest side, in pixels, of the drawing that tells whether a document draws anything.
  private static let probeSide = 512

  /// The size of the document `bytes` in its own units, from its `width` and `height`, else from
  /// its `viewBox`, or `nil` if AppKit cannot read it or draws nothing at all.
  ///
  /// A document that draws nothing is no image to compare: where AppKit cannot draw SVG, every
  /// document would come out empty and the same.
  static func size(of bytes: Data) -> CGSize? {
    guard let document = NSImage(data: bytes), document.size.width > 0,
      document.size.height > 0
    else { return nil }
    let reduction = min(1, CGFloat(probeSide) / max(document.size.width, document.size.height))
    let probe = PixelSize(
      width: max(Int((document.size.width * reduction).rounded(.up)), 1),
      height: max(Int((document.size.height * reduction).rounded(.up)), 1))
    guard let context = draw(document, size: probe), let pixels = context.data else { return nil }
    let bytes = UnsafeRawBufferPointer(start: pixels, count: context.bytesPerRow * probe.height)
    // Premultiplied RGBA: a pixel is drawn where its alpha, the fourth byte, is not 0.
    let drawsSomething = stride(from: 3, to: bytes.count, by: 4).contains { bytes[$0] != 0 }
    return drawsSomething ? document.size : nil
  }

  /// The document `bytes` drawn into an image of `size` pixels, in sRGB with 8 bits per channel.
  ///
  /// - Throws: ``ImageCompareError/undecodableImage`` if AppKit cannot read the document, or
  ///   ``ImageCompareError/undrawableImage`` if it cannot be drawn.
  static func image(of bytes: Data, size: PixelSize) throws(ImageCompareError) -> CGImage {
    guard let document = NSImage(data: bytes) else { throw .undecodableImage }
    guard let image = draw(document, size: size)?.makeImage() else { throw .undrawableImage }
    return image
  }

  /// A context of `size` pixels, in sRGB with 8 bits per channel and premultiplied alpha, with
  /// `document` drawn to fill it.
  private static func draw(_ document: NSImage, size: PixelSize) -> CGContext? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil,
        width: size.width,
        height: size.height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
    else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    document.draw(in: NSRect(x: 0, y: 0, width: size.width, height: size.height))
    NSGraphicsContext.restoreGraphicsState()
    return context
  }
}

extension ImageFile {
  /// Reads the text file `file` as an SVG document drawn at twice its size, or returns `nil` for
  /// a binary file, a text whose root element is not `svg`, or a document that AppKit cannot
  /// read or draws nothing of.
  ///
  /// The drawn size comes from the `width` and `height` of the document, else from its
  /// `viewBox`, rounded up to whole pixels. The document is drawn in full only when it is
  /// compared, but reading it draws it once small, on the caller's thread and for as long as its
  /// shapes take: call this off the main actor.
  package init?(svgFile file: LoadedFile) {
    let scale = CGFloat(SVGDrawing.scale)
    guard case .text(let text) = file.content, SVGDocument.hasSVGRoot(text.text),
      let size = SVGDrawing.size(of: file.bytes),
      let width = Int(exactly: (size.width * scale).rounded(.up)),
      let height = Int(exactly: (size.height * scale).rounded(.up))
    else { return nil }
    info = ImageInfo(
      format: .svg,
      pixelSize: PixelSize(width: width, height: height),
      scale: SVGDrawing.scale,
      fileSize: file.bytes.count,
      colorProfile: nil,
      bitsPerComponent: 8,
      hasAlpha: true,
      orientation: .up,
      composition: .single
    )
    bytes = file.bytes
    content = .svg
  }
}
