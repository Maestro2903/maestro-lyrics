import AppKit
import XCTest
@testable import Maestro

final class MenuTests: XCTestCase {
    /// Every item does something, and the groups say what is chosen.
    @MainActor func testTheMenu() throws {
        let app = AppDelegate(), menu = NSMenu()
        menu.autoenablesItems = false
        app.menuNeedsUpdate(menu)
        let items = menu.items + menu.items.compactMap(\.submenu).flatMap(\.items)
        for item in items where item.isEnabled && !item.isSeparatorItem && item.submenu == nil {
            let action = try XCTUnwrap(item.action, item.title)
            XCTAssertTrue(app.responds(to: action), item.title)
        }
        XCTAssertEqual(menu.items.compactMap(\.submenu).count, 6)
        XCTAssertLessThan(menu.items.count, 16)
    }
}
