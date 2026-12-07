@testable import AppBundle
import Common
import XCTest

@MainActor
final class OversizedTiledWindowTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    private let monitor = Rect(topLeftX: -2560, topLeftY: 0, width: 2560, height: 1080)

    func testWindowThatRefusedToShrinkIsKeptOnItsMonitor() {
        // The rightmost of three tiles; the app keeps its minimum width, so the window would reach onto the next monitor
        let point = CGPoint(x: -854, y: 30).keepingOversizedWindow(
            requested: CGSize(width: 854, height: 997),
            actual: CGSize(width: 1109, height: 997),
            inside: monitor,
        )
        assertEquals(point, CGPoint(x: -1109, y: 30))
    }

    func testWindowThatRefusedToShrinkButStaysOnItsMonitorIsNotMoved() {
        let point = CGPoint(x: -2560, y: 30).keepingOversizedWindow(
            requested: CGSize(width: 853, height: 997),
            actual: CGSize(width: 1109, height: 997),
            inside: monitor,
        )
        assertEquals(point, CGPoint(x: -2560, y: 30))
    }

    func testWindowOfTheRequestedSizeIsNotMoved() {
        // AX sizes come back rounded; a tile may legitimately end a fraction past the monitor edge
        let point = CGPoint(x: -853.5, y: 30).keepingOversizedWindow(
            requested: CGSize(width: 853.5, height: 997),
            actual: CGSize(width: 854, height: 997),
            inside: monitor,
        )
        assertEquals(point, CGPoint(x: -853.5, y: 30))
    }

    func testWindowTooTallForItsTileIsKeptOnItsMonitor() {
        let point = CGPoint(x: -2560, y: 540).keepingOversizedWindow(
            requested: CGSize(width: 1280, height: 540),
            actual: CGSize(width: 1280, height: 700),
            inside: monitor,
        )
        assertEquals(point, CGPoint(x: -2560, y: 380))
    }

    func testWindowLargerThanTheMonitorStartsAtItsTopLeftCorner() {
        let point = CGPoint(x: -1280, y: 30).keepingOversizedWindow(
            requested: CGSize(width: 1280, height: 997),
            actual: CGSize(width: 3000, height: 997),
            inside: monitor,
        )
        assertEquals(point, CGPoint(x: -2560, y: 30))
    }

    func testLayoutKeepsOversizedTileOnTheMonitor() async throws {
        let workspace = Workspace.get(byName: name)
        assertEquals(workspace.focusWorkspace(), true)
        TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        let oversized = TestWindow.new(id: 3, parent: workspace.rootTilingContainer)
        oversized.minSizeForTest = CGSize(width: 800, height: 0) // its tile is 640 wide on the 1920 test monitor

        try await workspace.layoutWorkspace()

        let rect = try await oversized.getAxRect(.nonCancellable).orDie()
        assertEquals([rect.topLeftX, rect.width], [1120, 800])
    }
}
