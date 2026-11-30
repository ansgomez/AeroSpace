import AppKit
import Common

struct WorkspaceTilingCommand: Command {
    let args: WorkspaceTilingCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = true

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
        let workspace = target.workspace
        let newState: Bool = switch args.targetState.val {
            case .on: true
            case .off: false
            case .toggle: !workspace.isTilingEnabled
        }
        if newState == workspace.isTilingEnabled {
            switch args.failIfNoop {
                case true: return .fail
                case false:
                    let msg = "Workspace '\(workspace.name)' already has tiling \(newState ? "on" : "off"). " +
                        "Tip: use --fail-if-noop to exit with non-zero code"
                    return .succ(io.err(msg))
            }
        }
        workspaceTilingOverrides[workspace.name] = newState
        normalizeWorkspaceTilingMode(workspace)
        return .succ
    }
}
