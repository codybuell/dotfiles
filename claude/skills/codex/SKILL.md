---
name: codex
description: Task a Codex peer agent (OpenAI Codex CLI) on this machine with work, headless, and get its report back — /codex <task>. Use when the user or the project's CLAUDE.md says to hand work to Codex, to a `<project>-astra` or `<project>-sol` agent, or to "the ASTRAs", or asks for a second opinion from Codex.
---

# Tasking Codex peers

Codex peers are persistent, named Codex CLI threads that Claude tasks
headless and the user can watch. Claude coordinates: it writes the brief,
starts the run in the background, reviews what comes back and merges it.
There is no message bus; the run's final message is the report.

The helper is `codex-task`, next to this file
(`~/.claude/skills/codex/codex-task`; run it by that path).

## Names and models

- Threads are named **`<project>-astra`** and **`<project>-sol`**, lowercase,
  where `<project>` is the repository directory name (`bellhop-astra`).
  The project's CLAUDE.md may list them; if a name has no thread yet,
  `codex-task run` creates it on first use.
- **Astra** gets complex work: money paths, migrations, cross-package
  changes, anything needing deep reasoning. **Sol** gets contained work:
  small fixes, tests, lookups, doc and config edits. Route by fit.
- Always use the **latest** model of each family. Check the slugs with
  `jq -r '.. | objects | select(has("slug")) | .slug' ~/.codex/models_cache.json`
  and pick the highest `gpt-*-astra` and `gpt-*-sol`.

## Running a task

1. **Write the brief to a file** in the scratchpad. It must stand alone:
   - who it is and that its final message is its report to you;
   - the task, the files or area, and what done looks like;
   - where to work. For any write, create a worktree and branch first
     yourself (`git worktree add ../<repo>-<name> -b <name>/<topic>`),
     set it up the way the project's CLAUDE.md says a worktree must be
     (decrypting env files, claiming a dev slot, `direnv allow`; the run
     loads the worktree's `.envrc`), and pass it as `<dir>`. The brief says
     commit on that branch, no merge, no push, no tracker edits unless
     asked. Reuse one worktree per thread; remove it (and release any
     slot) once its work has landed;
   - the project's standing rules the peer must not break (no production,
     no live third-party calls, no paid model calls, commit style);
   - the report format: branch and sha, files, tests and results, anything
     blocked.
2. **Start it in the background** (Bash `run_in_background: true`):
   `~/.claude/skills/codex/codex-task run <name> <model> <brief> [dir]`
   from the repository. Never run two tasks on one thread at once.
3. **Give the user a tab to watch.** In the Claude desktop app, open a
   Terminal panel tab titled with the thread name running
   `tail -F ~/.local/state/codex-tasks/<name>.log` and link it. Elsewhere,
   tell the user that command. `codex-task open <name>` lets the user talk
   to the thread interactively, but only while no task is running on it.
4. **Wait for the completion notification.** Do not poll or sleep. The
   command's output is the report (`codex-task report <name>` gives its
   path; the full transcript is the log).
5. **Review before trusting it.** Read the diff on its branch, check the
   tests it claims, then merge or cherry-pick per the project's rules and
   remove the worktree once it has landed. Report to the user in your own
   words: what changed, where, and anything it flagged.

## Sandbox

Runs use `workspace-write` with write access added for `<dir>`, the
repository's git metadata and the Go build cache. Codex's `auto_review`
approves other escalations (local databases, ports). If a report says
something stayed blocked, tell the user the exact message; never pass
`--dangerously-bypass-approvals-and-sandbox` unless the user asks.

## Other commands

`codex-task status` (what is running and for how long, each thread's last
exit; answer "is anything running?" with it), `codex-task list` (name,
thread id, dir), `codex-task log <name>`,
`codex-task forget <name>` (drops the name, keeps the Codex thread).
