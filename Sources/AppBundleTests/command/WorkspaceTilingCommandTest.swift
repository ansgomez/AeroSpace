@testable import AppBundle
import Common
import XCTest

@MainActor
final class WorkspaceTilingCommandTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testParse() {
        assertNotNil(parseCommand("workspace-tiling toggle").cmdOrNil)
        assertNotNil(parseCommand("workspace-tiling --workspace a off").cmdOrNil)
        assertNotNil(parseCommand("workspace-tiling on --fail-if-noop").cmdOrNil)
        assertEquals(parseCommand("workspace-tiling toggle --fail-if-noop").errorOrNil, "--fail-if-noop is incompatible with 'toggle' argument")
    }

    func testOffFloatsWindowsOfFocusedWorkspace() async {
        let workspace = Workspace.get(byName: name).apply {
            TestWindow.new(id: 1, parent: $0.rootTilingContainer)
            TestWindow.new(id: 2, parent: $0.rootTilingContainer)
        }
        assertEquals(workspace.focusWorkspace(), true)
        let result = await parseCommand("workspace-tiling off").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(workspace.isTilingEnabled, false)
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([]), .floatingWindowsContainer([.window(1), .window(2)])]))
    }

    func testToggleTwiceRestoresTiling() async {
        let workspace = Workspace.get(byName: name).apply {
            TestWindow.new(id: 1, parent: $0.rootTilingContainer)
            TestWindow.new(id: 2, parent: $0.rootTilingContainer)
        }
        assertEquals(workspace.focusWorkspace(), true)
        await parseCommand("workspace-tiling toggle").cmdOrDie.run(.defaultEnv, .emptyStdin)
        await parseCommand("workspace-tiling toggle").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(workspace.isTilingEnabled, true)
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.window(1), .window(2)]), .floatingWindowsContainer([])]))
    }

    func testWorkspaceFlagTargetsOtherWorkspace() async {
        let other = Workspace.get(byName: "other").apply {
            TestWindow.new(id: 1, parent: $0.rootTilingContainer)
        }
        await parseCommand("workspace-tiling --workspace other off").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(other.isTilingEnabled, false)
        assertEquals(focus.workspace.isTilingEnabled, true)
        assertEquals(other.floatingWindows.map(\.windowId), [1])
    }

    func testFailIfNoop() async {
        let result = await parseCommand("workspace-tiling on --fail-if-noop").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 2)
    }

    func testLayoutTilingFailsOnTilingOffWorkspace() async {
        let workspace = Workspace.get(byName: name)
        TestWindow.new(id: 1, parent: workspace.floatingWindowsContainer).focusWindow()
        workspaceTilingOverrides[workspace.name] = false
        let result = await parseCommand("layout tiling").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 2)
        assertEquals(result.stderr, ["Workspace '\(workspace.name)' has tiling off. Use 'workspace-tiling on' to tile its windows"])
    }

    func testLayoutFloatingClearsModeFlag() async {
        let workspace = Workspace.get(byName: name)
        let window = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        window.isFloatingByWorkspaceMode = true // stale flag must not survive an explicit request
        _ = window.focusWindow()
        await parseCommand("layout floating").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(window.isFloatingByWorkspaceMode, false)
    }

    func testFormatVariable() async {
        TestWindow.new(id: 1, parent: Workspace.get(byName: "a").rootTilingContainer)
        TestWindow.new(id: 2, parent: Workspace.get(byName: "b").rootTilingContainer)
        workspaceTilingOverrides["b"] = false
        let result = await parseCommand("list-workspaces --all --format '%{workspace}|%{workspace-tiling}'").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.stdout, ["a|true", "b|false", "setUpWorkspacesForTests|true"])
    }
}
