# muster agent bus (github.com/schuettc/muster). This repo's agents use the
# machine-wide default bus (~/.local/share/muster). A private MUSTER_HOME
# per repo was tried and retired 2026-09-22: Codex spawns its MCP server
# with a scrubbed environment, so its sessions landed on the default bus
# regardless, and the two halves of the team could not see each other.
# Never set the opt-in remote vars (MUSTER_BACKEND/MUSTER_REMOTE_URL) — the
# bus must stay local.
# Wake Claude panes by typing into them too (the fork's auto-nudge), because
# Claude Code drops muster-channel pushes unless the session is launched with
# channel flags that this build still refuses for a local MCP server.
# Not `claude`: Claude Code has a real push channel (`muster channel`) plus
# the Stop hook, so the typed fallback only lands in whatever is in the pane,
# including a half-typed prompt (Cody, 2026-09-23). Codex has no channel.
export MUSTER_AUTO_NUDGE="codex,cursor,pi"
