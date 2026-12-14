# muster (retired 2026-12-14)

muster was a local agent coordination bus: a daemon on an owner-only unix
socket with MCP tools, so Claude Code and Codex sessions in tmux panes could
message each other. It was used from 2026-09-16 to 2026-12-14, mainly in
bellhop (MAIN = Claude, ASTRA-A and ASTRA-B = Codex).

**Why it was retired:** its push channel and Stop-hook nag need a tmux pane,
so they never reach a Claude desktop-app session. Claude now tasks Codex
directly through the `codex` skill (`claude/skills/codex/`, the `codex-task`
helper): headless `codex exec` runs on named threads (`<project>-astra`,
`<project>-sol`), logged to a file the user tails, with the run's final
message as the report.

Nothing here is deployed. These are copies of what was removed, kept so it
can be restored.

## What is where

| Thing | Location |
| --- | --- |
| Source (Cody's fork, branch `main`) | `~/Repos/github.com/codybuell/muster`, remote `codybuell/muster`. **2 local commits were never pushed** (`fork-unpushed-commits.txt`); patches in `~/Archive/muster/fork-unpushed-patches/`. |
| Last built binary | `~/Archive/muster/muster-fork-binary` (was `~/.local/bin/muster`). The upstream v0.20.0 binary was deleted; rebuild from upstream if needed. |
| Journal (all threads, both buses) | `~/Archive/muster/muster-journal-2026-12-14.tar.gz`, holding `~/.local/share/muster` and the retired `~/.local/share/muster-bellhop`. **Private**: agent messages may contain guest or customer details; never commit it. |
| Claude MCP servers (`~/.claude.json`, user scope) | `claude-user-mcp-servers.json` |
| Claude hooks and permission (`claude/settings.json`) | `claude-settings-fragment.json` |
| Codex MCP server (`codex/config.toml`) | `codex-config-fragment.toml` |
| Codex hooks (`~/.codex/hooks.json`, untracked) | `codex-hooks.json` |
| zsh wrappers (`dotfiles/zsh/modules/08-functions.zsh`) | `zsh-functions.zsh` |
| bellhop `.envrc` (`MUSTER_AUTO_NUDGE`) | `bellhop-envrc-fragment.sh` |
| bellhop release-gate broadcast hold | `bellhop-release-gate-fragment.sh` (the gate asked bus agents to pause tests while it ran) |
| bellhop setup doc as of retirement | `bellhop-agent-cluster.md` |

## Restoring

1. Build: in the fork, `GOTOOLCHAIN=auto go build -o ~/.local/bin/muster ./cmd/muster`
   (or copy the archived binary back).
2. Journal: `tar xzf ~/Archive/muster/muster-journal-2026-12-14.tar.gz -C ~/.local/share`.
3. Claude: `claude mcp add -s user muster -- muster mcp` and
   `claude mcp add -s user muster-channel -- muster channel`; merge the hooks
   and `mcp__muster` allow from `claude-settings-fragment.json` into
   `claude/settings.json`; restore the `claude()` wrapper's
   `--dangerously-load-development-channels server:muster-channel` flag.
4. Codex: re-add the `[mcp_servers.muster]` block, copy `codex-hooks.json` to
   `~/.codex/hooks.json`, and trust the hooks on the next Codex launch.
5. bellhop: restore the `.envrc` lines and the release-gate hold, and read
   `bellhop-agent-cluster.md` for the per-pane launch and daemon restart
   procedure (never set `MUSTER_HOME`, `MUSTER_BACKEND` or `MUSTER_REMOTE_URL`).
