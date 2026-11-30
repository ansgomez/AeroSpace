# Per-workspace tiling toggle (AeroSpace + OpenBoringBar)

Date: 2026-11-30. Status: draft for approval.

## Intent

The user runs AeroSpace with OpenBoringBar. On most workspaces they do not want
tiling: windows should behave like plain macOS windows, keep the size and
position the user gives them, and not be spread across the screen. Tiling is
wanted only on a few chosen workspaces, and the user wants to switch it on and
off for the workspace they are on with one key (e.g. `cmd-shift-1`).
OpenBoringBar must show, for every workspace group, whether tiling is on.

## How a tiling-off workspace behaves (confirmed by the user)

- Every window arriving as a normal window is **maximized**: its frame is set
  to the workspace's `visibleRectPaddedByOuterGaps` (above the bar's 52 pt
  outer gap). One window is seen at a time; the others are behind it, as with
  plain macOS windows. Not AeroSpace's accordion: windows are floating and
  the user controls them afterwards.
- After that AeroSpace never resizes or moves them. The user may shrink,
  drag, or arrange them freely.
- Switching between them: bar pills, cmd-tab, AeroSpace focus commands.
- Moving windows:
  - any window → tiling workspace: it is tiled (except dialogs and windows the
    user floated with `layout floating`).
  - window from a tiling-off workspace → another tiling-off workspace: keeps
    its size (and its relative position, as floating windows do today).
  - tiled window → tiling-off workspace: maximized there.

## Goals

1. A per-workspace tiling mode in AeroSpace, on or off, changeable at run time.
2. One command to toggle it, bindable to a key; acts on the focused workspace.
3. A config key listing the workspaces that start with tiling on.
4. With tiling off, AeroSpace never resizes or moves a window of that workspace
   to fill the screen, including windows that open later or are moved in.
5. A format variable so clients (the bar) can read the mode.
6. OpenBoringBar marks tiling workspaces visually.

## Non-goals

- Changing how tiling itself works (tiles, accordion, normalization).
- Persisting run-time toggles across an AeroSpace restart (restart returns to
  the config list).
- The startup window shuffle; that is a separate project after this one.
- Upstreaming to nikitabobko/AeroSpace (possible later, not a constraint).

## Anti-goals

- New windows on a tiling-off workspace briefly tiling and then jumping.
- Toggling moving windows the user did not ask to move (floating windows on a
  tiling workspace that the user floated on purpose stay floating).
- Breaking the bar against a stock AeroSpace that lacks the new variable.

## Constraints

- AeroSpace clone at `~/git/tools/AeroSpace` (`main`, v0.21.3-Beta+106). The
  user currently runs Homebrew 0.21.3; trying this means installing the local
  build (`build-release.sh` / `install-from-sources.sh`) in its place.
- OpenBoringBar rules in its `AGENTS.md`: only `AeroSpaceClient` runs the CLI,
  parsing in `AeroSpaceOutputParser` (unit-tested), models in
  `Core/Domain/Models`, `./scripts/bootstrap.sh` after every change, README +
  AGENTS.md updated, screenshots re-rendered after visual changes, privacy
  rules (no real names/paths).
- User's `~/.config/aerospace/limit-two-windows` counts only tiled windows;
  floating windows are ignored by it, which is the wanted behavior.

## Approaches considered

- **A. Native mode in AeroSpace (chosen by the user).** Workspace flag, new
  command, config key, format variable; new windows are placed by the mode
  at registration. No tile-then-jump, state lives in one place.
- **B. Scripts only.** Loop `layout floating --window-id` over windows, keep
  the mode in a file, float new windows from `on-window-detected`. Runs on
  stock AeroSpace but new windows tile first and jump, and the file drifts
  from AeroSpace's real state. Rejected: contradicts goal 4.

## Design — AeroSpace

### State

- A global MainActor map `workspaceTilingOverrides: [String: Bool]` (name →
  mode set at run time), plus `Workspace.isTilingEnabled` computed as
  `override[name] ?? config default`. A map, not a stored property, because
  AeroSpace garbage-collects empty non-persistent workspaces
  (`tree/Workspace.swift:61-72`) and a toggle must survive that. (The user's
  config lists 0-9 as persistent, so in practice this only matters for other
  names.) Config default: `config.tilingWorkspaces == nil ||
  config.tilingWorkspaces!.contains(name)`.
- Per-window flag `Window.isFloatingByWorkspaceMode: Bool` (default false):
  true when the window is floating only because its workspace had tiling off.
  A window the user floats explicitly (`layout floating`) or a dialog has it
  false.

### Config

- New root key `tiling-workspaces = ['1', '5']` (list of workspace names,
  default: unset).
- **Unset means every workspace tiles** (exactly today's behavior), so the
  default config and all existing tests are unaffected. Set (even to `[]`)
  means only the listed workspaces tile.
- `reload-config` does **not** reset run-time toggles of existing workspaces
  (the user's service-mode `esc` runs `reload-config`). Workspaces created
  after the reload use the new list. Workspaces without an override follow
  the new list after reload (they never had a run-time value); applying the
  change re-binds their windows as the command would. (Call made by the
  designer.)

### Command

`workspace-tiling [--workspace <name>] (on|off|toggle)`

- Target: `--workspace` or the focused workspace.
- `off`: every window in the workspace's tiling tree is re-bound as floating
  in the same workspace and **maximized** (frame = the workspace's
  `visibleRectPaddedByOuterGaps`; `lastFloatingSize` set to that size),
  flag `isFloatingByWorkspaceMode = true`.
  The tiling tree becomes empty. `isTilingEnabled = false`.
- For a workspace that is not visible, its windows sit hidden in a corner:
  record the maximize as pending (e.g. a per-window `needsMaximize` flag) and
  apply it when the workspace is laid out next, instead of fighting the
  corner-hiding path.
- `on`: `isTilingEnabled = true`; every floating window with
  `isFloatingByWorkspaceMode == true` is tiled again (same path as
  `layout tiling`), flag cleared. All of them tile, even past the user's
  two-window limit script (that script only acts on newly detected windows;
  the user asked for tiling here). (Designer's call.) Floating windows without the flag
  (user-floated, dialogs) stay floating.
- Toggling a workspace that is not visible only changes the model; windows are
  laid out when it is shown.
- Exit code: success; `--fail-if-noop` optional, consistent with other
  commands (builder's call).
- Wire through the usual places: `Common/cmdArgs` args struct + parser,
  `cmdManifest`, the command impl, generated help/docs
  (`generate.sh`), shell completion grammar, docs page
  `docs/aerospace-workspace-tiling.adoc`.

### Window placement

- New window detection (`unbindAndGetBindingDataForNewWindow`, `.window`
  case): if the target workspace has tiling off, bind to its floating
  container, set the flag, and maximize it on the target workspace's
  monitor. The target workspace stays as today (focused workspace; at startup
  the visible workspace under the window). Dialogs and popups are untouched.
  This applies at startup too.
- One shared rule, applied by a single helper (e.g.
  `bindRespectingWorkspaceTilingMode(window, workspace, ...)`) at **every
  path that re-binds a window into a different workspace**, each with a test:
  `moveWindowToWorkspace` (covers `move-node-to-workspace`,
  `move-node-to-monitor`, bar drag), mouse drag between monitors
  (`mouse/moveWithMouse.swift:45-51, 59-78`), restore from minimized /
  native fullscreen / hidden app (`normalizeLayoutReason.swift:68-81`),
  popup becoming a window (`normalizeLayoutReason.swift:15`), and the
  closed-windows cache restore (`tree/frozen/closedWindowsCache.swift:66-74`;
  if the cached parent is a tiling container in a tiling-off workspace,
  float instead). The rule:
  - tiled window → workspace with tiling off: becomes floating with the
    flag and is maximized there.
  - floating window (flagged or not) → workspace with tiling off: stays
    floating, keeps its size; position handled by existing logic
    (`layoutFloatingWindow` moves it proportionally onto the target monitor).
  - restore from minimized / fullscreen / hidden into a tiling-off workspace:
    if its previous parent was tiling, maximize; if it was floating, keep its
    size.
  - flagged floating window → workspace with tiling on: tiled, flag cleared.
  - unflagged floating window: stays floating (today's behavior).
- `layout tiling` on a window in a tiling-off workspace fails with a message
  pointing to `workspace-tiling on` (planning-time change: the mode is
  enforced by one normalization pass, so a single tiled window there would be
  floated again at once). `layout floating` clears the flag (it is now
  user-floated).
- Windows that are already on screen when AeroSpace starts keep their frames
  (they are floated with the flag but not maximized), so a restart does not
  resize everything; only windows arriving later are maximized.
  (Planning-time call, in line with the startup-shuffle complaint.)

### Implementation note (planning-time)

All placement rules above are enforced by one pass,
`normalizeWorkspaceTilingModes()`, run in `refreshModel_nonCancellable` and at
the start of `layoutWorkspaces`. Every session goes through both before
anything is drawn, so every re-bind path (commands, mouse, restore, cache,
popups, new windows) is covered without touching each call site, and nothing
is tiled on screen first.

### Format variable

- `%{workspace-tiling}` for `list-workspaces` (and window/workspace contexts
  where workspace vars expand): Bool, `true`/`false`. Also in `--json`.
  Add to `WorkspaceFormatVar`, `format.swift`, docs for `list-workspaces`.

### Tests (AppBundleTests)

- config parsing: key set / unset / invalid type.
- command: off floats all tiled windows and sets flags; on re-tiles only
  flagged ones; toggle; `--workspace`.
- new window in tiling-off workspace binds floating.
- move between modes (both directions, flagged vs unflagged).
- format variable output.

## Design — OpenBoringBar

### Data

- `AeroSpaceWorkspace` gains `isTilingEnabled: Bool?` (nil = unknown/old
  AeroSpace).
- `AeroSpaceOutputParser.workspaceListFormat` adds `%{workspace-tiling}`.
- Compatibility: stock AeroSpace fails on an unknown variable. The client
  tries the new format first; only when the call fails **and stderr contains
  "Unknown interpolation variable"** (`AppBundle/command/format.swift`) does it
  switch to the old format, remembered until AeroSpace's version changes
  (`aerospace --version`) or the bar relaunches. Other failures (timeout,
  AeroSpace not running yet at login) keep the normal empty-read handling, so
  a slow start cannot lock the bar into "old AeroSpace". This means
  `AeroSpaceClient.run` must capture stderr. Parsed value `nil` in the
  fallback. Unit-test the parser and the fallback decision for both shapes.
- `WorkspaceGroup` gains `isTilingEnabled: Bool?`, filled by
  `WorkspaceGroupBuilder`.

### Freshness

The bar re-reads every 2 s and after AX/app events. A toggle by key changes no
window focus, so the marker could lag up to 2 s. Acceptable for a first
version; builder may shorten by refreshing on the AeroSpace `subscribe`
socket if cheap. (Default: accept the lag.)

### Visual (designer's call, approved direction)

On tiling workspaces only: a small grid glyph (SF Symbol
`square.grid.2x2`, ~9 pt) before the workspace number, and a 2 pt accent
underline under the group. Tiling-off workspaces look as today. Unknown (`nil`)
draws nothing. Must read well in light and dark, in Normal/Compact/Stacked,
and in the expanded (pills) group.

```
[⊞1 ▣▣]  [2 ▢ ▢]  [⊞5 ▣]  [6]
 ‾‾‾‾‾              ‾‾‾‾
```

Re-render `docs/screenshots` with at least one tiling and one non-tiling
group in the made-up scene.

### Drag to move

`AeroSpaceClient.moveWindowAndTile` runs `layout tiling` after the move.
With the new AeroSpace, the move itself already applies the target mode, so
the extra `layout tiling` is skipped whenever the mode is known (new
AeroSpace), so windows the user floated on purpose stay floating; keep it only
when the mode is unknown (old AeroSpace). Small behavior change: dragging a
user-floated window onto a tiling workspace no longer tiles it. Note it in the
README. (Designer's call.)

### Bottom guard

Not needed: maximizing uses the outer gaps, so arriving windows stop above
the bar. If the user later drags a window over the bar, that is their choice.
The guard stays off with AeroSpace, as today.

## Left to the builder

- Exact Swift names, file placement following each repo's conventions.
- `--fail-if-noop` support.
- Whether `list-workspaces --format` also accepts `%{workspace-tiling}` in
  window context.
