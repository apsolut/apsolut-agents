#!/bin/sh
# apsolut-agents: tier=0 kind=doc
# SPDX-License-Identifier: MIT — (c) 2026 Aleksandar Perisic (apsolut) — https://github.com/apsolut/apsolut-agents
# push-lock.sh on|off|status|check — git refuses a push while a HOLD is set (optional, v0.16.1)
#   on      adds a pre-push hook to this clone. A hook you already have is never changed:
#           then it prints the one line to add to it.
#   off     removes the hook again, only if it is ours
#   status  says whether the lock works in this clone (exit 0 = on, 1 = off)
#   check   what the hook runs: exit 1 while "## HOLD" in state/PROJECT_STATE.md is set
# The hook counts for every worktree and for you as well. It looks at the HOLD only: a push
# nobody asked for, with no HOLD set, goes through. It is a net, not a wall: git can skip
# hooks. Lift the HOLD by writing "no" in that section.
set -eu
usage() { echo "usage: push-lock.sh on|off|status|check" >&2; exit 2; }
[ $# -eq 1 ] || usage

WS=$(cd "$(dirname "$0")/.." && pwd)
MARK="# apsolut-agents: push-lock"
# the first worktree git lists is the primary one, where the real workspace is
LINE='s="$(git worktree list --porcelain | sed -n "1s/^worktree //p")/.apsolut-agents/scripts/push-lock.sh"; [ ! -f "$s" ] || sh "$s" check < /dev/null || exit 1'

# The first line under "## HOLD", without markdown. Nothing when there is no such section.
hold_line() {
  [ -f "$WS/state/PROJECT_STATE.md" ] || return 0
  awk '{ sub(/\r$/, "") } /^## /{ if (h) exit; h = (toupper($2) == "HOLD"); next }
    h { gsub(/[`*_]/, ""); sub(/^[ \t]*(- )?[ \t]*/, ""); if ($0 != "") { print; exit } }' "$WS/state/PROJECT_STATE.md"
}
# Set, unless it clearly says it is not. A HOLD in somebody's own words still counts.
hold_set() { # $1 the line
  case "$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')" in
    'no push'*|'no release'*|'no deploy'*|'no merge'*|'no ship'*|'no one'*) return 0 ;;
    ''|'<'*|no|no[!a-z]*|none*|off|off[!a-z]*|lifted*|cleared*|n/a*|-*|—*) return 1 ;;
  esac
  return 0
}

if [ "$1" = check ]; then
  H=$(hold_line)
  hold_set "$H" || exit 0
  { echo "push refused: a HOLD is set in .apsolut-agents/state/PROJECT_STATE.md"
    echo "  $H"
    echo "Only the human lifts it. An agent stops here, leaves the work committed and says so."; } >&2
  exit 1
fi

if [ -f "$WS/.primary" ]; then
  echo "error: run this from the primary worktree ($(cat "$WS/.primary"))" >&2; exit 1
fi
REPO=$(git -C "$WS" rev-parse --show-toplevel)
OWNPATH=$(git -C "$REPO" config core.hooksPath || true)
HOOK=$(cd "$REPO" && git rev-parse --git-path hooks/pre-push)
case "$HOOK" in /*|[A-Za-z]:*) ;; *) HOOK="$REPO/$HOOK" ;; esac
ours() { [ -f "$HOOK" ] && grep -qF "$MARK" "$HOOK"; }
calls() { [ -f "$1" ] && grep -v '^[[:space:]]*#' "$1" | grep -q 'push-lock\.sh'; }
active() {
  if calls "$HOOK" && [ -x "$HOOK" ]; then return 0; fi
  # Husky points git at .husky/_ and runs the file of the same name one folder up
  [ -n "$OWNPATH" ] && [ -x "$HOOK" ] && calls "$(dirname "$(dirname "$HOOK")")/pre-push"
}
human_only() {
  case "${APSOLUT_AGENT_DEPTH:-0}" in 0) ;; *) echo "refused: a helper does not switch the push lock" >&2; exit 1 ;; esac
}

case "$1" in
  status)
    if active; then echo "push lock: on"; else echo "push lock: off"; exit 1; fi ;;
  on)
    human_only
    if active; then echo "push lock: on already"; exit 0; fi
    if [ -n "$OWNPATH" ] || { [ -e "$HOOK" ] && ! ours; }; then
      if [ -n "$OWNPATH" ]; then echo "push lock: NOT on. This repo takes its hooks from '$OWNPATH' (core.hooksPath)."
      else echo "push lock: NOT on. You already have a pre-push hook: $HOOK"; fi
      echo "Nothing was changed. Add this line near the top of your pre-push hook, below the #! line:"
      echo; echo "$LINE"; echo
      echo "Then check it with: push-lock.sh status"
      exit 1
    fi
    mkdir -p "$(dirname "$HOOK")"
    printf '#!/bin/sh\n%s. Remove it with: push-lock.sh off\n%s\n' "$MARK" "$LINE" > "$HOOK"
    chmod +x "$HOOK"
    active || { echo "error: wrote $HOOK, but git would not run it" >&2; exit 1; }
    echo "push lock: on. While a HOLD is set, git refuses every push from this clone, yours too." ;;
  off)
    human_only
    if ours; then rm -f "$HOOK"; echo "push lock: off"
    elif active; then echo "push lock: still on. The line is in a hook of yours, take it out there." >&2; exit 1
    else echo "push lock: off already"; fi ;;
  *) usage ;;
esac
