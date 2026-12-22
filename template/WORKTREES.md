<!-- apsolut-agents: tier=2 kind=doc -->
# WORKTREES — true concurrency (Tier 2)

_Only add this layer when 2–3 agents actually edit the **same day / same files**._
_A solo or sequential project does not need it — delete `WORKTREES.md`, `STATUS.md`,
`work/`, `scripts/worktree.sh` and rely on `agent-log.md` + `PROJECT_STATE`._

Think **air-traffic control, not group chat**: each concurrent agent gets its own
isolated checkout (a `git worktree`), while all coordination stays in ONE place.
No locks — isolation comes from git, not from advisory marker files.

---

## 1. The model

- The clone where `.apsolut-agents/` was installed is the **primary worktree**.
  All coordination files (log, state, work files, decisions) live **only there**.
- Each concurrent agent works in a **secondary worktree**: an isolated checkout on
  its own branch. It never sees another agent's uncommitted buffer, so the whole
  dirty-read problem locks tried to paper over simply doesn't exist.
- Work merges back through normal git merges (or PRs), from the primary worktree.

### The one rule: follow `.primary`

A secondary worktree contains a checked-out *copy* of `.apsolut-agents/` — but that
copy is a read-only snapshot of the docs, **not** your workspace. The spawn script
drops an untracked pointer file in it:

```
<worktree>/.apsolut-agents/.primary   → absolute path of the primary workspace
```

**If `.primary` exists, the path inside it IS your `.apsolut-agents/` for every read
and write** — log appends, state, work files, decisions, everything. The scripts
resolve it automatically. Consequence: agent branches carry **zero** coordination-file
changes, the log stays physically single, and merges never conflict on coordination.

## 2. The ownership atom: `work/<id>.md`

One task, one owner, one status. YAML frontmatter is the truth (the status script
reads it). Copy `work/_TEMPLATE.md`. State machine:

`waiting → writing → (need-feedback ⇄ writing) → review → done`
plus side states `hold | blocked | abandoned`.

| status | Owner does | Others do |
|---|---|---|
| `waiting` | Claimed, prep | Don't start the same id |
| `writing` | Coding in own worktree | Don't "help" unasked |
| `need-feedback` | Lists questions in the work file + pings log | Answer → owner returns to `writing` |
| `review` | Lists files + what to check | Review the **branch**, comment in log |
| `done` | Sets `commit:` in the work file | Leave alone |
| `hold` / `blocked` / `abandoned` | Stop / note dep / free the id | Respect / unblock / may re-claim |

## 3. Spawn / work / merge / cleanup

**Spawn** (from the primary worktree):

```
sh .apsolut-agents/scripts/worktree.sh spawn <agent> <task-id>
```

which does: create `work/<task-id>.md` if absent (owner, `status: writing`, branch,
worktree filled) → `git worktree add <worktree_dir>/<repo>-wt-<agent>-<id> -b agent/<agent>/<id>`
→ write the `.primary` pointer → `SPAWN:` line in the log → print the bootstrap
prompt to paste into the new agent's session.

- **Branch naming:** `agent/<agent>/<task-id>` (e.g. `agent/grok/T-014`).
- **Worktree location:** `worktree_dir` in `HEARTBEAT.md`, `../_worktrees` in a new
  install. Several projects can share it: each name starts with its repo. A folder inside
  the project is refused, so there are no gitignore games and no recursion. Without the
  key they go directly next to the project. `worktree.sh where` prints the folder.
- **Private files (`.env`)** are not in a worktree. `worktree_include` in `HEARTBEAT.md`,
  off by default, names a list of the ones to copy in at spawn. Only files git ignores are
  copied. Every helper can read them, so use test keys.
- **Only `worktree.sh` makes worktrees.** `git worktree add`, or a CLI's own worktree
  feature (Claude Code puts those in `.claude/worktrees/`), makes one with no card and no
  push block. `doctor.sh` lists them and removes nothing.

**While working** (secondary agent): code + commit on your branch; talk in the
**primary** log (via `.primary`); update your own `work/<id>.md` status there too.

**Merge:** when the card is in `review`, the human runs `worktree.sh done <id> --merge`,
or the main agent does while the human is there, after reading the diff. A helper or a
night worker is refused: whoever wrote a branch does not land it.
That command does not merge onto the primary branch first. It detaches the **agent**
worktree (the one that already has `node_modules` / `.venv`) at the primary commit,
merges the agent branch there, and runs `green_cmd` in that directory. Only a passing
check fast-forwards the primary branch to that commit. A red check leaves the primary
branch where it was, puts the agent worktree back on its branch, and keeps the merge
commit at `refs/apsolut/merges/<id>`. A check that edits, stages, or commits is refused
the same way: that command has to leave the merge commit unchanged. A brand-new worktree
is the wrong place to run this check: it has no installs, so green fails for setup reasons.

If the project has a remote + PR flow, open a PR instead. Merge conflicts on hot
files → normal 3-round log negotiation → human.

**Spawn also seals push.** After `git worktree add`, spawn sets
`extensions.worktreeConfig` (shared; it only allows a per-worktree config file)
and then `git config --worktree remote.<name>.pushurl no_push://refused` for every
remote. A push from inside that sibling fails at the transport. The primary
checkout is untouched — a plain `git config remote.origin.pushurl` without
`--worktree` would have blocked it, so the script never does that.

**Morning review** (read-only, deletes nothing):

```
sh .apsolut-agents/scripts/worktree.sh review          # every sibling
sh .apsolut-agents/scripts/worktree.sh review <task-id>
```

One block per sibling: ahead/behind, whether the branch is already in `HEAD`,
dirty-file count, size, and the exact `done` command to run if you accept it.
`review <id>` also names committed-tree conflicts (`git merge-tree`). A clean
preview is not `green_cmd`. The preview may write an unreferenced tree object;
it changes no ref, no index, and no file. The all-sibling list does not run it.

**Loose ends** (read-only too):

```
sh .apsolut-agents/scripts/worktree.sh loose
```

Everything started and not finished, oldest first, each with the command that closes it:
files not committed, stashes, open worktrees, branches not merged, merged branches that
can go, commits not pushed, cards that wait for a person, saved attempts. `status.sh`
writes it into `STATUS.md` and `session-end.sh` prints it. It does not fetch, and a branch
that was squash-merged still reads as not merged: git cannot see that it landed.
Deleting is the human's step. `keep_branches:` in `HEARTBEAT.md` names branches it should
never offer.

**Cleanup** (`--jar`, `--reject`) is a human command. The runner and delegate never call it.

```
sh .apsolut-agents/scripts/worktree.sh done <task-id> [--merge]
sh .apsolut-agents/scripts/worktree.sh done <task-id> --jar
sh .apsolut-agents/scripts/worktree.sh done <task-id> --reject "<why>"
```

Plain `done` refuses a dirty tree and prints the paths. `--merge` runs the check
above, then removes the worktree and deletes the branch only if the primary branch
actually moved. Without `--merge` the branch stays.

`--jar` and `--reject` are how a dirty folder is removed without pretending the
dirt was committed. Both write `runs/evidence/<id>/` first (`status.txt`,
`diff.patch`, untracked files up to 1 MB each). `--reject "<why>"` also appends a
line to `runs/verdicts-YYYY-MM.md` and sets the card to `abandoned`. `--jar` is
the one `review` suggests when the branch is already contained in `HEAD` and only
uncommitted files are holding the folder. Neither merges, and neither deletes the
branch. Every `done` records a verdict line (`merged`, `removed`, `jar`, or
`rejected`) and the log line is `MERGED` only when a merge happened.

## 3b. What a worktree does not isolate

A new worktree is a checkout of tracked files. `node_modules`, virtualenvs, and
build directories do not come with it, so each agent installs before its own tests
mean anything. Two agents still share one machine: the same port, the same local
database. Git will not notice that collision. Give each dev server an explicit
port and make it exit if that port is taken; a fallback port can serve another
agent's tree. Writing a port down reserves nothing, because only the process
bound to the socket holds it.

Some files are touched by almost every task even when the plan never names them.
Put these on the hot-files list in `PROJECT.md` and declare `INTENT` before editing
them: the route table, `.env.example`, the migrations directory, and the dependency
manifest (`package.json`, `pyproject.toml`, `Cargo.toml`, or whatever this repo uses).

## 4. Coordination commits

Secondary agents' coordination writes land as working-tree changes in the **primary**
worktree. They are committed only from there, on the default branch — typically by
`session-end.sh --commit` of whoever ends last. Git's index lock serializes
concurrent commits; simultaneous appends to the log remain the same social-trust
deal as always (fine at 2–3 cooperative agents).

## 5. INTENT (lives here, Tier 2 only)

Before a large edit to a **hot file** (see `PROJECT.md`), drop one line in the log:
`INTENT: <agent> editing <path> for <why>`. Release it at session end. A dangling
INTENT is void once its session ends. With worktrees this is a courtesy heads-up to
reduce merge conflicts — not a lock; nothing enforces it but each other.

## 6. Feedback loop (faster than prose)

Need another agent? Set your work file `status: need-feedback`, `needs: [<agent>]`,
bullet the questions **in the work file**, and drop one line in `agent-log.md`. The
answerer replies in the log or under the work file's Notes; the owner sets status
back to `writing` or `done`. Don't spin up parallel chat threads.

## 7. `STATUS.md` is GENERATED

Run `sh .apsolut-agents/scripts/status.sh` — it renders `work/*.md` frontmatter +
`git worktree list` + git facts into `STATUS.md` and refreshes the facts block of
`state/PROJECT_STATE.md`. Never hand-edit either generated region: a hand-maintained
board drifts until it lies. A work file claiming `writing` with no live worktree gets
flagged stale by the script.

**A night can land in part (v0.15).** `done NIGHT-<date> --merge --upto <n>` runs the
same proven merge for the night branch up to checkpoint `<n>` (the night report lists
them), `--upto goal` up to the commit where the finish check first passed, and
`--upto <commit>` up to any commit on the branch. The branch and its worktree are
kept, so what came after is still there to review, and a later `--merge` lands it.

## 8. Session checklist (Tier 2)

```
[ ] sh scripts/status.sh — anything writing / need-feedback for me? stale flags?
[ ] work/<my-ids>.md — my status current?
[ ] PROJECT_STATE — HOLD?
[ ] agent-log.md tail — anything addressed to me?
```

## 9. Deliberately NOT built (until pain is real)

Realtime sockets / A2A servers; distributed locks (deleted — worktrees made them
moot); auto-status from git hooks; an orchestrator. On a single machine + single
repo with human-paced agents, good faith + worktrees + one shared log are enough.
If agents lie about status, the human enforces — it's social + git, not crypto.
