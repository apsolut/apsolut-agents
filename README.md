# apsolut-agents

[![ci](https://github.com/apsolut/apsolut-agents/actions/workflows/ci.yml/badge.svg?branch=edge)](https://github.com/apsolut/apsolut-agents/actions/workflows/ci.yml?query=branch%3Aedge)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Runs with:
<img src="docs/icons/claude.svg" height="20" alt="Claude Code icon"> Claude Code
<img src="docs/icons/codex.svg" height="20" alt="Codex icon"> Codex
<img src="docs/icons/grok.svg" height="20" alt="Grok icon"> Grok
<img src="docs/icons/antigravity.svg" height="20" alt="Antigravity icon"> Antigravity
<img src="docs/icons/commandcode.svg" height="20" alt="Command Code icon"> Command Code

**Write task cards in the evening. Review verified branches in the morning.**

A drop-in folder of markdown and small shell scripts that lets the coding CLIs you
already have (Claude Code, Codex, Grok, Antigravity, Command Code, …) work **one repo** together:
unattended through the night, or side by side during the day. Name a second model as the
verifier and it checks every change before it counts. Nothing lands on your default branch until you merge it,
or the agent you are working with does after reading the diff.

No server, no daemon, no framework. Markdown + git + POSIX sh (Git Bash on Windows).

**macOS is in testing**, on the [`osx` branch](https://github.com/apsolut/apsolut-agents/tree/osx).
All tests pass on a Mac in CI, but no real night has run on one yet. To try it, run
`brew install coreutils`, clone with `git clone -b osx https://github.com/apsolut/apsolut-agents.git`
and run `sh install.sh <project> --wire` from the clone. Do not run `upgrade.sh` yet: it
installs the version from `main`. Tell us how it went in an
[issue](https://github.com/apsolut/apsolut-agents/issues).

## All you need

Say this to your AI, inside your project:

```
Setup this https://github.com/apsolut/apsolut-agents/ into my project
```

It installs the folder, fills in what it can read from your project, and asks you the
rest. After that there are no commands to learn. Say it in your own words:

| Say | What happens |
|---|---|
| "Write a task card for ..." | It writes one small task, with a check that proves when it is done |
| "Run that card once" | One agent does the task on its own branch, and you see the result |
| "Start the night shift" | The agents work through the cards while you sleep |
| "What happened last night?" | It reads you the report and what waits for your decision |
| "Merge what I accepted" | It lands those branches, after your tests pass again |

*For the AI: clone this repo to a temporary folder outside the project and run
`sh install.sh <project> --wire` from there. Then follow `.apsolut-agents/INSTALL.md`,
section 1b. Fill in `PROJECT.md`, and `green_cmd:` in `HEARTBEAT.md`, from what the project
really uses, and show the human both. Run `doctor.sh` and explain in plain words what it
finds. Tell the human that workers run without asking for permission and that spend caps
are off. Do not commit, push or start a run until the human says so.*

Prefer to do it yourself? See [Quickstart](#quickstart).

> [!CAUTION]
> **Spend caps are off by default.** A night runs until the board is empty, the stop
> time or the circuit breaker, however much it uses. On a subscription plan that is
> the right default: nothing is charged per call.
>
> **Paying per call (an API key)? Switch the cap on before the first night:** set
> `night_budget_usd: 100` in `.apsolut-agents/HEARTBEAT.md`. See
> [Spend caps](#spend-caps-off-by-default).

> **Status: early.** Plain nights have run on a real project. The goal loop (v0.9+)
> is tested end to end in CI against a scripted stand-in agent. With real models it has
> run one small night (the recording below) and one long night on a large website project:
> about five hours, Codex, Grok and Antigravity working side by side, 19 cards merged onto
> the night branch, the goal met after a bit over two hours. It was not hands-off: one lane
> died and was restarted, and two stopped early after repeated failures. The free run
> has done one short night (40 minutes, four cards) on a small test project. Start with one supervised card (`--once`).

![The morning after a real night: the goal, the report, the decision trail, and an untouched main](docs/demo/night.gif)

_The morning after a real night: Claude Code wrote the code, Codex verified each card,
and the planner added the card the two hand-written ones had missed.
[The full report](docs/demo/night-report.md)._

## What you get

- **Night shift.** One runner per agent works a board of cards, each in its own git
  worktree, with a time cap and a circuit breaker, and a spend cap you can switch on.
- **A goal loop.** Give it a command that fails until the product is done. When the
  board runs dry and the command is still red, a planner writes the next cards.
- **Full access by default, one flag to lock down.** Workers run with everything
  your CLI has, your MCP servers and connectors included, so a card is not stopped
  by a missing tool. For a night that must not reach your mail or CRM, add
  `--strict-mcp-config` to the Claude line. `doctor.sh` tells you which mode you
  are in.
- **An independent verifier.** Set `verifier_agent:` and a different model runs each
  change and returns a verdict. The author's "done" is treated as a claim.
- **Agents that drive agents.** Any agent can dispatch another agent's CLI on a card,
  watch it, correct it and decide. Caps are enforced by scripts.
- **One place to look.** One append-only log, one state file whose facts are derived
  from git so they cannot go stale, and a morning report that says what needs you.

## Quickstart

From inside your project:

```sh
curl -fsSL https://raw.githubusercontent.com/apsolut/apsolut-agents/main/install.sh | sh -s -- . --wire
```

Then:

1. In `.apsolut-agents/HEARTBEAT.md`, set `green_cmd:` to the command that means
   "this repo is healthy" (your tests, typecheck, lint).
2. Copy `.apsolut-agents/work/_TEMPLATE.md` to `work/T-01.md` and describe one small
   task. Give it a `check:` command that fails now and passes when the task is done.
3. Commit the folder, then run the preflight and one supervised card:

```sh
sh .apsolut-agents/scripts/doctor.sh claude          # tools, config, cards, a live probe of the CLI
sh .apsolut-agents/scripts/runner.sh claude --once   # one card through the whole pipeline
```

4. Read `.apsolut-agents/reports/<date>.md`, then merge what you accept:

```sh
sh .apsolut-agents/scripts/worktree.sh done T-01 --merge
```

When single cards are boring, drop `--once`: run a fixed window during the day
(`--for 90m`) or let it run the night. To watch either, start it with `nightshift.sh`
in place of `runner.sh`: same arguments, with the lane's progress in colour and a
summary at the end.

## How a night works

1. **Pick a card.** Its `check:` must fail first, or it proves nothing and the card is refused.
2. **Do the work.** An agent works in its own copy of the project, test first.
3. **Judge it.** Scripts run your tests and the check. Then a second model tries the change.
4. **Land it or retry.** Good work merges onto the night branch. A failure goes back once
   with the reason, then the card is blocked and says why.
5. **Carry on.** When the cards run out and the goal is not met, a planner writes more.
6. **Morning.** You read one report and merge what you accept.

This is a night with a goal (`done_cmd:`) and a verifier. Both are off until you set them.

<details>
<summary>$\color{red}{\textsf{Show the full diagram}}$</summary>

```mermaid
flowchart TD
  card["card: waiting"] --> pre{"its check fails<br/>before any change?"}
  pre -- "no" --> refused["refused: the check proves nothing"]
  pre -- "yes" --> worker["worker agent<br/>own worktree, test first"]
  worker --> gates{"runner gates:<br/>green_cmd and check pass,<br/>no protected path touched,<br/>no skipped test added"}
  gates -- "red" --> retry["advisor reads the failure,<br/>worker retries"]
  retry --> worker
  gates -- "green" --> verifier{"verifier:<br/>a different model<br/>runs the change"}
  verifier -- "rejects" --> retry
  verifier -- "verified" --> merge{"merges onto the night<br/>branch, still green?"}
  merge -- "no" --> retry
  retry -- "attempts used up" --> blocked["blocked, with a reason:<br/>task, rule or cli"]
  merge -- "yes, and the board is empty" --> goal{"is done_cmd green?"}
  goal -- "no" --> planner["planner writes<br/>the next cards"]
  planner --> card
  goal -- "yes, mode default" --> report["morning report.<br/>You merge the night branch."]
  goal -- "yes, mode own or free" --> explorer["explorer writes more cards<br/>from the goal's own text"]
  explorer --> card
  explorer -- "stop time, or<br/>nothing left worth doing" --> report
```

The advisor is optional too: without one, the worker retries with the failure alone.

</details>

- **Your first night is simpler.** With no goal there is no night branch and no planner:
  each finished card waits on its own branch for you, and the night ends when the board is
  empty. With no verifier, your tests and each card's `check:` are the only judges.
- **A night can also end early:** at the stop time, when the planner needs a human, when two
  rounds in a row land nothing, when too many cards fail in a row, or when it waits on you
  (a locked signing key, a signed-out CLI). The report says which.

Every step is a row in `runs/trail-<date>.tsv`, with a pointer to the evidence.

## What the morning looks like

<details>
<summary>Show a report</summary>

The runner writes one report per night. This excerpt (trimmed) is real output from the test
suite, where a scripted agent's first attempt was rejected by the verifier and its
second attempt landed:

```
Ended: 2026-11-11 02:37 — reason: goal met — spend: $0.13 / $50

| card | status | verified      | integrated | attempts | branch          |
| T-01 | review | test-verified | yes        | 2        | agent/fake/T-01 |

## Waiting on you
(nothing)

## Attention
Call: 🟢 merge as is
```

The full report and its decision trail: [`docs/sample-night-report.md`](docs/sample-night-report.md).
For a night run by real models, see [`docs/demo/night-report.md`](docs/demo/night-report.md).

</details>

## The runner enforces; the prompts only explain

Every rule a script can check lives in `runner.sh`, not in a prompt:

<details>
<summary>Show the ten rules</summary>

- **Test first.** A card's `check:` must fail before the change and pass after.
- **The judge is off limits.** `protect:` paths (the tests behind the goal, the green
  script, CI config) cannot be changed by a card.
- **No symptom patches.** An added `.skip`, `@ts-ignore` or `eslint-disable` is red.
- **Exit 0 is not "finished".** A CLI that ends with a cancelled turn, a denied tool
  or an error is a failed attempt, whatever it exited with.
- **Lanes stay in their lane.** The default commands switch off each CLI's own
  subagents, so work stays inside the card clock and the spend ledger.
- **Risk picks the judge.** A card tagged `schema`, `money`, `pii` or `api-contract`
  goes to your strongest verifier and never lands on its own check alone.
- **A block says why.** Each blocked card records whether the work failed, a runner
  rule refused it, or the CLI never finished.
- **Nothing waits at a prompt.** A credential or login prompt fails at once. A locked
  signing key or a signed-out CLI parks the lane without spending a card, and the
  night resumes when it comes back.
- **A stopped or crashed lane says so, and the night heals.** Ctrl-C ends the runner.
  A lane that dies writes `DIED` to the log. The next start rolls back a half-done
  merge and restarts the interrupted card from a clean tree. A card that kills the
  runner three times in a row is blocked.
- **Nothing started is forgotten.** `worktree.sh loose` lists work not committed, merged,
  pushed or cleaned up, oldest first, with the command that closes each. Every session
  ends with it.
- **Agents cannot edit their own rules.** A change to the config, the prompts or the
  scripts during a run stops the night (the tamper canary). Any agent can stop the
  line (`andon.sh raise`); only you restart it.

Details: [`template/NIGHTSHIFT.md`](template/NIGHTSHIFT.md). History of each rule:
[`CHANGELOG.md`](CHANGELOG.md).

</details>

## Why this, and not…

<details>
<summary>Compared with built-in agents, frameworks and a plain loop</summary>

- **…the agents and loops built into each CLI?** They work within one vendor, and the
  model that wrote the code also judges it. Here the verifier is a different model,
  and one time cap, one spend ledger and one trail cover every CLI you run.
- **…an orchestration server or framework?** There is nothing to host. The state is
  files in your repo: read it with `cat`, review it with `git diff`, delete it with
  `rm -r`.
- **…an agent in a `while` loop?** A loop has no independent check, no cap on time or
  attempts, no record of why it did what it did, and nothing that stops it from
  weakening the tests to get to green.

</details>

## Install

One-liner, no clone needed (from inside your project):

```
curl -fsSL https://raw.githubusercontent.com/apsolut/apsolut-agents/main/install.sh | sh -s -- . --wire
```

<details>
<summary>Pin a version, preview, install by hand, upgrade</summary>

Pin a release with `--tag vX.Y.Z`. Add `--dry-run` to print every file it would
write plus the exact `CLAUDE.md` block, changing nothing. Alternatives:

```
sh install.sh <path-to-your-repo> --wire      # from a local clone
npx degit apsolut/apsolut-agents/template .apsolut-agents   # payload only, no refresh logic
```

**What `--wire` does to your `CLAUDE.md` and `AGENTS.md`:** it *appends* the bootstrap block from
`CLAUDE-SNIPPET.md` between `<!-- apsolut-agents:begin -->` and
`<!-- apsolut-agents:end -->`. It never rewrites or reorders existing content, and
it skips the file entirely if the begin marker is already there — so re-running is
safe. Codex and Antigravity read `AGENTS.md`, so it adds that file if you have only a
`CLAUDE.md`. It never adds a `CLAUDE.md` beside an `AGENTS.md` that stands alone, and
where one file imports the other, the block is written once.
Omit `--wire` and you can paste the block yourself.

**No-exec install (sandboxed agents, restrictive permission policies):** the
installer is three file operations, all doable with plain copies — see
[`template/INSTALL.md` §1](template/INSTALL.md), which also gives the `diff -r`
command that proves a hand-rolled install matches the installer byte-for-byte.

Full instructions in [`template/INSTALL.md`](template/INSTALL.md). Upgrading later
needs nothing but the installed folder itself:

```
sh .apsolut-agents/scripts/upgrade.sh          # fetches latest, never touches your data
sh .apsolut-agents/scripts/upgrade.sh --dry-run   # show add/update/keep, write nothing
```

`kind=instance` files (your log, state, decisions, PROJECT.md, cards) survive every
upgrade; `VERSION` records what you're on. After an upgrade, run `doctor.sh`: your
`HEARTBEAT.md` is never rewritten, and doctor says which newer settings it lacks.

</details>

## The tier model

<details>
<summary>Show the three tiers</summary>

| Tier | Use when | Adds |
|---|---|---|
| **0 — Core** | any project, even solo | one log, one state file, agent charters, `status.sh` + `session-end.sh` |
| **1 — Long-run** | weeks-long work | protocol, decision register, `runs/` for subagent fan-outs, log archiving |
| **2 — Concurrent** | 2–3 agents, same day/same files | **git-worktree multiplexing** (`WORKTREES.md`, `worktree.sh`), **agent-drives-agent delegation** (`DELEGATION.md`, `delegate.sh`), **unattended nights** (`NIGHTSHIFT.md`, `runner.sh`, `doctor.sh`), cards from GitHub issues (`intake.sh`), work files, generated `STATUS.md` |

Start at Tier 0. Golden rule: don't build Tier 2 before concurrent edits actually hurt.

</details>

## How Tier-2 concurrency works (30 seconds)

<details>
<summary>Show how</summary>

```
sh .apsolut-agents/scripts/worktree.sh spawn grok T-014
```

gives agent *grok* an isolated checkout on branch `agent/grok/T-014`, with a
`.primary` pointer back to the one true coordination folder. The agent codes in
its worktree, talks in the shared log, and merges back through a normal git merge.
The log and state never fork — that's the whole trick. Spec: [`template/WORKTREES.md`](template/WORKTREES.md).

</details>

## Agents drive other agents (Tier 2)

Any agent in the roster can run any other agent's CLI as a subordinate worker and stay
in charge of it — Claude driving Grok, Grok driving Claude, either driving Codex or
Antigravity. Symmetric by design: the session you sit in can be any of them
([what each one needs](template/DELEGATION.md#0-your-cli-as-the-main-agent)).

<details>
<summary>Commands, and what keeps it safe</summary>

```
sh .apsolut-agents/scripts/delegate.sh run grok T-014            # dispatch and wait (--detach: don't)
sh .apsolut-agents/scripts/delegate.sh status                    # who's running, spend
sh .apsolut-agents/scripts/delegate.sh tail T-014                # live progress
sh .apsolut-agents/scripts/delegate.sh run grok T-014 --note "…" # correction round
sh .apsolut-agents/scripts/delegate.sh stop T-014                # kill + salvage-commit
```

Delegates run with whatever permission posture you put in `HEARTBEAT.md` — including
fully bypassed approvals, which is what makes headless rounds work at all. What keeps
that safe is structural, not a prompt: a delegate lives in its own worktree, its
remote push URL is sealed at spawn (`no_push://refused`, that worktree only), it
is told not to write to the coordination folder, and the scripts refuse it when it tries
to land a branch or to spawn delegates of its own. Do not put `claude --bare` on a `cmd_` line in
`HEARTBEAT.md`: that flag ignores the signed-in account, so the delegate reports
"Not logged in" while your own terminal is signed in. Every round is one unmerged branch and one `git diff` away from
being discarded. Rounds and fan-out are capped, and daily spend can be; agents can't
raise a cap. Protocol: [`template/DELEGATION.md`](template/DELEGATION.md).

The unattended variant is the night shift above: same cards, same claim mutex, same
spend ledger, so the two never collide. [`template/NIGHTSHIFT.md`](template/NIGHTSHIFT.md).

</details>

## Run the night until the final product (goal loop)

Write what "done" means as a command that can fail, in `GOAL.md`:

```
goal: a signed-in user can export their library as a zip
done_cmd: pnpm --filter web e2e journeys/export.spec.ts
```

Verified cards merge onto one **night branch**, and later cards build on it. When
the board runs dry, the runner checks `done_cmd` there. If it is red, a **planner**
writes the next cards from the gap. The night ends when the goal is met, the planner
says a human is needed (`STUCK.md`), two rounds in a row land nothing (plateau), or a
cap trips. In the morning, a **reviewer** puts an *Attention* section at the top of
the night report, and one `worktree.sh done NIGHT-<date> --merge` lands the night.
The default branch never moves on its own.

### The whole night (v0.15)

<details>
<summary>The three modes: default, on its own, free run</summary>

In v0.14 the night ends when `done_cmd` passes, which can be an hour in. From
v0.15.0 `nightshift.sh` asks how the night should run:

```
How should tonight run?
  1) Default      stop when the finish check passes; questions wait for you
  2) On its own   run until 07:00; clear its own stalls; questions wait for you
  3) Free run     run until 07:00; answer its own questions, and tell you in the morning
```

In modes 2 and 3 the commit where `done_cmd` first passed is kept as a milestone, and
an **explorer** writes the next cards from what the goal's own text asks for and the
check does not prove, a few at a time, each one merge commit. A role can name several
agents (`verifier_agent: claude codex`), so one model running out of quota no longer
ends the night. In mode 3 a **researcher** looks at how the products you name handle
an open question, and a card that decides must cite what it found. In the morning
`worktree.sh done NIGHT-<date> --merge --upto goal` lands the night up to the
milestone and leaves the rest for review. Details: `NIGHTSHIFT.md`, "The whole
night". Mode 2 has run one real night, mode 3 one short one on a test project, so watch
your first.

</details>

## Cards from GitHub issues

```
sh .apsolut-agents/scripts/intake.sh
```

turns every open issue carrying the label `agents` into a draft card. The label is
your approval, and drafts arrive on hold for you to read and release. Anything that
can open a labelled issue (an alert, a failed deploy, a teammate) can feed the board.

## Run the preflight first

`scripts/doctor.sh <agent>` checks everything in one command: tools, config, every
card's contract and `after:` graph, green on a pristine worktree, rolling cost
(against the budget when one is set), and a live probe of the agent's CLI. Then one
supervised `runner.sh <agent> --once` catches the misconfiguration that would
otherwise burn the whole night. The runner also probes the CLI on boot and refuses
the lane if the model cannot answer.

## Spend caps (off by default)

On a subscription plan the dollar figures are notional: nothing is charged per call.
So no spend cap is set out of the box, and a night ends on its stop time, the circuit
breaker or an empty board. Spend is still recorded in `runs/.spend-<date>` and printed
in the night report (`spend: $4.20 (no cap)`).

If you pay per call, switch a cap on in `.apsolut-agents/HEARTBEAT.md`. Empty or `0`
means no cap; any number above zero is a hard stop.

| Key | What it caps |
|---|---|
| `night_budget_usd` | One night, across every lane. Checked between cards, so a night can overshoot by about one card. |
| `call_budget_usd` | One CLI call, for a CLI with a spend flag (`claude --max-budget-usd`, already on the default line). |
| `delegate_budget_usd` | One day of daytime delegation. Empty follows `night_budget_usd`. |

`doctor.sh` says which way the night cap is set.

## Layout

<details>
<summary>Show the folders</summary>

```
install.sh        installer / upgrader
template/         the payload — what lands in your repo as .apsolut-agents/
tests/            the night loop end to end against a fake agent CLI and a fake gh (CI runs it)
docs/             sample night report, demo recording script
AGENTS.md         instructions for agents working on this repo
```

Design lineage: the protocol was pruned against evidence from a real multi-week,
two-agent run — ceremony that agents skipped in practice was cut or automated;
facts that drifted when hand-written are now derived from git.

Optional pairing: [apsolut-seshat](https://github.com/apsolut/apsolut-seshat) holds the
project's notes (ideas, plans, decisions); apsolut-agents does the work.

</details>

## License

MIT ([`LICENSE`](LICENSE)). Reuse, fork, sell — the one obligation is keeping the
copyright and license notice with copies. So that this survives partial reuse,
every script carries an SPDX header and installed workspaces ship their own copy
at `.apsolut-agents/LICENSE`; please keep the headers when lifting a single file.
Ideas parking lot: [`FUTURE.md`](FUTURE.md).
