import AppKit
import Common

/// Tiling mode set at run time with `workspace-tiling`, by workspace name.
/// Kept by name, not on `Workspace`, because empty workspaces are garbage collected.
/// Survives `reload-config`; reset when AeroSpace restarts.
@MainActor var workspaceTilingOverrides: [String: Bool] = [:]

extension Workspace {
    @MainActor var isTilingEnabled: Bool {
        workspaceTilingOverrides[name] ?? config.tilingWorkspaces.map { $0.contains(name) } ?? true
    }
}

/// Moves windows between the tiling tree and the floating container so that every workspace matches its
/// tiling mode. Runs before every layout, so all the ways a window can enter a workspace are covered here.
@MainActor func normalizeWorkspaceTilingModes() {
    for workspace in Workspace.all {
        normalizeWorkspaceTilingMode(workspace)
    }
}

@MainActor func normalizeWorkspaceTilingMode(_ workspace: Workspace) {
    if workspace.isTilingEnabled {
        // Read existing containers only: the getters create missing ones
        let floating = workspace.children.filterIsInstance(of: FloatingWindowsContainer.self)
            .flatMap { $0.children.filterIsInstance(of: Window.self) }
        // A window dragged with the mouse is tiled after the button is released
        for window in floating where window.isFloatingByWorkspaceMode && window.windowId != currentlyManipulatedWithMouseWindowId {
            window.isFloatingByWorkspaceMode = false
            window.keepsMaximized = false
            let data = unbindAndGetBindingDataForNewTilingWindow(workspace, window: window)
            window.bind(to: data.parent, adaptiveWeight: data.adaptiveWeight, index: data.index)
        }
    } else {
        let tiled = workspace.children.filterIsInstance(of: TilingContainer.self).flatMap(\.allLeafWindowsRecursive)
        for window in tiled {
            window.bindAsFloatingWindow(to: workspace)
            window.isFloatingByWorkspaceMode = true
            window.keepsMaximized = true
        }
    }
}

/// The user moved or resized a floating window with the mouse
/// The user moved or resized a floating window with the mouse: from now on it keeps the frame they gave it
@MainActor func floatingWindowChangedWithMouse(_ window: Window) {
    window.keepsMaximized = false
}

extension Rect {
    /// The frame moved or shortened so it fits vertically inside `area`, or nil when it already does
    func fittedVertically(in area: Rect) -> Rect? {
        let tolerance: CGFloat = 1 // AX frames come back rounded
        if minY >= area.minY - tolerance && maxY <= area.maxY + tolerance { return nil }
        if height <= area.height { // Fits: move it, keeping its size
            let top = minY < area.minY ? area.minY : area.maxY - height
            return Rect(topLeftX: topLeftX, topLeftY: top, width: width, height: height)
        }
        // Too tall (e.g. a macOS half-screen tile, which ignores the outer gaps): shorten it
        let top = max(minY, area.minY)
        return Rect(topLeftX: topLeftX, topLeftY: top, width: width, height: area.maxY - top)
    }
}
