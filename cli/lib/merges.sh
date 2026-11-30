# entourage's own watch on the merges that no agent is watching. Sourced by
# cli/entourage.
#
# Once a card's pull requests are open, its agent watches them with `task
# watch`, run in the background of its Claude session (watch.sh). That watch
# goes when the agent exits or its tab closes, when Claude Code stops the
# background commands of a session left idle, and after `claude --continue`
# or `--resume`, which do not bring them back. Then no agent would see the
# merge. entourage's watch sees it instead: one terminal in herdr-core, named
# entourage-merges, running `entourage task merges`. Like the host recorder
# (host.sh) and `task close` (close.sh), its terminal has no labels, so the
# Herdr app does not show it and the recorder does not count it as an agent;
# no parent, so it outlives the tab that woke it; --rm, so it is gone once it
# ends; and no --keep, so nothing brings it back after a restart.
#
# Each pass reads the store for every card, in every space, whose latest
# hand-off is pr needs-human, however long ago: its pull requests wait on the
# human. It leaves a card alone while:
#   - its own watch is running: some process runs `entourage task watch
#     <space> <card>` without --once (own_watch), so its agent records the
#     merge, as it always has;
#   - a pull request is open, closed without merging or in conflict, or
#     GitHub could not be asked about one: what comes next is for the agent
#     or the human, and this watch records nothing and pushes nothing;
#   - its agent is busy, working, blocked or with an error, or runs a program
#     that reports no status, so what it does is not known (card_seen). The
#     next pass looks again.
# When every pull request has merged and the agent is not running, with its
# tab closed or its own shell in the foreground, or idle, its turn over with
# no watch of its own, the watch records the merge as the agent would
# (merge_record): the human's answer, then pr done with merged next, and the
# card moves to Done in Linear. Then it finishes the task, as the agent does
# with its last command (merge_finish): an idle agent is ended with /exit, as
# `task close` ends one, never killed, then `task finish` removes the task and
# closes its tab. A task that `task finish` refuses, as one that would lose
# work, or whose agent does not exit, is left as it is, with what is in the
# way on the merged row's flags, so that `task log` shows it. There is no
# later try: the card no longer waits, so the human finishes that task.
#
# A merge is recorded once, whichever sees it first. The watch's two rows go
# in one transaction, and only while the card's latest row is still pr
# needs-human, so an agent that recorded its answer first keeps it. Once the
# merge is recorded, `task handoff` refuses any block for the card
# (handoff.sh), so an agent that sees the merge after it records nothing.
#
# After a pass it sleeps WATCH_PAUSE, a minute, then runs itself again with
# exec, so that each pass runs the code the machine has then, even after
# `entourage update`. It exits once no card waits. --once makes one pass.
#
# `task handoff` wakes it once it has recorded a pr needs-human, and `task
# new`, `task start` and `task build` wake it next to the host recorder, as
# `entourage update` does, for the cards that were waiting before (merges_wake).
# A wake never starts herdr-core, and hc lets one live terminal hold a name,
# so there is never more than one watch.

MERGES_TERMINAL=entourage-merges
MERGES_USAGE='usage: entourage task merges [--once]'
# The human's answer that the watch records, as the agent records one when
# its own watch sees the merge.
MERGES_ANSWER="merged on GitHub, seen by entourage's watch"

# Every card, in every space, whose latest hand-off is pr needs-human: its
# space, the unit separator, then the card, a line each, by space. Nothing
# when there is no store.
merges_waiting() {
  [ -e "$STORE" ] || return 0
  store -separator $'\x1f' "$STORE" "select space, card from (
      select id, space, card, step, status,
        row_number() over (partition by space, card order by id desc) as nth
      from handoffs)
    where nth = 1 and step = 'pr' and status = 'needs-human' order by space, id;"
}

# Whether the card's own watch is running: some line of `ps -A -o args=`,
# given as $3, runs `entourage task watch <space> <card>` without --once, with
# the card in either case. task_watch takes nothing after the card but
# --once, so the line ends with the card.
#   own_watch <space> <card ID, in upper case> <the lines of ps>
own_watch() {
  local space=$1 card=$2 line
  local re='(^|[[:space:]/])entourage[[:space:]]+task[[:space:]]+watch[[:space:]]+([^[:space:]]+)[[:space:]]+([^[:space:]]+)[[:space:]]*$'
  while IFS= read -r line; do
    [[ $line =~ $re ]] || continue
    [ "${BASH_REMATCH[2]}" = "$space" ] || continue
    [ "$(printf '%s' "${BASH_REMATCH[3]}" | tr '[:lower:]' '[:upper:]')" != "$card" ] || return 0
  done <<< "$3"
  return 1
}

# Start entourage's watch on the merges while a card waits on its merge,
# unless it runs already. Nothing waits on it: it starts in the background,
# and a wake that fails, as a second one does since the name is taken, is
# ignored. It never starts herdr-core: with herdr-core not running, nothing is
# woken. The watch gets the PATH of what woke it, which found gh, since
# herdr-core may start it with a PATH that has none, and the same
# ENTOURAGE_HOME, so that it reads the same store.
merges_wake() {
  have_hc && have_sqlite || return 0
  [ -n "$(merges_waiting 2>/dev/null)" ] || return 0
  hc_cmd server status --json >/dev/null 2>&1 || return 0
  local env=(PATH="$PATH")
  [ -z "${ENTOURAGE_HOME:-}" ] || env+=(ENTOURAGE_HOME="$ENTOURAGE_HOME")
  hc_cmd run --bg --no-parent --rm --name "$MERGES_TERMINAL" --cwd "$ENT_HOME" \
    -- /usr/bin/env "${env[@]}" "$REPO/cli/entourage" task merges </dev/null >/dev/null 2>&1 || true
}

# Finish a card's task once its merge is recorded, as its agent does with its
# last command. The tab is the one merges_check found with card_seen. An
# agent idle in it is ended first, as `task close` ends one: /exit, then up to
# CLOSE_EXIT_WAIT seconds for its shell, and never killed (end_agent, with
# nowait, so that a turn started since the pass looked is not waited on).
# Once no agent runs there, task_finish removes the task's worktrees, branch
# and folder, then closes the tab, or with the app closed ends its terminals
# in herdr-core. It runs in a subshell, since it changes folder and stops
# with exit, and with -e, as when it is run as a command; what it says is
# printed. When the task is left as it is, FINISH_LEFT says what is in the
# way, and it is empty once the task is finished.
#   merge_finish <space> <card ID, in upper case>
FINISH_LEFT=''
merge_finish() {
  local space=$1 card=$2 low sep=$'\x1f' name terms all='' t rc=0 out line
  FINISH_LEFT=''
  case $AGENT_SEEN in
    idle | done)
      # Every terminal of the tabs card_seen looked in.
      low=$(printf '%s' "$card" | tr '[:upper:]' '[:lower:]')
      while IFS=$sep read -r name terms; do
        case $name in "$low" | "$low"-*) all="$all $terms" ;; esac
      done <<< "$AGENT_TABS"
      # Before any agent is ended: a program in the tab that reports no
      # status keeps the tab open, so the task is left whole.
      for t in $all; do
        [ "$(terminal_doing "$t")" != unknown ] || {
          FINISH_LEFT="$t, in its tab, runs a program that reports no status, so it is left running"
          say "  agent     $FINISH_LEFT"
          return 0
        }
      done
      for t in $all; do
        end_agent "$t" nowait || { FINISH_LEFT='its agent did not exit'; return 0; }
      done
      ;;
  esac
  out=$(set -e; task_finish "$space" "$card" 2>&1) || rc=$?
  [ -z "$out" ] || printf '%s\n' "$out"
  [ "$rc" != 0 ] || return 0
  # What task_finish named, a line each, joined, without the indents or the
  # name die puts before its last line.
  while IFS= read -r line; do
    line=${line#"${line%%[![:space:]]*}"}
    line=${line#entourage: }
    [ -z "$line" ] || FINISH_LEFT=${FINISH_LEFT:+$FINISH_LEFT; }$line
  done <<< "$out"
  [ -n "$FINISH_LEFT" ] || FINISH_LEFT="task finish stopped (exit $rc) without saying why"
}

# Record a card's merge as its agent would: the human's answer, then pr done
# with merged next, naming each pull request. Both go in one transaction,
# and only while the card's latest row is still pr needs-human. Then the
# card moves to Done in Linear, and with archiving on what is closed is
# archived (merge_linear), and what that said is printed. Last, the task is
# finished, as its agent finishes it (merge_finish). No one reads this
# watch's output, so what still needs the human goes on the merged row's
# flags, which `task log` shows under it: a card that was not moved, then
# what kept the task from being finished, as `task not finished: …`. They are
# cut to fit HANDOFF_LINE_MAX, the most a line of a block may hold. It fails
# when it recorded nothing.
#   merge_record <space> <card ID, in upper case> <each pull request's URL, a space between>
merge_record() {
  local space=$1 card=$2 urls=$3 at s c summary id notes line kept=''
  at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  s=$(sql_str "$space") c=$(sql_str "$card")
  summary="Merged on GitHub: ${urls// /, }. Recorded by entourage's watch, as no agent was watching the pull requests."
  # -bail: a statement that fails ends the run, so that the transaction is
  # rolled back rather than going on without it.
  id=$(store -bail "$STORE" "begin immediate;
    insert into handoffs (at, space, card, step, status, answer)
      select $(sql_str "$at"), $s, $c, 'pr', 'answered', $(sql_str "$MERGES_ANSWER")
      where (select step || ' ' || status from handoffs where space = $s and card = $c
        order by id desc limit 1) = 'pr needs-human';
    insert into handoffs (at, space, card, step, status, next, summary)
      select $(sql_str "$at"), $s, $c, 'pr', 'done', 'merged', $(sql_str "$summary")
      where changes() = 1;
    select case when changes() = 1 then last_insert_rowid() else '' end;
    commit;") || return 1
  case $id in '' | *[!0-9]*) return 1 ;; esac
  say "$card in '$space': every pull request has merged, and no agent is watching them, so the merge is recorded"
  notes=$(merge_linear "$space" "$card" 2>&1)
  [ -z "$notes" ] || printf '%s\n' "$notes"
  while IFS= read -r line; do
    [[ $line =~ $NOT_MOVED_RE ]] || continue
    kept=${kept:+$kept; }$(plain_note "$line")
  done <<< "$notes"
  merge_finish "$space" "$card"
  [ -z "$FINISH_LEFT" ] || {
    say "$card's task is left as it is, and task log says why"
    kept=${kept:+$kept; }$(plain_note "task not finished: $FINISH_LEFT")
  }
  [ "${#kept}" -le "$HANDOFF_LINE_MAX" ] || kept="${kept:0:$((HANDOFF_LINE_MAX - 3))}..."
  [ -z "$kept" ] ||
    store "$STORE" "update handoffs set flags = coalesce(flags || '; ', '') || $(sql_str "$kept") where id = $id;" ||
    say "could not add to the merge what still needs the human, so task log does not show it: $kept"
}

# One card's turn in a pass: record its merge when every pull request has
# merged and no agent is watching them, or leave it for a later pass.
#   merges_check <space> <card> <the space's folder> <the lines of ps> <a folder for gh's errors>
merges_check() {
  local space=$1 card=$2 dir=$3 ps=$4 scratch=$5 tdir low state url urls=''
  own_watch "$space" "$card" "$ps" && return 0
  tdir=$(task_folder "$dir" "$card" 2>/dev/null) || return 0
  task_worktrees "$dir" "$tdir" "$card" || return 0
  watch_check 0 "$scratch" "${TASK_WTS[@]}" -- "${TASK_BRANCHES[@]}" > "$scratch/check"
  [ "$CHECK_OPEN" = 0 ] && [ "$CHECK_CLOSED" = 0 ] && [ "$CHECK_CONFLICT" = 0 ] &&
    [ "$CHECK_FAILED" = 0 ] && [ "$CHECK_MERGED" -gt 0 ] || return 0
  # Who is in the task's tab, read once the pull requests have merged.
  [ "$AGENTS_ON" = 1 ] || return 0
  low=$(printf '%s' "$card" | tr '[:upper:]' '[:lower:]')
  card_seen "$card" "$low" pr
  case $AGENT_SEEN in
    closed | none | idle | done) ;;
    *) return 0 ;;
  esac
  while read -r state url; do
    [ "$state" != merged ] || urls=${urls:+$urls }$url
  done < "$scratch/check"
  merge_record "$space" "$card" "$urls"
}

# entourage's watch on the merges: `task merges`, which merges_wake starts in
# its terminal. A pass checks each card that waits on its merge; then it
# sleeps a minute and runs itself again, until no card waits.
task_merges() {
  local once=0
  case ${1:-} in
    --once) once=1 ;;
    '') ;;
    *) die "$MERGES_USAGE" ;;
  esac
  [ "$#" -le 1 ] || die "$MERGES_USAGE"
  have_sqlite || die "$SQLITE is not installed, so no hand-offs are recorded on this machine."
  command -v gh >/dev/null 2>&1 ||
    die "gh is not installed, so GitHub cannot be asked about the pull requests. Install it (https://cli.github.com), sign in with: gh auth login"
  command -v jq >/dev/null 2>&1 || die "jq is not installed, so GitHub's answers cannot be read. Install it."
  trap 'exit 0' HUP TERM

  local waiting
  waiting=$(merges_waiting) || die "could not read the hand-offs in $STORE. It may not be entourage's store."
  [ -n "$waiting" ] || return 0

  local ps scratch sep=$'\x1f' space card last='' dir=''
  # exec: ps is this shell's own child.
  ps=$(exec ps -A -o args= 2>/dev/null) || ps=''
  scratch=$(mktemp -d) || die "could not make a folder for GitHub's answers."
  # shellcheck disable=SC2064
  trap "rm -rf $(sh_quote "$scratch")" EXIT
  while IFS=$sep read -r space card; do
    [ -n "$card" ] || continue
    # The space's tabs, read once for its cards.
    if [ "$space" != "$last" ]; then
      last=$space dir=''
      if [ -d "$SPACES/$space" ] && dir=$(cd -P "$SPACES/$space" && pwd); then
        agents_read "$space" "$dir"
      fi
    fi
    [ -n "$dir" ] || continue
    merges_check "$space" "$card" "$dir" "$ps" "$scratch" || true
  done <<< "$waiting"
  rm -rf "$scratch"
  trap - EXIT
  [ "$once" = 0 ] || return 0
  sleep "$WATCH_PAUSE" || exit 0
  exec "$REPO/cli/entourage" task merges
}
