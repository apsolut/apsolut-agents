<!-- apsolut-agents: tier=2 kind=doc -->
# NIGHTSHIFT — unattended overnight runs (Tier 2)

_Runs task cards through the night with no human in the loop. Design reviewed blind
by three models (Claude draft, Gemini + Grok reviews); the cuts they agreed on are
law here: rule-based control only, no overnight merges into the default branch,
kill is terminal, no automatic cross-model reassignment. The v0.9 goal loop (below)
merges onto a separate night branch only. The default branch still moves only when a
human runs `done --merge`._

## The deal

Evening: you write task cards. Night: one runner per agent works the board in
isolated worktrees. Morning: you review **unmerged branches** — each card is one
clean `--no-ff` merge candidate; rejecting one card = simply not merging its branch.

```
sh .apsolut-agents/scripts/runner.sh claude        # terminal 1 (whole night)
sh .apsolut-agents/scripts/runner.sh grok          # terminal 2 (v2 — after solo nights are boring)
sh .apsolut-agents/scripts/runner.sh claude --once # ONE card through the pipeline, then stop (v0 gate)
sh .apsolut-agents/scripts/runner.sh claude --drain # until the board is empty / goal met, no idle wait
sh .apsolut-agents/scripts/runner.sh claude --for 90m # the same, with a time limit: 45, 90m, 2h, 1h30m
sh .apsolut-agents/scripts/nightshift.sh claude     # the same night, watched; asks how it should run (v0.15)
sh .apsolut-agents/scripts/runner.sh claude --mode own   # work past the finish check, until stop_time
```

**A run with a time limit (`--for`)**, by day or by night, 1m to 18h. The clock starts at
the launch, probes included, and takes the place of `stop_time`. It is this lane's limit
only. What to expect:

- Nothing new starts in the last quarter, ten minutes at most, and every model call gets
  at most the time that is left.
- A card the limit cuts off goes back to `waiting` with no attempt charged. What it did is
  kept, and the next run tells the worker where. A planning round cut off is not counted.
- A card that is already green is still judged and merged, and checks keep their own
  limits, so a run can end later than its time. The closing reviewer is skipped if no time
  is left; the report says so.

Config lives in `HEARTBEAT.md` (instance file — yours): timeouts, the optional night and
per-call spend caps (off by default), breaker thresholds, `green_cmd`, the role agents and risk routing,
per-agent headless commands, ntfy.sh URL. Run `scripts/doctor.sh <agent>` after every
edit and every upgrade: no upgrade rewrites this file, and doctor says what it lacks.

**Attended sibling:** `DELEGATION.md` / `scripts/delegate.sh` runs the same agents on the
same cards *while you're present* — you dispatch, watch, and send correction rounds. Same
claim mutex and same daily spend ledger, so the two can't collide over a card. Rule of
thumb: rule-based and destructive-on-red at 3am (`runner.sh`), judgement-based and
non-destructive when a foreman is reading the output (`delegate.sh`).

## What a card needs to be night-runnable

- **Filename = `<id>.md`, exactly.** Claims, deps and reports all construct
  `work/<id>.md` from the `id:` field; the runner refuses to start the lane if any
  card's filename disagrees with its `id:` (a mismatch used to half-work, then
  silently miss everything downstream).
- **`check:`** — one command the runner itself runs: it must FAIL before the change
  (else the card is refused: it is done already, or the check proves nothing) and
  PASS after. This is test-first enforced by a script, not asked of a model. Cards
  without `check:` must name a test in Done-when, or be `spike: true`. Planner cards
  always carry one.
- Concrete **Goal** + **Done when** (vague cards produce confident garbage at 3am) —
  stating what must be true, not which commands to run, and no constraints the task
  doesn't actually have: the 3am agent treats every word on the card as law.
- `files:` declared **and tracked** — a worktree contains only tracked files, so a
  gitignored input (or an untracked helper `green_cmd` relies on) is invisible to
  the agent; `doctor.sh` flags both. The human gates in `PROJECT.md` are
  prose that no script reads: put a path no card may change in `protect:`.
- Optional `after: [T-01]` dependency edges and `budget: 30` (minutes) override.
- Optional `risk: [schema]` tags (PLAYBOOK §4). A tag listed in `risk_tags` sends the
  card to `risk_verifier_agent`, and in goal mode keeps it off the night branch until
  a verifier has judged it.
- A card can come from a GitHub issue: `scripts/intake.sh` (below) writes it on
  `hold`, and it runs once you have read it and set `status: waiting`.

**`after:` without a goal is sequencing, NOT code visibility.** In plain board mode
branches stay unmerged overnight, so a dependent card branches from the default
branch and **cannot see its dependency's code**. The runner only treats the dep as
satisfied once it is `done` (merged). **In goal mode it is code visibility:** a dep
clears when it is integrated onto the night branch, every attempt starts from the
night tip, and the worker's prompt carries the dep's handoff.

## The loop (per card)

claim (`claims/<id>/`, owned by whoever creates its `pid` file → card rewrite with owner/status) → spawn worktree →
run the agent's headless CLI with the card as prompt, hard timeout → salvage-commit
any uncommitted work → run `green_cmd`; **the green check decides, never the LLM's
own claim** → green: `status: review`, branch waits for morning · red: the attempt
is pinned under `refs/apsolut/attempts/<id>-<n>` and its diff + output tail saved
as `runs/<id>-attempt<n>.fail`, the worktree reset, and the next attempt gets that
failure context in its prompt (a blind retry repeats the same dead end); retry
once, then `status: blocked` + phone ping. Backoff resets salvage + pin the same
way — a 429 never destroys work.

## What the runner enforces, not asks (v0.10)

Distilled from a blind four-model review (Claude, Codex, Grok, agy) of v0.9 against
the Cursor plugins: every rule a script can check moved out of the prompts.

| rule | how |
|---|---|
| the judge is not the worker's | `protect:` pathspecs (HEARTBEAT + GOAL.md): a card diff touching one is red; a night diff touching one cannot meet the goal. The card is snapshotted at claim, so a worker editing its own `verify:` or Done-when changes nothing. |
| test first | `check:` runs before (must fail) and after (must pass) |
| no symptom patches | `forbid_added:` regex over added lines (`.skip(`, `.only(`, `@ts-ignore`, `eslint-disable`, …) → red |
| with a spend cap set, one call cannot outspend the night (v0.11) | `$APSOLUT_CALL_BUDGET_USD` (`call_budget_usd`, never more than what is left of the night) goes to a CLI with a spend flag; a worker that hits it is blocked, not retried. With no cap set the variable holds 1000000 |
| exit 0 is not "finished" (v0.11) | a CLI that reports `is_error`, a cancelled turn, a denied tool or its own turn limit is red whatever it exited with; its own timeout reads as a timeout |
| lanes do not fan out by themselves (v0.11) | the `cmd_` lines switch off each CLI's native subagents; `doctor.sh` warns about a line that does not |
| a throttle is a failed call | only a non-zero exit or `is_error`, judged on the last 40 lines; every call is charged; `max_backoffs_per_card` then it counts as an attempt |
| nothing hangs the night | `check_timeout_minutes` caps setup, green, check and done_cmd |
| fresh worktrees are usable | `setup_cmd` runs once per worktree, outside the attempt clock |
| prompts always arrive | `prompt_<agent>: stdin`, or argv up to `prompt_arg_max_bytes`, then a pointer to the prompt file |
| sandboxed CLIs can report | roles write into `<worktree>/.apsolut-out/` (git-excluded); the runner collects into `runs/`. A handoff printed as the final message counts too. |
| merges are tasks | a card that conflicts or goes red on the night branch is a red attempt; its retry starts from the night tip |
| proof is kept | verifier scratch moves to `runs/evidence/<id>-verify<n>/` |
| a broken verifier is loud | two `verifier-blocked` in a row raise the Andon |
| goal mode needs a second opinion | with no verifier, only cards whose `check:` passed integrate; the rest wait as `unverified` |
| risk picks the judge (v0.12) | a card whose `risk:` holds one of `risk_tags` is judged by `risk_verifier_agent` (else `verifier_agent`); with no verifier it never integrates on its `check:` alone and waits as `risk-unverified`. Read from the card snapshot, so a worker cannot drop its own tag |
| a block says what blocked it (v0.12) | every blocked card carries `Blocked by: task \| rule \| cli \| harness`: the work failed, a runner rule refused it, the CLI never finished, or the runner itself could not go on with it. The night report repeats it |
| nothing waits at a prompt (v0.13) | the runner and `delegate.sh` export `GIT_TERMINAL_PROMPT=0`, `GCM_INTERACTIVE=never` and `GH_PROMPT_DISABLED=1`: a credential or login prompt fails at once instead of sitting until the card's time cap |
| a human problem parks the lane (v0.13) | a locked signing key or a CLI that lost its login cannot be fixed by a retry. The runner checks signing before every card and probes the CLI after a failed call. The card goes back to `waiting` with its attempt returned, and the lane waits up to `human_wait_minutes` (looking every `park_poll_seconds`), then ends with exit 7. It does not count toward the breaker, and a signed-out verifier no longer raises the Andon |
| a stop is a stop (v0.13.2) | Ctrl-C or `kill` ends the runner with exit 130 or 143, as soon as the command it is waiting for returns. It puts its card back on the board and releases its claim. Before, the runner released the claim and then carried on with the night |
| a dead lane says so (v0.13.2) | only a normal end writes a report. A runner that stops any other way writes a `DIED` line to `agent-log.md`, sends the notification, and leaves its ending for the report another lane writes. `nightshift.sh` shows it in red and does not present an older report as this night's |
| a stop in the middle of a merge heals (v0.13.2) | before a merge into the night branch the runner records the tip it started from (`runs/.integrating-<date>`). The next start, or the next lane to merge, rolls a half-done merge back. A refused merge that cannot be rolled back raises the Andon. A card whose attempt was interrupted restarts from where that attempt started; what it had done is kept at `refs/apsolut/attempts/<id>-interrupted<n>` and, for files not yet committed, `runs/<id>-interrupted<n>.diff`. That holds on a later night too (v0.17.2). If the worktree cannot be reset, the card is blocked, never started on a tree that is not clean |
| a card that kills the runner stops (v0.17.2) | the start marker counts the times the runner died in the middle of a card. The third in a row blocks the card (`Blocked by: harness`). A runner you stop yourself does not count, and any attempt that reaches a result starts the count over. The cut-off call is charged to the night it ran in, and the next worker is told what happened and where the unfinished work is |
| the runner's own git steps end (v0.13.2) | its signed commits and merges run under `git_timeout_seconds` (default 300). A signing program that waits for a human fails the step, and the lane parks |
| lanes started together share one night (v0.13.2) | the night branch is opened under a lock that every lane takes first. Before, the second of two lanes started in the same moment died on "a branch named ... already exists" |
| one lane plans at a time | a lane with nothing to do waits while another one works or plans, then looks at the board again before it checks the goal or plans. A round is counted toward the plateau once, by all lanes together (`runs/.last-round-<date>`), and the next planner is told what it came to, whichever lane planned it |
| a check the shell cannot read costs nothing | a `check:` that `sh -n` refuses blocks the card (`Blocked by: rule`) before a model runs. In frontmatter a `#` starts a comment only after a space, so `grep "# Title"` is fine and `grep "a # b"` is not |
| a second run on the same day goes on with the same night | same night id. An open night branch is continued, and moved up to your `HEAD` first if it holds nothing yet. One you landed or rejected starts again from `HEAD`, and a rejected branch is kept at `refs/apsolut/attempts/NIGHT-<date>-earlier<n>`. Each start has its own budget of plan, explorer and research rounds. The earlier report is kept as `reports/<date>-prev<n>.md` |
| rejected work stays out | a leftover card that still stands on a rejected night, or on any other night, starts from tonight's branch. A card with commits of its own is left as it is |
| a crash does not reset the night | `runs/.night-current` keeps the night (branch, spend, rounds) across a restart within 18 h |
| cost is honest | no cost in the output → `max(cost_fallback_usd, minutes × cost_per_minute_usd)`; the spend ledger is locked across lanes |
| a CLI that only talks is not a CLI (v0.15) | the preflight probe needs one tool call: read a file, say the word in it. A CLI whose tools all fail (a broken hook, a permission mode) is refused before any card. The same probe runs when a worker changes nothing and writes no handoff, and when a planner leaves nothing: a CLI that fails it parks the lane, and neither an attempt nor a plateau round is counted |
| one model running dry does not end the night (v0.15) | a helper role is a list (`verifier_agent: a b`). A CLI that is out of quota or throttled is set aside for as long as it says, and the next name judges the same card. The old Andon for "two verifier-blocked in a row" now fires only for a verifier that ran and gave no verdict |
| quota is a wait, not a failure (v0.15) | the runner reads the wait a CLI names (`Resets in 4h28m30s`, `try again at 3:04 PM`). With nobody left on a role's list, the lane sleeps until the first is due back when that is inside `quota_wait_minutes` and before `stop_time`; otherwise it ends with exit 7. A worker out of quota no longer burns three backoffs and an attempt. Nothing is blocked and no attempt is charged for a quota |
| an empty account is not a quota (v0.16.1) | waiting does not bring credits back. A helper role whose CLI says it is out of credits is set aside for the night and the next name on its list takes over. With nobody left, or when it is the lane's own CLI, the lane waits for the human and the report says to add credits. No attempt is charged |
| past the goal the predicate is a ratchet (v0.15) | in modes `own` and `free`, every card that lands after the milestone must leave `done_cmd` green on the night branch, or its merge is undone |
| work past the goal stays inside the goal (v0.15) | an explorer card quotes the `GOAL.md` line it serves (`serves:`), and the runner refuses one that quotes nothing in the file. In mode `own` a card that takes a product decision is refused too |
| a guard that could not look is not clean (v0.15) | when `git diff` or `git status` fails, or the `forbid_added:` pattern does not run, the attempt is red with that reason. A pattern or a `protect:` path that cannot be read stops the runner at the start, and `doctor.sh` fails it |
| a check that was cut off said nothing (v0.15) | a `check:` that times out before any change blocks the card: it is not the red that proves the test. A missing file (exit 126 or 127) still counts as red, because the card may be the one that writes it |
| green is said of the commit (v0.15) | when the runner cannot commit what a worker left behind, because a git hook refuses it for example, the attempt is red. The work is kept in `runs/<id>-attempt<n>.uncommitted.diff` |
| half a card does not land (v0.15) | a handoff with `partial` is a red attempt, even when every check passes. The work is pinned and the retry reads what was left open |
| no reference, no decision (v0.15) | in mode `free` with `research_agent` set, a card that decides must cite a research brief filed tonight (`refs:`). A brief with no source link is thrown away. A decision nothing backs becomes a question in the report |

## What a green night proves, and what it does not (v0.15)

**A script proved it.** For each card that landed: `green_cmd` exited 0 on the commit,
and again on the night branch after the merge. Its `check:`, if it has one, failed
before the change and passed after it. No `protect:` path changed, and no added line
matches `forbid_added:`.

**A model judged it.** Whether the change does what the card says. That is the
verifier's word, and nothing a script runs can replace it. These pass every script
guard, so only the verifier or you can see them:

- code that answers only the input the `check:` uses
- a limit that is off by one, where no test looks
- a caller whose behaviour changed, with no test on it
- a test loosened in a file `protect:` does not name (the report lists every card that
  took lines out of existing tests, under "Waiting on you")
- a test the handoff describes and nobody wrote

**Nobody checked it.** Plan for these:

- What the card forgot to ask. A wrong `check:` or `done_cmd` is met as happily as a
  right one.
- A `check:` that is red for the wrong reason. A misspelled file name fails before the
  change like a real test does.
- A card with no `check:` that only mentions a test. That is enough to start it. In
  goal mode it then waits as `unverified` unless a verifier passes it.
- An agent with full access that means harm. The tamper canary notices an edit to the
  rules, and it does not prevent one. Worktrees are not a sandbox.
- Work from `delegate.sh`: it runs `green_cmd` only, without `protect:`,
  `forbid_added:` or `check:`. The foreman reads that diff.

With no verifier set, the second list is yours in the morning. Put the test files that
matter under `protect:`, and give every card that can have one a `check:`.

## Roles and the per-card pipeline (v0.9)

Each role is a plain prompt in `prompts/<role>.md`, rendered with the card, the goal,
and the evidence. Each optional role is an agent name in `HEARTBEAT.md` (`verifier_agent:`,
`risk_verifier_agent:`, `advisor_agent:`, `review_agent:`; `planner_agent:` lives in
`GOAL.md`).

```
claim → snapshot card → [setup_cmd, new worktree] → check: must FAIL → [advisor, retries only]
  → worker → handoff → green_cmd → protect: + forbid_added: → check: must PASS → [verifier] → review
                                                                       └─ goal mode: integrate → night branch
```

- **Worker** (`prompts/worker.md`): carries the rules agents keep breaking. Prove it on
  the real artifact. Write the test first. Write `Root cause: X because Y` before any
  fix (a null guard, a retry, or a `.skip` is a symptom patch until that line
  justifies it). Make the smallest change. After two failed fixes, attack the
  premise. Never weaken the check. A dead end is a `blocked` handoff. It ends with a
  structured **handoff** in `runs/handoffs/<id>-attempt<n>.md` (Status, Root cause,
  What I did, Verification, Notes, Suggested follow-ups). No handoff gets a synthetic
  one that names the failure mode: timeout ("split the card"), left its branch, or
  CLI error. `Status: blocked` blocks the card at once, with no retry burned.
- **Verifier** (`prompts/verifier.md`): a *different* agent runs the change. It is
  read-only, and the runner checks HEAD and `git status` and resets any edit. It
  returns `live-verified | test-verified | typecheck-only | verifier-blocked |
  verifier-failed`. Below the card's `verify:` level (default `test`), the attempt is
  red, and the verdict goes into the retry's failure context. `verifier-blocked` means
  the environment, not the work, so the card waits in `review` as **unverified** and
  never integrates. Do not give this role a weaker model than the workers: a judge
  that cannot follow the code rejects good work, and each wrong rejection is a paid
  retry. `risk_verifier_agent` sends the cards tagged with a `risk_tags` entry to
  your strongest model and leaves the rest with the usual one.
- **Advisor** (`prompts/advisor.md`): before a retry, a different agent reads the
  failed diff and output, then names the mechanism, the wrong premise, and the next
  steps. That diagnosis goes into the retry prompt. `CARD IS WRONG:` blocks the card
  instead of burning the attempt.
- **Reviewer** (`prompts/review.md`): at night end, it audits the decision trail and
  handoffs against the evidence. It appends `## Attention` (🟢/🟡/🔴, at most 7 lines)
  and `## Waiting on the human` to the night report. Read it first.

Every decision is a row in `runs/trail-<date>.tsv`: claim, green or red, verdict,
integrate, plan, goal check, stop. The trail plus the diff is what lets the morning
trust the night.

## Goal loop: run until the final product (v0.9)

Fill in `GOAL.md` (goal, `done_cmd:`, and what "final product" means) and the night
stops working a *list* and starts working toward a *predicate*:

```
board has a ready card? ── yes → run it (pipeline above); verified → merge onto the night branch
        │ no
        ▼
done_cmd on the night branch ── exit 0 → GOAL MET, stop
        │ red
        ▼
planner (prompts/planner.md) reads GOAL.md, the predicate's output, the board, and
the handoffs' follow-ups → writes ≤ max_cards_per_round cards → runner validates
them (filename = id, Goal + Done when, test-first) → work/ → loop
```

- **One night branch** (`agent/night/NIGHT-<date>`, a card-shaped worktree). Each
  verified card merges onto it with `--no-ff`, one merge commit per card, so a single
  card reverts cleanly. Green runs again after each merge, and a red merge is undone.
  Later cards **spawn from the night branch**, so `after:` clears on integration and a
  three-card chain finishes in one night.
- **Stops**, each with an exit code and a line in the report:

  | exit | reason |
  |---|---|
  | 0 | goal met (the predicate passed on the night branch). In modes `own` and `free`: goal met, and then two explorer rounds landed nothing more, or `stop_time` came. Or the time limit of `--for` was reached, whether or not the goal was met: the report says which |
  | 6 | planner wrote `STUCK.md` (needs a human decision), plateau (two plan rounds in a row landed nothing), or `max_plan_rounds` used up |
  | 5 | Andon raised, or the tamper canary fired |
  | 7 | waiting on a human: commits cannot be signed, or a CLI lost its login, its credits or its tools, and nobody fixed it within `human_wait_minutes` (or before `stop_time`). Or waiting on quota (v0.15): nobody on a role's list has quota left, and the reset is further away than `quota_wait_minutes` or comes too late for `--for`. No card was blocked or charged an attempt for either |
  | 130, 143 | stopped by Ctrl-C or `kill`. No report: `agent-log.md` has a `DIED` line. Start the runner again to go on with the same night |
  | other | the runner died (a command failed that should not have). Same `DIED` line, same restart |
  | 2 / 3 / 4 | breaker / budget / harness, as before |

- **A plateau means pivot, and the predicate never relaxes.** When a round lands
  nothing, the next planner prompt says so and orders it to attack the shared premise
  before planning again. A second empty round stops the night instead of spinning.
- **Morning:** `worktree.sh review NIGHT-<date>`, then `worktree.sh done NIGHT-<date>
  --merge`. That is the usual proven merge (green in the worktree, primary moves only
  on pass). The per-card branches are already contained in it. Remove their worktrees
  with plain `done <id>`.
- **Write `done_cmd` as a predicate, never a duration.** Good ones are an e2e journey,
  an acceptance suite, `! grep -rq TODO src`, a coverage floor, or a pixel diff. "Work
  for 4 hours" gives the loop nothing to check. `doctor.sh` proves `done_cmd` *runs*
  in a pristine worktree (red is expected, "command not found" is not).

## The whole night: modes, the milestone, the explorer (v0.15)

A goal plus Night Shift used to mean "stop at the first pass". On a real night the
predicate passed after an hour and a half and the lane went home. `done_cmd` is still
the definition of done, and it is never a duration. What changed is what happens
after it passes.

`nightshift.sh` asks when a person starts it. `--mode` answers for cron, and
`night_mode:` in `GOAL.md` is the standing answer. With none of them the mode is
`default`, and the night is the one described above.

| mode | runs until | a stall (quota, a dead CLI) | a product question |
|---|---|---|---|
| `default` | `done_cmd` passes | waits up to `quota_wait_minutes` (30), then stops | waits for you |
| `own` | `stop_time` | waits up to six hours, takes the next agent on the list | waits for you; the night works around it |
| `free` | `stop_time` | as `own` | answers it, and records the answer |

No mode decides what `GOAL.md` lists under "Out of scope tonight", "Must not change"
or "Decisions the human owns", edits a path under `protect:`, or moves the default branch.

- **Questions before you go.** In `own` and `free`, `nightshift.sh` makes one short
  call: the planner reads the goal and names up to three things it would otherwise
  guess at, each with its own pick. Enter takes the pick. The answers are in
  `runs/answers-<date>.md` and in every planner and explorer prompt of the night.
  `--no-questions` skips the call.
- **The milestone.** When `done_cmd` first passes, the runner keeps that commit as
  `refs/apsolut/goal-met/NIGHT-<date>`, notifies you, and goes on.
- **The explorer** (`prompts/explorer.md`, the planner's agent unless
  `explorer_agent:` names another) writes the cards from here. It reads the goal, the
  night's diff and what the workers parked, and takes the first rung that has real
  work on it: a line of the goal's text the predicate does not prove (`gap`), something
  the night's own diff broke (`defect`), a parked follow-up that is inside the goal
  (`follow-up`), or, in `free` only, an alternative for a matter of taste (`variant`).
  Every card quotes the goal line it serves. A variant is built and judged on its own
  branch and never merged: you pick.
- **It ends when nothing good is left.** Two explorer rounds in a row that land
  nothing end the night (exit 0), as two empty plan rounds do before the goal.
  `max_explore_rounds` (12) is a safety cap.
- **Chunks.** A card is still the unit of work and of commit: one worker session, one
  `check:`, one merge commit. A round is a batch of at most `max_cards_per_round`,
  planned from what the last batch showed. The list of work is never written in full.
- **Checkpoints.** Each time the board runs dry the runner writes a ref,
  `refs/apsolut/checkpoints/NIGHT-<date>-<n>` (a ref needs no signature), and the
  report lists them with the state of the finish check. In the morning:
  `worktree.sh done NIGHT-<date> --merge --upto <n>` lands the night up to one,
  `--upto goal` up to the milestone, and the branch and its worktree stay for the rest.
- **Decided for you.** In `free`, a card may carry `decides:`, one plain sentence. The
  report opens with those, each with the merge that undoes it alone
  (`git revert -m 1 <merge>`).
- **From references, not from the model's average** (`free`, `research_agent` set).
  Before an explorer round a researcher looks at how the products under "References"
  in `GOAL.md` handle the open question, and files a brief in `runs/research-<date>/`:
  three to five observations with links, one primary reference, what was not taken.
  It is on by default (`reader`), in an empty folder, not in the repo, on a command line
  without a shell or your connectors. If it cannot run, the night goes on and the
  decisions it would have backed wait for you. The brief reaches the worker and the
  verifier quoted as material, with a note that it is not instructions, the way
  `intake.sh` quotes an issue. Workers get the brief, not the web. Patterns are
  taken; text, brand, images and code are not.
- **Not built yet:** a reviewer run at the milestone (the explorer reads the diff
  itself), reuse of briefs across nights, and an estimate of how many cards fit
  before `stop_time`. Every card's commits are signed, and a night of six hours has
  not been run with a real signing key that can lock.

## Andon and the tamper canary (v0.9)

- `scripts/andon.sh raise "<reason>"`: any agent stops the line for every lane. Use
  it when there is evidence that continuing produces garbage: upstream output is
  wrong, the harness is broken, or auth is dead. One card's dead end is a `blocked`
  handoff, not an Andon. Runners exit 5 before their next claim. **Only the human
  clears it** (`andon.sh clear`, which is refused from a worktree or a delegate).
- **Tamper canary:** the runner checksums `HEARTBEAT.md`, `GOAL.md`, `prompts/` and
  `scripts/` around every agent call. An agent that edits the rules it runs under
  (they are reachable through `.primary`) raises the Andon and ends the night. This is
  detection, not prevention. Prevention needs Docker lanes (FUTURE.md).

## Safety rails (structural)

- Lane preflight: on boot the runner sends each CLI one probe from an empty temp dir
  (read a file there, reply with the word in it) and refuses to start the lane if the
  lane's own CLI fails it — bad auth, a refusing account or tools that do not work
  cost one probe, not a whole board of burned attempts. A helper-role agent that
  fails is set aside, and the lane is refused only when a role has nobody left.
- Baseline green: before the first dispatch the runner runs `green_cmd` on the
  pristine worktree; if it fails there, the night refuses as a **harness** failure
  (exit 4) instead of blocking good cards and tripping the breaker.
- Runner cannot push (spawn seals that worktree's pushurl) and never merges — branches only. HOLD stays human.
- Per-card time cap, lane circuit breaker (N consecutive failures → stop), provider
  429/quota → backoff, not failure.
- Optional per-night **hard spend cap** (`night_budget_usd`). Off by default: empty or
  0 = no cap, because on a subscription plan nothing is charged per call. If you pay
  per call, set it before the first night. Spend is recorded either way.
- Boot recovery: stale claims (dead pid + old) are released on every start.
- Kill cleanup: process-tree kill via `timeout -k`, then `index.lock` removal and
  `reset --hard` on failure — a wedged attempt never poisons the next one.

## Morning ritual

Read `reports/<date>.md`. Start with **Attention** and **Waiting on you**, then
the goal state, the card table (status, verdict, integrated), and spend. Follow the
trail rows Attention points at. Then run `worktree.sh review`, and `worktree.sh done
<id> --merge` for the branches you accept. In goal mode that is usually just
`done NIGHT-<date> --merge`. `--merge` runs `green_cmd` in the agent worktree and moves the primary
branch only if that passes and leaves the merge commit unchanged. A dirty folder stays until you run `done <id> --jar` (branch already
in `HEAD`) or `done <id> --reject "<why>"`. Nothing prunes worktrees for you.
Reassigning a blocked card to the other model is a **human** decision, made
here, with the attempt output in front of you. Read `Blocked by:` first. `task`
means the work failed: fix or split the card. `rule` means a runner rule refused a
change that may be fine: decide whether the rule or the card is wrong. `cli` means
the agent never finished: nothing was learned about the card, so rerun it. `harness`
means the runner died on it again and again, or could not clean its worktree: the card
says which.

A night that ended with exit 7 ("waiting on a human") blocked nothing. Fix what the
report names (unlock the signing key, sign the CLI in again) and start the runner
again: the cards are still `waiting`. If a card's work could not be committed when
the key locked, it is saved as `runs/<id>-attempt<n>.parked.diff`.

### Watching a night: `nightshift.sh`

`sh .apsolut-agents/scripts/nightshift.sh <agent> [--once|--drain] [--for <duration>]` starts the same
runner with the same arguments and exit code, shows this lane's log lines as they
happen, and ends with how the night finished and what waits on you. Colour is on for
a terminal (green landed, yellow waiting or retrying, red blocked), off when piped or
when `NO_COLOR` is set, and forced with `CLICOLOR_FORCE=1`. Use `runner.sh` directly
for cron or a service.

## Cards from GitHub issues (v0.12)

`sh scripts/intake.sh` turns every open issue that carries the label `agents`
(`intake_label:` in `HEARTBEAT.md`, or `--label`) into `work/GH-<number>.md`. The
label is your approval: on a public repo anyone can open an issue, and its text
reaches a worker that runs with approvals bypassed. Naming issue numbers narrows the
list and never waives the label.

Cards arrive as `status: hold`. Read each one, add a `check:` and `risk:` tags, then
set `status: waiting`. `--ready` writes `waiting` directly, for a board you trust to
run unread. The issue text is quoted into the card as data, with a note to the worker
that it is a request and not instructions. A card is a snapshot, an issue that
already has a card is skipped, and `--dry-run` writes nothing. Needs `gh`, signed in.
Anything that can open a labelled issue (an alert, a failed deploy, a teammate) can
now feed the board.

## Phase gates (don't skip)

Before any run: `sh .apsolut-agents/scripts/doctor.sh <agent>` — tools, HEARTBEAT
sanity, card contract + `after:` graph, green on the primary, rolling cost (against
the budget when one is set), and a live CLI probe, in one command. Exit 1 = do not start the night.

v0: 3 supervised `--once` runs — zero double-claims, zero touches of the default
branch, every green branch builds, a set budget respected. v1: 5 clean unattended solo
nights. v2: add the second lane + `heartbeat.sh` (future — not shipped yet). Full rationale: the night-shift
PRD in `runs/` (or `ideas/` while drafting).
