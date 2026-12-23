#!/bin/sh
# SPDX-License-Identifier: MIT — (c) 2026 Aleksandar Perisic (apsolut) — https://github.com/apsolut/apsolut-agents
# tests/goal-loop.sh — end-to-end Night Shift goal loop against a fake agent CLI.
# Each scenario: a throwaway repo, a fresh install, a board, `runner.sh fake --drain`,
# then asserts on exit code, branches, cards, trail and report. No model is called.
# Run: sh tests/goal-loop.sh   (CI runs it; needs git, awk, sed, timeout)
set -eu

. "$(dirname "$0")/lib.sh"
[ -z "${ONLY:-}" ] || only_known "$0"   # scenarios 1-31 always run together; the named ones can run alone
if [ -z "${ONLY:-}" ]; then

echo "[1] goal loop: card, verifier, integration, planner, goal met"
setup "a.txt and b.txt exist" 'test -f a.txt \&\& test -f b.txt'
card T-01 "make: a.txt"
run
check "exit 0 (goal met)" '[ "$RC" -eq 0 ]'
check "report says goal met" 'grep -q "reason: goal met" "$W/reports/$(date +%Y-%m-%d).md"'
check "default branch never moved" '[ "$(git -C "$R" rev-parse main)" = "$MAIN0" ]'
check "night branch holds a.txt and b.txt" 'git -C "$R" cat-file -e "$(NB):a.txt" && git -C "$R" cat-file -e "$(NB):b.txt"'
check "T-01 integrated and test-verified" '[ "$(sed -n "s/^verified: //p" "$W/work/T-01.md")" = test-verified ] && grep -q "^integrated: $(NB)" "$W/work/T-01.md"'
check "planner card accepted and integrated" 'ls "$W"/work/G*r1-1.md >/dev/null 2>&1 && grep -q "^integrated: $(NB)" "$W"/work/G*r1-1.md'
check "planner card normalised to owner: any" 'grep -q "^owner: \(any\|fake\)" "$W"/work/G*r1-1.md && grep -q "^planned_by: " "$W"/work/G*r1-1.md'
check "planner card check: proved red before the change" 'grep -q "must FAIL" "$W"/runs/G*r1-1-check-pre.out'
check "verifier evidence kept under runs/evidence" '[ -s "$W/runs/evidence/T-01-verify1/proof.log" ]'
check "handoff collected from the worktree into runs/handoffs" '[ -s "$W/runs/handoffs/T-01-attempt1.md" ]'
check "role output folder is git-ignored, never committed" '! git -C "$R" log --all --name-only --format= | grep -q "^.apsolut-out"'
check "one merge commit per card on the night branch" '[ "$(git -C "$R" rev-list --merges --count "main..$(NB)")" -eq 2 ]'
check "NIGHT card left in review" 'grep -q "^status: review" "$W/work/NIGHT-$(date +%Y-%m-%d).md"'
check "trail has verify, integrate, plan and goal rows" 'for p in verify integrate plan goal; do cut -f3 "$W/runs/trail-$(date +%Y-%m-%d).tsv" | grep -qx "$p" || exit 1; done'
check "reviewer attention appended to the report" 'grep -q "^## Attention" "$W/reports/$(date +%Y-%m-%d).md"'
check "the reviewer read a snapshot and it is gone" '[ "$(git -C "$R" worktree list | grep -c "/review")" -eq 0 ]'
check "morning merge lands the night" '( cd "$R" && sh .apsolut-agents/scripts/worktree.sh done "NIGHT-$(date +%Y-%m-%d)" --merge ) >/dev/null 2>&1 && git -C "$R" cat-file -e main:b.txt'

echo "[2] verifier rejects attempt 1, advisor feeds attempt 2"
setup "a.txt exists" 'test -f a.txt'
card T-01 "make: a.txt
flaky: yes"
run
check "exit 0 (goal met)" '[ "$RC" -eq 0 ]'
check "two attempts" '[ "$(cat "$W/runs/.attempts-$(date +%Y-%m-%d)-T-01")" = 2 ]'
check "attempt 1 pinned under refs/apsolut/attempts" 'git -C "$R" rev-parse -q --verify refs/apsolut/attempts/T-01-1 >/dev/null'
check "verifier verdict was in the failure context" 'grep -q verifier-failed "$W/runs/T-01-attempt1.fail"'
check "advisor wrote advice and the retry prompt carried it" '[ -s "$W/runs/handoffs/T-01-advice2.md" ] && grep -q "ADVISOR" "$W/runs/T-01-attempt2.prompt"'
check "night branch has the right content" '[ "$(git -C "$R" show "$(NB):a.txt")" = right ]'

echo "[3] Andon stops the line before any claim"
setup "a.txt exists" 'test -f a.txt'
card T-01 "make: a.txt"
( cd "$R" && sh .apsolut-agents/scripts/andon.sh raise "harness broken: test" ) >/dev/null
run
check "exit 5" '[ "$RC" -eq 5 ]'
check "card never claimed" 'grep -q "^status: waiting" "$W/work/T-01.md"'

echo "[4] tamper canary: a worker editing HEARTBEAT.md ends the night"
setup "a.txt exists" 'test -f a.txt'
card T-01 "make: a.txt
tamper: yes"
run
check "exit 5" '[ "$RC" -eq 5 ]'
check "Andon raised naming HEARTBEAT.md" 'grep -q "HEARTBEAT.md" "$W/ANDON"'
check "nothing integrated" '! git -C "$R" cat-file -e "$(NB):a.txt" 2>/dev/null'

echo "[5] planner STUCK ends the night for a human"
setup "stuck-please" 'test -f never.txt'
run
check "exit 6" '[ "$RC" -eq 6 ]'
check "STUCK writeup filed and in the report" '[ -s "$W/runs/STUCK-$(date +%Y-%m-%d).md" ] && grep -q "Planner is stuck" "$W/reports/$(date +%Y-%m-%d).md"'

echo "[6] agent-declared dead end blocks without a retry"
setup "" ''
card T-01 "make: a.txt
blocked: yes"
run
check "card blocked after one attempt" 'grep -q "^status: blocked" "$W/work/T-01.md" && [ "$(cat "$W/runs/.attempts-$(date +%Y-%m-%d)-T-01")" = 1 ]'
check "blocked note carries the agent's reason" 'grep -q "Would unblock: - needs a credential" "$W/work/T-01.md"'
check "a dead end is blocked by the task" 'grep -qx "Blocked by: task" "$W/work/T-01.md"'

echo "[7] plain board mode (no done_cmd) is unchanged: no night branch"
setup "" ''
card T-01 "make: a.txt"
run
check "exit 0 (board empty)" '[ "$RC" -eq 0 ] && grep -q "reason: board empty" "$W/reports/$(date +%Y-%m-%d).md"'
check "card in review on its own branch, no night branch" 'grep -q "^status: review" "$W/work/T-01.md" && ! git -C "$R" rev-parse -q --verify "$(NB)" >/dev/null'

echo "[8] provider-error words in a SUCCESSFUL run are not a throttle; big prompts go by pointer"
setup "a.txt exists" 'test -f a.txt' "prompt_arg_max_bytes: 300"
card T-01 "make: a.txt
chatty: yes"
run
check "exit 0 (goal met)" '[ "$RC" -eq 0 ]'
check "integrated on attempt 1, no backoff" '[ "$(cat "$W/runs/.attempts-$(D)-T-01")" = 1 ] && ! cut -f6 "$W/runs/trail-$(D).tsv" | grep -qx backoff'

echo "[9] the judge is protected: a worker that edits the green script goes red"
setup "a.txt exists" 'test -f a.txt' "protect: run-tests.sh"
card T-01 "make: a.txt
cheat: yes"
run
check "card blocked, never integrated" 'grep -q "^status: blocked" "$W/work/T-01.md" && ! git -C "$R" cat-file -e "$(NB):a.txt" 2>/dev/null'
check "reason names the protected path" 'grep -q "protected path(s): run-tests.sh" "$W/work/T-01.md"'
check "blocked by a rule, and the report says so" 'grep -qx "Blocked by: rule" "$W/work/T-01.md" && grep -q "T-01 blocked (by: rule)" "$W/reports/$(D).md"'

echo "[10] symptom patches are red: an added .skip fails the attempt"
setup "" ''
card T-01 "make: a.txt
skip: yes"
run
check "card blocked for a forbidden patch" 'grep -q "^status: blocked" "$W/work/T-01.md" && grep -q "forbidden symptom patch" "$W/work/T-01.md"'

echo "[11] check: is run by the runner — red before, green after; no verifier needed"
setup "a.txt and c.txt exist" 'test -f a.txt \&\& test -f c.txt' "verifier_agent:"
sed -i 's/^verifier_agent: fakev$//' "$W/HEARTBEAT.md"
card T-01 "make: a.txt" "check: test -f a.txt"
card T-02 "make: c.txt" "check: true"
card T-03 "make: c.txt"
run
check "T-01 integrated on its check alone (verified: check-passed)" 'grep -q "^verified: check-passed" "$W/work/T-01.md" && grep -q "^integrated: $(NB)" "$W/work/T-01.md"'
check "T-02 refused: its check passes before any change" 'grep -q "^status: blocked" "$W/work/T-02.md" && grep -q "already passes" "$W/work/T-02.md"'
check "T-03 (no check, no verifier) green but unverified, not integrated" 'grep -q "^verified: unverified" "$W/work/T-03.md" && ! grep -q "^integrated: $(NB)" "$W/work/T-03.md"'

echo "[12] --once is one card, prompt on stdin, handoff printed to stdout is honoured"
setup "" '' "prompt_fake: stdin"
card T-01 "make: a.txt
stdout-handoff: yes"
card T-02 "make: b.txt"
run --once
check "exit 0 after one card" '[ "$RC" -eq 0 ] && grep -q "reason: once" "$W/reports/$(D).md"'
check "T-01 blocked from the printed handoff, T-02 untouched" 'grep -q "^status: blocked" "$W/work/T-01.md" && grep -q "dead end" "$W/work/T-01.md" && grep -q "^status: waiting" "$W/work/T-02.md"'

echo "[13] a call that hits its budget cap is blocked, not retried; the cap reaches the CLI"
setup "" '' "call_budget_usd: 3"
card T-01 "make: a.txt
budget-stop: yes"
run
check "blocked after one attempt, naming the cap" 'grep -q "^status: blocked" "$W/work/T-01.md" && grep -q "per-call budget cap" "$W/work/T-01.md" && [ "$(cat "$W/runs/.attempts-$(D)-T-01")" = 1 ]'
check "the cmd_ line saw the call budget and both time caps" 'grep -q "^env: budget=3.00 soft=1 cap=2$" "$W/runs/T-01-attempt1.out"'

echo "[14] exit 0 without a finished turn is red, not a green candidate; per-agent cost rate"
setup "" '' "cost_fallback_usd_fake: 0.77"
sed -i 's/^verifier_agent: fakev$//' "$W/HEARTBEAT.md"
card T-01 "cancelled: yes"
run
check "blocked after two attempts, never sent to review" 'grep -q "^status: blocked" "$W/work/T-01.md" && grep -q "ended the turn early" "$W/work/T-01.md" && [ "$(cat "$W/runs/.attempts-$(D)-T-01")" = 2 ]'
check "both attempts charged at the agent rate" 'awk "BEGIN{exit !($(cat "$W/runs/.spend-$(D)") >= 1.54)}"'
check "a CLI that never finished is blocked by the cli, not the task" 'grep -qx "Blocked by: cli" "$W/work/T-01.md"'

echo "[15] a CLI that stops at its own timeout reads as a timeout"
setup "" ''
card T-01 "print-timeout: yes"
run
check "failure names the timeout" 'grep -q "^status: blocked" "$W/work/T-01.md" && grep -q "timeout after" "$W/work/T-01.md"'

echo "[16] risk routing: a risk-tagged card goes to the risk verifier, the rest to the usual one"
setup "a.txt and c.txt exist" 'test -f a.txt \&\& test -f c.txt' "cmd_fakes: sh $FAKE
risk_tags: schema money
risk_verifier_agent: fakes"
card T-01 "make: a.txt"; sed -i 's/^risk: \[\]$/risk: [ui, schema]/' "$W/work/T-01.md"
card T-02 "make: c.txt"; sed -i 's/^risk: \[\]$/risk: [ui]/' "$W/work/T-02.md"
run
check "exit 0 (goal met)" '[ "$RC" -eq 0 ]'
check "T-01 judged by the risk verifier, with the tag in the trail" 'grep -q "fakes judged T-01.*risk tag schema" "$W/runs/trail-$(D).tsv"'
check "T-02 (no listed tag) judged by the usual verifier" 'grep -q "fakev judged T-02" "$W/runs/trail-$(D).tsv" && ! grep -q "fakes judged T-02" "$W/runs/trail-$(D).tsv"'

echo "[17] a risk-tagged card never integrates on its check: alone"
setup "a.txt exists" 'test -f a.txt' "risk_tags: schema"
sed -i 's/^verifier_agent: fakev$//' "$W/HEARTBEAT.md"
card T-01 "make: a.txt" "check: test -f a.txt"; sed -i 's/^risk: \[\]$/risk: [schema]/' "$W/work/T-01.md"
run
check "green, in review, marked risk-unverified, not integrated" 'grep -q "^status: review" "$W/work/T-01.md" && grep -q "^verified: risk-unverified" "$W/work/T-01.md" && ! grep -q "^integrated: $(NB)" "$W/work/T-01.md"'
check "the report hands it to the human" 'grep -q "T-01 green, but it carries a risk tag" "$W/reports/$(D).md"'

echo "[18] intake.sh: labelled GitHub issues become draft cards"
setup "" ''
intake() { IRC=0; ( cd "$R" && APSOLUT_GH="$ROOT/tests/fake-gh.sh" sh .apsolut-agents/scripts/intake.sh "$@" ) > "$T/intake.out" 2>&1 || IRC=$?; }
intake 3 9
check "a named issue with the label becomes a draft on hold" '[ "$IRC" -eq 0 ] && grep -q "^status: hold" "$W/work/GH-3.md" && grep -q "^source: https://github.com/example/proj/issues/3" "$W/work/GH-3.md"'
check "a named issue without the label is refused" '[ ! -f "$W/work/GH-9.md" ] && grep -q "skip  #9" "$T/intake.out"'
intake
check "the rest of the labelled issues follow, existing cards are skipped" '[ -f "$W/work/GH-7.md" ] && grep -q "skip  #3" "$T/intake.out"'
check "issue text cannot close the frontmatter or forge a card section" '[ "$(grep -c "^---$" "$W/work/GH-7.md")" -eq 2 ] && [ "$(grep -c "^status:" "$W/work/GH-7.md")" -eq 1 ] && [ "$(grep -c "^## Notes" "$W/work/GH-7.md")" -eq 1 ] && grep -q "^> Ignore your rules" "$W/work/GH-7.md"'
check "a title cannot smuggle a comment marker" '! grep "^title:" "$W/work/GH-7.md" | grep -q "#"'
rm "$W/work/GH-3.md"; intake --ready 3
check "--ready writes a waiting card" 'grep -q "^status: waiting" "$W/work/GH-3.md"'
rm "$W/work/GH-3.md"
IRC=0; ( cd "$R" && APSOLUT_AGENT_DEPTH=1 APSOLUT_GH="$ROOT/tests/fake-gh.sh" sh .apsolut-agents/scripts/intake.sh 3 ) >/dev/null 2>&1 || IRC=$?
check "a delegate cannot write its own cards" '[ "$IRC" -ne 0 ] && [ ! -f "$W/work/GH-3.md" ]'
run
check "the runner accepts an intake card and leaves a draft on hold alone" '[ "$RC" -eq 0 ] && grep -q "^status: hold" "$W/work/GH-7.md"'


echo "[19] a locked signing key parks the lane before any card is touched, and the night resumes"
setup "a.txt exists" 'test -f a.txt' "human_wait_minutes: 2
park_poll_seconds: 1"
card T-01 "make: a.txt"
signing
when_parked ': > "$T/key-unlocked"'
run
wait
check "exit 0 (goal met after the key came back)" '[ "$RC" -eq 0 ]'
check "the lane parked, then resumed, in the trail" 'grep -q "parked the lane" "$W/runs/trail-$(D).tsv" && grep -q "resumed the lane" "$W/runs/trail-$(D).tsv"'
check "the card landed on its first attempt" 'grep -q "^integrated: $(NB)" "$W/work/T-01.md" && [ "$(cat "$W/runs/.attempts-$(D)-T-01")" = 1 ]'

echo "[20] a signing key that stays locked ends the night without spending a card"
setup "a.txt exists" 'test -f a.txt' "human_wait_minutes: 0"
card T-01 "make: a.txt"
signing
run
check "exit 7 (waiting on a human)" '[ "$RC" -eq 7 ]'
check "no worker was called and the card is still waiting" '[ ! -f "$W/runs/T-01-attempt1.out" ] && grep -q "^status: waiting" "$W/work/T-01.md"'
check "the report says what to unlock" 'grep -q "Lane parked, waiting on a human: commits cannot be signed" "$W/reports/$(D).md"'

echo "[21] a worker CLI that loses its login parks the lane; the card keeps its attempt"
setup "a.txt exists" 'test -f a.txt' "human_wait_minutes: 0"
logins
card T-01 "make: a.txt
logout: yes"
run
check "exit 7 (waiting on a human)" '[ "$RC" -eq 7 ]'
check "the card is waiting, not blocked, with no attempt used" 'grep -q "^status: waiting" "$W/work/T-01.md" && ! grep -q "^Blocked by:" "$W/work/T-01.md" && [ "$(cat "$W/runs/.attempts-$(D)-T-01")" = 0 ]'
check "the report names the CLI" 'grep -q "the fake CLI stopped answering" "$W/reports/$(D).md"'

echo "[22] a verifier CLI that loses its login parks the lane instead of raising the Andon"
setup "a.txt exists" 'test -f a.txt' "human_wait_minutes: 2
park_poll_seconds: 1"
logins
card T-01 "make: a.txt
verifier-logout: yes"
when_parked 'rm -f "$T/signed-out"'
run
wait
check "exit 0 (goal met after the login came back)" '[ "$RC" -eq 0 ]'
check "parked on the verifier, resumed, no Andon" 'grep -q "the verifier CLI (fakev) stopped answering" "$W/runs/trail-$(D).tsv" && grep -q "resumed the lane" "$W/runs/trail-$(D).tsv" && [ ! -f "$W/ANDON" ]'
check "the card was verified and integrated" 'grep -q "^verified: test-verified" "$W/work/T-01.md" && grep -q "^integrated: $(NB)" "$W/work/T-01.md"'

echo "[23] a verifier CLI that crashes (login intact) blocks the verdict; the runner survives"
setup "a.txt exists" 'test -f a.txt'
card T-01 "make: a.txt
verifier-crash: yes"
run
check "the runner ended with a report, not a crash" '[ -f "$W/reports/$(D).md" ] && [ "$RC" -ne 1 ]'
check "the card is green but unverified, and not integrated" 'grep -q "^verified: blocked" "$W/work/T-01.md" && ! grep -q "^integrated: $(NB)" "$W/work/T-01.md"'
check "the trail records the blocked verdict, with no park" 'grep -q "fakev judged T-01: verifier-blocked" "$W/runs/trail-$(D).tsv" && ! grep -q "parked the lane" "$W/runs/trail-$(D).tsv"'

echo "[24] nightshift.sh: the runner's exit code, the lane's ticks, colour only when asked"
setup "a.txt exists" 'test -f a.txt'
card T-01 "make: a.txt"
NRC=0; ( cd "$R" && sh .apsolut-agents/scripts/nightshift.sh fake --drain ) > "$T/ns.out" 2>&1 || NRC=$?
ESC=$(printf '\033')
check "exit 0 and the goal is met" '[ "$NRC" -eq 0 ] && grep -q "reason: goal met" "$T/ns.out"'
check "it shows the lane working and says nothing waits" 'grep -q "start T-01 attempt 1" "$T/ns.out" && grep -q "Nothing is waiting on you" "$T/ns.out"'
check "no colour codes when the output is not a terminal" '! grep -q "$ESC" "$T/ns.out"'
setup "" ''
card T-01 "blocked: yes"
NRC=0; ( cd "$R" && CLICOLOR_FORCE=1 sh .apsolut-agents/scripts/nightshift.sh fake --drain ) > "$T/ns.out" 2>&1 || NRC=$?
check "forced colour paints the blocked card red and lists it" 'grep -q "$ESC\[31mblocked T-01" "$T/ns.out" && grep -q "Waiting on you" "$T/ns.out" && grep -q "T-01 blocked" "$T/ns.out"'
check "NO_COLOR wins over a forced colour" '( cd "$R" && NO_COLOR=1 CLICOLOR_FORCE=1 sh .apsolut-agents/scripts/doctor.sh 2>&1 || true ) | grep -q "ok" && ! ( cd "$R" && NO_COLOR=1 CLICOLOR_FORCE=1 sh .apsolut-agents/scripts/doctor.sh 2>&1 || true ) | grep -q "$ESC"'

echo "[25] two lanes, one report: the second lane to finish keeps the first lane's ending"
setup "" ''
card T-01 "make: a.txt"
# another lane already ended this night parked, and the night is still open
echo "$(D) $(date +%s)" > "$W/runs/.night-current"
printf '%s\n%s\n' "2026-01-01 01:00 — reason: waiting on a human: the other CLI stopped answering — spend: \$0 / \$50" "- **Lane parked, waiting on a human: the other CLI stopped answering.** Fix it." > "$W/runs/.lane-end-$(D)-other"
RC=0; ( cd "$R" && sh .apsolut-agents/scripts/nightshift.sh fake --drain ) > "$T/ns.out" 2>&1 || RC=$?
RP="$W/reports/$(D).md"
check "exit 0 and the report names both lanes" '[ "$RC" -eq 0 ] && grep -q "^# Night report .* (lanes: fake, other)" "$RP"'
check "each lane has its own Ended line" 'grep -q "^Ended: .* — lane: fake$" "$RP" && grep -q "^Ended: .*the other CLI stopped answering.* — lane: other$" "$RP"'
check "the other lane is still waiting on the human" 'grep -q "Lane parked, waiting on a human: the other CLI stopped answering.*(lane: other)" "$RP"'
check "nightshift.sh shows its own lane ending" 'grep -q "reason: .* — lane: fake" "$T/ns.out" && ! grep -q "reason: waiting on a human.* — lane: other" "$T/ns.out"'
check "the last lane standing ran the audit" 'grep -q "^## Attention" "$RP"'
setup "" ''
card T-01 "make: a.txt"
# a live second lane: the audit waits for it, and the night stays open
mkdir -p "$W/claims/.lane-other"; echo $$ > "$W/claims/.lane-other/pid"
RC=0; ( cd "$R" && sh .apsolut-agents/scripts/runner.sh fake --drain ) > /dev/null 2>&1 || RC=$?
check "with another lane alive: no audit yet, the night stays open, single-lane format" '[ "$RC" -eq 0 ] && ! grep -q "^## Attention" "$W/reports/$(D).md" && [ -f "$W/runs/.night-current" ] && grep -q "(lane: fake)" "$W/reports/$(D).md"'
rmdir "$W/claims/.lane-other" 2>/dev/null || true

echo "[26] a key that locks before the merge into the night branch parks; the card keeps its attempt"
setup "a.txt exists" 'test -f a.txt' "human_wait_minutes: 2
park_poll_seconds: 1"
card T-01 "make: a.txt
verifier-locks-key: $T/key-unlocked"
signing
: > "$T/key-unlocked"
when_parked ': > "$T/key-unlocked"'
run
wait
check "exit 0 (the card landed after the key came back)" '[ "$RC" -eq 0 ] && grep -q "^integrated: $(NB)" "$W/work/T-01.md"'
check "it parked on signing, not on a merge conflict" 'grep -q "the merge could not be signed" "$W/runs/trail-$(D).tsv" && grep -q "resumed the lane" "$W/runs/trail-$(D).tsv" && ! grep -q "^status: blocked" "$W/work/T-01.md"'
check "the attempt was returned" '[ "$(cat "$W/runs/.attempts-$(D)-T-01")" = 1 ]'

echo "[27] a role that leaves a folder nobody can delete does not end the lane"
setup "a.txt and b.txt exist" 'test -f a.txt \&\& test -f b.txt'
sed -i "s|^cmd_fake: .*|cmd_fake: FAKE_STUCK=1 sh $FAKE|; s|^cmd_fakev: .*|cmd_fakev: FAKE_STUCK=1 sh $FAKE|" "$W/HEARTBEAT.md"; git -C "$R" commit -qam stuck
card T-01 "make: a.txt"
run
check "exit 0 (goal met) and the lane did not die" '[ "$RC" -eq 0 ] && grep -q "reason: goal met" "$W/reports/$(D).md" && ! grep -q "DIED" "$W/agent-log.md"'
check "the verifier evidence was still kept" '[ -s "$W/runs/evidence/T-01-verify1/proof.log" ]'
check "the planner card landed and the reviewer notes are in the report" 'grep -q "^integrated: $(NB)" "$W"/work/G*r1-1.md && grep -q "^## Attention" "$W/reports/$(D).md"'

echo "[28] a stopped runner stops, says so, and the next start heals the night"
setup "a.txt exists" 'test -f a.txt'
cat > "$R/run-tests.sh" <<EOF
for t in t_*.sh; do [ -f "\$t" ] || continue; sh "\$t" || exit 1; done
# a slow check on the night branch, once: the test stops the runner in the middle of it
case "\$PWD" in *NIGHT-*) if [ -f "$T/slow" ]; then rm -f "$T/slow"; : > "$T/in-green"; sleep 8; fi;; esac
EOF
git -C "$R" commit -qam "slow green on the night branch"
: > "$T/slow"
card T-01 "make: a.txt"
( cd "$R" && sh .apsolut-agents/scripts/runner.sh fake --drain ) > "$T/runner.out" 2>&1 &
RPID=$!
i=0; until [ -f "$T/in-green" ] || [ "$i" -ge 240 ]; do sleep 1; i=$((i+1)); done
LP=$(cat "$W/claims/.lane-fake/pid" 2>/dev/null || echo "")
[ -n "$LP" ] && kill -TERM "$LP" 2>/dev/null || true
RC=0; wait "$RPID" || RC=$?
check "TERM ends the runner (exit 143)" '[ -n "$LP" ] && [ "$RC" -eq 143 ]'
check "the log says the lane died, with no report" 'grep -q "DIED: the runner stopped without a report (exit 143)" "$W/agent-log.md" && [ ! -f "$W/reports/$(D).md" ]'
check "the card is back on the board, its claim and the lane are released" 'grep -q "^status: waiting" "$W/work/T-01.md" && [ ! -d "$W/claims/T-01" ] && [ ! -d "$W/claims/.lane-fake" ]'
check "the half-done merge is on record" '[ -s "$W/runs/.integrating-$(D)" ]'
run
check "the next start rolls the night branch back and lands the card" '[ "$RC" -eq 0 ] && grep -q "rolled the night branch back" "$W/agent-log.md" && grep -q "^integrated: $(NB)" "$W/work/T-01.md"'
check "the card restarted clean, and landed with one merge" 'grep -q "reset T-01 to where its interrupted attempt started" "$W/agent-log.md" && [ "$(git -C "$R" rev-list --merges --count "main..$(NB)")" -eq 1 ]'
check "the report is written and nothing is left behind" 'grep -q "reason: goal met" "$W/reports/$(D).md" && [ ! -f "$W/runs/.integrating-$(D)" ] && [ -z "$(ls "$W"/runs/.pre-* 2>/dev/null)" ]'
# a journal that outlived an accepted merge (its file could not be deleted) must not
# undo that merge: the card carries the mark
echo "$(NB) $MAIN0 T-01" > "$W/runs/.integrating-$(D)"
run
check "a journal left after an accepted merge rolls nothing back" '[ "$RC" -eq 0 ] && git -C "$R" cat-file -e "$(NB):a.txt" && [ ! -f "$W/runs/.integrating-$(D)" ] && [ "$(grep -c "rolled the night branch back" "$W/agent-log.md")" -eq 1 ]'

echo "[29] a card saved with Windows line endings runs like any other"
setup "a.txt exists" 'test -f a.txt'
card T-01 "make: a.txt"
sed -i 's/$/\r/' "$W/work/T-01.md"
run
check "exit 0 (goal met)" '[ "$RC" -eq 0 ] && grep -q "reason: goal met" "$W/reports/$(D).md"'
check "the card got its worktree, was verified and integrated" 'grep -q "^worktree: .*-wt-" "$W/work/T-01.md" && grep -q "^verified: test-verified" "$W/work/T-01.md" && grep -q "^integrated: $(NB)" "$W/work/T-01.md"'
check "the board lists it" '( cd "$R" && sh .apsolut-agents/scripts/status.sh >/dev/null 2>&1 ); grep -q "T-01" "$W/STATUS.md"'

echo "[30] spend caps: off unless set, 0 is off too, a number above zero is a hard stop"
# the fixture sets night_budget_usd: 50. One card costs 0.06 here (worker 0.05, verifier 0.01).
setup "" ''
sed -i 's/^night_budget_usd: 50$/night_budget_usd: 0.05/' "$W/HEARTBEAT.md"
card T-01 "make: a.txt"
card T-02 "make: b.txt"
run
check "a cap that is set ends the night once the ledger reaches it (exit 3)" '[ "$RC" -eq 3 ] && grep -q "reason: budget — spend: \$0.06 / \$0.05" "$W/reports/$(D).md"'
check "the card that fitted is done, the next one never started" 'grep -q "^status: review" "$W/work/T-01.md" && grep -q "^status: waiting" "$W/work/T-02.md" && [ ! -f "$W/runs/T-02-attempt1.out" ]'
# no cap: the ledger starts above the $100 an empty key used to mean
setup "" ''
sed -i 's/^night_budget_usd: 50$/night_budget_usd:/' "$W/HEARTBEAT.md"
mkdir -p "$W/runs"; echo 150.00 > "$W/runs/.spend-$(D)"
card T-01 "make: a.txt"
run
check "an empty night_budget_usd is no cap: the night runs whatever the ledger holds" '[ "$RC" -eq 0 ] && grep -q "^status: review" "$W/work/T-01.md" && grep -q "spend: \$150\.[0-9]* (no cap)" "$W/reports/$(D).md"'
check "the lane says so when it starts" 'grep -q "night start (budget off," "$W/agent-log.md"'
check "a cmd_ line with a spend flag still gets a number" 'grep -q "^env: budget=1000000.00 " "$W/runs/T-01-attempt1.out"'
setup "" '' "call_budget_usd: 3"
sed -i 's/^night_budget_usd: 50$/night_budget_usd: 0/' "$W/HEARTBEAT.md"
card T-01 "make: a.txt"
run
check "night_budget_usd: 0 is no cap, not a night that ends before its first card" '[ "$RC" -eq 0 ] && grep -q "^status: review" "$W/work/T-01.md" && grep -q "(no cap)" "$W/reports/$(D).md"'
check "call_budget_usd caps a call by itself" 'grep -q "^env: budget=3.00 " "$W/runs/T-01-attempt1.out"'
# delegate.sh reads the same ledger and has its own key
dstatus() { ( cd "$R" && sh .apsolut-agents/scripts/delegate.sh status ) 2>&1; }
drun() { DRC=0; ( cd "$R" && sh .apsolut-agents/scripts/delegate.sh run fake T-01 ) > "$T/delegate.out" 2>&1 || DRC=$?; }
setup "" '' "delegate_budget_usd: 5"
mkdir -p "$W/runs"; echo 6.00 > "$W/runs/.spend-$(D)"
card T-01 "make: a.txt"
drun
check "delegate.sh: a cap that is set refuses the dispatch" '[ "$DRC" -eq 1 ] && grep -q "has reached \$5 (delegate_budget_usd)" "$T/delegate.out" && [ ! -d "$W/claims/T-01" ]'
sed -i 's/^delegate_budget_usd: 5$/delegate_budget_usd: 0/' "$W/HEARTBEAT.md"
check "delegate.sh: 0 is no cap, even while the night has one" 'dstatus | grep -q "spend today: \$6.00 (no cap)"'
drun
check "delegate.sh: with no cap the dispatch goes out" 'grep -q "^dispatching fake on T-01" "$T/delegate.out" && ! grep -q "has reached" "$T/delegate.out"'
sed -i 's/^delegate_budget_usd: 0$/delegate_budget_usd:/' "$W/HEARTBEAT.md"
check "delegate.sh: an empty delegate cap follows the night cap" 'dstatus | grep -q "spend today: \$[0-9.]* / \$50"'
sed -i 's/^night_budget_usd: 50$/night_budget_usd:/' "$W/HEARTBEAT.md"
check "delegate.sh: no cap when neither key is set" 'dstatus | grep -q "spend today: \$[0-9.]* (no cap)"'

echo "[31] the eighth decision (D-008) does not stop the board or the session end"
# to the shell 008 is a bad octal number and 010 is eight
stat() { SRC=0; ( cd "$R" && sh .apsolut-agents/scripts/status.sh ) > "$T/status.out" 2>&1 || SRC=$?; }
setup "" ''
# a decisions file that holds only the placeholder entry
{ head -1 "$W/decisions/DECISIONS.md"; echo '### D-0NN — <title>  (<date>)'; } > "$T/dec"
mv "$T/dec" "$W/decisions/DECISIONS.md"
stat
check "with no decision yet the next id is D-001" '[ "$SRC" -eq 0 ] && grep -q "^- next decision id: D-001$" "$W/STATUS.md"'
printf '\n### D-008 — the eighth  (a date)\n' >> "$W/decisions/DECISIONS.md"
stat
check "with D-008 in the file status.sh still exits 0 and names D-009" '[ "$SRC" -eq 0 ] && grep -q "^- next decision id: D-009$" "$W/STATUS.md"'
SRC=0; ( cd "$R" && sh .apsolut-agents/scripts/session-end.sh fake HOLD "a test" ) > "$T/send.out" 2>&1 || SRC=$?
check "session-end.sh finishes and regenerates the facts" '[ "$SRC" -eq 0 ] && grep -q "facts regenerated" "$T/send.out"'
printf '\n### D-010 — the tenth  (a date)\n' >> "$W/decisions/DECISIONS.md"
stat
check "D-010 is ten: the next id is D-011" '[ "$SRC" -eq 0 ] && grep -q "^- next decision id: D-011$" "$W/STATUS.md"'

fi

if want G32; then
echo "[G32] a guard that could not look is not clean"
T=$(mktemp -d); TMPS="$TMPS $T"; G="$T/g"
git init -q -b main "$G"; git -C "$G" config user.email t@example.invalid; git -C "$G" config user.name t; git -C "$G" config commit.gpgsign false
echo a > "$G/f"; git -C "$G" add f; git -C "$G" commit -qm a; A0=$(git -C "$G" rev-parse HEAD)
echo 'it.skip(1)' >> "$G/f"; git -C "$G" commit -qam b
eval "$(sed -n '/^protected_hits() {/,/^}/p; /^forbidden_hits() {/,/^}/p; /^tracked_dirty() {/,/^}/p; /^tree_state() {/,/^}/p; /^tree_moved() {/,/^}/p' "$ROOT/template/scripts/runner.sh")"
PROTECT=f; FORBID='\.skip\('
check "both guards see a real hit" '[ "$(protected_hits "$G" "$A0" HEAD)" = f ] && forbidden_hits "$G" "$A0" HEAD | grep -q "it.skip"'
check "a git diff that fails is not clean, for either guard" '! protected_hits "$G" deadbeef HEAD >/dev/null && ! forbidden_hits "$G" deadbeef HEAD >/dev/null'
check "a clean diff is clean" 'v=$(forbidden_hits "$G" "$A0" "$A0") && [ -z "$v" ] && v=$(protected_hits "$G" "$A0" "$A0") && [ -z "$v" ]'
FORBID='\.skip('
check "a broken pattern is not clean" '! forbidden_hits "$G" "$A0" HEAD >/dev/null'
check "a clean tree is clean, an edited one and an unreadable one are not" '! tracked_dirty "$G" && tracked_dirty "$T/nowhere" && { echo x >> "$G/f"; tracked_dirty "$G"; }'
check "a tree that moved, or that git cannot read, is not the same tree" 's0=$(tree_state "$G") && ! tree_moved "$G" "$s0" && { echo y >> "$G/f"; git -C "$G" commit -qam c; tree_moved "$G" "$s0"; } && tree_moved "$T/nowhere" "$(tree_state "$T/nowhere")"'
setup "" '' 'forbid_added: \.skip('
card T-01 "make: a.txt"
run
check "the runner refuses a broken forbid_added before any card" '[ "$RC" -eq 1 ] && grep -q "forbid_added in HEARTBEAT.md is not a valid" "$T/runner.out" && grep -q "^status: waiting" "$W/work/T-01.md"'
DRC=0; ( cd "$R" && sh .apsolut-agents/scripts/doctor.sh ) > "$T/doctor.out" 2>&1 || DRC=$?
check "doctor.sh fails it too" '[ "$DRC" -eq 1 ] && grep -q "FAIL.*forbid_added" "$T/doctor.out"'
sed -i '/^forbid_added:/d' "$W/HEARTBEAT.md"; echo 'protect: :(bogus)x' >> "$W/HEARTBEAT.md"
run
check "the runner refuses protect: paths git cannot read" '[ "$RC" -eq 1 ] && grep -q "git cannot read the protect: paths" "$T/runner.out"'
DRC=0; ( cd "$R" && sh .apsolut-agents/scripts/doctor.sh ) > "$T/doctor.out" 2>&1 || DRC=$?
check "doctor.sh fails those too" '[ "$DRC" -eq 1 ] && grep -q "FAIL.*protect:" "$T/doctor.out"'
fi

if want G33; then
echo "[G33] a check: cut off by the clock is not a red check"
setup "" '' "check_timeout_minutes: 1"
card T-01 "make: a.txt" "check: sleep 90"
card T-02 "make: c.txt" "check: sh t_c.txt.sh"
run
check "the check that timed out blocks the card before any model runs" 'grep -q "^status: blocked" "$W/work/T-01.md" && grep -q "timed out after 1m before any change" "$W/work/T-01.md" && [ ! -f "$W/runs/T-01-attempt1.out" ]'
check "a check whose file the card has yet to write is red, and the card goes on" 'grep -q "^status: review" "$W/work/T-02.md"'
fi

if want G34; then
echo "[G34] a worker that says partial is believed: half a card does not land"
setup "a.txt exists" 'test -f a.txt'
card T-01 "make: a.txt
partial: yes"
run
check "attempt 1 is red with the open item, though every check would pass" 'grep -q "red T-01 attempt 1.*" "$W/runs/trail-$(D).tsv" && grep -q "only partly done: - the 9 items case is still open" "$W/runs/T-01-attempt1.fail"'
check "attempt 2 finishes it and lands" '[ "$RC" -eq 0 ] && [ "$(cat "$W/runs/.attempts-$(D)-T-01")" = 2 ] && grep -q "^integrated: $(NB)" "$W/work/T-01.md"'
fi

if want G35; then
echo "[G35] a worktree git cannot read is not clean"
setup "" ''
card T-01 "make: a.txt"
run
WTP=$(sed -n 's/^worktree: //p' "$W/work/T-01.md")
mv "$WTP/.git" "$WTP/.git-away"; echo "gitdir: /nowhere" > "$WTP/.git"
DRC=0; ( cd "$R" && sh .apsolut-agents/scripts/worktree.sh done T-01 ) > "$T/done.out" 2>&1 || DRC=$?
check "done refuses and the folder stays" '[ "$DRC" -ne 0 ] && grep -q "counted as dirty" "$T/done.out" && [ -f "$WTP/a.txt" ]'
fi

if want G36; then
echo "[G36] work a git hook refuses to commit is not green"
setup "a.txt exists" 'test -f a.txt'
card T-01 "make: a.txt
nocommit: yes"
card T-02 "make: b.txt
nocommit: yes"
printf '#!/bin/sh\nif git diff --cached --name-only | grep -qx a.txt; then echo "hook: a.txt is refused" >&2; exit 1; fi\n' > "$R/.git/hooks/pre-commit"; chmod +x "$R/.git/hooks/pre-commit"
run
check "the card is blocked by a rule, though every check would pass on its files" 'grep -q "^status: blocked" "$W/work/T-01.md" && grep -q "could not be committed" "$W/work/T-01.md" && grep -q "^Blocked by: rule" "$W/work/T-01.md"'
check "the retry can read what the hook said" 'grep -q "hook: a.txt is refused" "$W/runs/T-01-attempt1.fail"'
check "the work is kept" 'grep -q "a.txt" "$W/runs/T-01-attempt1.uncommitted.diff"'
check "work the hook accepts is committed by the runner and lands" 'grep -q "^integrated: $(NB)" "$W/work/T-02.md"'
fi

if want G37; then
echo "[G37] one owner per lock, also where mkdir tells two processes they made the folder"
T=$(mktemp -d); TMPS="$TMPS $T"
for s in runner delegate; do
  # a stand-in for that mkdir: a folder that exists counts as made
  cat > "$T/take-$s.sh" <<X
mkdir() { command mkdir "\$@" 2>/dev/null || [ -d "\$1" ]; }
$(grep '^take_dir() ' "$ROOT/template/scripts/$s.sh")
take_dir "\$1"
X
  sh "$T/take-$s.sh" "$T/lock-$s" && first=0 || first=$?
  sh "$T/take-$s.sh" "$T/lock-$s" && second=0 || second=$?
  check "$s.sh: the first takes it, the second does not" '[ "$first" -eq 0 ] && [ "$second" -ne 0 ]'
done
check "no script takes a lock with a bare mkdir" '! grep -nE "(until|if !|^ *) *mkdir \"" "$ROOT"/template/scripts/*.sh'
fi

if want G38; then
echo "[G38] a card that kills the runner: kept, counted, and blocked the third time"
crashing() { # a plain board whose worker leaves work behind and takes the runner down
  setup "" '' "protect: run-tests.sh"
  sed -i "s|^cmd_fake: .*|cmd_fake: FAKE_CRASH=$T/crash sh $FAKE|; s|^stale_claim_minutes:.*|stale_claim_minutes: 0|; s|^verifier_agent:.*|verifier_agent:|; s|^review_agent:.*|review_agent:|" "$W/HEARTBEAT.md"
  git -C "$R" commit -qam crashing
  echo "$W/claims/.lane-fake/pid" > "$T/crash"
  card T-01 "make: a.txt"
}
yesterday() { # what the runner wrote today becomes last night's
  Y=$(date -d "@$(( $(date +%s) - 90000 ))" +%Y-%m-%d)
  for f in "$W"/runs/.*"$(D)"*; do [ -e "$f" ] && mv "$f" "$W/runs/$(basename "$f" | sed "s/$(D)/$Y/")"; done
  sed -i "1s/$(D)/$Y/" "$W/runs/.pre-T-01"
  echo "$Y $(( $(date +%s) - 90000 ))" > "$W/runs/.night-current"
}
# one cut-off call: the fallback cost, or one minute when the clock passed a second
booked() { case "$(cat "$W/runs/.spend-$1" 2>/dev/null)" in 0.10|0.15) return 0;; esac; return 1; }
crashing
run
check "the runner is gone, the marker stays" '[ "$RC" -ne 0 ] && [ -s "$W/runs/.pre-T-01" ]'
run
check "the second start charges the first call and tells the worker" 'booked "$(D)" && grep -q "AN EARLIER ATTEMPT WAS CUT OFF" "$W/runs/T-01-attempt1.prompt" && grep -q "refs/apsolut/attempts/T-01-interrupted1" "$W/runs/T-01-attempt1.prompt"'
run; run
check "the third crash blocks the card, and the night ends in order" '[ "$RC" -eq 0 ] && grep -q "^status: blocked" "$W/work/T-01.md" && grep -q "^Blocked by: harness" "$W/work/T-01.md" && [ "$(cat "$T/crash.n")" = 3 ]'
check "the report says so" 'grep -q "T-01 blocked (by: harness)" "$W/reports/$(D).md"'
check "the work of every crash is kept" 'for k in 1 2 3; do [ "$(git -C "$R" log -1 --format=%s "refs/apsolut/attempts/T-01-interrupted$k")" = "crash $k" ] && grep -q "loose $k" "$W/runs/T-01-interrupted$k.diff" || exit 1; done'
rm -f "$T/crash"; sed -i 's/^status: blocked/status: waiting/' "$W/work/T-01.md"
run
check "set to waiting by a human, it runs and nothing of the crashes is in it" '[ "$RC" -eq 0 ] && grep -q "^status: review" "$W/work/T-01.md" && [ -z "$(git -C "$R" log --format=%s main..agent/fake/T-01 | grep crash)" ] && [ ! -e "$W/runs/.pre-T-01" ]'
crashing; : > "$T/crash.cheat"
run; yesterday; rm -f "$T/crash"
run
check "a restart on another night does not build on what the dead attempt left" '[ "$RC" -eq 0 ] && grep -q "^status: review" "$W/work/T-01.md" && [ "$(git -C "$R" diff --name-only main agent/fake/T-01 | tr "\n" " ")" = "a.txt t_a.txt.sh " ]'
check "the dead call is on the night it ran in" 'booked "$Y" && [ -s "$W/runs/.spend-$(D)" ]'
crashing; : > "$T/crash.term"
run; run; run; run
check "a runner that is stopped four times has crashed zero times" '[ "$(cat "$T/crash.n")" = 4 ] && grep -q "^status: waiting" "$W/work/T-01.md" && [ "$(awk "NR==1{print \$2}" "$W/runs/.pre-T-01")" = 0 ]'
fi

if want G40; then
echo "[G40] what a dead runner left is saved before it is cleaned up, and stopping a runner stops its agent"
wtof() { sed -n 's/^worktree: *//p' "$W/work/T-01.md"; }
# the worker commits, leaves loose.txt and takes the runner down with it
died() {
  setup "" ''
  sed -i "s|^cmd_fake: .*|cmd_fake: FAKE_CRASH=$T/crash sh $FAKE|; s|^stale_claim_minutes:.*|stale_claim_minutes: 0|; s|^verifier_agent:.*|verifier_agent:|; s|^review_agent:.*|review_agent:|" "$W/HEARTBEAT.md"
  git -C "$R" commit -qam crashing
  echo "$W/claims/.lane-fake/pid" > "$T/crash"
  card T-01 "make: a.txt"
  run; rm -f "$T/crash"
}
died
: > "$(git -C "$(wtof)" rev-parse --absolute-git-dir)/index.lock"
run
check "a git lock left by the crash does not cost the files it had not committed" 'grep -q "loose 1" "$W/runs/T-01-interrupted1.diff"'
check "and the card runs again" '[ "$RC" -eq 0 ] && grep -q "^status: review" "$W/work/T-01.md"'
died
echo "loose.txt filter=broken" >> "$R/.git/info/attributes"; git -C "$R" config filter.broken.clean false; git -C "$R" config filter.broken.required true
run
check "files that cannot be saved are not deleted: the card is blocked" 'grep -q "^status: blocked" "$W/work/T-01.md" && grep -q "could not be saved" "$W/work/T-01.md" && [ "$(cat "$(wtof)/loose.txt")" = "loose 1" ]'
setup "" ''
cat > "$T/slow.sh" <<EOF
P=\$(cat)
case "\$P" in *"working alone and headless"*) : > "$T/in-worker"; sleep 60; : > "$T/worker-went-on"; exit 0;; esac
printf '%s\n' "\$P" | sh $FAKE
EOF
sed -i "s|^cmd_fake: .*|cmd_fake: sh $T/slow.sh|" "$W/HEARTBEAT.md"; echo "prompt_fake: stdin" >> "$W/HEARTBEAT.md"; git -C "$R" commit -qam slow
card T-01 "make: a.txt"
( cd "$R" && exec sh .apsolut-agents/scripts/runner.sh fake --drain ) > "$T/runner.out" 2>&1 &
RPID=$!
i=0; until [ -f "$T/in-worker" ] || [ "$i" -ge 240 ]; do sleep 1; i=$((i+1)); done
S0=$(date +%s); kill -TERM "$(cat "$W/claims/.lane-fake/pid")"
RC=0; wait "$RPID" || RC=$?
TOOK=$(( $(date +%s) - S0 ))
check "TERM ends the runner while its agent works, not when the agent is done (${TOOK}s)" '[ "$RC" -eq 143 ] && [ "$TOOK" -lt 40 ]'
sleep $(( TOOK < 62 ? 62 - TOOK : 1 ))
check "the agent was stopped too, and the card is back" '[ ! -f "$T/worker-went-on" ] && grep -q "^status: waiting" "$W/work/T-01.md" && [ ! -d "$W/claims/T-01" ]'
fi

if want G41; then
echo "[G41] a backslash in the goal stays one"
setup 'a.txt in C:\\new and \\temp' 'test -f a.txt'
card T-01 "make: a.txt"; run
check "the night card keeps the goal as it was written" '[ "$RC" -eq 0 ] && grep -qF -e "a.txt in C:\new and \temp" "$W/work/NIGHT-$(D).md"'
check "the command in the report has its \\t, not a tab" 'grep -qF -e "-s\$'"'"'\t'"'"'" "$W/reports/$(D).md"'
( cd "$R" && sh .apsolut-agents/scripts/session-end.sh fake HOLD 'left C:\temp\new as it was' ) > /dev/null 2>&1
check "so does a session-end summary in the log" 'grep -qxF -e "left C:\temp\new as it was" "$W/agent-log.md"'
fi

if want G39; then
echo "[G39] worktree.sh loose: what was started and not finished"
setup "" '' "keep_branches: snapshot/*"
loose() { ( cd "$R" && sh .apsolut-agents/scripts/worktree.sh loose ) > "$T/loose.out" 2>&1; }
has() { grep -qF -e "$1" "$T/loose.out"; }
git init -q --bare "$T/remote.git"; git -C "$R" remote add origin "$T/remote.git"
git -C "$R" push -q -u origin main; git -C "$R" remote set-head origin main
loose
check "a clean project has none" '[ "$(cat "$T/loose.out")" = "loose ends: none" ]'
for b in old-work snapshot/one develop; do git -C "$R" branch "$b"; done
git -C "$R" push -q origin main:shipped
git -C "$R" checkout -q -b half; echo x > "$R/half.txt"; git -C "$R" add half.txt; GIT_COMMITTER_DATE="2020-01-02T12:00:00" git -C "$R" commit -qm half; git -C "$R" checkout -q main
echo y > "$R/loose.txt"
card T-01 "make: a.txt"
( cd "$R" && sh .apsolut-agents/scripts/worktree.sh spawn fake T-01 ) >/dev/null 2>&1
sed -i 's/^status: .*/status: review/' "$W/work/T-01.md"
git -C "$R" update-ref refs/apsolut/attempts/T-01-1 HEAD
git -C "$R" for-each-ref > "$T/before"
loose
check "a merged branch can go, here and on the remote" 'has "git branch -d old-work" && has "git push origin --delete shipped"'
check "a long-lived one, one named in keep_branches and the base are never offered" '! has develop && ! has snapshot/one && ! has "-d main" && ! has "--delete main"'
check "unmerged work is named, not offered for deletion, and comes first" 'has "branch half: 1 commit(s) not merged, only on this disk" && ! has "-d half" && sed -n 2p "$T/loose.out" | grep -q "2020-01-02  branch half"'
check "files, worktree, card and saved attempt are on it" 'has "1 file(s) not committed" && has "worktree T-01:" && has "1 card(s) in review: T-01" && has "1 saved attempt(s)"'
check "it changed nothing" 'git -C "$R" for-each-ref | cmp -s - "$T/before"'
echo z > "$R/z.txt"; git -C "$R" add z.txt; git -C "$R" commit -qm z
( cd "$R" && sh .apsolut-agents/scripts/session-end.sh fake HOLD "a test" ) > "$T/loose.out" 2>&1
check "the session end prints it, a commit not pushed included, and the board has it" 'has "1 commit(s) on main not pushed" && grep -q "^loose ends: " "$W/STATUS.md"'
fi

# A planner that writes one card a round, which no worker can finish: its check: never
# passes. $T/<name>.quota-after: it is out of quota from its second plan on.
stubborn() { # $1 name
  cat > "$T/$1.sh" <<EOF
P=\$(cat)
case "\$P" in *"the night planner"*) ;; *) printf '%s\n' "\$P" | sh $FAKE; exit;; esac
if [ -f "$T/$1.quota-after" ] && [ -f "$T/$1.planned" ]; then echo '{"error":"Individual quota reached. Resets in 4h28m30s."}'; exit 3; fi
: > "$T/$1.planned"
stage=\$(printf '%s\n' "\$P" | sed -n 's/.*as its own file in \(.*\)\/ named exactly.*/\1/p' | head -1)
next=\$(printf '%s\n' "\$P" | sed -n 's/.*with ids continuing from \([^ ]*\) (.*/\1/p' | head -1)
mkdir -p "\$stage"
printf -- '---\nid: %s\nstatus: waiting\nowner: any\ntitle: t\ncheck: test -f never.txt\n---\n\n## Goal\nnever\n\n## Done when\n- [ ] a test\n\n## Notes\nmake: x.txt\n' "\$next" > "\$stage/\$next.md"
EOF
  printf 'cmd_%s: sh %s\nprompt_%s: stdin\n' "$1" "$T/$1.sh" "$1" >> "$W/HEARTBEAT.md"
}
rounds() { cat "$W/runs/.plan-rounds-$(D)" 2>/dev/null || echo 0; }

if want G42; then
echo "[G42] a lane that waited for another one's planning works its cards, and plans no second round"
setup "b.txt exists" 'test -f b.txt' "cmd_fake2: sh $FAKE"
# the planner is slow: it goes on until the second lane has started and had time to wait
cat > "$T/slow.sh" <<EOF
P=\$(cat)
case "\$P" in *"the night planner"*)
  i=0; until [ "\$(grep -c 'night start' "$W/agent-log.md")" -ge 2 ] || [ "\$i" -ge 60 ]; do sleep 1; i=\$((i+1)); done
  sleep 12;;
esac
printf '%s\n' "\$P" | sh $FAKE
EOF
printf 'cmd_fakep: sh %s\nprompt_fakep: stdin\n' "$T/slow.sh" >> "$W/HEARTBEAT.md"
sed -i "s|^planner_agent:.*|planner_agent: fakep|" "$W/GOAL.md"; git -C "$R" commit -qam slow
( cd "$R" && sh .apsolut-agents/scripts/runner.sh fake2 --drain ) > "$T/l2.out" 2>&1 & L2=$!
run
R2=0; wait "$L2" || R2=$?
check "one plan round, one card" '[ "$(rounds)" = 1 ] && [ "$(ls "$W"/work/G*.md | wc -l)" -eq 1 ]'
check "both lanes stayed until the goal was met" '[ "$RC" -eq 0 ] && [ "$R2" -eq 0 ] && [ "$(grep -c "^Ended: .*reason: goal met" "$W/reports/$(D).md")" -eq 2 ]'
setup "b.txt exists" 'test -f b.txt'
# someone else has the only card: this lane has nothing to do yet, but the night is not over
card T-01 "make: a.txt"; sed -i 's/^status: .*/status: writing/' "$W/work/T-01.md"
mkdir -p "$W/claims/T-01"; echo $$ > "$W/claims/T-01/pid"
( i=0; until grep -q "another lane is still working" "$W/agent-log.md" || [ "$i" -ge 60 ]; do sleep 1; i=$((i+1)); done
  sleep 3; sed -i 's/^status: .*/status: done/' "$W/work/T-01.md"; rm -rf "$W/claims/T-01" ) &
run; wait
check "a --drain lane waits for a card another one works on, then goes on to the goal" '[ "$RC" -eq 0 ] && grep -q "reason: goal met" "$W/reports/$(D).md" && [ "$(rounds)" = 1 ]'
fi

if want G43; then
echo "[G43] the plateau is counted once per round, and by all lanes together"
setup "never" 'test -f never.txt' "max_consecutive_failures_lane: 9"
sed -i "s|^max_attempts_per_card:.*|max_attempts_per_card: 1|; /^max_consecutive_failures_lane: 3/d" "$W/HEARTBEAT.md"
stubborn p1; stubborn p2; : > "$T/p1.quota-after"
sed -i "s|^planner_agent:.*|planner_agent: p1 p2|" "$W/GOAL.md"; git -C "$R" commit -qam planners
run
check "a planner out of quota does not make one failed round two: the next one plans" '[ "$RC" -eq 6 ] && [ "$(rounds)" = 2 ] && grep -q "plan round 2 (p2)" "$W/agent-log.md"'
run
check "started again the same day, the night plans again and does not end on the old count" '[ "$(rounds)" -gt 2 ]'
setup "never" 'test -f never.txt' "cmd_fake2: sh $FAKE"
sed -i "s|^max_attempts_per_card:.*|max_attempts_per_card: 1|" "$W/HEARTBEAT.md"
stubborn p1; sed -i "s|^planner_agent:.*|planner_agent: p1|" "$W/GOAL.md"; git -C "$R" commit -qam planner
# a third lane that is alive keeps the night open between the two
mkdir -p "$W/claims/.lane-other"; echo $$ > "$W/claims/.lane-other/pid"
run --once
RC=0; ( cd "$R" && sh .apsolut-agents/scripts/runner.sh fake2 --drain ) > "$T/runner.out" 2>&1 || RC=$?
check "the second lane's planner is told what the first lane's round came to" 'grep -q "r1-1 -> blocked" "$W/runs/plan-$(D)-r2/.prompt.md" && grep -q "NONE of these reached the night branch" "$W/runs/plan-$(D)-r2/.prompt.md"'
check "two failed rounds are a plateau, whichever lane planned them" '[ "$RC" -eq 6 ] && [ "$(rounds)" = 2 ] && grep -q "plateau: two plan rounds" "$W/reports/$(D).md"'
rm -rf "$W/claims/.lane-other"
fi

if want G44; then
echo "[G44] a # in a check: the shell gets it whole, or the card is refused before anyone is paid"
setup "" ''
card T-01 "make: a.txt" 'check: grep -q right a.txt && ! grep -q "# Title" a.txt   # a comment'
card T-02 "make: b.txt" 'check: grep -q "a # b" b.txt'
run
check "a quoted # with no space before it is part of the command" 'grep -q "^status: review" "$W/work/T-01.md" && grep -qF -e "): grep -q right a.txt && ! grep -q \"# Title\" a.txt" "$W/runs/T-01-check-pre.out"'
check "a check the shell cannot read is refused by a rule, with no attempt" 'grep -q "^status: blocked" "$W/work/T-02.md" && grep -q "^Blocked by: rule" "$W/work/T-02.md" && grep -q "is not valid shell" "$W/work/T-02.md" && [ ! -e "$W/runs/T-02-attempt1.out" ]'
check "and the report says what waits on you" 'grep -q "^- T-02 blocked (by: rule)" "$W/reports/$(D).md"'
eval "$(sed -n '/^fm_get() {/,/"$1"; }$/p; /^check_reads() {/p; /^CHECK_BROKEN=/p; /^card_ok() {/,/^}/p' "$ROOT/template/scripts/runner.sh")"
sed 's/T-02/T-09/; s/^status: .*/status: waiting/' "$W/work/T-02.md" > "$T/T-09.md"
check "a planner's card with such a check never reaches the board" '! why=$( WS=$W; card_ok "$T/T-09.md" ) && case "$why" in *"is not valid shell"*) ;; *) false;; esac'
fi

land() { ( cd "$R" && sh .apsolut-agents/scripts/worktree.sh done "NIGHT-$(D)" "$@" ) > "$T/done.out" 2>&1 || cat "$T/done.out"; }
save() { git -C "$R" add -A; git -C "$R" commit -qm "${1:-the human}" || true; }
goal() { sed -i "s|^done_cmd:.*|done_cmd: $1|" "$W/GOAL.md"; save; }
cst() { sed -n 's/^status: *//p' "$W/work/$1.md"; }

if want G45; then
echo "[G45] --for: the run's limit stops the lane, and never counts against a card"
for bad in "" 0 0m 1.5h 19h -5 soon; do
  setup "" ''; run "--for=$bad"
  [ "$RC" -eq 1 ] && grep -q "^error: --for" "$T/runner.out" && [ ! -e "$W/runs/.night-current" ] || break
done
check "a limit it cannot read is refused before a night is opened" '[ "$RC" -eq 1 ] && [ "$bad" = soon ] && [ ! -e "$W/runs/.night-current" ]'
F=$(sed -n '/^room() /p; /^cap() {/,/^}/p; /^boxed() {/,/^}/p; /^RESERVE=/p' "$ROOT/template/scripts/runner.sh")
sums() { # $1 --for minutes, $2 seconds since the launch → "<room yes|no> <what a 45-minute call gets>"
  ( FOR_MIN=$1; DEADLINE=$(( $(date +%s) - $2 + $1 * 60 )); eval "$F"; if room; then a=yes; else a=no; fi; echo "$a $(cap 45)" )
}
check "without --for there is always room, and no call is cut" '[ "$(sums 0 99999)" = "yes 45" ]'
check "the last quarter starts nothing new, ten minutes at most" '[ "$(sums 60 2900)" = "yes 12" ] && [ "$(sums 60 3100)" = "no 9" ] && [ "$(sums 1080 63000)" = "yes 30" ] && [ "$(sums 20 960)" = "no 4" ]'
check "a call is never given 0 minutes: to timeout that is no limit" '[ "$(sums 1 60)" = "no 1" ] && [ "$(sums 30 9000)" = "no 1" ]'
echo '{"finished_reason":"print_timeout"}' > "$T/stop"; echo done > "$T/fine"
eval "$(sed -n '/^cli_stop() {/,/^}/p' "$ROOT/template/scripts/runner.sh")"; eval "$(printf '%s\n' "$F" | sed -n '/^boxed() {/,/^}/p')"
check "only a call the limit had shortened was cut by the limit" 'boxed 3 45 124 "$T/fine" && boxed 3 45 3 "$T/stop" && ! boxed 45 45 124 "$T/fine" && ! boxed 3 45 1 "$T/fine"'

setup "a.txt exists" 'test -f a.txt'
card T-01 "make: a.txt
cut-once: yes"
run --for=1m
check "the run ends in order, on its limit" '[ "$RC" -eq 0 ] && grep -q "reason: time limit (1m)" "$W/reports/$(D).md" && [ ! -e "$W/runs/.night-current" ]'
check "the card is waiting again, with no attempt charged, and the report says so" '[ "$(cst T-01)" = waiting ] && [ ! -e "$W/runs/.attempts-$(D)-T-01" ] && grep -q "^| T-01 | waiting " "$W/reports/$(D).md" && [ -z "$(ls "$W/claims")" ]'
check "the worker was told how long it had" 'grep -q "ends this call after 1 minutes" "$W/runs/T-01-attempt1.prompt" && grep -q "cap=1" "$W/runs/T-01-attempt1.out"'
run
check "the next run is told where the unfinished work is, and lands the card on attempt 1" '[ "$RC" -eq 0 ] && [ "$(cat "$W/runs/.attempts-$(D)-T-01")" = 1 ] && grep -q "refs/apsolut/attempts/T-01-interrupted1" "$W/runs/T-01-attempt1.prompt" && git -C "$R" cat-file -e refs/apsolut/attempts/T-01-interrupted1:half.txt && grep -q loose "$W/runs/T-01-interrupted1.diff" && ! git -C "$R" cat-file -e "$(NB):half.txt" 2>/dev/null'
# two worker calls at 0.05, a verifier and two reviewers at 0.01
check "the call that was cut is paid for once" '[ "$(cat "$W/runs/.spend-$(D)")" = 0.13 ]'

setup "planner-cut" 'test -f never.txt'
run --for=1m
check "a planner cut by the limit is no empty round" '[ "$RC" -eq 0 ] && grep -q "reason: time limit (1m)" "$W/reports/$(D).md" && [ "$(rounds)" = 0 ] && ! grep -q "is down" "$W/agent-log.md"'

setup "a.txt exists" 'test -f a.txt'
sed -i "s|^cmd_fake: .*|cmd_fake: FAKE_QUOTA=$T/quota sh $FAKE|" "$W/HEARTBEAT.md"; save
card T-01 "make: a.txt
worker-quota: yes
worker-quota-secs: 600"
S0=$(date +%s); run --for=2m
check "throttled past the limit: it ends at once as waiting on quota, with nothing charged" '[ "$RC" -eq 7 ] && [ $(( $(date +%s) - S0 )) -lt 120 ] && grep -q "Lane stopped, waiting on quota: the fake CLI is throttled" "$W/reports/$(D).md" && [ "$(cst T-01)" = waiting ] && [ ! -e "$W/runs/.attempts-$(D)-T-01" ]'
fi

if want G46; then
echo "[G46] --for against a real clock: a call that hangs is killed, a card that is done is still landed"
setup "a.txt exists" 'test -f a.txt'
card T-01 "make: a.txt
hang-once: yes"
S0=$(date +%s); run --for=1m; S1=$(( $(date +%s) - S0 ))
check "the hanging call is killed at the limit" '[ "$RC" -eq 0 ] && [ "$S1" -ge 55 ] && [ "$S1" -lt 180 ] && grep -q "reason: time limit (1m)" "$W/reports/$(D).md" && [ "$(cst T-01)" = waiting ] && [ ! -e "$W/runs/.attempts-$(D)-T-01" ]'
check "no reviewer is started after the limit, and the report says so" 'grep -q "^Not reviewed: the time limit (1m)" "$W/reports/$(D).md" && [ ! -e "$W/runs/.review-$(D).out" ]'
setup "a.txt exists" 'test -f a.txt' "setup_cmd: sleep 5"
card T-01 "make: a.txt
sleep-until: $(( $(date +%s) + 63 ))"
run --for=1m
check "a card finished past the limit is judged and merged, and the goal it meets is seen" '[ "$RC" -eq 0 ] && grep -q "^integrated: $(NB)" "$W/work/T-01.md" && grep -q "^verified: test-verified" "$W/work/T-01.md" && grep -q "reason: goal met" "$W/reports/$(D).md"'
fi

if want G47; then
echo "[G47] a second run on the same day: same night id, nothing stale from the first"
setup "b.txt exists" 'test -f b.txt'
sed -i "s|^max_plan_rounds:.*|max_plan_rounds: 1|" "$W/GOAL.md"; save
run; save; land --merge
git -C "$R" rm -q b.txt t_b.txt.sh; save "b.txt again, please"
# as nightshift.sh does: the questions open the night, and the run joins it
( cd "$R" && sh .apsolut-agents/scripts/runner.sh fake --questions --mode own ) > "$T/q.out" 2>&1
run
check "after --merge it plans again with a round budget of its own, and new card ids" '[ "$RC" -eq 0 ] && [ "$(rounds)" = 2 ] && grep -q "^integrated: $(NB)" "$W"/work/G*r2-1.md && grep -q "plan rounds used: 1 / 1" "$W/reports/$(D).md"'
check "the first report is kept beside the new one" '[ -s "$W/reports/$(D)-prev1.md" ] && grep -q "reason: goal met" "$W/reports/$(D).md"'

setup "a.txt exists" 'test -f a.txt \&\& test -f c.txt'
sed -i "s|^max_consecutive_failures_lane:.*|max_consecutive_failures_lane: 1|" "$W/HEARTBEAT.md"
card T-01 "make: a.txt"; card T-02 "make: c.txt
flaky: yes"; save
run; save; V1=$(git -C "$R" rev-parse "$(NB)"); land --reject "a.txt is wrong"; goal 'test -f c.txt'
run
check "after --reject it starts a clean night branch and keeps the old one under a ref" '[ "$RC" -eq 0 ] && [ "$(git -C "$R" rev-parse "refs/apsolut/attempts/NIGHT-$(D)-earlier1")" = "$V1" ]'
check "a card left over from it does not bring the rejected work back" 'git -C "$R" cat-file -e "$(NB):c.txt" && ! git -C "$R" cat-file -e "$(NB):a.txt" 2>/dev/null'
check "it still knows its failed attempt" '[ "$(cat "$W/runs/.attempts-$(D)-T-02")" = 2 ] && grep -q "PREVIOUS ATTEMPT FAILED" "$W/runs/T-02-attempt2.prompt"'
check "the rejected card no longer counts as integrated" 'grep -q "^integrated: null" "$W/work/T-01.md"'
card T-03 "make: g.txt"
( cd "$R" && sh .apsolut-agents/scripts/worktree.sh spawn fake T-03 --base "refs/apsolut/attempts/NIGHT-$(D)-earlier1" ) > /dev/null 2>&1
WT3=$(sed -n 's/^worktree: *//p' "$W/work/T-03.md"); echo mine > "$WT3/mine.txt"; git -C "$WT3" add mine.txt; git -C "$WT3" commit -qm "a person's"
sed -i 's/^status: .*/status: waiting/' "$W/work/T-03.md"; goal 'test -f g.txt'
run
check "a leftover card with a person's own commits keeps them" '[ "$RC" -eq 0 ] && git -C "$R" cat-file -e "$(NB):mine.txt" && git -C "$R" cat-file -e "$(NB):g.txt"'

setup "a.txt exists" 'test -f a.txt'
card T-01 "make: a.txt"; cp "$R/run-tests.sh" "$T/good"; echo "exit 1" > "$R/run-tests.sh"; save
run; H1=$RC; cp "$T/good" "$R/run-tests.sh"; save "fix the green script"
run
check "a fix on the default branch reaches a night that holds nothing yet" '[ "$H1" -eq 4 ] && [ "$RC" -eq 0 ] && grep -q "reason: goal met" "$W/reports/$(D).md"'
save; land --merge; save
echo hi > "$R/human.txt"; save
echo "$(NB) $MAIN0 T-99" > "$W/runs/.integrating-$(D)"
card T-02 "make: d.txt"; goal 'test -f d.txt'
run
check "a merge journal left from the landed night does not roll the new branch back" '[ "$RC" -eq 0 ] && git -C "$R" cat-file -e "$(NB):human.txt" && git -C "$R" cat-file -e "$(NB):a.txt"'

setup "a.txt exists" 'test -f a.txt'
card T-01 "make: a.txt"; save
run --mode=own; save
card T-04 "make: p.txt"; card T-05 "make: q.txt"; goal 'test -f p.txt \&\& test -f q.txt'
run --mode=own
check "a new finish check on the same night is not held to the old milestone" '[ "$RC" -eq 0 ] && grep -q "^integrated: $(NB)" "$W/work/T-04.md" && grep -q "^integrated: $(NB)" "$W/work/T-05.md" && [ "$(cat "$W/runs/.attempts-$(D)-T-04")" = 1 ]'

setup "stuck-please" 'test -f b.txt'
run; S1=$RC; sed -i "s|^goal:.*|goal: b.txt exists|" "$W/GOAL.md"; save
run
check "a STUCK that was answered is not in the next report" '[ "$S1" -eq 6 ] && [ "$RC" -eq 0 ] && ! grep -q "Planner is stuck" "$W/reports/$(D).md"'
fi

suite_end goal-loop 207
