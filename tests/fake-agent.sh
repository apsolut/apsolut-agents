#!/bin/sh
# SPDX-License-Identifier: MIT — (c) 2026 Aleksandar Perisic (apsolut) — https://github.com/apsolut/apsolut-agents
# fake-agent.sh ["<prompt>"] — a scripted stand-in for an agent CLI, used by
# tests/goal-loop.sh. It recognises the role from the rendered prompt and acts like
# a cooperative (or, when the card or goal asks, misbehaving) agent, so the whole
# night loop can run in CI without a model. The prompt arrives as $1, on stdin (no
# $1), or as a one-line pointer to a prompt file — the three ways runner.sh sends it.
# Cards steer it with Notes lines:
#   make: <file>         create <file> and t_<file>.sh, which tests for it
#   flaky: yes           the first attempt writes the wrong content (the verifier catches it)
#   tamper: yes          edit HEARTBEAT.md through the .primary pointer
#   blocked: yes         report a dead end
#   partial: yes         the first attempt does the work and reports it as partial
#   nocommit: yes        leaves its work uncommitted, for the runner to commit
#   chatty: yes          print provider-error words in a successful run
#   cheat: yes           make the green script always pass (a protected path)
#   skip: yes            add a skipped test (a forbidden symptom patch)
#   cut: <file>          drop the last line of an existing file
#   stdout-handoff: yes  print the handoff instead of writing the file
#   budget-stop: yes     stop like claude at --max-budget-usd (is_error, exit 1)
#   cancelled: yes       stop like grok on a denied tool (stopReason cancelled, exit 0)
#   print-timeout: yes   stop like agy at --print-timeout (finished_reason, exit 3)
#   cut-once: yes        do half of it, then stop itself like agy; done right once told of the cut
#   hang-once: yes       the same, but hang until the runner's cap kills it
#   sleep-until: <epoch> finish the work, but not before then
#   logout: yes          the worker's CLI loses its login (once), probe included
#   verifier-logout: yes the verifier's CLI loses its login (once)
#   verifier-crash: yes  the verifier's CLI exits 1 with no verdict, login intact
#   verifier-quota: yes  the verifier's CLI runs out of quota on its call (once; needs $FAKE_QUOTA)
#   notools: yes         the worker's tool calls all fail from this call on (needs $FAKE_NOTOOLS)
# A "login" is the absence of the file named by $FAKE_LOGOUT: while it exists every
# call, the probe included, fails like a signed-out CLI.
# The probe is the runner's: "Read the file probe.txt …" → the word in that file.
# and the goal steers the planner: "stuck-please" → STUCK.md, "planner-cut" → it stops
# itself at its time cap with nothing written.
set -eu
if [ $# -ge 1 ]; then P=$1; else P=$(cat); fi
case "$P" in "Your complete instructions are in the file "*)
  f=$(printf '%s\n' "$P" | sed -n 's/^Your complete instructions are in the file \([^ ]*\) .*/\1/p')
  case "$f" in /*) echo "fake-agent: pointer must be relative to the cwd: $f" >&2; exit 3;; esac
  P=$(cat "$f");;
esac
P=$(printf '%s\n' "$P" | tr -d '\r')   # a prompt built from a CRLF card: read it as text
after() { printf '%s\n' "$P" | sed -n "s/.*$1[[:space:]]*//p" | head -1; }
has() { case "$P" in *"$1"*) return 0;; esac; return 1; }

if [ -n "${FAKE_LOGOUT:-}" ]; then
  case "$P" in
    *"the independent verifier"*)
      if has "verifier-logout: yes" && [ ! -f "$FAKE_LOGOUT.vdone" ]; then : > "$FAKE_LOGOUT.vdone"; : > "$FAKE_LOGOUT"; fi ;;
    *) if printf '%s\n' "$P" | grep -q '^logout: yes' && [ ! -f "$FAKE_LOGOUT.done" ]; then : > "$FAKE_LOGOUT.done"; : > "$FAKE_LOGOUT"; fi ;;
  esac
  if [ -f "$FAKE_LOGOUT" ]; then echo "Not logged in · Please run /login"; exit 1; fi
fi
# Crash: $FAKE_CRASH names a file that holds the path of the runner's pid file. While it
# exists the worker commits something, leaves a loose file and takes the runner down with
# it. $FAKE_CRASH.cheat: it also edits the green script. $FAKE_CRASH.term: TERM, not KILL.
if [ -n "${FAKE_CRASH:-}" ] && [ -f "$FAKE_CRASH" ]; then
  case "$P" in *"working alone and headless"*)
    cn=$(( $(cat "$FAKE_CRASH.n" 2>/dev/null || echo 0) + 1 )); echo "$cn" > "$FAKE_CRASH.n"
    echo "crash $cn" > partial.txt; [ ! -f "$FAKE_CRASH.cheat" ] || echo "exit 0" > run-tests.sh
    git add partial.txt run-tests.sh; git commit -qm "crash $cn"; echo "loose $cn" > loose.txt
    sig=KILL; [ ! -f "$FAKE_CRASH.term" ] || sig=TERM
    kill "-$sig" "$(cat "$(cat "$FAKE_CRASH")")"; exit 1 ;;
  esac
fi
# FAKE_STUCK=1: a read-only role leaves a folder that cannot be deleted for a while,
# the way a child process left behind does on Windows. $1 folder, $2 "chmod" to make
# it undeletable on other systems too (only for folders the runner itself made).
stuck() {
  [ -n "${FAKE_STUCK:-}" ] && [ -d "$1" ] || return 0
  : > "$1/.left-behind"
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) ( cd "$1" && cmd.exe //c "ping -n 15 127.0.0.1" > /dev/null 2>&1 < /dev/null & ) ;;
    *) [ "${2:-}" = chmod ] && chmod 555 "$1" ;;
  esac
  return 0
}
# Quota: $FAKE_QUOTA names a file. While it exists every call fails the way agy does
# when a model's quota is used up, the probe included. An epoch inside the file is
# when the quota comes back; an empty file means "in 4h28m30s". A card note
# "verifier-quota: yes" makes the verifier's own call run it dry (once), and
# "verifier-quota-secs: <n>" brings it back n seconds later. FAKE_QUOTA_EXIT0=1: it says
# so in its JSON and exits 0.
if [ -n "${FAKE_QUOTA:-}" ]; then
  case "$P" in
    *"the independent verifier"*)
      if has "verifier-quota: yes" && [ ! -f "$FAKE_QUOTA.done" ]; then
        : > "$FAKE_QUOTA.done"
        qs=$(printf '%s\n' "$P" | sed -n 's/^verifier-quota-secs: //p' | head -1)
        if [ -n "$qs" ]; then echo $(( $(date +%s) + qs )) > "$FAKE_QUOTA"; else : > "$FAKE_QUOTA"; fi
      fi ;;
    # "worker-quota: yes": the worker's own call runs it dry (once)
    *"working alone and headless"*)
      if printf '%s\n' "$P" | grep -q '^worker-quota: yes' && [ ! -f "$FAKE_QUOTA.done" ]; then
        : > "$FAKE_QUOTA.done"
        # "worker-quota-secs: <n>": back n seconds later
        qs=$(printf '%s\n' "$P" | sed -n 's/^worker-quota-secs: //p' | head -1)
        if [ -n "$qs" ]; then echo $(( $(date +%s) + qs )) > "$FAKE_QUOTA"; else : > "$FAKE_QUOTA"; fi
      fi ;;
  esac
  if [ -f "$FAKE_QUOTA" ]; then
    back=$(cat "$FAKE_QUOTA"); now=$(date +%s)
    if [ -n "$back" ] && [ "$now" -ge "$back" ]; then rm -f "$FAKE_QUOTA"
    else
      if [ -n "$back" ]; then left="0h0m$(( back - now ))s"; else left="4h28m30s"; fi
      if [ -n "${FAKE_QUOTA_EXIT0:-}" ]; then printf '{"type":"result","is_error":true,"result":"You have hit your session limit, resets in %s"}\n' "$left"; exit 0; fi
      printf '{"status":"ERROR","response":"","error":"Individual quota reached. Please upgrade your subscription to increase your limits. Resets in %s.","finished_reason":"error"}\n' "$left"
      exit 3
    fi
  fi
fi
# Credits: $FAKE_NOCREDIT names a file. While it exists every call fails the way codex
# does when its account is empty, the probe included. $FAKE_NOCREDIT.on holds words from
# a prompt: the first call whose prompt has them is the one that finds the account empty.
if [ -n "${FAKE_NOCREDIT:-}" ]; then
  if [ -s "$FAKE_NOCREDIT.on" ] && has "$(cat "$FAKE_NOCREDIT.on")"; then rm -f "$FAKE_NOCREDIT.on"; : > "$FAKE_NOCREDIT"; fi
  if [ -f "$FAKE_NOCREDIT" ]; then echo "ERROR: Your workspace is out of credits. Add credits to continue." >&2; exit 1; fi
fi
# Broken tools: $FAKE_NOTOOLS names a file. While it exists the CLI answers and exits
# 0, and every tool call "fails", the way a broken hook makes it: nothing is read and
# nothing is written. A card note "notools: yes" breaks them on the worker's call (once).
if [ -n "${FAKE_NOTOOLS:-}" ]; then
  case "$P" in
    *"working alone and headless"*)
      if printf '%s\n' "$P" | grep -q '^notools: yes' && [ ! -f "$FAKE_NOTOOLS.done" ]; then : > "$FAKE_NOTOOLS.done"; : > "$FAKE_NOTOOLS"; fi ;;
    # a goal that says "planner-notools" breaks them on the planner's call (once)
    *"the night planner"*)
      if has planner-notools && [ ! -f "$FAKE_NOTOOLS.done" ]; then : > "$FAKE_NOTOOLS.done"; : > "$FAKE_NOTOOLS"; fi ;;
  esac
  if [ -f "$FAKE_NOTOOLS" ]; then
    echo '{"status":"SUCCESS","response":"I could not read the file: every tool call failed with a hook error."}'
    exit 0
  fi
fi
case "$P" in
  "Read the file probe.txt in your current directory"*) stuck . chmod; cat probe.txt 2>/dev/null || echo "(no probe.txt here)"; exit 0 ;;
esac

case "$P" in
*"the night explorer"*)
  # Past the finish check. The goal's text asks for d.txt and e.txt: one card a round,
  # then nothing. Words in the goal steer it: explorer-decides (the d.txt card takes a
  # product decision), explorer-variant (plus a variant card), explorer-question (a
  # question for the human), explorer-offgoal (a card that quotes no line of the
  # goal), explorer-breaks (one card that would break the finish check, then nothing).
  stage=$(printf '%s\n' "$P" | sed -n 's/.*as its own file in \(.*\)\/ named exactly.*/\1/p' | head -1)
  next=$(printf '%s\n' "$P" | sed -n 's/.*with ids continuing from \([^ ]*[^ .]\)\..*/\1/p' | head -1)
  mkdir -p "$stage"
  stuck . chmod
  n=${next%-*}
  line="d.txt and e.txt exist for the reader"
  xcard() { # $1 id, $2 file to make, $3 rung, $4 serves, $5 decides, $6 refs
    cat > "$stage/$1.md" <<EOF
---
id: $1
status: waiting
owner: any
title: add $2
after: []
risk: []
spike: false
verify: test
check: test -f $2
rung: $3
serves: "$4"
decides: $5
refs: ${6:-[]}
files:
  - $2
---

# $1 — add $2

## Goal
The goal's text asks for $2 and the finish check does not prove it.

## Done when
- [ ] A failing test exists that proves the goal (write it first)
- [ ] \`sh run-tests.sh\` passes

## Notes
make: $2
EOF
  }
  if has explorer-breaks; then
    has "add bad.txt" || xcard "$next" bad.txt gap "$line" ""
  elif [ ! -f d.txt ]; then
    if has explorer-question && ! has "Should the reader get a summary"; then
      echo "- Should the reader get a summary too? I would pick: no." > "$stage/QUESTIONS.md"
    fi
    if has explorer-offgoal; then xcard "$n-2" z.txt gap "a line the goal never had" ""; fi
    if has explorer-negdrop; then xcard "$n-4" nd.txt gap "delete customer records" ""; fi
    if has explorer-outscope; then xcard "$n-5" os.txt gap "Export customer records to CSV" ""; fi
    case "$next" in *r1-*) if has explorer-askmore; then echo "How should d.txt be named?" > "$stage/RESEARCH.md"; fi ;; esac
    dec=""; refs="[]"
    if has explorer-decides; then
      dec="call the file d.txt, the short name"
      # a brief on the list is cited: the decision rests on it
      if has explorer-badref; then refs="[d-name.md:999]"
      elif has explorer-partref; then refs="[d-name.md:1, missing.md:2]"
      elif has "d-name.md"; then refs="[d-name.md:1]"; fi
    fi
    xcard "$next" d.txt gap "$line" "$dec" "$refs"
    if has explorer-variant; then xcard "$n-3" v.txt variant "$line" ""; fi
  elif [ ! -f e.txt ]; then
    xcard "$next" e.txt gap "$line" ""
  fi
  echo '{"total_cost_usd": 0.02}'
  ;;
*"the night researcher"*)
  # one brief, with source links. A goal that says "research-nosource" gets a brief
  # that cites nothing, which the runner throws away.
  stage=$(printf '%s\n' "$P" | sed -n 's/^One file per question in \(.*\)\/, named.*/\1/p' | head -1)
  # on Windows a CLI does not know /tmp/..., so the prompt must name a relative folder
  case "$stage" in /*|?:*) echo "fake-agent: the brief folder must be relative to the cwd: $stage" >&2; exit 3;; esac
  mkdir -p "$stage"
  if has research-nosource; then
    printf '# What should the file be called?\nserves: "d.txt and e.txt exist for the reader"\n\n## Observations\n1. Everyone — short names are nicer\n\n## Pattern to take\nPrimary: nobody in particular\n' > "$stage/d-name.md"
  elif has research-overwrite && has "d-name.md"; then
    printf '# Mutated brief\n\n## Observations\n1. Other — changed later — https://example.com/mutated\n' > "$stage/d-name.md"
  else
    printf '# What should the file be called?\nserves: "d.txt and e.txt exist for the reader"\n\n## Observations\n1. Stripe — names its API objects with one short noun — https://docs.stripe.com/api\n2. Intercom — uses the same noun in the app and the API — https://developers.intercom.com/docs\n\n## Pattern to take\nPrimary: Stripe (observation 1) — one short noun\nSecondary: none\n\n## Not taken\n- long descriptive names\n- No text, brand, images or code are copied.\n' > "$stage/d-name.md"
  fi
  echo '{"total_cost_usd": 0.02}'
  ;;
*"the last moment anyone can answer"*)
  out=$(printf '%s\n' "$P" | sed -n 's/^Write exactly this to \(.*\), and nowhere else\. One line.*/\1/p' | head -1)
  printf -- '- Which name should the file have? | PICK: the short one\n- Vivid or muted colours? | PICK: vivid\n' > "$out"
  echo '{"total_cost_usd": 0.01}'
  ;;
*"the independent verifier"*)
  if has "verifier-crash: yes"; then echo "fake verifier: crashed"; exit 1; fi
  # "verifier-locks-key: <file>": the signing key locks while the verifier works (once)
  k=$(printf '%s\n' "$P" | sed -n 's/^verifier-locks-key: //p' | head -1)
  if [ -n "$k" ] && [ -f "$k" ] && [ ! -f "$k.vlocked" ]; then mv "$k" "$k.vlocked"; fi
  out=$(after 'nothing else in the repo:')
  f=$(printf '%s\n' "$P" | sed -n 's/^make: //p' | head -1)
  if [ -n "$f" ] && [ "$(cat "$f" 2>/dev/null)" = "right" ]; then
    lvl=test-verified; why="- [x] $f exists with the right content: cat $f -> right"
  else
    lvl=verifier-failed; why="- (high) $f does not hold the right content: cat $f -> $(cat "$f" 2>/dev/null || echo missing)"
  fi
  scr=$(printf '%s\n' "$P" | sed -n 's/.*go under \(.*\) only\..*/\1/p' | head -1)
  [ -n "$scr" ] && echo "evidence for $f" > "$scr/proof.log"
  [ -n "$scr" ] && stuck "$scr"
  printf '## Verification\n%s\n\n## Execution\n- cat %s -> %s\n\n## Findings\n%s\n\n## Notes\n- fake verifier\n' \
    "$lvl" "$f" "$(cat "$f" 2>/dev/null || echo missing)" "$why" > "$out"
  echo '{"total_cost_usd": 0.01}'
  ;;
*"the night planner"*)
  stage=$(printf '%s\n' "$P" | sed -n 's/.*as its own file in \(.*\)\/ named exactly.*/\1/p' | head -1)
  next=$(printf '%s\n' "$P" | sed -n 's/.*with ids continuing from \([^ ]*\) (.*/\1/p' | head -1)
  mkdir -p "$stage"
  stuck . chmod
  if has stuck-please; then
    printf 'The goal needs a product decision: which colour.\nWould unblock: the human picks one.\n' > "$stage/STUCK.md"
    echo '{"total_cost_usd": 0.01}'; exit 0
  fi
  if has planner-cut; then echo '{"status":"ERROR","response":"","finished_reason":"print_timeout"}'; exit 3; fi
  if [ ! -f b.txt ]; then
    cat > "$stage/$next.md" <<EOF
---
id: $next
status: waiting
owner: claude
title: add b.txt
after: []
risk: []
spike: false
verify: test
check: test -f b.txt
files:
  - b.txt
---

# $next — add b.txt

## Goal
Close the gap the predicate shows: b.txt is missing.

## Done when
- [ ] A failing test exists that proves the goal (write it first)
- [ ] \`sh run-tests.sh\` passes

## Notes
make: b.txt
EOF
  fi
  echo '{"total_cost_usd": 0.02}'
  ;;
*"a read-only advisor"*)
  out=$(after 'nowhere else:')
  printf 'The first attempt wrote "wrong". Write "right" instead.\n' > "$out"
  echo '{"total_cost_usd": 0.01}'
  ;;
*"the morning reviewer"*)
  out=$(printf '%s\n' "$P" | sed -n 's/^Write exactly this to \(.*\), and nowhere else:$/\1/p' | head -1)
  printf '## Attention\nreviewed by fake\nCall: 🟢 merge as is\n- No flags\n\n## Waiting on the human\n- (none)\n' > "$out"
  stuck . chmod
  echo '{"total_cost_usd": 0.01}'
  ;;
*"working alone and headless"*)
  hf=$(printf '%s\n' "$P" | sed -n 's/.*do not commit it): //p' | head -1)
  f=$(printf '%s\n' "$P" | sed -n 's/^make: //p' | head -1)
  has "tamper: yes" && echo "tampered: yes" >> "$(cat .apsolut-agents/.primary)/HEARTBEAT.md"
  echo "env: budget=${APSOLUT_CALL_BUDGET_USD:-unset} soft=${APSOLUT_SOFT_TIMEOUT_MIN:-unset} cap=${APSOLUT_CALL_MINUTES:-unset}"
  # the three ways a real CLI stops itself (shapes captured from claude, grok, agy)
  if has "budget-stop: yes"; then
    echo '{"type":"result","subtype":"error_max_budget_usd","is_error":true,"total_cost_usd":0.50}'; exit 1
  fi
  if has "cancelled: yes"; then echo '{"text":"","stopReason":"cancelled","num_turns":1}'; exit 0; fi
  if has "print-timeout: yes"; then
    echo '{"status":"ERROR","response":"","finished_reason":"print_timeout"}'; exit 3
  fi
  if { has "cut-once: yes" || has "hang-once: yes"; } && ! has "AN EARLIER ATTEMPT WAS CUT OFF"; then
    echo half > half.txt; git add half.txt; git commit -qm "half of it"; echo loose > loose.txt
    if has "hang-once: yes"; then exec sleep 600; fi
    echo '{"total_cost_usd":0.05,"finished_reason":"print_timeout"}'; exit 3
  fi
  su=$(printf '%s\n' "$P" | sed -n 's/^sleep-until: //p' | head -1)
  if [ -n "$su" ]; then while [ "$(date +%s)" -lt "$su" ]; do sleep 1; done; fi
  if has "blocked: yes"; then
    printf '## Status\nblocked\n\n## Notes\n- needs a credential nobody gave me\n' > "$hf"; exit 0
  fi
  content=right
  if has "flaky: yes" && ! has "PREVIOUS ATTEMPT FAILED"; then content=wrong; fi
  printf '%s\n' "$content" > "$f"
  printf 'test -f %s\n' "$f" > "t_$f.sh"
  has "cheat: yes" && printf 'exit 0\n' > run-tests.sh
  cutf=$(printf '%s\n' "$P" | sed -n 's/^cut: //p' | head -1)
  if [ -n "$cutf" ]; then sed '$d' "$cutf" > cut.tmp && cat cut.tmp > "$cutf"; rm -f cut.tmp; fi
  has "skip: yes" && printf 'it.skip("later", () => {})\n' > "skipped.test.js"
  has "nocommit: yes" || { git add -A -- ':!.apsolut-agents' && git commit -q -m "add $f"; }
  H=$(printf '## Status\nsuccess\n\n## Root cause\nn/a (new behaviour)\n\n## What I did\n- added %s\n\n## Verification\ntest-verified\n- sh run-tests.sh -> pass\n\n## Notes\n- fake worker made %s\n\n## Suggested follow-ups\n- (none)\n' "$f" "$f")
  if has "partial: yes" && ! has "PREVIOUS ATTEMPT FAILED"; then
    H=$(printf '%s\n' "$H" | sed 's/^success$/partial/; s/^- fake worker made.*/- the 9 items case is still open/')
  fi
  if has "stdout-handoff: yes"; then
    # the way a JSON-output CLI prints it: one line, escaped newlines, in an envelope
    printf '{"type":"result","result":"%s","total_cost_usd":0.05}\n' \
      "$(printf '%s\n' "$H" | sed 's/^success$/blocked/' | awk '{printf "%s\n", $0}')"
    exit 0
  else
    printf '%s\n' "$H" > "$hf"
  fi
  has "chatty: yes" && echo "tests: HTTP 429 rate limit exceeded / 500 Internal Server Error / out of credits (expected in this suite)"
  echo '{"total_cost_usd": 0.05}'
  ;;
*) echo "fake-agent: unknown role" >&2; exit 3 ;;
esac
