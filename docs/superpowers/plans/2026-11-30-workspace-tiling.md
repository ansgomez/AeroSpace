# Per-workspace tiling toggle Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Workspaces can have tiling off (windows float, arrive maximized), toggled per workspace with `workspace-tiling`, shown on OpenBoringBar.

**Architecture:** AeroSpace keeps a name→Bool override map plus a `tiling-workspaces` config default. One normalization pass moves windows between the tiling tree and the floating container to match each workspace's mode, and marks arriving windows for maximize, applied in `layoutFloatingWindow`. The bar reads `%{workspace-tiling}` with an old-AeroSpace fallback and draws a marker.

**Tech Stack:** Swift 6 / SwiftPM (AeroSpace, `./swift-test.sh`), Swift 5 / Xcode + CocoaPods (OpenBoringBar, `./scripts/bootstrap.sh`).

**Spec:** `docs/superpowers/specs/2026-11-30-workspace-tiling-design.md`

## Global Constraints

- Config key: `tiling-workspaces` (array of strings, no duplicates). Unset = every workspace tiles.
- Command: `workspace-tiling [--workspace <workspace>] (on|off|toggle)`, `--fail-if-noop` with on/off only (same rule as `enable`).
- Format variable: `workspace-tiling` (Bool).
- Maximize frame = `workspaceMonitorInfo.visibleRectPaddedByOuterGaps`.
- OpenBoringBar: `AGENTS.md` rules (CLI only in `AeroSpaceClient`, models in `Core/Domain/Models`, one type per file, bootstrap after every change, README + AGENTS.md sync, screenshots re-rendered, privacy rules).
- Builds: at most 3 parallel jobs (`swift build -j 3`, `xcodebuild -jobs 3`): shared 18 GB machine.
- Commits on branch `workspace-tiling` in both repos, local only, no push. OpenBoringBar commits use the repo's noreply address.

## Review Focus

1. Window currently dragged by the mouse into a tiling-off monitor: must not be maximized mid-drag (skip while `currentlyManipulatedWithMouseWindowId == windowId`, keep pending).
2. Toggle `off` on an invisible workspace: windows hidden in corner; maximize applied when shown, not into the corner. (Pending flag consumed only in `layoutFloatingWindow`, which runs only for visible workspaces.)
3. AeroSpace not yet running at bar login: bar must not lock into old-format fallback (only stderr "Unknown interpolation variable" triggers it).
4. `reload-config` while toggled: override kept.
5. Dialog windows on a tiling-on workspace: never tiled by normalization (flag false).

---

### Task 1: AeroSpace mode state, config key, normalization, maximize

**Files:**
- Modify: `Sources/AppBundle/config/Config.swift` (add `var tilingWorkspaces: OrderedSet<String>? = nil`)
- Modify: `Sources/AppBundle/config/parseConfig.swift` (parser entry `"tiling-workspaces"`, reuse `parsePersistentWorkspaces` mapped to Optional)
- Modify: `Sources/AppBundle/tree/Window.swift` (`var isFloatingByWorkspaceMode = false`, `var needsMaximize = false`)
- Create: `Sources/AppBundle/tree/workspaceTilingMode.swift`
- Modify: `Sources/AppBundle/tree/MacWindow.swift` (make `unbindAndGetBindingDataForNewTilingWindow` internal)
- Modify: `Sources/AppBundle/layout/refresh.swift` (call pass in `refreshModel_nonCancellable` non-FFM branch and at start of `layoutWorkspaces`)
- Modify: `Sources/AppBundle/layout/layoutRecursive.swift` (`layoutFloatingWindow` applies `needsMaximize`)
- Test: `Sources/AppBundleTests/tree/WorkspaceTilingModeTest.swift`, `Sources/AppBundleTests/config/ConfigTest.swift`

**Interfaces — Produces:**
- `@MainActor var workspaceTilingOverrides: [String: Bool]`
- `extension Workspace { @MainActor var isTilingEnabled: Bool }` = `workspaceTilingOverrides[name] ?? config.tilingWorkspaces.map { $0.contains(name) } ?? true`
- `@MainActor func normalizeWorkspaceTilingModes()` — for every workspace: tiling off → each window in `rootTilingContainer.allLeafWindowsRecursive` is `bindAsFloatingWindow`, `isFloatingByWorkspaceMode = true`, `needsMaximize = !isStartup`; tiling on → each `floatingWindows` element with the flag is bound via `unbindAndGetBindingDataForNewTilingWindow(workspace, window:)`, flags cleared.
- `@MainActor func normalizeWorkspaceTilingMode(_ workspace: Workspace)` — single-workspace version used by the command.

- [ ] Step 1: tests — `testTilingOffFloatsTiledWindows` (2 tiled windows → floating container, both flagged, `needsMaximize` true); `testTilingOnRetilesOnlyFlagged` (flagged + unflagged floating → only flagged tiled); `testDefaultAllTiling` (config unset → `isTilingEnabled` true); `testConfigList` (`tilingWorkspaces = ["1"]` → "1" true, "2" false); `testOverrideWins`; `testMoveTiledWindowIntoTilingOffWorkspace` (run `move-node-to-workspace` then pass → floating flagged); config parse test for `tiling-workspaces = ['1','2']` and duplicate error.
- [ ] Step 2: `./swift-test.sh` → new tests fail to compile/fail.
- [ ] Step 3: implement. Maximize in `layoutFloatingWindow`: if `needsMaximize && windowId != currentlyManipulatedWithMouseWindowId` → `setAxFrame(rect.topLeftCorner, rect.size)`, `lastFloatingSize = rect.size`, `needsMaximize = false`, skip proportional move.
- [ ] Step 4: `./swift-test.sh` → all pass.
- [ ] Step 5: commit `feat: per-workspace tiling mode model and normalization`.

### Task 2: `workspace-tiling` command, `layout` guards, format variable, docs

**Files:**
- Create: `docs/aerospace-workspace-tiling.adoc` (synopsis like `aerospace-enable.adoc` + `--workspace`)
- Create: `Sources/Common/cmdArgs/impl/WorkspaceTilingCmdArgs.swift` (`State { on, off, toggle }`, `--workspace`, `--fail-if-noop`)
- Modify: `Sources/Common/cmdArgs/cmdArgsManifest.swift`, `Sources/AppBundle/command/cmdManifest.swift`
- Create: `Sources/AppBundle/command/impl/WorkspaceTilingCommand.swift`
- Modify: `Sources/AppBundle/command/impl/LayoutCommand.swift` (`.tiling` fails on tiling-off workspace: "Workspace '<n>' has tiling off. Use 'workspace-tiling on'"; `.floating` sets `isFloatingByWorkspaceMode = false`)
- Modify: `Sources/Common/cmdArgs/impl/ListWindowsCmdArgs.swift` (`case workspaceTiling = "workspace-tiling"`), `Sources/AppBundle/command/format.swift`
- Modify: `grammar/commands-bnf-grammar.txt`, `docs/commands.adoc` (include), `docs/aerospace-list-workspaces.adoc`/format var docs, `docs/guide.adoc` (config key), `docs/config-examples/default-config.toml` (commented example)
- Regenerate: `./generate.sh` (cmd help, subcommand descriptions)
- Test: `Sources/AppBundleTests/command/WorkspaceTilingCommandTest.swift`, `FormatTest.swift`/`ListWorkspacesTest.swift`

**Interfaces — Consumes:** Task 1 names. **Produces:** CLI `workspace-tiling`, var `%{workspace-tiling}`.

- [ ] Step 1: tests — `off` floats; `toggle` twice restores tiling; `--workspace` targets non-focused; `on --fail-if-noop` on tiling workspace exits 1; `layout tiling` in tiling-off workspace fails; `list-workspaces --format '%{workspace}|%{workspace-tiling}'` prints `true`/`false`.
- [ ] Step 2: run → fail. Step 3: implement (command sets override then `normalizeWorkspaceTilingMode`). Step 4: `./swift-test.sh` pass (includes generated-file and docs consistency tests). Step 5: commit `feat: workspace-tiling command and format variable`.

### Task 3: Build and install the local AeroSpace

- [ ] `./build-release.sh` (or debug build) with ≤3 jobs; check memory first. Do not replace the user's running AeroSpace without telling them; leave install instructions in the report.

### Task 4: OpenBoringBar reads the mode

**Files:**
- Modify: `Core/Domain/Models/AeroSpaceWorkspace.swift` (`let isTilingEnabled: Bool?`), `Core/Domain/Models/WorkspaceGroup.swift` (same)
- Modify: `Core/Infrastructure/Application/AeroSpaceOutputParser.swift` (`workspaceListFormat` adds `|%{workspace-tiling}`; `legacyWorkspaceListFormat` = old; parser accepts 4 or 5 parts; `static func isUnknownVariableError(_ stderr: String) -> Bool`)
- Modify: `Core/Infrastructure/Application/AeroSpaceClient.swift` (run returns stdout and stderr; fallback flag; `moveWindowAndTile(_:toWorkspace:targetTilingEnabled:)` skips `layout tiling` when known)
- Modify: `Core/Bar/WorkspaceGroupBuilder.swift`, `Core/Bar/AeroSpaceWorkspaceManager.swift`, `Core/Bar/BarManager.swift` (pass mode)
- Test: `OpenBoringBarTests/AeroSpaceOutputParserTests.swift`, `AeroSpaceClientTests.swift`, `WorkspaceGroupBuilderTests.swift`

- [ ] Tests: 5-part line → `true/false`; 4-part → `nil`; `isUnknownVariableError("Unknown interpolation variable 'workspace-tiling'...")` true, timeout/empty false; group builder carries mode; tile-after-move decision `shouldTileAfterMove(targetTilingEnabled:)` → true only for `nil`.
- [ ] `./scripts/bootstrap.sh` pass. Commit.

### Task 5: OpenBoringBar marker, screenshots, docs

**Files:** `Core/DisplayBar/WorkspaceRowView.swift` (grid glyph `square.grid.2x2` 8 pt before name + 2 pt teal underline when `isTilingEnabled == true`; help text adds "tiling on/off"), `App/ScreenshotRenderer.swift` (scene: one tiling workspace), `README.md`, `AGENTS.md`.

- [ ] bootstrap, render screenshots, inspect PNG, commit.

### Task 6: Review

- [ ] Run code review on both branches; fix confirmed findings; re-run tests.
