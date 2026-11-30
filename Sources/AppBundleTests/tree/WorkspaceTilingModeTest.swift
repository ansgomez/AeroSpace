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

    func testTilingOffFloatsTiledWindowsAndMarksThemForMaximize() {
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
            assertEquals(window.needsMaximize, true)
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
        assertEquals(byMode.needsMaximize, false)
    }

    func testFloatingWindowsOfTilingOffWorkspaceAreLeftAlone() {
        let workspace = Workspace.get(byName: name)
        let window = TestWindow.new(id: 1, parent: workspace.floatingWindowsContainer)
        workspaceTilingOverrides[workspace.name] = false
        normalizeWorkspaceTilingModes()
        assertEquals(window.isFloatingByWorkspaceMode, false)
        assertEquals(window.needsMaximize, false)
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
        assertEquals(target.floatingWindows.singleOrNil()?.needsMaximize, true)
    }

    func testWindowFloatedByModeMovedToOtherTilingOffWorkspaceKeepsSize() async {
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
        assertEquals(window.needsMaximize, false)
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
    }
}
