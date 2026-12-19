#!/bin/sh
# SPDX-License-Identifier: MIT — (c) 2026 Aleksandar Perisic (apsolut) — https://github.com/apsolut/apsolut-agents
# tests/gate.sh — what "green" means for this repo, in one place. CI runs this file too.
#   sh tests/gate.sh          the fast checks (about a minute): run it before every commit
#   sh tests/gate.sh --full   those, then the four suites one after another (most of an hour on Windows)
# The last line says what did NOT run. GATE_STRICT=1 (CI) turns a check that could not
# run into a failure. Exit 0 green, 1 red.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd); cd "$ROOT"
FULL=no
case "${1:-}" in '') ;; --full) FULL=yes ;; *) echo "usage: sh tests/gate.sh [--full]" >&2; exit 2 ;; esac
TMP=$(mktemp -d); trap 'rm -rf "${TMP:?}"' EXIT
RED=""; SKIP=""; N=0

# A step is a function: 0 = green, 3 = could not run (it says why), anything else = red.
step() { # $1 what it checks, $2 function
  rc=0; ( set -eu; "$2" ) > "$TMP/out" 2>&1 || rc=$?
  N=$((N+1))
  case "$rc" in
    0) echo "  ok    $1" ;;
    3) echo "  skip  $1 — $(tail -1 "$TMP/out")"; SKIP="$SKIP; $1" ;;
    *) echo "  RED   $1 (exit $rc)"; RED="$RED; $1"
       # a failed check can sit far above the end of a long suite's output
       { grep -E '^ *FAIL' "$TMP/out" || true; echo "... the last lines:"; tail -40 "$TMP/out"; } | sed 's/^/        /' ;;
  esac
}
# The lines a pattern finds must be none. grep says 1 for "none" and 2 for "could not
# look", and only the first of those is green.
none() { # $1 sed -E expression that deletes the allowed lines, rest = grep arguments
  allow=$1; shift
  grc=0; hits=$(grep "$@") || grc=$?
  [ "$grc" -le 1 ] || { echo "grep could not run (exit $grc)"; return 1; }
  hits=$(printf '%s\n' "$hits" | sed -E "$allow" | sed '/^$/d')
  [ -z "$hits" ] || { printf '%s\n' "$hits"; return 1; }
}

s_syntax() { for f in install.sh template/scripts/*.sh tests/*.sh; do sh -n "$f"; done; }
s_shellcheck() {
  # -S error only: these scripts are hand-tuned POSIX sh; style-level findings are
  # reviewed by agents, not gated here
  if command -v shellcheck >/dev/null 2>&1; then shellcheck -s sh -S error install.sh template/scripts/*.sh tests/*.sh
  elif command -v uvx >/dev/null 2>&1; then uvx -q --from shellcheck-py shellcheck -s sh -S error install.sh template/scripts/*.sh tests/*.sh
  else echo "neither shellcheck nor uvx is installed"; return 3; fi
}
s_labels() {
  find template -name '*.md' > "$TMP/md"; [ -s "$TMP/md" ] || { echo "found no .md file under template/"; return 1; }
  bad=0; while read -r f; do grep -q "apsolut-agents: tier=" "$f" || { echo "no tier label: $f"; bad=1; }; done < "$TMP/md"
  return $bad
}
s_locks() { none '/^template\/(WORKTREES\.md|reference\/)/d' -rnE "locks/" template --include=*.md; }
# this repo's own names and dates do not belong in what others install; a dated field
# report that explains a rule may stay
s_leak() { none '/^template\/reference\//d; /(in the field,|field incident|field report|# incident) 2026-/d' -rniE "joyci|D:/sites|scratchpad|T-00[0-9]|2026-" template; }
s_install() {
  T="$TMP/repo"; git init -q "$T"
  sh install.sh "$T" --dry-run
  sh install.sh "$T" --wire
  # the invariant INSTALL.md documents: install == payload, byte for byte
  diff -r template "$T/.apsolut-agents" --exclude=VERSION
  sh install.sh "$T" --refresh
  sh install.sh "$T" --refresh --dry-run
  sh install.sh "$T" --refresh --wire   # marker present — must skip and still exit 0
  test "$(grep -c 'apsolut-agents:begin' "$T/CLAUDE.md")" = 1
  test "$(cat "$T/.apsolut-agents/VERSION")" = "$(cat VERSION)" || { echo "VERSION not stamped"; return 1; }
}
s_goal() { env -u ONLY sh tests/goal-loop.sh; }
s_long() { env -u ONLY sh tests/long-night.sh; }
s_lanes() { sh tests/stress-two-lanes.sh 4; }
s_planted() { env -u VERIFIER_CMD sh tests/planted-faults.sh; }

echo "gate — $ROOT"
step "every script parses" s_syntax
step "shellcheck finds no error" s_shellcheck
step "every template .md has a tier label" s_labels
step "no stale locks/ reference in template/" s_locks
step "nothing of this repo leaks into template/" s_leak
step "install, refresh and wire" s_install
NOT=""
if [ "$FULL" = yes ]; then
  step "goal loop" s_goal
  step "long night" s_long
  step "two lanes, four rounds" s_lanes
  step "planted faults, script guards only" s_planted
else NOT="; the four suites (--full)"; fi
[ -z "$SKIP" ] || NOT="$SKIP$NOT"
[ -z "$SKIP" ] || [ "${GATE_STRICT:-0}" != 1 ] || RED="$RED; could not run in strict mode:${SKIP#;}"
if [ -n "$RED" ]; then echo "gate: RED —${RED#;}${NOT:+ — NOT RUN:${NOT#;}}"; exit 1; fi
echo "gate: green, $N checks${NOT:+ — NOT RUN:${NOT#;}}"
