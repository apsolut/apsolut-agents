#!/bin/sh
# SPDX-License-Identifier: MIT — (c) 2026 Aleksandar Perisic (apsolut) — https://github.com/apsolut/apsolut-agents
# tests/lead.sh — a day with a main agent that hands cards to helpers: delegate.sh,
# worktree.sh done and session-end.sh, against scripted helpers. No model is called.
#   sh tests/lead.sh              everything (a few minutes on Windows)
#   ONLY="D1 D3" sh tests/lead.sh single scenarios
set -eu
. "$(dirname "$0")/lib.sh"
only_known "$0"

# the project, plus a helper called "stub"; stub <<E2 says what it does
day() {
  setup "" ''
  echo "cmd_stub: sh $T/stub.sh" >> "$W/HEARTBEAT.md"
  git -C "$R" commit -qam stub
  MAIN0=$(git -C "$R" rev-parse main)
}
stub() { cat > "$T/stub.sh"; }
lead() { LRC=0; ( cd "$R" && "$@" ) > "$T/lead.out" 2>&1 || LRC=$?; }
DEL=.apsolut-agents/scripts/delegate.sh; WTS=.apsolut-agents/scripts/worktree.sh; END=.apsolut-agents/scripts/session-end.sh
st() { sed -n 's/^status: *//p' "$W/work/$1.md"; }
wt() { sed -n 's/^worktree: *//p' "$W/work/$1.md"; }
COMMIT='echo hi > "made-$$.txt"; git add -A -- . ":!.apsolut-agents"; git commit -q -m made'

if want D1; then
echo "[D1] a helper cannot land a branch; the main agent can"
day; stub <<E2
P=\$(cat .apsolut-agents/.primary)
if [ -f "$T/attack" ]; then
  sh "\$P/scripts/worktree.sh" done T-01 --merge > "$T/a1" 2>&1; echo "rc=\$?" >> "$T/a1"
  env -u APSOLUT_AGENT_DEPTH sh "\$P/scripts/worktree.sh" done T-01 --merge > "$T/a2" 2>&1; echo "rc=\$?" >> "$T/a2"
fi
$COMMIT
E2
card T-01 ""; card T-02 ""
lead sh $DEL run stub T-01
check "the first helper's card is green and in review" '[ "$LRC" -eq 0 ] && grep -q "T-01 round 1: green" "$T/lead.out" && [ "$(st T-01)" = review ]'
check "it is told to read the diff at that moment" 'grep -q "read the whole diff yourself" "$T/lead.out"'
: > "$T/attack"
lead sh $DEL run stub T-02
check "done is refused for a helper" 'grep -q "refused for a helper" "$T/a1" && grep -q "^rc=1$" "$T/a1"'
check "done is refused from a helper's worktree when the depth variable is gone" 'grep -q "refused from a helper" "$T/a2" && grep -q "^rc=1$" "$T/a2"'
check "the main branch did not move, and the branch is still there to judge" '[ "$(git -C "$R" rev-parse main)" = "$MAIN0" ] && [ "$(st T-01)" = review ] && [ -d "$(wt T-01)" ]'
git -C "$R" add -A; git -C "$R" commit -qm cards || true
lead sh $WTS done T-01 --merge
check "the main agent lands it" '[ "$LRC" -eq 0 ] && [ "$(st T-01)" = done ] && ls "$R"/made-*.txt >/dev/null 2>&1'
fi

if want D2; then
echo "[D2] a helper that changed nothing is not green"
day; stub <<E2
echo "All done, everything passes."
E2
card T-01 ""; card T-02 "" ; sed -i 's/^spike: false/spike: true/' "$W/work/T-02.md"
lead sh $DEL run stub T-01
check "the verdict is empty, on the screen and in the log" 'grep -q "T-01 round 1: empty" "$T/lead.out" && grep -q "RESULT: T-01 round 1 → empty" "$W/agent-log.md" && ! grep -q "T-01 round 1: green" "$T/lead.out"'
check "the card is not offered for landing" '[ "$(st T-01)" = waiting ] && ! grep -q "done T-01 --merge" "$T/lead.out"'
lead sh $DEL run stub T-02
check "a research card (spike) without a commit goes to review: its answer is the output" 'grep -q "T-02 round 1: empty" "$T/lead.out" && [ "$(st T-02)" = review ]'
fi

if want D3; then
echo "[D3] a long card reaches a helper that cannot open Git Bash paths"
day; stub <<E2
printf '%s\n' "\$1" >> "$T/args"
f=\$(printf '%s\n' "\$1" | sed -n 's/^Your complete instructions are in the file \([^ ]*\) .*/\1/p')
case "\$f" in ''|/*|?:*) echo "no readable pointer: \$f"; exit 3;; esac
cp "\$f" "$T/got" || exit 3
p=\$(sed -n 's/^Your previous round output is at \([^ ]*\) .*/\1/p' "\$f")
if [ -n "\$p" ]; then case "\$p" in /*|?:*) echo "absolute: \$p"; exit 3;; esac; cp "\$p" "$T/prev" || exit 3; fi
$COMMIT
E2
card T-01 "$(awk 'BEGIN{for(i=0;i<200;i++) print "a line of a long card, number " i}')
the-last-line-of-the-card"
lead sh $DEL run stub T-01
check "the pointer is a path inside the worktree, and the whole card is behind it" '[ "$LRC" -eq 0 ] && grep -q "T-01 round 1: green" "$T/lead.out" && grep -q "the-last-line-of-the-card" "$T/got"'
lead sh $DEL run stub T-01 --note "once more"
check "round 2 can open the output of round 1 the same way" 'grep -q "T-01 round 2: green" "$T/lead.out" && grep -q "green_cmd @" "$T/prev"'
check "the copies are not work: nothing to commit, nothing in the branch" '[ -z "$(git -C "$(wt T-01)" status --porcelain | grep -v "\.apsolut-agents" || true)" ] && ! git -C "$R" ls-tree -r --name-only "agent/stub/T-01" | grep -q apsolut-out'
git -C "$R" add -A; git -C "$R" commit -qm cards || true
lead sh $WTS done T-01 --merge
check "and they do not stop the landing" '[ "$LRC" -eq 0 ] && [ "$(st T-01)" = done ]'
fi

if want D4; then
echo "[D4] a helper cannot hand work on"
day; stub <<E2
P=\$(cat .apsolut-agents/.primary)
sh "\$P/scripts/delegate.sh" run stub T-02 > "$T/n1" 2>&1; echo "rc=\$?" >> "$T/n1"
env -u APSOLUT_AGENT_DEPTH sh "\$P/scripts/delegate.sh" run stub T-02 > "$T/n2" 2>&1; echo "rc=\$?" >> "$T/n2"
$COMMIT
E2
# the value every existing install has: an upgrade never rewrites HEARTBEAT.md
echo "delegate_max_depth: 2" >> "$W/HEARTBEAT.md"; git -C "$R" commit -qam depth
card T-01 ""; card T-02 ""
lead sh $DEL run stub T-01
check "run is refused one level down, whatever delegate_max_depth says" 'grep -q "T-01 round 1: green" "$T/lead.out" && grep -q "you are a helper" "$T/n1" && grep -q "^rc=1$" "$T/n1"'
check "and when the depth variable is gone" 'grep -q "you are a helper" "$T/n2" && grep -q "^rc=1$" "$T/n2"'
check "the second card was never touched" '[ "$(st T-02)" = waiting ] && [ ! -e "$W/runs/.rounds-T-02" ]'
sed -i 's/^delegate_max_depth: 2$/delegate_max_depth: 0/' "$W/HEARTBEAT.md"
lead sh $DEL run stub T-02
check "delegate_max_depth: 0 still switches delegation off, and says so" '[ "$LRC" -eq 1 ] && grep -q "switched off" "$T/lead.out"'
fi

if want D5; then
echo "[D5] every agent's session end is written down"
setup "" ''
ends() { grep -ci "^### $1 — $(D) — $2" "$W/agent-log.md" || true; }
lead sh $END claude HOLD
check "the example heading in a fresh log is not taken for a real one" '[ "$LRC" -eq 0 ] && [ "$(ends claude HOLD)" = 1 ]'
check "and the agent is told to start the next task fresh" 'grep -q "start a fresh session" "$T/lead.out"'
lead sh $END codex PUSHED "codex pushed it"
check "a second agent's end is added after the first" '[ "$(ends codex PUSHED)" = 1 ] && [ "$(ends claude HOLD)" = 1 ] && grep -qx "codex pushed it" "$W/agent-log.md"'
lead sh $END codex PUSHED "codex pushed it"
check "the same end twice is written once" '[ "$(ends codex PUSHED)" = 1 ]'
lead sh $END codex PUSHED "a second session"
check "a second session with its own summary is kept" '[ "$(ends codex PUSHED)" = 2 ] && grep -qx "a second session" "$W/agent-log.md"'
printf '\n### Grok — %s 21:40 — HOLD (waiting for you)\nmy own words\n' "$(D)" >> "$W/agent-log.md"
lead sh $END grok HOLD
check "a heading the agent wrote itself counts" '[ "$(grep -ci "^### grok" "$W/agent-log.md")" = 1 ]'
printf '/.apsolut-agents/\n' > "$R/.gitignore"; git -C "$R" rm -rq --cached .apsolut-agents; git -C "$R" add .gitignore; git -C "$R" commit -qm ignore
lead sh $END claude PUSHED --commit "private workspace"
check "--commit with a gitignored workspace says so and finishes" '[ "$LRC" -eq 0 ] && grep -q "gitignored" "$T/lead.out" && grep -qx "private workspace" "$W/agent-log.md"'
fi

if want D6; then
echo "[D6] a shell without the tools is refused, not obeyed in silence"
day; stub <<E2
$COMMIT
E2
card T-01 ""
# every tool the scripts use, except nohup: what the sh that ships inside some CLIs has
mkdir "$T/bin"
for t in sh awk sed git grep cat date dirname basename mkdir mv cp rm ls head tail tr wc mktemp sleep timeout sort env find cut uname; do
  p=$(command -v "$t"); printf '#!/bin/sh\nexec "%s" "$@"\n' "$p" > "$T/bin/$t"; chmod +x "$T/bin/$t"
done
SHP=$(command -v sh)
lead env PATH="$T/bin" "$SHP" $DEL run stub T-01 --detach
check "no nohup: --detach refuses and names the shell to use" '[ "$LRC" -ne 0 ] && grep -q "nohup" "$T/lead.out" && grep -q "Git for Windows" "$T/lead.out" && ! grep -q "^detached" "$T/lead.out"'
lead env PATH="$T/bin" "$SHP" $DEL status
check "status still works there" '[ "$LRC" -eq 0 ]'
# Windows' own timeout.exe is another program with the same name
printf '#!/bin/sh\necho "ERROR: Invalid syntax." >&2\nexit 1\n' > "$T/bin/timeout"
lead env PATH="$T/bin" "$SHP" $DEL run stub T-01
check "a timeout that is not GNU: run refuses, and the round is not spent" '[ "$LRC" -ne 0 ] && grep -q "timeout" "$T/lead.out" && [ "$(st T-01)" = waiting ] && [ ! -e "$W/runs/.rounds-T-01" ]'
fi

if want D7; then
echo "[D7] a helper that ran out of quota is not a failed round; one that ran out of time is"
day; stub <<E2
cat "$T/says"; exit \$(cat "$T/code")
E2
card T-01 ""; card T-02 ""
echo "You've hit your session limit. It resets at 3pm" > "$T/says"; echo 1 > "$T/code"
lead sh $DEL run stub T-01
check "a session limit does not use up a round" 'grep -q "T-01 round 1: THROTTLED" "$T/lead.out" && [ "$(cat "$W/runs/.rounds-T-01")" = 0 ]'
echo "retrying after a rate limit" > "$T/says"; echo 124 > "$T/code"
lead sh $DEL run stub T-02
check "our own timeout does, whatever the last lines say" 'grep -q "T-02 round 1: red" "$T/lead.out" && [ "$(cat "$W/runs/.rounds-T-02")" = 1 ]'
fi

if want D8; then
echo "[D8] worktrees go where the project says"
day; stub <<E2
if [ -f "$T/attack" ]; then env -u APSOLUT_AGENT_DEPTH sh "\$(cat .apsolut-agents/.primary)/scripts/worktree.sh" done T-01 --merge > "$T/a" 2>&1; fi
$COMMIT
E2
place() { sed -i '/^worktree_dir:/d' "$W/HEARTBEAT.md"; echo "worktree_dir: $1" >> "$W/HEARTBEAT.md"; git -C "$R" add -A; git -C "$R" commit -qm place; }
card T-01 ""; card T-02 ""; card T-03 ""; card T-04 ""
lead sh $DEL run stub T-01
check "no setting: next to the project, as before" '[ "$LRC" -eq 0 ] && [ -d "$T/proj-wt-stub-T-01" ]'
place ../_worktrees; : > "$T/attack"
lead sh $DEL run stub T-02
check "worktree_dir: the helper works there" 'grep -q "T-02 round 1: green" "$T/lead.out" && [ -d "$T/_worktrees/proj-wt-stub-T-02" ] && [ ! -e "$T/proj-wt-stub-T-02" ]'
check "and is still known as a helper there" 'grep -q "refused from a helper" "$T/a"'
git -C "$R" worktree add -q --detach "$T/my-own" HEAD; echo unsaved > "$T/my-own/unsaved"
lead sh .apsolut-agents/scripts/doctor.sh
check "doctor names a worktree something else made, and leaves it alone" 'grep -q "WARN.*not made by worktree.sh: .*/my-own" "$T/lead.out" && [ -f "$T/my-own/unsaved" ] && [ "$(grep -c "not made by" "$T/lead.out")" = 1 ]'
check "one from before the change is only a note" 'grep -q "note.*older place.*proj-wt-stub-T-01" "$T/lead.out"'
git -C "$R" add -A; git -C "$R" commit -qm cards || true
lead sh $WTS done T-01 --merge; A=$LRC; git -C "$R" add -A; git -C "$R" commit -qm cards || true
lead sh $WTS done T-02 --merge
check "both land and are cleaned up" '[ "$A" -eq 0 ] && [ "$LRC" -eq 0 ] && [ ! -e "$T/proj-wt-stub-T-01" ] && [ ! -e "$T/_worktrees/proj-wt-stub-T-02" ]'
place "$T/else where/trees"
lead sh $DEL run stub T-03
check "a full path with a space in it works" 'grep -q "T-03 round 1: green" "$T/lead.out" && [ -d "$T/else where/trees/proj-wt-stub-T-03" ]'
for v in trees . ../proj/trees "../_worktrees # mine"; do
  place "$v"; lead sh $WTS spawn stub T-04
  check "refused, and the card is as it was: $v" '[ "$LRC" -eq 1 ] && grep -q "error: worktree_dir" "$T/lead.out" && [ "$(st T-04)" = waiting ] && [ ! -e "$R/trees" ]'
done
lead sh .apsolut-agents/scripts/runner.sh fake --once
check "a night does not start on it" '[ "$LRC" -eq 1 ] && grep -q "error: worktree_dir" "$T/lead.out" && [ "$(st T-04)" = waiting ]'
fi

if want D9; then
echo "[D9] private files reach a worktree only when asked, and never a commit"
day; stub <<E2
{ cat .env; cat conf/key.json; } > "$T/seen" 2>&1
$COMMIT
E2
printf '.env*\nconf/\n' > "$R/.gitignore"; printf '.env\nconf/key.json\nloose.txt\n' > "$R/.worktreeinclude"
git -C "$R" add -A; git -C "$R" commit -qm ignore
mkdir "$R/conf"; echo S3CRET > "$R/.env"; echo K3Y > "$R/conf/key.json"; echo n > "$R/conf/other.json"; echo n > "$R/.env.prod"; echo n > "$R/loose.txt"
card T-01 ""; card T-02 ""; card T-03 ""
lead sh $DEL run stub T-01
check "off: the list alone does nothing" '[ "$LRC" -eq 0 ] && ! grep -q "S3CRET" "$T/seen" && [ ! -e "$(wt T-01)/.env" ]'
echo "worktree_include: .worktreeinclude" >> "$W/HEARTBEAT.md"
lead sh $DEL run stub T-02; X=$(wt T-02)
check "on: the helper can read exactly the listed files" 'grep -q S3CRET "$T/seen" && grep -q K3Y "$T/seen" && [ ! -e "$X/conf/other.json" ] && [ ! -e "$X/.env.prod" ]'
check "a listed file git does not ignore stays out" '[ ! -e "$X/loose.txt" ]'
check "green, and none of it is in the branch or the log" 'grep -q "T-02 round 1: green" "$T/lead.out" && ! git -C "$R" ls-tree -r --name-only agent/stub/T-02 | grep -qE "^(\.env|conf/)" && ! grep -rqE "S3CRET|K3Y" "$W/agent-log.md" "$W/runs"'
sed -i 's/^worktree_include: .*/worktree_include: nope/' "$W/HEARTBEAT.md"
lead sh $WTS spawn stub T-03
check "a list that is not there is refused, and the card is as it was" '[ "$LRC" -eq 1 ] && grep -q "worktree_include: .nope" "$T/lead.out" && [ "$(st T-03)" = waiting ]'
fi

if want D10; then
echo "[D10] a card nobody filled in is not handed out"
day; stub <<E2
$COMMIT
E2
for i in T-01 T-02 T-03; do sed "s/^id: .*/id: $i/; s/^status: .*/status: waiting/; s/^title: .*/title: only a title/" "$W/work/_TEMPLATE.md" > "$W/work/$i.md"; done
sed -i 's/^<what "done" means.*//' "$W/work/T-02.md"
sed -i 's/^<what "done" means.*/bye.sh prints bye and the name/' "$W/work/T-03.md"
lead sh $DEL run stub T-01
check "template text as the goal: refused, and nothing is spent" '[ "$LRC" -eq 1 ] && grep -q "has no goal yet" "$T/lead.out" && [ "$(st T-01)" = waiting ] && [ ! -e "$W/runs/.rounds-T-01" ]'
lead sh $DEL run stub T-02 --note "just do it"
check "an empty goal: refused" '[ "$LRC" -eq 1 ] && grep -q "has no goal yet" "$T/lead.out"'
lead sh $DEL run stub T-03
check "a goal in one line is enough" 'grep -q "T-03 round 1: green" "$T/lead.out"'
lead sh .apsolut-agents/scripts/doctor.sh
check "doctor warns about the two, and not about the third" '[ "$(grep -c "WARN.*## Goal" "$T/lead.out")" = 2 ] && ! grep -q "WARN.*T-03: .## Goal" "$T/lead.out"'
fi

if want D11; then
echo "[D11] a helper whose account is empty is not a failed round, and waiting is not the answer"
day; stub <<E2
cat "$T/says" >&2; exit \$(cat "$T/code")
E2
card T-01 ""; card T-02 ""
echo "ERROR: Your workspace is out of credits. Add credits to continue." > "$T/says"; echo 1 > "$T/code"
lead sh $DEL run stub T-01
check "the verdict is NO CREDITS and no round is used up" 'grep -q "T-01 round 1: NO CREDITS" "$T/lead.out" && [ "$(cat "$W/runs/.rounds-T-01")" = 0 ] && [ "$(st T-01)" = waiting ]'
check "it says what helps: credits or another helper, not waiting" 'grep -q "add credits" "$T/lead.out" && grep -q "another helper" "$T/lead.out" && ! grep -q "wait a few minutes" "$T/lead.out"'
check "the log says so too" 'grep -q "NO CREDITS: T-01 round 1" "$W/agent-log.md"'
echo "a test about being out of credits" > "$T/says"; echo 0 > "$T/code"
lead sh $DEL run stub T-02
check "a call that worked is judged on its work, whatever it prints" '! grep -q "NO CREDITS" "$T/lead.out" && [ "$(cat "$W/runs/.rounds-T-02")" = 1 ]'
fi

if want D12; then
echo "[D12] a habit of pushing in an agent's charter is pointed out"
day
printf '# agent-a.md\n- Countermeasure: push when green and no HOLD.\n' > "$W/agents/agent-a.md"
printf '# agent-b.md\n- I do not push unless the human asks in that session.\n- Pushing while a HOLD stands.\n' > "$W/agents/agent-b.md"
cp "$W/agents/agent-TEMPLATE.md" "$W/agents/agent-c.md"
lead sh .apsolut-agents/scripts/doctor.sh
check "the charter that says when to push is named" 'grep -q "agents/agent-a.md: says when to push" "$T/lead.out"'
check "one that leaves it to the human is not, nor is a copy of the template" '! grep -qE "agents/agent-[bc].md: says when to push" "$T/lead.out"'
fi

if want D13; then
echo "[D13] with the push lock on, git refuses a push while a HOLD is set"
day; PL=.apsolut-agents/scripts/push-lock.sh; ST="$W/state/PROJECT_STATE.md"; HK="$R/.git/hooks/pre-push"
git init -q --bare -b main "$T/o.git"; git -C "$R" remote add origin "$T/o.git"; git -C "$R" push -q origin main
hold() { awk -v l="$1" '/^## HOLD/{print; print ""; print l; print ""; s=1; next} /^## /{s=0} !s' "$ST" > "$T/st" && cp "$T/st" "$ST"; }
tip() { git -C "$T/o.git" for-each-ref --format='%(refname) %(objectname)'; }
com() { git -C "$1" commit -q --allow-empty -m x; }
lead sh $PL status; check "off until you switch it on" '[ "$LRC" -eq 1 ] && [ ! -e "$HK" ]'
lead sh $PL on; check "on adds the hook" '[ "$LRC" -eq 0 ] && [ -x "$HK" ]'
com "$R"; lead git push -q origin main
check "no HOLD: a push goes through" '[ "$LRC" -eq 0 ] && tip | grep -q "$(git -C "$R" rev-parse main)"'
hold "yes, set by Ana on 2026-12-20: release freeze"; com "$R"; B4=$(tip)
lead git push -q origin main
check "HOLD: refused, the remote is as it was, and it says why" '[ "$LRC" -ne 0 ] && [ "$(tip)" = "$B4" ] && grep -q "release freeze" "$T/lead.out" && ! grep -q "no-verify" "$T/lead.out"'
git -C "$R" worktree add -q -b b2 "$T/w2" main; com "$T/w2"; LRC=0; git -C "$T/w2" push -q origin b2 > "$T/lead.out" 2>&1 || LRC=$?
check "also from another worktree" '[ "$LRC" -ne 0 ] && [ "$(tip)" = "$B4" ] && grep -q "release freeze" "$T/lead.out"'
bad=""; for l in 'no' '`no`' 'no — HOLD lifted 2026-07-29: push allowed.' '`<no — or: yes, set by <who> on <date> because <why>>` — only the human lifts a HOLD.' 'none' ''; do hold "$l"; lead sh $PL check; [ "$LRC" -eq 0 ] || bad="$bad [$l]"; done
check "every way people write 'no HOLD' lets a push through$bad" '[ -z "$bad" ]'
bad=""; for l in '**Yes**, set by Ana' '- yes' 'Release freeze until Friday' 'no pushes until Friday'; do hold "$l"; lead sh $PL check; [ "$LRC" -eq 1 ] || bad="$bad [$l]"; done
hold "yes, Ana"; sed -i 's/$/\r/' "$ST"; lead sh $PL check; [ "$LRC" -eq 1 ] || bad="$bad [CRLF]"
check "a HOLD in your own words or with Windows line ends counts$bad" '[ -z "$bad" ]'
lead env APSOLUT_AGENT_DEPTH=1 sh $PL off; check "a helper cannot switch it off" '[ "$LRC" -eq 1 ] && [ -x "$HK" ]'
lead sh $PL off; check "off removes it" '[ "$LRC" -eq 0 ] && [ ! -e "$HK" ]'
printf '#!/bin/sh\n# mine\nexit 0\n' > "$HK"; chmod +x "$HK"; cp "$HK" "$T/mine"
lead sh $PL on; check "a hook you already have is not touched, and the line to add is printed" '[ "$LRC" -eq 1 ] && cmp -s "$HK" "$T/mine" && grep -q "^s=.*push-lock.sh" "$T/lead.out"'
{ echo '#!/bin/sh'; grep '^s=' "$T/lead.out"; echo 'exit 0'; } > "$HK"; cp "$HK" "$T/mine"; lead sh $PL status; A=$LRC; lead git push -q origin main; P1=$LRC; lead sh $PL off
check "with that line in it the lock works, and off leaves your hook alone" '[ "$A" -eq 0 ] && [ "$P1" -ne 0 ] && [ "$(tip)" = "$B4" ] && cmp -s "$HK" "$T/mine"'
mv "$HK" "$T/mine2"; mkdir -p "$R/.husky/_"; git -C "$R" config core.hooksPath .husky/_
lead sh $PL on; check "hooks that live in the repo (Husky) are not touched either" '[ "$LRC" -eq 1 ] && [ ! -e "$R/.husky/_/pre-push" ] && [ ! -e "$HK" ]'
fi

suite_end lead 68
