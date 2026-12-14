# Agent cluster: running Claude and Codex together on this repo

How the parallel agents that work this checkout are set up, how they talk,
and how to bring the whole thing back after a reboot. Written 2026-09-16
after a day of setting it up; the automation decision at the end is open.

## Who does what

- **MAIN** — Claude Code, owns **frontend** work (`web/`, `portal/`,
  `marketing/`) and coordinates.
- **ASTRA-A / ASTRA-B** — Codex CLI (`gpt-6-astra`), own **backend** work
  (Go, migrations, swagger, docs). Codex's frontend output ignores the site's
  patterns, so it does not touch `web/` for a feature Claude is on.
- Everyone edits the **same working tree** and commits as the same git user.
  Shared-checkout rules in `CLAUDE.md` apply: stage only your own paths,
  check `git status --short` before committing, and use `git commit --only
  -- <paths>` when a peer has files staged, or theirs ride along.
- **Both tools read the same instructions.** `AGENTS.md` is a symlink to
  `CLAUDE.md`: Codex loads only `AGENTS.md`, and until 2026-10-29 the ASTRAs
  never saw `CLAUDE.md` at all. Codex stops reading a project file at
  32 KB, so keep `CLAUDE.md` under that, and restart the ASTRAs after
  changing it, since instructions load at session start.

## The bus: muster

Agents message each other over [muster](https://muster.tools), a local-only
coordination bus (daemon on an owner-only unix socket, MCP tools for the
agents, SQLite journal). We run **Cody's fork**, `codybuell/muster` branch
`pane-identity`, installed at `~/.local/bin/muster`. The fork exists because
upstream keys an agent's identity on the tmux *session* and we run one
agent per *pane*; it also auto-nudges harnesses that have no push channel.
Upstream's binary is kept at `~/.local/bin/muster.v0.20.0-upstream`.

The agents use the **machine-wide default bus** (`~/.local/share/muster`),
shared with any other repo's agents; muster's `project` field is only a
soft scope and an exact alias reaches any agent. `.envrc` sets one thing:

| Variable | Why |
| --- | --- |
| `MUSTER_AUTO_NUDGE=codex,cursor,pi` | The daemon types "check your muster inbox" into a recipient's pane the moment mail lands (throttled to one nudge per five minutes unless the pane drains in between). **Not `claude`.** Claude Code's channel push works on the current build (`muster channel` runs beside `muster mcp`; `muster_channel_status` shows the pane and last push), and its Stop hook refuses to end a turn with unread mail. The typed fallback was on the list until 2026-09-23 and it types into whatever is in the pane — twice it swallowed a prompt Cody was mid-way through. Codex has no channel and keeps it. |

A private per-repo bus (`MUSTER_HOME=~/.local/share/muster-bellhop`) was
tried from 2026-09-16 and retired on 2026-09-22: Codex spawns its MCP
server with a scrubbed environment, so its sessions registered on the
default bus regardless, and the Claude half of the team spent an
afternoon messaging a bus the Codex half never read. The old journal is
still at `~/.local/share/muster-bellhop` if history from that week is
needed. Never set `MUSTER_HOME` for this repo again unless every harness
is verified to honour it; and never set `MUSTER_BACKEND`,
`MUSTER_REMOTE_URL`, or run `muster update` — those are the only network
paths in the tool and the bus must stay local.

Useful commands (from a direnv-loaded shell in this repo):

```sh
muster agents                 # roster: alias, model, live?
muster inbox <alias>          # what an agent has waiting
muster thread <id>            # read a thread
muster send <alias> "..." --from operator --subject "..." --intent reply-requested
muster events --limit 20      # the journal: sends, notifies, nudges, reads
muster nudge <alias>          # poke a pane by hand
```

Sends with `--intent fyi` never wake anyone; use `reply-requested` or
`action-requested` when you need the agent to act.

## Starting an agent

Every pane needs three things, in this order:

1. **A direnv-loaded shell in this repo**, so the two variables above are set.
   `cd` here first; `direnv allow` once after `.envrc` changes.
2. **`MUSTER_ALIAS` exported before launch.** The alias is the agent's
   identity on the bus. It is registered by a hook at start (Claude) or on
   the **first turn** (Codex), and without the export it falls back to the
   tmux session name, so every pane in `bellhop` collides as `bellhop`.
   `/rename` does not help: in muster a rename becomes the *label*, which is
   a tmux session-level property shared by all panes.
3. **The daemon** starts itself from the first hook and inherits that
   shell's environment. Nothing to run.

```sh
cd ~/Repos/github.com/companyrobot/bellhop
MUSTER_ALIAS=ASTRA-A codex                       # backend agent, new session
MUSTER_ALIAS=ASTRA-B codex resume <session-id>   # or resume one
MUSTER_ALIAS=MAIN claude --resume <session-id>   # the frontend/coordinator
```

Aliases land on the bus as `<device>-<name>`, e.g. `m3-macbook-pro-MAIN`.
Type anything into a fresh Codex pane so it registers (its hook runs on the
first turn), and again after re-splitting panes: a Codex pane re-stamps its
pane id only on a turn, and until then a nudge goes to the dead pane
(`muster events` shows `auto: error: send-keys failed`).

Codex hooks live in `~/.codex/hooks.json`: `SessionStart`, `Stop`, and (since
2026-09-23) `SessionEnd`, so a Codex exit tombstones its row the way Claude's
does. Codex asks you to review and trust changed hooks on its next launch —
choose "Trust all and continue" or the hooks stay off. `muster agents` hides
tombstones (`--all` shows them); `muster gc` sweeps rows whose pane closed.
Labels (`muster label <name>`) and project are pane- and session-scoped in our
fork (`~/Repos/github.com/codybuell/muster`, branch `main`; the README's
"This fork" section lists every divergence from upstream): one tmux session
per project, one agent per pane, project = session name.

Naming without setup (fork): the name you give the conversation inside the
agent becomes its alias and label. Claude Code: `/rename ASTRA-A`. Codex:
`/rename ASTRA-A`. The SessionStart hook reads it (Claude's transcript
custom-title, Codex's `threads.name` in `~/.codex/state_N.sqlite`) and the
Stop hook re-reads it every turn, moving the alias via `become` when it
changed. `MUSTER_ALIAS=<name>` in the launching shell still overrides, and
`muster label` still works, but neither is needed. Bare `claude` / `codex
resume <id>` in a pane of the `bellhop` session is the whole launch.

Claude session ids for `--resume` are the newest `*.jsonl` under
`~/.claude/projects/-Users-pbuell-Repos-github-com-companyrobot-bellhop/`;
resuming by name is ambiguous once several sessions carry the same title.

## Worktrees and the Go build cache

Agents verify slices in their own worktrees (often under `/private/tmp`).
Go keys compile results partly by directory, so every new worktree path
recompiled the whole module into fresh cache entries, and private
`GOCACHE` copies doubled it again: the cache reached 64 GB and filled the
disk twice in a week (2026-10-31, 2026-11-01). In any worktree other than
the primary checkout:

- Export `GOFLAGS=-trimpath` before Go builds, tests and commit hooks so
  worktrees share compiled cache entries. The release gate exports it too.
  `internal/testenv` discovers the repository from the test working
  directory's nearest `go.mod`, verifying the Bellhop module before loading
  templates. Run tests inside the repository. Full maintained unit and
  integration checks pass with trimmed paths; development logs use source
  filenames only for display, not file access.
- Use the default `GOCACHE` (`go env GOCACHE`); don't point it at a
  private directory.
- Remove a worktree with `git worktree remove` once its work has landed.

`make clean-caches` clears the cache once it passes 20 GB; the release gate runs
it after its hold.

## When something is off

- **An agent doesn't react to mail.** `muster events --limit 10`: a `notify … lit`
  row means the bus delivered; a `nudge … auto: submitted` row means its
  pane was typed into. No nudge row usually means the daemon that owns the
  socket lacks `MUSTER_AUTO_NUDGE` (see next item). A nudge error means a
  stale pane id (type into the pane).
- **Restarting the daemon.** `pkill -f 'muster serve'` then start the new
  one *immediately* with the env inline — a hook can auto-spawn a daemon in
  the gap and win the socket without the new environment:

  ```sh
  pkill -f 'muster serve'; (MUSTER_AUTO_NUDGE=$MUSTER_AUTO_NUDGE nohup muster serve >"$HOME/.local/share/muster/serve.log" 2>&1 &)
  ```

  Verify with `ps eww -o command= -p <pid>` that the pid holding
  `~/.local/share/muster/sock` carries `MUSTER_AUTO_NUDGE` and no
  `MUSTER_HOME`. A second `muster serve` carrying
  `MUSTER_HOME=…/muster-bellhop` means a session launched before the
  bus was retired is still alive and its hooks are respawning the old
  daemon; relaunch that session from a fresh direnv shell.
- **Rebuilding the fork.** In `~/Repos/github.com/codybuell/muster`:
  `GOTOOLCHAIN=auto go build -o ~/.local/bin/muster ./cmd/muster` (this
  repo's `.envrc` pins Go 1.25 and muster needs 1.26), then restart the
  daemon. Tests: `env -u MUSTER_ALIAS -u MUSTER_HOME GOTOOLCHAIN=auto go test ./...`
  or the session's env leaks into them.
- **Killing a Claude session that says "detach".** `claude stop <id>`.

## Open decision: automating the restart

Today's restart is three panes, each launched by hand with its alias. The
candidate automation, not yet chosen (Cody, 2026-09-16):

- a trusted `.tmux` script at the repo root (the dotfiles `tmux` wrapper
  runs it) that builds the `bellhop` session with one pane per agent and
  launches each with its alias, resuming MAIN by id;
- and/or a `make agent NAME=… KIND=claude|codex` primitive that `.tmux`
  calls, plus `make agents-status` wrapping `muster agents`;
- with session ids for resuming kept in a small gitignored file so nobody
  remembers UUIDs.

Open questions before building it: whether the Codex panes should resume
their existing sessions or start fresh each day, and whether a `.tmux`
one-shot or per-agent make targets is the better daily driver.
