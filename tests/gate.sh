#!/bin/sh
# SPDX-License-Identifier: MIT — (c) 2026 Aleksandar Perisic (apsolut) — https://github.com/apsolut/apsolut-agents
# tests/gate.sh — what "green" means for this repo, in one place. CI runs this file too.
#   sh tests/gate.sh          the fast checks (about a minute): run it before every commit
#   sh tests/gate.sh --full   those, then the six suites one after another (most of an hour on Windows)
# The last line says what did NOT run. GATE_STRICT=1 (CI) turns a check that could not
# run into a failure. Exit 0 green, 1 red.
set -eu
GUARD_MINUTES=360
. "$(dirname "$0")/guard.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd); cd "$ROOT"
# With core.fsmonitor on in the user's own git config, every fixture repo and worktree
# starts a watcher that never exits. Hundreds had piled up and slowed every process start.
GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.fsmonitor GIT_CONFIG_VALUE_0=false
export GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0
FULL=no
case "${1:-}" in '') ;; --full) FULL=yes ;; *) echo "usage: sh tests/gate.sh [--full]" >&2; exit 2 ;; esac
TMP=$(mktemp -d); trap 'rm -rf "${TMP:?}"' EXIT
RED=""; SKIP=""; N=0

# A step is a function: 0 = green, 3 = could not run (it says why), anything else = red.
step() { # $1 what it checks, $2 function
  # not "( ... ) || rc=$?": in a || list the shell ignores set -e, and a step would be judged
  # by its last command only
  set +e; ( set -eu; "$2" ) > "$TMP/out" 2>&1; rc=$?; set -e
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
s_shared() {
  ref=""
  for f in runner.sh delegate.sh worktree.sh doctor.sh status.sh; do
    def=$(grep -A1 '^fm_get() {' "template/scripts/$f" || true)
    [ -n "$def" ] || { echo "no fm_get() in template/scripts/$f"; return 1; }
    if [ -z "$ref" ]; then ref=$def
    elif [ "$def" != "$ref" ]; then echo "fm_get() drifted in template/scripts/$f"; return 1; fi
  done
  eval "$ref"
  printf '%b' '---\r\nid: T-01  # trailing\r\ncheck: grep -q "# Title" README.md\r\nserves: "## Final product means"\r\nsource: https://example.invalid/1#issuecomment-2\r\nshell: echo $# ${#x} # comment\r\nempty: # only comment\r\nquoted: "a#b" # end\r\n---\r\nid: body-ignored\r\n' > "$TMP/card.md"
  [ "$(fm_get "$TMP/card.md" id)" = "T-01" ] || { echo "id parse failed"; return 1; }
  [ "$(fm_get "$TMP/card.md" check)" = 'grep -q "# Title" README.md' ] || { echo "quoted # failed: $(fm_get "$TMP/card.md" check)"; return 1; }
  [ "$(fm_get "$TMP/card.md" serves)" = '"## Final product means"' ] || { echo "serves ## failed"; return 1; }
  [ "$(fm_get "$TMP/card.md" source)" = "https://example.invalid/1#issuecomment-2" ] || { echo "url #fragment failed"; return 1; }
  [ "$(fm_get "$TMP/card.md" shell)" = 'echo $# ${#x}' ] || { echo "shell \$# failed: $(fm_get "$TMP/card.md" shell)"; return 1; }
  [ -z "$(fm_get "$TMP/card.md" empty)" ] || { echo "comment-only value not empty"; return 1; }
  [ "$(fm_get "$TMP/card.md" quoted)" = '"a#b"' ] || { echo "quoted no-space # failed"; return 1; }
  nc_r=$(sed -n '/^no_credit() {/,/^}/p' template/scripts/runner.sh | sed 's/^[[:space:]]*//')
  nc_d=$(sed -n '/^  no_credit() {/,/^  }/p' template/scripts/delegate.sh | sed 's/^[[:space:]]*//')
  [ -n "$nc_r" ] && [ "$nc_r" = "$nc_d" ] || { echo "no_credit() drifted between runner.sh and delegate.sh"; return 1; }
  th_r=$(grep -oE "'rate\.\?limit[^']+'" template/scripts/runner.sh || true)
  th_d=$(grep -oE "'rate\.\?limit[^']+'" template/scripts/delegate.sh || true)
  [ -n "$th_r" ] && [ "$th_r" = "$th_d" ] || { echo "throttle pattern drifted between runner.sh and delegate.sh"; return 1; }
  fm_r=$(grep '^for_min() {' template/scripts/runner.sh || true)
  fm_n=$(grep '^for_min() {' template/scripts/nightshift.sh || true)
  [ -n "$fm_r" ] && [ "$fm_r" = "$fm_n" ] || { echo "for_min() missing or drifted between runner.sh and nightshift.sh"; return 1; }
  eval "$fm_r"
  [ "$(for_min 1)" = 1 ] && [ "$(for_min 90m)" = 90 ] && [ "$(for_min 08m)" = 8 ] && [ "$(for_min 2h)" = 120 ] && [ "$(for_min 1h30m)" = 90 ] && [ "$(for_min 18h)" = 1080 ] || { echo "for_min valid cases failed"; return 1; }
  for bad in '' 0 0m 0h 1h0m 1081 1081m 19h 1.5h -5m abc; do
    if [ "$bad" = 1h0m ]; then [ "$(for_min 1h0m)" = 60 ] || { echo "1h0m failed"; return 1; }; continue; fi
    ! for_min "$bad" >/dev/null 2>&1 || { echo "for_min accepted invalid '$bad'"; return 1; }
  done
}
s_inventory() {
  # INSTALL.md §5 must list find template -type f one to one, with matching kind= labels.
  tr -d '\r' < template/INSTALL.md | awk '
    /^## 5\./ { on=1; next }
    /^## 6\./ { on=0 }
    on && /^\| `[^`]+` \|/ {
      line=$0; sub(/^\| `/, "", line)
      p=line; sub(/` \|.*/, "", p)
      rest=line; sub(/^[^`]+` \|[[:space:]]*/, "", rest)
      k=rest; sub(/[[:space:]]*\|.*/, "", k)
      print p "\t" k
    }
  ' > "$TMP/tbl_raw"
  [ -s "$TMP/tbl_raw" ] || { echo "could not parse INSTALL.md §5 table"; return 1; }
  cut -f1 "$TMP/tbl_raw" | LC_ALL=C sort > "$TMP/tbl_paths"
  LC_ALL=C sort -u "$TMP/tbl_paths" > "$TMP/tbl_uniq"
  diff -u "$TMP/tbl_uniq" "$TMP/tbl_paths" || { echo "duplicate path in INSTALL.md §5"; return 1; }
  LC_ALL=C sort "$TMP/tbl_raw" > "$TMP/tbl"
  ( cd template && find . -type f | sed 's|^\./||' | LC_ALL=C sort ) > "$TMP/disk_paths"
  [ -s "$TMP/disk_paths" ] || { echo "found no files under template/"; return 1; }
  : > "$TMP/disk_raw"
  bad=0
  while IFS= read -r p; do
    # existing installed copies of upgrade.sh parse `apsolut-agents: tier=<...> kind=<...>`
    k=$(head -5 "template/$p" | tr -d '\r' | sed -n 's/.*apsolut-agents: tier=[0-9ref]* kind=\([a-z]*\).*/\1/p' | head -1)
    if [ -z "$k" ]; then
      case "$p" in
        LICENSE|archive/.gitkeep) k="—" ;;
        *) echo "missing or malformed tier=/kind= label in first 5 lines: template/$p"; bad=1; k="MISSING" ;;
      esac
    fi
    printf '%s\t%s\n' "$p" "$k" >> "$TMP/disk_raw"
  done < "$TMP/disk_paths"
  [ "$bad" -eq 0 ] || return 1
  LC_ALL=C sort "$TMP/disk_raw" > "$TMP/disk"
  diff -u "$TMP/disk" "$TMP/tbl" || { echo "INSTALL.md §5 does not match template/ (path or kind)"; return 1; }
  # every literal scripts/<name>.sh or prompts/<name>.md named in template/ must exist (case-exact)
  while IFS= read -r tf; do
    refs=$(tr -d '\r' < "template/$tf" | grep -oE '(scripts/[A-Za-z0-9._-]+\.sh|prompts/[A-Za-z0-9._-]+\.md)' || true)
    for r in $refs; do
      grep -Fxq -- "$r" "$TMP/disk_paths" || { echo "template/$tf references missing template/$r"; bad=1; }
    done
  done < "$TMP/disk_paths"
  return $bad
}
s_keepout() {
  kf=${KEEPOUT_FILE:-.apsolut/keep-out.txt}
  [ -r "$kf" ] || { echo "cannot read $kf"; return 1; }
  tr -d '\r' < "$kf" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//; /^#/d; /^$/d' > "$TMP/ko"
  [ -s "$TMP/ko" ] || return 0
  krc=0; git grep --untracked -I -niwF -f "$TMP/ko" -- . > "$TMP/ko_hits" 2>&1 || krc=$?
  [ "$krc" -ne 1 ] || return 0
  if [ "$krc" -eq 0 ]; then
    echo "keep-out phrase matched (content suppressed):"
    sed 's/^\([^:]*:[0-9][0-9]*\):.*/  \1/' "$TMP/ko_hits" | LC_ALL=C sort -u
    return 1
  fi
  echo "git grep failed (exit $krc)"; return 1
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
  # a refresh keeps the user's files (kind=instance) as they are, and renews ours
  cp -r "$T/.apsolut-agents" "$TMP/was"
  for f in $(grep -rl 'kind=instance' template | sed 's|^template/||'); do
    case "$(head -5 "template/$f")" in *kind=instance*) echo mine >> "$TMP/was/$f"; echo mine >> "$T/.apsolut-agents/$f" ;; esac
  done
  echo old >> "$T/.apsolut-agents/PLAYBOOK.md"
  sh install.sh "$T" --refresh
  diff -r "$TMP/was" "$T/.apsolut-agents"
  sh install.sh "$T" --refresh --dry-run
  sh install.sh "$T" --refresh --wire   # marker present — must skip and still exit 0
  test "$(grep -c 'apsolut-agents:begin' "$T/AGENTS.md")" = 1
  test "$(cat "$T/.apsolut-agents/VERSION")" = "$(cat VERSION)" || { echo "VERSION not stamped"; return 1; }
}
# What every agent reads at the start of every session. A new rule here has to replace an
# old one: instructions that pile up are followed less well. Raise a number only on purpose.
s_startup() {
  sed -n '/^```markdown$/,/^```$/p' template/CLAUDE-SNIPPET.md | sed '1d;$d' > "$TMP/block"
  size() { [ "$(wc -w < "$2")" -le "$3" ] || { echo "$1 has $(wc -w < "$2") words, the limit is $3: move or delete something"; return 1; }; }
  size "the block" "$TMP/block" 230 || return 1
  size template/README.md template/README.md 420 || return 1
  cat "$TMP/block" template/README.md template/PROJECT.md template/state/PROJECT_STATE.md > "$TMP/all"
  size "the start-up reading (block, README, PROJECT, PROJECT_STATE)" "$TMP/all" 1000
}
# --wire in projects that already have their own instruction files (most do)
s_wire() {
  B='apsolut-agents:begin'; n=0
  fresh() { n=$((n+1)); P="$TMP/wire$n"; git init -q "$P"; }
  wire() { sh install.sh "$P" "$@" --wire > "$TMP/w" 2>&1 || { cat "$TMP/w"; return 1; }; }
  must() { eval "$2" || { echo "FAIL $1"; cat "$TMP/w"; exit 1; }; }
  # the user's own text is still there, byte for byte, at the start of the file
  intact() { head -c "$(wc -c < "$1" | tr -d ' ')" "$2" | cmp -s - "$1"; }
  hits() { grep -c "$B" "$1" || true; }

  fresh; wire
  must "no file yet: AGENTS.md has the block, CLAUDE.md imports it" '[ "$(hits "$P/AGENTS.md")" = 1 ] && [ "$(cat "$P/CLAUDE.md")" = "@AGENTS.md" ]'

  fresh; printf '# mine\nno line end' > "$P/CLAUDE.md"; cp "$P/CLAUDE.md" "$TMP/u"
  wire --dry-run
  must "a dry run writes nothing" 'cmp -s "$TMP/u" "$P/CLAUDE.md" && [ ! -e "$P/AGENTS.md" ]'
  wire
  must "only CLAUDE.md: kept and appended, AGENTS.md added" 'intact "$TMP/u" "$P/CLAUDE.md" && [ "$(hits "$P/CLAUDE.md")" = 1 ] && [ "$(hits "$P/AGENTS.md")" = 1 ] && grep -qx "no line end" "$P/CLAUDE.md"'
  cp "$P/CLAUDE.md" "$TMP/c"; cp "$P/AGENTS.md" "$TMP/a"; wire --refresh
  must "a second run changes nothing" 'cmp -s "$TMP/c" "$P/CLAUDE.md" && cmp -s "$TMP/a" "$P/AGENTS.md"'
  sed -i 's/^- Do not push .*/- my own edit/' "$P/AGENTS.md"; grep -qx -e '- my own edit' "$P/AGENTS.md" || { echo "the block has no push rule to edit"; return 1; }; cp "$P/AGENTS.md" "$TMP/a"; wire --refresh
  must "an edited block is left alone, and named" 'cmp -s "$TMP/a" "$P/AGENTS.md" && grep -q "AGENTS.md has an older or edited block" "$TMP/w"'

  fresh; printf '# mine\n' > "$P/AGENTS.md"; cp "$P/AGENTS.md" "$TMP/u"; wire
  must "only AGENTS.md: no CLAUDE.md that would hide it from Claude Code" 'intact "$TMP/u" "$P/AGENTS.md" && [ "$(hits "$P/AGENTS.md")" = 1 ] && [ ! -e "$P/CLAUDE.md" ] && ! grep -q WARN "$TMP/w"'
  fresh; echo mine > "$P/AGENTS.md"; echo mine > "$P/CLAUDE.local.md"; wire
  must "a CLAUDE.local.md hides AGENTS.md from Claude Code: say so, touch nothing" 'grep -q "WARN.*CLAUDE.local.md" "$TMP/w" && [ "$(cat "$P/CLAUDE.local.md")" = mine ] && [ ! -e "$P/CLAUDE.md" ]'

  fresh; printf '# mine\r\n@AGENTS.md\r\n' > "$P/CLAUDE.md"; printf '# shared\r\ntext\r\n' > "$P/AGENTS.md"; cp "$P/CLAUDE.md" "$TMP/c"; cp "$P/AGENTS.md" "$TMP/u"; wire
  must "CLAUDE.md imports AGENTS.md: the block is written once" 'cmp -s "$TMP/c" "$P/CLAUDE.md" && intact "$TMP/u" "$P/AGENTS.md" && [ "$(hits "$P/AGENTS.md")" = 1 ]'
  must "a file with Windows line ends keeps them throughout" '[ "$(tr -cd "\r" < "$P/AGENTS.md" | wc -c)" -eq "$(wc -l < "$P/AGENTS.md")" ]'
  cp "$P/AGENTS.md" "$TMP/a"; wire --refresh
  must "and a second run knows its own block there" 'cmp -s "$TMP/a" "$P/AGENTS.md" && grep -q "already there" "$TMP/w"'

  fresh; printf 'See @AGENTS.md for the rules.\n' > "$P/CLAUDE.md"; cp "$P/CLAUDE.md" "$TMP/c"; wire
  must "an import inside a sentence counts too" 'cmp -s "$TMP/c" "$P/CLAUDE.md" && [ "$(hits "$P/AGENTS.md")" = 1 ]'

  fresh; mkdir "$P/.claude"; printf '# mine\n' > "$P/.claude/CLAUDE.md"; cp "$P/.claude/CLAUDE.md" "$TMP/u"; wire
  must ".claude/CLAUDE.md is used, with no second one in the root" 'intact "$TMP/u" "$P/.claude/CLAUDE.md" && [ "$(hits "$P/.claude/CLAUDE.md")" = 1 ] && [ ! -e "$P/CLAUDE.md" ] && [ "$(hits "$P/AGENTS.md")" = 1 ]'

  fresh; mkdir "$P/.claude"; printf '@../AGENTS.md\n' > "$P/.claude/CLAUDE.md"; wire
  must "an import from .claude/ goes one folder up" '[ "$(cat "$P/.claude/CLAUDE.md")" = "@../AGENTS.md" ] && [ "$(hits "$P/AGENTS.md")" = 1 ]'
  fresh; mkdir "$P/.claude"; printf '@AGENTS.md\n' > "$P/.claude/CLAUDE.md"; wire
  must "and one that points at another file does not count" '[ "$(hits "$P/.claude/CLAUDE.md")" = 1 ] && [ "$(hits "$P/AGENTS.md")" = 1 ]'
}
# a stopped suite leaves nothing running (tests/guard.sh): once with a signal, once with the
# shell above it killed, which sends none. The stand-in suite has a child in its own group
# and one whose parent is gone.
s_guard() {
  [ -r /proc/self/environ ] || { echo "no /proc on this system"; return 3; }
  cp tests/guard.sh "$TMP/"
  printf '%s\n' 'set -eu' '. "$(dirname "$0")/guard.sh"' '( sh -c "while :; do echo x >> $1.a; sleep 1; done" & )' \
    'timeout 90 sh -c "while :; do echo x >> $1.b; sleep 1; done"' > "$TMP/hang.sh"
  printf '%s\n' '( sh "$1/hang.sh" "$1/$2"; echo "$?" > "$1/$2.rc" ) &' 'wait' > "$TMP/launch.sh"
  printf '%s\n' '. "$(dirname "$0")/guard.sh"' 'exit 7' > "$TMP/seven.sh"
  rc=0; env -u SUITE_GUARD sh "$TMP/seven.sh" || rc=$?; [ "$rc" = 7 ] || { echo "the exit code of a suite is lost: $rc"; return 1; }
  up() { i=0; until [ -s "$TMP/$1.a" ] && [ -s "$TMP/$1.b" ]; do i=$((i+1)); [ "$i" -lt 60 ] || { echo "$1 never started"; return 1; }; sleep 1; done; }
  still() { n=$(cat "$TMP/$1".[ab] | wc -l); sleep 3; [ "$(cat "$TMP/$1".[ab] | wc -l)" = "$n" ] || { echo "$1: something still runs"; return 1; }; }
  env -u SUITE_GUARD sh "$TMP/hang.sh" "$TMP/term" & p=$!
  up term; kill -TERM "$p"; rc=0; wait "$p" || rc=$?
  [ "$rc" = 143 ] || { echo "a stopped suite exits with $rc"; return 1; }; still term
  env -u SUITE_GUARD sh "$TMP/launch.sh" "$TMP" gone & p=$!
  up gone; kill -KILL "$p"
  i=0; until [ -s "$TMP/gone.rc" ]; do i=$((i+1)); [ "$i" -lt 60 ] || { echo "the suite did not notice"; return 1; }; sleep 1; done
  [ "$(cat "$TMP/gone.rc")" = 124 ]; still gone
}
s_eval() { env -u ONLY -u AGENT_CMD -u REF sh tests/eval-rules.sh; }
s_lead() { env -u ONLY sh tests/lead.sh; }
s_goal() { env -u ONLY sh tests/goal-loop.sh; }
s_long() { env -u ONLY sh tests/long-night.sh; }
s_lanes() { sh tests/stress-two-lanes.sh 4; }
s_planted() { env -u VERIFIER_CMD sh tests/planted-faults.sh; }

echo "gate — $ROOT"
step "every script parses" s_syntax
step "shellcheck finds no error" s_shellcheck
step "shared frontmatter and CLI error rules match" s_shared
step "INSTALL.md §5 matches template/ and labels" s_inventory
[ -z "${KEEPOUT_FILE:-}" ] && [ ! -e .apsolut/keep-out.txt ] || step "nothing from keep-out.txt leaks" s_keepout
step "no stale locks/ reference in template/" s_locks
step "nothing of this repo leaks into template/" s_leak
step "start-up reading stays small" s_startup
step "install, refresh and wire" s_install
step "wire leaves the user's own instruction files intact" s_wire
step "a stopped suite leaves nothing running" s_guard
NOT=""
if [ "$FULL" = yes ]; then
  step "a day with a main agent" s_lead
  step "the rules eval scores right" s_eval
  step "goal loop" s_goal
  step "long night" s_long
  step "two lanes, four rounds" s_lanes
  step "planted faults, script guards only" s_planted
else NOT="; the six suites (--full)"; fi
[ -z "$SKIP" ] || NOT="$SKIP$NOT"
[ -z "$SKIP" ] || [ "${GATE_STRICT:-0}" != 1 ] || RED="$RED; could not run in strict mode:${SKIP#;}"
if [ -n "$RED" ]; then echo "gate: RED —${RED#;}${NOT:+ — NOT RUN:${NOT#;}}"; exit 1; fi
echo "gate: green, $N checks${NOT:+ — NOT RUN:${NOT#;}}"
