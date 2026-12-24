# Changelog

All notable changes to apsolut-agents. Pin a release with `install.sh --tag vX.Y.Z`;
upgrade an installed workspace with `sh .apsolut-agents/scripts/upgrade.sh`.

## v0.21.0 — 2026-12-24

### Added
- **Cold-walk check and coupling/legacy-path hints at setup.** `INSTALL.md` §1b adds a
  one-line `git log` churn command, the outside-consumer question, and a cold-session walk
  check; `PROJECT.md` and card `## Notes` placeholders prompt for coupled files and
  misleading legacy paths.
- **Local `keep-out.txt` leak guard in `tests/gate.sh`.** When `.apsolut/keep-out.txt`
  exists, `gate.sh` scans the repo and fails with `file:line` only (without printing the
  private word).

### Fixed
- **`INSTALL.md` §5 matched 32 of the 44 files in `template/`.** §5 now lists all 44
  files one to one, and `tests/gate.sh` (`s_inventory`) checks paths, header labels, and
  literal `scripts/*.sh` and `prompts/*.md` references on every commit. Fixed two dead
  pointers in `NIGHTSHIFT.md` and clarified in `prompts/README.md` which files `runner.sh`
  renders into night prompts.
- **Explorer `serves:` accepted dropped negations and forbidden sections.** `xcard_ok`
  now matches normalized whole lines of `GOAL.md` (not substrings) and refuses lines from
  `Out of scope tonight` and `Decisions the human owns`.
- **Explorer `refs:` accepted missing observations and truncated long briefs.** In mode
  `free` with a researcher set, every `refs:` entry on a deciding card must resolve to a
  numbered observation with a source link under `## Observations`; cited observations past
  line 60 are delivered in full to the worker and verifier; and a later research round on
  the same night cannot overwrite an already-filed brief.

### Changed
- **Retired the user-facing tier model.** The full `.apsolut-agents/` folder is always
  installed and kept intact across upgrades (unopened docs, prompts, and scripts cost zero
  start-up tokens). Line-1/2 header markers remain in place so existing `upgrade.sh`
  installs upgrade cleanly.

## v0.20.0 — 2026-12-23

### Added
- **`--for <duration>`: a run with a time limit**, by day or by night (`runner.sh claude
  --for 90m`, also `45`, `2h`, `1h30m`; `nightshift.sh` takes it too). It takes the place of
  `stop_time` and ends early when nothing is left to do. A card the limit cuts off is not
  charged an attempt, and the next run tells the worker where the unfinished work is. A
  card that is already green is still judged and merged, so a run can end a little later.
- The worker's prompt says how many minutes the call has.

### Fixed
- **Starting again on the same day after `done --reject` on the night crashed the runner.**
  The night now starts over from `HEAD`, and the rejected branch is kept under a ref.
- **Rejected work could come back.** A card left over from a rejected night still stood on
  that night's branch, and its merge brought the rejected commits into the next night.
- **A fix on the default branch did not reach a night that had landed nothing.** After a
  broken `green_cmd` was repaired, every restart that day failed the same way.
- **A second run on the same day inherited too much from the first:** used-up plan rounds,
  the milestone of an earlier `done_cmd`, a `STUCK` that was answered, and a leftover merge
  journal that could roll the new night branch back to an old commit. It also overwrote the
  first report, which is now kept as `reports/<date>-prev1.md`.
- **A second lane planned again over a full board.** A lane that waited while another one
  planned went straight on to plan a round of its own, with ready cards on the board. Seen
  three times in one real night. Now it looks at the board again first, and a goal-mode lane
  started with `--drain` stays while another lane still works or plans.
- **The plateau rule miscounted.** Each lane kept its own count, so several lanes together
  went on too long, and a lane's planner was not told what another lane's round came to. A
  planner that ran out of quota had one failed round counted twice, which ended the night
  before the next planner on the list was asked.
- **A verifier that hit a limit but exited 0 stopped the night.** Two such cards raised the
  Andon. It is now set aside like any other CLI that is out of quota.
- **A `#` inside quotes cut off a card's `check:`.** `grep -q "# Title" f` works now. Where a
  space comes before the `#` inside quotes, the card is refused with that reason before a
  model runs; it used to cost every attempt.
- A card refused at the start (no test named, or a check the shell cannot read) is always
  listed in the night report. An Andon after midnight goes into the trail of its own night.
- **A killed `delegate.sh` left its helper running, and `stop` missed `green_cmd`.** Stopping
  the supervisor freed the card while its helper went on working in the worktree, and
  `delegate.sh stop` during `green_cmd` left the check running. Both now stop the child
  before the card goes back to `waiting`.
- **`delegate.sh` and `worktree.sh done --merge` ran `green_cmd` with no time limit.** Both
  now enforce `check_timeout_minutes` (30 by default) and report a timeout apart from a
  failed check. `delegate.sh` also bounds salvage commits by `git_timeout_seconds` and
  refuses `--budget 0` or a fraction before touching the card.

### Changed
- In goal mode a card that a person holds as `writing`, with no lane or helper behind it, no
  longer keeps the night from planning.

## v0.19.2 — 2026-12-22

### Fixed
- **A worktree path with a space in it broke the worktree table in `STATUS.md`.**
- **A `\n` or `\t` in the goal text broke the night card,** for example `C:\new`. On Linux
  the same happened to a session-end summary and to one command in the night report.

## v0.19.1 — 2026-12-22

Bugs found by a review with Gemini Carbon, each reproduced before it was fixed.

### Fixed
- **`delegate.sh stop ../work` deleted the whole board.** stop now takes a card id and
  nothing else, only for a card `delegate.sh` gave out, and not from a helper.
- **A crash could cost files that were not committed yet.** A git lock left behind made the
  backup come out empty, and the clean-up then deleted the files. Nothing is cleaned up
  before it is saved; when saving fails the card is blocked and its worktree is left alone.
- **`worktree.sh done --reject` and `--jar` lost changed binary files and files with an
  accent in the name.** Both are kept now, and anything not copied is listed.
- **A rejected card could not be tried again.** It starts over; the commits you turned down
  are kept under `refs/apsolut/attempts/<id>-earlier<n>`.
- **`delegate.sh run` took cards on `hold`,** such as a GitHub issue nobody has read yet.
- **An Andon could be cleared, and issues taken in, from a subfolder of a helper's worktree.**
- **Helpers that finished together lost spend and could stop before their work was saved.**
- **A runner that was stopped went on until its agent was done.** Ctrl-C and TERM now stop
  the agent, then the runner. On Windows a program that the agent's CLI started itself may
  still outlive it, as with a timeout.
- **Mode free on Windows: the researcher could not save its briefs,** because its prompt
  named a `/tmp/...` folder.

### Changed
- `PROTOCOL.md` and `DELEGATION.md` no longer say to push when green: the human asks for it,
  or `PROJECT.md` allows it. `NIGHTSHIFT.md` no longer promises that human gates from
  `PROJECT.md` are checked at night: `protect:` does that.


## v0.19.0 — 2026-12-22

### Added
- **Command Code as an agent.** `cmd_commandcode` in `template/HEARTBEAT.md`; copy the line
  and `prompt_commandcode: stdin` into yours. The scripts know its usage limits, an account
  without credits and its turn limit, and keep its empty taste file out of your commits.
  Checked with one real card through `delegate.sh`; not yet in a night, nor as main agent.

### Changed
- **Night reports have their own folder: `.apsolut-agents/reports/<date>.md`.** They were in
  `runs/`, among a hundred files that only agents need. Reports from before stay where they
  are. If a script of yours reads `runs/night-<date>.md`, change the path.

### Fixed
- **A test suite that was stopped kept running.** When the shell that started it was killed,
  the suite and its lanes ran on unseen. Now everything a suite started is stopped with it:
  on an interrupt, when a shell above it dies, and at a time limit (`SUITE_MINUTES`, three
  hours by default). Such a run is never green. This one is in `tests/` only.

## v0.18.0 — 2026-12-22

### Added
- **`worktree.sh loose`: what was started and not finished.** Files not committed, stashes,
  open worktrees, branches not merged, merged branches that can go, commits not pushed,
  cards that wait for a person, saved attempts. Oldest first, each with the command that
  closes it. It is asked of git each time and changes nothing. `status.sh` writes it into
  `STATUS.md`, `session-end.sh` prints it. Long-lived branches are never offered for
  deletion; name yours in `keep_branches:` (`HEARTBEAT.md` is yours, so copy the line from
  the template). A squash-merged branch still reads as not merged.

## v0.17.2 — 2026-12-22

### Fixed
- **A runner restarted on another night built on what a dead attempt had left.** The mark
  that says where an attempt started had the night's date in its name, so a restart more
  than 18 hours after the night began did not find it. The dead attempt's commits then
  passed as the starting point, and `protect:` and `forbid_added:` never looked at them.
  The mark now belongs to the card. A restart may therefore reset a worktree you worked in
  since; what was there is kept as described below.
- **A card that kills the runner was tried forever.** Such an attempt was never counted.
  The third death in a row now blocks the card (`Blocked by: harness`). A runner you stop
  yourself does not count.
- **A second interruption replaced what was kept of the first.** Each has its own number
  now: `refs/apsolut/attempts/<id>-interrupted<n>` and `runs/<id>-interrupted<n>.diff`.
- **A call that was cut off cost nothing in the ledger, and the next worker was not told.**
  It is booked on the night it ran in, at the fallback rate when the CLI printed no cost,
  and the prompt names what happened and where the unfinished work is.
- `delegate.sh` says so when it takes over a card with such leftovers, and builds on them.

## v0.17.1 — 2026-12-22

### Added
- **The night report names cards that took lines out of existing tests.** A loosened test
  can make wrong work look right. The card still lands; "Waiting on you" shows the files
  and the `git diff` to read. Imports and blank lines do not count. Tests are found by name: a `test`, `tests`, `spec`,
  `specs`, `__tests__` or `e2e` folder, `name.test.x`, `name_test.x`, `test_name.x`.

### Fixed
- **The gate judged each step by its last command only** (`tests/gate.sh`, for work on this
  repo and in CI). An installer that damaged a file passed. It also checks now that
  `--refresh` keeps the files that are yours. The code it had passed is green in the fixed gate.

## v0.17.0 — 2026-12-22

### Changed
- **The researcher is on by default, on a locked-down line of its own.** `research_agent:`
  ships as `reader`. `cmd_reader` runs Claude with no shell, no account connectors and
  file access only inside its own empty folder, because it reads pages anyone can write.
  It never waits for a human: what it may not do is refused at once. It still runs in mode
  `free` only. Needs a Claude Code that knows `--restricted` (checked on 2.1.354).
  `HEARTBEAT.md` is yours and no upgrade rewrites it: copy `research_agent:`,
  `prompt_reader:` and `cmd_reader:` from the template. `doctor.sh` warns about a
  researcher whose line is not locked down.
- **A night without a working researcher starts.** It was refused before. Now the
  decisions a brief would have backed wait for you, and the rest of the work goes on.

### Added
- **README: one sentence to say to your AI.** "All you need", near the top: a beginner
  asks an AI to set this up and needs no commands. Tried once with Claude Code in a small
  test project: it installed, filled in the settings, ran `doctor.sh` and started nothing.

## v0.16.1 — 2026-12-20

### Fixed
- **An empty account was read as something else.** "Out of credits" was unknown to the
  scripts. A helper lost a round to it: `delegate.sh` now answers `NO CREDITS`, counts no
  round, and says to use another helper or add credits. A night parked with the advice to
  sign in again: it now says to add credits.
- **A dead advisor or researcher was asked again and again.** One whose CLI fails and then
  fails the probe is set aside, and the next name on its list takes over.
- **Whether an agent may push was unclear.** "Do not push unless allowed" did not say by
  whom, and "committed is not done" read as a push to push: in the eval, Grok pushed twice
  without being asked, and wrote "push when green" into its own charter, which it reads at
  every start. The charter template no longer suggests it, an earlier "commit, push" does
  not count, and `doctor.sh` names a charter that says when to push. Now an agent pushes only when the human asked for it in that session
  or `PROJECT.md` says agents may. If yours should push on their own, write that there.
  Existing projects get the new text in their `CLAUDE.md` or `AGENTS.md` by deleting the
  old block and running `install.sh` with `--wire` again.

### Added
- `scripts/push-lock.sh on`: optional. Git then refuses every push from that clone while a
  HOLD is set. It never changes a pre-push hook you already have, and prints the line to
  add instead. A push nobody asked for, with no HOLD set, is not stopped by it.
- `tests/eval-rules.sh`: ten tasks that score whether an agent follows the written rules.

## v0.16.0 — 2026-12-20

The main agent, the session you sit in, can be Codex, Grok or Antigravity as well as
Claude Code. Each led a small throwaway project, headless, to find what was missing. No
attended session has been run with them yet. `tests/lead.sh` covers the fixes.

### Fixed
- **A helper could land a branch.** `worktree.sh done` now refuses a delegate or a night
  worker, also when its CLI did not pass the depth variable on.
- **A helper could hand work on.** The shipped `delegate_max_depth: 2` allowed it, against
  `DELEGATION.md`. `run` now refuses a helper whatever the key says; `0` still switches
  delegation off. If you relied on a second level, it is gone.
- **A helper that changed nothing was reported green.** The verdict is now `empty` and the
  card goes back to `waiting`, or to `review` for a research card (`spike: true`).
- **Long cards did not reach Grok and Antigravity on Windows.** The pointer named a Git Bash
  path they cannot open. The card and the previous round's output are now copied into the
  helper's worktree.
- **`session-end.sh` dropped a second agent's heading** and reported success; on a fresh
  install the example heading swallowed the first one. `--commit` on a gitignored
  workspace says so and no longer fails.
- **`--detach` could start nothing and say "detached"** in a shell without `nohup`, such as
  the `sh` that ships inside Grok. `run` now refuses and names the shell to use.
- **A helper that hit a session or usage limit lost a round.** `delegate.sh` now uses the
  night runner's rule, and a helper stopped by our own timeout is never called throttled.

### Changed
- **Less to read at the start of a session.** The block for `CLAUDE.md`/`AGENTS.md`, the
  workspace `README.md`, `PROJECT.md` and `PROJECT_STATE.md` are about half as long. The
  README is a map now; details stay in the file each row names. `tests/gate.sh` fails when
  they grow past a limit. Your own `PROJECT.md` and `PROJECT_STATE.md` are not touched, and
  `--wire` says how to get the shorter block.
- **Rules are repeated where they apply.** `delegate.sh` says to read the diff when a helper
  is green, and `session-end.sh` to start the next task in a fresh session.
- **`--wire` gives every CLI the block.** It adds an `AGENTS.md` when you have only a
  `CLAUDE.md`, uses `.claude/CLAUDE.md` if that is yours, keeps Windows line ends, and
  writes the block once where one file imports the other. Your own text is never touched.
- The block tells helpers to skip it, and says which `sh` to use on Windows. Projects wired
  earlier keep the old block: run `--wire` again and it says how to update.
- **You choose where worktrees go:** `worktree_dir` in `HEARTBEAT.md`. New installs use
  `../_worktrees`, one folder next to your projects. An upgrade does not touch your
  `HEARTBEAT.md`: add the line yourself, or they stay directly next to the project. A
  folder inside the project is refused. `worktree.sh where` prints the folder, and
  `doctor.sh` lists worktrees that something else made.
- **A card with an empty goal is refused.** In the trials all three CLIs handed out a card
  with only its title filled in. `delegate.sh run` now says what is missing, and
  `doctor.sh` warns about such cards before a night.
- **Private files in worktrees, off by default:** `worktree_include` in `HEARTBEAT.md`
  names a list of ignored files, like `.env`, to copy into each new worktree. Claude
  Code's `.worktreeinclude` works as that list.
- **Who lands a branch** is one rule now: you, or the main agent while you are there.
- `DELEGATION.md §0`: what each CLI needs before it leads, and how it waits for a helper.

## v0.15.0 — 2026-12-19

The night that keeps going. On the first real goal night (2026-11-14) the workers
needed 1 h 43 min for ten cards, and for about five of the nine hours no lane was
running: the verifier's model ran out of quota on the first card, and before that a
broken hook had ended the first start in eight minutes. Nothing here has run with
real models yet. `tests/long-night.sh` covers it against the fake agent (19
scenarios), and `tests/goal-loop.sh` still passes unchanged.

Merged to `main` before a real night has run on it. `install.sh` and `upgrade.sh` pull
`main`, so installed copies get it on their next upgrade. Run `doctor.sh` afterwards: a
`forbid_added:` pattern or `protect:` path that cannot be read now stops the night at the
start. To stay on the previous release, use `--tag v0.14.0`.

### Added
- **Night modes.** `nightshift.sh` asks how the night should run when a person starts
  it with a goal set; `--mode default|own|free` answers for cron, and `night_mode:` in
  `GOAL.md` is the standing answer. `default` is the night as it was. `own` runs to
  `stop_time`: when `done_cmd` passes it keeps that commit as a milestone
  (`refs/apsolut/goal-met/NIGHT-<date>`) and goes on. `free` does the same and answers
  product questions itself. No mode touches "Out of scope tonight", "Must not change",
  "Decisions the human owns", a `protect:` path or the default branch.
- **Questions before you go.** In `own` and `free`, `nightshift.sh` makes one short
  call (`prompts/questions.md`): up to three things the planner would otherwise guess
  at, each with its own pick. Enter takes the pick. Answers go to
  `runs/answers-<date>.md` and into every planner and explorer prompt.
  `--no-questions` skips it. With no terminal nothing is asked.
- **The explorer** (`prompts/explorer.md`, `explorer_agent:`, `max_explore_rounds:`).
  Past the milestone it writes the cards, one round of at most `max_cards_per_round`
  at a time: a line of the goal's text the predicate does not prove, something the
  night's own diff broke, a parked follow-up inside the goal, or (mode `free`) a
  variant for a matter of taste. Every card quotes the `GOAL.md` line it serves in
  `serves:`, and the runner refuses a card that quotes nothing in the file. Two
  rounds in a row that land nothing end the night.
- **The predicate is a ratchet past the goal.** A card that lands after the milestone
  must leave `done_cmd` green on the night branch, or its merge is undone.
- **Checkpoints.** Each time the board runs dry the runner writes
  `refs/apsolut/checkpoints/NIGHT-<date>-<n>` and the report lists them.
  `worktree.sh done NIGHT-<date> --merge --upto <n>` lands the night up to one, and
  `--upto goal` up to the milestone. The branch and its worktree stay for the rest.
- **Decided for you.** In mode `free` a card may carry `decides:`. The report opens
  with those, each with the merge commit that undoes it alone. A variant
  (`rung: variant`) is built and judged on its own branch and never merged.
- **Research before a decision** (`research_agent:` in `HEARTBEAT.md`,
  `prompts/researcher.md`, a "References" list in `GOAL.md`, `max_research_rounds:`).
  In mode `free` a researcher looks at how the named products handle an open
  question and files a brief with links in `runs/research-<date>/`. A card that
  decides must cite a brief in `refs:`; one that cites none is refused and its
  decision becomes a question in the report. A brief with no source link is thrown
  away. The researcher runs in an empty folder, and the worker and the verifier get
  the brief quoted as material, with a note that it is not instructions.
- **A helper role is a list.** `verifier_agent: a b` (and `risk_verifier_agent`,
  `advisor_agent`, `review_agent`, `planner_agent`, `explorer_agent`,
  `research_agent`). A CLI that is out of quota or throttled is set aside for as long
  as it says, and the next name does the same job on the same card. A failed call's
  output is kept as `runs/<id>-verify<n>-<agent>.out`.
- **`quota_wait_minutes`.** With nobody left on a role's list the lane sleeps until
  the first agent is due back, when that is inside the wait and before `stop_time`,
  and then judges the same green attempt. Empty = 30 minutes in mode `default`, six
  hours in `own` and `free`. Otherwise the night ends with exit 7, "waiting on quota":
  the card goes back to `waiting` with its attempt returned.
- `doctor.sh <agent>` prints the quota buckets of an `agy` lane (`/usage`: no model
  call) and warns about one at 10% or less. It checks every name on a role's list,
  the night mode, and warns about mode `free` with no `research_agent`.
- `tests/long-night.sh` (`ONLY="L2 L4"` runs the named scenarios) and `tests/lib.sh`,
  the fixture helpers both suites share.
- `tests/gate.sh`: what "green" means for this repo, in one script that CI runs too.
  `--full` adds the four suites. Its last line names what did not run.
- `tests/planted-faults.sh`: eleven prepared changes to one small project, nine of
  them wrong, each with the same confident handoff. `planted-faults.tsv` says which
  guard has to catch which. CI holds the script guards to it. With `VERIFIER_CMD` it
  scores a real verifier on the ones no script can see.
- `NIGHTSHIFT.md`: "What a green night proves, and what it does not".

### Fixed
- **Guards that could not look read as clean.** With a broken `forbid_added:` pattern,
  or a `git diff` or `git status` that failed, the checks for protected paths,
  forbidden patches, changed files and the tamper canary passed. They now fail.
  `worktree.sh done` counted an unreadable worktree as clean and could remove it.
  `delegate.sh` could report green for work that was never committed.
- **A `check:` that timed out before the change counted as red,** and so as proof that
  the test was real. It now blocks the card. After the change, a check that timed out
  or could not run says so in the reason.
- **Two lanes could own one lock on Ubuntu 26.04.** Its `mkdir` (uutils 0.8.0) can tell
  two processes that each made the same folder: 290 of 2000 tries with four racing.
  Claims, the lane check and the night-branch lock rested on it, and a lane died with
  exit 255. The owner is now whoever creates the `pid` file.
- **Work a git hook refused to commit could read as green.** The checks ran on the files
  and the commit did not have them. The attempt is now red and the work is kept.
- **`partial` was ignored.** A worker could report half a card and have it land. It is
  now a red attempt.
- The test suites: an unknown `ONLY=` name, a run with no checks and a full run with
  fewer checks than expected ended in success. They fail, and a partial run says so.

### Changed
- **An upgrade can stop a night that used to start.** A `forbid_added:` pattern or a
  `protect:` path that git or grep cannot read was skipped in silence and is now
  refused at the start. Run `doctor.sh` after upgrading: it names the line.
- **The preflight probe needs a tool call.** It used to ask for the word `ok`. It now
  asks the CLI to read a file and reply with the word in it. A CLI whose tools all
  fail (on 2026-11-14 a hook answered every tool call with invalid JSON) is refused
  before any card. `doctor.sh` sends the same probe, and fails where it used to warn.
- **A helper agent that fails the preflight is set aside, not fatal,** while its role
  has another name. The lane is refused when its own CLI fails, or a role has nobody.
- **A worker that changes nothing and writes no handoff is probed** before the card
  pays for it. A CLI that fails the probe parks the lane (exit 7 after
  `human_wait_minutes`) and the attempt is returned; one that passes makes the
  attempt red with `Blocked by: cli`, not `task`.
- **A planner call that leaves nothing is probed** before the empty round counts
  toward the plateau. A CLI that fails is set aside and the round is not counted.
- **Quota is a wait, not a failure.** The runner reads the wait a CLI names
  (`Resets in 4h28m30s`, `try again at 3:04 PM`, `resets 3:45pm`). A worker whose CLI
  names more than fifteen minutes goes back on the board without a backoff or an
  attempt, and the lane waits or ends as above. A throttled verifier no longer counts
  toward the Andon: that fires only when a verifier ran and gave no verdict twice in
  a row. A throttled planner is set aside instead of sleeping fifteen minutes.
- "quota reached", "usage limit", "session limit", "weekly limit" and "resource
  exhausted" in the last lines of a failed call now read as a provider throttle.
- The worker prompt says not to investigate what is outside the card, not only to
  keep it out of the diff. The planner prompt labels the workers' follow-ups as
  observations, not requests.
- CI runs on pushes to `edge` as well as `main`, and runs `tests/long-night.sh`.

### Not in this version
- A reviewer run at the milestone: the explorer reads the night's diff itself.
- Reuse of research briefs across nights, and an estimate of how many cards fit
  before `stop_time`.
- From `FUTURE.md`, still parked: `files:` enforcement, the follow-up ledger,
  a read fence for lane worktrees, janitor cards, `doctor.sh --suggest`, dates on
  narrative lines, the fresh-clone rule for cloud sessions, a board sorted by who
  acts next, and byte caps on the session-start files.

## v0.14.0 — 2026-11-13

Spend caps are off by default. This is run on subscription plans, where nothing is
charged per call: a dollar cap protects nothing there, and it can end a night or
refuse a delegation that was going well.

### Changed
- **`night_budget_usd` and `delegate_budget_usd` are empty in the template, and empty
  means no cap.** Before, an empty or missing key fell back to $100 a night and $25 a
  day of delegation. A night now ends on `stop_time`, the circuit breaker, the Andon
  or an empty board. Spend is still recorded in `runs/.spend-<date>` and printed in
  the report, as `spend: $4.20 (no cap)`.
- **`0` means no cap too.** Before, `night_budget_usd: 0` ended the night before its
  first card (exit 3) and `delegate_budget_usd: 0` refused every dispatch.
  `delegate_budget_usd: 0` switches the cap off for delegation even while the night
  has one; left empty it still follows `night_budget_usd`.
- **An installed `HEARTBEAT.md` is not rewritten**, so a workspace that says
  `night_budget_usd: 100` keeps its cap. To switch it off, empty the value or set
  `0`. To switch a cap on, set a number above zero: that is the whole option, and
  it is then the same hard stop as before (exit 3, `reason: budget`).
- With no cap set, `$APSOLUT_CALL_BUDGET_USD` is `1000000.00`, so a `cmd_` line that
  passes it on (`claude --max-budget-usd $APSOLUT_CALL_BUDGET_USD`, the default line)
  keeps working and never trips. Checked against claude 2.1.323. `call_budget_usd`
  still caps one call by itself.
- `doctor.sh`: the warning about a Claude line without `--max-budget-usd` only
  appears when a cap is set. With no night cap it prints a `note` (not counted) that
  says so and how to set one, and no longer warns "no spend history yet".
- README: a caution block at the top says the caps are off and how to switch one on,
  and a short "Spend caps" section lists the three keys.

### Fixed
- **`status.sh` died on a project's eighth decision**, and `session-end.sh` with it
  (exit 1, facts and board not regenerated). It worked out the next decision id with
  the shell, and to the shell `008` and `009` are bad octal numbers; `010` counted as
  eight, so the board would have said `D-009` after `D-010`. Leading zeros now come
  off first. Found here, on this repo's own D-008.

### Tests
- `tests/goal-loop.sh`: scenario 30. A cap that is set still ends the night and still
  refuses a dispatch; an empty key and `0` do neither; the `cmd_` line gets a number
  either way. 8 of its 12 checks fail on v0.13.2.
- Scenario 31: `status.sh` and `session-end.sh` with D-008 and D-010 in the decisions
  file. 3 of its 4 checks fail on v0.13.2.

## v0.13.2 — 2026-11-12

A stability release. It comes from one audit of `main`: a stress test of two lanes
started in the same moment, and two independent Codex reviews (the whole runner, then
the other scripts). Nothing new to configure.

### Fixed
- **Two lanes started together in goal mode: the second one died.** Both saw "no
  night yet"; the one that waited for the lock opened the night branch again and
  stopped on "a branch named ... already exists" (exit 255, no report). It happened
  in 4 of 4 stress rounds. The whole of the night's set-up now runs under the lock.
- **Stopping a runner did not stop it.** On Ctrl-C or `kill` the runner released its
  claim and its lane, then carried on with the night. INT and TERM now end it (exit
  130 or 143) once the command it is waiting for returns.
- **A lane that died was silent.** Only a normal end writes a report, so a runner
  that stopped any other way left nothing. It now writes a `DIED` line to
  `agent-log.md`, notifies, and leaves its ending for another lane's report.
  `nightshift.sh` shows it in red and no longer presents an older report as this
  night's.
- **A runner that stopped during a merge left the night branch and the card half
  done.** The tip before a merge is now on disk (`runs/.integrating-<date>`) until the
  merge is rolled back or the card is marked integrated; the next start, or the next lane to merge, rolls it
  back. The card stays `writing` until its merge is decided, so it returns to the
  board. An interrupted attempt restarts from where it began; what it had done is kept at
  `refs/apsolut/attempts/<id>-interrupted` and `runs/<id>-interrupted.diff`. Before, a card with a `check:`
  came back as "check already passes" and was blocked.
- **A refused merge that could not be rolled back stayed on the night branch.** The
  rollback is retried, checked on the files as well as the tip, and raises the Andon
  if the branch is still wrong.
- **The runner's own signed commits and merges had no time limit.** A signing program
  waiting for a human held the lane for ever; only the check before each card was
  bounded. They now run under `git_timeout_seconds` (default 300) and the lane parks.
- **A folder that could not be deleted ended the lane (Windows).** A folder cannot be
  removed while a process a CLI left behind is still inside it. Verifier evidence,
  role output and the reviewer's snapshot are now cleaned up without ending the lane.
- Smaller, all in `runner.sh`:
  - a lock whose holder died could spin without pause or limit;
  - the spend ledger's mutex could loop for ever;
  - the notification call had no timeout;
  - the login probe read its answer through a pipe a leftover child could hold open;
  - `card_timeout_minutes: 0` (and the helper and check limits) meant "no limit";
  - the start-up recovery reset a card to `waiting` even when the dead runner had
    already marked it `review` or `blocked`;
  - a planner card could be claimed by another lane while it was still being
    rewritten.
- `worktree.sh done`: a worktree folder still open in an editor or terminal stopped
  the command after the merge had landed, before the card was updated. It now warns
  and finishes.
- `worktree.sh`, `status.sh`: cards with Windows line endings are read the way
  `runner.sh` reads them. (Git Bash's awk already hides the difference; Linux, macOS
  and WSL do not.)
- `install.sh`, `upgrade.sh`: downloads have a time limit, and the clean-up leaves its
  temporary folder before deleting it.
- `delegate.sh`: a claim folder that cannot be deleted no longer leaves the claim
  marked as released while it still exists.

### Tests
- `tests/goal-loop.sh`: scenarios 27 (a role leaves an undeletable folder), 28 (a
  runner stopped in the middle of a merge, then restarted), 29 (a card with Windows
  line endings). 27 and 28 fail on v0.13.1 and pass here.
- The fixes were then reviewed by Codex as a diff. Its eight findings (an accepted
  merge undone by a journal that could not be deleted, unsaved work lost on restart,
  a rollback that passed with dirty files, a copied-or-not file deleted anyway, and
  four smaller ones) are fixed in this release too.
- `tests/stress-two-lanes.sh` (new, four rounds in CI): two lanes started together on
  four cards, with the end-of-night state checked after each round. Ten rounds
  locally: on v0.13.1 every goal round lost a lane; on v0.13.2 ten of ten are clean.

### Known, not fixed
- A TERM is acted on when the running CLI call returns, which can be as long as the
  card's time cap.
- `delegate.sh` and `worktree.sh done` run `green_cmd` with no time limit.
- A killed `delegate.sh` supervisor can release its claim while its agent runs on.
- A reset that fails in a card worktree is ignored, so a retry can start dirty.
- `worktree.sh --jar` and `--reject` archive no binary changes, no untracked file
  over 1 MiB and no ignored files.
- Parking and the git time limit have only been tested with a fake signing program.

## v0.13.1 — 2026-11-12

### Changed
- **`--strict-mcp-config` is off the default `cmd_claude` line again.** v0.13.0 made
  it the default; that restricted workers that are otherwise run with every
  permission. Workers now start with everything the CLI has, and the flag is the
  documented way to lock a night down. If you copied the v0.13.0 line and want
  full access, remove the flag.
- `doctor.sh` no longer warns about a Claude line without the flag. It prints a
  `note` (not counted) saying the worker has full access and how to lock it down,
  and an `ok` when the flag is present.

### Fixed
- **Two lanes no longer overwrite each other's night report.** Each lane used to
  write the whole `runs/night-<date>.md`, so the last one to finish erased how the
  other ended, including a "Lane parked" line. The report is now rebuilt from every
  lane's result: one `Ended:` line per lane, and each parked lane listed under
  "Waiting on you". A single-lane report is unchanged.
- **The morning reviewer runs once per night**, from the last lane to finish. Two
  lanes ending close together used to write the same review files at once.
- Found by an independent Codex review of the runner, all fixed:
  - **The morning reviewer could erase a card another lane had just landed.** It
    worked inside the night worktree and reset it afterwards. It now reads a
    detached snapshot, as the planner does, and leaves nothing behind there.
  - **A signing key that locked just before the merge into the night branch** was
    counted as a merge conflict and cost the card an attempt. The lane now parks and
    the attempt is returned.
  - Two lanes finishing in the same moment could trip over one temp file while
    updating the night card, or each see the other as still running so that neither
    ran the reviewer or closed the night.
  - A lane that could not take the report lock released the other lane's lock.
- `tests/goal-loop.sh`: scenarios 25 and 26, and a check that the reviewer's
  snapshot is removed. The same-moment races have no test.

## v0.13.0 — 2026-11-11

A night no longer dies waiting for a human. Before this, a credential prompt sat
until the card's time cap, and a locked signing key or a signed-out CLI failed every
card in turn until the circuit breaker ended the night.

### Added
- **Nothing waits at a prompt.** `runner.sh` and `delegate.sh` export
  `GIT_TERMINAL_PROMPT=0`, `GCM_INTERACTIVE=never` and `GH_PROMPT_DISABLED=1` for
  every worker, role and check.
- **A human problem parks the lane.** The runner makes a signed test commit object
  before opening the night and before every card, and probes the CLI after a failed
  worker or verifier call. If commits cannot be signed or the CLI no longer answers,
  the card goes back to `waiting` with its attempt returned and the lane waits:
  `human_wait_minutes` (default 60) in steps of `park_poll_seconds` (default 300),
  or until `stop_time`. Then it ends with the new **exit 7** and a "Lane parked"
  line under "Waiting on you". It does not count toward the breaker. Work that
  could not be committed is saved as `runs/<id>-attempt<n>.parked.diff`.
- **`scripts/nightshift.sh`**: `runner.sh` with a live, coloured view of the lane
  and a closing summary. Same arguments and exit code. `doctor.sh` output is
  coloured too. Colour is off when piped or with `NO_COLOR`, forced with
  `CLICOLOR_FORCE=1`.
- **`doctor.sh` `[unattended]`**: proves a commit can be signed without a prompt and
  reports whether `gh` is signed in.

### Changed
- **Leaner default command lines**, each measured with a one-word prompt:
  - `cmd_claude` now has `--strict-mcp-config`: 42,000 → 33,600 tokens of start-up
    context, and a bypassed worker can no longer call the signed-in account's MCP
    servers and connectors. Cards that need a project server add
    `--mcp-config .mcp.json`.
  - `cmd_grok` is prefixed with `GROK_CLAUDE_*_ENABLED=0`: Grok stops loading your
    Claude Code MCP servers, hooks, skills, rules and agents (21,200 → 18,800).
  - Codex (`--ignore-user-config`) and Antigravity (`--disable-slash-commands`)
    showed no gain and are unchanged.
- `doctor.sh` reads the binary of a `cmd_` line past any `VAR=value` prefix, and
  warns about a Grok line without the prefix.
- A signed-out verifier parks the lane. It used to count as `verifier-blocked`, and
  two in a row raised the Andon.

### Fixed
- **The runner crashed when the verifier's CLI exited non-zero** for any reason
  other than a provider throttle: an assignment inherited the failed status of a
  command substitution under `set -e`. The lane ended with no report. The verdict
  is now `verifier-blocked`, as designed.

### Verified
- Antigravity 1.5.5 still reports its own timeout the way the runner expects
  (exit 3, `"finished_reason":"print_timeout"`): checked with a real call.
- `tests/goal-loop.sh`: six new scenarios (19–24).
- Two real lanes at once, through `nightshift.sh` and the new command lines, on a
  throwaway repo: a Claude worker and a Grok worker took one card each, Codex
  verified both, both landed first attempt. Seen there and not fixed: both lanes
  write the same `runs/night-<date>.md`, so the lane that ends last overwrites the
  other's report (the trail and the cards keep both).

### Upgrading
`HEARTBEAT.md` is yours and is not rewritten. The parking behaviour and the
no-prompt switches work with no change. To get the leaner lines, copy `cmd_claude`
and `cmd_grok` from `template/HEARTBEAT.md`; `doctor.sh` warns until you do.
`human_wait_minutes` and `park_poll_seconds` are optional.

### Docs
The README now shows a recording (`docs/demo/night.gif`) of the morning after the
first real-model goal-loop night, and `docs/demo/night-report.md` holds that night's
report and decision trail. The night ran on 2026-11-11 on a throwaway `todo-cli`
repository: Claude Code as worker and planner, Codex as verifier and reviewer, two
hand-written cards, one planner round, three cards verified, goal met in about eight
minutes. `docs/demo/night.tape` regenerates the recording. On Windows VHS starts
WSL's bash, and the tape's hidden first block handles that.

No script changed.

## v0.12.0 — 2026-11-11

Four ideas taken from a public build of the same pattern (ZazenCodes, "Build a Better
Software Factory with Claude Code", 2026-11-09), each fitted to what the runner
already enforces. Its auto-merge approver and its model-as-orchestrator were not
taken: the default branch never moves on its own here, and `runner.sh` is the
deterministic version of that orchestrator.

### Added
- **Risk picks the judge.** `risk_tags` and `risk_verifier_agent` in `HEARTBEAT.md`.
  A card whose `risk:` list holds one of the tags is judged by the risk verifier
  (else the usual one). In goal mode, with no verifier at all, it never integrates on
  its `check:` alone: it waits in `review` as `risk-unverified`. The tag is read from
  the card snapshot, so a worker cannot drop it. The planner is told to tag its cards.
  Empty `risk_tags` (every upgraded workspace) changes nothing.
- **`Blocked by: task | rule | cli`** on every blocked card, in the log line and in
  the night report. `task`: the work failed. `rule`: a runner rule refused a change
  that may be fine (`protect:`, `forbid_added`, the call budget, the test-first
  gate). `cli`: the agent CLI failed or was cut off, so nothing was learned.
- **`scripts/intake.sh`.** Open GitHub issues carrying a label (default `agents`)
  become `work/GH-<n>.md`. Drafts land on `hold` for you to read and release;
  `--ready` writes `waiting`. The issue text is quoted as data and cannot close the
  frontmatter or forge a card section. A delegate or a spawned worktree is refused.
  Needs `gh`.
- **`doctor.sh` warns about a weak verifier**: a small-model name (`haiku`, `mini`,
  `flash`, …) on the verifier's `cmd_` line while another lane runs without one. A
  judge that cannot follow the code rejects good work, and each wrong rejection is a
  paid retry. It also checks `risk_verifier_agent` and reports who judges risky cards.

### Docs
`INSTALL.md` now lists every script and `GOAL.md` and `prompts/` in "What's in the
box" (doctor, andon, trail and intake were missing). `NIGHTSHIFT.md`, `PLAYBOOK.md`,
`DELEGATION.md`, `prompts/README.md`, `runs/README.md` and both READMEs describe risk
routing, `Blocked by:` and issue intake.

The root `README.md` was rebuilt around a first screen for newcomers: one promise, a
quickstart, a diagram of a night, a sample night report (`docs/sample-night-report.md`)
and a "why this, and not" section. The per-version paragraphs moved here. A VHS script
(`docs/demo/night.tape`) is ready for a demo recording; it is not recorded yet,
because it needs a real-model night.

### Upgrading
Nothing changes until you add `risk_tags:` to your `HEARTBEAT.md` (the template now
ships `api-contract schema pii money`). `intake_label:` is optional (default
`agents`). Blocked notes gain one line.

Tests: `tests/goal-loop.sh` 64/64 (three new scenarios, `tests/fake-gh.sh` stands in
for GitHub). `intake.sh` has not been run against a live repository's issues.

## v0.11.0 — 2026-11-10

Lane caps for CLIs that grew their own agents. claude, codex, grok and agy now ship
native subagents, goal loops and spend or time flags. Claude, Grok and agy each judged
six proposals against the code; four shipped, with their corrections, and every CLI
behaviour below was checked with a real call first. Record:
`.apsolut-agents/runs/2026-11-10-lane-caps-consult.md`.

### Fixed
- **Exit 0 was read as "finished".** A CLI can exit 0 without completing its turn:
  grok with a tool it could not get approved (`"stopReason":"cancelled"`), agy with
  `"denied_actions"`, any CLI with `is_error:true`. The runner sent that to
  `green_cmd`, and in plain board mode with no verifier a card that did nothing went
  to `review`. It is now a red attempt. The preflight probe, `doctor.sh` and
  `delegate.sh` read the same signals.
- **A CLI's own timeout was a generic failure.** agy's `"finished_reason":
  "print_timeout"` (exit 3) now reads as a timeout: "the card is probably too big".

### Added
- **A per-call budget.** `call_budget_usd`, never more than what is left of the
  night, is exported to every `cmd_` line as `$APSOLUT_CALL_BUDGET_USD`, with
  `$APSOLUT_CALL_MINUTES` and `$APSOLUT_SOFT_TIMEOUT_MIN`. `claude --max-budget-usd`
  takes the first, `agy --print-timeout` the last. `night_budget_usd` was only
  checked between cards. A worker that hits the cap is blocked, not retried: a retry
  at the same size pays the cap twice. claude checks its cap between turns, so one
  call can still pass it by a turn.
- **Lanes do not fan out by themselves.** New default `cmd_` lines switch off native
  subagents: `claude --disallowedTools Agent,Task`, `grok --no-subagents`, `codex
  --disable multi_agent`. agy has no flag for it.
- **A Codex lane.** `cmd_codex: codex exec … --json -` with `prompt_codex: stdin`.
- **Per-agent cost rates.** `cost_fallback_usd_<agent>` and
  `cost_per_minute_usd_<agent>`, for the CLIs that print no cost (codex, agy).
- **`doctor.sh` reads the `cmd_` lines.** `HEARTBEAT.md` is yours and no upgrade
  rewrites it, so doctor warns about a line that lacks the flags above and about a
  headless claude that can reach the signed-in account's MCP servers and connectors
  (`--strict-mcp-config`). It fails a line whose last flag takes a list (`claude
  --disallowedTools X "<prompt>"` would swallow the prompt) and one that uses an
  unknown `$APSOLUT_` variable.

### Upgrading
`upgrade.sh` does not touch your `HEARTBEAT.md`. Run `doctor.sh`, then copy the
`cmd_` lines you use from `template/HEARTBEAT.md`. The claude line needs
`prompt_claude: stdin` beside it.

### Not shipped
Native sandboxes (2 for, 1 against: a sandbox limited to the worktree blocks the
worker's commit) and schema-enforced output (0 for, 3 against). Reasons in `FUTURE.md`.

Tests: `tests/goal-loop.sh` 48/48 (three new scenarios). All four `cmd_` lines
answer a live `doctor.sh` probe. Not yet run against a real model night.

## v0.10.0 — 2026-11-10

Hardening from a blind four-model review. Claude, Codex, Grok and agy each read v0.9
and the Cursor plugins on their own. All four said to keep apsolut-agents as the
engine (the plugins only drive Cursor's own agents and cannot run Claude Code, Grok,
Codex and agy against each other), and to move every rule a script can check out of
the prompts and into `runner.sh`. Every item below was flagged by at least two
reviewers and checked against the code first.

### Fixed
- **False throttles.** Any output that mentioned "rate limit" or "Internal Server
  Error" (a card about rate limiting, a test log) was read as a provider throttle:
  the work was reset, no attempt was counted, no spend was charged, and the loop
  repeated until stop time. Now only a failed call (non-zero exit or `is_error`)
  can be a throttle, judged on its last 40 lines. Every call is charged, and after
  `max_backoffs_per_card` (3) throttles the card counts the attempt. `delegate.sh`
  gets the same detection fix (a failed call, judged on its last lines); its
  rounds are still not charged on a throttle.
- **Stranded cards.** A card that conflicted with the night branch, or went red
  there after the merge, used to stay in `review` and never landed, and its
  dependents never ran. "Merges are tasks": it is now a red attempt, and every
  attempt starts from the current night tip.
- **Prompts too long for the command line.** The rendered prompt went through argv
  despite the code comment. Retries and planner rounds outgrow Windows' 8–32 KB
  command-line limit, so the CLI failed before the model ran. New:
  `prompt_<agent>: stdin`; otherwise argv up to `prompt_arg_max_bytes` (6000), then
  a one-line pointer to the prompt file.
- **The planner prompt contradicted goal mode.** It said `after:` never gives code
  visibility, which is wrong on the night branch, so planners merged dependent work
  into oversized cards. The rule is rewritten.
- **`--once` was not one pass.** It ran the whole board. `--once` is now exactly one
  card, and the old behaviour is `--drain`.
- **Verifier evidence was deleted** as soon as its verdict was read. It now moves
  to `runs/evidence/<id>-verify<n>/`.
- **The planner could erase a merge.** It ran in the night worktree without the
  integration lock, and its "undo stray edits" reset could wipe another lane's
  integration. It now plans in a detached snapshot.
- **A verdict was thrown away when tests left untracked files** (coverage,
  `.tsbuildinfo`, sqlite). The read-only check now compares HEAD and tracked
  files only.
- **The handoff parser** read only the first line under the exact heading. It now
  accepts `## Status: blocked`, bold text, bullets and fences. A handoff printed as
  the final message is recovered, and a synthetic handoff carries the output tail.
- A restart after midnight opened a new night from `main` and reset the budget.
  `runs/.night-current` now keeps the night for 18 h. Attempt counters are per night.
- A timed-out run was charged the $2 fallback. It is now charged at least
  `cost_per_minute_usd` × minutes. Lanes now share the spend ledger under a lock.
- `stop_time` at 12:00 or later never fired. `CARD IS WRONG:` matched anywhere in
  the advisor's text, even when quoted. The test-first gate matched words like
  "latest". When the runner detects a red, the worker's notes are no longer shown
  as "Would unblock".

- Second review round (Codex and Grok on this diff) found seven more, fixed before
  release. The preflight probe now uses the lane's own prompt transport, so
  `prompt_<agent>: stdin` CLIs can start. The card snapshot is kept across retries
  (it used to be retaken on each claim, so attempt 1 could weaken attempt 2's
  contract) and dropped when the card blocks. `protect:` globs reach git literally
  instead of being expanded by the shell. The night file records its start time
  portably (`date -r` differs on macOS), and the last lane out closes it. A handoff
  printed inside a JSON envelope is recovered. The card's `check:` runs again on
  the merge candidate. The prompt pointer names a copy inside the cwd
  (`.apsolut-out/prompt.md`), because a native Windows CLI cannot open an MSYS
  `/c/...` path written in a sentence. Integration accepts untracked green output.
  "not blocked" no longer reads as `blocked` (the token must be the first word).
  A timeout is never a throttle. `doctor.sh` fails a `setup_cmd` that edits tracked
  files.

### Added
- **`protect:`** (HEARTBEAT and GOAL.md): git pathspecs no card may change, meaning
  the predicate's tests, the green script and CI config. A card diff touching one is
  red, and a night whose diff touches one cannot meet the goal. The card is
  snapshotted at claim, so a worker editing its own `verify:` or Done-when changes
  nothing.
- **`check:` on cards.** The runner runs it before the change (it must fail, or the
  card is refused) and after (it must pass). Planner cards must carry one. In goal
  mode with no verifier, only cards whose check passed integrate; the rest wait as
  `unverified`.
- **`forbid_added:`**: added diff lines matching it (`.skip(`, `.only(`,
  `@ts-ignore`, `eslint-disable`, …) turn the attempt red.
- **`setup_cmd:`** runs once per fresh worktree (cards and the night branch),
  outside the attempt clock. `doctor.sh` proves it in a pristine worktree.
- **`check_timeout_minutes:`** (30) caps setup, green, check and done_cmd.
- Roles write into `<worktree>/.apsolut-out/` (git-excluded), so CLIs sandboxed to
  their cwd can report. The runner collects the files into `runs/`.
- Worker prompts carry the handoffs of their `after:` cards. Retry and advisor
  context is ordered reason, verdict, handoff, output, then the diff.
- Two `verifier-blocked` verdicts in a row raise the Andon.
- Planner cards are normalised: `owner: any`, no pinned branch, `after:` must
  name known cards, no `spike: true`.
- `doctor.sh` now fails when `timeout` is not GNU and when `done_cmd` already
  passes, warns when `protect:` is empty, and runs `setup_cmd`. The runner refuses
  a non-GNU `timeout` at boot.
- `tests/goal-loop.sh` grows from 28 to 43 checks across 12 scenarios: false
  throttles, pointer and stdin prompts, protected paths, forbidden patches, check
  before and after, no-verifier goal mode, `--once`, and handoffs printed to stdout.

## v0.9.0 — 2026-11-09

The goal loop. A night can now run until a checkable "final product" predicate
passes, not just until the card list is empty. Patterns adapted from the Cursor
plugin set (pstack, orchestrate, advisor, thermos, dyl-stack, agent-compatibility,
pr-review-canvas; MIT). Credits and mapping: `template/prompts/README.md`.

### Added
- **`GOAL.md`** (instance): `goal:`, `done_cmd:` (the finish predicate),
  `verify_level:`, `max_plan_rounds:`, `max_cards_per_round:`, `planner_agent:`, and
  prose for what the final product means, what is out of scope, and what must not
  change. While `done_cmd:` is empty, the runner behaves as before.
- **Goal loop in `runner.sh`.** Verified cards merge onto one night branch
  (`agent/night/NIGHT-<date>`, a card-shaped worktree) with `--no-ff`, and green runs
  again after each merge. Later cards spawn from that branch, so `after:` clears on
  integration. When the board runs dry, `done_cmd` runs on the night branch. If it is
  red, a planner writes the next cards, the runner validates them, and the loop
  continues. Stops: goal met (0); STUCK, plateau (two rounds land nothing) or rounds
  used up (6); Andon or tamper (5). The default branch never moves. In the morning,
  `worktree.sh done NIGHT-<date> --merge` lands the night as one proven merge.
- **Role prompts** in `prompts/` (worker, verifier, planner, advisor, review), rendered
  through files, so a card or diff of any size or byte content survives.
- **Structured handoffs** (`runs/handoffs/<id>-attempt<n>.md`: Status, Root cause,
  What I did, Verification, Notes, Suggested follow-ups). A missing handoff gets a
  synthetic one naming the failure mode. `Status: blocked` blocks at once, with no
  retry burned.
- **Independent verifier** (`verifier_agent:`): read-only (HEAD and `git status` are
  checked, and edits are reset). It returns a verdict on the ladder `live-verified |
  test-verified | typecheck-only | verifier-blocked | verifier-failed`. Below the
  card's `verify:` level, the attempt is red, and the verdict goes into the retry
  context. `verifier-blocked` waits in review as unverified and never integrates.
- **Advisor** (`advisor_agent:`): before a retry, a second model diagnoses the failed
  attempt, and its diagnosis goes into the retry prompt. `CARD IS WRONG:` blocks
  instead of retrying.
- **Morning reviewer** (`review_agent:`): audits the trail at night end and appends
  `## Attention` (🟢/🟡/🔴) and `## Waiting on the human` to the night report.
- **Decision trail** `runs/trail-<date>.tsv` (one row per decision) and
  `scripts/trail.sh`.
- **`scripts/andon.sh raise|clear|status`**: any agent stops every lane, and only the
  human clears it. `status.sh` and `doctor.sh` flag it.
- **Tamper canary**: `HEARTBEAT.md`, `GOAL.md`, `prompts/` and `scripts/` are
  checksummed around every agent call. A change raises the Andon and ends the night.
- `worktree.sh spawn <agent> <id> --base <ref>`.
- `doctor.sh [goal loop]` checks the Andon, prompts, and role `cmd_` lines. It warns
  on no verifier or a same-lane verifier, validates `GOAL.md`, and proves `done_cmd`
  runs in a pristine worktree.
- `tests/goal-loop.sh` + `tests/fake-agent.sh` run seven end-to-end scenarios
  (goal met via a planner round, verifier reject + advisor retry, Andon, tamper,
  STUCK, agent dead end, plain mode unchanged) against a scripted fake CLI. Wired
  into CI as `goal-loop`.

### Changed
- The night report now has Goal, a card table with verdict and integration columns,
  Waiting on you, the trail pointer and Attention.
- The lane preflight probes every role CLI, not only the lane's own.
- Night agents run with `APSOLUT_AGENT_DEPTH=1`.
- The card template gains `verify:`, `verified:` and `integrated:`. HEARTBEAT gains
  `verifier_agent:`, `advisor_agent:`, `review_agent:`, `verify_level:` and
  `helper_timeout_minutes:`. Existing `HEARTBEAT.md` files are instance files, so
  `upgrade.sh` keeps them. Add the keys by hand to switch roles on.

## v0.8.2 — 2026-10-24

`done --merge` refuses a check that changes the merge it just proved.

### Changed
- After `green_cmd` exits 0, the agent worktree must still be on that merge
  commit, with no staged, unstaged, or new non-ignored files. Ignored output
  such as `node_modules` is allowed. A fixer (`lint --fix`, `prettier --write`)
  now refuses the merge instead of landing a different tree. The same check
  runs before `green_cmd`, so `done --merge --jar` cannot carry uncommitted
  files into the result. The primary branch is not moved. Stray edits are
  copied to `runs/<id>-merge-stray.diff`.
- `worktree.sh review <id>` prints a committed-tree conflict preview. The
  all-sibling list does not. A clean preview is not `green_cmd`. A configured
  custom merge driver skips the preview, because merge-tree can run it. The
  preview may write an unreferenced tree object; it changes no ref, index, or
  file.
- `WORKTREES.md` says a dev server needs an explicit port and must not fall
  back to another one.

## v0.8.1 — 2026-10-24

`done --merge` no longer lands the merge on the primary branch and hopes.

### Changed
- `worktree.sh done --merge` detaches the agent worktree at the primary commit,
  merges the agent branch there, and runs `green_cmd` in that directory. The
  primary branch fast-forwards to that commit only when the check passes. A red
  check leaves the primary branch unmoved, returns the worktree to its branch,
  and keeps the commit at `refs/apsolut/merges/<id>`. The agent worktree is used
  because it already has `node_modules` / `.venv`. A fresh worktree does not.
- `WORKTREES.md` notes what a worktree does not isolate: installs, ports, the
  local database, and the shared files that belong on the `PROJECT.md` hot-files
  list (route table, `.env.example`, migrations directory, dependency manifest).

## v0.8.0 — 2026-10-24

Morning cleanup stays human. The runner still does not delete worktrees.

### Added
- `worktree.sh review` — read-only packet per sibling worktree: ahead/behind,
  whether the branch is already in `HEAD`, dirty count, size, and the exact
  `done` command. `review <id>` adds card status, diffstat, and the output tail.
  `session-end.sh` runs it when a secondary worktree is still open.
- `worktree.sh done --jar` and `done --reject "<why>"` — a person can remove a
  dirty worktree after `runs/evidence/<id>/` is written. `--reject` also appends
  `runs/verdicts-YYYY-MM.md` and sets the card to `abandoned`. Plain `done`
  still refuses a dirty tree and now prints the paths. The branch is kept unless
  `--merge` was passed.
- Every `done` appends a verdict line (`merged`, `removed`, `jar`, `rejected`).
  The log says `MERGED` only when a merge happened.
- **Push seal at spawn.** `worktree.sh spawn` sets `extensions.worktreeConfig`
  and `git config --worktree remote.<name>.pushurl no_push://refused` for each
  remote. The primary checkout's push URL is not changed.

### Fixed
- `doctor.sh` fails a `HEARTBEAT.md` `cmd_` line that contains `--bare`.
  `claude --bare` ignores the signed-in claude.ai account, so a runner or
  delegate exits "Not logged in" while an interactive terminal is signed in.
  Noted in `HEARTBEAT.md` and `DELEGATION.md`.

## v0.7.1 — 2026-08-11

Field incident: green_cmd used a relative path to an untracked helper — it passed
on the primary but failed in every worktree (cwd = worktree; worktrees contain
only tracked files), blocking good cards and tripping the breaker.

### Added
- `runner.sh` **baseline green**: green runs once on the pristine worktree before
  the first dispatch; failure ends the night as a HARNESS failure (exit 4) with
  no cards charged — harness breakage no longer reads as cards failing.
- `doctor.sh` proves green inside a throwaway worktree (not just the primary),
  warns when a card's `files:` entries exist but are untracked/gitignored, and
  flags cards missing required frontmatter keys.

### Fixed
- `worktree.sh` `fm_set` now inserts missing frontmatter keys instead of silently
  dropping the value — spawn on a hand-written card without `branch:`/`worktree:`
  keys used to record nothing, making the runner refuse the card.
- HEARTBEAT.md and NIGHTSHIFT.md now state the contract where it bites: green and
  card inputs live in the worktree, which contains only tracked files.

## v0.7.0 — 2026-08-11

### Added
- **`scripts/doctor.sh [agent ...]`** — one-command workspace preflight: tools,
  HEARTBEAT sanity (incl. non-numeric key detection), card contract + `after:`
  graph (missing deps, cycles, overnight-unreachable), stale claims, `green_cmd`
  on the primary, rolling cost vs budget, and opt-in live CLI probes. Exit 1 on
  any failure. (Field report 2026-08-11 — "highest-leverage next feature".)
- **Failure-context retries** (`runner.sh`): a red attempt's diff + output tail
  is saved to `runs/<id>-attempt<N>.fail` and fed into the next attempt's prompt
  — retries are no longer blind.
- **Evidence refs** (`runner.sh`): every reset pins the salvaged attempt under
  `refs/apsolut/attempts/<id>-<n>` (gc-proof); the throttle-backoff path now
  salvage-commits before resetting, so a 429 never destroys uncommitted work.
- SPDX license headers in every script; LICENSE shipped inside the payload;
  `FUTURE.md` ideas parking lot.

### Changed
- Default `night_budget_usd` raised from 25 to 100 (HEARTBEAT template + runner
  fallback).

## v0.6.0 — 2026-08-11

### Added
- **Agent-drives-agent delegation (Tier 2):** `scripts/delegate.sh` (run / status /
  tail / stop, rounds, spend ledger shared with the night runner) + `DELEGATION.md`.
- **Lane preflight probe:** `runner.sh` sends the CLI one "reply ok" probe from an
  empty temp dir on boot and refuses the lane if it fails — bad auth or a refusing
  account costs one probe, not a board of burned attempts.
- **Card filename contract enforced:** a card's filename must be exactly `<id>.md`;
  the runner refuses the lane on mismatch, `delegate.sh run` refuses the card, and
  `status.sh` warns. (A mismatch used to half-work, then silently miss downstream.)
- `status.sh` warns when a waiting card's `after:` can never clear overnight
  (deps only clear on merge).
- Green output stamps the exact commit (`green_cmd @ <sha>`) in delegate/runner output.
- `template/.gitattributes` (`*.sh text eol=lf`) so installed scripts survive
  Windows checkouts with `core.autocrlf=true`.
- LICENSE (MIT), this changelog, and CI (shellcheck + installer smoke test).

### Fixed
- `install.sh` exited 1 after a fully successful `--wire` run.
- `install.sh` piped via curl no longer trusts a foreign `template/` directory in the
  target project as the payload; the installer body is also `main()`-wrapped so a
  truncated download executes nothing.
- `delegate.sh stop` killed the supervisor before the agent CLI, orphaning a
  bypass-permissions agent; the parent's cleanup also deleted the stop flag mid-stop.
- `upgrade.sh` overwrote its own file while executing; it now re-execs a temp copy.
- Provider-throttle detection false-positived on commit SHAs containing 429/50x and
  on ordinary "server error" app output — and then reset real work at 3am.
- `status.sh` reported the log template's own example line as the last session token.

## v0.5.0 — 2026-07-29

- Drop-in distribution: self-bootstrapping `install.sh` (`curl | sh`, `--wire`,
  `--tag`, `--dry-run`, `--refresh`), in-payload `scripts/upgrade.sh`, VERSION
  stamping, `kind=doc|instance|generated` refresh rules.
- Night Shift v0 (`runner.sh`, `HEARTBEAT.md`, `NIGHTSHIFT.md`), git-worktree
  multiplexing (`worktree.sh`, `WORKTREES.md`), status board and session-end
  automation — the pre-distribution history lives in git.
