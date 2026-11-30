# Watching a card's pull requests on GitHub until they have merged. Sourced
# by cli/entourage.

# `task watch` asks GitHub how the pull requests of a card's task stand, once
# a minute, and ends once that is settled. The sdlc-pr skill runs it in the
# background while the pull requests wait on the human, so that the agent
# learns of the merge without being told in the tab. While it sleeps it costs
# the agent nothing; only its end wakes the agent. It changes nothing, so a
# worktree's copy of entourage runs it too (guard.sh). entourage's own watch
# on the merges (merges.sh) checks a card's pull requests the same way, with
# task_worktrees and watch_check, for a merge no agent is watching.
#
# Each check asks GitHub, in each worktree of the task, for the pull request of
# that worktree's branch, and prints one line for each: merged, open, closed or
# conflict, then its URL. conflict is an open pull request that GitHub says
# conflicts with its default branch, which the agent then brings up to date.
# A worktree whose branch has no pull request is skipped, since the work did
# not change that repo. It exits with:
#   0  every pull request has merged
#   3  one was closed without merging, whatever the rest are, since the human
#      is asked about it first
#   4  one is in conflict with its default branch
#   2  with --once, while one is still open
#   1  it cannot watch: no task, no pull request at all, no gh or jq, or with
#      --once a check that gh could not make
# A check that gh cannot make is said on stderr, and made again next time.

# How long to sleep after a check before the next, in seconds: a minute,
# however long the pull requests have been open, so that a merge is seen
# within a minute of it. That is 60 calls to GitHub an hour for each pull
# request, far under the 5,000 it allows.
WATCH_PAUSE=60

# A branch's pull requests, as `gh pr list --json url,state,mergeable,createdAt`
# gives them, read as one line: the state, then the URL. The state is
# CONFLICTING for an open one that GitHub says cannot be merged for a
# conflict. GitHub answers mergeable UNKNOWN while it works that out, so that
# one is still OPEN. Nothing when the branch has none. Only its newest pull
# request, by createdAt, counts: one closed before another was opened is over.
WATCH_PR='if type != "array" then error("not a list")
  elif length == 0 then empty
  else max_by(.createdAt)
    | (if .state == "OPEN" and .mergeable == "CONFLICTING" then "CONFLICTING" else .state end) as $state
    | "\($state) \(.url)" end'

# What one check found: how many pull requests stand each way, and how many
# worktrees it could not tell for.
CHECK_OPEN=0 CHECK_CLOSED=0 CHECK_MERGED=0 CHECK_CONFLICT=0 CHECK_FAILED=0

# Say on stderr that a check could not be made for a worktree, and count it.
#   $1 1 for --once   $2 the worktree   $3 why
check_failed() {
  local then='Trying again at the next check.'
  [ "$1" != 1 ] || then='So whether it has merged is not known.'
  printf 'entourage: could not ask GitHub for the pull request of %s: %s. %s\n' "${2##*/}" "$3" "$then" >&2
  CHECK_FAILED=$((CHECK_FAILED + 1))
}

# Check each worktree's pull request once, and print a line for each.
#   $1 1 for --once   $2 a folder for gh's errors   then each worktree, then
#   --, then the branch of each, in the same order
watch_check() {
  local once=$1 scratch=$2 wts=() wt branch out line state url why
  shift 2
  while [ "$1" != -- ]; do wts+=("$1"); shift; done
  shift
  CHECK_OPEN=0 CHECK_CLOSED=0 CHECK_MERGED=0 CHECK_CONFLICT=0 CHECK_FAILED=0
  for wt in "${wts[@]}"; do
    branch=$1
    shift
    # Run in the worktree, so that gh takes the repo from its origin.
    if ! out=$(cd "$wt" && gh pr list --head "$branch" --state all --json url,state,mergeable,createdAt 2>"$scratch/err"); then
      why=$(sed -n '/[^[:space:]]/{p;q;}' "$scratch/err" 2>/dev/null) || why=
      check_failed "$once" "$wt" "${why:-gh failed}"
      continue
    fi
    if ! line=$(printf '%s' "$out" | jq -r "$WATCH_PR" 2>/dev/null); then
      check_failed "$once" "$wt" "its answer could not be read"
      continue
    fi
    # No pull request: the work did not change this repo.
    [ -n "$line" ] || continue
    state=${line%% *} url=${line#* }
    case $state in
      MERGED) CHECK_MERGED=$((CHECK_MERGED + 1)); say "merged $url" ;;
      CLOSED) CHECK_CLOSED=$((CHECK_CLOSED + 1)); say "closed $url" ;;
      CONFLICTING) CHECK_CONFLICT=$((CHECK_CONFLICT + 1)); say "conflict $url" ;;
      # OPEN, and anything GitHub may add later: it has not merged yet.
      *) CHECK_OPEN=$((CHECK_OPEN + 1)); say "open $url" ;;
    esac
  done
}

# The sleep between two checks, while it runs, so that a watch that is
# stopped stops it too.
WATCH_SLEEP=''

# The worktrees of a card's task, as `task finish` finds them, each on its
# branch, as TASK_WTS and TASK_BRANCHES, in the same order. It fails with the
# reason in TASK_WHY, rather than exiting, so that entourage's watch on the
# merges (merges.sh) passes over a task it cannot watch and goes on.
#   task_worktrees <the space's folder> <the task's folder> <card>
TASK_WTS=() TASK_BRANCHES=() TASK_WHY=''
task_worktrees() {
  local dir=$1 tdir=$2 card=$3 f branch
  TASK_WTS=() TASK_BRANCHES=() TASK_WHY=''
  for f in "$tdir"/*; do
    [ -f "$f/.git" ] && [ ! -L "$f" ] || continue
    if ! branch=$(git -C "$f" symbolic-ref -q --short HEAD 2>/dev/null); then
      TASK_WHY="the worktree ${f#"$dir"/} is not on a branch, so it has no pull request to watch."
      return 1
    fi
    TASK_WTS+=("$f") TASK_BRANCHES+=("$branch")
  done
  [ "${#TASK_WTS[@]}" -gt 0 ] || {
    TASK_WHY="$card's task, ${tdir#"$dir"/}, has no worktrees, so it has no pull request to watch."
    return 1
  }
}

task_watch() {
  local name=${1:-} card=${2:-} once=0 dir tdir wts=() branches=()
  dir=$(space_dir "$name")
  [ -n "$card" ] ||
    die "which card? Usage: entourage task watch $name <card> [--once], like: entourage task watch $name ABC-122"
  [[ $card =~ $CARD_RE ]] || die "'$card' is not a card ID like ABC-122."
  case ${3:-} in
    --once) once=1 ;;
    '') ;;
    *) die "unknown option for task watch: $3" ;;
  esac
  [ "$#" -le 3 ] || die "usage: entourage task watch <space> <card> [--once]"
  card=$(printf '%s' "$card" | tr '[:lower:]' '[:upper:]')
  command -v gh >/dev/null 2>&1 ||
    die "gh is not installed, so GitHub cannot be asked about $card's pull requests. Install it (https://cli.github.com), sign in with: gh auth login, then run this again."
  command -v jq >/dev/null 2>&1 ||
    die "jq is not installed, so GitHub's answers cannot be read. Install it, then run this again."
  tdir=$(task_folder "$dir" "$card") || exit 1

  task_worktrees "$dir" "$tdir" "$card" || die "$TASK_WHY"
  wts=("${TASK_WTS[@]}") branches=("${TASK_BRANCHES[@]}")

  local scratch
  scratch=$(mktemp -d) || die "could not make a folder for GitHub's answers."
  trap "rm -rf $(sh_quote "$scratch"); [ -z \"\$WATCH_SLEEP\" ] || kill \"\$WATCH_SLEEP\" 2>/dev/null" EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  while :; do
    watch_check "$once" "$scratch" "${wts[@]}" -- "${branches[@]}"
    # A pull request closed without merging settles it, whatever the rest do.
    # One in conflict comes next: the agent brings it up to date, with or
    # without --once.
    [ "$CHECK_CLOSED" = 0 ] || exit 3
    [ "$CHECK_CONFLICT" = 0 ] || exit 4
    if [ "$CHECK_OPEN" = 0 ] && [ "$CHECK_FAILED" = 0 ]; then
      [ "$CHECK_MERGED" -gt 0 ] ||
        die "GitHub has no pull request for $card's branch, ${branches[0]}, in any repo of its task. Open them first."
      exit 0
    fi
    if [ "$once" = 1 ]; then
      [ "$CHECK_OPEN" = 0 ] || exit 2
      exit 1
    fi
    # In the background, then waited for: a signal stops a wait at once,
    # where a sleep run in the foreground would hold it for up to a minute.
    sleep "$WATCH_PAUSE" &
    WATCH_SLEEP=$!
    wait "$WATCH_SLEEP" || true
    WATCH_SLEEP=''
  done
}
