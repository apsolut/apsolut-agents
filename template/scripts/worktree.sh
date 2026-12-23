#!/bin/sh
# apsolut-agents: tier=2 kind=doc
# SPDX-License-Identifier: MIT — (c) 2026 Aleksandar Perisic (apsolut) — https://github.com/apsolut/apsolut-agents
# worktree.sh spawn <agent> <task-id> [--base <ref>] — isolated checkout + branch for an agent
# worktree.sh review [task-id] — read-only morning packet (never deletes)
# worktree.sh done  <task-id> [--merge [--upto <n|goal|ref>]|--jar|--reject <reason>] — land or clean up
#   --merge --upto lands a night up to a checkpoint (its number), the milestone where the
#   finish check first passed (goal), or any commit on the branch. The branch and its
#   worktree are kept: what came after is still there to review (v0.15).
# worktree.sh loose — every loose end git knows of, oldest first, and what closes it (read-only)
# worktree.sh list — worktree table
# worktree.sh include <dir> — copy the worktree_include files into a worktree (spawn does it)
# worktree.sh where — the folder new worktrees go to (worktree_dir in HEARTBEAT.md)
# See WORKTREES.md. Run from the primary worktree (spawn/done/review refuse elsewhere).
# Who may call done: the human, and the main agent while the human is there, after it
# read the diff. Never a helper (delegate) or a night worker: done refuses them.
# Plain done refuses a dirty tree. --jar and --reject are human flags: they archive
# runs/evidence/<id>/ first, then remove.
set -eu

usage() {
  echo "usage: worktree.sh spawn <agent> <task-id> [--base <ref>] | review [task-id] | loose | list | where" >&2
  echo "       worktree.sh done <task-id> [--merge [--upto <n|goal|ref>]] [--jar] [--reject <reason>]" >&2
  exit 2
}
[ $# -ge 1 ] || usage
CMD=$1; shift

WS=$(cd "$(dirname "$0")/.." && pwd)
if [ -f "$WS/.primary" ]; then
  echo "error: run this from the primary worktree ($(cat "$WS/.primary")), not a secondary one" >&2
  exit 1
fi
REPO=$(git -C "$WS" rev-parse --show-toplevel)
NAME=$(basename "$REPO")
LOG="$WS/agent-log.md"
TODAY=$(date +%Y-%m-%d)

fm_set() { # $1=file $2=key $3=value — set (replace, or INSERT if missing) a frontmatter value.
  # Insert-if-missing matters: hand-written cards often lack branch:/worktree: keys, and a
  # replace-only fm_set silently drops the spawn record — the runner then refuses the card
  # with "worktree path '' is not a spawned worktree" (found by the doctor test board).
  # \r? everywhere: a card saved with Windows line endings (an editor, or git with
  # core.autocrlf) is still a card. runner.sh reads them the same way.
  # the value goes through the environment: awk -v would turn a \n or \t in it into the real thing
  FM_V="$3" awk -v k="$2" '
    BEGIN { v=ENVIRON["FM_V"] }
    NR==1 && $0 ~ /^---\r?$/ { infm=1; print; next }
    infm && $0 ~ /^---\r?$/  { if (!done) print k ": " v; infm=0; print; next }
    infm && index($0, k ":") == 1 { print k ": " v; done=1; next }
    { print }
  ' "$1" > "$1.tmp.$$" && mv -f "$1.tmp.$$" "$1"
}
fm_get() { awk -v k="$2" 'NR==1&&$0~/^---\r?$/{f=1;next} f&&$0~/^---\r?$/{exit}
  f&&index($0,k":")==1{s=substr($0,length(k)+2);sub(/\r$/,"",s);sub(/(^|[ \t])[ \t]*#.*$/,"",s);gsub(/^[ \t]+|[ \t]+$/,"",s);print s;exit}' "$1"; }
pos_int_or() { case "$1" in ''|*[!0-9]*) echo "$2";; *) if [ "$1" -gt 0 ]; then echo "$1"; else echo "$2"; fi;; esac; }

# Seal every remote's push URL inside this worktree only. extensions.worktreeConfig
# lives in the shared config and merely ALLOWS a per-worktree file; the pushurl
# itself is written with --worktree so the primary checkout can still push.
# A normal `git config remote.x.pushurl` (no --worktree) would block the primary.
seal_push() { # $1=worktree abs path
  git -C "$REPO" config extensions.worktreeConfig true
  sealed=0
  for r in $(git -C "$1" remote); do
    [ -n "$r" ] || continue
    git -C "$1" config --worktree "remote.${r}.pushurl" "no_push://refused"
    echo "no-push: remote.$r.pushurl = no_push://refused (this worktree only)"
    sealed=$((sealed + 1))
  done
  if [ "$sealed" -eq 0 ]; then
    echo "no-push: no remotes — nothing to seal"
  fi
}

# The folder new worktrees go to: worktree_dir in HEARTBEAT.md, relative to the project
# or a full path. Empty = next to the project, as before v0.16.0. Prints it, or refuses.
# Creates nothing. Each card keeps its own path, so open worktrees survive a change.
wt_root() {
  wtd=$(sed -n 's/^worktree_dir:[[:space:]]*//p' "$WS/HEARTBEAT.md" 2>/dev/null | head -1 | tr -d '\r' | tr '\\' '/' | sed 's/[[:space:]]*$//')
  case "$wtd" in
    '') echo "$REPO/.."; return 0 ;;
    *'#'*) echo "error: worktree_dir: '$wtd' — put the comment on its own line" >&2; return 1 ;;
    '~'|'~/'*) wtr="$HOME${wtd#?}" ;;
    [A-Za-z]:/*) wtr=$wtd
      [ -d "${wtd%%:*}:/" ] || { echo "error: worktree_dir: '$wtd' — there is no drive ${wtd%%:*}: here" >&2; return 1; } ;;
    [A-Za-z]:*) echo "error: worktree_dir: '$wtd' — write a full path, like D:/dev/_worktrees" >&2; return 1 ;;
    /*) wtr=$wtd ;;
    *) wtr="$REPO/$wtd" ;;
  esac
  # inside the project every search, test run and linter would see each file twice.
  # The folder may not exist yet, so start from the nearest one that does.
  wtp=$wtr
  while [ ! -d "$wtp" ]; do wtp=$(dirname "$wtp"); done
  wtp=$(cd "$wtp" && pwd -P)
  while :; do
    if [ "$wtp" -ef "$REPO" ]; then
      echo "error: worktree_dir: '$wtd' is inside the project — use a folder outside it, like ../_worktrees" >&2; return 1
    fi
    wtu=$(dirname "$wtp"); [ "$wtu" != "$wtp" ] || break; wtp=$wtu
  done
  echo "$wtr"
}

# worktree_include in HEARTBEAT.md names a list (gitignore syntax) of private files, like
# .env, that a new worktree gets a copy of. Empty = off. Prints the list's path, or refuses.
include_list() {
  inc=$(sed -n 's/^worktree_include:[[:space:]]*//p' "$WS/HEARTBEAT.md" 2>/dev/null | head -1 | tr -d '\r' | sed 's/[[:space:]]*$//')
  [ -n "$inc" ] || return 0
  [ -f "$REPO/$inc" ] || { echo "error: worktree_include: '$inc' — no such file in the project" >&2; return 1; }
  echo "$REPO/$inc"
}
# Copies only what git ignores in the worktree too: those files cannot get into a commit.
copy_included() { # $1=worktree. Prints the names, never what is in them.
  list=$(include_list) || return 1
  [ -n "$list" ] || return 0
  git -C "$REPO" -c core.quotePath=false ls-files --others --ignored --exclude-from="$list" | while IFS= read -r f; do
    case "$f" in .apsolut-agents/*|.apsolut-out/*) continue ;; esac
    { [ -f "$REPO/$f" ] && [ ! -e "$1/$f" ]; } || continue
    if ! git -C "$1" check-ignore -q -- "$f"; then
      echo "not copied, git does not ignore it: $f" >&2; continue
    fi
    if mkdir -p "$(dirname "$1/$f")" && cp -pP "$REPO/$f" "$1/$f"; then echo "copied: $f"
    else echo "warning: could not copy $f" >&2; fi
  done
}

wt_size() { # $1=path — POSIX du -sk, printed short. "-" when du is missing.
  if command -v du >/dev/null 2>&1; then
    kb=$(du -sk "$1" 2>/dev/null | awk '{print $1}')
    if [ -n "${kb:-}" ]; then
      awk -v k="$kb" 'BEGIN{
        if (k >= 1048576) printf "%.1fG", k/1048576;
        else if (k >= 1024) printf "%.0fM", k/1024;
        else printf "%dK", k
      }'
      return 0
    fi
  fi
  printf '%s' "-"
}

dirty_count() { # $1=worktree — .primary is expected dirt, not the agent's work
  # a status that cannot be read counts as dirt: "0" would let done remove the folder
  dcs=$(git -C "$1" status --porcelain 2>/dev/null) || { echo "warning: git status failed in $1 — counted as dirty" >&2; echo 1; return 0; }
  printf '%s\n' "$dcs" | sed '/^$/d' | grep -v '\.apsolut-agents/\.primary' | wc -l | tr -d ' '
}

# Print one sibling. Sets nothing. Read-only.
emit_wt() { # $1=path
  path=$1
  base=$(basename "$path")
  prefix="$NAME-wt-"
  id="?"
  case "$base" in
    "$prefix"*)
      rest=${base#"$prefix"}
      id=${rest#*-}
      [ "$id" = "$rest" ] && id="$rest"
      ;;
  esac
  if [ ! -d "$path" ]; then
    echo "$id  MISSING  $path"
    echo "      next: directory is gone — inspect \`git worktree list\`, then prune by hand if you mean to"
    return 0
  fi
  branch=$(git -C "$path" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "?")
  dirty=$(dirty_count "$path")
  size=$(wt_size "$path")
  if [ "$branch" = "?" ] || [ "$branch" = "HEAD" ]; then
    ahead="?"; behind="?"; contained="?"
  elif git -C "$REPO" rev-parse --verify --quiet "$branch" >/dev/null; then
    ahead=$(git -C "$REPO" rev-list --count "HEAD..$branch" 2>/dev/null || echo "?")
    behind=$(git -C "$REPO" rev-list --count "$branch..HEAD" 2>/dev/null || echo "?")
    if git -C "$REPO" merge-base --is-ancestor "$branch" HEAD 2>/dev/null; then
      contained=yes
    else
      contained=no
    fi
  else
    ahead="?"; behind="?"; contained="?"
  fi
  echo "$id  $branch  ahead=$ahead behind=$behind in-HEAD=$contained dirty=$dirty size=$size"
  echo "      path: $path"
  if [ ! -f "$WS/work/$id.md" ]; then
    echo "      next: no work/$id.md — not a spawned card; leave it until you decide by hand"
    return 0
  fi
  if [ "$dirty" -gt 0 ] && [ "$contained" = "yes" ]; then
    echo "      next: sh .apsolut-agents/scripts/worktree.sh done $id --jar"
  elif [ "$dirty" -gt 0 ]; then
    echo "      next: sh .apsolut-agents/scripts/worktree.sh done $id --reject \"<why>\""
  elif [ "$contained" = "yes" ]; then
    echo "      next: sh .apsolut-agents/scripts/worktree.sh done $id"
  else
    echo "      next: sh .apsolut-agents/scripts/worktree.sh done $id --merge"
  fi
}

archive_evidence() { # $1=worktree $2=id — copy status, diff, and small untracked files
  ev="$WS/runs/evidence/$2"; k=2
  while [ -e "$ev" ]; do ev="$WS/runs/evidence/$2-$k"; k=$((k+1)); done   # a card can be rejected twice
  mkdir -p "$ev/untracked"
  {
    echo "id: $2"
    echo "date: $TODAY"
    echo "worktree: $1"
    echo "branch: ${BRANCH:-?}"
  } > "$ev/meta.txt"
  git -C "$1" status --porcelain > "$ev/status.txt" 2>/dev/null || true
  git -C "$1" diff --binary HEAD > "$ev/diff.patch" 2>/dev/null || true
  git -C "$1" -c core.quotePath=false ls-files --others --exclude-standard > "$ev/untracked.txt" 2>/dev/null || true
  : > "$ev/untracked-skipped.txt"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    case "$f" in
      /*|../*|*/../*) echo "skipped odd path: $f" >> "$ev/untracked-skipped.txt"; continue ;;
    esac
    src="$1/$f"
    # the worktree is deleted after this: whatever is not copied is named
    if [ -L "$src" ]; then echo "skipped link: $f -> $(readlink "$src")" >> "$ev/untracked-skipped.txt"; continue; fi
    [ -f "$src" ] || { echo "skipped, could not open: $f" >> "$ev/untracked-skipped.txt"; continue; }
    sz=$(wc -c < "$src" | tr -d ' ')
    if [ "$sz" -le 1048576 ]; then
      mkdir -p "$ev/untracked/$(dirname "$f")"
      cp "$src" "$ev/untracked/$f" || echo "skipped, copy failed: $f" >> "$ev/untracked-skipped.txt"
    else
      echo "skipped $sz bytes: $f" >> "$ev/untracked-skipped.txt"
    fi
  done < "$ev/untracked.txt"
  printf '%s\n' "$ev"
}

hb_get() { # $1=key from HEARTBEAT.md (comments must stay on their own line)
  [ -f "$WS/HEARTBEAT.md" ] || return 0
  sed -n "s/^$1:[[:space:]]*//p" "$WS/HEARTBEAT.md" | head -1 | tr -d '\r'
}

# Put the worktree back on its agent branch after a detached merge attempt.
restore_agent_branch() {
  git -C "$WT" merge --abort >/dev/null 2>&1 || true
  if ! git -C "$WT" checkout "$BRANCH" >/dev/null 2>&1; then
    echo "error: agent worktree was left off $BRANCH — \`git -C \"$WT\" checkout $BRANCH\`" >&2
    return 1
  fi
  return 0
}

# The merge commit is still the tree that would land. Ignored files may change.
# .primary is the spawn pointer; every other non-ignored path is stray.
candidate_clean() {
  git -C "$WT" update-index -q --refresh >/dev/null 2>&1 || true
  [ "$(git -C "$WT" rev-parse HEAD 2>/dev/null || echo missing)" = "$MSHA" ] || return 1
  git -C "$WT" diff --quiet HEAD || return 1
  git -C "$WT" diff --cached --quiet || return 1
  stray=$(git -C "$WT" ls-files --others --exclude-standard) || return 1
  stray=$(printf '%s\n' "$stray" | grep -vxF '.apsolut-agents/.primary' || true)
  [ -z "$stray" ] || return 1
  return 0
}

record_stray() {
  mkdir -p "$WS/runs"
  git -C "$WT" diff HEAD > "$WS/runs/$ID-merge-stray.diff" 2>/dev/null || true
  git -C "$WT" diff --cached >> "$WS/runs/$ID-merge-stray.diff" 2>/dev/null || true
  git -C "$WT" ls-files --others --exclude-standard | grep -vxF '.apsolut-agents/.primary' > "$WS/runs/$ID-merge-stray.untracked" || true
}

# Checkout can refuse when green_cmd left tracked edits. Reset only this
# detached worktree back to the merge commit. The primary branch is not reset.
# Ignored files (node_modules) are left in place. git clean is not used.
unfrozen_restore() {
  git -C "$WT" merge --abort >/dev/null 2>&1 || true
  if git -C "$WT" checkout "$BRANCH" >/dev/null 2>&1; then
    return 0
  fi
  git -C "$WT" reset --hard "$MSHA" >/dev/null 2>&1 || true
  if [ -f "$WS/runs/$ID-merge-stray.untracked" ]; then
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      [ "$f" = ".apsolut-agents/.primary" ] && continue
      case "$f" in
        /*|../*|*/../*) continue ;;
      esac
      rm -f "$WT/$f"
    done < "$WS/runs/$ID-merge-stray.untracked"
  fi
  if ! git -C "$WT" checkout "$BRANCH" >/dev/null 2>&1; then
    echo "error: agent worktree was left off $BRANCH — \`git -C \"$WT\" checkout $BRANCH\`" >&2
    return 1
  fi
  return 0
}

refuse_unfrozen() { # $1=short reason
  record_stray
  git -C "$REPO" update-ref "refs/apsolut/merges/$ID" "$MSHA"
  now=$(git -C "$WT" rev-parse HEAD 2>/dev/null || echo unknown)
  echo "error: $1 Primary branch was not moved." >&2
  echo "  merge commit kept at refs/apsolut/merges/$ID" >&2
  if [ "$now" != "$MSHA" ]; then
    echo "  HEAD moved to $now" >&2
  fi
  echo "  stray edits: runs/$ID-merge-stray.diff" >&2
  printf '\n### worktree.sh — %s\n- MERGE-UNFROZEN: %s %s (%s)\n' \
    "$TODAY" "$BRANCH" "$1" "$(git -C "$REPO" rev-parse --short "$MSHA")" >> "$LOG"
  unfrozen_restore || true
  exit 1
}

# Committed-tree conflict list. Does not update a ref, the index, or a file.
# merge-tree may write an unreferenced tree object. A clean result is not green_cmd.
emit_preview() { # $1=branch
  br=$1
  if git -C "$REPO" merge-base --is-ancestor "$br" HEAD 2>/dev/null; then
    echo "  preview: already in HEAD"
    return 0
  fi
  if git -C "$REPO" config --get-regexp '^merge\..*\.driver$' >/dev/null 2>&1; then
    echo "  preview skipped: a custom merge driver is configured; merge-tree can run it"
    return 0
  fi
  mt=$(mktemp)
  set +e
  git -C "$REPO" merge-tree --write-tree --name-only --no-messages HEAD "$br" >"$mt" 2>/dev/null
  rc=$?
  set -e
  if [ "$rc" -eq 0 ]; then
    echo "  preview: clean (committed trees only; this is not green_cmd)"
  elif [ "$rc" -eq 1 ]; then
    names=$(awk 'NR==1 && $0 ~ /^[0-9a-f]{40,64}$/ { next } NF { print }' "$mt" | sort -u)
    if [ -z "$names" ]; then
      echo "  preview: conflicts, no single path"
    else
      echo "  preview conflicts:"
      printf '%s\n' "$names" | sed 's/^/    /'
    fi
  else
    echo "  preview: unavailable"
  fi
  rm -f "$mt"
  return 0
}

# Build the merge in the agent worktree (it already has node_modules / .venv),
# run green_cmd there, and only then fast-forward the primary branch.
# A fresh throwaway worktree is the wrong place: it has no installs, so green
# fails for setup reasons and a good merge looks red (field incident #2).
# The primary branch is not moved, and is never reset, if green fails.
prove_merge() {
  GREEN=$(hb_get green_cmd)
  case "$GREEN" in
    ''|*"SET green_cmd"*)
      echo "error: --merge needs a real green_cmd in HEARTBEAT.md — the primary branch does not move until that check passes" >&2
      exit 1 ;;
  esac
  if [ ! -d "$WT" ]; then
    echo "error: --merge needs the agent worktree at $WT (a fresh worktree would not have its installs)" >&2
    exit 1
  fi
  USE_GIT_SH="on Windows use the sh of Git for Windows, usually C:/Program Files/Git/bin/sh.exe; on macOS install coreutils"
  timeout -k 1 5 sh -c : >/dev/null 2>&1 || {
    echo "error: --merge needs GNU timeout so green_cmd cannot run for ever — $USE_GIT_SH" >&2
    exit 1
  }
  CHECK_MIN=$(pos_int_or "$(hb_get check_timeout_minutes)" 30)
  PSHA=$(git -C "$REPO" rev-parse HEAD)
  # --upto lands the branch up to one of its commits; without it, the whole branch
  ASHA=${UPSHA:-$(git -C "$WT" rev-parse HEAD)}
  PBR=$(git -C "$REPO" rev-parse --abbrev-ref HEAD)
  if [ "$PBR" = "HEAD" ]; then
    echo "error: primary checkout is detached — check out a branch before --merge" >&2
    exit 1
  fi
  if ! git -C "$WT" checkout --detach "$PSHA" >/dev/null 2>&1; then
    echo "error: could not detach $WT at primary $PSHA — primary was not moved" >&2
    restore_agent_branch || true
    exit 1
  fi
  if ! git -C "$WT" merge --no-ff "$ASHA" -m "merge $BRANCH ($ID)${UPTO:+ up to $UPTO}"; then
    echo "error: merging $BRANCH into the primary tree conflicted inside the agent worktree — primary was not moved" >&2
    restore_agent_branch || true
    exit 1
  fi
  MSHA=$(git -C "$WT" rev-parse HEAD)
  mkdir -p "$WS/runs"
  GOUT="$WS/runs/$ID-merge-green.out"
  echo "green_cmd @ $MSHA (agent worktree, before primary moves)" > "$GOUT"
  if ! candidate_clean; then
    refuse_unfrozen "merge tree was dirty before green_cmd."
  fi
  grc=0
  ( cd "$WT" && exec timeout -k 30 $(( CHECK_MIN * 60 )) sh -c "$GREEN" ) >> "$GOUT" 2>&1 < /dev/null || grc=$?
  if [ "$grc" -ne 0 ]; then
    git -C "$REPO" update-ref "refs/apsolut/merges/$ID" "$MSHA"
    if [ "$grc" -eq 124 ] || [ "$grc" -eq 137 ]; then
      gwhy="timed out after ${CHECK_MIN}m (check_timeout_minutes)"
    else
      gwhy="failed"
    fi
    echo "error: green_cmd $gwhy on the merge ($MSHA). Primary branch was not moved." >&2
    echo "  output: runs/$(basename "$GOUT")" >&2
    echo "  merge commit kept at refs/apsolut/merges/$ID" >&2
    tail -20 "$GOUT" >&2 || true
    printf '\n### worktree.sh — %s\n- MERGE-RED: %s green_cmd %s, primary not moved (%s)\n' \
      "$TODAY" "$BRANCH" "$gwhy" "$(git -C "$REPO" rev-parse --short "$MSHA")" >> "$LOG"
    restore_agent_branch || true
    exit 1
  fi
  if ! candidate_clean; then
    refuse_unfrozen "green_cmd changed the merge tree."
  fi
  echo "green: $MSHA"
  if ! git -C "$REPO" merge --ff-only "$MSHA"; then
    git -C "$REPO" update-ref "refs/apsolut/merges/$ID" "$MSHA"
    echo "error: merge is green at $MSHA but the primary branch could not fast-forward. It was not moved." >&2
    echo "  commit kept at refs/apsolut/merges/$ID" >&2
    restore_agent_branch || true
    exit 1
  fi
  git -C "$REPO" update-ref -d "refs/apsolut/merges/$ID" >/dev/null 2>&1 || true
  HASH=$(git -C "$REPO" rev-parse --short HEAD)
  echo "merged: $BRANCH → $PBR ($HASH) after green_cmd"
}

record_verdict() { # $1=verdict $2=reason $3=commit
  vf="$WS/runs/verdicts-$(date +%Y-%m).md"
  mkdir -p "$WS/runs"
  if [ ! -f "$vf" ]; then
    printf '# Verdicts %s\n\ndate | id | agent | verdict | commit | reason\n' "$(date +%Y-%m)" > "$vf"
  fi
  agent=$(printf '%s' "${BRANCH:-?/?/?}" | awk -F/ '{print $2}')
  [ -n "$agent" ] || agent="?"
  reason=$(printf '%s' "$2" | tr '\n|' ' /')
  printf '%s | %s | %s | %s | %s | %s\n' "$TODAY" "$ID" "$agent" "$1" "$3" "$reason" >> "$vf"
  echo "verdict: $1 → runs/$(basename "$vf")"
}

case "$CMD" in
spawn)
  [ $# -eq 2 ] || [ $# -eq 4 ] || usage
  AGENT=$1; ID=$2; BASE=""
  if [ $# -eq 4 ]; then
    [ "$3" = "--base" ] || usage
    BASE=$4
    git -C "$REPO" rev-parse --verify --quiet "$BASE^{commit}" >/dev/null || { echo "error: --base '$BASE' is not a commit" >&2; exit 1; }
  fi
  BRANCH="agent/$AGENT/$ID"
  # before the card is touched: a bad worktree_dir leaves everything as it was
  WTROOT=$(wt_root) || exit 1
  include_list >/dev/null || exit 1
  mkdir -p "$WTROOT" || { echo "error: cannot create worktree_dir: $WTROOT" >&2; exit 1; }
  WT="$WTROOT/$NAME-wt-$AGENT-$ID"
  WORK="$WS/work/$ID.md"

  # The branch of an earlier try is still there after done --reject, --jar or a plain
  # done. Start over from the base and keep its commits under a ref: building on it would
  # land what was turned down. A night branch holds other cards' work, so git refuses it.
  FRESH=-b; KEPT=""
  if git -C "$REPO" show-ref -q --verify "refs/heads/$BRANCH"; then
    if git -C "$REPO" worktree list --porcelain | tr -d '\r' | grep -qxF "branch refs/heads/$BRANCH"; then
      echo "error: $BRANCH already has a worktree (git worktree list). If its folder is gone: git worktree prune" >&2; exit 1
    fi
    closed=yes
    case "$ID" in NIGHT-*)
      nc=""; [ -f "$WORK" ] && nc=$(fm_get "$WORK" commit)
      case "$nc" in ''|null) closed=no ;; esac ;;
    esac
    if [ "$closed" = yes ]; then
      if ! git -C "$REPO" merge-base --is-ancestor "$BRANCH" "${BASE:-HEAD}"; then
        k=1; while git -C "$REPO" show-ref -q --verify "refs/apsolut/attempts/$ID-earlier$k"; do k=$((k+1)); done
        KEPT="refs/apsolut/attempts/$ID-earlier$k"
        git -C "$REPO" update-ref "$KEPT" "refs/heads/$BRANCH"
      fi
      FRESH=-B
    fi
  fi
  # --base: start from another branch (the night integration branch) instead of HEAD.
  # Before the card is touched, so a refusal leaves the card as it was.
  git -C "$REPO" worktree add "$WT" "$FRESH" "$BRANCH" ${BASE:+"$BASE"}

  if [ ! -f "$WORK" ]; then
    mkdir -p "$WS/work"
    sed -e "s|<ID e.g. FEAT-12 / T-01>|$ID|" \
        -e "s|^status: waiting|status: writing|" \
        -e "s|^owner: <agent>|owner: $AGENT|" \
        -e "s|^updated: <date>|updated: $TODAY|" \
        -e "s|^# <ID> — <title>|# $ID — <title>|" \
        "$WS/work/_TEMPLATE.md" > "$WORK"
    echo "created work/$ID.md — fill in title/goal"
  else
    fm_set "$WORK" status writing
    fm_set "$WORK" owner "$AGENT"
    fm_set "$WORK" commit null
    fm_set "$WORK" updated "$TODAY"
  fi

  WTABS=$(cd "$WT" && pwd -P)
  fm_set "$WORK" branch "$BRANCH"
  fm_set "$WORK" worktree "$WTABS"
  seal_push "$WTABS"
  copy_included "$WTABS"

  if [ -d "$WTABS/.apsolut-agents" ]; then
    printf '%s\n' "$WS" > "$WTABS/.apsolut-agents/.primary"
  else
    mkdir -p "$WTABS/.apsolut-agents"
    printf '%s\n' "$WS" > "$WTABS/.apsolut-agents/.primary"
  fi

  printf '\n### worktree.sh — %s\n- SPAWN: %s → %s at %s (pushurl sealed)\n' "$TODAY" "$AGENT" "$BRANCH" "$WTABS" >> "$LOG"

  [ -z "$KEPT" ] || printf -- '- the earlier try at %s is kept: %s\n' "$ID" "$KEPT" >> "$LOG"

  echo "spawned: $BRANCH at $WTABS"
  [ -z "$KEPT" ] || echo "started over; the earlier try is kept: git log $KEPT"
  echo
  echo "--- paste this to the new agent session (working dir: $WTABS) ---"
  echo "You are agent '$AGENT' working task $ID in an isolated git worktree at $WTABS"
  echo "on branch $BRANCH. This repo uses a shared multi-agent workspace: read"
  echo "$WS/README.md first. Your coordination workspace is $WS (the .primary pointer"
  echo "in your local .apsolut-agents/ points there) — talk/log/state/work files live"
  echo "there, code edits happen here. Your task file: $WS/work/$ID.md."
  echo "Push from this worktree is sealed (remote pushurl = no_push://refused)."
  echo "-------------------------------------------------------------------"
  ;;

review)
  [ $# -le 1 ] || usage
  ID=${1:-}
  paths=$(mktemp)
  git -C "$REPO" worktree list --porcelain | awk '/^worktree /{print substr($0,10)}' > "$paths"
  if [ -n "$ID" ]; then
    found=0
    hit=""
    while IFS= read -r path; do
      [ -n "$path" ] || continue
      base=$(basename "$path")
      case "$base" in
        "$NAME-wt-"*"-$ID") emit_wt "$path"; found=1; hit=$path ;;
      esac
    done < "$paths"
    rm -f "$paths"
    card="$WS/work/$ID.md"
    if [ -f "$card" ]; then
      echo "  card: status=$(fm_get "$card" status) owner=$(fm_get "$card" owner) updated=$(fm_get "$card" updated)"
      br=$(fm_get "$card" branch)
      if [ -n "$br" ] && [ "$br" != "null" ] && git -C "$REPO" rev-parse --verify --quiet "$br" >/dev/null; then
        echo "  diffstat vs HEAD:"
        git -C "$REPO" diff --stat "HEAD...$br" 2>/dev/null | tail -8 | sed 's/^/    /' || true
        emit_preview "$br"
        if [ -n "$hit" ] && [ -d "$hit" ] && [ "$(dirty_count "$hit")" -gt 0 ]; then
          echo "  preview ignores uncommitted files"
        elif [ -n "$(git -C "$REPO" status --porcelain | grep -v "^.. $(basename "$WS")/" || true)" ]; then
          echo "  preview ignores uncommitted files"
        fi
      fi
    fi
    out=$(ls -t "$WS"/runs/"$ID"-*.out 2>/dev/null | head -1 || true)
    if [ -n "$out" ] && [ -f "$out" ]; then
      echo "  output tail: runs/$(basename "$out")"
      tail -15 "$out" | sed 's/^/    /'
    fi
    [ "$found" -eq 1 ] || echo "review: no sibling worktree found for $ID"
    exit 0
  fi
  n=0
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    base=$(basename "$path")
    case "$base" in
      "$NAME-wt-"*) emit_wt "$path"; n=$((n + 1)) ;;
    esac
  done < "$paths"
  rm -f "$paths"
  echo "review: $n sibling worktree(s). Read-only — nothing was removed."
  ;;

done)
  # whoever wrote a branch does not land it. The depth variable marks a helper; the
  # folder catches one whose CLI did not pass the variable on.
  case "${APSOLUT_AGENT_DEPTH:-0}" in 0) ;; *)
    echo "error: done is refused for a helper — leave the branch, the agent or person who gave you the card lands it" >&2; exit 1 ;;
  esac
  case "$(basename "$(git rev-parse --show-toplevel 2>/dev/null || pwd)")" in "$NAME"-wt-*)
    echo "error: done is refused from a helper's worktree — run it from $REPO" >&2; exit 1 ;;
  esac
  [ $# -ge 1 ] || usage
  ID=$1; shift
  MERGE=no; JAR=no; REJECT=""; UPTO=""; UPSHA=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --merge) MERGE=yes ;;
      --upto)
        shift
        [ $# -ge 1 ] || { echo "error: --upto needs a checkpoint number, 'goal' or a commit" >&2; exit 1; }
        UPTO=$1
        ;;
      --jar) JAR=yes ;;
      --reject)
        shift
        [ $# -ge 1 ] || { echo "error: --reject needs a reason in quotes" >&2; exit 1; }
        REJECT=$1
        ;;
      *) echo "error: unknown argument: $1" >&2; usage ;;
    esac
    shift
  done
  if [ "$MERGE" = yes ] && [ -n "$REJECT" ]; then
    echo "error: --merge and --reject cannot be combined" >&2
    exit 1
  fi
  if [ -n "$UPTO" ] && { [ "$MERGE" != yes ] || [ "$JAR" = yes ]; }; then
    echo "error: --upto goes with --merge only" >&2
    exit 1
  fi
  if [ -n "$REJECT" ]; then
    case "$REJECT" in
      *[![:space:]]*) ;;
      *) echo "error: --reject reason is empty" >&2; exit 1 ;;
    esac
  fi

  WORK="$WS/work/$ID.md"
  [ -f "$WORK" ] || { echo "error: no work/$ID.md" >&2; exit 1; }
  BRANCH=$(fm_get "$WORK" branch)
  WT=$(fm_get "$WORK" worktree)
  [ -n "$BRANCH" ] && [ "$BRANCH" != "null" ] || { echo "error: work/$ID.md has no branch set" >&2; exit 1; }
  if [ -n "$UPTO" ]; then
    case "$UPTO" in
      goal) UREF="refs/apsolut/goal-met/$ID" ;;
      *[!0-9]*) UREF=$UPTO ;;
      *) UREF="refs/apsolut/checkpoints/$ID-$UPTO" ;;
    esac
    UPSHA=$(git -C "$REPO" rev-parse -q --verify "$UREF^{commit}" 2>/dev/null) || {
      echo "error: --upto $UPTO: no such checkpoint or commit ($UREF)" >&2; exit 1; }
    git -C "$REPO" merge-base --is-ancestor "$UPSHA" "$BRANCH" 2>/dev/null || {
      echo "error: --upto $UPTO: $(git -C "$REPO" rev-parse --short "$UPSHA") is not on $BRANCH" >&2; exit 1; }
  fi

  DIRTY=0
  if [ -n "$WT" ] && [ "$WT" != "null" ] && [ -d "$WT" ]; then
    DIRTY=$(dirty_count "$WT")
  fi
  if [ "$DIRTY" -gt 0 ] && [ "$JAR" = no ] && [ -z "$REJECT" ]; then
    echo "error: worktree $WT has $DIRTY uncommitted path(s) — commit them, or re-run with --jar / --reject \"reason\"" >&2
    git -C "$WT" status --porcelain | grep -v '\.apsolut-agents/\.primary' | head -30 >&2 || true
    exit 1
  fi

  EV=""
  if [ "$JAR" = yes ] || [ -n "$REJECT" ]; then
    if [ -n "$WT" ] && [ "$WT" != "null" ] && [ -d "$WT" ]; then
      EV=$(archive_evidence "$WT" "$ID")
      echo "evidence: $EV"
    else
      echo "evidence: worktree directory already gone — nothing to archive"
    fi
  fi

  HASH=$(git -C "$REPO" rev-parse --short "$BRANCH" 2>/dev/null || echo none)
  if [ "$MERGE" = yes ]; then
    pst=$(git -C "$REPO" status --porcelain) || { echo "error: git status failed on the primary worktree — not merging" >&2; exit 1; }
    if [ -n "$(printf '%s\n' "$pst" | grep -v "^.. $(basename "$WS")/" || true)" ]; then
      echo "error: primary worktree has uncommitted non-workspace changes — commit or stash before merging" >&2
      exit 1
    fi
    prove_merge
    if [ -n "$UPTO" ]; then
      # part of the branch has landed. The rest stays where it is, for review: the
      # worktree goes back on its branch, and the card is not closed.
      restore_agent_branch || true
      record_verdict merged-upto "up to $UPTO" "$HASH"
      printf '\n### worktree.sh — %s\n- MERGED-UPTO: %s up to %s → %s (%s) [branch and worktree kept]\n' "$TODAY" "$BRANCH" "$UPTO" \
        "$(git -C "$REPO" rev-parse --abbrev-ref HEAD)" "$HASH" >> "$LOG"
      echo "kept branch and worktree: $BRANCH still holds what came after $UPTO"
      sh "$WS/scripts/status.sh"
      exit 0
    fi
  fi

  if [ -n "$WT" ] && [ "$WT" != "null" ] && [ -d "$WT" ]; then
    case "$(basename "$WT")" in
      "$NAME"-wt-*)
        if git -C "$REPO" worktree remove "$WT" --force 2>/dev/null; then
          echo "removed worktree: $WT"
        else
          echo "warning: could not remove the worktree folder $WT (is a program still open in it?)." >&2
          echo "         Close it, delete the folder, then run: git worktree prune" >&2
        fi ;;
      *)
        echo "refusing to remove '$WT' — not a spawned worktree path ($NAME-wt-*); remove manually if intended" >&2 ;;
    esac
  fi
  if [ "$MERGE" = yes ]; then
    git -C "$REPO" branch -d "$BRANCH" && echo "deleted branch: $BRANCH"
  else
    echo "kept branch: $BRANCH (not merged — delete manually when settled)"
  fi

  if [ -n "$REJECT" ]; then
    VERDICT=rejected
    fm_set "$WORK" status abandoned
    LOGACT="REJECTED"
    LOGNOTE=" [worktree removed, branch NOT merged] $REJECT"
  elif [ "$JAR" = yes ]; then
    VERDICT=jar
    fm_set "$WORK" status done
    LOGACT="JAR"
    LOGNOTE=" [worktree removed, branch NOT merged, evidence archived]"
  elif [ "$MERGE" = yes ]; then
    VERDICT=merged
    fm_set "$WORK" status done
    LOGACT="MERGED"
    LOGNOTE=""
  else
    VERDICT=removed
    fm_set "$WORK" status done
    LOGACT="REMOVED"
    LOGNOTE=" [worktree removed, branch NOT merged]"
  fi
  fm_set "$WORK" commit "$HASH"
  fm_set "$WORK" updated "$TODAY"
  record_verdict "$VERDICT" "${REJECT:-$LOGNOTE}" "$HASH"
  printf '\n### worktree.sh — %s\n- %s: %s → %s (%s)%s\n' "$TODAY" "$LOGACT" "$BRANCH" \
    "$(git -C "$REPO" rev-parse --abbrev-ref HEAD)" "$HASH" "$LOGNOTE" >> "$LOG"
  sh "$WS/scripts/status.sh"
  ;;

loose)
  # Asked of git each time, so nobody has to keep a list. It changes nothing and does not
  # fetch: remote branches are as of the last fetch.
  [ $# -eq 0 ] || usage
  WT_CMD="sh .apsolut-agents/scripts/worktree.sh"
  T=$(mktemp -d); trap 'rm -rf "${T:?}"' EXIT
  : > "$T/out"; TAB=$(printf '\t')
  add() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$T/out"; }   # $1 date, $2 what, $3 what closes it
  cur=$(git -C "$REPO" symbolic-ref -q --short HEAD || true)
  # the branch work lands on: what the remote calls its default, else main or master
  base=$(git -C "$REPO" symbolic-ref -q --short refs/remotes/origin/HEAD || true)
  for b in main master; do
    [ -n "$base" ] || ! git -C "$REPO" show-ref -q --verify "refs/heads/$b" || base=$b
  done
  [ -n "$base" ] || base=HEAD
  # branches that live on after a merge. keep_branches: in HEARTBEAT.md adds to these
  keep="main master trunk develop development dev edge next staging stage production prod gh-pages release release/* release-* $(sed -n 's/^keep_branches:[[:space:]]*//p' "$WS/HEARTBEAT.md" 2>/dev/null | head -1 | tr -d '\r' | tr ',' ' ')"
  kept() { # $1 branch name; set -f: release/* is a pattern here, never a list of files
    set -f; kr=1
    for k in $keep; do
      # shellcheck disable=SC2254
      case "$1" in $k) kr=0; break ;; esac
    done
    set +f; return $kr
  }

  # 1. files not committed, and stashes
  n=$(git -C "$REPO" status --porcelain -- "$REPO" ":(exclude,top)$(basename "$WS")" | wc -l | tr -d ' ')
  [ "$n" -eq 0 ] || add "$TODAY" "$n file(s) not committed in the main checkout" "git status, then commit them or put them back"
  n=$(git -C "$REPO" stash list | wc -l | tr -d ' ')
  [ "$n" -eq 0 ] || add "$(git -C "$REPO" stash list --format=%cs | tail -1)" "$n stash(es)" "git stash list, then git stash pop or drop"

  # 2. worktrees
  git -C "$REPO" worktree list --porcelain | awk '/^worktree /{print substr($0,10)}' | sed 1d > "$T/wt"
  while IFS= read -r p; do
    if [ ! -d "$p" ]; then add "$TODAY" "worktree $p is gone from the disk" "git worktree prune"; continue; fi
    id=$(basename "$p"); w="review"
    case "$id" in "$NAME-wt-"*) id=${id#"$NAME-wt-"}; id=${id#*-}; w="review $id" ;; esac
    state="holds nothing that is not on $base or here"
    n=$(git -C "$p" rev-list --count HEAD --not "$(git -C "$REPO" rev-parse "$base")" "$(git -C "$REPO" rev-parse HEAD)" 2>/dev/null || echo "?")
    [ "$n" = 0 ] || state="$n commit(s) not merged"
    d=$(dirty_count "$p"); [ "$d" -eq 0 ] || state="$state, $d file(s) not committed"
    add "$(git -C "$p" log -1 --format=%cs 2>/dev/null || echo "$TODAY")" "worktree $id: $state" "$WT_CMD $w"
  done < "$T/wt"

  # 3. branches. Merged = git finds every commit of it on the base or on this branch
  F='%(committerdate:short)%09%(refname)%09%(worktreepath)'
  { git -C "$REPO" for-each-ref --merged "$base" --format='%(refname)' refs/heads refs/remotes
    git -C "$REPO" for-each-ref --merged HEAD --format='%(refname)' refs/heads refs/remotes; } | sort -u > "$T/merged"
  rejected=0
  git -C "$REPO" for-each-ref --format="$F" refs/heads refs/remotes | sort > "$T/refs"
  while IFS="$TAB" read -r date ref at; do
    case "$ref" in
      refs/heads/*) name=${ref#refs/heads/}; where=""; del="git branch -d $name" ;;
      *) r=${ref#refs/remotes/}; name=${r#*/}; where=" on ${r%%/*}"; del="git push ${r%%/*} --delete $name" ;;
    esac
    [ "$name" != HEAD ] && [ "$name" != "$cur" ] && [ -z "$at" ] || continue
    if grep -qxF "$ref" "$T/merged"; then
      kept "$name" || add "$date" "branch $name$where: merged" "$del"
      continue
    fi
    # the same commits under the same name on the remote: one line, not two
    if [ -n "$where" ] && [ "$(git -C "$REPO" rev-parse -q --verify "refs/heads/$name" || true)" = "$(git -C "$REPO" rev-parse "$ref")" ]; then continue; fi
    c="$WS/work/${name##*/}.md"
    if [ -f "$c" ] && [ "$(fm_get "$c" status)" = abandoned ]; then rejected=$((rejected + 1)); continue; fi
    n=$(git -C "$REPO" rev-list --count "$ref" --not "$base" HEAD)
    only=""
    [ -n "$where" ] || [ "$(git -C "$REPO" rev-list --count "$ref" --not --remotes)" -eq 0 ] || only=", only on this disk"
    add "$date" "branch $name$where: $n commit(s) not merged$only" "git log $base..${ref#refs/*/}, then merge it or say why not"
  done < "$T/refs"

  # 4. commits nobody pushed
  if [ -n "$cur" ] && n=$(git -C "$REPO" rev-list --count '@{upstream}..HEAD' 2>/dev/null) && [ "$n" -gt 0 ]; then
    add "$(git -C "$REPO" log --format=%cs '@{upstream}..HEAD' | tail -1)" "$n commit(s) on $cur not pushed" "the human pushes, or asks for it"
  fi

  # 5. cards that wait for a person
  for s in review need-feedback blocked; do
    ids=""; old=""
    for f in "$WS"/work/*.md; do
      [ -f "$f" ] && [ "$(basename "$f")" != _TEMPLATE.md ] && [ "$(fm_get "$f" status)" = "$s" ] || continue
      ids="$ids $(basename "$f" .md)"; u=$(fm_get "$f" updated)
      case "$u" in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) old=$(printf '%s\n%s\n' "$old" "$u" | sed '/^$/d' | sort | head -1) ;; esac
    done
    [ -z "$ids" ] || add "${old:-$TODAY}" "$(echo "$ids" | wc -w | tr -d ' ') card(s) in $s:$(echo "$ids" | cut -c1-80)" "read them in work/"
  done

  # 6. what failed and cut-off attempts left behind
  n=$(git -C "$REPO" for-each-ref refs/apsolut/attempts | wc -l | tr -d ' ')
  [ "$n" -eq 0 ] || add "$(git -C "$REPO" for-each-ref --sort=committerdate --count=1 --format='%(committerdate:short)' refs/apsolut/attempts)" \
    "$n saved attempt(s) of cards that failed or were cut off" "git for-each-ref refs/apsolut/attempts, then git update-ref -d <ref> for a card that is done"

  n=$(wc -l < "$T/out" | tr -d ' ')
  if [ "$n" -eq 0 ]; then echo "loose ends: none"
  else
    echo "loose ends: $n, oldest first (compared with $base; remote branches as of the last fetch). Deleting is the human's step"
    sort "$T/out" | head -40 | awk -F'\t' '{printf "  %s  %s\n              -> %s\n", $1, $2, $3}'
    [ "$n" -le 40 ] || echo "  ... and $((n - 40)) newer"
  fi
  [ "$rejected" -eq 0 ] || echo "  ($rejected branch(es) of rejected cards are kept on purpose)"
  ;;

include)
  { [ $# -eq 1 ] && [ -d "$1" ]; } || usage
  copy_included "$1"
  ;;

where)
  WTROOT=$(wt_root) || exit 1
  include_list >/dev/null || exit 1
  if [ -d "$WTROOT" ]; then (cd "$WTROOT" && pwd -P); else echo "$WTROOT"; fi
  ;;

list)
  git -C "$REPO" worktree list
  ;;

*)
  usage
  ;;
esac
