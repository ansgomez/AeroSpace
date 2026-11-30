@testable import AppBundle
import Common
import XCTest

@MainActor
final class WorkspaceTilingModeTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testDefaultEveryWorkspaceTiles() {
        assertEquals(Workspace.get(byName: "a").isTilingEnabled, true)
    }

    func testConfigListDecidesDefault() {
        config.tilingWorkspaces = ["1"]
        assertEquals(Workspace.get(byName: "1").isTilingEnabled, true)
        assertEquals(Workspace.get(byName: "2").isTilingEnabled, false)
    }

    func testOverrideWinsOverConfig() {
        config.tilingWorkspaces = ["1"]
        workspaceTilingOverrides["1"] = false
        workspaceTilingOverrides["2"] = true
        assertEquals(Workspace.get(byName: "1").isTilingEnabled, false)
        assertEquals(Workspace.get(byName: "2").isTilingEnabled, true)
    }

    func testTilingOffFloatsTiledWindowsAndKeepsThemMaximized() {
        let workspace = Workspace.get(byName: name).apply {
            $0.rootTilingContainer.apply {
                TestWindow.new(id: 1, parent: $0)
                TestWindow.new(id: 2, parent: $0)
            }
        }
        workspaceTilingOverrides[workspace.name] = false
        normalizeWorkspaceTilingModes()
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([]), .floatingWindowsContainer([.window(1), .window(2)])]))
        for window in workspace.floatingWindows {
            assertEquals(window.isFloatingByWorkspaceMode, true)
            assertEquals(window.keepsMaximized, true)
        }
    }

    func testTilingOnRetilesOnlyWindowsFloatedByTheMode() {
        let workspace = Workspace.get(byName: name)
        _ = workspace.rootTilingContainer
        let byMode = TestWindow.new(id: 1, parent: workspace.floatingWindowsContainer)
        byMode.isFloatingByWorkspaceMode = true
        TestWindow.new(id: 2, parent: workspace.floatingWindowsContainer) // floated by the user or a dialog
        normalizeWorkspaceTilingModes()
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.window(1)]), .floatingWindowsContainer([.window(2)])]))
        assertEquals(byMode.isFloatingByWorkspaceMode, false)
        assertEquals(byMode.keepsMaximized, false)
    }

    func testFloatingWindowsOfTilingOffWorkspaceAreLeftAlone() {
        let workspace = Workspace.get(byName: name)
        let window = TestWindow.new(id: 1, parent: workspace.floatingWindowsContainer)
        workspaceTilingOverrides[workspace.name] = false
        normalizeWorkspaceTilingModes()
        assertEquals(window.isFloatingByWorkspaceMode, false)
        assertEquals(window.keepsMaximized, false)
    }

    func testTiledWindowMovedIntoTilingOffWorkspaceFloats() async {
        let source = Workspace.get(byName: "source").apply {
            TestWindow.new(id: 1, parent: $0.rootTilingContainer)
        }
        let target = Workspace.get(byName: "dest")
        workspaceTilingOverrides["dest"] = false
        assertEquals(source.focusWorkspace(), true)
        await parseCommand("move-node-to-workspace --window-id 1 dest").cmdOrDie.run(.defaultEnv, .emptyStdin)
        normalizeWorkspaceTilingModes()
        assertEquals(target.layoutDescription, .workspace([.h_tiles([]), .floatingWindowsContainer([.window(1)])]))
        assertEquals(target.floatingWindows.singleOrNil()?.keepsMaximized, true)
    }

    func testManuallySizedWindowMovedToOtherTilingOffWorkspaceKeepsSize() async {
        let source = Workspace.get(byName: "source")
        _ = Workspace.get(byName: "dest").rootTilingContainer
        let window = TestWindow.new(id: 1, parent: source.floatingWindowsContainer)
        window.isFloatingByWorkspaceMode = true
        workspaceTilingOverrides["source"] = false
        workspaceTilingOverrides["dest"] = false
        let target = Workspace.get(byName: "dest")
        assertEquals(source.focusWorkspace(), true)
        await parseCommand("move-node-to-workspace --window-id 1 dest").cmdOrDie.run(.defaultEnv, .emptyStdin)
        normalizeWorkspaceTilingModes()
        assertEquals(target.layoutDescription, .workspace([.h_tiles([]), .floatingWindowsContainer([.window(1)])]))
        assertEquals(window.keepsMaximized, false)
    }

    func testMaximizedWindowMovedToOtherTilingOffWorkspaceStaysMaximized() async {
        let source = Workspace.get(byName: "source")
        _ = Workspace.get(byName: "dest").rootTilingContainer
        let window = TestWindow.new(id: 1, parent: source.floatingWindowsContainer)
        window.isFloatingByWorkspaceMode = true
        window.keepsMaximized = true
        workspaceTilingOverrides["source"] = false
        workspaceTilingOverrides["dest"] = false
        assertEquals(source.focusWorkspace(), true)
        await parseCommand("move-node-to-workspace --window-id 1 dest").cmdOrDie.run(.defaultEnv, .emptyStdin)
        normalizeWorkspaceTilingModes()
        assertEquals(window.keepsMaximized, true)
    }

    func testWindowsOnScreenAtStartupAreMaximizedToo() async {
        let workspace = Workspace.get(byName: name).apply {
            TestWindow.new(id: 1, parent: $0.rootTilingContainer)
        }
        workspaceTilingOverrides[workspace.name] = false
        $refreshSessionEvent.withValue(.startup) {
            normalizeWorkspaceTilingModes()
        }
        assertEquals(workspace.floatingWindows.singleOrNil()?.keepsMaximized, true)
    }

    func testLayoutKeepsMaximizingUntilChangedWithMouse() async throws {
        let workspace = Workspace.get(byName: name)
        let window = TestWindow.new(id: 1, parent: workspace.floatingWindowsContainer, rect: Rect(topLeftX: 10, topLeftY: 10, width: 100, height: 100))
        window.isFloatingByWorkspaceMode = true
        window.keepsMaximized = true
        workspaceTilingOverrides[workspace.name] = false
        let maximized = workspace.workspaceMonitor.visibleRectPaddedByOuterGaps

        try await workspace.layoutWorkspace()
        assertEquals(try await window.getAxRect(.nonCancellable)?.frameForTest, maximized.frameForTest)

        window.setAxFrame(CGPoint(x: 20, y: 20), CGSize(width: 50, height: 50)) // e.g. the app resized itself
        try await workspace.layoutWorkspace()
        assertEquals(try await window.getAxRect(.nonCancellable)?.frameForTest, maximized.frameForTest)

        let manual = Rect(topLeftX: 30, topLeftY: 30, width: 60, height: 60)
        window.setAxFrame(manual.topLeftCorner, manual.size)
        floatingWindowChangedWithMouse(window)
        try await workspace.layoutWorkspace()
        assertEquals(window.keepsMaximized, false)
        assertEquals(try await window.getAxRect(.nonCancellable)?.frameForTest, manual.frameForTest)
    }

    func testFittedVerticallyKeepsWindowsAboveTheBottomGap() {
        let area = Rect(topLeftX: 0, topLeftY: 0, width: 1920, height: 1028)
        // macOS half-screen tile: full visible height, so it reaches under the bar
        assertEquals(Rect(topLeftX: 0, topLeftY: 0, width: 960, height: 1080).fittedVertically(in: area)?.frameForTest, [0, 0, 960, 1028])
        // A window that fits but was moved down over the bar is moved up, keeping its size
        assertEquals(Rect(topLeftX: 100, topLeftY: 900, width: 500, height: 300).fittedVertically(in: area)?.frameForTest, [100, 728, 500, 300])
        assertEquals(Rect(topLeftX: 100, topLeftY: -20, width: 500, height: 300).fittedVertically(in: area)?.frameForTest, [100, 0, 500, 300])
        // Already inside (sub-point rounding tolerated): nothing to do
        assertNil(Rect(topLeftX: 100, topLeftY: 100, width: 500, height: 300).fittedVertically(in: area))
        assertNil(Rect(topLeftX: 0, topLeftY: 0, width: 960, height: 1028.5).fittedVertically(in: area))
    }

    func testLayoutKeepsManuallyPlacedWindowAboveTheBar() async throws {
        config.gaps = Gaps(inner: .zero, outer: .init(left: 0, bottom: 52, top: 0, right: 0))
        let workspace = Workspace.get(byName: name)
        assertEquals(workspace.focusWorkspace(), true)
        workspaceTilingOverrides[workspace.name] = false
        let halfTile = Rect(topLeftX: 0, topLeftY: 0, width: 960, height: 1080)
        let window = TestWindow.new(id: 1, parent: workspace.floatingWindowsContainer, rect: halfTile)
        window.isFloatingByWorkspaceMode = true // manually placed: keepsMaximized is false
        let userFloated = TestWindow.new(id: 2, parent: workspace.floatingWindowsContainer, rect: halfTile)

        currentlyManipulatedWithMouseWindowId = 1 // still dragging: left alone
        try await workspace.layoutWorkspace()
        assertEquals(try await window.getAxRect(.nonCancellable)?.frameForTest, halfTile.frameForTest)

        currentlyManipulatedWithMouseWindowId = nil
        try await workspace.layoutWorkspace()
        assertEquals(try await window.getAxRect(.nonCancellable)?.frameForTest, [0, 0, 960, 1028])
        assertEquals(try await userFloated.getAxRect(.nonCancellable)?.frameForTest, halfTile.frameForTest)
    }

    func testLayoutFloatingStopsMaximizing() async {
        let workspace = Workspace.get(byName: name)
        let window = TestWindow.new(id: 1, parent: workspace.floatingWindowsContainer)
        window.isFloatingByWorkspaceMode = true
        window.keepsMaximized = true
        workspaceTilingOverrides[workspace.name] = false
        await parseCommand("layout --window-id 1 floating").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(window.keepsMaximized, false)
    }

    func testWindowDraggedWithMouseIsNotTiledUntilReleased() {
        let workspace = Workspace.get(byName: name)
        _ = workspace.rootTilingContainer
        let window = TestWindow.new(id: 1, parent: workspace.floatingWindowsContainer)
        window.isFloatingByWorkspaceMode = true
        currentlyManipulatedWithMouseWindowId = 1
        defer { currentlyManipulatedWithMouseWindowId = nil }
        normalizeWorkspaceTilingModes()
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([]), .floatingWindowsContainer([.window(1)])]))
        assertEquals(window.isFloatingByWorkspaceMode, true)

        currentlyManipulatedWithMouseWindowId = nil // mouse released
        normalizeWorkspaceTilingModes()
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.window(1)]), .floatingWindowsContainer([])]))
    }

    func testFrozenWindowKeepsModeFlag() {
        let workspace = Workspace.get(byName: name)
        let window = TestWindow.new(id: 1, parent: workspace.floatingWindowsContainer)
        window.isFloatingByWorkspaceMode = true
        assertEquals(FrozenWindow(window).isFloatingByWorkspaceMode, true)
        window.keepsMaximized = true
        assertEquals(FrozenWindow(window).keepsMaximized, true)
    }
}

extension Rect {
    fileprivate var frameForTest: [CGFloat] { [topLeftX, topLeftY, width, height] }
}
