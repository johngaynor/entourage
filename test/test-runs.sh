# Tests for `ocnus tests ls` (cli/lib/tests.sh), which lists the runs of
# ocnus's own tests going on this machine, from the pool test/run.sh keeps,
# and how each uses the processors. A run going is a sleep started in the
# folder its line should name, with an entry in the case's pool, and a gone
# run is an entry whose process has ended. Sourced by test/run.sh.

# The case's pool and settings file, in its own HOME.
runs_pool() { printf '%s' "$HOME/.config/ocnus/test-runs"; }
settings_path() { printf '%s' "$HOME/.config/ocnus/settings.json"; }

# going <folder>: start a process in the folder, made if need be, as a run
# going there, with its pid in GOING. It ends by itself after two minutes,
# and end_runs ends it sooner.
GOING='' GOINGS=''
going() {
  mkdir -p "$1"
  (cd "$1" && exec /bin/sleep 120) </dev/null >/dev/null 2>&1 &
  GOING=$!
  GOINGS="$GOINGS $GOING"
}

# End every process `going` started.
end_runs() {
  # shellcheck disable=SC2086
  [ -z "$GOINGS" ] || kill $GOINGS 2>/dev/null
  wait 2>/dev/null
  GOINGS=''
}

# Set GONE to the pid of a process that has ended, as a run killed with
# kill -9 leaves its entry in the pool.
GONE=''
gone_pid() {
  /bin/sleep 0 &
  GONE=$!
  wait "$GONE"
}

# Put an entry in the pool for each name given, as run.sh names them:
# run_entries in runs/, <number>.<pid>.<kind>, and slot_entries in slots/,
# <number>.<worker's pid>.<run's pid>.
run_entries() {
  local n
  mkdir -p "$(runs_pool)/runs" "$(runs_pool)/slots"
  for n in "$@"; do : > "$(runs_pool)/runs/$n"; done
}
slot_entries() {
  local n
  mkdir -p "$(runs_pool)/runs" "$(runs_pool)/slots"
  for n in "$@"; do : > "$(runs_pool)/slots/$n"; done
}

# Every folder and file in the pool, a line each.
pool_snapshot() { (cd "$(runs_pool)" 2>/dev/null && find . -print | LC_ALL=C sort); }

# `tests ls --json`, which must exit zero and print one line.
ls_json() {
  local out
  out=$("$E" tests ls --json 2>&1) || fail "tests ls --json exited non-zero: $out"
  [ "$(printf '%s\n' "$out" | grep -c '')" = 1 ] || fail "tests ls --json is not one line: $out"
  printf '%s' "$out"
}

# `tests ls`, which must exit zero.
ls_plain() {
  local out
  out=$("$E" tests ls 2>&1) || fail "tests ls exited non-zero: $out"
  printf '%s' "$out"
}

# The first line `tests` prints: the sentence for the setting.
setting_sentence() { "$E" tests 2>&1 | sed -n 1p; }

# Whether tests ls has a line for a run matching the pattern $1, an extended
# regular expression from the name to the processors.
has_run_line() {
  printf '%s\n' "$2" | grep -qE "^  $1\$" || fail "tests ls has no line like '$1': $2"
}

# A stand-in for ps that answers `ps -o pid=,etime= -p <pid>,<pid>...` as ps
# does, for the pids asked about alone, from the lines given, "<pid> <etime>"
# each. It runs the real one for anything else.
stub_etimes() {
  printf '%s\n' "$@" > "$TMP/etimes"
  cat > "$TMP/bin/ps" <<EOF
#!/usr/bin/env bash
if [ "\$#" = 4 ] && [ "\$1 \$2 \$3" = '-o pid=,etime= -p' ]; then
  for p in \$(printf '%s' "\$4" | tr , ' '); do
    awk -v p="\$p" '\$1 == p { printf "%5s %11s\n", \$1, \$2 }' "$TMP/etimes"
  done
  exit 0
fi
PATH=/usr/bin:/bin exec ps "\$@"
EOF
  chmod +x "$TMP/bin/ps"
}

# --- the runs going ---------------------------------------------------------

# A line for each run going, in the order the runs started: by number, then
# by pid for two that took one number, as run.sh counts them, whatever order
# the names sort in. A run started in a task's folder of a space, in a
# worktree there or in the folder itself, is named by its card, and one
# elsewhere by its folder's name. A space reached through a link is found
# too, since a run's folder is its real path. A run whose process has gone,
# and an entry whose name does not parse, have no line, and the pool is left
# as it was.
tests_ls_lists_the_runs_going() {
  local a b c d g first second want before out
  going "$P/demo/tasks/lab-241-some-title/ocnus"; a=$GOING
  going "$P/demo/tasks/lab-7"; b=$GOING
  going "$TMP/clone/ocnus"; c=$GOING
  mkdir -p "$TMP/elsewhere/tasks"
  ln -s "$TMP/elsewhere" "$P/linked"
  going "$TMP/elsewhere/tasks/abc-9-in-a-linked-space/web"; d=$GOING
  gone_pid; g=$GONE
  run_entries "10.$c.share" "2.$a.share" "11.$d.jobs" "2.$b.wait" "3.$g.share" \
    "x.$a.share" "0.$b.share" "4.$c.other" "5.$c"
  if [ "$a" -lt "$b" ]; then
    first=$a second=$b want='LAB-241 LAB-7'
  else
    first=$b second=$a want='LAB-7 LAB-241'
  fi
  want="$want ocnus ABC-9"
  before=$(pool_snapshot)
  out=$(ls_json)
  [ "$(jq -r '[.runs[].name] | join(" ")' <<< "$out" 2>&1)" = "$want" ] ||
    fail "tests ls --json did not list $want, in that order: $out"
  jq -e --argjson first "$first" --argjson second "$second" --argjson c "$c" --argjson d "$d" '
    .runs | map([.number, .pid]) == [[2, $first], [2, $second], [10, $c], [11, $d]]' <<< "$out" >/dev/null ||
    fail "tests ls --json did not give each run its number and pid: $out"
  jq -e --arg tasks "$P/demo/tasks" --arg clone "$TMP/clone/ocnus" \
    --arg linked "$TMP/elsewhere/tasks/abc-9-in-a-linked-space/web" '
    (.runs | map({(.name): [.card, .folder]}) | add) == {
      "LAB-241": ["LAB-241", ($tasks + "/lab-241-some-title/ocnus")],
      "LAB-7": ["LAB-7", ($tasks + "/lab-7")],
      "ocnus": [null, $clone],
      "ABC-9": ["ABC-9", $linked]}' <<< "$out" >/dev/null ||
    fail "tests ls --json did not give each run its card and folder: $out"
  out=$(ls_plain)
  [ "$(printf '%s\n' "$out" | sed -n 1p)" = "$(setting_sentence)" ] ||
    fail "tests ls did not open with the setting's sentence as tests says it: $out"
  [ "$(printf '%s\n' "$out" | sed 1d | awk '{ print $1 }' | tr '\n' ' ')" = "$want " ] ||
    fail "tests ls did not list $want, a line each, in that order: $out"
  [ "$(pool_snapshot)" = "$before" ] ||
    fail "tests ls changed the pool: $(diff <(printf '%s\n' "$before") <(pool_snapshot))"
  end_runs
}

# What each run is doing, in its words, how long ago it started, from ps's
# etime, and the cases it has going out of the processors. A slot counts only
# while its worker answers, a slot of a run that is not going counts for none,
# and a run with OCNUS_TEST_JOBS set can hold more than there are. With
# getconf failing there are 4, as run.sh counts them.
tests_ls_says_how_each_run_is_going() {
  local a b c d w g n out
  "$E" tests queue >/dev/null || fail "ocnus tests queue exited non-zero"
  going "$TMP/runs/one"; a=$GOING
  going "$TMP/runs/two"; b=$GOING
  going "$TMP/runs/three"; c=$GOING
  going "$TMP/runs/four"; d=$GOING
  going "$TMP/worker"; w=$GOING
  gone_pid; g=$GONE
  stub_getconf 10
  stub_etimes "$a 00:50" "$b 13:02" "$c 01:05:09" "$d 2-03:04:05"
  run_entries "1.$a.share" "2.$b.wait" "3.$c.jobs" "4.$d.share"
  slot_entries "1.$w.$a" "2.$w.$a" "3.$w.$a" "4.$w.$a" "5.$w.$a" "6.$g.$a" "7.$g.$a" \
    "8.$w.$d" "9.$w.$d" "x.$w.$d" "10.$w.$g"
  n=11
  while [ "$n" -le 22 ]; do slot_entries "$n.$w.$c"; n=$((n + 1)); done
  out=$(ls_json)
  jq -e '.cpus == 10 and (.runs | map([.name, .state, .doing, .age, .slots, .holds])) == [
    ["one", "turn", "its turn", "50s", 5, "5/10"],
    ["two", "wait", "waiting", "13m 02s", 0, "0/10"],
    ["three", "jobs", "OCNUS_TEST_JOBS", "1h 05m", 12, "12/10"],
    ["four", "share", "sharing", "2d 03h", 2, "2/10"]]' <<< "$out" >/dev/null ||
    fail "tests ls --json did not say how each run is going: $out"
  out=$(ls_plain)
  has_run_line 'one +its turn +50s ago +5/10 processors' "$out"
  has_run_line 'two +waiting +13m 02s ago +0/10 processors' "$out"
  has_run_line 'three +OCNUS_TEST_JOBS \(old mode\) +1h 05m ago +12/10 processors' "$out"
  has_run_line 'four +sharing \(old mode\) +2d 03h ago +2/10 processors' "$out"
  printf '#!/usr/bin/env bash\nexit 1\n' > "$TMP/bin/getconf"
  out=$(ls_json)
  jq -e '.cpus == 4 and (.runs | map(.holds)) == ["5/4", "0/4", "12/4", "2/4"]' <<< "$out" >/dev/null ||
    fail "with getconf failing, tests ls --json did not count 4 processors: $out"
  end_runs
}

# --- the setting and the mark -----------------------------------------------

# The setting is what `tests` says, and a run going the other way from it is
# marked old mode, with a tip that says what the mark means. With queue, the
# first run going, a share entry, has its turn, though the entry of a run
# that has gone is numbered before it, and a share or a jobs entry behind it
# started before the switch; a wait entry is not marked. With share, a wait
# entry started before the switch, and the rest are not marked. A jobs entry
# with no run going ahead of it is not marked with queue either.
tests_ls_marks_a_run_from_before_the_switch() {
  local a b c d g out
  going "$TMP/runs/one"; a=$GOING
  going "$TMP/runs/two"; b=$GOING
  going "$TMP/runs/three"; c=$GOING
  going "$TMP/runs/four"; d=$GOING
  gone_pid; g=$GONE
  run_entries "1.$g.share" "2.$a.share" "3.$b.share" "4.$c.jobs" "5.$d.wait"
  "$E" tests queue >/dev/null || fail "ocnus tests queue exited non-zero"
  out=$(ls_json)
  jq -e --argjson set "$("$E" tests --json)" '.file == $set.file and .tests == $set.tests and .tests == "queue"' \
    <<< "$out" >/dev/null || fail "tests ls --json did not give the setting as tests --json does: $out"
  jq -e '(.runs | map([.name, .state, .mark, .tip])) == [
    ["one", "turn", null, null],
    ["two", "share", "old mode", "Started before the switch to queue, so it still shares the processors"],
    ["three", "jobs", "old mode", "Started before the switch to queue, so it still runs beside the runs ahead of it"],
    ["four", "wait", null, null]]' <<< "$out" >/dev/null ||
    fail "with queue, tests ls --json did not mark the share and jobs runs behind the first: $out"
  out=$(ls_plain)
  [ "$(printf '%s\n' "$out" | sed -n 1p)" = "$(setting_sentence)" ] ||
    fail "tests ls did not say the runs go one at a time as tests does: $out"
  has_run_line 'one +its turn +[0-9][0-9dhms ]* ago +0/[0-9]+ processors' "$out"
  has_run_line 'two +sharing \(old mode\) +[0-9][0-9dhms ]* ago +0/[0-9]+ processors' "$out"
  has_run_line 'three +OCNUS_TEST_JOBS \(old mode\) +[0-9][0-9dhms ]* ago +0/[0-9]+ processors' "$out"
  has_run_line 'four +waiting +[0-9][0-9dhms ]* ago +0/[0-9]+ processors' "$out"
  "$E" tests share >/dev/null || fail "ocnus tests share exited non-zero"
  out=$(ls_json)
  jq -e --argjson set "$("$E" tests --json)" '.file == $set.file and .tests == $set.tests and .tests == "share"' \
    <<< "$out" >/dev/null || fail "tests ls --json did not give the setting as tests --json does: $out"
  jq -e '(.runs | map([.name, .state, .mark, .tip])) == [
    ["one", "share", null, null],
    ["two", "share", null, null],
    ["three", "jobs", null, null],
    ["four", "wait", "old mode", "Started before the switch to share, so it still waits its turn"]]' <<< "$out" >/dev/null ||
    fail "with share, tests ls --json did not mark the run waiting alone: $out"
  out=$(ls_plain)
  [ "$(printf '%s\n' "$out" | sed -n 1p)" = "$(setting_sentence)" ] ||
    fail "tests ls did not say the runs share as tests does: $out"
  has_run_line 'one +sharing +[0-9][0-9dhms ]* ago +0/[0-9]+ processors' "$out"
  has_run_line 'four +waiting \(old mode\) +[0-9][0-9dhms ]* ago +0/[0-9]+ processors' "$out"
  rm -f "$(runs_pool)/runs/2.$a.share" "$(runs_pool)/runs/3.$b.share"
  "$E" tests queue >/dev/null || fail "ocnus tests queue exited non-zero"
  out=$(ls_json)
  jq -e '(.runs | map([.name, .state, .mark])) == [["three", "jobs", null], ["four", "wait", null]]' <<< "$out" >/dev/null ||
    fail "with queue, tests ls --json marked a jobs run with no run going ahead of it: $out"
  end_runs
}

# herdr/README.md's Test runs one at a time names `ocnus tests ls` and says
# what old mode means, and README.md names it with the other `ocnus tests`
# commands. The case's copy of the repo has no READMEs, so they are read
# where the tests are.
readmes_describe_tests_ls() {
  local part
  part=$(awk '/^#+ / { on = ($0 == "### Test runs one at a time") } on' "$ROOT/herdr/README.md")
  [ -n "$part" ] || { fail "herdr/README.md has no Test runs one at a time"; return; }
  case $part in *'ocnus tests ls'*) ;; *) fail "herdr/README.md's Test runs one at a time does not name ocnus tests ls" ;; esac
  grep -qE '`old mode`.{0,200}started before the switch' <<< "$(printf '%s' "$part" | tr '\n' ' ')" ||
    fail "herdr/README.md's Test runs one at a time does not say that old mode marks a run started before the switch"
  grep -qE '^ocnus tests ls +#' "$ROOT/README.md" || fail "README.md's block of ocnus tests commands does not name ocnus tests ls"
}

# --- no run, and what it cannot read ----------------------------------------

# Whether tests ls says in one line that no run is going, with the sentence
# `tests` opens with, for the setting $1, and --json gives no runs, the note
# and the setting.
says_no_runs() {
  local out
  out=$(ls_plain)
  [ "$out" = "No test runs going. $(setting_sentence)" ] ||
    fail "tests ls did not say in one line that no run is going, with the setting ($1): $out"
  out=$(ls_json)
  jq -e --arg set "$1" --arg file "$(settings_path)" '
    .runs == [] and .note == "No test runs going" and .tests == $set and .file == $file and (.cpus | type) == "number"' \
    <<< "$out" >/dev/null || fail "tests ls --json did not give no runs, the note and the setting ($1): $out"
}

# Whether tests ls, alone and with --json, stops with the one line $1.
stops_with() {
  local out args
  for args in ls 'ls --json'; do
    # shellcheck disable=SC2086
    if out=$("$E" tests $args 2>&1); then fail "tests $args exited zero: $out"; fi
    [ "$out" = "$1" ] || fail "tests $args did not stop with: $1. It said: $out"
    [ "$(printf '%s\n' "$out" | grep -c '')" = 1 ] || fail "tests $args did not stop in one line: $out"
  done
}

# With no run going it says so in one line, with the setting's sentence, and
# --json gives no runs and the note: with no pool, with an empty one, and with
# one that holds only entries whose process has gone or whose name does not
# parse, which it leaves as they are. It runs no ps or lsof for that. When it
# cannot read the settings or the pool, or there is no jq, it stops with one
# line that says why, the same with --json, and the settings as `tests`
# refuses them.
tests_ls_with_no_runs_says_so() {
  local g before want
  stub ps
  stub lsof
  says_no_runs share
  mkdir -p "$(runs_pool)/runs" "$(runs_pool)/slots"
  says_no_runs share
  gone_pid; g=$GONE
  run_entries "1.$g.share" "2.$g.wait" "x.1.share"
  slot_entries "1.$g.$g"
  before=$(pool_snapshot)
  "$E" tests queue >/dev/null || fail "ocnus tests queue exited non-zero"
  says_no_runs queue
  [ "$(pool_snapshot)" = "$before" ] ||
    fail "tests ls changed the pool: $(diff <(printf '%s\n' "$before") <(pool_snapshot))"
  [ ! -e "$TMP/ps-calls.log" ] || fail "tests ls ran ps with no run going: $(cat "$TMP/ps-calls.log")"
  [ ! -e "$TMP/lsof-calls.log" ] || fail "tests ls ran lsof with no run going: $(cat "$TMP/lsof-calls.log")"
  printf '%s\n' '{"tests":"one"}' > "$(settings_path)"
  if want=$("$E" tests 2>&1); then fail "tests exited zero with settings that are not valid: $want"; fi
  case $want in "ocnus: $(settings_path) is not valid settings: "*) ;; *) fail "tests did not refuse the settings: $want" ;; esac
  stops_with "$want"
  rm -f "$(settings_path)"
  rm -rf "$(runs_pool)"
  echo 'not a folder' > "$(runs_pool)"
  stops_with "ocnus: cannot read the test runs going: $(runs_pool) is not a folder. Move it aside, and the next test run makes it again."
  rm -f "$(runs_pool)"
  mkdir -p "$(runs_pool)"
  echo 'not a folder' > "$(runs_pool)/runs"
  stops_with "ocnus: cannot read the test runs going: $(runs_pool)/runs is not a folder. Move it aside, and the next test run makes it again."
  hide_cmd jq
  if want=$("$E" tests 2>&1); then fail "tests exited zero without jq: $want"; fi
  case $want in *'jq is not installed'*) ;; *) fail "tests did not say jq is missing: $want" ;; esac
  stops_with "$want"
}

CASES="tests_ls_lists_the_runs_going tests_ls_says_how_each_run_is_going
  tests_ls_marks_a_run_from_before_the_switch readmes_describe_tests_ls
  tests_ls_with_no_runs_says_so"
