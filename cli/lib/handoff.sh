# Hand-offs: how each step of a task ended, recorded on this machine. Sourced
# by cli/ocnus.

# A step of the lifecycle ends with a handoff block: which step it was, how it
# ended and what comes next. An agent runs `task handoff` with the block on
# stdin each time a step ends or pauses. The rules for a block are here, once;
# the skills only say to run the command.

# The store: one SQLite file beside the spaces, so it is never published and
# an npm reinstall does not delete it.
STORE=$ENT_HOME/ocnus.db
# The command that reads and writes it: one word, a command on PATH.
SQLITE=${OCNUS_SQLITE:-sqlite3}

# The lines a block can have, in the order they are printed. approved is on
# breakdown's done block with start next alone, as `approved: setting`, when
# the setting approved the card with the breakdown approval off (approval.sh),
# so that the log can tell it from the human's approval, which is their
# answered row.
HANDOFF_KEYS='step status next summary flags approved question options answer reason'
# The steps a block can name as its step or as what comes next. start is the
# step after breakdown: `ocnus task start`, which records its own row as
# start (record_start). Breakdown hands on to it once the human approves the
# card, or the setting does, but it is only ever what comes next in a block, since it is a command
# that records its own row, not a skill: the write-up agent runs it, or the
# chain does once it has held a card for a card that blocks it (chain.sh). A review that finds the work done hands on to pr, the step that pushes
# the task's branch, opens its pull requests and waits for the human to merge
# them. merged is where a card ends: pr hands on to it once every pull request
# has merged. It too is only ever what comes next, since nothing runs after it.
HANDOFF_STEPS='define plan breakdown start build review pr merged'
# A block is a summary. A line longer than this is not one, and a very long
# line is slow to check and too big to hand to sqlite3 as an argument.
HANDOFF_LINE_MAX=2000

HANDOFF_USAGE="Usage: ocnus task handoff <space> <card>, with the block on stdin:

ocnus task handoff <space> <card> <<'EOF'
step: define
status: done
next: plan
summary: One to three sentences on what was done.
EOF

status is done (needs next and summary, may have flags), needs-human (needs
question and options, may have summary), answered (needs answer: what the
human replied to a needs-human hand-off) or failed (needs reason). step and
next are one of: $HANDOFF_STEPS.
start and merged are only ever next: \`ocnus task start\` records start,
and merged is where a card ends. approved: setting goes on breakdown's done
block with next: start alone, when the setting approved the card, and is
refused while the breakdown approval is on: the human approves the card then.
Every value goes on one line."

have_sqlite() { command -v "$SQLITE" >/dev/null 2>&1; }

# Run one statement against the store.
# -init /dev/null: a person's own ~/.sqliterc must not change how answers are
# printed. .timeout: wait for another task's write to finish, not fail at once.
# -readonly in a worktree's copy that was not asked to act on the machine
# (guard.sh), so that nothing it runs can change the store, by mistake or not.
store() {
  local ro=()
  [ "$GUARDED" != 1 ] || ro=(-readonly)
  "$SQLITE" -init /dev/null -batch -cmd '.timeout 5000' ${ro[@]+"${ro[@]}"} "$@" 2>/dev/null
}

# Print a value as an SQL string literal, or NULL when it is empty. Doubling
# the quote is SQLite's only escape, and no value holds a newline, so nothing
# in a value can end the literal or start a sqlite3 dot-command.
# LC_ALL=C: sed must not give up on text that is not valid in this locale.
sql_str() {
  [ -n "$1" ] || { printf 'NULL'; return; }
  printf "'%s'" "$(printf '%s' "$1" | LC_ALL=C sed "s/'/''/g")"
}

# Whether the store's table has the approved column. A store made before the
# approved line has none, until a hand-off is recorded in it.
store_has_approved() {
  [ "$(store "$STORE" "select count(*) from pragma_table_info('handoffs') where name = 'approved';")" = 1 ]
}

# Make the store if this is its first use, and give a store made before the
# approved line its column. Two hand-offs at once may both find it missing:
# when adding it fails, it is there all the same if the other added it.
store_ready() {
  mkdir -p "$ENT_HOME"
  store "$STORE" 'create table if not exists handoffs (
    id integer primary key, at text not null, space text not null,
    card text not null, step text not null, status text not null,
    next text, summary text, flags text, question text, options text,
    answer text, reason text, approved text);' || return 1
  store_has_approved ||
    store "$STORE" 'alter table handoffs add column approved text;' ||
    store_has_approved
}

# Record one hand-off, timed now in UTC, and print the new row's id, read in
# the same call so that it is this row's and not another task's. With
# --unless-merged, as `task handoff` records a block, nothing is recorded
# when the card's latest row is its merge, done with merged next, and it
# prints merged in place of an id. The check is in the insert itself, so
# nothing can record between them. `task new` and `task start` record their
# rows without it: `task new` starts a new run of the card.
#   store_handoff [--unless-merged] <space> <card> <step> <status> <next> <summary> <flags> <question> <options> <answer> <reason> <approved>
store_handoff() {
  local at values='' v guard=1
  if [ "$1" = --unless-merged ]; then
    shift
    guard="coalesce((select status = 'done' and next = 'merged' from handoffs
      where space = $(sql_str "$1") and card = $(sql_str "$2") order by id desc limit 1), 0) = 0"
  fi
  at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  for v in "$at" "$@"; do values="$values${values:+, }$(sql_str "$v")"; done
  store "$STORE" "insert into handoffs
    (at, space, card, step, status, next, summary, flags, question, options, answer, reason, approved)
    select $values where $guard;
    select case when changes() = 1 then last_insert_rowid() else 'merged' end;"
}

# A note made one plain line for the store. The log reads a row a line at a
# time and prints it to a terminal, so each control character in it, such as
# a newline or an escape from Linear's text, becomes a space.
plain_note() { printf '%s' "${1//[[:cntrl:]]/ }"; }

# Note that work on a card has begun, so the first step's length can be read
# from the store. `task new` records a `new` row, which starts a run of the
# card, with define next. `task start` records a `start` row, with build next:
# it starts no run, so the write-up and the build are one run of the card. Its
# flags are the notes it printed that still need the human, so that `task log`
# shows them under the row; with none, it has no flags.
# Neither command is ever failed by it: it only says when it could not record.
#   record_start <space> <card> [start [<flags>]]
record_start() {
  local step=new next=define
  [ "${3:-}" != start ] || step=start next=build
  if ! have_sqlite; then
    say "  note      $SQLITE is not installed, so hand-offs are not recorded"
    return 0
  fi
  { store_ready && store_handoff "$1" "$2" "$step" done "$next" '' "$(plain_note "${4:-}")" '' '' '' '' '' >/dev/null; } ||
    say "  note      could not record the start in $STORE"
}

# Is $1 one of the words in $2? A value with a space in it never is, so
# "define plan" does not pass as a step.
in_list() {
  case $1 in '' | *[[:space:]]*) return 1 ;; esac
  case " $2 " in *" $1 "*) return 0 ;; *) return 1 ;; esac
}

# Is there a space folder with exactly this name? On a Mac the folder demo
# also answers to Demo, and a hand-off recorded as Demo would never show in
# demo's log.
space_named() {
  local d
  for d in "$SPACES"/*/; do
    d=${d%/}
    [ "${d##*/}" != "$1" ] || return 0
  done
  return 1
}

# Check a card ID as the task commands take it, and print it in its usual
# upper-case form.
handoff_card() {
  local name=$1 card=$2 what=$3
  [ -n "$card" ] || die "which card? Usage: ocnus task $what $name <card>, like: ocnus task $what $name ABC-122"
  [[ $card =~ $CARD_RE ]] || die "'$card' is not a card ID like ABC-122."
  printf '%s' "$card" | tr '[:lower:]' '[:upper:]'
}

# Read a handoff block on stdin, refuse one that breaks the rules, record it
# and print it back with its lines in the usual order.
task_handoff() {
  local name=${1:-} card=${2:-}
  [ -n "$name" ] || die "$HANDOFF_USAGE"
  # Not space_dir: its advice is to make the space, which is not for an
  # agent to do in the middle of a step.
  space_named "$name" ||
    die "there is no ocnus space called '$name', so the hand-off was not recorded. Write the block in your message instead."
  card=$(handoff_card "$name" "$card" handoff) || exit 1
  [ "$#" -le 2 ] || die "$HANDOFF_USAGE"
  [ ! -t 0 ] || die "$HANDOFF_USAGE"

  local step='' status='' next='' summary='' flags='' approved='' question='' options='' answer='' reason=''
  local line key value n=0 seen=' '
  local re='^[[:space:]]*([a-z]+):[[:space:]]*(.*)$' blank='^[[:space:]]*$' hint='^<.*>$'
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    [ "${#line}" -le "$HANDOFF_LINE_MAX" ] ||
      die "line $n of the block is ${#line} characters long. A block is a summary: keep each line under $HANDOFF_LINE_MAX characters."
    line=${line%$'\r'}
    [[ $line =~ $blank ]] && continue
    [[ $line =~ $re ]] ||
      die "line $n of the block is not 'key: value'. Every value goes on one line."
    key=${BASH_REMATCH[1]} value=${BASH_REMATCH[2]}
    # Drop spaces after the value.
    value=${value%"${value##*[![:space:]]}"}
    # The line was called phase before it was called step.
    [ "$key" != phase ] ||
      die "a block names its step in a 'step:' line, not 'phase:': write 'step:' in its place."
    in_list "$key" "$HANDOFF_KEYS" ||
      die "a handoff block has no '$key:' line. Its lines are: $HANDOFF_KEYS."
    ! in_list "$key" "$seen" || die "the block has '$key:' twice."
    seen="$seen$key "
    [ -n "$value" ] || die "'$key:' is empty. Leave the line out when there is nothing to say."
    case $value in *[[:cntrl:]]*) die "'$key:' has a tab or another control character in it. Use plain text on one line." ;; esac
    ! [[ $value =~ $hint ]] ||
      die "'$key:' still holds a placeholder in angle brackets. Write what happened, or leave the line out."
    printf -v "$key" '%s' "$value"
  done
  [ "$seen" != ' ' ] || die "there is no block on stdin. $HANDOFF_USAGE"

  [ -n "$step" ] || die "the block has no 'step:' line, the step that is handing off."
  in_list "$step" "$HANDOFF_STEPS" || die "'$step' is not a step. The steps are: $HANDOFF_STEPS."
  [ "$step" != merged ] ||
    die "'merged' is where a card ends, so it can only come next. The step that hands on to it is pr."
  [ "$step" != start ] ||
    die "'start' is recorded by \`ocnus task start\`, so it can only come next. The step that hands on to it is breakdown."
  [ -n "$status" ] || die "the block has no 'status:' line. Use done, needs-human, answered or failed."
  local need allow
  case $status in
    done) need='next summary' allow='flags' ;;
    needs-human) need='question options' allow='summary' ;;
    answered) need='answer' allow='' ;;
    failed) need='reason' allow='' ;;
    *) die "'$status' is not a status. Use done, needs-human, answered or failed." ;;
  esac
  for key in $need; do
    [ -n "${!key}" ] || die "a hand-off with status $status needs a '$key:' line."
  done
  for key in next summary flags question options answer reason; do
    [ -z "${!key}" ] || in_list "$key" "$need $allow" ||
      die "a hand-off with status $status has no '$key:' line. Take it out."
  done
  [ -z "$next" ] || in_list "$next" "$HANDOFF_STEPS" ||
    die "'$next' is not a step that can come next. The steps are: $HANDOFF_STEPS."
  # The setting approves a card only at breakdown's approval, and only while
  # the breakdown approval is off, as the settings file says now. When the
  # file cannot be read the approval may be on, so it is refused then too.
  if [ -n "$approved" ]; then
    [ "$step $status $next" = 'breakdown done start' ] ||
      die "'approved:' goes only on breakdown's done block with next: start, when the setting approved the card. The setting approves nothing else, and the human approves the card at breakdown: take the line out. Nothing was recorded."
    [ "$approved" = setting ] ||
      die "'approved:' can only be 'setting', for a card the setting approved with the breakdown approval off. When the human approves the card, their answer is the approval: take the line out. Nothing was recorded."
    settings_load ||
      die "the breakdown approval cannot be read, so the setting cannot approve the card: the human approves the card then. Ask them, with the 'approved:' line out. Nothing was recorded. $SETTINGS_WHY"
    [ "$SET_APPROVAL_BREAKDOWN" = false ] ||
      die "the breakdown approval is on, so the setting cannot approve the card: the human approves the card then. Ask them, with the 'approved:' line out. Nothing was recorded."
  fi

  have_sqlite ||
    die "$SQLITE is not installed, so the hand-off was not recorded. Write the block in your message instead."
  local id
  { store_ready && id=$(store_handoff --unless-merged "$name" "$card" "$step" "$status" "$next" "$summary" "$flags" "$question" "$options" "$answer" "$reason" "$approved"); } ||
    die "the hand-off was not recorded: could not write to $STORE. Write the block in your message instead."
  # Once every pull request for the card has merged and that is recorded, by
  # ocnus's watch on the merges (merges.sh) or by a hand-off, the card's
  # run is over: a second record of the merge, or anything after it, would
  # make the log say it twice.
  [ "$id" != merged ] ||
    die "$card's merge is recorded already, so this hand-off was not recorded. Every pull request for $card has merged, and task log shows $card as merged, so there is nothing more to record for it."
  for key in $HANDOFF_KEYS; do
    [ -z "${!key}" ] || printf '%s: %s\n' "$key" "${!key}"
  done
  # The card moves in Linear at two hand-offs. The hand-off is recorded by
  # now, so a card that cannot be moved is a note, never a failure. It goes to
  # stderr, so that stdout is the block as it was recorded.
  #   - The human has approved the card, and its sub-issues exist when it was
  #     sliced: sdlc-breakdown records this only then. The card, and each of
  #     its sub-issues, moves to its team's first not-started status. Each
  #     card that was not moved is added to the row's flags too, after any the
  #     agent gave, so that `task log` shows it under the row once the tab
  #     that said so has gone.
  #   - Every pull request for the card has merged, so its work is finished.
  #     Whatever records the merge, ocnus's watch on the merges or a
  #     hand-off, moves the card to Done, and a slice's parent once its
  #     slices are closed, and archives what is closed (merge_linear).
  if [ "$status" = done ] && [ "$step" = breakdown ] && [ "$next" = start ]; then
    local moves kept=''
    moves=$(linear_move_note "$card" approved) || true
    [ -z "$moves" ] || printf '%s\n' "$moves" >&2
    while IFS= read -r line; do
      [[ $line =~ $NOT_MOVED_RE ]] || continue
      kept=${kept:+$kept; }$(plain_note "$line")
    done <<< "$moves"
    # The id is this row's, from sqlite3 itself; anything else is not used.
    case $id in '' | *[!0-9]*) kept='' ;; esac
    [ -z "$kept" ] ||
      store "$STORE" "update handoffs set flags = coalesce(flags || '; ', '') || $(sql_str "$kept") where id = $id;" ||
      printf 'could not add to the hand-off which cards were not moved, so task log does not show them\n' >&2
  elif [ "$status" = done ] && [ "$next" = merged ]; then
    merge_linear "$name" "$card" >&2
  fi
  # The pull requests wait on the human now, so ocnus's watch on the
  # merges runs, to record their merge, or to wake the agent for one closed
  # or in conflict.
  [ "$step $status" != 'pr needs-human' ] || merges_wake
}

# Once every pull request for a card has merged and that is recorded, by
# ocnus's watch on the merges or by a hand-off, its work is
# finished: move the card to its team's first completed status, and for a
# slice, the card it was sliced from too, once every one of that card's
# sub-issues is closed; while any is open, the note names them. Then, with
# archiving on, archive the card, and every other closed card of the space's
# teams (archive.sh); with it off, Linear is asked nothing more. A card with
# a parent or sub-issues is archived with its family, the parent and its
# slices, once all of them are closed. The moves come first, so the merge of
# a parent's last open slice finds the family closed, and archives all of it.
# It says one line for each thing done or not done. A card that cannot be
# moved or archived is a note, never a failure, since the merge is recorded
# by now.
#   merge_linear <space> <card ID, in upper case>
merge_linear() {
  linear_move_note "$2" completed || true
  linear_archive_note "$1" "$2" || true
}

# --- the log ----------------------------------------------------------------

# One query works out a card's view: each hand-off with its label, how long it
# took, whether it is a wait, and where the card stood after it. The plain log
# and the JSON both read it, so they cannot disagree, and a Herdr mod that
# draws the JSON formats nothing. With no card it works out the view of every
# card in the space at once, and the list of cards is each one's latest row.
#
# Nothing about time is stored beyond each row's own. A step's time is from
# the row before it to its own row. The time from a needs-human row to its
# answered row is waiting on the human and belongs to no step. A needs-human
# row with nothing after it is still waiting, measured to now. A `new` row
# starts a run, so it has no time, however long ago the run before it ended.
# A `start` row, from `task start`, shows as a `new` row does but starts no
# run: the time before it was the human's, and the build is timed from it.
# A card whose row is done with merged next stands at merged: its pull
# requests have merged, and nothing comes after.
#
# What Herdr says about each card's agent (agents.sh) is read for each run of
# the log and never stored: it is joined onto the view, as the table agents,
# after the view has worked out every step and its time, so no row and no
# step's time depends on it. So is what ocnus's watch on the merges last
# saw of a card whose pull requests wait on the human (merges_seen): files in
# the merges folder beside the store, merges/.alive, the time its latest pass
# began, and merges/<space>/<card>, the time and what that pass saw of the
# card's pull requests. They are never rows in the store, and nothing in the
# log reads them but the agent, and the counts in the list's JSON, which mark
# each card from the same table (counts_sql).
#
# What each step's agents used, in tokens and in dollars, is not in the store
# either: it is in the cost file, which the agents' status lines add to
# (cost.sh). The log attaches it read-only for each run, when there is one,
# and reads each row's figures beside the row (cost_view): those of the turns
# that follow the row before it. With no cost file, or one that cannot be
# read, every row is not recorded, and the rest of the log is as it was.

# SQL for a number of seconds as text: 50s, 1m 44s, 1h 02m, 3d 04h. @ stands
# for the column that holds the seconds.
sql_took() {
  local t="case when @ < 60 then @ || 's'
    when @ < 3600 then (@ / 60) || 'm ' || printf('%02d', @ % 60) || 's'
    when @ < 86400 then (@ / 3600) || 'h ' || printf('%02d', @ % 3600 / 60) || 'm'
    else (@ / 86400) || 'd ' || printf('%02d', @ % 86400 / 3600) || 'h' end"
  printf '%s' "${t//@/$1}"
}

# SQL that starts a query on one card's view, or on every card's in the
# space, as the table `shown`. Each card's rows are worked out on their own.
# prev is the id of the row before each row, which the row's figures are
# read by (cost_view, in cost.sh), and after the id of the row after it.
# A store made before the approved line has no column for it until a
# hand-off is recorded in it, and the log never adds one, since it reads a
# store it cannot write too: its rows are read with approved null.
#   log_view <space> <card, or empty for all>
log_view() {
  local cards='' approved='null as approved'
  [ -z "$2" ] || cards="and card = $(sql_str "$2")"
  ! store_has_approved || approved=approved
  printf "with base as (
      select id, at, card, step, status, next, summary, flags, question, options,
        answer, reason, %s,
        lag(at) over w as prev_at, lag(status) over w as before, lead(id) over w as after,
        lag(id) over w as prev,
        sum(case when step = 'new' then 1 else 0 end) over w as run
      from handoffs where space = %s %s
      window w as (partition by card order by id)),
    timed as (
      select *,
        case when step in ('new', 'start') or prev_at is null then null
          else max(cast(strftime('%%s', at) - strftime('%%s', prev_at) as integer), 0) end as seconds,
        case when after is null and status = 'needs-human'
          then max(cast(strftime('%%s', 'now') - strftime('%%s', at) as integer), 0) end as open_seconds
      from base),
    labeled as (
      select *,
        case when step in ('new', 'start') then 'start'
          when status = 'answered' and before = 'needs-human' then 'wait'
          else 'step' end as kind,
        status || case when next is null then '' else ', then ' || next end as what,
        case when step in ('new', 'start') then 'started'
          when status = 'done' then step || ' done'
          when status = 'needs-human' then step || ' asked a question'
          when status = 'answered' then 'answered'
          when status = 'failed' then step || ' failed'
          else step || ' ' || status end as label,
        case when seconds is null then '' else (%s) end as short,
        case when seconds is null then ''
          when status = 'answered' and before = 'needs-human' then 'waited ' || (%s)
          when before = 'needs-human' then (%s) || ', includes waiting on the human'
          else (%s) end as took,
        case when open_seconds is null then ''
          else 'waiting on the human for ' || (%s) end as waiting
      from timed),
    shown as (
      select *,
        case when status = 'needs-human' then 'waiting on the human'
          when step in ('new', 'start') then 'started'
          when status = 'done' and next = 'merged' then 'merged'
          else label || substr(what, length(status) + 1) end as state
      from labeled)" \
    "$approved" "$(sql_str "$1")" "$cards" \
    "$(sql_took seconds)" "$(sql_took seconds)" "$(sql_took seconds)" "$(sql_took seconds)" \
    "$(sql_took open_seconds)"
}

LOG_USAGE='usage: ocnus task log <space> [<card>] [--json]'

# Run one select on the log's view with what the agents used beside it, as
# the table told (cost_view, in cost.sh), and print its answer. The cost file
# is attached read-only when there is one. When it cannot be read, the select
# is run again without it, as with no cost file, so that a cost file that is
# not one never hides the hand-offs. It fails only when the store cannot be
# read.
#   log_read <space> <the view's SQL> <the select> [<sqlite3 flag>...]
log_read() {
  local space=$1 view=$2 select=$3 out
  shift 3
  if [ -f "$COST_DB" ] &&
    out=$(store ${@+"$@"} "$STORE" "$(cost_attach "$COST_DB" c) $view$(cost_view "$space" 1) $select"); then
    printf '%s\n' "$out"
    return 0
  fi
  store ${@+"$@"} "$STORE" "$view$(cost_view "$space" 0) $select"
}

# The steps a card can stand on, in the order a card goes through them: the
# seven that the Step counts section in Herdr lists. merged is not one of
# them: a card whose pull requests have merged stands on no step.
COUNT_STEPS='define plan breakdown start build review pr'

# SQL for the step a card stands on, from the columns of its latest hand-off:
# the step that comes next when that hand-off is done, with setup, start's
# old name, counted as start, and that hand-off's own step otherwise: the
# step that asked, was answered or failed. A card whose next step is merged
# stands on no step, and this is null for it. The counts and the card list
# both place a card by it, as the column stand of the table latest
# (log_cards), so a card's dot in the Step counts section and its row in the
# card list are on the same step.
stand_sql() {
  printf '%s' "case when status = 'done'
      then case next when 'setup' then 'start' when 'merged' then null else next end
    else step end"
}

# How many of the space's cards stand on each of COUNT_STEPS, and how each
# card's agent is doing, for the list's JSON: its counts, which the Step
# counts section in Herdr draws, holding no rules of its own. It prints the
# SQL for the table counted (step, nth, count, marks), a row for each step,
# with nth its place among them. It reads the tables latest, each card's
# latest row with the step it stands on (stand_sql), and agents, what Herdr
# and ocnus's watch say of each card (agents.sh), so it follows them in the
# query. A card whose next step is merged stands on no step.
#
# count is how many cards stand on the step, and marks is a JSON list with a
# mark for each of them. A card's mark is the first of these that holds:
#   - none, at start: the card is held, approved with its work not started,
#     whatever the agent of its write-up phase is doing
#   - needs-human  its agent is blocked on a prompt in its tab
#   - stuck        its agent has any other state, as the log says it: it hit
#                  an error, stopped without handing off or is not running,
#                  or a pull request of the card's is closed, in conflict or
#                  unwatched; or its step failed
#   - ready        it waits on the human at pr, and ocnus's watch says its
#                  pull requests are ready to merge (the agents table's ready)
#   - needs-human  it waits on the human
#   - working      anything else: its step is under way
# A step's marks come most urgent first: stuck, needs-human, ready, working.
counts_sql() {
  local s n=0 steps=''
  for s in $COUNT_STEPS; do
    n=$((n + 1))
    steps="$steps${steps:+, }('$s', $n)"
  done
  printf "steps (step, nth) as (values %s),
    placed as (
      select status, json_extract(agent, '\$.state') as doing, coalesce(ready, 0) as ready, stand
      from latest left join agents using (card)),
    marked as (
      select stand,
        case when stand = 'start' then null
          when doing = 'blocked' then 'needs-human'
          when doing is not null or status = 'failed' then 'stuck'
          when status = 'needs-human' and stand = 'pr' and ready = 1 then 'ready'
          when status = 'needs-human' then 'needs-human'
          else 'working' end as mark
      from placed),
    counted as (
      select steps.step, nth, (select count(*) from marked where stand = steps.step) as count,
        (select json_group_array(mark) from (
          select mark from marked where stand = steps.step and mark is not null
          order by case mark when 'stuck' then 1 when 'needs-human' then 2 when 'ready' then 3 else 4 end)) as marks
      from steps)" "$steps"
}

# The counts of a space with no card on any step, as the list's JSON gives
# them, for a machine with no store yet: every step with 0 and no marks. A
# step's text is its count, and start's how many cards are held.
counts_none() {
  local s text out=''
  for s in $COUNT_STEPS; do
    text=0
    [ "$s" != start ] || text='0 held'
    out="$out${out:+,}{\"step\":\"$s\",\"count\":0,\"marks\":[],\"text\":\"$text\"}"
  done
  printf '[%s]' "$out"
}

# What the card list in Herdr shows of each card, for the list's JSON: SQL
# for the table shows (card, stand, running, word, mark, need), a row for
# each card. It reads the tables latest and agents, as counts_sql does, and
# the card list draws it, holding no rules of its own.
#
# stand is the step the card stands on (stand_sql). running is 1 while a tab
# ocnus opened for the card is open for the phase going on: the tab its
# agent is looked for in (card_seen, in agents.sh), the write-up tab until
# the work starts and then the task's tab, is open (the agents table's seen
# is not closed), and the card stands on a step, so not once it has merged.
# At start the card is approved, and its write-up agent's turn there is over
# but for the `task start` it runs, so only an agent working, blocked or with
# an error counts there.
#
# word is the card's status in the list, the first of these that holds, with
# its mark, the colour the counts give it, and its need, its place in the
# order of need, from 0, the most urgent:
#   Stuck       stuck        0  its agent has any state but blocked, as the
#                               log says it, or its step failed
#   Permission  needs-human  1  its agent is blocked on a permission prompt
#   Approve?    needs-human  1  breakdown asks the human to approve the card
#   Asking      needs-human  1  its agent is blocked otherwise, or it asks
#                               any other question but for the merge
#   Merge?      needs-human  2  its pull requests wait on the human to merge
#               or ready           them: ready once ocnus's watch says they
#                               are ready (the agents table's ready)
#   Working     working      3  it is running
# A card none of these holds for is not running, and its word, mark and need
# are null. An approval and a merge are told as `task asks` tells them
# (ask_kind_sql, in asks.sh).
cards_sql() {
  printf "shows as (
      select card, stand, running, word,
        case when word is null then null when word = 'Stuck' then 'stuck'
          when word = 'Working' then 'working' when word = 'Merge?' and ready = 1 then 'ready'
          else 'needs-human' end as mark,
        case word when 'Stuck' then 0 when 'Permission' then 1 when 'Approve?' then 1
          when 'Asking' then 1 when 'Merge?' then 2 when 'Working' then 3 end as need
      from (
        select *,
          case when (doing is not null and doing <> 'blocked') or status = 'failed' then 'Stuck'
            when doing = 'blocked' and prompt = 'permission' then 'Permission'
            when asked = 'approval' then 'Approve?'
            when doing = 'blocked' or asked = 'choice' then 'Asking'
            when asked = 'merge' then 'Merge?'
            when running then 'Working' end as word
        from (
          select latest.card as card, stand, status, coalesce(ready, 0) as ready,
            json_extract(agent, '\$.state') as doing, json_extract(agent, '\$.kind') as prompt,
            case when status = 'needs-human' then %s end as asked,
            coalesce(seen, 'closed') <> 'closed' and stand is not null
              and (stand <> 'start' or seen in ('working', 'blocked', 'error')) as running
          from latest left join agents using (card))))" "$(ask_kind_sql step options)"
}

# The space's cards that have hand-offs, newest first by their latest row:
# where each stands and how long it has stood there, or what its agent is
# doing when Herdr says it is stuck or has stopped, then what the card's
# agents have used in all, or that it is not recorded. With --json, the same
# as one line of JSON, with the agent beside where the card stands, and the
# card's total as tokens and cost, each null when nothing is recorded, and
# partial, true when a step of the card is not recorded; what the card list
# in Herdr shows of it, its stand, running, word, mark and need (cards_sql);
# and then counts: the seven steps in order, each with how many cards stand
# on it, a mark for each card and its text (counts_sql).
#   log_cards <space> <json: 1 or 0> <view>
log_cards() {
  local name=$1 json=$2 list
  # Each card's latest row is the one with nothing after it, with the step
  # the card stands on.
  list="$3, latest as (
      select *, max(cast(strftime('%s', 'now') - strftime('%s', at) as integer), 0) as since,
        $(stand_sql) as stand
      from shown where after is null), $AGENTS_SQL"
  if [ "$json" = 1 ]; then
    if [ ! -e "$STORE" ]; then
      printf '{"space":"%s","cards":[],"counts":%s}\n' "$(json_str "$name")" "$(counts_none)"
      return
    fi
    log_read "$name" "$list, $(counts_sql), $(cards_sql)" "
      select json_object('space', $(sql_str "$name"),
        'cards', (select json_group_array(json(c)) from (
          select json_object('card', latest.card, 'at', at, 'state', state,
            'waiting', nullif(waiting, ''), 'for', $(sql_took since), 'seconds', since,
            'run', run, 'step', latest.step, 'status', status, 'next', next,
            'agent', json(agent), 'tokens', json(t.tokens), 'cost', json(t.cost),
            'partial', json(case when t.missing > 0 then 'true' else 'false' end),
            'stand', s.stand, 'running', json(case when s.running then 'true' else 'false' end),
            'word', s.word, 'mark', s.mark, 'need', s.need) as c
          from latest left join agents using (card) join told t on t.part = 2 and t.card = latest.card
            join shows s on s.card = latest.card
          order by at desc, latest.id desc)),
        'counts', (select json_group_array(json(c)) from (
          select json_object('step', step, 'count', count, 'marks', json(marks),
            'text', case when step = 'start' then count || ' held' else '' || count end) as c
          from counted order by nth)));" ||
      die "could not read the hand-offs in $STORE. It may not be ocnus's store."
    return
  fi

  local sep=$'\x1f' found='' count=0 card state for total
  if [ -e "$STORE" ]; then
    found=$(log_read "$name" "$list" "
      select latest.card, coalesce(json_extract(agent, '\$.label'), state),
        coalesce(json_extract(agent, '\$.for'), $(sql_took since)),
        case when t.recorded then t.short || ' tokens, ' || t.cost_text
          || case when t.missing > 0 then ', not the whole card' else '' end
          else 'tokens not recorded' end
      from latest left join agents using (card) join told t on t.part = 2 and t.card = latest.card
      order by at desc, latest.id desc;" -separator "$sep") ||
      die "could not read the hand-offs in $STORE. It may not be ocnus's store."
  fi
  while IFS=$sep read -r card state for total; do
    [ -n "$card" ] || continue
    [ "$count" -gt 0 ] || say "Cards in '$name' with hand-offs, newest first"
    count=$((count + 1))
    printf '%-10s %-28s for %s, %s\n' "$card" "$state" "$for" "$total"
  done <<< "$found"
  [ "$count" -gt 0 ] || say "No hand-offs recorded in '$name'."
}

# List a card's hand-offs, oldest first, with how long each step took and
# what its agents used: a tokens line under each row, then what the step the
# card is in has used so far, and the card in all, which says when it is not
# the whole card's. A card with nothing recorded says so once. With no card,
# list the space's cards instead. With --json, the same view as one line of
# JSON: each of steps has tokens and cost, each null when not recorded;
# current is the step the card is in and what it has used since the latest
# row, null once the card has merged; spent is the rows' figures and
# current's added, null when none is recorded, with partial true when a row
# or current is not recorded; and sessions lists its agents' Claude Code
# sessions.
task_log() {
  local json=0 a
  local args=()
  for a in "$@"; do
    case $a in
      --json) json=1 ;;
      -*) die "$LOG_USAGE" ;;
      *) args+=("$a") ;;
    esac
  done
  set -- ${args[@]+"${args[@]}"}
  local name=${1:-} card=${2:-}
  [ -n "$name" ] || die "$LOG_USAGE"
  space_named "$name" || die "there is no ocnus space called '$name'. See: ocnus space ls"
  [ "$#" -le 2 ] || die "$LOG_USAGE"
  [ -z "$card" ] || card=$(handoff_card "$name" "$card" log) || exit 1
  have_sqlite || die "$SQLITE is not installed, so no hand-offs have been recorded on this machine."

  local view='' found=''
  [ ! -e "$STORE" ] || view=$(log_view "$name" "$card")
  # What each card's agent is doing, from Herdr, as the table agents.
  agents_table "$view" "$name" "$(cd -P "$SPACES/$name" && pwd)"
  if [ -z "$card" ]; then
    log_cards "$name" "$json" "$view"
    return
  fi

  if [ "$json" = 1 ]; then
    if [ ! -e "$STORE" ]; then
      printf '{"space":"%s","card":"%s","state":null,"waiting":null,"run":null,"agent":null,"steps":[],"current":null,"spent":null,"sessions":[]}\n' \
        "$(json_str "$name")" "$(json_str "$card")"
      return
    fi
    # The Claude Code sessions of the agents ocnus started on the card
    # (sessions.sh), oldest first: the ones that have a session ID, each with
    # its phase and when it started. A store made before sessions were
    # recorded has no table for them, and the log never makes one, since it
    # reads a store it cannot write too: the card has none then. The table is
    # named with its schema, main, since the cost file log_read attaches has a
    # sessions table of its own.
    local sessions='json_array()'
    ! store_has_sessions || sessions="(select json_group_array(json(entry)) from (
        select json_object('session', session, 'phase', phase, 'at', at) as entry
        from main.sessions where space = $(sql_str "$name") and card = $(sql_str "$card") and session is not null
        order by id))"
    # SQLite builds the JSON, so no value is escaped by hand. A store that
    # cannot be read is an error, not an empty history.
    log_read "$name" "$view, $AGENTS_SQL" "
      select json_object('space', $(sql_str "$name"), 'card', $(sql_str "$card"),
        'state', (select state from shown order by id desc limit 1),
        'waiting', (select nullif(waiting, '') from shown order by id desc limit 1),
        'run', (select max(run) from shown),
        'agent', json((select agent from agents limit 1)),
        'steps', (select json_group_array(json(entry)) from (
          select json_object('run', run, 'at', at, 'clock', strftime('%H:%M', at, 'localtime'),
            'step', shown.step, 'status', status, 'next', next, 'kind', kind, 'label', label,
            'took', took, 'short', shown.short, 'seconds', seconds, 'waiting', nullif(waiting, ''),
            'summary', summary, 'flags', flags, 'approved', approved,
            'question', question, 'options', options,
            'answer', answer, 'reason', reason,
            'tokens', json(t.tokens), 'cost', json(t.cost)) as entry
          from shown join told t on t.part = 0 and t.id = shown.id order by shown.id)),
        'current', json((select json_object('step', step, 'tokens', json(tokens), 'cost', json(cost))
          from told where part = 1)),
        'spent', json((select case when recorded then json_object('tokens', json(tokens), 'cost', json(cost),
            'partial', json(case when missing > 0 then 'true' else 'false' end)) end
          from told where part = 2)),
        'sessions', $sessions);" ||
      die "could not read the hand-offs in $STORE. It may not be ocnus's store."
    return
  fi

  # The unit separator: no value can hold it, and unlike a tab it does not let
  # `read` run two empty fields together.
  local sep=$'\x1f' count=0 key
  local at step what took summary flags approved question options answer reason waiting
  # What the agents used: tokens is each row's line, sofar that of the step
  # the card is in, with the step, and inall the card's. sofar is empty once
  # the card has merged, and inall when nothing is recorded for the card.
  local tokens sofar inall so_far='' in_all=''
  if [ -e "$STORE" ]; then
    found=$(log_read "$name" "$view" "
      select shown.at, shown.step, what, took, coalesce(summary, ''), coalesce(flags, ''),
        coalesce(approved, ''), coalesce(question, ''), coalesce(options, ''),
        coalesce(answer, ''), coalesce(reason, ''), waiting, t.line,
        coalesce((select 'so far in ' || step || ': ' || line from told where part = 1), ''),
        coalesce((select case when recorded then line || case when missing = 0 then ''
            else ', not the whole card: ' || missing || case when missing = 1 then ' step' else ' steps' end
              || ' not recorded' end end
          from told where part = 2), '')
      from shown join told t on t.part = 0 and t.id = shown.id order by shown.id;" -separator "$sep") ||
      die "could not read the hand-offs in $STORE. It may not be ocnus's store."
  fi
  while IFS=$sep read -r at step what took summary flags approved question options answer reason waiting tokens sofar inall; do
    [ -n "$at" ] || continue
    so_far=$sofar in_all=$inall
    [ "$count" -gt 0 ] || say "$card in '$name'"
    count=$((count + 1))
    if [ -n "$took" ]; then printf '%s  %-10s %-22s %s\n' "$at" "$step" "$what" "$took"
    else printf '%s  %-10s %s\n' "$at" "$step" "$what"
    fi
    # The setting's approval, so that it is not taken for the human's.
    [ "$approved" != setting ] ||
      approved='by the setting (ocnus approval --breakdown off), not the human'
    for key in summary flags approved question options answer reason; do
      [ -z "${!key}" ] || printf '    %s: %s\n' "$key" "${!key}"
    done
    # With nothing recorded for the card, that is said once, below.
    [ -z "$inall" ] || printf '    tokens: %s\n' "$tokens"
    [ -z "$waiting" ] || printf '    %s\n' "$waiting"
  done <<< "$found"
  [ "$count" -gt 0 ] || say "No hand-offs recorded for $card in '$name'."
  if [ "$count" -gt 0 ]; then
    if [ -z "$in_all" ]; then
      printf '    tokens: not recorded for this card\n'
    else
      [ -z "$so_far" ] || printf '    %s\n' "$so_far"
      printf '    in all: %s\n' "$in_all"
    fi
  fi
  # Last, what the card's agent is doing, when Herdr says it is stuck or has
  # stopped, or what can see its pull requests, as the list says it
  # (agents_table). An agent is only ever worked out with jq to hand.
  if [ "$count" -gt 0 ] && [ -n "$AGENT_NOW" ]; then
    printf '    now: %s\n' "$AGENT_NOW"
  fi
}
