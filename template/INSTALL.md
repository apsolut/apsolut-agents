<!-- apsolut-agents: tier=0 kind=doc -->
# INSTALL — apsolut-agents workspace

A drop-in workspace for coordinating multiple AI coding agents (Claude, Grok, Codex,
Gemini, …) on **one repo**, from a tiny solo app to a multi-week SaaS. Stack-agnostic:
all project specifics live in **`PROJECT.md`**; everything else is generic.

Plain markdown + git + a handful of small POSIX-sh scripts (they run in Git Bash on Windows).
No servers, no daemons, no build step.

---

## 1. Install into a project

One-liner from inside your repo (no clone needed; `--wire` appends the bootstrap
block to CLAUDE.md/AGENTS.md; `--tag vX.Y.Z` pins a release):

```
curl -fsSL https://raw.githubusercontent.com/apsolut/apsolut-agents/main/install.sh | sh -s -- . --wire
```

or from a clone: `sh install.sh <path-to-your-repo> --wire`.

Add **`--dry-run`** to either form to print every file it would write and the exact
`CLAUDE.md` block, without touching anything under the target. (On the `curl` form it
still fetches the payload to a temp dir; the target repo is untouched.) Use it to get
a human — or a permission prompt — something concrete to approve.

**What `--wire` does to your agent-instructions file.** It *appends* the block from
`CLAUDE-SNIPPET.md`, wrapped in `<!-- apsolut-agents:begin -->` / `<!-- apsolut-agents:end -->`.
It never rewrites, reorders, or deletes existing content, and it skips a file that
already contains the begin marker, so re-running is safe. Line ends stay as they are.

| You have | What happens |
|---|---|
| neither file | `AGENTS.md` gets the block; `CLAUDE.md` is one line, `@AGENTS.md` |
| only `CLAUDE.md` (root or `.claude/`) | the block is appended to it, and an `AGENTS.md` with the block is added for Codex and Antigravity |
| only `AGENTS.md` | the block is appended. No `CLAUDE.md` is added: Claude Code (2.1.277 or later) reads `AGENTS.md` by itself only while there is none. A `CLAUDE.local.md`, or a `CLAUDE.md` in a folder above, hides it as well: `--wire` warns you |
| both | both get the block. If `CLAUDE.md` imports `@AGENTS.md`, only `AGENTS.md` does |

An older block is not replaced, because you may have edited it. `--wire` tells you, and
you delete the old block (markers included) and run it again. Planning to use Codex, Grok
or Antigravity as your main agent? `DELEGATION.md §0` says what each needs first.

### 1a. Installing without executing the script

Some agent harnesses and CI policies won't run a fetched shell script. A fresh install
is exactly three file operations — do them by hand and you get a byte-identical result:

```sh
# 1. copy the payload (the trailing /. is required — it picks up .gitignore
#    and archive/.gitkeep, which a bare `template/*` glob would miss)
mkdir -p <your-repo>/.apsolut-agents
cp -R <source>/template/. <your-repo>/.apsolut-agents/

# 2. stamp the version (install.sh writes this; template/ does not contain it)
cp <source>/VERSION <your-repo>/.apsolut-agents/VERSION

# 3. wire (optional, = --wire): append to CLAUDE.md and AGENTS.md (table above), skipping if the
#    begin marker is already present:
#      <!-- apsolut-agents:begin -->
#      …the content between the ```markdown fences in CLAUDE-SNIPPET.md…
#      <!-- apsolut-agents:end -->
```

`<source>` is a clone, or an unpacked
`https://github.com/apsolut/apsolut-agents/archive/refs/heads/main.tar.gz`.

**Verify it.** The project's own tests make the same comparison after an install:

```sh
diff -r <source>/template <your-repo>/.apsolut-agents --exclude=VERSION
```

Silence means identical. `VERSION` is the only legitimate exclusion. Two caveats: run
it *immediately* after copying — step 3 below regenerates `STATUS.md` and you will then
fill in `PROJECT.md`, both of which are supposed to diverge. And diff against the same
`<source>` you copied from: a Windows clone under `* text=auto` has CRLF markdown while
the release tarball has LF, so cross-comparing sources flags every file.

### 1b. Then, either way

1. Open **`PROJECT.md`** and fill in the blanks (build/test commands, hot files and
   what changes with them, what outside this repo depends on a path/command/format
   here, what needs a human, deploy). To spot real hot files from git history:
   ```sh
   git log --since='3 months ago' --name-only --format= | sed '/^$/d' | sort | uniq -c | sort -rn | head -15
   ```
2. Fill in the narrative sections of **`state/PROJECT_STATE.md`** with where the
   project is right now, then run `sh .apsolut-agents/scripts/status.sh` to generate
   the facts.
3. If you skipped `--wire`: paste the contents of **`CLAUDE-SNIPPET.md`** into your
   project's `CLAUDE.md` / `AGENTS.md` so every agent bootstraps automatically — or
   paste the §3 prompt per session by hand.
4. **Cold walk check:** open a fresh agent session with no chat history and ask what
   "green" means, what requires the human, and what must not be changed. Anything it
   guesses wrong is a missing line in `PROJECT.md`.

That's it. Agents now have one place to read state and talk.

## 2. One workspace, loaded on demand

Install the whole folder and leave all files in place. Every session starts by reading
only **`README.md`**, **`PROJECT.md`**, **`state/PROJECT_STATE.md`**, and the tail of
**`agent-log.md`** (under 1,000 words in total). The rest — worktrees, delegation, Night
Shift, role prompts, and scripts — sits on disk at **zero token cost** until a task in
`README.md` sends an agent there, and `upgrade.sh` keeps the whole set current without
manual cleanup.

## 3. Bootstrap prompt (paste to each agent, once per session)

```
This repo uses a shared multi-agent workspace in .apsolut-agents/.
If .apsolut-agents/.primary exists, the path inside it is the real workspace —
use it for every coordination read/write.
Before doing anything, read in order:
1. .apsolut-agents/README.md and PROJECT.md
2. .apsolut-agents/state/PROJECT_STATE.md and the tail of agent-log.md
3. Run: git log -12 --oneline
4. If .apsolut-agents/scripts/status.sh exists, run: sh .apsolut-agents/scripts/status.sh
5. Your own .apsolut-agents/agents/agent-<you>.md — first session: create it from
   agent-TEMPLATE.md and add your roster row in PROJECT.md before your first task.
Then follow the workspace rules: talk in agent-log.md (append-only), respect HOLD,
note in the log what you're editing when another agent is active (INTENT),
and end your session with a "### <you> — <date> — PUSHED|HOLD|FAILED" heading, then
run: sh .apsolut-agents/scripts/session-end.sh <you> <TOKEN>. Do not push unless the human asked for it in this session or PROJECT.md says agents may.
```

For an always-on setup, paste `CLAUDE-SNIPPET.md` into the project's `CLAUDE.md` /
`AGENTS.md` / equivalent so agents read it every session without being told.

## 4. The one rule that saves you

**Committed ≠ done.** A commit that is not pushed has to be said out loud: the session ends
with `HOLD` in the log. The most common multi-agent failure is great work committed locally
that nobody knows about. Pushing is the human's call, unless `PROJECT.md` says agents may.

Want git to enforce a HOLD? Run `sh .apsolut-agents/scripts/push-lock.sh on` once per clone.
It adds a pre-push hook, for you as well, and never changes a hook you already have. It
looks at the HOLD only, and git can be told to skip hooks: a net, not a wall.

## 5. What's in the box

| File | Kind | Purpose |
|---|---|---|
| `README.md` | doc | Agent entry point + file map + rules |
| `INSTALL.md` | doc | This file |
| `PROJECT.md` | instance | **The only stack-specific file** — you fill it in |
| `CLAUDE-SNIPPET.md` | doc | Paste-into-`CLAUDE.md`/`AGENTS.md` bootstrap block |
| `agent-log.md` | instance | The live conversation (append-only) |
| `agents/agent-TEMPLATE.md` | doc | Copy per agent → `agent-claude.md`, `agent-grok.md`, … |
| `state/PROJECT_STATE.md` | instance | Save-game — generated facts + hand-written narrative |
| `.gitattributes` | doc | Keeps `scripts/*.sh` LF on Windows checkouts |
| `.gitignore` | doc | Ignores the `.primary` worktree pointer and ephemeral outputs |
| `LICENSE` | — | MIT license for the installed workspace files |
| `PROTOCOL.md` | doc | Long-run rules: sessions, compaction, decisions, runs |
| `PLAYBOOK.md` | doc | Delivery practices: small batches, card contract, risk tags |
| `decisions/DECISIONS.md` | instance | Durable "why" record (grep it, don't read it whole) |
| `runs/README.md` | doc | Where subagent fan-out results and night trails land |
| `archive/.gitkeep` | — | Keeps `archive/` tracked for rotated old `agent-log` slices |
| `reference/multi-agent-cli-foundations.md` | doc | Someday-maybe inbox/orchestrator architecture — reference only |
| `WORKTREES.md` | doc | True concurrency: per-agent git worktrees |
| `NIGHTSHIFT.md` | doc | Unattended runs — rules, time boxes, goal loop, morning ritual |
| `DELEGATION.md` | doc | Agent drives another agent's CLI in-session — caps, loop, rails |
| `HEARTBEAT.md` | instance | Night Shift + delegation policy: budgets, timeouts, agent commands |
| `GOAL.md` | instance | The final product a night drives toward: `done_cmd`, planner, protected paths |
| `STATUS.md` | generated | At-a-glance board — rendered by `status.sh` |
| `work/_TEMPLATE.md` | doc | One file per task — the ownership atom |
| `prompts/README.md` | doc | How `runner.sh` renders role prompts and collects outputs |
| `prompts/worker.md` | doc | Implements one card in an isolated worktree |
| `prompts/verifier.md` | doc | Independently proves or refutes a worker's change (read-only) |
| `prompts/advisor.md` | doc | Diagnoses a failed attempt before retry (read-only) |
| `prompts/planner.md` | doc | Writes the next cards toward `GOAL.md` when the predicate is red |
| `prompts/explorer.md` | doc | Writes cards past `done_cmd` in modes `own` and `free` |
| `prompts/researcher.md` | doc | Files sourced product-reference briefs in mode `free` |
| `prompts/questions.md` | doc | Surfaces up to three pre-run product questions for `nightshift.sh` |
| `prompts/review.md` | doc | End-of-run audit of the night's trail (read-only) |
| `scripts/status.sh` | doc | Renders `STATUS.md` + the state facts block from git |
| `scripts/session-end.sh` | doc | Verifies end token, compacts log, refreshes facts |
| `scripts/push-lock.sh` | doc | Optional: `on` makes git refuse a push while a HOLD is set |
| `scripts/upgrade.sh` | doc | Self-upgrade from GitHub — no source clone needed |
| `scripts/worktree.sh` | doc | Spawn (push sealed) / review / list / loose / where / land or clean up |
| `scripts/runner.sh` | doc | Night Shift single-lane runner (see `NIGHTSHIFT.md`) |
| `scripts/nightshift.sh` | doc | `runner.sh` with a live, coloured view of the lane and a summary at the end |
| `scripts/delegate.sh` | doc | `run`/`status`/`tail`/`stop` a delegated peer agent (see `DELEGATION.md`) |
| `scripts/doctor.sh` | doc | Preflight before a run: tools, `HEARTBEAT.md`, roles, cards, pristine green, CLI probe |
| `scripts/intake.sh` | doc | Labelled GitHub issues → draft cards `work/GH-<n>.md` (needs `gh`) |
| `scripts/andon.sh` | doc | `raise` / `clear` / `status`: stop every lane; only the human clears |
| `scripts/trail.sh` | doc | Append one row to the night's decision trail |

`install.sh` and `scripts/upgrade.sh` also write `VERSION` (`generated`) in `.apsolut-agents/` to record the installed release.

## 6. Upgrading

The installed folder upgrades itself — no source clone needed:

```
sh .apsolut-agents/scripts/upgrade.sh [--tag vX.Y.Z] [--dry-run]
```

`--dry-run` lists every file as `would add` / `would update` / `keep` and writes
nothing — the fastest way to see exactly which of your files an upgrade would replace.
(From a clone, `sh install.sh <path-to-your-repo> --refresh [--dry-run]` does the same.)

Refresh overwrites files labeled `kind=doc` or `kind=generated` and **never touches
`kind=instance` files** — your log, state, decisions, PROJECT.md, charters, and work
files survive every upgrade.

Two things an upgrade therefore cannot do for you:

- **The block already pasted into your `CLAUDE.md` is not updated.** Refresh replaces
  `.apsolut-agents/CLAUDE-SNIPPET.md`, and `--wire` skips any file that already contains
  the begin marker. If a release changes the snippet, re-paste it — or delete the
  `<!-- apsolut-agents:begin -->…end -->` block and re-run with `--wire`. Everything
  agents *must* read every session lives in `README.md` (`kind=doc`, so it does update);
  the snippet only has to get them there.
- **New `HEARTBEAT.md` keys don't appear** (it's `kind=instance`). Scripts default every
  key they read, so nothing breaks — compare against `template/HEARTBEAT.md` when you want
  the new knobs.

> **Upgrading a pre-label (old-format) workspace:** the overwrite decision comes from
> the *template's* label, so old customized doc files — especially a README with a
> filled-in roster — get overwritten. Port any customizations (roster → `PROJECT.md`)
> BEFORE refreshing, or recover them from git afterwards.
