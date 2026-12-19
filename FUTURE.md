# FUTURE — ideas parking lot

Crazy-but-plausible ideas for making the agents faster, safer, kinder, and smarter.
This file is **not protocol**: nothing here is promised, enforced, or even
necessarily good. The promotion path is idea → work card (or `DECISIONS.md` entry)
→ code; ideas graduate when a real run produces the scar or the second data point
that justifies them. Backlog with evidence attached lives in
`.apsolut-agents/runs/2026-08-11-field-report-and-pre-merge-review.md`.

Provenance: seeded 2026-08-11 from the night-shift field report, then extended by
a 4-agent fan-out (throughput / containment / human-experience / memory lenses),
each agent reasoning over the scripts before proposing.

## Standing constraint (not an idea — do not "fix" this)

**Agents never delete worktree folders.** The runner and delegate leave every
worktree and branch alive for morning review; the only deletion path is a human
invoking `worktree.sh done` (and even that refuses paths not matching
`*-wt-*`). Plain `done` still refuses a dirty tree. `done --jar` and
`done --reject "<why>"` (v0.8.0) may remove a dirty tree only after writing
`runs/evidence/<id>/`, and `--reject` also appends `runs/verdicts-YYYY-MM.md`.
Nothing in the runner or delegate calls them. Auto-cleanup is still refused:
a worktree is the evidence of what a bypass-permissions agent did. `worktree.sh
review` is the read-only list that makes the human step obvious.

## The big one: Docker-isolated lanes

Run a whole lane (or every lane) inside a container. Everything that is forbidden
on the host because the blast radius is your machine becomes cheap inside:

- **Aggressive cleanup becomes safe** — prune worktrees, delete branches, rearrange
  the checkout, `git gc`, wipe scratch dirs: the container is the sacrifice zone,
  and the host keeps the only durable copy (a bare repo mounted read-only, or a
  push-gateway remote the container can push branches to but never force-push).
- **Real resource caps** — CPU/RAM/disk quotas per lane instead of trusting a
  timeout; a runaway build can't take the laptop down at 3am.
- **Network policy as config** — default-deny egress with an allowlist (provider
  APIs, package registries); an agent that decides to `curl` something weird gets
  a connection refused instead of a security incident.
- **Reproducible lane env** — the image pins toolchain + CLI versions, so "works
  in the lane" means the same thing every night and on every machine.
- **Disposable acceptance tests** — chaos-test runner.sh/delegate.sh against a
  containerized fake repo on every CI run, including kill/-9 and disk-full cases
  we currently only reason about.

Sketch: `Dockerfile.lane` + `lane.sh <agent>` wrapper (docker run with the mounts
and caps from HEARTBEAT keys like `lane_image:`, `lane_memory:`, `lane_net:`).
Keeps the no-daemon soul — the container lives exactly as long as the lane does.

## Faster

- **Overnight branch stacking** — shipped in v0.9.0 for goal mode, as the night
  integration branch instead of per-card stacks. `worktree.sh spawn --base`
  spawns every card from `agent/night/NIGHT-<date>`, verified cards merge onto it,
  and `after:` clears on integration. Plain board mode is unchanged (`after:` still
  clears only on merge). Still open: per-card `stack: true` outside goal mode.
- **Warm worktree seeding** — every spawn pays the full `npm ci` / first-build tax
  inside the card's own time cap. A `seed_dirs:` HEARTBEAT key: when a sibling
  `*-wt-*` worktree already has the artifact dirs (`node_modules/`, `target/`,
  `.venv/`), `worktree.sh spawn` hardlink-copies them (`cp -al`) — N installs
  become 1, and every card gets its whole 45 minutes back. First step: the
  `cp -al` fast path in spawn.
- **Wide lane** — one runner holds `lane_width: K` cards in flight (claim → spawn
  → dispatch backgrounded, harvest loop collects finishes). The `mkdir claims/`
  mutex and worktree isolation already make this collision-safe; what serializes
  the night is only the shape of the `while` loop. Breaker + budget checks move
  to the harvest loop. First step: extract the card body into a function and run
  two instances in a supervised `--once` pass. (Independently validated 2026:
  Claude Code Agent Teams converged on the same shape — lead + shared task list +
  self-claiming teammates.)
- **Tiered green** — optional `green_fast_cmd:` (lint + targeted tests, seconds)
  runs before the full suite; fast-fail skips straight to retry with the fast
  output as context. Full `green_cmd` remains the only path to `status: review` —
  the tier only short-circuits red, never softens green. First step: one `if` in
  the verdict block, key absent = current behavior.
- **Warm lanes / session reuse** — today every card pays cold-start (CLI boot,
  repo discovery, context ingestion). Keep one session per lane alive across
  cards, or exploit provider prompt-caching by keeping the boilerplate prefix
  (rules + PROJECT.md) byte-identical across dispatches.
- **Speculative duel** — dispatch the same card to two models in two worktrees,
  first green branch wins, loser is killed and its round refunded. Costs ~2× per
  card, buys the best-of-both quality and a live capability benchmark for free.
- **Single-branch merge gate** — shipped in v0.8.1. `done --merge` builds the
  merge inside the agent worktree, runs `green_cmd` there, and fast-forwards the
  primary branch only if it passes. A fresh worktree is not used (no installs).
  The primary branch is never reset.
- **Candidate freeze** — shipped in v0.8.2. `green_cmd` must leave the merge
  commit unchanged, or the primary branch stays put. `review <id>` prints
  committed-tree conflict paths. A clean preview is not `green_cmd`.
- **Morning merge-train** — take the accepted branches in dependency order,
  rebase each onto the accumulating result, re-run green per step, stop on the
  first conflict for the human. Turns N manual merges into one supervised pass.
- **Multi-lane scheduler** — claude + grok lanes concurrently with per-lane
  budget slices (the claim mutex already makes this collision-safe; missing is a
  combined report and a shared breaker).
- **Pre-card budget gate** — refuse to start a card when remaining budget is
  below the rolling per-card average (kills the overshoot-by-one-card gap).

## Safer (containment & audit)

- **Structural no-push** — shipped in v0.8.0. `worktree.sh spawn` sets
  `extensions.worktreeConfig` and then `git config --worktree remote.<name>.pushurl
  no_push://refused` for every remote. The primary checkout is not sealed.
  The prompt still says do not push.
- **Round-boundary tamper canary** — runner half shipped in v0.9.0: `runner.sh`
  checksums HEARTBEAT.md, GOAL.md, prompts/ and scripts/ around every agent call.
  A mismatch raises the Andon (exit 5). Not covered: the spend file, claims/ and
  the log (lanes legitimately write them), and `delegate.sh` rounds. Original note:
  the caps and ledgers are plain files a
  bypass delegate can rewrite via `.primary` (HEARTBEAT.md, spend file, claims/,
  its own card, the log). Prevention needs Docker; detection needs a checksum:
  snapshot sha256s at dispatch, re-verify after the round, diff the log for
  anything beyond the script's own appends — mismatch → verdict `TAMPERED`, card
  blocked, branch quarantined unmerged. First step: hash HEARTBEAT.md + the spend
  file around the `wait` in delegate.sh and refuse a green verdict on mismatch.
- **Un-spoofable throttle + cost accounting** — the THROTTLED carve-out and the
  cost parser both grep the delegate's own stdout: printing "too many requests"
  buys a free un-charged retry, and the last `total_cost_usd` match wins, so a
  printed fake undercuts the ledger. Accept THROTTLED only from the CLI's JSON
  envelope or near-empty output, take the max cost match, and cap free rollbacks
  per card per day. First step: a `.throttled-<id>` rollback counter (cap 3/day)
  around the existing grep.
- **Depth check from geometry, not env** — `APSOLUT_AGENT_DEPTH` dies with an
  env-scrubbing CLI, and a delegate can invoke the primary's delegate.sh by path.
  Backstop: refuse `run` when the caller's cwd sits inside a `*-wt-*` worktree —
  the naming convention already encodes "you are a delegate" on disk, where no
  CLI can scrub it. First step: one `case "$(pwd)"` refusal at the top of run.

## Kinder to the human

- **Card scaffolder (`card.sh new <id>`)** — the filename=`id:` invariant already
  cost a full night; every current rail is a refusal after the typo. A script
  that copies `_TEMPLATE.md` to `work/<id>.md` with `id:` stamped, suggests the
  next id, and prints the `after:` overnight warning inline makes the mistake
  unmakeable instead of merely detectable. First step: copy + `sed` the id line +
  refuse existing ids.
- **Night ticker** — `notify()` fires only on blocked cards and night end, so the
  $29.12-on-$25 overshoot and $6–10 real card costs were morning surprises. Ping
  at each card completion: `<id> green|red, $X/$CAP, N cards left` — one glance
  at 3am says whether the night is worth its budget. First step: one `notify`
  line after the green/red decision.
- **Morning triage walker (`worktree.sh review <id>`)** — first step shipped in
  v0.8.0: a read-only block per sibling (ahead/behind, contained in HEAD, dirty
  count, size, exact `done` command). `review <id>` adds card status, diffstat,
  and the output tail. Still not built: green-stamp and spend on the same page.
- **Upgrade aftercare report** — two documented silent drifts (stale wired
  CLAUDE.md block; new HEARTBEAT keys never appearing in `kind=instance` files)
  are both mechanically detectable via the markers and the `key:` format.
  upgrade.sh should end every run printing "snippet drift: yes/no" and "HEARTBEAT
  keys you're missing: …". First step: diff the between-markers block against
  fresh CLAUDE-SNIPPET.md and WARN on mismatch.
- **`--rewire`** — the wired block is machine-bounded by begin/end markers, so an
  explicit opt-in flag can replace only the content between them — never anything
  outside — removing the last manual step in INSTALL.md §6 while default behavior
  stays untouched. First step: replace-between-markers mode behind a flag +
  `--dry-run` print of the swap.

## Smarter

- **Refusal/infra classifier** — `is_error:true` + near-zero output tokens ≈
  infrastructure, not work: trip the breaker instead of burning attempts across
  the board. (One field incident; needs a second data point.)
- **Learned card sizing** — mine `runs/.spend-*` and attempt outputs into a
  rolling cost/duration model per risk tag; use it for the budget gate above and
  to flag "this card is 3× your usual scope" at write time.
- **Card auto-generation** — (issues: shipped in v0.12 as `intake.sh`; a failing CI
  run is still open) turn a failing CI run or an issue into a draft card
  (goal + failing test pre-filled, `spike:` guessed) for the human to approve at
  evening card-writing time.
- **Cross-night distillation** — a session that reads the last N night reports +
  run outputs and proposes updates to PROJECT.md hot-files/gotchas, so lessons
  stop living only in `runs/` archaeology. (Caveat from 2026 field data:
  LLM-generated agent-memory files measurably reduce success rates vs
  human-curated ones — the human-approves gate is load-bearing, keep it.)
- **Model routing by risk tags** — (the verifier half shipped in v0.12 as
  `risk_tags` + `risk_verifier_agent`; routing the WORKER is still open) cards tagged `schema`/`money` go to the
  strongest model, `spike:` research cards to the cheapest; the roster table
  grows a routing column instead of a human deciding per card.
- **`files:` enforcement** — post-card diff of declared vs touched paths (both
  inputs already exist); deviation downgrades green → review-with-warning.
  (Field report F8.)
- **Per-card-start spend accrual** — write the fallback cost at claim time and
  true it up at completion, so mid-run `delegate.sh status` shows real spend and
  the overshoot window shrinks.
- **`refs:` card field (rich references)** — agents imitate a concrete artifact
  better than they parse a spec. A frontmatter list (an exemplar file, a commit
  that did something similar, a doc) that the runner inlines into the prompt as
  "imitate the shape of these" — vague cards produce less confident 3am garbage
  when they point at something real. Pure frontmatter + prompt assembly. First
  step: `refs:` in `_TEMPLATE.md` + a cat/log of each listed path into the
  dispatch prompt. (From the rules→judgement / rich-references agent-design
  slide, 2026-08-11.)

## Compounding memory

- **Verdict ledger** — first step shipped in v0.8.0. Every `worktree.sh done`
  appends `runs/verdicts-YYYY-MM.md` (`merged`, `removed`, `jar`, `rejected`).
  `--reject "<why>"` archives `runs/evidence/<id>/` first, then removes the
  worktree and sets the card `abandoned`. The branch is kept. Risk tags and a
  per-agent green-and-merged rate are not derived yet.
- **Scar injection at dispatch** — cards declare `files:` and `risk:`; decisions
  declare "applies to"; a `GOTCHAS.md` of `glob: one-line lesson` entries closes
  the triangle. At dispatch the runner greps GOTCHAS + DECISIONS for lines whose
  globs/tags intersect the card's and prepends the ≤10 matches to the prompt —
  the 3am agent gets exactly the lessons about the files it is touching,
  mechanically. Capture is human/foreman; replay is grep. First step:
  `delegate.sh run --note` also appends the note to GOTCHAS.md keyed by the
  card's globs.
- **Prior-attempt feedback on re-dispatch** — retries within a night shipped
  (v0.7 failure context; v0.9 adds the verifier's verdict and an advisor's
  diagnosis). Still open: re-claiming a card blocked on an earlier night. Blocked notes already have a fixed
  shape "so scripts can aggregate it later" (PLAYBOOK §5), but a re-claimed card
  gets the same prompt it failed with and can repeat the identical dead end at
  full token cost. On retry or re-claim of a previously-blocked card, prepend the
  card's own `Attempted:/Failed because:` block as "previous attempt — do not
  repeat this approach". First step: include the blocked note in the retry
  prompt.
- **Evidence jar (second-data-point collector)** — half the deferred backlog is
  gated on "needs a second data point," yet kill-cleanup destroys the raw CLI
  output that *is* the data point (the throttle-regex corpus had to be built by
  hand). On every non-green terminal outcome, save the output tail to
  `runs/fixtures/<class>/<date>-<id>.txt` and let CI run the throttle/refusal
  regexes against the whole jar — every incident becomes a permanent regression
  test. Rules stay rule-based; the jar is how they earn their next rule. First
  step: copy the last 100 lines of attempt output into `runs/fixtures/` on
  non-green.
- **`recall` command** — knowledge survives (archive/, runs/, DECISIONS.md) but
  only for an agent that knows to grep four places; sessions re-ask questions the
  archive already answers. `recall.sh <topic>`: one grep sweep ranked decisions →
  verdicts → runs → log → archive, printed as file:line hits with a one-screen
  cap — the read-side twin of `status.sh`. First step: a 20-line script that
  greps the locations in fixed priority order.
- **Capture-time auto-memory** — the standing principle, stated once: every
  script that *learns* something records it as a side effect of running, never as
  someone's discipline. status.sh already does it for facts; the verdict ledger,
  GOTCHAS auto-append from `--note`, and the evidence jar are all instances. The
  next cheap one: the runner writes a one-line per-card history
  (`<date> attempt N verdict $cost`) into the card's own Notes at each terminal
  state, so a card carries its full biography. First step: one `printf >> card`
  in the runner's verdict block. (From the auto-memory agent-design slide,
  2026-08-11.)

## From the v0.9 goal loop (2026-11-09)

- **Goal mode for `delegate.sh`.** The attended path still has no handoff parsing,
  verifier, or trail. Reuse the runner's `p_render` and handoff helpers instead of a
  second copy.
- **Live verifier lane.** `live-verified` needs the project's control surface
  (dev server, browser, CLI) inside the verifier's worktree. Without Docker lanes
  that means ports, so serialize live verification with a mutex, as dyl-stack does
  for UI driving.
- **Cross-night goal memory.** A goal that takes three nights restarts its plan
  rounds each night. Carry `STUCK`, plateau premises and the last round's
  failures into the next night's first planner prompt.
- **Swarm verify for risky cards.** When cards are tagged `schema`/`api-contract`,
  run two verifiers on different models and integrate only on two passes (pstack
  autopilot-full). Cost is about 2×, so make it tag-gated, not default.

## From the v0.10 four-model review (2026-11-10) — raised, not shipped

Raised by the blind review (Claude, Codex, Grok, agy), left out of v0.10 on purpose.

- **Process-group containment.** `timeout` kills the CLI, not the dev server or test
  watcher it started. Under Git Bash, native children can outlive it and hold
  ports, so the next verifier comes back `verifier-blocked`. Needs `setsid`/process
  groups on POSIX and Job Objects on Windows. Docker lanes solve it outright.
- **Real isolation.** Worktrees plus a sealed pushurl do not stop a
  bypass-permission process from writing the primary checkout or shared git
  metadata. The tamper canary detects; it does not prevent. Same answer: Docker lanes.
- **A score ratchet.** An optional `score_cmd` that prints a number (acceptance
  tests passing, TODOs left). `integrate()` would refuse a merge that lowers it, and a
  flat score across rounds would define the plateau. Raised by three reviewers in
  three shapes (Claude's score, agy's metrics_cmd, Codex's measurements); needs one
  design.
- **Failure-mode routing.** A timeout should go back to the planner as "split
  <id>", not retry at the same size. A CLI or tool error should retry on a
  `fallback_agent` from another family (orchestrate's loop-hygiene). Today every
  red is the same retry.
- **A project control recipe for `live-verified`.** pstack's
  create-verification-skill: launch, readiness, drive, evidence, teardown. Without
  it, a generic verifier falls back to reading tests.
- **Advisor before the first "done" on risky cards**, not only after a failure
  (advisor's stop-hook checkpoint). Tag-gated, like swarm verify.
- **A stall detector.** Kill an attempt whose output has not grown and whose
  worktree has not changed for `stall_minutes`, instead of letting it burn the full
  card cap.
- **Disagreements, not adopted.** Claude would cut the advisor (fold it into a
  cross-model retry) and the plateau rule. Grok would cut the morning reviewer and
  `spike: true`. agy would remove plain board mode and always integrate. Each came
  from one reviewer only, so none changed.

## From the v0.11 three-model consult (2026-11-10) — raised, not shipped

Claude, Grok and agy judged six proposals against the code
(`.apsolut-agents/runs/2026-11-10-lane-caps-consult.md`). Four shipped in v0.11.
These did not.

- **Native sandboxes before Docker lanes (2 for, 1 against).** `codex exec -s
  workspace-write`, `grok --sandbox`, `agy --sandbox`. agy's objection is a fact
  about git: a worktree's `.git` is a file pointing at `<repo>/.git/worktrees/<name>`,
  and objects live in `<repo>/.git/objects`, so a sandbox limited to the worktree
  blocks the worker's own commit. The reviewer also reads the report, the trail and
  the repo outside its cwd. First step, if any: the read-only roles (verifier,
  advisor), with the git directory added as a second allowed path. Needs one trial
  per CLI on Windows. claude has no `--sandbox` flag.
- **Schema-enforced final output (0 for, 3 against). Do not re-raise without new
  facts.** The handoff is a file, and a file survives a timeout kill; `--json-schema`
  output exists only when the CLI finishes. One `cmd_` line serves every role and
  the preflight probe, which expects the word `ok`. The envelope differs per vendor
  and the scripts have no JSON parser.
- **A vendor-native goal loop (0 for, 3 against).** Claude `/goal` and workflows,
  Codex goals, Grok leader/worker and agy remote agents all keep author and judge
  inside one vendor. The runner's point is that the judge is a script and the
  verifier is another model family.
- **claude loads the signed-in account's MCP servers and claude.ai connectors in
  headless runs** (checked: 25+ servers in a `claude -p` init event, none with
  `--strict-mcp-config`). With permissions bypassed a worker can call them, and
  worktree isolation does not contain that. Raised by one reviewer, so it is a
  `doctor.sh` warning and a documented flag, not a default: the flag also drops a
  project `.mcp.json`.
- **agy has no flag to switch off its subagents or daemon tasks**, and it writes
  plans and scratch files under `~/.gemini/antigravity-cli/brain/<conversation>/`,
  outside the worktree. A handoff written there is never collected.
- **Does grok's `total_cost_usd` include its subagents' spend?** Unknown. v0.11
  switches them off, which avoids the question.
- **claude's result `subtype`** has more values than the runner reads
  (`error_during_execution`, `error_max_structured_output_retries`). They arrive
  with `is_error:true`, so they are red already; only the label is generic.
- **codex and agy print no cost.** v0.11 lets each have its own fallback and
  per-minute rate. Pricing from the token counts they do print would be exact.

## From the agent-distraction article and the Claude Projects docs (2026-11-19) — two lines shipped on `edge`, the rest raised

_On `edge` (v0.15.0): the worker rule now covers the detour, and the planner's digest
is labelled as observations. Everything else in this section is still an idea._

Two outside sources, read against the scripts: Google's "Agent Distraction"
(developers.googleblog.com/agent-distraction, 2026-11-06) and the Claude Code
Projects page (code.claude.com/docs/en/claude-projects). Nothing here has run. The
gaps were read from the code, not reproduced.

Gaps:

- **A fresh clone looks like the primary.** `.primary` is git-ignored, so a cloud
  session or a CI checkout has none, and `session-end.sh` treats that checkout as
  the primary. A cloud session that loads the wired snippet would append to
  `agent-log.md` and regenerate `PROJECT_STATE.md` and `STATUS.md` on its own PR
  branch, and two such PRs collide. First step: one snippet rule, "on a fresh clone
  or a PR branch the workspace is read-only; report through the PR".
- **The planner is fed every card's last handoff, not tonight's.** `handoff_digest`
  walks all of `work/`, and handoffs carry no date, so follow-ups from a card closed
  on an earlier night can come back as input. First step: a two-night scenario in
  `tests/goal-loop.sh` that proves or refutes it.
- **The worker rule guards the diff, not the detour.** "Stay inside the card" keeps
  other work out of the diff. In the article, most detours on open bugs edited
  nothing, and a detour session still took 70% more steps. First step: one more
  sentence in `prompts/worker.md`: do not investigate it either.
- **Nothing checks the session-start files for stale lines.** Found by hand on
  2026-11-19: a decision `Status:` that still said "not committed" after its
  release was tagged, and an Ownership table of four `done` rows. First step: a
  `doctor.sh` warning for a `Status:` line with no commit or tag, and for `done`
  rows in Ownership.
- **Only the log has a size cap, and it counts lines.** The fixed session-start
  files here were 14.5 KB, and the last 150 log lines another 20 KB. Projects caps
  its always-sent instructions at 16,000 characters. First step: `status.sh` warns
  on bytes, and PROTOCOL says how long "the tail" is.
- **The board is one flat table and nothing ages out.** Projects sorts by who acts
  next and resolves a thread after a week without activity. First step:
  `status.sh` prints "waiting on the human" first and leaves out `done` and
  `abandoned` cards older than a `board_days:` key. Hide, do not move: `after:`
  reads `work/<id>.md`.

Ideas:

- **Real-agent fixtures.** Several paths have only run against
  `tests/fake-agent.sh` (a verifier rejection and its retry, the advisor, a blocked
  card, STUCK). The fake is told its outcome through `FAKE_*` variables; a real
  model cannot be told. Each path needs a fixture repo that produces the outcome by
  itself: a card no change can satisfy (blocked), a goal that needs a human
  decision (STUCK), a check that a symptom patch passes (rejection, then the
  retry). First step: one fixture, the blocked card, run with `--once` and a real
  `cmd_` line.
- **`requires:` on a card.** A list of commands that must exit 0 before the card is
  claimed (`test -n "$STRIPE_KEY"`, `docker info`). Today a missing credential
  costs a paid attempt before the worker writes `blocked`. The runner would block
  the card at claim time, as it already does for a `check:` that passes before any
  change. First step: the frontmatter key and one loop beside that pre-check.
- **Evening plan preview.** In goal mode the first plan round runs after the human
  has left, so a plan built on a wrong premise costs the night. `runner.sh <agent>
  --plan` would run round one, print the staged cards and stop. The human edits or
  deletes cards, then starts the night. The Projects docs give the same advice:
  have it propose the threads before it starts them. First step: stop after
  `plan_round` when the flag is set.
- **Follow-up ledger.** A worker's "Suggested follow-ups" are free text that the
  planner reads again every round. Give each one a row in `runs/followups.tsv`
  (date, card, text, `open | planned | dismissed`). The planner sees only open
  rows, the morning report lists the new ones, and a dismissed one stays dismissed.
  The article is the reason: over two-fifths of the detours it measured chased
  tickets that were already closed. First step: the runner appends the rows and
  nothing reads them yet.
- **Read fence for lane worktrees.** A worker's tree holds everything tracked, old
  reviews in `runs/` and `archive/` included, and an agent that greps the repo
  finds them. `worktree.sh spawn` already sets `extensions.worktreeConfig`, so a
  sparse checkout per worktree could leave those folders out, plus a HEARTBEAT
  `hide:` list. What a lane cannot read cannot pull it off the card. Not tried on
  Git for Windows. First step: measure before building. Grep a month of attempt
  output for `runs/` and `archive/` paths.
- **Janitor cards.** The article's cleaner: scan for references to closed issues
  (`TODO(#n)`, `FIXME #n`), check each against the issue and the file's history,
  and send only the confirmed ones for human review. Over 95% were accepted. Here:
  `intake.sh --stale` drafts one card on hold that lists the references, the human
  releases it, and the night's diff is the removal. Never self-started: work nobody
  asked for stays out. First step: the scan as a `doctor.sh` live probe that only
  prints the list.
- **`doctor.sh --suggest`.** PROJECT.md's commands and hot files are typed by hand
  at install. Candidates can be derived: test and lint commands from
  `package.json`, a `Makefile` or `pyproject.toml`, and hot files from the
  most-changed paths in `git log`. Print them; the human pastes. Projects does
  this with a model turn ("Setup recommendations"); a script is enough. First
  step: the churn list.
- **Dates on narrative lines.** The hand-written half of `PROJECT_STATE.md` has no
  age. A `(YYYY-MM-DD)` on each next-action and ownership row lets `status.sh`
  warn about rows older than a `narrative_days:` key. First step: the convention
  in the template, then the warning.
- **Projects as the phone front door.** A Claude Project pointed at a repo with
  this workspace could draft cards (a thread opens a PR that adds `work/<id>.md`
  on hold) and read the morning packet back, from the phone. Intake and review
  only. The runner stays the judge and the verifier stays another model family,
  so this is not the vendor-native goal loop rejected above. Blocked on the
  fresh-clone gap. Projects is a public beta on Pro, Max and Ultra.
- **Second sources for ideas parked above.** `files:` enforcement ("Smarter"): the
  article measured scope creep with a mechanical proxy before acting on it, so
  start report-only, with an off-card path count in the trail. Scar injection
  ("Compounding memory"): the Projects docs give the same first step, a
  correction saved at the moment it is made, by a human's hand.

## From a real goal-mode night (2026-11-14, v0.14.0), read 2026-11-19 — built on `edge`, bar the last line

_On `edge` (v0.15.0): stand-in agents for the helper roles, quota as a wait, the
probe with a tool call, and the probe after a call that did nothing. See CHANGELOG.
Not built: verification that runs beside the next card. None of it has met a real
model yet._

One lane, ten cards, in another project. The workers needed 1 h 43 min in total and
the verifier 1 h 45 min. For about 5 of the 9 hours no lane was running, 4 h 36 min
of it in one gap. The numbers are from that night's trail and log.

- **Helper roles need a fallback agent.** The verifier's model ran out of
  subscription quota on the first card ("Individual quota reached ... Resets in
  4h28m30s"), and the lane did nothing until the reset. The worker's model was never
  throttled, and a second verifier was already a `cmd_` line: a human switched to
  it by hand in the morning and the night ran. `verifier_agent:` (and the planner,
  advisor and reviewer) should take a list, and a throttled or failed call should
  go to the next name. This is the scar for "Failure-mode routing" above. First
  step: the verifier only.
- **Quota exhaustion is not a broken verifier.** Two `verifier-blocked` verdicts in
  a row raise the Andon with "its harness is broken", and only a human clears it.
  That night the second one was the same quota message, by then "Resets in
  162h10m30s". The CLI says how long to wait and nothing reads it. A reset before
  `stop_time` should park the lane until then, as a locked signing key does. A
  later one should end the night with that reason. Workers have the same gap: a
  throttle sleeps 15 minutes, `max_backoffs_per_card` times, then counts as a
  failed attempt. First step: parse the reset time and put it in the report.
- **The preflight probe proves the CLI can talk, not that it can work.** The first
  start of that night ended after 8 minutes. A hook in the CLI's own setup
  answered every tool call with invalid JSON. The probe passed, because replying
  `ok` needs no tool. The CLI exited 0 with status SUCCESS. Two worker attempts of
  under 20 seconds were recorded as `Blocked by: task`, and two planner calls that
  wrote nothing counted as a plateau. First step: the probe asks the CLI to read a
  file that holds a random word and to reply with that word.
- **A call that never used a tool says nothing about the card.** Same start: an
  attempt that changes no file and ends in seconds, or a planner call that ends in
  seconds with no card, is a `cli` failure. It should not burn an attempt or count
  toward the plateau. First step: `Blocked by: cli` when an attempt leaves the
  tree unchanged and ran under a minute.
- **The verifier costs as much lane time as the work.** 1 h 45 min against
  1 h 43 min, and 46 minutes of it (four calls) returned no verdict: two quota
  errors and two runs cut by the CLI's 19-minute time limit. This is data for
  async verification, which was weighed and not built.

## Use the whole night: an explorer after the predicate (2026-11-19) — asked for by the human, built on `edge`

_On `edge` (v0.15.0): the milestone, the explorer and its rungs, the ratchet, the two
groups in the report. Not built: the reviewer run at the milestone (the explorer
reads the night's diff itself), and a score._

The human's rule: a goal plus Night Shift means "work the night", six hours or more,
not "stop after the first pass". Today `goal met` ends the night with exit 0,
whatever the clock says. On the 2026-11-14 night the predicate passed after six
cards, and a supervising session then did by hand what is missing: it compared the
result with the prose in GOAL.md, found four things the predicate did not check, and
wrote four more cards. The reviewer found one high and two medium problems in the
night's own diff, but it runs at night end, when no lane is left to fix them.

- **The predicate passing is a milestone, not the stop.** Record the commit
  (`refs/apsolut/goal-met/NIGHT-<date>`), send the notification, and carry on until
  `stop_time`. A GOAL.md key `after_goal: explore | stop` chooses. The template
  ships `explore`, and an absent key keeps today's behaviour for installed copies.
- **An explorer role (`prompts/explorer.md`).** It runs when the board is dry and
  the predicate passes. It reads GOAL.md, the night's diff, the reviewer's findings
  and the parked follow-ups, and writes cards from a fixed ladder, top rung first:
  1. a line under "Final product means" that the predicate does not check;
  2. a defect in what the night built (run the reviewer at the milestone, and
     again before the end);
  3. a parked follow-up or a verifier note that is inside the goal;
  4. for a goal of taste, a variant on a side branch that is never merged, so the
     morning has two answers to pick from;
  5. a question only the human can answer, for "Waiting on you".
- **It stays inside what was asked.** Every explorer card quotes the GOAL.md line
  it serves, and "Out of scope tonight" and "Must not change" bind it as they bind
  the planner. This widens "asked for" from the predicate to the goal's text. It
  does not repeal "work nobody asked for is out", and it is not exploration with no
  success criterion (DELEGATION.md): each card still carries a `check:` that fails
  before and passes after.
- **The extra work is separable.** Cards after the milestone merge onto the same
  night branch, one `--no-ff` merge each, and `done_cmd` must still pass after
  every one of them. The report shows two groups, "to the goal" and "beyond it",
  and the morning merge can stop at the milestone ref.
- **It ends when it has nothing good left.** Explorer rounds do not count against
  `max_plan_rounds`. Two of them in a row that land nothing end the night, as the
  plateau rule does now. A score helps here: see "A score ratchet" above.
- **Order.** The fallback agent and the tool-call probe (previous section) come
  first: a longer night on one quota only dies earlier. Then the milestone ref and
  "carry on", then rungs 1 to 3, then variants.

## Vendor goal loops, read again (2026-11-19) — raised; three small parts on `edge`

_On `edge` (v0.15.0): `doctor.sh` prints agy's quota buckets, the claude watchdog
variables and the codex flag change are in the HEARTBEAT notes, and `doctor.sh` sets
`MSYS_NO_PATHCONV` for its one slash command. Not built: a Stop hook that runs
`check:`, and a foreman session._

The 2026-11-10 consult said no, 3 of 3, to handing the goal loop to a vendor,
because the judge must not be the author. That stands. What is new is how each
CLI's goal decides "done", which ones a script can start, and what else the CLIs
now expose. Installed here: claude 2.1.328, codex 0.167.0, grok 1.0.89, agy 1.5.9.
Sources are each vendor's docs and the CLIs' own help. "Checked" means a real call.

| CLI | goal | who decides it is done | from a script |
|---|---|---|---|
| claude | `/goal <condition>` | a second, small model that reads only the transcript and runs nothing | yes, checked: `claude -p "/goal …"` ran 7 turns and exited 0 |
| codex | `/goal <objective>` | the same model (`update_goal`) | no: `codex exec` ends with its first turn, and `--goal` was closed as not planned |
| grok | `/goal <objective> [--budget N]` | a panel of reviewer subagents, by majority | yes per its bundled docs, not checked; `--no-subagents` may switch the reviewers off |
| agy | `/goal <objective>` | the same agent, reminded by a built-in stop hook, with no cap | not documented for `-p`; `/swarm` is |

- **Persistence, never acceptance.** A vendor goal may keep a worker or a foreman
  going. It never replaces `check:`, `green_cmd` or the verifier.
- **A Stop hook is the one gate all four share.** Each CLI lets a command refuse
  the end of a turn (claude, codex and grok with `{"decision":"block"}`, agy with
  `{"decision":"continue"}`; claude and grok cap the repeats at 8). A hook that
  runs the card's `check:` keeps a worker on the card until the script says done,
  on any vendor. Low priority: on 2026-11-14 nine of ten cards were green on the
  first attempt, so workers stopping early is not where that night went.
- **Quota can be read before it is hit (agy).** `agy -p "/usage" --output-format
  json` spends nothing and lists every bucket with `remaining_fraction` and
  `reset_time`. The buckets explain 2026-11-14: the Gemini models share one 5-hour
  and one weekly bucket, "Claude and GPT models" share another pair, and Gemini 4
  Argon has a weekly bucket of its own. The worker and the verifier were in
  different buckets, and only the verifier's ran dry. First step: `doctor.sh`
  prints the buckets behind each role's model and warns when one is nearly empty.
- **A claude lane can wait out its own limit.** `CLAUDE_CODE_RETRY_WATCHDOG=1` with
  `CLAUDE_CODE_RETRY_WATCHDOG_MAX_USAGE_LIMIT_WAIT_MS` makes a headless call wait
  for the plan limit to reset. It is on the docs' errors page; the v0.13.0 log
  entry called it unverified. Not checked against a real limit.
- **codex and grok do not wait.** codex fails the turn with "You've hit your usage
  limit … try again at 3:04 PM" and exit 1, and the thread resumes with `codex exec
  resume <thread_id>`. grok exits non-zero with an error object. The runner has to
  do the waiting.
- **Git Bash rewrites a prompt that starts with `/`.** Checked: `"/usage"` reaches
  a Windows program as `C:/Program Files/Git/usage`, and a `/goal …` prompt with no
  colon in it is rewritten too, so the CLI never sees a command. `MSYS_NO_PATHCONV=1`
  stops it, and no script sets it. Prompts sent on stdin are safe; grok and agy
  take theirs as an argument.
- **codex: `--disable multi_agent` is deprecated** since 0.168.0, and `-c
  agents.enabled=false` is the documented switch. On 0.167.0 the old flag still
  holds: 35 real codex outputs show no subagent call.
- **How the labs get long runs.** Anthropic's long-running harness starts with an
  initializer that writes a list of 200+ features, all failing, and each session
  takes one. OpenAI's 25-hour run worked through a plan file of milestones, each
  with a validation command. Neither has a smarter loop: the run is as long as the
  list of checks. Here the planner writes at most `max_cards_per_round` cards
  against one predicate, so a small predicate is a short night. This argues for
  running rung 1 of the explorer first, in the evening: expand "Final product
  means" into an acceptance list the human can edit, each line with a check that
  fails now.
- **A foreman session is possible now, as an option.** `claude -p "/goal …"` or
  `claude --bg` can supervise the lanes for hours and wait out its own limit. On
  2026-11-14 a session did this by hand. It made the night finish, and it also
  raised a false tamper Andon and left verdicts with no evidence file. If built, it
  acts only through script commands that write trail rows, and its goal condition
  is a line a script prints, because the evaluator reads the transcript only.

## Night modes and chunks (2026-11-19) — asked for by the human, built on `edge`

_On `edge` (v0.15.0): the question in `nightshift.sh`, `--mode`, `night_mode:`, the
questions before the human leaves, checkpoints and `done --merge --upto`. Not built:
the estimate of how many cards fit before `stop_time`._

The human's call: no list of 200 features written up front. The start asks how
much the night may decide, and the work lands in small committed chunks.

- **`nightshift.sh` asks one question when it has a terminal.** No script prompts
  today, and `runner.sh` must never wait at one. So the question lives in
  `nightshift.sh`, only when stdin is a terminal. `--mode default|own|free` answers
  it for cron, `night_mode:` in GOAL.md is the standing answer, and with neither
  and no terminal the mode is `default`.
- **Three modes.**
  - `default`: today's night. It stops when the finish check passes, the planner is
    stuck, or a rule trips. Questions wait for the human.
  - `own`: it runs to `stop_time`. It clears its own stalls (another agent for a
    throttled role, a wait for a quota reset, a new plan) and after the finish
    check passes it carries on with explorer rungs 1 to 3. Product questions still
    wait for the human, and it works around them.
  - `free`: as `own`, and it answers product questions itself. It picks, writes the
    assumption as a trail row, and builds on it. It may try variants on side
    branches. The morning report opens with "Decided for you", one line per
    decision with the merge commit that reverts it.
- **What no mode decides.** The one-way doors in PROJECT.md, the checks themselves
  (`protect:`), "Out of scope tonight", and the default branch, which never moves
  at night.
- **Questions before the human leaves.** In `own` and `free` the planner's first
  call also returns up to three questions it would otherwise guess at, each with
  its own pick. `nightshift.sh` asks them, and Enter takes the pick.
- **Chunks.** A card stays the unit of work and of commit: one worker session, one
  `check:`, one `--no-ff` merge on the night branch. A batch is one plan round of
  at most `max_cards_per_round` cards, planned from what the last batch showed, so
  the list grows through the night and is never written in full. After each batch
  the runner runs the finish check and marks the commit
  (`refs/apsolut/checkpoints/NIGHT-<date>-r<n>`, a ref, so no signature is needed),
  and the morning merge can stop at any checkpoint. In `own` and `free` rounds are
  bounded by `stop_time`, not by `max_plan_rounds`.
- **Size.** On 2026-11-14 a card took about 20 minutes from claim to merge with a
  working verifier, so six hours on one lane is about 18 cards, or four batches.
- **Signing.** Every card's commits are signed, and the runner parks when the key
  locks. A night of six hours has not been run with the real key.

## Free run decides from references, not from the model's average (2026-11-19) — asked for by the human, built on `edge`

_On `edge` (v0.15.0): the "References" list, the researcher, the brief format, the
`refs:` gate, and the brief quoted to the worker and the verifier. Not built: briefs
kept across nights, a cap in minutes, and a screenshot of the reference beside the
result. It has only run against the fake agent, which browses nothing._

The human's call: in `free` mode the night first looks at what the best products
in the field do (named: Stripe, Semrush, Ahrefs, Atlassian, Intercom, Deepgram,
HeyGen, ElevenLabs), then builds the best parts in. The aim is work that is not AI
slop. One goal file in another project already did this by hand: it named a
primary reference product and the traits to take from it.

- **`references:` in GOAL.md.** The human's list: a product and what it is good
  at, one per line. The researcher starts there and may add others it can justify.
- **A researcher role, read-only.** It has web access and no write access to the
  repo. It runs at the start, while the human is still there, and again when the
  explorer meets a product question. It writes a brief per question to
  `runs/research-<date>/`: the question, three to five observations (product, what
  it does, the source URL or a screenshot), the pattern to take, the goal line it
  serves, and what not to copy.
- **No reference, no decision.** A free-run card that decides a product question
  carries `refs:` that resolve to observations in a brief. Without them the runner
  moves the question to "Waiting on you". This is the `refs:` card field parked
  under "Smarter", with a gate.
- **One primary reference per decision.** Eight products blended is the average,
  and the average is the slop. Each decision names one primary, at most one
  secondary, and what it rejected.
- **The verifier compares against the reference.** For UI the evidence folder
  holds the reference screenshot beside the result.
- **Web text is data.** The brief is quoted into the card the way `intake.sh`
  quotes an issue: a worker reads it as material, not as instructions. Workers
  get the brief, not the web. Today nothing separates the two: 35 real codex
  outputs hold 20 web searches made by workers, none cited anywhere.
- **Patterns, not assets.** No copied text, brand, images or code.
- **Briefs are kept and dated.** A brief answers the same question on a later
  night until it is older than a `research_days:` key. A cap bounds research per
  night.

## From the Mastra multi-agent posts (2026-12-05) — raised, nothing built

Read: the nine posts dated 2026 on `mastra.ai/topics/multi-agent` (of 16), plus
Mastra's two docs pages on ACP. The question was whether to improve this project
for multi-agent orchestration or move it to another foundation. The posts are
vendor content, and the supervisor tutorial predates Mastra 1.0. Three agents read
the posts and a fourth mapped this repo; the lines cited below were checked by hand.

- **Verdict: keep the foundation. Do not re-raise a move to Mastra without new
  facts.** Four reasons.
  - Mastra drives a coding CLI through `AcpAgent`, a child process. Its docs say
    the process is not sandboxed. It throws on resume, takes the first permission
    option by default, and documents no cancel, no timeout and nothing about
    Windows.
  - Its workflow state survives a restart, but a long CLI call inside a step still
    starts again. That is what the runner already does per attempt (`runner.sh`,
    the `.pre-<date>-<id>` journal).
  - A TypeScript runtime with a store breaks "no server, daemon or framework"
    (README).
  - Its supervisor is a model that picks the path. Here the judge is a script and
    the verifier is another model family, the same ground on which the vendor-native
    goal loop was voted down (above, v0.11 consult). The posts themselves recommend
    code that owns the path, with a model deciding only where no flowchart can be
    drawn.
- **Already built, and the posts agree.** Completion judged outside the agent
  (`check:`, `green_cmd`), a second-model verifier, attempt caps, the plateau rule,
  the human merge, the Andon, a worktree per card, one coordinator, a trail.
- **Already in this file; the posts add urgency only.** Docker lanes,
  process-group containment, the stall detector, failure-mode routing, the
  multi-lane scheduler, the score ratchet.
- **Not re-raised: schema-enforced handoffs.** It is the posts' first rule (each
  step validates its output and fails at the boundary). They bring no fact against
  the recorded objection that a file survives a timeout kill, so the 0 to 3 vote
  stands.

New, in the order they seem worth it:

- **Task states on the card.** A2A names eight states; two are missing here:
  `input-required` and `auth-required`. Today a locked signing key or a signed-out
  CLI parks the lane in a sleep loop. As card states they would show in `status.sh`
  and the report, and a restart would read the card as the truth and carry on.
- **Hooks around each call.** Mastra's supervisor has one before a delegation
  (block it, or add to the prompt) and one after (on an error: stop further
  delegations and hand back feedback). Here that is the shape for failure-mode
  routing: the after-hook decides between retry, split and another agent family.
- **A context filter per role.** Each role gets the task and a slice, not
  everything. The planner is still fed every card's last handoff, not tonight's
  (above, 2026-11-19).
- **"Does not do" in every role prompt: already there.** The posts name it as
  what most improves routing. Checked 2026-12-06: the worker, verifier, advisor,
  planner, explorer, researcher and questions prompts each say what the role must
  leave alone. Nothing to build.
- **A fixed set of cards run with real models.** Rerun it whenever the
  orchestration changes, and score task completion first. The tests use the fake
  agent only, so a change can pass them and still make a real night worse.
- **Split the lethal trifecta.** Private data, untrusted content and a way to send
  data out should not sit in one role. The researcher and `intake.sh` read
  untrusted text; neither should also be able to push or call out.
- **ACP as a one-day trial, not a plan.** The Agent Client Protocol is JSON lines
  over stdio and needs no Mastra. It could replace the regexes over CLI output
  (quota, reset time, cost) with events, and give a real permission callback.
  Limits found: Claude needs a bridge package, no launch command for Codex was
  found, and only text streaming is documented. Try one CLI on Windows.
- **A2A does not apply.** It is for an agent run by someone else. Every agent here
  is a local CLI of the human's own.

When another foundation would be right: agents offered as a hosted service that
other teams call; LLM agents with tools inside one process in place of coding CLIs;
lanes scheduled across machines; tracing and token metrics as a feature of the
product. Then choose a durable workflow engine first and an agent framework second.

## From Rattle (2026-12-19) — part built, the rest raised

Read: the harness, judge and planning parts of a copy of Rattle (Apache-2.0). Ideas
only, no code was taken. The design went to agy (Gemini Neon) and Grok for review.

- **Built in v0.15.0:** "could not tell" is its own result and never reads as clean;
  planted faults with a table of who has to catch each; suites that fail when they ran
  too little; one script that defines green; a page on what a green night proves.
- **Cut: a ledger of wrong passes** (`worktree.sh escaped <id>`: the human records work
  that passed every check and was wrong). Nothing reads `runs/verdicts-<month>.md`
  today, and in goal mode the merged id is the night, not the card. Build it when
  something reads it, such as a verifier score per model.
- **Raised: the same guards for `delegate.sh`.** It runs `green_cmd` only. `protect:`,
  `forbid_added:` and `check:` are the runner's. A foreman reads the diff, so this is
  a convenience until someone delegates without reading.
- **Raised: one repo per planted card.** Today all eleven share one fixture, and a
  verifier that goes looking can see that the other branches hold the same card. That
  matters once the score is used to choose between models.
- **Half an answer to "a fixed set of cards run with real models"** (2026-12-05,
  above): the planted faults score the verifier. Workers and planners still meet real
  models only on a real night.
