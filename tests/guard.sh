#!/bin/sh
# SPDX-License-Identifier: MIT — (c) 2026 Aleksandar Perisic (apsolut) — https://github.com/apsolut/apsolut-agents
# tests/guard.sh — a suite that is stopped takes everything it started with it.
# Every suite sources this first. The outermost one runs itself again as a child that
# carries a mark in its environment, and stays behind to watch. All marked processes are
# killed when: the suite is interrupted, a shell above it dies (a hard kill sends no
# signal, and the suites used to run on for hours), or the time limit is reached.
#   SUITE_MINUTES=240   the time limit; a suite may set its own default in GUARD_MINUTES
#   SUITE_DETACH=1      keep going when the shell that started it exits (nohup)
# A suite that was stopped never exits 0: 124 for the limit or a dead launcher.
# Its fixtures stay in the temp folder.

# edit files in place. Not `sed -i`: GNU and macOS want different arguments for it.
sedi() { se=$1; shift; for sf in "$@"; do sed "$se" "$sf" > "$sf.new" && cat "$sf.new" > "$sf" && rm "$sf.new" || return 1; done; }
crlf() { awk '{ printf "%s\r\n", $0 }' "$1" > "$1.new" && cat "$1.new" > "$1" && rm "$1.new"; }

# the marked processes and their children; a native Windows child may not show the mark
gd_list() { # $1 mark, $2 pid of the suite
  { grep -laF "SUITE_GUARD=$1" /proc/[0-9]*/environ 2>/dev/null | sed 's#^/proc/##; s#/environ$##'
    echo "$2"; echo --; ps -ef; } | awk '
    $1 == "--" { all=1; next }
    !all { if ($1 != "") hit[$1]=1; next }
    $2 ~ /^[0-9]+$/ { up[$2]=$3 }
    END { do { more=0; for (p in up) if (!(p in hit) && (up[p] in hit)) { hit[p]=1; more=1 } } while (more)
          for (p in hit) if (p in up) print p }'
}
gd_sweep() { # $1 mark, $2 pid of the suite; repeats, because a process can fork meanwhile
  gd_i=0
  while [ "$gd_i" -lt 15 ]; do
    gd_p=$(gd_list "$1" "$2")
    [ -n "$gd_p" ] || return 0
    # shellcheck disable=SC2086
    kill -KILL $gd_p 2>/dev/null || true
    gd_i=$((gd_i+1)); sleep 1
  done
  echo "guard: still running after 15 tries:" $gd_p >&2; return 1
}
gd_above() { # the shells above this one that we may signal, so that we can see them die
  ps -ef | awk -v p="$$" '$2 ~ /^[0-9]+$/ { up[$2]=$3 } END { while ((p in up) && up[p] > 1 && n++ < 50) { p=up[p]; print p } }' |
    while read -r gd_a; do if kill -0 "$gd_a" 2>/dev/null; then echo "$gd_a"; fi; done
}
gd_watch() { # $1 mark, $2 pid of the suite, $3 minutes, $4 pids to watch
  gd_end=$(( $(date +%s) + $3 * 60 )); gd_why=""
  while [ -z "$gd_why" ]; do
    sleep 3 >/dev/null 2>&1
    for gd_a in $4; do kill -0 "$gd_a" 2>/dev/null || gd_why="a shell that started it is gone"; done
    [ "$(date +%s)" -lt "$gd_end" ] || gd_why="over the limit of $3 minutes (SUITE_MINUTES)"
  done
  : > "$gd_flag"
  echo "guard: STOPPED, NOT GREEN: $gd_why" 2>/dev/null || true
  gd_sweep "$1" "$2" || true
  # the one who waits removes the flag; if that shell is dead, nobody else will
  kill -0 "$$" 2>/dev/null || rm -f "$gd_flag"
}

if [ -z "${SUITE_GUARD:-}" ]; then
  gd_min=${SUITE_MINUTES:-${GUARD_MINUTES:-180}}
  case "$gd_min" in ''|*[!0-9]*|0*) echo "error: SUITE_MINUTES must be a number above zero, not '$gd_min'" >&2; exit 2;; esac
  [ -r /proc/self/environ ] || echo "guard: no /proc here, so a detached child can outlive a stopped suite" >&2
  gd_mark="$$-$(date +%s)"; gd_flag=$(mktemp); rm -f "$gd_flag"
  gd_top="$$"; [ -n "${SUITE_DETACH:-}" ] || gd_top="$$ $(gd_above)"
  # the mark is set for the child only: this shell and its watcher must not find themselves
  SUITE_GUARD=$gd_mark sh "$0" "$@" <&0 &
  gd_suite=$!
  gd_watch "$gd_mark" "$gd_suite" "$gd_min" "$gd_top" &
  gd_watcher=$!
  gd_stop() { trap '' INT TERM HUP; echo "guard: STOPPED, NOT GREEN: interrupted" || true
    kill "$gd_watcher" 2>/dev/null || true; gd_sweep "$gd_mark" "$gd_suite" || true; exit "$1"; }
  trap 'gd_stop 130' INT; trap 'gd_stop 143' TERM; trap 'gd_stop 129' HUP
  gd_rc=0; wait "$gd_suite" || gd_rc=$?
  if [ -f "$gd_flag" ]; then wait "$gd_watcher" || true; rm -f "$gd_flag"; exit 124; fi
  kill "$gd_watcher" 2>/dev/null || true
  exit "$gd_rc"
fi
