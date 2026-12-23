#!/bin/sh
# apsolut-agents: tier=2 kind=doc
# SPDX-License-Identifier: MIT — (c) 2026 Aleksandar Perisic (apsolut) — https://github.com/apsolut/apsolut-agents
# nightshift.sh <agent> [--once|--drain] [--for <duration>] [--mode default|own|free] [--no-questions]
# — start a night (or a time-boxed run) and watch it, in colour.
#
# A thin front for runner.sh: the same arguments, the same exit code. While the
# runner works it shows this lane's TICK lines from agent-log.md as they are written,
# and at the end it prints how the night ended and what waits on you. Use runner.sh
# directly when nothing should watch (cron, a service).
#
# One thing is decided here, and only with a person at the keyboard (v0.15): when a
# goal is set and no --mode was given, it asks how much the night may decide, and in
# modes own and free it asks up to three questions the planner would otherwise guess
# at. Without a terminal nothing is asked: --mode, or night_mode in GOAL.md, or default.
#
# Colour: on for a terminal, off when the output is piped or NO_COLOR is set, forced
# with CLICOLOR_FORCE=1. Green = landed, yellow = waiting or retrying, red = blocked.
set -eu

WS=$(cd "$(dirname "$0")/.." && pwd)
LOG="$WS/agent-log.md"
USAGE="usage: nightshift.sh <agent> [--once|--drain] [--for <duration>] [--mode default|own|free] [--no-questions]"
AGENT=${1:?$USAGE}
for_min() { printf '%s\n' "$1" | awk '/^[0-9]+m?$/{m=$0+0} /^[0-9]+h$/{m=$0*60} /^[0-9]+h[0-9]+m$/{split($0,p,"h");m=p[1]*60+p[2]} END{if(m<1||m>1080)exit 1;print int(m)}'; }

if [ -n "${NO_COLOR:-}" ]; then COLOR=no
elif [ "${CLICOLOR_FORCE:-0}" = 1 ] || [ -t 1 ]; then COLOR=yes
else COLOR=no; fi
E=$(printf '\033')
if [ "$COLOR" = yes ]; then
  RED="${E}[31m"; GRN="${E}[32m"; YEL="${E}[33m"; MAG="${E}[1;35m"; DIM="${E}[2m"; BLD="${E}[1m"; OFF="${E}[0m"
else RED=""; GRN=""; YEL=""; MAG=""; DIM=""; BLD=""; OFF=""; fi

# one TICK line in, one coloured line out: "HH:MM  what happened"
paint() {
  awk -v a="$AGENT" -v red="$RED" -v grn="$GRN" -v yel="$YEL" -v dim="$DIM" -v off="$OFF" '
    { line = $0; sub("^TICK: " a " [0-9][0-9]-[0-9][0-9] ", "", line)
      t = substr(line, 1, 5); msg = substr(line, 7); c = ""
      if (msg ~ /^(blocked|red )|BLOCKED|FAILED|BREAKER|BUDGET CAP|andon|Andon|tamper|DIED/) c = red
      else if (msg ~ /PARKED|backoff|will retry|waiting on a human|waiting on quota|is down |quota: |unverified|SKIP|rolled the night branch back|interrupted attempt/) c = yel
      else if (msg ~ /^(green|integrated|resumed|night end)|goal met|verified|merged/) c = grn
      printf "%s%s%s  %s%s%s\n", dim, t, off, c, msg, (c == "" ? "" : off); fflush() }'
}

# --- how should tonight run? ---------------------------------------------------------
GOALF="$WS/GOAL.md"; HB="$WS/HEARTBEAT.md"; TAB=$(printf '\t')
gk() { if [ -f "$GOALF" ]; then sed -n "s/^$1:[[:space:]]*//p" "$GOALF" | head -1 | tr -d '\r'; fi; }
HAS_MODE=no; NOQ=no; ONCE=no; FOR_ARG=""; FOR_MIN=""
wfor=no
for a in "$@"; do
  if [ "$wfor" = yes ]; then
    FOR_ARG=$a; wfor=no
    [ -n "$FOR_ARG" ] || { echo "error: --for needs a duration (for example 90m, 2h, 1h30m)" >&2; exit 1; }
    continue
  fi
  case "$a" in
    --mode|--mode=*) HAS_MODE=yes;;
    --no-questions) NOQ=yes;;
    --once) ONCE=yes;;
    --for) wfor=yes;;
    --for=*) FOR_ARG=${a#--for=}; [ -n "$FOR_ARG" ] || { echo "error: --for needs a duration (for example 90m, 2h, 1h30m)" >&2; exit 1; };;
  esac
done
[ "$wfor" = no ] || { echo "error: --for needs a duration (for example 90m, 2h, 1h30m)" >&2; exit 1; }
if [ -n "$FOR_ARG" ]; then
  FOR_MIN=$(for_min "$FOR_ARG") || {
    echo "error: --for '$FOR_ARG' — give 1m to 18h in whole minutes or hours (for example 90m, 2h, 1h30m)" >&2
    exit 1
  }
fi
# runner.sh does not know --no-questions: take it out of the arguments it gets
if [ "$NOQ" = yes ]; then
  for a in "$@"; do shift; [ "$a" = "--no-questions" ] || set -- "$@" "$a"; done
fi
MODE=""
if { [ -t 0 ] || [ "${NIGHTSHIFT_ASK:-}" = 1 ]; } && [ -n "$(gk done_cmd)" ] && [ "$HAS_MODE" = no ] && [ "$ONCE" = no ]; then
  ST=$(sed -n 's/^stop_time:[[:space:]]*//p' "$HB" 2>/dev/null | head -1 | tr -d '\r'); ST=${ST:-07:00}
  if [ -n "$FOR_ARG" ]; then UNTIL_TXT="for $FOR_ARG (${FOR_MIN}m)"; RUN_TXT="run for $FOR_ARG"
  else UNTIL_TXT="$ST"; RUN_TXT="run until $ST"; fi
  case "$(gk night_mode)" in own) DN=2;; free) DN=3;; *) DN=1;; esac
  printf '\n%sGoal%s     %s\n' "$BLD" "$OFF" "$(gk goal)"
  printf '%sFinish%s   %s\n' "$BLD" "$OFF" "$(gk done_cmd)"
  printf '%sUntil%s    %s\n\n' "$BLD" "$OFF" "$UNTIL_TXT"
  echo "How should tonight run?"
  echo "  1) Default      stop when the finish check passes; questions wait for you"
  echo "  2) On its own   $RUN_TXT; clear its own stalls; questions wait for you"
  echo "  3) Free run     $RUN_TXT; answer its own questions, and tell you in the morning"
  printf '> [%s] ' "$DN"
  IFS= read -r ans || ans=""
  case "${ans:-$DN}" in
    1|d*|D*) MODE=default ;;
    2|o*|O*) MODE=own ;;
    3|f*|F*) MODE=free ;;
    *) case "$DN" in 2) MODE=own;; 3) MODE=free;; *) MODE=default;; esac ;;
  esac
  set -- "$@" --mode "$MODE"
  # what the planner would otherwise guess at, asked while someone can still answer
  if [ "$MODE" != default ] && [ "$NOQ" = no ]; then
    echo
    echo "Reading the goal for things I would otherwise guess (one short call) ..."
    QF=$(mktemp)
    sh "$WS/scripts/runner.sh" "$AGENT" --questions --mode "$MODE" > "$QF" 2>/dev/null || true
    if [ -s "$QF" ]; then
      ND=$(awk 'NR==1{print $1}' "$WS/runs/.night-current" 2>/dev/null || true); ND=${ND:-$(date +%Y-%m-%d)}
      AF="$WS/runs/answers-$ND.md"
      echo "Before you go (Enter = my pick):"
      qi=0
      while IFS="$TAB" read -r q pick <&3; do
        [ -n "$q" ] || continue
        qi=$((qi+1))
        printf '  %s) %s\n     [%s] > ' "$qi" "$q" "$pick"
        IFS= read -r a || a=""
        if [ -n "$a" ]; then printf -- '- Q: %s\n  A: %s\n' "$q" "$a" >> "$AF"
        else printf -- '- Q: %s\n  A: %s (nobody answered: this is the planner'"'"'s own pick)\n' "$q" "$pick" >> "$AF"; fi
      done 3< "$QF"
    else
      echo "Nothing to ask."
    fi
    rm -f "$QF"
  fi
  echo
fi
# the mode this night runs in, for the title line: asked, passed, or the standing one
PREV=""
for a in "$@"; do
  case "$a" in --mode=*) MODE=${a#--mode=};; esac
  [ "$PREV" = "--mode" ] && MODE=$a
  PREV=$a
done
[ -n "$MODE" ] || MODE=$(gk night_mode)

if [ -n "$FOR_ARG" ]; then END_TXT="for $FOR_ARG"; else END_TXT="until stop_time"; fi
printf '%s  NIGHT SHIFT  %s lane %s%s%s  %s\n' "$MAG" "$OFF" "$BLD" "$AGENT" "$OFF" "${MODE:+mode $MODE, }$END_TXT"

# follow the log by polling: portable, and it stops when we say so
STOPF=$(mktemp); rm -f "$STOPF"
seen=$(wc -l < "$LOG" 2>/dev/null || echo 0)
(
  while :; do
    total=$(wc -l < "$LOG" 2>/dev/null || echo 0)
    if [ "$total" -gt "$seen" ]; then
      sed -n "$(( seen + 1 )),${total}p" "$LOG" | grep "^TICK: $AGENT " | paint || true
      seen=$total
    fi
    [ -f "$STOPF" ] && break
    sleep 1
  done
) &
FOLLOW=$!
trap 'touch "$STOPF"; wait "$FOLLOW" 2>/dev/null || true; rm -f "$STOPF"' EXIT INT TERM

rc=0
sh "$WS/scripts/runner.sh" "$@" || rc=$?
touch "$STOPF"; wait "$FOLLOW" 2>/dev/null || true

# a runner that wrote no "night end" line wrote no report either: the newest report
# on disk is an older night's, so do not show it as this one
if ! sed -n "$(( seen + 1 )),\$p" "$LOG" 2>/dev/null | grep -q "^TICK: $AGENT .* night end: "; then
  echo
  printf '%sThe runner stopped without a report (exit %s).%s agent-log.md and runs/trail-*.tsv hold the night so far.\n' "$RED" "$rc" "$OFF"
  exit "$rc"
fi

# the runner names its report in its last line; the newest on disk is the fallback
rname=$(sed -n "$(( seen + 1 )),\$p" "$LOG" 2>/dev/null | sed -n "s/^TICK: $AGENT .* night end: .*(report: \(reports\/[^)]*\))\$/\1/p" | tail -1)
REPORT=""
if [ -n "$rname" ] && [ -f "$WS/$rname" ]; then REPORT="$WS/$rname"; fi
# before v0.19 the reports were in runs/
[ -n "$REPORT" ] || REPORT=$(ls -t "$WS"/reports/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].md "$WS"/runs/night-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].md 2>/dev/null | head -1 || true)
if [ -n "$REPORT" ]; then
  case "$rc" in 0) c=$GRN ;; 7|6) c=$YEL ;; *) c=$RED ;; esac
  echo
  # with several lanes the report has one "Ended:" line each: show this lane's
  ended=$(sed -n 's/^Ended: //p' "$REPORT" | grep " — lane: $AGENT\$" | head -1 || true)
  [ -n "$ended" ] || ended=$(sed -n 's/^Ended: //p' "$REPORT" | head -1)
  printf '%s%s%s\n' "$c" "$ended" "$OFF"
  wait_on=$(awk '/^## Waiting on you/{f=1;next} /^## |^Decision trail:/{f=0} f&&NF' "$REPORT")
  if [ -n "$wait_on" ] && [ "$wait_on" != "(nothing)" ]; then
    printf '%sWaiting on you:%s\n%s\n' "$BLD" "$OFF" "$wait_on"
  else
    printf '%sNothing is waiting on you.%s\n' "$DIM" "$OFF"
  fi
  printf '%sreport: %s%s\n' "$DIM" "${REPORT#"$WS"/}" "$OFF"
fi
exit "$rc"
