# Agent terminal identity and automatic Muster delivery.
# A shared Codex app-server inherits the first terminal's identity. Keep
# interactive agents independent so their MCP tools belong to their own pane.
codex() {
    case "${1-}" in
        exec|review|mcp|mcp-server|app-server|app|login|logout|completion|sandbox|debug|apply|cloud|features)
            command codex "$@" ;;
        *) command codex --no-daemon "$@" ;;
    esac
}

# Merely configuring the channel MCP server does not enable its pushes.
# Keep management commands unchanged; opt agent sessions into the local bus.
claude() {
    case "${1-}" in
        mcp|auth|install|update|upgrade|doctor|plugin|plugins|setup-token)
            env -u ANTHROPIC_API_KEY -u CLAUDE_CODE_OAUTH_TOKEN command claude "$@" ;;
        *) env -u ANTHROPIC_API_KEY -u CLAUDE_CODE_OAUTH_TOKEN command claude \
            --dangerously-load-development-channels server:muster-channel "$@" ;;
    esac
}
