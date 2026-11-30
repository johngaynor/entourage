#!/usr/bin/env bash
# Tests for cli/entourage. With no arguments every area runs; name areas to
# run only those:
#   test/run.sh            everything
#   test/run.sh task       only test/task.sh
#   npm test -- space      the same, through npm
#
# Cases run side by side, each in a process of its own, and are reported in
# the order they are listed. The test runs going on a machine share its
# processors: together they run one case per processor. A run alone runs one
# per processor, and while others are going each takes no more than its fair
# share, the processors divided by the runs that share them, rounded up.
# ENTOURAGE_TEST_JOBS is how many cases a run runs at a time instead, however
# many other runs are going, and its cases count for the others. Set it to 1
# to run one case at a time.
#
# The runs share the processors through a pool, the folder test-runs in
# entourage's own folder ($ENTOURAGE_HOME, or ~/.config/entourage). Each entry
# is an empty file whose name says whose it is:
#   runs/<number>.<pid>.<share|jobs>  a run going, numbered in the order the
#                                     runs started; jobs is a run that set
#                                     ENTOURAGE_TEST_JOBS
#   slots/<number>.<pid>.<run's pid>  a case being run, by the worker <pid>
# A run that shares takes slots 1 to the number of processors. A run that set
# ENTOURAGE_TEST_JOBS never waits: it takes the lowest number free, above those
# if need be. A run stopped part-way, by Ctrl-C or kill -9, starts no more
# cases. The cases it has going keep their slots until they end, and an entry
# whose process has gone is removed by whoever finds it. A run that cannot
# write to the pool says so, and runs as it would alone.
set -uo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
AREAS="install space task skills handoff linear runner release guard after-merge profile host"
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

POOL=${ENTOURAGE_HOME:-$HOME/.config/entourage}/test-runs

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
# own are fewer than its fair share. A run that set ENTOURAGE_TEST_JOBS passes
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
  "$HERE/run.sh" --case "$6" "$7" "$2/$5.count"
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
# run shares with the others, or 0 for a run that set ENTOURAGE_TEST_JOBS.
JOBS=${ENTOURAGE_TEST_JOBS:-}
if [ -n "$JOBS" ]; then
  case $JOBS in
    *[!0-9]* | 0*)
      echo "ENTOURAGE_TEST_JOBS is how many cases run at a time: a whole number, 1 or more (it is '$JOBS')" >&2
      exit 2
      ;;
  esac
  CPUS=0 MODE=jobs
else
  CPUS=$(getconf _NPROCESSORS_ONLN 2>/dev/null) || CPUS=
  case $CPUS in '' | *[!0-9]* | 0*) CPUS=4 ;; esac
  JOBS=$CPUS MODE=share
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
trap 'exit 130' INT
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

# This run's entry in the pool, numbered after every run in it.
if mkdir -p "$POOL/runs" "$POOL/slots" 2>/dev/null; then
  last=0
  for f in "$POOL"/runs/*; do
    k=${f##*/}
    k=${k%%.*}
    case $k in '' | *[!0-9]* | 0*) ;; *) [ "$k" -le "$last" ] || last=$k ;; esac
  done
  ENTRY=$POOL/runs/$((last + 1)).$$.$MODE
  { : > "$ENTRY"; } 2>/dev/null || ENTRY=
fi
[ -n "$ENTRY" ] || echo "could not write to $POOL, so this run does not share the processors with the other test runs" >&2

xargs -P "$JOBS" -L 1 "$HERE/run.sh" --worker "$OUT" "$$" "$CPUS" < "$OUT/list" &
xpid=$!

# Show each case when it is over, in the order listed, and add up the failures.
while read -r n area c; do
  until [ -e "$OUT/$n.done" ]; do
    # No workers left, so this case will never be over.
    kill -0 "$xpid" 2>/dev/null || break
    sleep 0.05
  done
  [ ! -f "$OUT/$n.out" ] || cat "$OUT/$n.out"
  if [ -f "$OUT/$n.count" ]; then
    failures=$((failures + $(cat "$OUT/$n.count")))
  else
    echo "FAIL: $c: did not finish"
    failures=$((failures + 1))
  fi
done < "$OUT/list"
wait "$xpid" 2>/dev/null

[ "$failures" = 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }
