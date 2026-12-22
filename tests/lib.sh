#!/bin/sh
# SPDX-License-Identifier: MIT — (c) 2026 Aleksandar Perisic (apsolut) — https://github.com/apsolut/apsolut-agents
# tests/lib.sh — the fixture helpers the end-to-end suites share (goal-loop.sh,
# long-night.sh). Source it from a suite in tests/:   . "$(dirname "$0")/lib.sh"
# A throwaway repo, a fresh install, a board, then asserts. No model is called.
# KEEP=1 keeps the fixture repos for inspection.

. "$(dirname "$0")/guard.sh"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
# With core.fsmonitor on in the user's own git config, every fixture repo and worktree
# starts a watcher that never exits. Hundreds had piled up and slowed every process start.
GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.fsmonitor GIT_CONFIG_VALUE_0=false
export GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0
FAKE="$ROOT/tests/fake-agent.sh"
PASSN=0; FAILN=0
TMPS=""
# KEEP=1 keeps the fixture repos for inspection (paths printed at the end)
[ -n "${KEEP:-}" ] || trap 'for d in $TMPS; do rm -rf "$d"; done' EXIT

ok()   { PASSN=$((PASSN+1)); echo "  ok    $1"; }
bad()  { FAILN=$((FAILN+1)); echo "  FAIL  $1"; }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

# ONLY="L2 L4" runs the named scenarios of a suite that asks want()
want() { [ -z "${ONLY:-}" ] && return 0; case " $ONLY " in *" $1 "*) return 0;; esac; return 1; }
# a name that matches no scenario would run nothing and look as if it had passed
only_known() { # $1 the suite's own file
  for o in ${ONLY:-}; do
    grep -q "^if want $o; then" "$1" || { echo "error: ONLY names '$o', and $(basename "$1") has no such scenario" >&2; exit 2; }
  done
}
# The end of every suite. Green needs more than "nothing failed": something must have
# run, and a full run must reach the floor. Raise the floor when you add checks.
# A partial run says so on its last line, so its log cannot pass for a whole one.
suite_end() { # $1 suite name, $2 the number of checks a full run makes at least
  echo
  [ -z "${KEEP:-}" ] || echo "kept fixtures:$TMPS"
  srun=$((PASSN+FAILN)); swhy=""
  if [ "$FAILN" -ne 0 ]; then swhy="$FAILN failed"
  elif [ "$srun" -eq 0 ]; then swhy="no check ran"
  elif [ -z "${ONLY:-}" ] && [ "$srun" -lt "$2" ]; then swhy="only $srun checks ran, a full run makes $2"; fi
  if [ -n "$swhy" ] && [ -f "${T:-}/runner.out" ]; then echo "last runner output:"; tail -30 "$T/runner.out"; fi
  echo "$1: $PASSN ok, $FAILN failed${swhy:+ — NOT GREEN: $swhy}${ONLY:+ — PARTIAL RUN, only: $ONLY}"
  [ -z "$swhy" ]
}

# fixture repo: tracked run-tests.sh is the green check; the test repo signs nothing
# (it is a throwaway fixture with no key; real commits stay signed)
setup() { # $1 goal text, $2 done_cmd, $3 extra HEARTBEAT lines (optional)
  T=$(mktemp -d); TMPS="$TMPS $T"
  R="$T/proj"; mkdir -p "$R"
  git init -q -b main "$R"
  git -C "$R" config user.email test@example.invalid
  git -C "$R" config user.name test
  git -C "$R" config commit.gpgsign false
  printf 'for t in t_*.sh; do [ -f "$t" ] || continue; sh "$t" || exit 1; done\n' > "$R/run-tests.sh"
  sh "$ROOT/install.sh" "$R" >/dev/null
  W="$R/.apsolut-agents"
  cat > "$W/HEARTBEAT.md" <<EOF
card_timeout_minutes: 2
helper_timeout_minutes: 2
max_attempts_per_card: 2
max_consecutive_failures_lane: 3
night_budget_usd: 50
cost_fallback_usd: 0.10
stop_time: 23:59
idle_poll_seconds: 1
stale_claim_minutes: 5
green_cmd: sh run-tests.sh
cmd_fake: sh $FAKE
cmd_fakev: sh $FAKE
verifier_agent: fakev
advisor_agent: fakev
review_agent: fakev
verify_level: test
${3:-}
EOF
  sed -i "s|^goal:.*|goal: $1|; s|^done_cmd:.*|done_cmd: $2|" "$W/GOAL.md"
  git -C "$R" add -A && git -C "$R" commit -q -m init
  MAIN0=$(git -C "$R" rev-parse main)
}
card() { # $1 id, $2 notes line(s), $3 extra frontmatter line (optional)
  cat > "$W/work/$1.md" <<EOF
---
id: $1
status: waiting
owner: any
title: card $1
after: []
risk: []
spike: false
verify: test
files:
  - x
${3:-}
branch: null
worktree: null
---

# $1

## Goal
make the file

## Done when
- [ ] A failing test exists that proves the goal
- [ ] sh run-tests.sh passes

## Notes
$2
EOF
}
run() { RC=0; ( cd "$R" && sh .apsolut-agents/scripts/runner.sh fake "${1:---drain}" ) > "$T/runner.out" 2>&1 || RC=$?; }
D() { date +%Y-%m-%d; }
NB() { echo "agent/night/NIGHT-$(date +%Y-%m-%d)"; }

# a fake signing key: commits can be signed only while $T/key-unlocked exists
signing() {
  cat > "$T/signer.sh" <<EOF
#!/bin/sh
[ -f "$T/key-unlocked" ] || { echo "error: agent refused operation" >&2; exit 1; }
for a in "\$@"; do last=\$a; done
printf -- '-----BEGIN SSH SIGNATURE-----\nZmFrZQ==\n-----END SSH SIGNATURE-----\n' > "\$last.sig"
EOF
  chmod +x "$T/signer.sh"
  git -C "$R" config gpg.format ssh
  git -C "$R" config gpg.ssh.program "$T/signer.sh"
  git -C "$R" config user.signingkey "key::ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFakeFakeFakeFakeFakeFakeFakeFakeFakeFakeFake"
  git -C "$R" config commit.gpgsign true
}
# run something once the lane has parked (gives up after about twenty minutes)
when_parked() { ( i=0; until grep -q "PARKED" "$W/agent-log.md" 2>/dev/null || [ "$i" -ge 1200 ]; do sleep 1; i=$((i+1)); done; sleep 1; eval "$1" ) & }
logins() { sed -i "s|^cmd_fake: .*|cmd_fake: FAKE_LOGOUT=$T/signed-out sh $FAKE|; s|^cmd_fakev: .*|cmd_fakev: FAKE_LOGOUT=$T/signed-out sh $FAKE|" "$W/HEARTBEAT.md"; git -C "$R" commit -qam logins; }
