<!-- apsolut-agents: tier=2 kind=instance -->
# GOAL — the final product contract (Night Shift goal loop)

_Optional. While `done_cmd:` below is empty, the runner works the board and stops
when the board is empty, exactly as before. Set `done_cmd:` and the night becomes a
**goal loop**. Accepted cards integrate onto one night branch. When the board runs
dry, the runner checks the predicate. If the predicate fails, a planner writes the
next cards, and this repeats until the predicate passes, the planner reports that
it is stuck, the run plateaus, or a cap trips. The default branch never moves. See
`NIGHTSHIFT.md → Goal loop`._

Plain `key: value` lines. Scripts read them with grep, so keep comments on their
own lines.

## Contract

goal:
# done_cmd runs with cwd = the night integration worktree (tracked files only, like
# green_cmd). Exit 0 means the final product is reached. It must be a PREDICATE that
# can fail, not a duration ("work 4 hours" gives the loop nothing to check), and it
# must not edit files. Point it at a committed script: e2e journeys, an acceptance
# test suite, `test -z "$(grep -r TODO src)"`, a pixel diff, a coverage floor.
done_cmd:
# protect: pathspecs no card may change tonight: the files done_cmd and the
# acceptance tests live in. A card touching one is red, and a night whose diff
# touches one cannot meet the goal. The predicate never relaxes.
protect:
# minimum independent-verifier verdict for a card to integrate:
# live | test | typecheck  (a card's own `verify:` overrides it)
verify_level: test
max_plan_rounds: 4
max_cards_per_round: 5
# agent that plans (needs cmd_<agent> in HEARTBEAT.md). Empty = the lane's own agent.
# A list works: the others stand in when the first is out of quota or broken.
planner_agent:
# night_mode (v0.15): how much the night may decide. `nightshift.sh` asks when a
# person starts it; `--mode` answers for cron; this key is the standing answer.
#   default  the night ends when done_cmd passes. Questions wait for you.
#   own      the night runs to stop_time. It clears its own stalls (another agent for
#            a role out of quota, a wait for a reset), and when done_cmd passes it
#            marks that commit and keeps working on what the text below asks for and
#            done_cmd does not prove. Product questions still wait for you.
#   free     as own, and it answers product questions itself. Each answer is one card
#            and one merge, and the morning report opens with "Decided for you".
# No mode touches what is under "Out of scope tonight", "Must not change" or
# "Decisions the human owns", edits the files under protect:, or moves the default branch.
night_mode:
# who writes the cards past done_cmd (modes own and free). Empty = planner_agent.
explorer_agent:
# safety caps for a long night: explorer rounds, and research rounds (mode free)
max_explore_rounds: 12
max_research_rounds: 2

## Final product means

<!-- The human-readable version of done_cmd. Every line should be checkable.
     The planner reads this whole file, and so does every worker, as context. -->
- <a user can … and sees …>
- <`pnpm e2e journey` passes>

## Out of scope tonight

- <what the night must not attempt, even if it looks related>

## Must not change

- <load-bearing invariants (also PROJECT.md → Do-not-undo)>

## Decisions the human owns

<!-- The planner writes STUCK.md instead of guessing any of these. In mode free they
     are still yours: the night asks, it does not decide. -->
- Anything listed under PROJECT.md → Human gates

## References

<!-- Mode free, with research_agent set: the products worth learning from, and what each is
     good at. A card that decides a product question must cite what was found there. -->
- <Stripe: API design, docs, billing flows>
- <Intercom: onboarding, in-app messages>
