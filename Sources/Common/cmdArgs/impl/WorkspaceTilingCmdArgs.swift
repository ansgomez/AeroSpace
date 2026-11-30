public struct WorkspaceTilingCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    fileprivate init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .workspaceTiling,
        help: workspace_tiling_help_generated,
        flags: [
            "--workspace": workspaceSubArgParser(),
            "--fail-if-noop": trueBoolFlag(\.failIfNoop),
        ],
        posArgs: [newMandatoryPosArgParser(\.targetState, parseState, placeholder: WorkspaceTilingCmdArgs.State.unionLiteral)],
    )
    public var targetState: Lateinit<State> = .uninitialized
    public var failIfNoop: Bool = false

    public enum State: String, CaseIterable, Sendable {
        case on, off, toggle
    }
}

func parseWorkspaceTilingCmdArgs(_ args: StrArrSlice) -> ParsedCmd<WorkspaceTilingCmdArgs> {
    parseSpecificCmdArgs(WorkspaceTilingCmdArgs(rawArgs: args), args)
        .filterNot("--fail-if-noop is incompatible with 'toggle' argument") { $0.targetState.val == .toggle && $0.failIfNoop }
}

private func parseState(i: PosArgParserInput) -> ParsedCliArgs<WorkspaceTilingCmdArgs.State> {
    .init(parseEnum(i.arg, WorkspaceTilingCmdArgs.State.self), advanceBy: 1)
}
