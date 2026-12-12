import XCTest
@testable import MacDraw

final class ToolPaletteTests: XCTestCase {
    func testPenMenuListsEveryTip() throws {
        let palette = ToolPalette()
        let menu = try XCTUnwrap(palette.variantMenu(for: .pen))
        XCTAssertEqual(menu.items.map(\.title), PenTip.allCases.map(\.name))
        XCTAssertTrue(menu.items.allSatisfy { $0.image != nil }, "each tip shows a sample stroke")
    }

    func testPencilMenuListsEveryMedium() throws {
        let palette = ToolPalette()
        let menu = try XCTUnwrap(palette.variantMenu(for: .pencil))
        XCTAssertEqual(menu.items.map(\.title), ["Graphite", "Charcoal", "Chalk", "Pastel"])
    }

    func testOtherToolsHaveNoMenu() {
        let palette = ToolPalette()
        for t in Tool.allCases where t != .pen && t != .pencil {
            XCTAssertNil(palette.variantMenu(for: t), t.name)
        }
    }

    func testTheCurrentVariantIsTicked() throws {
        let palette = ToolPalette()
        palette.pencilKind = .chalk
        let menu = try XCTUnwrap(palette.variantMenu(for: .pencil))
        XCTAssertEqual(menu.items.filter { $0.state == .on }.map(\.title), ["Chalk"])
    }

    func testPickingFromTheMenuReportsTheVariant() throws {
        let palette = ToolPalette()
        var tip: PenTip?
        var kind: PencilKind?
        palette.onSelectPenTip = { tip = $0 }
        palette.onSelectPencilKind = { kind = $0 }

        let penMenu = try XCTUnwrap(palette.variantMenu(for: .pen))
        penMenu.performActionForItem(at: PenTip.calligraphyLeft.rawValue)
        XCTAssertEqual(tip, .calligraphyLeft)

        let pencilMenu = try XCTUnwrap(palette.variantMenu(for: .pencil))
        pencilMenu.performActionForItem(at: PencilKind.pastel.rawValue)
        XCTAssertEqual(kind, .pastel)
    }
}
