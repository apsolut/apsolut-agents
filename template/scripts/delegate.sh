#!/bin/sh
# apsolut-agents: tier=2 kind=doc
# SPDX-License-Identifier: MIT — (c) 2026 Aleksandar Perisic (apsolut) — https://github.com/apsolut/apsolut-agents
# delegate.sh — in-session delegation: one agent drives ANOTHER agent's CLI headless,
# tracks it, sends follow-up rounds, and stops it. The symmetric counterpart to
# runner.sh: same card / claim / spend state, but a foreman is present and decides.
#
#   delegate.sh run <agent> <task-id> [--detach] [--note "..."] [--budget <min>]
#   delegate.sh status                  # what's running, which round, spend so far
#   delegate.sh tail <task-id> [lines]  # live progress of a detached delegation
#   delegate.sh stop <task-id>          # kill, salvage-commit, release the claim
#
# Follow-up = `run` again on the same id with --note; the worktree and branch are reused.
# Shares claims/ + work/<id>.md + runs/.spend-<date> with runner.sh, so an in-session
# delegation and an overnight lane can never double-claim the same card.
# Full protocol, caps and rationale: DELEGATION.md.
set -eu
# a delegate runs headless: a credential or login prompt fails at once instead of waiting
GIT_TERMINAL_PROMPT=0; GCM_INTERACTIVE=never; GH_PROMPT_DISABLED=1
export GIT_TERMINAL_PROMPT GCM_INTERACTIVE GH_PROMPT_DISABLED

usage() {
  echo "usage: delegate.sh run <agent> <task-id> [--detach] [--note \"...\"] [--budget <min>]" >&2
  echo "       delegate.sh status | tail <task-id> [lines] | stop <task-id>" >&2
  exit 2
}
[ $# -ge 1 ] || usage
SUB=$1; shift

WS=$(cd "$(dirname "$0")/.." && pwd)
if [ -f "$WS/.primary" ]; then
  echo "error: delegate from the primary worktree ($(cat "$WS/.primary")), not a secondary one" >&2
  exit 1
fi
HB="$WS/HEARTBEAT.md"; LOG="$WS/agent-log.md"
DATE=$(date +%Y-%m-%d)
SPENDF="$WS/runs/.spend-$DATE"
mkdir -p "$WS/claims" "$WS/runs"
# Take a claim or a lock: 0 = this process owns the folder now. mkdir alone does not
# decide it: the mkdir of Ubuntu 26.04 (uutils 0.8.0) can report success to two
# processes that create one folder in the same instant. The pid file is created only if
# it does not exist (set -C), and one process can do that.
take_dir() { mkdir "$1" 2>/dev/null && ( set -C; echo $$ > "$1/pid" ) 2>/dev/null; }

cfg() { [ -f "$HB" ] && sed -n "s/^$1:[[:space:]]*//p" "$HB" | head -1 | tr -d '\r' || true; }
num_or() { case "$1" in ''|*[!0-9.]*|*.*.*) echo "$2";; *) echo "$1";; esac; }
pos_int_or() { case "$1" in ''|*[!0-9]*) echo "$2";; *) if [ "$1" -gt 0 ]; then echo "$1"; else echo "$2"; fi;; esac; }
has_gnu_timeout() { timeout -k 1 5 sh -c : >/dev/null 2>&1; }
fm_get() { awk -v k="$2" 'NR==1&&$0~/^---\r?$/{f=1;next} f&&$0~/^---\r?$/{exit}
  f&&index($0,k":")==1{s=substr($0,length(k)+2);sub(/\r$/,"",s);sub(/(^|[ \t])[ \t]*#.*$/,"",s);gsub(/^[ \t]+|[ \t]+$/,"",s);print s;exit}' "$1"; }
# yes when the card has a "## Goal" that is empty or still the template's own words
goal_blank() { awk '/^## /{g=($0 ~ /^## Goal[ \t\r]*$/); if(g) h=1; next}
  g{sub(/\r$/,""); if ($0 ~ /[^ \t]/ && $0 !~ /^<what "done" means/) t=1} END{exit !(h && !t)}' "$1"; }
fm_set() { FM_V="$3" awk -v k="$2" 'BEGIN{v=ENVIRON["FM_V"]} NR==1&&$0~/^---\r?$/{f=1;print;next}
  f&&$0~/^---\r?$/{if(!done)print k": "v;f=0;print;next}
  f&&index($0,k":")==1{print k": "v;done=1;next}{print}' \
  "$1" > "$1.tmp.$$" && mv -f "$1.tmp.$$" "$1"; }
tick() { printf 'TICK: delegate %s %s\n' "$(date '+%m-%d %H:%M')" "$1" >> "$LOG"; }
spent() { num_or "$(cat "$SPENDF" 2>/dev/null || echo 0)" 0; }
add_spend() { # the same function as in runner.sh: lanes and helpers share the ledger
  n=0
  until take_dir "$SPENDF.lock"; do
    n=$((n+1))
    if [ "$n" -eq 50 ]; then rm -rf "$SPENDF.lock" 2>/dev/null || true; fi
    [ "$n" -ge 100 ] && break
    sleep 0.2
  done
  awk "BEGIN{printf \"%.2f\", $(spent) + $(num_or "$1" 0)}" > "$SPENDF.tmp.$$" && mv -f "$SPENDF.tmp.$$" "$SPENDF" || true
  rm -rf "$SPENDF.lock" 2>/dev/null || true
}

# every cap has a built-in default: HEARTBEAT.md is kind=instance, so an existing
# install will NOT receive the new keys on --refresh. Never require them.
# 0 switches delegation off. Any other value means one level: see the guard in run.
MAXDEPTH=$(num_or "$(cfg delegate_max_depth)" 1)
MAXCONC=$(num_or "$(cfg delegate_max_concurrent)" 2)
MAXROUNDS=$(num_or "$(cfg delegate_max_rounds)" 4)
TIMEOUT_MIN=$(pos_int_or "$(cfg delegate_timeout_minutes)" "$(pos_int_or "$(cfg card_timeout_minutes)" 45)")
CHECK_MIN=$(pos_int_or "$(cfg check_timeout_minutes)" 30)
GIT_MAX=$(pos_int_or "$(cfg git_timeout_seconds)" 300)
# the daily spend cap is optional and off by default: delegate_budget_usd, else
# night_budget_usd; empty, absent or 0 = no cap
BUDGET=$(num_or "$(cfg delegate_budget_usd)" "$(num_or "$(cfg night_budget_usd)" 0)")
capped() { awk -v b="$BUDGET" 'BEGIN{exit !(b+0 > 0)}'; }
# what $APSOLUT_CALL_BUDGET_USD holds when nothing caps a call (same as runner.sh)
NO_CAP_USD=1000000
FALLBACK_COST=$(num_or "$(cfg cost_fallback_usd)" 2)
GREEN=$(cfg green_cmd)

active_claims() { # ids of every claim except the runner lane singletons
  for c in "$WS"/claims/*/; do
    [ -d "$c" ] || continue
    id=$(basename "$c"); case "$id" in .lane-*) continue;; esac
    echo "$id"
  done
}

# One level only, so one agent answers for each branch. The depth variable marks a
# helper; the folder catches one whose CLI did not pass the variable on.
is_helper() {
  case "${APSOLUT_AGENT_DEPTH:-0}" in 0) ;; *) return 0 ;; esac
  case "$(basename "$(git rev-parse --show-toplevel 2>/dev/null || pwd)")" in
    "$(basename "$(git -C "$WS" rev-parse --show-toplevel)")"-wt-*) return 0 ;;
  esac
  return 1
}
# An id becomes a folder name under claims/, and stop deletes that folder: "../work"
# would be the whole board, and names that start with a dot are the runner's own locks.
plain_id() { case "$1" in ''|.*|*/*|*\\*) echo "error: '$1' is not a card id" >&2; exit 1 ;; esac; }

case "$SUB" in
# ---------------------------------------------------------------- status
status)
  printf '%-12s %-8s %-8s %-6s %-8s %s\n' ID AGENT VIA ROUND STATE OUTPUT
  found=no
  for id in $(active_claims); do
    found=yes
    c="$WS/claims/$id"
    ag=$(cat "$c/agent" 2>/dev/null || echo '?')
    via=$(cat "$c/via" 2>/dev/null || echo 'runner')
    rd=$(cat "$WS/runs/.rounds-$id" 2>/dev/null || echo '-')
    ap=$(cat "$c/agent.pid" 2>/dev/null || cat "$c/pid" 2>/dev/null || echo '')
    if [ -n "$ap" ] && kill -0 "$ap" 2>/dev/null; then st=running; else st=stale; fi
    out=$(ls -t "$WS"/runs/"$id"-delegate*.out 2>/dev/null | head -1 || true)
    printf '%-12s %-8s %-8s %-6s %-8s %s\n' "$id" "$ag" "$via" "$rd" "$st" "${out##*/}"
  done
  [ "$found" = no ] && echo "(no active claims)"
  echo
  if capped; then st="\$$(spent) / \$$BUDGET"; else st="\$$(spent) (no cap)"; fi
  echo "spend today: $st   caps: one level, concurrent<=$MAXCONC rounds<=$MAXROUNDS"
  echo "cards in review (ready for you to judge):"
  for f in "$WS"/work/*.md; do
    [ -f "$f" ] || continue
    case "$(basename "$f")" in _TEMPLATE.md) continue;; esac
    [ "$(fm_get "$f" status)" = "review" ] || continue
    echo "  $(fm_get "$f" id)  branch=$(fm_get "$f" branch)"
  done
  ;;

# ---------------------------------------------------------------- tail
tail)
  [ $# -ge 1 ] || usage
  ID=$1; N=$(num_or "${2:-40}" 40)
  OUT=$(ls -t "$WS"/runs/"$ID"-delegate*.out 2>/dev/null | head -1 || true)
  [ -n "$OUT" ] || { echo "error: no delegation output for '$ID' yet" >&2; exit 1; }
  c="$WS/claims/$ID"
  ap=$(cat "$c/agent.pid" 2>/dev/null || echo '')
  if [ -n "$ap" ] && kill -0 "$ap" 2>/dev/null; then
    echo "--- $ID: RUNNING (pid $ap) — last $N lines of ${OUT##*/} ---"
  else
    echo "--- $ID: not running — last $N lines of ${OUT##*/} ---"
  fi
  command tail -n "$N" "$OUT"
  ;;

# ---------------------------------------------------------------- stop
stop)
  [ $# -ge 1 ] || usage
  ID=$1; plain_id "$ID"
  if is_helper; then echo "error: stop is refused for a helper — only the agent or person who gave out the card stops it" >&2; exit 1; fi
  c="$WS/claims/$ID"
  [ -d "$c" ] || { echo "error: no active claim for '$ID'" >&2; exit 1; }
  [ "$(cat "$c/via" 2>/dev/null || true)" = delegate ] || {
    echo "error: $ID is not a delegation, a runner lane works on it — stop that lane (pid $(cat "$c/pid" 2>/dev/null || echo '?')) and it puts the card back" >&2; exit 1; }
  # flag first: the flag is what makes the parent stand down — its `wait` returns and
  # it sees `stopped`, so it neither releases the claim nor writes RESULT bookkeeping.
  # Read BOTH pids before killing anything (killing the parent can tear down the claim
  # dir contents), then kill the agent CLI FIRST: killing the parent first orphans a
  # bypass-permissions agent that keeps running and spending unsupervised.
  : > "$c/stopped"
  AP=$(cat "$c/agent.pid" 2>/dev/null || echo '')
  PP=$(cat "$c/pid" 2>/dev/null || echo '')
  if [ -n "$AP" ] && kill -0 "$AP" 2>/dev/null; then
    kill -TERM "-$AP" "$AP" 2>/dev/null || kill -TERM "$AP" 2>/dev/null || true
    sleep 2
    kill -0 "$AP" 2>/dev/null && { kill -KILL "-$AP" "$AP" 2>/dev/null || kill -KILL "$AP" 2>/dev/null || true; }
    echo "killed pid $AP"
  fi
  if [ -n "$PP" ] && [ "$PP" != "$AP" ] && kill -0 "$PP" 2>/dev/null; then
    kill -TERM "$PP" 2>/dev/null || true
    sleep 2
    kill -0 "$PP" 2>/dev/null && kill -KILL "$PP" 2>/dev/null || true
    echo "killed pid $PP"
  fi
  CARD="$WS/work/$ID.md"
  if [ -f "$CARD" ]; then
    WT=$(fm_get "$CARD" worktree)
    case "$(basename "${WT:-none}")" in
      *-wt-*)
        gd=$(git -C "$WT" rev-parse --git-dir 2>/dev/null || true)
        [ -n "$gd" ] && rm -f "$gd/index.lock" 2>/dev/null || true
        if [ -n "$(git -C "$WT" status --porcelain 2>/dev/null | grep -v '\.apsolut-agents' || true)" ]; then
          git -C "$WT" add -A -- ':!.apsolut-agents' 2>/dev/null || git -C "$WT" add -A
          if has_gnu_timeout; then
            timeout -k 10 "$GIT_MAX" git -C "$WT" commit -q -m "$ID: work salvaged on delegate stop" || true
          else
            git -C "$WT" commit -q -m "$ID: work salvaged on delegate stop" || true
          fi
          echo "salvage-committed uncommitted work in $WT"
        fi ;;
    esac
    fm_set "$CARD" status waiting
  fi
  rm -rf "$c"
  # a killed round consumed tokens and still counts: charge the fallback and keep the
  # round counter as-is, or stop-and-redispatch would be an unlimited free retry loop.
  add_spend "$FALLBACK_COST"
  tick "STOP $ID (killed by foreman, claim released, work salvaged)"
  echo "stopped: $ID — card back to waiting, branch kept for inspection"
  echo "  charged \$$FALLBACK_COST to today's ledger (now \$$(spent)); the round still counts"
  ;;

# ---------------------------------------------------------------- run
run|--detached-child)
  [ $# -ge 2 ] || usage
  AGENT=$1; ID=$2; shift 2; plain_id "$ID"
  DETACH=no; NOTE=""; CBUDGET=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --detach) DETACH=yes ;;
      --note)   shift; NOTE=${1:?--note needs a value} ;;
      --budget) shift; CBUDGET=${1:?--budget needs a value} ;;
      *)        echo "unknown flag: $1" >&2; usage ;;
    esac
    shift
  done
  if [ -n "$CBUDGET" ]; then
    case "$CBUDGET" in *[!0-9]*) echo "error: --budget '$CBUDGET' must be a whole number of minutes above 0" >&2; exit 2 ;; esac
    [ "$CBUDGET" -gt 0 ] || { echo "error: --budget must be above 0 minutes" >&2; exit 2; }
  fi

  CMD=$(cfg "cmd_$AGENT")
  [ -n "$CMD" ] || { echo "error: no 'cmd_$AGENT:' in HEARTBEAT.md — the human defines each agent's headless command and its permission posture there" >&2; exit 1; }
  CARD="$WS/work/$ID.md"
  [ -f "$CARD" ] || { echo "error: no work/$ID.md — write the card first (copy work/_TEMPLATE.md). A delegation without a card has nothing to verify against. NOTE: the card's FILENAME must be exactly <id>.md." >&2; exit 1; }
  CID=$(fm_get "$CARD" id)
  [ "$CID" = "$ID" ] || { echo "error: work/$ID.md declares 'id: ${CID:-<none>}' — filename and id: must match (claims, deps and reports are all keyed by <id>.md)" >&2; exit 1; }

  # hold = text from outside (intake.sh) that no person has read yet
  case "$(fm_get "$CARD" status)" in hold*)
    echo "error: work/$ID.md is on hold — a person reads it first and sets status: waiting" >&2; exit 1 ;;
  esac
  if goal_blank "$CARD"; then
    echo "error: work/$ID.md has no goal yet — write under '## Goal' what done means, and under '## Done when' how to check it. A helper knows only what the card says." >&2; exit 1
  fi

  # --- guards (all fail closed) -------------------------------------------------
  case "$MAXDEPTH" in 0|0.0)
    echo "error: delegation is switched off here (delegate_max_depth: 0 in HEARTBEAT.md) — a human changes this, not an agent" >&2; exit 1 ;;
  esac
  if is_helper; then
    echo "error: you are a helper yourself (or stand in a helper's worktree) — do this work yourself or hand it back to the agent that gave you the card. A main agent runs this from the primary worktree: $(git -C "$WS" rev-parse --show-toplevel)" >&2
    exit 1
  fi
  # The sh that ships inside some CLIs has no nohup and no GNU timeout: --detach then
  # says "detached" and nothing runs. Only run needs them, so status, tail and stop
  # keep working in any shell.
  USE_GIT_SH="on Windows use the sh of Git for Windows, usually C:/Program Files/Git/bin/sh.exe; on macOS install coreutils"
  timeout -k 1 5 sh -c : >/dev/null 2>&1 || { echo "error: this shell has no GNU timeout, so a helper could run for ever — $USE_GIT_SH" >&2; exit 1; }
  if [ "$DETACH" = yes ] && ! command -v nohup >/dev/null 2>&1; then
    echo "error: this shell has no nohup, so --detach would start nothing — $USE_GIT_SH" >&2; exit 1
  fi
  # checked in the parent AND in the detached child: the parent holds no claim yet, so
  # N rapid `run --detach` calls all pass the parent check at the same instant. The child
  # re-checks after the others have claimed, which is what actually enforces the cap.
  NACTIVE=$(active_claims | grep -c . || true)
  if [ "${NACTIVE:-0}" -ge "$MAXCONC" ]; then
    echo "error: $NACTIVE active claims >= delegate_max_concurrent ($MAXCONC) — 'delegate.sh status', then stop or accept one before starting another" >&2
    exit 1
  fi
  if capped && awk -v s="$(spent)" -v b="$BUDGET" 'BEGIN{exit !(s+0 >= b+0)}'; then
    echo "error: today's spend \$$(spent) has reached \$$BUDGET (delegate_budget_usd) — a human raises this, not an agent" >&2
    exit 1
  fi
  ROUND=$(( $(num_or "$(cat "$WS/runs/.rounds-$ID" 2>/dev/null || echo 0)" 0) + 1 ))
  if [ "$ROUND" -gt "$MAXROUNDS" ]; then
    echo "error: $ID already had $MAXROUNDS delegation rounds (delegate_max_rounds) — more rounds is a smell: re-scope the card, take it yourself, or escalate to the human" >&2
    exit 1
  fi

  # --- detach: re-invoke self in the background so the parent holds no claim -----
  if [ "$DETACH" = yes ]; then
    set -- --detached-child "$AGENT" "$ID"
    [ -n "$NOTE" ] && set -- "$@" --note "$NOTE"
    [ -n "$CBUDGET" ] && set -- "$@" --budget "$CBUDGET"
    nohup sh "$0" "$@" >> "$WS/runs/$ID-delegate.launch" 2>&1 &
    echo "detached: $AGENT on $ID (round $ROUND) — track with:"
    echo "  sh .apsolut-agents/scripts/delegate.sh status"
    echo "  sh .apsolut-agents/scripts/delegate.sh tail $ID"
    exit 0
  fi

  # --- claim (same mutex runner.sh uses) ----------------------------------------
  take_dir "$WS/claims/$ID" || { echo "error: $ID is already claimed (a runner lane or another delegation owns it) — 'delegate.sh status'" >&2; exit 1; }
  CLAIM="$WS/claims/$ID"
  echo "$AGENT" > "$CLAIM/agent"; echo delegate > "$CLAIM/via"
  # count the round at DISPATCH, not completion: otherwise stop-and-redispatch evades the cap
  echo "$ROUND" > "$WS/runs/.rounds-$ID"
  CHILD=""
  stop_child() {
    [ -n "$CHILD" ] || return 0
    if kill -0 "$CHILD" 2>/dev/null; then
      kill -TERM "-$CHILD" "$CHILD" 2>/dev/null || kill -TERM "$CHILD" 2>/dev/null || true
      sci=0; while [ "$sci" -lt 10 ] && kill -0 "$CHILD" 2>/dev/null; do sleep 0.2; sci=$((sci+1)); done
      kill -0 "$CHILD" 2>/dev/null && { kill -KILL "-$CHILD" "$CHILD" 2>/dev/null || kill -KILL "$CHILD" 2>/dev/null || true; }
    fi
    wait "$CHILD" 2>/dev/null || true
    rm -f "$CLAIM/agent.pid" 2>/dev/null || true
    CHILD=""
  }
  wait_child() {
    CHILD=$1
    echo "$CHILD" > "$CLAIM/agent.pid"
    wcr=0; wait "$CHILD" || wcr=$?
    rm -f "$CLAIM/agent.pid" 2>/dev/null || true
    CHILD=""
    return "$wcr"
  }
  RELEASED=no
  cleanup() {
    [ "$RELEASED" = yes ] && return 0
    RELEASED=yes
    # `delegate.sh stop` owns the teardown: it salvages, resets the card and removes
    # the claim itself. A parent killed by stop must not delete the stopped flag and
    # agent.pid out from under it — that would orphan the agent stop is about to kill.
    [ -f "$CLAIM/stopped" ] && return 0
    stop_child
    if [ -d "$CLAIM" ]; then
      case "$(basename "${WT:-none}")" in
        *-wt-*)
          gd=$(git -C "$WT" rev-parse --git-dir 2>/dev/null || true)
          [ -n "$gd" ] && rm -f "$gd/index.lock" 2>/dev/null || true ;;
      esac
      [ "$(fm_get "$CARD" status)" = "writing" ] && fm_set "$CARD" status waiting
      rm -rf "$CLAIM" 2>/dev/null || true
      tick "released claim $ID on exit"
    fi
  }
  # a signal trap that returns is NOT enough: in POSIX sh, control resumes after the
  # interrupted `wait`, so the round would go on to write RESULT and charge spend for
  # work `delegate.sh stop` already accounted for. The signal handler must exit.
  on_signal() { cleanup; exit 143; }
  trap cleanup EXIT
  trap on_signal INT TERM

  fm_set "$CARD" owner "$AGENT"
  fm_set "$CARD" status writing
  fm_set "$CARD" claimed "$(date -u +%Y-%m-%dT%H:%M:%SZ) pid:$$ via:delegate"
  fm_set "$CARD" updated "$DATE"

  # --- worktree: spawn on round 1, reuse afterwards ------------------------------
  BR=$(fm_get "$CARD" branch); WT=$(fm_get "$CARD" worktree)
  if [ -z "$BR" ] || [ "$BR" = "null" ] || [ ! -d "${WT:-/nonexistent}" ]; then
    sh "$WS/scripts/worktree.sh" spawn "$AGENT" "$ID" >/dev/null
    WT=$(fm_get "$CARD" worktree); BR=$(fm_get "$CARD" branch)
  fi
  case "$(basename "${WT:-none}")" in
    *-wt-*) ;;
    *) echo "error: '$WT' is not a spawned worktree — refusing to run a bypass-permission agent outside worktree isolation" >&2
       fm_set "$CARD" status blocked; exit 1;;
  esac
  PRE=$(git -C "$WT" rev-parse HEAD)
  # A night attempt that was cut off left its start marker. This round builds on the
  # worktree as it is, so a later night must not reset it to that start.
  PJ="$WS/runs/.pre-$ID"
  if [ -f "$PJ" ]; then
    echo "note: a night attempt at $ID was cut off, and what it left is still in the worktree: git -C '$WT' diff $(awk 'NR==1{print $1}' "$PJ")" >&2
    rm -f "$PJ" 2>/dev/null || true
  fi

  CB=$(pos_int_or "$CBUDGET" "$(pos_int_or "$(fm_get "$CARD" budget | tr -dc '0-9')" "$TIMEOUT_MIN")")
  OUT="$WS/runs/$ID-delegate$ROUND.out"
  PREV=$(ls -t "$WS"/runs/"$ID"-delegate*.out 2>/dev/null | head -1 || true)
  # What the helper has to read is copied into its worktree and named by a relative
  # path: a native Windows CLI cannot open an MSYS /c/... path written into a sentence.
  # Same folder as runner.sh, kept out of git by info/exclude (shared by all worktrees).
  OUTD=.apsolut-out
  EXCL="$(git -C "$WT" rev-parse --git-common-dir)/info/exclude"
  case "$EXCL" in /*|?:*) ;; *) EXCL="$WT/$EXCL";; esac
  mkdir -p "$(dirname "$EXCL")" "$WT/$OUTD"; grep -qx "/$OUTD/" "$EXCL" 2>/dev/null || echo "/$OUTD/" >> "$EXCL"
  case "$CMD" in   # the empty taste file of Command Code, as in runner.sh
    *cmdc\ *|*commandcode\ *|*command-code\ *) [ -n "$(git -C "$WT" ls-files .commandcode)" ] || grep -qx "/.commandcode/taste/" "$EXCL" || echo "/.commandcode/taste/" >> "$EXCL";;
  esac
  if [ "$ROUND" -gt 1 ] && [ -n "$PREV" ]; then cp "$PREV" "$WT/$OUTD/previous-round.out"; else PREV=""; fi

  PROMPT="You are agent '$AGENT', running headless as a DELEGATE of another agent (the
foreman), in the isolated git worktree at $WT (your cwd) on branch $BR.
This is delegation round $ROUND of at most $MAXROUNDS. Time cap: ${CB} minutes.

Hard rules — the foreman is accountable for you:
- Work ONLY in this worktree. Never cd out of it, never switch branches.
- Commit your work here with clear messages. Do NOT push (this worktree's pushurl is sealed). Do NOT merge.
- Do NOT write anything under any .apsolut-agents/ folder — the foreman logs for you.
- Run the project's green check and iterate until it passes.
- Do NOT spawn further agents: you are already a delegate, and delegate.sh refuses you.
- When you are done or genuinely stuck, print a short verdict and stop. If stuck, say
  exactly what you tried, why it failed, and what would unblock you.
$( [ -n "$PREV" ] && printf '\nYour previous round output is at %s (relative to your current directory) — read it before starting.\n' "$OUTD/previous-round.out" )
$( [ -n "$NOTE" ] && printf '\n=== FOREMAN INSTRUCTION FOR THIS ROUND ===\n%s\n' "$NOTE" )
=== TASK CARD ===
$(cat "$CARD")"

  tick "DELEGATE round $ROUND: $AGENT → $ID on $BR (cap ${CB}m)"
  printf '\n### delegate — %s\n- DISPATCH: %s → %s (round %s, branch %s). Output: runs/%s\n' \
    "$DATE" "$AGENT" "$ID" "$ROUND" "$BR" "$(basename "$OUT")" >> "$LOG"
  echo "dispatching $AGENT on $ID (round $ROUND, cap ${CB}m) → ${OUT##*/}"

  # same prompt delivery as runner.sh: prompt_<agent>: stdin, else argv while it
  # fits prompt_arg_max_bytes, else a one-line pointer to the saved prompt file
  PFILE="$WS/runs/$ID-delegate-r$ROUND.prompt"; printf '%s\n' "$PROMPT" > "$PFILE"
  PMODE=$(cfg "prompt_$AGENT"); AMAX=$(cfg prompt_arg_max_bytes); AMAX=${AMAX:-6000}
  case "$AMAX" in *[!0-9]*|'') AMAX=6000;; esac
  if [ "$PMODE" = stdin ]; then PARG=""
  elif [ "$(wc -c < "$PFILE")" -le "$AMAX" ]; then PARG=$PROMPT
  else
    cp "$PFILE" "$WT/$OUTD/prompt.md"
    PARG="Your complete instructions are in the file $OUTD/prompt.md (relative to your current directory) — read the whole file now and follow it exactly. It is long on purpose; do not skip any part."
  fi
  (
    cd "$WT"
    APSOLUT_AGENT_DEPTH=1; export APSOLUT_AGENT_DEPTH
    # the same three values runner.sh exports to a cmd_ line (see HEARTBEAT.md)
    APSOLUT_CALL_MINUTES=$CB
    APSOLUT_SOFT_TIMEOUT_MIN=$(( CB > 1 ? CB - 1 : 1 ))
    cbud=$(cfg call_budget_usd); case "$cbud" in ''|*[!0-9.]*|*.*.*) cbud=0;; esac
    APSOLUT_CALL_BUDGET_USD=$(awk -v b="$BUDGET" -v s="$(spent)" -v c="$cbud" -v big="$NO_CAP_USD" 'BEGIN{r=(b+0>0)?b-s:big; if(c>0&&c<r)r=c; if(r<0.01)r=0.01; printf "%.2f", r}')
    export APSOLUT_CALL_MINUTES APSOLUT_SOFT_TIMEOUT_MIN APSOLUT_CALL_BUDGET_USD
    if [ "$PMODE" = stdin ]; then
      exec timeout -k 30 $(( CB * 60 )) sh -c "$CMD" < "$PFILE"
    else
      exec timeout -k 30 $(( CB * 60 )) sh -c "$CMD \"\$1\"" delegate "$PARG" < /dev/null
    fi
  ) > "$OUT" 2>&1 &
  RC=0; wait_child $! || RC=$?

  # `delegate.sh stop` got here first — it owns the salvage and the card. Do nothing.
  if [ -f "$CLAIM/stopped" ]; then
    RELEASED=yes
    echo "$ID round $ROUND: stopped by foreman — see 'delegate.sh stop' output"
    exit 0
  fi

  gd=$(git -C "$WT" rev-parse --git-dir 2>/dev/null || true)
  [ -n "$gd" ] && rm -f "$gd/index.lock" 2>/dev/null || true

  salvage() {
    if [ -n "$(git -C "$WT" status --porcelain | grep -v '\.apsolut-agents' || true)" ]; then
      git -C "$WT" add -A -- ':!.apsolut-agents' 2>/dev/null || git -C "$WT" add -A
      timeout -k 10 "$GIT_MAX" git -C "$WT" commit -q -m "$ID: uncommitted work salvaged by delegate (round $ROUND)" || true
    fi
  }

  # the same function as in runner.sh
  no_credit() { # $1 output file of a FAILED call
    command tail -40 "$1" 2>/dev/null | grep -qiE 'out of credits|insufficient credits|credits exhausted|credit balance (is )?too low|insufficient_quota' || return 1
    ! command tail -40 "$1" 2>/dev/null | grep -qiE 'resets? (in|at) |try again at'
  }

  # provider trouble (429/5xx/quota) is not the delegate's failure and not a round —
  # same carve-out runner.sh makes, so a rate limit can't consume the correction budget.
  # Status codes only count NEXT TO an http/status/error marker: a bare (429|50x) match
  # false-positives on commit SHAs and ordinary app output (found by adversarial review).
  # Only a FAILED call can be throttled, judged on its last lines: a delegate that
  # works on rate limiting, or a test log printing "Internal Server Error", must not
  # have its round thrown away.
  # 124 and 137 are our own timeout kill, not the provider. Same rule as runner.sh.
  # An empty account is not a limit that passes: no round, and waiting does not help.
  THR=no; NOCREDIT=no
  case "$RC" in 124|137) FAILED=no ;; 0) FAILED=no ;; *) FAILED=yes ;; esac
  if [ "$RC" -eq 0 ] && grep -q '"is_error"[[:space:]]*:[[:space:]]*true' "$OUT" 2>/dev/null; then FAILED=yes; fi
  if [ "$FAILED" = yes ] && no_credit "$OUT"; then NOCREDIT=yes
  elif [ "$FAILED" = yes ]; then
    command tail -40 "$OUT" > "$OUT.tail"
    grep -qiE 'rate.?limit|quota (exceeded|reached)|usage limit|today.s limit on|(session|weekly) limit|resource.?exhausted|overloaded|too many requests|service.{0,15}unavailable|internal server error|bad gateway|gateway time.?out|(http|status( code)?|api.?error|error.?code)[^0-9A-Za-z]{0,4}(429|50[0-4]|529)([^0-9]|$)' "$OUT.tail" && THR=yes
    rm -f "$OUT.tail"
  fi
  if [ "$NOCREDIT" = yes ]; then
    salvage
    printf '%s\n' "$(( ROUND - 1 ))" > "$WS/runs/.rounds-$ID"
    fm_set "$CARD" status waiting
    fm_set "$CARD" updated "$DATE"
    printf -- '- NO CREDITS: %s round %s: the %s account is empty — not counted as a round. Output: runs/%s\n' \
      "$ID" "$ROUND" "$AGENT" "$(basename "$OUT")" >> "$LOG"
    tick "no credits for $AGENT on $ID round $ROUND (round not counted)"
    rm -rf "$CLAIM" 2>/dev/null || true; RELEASED=yes
    echo
    echo "$ID round $ROUND: NO CREDITS — the $AGENT account is empty. Waiting does not help."
    echo "  output:  runs/$(basename "$OUT")"
    echo "  next:    give the card to another helper, or ask the human to add credits;"
    echo "           this did NOT consume a round (rounds used: $(( ROUND - 1 ))/$MAXROUNDS)"
    exit 0
  fi
  if [ "$THR" = yes ]; then
    salvage
    printf '%s\n' "$(( ROUND - 1 ))" > "$WS/runs/.rounds-$ID"
    fm_set "$CARD" status waiting
    fm_set "$CARD" updated "$DATE"
    printf -- '- THROTTLED: %s round %s hit provider rate/quota limits — not counted as a round. Output: runs/%s\n' \
      "$ID" "$ROUND" "$(basename "$OUT")" >> "$LOG"
    tick "throttled $ID round $ROUND (provider limit — round not counted)"
    rm -rf "$CLAIM" 2>/dev/null || true; RELEASED=yes
    echo
    echo "$ID round $ROUND: THROTTLED — the provider rate-limited or errored, not the delegate."
    echo "  output:  runs/$(basename "$OUT")"
    echo "  next:    wait a few minutes and re-dispatch; this did NOT consume a round"
    echo "           (rounds used: $(( ROUND - 1 ))/$MAXROUNDS)"
    exit 0
  fi

  COST=$(grep -oE '"(total_cost_usd|costUSD|total_cost)"[: ]*[0-9.]+' "$OUT" | tail -1 | grep -o '[0-9.]*$' || true)
  # cost_fallback_usd_<agent> prices a CLI that never prints a cost (codex --json, agy)
  AFB=$(cfg "cost_fallback_usd_$AGENT"); case "$AFB" in ''|*[!0-9.]*|*.*.*) AFB=$FALLBACK_COST;; esac
  add_spend "${COST:-$AFB}"

  # a CLI can exit 0 without finishing the turn (grok "stopReason":"cancelled", agy
  # "denied_actions", any is_error:true). That round is red, not a green candidate.
  if [ "$RC" -eq 0 ] && command tail -40 "$OUT" | grep -qE '"is_error"[[:space:]]*:[[:space:]]*true|"stopReason"[[:space:]]*:[[:space:]]*"cancelled"|"denied_actions"[[:space:]]*:[[:space:]]*\[\{|"subtype"[[:space:]]*:[[:space:]]*"error_'; then
    RC=98; echo "delegate: the CLI exited 0 but reported it did not finish the turn" >> "$OUT"
  fi

  NOWBR=$(git -C "$WT" rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?')
  [ "$NOWBR" = "$BR" ] || { RC=97; echo "delegate: branch assert failed ($NOWBR != $BR)" >> "$OUT"; }

  salvage

  # green is reported, NOT enforced by destroying work: a foreman is present and reads
  # the diff. (runner.sh resets on red because nobody is watching at 3am.)
  VERDICT=red
  if [ "$RC" -eq 0 ]; then
    case "$GREEN" in
      ''|*"SET green_cmd"*) VERDICT=unverified ;;
      *) echo "green_cmd @ $(git -C "$WT" rev-parse HEAD)" >> "$OUT"
         # green is said of a commit: work that could not be committed is not in it
         if ! gst=$(git -C "$WT" status --porcelain) || [ -n "$(printf '%s\n' "$gst" | grep -v '\.apsolut-agents' || true)" ]; then
           echo "GREEN RED: the worktree still holds work that could not be committed (or git status failed)" >> "$OUT"
         else
           ( cd "$WT" && exec timeout -k 30 $(( CHECK_MIN * 60 )) sh -c "$GREEN" ) >> "$OUT" 2>&1 < /dev/null &
           grc=0; wait_child $! || grc=$?
           if [ -f "$CLAIM/stopped" ]; then
             RELEASED=yes
             echo "$ID round $ROUND: stopped by foreman — see 'delegate.sh stop' output"
             exit 0
           fi
           if [ "$grc" -eq 0 ]; then VERDICT=green
           elif [ "$grc" -eq 124 ] || [ "$grc" -eq 137 ]; then
             VERDICT="green_cmd timed out"
             echo "GREEN TIMEOUT: green_cmd did not finish within ${CHECK_MIN}m (check_timeout_minutes)" >> "$OUT"
           fi
         fi ;;
    esac
  fi
  NCOMMITS=$(git -C "$WT" rev-list --count "$PRE..HEAD" 2>/dev/null || echo 0)
  # the checks pass on a branch nobody touched, so "green" would be said of nothing
  case "$VERDICT" in green|unverified) [ "$NCOMMITS" -gt 0 ] || VERDICT=empty ;; esac
  DIFFSTAT=$(git -C "$WT" diff --stat "$PRE..HEAD" 2>/dev/null | command tail -1 || true)

  case "$VERDICT" in
    green)      fm_set "$CARD" status review ;;
    unverified) fm_set "$CARD" status review ;;
    # a research card has no commit to make: its answer is the output, and you judge it
    empty)      if [ "$(fm_get "$CARD" spike)" = true ]; then fm_set "$CARD" status review; else fm_set "$CARD" status waiting; fi ;;
    *)          fm_set "$CARD" status waiting ;;
  esac
  fm_set "$CARD" updated "$DATE"

  printf -- '- RESULT: %s round %s → %s (rc=%s, %s commit(s), %s). Spend today $%s.\n' \
    "$ID" "$ROUND" "$VERDICT" "$RC" "$NCOMMITS" "${DIFFSTAT:-no diff}" "$(spent)" >> "$LOG"
  tick "result $ID round $ROUND: $VERDICT (rc=$RC)"

  rm -rf "$CLAIM" 2>/dev/null || true; RELEASED=yes

  echo
  echo "$ID round $ROUND: $VERDICT (rc=$RC, $NCOMMITS commit(s), ${DIFFSTAT:-no diff})"
  echo "  output:  runs/$(basename "$OUT")"
  echo "  branch:  $BR  (unmerged — nothing was pushed)"
  # rules read at the start of a long session fade, so say them where they apply
  case "$VERDICT" in green|unverified)
    echo "  before you land it: read the whole diff yourself. Green means the checks passed, not"
    echo "           that it does what the card asks. Then log what you accepted and what you did not." ;;
  esac
  case "$VERDICT" in
    green)      echo "  next:    sh .apsolut-agents/scripts/worktree.sh review $ID"
                echo "           then, if you accept it: sh .apsolut-agents/scripts/worktree.sh done $ID --merge" ;;
    empty)      echo "  next:    the helper finished without changing anything. If the card asked only for an"
                echo "           answer, it is in the output. If not, the work was not done: re-run with --note." ;;
    unverified) echo "  next:    green_cmd is unset in HEARTBEAT.md — verify by hand before merging" ;;
    "green_cmd timed out")
                echo "  next:    green_cmd did not finish within ${CHECK_MIN}m (check_timeout_minutes)."
                echo "           Check the output for a hung test or watcher before re-running." ;;
    *)          echo "  next:    read the output, then either re-run with a correction:"
                echo "             sh .apsolut-agents/scripts/delegate.sh run $AGENT $ID --note \"...\""
                echo "           or take it yourself (rounds used: $ROUND/$MAXROUNDS)" ;;
  esac
  ;;

*) usage ;;
esac

exit 0
