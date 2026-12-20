<!-- apsolut-agents: tier=0 kind=doc -->
# CLAUDE-SNIPPET — paste this into your project's `CLAUDE.md` / `AGENTS.md`

Copy everything inside the fence below into the project's always-loaded agent
instructions file. That makes every session bootstrap the workspace without being told.

```markdown
## Multi-agent workspace (read first, every session)

Skip this whole block if another agent started you: `APSOLUT_AGENT_DEPTH` is set, or your
prompt calls you a delegate, worker, verifier or planner. Follow that prompt only.

This repo uses a shared multi-agent workspace in `.apsolut-agents/`.
If `.apsolut-agents/.primary` exists, the path inside it is the REAL workspace —
use it for every coordination read and write; the local copy is a snapshot.

Before doing anything, in order:
1. Read `.apsolut-agents/README.md` and `.apsolut-agents/PROJECT.md`.
2. Read `.apsolut-agents/state/PROJECT_STATE.md` and the tail of `.apsolut-agents/agent-log.md`.
3. Run `git log -12 --oneline`.
4. If `.apsolut-agents/scripts/status.sh` exists, run `sh .apsolut-agents/scripts/status.sh`.
5. First session ever: create `.apsolut-agents/agents/agent-<you>.md` from the template
   and add your roster row in `.apsolut-agents/PROJECT.md` before your first task.

On Windows, if `sh` is not found, use the one from Git for Windows for every `sh` command:
`& 'C:\Program Files\Git\bin\sh.exe' <script>`. Never plain `bash`: that is usually WSL.

You may drive other agents: if `.apsolut-agents/scripts/delegate.sh` exists you can hand a
task card to any other roster agent's CLI (`delegate.sh run <agent> <id>`), track
it (`status`, `tail`), send correction rounds (`run … --note "…"`), or `stop` it — you stay
accountable for its output. Read `.apsolut-agents/DELEGATION.md` before the first dispatch:
it says how your CLI waits for a helper, and when you may land its branch.

Rules: talk only in `agent-log.md` (append-only, never rewrite others' entries).
Respect HOLD — only the human lifts it. Committed ≠ done (not done until pushed or
the log says HOLD). If another agent was active today, say in the log what you're
editing (Tier 2: `INTENT:` line). Human-gate the one-way doors listed in `PROJECT.md`.
Never make a git worktree yourself (`git worktree add`, or your CLI's worktree option):
use `sh .apsolut-agents/scripts/worktree.sh spawn <you> <task-id>`, which knows the folder.
Subagent fan-outs: file the surviving output in `.apsolut-agents/runs/` + one log entry.

End every session with a heading `### <you> — <date> — PUSHED|HOLD|FAILED` in
`agent-log.md`, then run `sh .apsolut-agents/scripts/session-end.sh <you> <TOKEN>`.
Do not push unless allowed.
```
