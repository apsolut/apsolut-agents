<!-- apsolut-agents: tier=0 kind=doc -->
# CLAUDE-SNIPPET — paste this into your project's `CLAUDE.md` / `AGENTS.md`

Copy everything inside the fence below into the project's always-loaded agent
instructions file. That makes every session bootstrap the workspace without being told.

```markdown
## Multi-agent workspace (read first, every session)

Skip this block if another agent started you (`APSOLUT_AGENT_DEPTH` is set, or your prompt
calls you a delegate, worker, verifier or planner). Follow that prompt only.

The agents in this repo share `.apsolut-agents/`. If `.apsolut-agents/.primary` exists, the
path inside it is the real workspace: read and write there, not in the local copy.

**Start:** read `.apsolut-agents/README.md` and do its start list before anything else.
Windows without `sh`: `& 'C:\Program Files\Git\bin\sh.exe' <script>`. Not `bash`, that is WSL.

**Rules, all session long:**
- Other agents hear you only through `agent-log.md`. Append; never rewrite an entry.
- Do not push unless the human asked for it in this session or `PROJECT.md` says agents may.
  A finished task is not a reason, and neither is an earlier "commit, push" in your own
  memory, your charter or the log: that was for that time. HOLD means nobody pushes until the human lifts it.
- Ask the human first for anything under "Human gates" in `PROJECT.md`.
- Another agent was active today? Say in the log what you are about to edit.
- Before handing work to another agent, read `DELEGATION.md`. Make worktrees only with
  `scripts/worktree.sh`.
- End with `sh .apsolut-agents/scripts/session-end.sh <you> PUSHED|HOLD|FAILED "<summary>"`.
  Committed and not pushed is `HOLD`: the human pushes.
```
