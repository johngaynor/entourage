# ocnus's watch on the merges: the one watch on the pull requests of
# every card that waits on its merge. Sourced by cli/ocnus.
#
# Once a card's pull requests are open, its agent hands off pr needs-human
# and runs no watch of its own (sdlc-pr). ocnus's watch sees what happens
# to them instead, whatever the agent is doing: one terminal in herdr-core,
# named ocnus-merges, running `ocnus task merges`. Like the host
# recorder (host.sh) and `task close` (close.sh), its terminal has no labels,
# so the Herdr app does not show it and the recorder does not count it as an
# agent; no parent, so it outlives the tab that woke it; and --rm, so it is
# gone once it ends. A launchd agent brings it back after a restart (see
# merges_launchd, below), since herdr-core cannot: --keep puts a shell in
# place of a lost program and never runs the command again, and herdr-core
# runs nothing as it starts.
#
# Each pass reads the store for every card, in every space, whose latest
# hand-off is pr needs-human, however long ago: its pull requests wait on the
# human. It asks GitHub about the pull requests of all of them at once, in
# one call (github_pulls, in github.sh), however many cards wait, in however
# many spaces and repos, rather than once for each worktree of each card.
# Then it takes each card in turn, with what that call saw of its own. It
# leaves a card alone while:
#   - a pull request is open, or GitHub could not be asked about one: the
#     next pass looks again, and this watch records nothing and pushes
#     nothing;
#   - every pull request has merged, but its agent is busy, working, blocked
#     or with an error, or runs a program that reports no status, so what it
#     does is not known (card_seen). The next pass looks again.
# A pull request closed without merging, or in conflict with its default
# branch, wakes the card's agent (merge_wake_agent). An agent idle in the
# task's tab is told what was seen, and to bring it up to date or to ask the
# human whether to stop; one that has exited, with the tab's own shell in the
# foreground, is started again with `task build --continue` and that
# message. The agent then brings the pull request up to date, or asks the
# human about the closed one, as sdlc-pr says; this watch records and pushes
# nothing for it. A busy agent, or a closed tab, is not woken: the next pass
# looks again. It wakes the agent once for each closed or conflicting pull
# request, which it notes in the card's .woke file, and never for one the
# agent has recorded itself and is asking the human about.
# When every pull request has merged and the agent is not running, with its
# tab closed or its own shell in the foreground, or idle, its turn over, the
# watch records the merge (merge_record): the human's answer, then pr done
# with merged next, and the card moves to Done in Linear. Then it finishes
# the task (merge_finish): an idle agent is ended with /exit, as `task close`
# ends one, never killed, then `task finish` removes the task and closes its
# tab. A task that `task finish` refuses, as one that would lose work, or
# whose agent does not exit, is left as it is, with what is in the way on the
# merged row's flags, so that `task log` shows it. There is no later try: the
# card no longer waits, so the human finishes that task. No agent records the
# merge or runs `task finish` (sdlc-pr).
#
# Then it runs the chain (merge_chain, in chain.sh): it starts each card the
# merged card was blocking that is ready, and adds each card started, and
# each one left with why, to the merged row's flags. A pass also runs the
# chain's catch-up, `task ready` for every space that has a Linear team, once
# the last one is READY_EVERY seconds old, half an hour, whether or not a
# card waits on its merge (ready_due, ready_pass): it starts the ready cards
# that no merge started.
#
# A merge is recorded once. The watch's two rows go in one transaction, and
# only while the card's latest row is still pr needs-human, so an answer the
# agent recorded first keeps the card from being recorded until it asks
# again. Once the merge is recorded, `task handoff` refuses any block for the
# card (handoff.sh), so an agent that tries to record one after it records
# nothing.
#
# After a pass it sleeps MERGES_PAUSE, a minute, then runs itself again with
# exec, so that each pass runs the code the machine has then, even after
# `ocnus update`. It exits once no card waits, having run a catch-up that
# was due. --once makes one pass.
#
# `task handoff` wakes it once it has recorded a pr needs-human, and `task
# new`, `task start` and `task build` wake it next to the host recorder, as
# `ocnus update` does, for the cards that were waiting before (merges_wake).
# The launchd agent that install and update write wakes it every minute too,
# with `task merges --wake`, so it is back within a minute of herdr-core
# starting after a restart, however herdr-core was started, and one that died
# comes back the same way. With no card waiting, a wake starts it only for a
# catch-up that is due, and it ends once it has run it. A wake never starts
# herdr-core, and hc lets one live terminal hold a name, so there is never
# more than one watch.
#
# What it saw is left for `task log`, which says when nothing can see a
# card's pull requests, and counts the card as ready to merge once every one
# of them is open and ready (merges_seen, read by card_agent in agents.sh),
# and for `ocnus status`, which says whether the watch runs (merges_status).
# As a pass begins it writes the time to merges/.alive, and after each card's
# turn it writes merges/<space>/<card>: on one line, the time, then what it
# saw (merges_saw). A card's turn also keeps the pull requests it saw in
# merges/<space>/<card>.pulls, a line each, its state then its URL, for `task
# asks`, which lists the open ones with the card's question (asks.sh). A pass
# that could ask GitHub about none of them leaves the file as the last pass
# that could wrote it. A pass whose call to GitHub failed as a whole writes
# merges/.gh: the time, sign-in when gh needs signing in or else failed, then
# gh's words. A pass whose call worked, or that asked GitHub nothing, removes
# it. All of them go once no card waits, as the watch ends then. They are
# files, not rows in the store, and `task log` and `status` read them afresh
# each time. merges/.ready holds when the last catch-up began, and stays
# whatever waits. .alive, .gh and .ready start with a dot, so that none is
# ever a space's folder.

MERGES_TERMINAL=ocnus-merges
MERGES_USAGE='usage: ocnus task merges [--once | --wake]'
# The human's answer that the watch records once every pull request of a
# card has merged: the merge is theirs.
MERGES_ANSWER="merged on GitHub, seen by ocnus's watch"
# How long to sleep after a pass before the next, in seconds: a minute,
# however long the pull requests have been open, so that a merge is seen
# within a minute of it. The launchd agent wakes the watch as often. That is
# 60 calls to GitHub an hour, however many cards wait, far under the 5,000
# it allows.
MERGES_PAUSE=60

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

# The worktrees of a card's task, as `task finish` finds them, each on its
# branch, as TASK_WTS and TASK_BRANCHES, in the same order, for the one call
# to GitHub. It fails with the reason in TASK_WHY, rather than exiting, so
# that a pass passes over a task it cannot watch and goes on.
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

# Start ocnus's watch on the merges while a card waits on its merge, or
# once its catch-up is due (ready_due), unless it runs already. Nothing waits
# on it: it starts in the background,
# and a wake that fails, as a second one does since the name is taken, is
# ignored. It never starts herdr-core: with herdr-core not running, nothing is
# woken. The watch gets the PATH of what woke it, which found gh, since
# herdr-core may start it with a PATH that has none, and the same
# OCNUS_HOME, so that it reads the same store.
merges_wake() {
  have_hc && have_sqlite || return 0
  [ -n "$(merges_waiting 2>/dev/null)" ] || ready_due || return 0
  hc_cmd server status --json >/dev/null 2>&1 || return 0
  local env=(PATH="$PATH")
  [ -z "${OCNUS_HOME:-}" ] || env+=(OCNUS_HOME="$OCNUS_HOME")
  hc_cmd run --bg --no-parent --rm --name "$MERGES_TERMINAL" --cwd "$ENT_HOME" \
    -- /usr/bin/env "${env[@]}" "$REPO/cli/ocnus" task merges </dev/null >/dev/null 2>&1 || true
}

# --- the launchd agent that wakes the watch ---------------------------------
#
# After a restart nothing in Herdr starts the watch again, and herdr-core may
# be started by the Herdr app, from the phone or by an ocnus command, with
# or without the app open. So launchd, macOS's own, wakes it: install and
# update write a launchd agent into the user's LaunchAgents folder and load
# it into the user's own domain, gui/<uid>. launchd runs it once it is
# loaded, as at login, and every MERGES_PAUSE, a minute, after that. It runs
# `ocnus task merges --wake` (merges_wake), which starts the watch only
# while a card waits on its merge, or once its catch-up is due, and
# herdr-core runs, so the watch is back within a minute of herdr-core
# starting. It never starts herdr-core.
MERGES_LABEL=com.johngaynor.ocnus.merges
MERGES_PLIST=$HOME/Library/LaunchAgents/$MERGES_LABEL.plist
# What launchd runs, with /bin/sh: the ocnus that wrote it is $0, the
# plist $1 and its service $2. Once that ocnus is gone, as after `npm
# uninstall`, the launchd agent removes its plist and boots itself out of
# launchd, so that no uninstall command is needed. They are arguments, never
# part of the line, so that nothing in a path is read by sh.
MERGES_SH='if [ -e "$0" ]; then exec "$0" task merges --wake; else rm -f "$1"; exec launchctl bootout "$2"; fi'

# A string as the text of a plist's <string>: &, < and > escaped. Most have
# none, and are printed as they are, with no program started.
#   plist_str <string>
plist_str() {
  case $1 in
    *[\&\<\>]*) printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' ;;
    *) printf '%s' "$1" ;;
  esac
}

# The PATH that a plist merges_plist wrote gives the launchd agent, as it was
# before plist_str escaped it: the line after <key>PATH</key>, without its
# tags. Nothing when it has none.
#   plist_path <plist>
plist_path() {
  sed -n '/<key>PATH<\/key>/{n;s/^[[:space:]]*<string>\(.*\)<\/string>$/\1/p;q;}' "$1" 2>/dev/null |
    sed -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&amp;/\&/g'
}

# The launchd agent's plist, for its service: gui/<uid>/<label>. It gives
# the launchd agent the PATH of the run that writes it, since launchd's own
# has no gh or hc, or the PATH given, and OCNUS_HOME when it is set, so
# that a wake reads the same store; merges_wake hands that PATH to the watch.
# A tag a line, indented with tabs.
#   merges_plist <service> [<PATH>]
merges_plist() {
  local a
  printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
    '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
    '<plist version="1.0">' '<dict>'
  printf '\t<key>Label</key>\n\t<string>%s</string>\n' "$MERGES_LABEL"
  printf '\t<key>ProgramArguments</key>\n\t<array>\n'
  for a in /bin/sh -c "$MERGES_SH" "$REPO/cli/ocnus" "$MERGES_PLIST" "$1"; do
    printf '\t\t<string>%s</string>\n' "$(plist_str "$a")"
  done
  printf '\t</array>\n\t<key>EnvironmentVariables</key>\n\t<dict>\n'
  printf '\t\t<key>PATH</key>\n\t\t<string>%s</string>\n' "$(plist_str "${2-$PATH}")"
  [ -z "${OCNUS_HOME:-}" ] ||
    printf '\t\t<key>OCNUS_HOME</key>\n\t\t<string>%s</string>\n' "$(plist_str "$OCNUS_HOME")"
  printf '\t</dict>\n\t<key>RunAtLoad</key>\n\t<true/>\n'
  printf '\t<key>StartInterval</key>\n\t<integer>%s</integer>\n' "$MERGES_PAUSE"
  printf '%s\n' '</dict>' '</plist>'
}

# Write the launchd agent and load it, for install and update, saying what
# it did, as link_all says its lines. One loaded already, whose plist is as
# it would be written now, is left as it is. One whose plist has changed,
# such as with another PATH, is written again, then booted out, since launchd
# keeps what it loaded, and loaded again. One booted out by hand is loaded
# again. A machine with no launchctl has no launchd, so nothing is written,
# and the watch comes back only with the next command that wakes it. Nothing
# here stops install or update: what could not be done is said.
#
# With state, for status, it writes, loads and asks launchd nothing, and
# prints one word: written, when the plist is what install and update would
# write now; missing; stale, when it is not; or none, with no launchctl. It is
# compared with the PATH the plist has, not this run's: status may be run
# with another PATH than update was, and a PATH with no gh or hc in it shows
# as a watch that does not run.
#   merges_launchd [state]
merges_launchd() {
  local uid service text changed=0 loaded=0 tmp why
  if [ "${1:-}" = state ]; then
    command -v launchctl >/dev/null 2>&1 || { say none; return 0; }
    [ -e "$MERGES_PLIST" ] || [ -L "$MERGES_PLIST" ] || { say missing; return 0; }
    uid=$(id -u) && service=gui/$uid/$MERGES_LABEL
    if [ "$(cat "$MERGES_PLIST" 2>/dev/null)" = "$(merges_plist "$service" "$(plist_path "$MERGES_PLIST")")" ]; then
      say written
    else
      say stale
    fi
    return 0
  fi
  say "Loading the launchd agent that wakes ocnus's watch on the merges after a restart"
  command -v launchctl >/dev/null 2>&1 || {
    say "  skipped  launchctl is not on this machine, so ocnus's watch on the merges does not come back after a restart on its own"
    return 0
  }
  uid=$(id -u) && service=gui/$uid/$MERGES_LABEL
  text=$(merges_plist "$service")
  [ "$(cat "$MERGES_PLIST" 2>/dev/null)" = "$text" ] || changed=1
  ! launchctl print "$service" >/dev/null 2>&1 || loaded=1
  if [ "$changed" = 0 ] && [ "$loaded" = 1 ]; then
    say "  already loaded $MERGES_PLIST"
    return 0
  fi
  if [ "$changed" = 1 ]; then
    # Written beside itself and moved into place whole, so that launchd
    # never reads half of one.
    tmp=$MERGES_PLIST.ocnus.$$
    if ! { mkdir -p "${MERGES_PLIST%/*}" && printf '%s\n' "$text" > "$tmp" && mv -f "$tmp" "$MERGES_PLIST"; } 2>/dev/null; then
      rm -f "$tmp" 2>/dev/null || true
      say "  problem  could not write $MERGES_PLIST, so ocnus's watch on the merges does not come back after a restart on its own"
      return 0
    fi
    [ "$loaded" = 0 ] || launchctl bootout "$service" >/dev/null 2>&1 || true
  fi
  if why=$(launchctl bootstrap "gui/$uid" "$MERGES_PLIST" 2>&1); then
    if [ "$loaded" = 1 ]; then say "  reloaded $MERGES_PLIST (it had changed)"
    else say "  loaded   $MERGES_PLIST"
    fi
  else
    why=$(printf '%s' "$why" | tr -s '\n' ' ')
    why=${why% }
    say "  problem  launchctl could not load $MERGES_PLIST${why:+ ($why)}, so ocnus's watch on the merges does not come back after a restart on its own. Run: ocnus update"
  fi
}

# Finish a card's task once its merge is recorded, which no agent does. The
# tab is the one merges_check found with card_seen. An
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
    line=${line#ocnus: }
    [ -z "$line" ] || FINISH_LEFT=${FINISH_LEFT:+$FINISH_LEFT; }$line
  done <<< "$out"
  [ -n "$FINISH_LEFT" ] || FINISH_LEFT="task finish stopped (exit $rc) without saying why"
}

# Record a card's merge: the human's answer, then pr done with merged next,
# naming each pull request. Both go in one transaction,
# and only while the card's latest row is still pr needs-human. Then the
# card moves to Done in Linear, and with archiving on what is closed is
# archived (merge_linear), and what that said is printed. Last, the task is
# finished (merge_finish). No one reads this
# watch's output, so what still needs the human goes on the merged row's
# flags, which `task log` shows under it: a card that was not moved, then
# what kept the task from being finished, as `task not finished: …`. They are
# cut to fit HANDOFF_LINE_MAX, the most a line of a block may hold. It fails
# when it recorded nothing.
#   merge_record <space> <card ID, in upper case> <each pull request's URL, a space between>
merge_record() {
  local space=$1 card=$2 urls=$3 at s c summary id notes line kept='' chain
  at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  s=$(sql_str "$space") c=$(sql_str "$card")
  summary="Merged on GitHub: ${urls// /, }. Recorded by ocnus's watch."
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
  say "$card in '$space': every pull request has merged, so the merge is recorded"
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
  # The task is finished first, so that each card the merge frees starts
  # from what is merged, with the merged card's own worktree out of the way.
  chain=$(merge_chain "$space" "$card") || true
  [ -z "$chain" ] || printf '%s\n' "$chain"
  while IFS= read -r line; do
    [ -z "$line" ] || kept=${kept:+$kept; }$(plain_note "$line")
  done <<< "$chain"
  [ "${#kept}" -le "$HANDOFF_LINE_MAX" ] || kept="${kept:0:$((HANDOFF_LINE_MAX - 3))}..."
  [ -z "$kept" ] ||
    store "$STORE" "update handoffs set flags = coalesce(flags || '; ', '') || $(sql_str "$kept") where id = $id;" ||
    say "could not add to the merge what still needs the human, so task log does not show it: $kept"
}

# What ocnus's watch woke a card's agent for, a line each: closed or
# conflict, then the pull request's URL. A state already there wakes nothing.
# A line is dropped once its pull request shows another state, so that a new
# conflict after it was brought up to date wakes the agent again. The file
# goes once the card no longer waits on its merge, as when its agent has
# recorded what it was woken for: the agent has taken it up by then.
#   woke_file <space> <card ID, in upper case>
woke_file() { printf '%s/merges/%s/%s.woke' "$ENT_HOME" "$1" "$2"; }

# Remove a card's .woke file, and its space's folder and the merges folder
# once they hold nothing.
#   woke_forget <the card's .woke file>
woke_forget() {
  [ -e "$1" ] || return 0
  rm -f "$1"
  rmdir "${1%/*}" "${1%/*/*}" 2>/dev/null || true
}

# Drop each line of a card's .woke file whose pull request the check saw in
# another state. One that GitHub could not be asked about is kept.
#   woke_keep <the card's .woke file> <the check's lines>
woke_keep() {
  local woke=$1 check=$2 state url s u now kept=''
  [ -f "$woke" ] || return 0
  while read -r state url; do
    [ -n "$url" ] || continue
    now=''
    while read -r s u; do [ "$u" != "$url" ] || now=$s; done < "$check"
    [ -z "$now" ] || [ "$now" = "$state" ] || continue
    kept="$kept$state $url"$'\n'
  done < "$woke"
  if [ -n "$kept" ]; then printf '%s' "$kept" > "$woke"; else woke_forget "$woke"; fi
}

# Remove the .woke file, the .pulls file, and the file of what the watch
# saw, of each card that no longer waits on its merge. With none waiting,
# the watch ends, so .alive and .gh go too, then each folder left with
# nothing in it. .ready stays, since it says when the last catch-up ran,
# whatever waits.
#   merges_tidy <the cards that wait, as merges_waiting prints them>
merges_tidy() {
  local waiting=$1 f space card sep=$'\x1f'
  for f in "$ENT_HOME"/merges/*/*; do
    [ -f "$f" ] || continue
    card=${f##*/}
    case $card in
      *.woke) card=${card%.woke} ;;
      *.pulls) card=${card%.pulls} ;;
      *.*) continue ;;
    esac
    space=${f%/*} space=${space##*/}
    case $'\n'$waiting$'\n' in *$'\n'"$space$sep$card"$'\n'*) ;; *) rm -f "$f" ;; esac
  done
  [ -n "$waiting" ] || rm -f "$ENT_HOME/merges/.alive" "$ENT_HOME/merges/.gh"
  rmdir "$ENT_HOME"/merges/*/ "$ENT_HOME/merges" 2>/dev/null || true
}

# --- the catch-up -----------------------------------------------------------

# How old the watch's last catch-up is, in seconds, when it runs the next.
READY_EVERY=1800

# Whether the watch's catch-up is due: its last one began READY_EVERY seconds
# ago or more, or none has, as merges/.ready says, and there is something for
# it to do. There is nothing to do with the chain off, with no Linear key
# saved, or with no space that has a Linear team. Nor without gh or jq: the
# watch stops before its catch-up without either, so a wake would start it
# every minute for nothing. A note that cannot be read, or that is from the
# future, as after the clock was set back, is no note.
ready_due() {
  local at='' now d
  { read -r at < "$ENT_HOME/merges/.ready"; } 2>/dev/null || at=''
  case $at in
    '' | *[!0-9]* | 0?* | ????????????*) ;;
    *)
      now=$(date +%s)
      [ "$at" -gt "$now" ] || [ $((now - at)) -ge "$READY_EVERY" ] || return 1
      ;;
  esac
  [ -n "${LINEAR_API_KEY:-}" ] || return 1
  command -v gh >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || return 1
  settings_load 2>/dev/null && [ "$SET_CHAIN" = true ] || return 1
  for d in "$SPACES"/*/; do
    [ -d "$d" ] || continue
    [ -z "$(space_teams "${d%/}" 2>/dev/null)" ] || return 0
  done
  return 1
}

# The watch's catch-up: for every space that has a Linear team, start each
# card that waits and is ready, as `task ready <space>` does (ready_cards in
# chain.sh), but for a card whose team more than one space lists. It notes
# when it began in merges/.ready first, so that a catch-up Linear cannot
# answer is tried again in READY_EVERY seconds and not at every pass. What
# each space's cards came to is said, a line each, and nothing is recorded:
# a card that starts records its own start.
ready_pass() {
  local d name dir
  merges_write .ready "$(date +%s)"
  for d in "$SPACES"/*/; do
    [ -d "$d" ] || continue
    d=${d%/}
    name=${d##*/}
    [ -n "$(space_teams "$d" 2>/dev/null)" ] || continue
    dir=$(space_dir "$name" 2>/dev/null) || continue
    say "Looking for the cards of '$name' that are ready to start"
    # In a shell of its own: it stops, as die does, when Linear cannot be asked.
    (ready_cards "$name" "$dir" watch) || true
  done
  return 0
}

# What a check of a card's pull requests saw, as MERGES_SAW, for the card's
# file: closed and the URL of each closed without merging, as a closed one
# comes first; else conflict and each in conflict; else failed and why
# GitHub could not be asked about one; else ready when every pull request of
# the card is open and ready to merge, as GitHub said of each (GITHUB_READ),
# or open while one is open and that does not hold, as when another has
# merged; else merged once all have, or none when the card has none. It is
# none too for a card the pass did not check, as one whose task is not on
# this machine.
#   merges_saw <the check's lines>
MERGES_SAW=none
merges_saw() {
  local state url closed='' conflict=''
  while read -r state url; do
    case $state in
      closed) closed=${closed:+$closed }$url ;;
      conflict) conflict=${conflict:+$conflict }$url ;;
    esac
  done < "$1"
  if [ -n "$closed" ]; then MERGES_SAW="closed $closed"
  elif [ -n "$conflict" ]; then MERGES_SAW="conflict $conflict"
  elif [ "$CHECK_FAILED" -gt 0 ]; then MERGES_SAW="failed $(plain_note "$CHECK_WHY")"
  elif [ "$CHECK_OPEN" -gt 0 ] && [ "$CHECK_READY" = "$CHECK_OPEN" ] && [ "$CHECK_MERGED" = 0 ]; then MERGES_SAW=ready
  elif [ "$CHECK_OPEN" -gt 0 ]; then MERGES_SAW=open
  elif [ "$CHECK_MERGED" -gt 0 ]; then MERGES_SAW=merged
  else MERGES_SAW=none
  fi
}

# Write a file for `task log` and `status` in the merges folder: the line
# given, written whole, so that neither ever reads half of it.
#   merges_write <the file, under merges/> <line>
merges_write() {
  local f=$ENT_HOME/merges/$1
  mkdir -p "${f%/*}" && printf '%s\n' "$2" > "$f.new" && mv -f "$f.new" "$f" ||
    say "could not write $f, so task log and status may not say what ocnus's watch saw"
}

# A pull request's URL as its repo and number: acme/api#7. Anything else is
# left as it is.
#   pull_name <URL>
PULL_NAME=''
pull_name() {
  local re='^https?://[^/]+/([^/]+)/([^/]+)/pull/([0-9]+)'
  if [[ $1 =~ $re ]]; then
    PULL_NAME="${BASH_REMATCH[1]}/${BASH_REMATCH[2]}#${BASH_REMATCH[3]}"
  else
    PULL_NAME=$1
  fi
}

# What `task log` reads once a run: the time now, and whether herdr-core
# answers, each read only once some card needs it.
MERGES_NOW='' MERGES_CORE=''

# What can see the pull requests of a card whose latest hand-off is pr
# needs-human, for `task log` (card_agent), from what ocnus's watch left
# (merges_tidy) and what runs. It reads and changes nothing else. MERGES_SEEN
# is:
#   ''                 ocnus's watch is watching them, or nothing is
#                      known: it ran a pass within MERGES_FRESH seconds and
#                      saw them ready, open, merged or none, or has not seen
#                      the card in that time
#   closed, conflict   ocnus's watch is running and, within MERGES_FRESH
#                      seconds, saw one closed without merging or in
#                      conflict: MERGES_PULLS are their URLs, a space between
#   unwatched          nothing can watch them: MERGES_WHY says why. Herdr's
#                      hc is not installed, herdr-core is not running,
#                      ocnus's watch has not begun a pass within
#                      MERGES_FRESH seconds, or GitHub could not be asked, as
#                      its last pass saw
# MERGES_READY is 1 when ocnus's watch is running and, within MERGES_FRESH
# seconds, saw every pull request of the card open and ready to merge, and 0
# otherwise. Whether an agent runs to be woken is card_agent's to say.
#   merges_seen <space> <card ID, in upper case>
MERGES_FRESH=$((3 * MERGES_PAUSE))
MERGES_SEEN='' MERGES_PULLS='' MERGES_WHY='' MERGES_READY=0
merges_seen() {
  local space=$1 card=$2 at what rest
  MERGES_SEEN='' MERGES_PULLS='' MERGES_WHY='' MERGES_READY=0
  MERGES_SEEN=unwatched
  have_hc || { MERGES_WHY="Herdr's hc not installed"; return 0; }
  if [ -z "$MERGES_CORE" ]; then
    if hc_cmd server status --json >/dev/null 2>&1; then MERGES_CORE=up; else MERGES_CORE=down; fi
  fi
  [ "$MERGES_CORE" = up ] || { MERGES_WHY='herdr-core not running'; return 0; }
  [ -n "$MERGES_NOW" ] || MERGES_NOW=$(date +%s)
  # A file that is not there leaves the time empty, which is not fresh.
  at=''
  { read -r at < "$ENT_HOME/merges/.alive"; } 2>/dev/null || true
  merges_fresh "$at" || { MERGES_WHY="ocnus's watch not running"; return 0; }
  MERGES_SEEN=''
  at='' what='' rest=''
  { read -r at what rest < "$ENT_HOME/merges/$space/$card"; } 2>/dev/null || true
  merges_fresh "$at" || return 0
  rest=${rest//[[:cntrl:]]/ }
  case $what in
    closed | conflict) [ -z "$rest" ] || MERGES_SEEN=$what MERGES_PULLS=$rest ;;
    failed) MERGES_SEEN=unwatched MERGES_WHY=${rest:-gh failed} ;;
    ready) MERGES_READY=1 ;;
  esac
}

# Whether a time in seconds, as the watch writes it, is less than
# MERGES_FRESH seconds before MERGES_NOW.
#   merges_fresh <time>
merges_fresh() {
  case $1 in '' | *[!0-9]*) return 1 ;; esac
  [ $((MERGES_NOW - $1)) -lt "$MERGES_FRESH" ]
}

# What `ocnus status` says of ocnus's watch on the merges, under a
# heading of its own, as status prints its lines: one for the watch, one for
# what its last pass found of gh when that needs saying, and last one for the
# launchd agent that brings the watch back after a restart (merges_launchd
# state). It reads what the watch leaves, as merges_seen does for `task log`,
# and the store, and starts nothing: no terminal, no herdr-core, no launchd
# agent and no wake, so that a worktree's copy may run it. Its exit code is
# the number of problems it printed. The watch is:
#   running      it began a pass within MERGES_FRESH seconds, and herdr-core
#                runs: how long ago, and how many cards wait on their merge
#   not running  with no card waiting on its merge, which is in order
#   a problem    with cards waiting, and neither: ocnus update wakes it,
#                once herdr-core runs, which an update never starts
# While cards wait, a last pass within MERGES_FRESH seconds that found gh
# needing a sign-in is a problem, and one that could not ask GitHub for
# another reason is a note: it asks again each minute.
#   merges_status <herdr-core, as status found it: up, down, or none when Herdr is not installed>
merges_status() {
  local core=$1 waiting='' line n=0 cards at='' ago how words problems=0
  say "Watch on the merges: $MERGES_TERMINAL, in herdr-core"
  if have_sqlite && ! waiting=$(merges_waiting); then
    printf '  %-10s %s\n' note "the hand-offs in $STORE could not be read, so which cards wait on their merge is not known"
    waiting=''
  fi
  while IFS= read -r line; do [ -z "$line" ] || n=$((n + 1)); done <<< "$waiting"
  case $n in
    0) cards='no card waits on its merge' ;;
    1) cards='1 card waits on its merge' ;;
    *) cards="$n cards wait on their merge" ;;
  esac
  MERGES_NOW=$(date +%s)
  { read -r at < "$ENT_HOME/merges/.alive"; } 2>/dev/null || at=''
  if [ "$core" = up ] && merges_fresh "$at"; then
    ago=$((MERGES_NOW - at))
    [ "$ago" -ge 0 ] || ago=0
    took_text "$ago"
    printf '  %-10s %s\n' watch "running: its last pass began $TOOK ago, and $cards"
  elif [ "$n" = 0 ]; then
    printf '  %-10s %s\n' watch "not running; $cards, so nothing needs it"
  else
    problems=$((problems + 1))
    case $core in
      down) line="the watch is not running, and $cards. It runs in herdr-core, which is not running, and an update never starts it. Start it with: hc server start, then run: ocnus update" ;;
      none) line="the watch is not running, and $cards. It runs in herdr-core, and Herdr is not installed. Install it, then run: ocnus update" ;;
      *)
        case $at in
          '' | *[!0-9]*) line="the watch is not running, and $cards. Run: ocnus update" ;;
          *)
            took_text $((MERGES_NOW - at))
            line="the watch has not begun a pass for $TOOK, and $cards. Run: ocnus update"
            ;;
        esac
        ;;
    esac
    printf '  %-10s %s\n' problem "$line"
  fi
  if [ "$n" -gt 0 ]; then
    at='' how='' words=''
    { read -r at how words < "$ENT_HOME/merges/.gh"; } 2>/dev/null || at=''
    if merges_fresh "$at"; then
      words=${words//[[:cntrl:]]/ }
      if [ "$how" = sign-in ]; then
        problems=$((problems + 1))
        printf '  %-10s %s\n' problem "gh needs signing in to GitHub, so the watch cannot see the pull requests of the cards that wait on their merge${words:+ ($words)}. Sign in with: gh auth login"
      else
        printf '  %-10s %s\n' note "the watch's last pass could not ask GitHub${words:+ ($words)}, and it asks again each minute"
      fi
    fi
  fi
  case $(merges_launchd state) in
    written) printf '  %-10s %s\n' launchd "written: $MERGES_PLIST" ;;
    none) printf '  %-10s %s\n' note "launchctl is not on this machine, so the watch does not come back after a restart on its own" ;;
    missing)
      problems=$((problems + 1))
      printf '  %-10s %s\n' problem "the launchd agent that brings the watch back after a restart is missing: $MERGES_PLIST. Run: ocnus update"
      ;;
    *)
      problems=$((problems + 1))
      printf '  %-10s %s\n' problem "the launchd agent that brings the watch back after a restart is out of date: $MERGES_PLIST. Run: ocnus update"
      ;;
  esac
  return "$problems"
}

# Whether the card's agent has seen the pull request so itself: since the
# card's latest hand-off of another step, it recorded the pr step's answer
# naming that state and that pull request, as sdlc-pr does when this watch
# has woken it, and as it did before when its own watch ended with 3 or 4.
# It is bringing it up to date then, or asking the human about it.
#   agent_saw <space> <card ID, in upper case> <closed|conflict> <the pull request's URL>
agent_saw() {
  local s c said answers answer
  s=$(sql_str "$1") c=$(sql_str "$2")
  case $3 in closed) said='closed on GitHub' ;; *) said='in conflict on GitHub' ;; esac
  answers=$(store "$STORE" "select coalesce(answer, '') from handoffs
    where space = $s and card = $c and step = 'pr' and status = 'answered'
      and id > coalesce((select max(id) from handoffs where space = $s and card = $c and step <> 'pr'), 0);") ||
    return 1
  while IFS= read -r answer; do
    case $answer in "$said, "*"$4") return 0 ;; esac
  done <<< "$answers"
  return 1
}

# The first terminal of the card's task tab, as card_seen found them, that
# terminal_doing says is one of the words given.
#   wake_terminal <the card in lower case> <word>...
wake_terminal() {
  local low=$1 sep=$'\x1f' name terms t doing
  shift
  while IFS=$sep read -r name terms; do
    case $name in "$low" | "$low"-*) ;; *) continue ;; esac
    for t in $terms; do
      doing=$(terminal_doing "$t")
      case " $* " in *" $doing "*) printf '%s\n' "$t"; return 0 ;; esac
    done
  done <<< "$AGENT_TABS"
  return 1
}

# Wake a card's agent for a pull request closed without merging, or in
# conflict with its default branch: it is told what was seen, and to bring
# it up to date or to ask the human whether to stop, as sdlc-pr says. A
# closed one comes first: while one is closed, the human is asked about it
# before any conflict. It wakes the agent for the first one it has not woken
# it for already (.woke) and that the agent has not seen itself (agent_saw),
# by what card_seen finds in the task's tab:
#   idle or done  its turn has ended: the message is sent to it, as if typed
#   none          the agent has exited, and the tab's own shell is in the
#                 foreground: it is started again there with `task build
#                 --continue` and the message. The shell is in the task's
#                 folder, where `task build` runs.
#   anything else busy, not known, or the tab closed: nothing this pass
# A wake is noted in the .woke file only once hc has taken it, so that a send
# hc refuses is made again at the next pass. It records and pushes nothing.
#   merge_wake_agent <space> <card ID, in upper case> <the check's lines> <the card's .woke file>
merge_wake_agent() {
  local space=$1 card=$2 check=$3 woke=$4 want=closed state url target='' low t msg text how
  [ "$CHECK_CLOSED" -gt 0 ] || want=conflict
  while read -r state url; do
    [ "$state" = "$want" ] && [ -n "$url" ] || continue
    ! grep -qxF "$state $url" "$woke" 2>/dev/null || continue
    ! agent_saw "$space" "$card" "$state" "$url" || continue
    target=$url
    break
  done < "$check"
  [ -n "$target" ] && [ "$AGENTS_ON" = 1 ] || return 0
  low=$(printf '%s' "$card" | tr '[:upper:]' '[:lower:]')
  card_seen "$card" "$low" pr
  case $AGENT_SEEN in
    idle | done) t=$(wake_terminal "$low" idle done) || return 0 ;;
    none) t=$(wake_terminal "$low" none) || return 0 ;;
    *) return 0 ;;
  esac
  if [ "$want" = closed ]; then
    msg="ocnus-merges: $target was closed without merging. Ask the human whether to stop, as sdlc-pr says."
  else
    msg="ocnus-merges: $target is in conflict with its default branch. Bring it up to date, as sdlc-pr says."
  fi
  text=$msg how="told in $t"
  [ "$AGENT_SEEN" != none ] || {
    text="ocnus task build $space $card --continue $(sh_quote "$msg")"
    how="started again in $t with claude --continue"
  }
  if ! hc_cmd send "$t" "$text" >/dev/null 2>&1; then
    say "$card in '$space': could not wake its agent in $t for $target; trying again at the next pass"
    return 0
  fi
  mkdir -p "${woke%/*}" && printf '%s %s\n' "$want" "$target" >> "$woke" ||
    say "could not note in $woke that $card's agent was woken for $target"
  case $want in
    closed) say "$card in '$space': $target was closed without merging, so its agent is $how" ;;
    *) say "$card in '$space': $target is in conflict, so its agent is $how" ;;
  esac
}

# What GitHub said of a card's pull requests, from the card's lines of
# github_pulls: a line for each pull request, merged, open, closed or
# conflict, then its URL, and the CHECK_* counts. An open one that GitHub
# called ready is open here too, and is counted in CHECK_READY as well. A
# branch with no pull request is skipped, since the work
# did not change that repo. One that GitHub could not be asked about is
# counted in CHECK_FAILED, with the first why in CHECK_WHY, and said on
# stderr; CHECK_SIGN_IN is 1 for it when gh needs signing in.
#   merges_pulls <the card's lines of github_pulls>
merges_pulls() {
  local key state rest
  CHECK_OPEN=0 CHECK_CLOSED=0 CHECK_MERGED=0 CHECK_CONFLICT=0 CHECK_FAILED=0
  CHECK_READY=0 CHECK_SIGN_IN=0 CHECK_WHY=''
  while read -r key state rest; do
    case $state in
      merged) CHECK_MERGED=$((CHECK_MERGED + 1)); say "merged $rest" ;;
      closed) CHECK_CLOSED=$((CHECK_CLOSED + 1)); say "closed $rest" ;;
      conflict) CHECK_CONFLICT=$((CHECK_CONFLICT + 1)); say "conflict $rest" ;;
      open) CHECK_OPEN=$((CHECK_OPEN + 1)); say "open $rest" ;;
      ready) CHECK_OPEN=$((CHECK_OPEN + 1)); CHECK_READY=$((CHECK_READY + 1)); say "open $rest" ;;
      none) ;;
      *)
        CHECK_FAILED=$((CHECK_FAILED + 1))
        [ -n "$CHECK_WHY" ] || CHECK_WHY=$rest
        [ "$GITHUB_SIGN_IN" = 0 ] || CHECK_SIGN_IN=1
        printf 'ocnus: could not ask GitHub for the pull request of %s. Trying again at the next pass.\n' "$rest" >&2
        ;;
    esac
  done < "$1"
}

# One card's turn in a pass, once GitHub has been asked about every card:
# record its merge when every pull request has merged and its agent is not
# busy, wake its agent when one is closed or in conflict, or leave it for a
# later pass. A card with no lines of github_pulls is one that GitHub was not
# asked about, as one with no task on this machine. MERGES_SAW is what it
# saw, for the card's file.
#   merges_check <space> <card> <the card's lines of github_pulls> <a folder for its check>
merges_check() {
  local space=$1 card=$2 pulls=$3 scratch=$4 low state url urls='' woke
  MERGES_SAW=none
  woke=$(woke_file "$space" "$card")
  [ -s "$pulls" ] || return 0
  merges_pulls "$pulls" > "$scratch/check"
  merges_saw "$scratch/check"
  # The pull requests seen, for `task asks`.
  [ ! -s "$scratch/check" ] || merges_write "$space/$card.pulls" "$(cat "$scratch/check")"
  woke_keep "$woke" "$scratch/check"
  if [ "$CHECK_CLOSED" -gt 0 ] || [ "$CHECK_CONFLICT" -gt 0 ]; then
    merge_wake_agent "$space" "$card" "$scratch/check" "$woke"
    return 0
  fi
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

# ocnus's watch on the merges: `task merges`, which merges_wake starts in
# its terminal. A pass asks GitHub about the pull requests of every card that
# waits on its merge, in one call (github_pulls), then checks each card in
# turn; then it sleeps a minute and runs itself again, until no card waits.
# Before that, a pass runs the chain's catch-up when one is due (ready_pass).
# With --wake it only wakes the watch, as the launchd agent has it do every
# minute (merges_wake), and says nothing.
task_merges() {
  local once=0
  [ "$#" -le 1 ] || die "$MERGES_USAGE"
  case ${1:-} in
    --once) once=1 ;;
    --wake) merges_wake; return 0 ;;
    '') ;;
    *) die "$MERGES_USAGE" ;;
  esac
  have_sqlite || die "$SQLITE is not installed, so no hand-offs are recorded on this machine."
  command -v gh >/dev/null 2>&1 ||
    die "gh is not installed, so GitHub cannot be asked about the pull requests. Install it (https://cli.github.com), sign in with: gh auth login"
  command -v jq >/dev/null 2>&1 || die "jq is not installed, so GitHub's answers cannot be read. Install it."
  trap 'exit 0' HUP TERM

  local waiting
  waiting=$(merges_waiting) || die "could not read the hand-offs in $STORE. It may not be ocnus's store."
  merges_tidy "$waiting"
  # The catch-up, when one is due, whether or not a card waits on its merge.
  ! ready_due || ready_pass
  [ -n "$waiting" ] || return 0
  merges_write .alive "$(date +%s)"

  local scratch sep=$'\x1f' space card last='' dir='' tdir i j how spaces=() cards=() dirs=()
  scratch=$(mktemp -d) || die "could not make a folder for GitHub's answers."
  # shellcheck disable=SC2064
  trap "rm -rf $(sh_quote "$scratch")" EXIT
  # The branch of each worktree of each card's task, a line each, keyed by
  # the card's place in the pass, for the one call to GitHub. A card with no
  # task here is passed over.
  : > "$scratch/branches"
  while IFS=$sep read -r space card; do
    [ -n "$card" ] || continue
    if [ "$space" != "$last" ]; then
      last=$space dir=''
      [ ! -d "$SPACES/$space" ] || dir=$(cd -P "$SPACES/$space" && pwd) || dir=''
    fi
    i=${#cards[@]}
    spaces+=("$space") cards+=("$card") dirs+=("$dir")
    [ -n "$dir" ] || continue
    tdir=$(task_folder "$dir" "$card" 2>/dev/null) || continue
    task_worktrees "$dir" "$tdir" "$card" || continue
    for ((j = 0; j < ${#TASK_WTS[@]}; j++)); do
      printf '%s\n' "$i$sep${TASK_WTS[j]}$sep${TASK_BRANCHES[j]}" >> "$scratch/branches"
    done
  done <<< "$waiting"
  : > "$scratch/pulls"
  GITHUB_SIGN_IN=0 GITHUB_CALL_WHY=''
  if [ -s "$scratch/branches" ]; then
    github_pulls "$scratch" < "$scratch/branches" > "$scratch/pulls"
    [ "$GITHUB_SIGN_IN" = 0 ] ||
      say "ocnus: gh needs signing in to GitHub: it is signed out, or GitHub refused its token, so no card's pull requests can be seen. Sign in with: gh auth login" >&2
  fi
  # What the call found of gh, for status: left while a call fails as a
  # whole, and gone once one works or none is made.
  if [ -n "$GITHUB_CALL_WHY" ]; then
    how=failed
    [ "$GITHUB_SIGN_IN" = 0 ] || how=sign-in
    merges_write .gh "$(date +%s) $how $(plain_note "$GITHUB_CALL_WHY")"
  else
    rm -f "$ENT_HOME/merges/.gh"
  fi
  last=''
  for ((i = 0; i < ${#cards[@]}; i++)); do
    space=${spaces[i]} card=${cards[i]} dir=${dirs[i]}
    [ -n "$dir" ] || continue
    # The space's tabs, read once for its cards.
    [ "$space" = "$last" ] || { last=$space; agents_read "$space" "$dir"; }
    grep "^$i " "$scratch/pulls" > "$scratch/card" || true
    merges_check "$space" "$card" "$scratch/card" "$scratch" || true
    merges_write "$space/$card" "$(date +%s) $MERGES_SAW"
  done
  rm -rf "$scratch"
  trap - EXIT
  [ "$once" = 0 ] || return 0
  sleep "$MERGES_PAUSE" || exit 0
  exec "$REPO/cli/ocnus" task merges
}
