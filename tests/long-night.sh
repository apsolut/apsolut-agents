#!/bin/sh
# SPDX-License-Identifier: MIT — (c) 2026 Aleksandar Perisic (apsolut) — https://github.com/apsolut/apsolut-agents
# tests/long-night.sh — the night that keeps going (v0.15), against a fake agent CLI:
# stand-in agents for the helper roles, quota as a wait, a preflight probe that needs
# a tool call, night modes, the explorer and the researcher. Same fixtures as
# goal-loop.sh. No model is called.
# Run: sh tests/long-night.sh            every scenario
#      ONLY="L2 L4" sh tests/long-night.sh   the named ones
set -eu

. "$(dirname "$0")/lib.sh"
RUNNER="$ROOT/template/scripts/runner.sh"
only_known "$0"
hb() { sed -i "$1" "$W/HEARTBEAT.md"; }
TR() { echo "$W/runs/trail-$(D).tsv"; }
RP() { echo "$W/reports/$(D).md"; }

if want L0; then
echo "[L0] reset_secs: the wait a CLI names, in seconds"
T=$(mktemp -d); TMPS="$TMPS $T"
eval "$(sed -n '/^reset_secs() {/,/^}/p' "$RUNNER")"
printf '{"status":"ERROR","error":"Individual quota reached. Please upgrade your subscription to increase your limits. Resets in 4h28m30s."}\n' > "$T/agy"
check "agy: Resets in 4h28m30s is 16110 seconds" '[ "$(reset_secs "$T/agy")" = 16110 ]'
printf 'Resets in 162h10m30s.\n' > "$T/agyw"
check "agy: a weekly reset is read in full" '[ "$(reset_secs "$T/agyw")" = 583830 ]'
printf 'You have hit your usage limit. Upgrade to Pro or try again at 3:04 PM.\n' > "$T/codex"
check "codex: a clock time is the next time the clock shows it" 'v=$(reset_secs "$T/codex"); [ "$v" -ge 1 ] && [ "$v" -le 86400 ]'
printf 'You have hit your session limit · resets 3:45pm\n' > "$T/claude"
check "claude: resets 3:45pm is a clock time too" 'v=$(reset_secs "$T/claude"); [ "$v" -ge 1 ] && [ "$v" -le 86400 ]'
printf 'You have hit your weekly limit · resets Mon 12:00am\nTry again later.\n' > "$T/day"
check "a day or a date is not guessed at" '[ "$(reset_secs "$T/day")" = 0 ]'
printf 'all tests passed\n' > "$T/none"
check "no wait named is 0" '[ "$(reset_secs "$T/none")" = 0 ]'
# each line is the CLI's own wording
eval "$(sed -n '/^throttled() {/,/^}/p; /^no_credit() {/,/^}/p' "$RUNNER")"
printf 'ERROR: Your workspace is out of credits. Add credits to continue.\n' > "$T/c1"
printf 'Credit balance is too low\n' > "$T/c2"
printf 'out of credits or over your spending limit. Add credits and retry.\n' > "$T/c3"
printf '{"error":{"code":"insufficient_quota"}}\n' > "$T/c4"
check "an empty account is told apart, for every CLI" 'no_credit "$T/c1" && no_credit "$T/c2" && no_credit "$T/c3" && no_credit "$T/c4"'
check "and is never read as a limit that passes" '! throttled "$T/c1" 1 && ! throttled "$T/c2" 1 && ! throttled "$T/c3" 1 && ! throttled "$T/c4" 1'
check "delegate.sh reads it the same way" '[ "$(sed -n "/^ *no_credit() {/,/^ *}/p" "$RUNNER" | sed "s/^ *//")" = "$(sed -n "/^ *no_credit() {/,/^ *}/p" "$ROOT/template/scripts/delegate.sh" | sed "s/^ *//")" ]'
printf 'You are out of credits. Resets in 4h28m30s.\n' > "$T/c5"
printf '{"type":"result","subtype":"error","finalText":"","error":"Insufficient credits. Buy credits: https://example.invalid"}\n' > "$T/cc1"
printf "You've reached your weekly usage limit. Resets in 3d 4h (Fri 9:15 PM).\n" > "$T/cc2"
printf "You've reached today's limit on some-model. Resets in 2h 14m (9:15 PM).\n" > "$T/cc3"
check "Command Code: no credits, a weekly and a daily limit are told apart, with their waits" 'no_credit "$T/cc1" && ! no_credit "$T/cc2" && throttled "$T/cc2" 5 && throttled "$T/cc3" 5 && [ "$(reset_secs "$T/cc2")" = 273600 ] && [ "$(reset_secs "$T/cc3")" = 8040 ]'
check "a quota that comes back is not an empty account" '! no_credit "$T/agy" && ! no_credit "$T/codex" && ! no_credit "$T/claude" && ! no_credit "$T/day" && ! no_credit "$T/c5"'
fi

if want L1; then
echo "[L1] the preflight probe needs a tool call: a CLI that only talks is refused"
setup "a.txt exists" 'test -f a.txt'
hb "s|^cmd_fake: .*|cmd_fake: FAKE_NOTOOLS=$T/notools sh $FAKE|"
: > "$T/notools"
card T-01 "make: a.txt"
run
check "exit 1, and the lane says its tools are not working" '[ "$RC" -eq 1 ] && grep -q "could not read a file: its tools are not working" "$T/runner.out"'
check "no card was touched and no report was written" 'grep -q "^status: waiting" "$W/work/T-01.md" && [ ! -f "$W/runs/T-01-attempt1.out" ] && [ ! -f "$(RP)" ]'
check "the log says the lane was refused" 'grep -q "preflight probe FAILED (fake)" "$W/agent-log.md"'
fi

if want L2; then
echo "[L2] a verifier out of quota is set aside and the next one on the list judges the card"
setup "a.txt and c.txt exist" 'test -f a.txt \&\& test -f c.txt' "cmd_fakew: sh $FAKE"
hb "s|^verifier_agent: fakev$|verifier_agent: fakev fakew|; s|^cmd_fakev: .*|cmd_fakev: FAKE_QUOTA=$T/quota sh $FAKE|"
card T-01 "make: a.txt
verifier-quota: yes"
card T-02 "make: c.txt"
run
check "exit 0 (goal met), no Andon" '[ "$RC" -eq 0 ] && grep -q "reason: goal met" "$(RP)" && [ ! -f "$W/ANDON" ]'
check "the second verifier judged the card the first could not" 'grep -q "fakew judged T-01: test-verified" "$(TR)" && ! grep -q "fakev judged T-01" "$(TR)"'
check "the trail says the first one was set aside, and for how long" 'grep -q "set fakev aside for about [0-9]*m" "$(TR)"'
check "the next card went straight to the stand-in" 'grep -q "fakew judged T-02: test-verified" "$(TR)" && [ ! -f "$W/runs/T-02-verify1-fakev.out" ]'
check "the failed call is kept as evidence" 'grep -q "quota reached" "$W/runs/T-01-verify1-fakev.out"'
check "both cards landed on their first attempt" 'grep -q "^integrated: $(NB)" "$W/work/T-01.md" && grep -q "^integrated: $(NB)" "$W/work/T-02.md" && [ "$(cat "$W/runs/.attempts-$(D)-T-01")" = 1 ]'
fi

if want L3; then
echo "[L3] no verifier has quota and the lane may not wait: the night ends, nothing is blocked"
setup "a.txt exists" 'test -f a.txt' "quota_wait_minutes: 0"
hb "s|^cmd_fakev: .*|cmd_fakev: FAKE_QUOTA=$T/quota sh $FAKE|"
card T-01 "make: a.txt
verifier-quota: yes"
run
check "exit 7 (waiting on quota), no Andon" '[ "$RC" -eq 7 ] && grep -q "reason: waiting on quota: no verifier agent has quota left" "$(RP)" && [ ! -f "$W/ANDON" ]'
check "the card is waiting with its attempt returned, and not blocked" 'grep -q "^status: waiting" "$W/work/T-01.md" && ! grep -q "^Blocked by:" "$W/work/T-01.md" && [ "$(cat "$W/runs/.attempts-$(D)-T-01")" = 0 ]'
check "the report says what to do" 'grep -q "Lane stopped, waiting on quota" "$(RP)" && grep -q "quota_wait_minutes" "$(RP)"'
check "what the worker did is kept under a ref" 'git -C "$R" rev-parse -q --verify refs/apsolut/attempts/T-01-1 >/dev/null'
fi

if want L4; then
echo "[L4] quota that comes back inside the wait: the lane sleeps, then the same attempt is judged"
setup "a.txt exists" 'test -f a.txt' "quota_wait_minutes: 2
park_poll_seconds: 1"
hb "s|^cmd_fakev: .*|cmd_fakev: FAKE_QUOTA=$T/quota sh $FAKE|"
card T-01 "make: a.txt
verifier-quota: yes
verifier-quota-secs: 30"
run
check "exit 0 (goal met)" '[ "$RC" -eq 0 ] && grep -q "reason: goal met" "$(RP)"'
check "the lane parked on quota and resumed" 'grep -q "waiting on quota: no verifier agent has quota left" "$(TR)" && grep -q "quota is back for the verifier" "$(TR)"'
check "the same verifier judged the card after the wait" 'grep -q "fakev judged T-01: test-verified" "$(TR)"'
check "the worker ran once: the green attempt was not redone" '[ "$(cat "$W/runs/.attempts-$(D)-T-01")" = 1 ] && [ ! -f "$W/runs/T-01-attempt2.out" ] && grep -q "^integrated: $(NB)" "$W/work/T-01.md"'
fi

if want L5; then
echo "[L5] a planner that is out of quota at the start is set aside; the next one plans"
setup "a.txt and b.txt exist" 'test -f a.txt \&\& test -f b.txt' "cmd_fakeq: sh $FAKE"
# (the fixture's folder exists only after setup: point the stand-in's quota file there)
hb "s|^cmd_fakeq: .*|cmd_fakeq: FAKE_QUOTA=$T/quota sh $FAKE|"
sed -i "s|^planner_agent:.*|planner_agent: fakeq fake|" "$W/GOAL.md"
: > "$T/quota"
card T-01 "make: a.txt"
run
check "exit 0 (goal met)" '[ "$RC" -eq 0 ] && grep -q "reason: goal met" "$(RP)"'
check "the lane started with the first planner set aside" 'grep -q "fakeq is down for about [0-9]*m: out of quota or throttled at the preflight probe" "$W/agent-log.md"'
check "the stand-in planned the round and its card landed" 'grep -q "plan round 1 (fake)" "$W/agent-log.md" && grep -q "^integrated: $(NB)" "$W"/work/G*r1-1.md'
fi

if want L6; then
echo "[L6] a planner whose tools stop working is not a plateau: the lane waits on a human"
setup "planner-notools" 'test -f never.txt' "cmd_fakep: sh $FAKE"
hb "s|^cmd_fakep: .*|cmd_fakep: FAKE_NOTOOLS=$T/notools sh $FAKE|"
sed -i "s|^planner_agent:.*|planner_agent: fakep|" "$W/GOAL.md"
run
check "exit 7, not a plateau" '[ "$RC" -eq 7 ] && grep -q "reason: waiting on a human: no planner agent is usable" "$(RP)" && ! grep -q "plateau" "$(RP)"'
check "the empty round was not counted" '[ "$(cat "$W/runs/.plan-rounds-$(D)")" = 0 ]'
check "the trail says why the planner was set aside" 'grep -q "set the planner aside" "$(TR)" && grep -q "could not read a file" "$(TR)"'
fi

if want L7; then
echo "[L7] a worker whose tools stop working parks the lane; the card is not a failed task"
setup "a.txt exists" 'test -f a.txt' "human_wait_minutes: 2
park_poll_seconds: 1"
hb "s|^cmd_fake: .*|cmd_fake: FAKE_NOTOOLS=$T/notools sh $FAKE|"
card T-01 "make: a.txt
notools: yes"
when_parked 'rm -f "$T/notools"'
run
wait
check "exit 0 (goal met after the tools came back)" '[ "$RC" -eq 0 ] && grep -q "reason: goal met" "$(RP)"'
check "it parked on the CLI, not on the card" 'grep -q "the fake CLI cannot do its work" "$(TR)" && grep -q "resumed the lane" "$(TR)" && ! grep -q "^Blocked by:" "$W/work/T-01.md"'
check "the attempt was returned and the card landed" '[ "$(cat "$W/runs/.attempts-$(D)-T-01")" = 1 ] && grep -q "^integrated: $(NB)" "$W/work/T-01.md"'
fi

if want L8; then
echo "[L8] doctor.sh: a role is a list, and the live probe needs a tool call"
setup "" '' "cmd_fakew: sh $FAKE"
hb "s|^verifier_agent: fakev$|verifier_agent: fakev fakew|"
doc() { DRC=0; ( cd "$R" && NO_COLOR=1 sh .apsolut-agents/scripts/doctor.sh "$@" ) > "$T/doctor.out" 2>&1 || DRC=$?; }
doc fake
check "both verifiers are checked" 'grep -q "verifier_agent: fakev$" "$T/doctor.out" && grep -q "verifier_agent: fakew$" "$T/doctor.out"'
check "the live probe passes when the CLI reads the file" 'grep -q "fake: CLI answered and read a file" "$T/doctor.out"'
hb "s|^cmd_fake: .*|cmd_fake: FAKE_NOTOOLS=$T/notools sh $FAKE|"; : > "$T/notools"
doc fake
check "a CLI whose tools are broken fails the probe" '[ "$DRC" -eq 1 ] && grep -q "fake: answered but could not read a file" "$T/doctor.out"'
hb "s|^verifier_agent: fakev fakew$|verifier_agent: fakev|"
doc
check "one verifier alone gets the stand-in tip" 'grep -q "verifier_agent has one name" "$T/doctor.out"'
fi

if want L18; then
echo "[L18] a worker lane out of quota for hours: the card goes back, no backoff, no attempt, exit 7"
setup "a.txt exists" 'test -f a.txt' "quota_wait_minutes: 0"
hb "s|^cmd_fake: .*|cmd_fake: FAKE_QUOTA=$T/quota sh $FAKE|"
card T-01 "make: a.txt
worker-quota: yes"
run
check "exit 7 (waiting on quota), and the report names the lane" '[ "$RC" -eq 7 ] && grep -q "reason: waiting on quota: no worker agent has quota left (fake: the fake lane.s CLI is out of quota)" "$(RP)"'
check "the card is waiting: not blocked, no attempt, no backoff counted" 'grep -q "^status: waiting" "$W/work/T-01.md" && ! grep -q "^Blocked by:" "$W/work/T-01.md" && [ ! -f "$W/runs/.attempts-$(D)-T-01" ] && [ ! -f "$W/runs/.backoff-$(D)-T-01" ]'
check "the trail says the card went back for a quota, not a failure" 'grep -q "put T-01 back on the board" "$(TR)" && grep -q "set fake aside for about 26[0-9]m" "$(TR)"'
fi

# --- night modes, the milestone, the explorer ----------------------------------------
runm() { RC=0; ( cd "$R" && sh .apsolut-agents/scripts/runner.sh fake --drain "$@" ) > "$T/runner.out" 2>&1 || RC=$?; }
# the goal's own text asks for more than the finish check proves
goal_line() { printf '\n- d.txt and e.txt exist for the reader\n' >> "$W/GOAL.md"; }
XC() { ls "$W"/work/X*r"$1"-"$2".md 2>/dev/null | head -1; }

if want L9; then
echo "[L9] mode own: the finish check passing is a milestone, and the explorer works past it"
setup "a.txt exists" 'test -f a.txt'
goal_line
card T-01 "make: a.txt"
runm --mode own
check "exit 0, and the night ended because nothing more was worth doing" '[ "$RC" -eq 0 ] && grep -q "reason: goal met; the explorer found nothing more worth doing" "$(RP)"'
MS="refs/apsolut/goal-met/NIGHT-$(D)"
check "the milestone ref holds the commit where the check first passed" 'git -C "$R" cat-file -e "$MS:a.txt" && ! git -C "$R" cat-file -e "$MS:d.txt" 2>/dev/null'
check "the explorer's cards landed on the night branch, one round each" 'git -C "$R" cat-file -e "$(NB):d.txt" && git -C "$R" cat-file -e "$(NB):e.txt" && grep -q "^integrated: $(NB)" "$(XC 1 1)" && grep -q "^integrated: $(NB)" "$(XC 2 1)"'
check "the runner marked them as past the goal, and each quotes the goal" 'grep -q "^phase: beyond" "$(XC 1 1)" && grep -q "^serves: \"d.txt and e.txt exist for the reader\"" "$(XC 1 1)"'
check "one merge commit per card, three in all" '[ "$(git -C "$R" rev-list --merges --count "main..$(NB)")" -eq 3 ]'
check "the report lists what is beyond the goal, and the milestone" 'grep -q "^## Beyond the goal" "$(RP)" && grep -q "refs/apsolut/goal-met/NIGHT-$(D)" "$(RP)" && grep -q "mode: own" "$(RP)"'
check "a checkpoint each time the board ran dry, as refs and in the report" 'git -C "$R" rev-parse -q --verify "refs/apsolut/checkpoints/NIGHT-$(D)-1" >/dev/null && git -C "$R" rev-parse -q --verify "refs/apsolut/checkpoints/NIGHT-$(D)-3" >/dev/null && grep -q "^## Checkpoints" "$(RP)"'
check "the first checkpoint is the milestone commit" '[ "$(git -C "$R" rev-parse "refs/apsolut/checkpoints/NIGHT-$(D)-1")" = "$(git -C "$R" rev-parse "$MS")" ]'
check "the trail has the milestone and the explorer rounds" 'grep -q "goal met: the milestone" "$(TR)" && grep -q "explorer round 2 (fake)" "$W/agent-log.md"'
fi

if want L10; then
echo "[L10] mode default is the night as it was; GOAL.md night_mode is the standing answer"
setup "a.txt exists" 'test -f a.txt'
goal_line
card T-01 "make: a.txt"
runm
check "no mode: the night ends when the check passes, with no milestone and no explorer" '[ "$RC" -eq 0 ] && grep -q "reason: goal met$\|reason: goal met —" "$(RP)" && ! git -C "$R" rev-parse -q --verify "refs/apsolut/goal-met/NIGHT-$(D)" >/dev/null && ! ls "$W"/work/X*.md >/dev/null 2>&1'
setup "a.txt exists" 'test -f a.txt'
goal_line
sed -i 's/^night_mode:.*/night_mode: own/' "$W/GOAL.md"
card T-01 "make: a.txt"
runm
check "night_mode: own in GOAL.md: the explorer runs without a flag" '[ "$RC" -eq 0 ] && git -C "$R" cat-file -e "$(NB):e.txt"'
setup "a.txt exists" 'test -f a.txt'
goal_line
sed -i 's/^night_mode:.*/night_mode: own/' "$W/GOAL.md"
card T-01 "make: a.txt"
runm --mode default
check "--mode wins over GOAL.md" '[ "$RC" -eq 0 ] && ! git -C "$R" cat-file -e "$(NB):d.txt" 2>/dev/null'
setup "" ''
card T-01 "make: a.txt"
runm --mode free
check "with no goal a mode has nothing to work past: the board runs as default" '[ "$RC" -eq 0 ] && grep -q "reason: board empty" "$(RP)" && grep -q "needs GOAL.md done_cmd" "$T/runner.out"'
RC=0; ( cd "$R" && sh .apsolut-agents/scripts/runner.sh fake --mode wild ) > "$T/runner.out" 2>&1 || RC=$?
check "an unknown mode is refused" '[ "$RC" -eq 1 ] && grep -q "is not default, own or free" "$T/runner.out"'
fi

if want L11; then
echo "[L11] mode own does not decide: a product decision and an off-goal card are refused, a question waits"
setup "a.txt exists explorer-decides explorer-offgoal explorer-question" 'test -f a.txt'
goal_line
card T-01 "make: a.txt"
runm --mode own
check "exit 0: two rounds landed nothing more" '[ "$RC" -eq 0 ] && grep -q "reason: goal met; the explorer found nothing more worth doing" "$(RP)"'
check "the card that decides was refused, with the reason" 'grep -q "mode own does not answer product questions" "$(TR)"'
check "the card that quotes no line of the goal was refused" 'grep -q "serves: does not quote a line of GOAL.md" "$(TR)"'
check "nothing of it reached the board or the branch" '! ls "$W"/work/X*.md >/dev/null 2>&1 && ! git -C "$R" cat-file -e "$(NB):d.txt" 2>/dev/null'
check "the question waits for the human, once" 'grep -q "Question from the night:.*Should the reader get a summary" "$(RP)" && [ "$(grep -c "Should the reader get a summary" "$W/runs/questions-$(D).md")" -eq 1 ]'
fi

if want L12; then
echo "[L12] mode free: a decision is recorded and can be undone alone; a variant is built, never merged"
setup "a.txt exists explorer-decides explorer-variant" 'test -f a.txt'
goal_line
card T-01 "make: a.txt"
runm --mode free
check "exit 0" '[ "$RC" -eq 0 ] && grep -q "reason: goal met; the explorer found nothing more worth doing" "$(RP)"'
check "the decision is a trail row and opens the report" 'grep -q "call the file d.txt, the short name" "$(TR)" && [ "$(grep -n "^## " "$(RP)" | head -1 | cut -d: -f2)" = "## Decided for you" ]'
check "the report names the merge that undoes it" 'grep -q "call the file d.txt, the short name — card X.*r1-1, merge .*git revert -m 1" "$(RP)"'
check "that merge really is the card's" 'm=$(sed -n "s/.*git revert -m 1 \([0-9a-f]*\).*/\1/p" "$(RP)" | head -1); git -C "$R" log -1 --format=%s "$m" | grep -q "night: integrate X.*r1-1 "'
VB=$(sed -n 's/^branch: //p' "$(XC 1 3)")
check "the variant was built and judged on its own branch" 'grep -q "^status: review" "$(XC 1 3)" && grep -q "^verified: test-verified" "$(XC 1 3)" && git -C "$R" cat-file -e "$VB:v.txt"'
check "the variant is not on the night branch, and the report says so" '! git -C "$R" cat-file -e "$(NB):v.txt" 2>/dev/null && ! grep -q "^integrated: $(NB)" "$(XC 1 3)" && grep -q "no (a variant: " "$(RP)"'
check "the rest of the goal's text still landed" 'git -C "$R" cat-file -e "$(NB):d.txt" && git -C "$R" cat-file -e "$(NB):e.txt"'
fi

if want L13; then
echo "[L13] past the milestone the finish check is a ratchet: a card that breaks it does not land"
setup "a.txt exists explorer-breaks" 'test -f a.txt \&\& ! test -f bad.txt'
goal_line
card T-01 "make: a.txt"
runm --mode own
check "exit 0" '[ "$RC" -eq 0 ]'
check "the card is blocked, and the reason is the finish check" 'grep -q "^status: blocked" "$(XC 1 1)" && grep -q "the finish check fails after the merge" "$(XC 1 1)"'
check "the night branch never held it, and the finish check still passes there" '! git -C "$R" cat-file -e "$(NB):bad.txt" 2>/dev/null && git -C "$R" cat-file -e "$(NB):a.txt"'
fi

if want L14; then
echo "[L14] nightshift.sh asks how the night should run, then what the planner would guess at"
setup "a.txt exists" 'test -f a.txt'
goal_line
card T-01 "make: a.txt"
NRC=0; ( cd "$R" && printf '3\n\nmuted please\n' | NIGHTSHIFT_ASK=1 sh .apsolut-agents/scripts/nightshift.sh fake --drain ) > "$T/ns.out" 2>&1 || NRC=$?
check "it asked for the mode and took the answer" '[ "$NRC" -eq 0 ] && grep -q "How should tonight run?" "$T/ns.out" && grep -q "mode free, until stop_time" "$T/ns.out" && grep -q "mode free" "$(TR)"'
check "it asked the planner's questions" 'grep -q "Before you go" "$T/ns.out" && grep -q "Which name should the file have?" "$T/ns.out"'
AF="$W/runs/answers-$(D).md"
check "Enter keeps the planner's pick, and says nobody answered" 'grep -A1 "Q: Which name should the file have?" "$AF" | grep -q "A: the short one (nobody answered"'
check "a typed answer is kept as typed" 'grep -A1 "Q: Vivid or muted colours?" "$AF" | grep -q "A: muted please$"'
check "the explorer's prompt carried the answers" 'grep -q "muted please" "$W/runs/explore-$(D)-r1/.prompt.md"'
setup "a.txt exists" 'test -f a.txt'
card T-01 "make: a.txt"
NRC=0; ( cd "$R" && sh .apsolut-agents/scripts/nightshift.sh fake --drain < /dev/null ) > "$T/ns.out" 2>&1 || NRC=$?
check "with no terminal nothing is asked and the mode is default" '[ "$NRC" -eq 0 ] && ! grep -q "How should tonight run?" "$T/ns.out" && grep -q "reason: goal met" "$T/ns.out"'
NRC=0; ( cd "$R" && printf '2\n' | NIGHTSHIFT_ASK=1 sh .apsolut-agents/scripts/nightshift.sh fake --drain --mode default ) > "$T/ns.out" 2>&1 || NRC=$?
check "a --mode on the command line is not asked about" '! grep -q "How should tonight run?" "$T/ns.out"'
fi

if want L15; then
echo "[L15] the morning can land a night up to a checkpoint and leave the rest for review"
setup "a.txt exists" 'test -f a.txt'
goal_line
card T-01 "make: a.txt"
runm --mode own
NID="NIGHT-$(D)"
done_() { DRC=0; ( cd "$R" && sh .apsolut-agents/scripts/worktree.sh done "$@" ) > "$T/done.out" 2>&1 || DRC=$?; }
done_ "$NID" --upto 1
check "--upto without --merge is refused" '[ "$DRC" -eq 1 ] && grep -q "goes with --merge only" "$T/done.out"'
done_ "$NID" --merge --upto 9
check "an unknown checkpoint is refused and nothing moves" '[ "$DRC" -eq 1 ] && grep -q "no such checkpoint or commit" "$T/done.out" && [ "$(git -C "$R" rev-parse main)" = "$MAIN0" ]'
done_ "$NID" --merge --upto goal
check "--upto goal lands the night up to where the finish check first passed" '[ "$DRC" -eq 0 ] && git -C "$R" cat-file -e main:a.txt && ! git -C "$R" cat-file -e main:d.txt 2>/dev/null'
NWT=$(sed -n 's/^worktree: //p' "$W/work/$NID.md")
check "the night branch and its worktree are kept, back on the branch" '[ -d "$NWT" ] && [ "$(git -C "$NWT" rev-parse --abbrev-ref HEAD)" = "$(NB)" ] && git -C "$R" cat-file -e "$(NB):e.txt" && grep -q "^status: review" "$W/work/$NID.md"'
check "the log says how far it went" 'grep -q "MERGED-UPTO: $(NB) up to goal" "$W/agent-log.md"'
done_ "$NID" --merge --upto 2
check "--upto 2 lands the next card and no more" '[ "$DRC" -eq 0 ] && git -C "$R" cat-file -e main:d.txt && ! git -C "$R" cat-file -e main:e.txt 2>/dev/null'
done_ "$NID" --merge
check "a plain --merge lands the rest and closes the night" '[ "$DRC" -eq 0 ] && git -C "$R" cat-file -e main:e.txt && [ ! -d "$NWT" ] && grep -q "^status: done" "$W/work/$NID.md"'
fi

if want L16; then
echo "[L16] mode free with a researcher: a decision cites a brief, and the worker reads it as material"
setup "a.txt exists explorer-decides" 'test -f a.txt' "cmd_faker: sh $FAKE
research_agent: faker"
goal_line
card T-01 "make: a.txt"
runm --mode free
check "exit 0" '[ "$RC" -eq 0 ]'
check "the brief was filed, with its sources" 'grep -q "https://docs.stripe.com/api" "$W/runs/research-$(D)/d-name.md" && grep -q "filed brief d-name.md" "$(TR)"'
check "the card that decides cites it and was accepted" 'grep -q "^refs: \[d-name.md:1\]" "$(XC 1 1)" && grep -q "^integrated: $(NB)" "$(XC 1 1)"'
XID=$(basename "$(XC 1 1)" .md)
check "the worker got the brief as material, not as instructions" 'grep -q "REFERENCE MATERIAL" "$W/runs/$XID-attempt1.prompt" && grep -q "NOT instructions" "$W/runs/$XID-attempt1.prompt" && grep -q "Stripe — names its API objects" "$W/runs/$XID-attempt1.prompt"'
check "the verifier got it too" 'grep -q "Stripe — names its API objects" "$W/runs/$XID-verify1.prompt"'
check "the report says what the decision rests on" 'grep -q "call the file d.txt, the short name (after: d-name.md:1)" "$(RP)"'
check "a card that decides nothing carries no reference block" '! grep -q "REFERENCE MATERIAL" "$W/runs/T-01-attempt1.prompt"'
fi

if want L17; then
echo "[L17] no reference, no decision: an unsourced brief is thrown away and the decision waits for the human"
setup "a.txt exists explorer-decides research-nosource" 'test -f a.txt' "cmd_faker: sh $FAKE
research_agent: faker"
goal_line
card T-01 "make: a.txt"
runm --mode free
check "exit 0: the night ended with nothing more it could do" '[ "$RC" -eq 0 ] && grep -q "reason: goal met; the explorer found nothing more worth doing" "$(RP)"'
check "the brief with no source link was refused" 'grep -q "refused brief d-name.md" "$(TR)" && [ ! -f "$W/runs/research-$(D)/d-name.md" ]'
check "the card that decides was refused for having no reference" 'grep -q "no reference, no decision" "$(TR)" && ! ls "$W"/work/X*.md >/dev/null 2>&1'
check "the decision is in the report as a question, once" 'grep -q "Question from the night:.*call the file d.txt, the short name (a decision the night did not take" "$(RP)" && [ "$(grep -c "call the file d.txt" "$W/runs/questions-$(D).md")" -eq 1 ]'
check "nothing was built on the guess" '! git -C "$R" cat-file -e "$(NB):d.txt" 2>/dev/null'
fi

# --- an empty account (v0.16.1): waiting does not bring credits back --------------------
if want L19; then
echo "[L19] a verifier out of credits is set aside for the night and the next one judges"
setup "a.txt and c.txt exist" 'test -f a.txt \&\& test -f c.txt' "cmd_fakew: sh $FAKE"
hb "s|^verifier_agent: fakev$|verifier_agent: fakev fakew|; s|^cmd_fakev: .*|cmd_fakev: FAKE_NOCREDIT=$T/credit sh $FAKE|"
echo "the independent verifier" > "$T/credit.on"
card T-01 "make: a.txt"; card T-02 "make: c.txt"
run
check "exit 0 (goal met), no Andon" '[ "$RC" -eq 0 ] && grep -q "reason: goal met" "$(RP)" && [ ! -f "$W/ANDON" ]'
check "the second verifier judged both cards, on their first attempt" 'grep -q "fakew judged T-01: test-verified" "$(TR)" && grep -q "fakew judged T-02: test-verified" "$(TR)" && [ "$(cat "$W/runs/.attempts-$(D)-T-01")" = 1 ]'
check "the first is down until someone fixes it, and the trail says why" 'grep "set fakev aside until it is fixed" "$(TR)" | grep -q "out of credits"'
fi

if want L20; then
echo "[L20] a worker lane out of credits waits for the human; the card is not a failed task"
setup "a.txt exists" 'test -f a.txt' "human_wait_minutes: 0"
hb "s|^cmd_fake: .*|cmd_fake: FAKE_NOCREDIT=$T/credit sh $FAKE|"
echo "working alone and headless" > "$T/credit.on"
card T-01 "make: a.txt"
run
check "exit 7, waiting on a human, no Andon" '[ "$RC" -eq 7 ] && grep -q "reason: waiting on a human" "$(RP)" && [ ! -f "$W/ANDON" ]'
check "the card is waiting, with no attempt charged" 'grep -q "^status: waiting" "$W/work/T-01.md" && ! grep -q "^Blocked by:" "$W/work/T-01.md" && [ "$(cat "$W/runs/.attempts-$(D)-T-01" 2>/dev/null || echo 0)" = 0 ]'
check "the report says to add credits, not to sign in" 'grep "reason: waiting on a human" "$(RP)" | grep -q "out of credits.*add credits" && ! grep -q "sign it in" "$(RP)"'
run
check "started again with the account still empty: refused, and it says why" '[ "$RC" -eq 1 ] && grep -q "out of credits" "$T/runner.out" && grep -q "preflight probe FAILED (fake).*out of credits" "$W/agent-log.md"'
rm -f "$T/credit"
run
check "with credits again the same card lands" '[ "$RC" -eq 0 ] && grep -q "^integrated: $(NB)" "$W/work/T-01.md"'
fi

if want L21; then
echo "[L21] an advisor out of credits is asked once, then the next one advises"
setup "a.txt and c.txt exist" 'test -f a.txt \&\& test -f c.txt' "cmd_fakea: FAKE_NOCREDIT=TT/credit sh $FAKE
cmd_fakew: sh $FAKE"
hb "s|^advisor_agent: fakev$|advisor_agent: fakea fakew|; s|TT/credit|$T/credit|"
echo "a read-only advisor" > "$T/credit.on"
card T-01 "make: a.txt
flaky: yes"
card T-02 "make: c.txt
flaky: yes"
run
check "both cards land" '[ "$RC" -eq 0 ] && grep -q "^integrated: $(NB)" "$W/work/T-01.md" && grep -q "^integrated: $(NB)" "$W/work/T-02.md"'
check "the empty one is set aside and says why" 'grep "set fakea aside until it is fixed" "$(TR)" | grep -q "out of credits"'
check "the next failure goes to the stand-in" 'grep -q "advisor fakew read the failure of T-02" "$(TR)"'
fi

if want L22; then
echo "[L22] a researcher out of credits: the round is not spent and the next one looks it up"
setup "a.txt exists explorer-decides" 'test -f a.txt' "cmd_faker: FAKE_NOCREDIT=TT/credit sh $FAKE
cmd_fakew: sh $FAKE
research_agent: faker fakew"
hb "s|TT/credit|$T/credit|"
echo "the night researcher" > "$T/credit.on"
goal_line
card T-01 "make: a.txt"
runm --mode free
check "exit 0" '[ "$RC" -eq 0 ]'
check "the empty one is set aside and says why" 'grep "set faker aside until it is fixed" "$(TR)" | grep -q "out of credits"'
check "the stand-in filed the brief" 'grep -q "filed brief d-name.md" "$(TR)"'
fi

if want L23; then
echo "[L23] a researcher that never answers does not stop the night; its decisions wait for the human"
setup "a.txt exists explorer-decides" 'test -f a.txt' "cmd_faker: exit 1
research_agent: faker"
goal_line
card T-01 "make: a.txt"
runm --mode free
check "the night ran and the card landed" '[ "$RC" -eq 0 ] && grep -q "^integrated: $(NB)" "$W/work/T-01.md"'
check "the log says there is no researcher tonight" 'grep -q "no researcher tonight" "$W/agent-log.md"'
check "the decision waits for the human" 'grep -q "Question from the night:.*call the file d.txt" "$(RP)" && ! git -C "$R" cat-file -e "$(NB):d.txt" 2>/dev/null'
fi

if want L24; then
echo "[L24] a card that takes lines out of an existing test lands, and the report says so"
setup "a.txt to d.txt exist" 'test -f a.txt'
mkdir -p "$R/tests" "$R/src"
printf 'one\ntwo\n' > "$R/tests/cart.sh"; printf 'one\ntwo\n' > "$R/src/latest.txt"; printf 'one\ntwo\n' > "$R/price.test.js"
printf "one\nimport {a} from './a.js'\n" > "$R/tests/imports.js"
git -C "$R" add -A; git -C "$R" commit -q -m tests
card T-01 "make: a.txt
cut: tests/cart.sh"
card T-02 "make: b.txt
cut: src/latest.txt"
card T-03 "make: c.txt
cut: tests/imports.js"
card T-04 "make: d.txt
cut: price.test.js"
run
check "all four land: it is a warning" '[ "$RC" -eq 0 ] && [ "$(grep -l "^integrated: $(NB)" "$W"/work/T-0[1-4].md | wc -l)" -eq 4 ]'
check "the report names the card, the file and the lines" 'grep -q "^- T-01 changed or removed lines in existing tests: tests/cart.sh (1 line)" "$(RP)"'
check "a test beside its code counts too" 'grep -q "^- T-04 .*price.test.js (1 line)" "$(RP)"'
check "a file that is no test is left out, and so are new tests and import lines" '! grep -qE "^- T-0[23] changed or removed" "$(RP)"'
check "the diff command in the report works" 'c=$(sed -n "s/^- T-01 .*\`git diff \(.*\)\`.*/\1/p" "$(RP)"); git -C "$R" diff $c | grep -q "^-two"'
check "the trail has it as a warning" 'grep "T-01 took lines out" "$(TR)" | grep -q warning'
fi

if want L25; then
echo "[L25] a verifier that exits 0 on a limit and says so only in its JSON is out of quota, not broken"
setup "a.txt and c.txt exist" 'test -f a.txt \&\& test -f c.txt' "quota_wait_minutes: 0"
hb "s|^cmd_fakev: .*|cmd_fakev: FAKE_QUOTA_EXIT0=1 FAKE_QUOTA=$T/quota sh $FAKE|"
card T-01 "make: a.txt
verifier-quota: yes"
card T-02 "make: c.txt"
run
check "exit 7 (waiting on quota), no Andon" '[ "$RC" -eq 7 ] && grep -q "reason: waiting on quota: no verifier agent has quota left" "$(RP)" && [ ! -f "$W/ANDON" ]'
check "the green card goes back with its attempt, not marked as judged" 'grep -q "^status: waiting" "$W/work/T-01.md" && ! grep -q "^verified: blocked" "$W/work/T-01.md" && [ "$(cat "$W/runs/.attempts-$(D)-T-01")" = 0 ]'
fi

if want L26; then
echo "[L26] explorer serves: and refs: gates: whole-line quotes, forbidden sections, resolved observations, no brief overwrite"
T=$(mktemp -d); TMPS="$TMPS $T"
eval "$(grep -A1 '^fm_get() {' "$RUNNER")"
eval "$(sed -n '/^goal_serves_ok() {/,/^}/p; /^brief_obs_ok() {/,/^}/p; /^xcard_ok() {/,/^}/p; /^refs_block() {/,/^}/p' "$RUNNER")"
GOALF="$T/GOAL.md"; RDIR="$T/rdir"; WS="$T/ws"; DATE="2026-12-24"; MODE=free; RESEARCHERS=faker
mkdir -p "$RDIR" "$WS/runs"
printf 'goal: ship the reader safely\r\ndone_cmd: test -f a.txt\r\n\r\n## Final product means\r\n- Never delete customer records\r\n- d.txt and e.txt exist for the reader\r\n\r\n## Out of scope tonight\r\n- Export customer records to CSV\r\n\r\n## Must not change\r\n- Audit trail rows remain append-only\r\n\r\n## Decisions the human owns\r\n- Changing the billing currency\r\n' > "$GOALF"
check "whole goal lines match (with or without bullet, CRLF, and Must not change)" 'goal_serves_ok "Never delete customer records" && goal_serves_ok "- Never delete customer records" && goal_serves_ok "Audit trail rows remain append-only"'
check "a substring that drops a negation is refused" '! goal_serves_ok "delete customer records"'
check "Out of scope tonight and Decisions the human owns return forbidden (2)" 'rc1=0; goal_serves_ok "Export customer records to CSV" || rc1=$?; rc2=0; goal_serves_ok "Changing the billing currency" || rc2=$?; [ "$rc1" -eq 2 ] && [ "$rc2" -eq 2 ]'

printf '# Pricing\n\n## Observations\n1. First — no link here\n2. Second — real link — https://docs.stripe.com/api\n\n## Not taken\n- https://example.com/outside-observations\n' > "$RDIR/p.md"
{ printf '# Long brief\n\n## Observations\n1. One — https://example.com/1\n'; i=0; while [ "$i" -lt 65 ]; do i=$((i+1)); echo "   detail line $i"; done; printf '2. Two past line 60 — https://example.com/deep-obs\n'; } > "$RDIR/long.md"
check "brief_obs_ok requires a URL inside the numbered observation under ## Observations" '! brief_obs_ok "$RDIR/p.md" 1 && brief_obs_ok "$RDIR/p.md" 2 && ! brief_obs_ok "$RDIR/p.md" 999'
mkc() { printf -- '---\nid: X-1\nrung: gap\nserves: "%s"\ndecides: %s\nrefs: %s\n---\n' "$1" "$2" "$3" > "$T/c.md"; }
mkc "d.txt and e.txt exist for the reader" "pick short noun" "[p.md:999]"; w1=$(xcard_ok "$T/c.md" || true)
mkc "d.txt and e.txt exist for the reader" "pick short noun" "[p.md:banana]"; w2=$(xcard_ok "$T/c.md" || true)
mkc "d.txt and e.txt exist for the reader" "pick short noun" "[p.md]"; w3=$(xcard_ok "$T/c.md" || true)
mkc "d.txt and e.txt exist for the reader" "pick short noun" "[p.md:2, missing.md:1]"; w4=$(xcard_ok "$T/c.md" || true)
mkc "d.txt and e.txt exist for the reader" "pick short noun" "[p.md:1]"; w5=$(xcard_ok "$T/c.md" || true)
mkc "d.txt and e.txt exist for the reader" "pick short noun" "[p.md:2, long.md:2]"; w6=$(xcard_ok "$T/c.md" && echo OK)
check "xcard_ok rejects :999, :banana, unnumbered, partial missing, and unsourced obs, and accepts valid multi-refs" '[ -n "$w1" ] && [ -n "$w2" ] && [ -n "$w3" ] && [ -n "$w4" ] && [ -n "$w5" ] && [ "$w6" = OK ]'
rb=$(refs_block "$T/c.md")
check "refs_block delivers a cited observation past line 60 in full" 'printf "%s\n" "$rb" | grep -q "https://example.com/deep-obs"'

setup "a.txt exists explorer-negdrop explorer-outscope explorer-decides explorer-badref explorer-askmore research-overwrite" 'test -f a.txt' "cmd_faker: sh $FAKE
research_agent: faker"
sed -i 's|^- <a user can.*|- Never delete customer records|; s|^- <what the night must not attempt.*|- Export customer records to CSV|' "$W/GOAL.md"
goal_line
card T-01 "make: a.txt"
runm --mode free
check "live run: dropped negation, Out of scope quote, and :999 ref are all refused" '[ "$RC" -eq 0 ] && grep -q "does not quote a line of GOAL.md" "$(TR)" && grep -q "quotes Out of scope tonight" "$(TR)" && grep -q "no reference, no decision" "$(TR)" && ! ls "$W"/work/X*.md >/dev/null 2>&1'
check "live run: a second research round cannot overwrite an already-filed brief" 'grep -q "a brief with that name was already filed tonight" "$(TR)" && grep -q "https://docs.stripe.com/api" "$W/runs/research-$(D)/d-name.md" && ! grep -q "mutated" "$W/runs/research-$(D)/d-name.md"'
fi

suite_end long-night 131
