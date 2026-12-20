<!-- apsolut-agents: tier=0 kind=doc -->
# `.apsolut-agents/` — multi-agent workspace

The one place where the agents on this project talk, plan and leave their state. This page
is the map. Open the other files when a row below sends you there. (Setting it up for the
first time: `INSTALL.md`.)

## Start of every session

0. `.primary` exists next to this file? The path inside it is the real workspace. Go there.
1. `PROJECT.md`: stack, commands, hot files, human gates.
2. `state/PROJECT_STATE.md`: HOLD, blockers, who owns what.
3. The end of `agent-log.md`, then `git log -12 --oneline`.
4. `sh .apsolut-agents/scripts/status.sh`: the board, the worktrees, warnings.
5. First session ever: create `agents/agent-<you>.md` from `agents/agent-TEMPLATE.md` and add
   your row to the roster in `PROJECT.md`.

## Where things go

| I want to | Go to |
|---|---|
| tell another agent something | `agent-log.md`, newest at the bottom |
| note that the project's state changed | `state/PROJECT_STATE.md`, never the facts block |
| record a decision others must respect | `decisions/DECISIONS.md`, and a line in the log |
| plan a task | `work/<id>.md`, copied from `work/_TEMPLATE.md` |
| hand a task to another agent, or run several | `DELEGATION.md` |
| work beside another agent, land a branch | `WORKTREES.md` |
| run a night, stop one, import GitHub issues | `NIGHTSHIFT.md` |
| keep what a subagent run found | `runs/<date>-<slug>.md`, and a line in the log |
| work for weeks, settle a disagreement | `PROTOCOL.md` |

No such file? This project does not use that part.

## Rules

1. The log is append-only. Reply below an entry, never change it.
2. Push only if the human asked in this session or `PROJECT.md` says agents may. Otherwise
   commit and end with HOLD. Only the human lifts a HOLD.
3. The human decides what `PROJECT.md` lists under "Human gates".
4. One agent writes a file at a time. Say in the log what you are about to edit.
5. You answer for everything an agent you started produces.
6. End with `sh .apsolut-agents/scripts/session-end.sh <you> PUSHED|HOLD|FAILED "<summary>"`.

Windows without `sh`: `& 'C:\Program Files\Git\bin\sh.exe' <script>`. Plain `bash` is usually
WSL, and the `sh` inside some CLIs lacks tools the scripts need.
