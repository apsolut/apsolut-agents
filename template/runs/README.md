<!-- apsolut-agents: tier=1 kind=doc -->
# runs/ — subagent fan-out results (Tier 1)

For agents. The human's night reports are in `../reports/`, one file per night.

When an agent fans out to N subagents — a Claude Code Task/Workflow, a review swarm,
any one-shot multi-agent burst — the burst is invisible to this workspace unless its
output lands somewhere durable. Task outputs vanish with the session; a 40-finding
audit that lives only in "the task output" is a 40-finding audit you no longer have.

**The orchestrating agent owns the whole run.** Subagents never write to this
workspace — they report to their orchestrator, and the orchestrator files the result.

## Exactly two artifacts per run

1. **One entry in `agent-log.md`** — the headline: N agents, duration, key numbers,
   verdict, and a link to the run file.
2. **One file here: `runs/<date>-<slug>.md`** — the surviving output:
   - findings / results that matter (ranked if ranked)
   - what was explicitly rejected and why (so nobody re-litigates it)
   - anything needed to resume (script path, run id) if the tool supports it

Decisions arising from a run go to `decisions/DECISIONS.md` as usual, with a pointer
to the run file.

## Written by Night Shift (`runner.sh`), not by hand

- `../reports/<date>.md`: the morning packet, the only file meant for the human. It
  holds the goal state, the card table, "Waiting on you", and the reviewer's "Attention"
  section. Read Attention first. One file for the whole night: with several lanes it has
  one `Ended:` line per lane, and the last lane to finish runs the reviewer.
- `trail-<date>.tsv`: the decision trail, one row per decision (ts, lane, phase,
  decision, why, evidence, result). It is append-only. A wrong row is superseded by a
  new row, never edited. Humans add rows with `scripts/trail.sh`.
- `handoffs/<id>-attempt<n>.md`: each worker's structured handoff (Status, Root cause,
  Verification, Follow-ups). Alongside it: `-verify<n>.md` holds the independent
  verdict, and `-advice<n>.md` holds the advisor's diagnosis before a retry.
- `plan-<date>-r<n>/`: one planner round. It holds the staged cards (accepted ones are
  copied into `work/`), the prompt, and `STUCK.md` when the goal needs a human.
- `<id>-attempt<n>.fail`: a red attempt's diff, handoff, verdict, and output tail.
  The next attempt's prompt includes it. A card that ends blocked gets four lines
  appended to the card itself: `Attempted:`, `Failed because:`, `Blocked by:` (`task`,
  `rule`, `cli` or `harness`) and `Would unblock:`.
- `<id>-attempt<n>.parked.diff`: the work of an attempt that could not be committed
  because the signing key locked mid-card. The attempt was not counted; the lane
  parked (NIGHTSHIFT.md, "a human problem parks the lane").
- `.integrating-<date>` and `.pre-<id>`: journals. The first exists while a merge into
  the night branch is being checked, the second while an attempt runs. If a runner
  dies, the next start reads them to roll the merge back and to restart the card
  from where the attempt began. Leave them alone.
- `<id>-interrupted<n>.diff`: files an interrupted attempt had changed but not yet
  committed, saved before the card restarted clean (`git apply` brings them back).

## Not here

- Raw subagent transcripts or full tool output — link, don't paste.
- Ongoing task tracking — that's `work/` (Tier 2) or `PROJECT_STATE`.
- One-subagent errands (a single search or review) — a log line is enough.
