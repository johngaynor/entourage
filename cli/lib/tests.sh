# How the runs of entourage's own tests on this machine use its processors.
# Sourced by cli/entourage.

# `npm test`, which is test/run.sh, runs its cases side by side, and test
# runs going at the same time share the machine's processors between them.
# That is share, and it is the default. With queue, the runs go one at a
# time instead: a run that starts while another is going waits its turn, in
# the order the runs started, and then has every processor. The choice is
# "tests" in the settings file (settings.sh), "share" or "queue", and share
# when the file leaves it out. test/run.sh reads it with jq each time a run
# starts, so every run that starts after a change follows it.

#
# `entourage tests run <command>` is the other half: it runs a repo's test
# command, any repo's, whole suite or part, and records the test run in the
# host's readings (host.sh) while recording is on. The build phase's skills
# run every test command through it.

# What `entourage tests` takes after it.
TAKES_TESTS='share or queue, or nothing to say which is set (--json for programs), or run and a test command'
TESTS_RUN_USAGE='usage: entourage tests run <command> [<arg>...], like: entourage tests run npm test'

# entourage tests [share|queue|--json]: say how test runs use the
# processors, or set it. --json prints it as one line for programs, with the
# file it is kept in, for a Herdr mod. share and queue write "tests" into the
# settings file as archive_set writes "archive": everything is checked before
# the file is touched, and the new file is checked before it takes the old
# one's place, so a refusal or a failure leaves the file as it was.
# entourage tests run <command> runs a test command (tests_run).
cmd_tests() {
  if [ "${1:-}" = run ]; then
    shift
    tests_run "$@"
  fi
  case $# in
    0) tests_show plain ;;
    1)
      case $1 in
        --json) tests_show json ;;
        share | queue) tests_set "$1" ;;
        *) die "'$1' is not share or queue. entourage tests takes $TAKES_TESTS." ;;
      esac
      ;;
    *) die "usage: entourage tests [share|queue|--json]: it takes $TAKES_TESTS" ;;
  esac
}

# Say which is set: plain, for a person, or json, for programs, as
# {"file":…,"tests":"share"}.
tests_show() {
  need_jq
  settings_check
  if [ "$1" = json ]; then
    printf '{"file":"%s","tests":"%s"}\n' "$(json_str "$SETTINGS")" "$SET_TESTS"
  elif [ "$SET_TESTS" = queue ]; then
    say "Test runs go one at a time: a run that starts while another is going waits its turn, in the order the runs started, then has every processor."
    say "Have them share the processors with: entourage tests share"
  else
    say "Test runs share the processors: runs going at the same time run one case per processor between them."
    say "Have them go one at a time with: entourage tests queue"
  fi
}

# Write "tests": "share" or "queue" into the settings file. With no file yet,
# the new one starts from the defaults, so that it names every profile.
tests_set() {
  local want=$1 tmp ok=0
  need_jq
  settings_check
  mkdir -p "${SETTINGS%/*}"
  tmp=$SETTINGS.entourage.$$
  if { if [ -e "$SETTINGS" ]; then cat "$SETTINGS"; else settings_default; fi; } |
      jq --arg v "$want" '.tests = $v' > "$tmp" 2>/dev/null &&
    [ "$(SETTINGS=$tmp; settings_load && printf '%s' "$SET_TESTS")" = "$want" ] &&
    mv -f "$tmp" "$SETTINGS"; then
    ok=1
  fi
  rm -f "$tmp"
  [ "$ok" = 1 ] || die "could not change $SETTINGS, so it is as it was."
  settings_check
  if [ "$want" = queue ]; then
    say "Test runs go one at a time now. The next one to start while another is going waits its turn."
  else
    say "Test runs share the processors now. The next one to start runs beside any that are going."
  fi
}

# --- a test run ---------------------------------------------------------------

# entourage tests run <command> [<arg>...]: run a test command as it is, and
# record it as a test run while recording the host is on. The command's
# output goes straight through, it gets this command's stdin, and this
# command exits as it did. A test run is told from any other command by
# being run through this, in entourage's repo and in every other.
#
# It is recorded only while the host folder is there, with a card and a repo:
# the card ENTOURAGE_CARD names, a card ID, of the space ENTOURAGE_SPACE
# names, which `task build` gives its agent, and the repo of the folder it
# runs in, which has to be one of that space's. The env file cannot set
# either (load_env). Otherwise, and when sqlite3, perl or time is missing,
# it becomes the command, and records nothing.
#
# The run is the job `time -l -o <file> <command>`, macOS's /usr/bin/time,
# which writes into the file, in the host folder, how long the command took,
# the CPU it and everything it waited for used, and the largest process's
# peak memory: numbers only, whatever the run's length, so a run between two
# readings is there too. The job's row goes in test_runs as it starts, with
# its card, repo, start and the job's pid, and the fingerprint of its
# command, cmd: the first 15 hex digits of the SHA-256 of its arguments, each
# ended by a NUL, as a number. It is the same for the same command, so that
# `host report` can set runs of the same command in the same repo against
# each other, and the command's text cannot be read back from it. It is all
# that is kept of the command line. While the job runs, the sampler adds up
# the memory of its processes every second, and writes the most it saw to
# the row. When the job ends, the row gets its end and the figures, and what
# this command and the sampler used beside the job, watch_secs, which counts
# as recording's own CPU, the fingerprint's shasum included. On INT, TERM or
# HUP, the signal goes on to the command, the row gets its end at once, then
# its figures once the job has ended.
TESTS_JOB='' TESTS_ID='' TESTS_GOT=''
tests_run() {
  local out started ended sampler='' code again figures secs cpu peak watch cmd
  [ "$#" -gt 0 ] || die "$TESTS_RUN_USAGE"
  tests_run_repo || exec "$@"
  host_table >/dev/null 2>&1 || true
  # time writes into this file. Made here, just before the job starts, so
  # that with the host folder gone since, after `host off`, the command runs
  # unrecorded.
  out=$HOST_DIR/run.$$
  { : > "$out"; } 2>/dev/null || exec "$@"
  # The fingerprint, worked out in this shell's child, so that its CPU counts
  # in watch_secs. Without shasum it is empty, and the run is still recorded.
  cmd=$(printf '%s\0' "$@" | /usr/bin/shasum -a 256 2>/dev/null) || cmd=
  cmd=${cmd:0:15}
  case $cmd in
    *[!0-9a-f]*) cmd=NULL ;;
    ???????????????) cmd=$((16#$cmd)) ;;
    *) cmd=NULL ;;
  esac
  started=$(date +%s)
  trap 'tests_run_pass INT' INT
  trap 'tests_run_pass TERM' TERM
  trap 'tests_run_pass HUP' HUP
  # bash ignores Ctrl-C and Ctrl-\ in what it starts in the background, and
  # cannot undo that for it, so perl puts them back as they are for a command
  # run in the foreground, then runs time. The job is in this command's
  # process group, so a Ctrl-C in its terminal, or a kill of the group,
  # reaches it as it would reach the command run alone. <&0: bash would
  # otherwise give the job no stdin.
  perl -e '$SIG{INT} = $SIG{QUIT} = "DEFAULT"; exec { $ARGV[0] } @ARGV or do { print STDERR "entourage: $ARGV[0]: $!\n"; exit 127 }' \
    time -l -o "$out" "$@" <&0 &
  TESTS_JOB=$!
  TESTS_ID=$(store "$HOST_DB" "insert into test_runs (card, repo, started, pid, cmd)
    values ($(sql_str "$TESTS_CARD"), $(sql_str "$TESTS_REPO"), $started, $TESTS_JOB, $cmd); select last_insert_rowid();") || TESTS_ID=
  case $TESTS_ID in *[!0-9]*) TESTS_ID= ;; esac
  if [ -n "$TESTS_ID" ]; then
    tests_run_watch "$TESTS_JOB" "$TESTS_ID" &
    sampler=$!
  fi
  # A signal cuts the wait short, and went on to the command: wait again,
  # which gives how the job ended once it has. 127 says the job was waited
  # for already, and code holds how it ended.
  code=0
  wait "$TESTS_JOB" || code=$?
  while [ -n "$TESTS_GOT" ]; do
    TESTS_GOT=
    again=0
    wait "$TESTS_JOB" 2>/dev/null || again=$?
    [ "$again" = 127 ] || code=$again
  done
  if [ -n "$sampler" ]; then
    kill "$sampler" 2>/dev/null || true
    wait "$sampler" 2>/dev/null || true
  fi
  if [ -n "$TESTS_ID" ]; then
    # time's figures: seconds, CPU seconds and peak MB, each - when it wrote
    # none, as when it was stopped too.
    figures=$(LC_ALL=C awk '
      function isnum(v) { return v ~ /^[0-9]+(\.[0-9]+)?$/ }
      $2 == "real" && $4 == "user" && $6 == "sys" && isnum($1) && isnum($3) && isnum($5) { real = $1; cpu = $3 + $5; got = 1 }
      / maximum resident set size$/ && $1 ~ /^[0-9]+$/ { peak = $1 }
      END {
        if (got) printf "%.2f %.2f", real, cpu; else printf "- -"
        if (peak != "") printf " %.0f\n", peak / 1048576; else print " -"
      }' "$out" 2>/dev/null) || figures=
    read -r secs cpu peak <<< "$figures"
    # This shell's own CPU, then that of all it has run and waited for: the
    # job, the sampler and every tool they ran. A builtin, so not in a
    # subshell, which would count only its own.
    watch=
    if times > "$out" 2>/dev/null; then
      watch=$(LC_ALL=C awk -v job="${cpu:--}" '
        function took(t,   m, s) { m = t; sub(/m.*/, "", m); s = t; sub(/^[0-9]*m/, "", s); sub(/s$/, "", s); return m * 60 + s }
        { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+m[0-9.]+s$/) { all += took($i); got = 1 } }
        END { if (!got) exit; w = all - (job == "-" ? 0 : job); printf "%.2f\n", (w > 0 ? w : 0) }' "$out" 2>/dev/null) || watch=
    fi
    [ -n "$secs" ] && [ "$secs" != - ] || secs=NULL
    [ -n "$cpu" ] && [ "$cpu" != - ] || cpu=NULL
    [ -n "$peak" ] && [ "$peak" != - ] || peak=NULL
    ended=$(date +%s)
    store "$HOST_DB" "update test_runs set ended = $ended, secs = coalesce($secs, $ended - started),
      cpu_secs = $cpu, watch_secs = ${watch:-NULL}, cut = 0,
      mem_mb = case when $peak is null then mem_mb when mem_mb is null or mem_mb < $peak then $peak else mem_mb end
      where id = $TESTS_ID;" || true
  fi
  rm -f "$out"
  exit "$code"
}

# Set TESTS_CARD and TESTS_REPO to the card and repo a test run run here is
# recorded as, or fail when it is not to be recorded (tests_run). The repo is
# the folder holding the git common dir of the folder this runs in, which is
# the same for the repo's checkout and every worktree of it, the task's or
# one made to check a test on the default branch. It is named as the
# space's links name it, by its folder's name.
TESTS_CARD='' TESTS_REPO=''
tests_run_repo() {
  local space=${ENTOURAGE_SPACE:-} card=${ENTOURAGE_CARD:-} common top line real
  [ -d "$HOST_DIR" ] || return 1
  [[ $card =~ $CARD_RE ]] || return 1
  valid_name "$space" && [ -d "$SPACES/$space" ] || return 1
  have_sqlite || return 1
  type -P perl >/dev/null 2>&1 && type -P time >/dev/null 2>&1 || return 1
  common=$(git rev-parse --git-common-dir 2>/dev/null) || return 1
  [ -n "$common" ] || return 1
  case $common in /*) ;; *) common=$PWD/$common ;; esac
  top=$(cd "$common/.." 2>/dev/null && pwd -P) || return 1
  while IFS= read -r line; do
    real=$(cd "$line" 2>/dev/null && pwd -P) || continue
    [ "$real" = "$top" ] || continue
    line=${line%/}
    TESTS_REPO=${line##*/}
    TESTS_CARD=$(printf '%s' "$card" | tr '[:lower:]' '[:upper:]')
    return 0
  done < <(space_repos "$SPACES/$space")
  return 1
}

# The trap for a signal, $1: send it on to the command, the job's child, as
# a terminal would, and give the row its end now, in case this command is
# killed next. time itself ignores INT, and would leave its figures unwritten
# if TERM or HUP stopped it, so it is not sent one.
tests_run_pass() {
  TESTS_GOT=$1
  [ -z "$TESTS_JOB" ] || pkill -"$1" -P "$TESTS_JOB" 2>/dev/null || true
  [ -z "$TESTS_ID" ] ||
    store "$HOST_DB" "update test_runs set ended = $(date +%s) where id = $TESTS_ID and ended is null;" || true
}

# The sampler, run in the background: while the job $1 runs, it adds up the
# RSS of the job and every process under it, from ps every second, with the
# walk host_agents does (HOST_WALK), and writes the most it has seen to the
# row $2 whenever that grows. A ps line that does not start with three
# numbers is skipped, and nothing but those numbers is read.
tests_run_watch() {
  local job=$1 id=$2 top=0 now
  while kill -0 "$job" 2>/dev/null; do
    now=$(ps -A -o pid=,ppid=,rss= 2>/dev/null | LC_ALL=C awk -v root="$job" "$HOST_WALK"'
      $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ { there[$1] = 1; kids[$2] = kids[$2] " " $1; rss[$1] = $3 }
      END { p[1] = root; q = walk(1, p); for (h = 0; h < q; h++) kb += rss[procs[h]]; printf "%.0f\n", kb / 1024 }') || now=
    case $now in '' | *[!0-9]*) now=0 ;; esac
    if [ "$now" -gt "$top" ]; then
      top=$now
      store "$HOST_DB" "update test_runs set mem_mb = $top where id = $id and (mem_mb is null or mem_mb < $top);" || true
    fi
    sleep 1
  done
}
