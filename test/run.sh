#!/usr/bin/env bash
# Tests for cli/ocnus. With no arguments every area runs; name areas to
# run only those:
#   test/run.sh            everything
#   test/run.sh task       only test/task.sh
#   npm test -- space      the same, through npm
#
# Cases run side by side, each in a process of its own. A case that fails is
# shown with all it printed, in the order the cases are listed, and a case
# that passes is only counted. The run ends with how many cases passed, and
# how many failed when any did, so that one run tells all there is to know:
#   686 passed
#   683 passed, 3 failed      and the run exits 1
#
# Asked to, a run also writes how long each case took, to find where a run's
# time goes; test/TIMES.md says where it went. OCNUS_TEST_TIMES names the
# file. The run empties it as it starts, and refuses a file it cannot write
# before any case runs, with exit 2, as it refuses a bad OCNUS_TEST_JOBS.
# Then it writes a line for each case as it counts the case, in the order
# listed, and prints what it prints when it is not asked:
#   <wall> <user> <sys> <passed|failed> <area> <case>
#   1.204 0.311 0.402 passed install install_links_everything
# The times are in seconds, as bash's time gives them: the case's own, from
# the moment it has its slot to its end, with the CPU time of each process it
# waited for. A time the case's worker left none of is -. Each case's setup
# unsets the setting, so that no case, nor any run a case starts, writes to
# the file.
#
# The test runs going on a machine share its
# processors: together they run one case per processor. A run alone runs one
# per processor, and while others are going each takes no more than its fair
# share, the processors divided by the runs that share them, rounded up.
# OCNUS_TEST_JOBS is how many cases a run runs at a time instead, however
# many other runs are going, and its cases count for the others. Set it to 1
# to run one case at a time.
#
# The human can have the runs go one at a time instead, with `ocnus tests
# queue`, which sets "tests": "queue" in settings.json in ocnus's own
# folder. Then a run that starts while another is going waits, before it
# starts any case, until no run that started before it is going, and says
# that it is waiting and how many runs are ahead of it. Once its turn comes,
# it takes slots as a run that shares does, so that alone it has every
# processor. A run that set OCNUS_TEST_JOBS waits its turn too, then runs
# that many at a time. The file is read with jq as the run starts, and with
# no file, no jq, or anything else in "tests", the runs share.
#
# The runs share the processors through a pool, the folder test-runs in
# ocnus's own folder ($OCNUS_HOME, or ~/.config/ocnus). Each entry
# is an empty file whose name says whose it is:
#   runs/<number>.<pid>.<share|jobs|wait>  a run going, numbered in the order
#                                     the runs started; jobs is a run that set
#                                     OCNUS_TEST_JOBS, and wait one that is
#                                     waiting its turn, which takes no share
#   slots/<number>.<pid>.<run's pid>  a case being run, by the worker <pid>
# A run that shares takes slots 1 to the number of processors. A run that set
# OCNUS_TEST_JOBS never waits for a slot: it takes the lowest number free,
# above those if need be. A run stopped part-way, by Ctrl-C or kill -9, starts
# no more cases, and the run waiting behind it no longer waits for it. The
# cases it has going keep their slots until they end, and an entry whose
# process has gone is removed by whoever finds it. A run that cannot write to
# the pool says so, and runs as it would alone.
set -uo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
AREAS="install space task skills handoff linear runner release guard after-merge profile host usage memory asks banner test-runs brief"
# shellcheck source=/dev/null
. "$HERE/helpers.sh"

# --- one case ---------------------------------------------------------------

# run.sh --case <area> <case> <count file>: run one case in this process, and
# leave its number of failures in the count file. A case that dies leaves none.
if [ "${1:-}" = --case ]; then
  CASES=
  # A file that does not load leaves no count, which the run reports as a failure.
  # shellcheck source=/dev/null
  . "$HERE/$2.sh" || exit 1
  run_case "$3"
  echo "$failures" > "$4"
  exit 0
fi

# --- the pool the test runs on this machine share ---------------------------

POOL=${OCNUS_HOME:-$HOME/.config/ocnus}/test-runs

# entry <path>: take the pid and what follows it from the name of an entry in
# the pool, <number>.<pid>.<more>, into e_pid and e_more, and succeed if that
# process is still going. An entry whose process has gone is removed. A path
# that is not there, such as a pattern that matched nothing, is not an entry.
entry() {
  [ -e "$1" ] || return 1
  local name=${1##*/}
  name=${name#*.}
  e_pid=${name%%.*}
  e_more=${name#*.}
  case $e_pid in
    '' | *[!0-9]*) ;;
    *) if kill -0 "$e_pid" 2>/dev/null; then return 0; fi ;;
  esac
  rm -f "$1"
  return 1
}

# claim <number> <run's pid>: take slot <number> for this worker, unless a
# process going holds it. Two workers can make their entries for one number at
# the same moment, so each then looks for another, and gives the number up if
# it finds one: of two at once, at least one finds the other. Fails if the
# number is held or was given up. Succeeds with SLOT set to the entry, or with
# SLOT empty if the pool cannot be written to, so that the case still runs.
claim() {
  local f mine=$POOL/slots/$1.$$.$2
  for f in "$POOL/slots/$1".*; do
    if entry "$f"; then return 1; fi
  done
  { : > "$mine"; } 2>/dev/null || { SLOT=; return 0; }
  for f in "$POOL/slots/$1".*; do
    if [ "$f" != "$mine" ] && entry "$f"; then rm -f "$mine"; return 1; fi
  done
  SLOT=$mine
}

# take_slot <run's pid> <processors>: take a slot to run a case in. A run that
# shares waits until fewer slots are held than there are processors, and its
# own are fewer than its fair share. A run that set OCNUS_TEST_JOBS passes
# 0, and takes the lowest number free at once. Fails, having taken none, once
# the run has gone. While it waits it starts no process but sleep, and rm for
# an entry whose process has gone.
take_slot() {
  local run=$1 cpus=$2 f n runs held mine
  kill -0 "$run" 2>/dev/null || return 1
  if [ "$cpus" = 0 ]; then
    n=1
    until claim "$n" "$run"; do n=$((n + 1)); done
    return 0
  fi
  while :; do
    runs=0 held=0 mine=0
    for f in "$POOL"/runs/*; do
      if entry "$f" && [ "$e_more" = share ]; then runs=$((runs + 1)); fi
    done
    for f in "$POOL"/slots/*; do
      entry "$f" || continue
      held=$((held + 1))
      if [ "$e_more" = "$run" ]; then mine=$((mine + 1)); fi
    done
    [ "$runs" -gt 0 ] || runs=1
    if [ "$held" -lt "$cpus" ] && [ "$mine" -lt $(((cpus + runs - 1) / runs)) ]; then
      n=1
      while [ "$n" -le "$cpus" ]; do
        if claim "$n" "$run"; then return 0; fi
        n=$((n + 1))
      done
    fi
    sleep 0.2
    kill -0 "$run" 2>/dev/null || return 1
  done
}

# --- what a run starts for each case ----------------------------------------

# run.sh --worker <folder> <run's pid> <processors, or 0> <number> <area>
# <case>: what xargs starts. It takes a slot, runs the case, and gives the
# slot back when it ends, as it does when it is told to stop with TERM. It
# keeps everything the case prints in one file, this shell's own word on a
# case that was killed included, and marks the case as over. A worker whose
# run has gone starts no case. Otherwise it exits zero, so that xargs carries
# on whatever happens to the case. Ctrl-C does not reach a worker: xargs and
# all it starts ignore it, as a command started in the background does. So
# when a run is stopped, the cases it has going run to their end.
if [ "${1:-}" = --worker ]; then
  exec > "$2/$5.out" 2>&1
  SLOT=
  trap '[ -z "$SLOT" ] || rm -f "$SLOT"' EXIT
  trap 'exit 143' TERM
  take_slot "$3" "$4" || exit 0
  # The case runs in a function, called with the worker's own arguments, so
  # that what the shell says of a case that was killed goes with what the case
  # printed, and says the same, whether the case is timed or not. Timed, the
  # case's wall, user and sys times go in <number>.time, a line.
  the_case() { "$HERE/run.sh" --case "$6" "$7" "$2/$5.count"; }
  if [ -n "${OCNUS_TEST_TIMES:-}" ]; then
    TIMEFORMAT='%R %U %S'
    { time the_case "$@" 2>&3 3>&-; } 3>&2 2> "$2/$5.time"
  else
    the_case "$@"
  fi
  : > "$2/$5.done"
  exit 0
fi

# --- the run ----------------------------------------------------------------

# shellcheck disable=SC2086
[ "$#" -gt 0 ] || set -- $AREAS
for area in "$@"; do
  case " $AREAS " in
    *" $area "*) ;;
    *) echo "no test area called '$area' (there are: $AREAS)" >&2; exit 2 ;;
  esac
done

# JOBS is how many workers xargs keeps going. CPUS is how many processors the
# run shares with the others, or 0 for a run that set OCNUS_TEST_JOBS.
JOBS=${OCNUS_TEST_JOBS:-}
if [ -n "$JOBS" ]; then
  case $JOBS in
    *[!0-9]* | 0*)
      echo "OCNUS_TEST_JOBS is how many cases run at a time: a whole number, 1 or more (it is '$JOBS')" >&2
      exit 2
      ;;
  esac
  CPUS=0 MODE=jobs
else
  CPUS=$(getconf _NPROCESSORS_ONLN 2>/dev/null) || CPUS=
  case $CPUS in '' | *[!0-9]* | 0*) CPUS=4 ;; esac
  JOBS=$CPUS MODE=share
fi

# TIMES is the file each case's times are written to, when the run is asked
# for them. It is emptied now, so that a file the run cannot write is refused
# before any case runs.
TIMES=${OCNUS_TEST_TIMES:-}
if [ -n "$TIMES" ] && ! { : > "$TIMES"; } 2>/dev/null; then
  echo "OCNUS_TEST_TIMES is the file to write each case's times to, and this run cannot write to '$TIMES'" >&2
  exit 2
fi

# QUEUE is 1 when the runs go one at a time: "tests" in ocnus's settings
# file is "queue". The file is read with jq alone, not with cli/ocnus,
# whose copy in a worktree would load the env file and the guard for this one
# value.
SETTINGS=${OCNUS_HOME:-$HOME/.config/ocnus}/settings.json
QUEUE=0
if [ -f "$SETTINGS" ] && command -v jq >/dev/null 2>&1 &&
  [ "$(jq -r 'if type == "object" then .tests else empty end | strings' "$SETTINGS" 2>/dev/null)" = queue ]; then
  QUEUE=1
fi

# Where each case's output waits until it is its turn to be shown.
OUT=$(mktemp -d)
xpid= ENTRY=
# shellcheck disable=SC2317
finish() {
  [ -z "$xpid" ] || kill "$xpid" 2>/dev/null
  [ -z "$ENTRY" ] || rm -f "$ENTRY"
  rm -rf "$OUT"
}
trap finish EXIT
# Stopped with Ctrl-C, say which case the run was waiting for, and how many
# cases had passed and failed before it, since nothing else shows how far it got.
stopped() {
  [ -z "${waiting:-}" ] || echo "stopped while waiting for $waiting: $passed passed, $failed failed so far"
}
trap 'stopped; exit 130' INT
trap 'exit 143' TERM

# Each area file defines its cases and lists them, in the order to run, in
# CASES. The list is one case per line: its number, its area, its name.
n=0
for area in "$@"; do
  CASES=
  # A file that does not load would otherwise run no cases and count as passing.
  # shellcheck source=/dev/null
  . "$HERE/$area.sh" || { echo "could not load test/$area.sh" >&2; exit 1; }
  [ -n "$CASES" ] || { echo "test/$area.sh lists no cases" >&2; exit 1; }
  for c in $CASES; do n=$((n + 1)); echo "$n $area $c"; done
done > "$OUT/list"

# This run's entry in the pool, numbered after every run in it. A run that
# waits its turn is a wait entry until its turn comes.
NUMBER=
if mkdir -p "$POOL/runs" "$POOL/slots" 2>/dev/null; then
  last=0
  for f in "$POOL"/runs/*; do
    k=${f##*/}
    k=${k%%.*}
    case $k in '' | *[!0-9]* | 0*) ;; *) [ "$k" -le "$last" ] || last=$k ;; esac
  done
  NUMBER=$((last + 1))
  if [ "$QUEUE" = 1 ]; then ENTRY=$POOL/runs/$NUMBER.$$.wait; else ENTRY=$POOL/runs/$NUMBER.$$.$MODE; fi
  { : > "$ENTRY"; } 2>/dev/null || ENTRY=
fi
if [ -z "$ENTRY" ]; then
  if [ "$QUEUE" = 1 ]; then
    echo "could not write to $POOL, so this run does not wait its turn behind the other test runs" >&2
  else
    echo "could not write to $POOL, so this run does not share the processors with the other test runs" >&2
  fi
fi

# How many runs going started before this one, into AHEAD: those numbered
# lower, and those of its own number with a lower pid, since two runs that
# start at the same moment can take one number.
ahead() {
  local f k
  AHEAD=0
  for f in "$POOL"/runs/*; do
    k=${f##*/}
    k=${k%%.*}
    case $k in '' | *[!0-9]* | 0*) continue ;; esac
    [ "$k" -le "$NUMBER" ] || continue
    entry "$f" || continue
    if [ "$k" -lt "$NUMBER" ] || [ "$e_pid" -lt $$ ]; then
      AHEAD=$((AHEAD + 1))
    fi
  done
}

# One at a time, wait for this run's turn, saying so each time the number of
# runs ahead of it changes. While it waits it starts no process but sleep,
# and rm for an entry whose process has gone. Then its entry is one that
# shares, or that set OCNUS_TEST_JOBS, as a run's is that does not wait.
if [ "$QUEUE" = 1 ] && [ -n "$ENTRY" ]; then
  said=
  while ahead; [ "$AHEAD" -gt 0 ]; do
    if [ "$AHEAD" != "$said" ]; then
      if [ "$AHEAD" = 1 ]; then is='1 is'; else is="$AHEAD are"; fi
      echo "waiting for its turn: test runs on this machine go one at a time, and $is ahead of this one" >&2
      said=$AHEAD
    fi
    sleep 0.2
  done
  turn=$POOL/runs/$NUMBER.$$.$MODE
  if mv -f "$ENTRY" "$turn" 2>/dev/null; then ENTRY=$turn; fi
fi

xargs -P "$JOBS" -L 1 "$HERE/run.sh" --worker "$OUT" "$$" "$CPUS" < "$OUT/list" &
xpid=$!

# timed <number> <passed|failed> <area> <case>: add the case's line to the
# times file: the wall, user and sys times its worker left, or - for each when
# it left none, then whether the case passed, its area and its name.
TIME_RE='^[0-9]+\.[0-9]+ [0-9]+\.[0-9]+ [0-9]+\.[0-9]+$'
timed() {
  local t=
  [ ! -f "$OUT/$1.time" ] || IFS= read -r t < "$OUT/$1.time"
  [[ $t =~ $TIME_RE ]] || t='- - -'
  printf '%s %s %s %s\n' "$t" "$2" "$3" "$4" >> "$TIMES"
}

# Wait for each case to be over, in the order listed. Count a case that
# passed, and show one that failed with all it printed. A case passed when
# its count of failures is 0 and it printed no FAIL line: a check that fails
# in a subshell or a pipeline prints its line, but its count is lost. A case
# with no count did not finish. Asked for the times, write the case's line as
# it is counted.
passed=0 failed=0 waiting=
while read -r n area c; do
  waiting=$c
  until [ -e "$OUT/$n.done" ]; do
    # No workers left, so this case will never be over.
    kill -0 "$xpid" 2>/dev/null || break
    sleep 0.05
  done
  count=
  [ ! -f "$OUT/$n.count" ] || count=$(cat "$OUT/$n.count")
  if [ "$count" = 0 ] && ! grep -q '^FAIL: ' "$OUT/$n.out" 2>/dev/null; then
    passed=$((passed + 1))
    [ -z "$TIMES" ] || timed "$n" passed "$area" "$c"
    continue
  fi
  [ ! -f "$OUT/$n.out" ] || cat "$OUT/$n.out"
  case $count in '' | *[!0-9]*) echo "FAIL: $c: did not finish" ;; esac
  failed=$((failed + 1))
  [ -z "$TIMES" ] || timed "$n" failed "$area" "$c"
done < "$OUT/list"
waiting=
wait "$xpid" 2>/dev/null

if [ "$failed" = 0 ]; then
  echo "$passed passed"
else
  echo "$passed passed, $failed failed"
  exit 1
fi
