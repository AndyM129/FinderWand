import AppKit
import XCTest

final class MenuItemImageTests: XCTestCase {

    func testSymbolUsesMenuPointSizeWithoutForcingSquareAspectRatio() throws {
        let image = try XCTUnwrap(MenuItemImage.symbol(named: "doc.badge.plus", accessibilityDescription: nil))

        XCTAssertLessThanOrEqual(image.size.width, MenuItemImage.pointSize)
        XCTAssertLessThanOrEqual(image.size.height, MenuItemImage.pointSize)
        XCTAssertNotEqual(image.size.width, image.size.height)
    }

    func testWideBitmapIsCenteredWithoutStretching() throws {
        let source = NSImage(size: NSSize(width: 20, height: 10), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        let sourceData = try XCTUnwrap(source.tiffRepresentation)
        let encoded = try XCTUnwrap(MenuImageEncoder.encode(sourceData.base64EncodedString(),
                                                             pluginFolder: FileManager.default.temporaryDirectory))
        let pngData = try XCTUnwrap(Data(base64Encoded: encoded))
        let rep = try XCTUnwrap(NSBitmapImageRep(data: pngData))

        XCTAssertEqual(rep.pixelsWide, 32)
        XCTAssertEqual(rep.pixelsHigh, 32)
        let centerAlpha = try XCTUnwrap(rep.colorAt(x: 16, y: 16)?.alphaComponent)
        let bottomAlpha = try XCTUnwrap(rep.colorAt(x: 16, y: 1)?.alphaComponent)
        let topAlpha = try XCTUnwrap(rep.colorAt(x: 16, y: 30)?.alphaComponent)
        XCTAssertEqual(centerAlpha, 1, accuracy: 0.01)
        XCTAssertEqual(bottomAlpha, 0, accuracy: 0.01)
        XCTAssertEqual(topAlpha, 0, accuracy: 0.01)
    }
}
