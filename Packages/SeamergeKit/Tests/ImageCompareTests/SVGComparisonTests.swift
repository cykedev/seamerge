import AppKit
import Foundation
import ImageCompare
import Testing
import TextIO
import UniformTypeIdentifiers

@Suite(.timeLimit(.minutes(1)))
struct SVGComparisonTests {
  @Test func sizeComesFromWidthAndHeightAndIsDoubled() throws {
    let file = try svg(#"width="200" height="100" viewBox="0 0 20 10""#, square)

    #expect(file.info.format == .svg)
    #expect(file.info.pixelSize == PixelSize(width: 400, height: 200))
    #expect(file.info.scale == 2)
  }

  @Test func sizeComesFromTheViewBoxWithoutWidthAndHeight() throws {
    let file = try svg(#"viewBox="0 0 30 15""#, square)

    #expect(file.info.pixelSize == PixelSize(width: 60, height: 30))
  }

  @Test func otherTextIsNoSVG() throws {
    #expect(try ImageFile(svgFile: LoadedFile(bytes: Data("No drawing here.\n".utf8))) == nil)
  }

  @Test func prologBeforeTheRootElementIsSkipped() throws {
    let document = """
      <?xml version="1.0" encoding="UTF-8"?>
      <!-- Drawn by hand. -->
      <!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN"
        "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd" [ <!ENTITY fill "red"> ]>
      <svg xmlns="http://www.w3.org/2000/svg" width="10" height="10">
        <rect width="10" height="10" fill="red"/>
      </svg>
      """

    let file = try #require(ImageFile(svgFile: LoadedFile(bytes: Data(document.utf8))))

    #expect(file.info.pixelSize == PixelSize(width: 20, height: 20))
  }

  /// AppKit draws a PDF written in plain text as well; only a document whose root element is
  /// `svg` is drawn.
  @Test func pdfInPlainTextIsNoSVG() throws {
    let content = "1 0 0 rg 10 10 100 50 re f"
    let pdf = Data(
      """
      %PDF-1.4
      1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj
      2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj
      3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 200 100] /Contents 4 0 R >> endobj
      4 0 obj << /Length \(content.utf8.count) >> stream
      \(content)
      endstream endobj
      trailer << /Root 1 0 R >>
      %%EOF

      """.utf8)

    let file = try LoadedFile(bytes: pdf)

    #expect(!file.isBinary)
    #expect(NSImage(data: pdf) != nil)
    #expect(ImageFile(svgFile: file) == nil)
  }

  /// XML names are case-sensitive: AppKit draws a root element `SVG`, but it is no SVG element.
  @Test func rootElementOfAnotherNameIsNoSVG() throws {
    let document = Data(
      #"<SVG xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect width="10" height="10"/></SVG>"#
        .utf8)

    #expect(NSImage(data: document) != nil)
    #expect(try ImageFile(svgFile: LoadedFile(bytes: document)) == nil)
  }

  @Test func rootElementWithThePrefixOfANamespaceIsSVG() throws {
    let document = Data(
      #"<s:svg xmlns:s="http://www.w3.org/2000/svg" width="10" height="10"><s:rect width="10" height="10"/></s:svg>"#
        .utf8)

    #expect(try ImageFile(svgFile: LoadedFile(bytes: document)) != nil)
  }

  /// A document that draws nothing is left as text, as every document would be where AppKit
  /// cannot draw SVG at all.
  @Test func documentThatDrawsNothingIsNoImage() throws {
    #expect(try svgIfAny(#"width="10" height="10""#, "") == nil)
  }

  @Test func rasterImageIsNoSVG() throws {
    let png = try TestImages.png(TestImages.gray(width: 8, height: 8))

    #expect(try ImageFile(svgFile: LoadedFile(bytes: png)) == nil)
  }

  @Test func changedTextThatDrawsTheSameHasNoVisibleChanges() async throws {
    let old = try svg(size, #"<rect x="10" y="10" width="20" height="20" fill="red"/>"#)
    let new = try svg(
      size, ##"<!-- A square. -->  <rect fill="#ff0000" x="10" y="10" width="20" height="20" />"##)

    #expect(try await ImageComparison.compare(old, new) == .noVisibleChanges)
  }

  @Test func changedShapeIsAnAreaInTheDoubledImage() async throws {
    let old = try svg(size, #"<rect x="10" y="10" width="20" height="20" fill="red"/>"#)
    let new = try svg(size, #"<rect x="10" y="10" width="20" height="20" fill="blue"/>"#)

    #expect(
      try await ImageComparison.compare(old, new).changedAreas
        == [PixelRect(x: 16, y: 16, width: 48, height: 48)])
  }

  /// The attributes of the root element that give a size of 100 by 50.
  private let size = #"width="100" height="50""#

  /// A red square at the top left.
  private let square = #"<rect width="5" height="5" fill="red"/>"#

  /// The image of an SVG document with the attributes `attributes` and the content `content`.
  private func svg(_ attributes: String, _ content: String) throws -> ImageFile {
    try #require(try svgIfAny(attributes, content))
  }

  /// The image of an SVG document with the attributes `attributes` and the content `content`, if
  /// it is one.
  private func svgIfAny(_ attributes: String, _ content: String) throws -> ImageFile? {
    let document = #"<svg xmlns="http://www.w3.org/2000/svg" \#(attributes)>\#(content)</svg>"#
    return try ImageFile(svgFile: LoadedFile(bytes: Data(document.utf8)))
  }
}
