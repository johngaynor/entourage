# Tests for the test runner itself. Sourced by test/run.sh.

# A copy of the runner and its helpers with tiny areas of its own, so that the
# runner can be run on cases that fail, die or wait on purpose. The copy sits
# beside links to the real cli/, herdr/, skills/, prompts/, agents/ and
# .claude/, which its cases' setup copies from. Every area starts with no cases, which the
# runner refuses, so a case here writes the areas it wants and names them when
# it runs the copy. A case in the copy can leave notes in $FAKE. The copy is
# in $TMP/suite, or in the folder named; $R is the last one made. Copies made
# in one case share its HOME, and so share the processors as runs on one
# machine do.
fake_suite() {
  local area d
  R=${1:-$TMP/suite}
  mkdir -p "$R/test"
  cp "$ROOT/test/run.sh" "$ROOT/test/helpers.sh" "$R/test/"
  for d in cli herdr skills prompts agents .claude; do ln -s "$ROOT/$d" "$R/$d"; done
  for area in $AREAS; do echo 'CASES=' > "$R/test/$area.sh"; done
  export FAKE=$TMP/notes
  mkdir -p "$FAKE"
  # As many at a time as the machine allows, unless a case says otherwise.
  unset OCNUS_TEST_JOBS
}

# Run the copy. Its output, errors included, is in $out and its exit code in $code.
run_suite() { out=$("$R/test/run.sh" "$@" 2>&1); code=$?; }

# Cases that each leave a note and wait for all the others'. Only cases that
# run at the same time can all find theirs. $FAKE_WAITS is how many tenths of a
# second each waits. With no names there are two, left and right.
meeting_cases() {
  local names=${*:-left right} c
  {
    cat <<'EOF'
meet() {
  local other n=0
  : > "$FAKE/$case_name"
  for other in $MEETING; do
    until [ -e "$FAKE/$other" ]; do
      n=$((n + 1))
      [ "$n" -le "$FAKE_WAITS" ] || { fail "ran alone"; return; }
      sleep 0.1
    done
  done
}
EOF
    echo "MEETING='$names'"
    for c in $names; do echo "$c() { meet; }"; done
    echo "CASES='$names'"
  } > "$R/test/install.sh"
}

# kit_cases <run> <kind>:<case>...: write cases of these kinds into the area
# of the copy last made, for the run named <run>. Kinds:
#   hold  notes $FAKE/held.<run>.<case>, then holds its slot until
#         $FAKE/release is there. The note holds the folders a run that is
#         killed leaves behind: the case's own, and its run's output folder,
#         where the count file the runner gave the case is.
#   busy  notes in $FAKE/most how many busy cases of every run are going, as
#         it starts, then waits until $FAKE/go is there, and ends a moment
#         later, noting <run> in $FAKE/ends. It notes start <run> in
#         $FAKE/order as it starts, and end <run> as it ends
#   note  notes $FAKE/ran.<run>.<case>
# Each waits for at most ten seconds, then fails.
kit_cases() {
  local run=$1 kc names=
  shift
  mkdir -p "$FAKE/live"
  {
    cat <<'EOF'
there() {
  local n=0
  until [ -e "$1" ]; do
    n=$((n + 1))
    [ "$n" -le 100 ] || { fail "waited too long for ${1##*/}"; return 1; }
    sleep 0.1
  done
}
RUN_OUT=
case ${4:-} in */*) RUN_OUT=${4%/*} ;; esac
hold() { printf '%s\n' "$TMP" "$RUN_OUT" > "$FAKE/held.$RUN.$case_name"; there "$FAKE/release"; }
busy() {
  local f n=0
  echo "start $RUN" >> "$FAKE/order"
  : > "$FAKE/live/$RUN.$case_name"
  for f in "$FAKE"/live/*; do n=$((n + 1)); done
  echo "$n" >> "$FAKE/most"
  there "$FAKE/go"
  sleep 0.2
  rm -f "$FAKE/live/$RUN.$case_name"
  echo "$RUN" >> "$FAKE/ends"
  echo "end $RUN" >> "$FAKE/order"
}
note() { : > "$FAKE/ran.$RUN.$case_name"; }
EOF
    echo "RUN=$run"
    for kc in "$@"; do
      echo "${kc#*:}() { ${kc%%:*}; }"
      names="$names ${kc#*:}"
    done
    echo "CASES='$names'"
  } > "$R/test/install.sh"
}

# start_suite <folder> <name> [<jobs>]: start the copy in <folder> on its
# install area in the background, as a run started in a terminal is: in a
# process group of its own, which a case can stop as Ctrl-C or kill -9 in the
# terminal would, and with Ctrl-C not ignored. A case here ignores it, as all
# a run starts does, and bash cannot undo that for what it starts, so perl
# makes the group and lets Ctrl-C through. <jobs> is its OCNUS_TEST_JOBS;
# with none it shares the processors. Its output, errors included, goes to
# $TMP/<name>.out. $started is its process.
start_suite() {
  local as_from_a_terminal='setpgrp(0, 0); $SIG{INT} = "DEFAULT"; exec @ARGV or die "$!\n"'
  if [ -n "${3:-}" ]; then
    OCNUS_TEST_JOBS=$3 perl -e "$as_from_a_terminal" "$1/test/run.sh" install > "$TMP/$2.out" 2>&1 &
  else
    perl -e "$as_from_a_terminal" "$1/test/run.sh" install > "$TMP/$2.out" 2>&1 &
  fi
  started=$!
}

# end_suite <process> <name>: wait for a run start_suite started, for at most
# thirty seconds, then kill it. Its output is in $out and its exit code in $code.
end_suite() {
  within 300 gone "$1" || { kill -9 -- "-$1"; fail "$2 was still going after thirty seconds"; }
  wait "$1" 2>/dev/null
  code=$?
  out=$(cat "$TMP/$2.out")
}

# within <tenths> <command>...: run the command every tenth of a second until
# it succeeds, for at most <tenths> tenths. Fails if it never does.
within() {
  local n=$1
  shift
  until "$@"; do
    n=$((n - 1))
    [ "$n" -gt 0 ] || return 1
    sleep 0.1
  done
}

# at_least <n> <pattern>: at least <n> files match the pattern.
at_least() {
  local f n=0
  for f in $2; do [ ! -e "$f" ] || n=$((n + 1)); done
  [ "$n" -ge "$1" ]
}

# gone <process>: the process has ended. -<process> is its process group.
gone() { ! kill -0 -- "$1" 2>/dev/null; }

# The folder in the case's HOME where the runs it starts share the processors.
pool() { echo "$HOME/.config/ocnus/test-runs"; }

# With no area named, every area runs, in the runner's own order. When every
# case passes, the run prints only how many did.
runner_runs_every_area_by_default() {
  fake_suite
  local area n=0 want=
  for area in $AREAS; do
    echo "in_$area() { :; }; CASES=in_$area" > "$R/test/$area.sh"
    n=$((n + 1))
  done
  run_suite
  [ "$code" = 0 ] || fail "exited $code: $out"
  [ "$out" = "$n passed" ] || fail "wrong output when all pass: $out"
  # A case that fails is shown, so failing ones show the order.
  for area in $AREAS; do
    echo "in_$area() { fail ran; }; CASES=in_$area" > "$R/test/$area.sh"
    want="${want}FAIL: in_$area: ran
"
  done
  run_suite
  [ "$code" = 1 ] || fail "exited $code, not 1: $out"
  [ "$out" = "${want}0 passed, $n failed" ] || fail "wrong output when all fail: $out"
}

# The slow case is listed first and finishes last. The quick one passes, so
# it is only counted.
runner_reports_cases_in_the_order_listed() {
  fake_suite
  cat > "$R/test/install.sh" <<'EOF'
slow() { sleep 1; fail "it was slow"; }
quick() { :; }
CASES="slow quick"
EOF
  cat > "$R/test/task.sh" <<'EOF'
last() { fail "it was last"; }
CASES="last"
EOF
  export OCNUS_TEST_JOBS=3
  run_suite install task
  [ "$out" = "FAIL: slow: it was slow
FAIL: last: it was last
1 passed, 2 failed" ] || fail "wrong output: $out"
}

# What a failing case prints stays with that case, and is all shown. The run
# counts cases, not the checks in them that failed.
runner_counts_failures_and_exits_non_zero() {
  fake_suite
  cat > "$R/test/install.sh" <<'EOF'
good() { :; }
bad() { echo "something it printed"; fail "first thing"; fail "second thing"; }
after() { :; }
CASES="good bad after"
EOF
  run_suite install
  [ "$code" = 1 ] || fail "exited $code, not 1: $out"
  [ "$out" = "something it printed
FAIL: bad: first thing
FAIL: bad: second thing
2 passed, 1 failed" ] || fail "wrong output: $out"
}

# A case that passes is only counted: nothing it prints is shown.
runner_hides_what_a_passing_case_prints() {
  fake_suite
  cat > "$R/test/install.sh" <<'EOF'
chatty() { echo "something it printed"; echo "and something on stderr" >&2; }
CASES="chatty"
EOF
  run_suite install
  [ "$code" = 0 ] || fail "exited $code: $out"
  [ "$out" = "1 passed" ] || fail "wrong output: $out"
}

# A check that fails in a pipeline or a subshell adds to a count the case
# never sees. Its FAIL line still makes the case one that failed.
runner_counts_a_fail_in_a_subshell() {
  fake_suite
  cat > "$R/test/install.sh" <<'EOF'
piped() { printf 'a\nb\n' | while read -r l; do [ "$l" = a ] || fail "line was $l"; done; }
sub() { ( fail "in a subshell" ); }
fine() { :; }
CASES="piped sub fine"
EOF
  run_suite install
  [ "$code" = 1 ] || fail "exited $code, not 1: $out"
  [ "$out" = "FAIL: piped: line was b
FAIL: sub: in a subshell
1 passed, 2 failed" ] || fail "wrong output: $out"
}

# Stopped with Ctrl-C, a run says which case it was waiting for, and how many
# had passed and failed before it.
runner_says_where_it_was_stopped() {
  fake_suite
  kit_cases a note:one note:two hold:stuck note:four
  start_suite "$R" a 1
  within 100 at_least 1 "$FAKE/held.*" || fail "the case that holds did not start"
  # Time for the run to count the two cases before it.
  sleep 1
  kill -INT -- "-$started" 2>/dev/null
  : > "$FAKE/release"
  end_suite "$started" a
  [ "$code" = 130 ] || fail "exited $code, not 130: $out"
  case $out in
    *"stopped while waiting for stuck: 2 passed, 0 failed so far"*) ;;
    *) fail "did not say where it stopped: $out" ;;
  esac
}

runner_runs_only_the_areas_named() {
  fake_suite
  echo 'a() { fail ran; }; CASES=a' > "$R/test/install.sh"
  echo 'b() { fail ran; }; CASES=b' > "$R/test/space.sh"
  echo 'c() { fail ran; }; CASES=c' > "$R/test/task.sh"
  run_suite task install
  [ "$out" = "FAIL: c: ran
FAIL: a: ran
0 passed, 2 failed" ] || fail "wrong output: $out"
}

runner_refuses_an_unknown_area() {
  fake_suite
  echo 'a() { :; }; CASES=a' > "$R/test/install.sh"
  run_suite nope
  [ "$code" = 2 ] || fail "exited $code, not 2: $out"
  case $out in *"no test area called 'nope'"*) ;; *) fail "did not say which area is unknown: $out" ;; esac
  case $out in *passed*) fail "ran cases anyway: $out" ;; esac
}

# An area that lists no cases, or does not load, would otherwise run nothing
# and count as passing.
runner_refuses_an_area_with_no_cases() {
  fake_suite
  echo 'a() { :; }; CASES=a' > "$R/test/install.sh"
  run_suite install task
  [ "$code" = 1 ] || fail "exited $code, not 1: $out"
  case $out in *"test/task.sh lists no cases"*) ;; *) fail "did not say which area is empty: $out" ;; esac
  case $out in *passed*) fail "ran cases and counted them: $out" ;; esac
}

runner_refuses_an_area_that_does_not_load() {
  fake_suite
  echo 'a() { :; }; CASES=a; return 1' > "$R/test/install.sh"
  run_suite install
  [ "$code" = 1 ] || fail "exited $code, not 1: $out"
  case $out in *"could not load test/install.sh"*) ;; *) fail "did not say which area did not load: $out" ;; esac
  case $out in *passed*) fail "ran cases and counted them: $out" ;; esac
}

# A case that is killed never reports. That must count as a failure, and the
# cases after it must still run: the two that pass are counted.
runner_notices_a_case_that_dies() {
  fake_suite
  cat > "$R/test/install.sh" <<'EOF'
before() { :; }
dies() { kill -9 $$; }
after() { :; }
CASES="before dies after"
EOF
  run_suite install
  [ "$code" = 1 ] || fail "exited $code, not 1: $out"
  case $out in
    *"FAIL: dies: did not finish
2 passed, 1 failed") ;;
    *) fail "wrong output: $out" ;;
  esac
}

# What one case exports or changes must not reach the next, even one at a time.
runner_keeps_a_case_to_itself() {
  fake_suite
  cat > "$R/test/install.sh" <<'EOF'
leaks() { export LEAKED=yes; }
clean() { [ -z "${LEAKED:-}" ] || fail "saw what the case before exported"; }
CASES="leaks clean"
EOF
  export OCNUS_TEST_JOBS=1
  run_suite install
  [ "$code" = 0 ] || fail "exited $code: $out"
}

runner_runs_cases_side_by_side() {
  fake_suite
  meeting_cases
  export OCNUS_TEST_JOBS=2 FAKE_WAITS=50
  run_suite install
  [ "$code" = 0 ] || fail "the two cases did not overlap: $out"
}

# OCNUS_TEST_JOBS=1 is for looking at one case at a time.
runner_runs_one_at_a_time_when_asked() {
  fake_suite
  meeting_cases
  export OCNUS_TEST_JOBS=1 FAKE_WAITS=10
  run_suite install
  [ "$code" = 1 ] || fail "exited $code, not 1: $out"
  case $out in
    *"FAIL: left: ran alone"*"1 passed, 1 failed") ;;
    *) fail "the two cases overlapped: $out" ;;
  esac
}

runner_refuses_a_bad_job_count() {
  fake_suite
  echo 'a() { :; }; CASES=a' > "$R/test/install.sh"
  local n
  for n in 0 -1 two 1.5; do
    export OCNUS_TEST_JOBS=$n
    run_suite install
    [ "$code" = 2 ] || fail "accepted OCNUS_TEST_JOBS='$n' (exit $code): $out"
    case $out in *OCNUS_TEST_JOBS*) ;; *) fail "did not name the setting for '$n': $out" ;; esac
  done
}

# A run that cannot write the pool still runs, as if it were alone.
runner_runs_alone_when_it_cannot_share() {
  fake_suite
  echo 'a() { :; }; CASES=a' > "$R/test/install.sh"
  mkdir -p "$HOME/.config/ocnus"
  echo 'not a folder' > "$(pool)"
  run_suite install
  [ "$code" = 0 ] || fail "exited $code: $out"
  case $out in
    *"could not write to $(pool)"*"1 passed") ;;
    *) fail "did not run, or did not say it cannot share: $out" ;;
  esac
}

# Alone, a run takes every processor: three cases meet on three.
runner_runs_one_case_per_processor_alone() {
  stub_getconf 3
  fake_suite
  meeting_cases one two three
  export FAKE_WAITS=50
  run_suite install
  [ "$code" = 0 ] || fail "the three cases did not all run at once: $out"
}

# Two runs that start together on two processors run no more than two cases
# at a time between them, and each finishes cases while the other goes on.
runner_shares_the_processors_between_runs() {
  stub_getconf 2
  local name a b
  for name in a b; do
    fake_suite "$TMP/$name"
    kit_cases "$name" busy:one busy:two busy:three busy:four
  done
  start_suite "$TMP/a" a
  a=$started
  start_suite "$TMP/b" b
  b=$started
  # Hold the first cases until both runs are going and the slots are full.
  within 100 at_least 2 "$(pool)/runs/*" || fail "both runs did not start"
  within 100 at_least 2 "$FAKE/live/*" || fail "the first cases did not start"
  : > "$FAKE/go"
  end_suite "$a" a
  [ "$code" = 0 ] || fail "the first run failed: $out"
  end_suite "$b" b
  [ "$code" = 0 ] || fail "the second run failed: $out"
  [ "$(sort -n "$FAKE/most" | tail -n 1)" = 2 ] || fail "more than two cases ran at once: $(tr '\n' ' ' < "$FAKE/most")"
  awk '{ if (!($1 in first)) first[$1] = NR; last[$1] = NR }
       END { exit !(first["a"] < last["b"] && first["b"] < last["a"]) }' "$FAKE/ends" ||
    fail "one run finished all its cases before the other finished one: $(tr '\n' ' ' < "$FAKE/ends")"
  ! at_least 1 "$(pool)/*/*" || fail "the runs left entries in the pool: $(ls "$(pool)"/*)"
}

# A run with OCNUS_TEST_JOBS set runs that many cases at once even while
# another run holds every slot.
runner_runs_its_own_number_beside_other_runs() {
  stub_getconf 2
  local h j
  fake_suite "$TMP/h"
  kit_cases h hold:one hold:two
  fake_suite "$TMP/j"
  meeting_cases
  export FAKE_WAITS=50
  start_suite "$TMP/h" h
  h=$started
  within 100 at_least 2 "$FAKE/held.*" || fail "the first run did not hold both slots"
  start_suite "$TMP/j" j 2
  j=$started
  end_suite "$j" j
  [ "$code" = 0 ] || fail "the run with OCNUS_TEST_JOBS=2 did not run two at once: $out"
  : > "$FAKE/release"
  end_suite "$h" h
  [ "$code" = 0 ] || fail "the run holding the slots failed: $out"
}

# A case of a run with OCNUS_TEST_JOBS set takes a processor from the runs
# that share.
runner_counts_a_run_of_its_own_number_for_the_others() {
  stub_getconf 2
  local j s
  fake_suite "$TMP/j"
  kit_cases j hold:one
  fake_suite "$TMP/s"
  kit_cases s busy:one busy:two busy:three
  : > "$FAKE/go"
  start_suite "$TMP/j" j 1
  j=$started
  within 100 at_least 1 "$FAKE/held.*" || fail "the run with OCNUS_TEST_JOBS=1 did not start"
  start_suite "$TMP/s" s
  s=$started
  end_suite "$s" s
  [ "$code" = 0 ] || fail "the run that shares failed: $out"
  [ "$(sort -n "$FAKE/most" | tail -n 1)" = 1 ] || fail "the run that shares ran more than one at once: $(tr '\n' ' ' < "$FAKE/most")"
  : > "$FAKE/release"
  end_suite "$j" j
  [ "$code" = 0 ] || fail "the run with OCNUS_TEST_JOBS=1 failed: $out"
}

# stop_a_run_holding_the_slots <signal> <group|main>: on two processors, start
# run a, whose first two cases hold both slots and whose last two leave notes,
# and run b, whose two cases meet. Then send the signal to a's process group,
# as Ctrl-C or kill -9 in a terminal does, or to its main process alone. $a and
# $b are the two runs.
stop_a_run_holding_the_slots() {
  local target
  stub_getconf 2
  fake_suite "$TMP/a"
  kit_cases a hold:one hold:two note:three note:four
  fake_suite "$TMP/b"
  meeting_cases
  export FAKE_WAITS=50
  start_suite "$TMP/a" a
  a=$started
  within 100 at_least 2 "$FAKE/held.*" || fail "the first run did not hold both slots"
  start_suite "$TMP/b" b
  b=$started
  within 100 at_least 2 "$(pool)/runs/*" || fail "the second run did not start"
  target=$a
  [ "$2" = main ] || target=-$a
  { kill "-$1" -- "$target"; wait "$a"; } 2>/dev/null
}

# Remove the folders the stopped run left behind, once all of it has ended.
remove_what_the_stopped_run_left() {
  local note d
  for note in "$FAKE"/held.*; do
    [ ! -e "$note" ] || while read -r d; do
      case $d in /*) rm -rf "$d" ;; esac
    done < "$note"
  done
}

# The cases the stopped run had going run to their end, and keep their slots
# till then. Then the other run gets both, and none of the stopped run's other
# cases starts.
the_slots_come_back_when_its_cases_end() {
  local f
  : > "$FAKE/release"
  end_suite "$b" b
  [ "$code" = 0 ] || fail "the second run did not get both slots: $out"
  within 100 gone "-$a" || { kill -9 -- "-$a" 2>/dev/null; fail "the stopped run's workers did not end"; }
  for f in "$FAKE"/ran.*; do
    [ ! -e "$f" ] || fail "the stopped run started ${f##*.}"
  done
  remove_what_the_stopped_run_left
}

# kill -9 on the whole run kills the cases it had going, so the other run
# takes their slots at once.
runner_takes_the_slots_of_a_run_killed_with_kill_9() {
  local a b
  stop_a_run_holding_the_slots KILL group
  end_suite "$b" b
  [ "$code" = 0 ] || fail "the second run did not get both slots: $out"
  remove_what_the_stopped_run_left
}

runner_takes_the_slots_of_a_run_stopped_with_ctrl_c() {
  local a b
  stop_a_run_holding_the_slots INT group
  the_slots_come_back_when_its_cases_end
}

runner_starts_no_cases_for_a_run_that_was_killed() {
  local a b
  stop_a_run_holding_the_slots KILL main
  the_slots_come_back_when_its_cases_end
}

# --- one test run at a time -------------------------------------------------

# Whether the run named $1 has said it is waiting its turn, with $2 runs ahead
# of it.
says_it_waits() {
  local ahead="$2 are"
  [ "$2" != 1 ] || ahead="1 is"
  grep -q "^waiting for its turn: test runs on this machine go one at a time, and $ahead ahead of this one$" "$TMP/$1.out" 2>/dev/null
}

# On two processors, start run a, whose one case holds its slot until
# $FAKE/release is there. $a is the run.
a_run_holds_a_slot() {
  stub_getconf 2
  fake_suite "$TMP/a"
  kit_cases a hold:one
  start_suite "$TMP/a" a
  a=$started
  within 100 at_least 1 "$FAKE/held.*" || fail "the first run did not start its case"
}

# Set to one at a time with the case's own ocnus, as the human sets it,
# runs that start while another is going start no case, and say they are
# waiting and how many runs are ahead. Once it ends, the next has both
# processors, and runs every case before the one after it starts one.
runner_runs_one_at_a_time_in_the_order_they_started() {
  local a b c
  "$E" tests queue >/dev/null || fail "ocnus tests queue exited non-zero"
  a_run_holds_a_slot
  fake_suite "$TMP/b"
  kit_cases b busy:one busy:two busy:three
  fake_suite "$TMP/c"
  kit_cases c busy:one busy:two
  start_suite "$TMP/b" b
  b=$started
  within 100 says_it_waits b 1 || fail "the second run did not say one run is ahead of it: $(cat "$TMP/b.out")"
  start_suite "$TMP/c" c
  c=$started
  within 100 says_it_waits c 2 || fail "the third run did not say two runs are ahead of it: $(cat "$TMP/c.out")"
  # A run that shares would have taken the free slot by now.
  sleep 1
  ! at_least 1 "$FAKE/live/*" || fail "a run started a case while the first was going: $(ls "$FAKE/live")"
  : > "$FAKE/release"
  end_suite "$a" a
  [ "$code" = 0 ] || fail "the first run failed: $out"
  # The second run's first cases take both slots, and are held there until
  # the third run has said that one run is ahead of it now.
  within 100 at_least 2 "$FAKE/live/*" || fail "the second run did not take both slots: $(ls "$FAKE/live")"
  within 100 says_it_waits c 1 || fail "the third run did not say when one run was ahead of it: $(cat "$TMP/c.out")"
  : > "$FAKE/go"
  end_suite "$b" b
  [ "$code" = 0 ] || fail "the second run failed: $out"
  end_suite "$c" c
  [ "$code" = 0 ] || fail "the third run failed: $out"
  [ "$(sort -n "$FAKE/most" | tail -n 1)" = 2 ] || fail "not two cases at once, as two processors take: $(tr '\n' ' ' < "$FAKE/most")"
  awk '$2 == "b" { lastb = NR } $1 == "start" && $2 == "c" && !firstc { firstc = NR }
       END { exit !(lastb && firstc && lastb < firstc) }' "$FAKE/order" ||
    fail "the third run started a case before the second had run all of its: $(tr '\n' ' ' < "$FAKE/order")"
  ! at_least 1 "$(pool)/*/*" || fail "the runs left entries in the pool: $(ls "$(pool)"/*)"
}

# A run with OCNUS_TEST_JOBS set waits its turn too, when they go one at a
# time, though it would otherwise start at once.
runner_waits_its_turn_with_its_own_number() {
  local a j
  "$E" tests queue >/dev/null || fail "ocnus tests queue exited non-zero"
  a_run_holds_a_slot
  fake_suite "$TMP/j"
  kit_cases j note:one note:two
  start_suite "$TMP/j" j 2
  j=$started
  within 100 says_it_waits j 1 || fail "the run with OCNUS_TEST_JOBS=2 did not say it is waiting: $(cat "$TMP/j.out")"
  sleep 1
  ! at_least 1 "$FAKE/ran.*" || fail "the run with OCNUS_TEST_JOBS=2 started a case while the first was going"
  : > "$FAKE/release"
  end_suite "$a" a
  [ "$code" = 0 ] || fail "the first run failed: $out"
  end_suite "$j" j
  [ "$code" = 0 ] || fail "the run with OCNUS_TEST_JOBS=2 failed: $out"
  at_least 2 "$FAKE/ran.j.*" || fail "the run with OCNUS_TEST_JOBS=2 did not run its cases"
}

# stop_the_run_ahead <signal>: one at a time, run b waits behind run a, whose
# one case holds one of two slots. Then the signal goes to a's process group,
# as Ctrl-C or kill -9 in its terminal sends it. $a and $b are the two runs.
stop_the_run_ahead() {
  "$E" tests queue >/dev/null || fail "ocnus tests queue exited non-zero"
  a_run_holds_a_slot
  fake_suite "$TMP/b"
  kit_cases b note:one note:two
  start_suite "$TMP/b" b
  b=$started
  within 100 says_it_waits b 1 || fail "the second run did not say it is waiting: $(cat "$TMP/b.out")"
  { kill "-$1" -- "-$a"; wait "$a"; } 2>/dev/null
}

# kill -9 leaves the run's entry in the pool, which the run waiting finds
# has no process, so it starts.
runner_starts_the_next_run_once_the_one_ahead_is_killed() {
  local a b
  stop_the_run_ahead KILL
  end_suite "$b" b
  [ "$code" = 0 ] || fail "the run waiting did not start once the one ahead was killed: $out"
  at_least 2 "$FAKE/ran.b.*" || fail "the run waiting did not run its cases"
  remove_what_the_stopped_run_left
}

# After Ctrl-C the case the run had going holds its slot to its end, and the
# run waiting starts beside it, in the other slot.
runner_starts_the_next_run_once_the_one_ahead_is_stopped_with_ctrl_c() {
  local a b
  stop_the_run_ahead INT
  end_suite "$b" b
  [ "$code" = 0 ] || fail "the run waiting did not start once the one ahead was stopped: $out"
  at_least 2 "$FAKE/ran.b.*" || fail "the run waiting did not run its cases"
  : > "$FAKE/release"
  within 100 gone "-$a" || { kill -9 -- "-$a" 2>/dev/null; fail "the stopped run's case did not end"; }
  remove_what_the_stopped_run_left
}

# Set back to share, a run that starts while another is going runs beside
# it, and so does one when "tests" is anything but queue.
runner_shares_unless_set_to_queue() {
  local a b
  "$E" tests queue >/dev/null || fail "ocnus tests queue exited non-zero"
  "$E" tests share >/dev/null || fail "ocnus tests share exited non-zero"
  a_run_holds_a_slot
  fake_suite "$TMP/b"
  kit_cases b note:one
  start_suite "$TMP/b" b
  end_suite "$started" b
  [ "$code" = 0 ] || fail "set back to share, the run did not run beside the one going: $out"
  case $out in *waiting*) fail "set back to share, the run waited: $out" ;; esac
  printf '%s\n' '{"tests":"Queue"}' > "$HOME/.config/ocnus/settings.json"
  start_suite "$TMP/b" b
  end_suite "$started" b
  [ "$code" = 0 ] || fail "with \"tests\": \"Queue\", the run did not run beside the one going: $out"
  case $out in *waiting*) fail "with \"tests\": \"Queue\", the run waited: $out" ;; esac
  : > "$FAKE/release"
  end_suite "$a" a
  [ "$code" = 0 ] || fail "the run holding a slot failed: $out"
}

# `ocnus tests ls` lists the runs of run.sh going, each started in a folder
# of the case's own and named by it: one at a time, the run holding a slot
# has its turn, and the one behind it waits, holding none. Once the first has
# ended, the one that waited has its turn, unmarked, and holds its slot.
runner_lists_the_runs_going() {
  local a b out
  "$E" tests queue >/dev/null || fail "ocnus tests queue exited non-zero"
  mkdir -p "$TMP/a" "$TMP/b"
  cd "$TMP/a" || return
  a_run_holds_a_slot
  cd "$TMP/b" || return
  fake_suite "$TMP/b"
  kit_cases b busy:one
  start_suite "$TMP/b" b
  b=$started
  cd "$TMP" || return
  within 100 says_it_waits b 1 || fail "the second run did not say it is waiting: $(cat "$TMP/b.out")"
  out=$("$E" tests ls --json 2>&1) || fail "tests ls --json exited non-zero: $out"
  jq -e --argjson a "$a" --argjson b "$b" '.tests == "queue" and .cpus == 2 and
    (.runs | map([.name, .pid, .state, .doing, .mark, .slots, .holds])) == [
      ["a", $a, "turn", "its turn", null, 1, "1/2"],
      ["b", $b, "wait", "waiting", null, 0, "0/2"]]' <<< "$out" >/dev/null ||
    fail "tests ls --json did not list the run having its turn, then the one waiting: $out"
  out=$("$E" tests ls 2>&1) || fail "tests ls exited non-zero: $out"
  printf '%s\n' "$out" | grep -qE '^  a +its turn +[0-9][0-9dhms ]* ago +1/2 processors$' ||
    fail "tests ls did not say the first run has its turn: $out"
  printf '%s\n' "$out" | grep -qE '^  b +waiting +[0-9][0-9dhms ]* ago +0/2 processors$' ||
    fail "tests ls did not say the second run is waiting: $out"
  : > "$FAKE/release"
  end_suite "$a" a
  [ "$code" = 0 ] || fail "the first run failed: $out"
  within 100 at_least 1 "$FAKE/live/*" || fail "the second run did not start its case once the first ended"
  out=$("$E" tests ls --json 2>&1) || fail "tests ls --json exited non-zero: $out"
  jq -e --argjson b "$b" '(.runs | map([.name, .pid, .state, .doing, .mark, .slots, .holds])) == [
      ["b", $b, "turn", "its turn", null, 1, "1/2"]]' <<< "$out" >/dev/null ||
    fail "once the first run ended, tests ls --json did not say the run that waited has its turn: $out"
  : > "$FAKE/go"
  end_suite "$b" b
  [ "$code" = 0 ] || fail "the second run failed: $out"
}

# --- each case's times --------------------------------------------------------

# What a run printed, with the pid in what the shell says of a case it killed
# made the same each time.
same_pids() { printf '%s\n' "$1" | sed -E 's/: *[0-9]+ Killed/: PID Killed/'; }

# Asked to, a run writes a line for each case to the file named: its wall,
# user and sys times in seconds, whether it passed, its area and its name, in
# the order the cases are listed, not the order they end. Otherwise it prints
# what it prints when it is not asked.
runner_writes_each_case_times_when_asked() {
  fake_suite
  cat > "$R/test/install.sh" <<'EOF'
slow() { sleep 1; }
bad() { fail "it failed"; }
dies() { kill -9 $$; }
CASES="slow bad dies"
EOF
  echo 'last() { :; }; CASES=last' > "$R/test/task.sh"
  export OCNUS_TEST_JOBS=4
  run_suite install task
  local plain=$out plain_code=$code times=$TMP/times w u s rest
  local re='^[0-9]+\.[0-9]+ [0-9]+\.[0-9]+ [0-9]+\.[0-9]+$'
  case $plain in *Killed*) ;; *) fail "the shell did not say the case was killed, without the setting: $plain" ;; esac
  # A file there already is emptied, not added to.
  echo 'an old line' > "$times"
  export OCNUS_TEST_TIMES=$times
  run_suite install task
  [ "$code" = "$plain_code" ] || fail "exited $code with the setting, and $plain_code without"
  [ "$(same_pids "$out")" = "$(same_pids "$plain")" ] ||
    fail "printed other than it does without the setting:
--- with it
$out
--- without it
$plain"
  [ "$(cut -d ' ' -f 4- "$times")" = "passed install slow
failed install bad
failed install dies
passed task last" ] || fail "not a line per case, in the order listed: $(cat "$times")"
  while read -r w u s rest; do
    [[ "$w $u $s" =~ $re ]] || fail "the times are not three numbers of seconds: $w $u $s $rest"
  done < "$times"
  read -r w rest < "$times"
  [ "${w%%.*}" -ge 1 ] 2>/dev/null || fail "the case that sleeps a second took less: $w"
}

# A file the run cannot write is refused before any case runs, as a bad
# OCNUS_TEST_JOBS is.
runner_refuses_a_times_file_it_cannot_write() {
  fake_suite
  echo 'a() { : > "$FAKE/ran"; }; CASES=a' > "$R/test/install.sh"
  export OCNUS_TEST_TIMES=$TMP/nowhere/times
  run_suite install
  [ "$code" = 2 ] || fail "exited $code, not 2: $out"
  case $out in *OCNUS_TEST_TIMES*) ;; *) fail "did not name the setting: $out" ;; esac
  case $out in *passed*) fail "ran cases anyway: $out" ;; esac
  [ ! -e "$FAKE/ran" ] || fail "the case ran"
}

# The repo's instructions say how to ask for the times, and point to the
# report of where a run's time goes, which is there.
runner_times_are_in_the_instructions_for_agents() {
  grep -qF OCNUS_TEST_TIMES "$ROOT/CLAUDE.md" || fail "CLAUDE.md does not say how to ask for each case's times"
  grep -qF test/TIMES.md "$ROOT/CLAUDE.md" || fail "CLAUDE.md does not point to test/TIMES.md"
  [ -s "$ROOT/test/TIMES.md" ] || fail "test/TIMES.md is not there"
}

CASES="runner_runs_every_area_by_default runner_reports_cases_in_the_order_listed
  runner_counts_failures_and_exits_non_zero runner_hides_what_a_passing_case_prints
  runner_counts_a_fail_in_a_subshell runner_says_where_it_was_stopped
  runner_runs_only_the_areas_named
  runner_refuses_an_unknown_area runner_refuses_an_area_with_no_cases
  runner_refuses_an_area_that_does_not_load runner_notices_a_case_that_dies
  runner_keeps_a_case_to_itself runner_runs_cases_side_by_side
  runner_runs_one_at_a_time_when_asked runner_refuses_a_bad_job_count
  runner_runs_alone_when_it_cannot_share runner_runs_one_case_per_processor_alone
  runner_shares_the_processors_between_runs runner_runs_its_own_number_beside_other_runs
  runner_counts_a_run_of_its_own_number_for_the_others
  runner_takes_the_slots_of_a_run_killed_with_kill_9
  runner_takes_the_slots_of_a_run_stopped_with_ctrl_c
  runner_starts_no_cases_for_a_run_that_was_killed
  runner_runs_one_at_a_time_in_the_order_they_started runner_waits_its_turn_with_its_own_number
  runner_starts_the_next_run_once_the_one_ahead_is_killed
  runner_starts_the_next_run_once_the_one_ahead_is_stopped_with_ctrl_c
  runner_shares_unless_set_to_queue runner_lists_the_runs_going
  runner_writes_each_case_times_when_asked runner_refuses_a_times_file_it_cannot_write
  runner_times_are_in_the_instructions_for_agents"
