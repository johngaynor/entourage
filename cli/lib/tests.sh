# How the runs of ocnus's own tests on this machine use its processors.
# Sourced by cli/ocnus.

# `npm test`, which is test/run.sh, runs its cases side by side, and test
# runs going at the same time share the machine's processors between them.
# That is share, and it is the default. With queue, the runs go one at a
# time instead: a run that starts while another is going waits its turn, in
# the order the runs started, and then has every processor. The choice is
# "tests" in the settings file (settings.sh), "share" or "queue", and share
# when the file leaves it out. test/run.sh reads it with jq each time a run
# starts, so every run that starts after a change follows it.
#
# `ocnus tests ls` lists the runs going, from the pool test/run.sh keeps
# them in, and how each uses the processors (tests_ls). It only reads.

#
# `ocnus tests run <command>` is the other half: it runs a repo's test
# command, any repo's, whole suite or part, and records the test run in the
# host's readings (host.sh) while recording is on. The build phase's skills
# run every test command through it.

# What `ocnus tests` takes after it.
TAKES_TESTS='share or queue, or nothing to say which is set (--json for programs), or ls to list the test runs going (ls --json for programs), or run and a test command'
TESTS_RUN_USAGE='usage: ocnus tests run <command> [<arg>...], like: ocnus tests run npm test'
TESTS_LS_USAGE='usage: ocnus tests ls [--json]: it lists the test runs going on this machine (--json for programs)'

# ocnus tests [share|queue|--json]: say how test runs use the
# processors, or set it. --json prints it as one line for programs, with the
# file it is kept in, for a Herdr mod. share and queue write "tests" into the
# settings file as archive_set writes "archive": everything is checked before
# the file is touched, and the new file is checked before it takes the old
# one's place, so a refusal or a failure leaves the file as it was.
# ocnus tests ls [--json] lists the test runs going (tests_ls), and
# ocnus tests run <command> runs a test command (tests_run).
cmd_tests() {
  if [ "${1:-}" = run ]; then
    shift
    tests_run "$@"
  fi
  if [ "${1:-}" = ls ]; then
    shift
    case $# in
      0) tests_ls plain ;;
      1)
        [ "$1" = --json ] || die "$TESTS_LS_USAGE"
        tests_ls json
        ;;
      *) die "$TESTS_LS_USAGE" ;;
    esac
    return 0
  fi
  case $# in
    0) tests_show plain ;;
    1)
      case $1 in
        --json) tests_show json ;;
        share | queue) tests_set "$1" ;;
        *) die "'$1' is not share or queue. ocnus tests takes $TAKES_TESTS." ;;
      esac
      ;;
    *) die "usage: ocnus tests [share|queue|--json] or ocnus tests ls [--json]: it takes $TAKES_TESTS" ;;
  esac
}

# Set TESTS_SENTENCE to the sentence that says how the test runs use the
# processors, as the settings loaded say, for `tests` and `tests ls` alike.
TESTS_SENTENCE=''
tests_sentence() {
  if [ "$SET_TESTS" = queue ]; then
    TESTS_SENTENCE='Test runs go one at a time: a run that starts while another is going waits its turn, in the order the runs started, then has every processor.'
  else
    TESTS_SENTENCE='Test runs share the processors: runs going at the same time run one case per processor between them.'
  fi
}

# Say which is set: plain, for a person, or json, for programs, as
# {"file":…,"tests":"share"}.
tests_show() {
  need_jq
  settings_check
  tests_sentence
  if [ "$1" = json ]; then
    printf '{"file":"%s","tests":"%s"}\n' "$(json_str "$SETTINGS")" "$SET_TESTS"
  elif [ "$SET_TESTS" = queue ]; then
    say "$TESTS_SENTENCE"
    say "Have them share the processors with: ocnus tests share"
  else
    say "$TESTS_SENTENCE"
    say "Have them go one at a time with: ocnus tests queue"
  fi
}

# Write "tests": "share" or "queue" into the settings file. With no file yet,
# the new one starts from the defaults, so that it names every profile.
tests_set() {
  local want=$1 tmp ok=0
  need_jq
  settings_check
  mkdir -p "${SETTINGS%/*}"
  tmp=$SETTINGS.ocnus.$$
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

# --- the test runs going ------------------------------------------------------

# `ocnus tests ls` lists the runs of ocnus's own tests going on this
# machine, from the pool test/run.sh keeps in test-runs in ocnus's folder
# (see the comment at the top of test/run.sh):
#   runs/<number>.<pid>.<share|jobs|wait>      a run going, numbered in the
#                                              order the runs started
#   slots/<number>.<worker's pid>.<run's pid>  a case being run
# It only reads. An entry whose name does not parse is left out, and so is
# one whose process has gone, as after kill -9, found as `entry` in run.sh
# finds it. Either is left where it is, for a run to remove.
#
# The pool does not say which setting a run started under, and a run that
# waited its turn becomes a share entry, or a jobs one, just as a run that
# never waited is. So what a run is doing, and its mark, go by the setting
# now and the order the runs started in. A run is ahead of another when it
# has a lower number, or the same number and a lower pid, as ahead() in
# run.sh counts it, and only the runs going count:
#   - with queue, a share entry with no run ahead of it has its turn, and a
#     share or jobs entry with one ahead started before the switch, so it
#     still runs beside the runs ahead of it;
#   - with share, a wait entry started before the switch, so it still waits.
# A run that started before the switch is marked old mode.
TESTS_POOL=$ENT_HOME/test-runs
# A task's folder, tasks/<card>-<short name> or tasks/<card>, as task_folder
# (finish.sh) finds one. The card is the first group.
TESTS_TASK_RE='^([A-Za-z][A-Za-z0-9]*-[0-9]+)(-.*)?$'

# ocnus tests ls [--json]: list the test runs going, in the order they
# started, which is the order the waiting ones get their turns. Plain, for a
# person, it prints the setting's sentence as `tests` says it, then a line for
# each run: its name, what it is doing with its mark, how long ago it started
# and its processors. json, for programs, prints one line:
#   {"file": <the settings file>, "tests": "share" | "queue",
#    "cpus": <the processors>, "note": "No test runs going" | null,
#    "runs": [{"number", "pid", "name", "card", "folder", "state", "doing",
#              "mark", "tip", "age", "slots", "holds"}...]}
# A run's name is its card when it was started in a task's folder, its
# folder's name otherwise, and pid <pid> when its folder cannot be found.
# card is null outside a task, and folder is null when it cannot be found.
# state is share, wait, jobs or turn, and doing
# gives its words: sharing, waiting, OCNUS_TEST_JOBS and its turn. mark is
# "old mode" or null, and tip says what the mark means, or is null. age is how
# long ago the run started, its wait for a turn included, as took_text words
# it. slots is how many cases it has going, and holds is those out of the
# processors, as 5/10, the processors counted as run.sh counts them.
#
# With no run going, plain says so in one line with the setting's sentence.
# When jq, the settings or the pool cannot be read, it stops as `tests`
# does, saying why in one line. With no run going it runs no ps or lsof;
# otherwise it runs one ps for how long ago each started, and on a machine
# with no /proc, such as macOS, one lsof for the folder each runs in.
tests_ls() {
  local mode=$1 re f name n p k w i lines='' plist='' etimes=' ' out line cur
  local cpus root roots=() task card note=null sep='' wn=0 wd=0 wa=0
  local nums=() pids=() kinds=() ages=() folders=() names=() cards=() slots=()
  need_jq
  settings_check
  tests_sentence
  for f in "$TESTS_POOL" "$TESTS_POOL/runs" "$TESTS_POOL/slots"; do
    [ -e "$f" ] || [ -L "$f" ] || continue
    [ -d "$f" ] || die "cannot read the test runs going: $f is not a folder. Move it aside, and the next test run makes it again."
    [ -r "$f" ] && [ -x "$f" ] || die "cannot read the test runs going in $f: check its owner and permissions."
  done
  # Each run going, as "<number> <pid> <kind>".
  re='^([1-9][0-9]*)\.([1-9][0-9]*)\.(share|jobs|wait)$'
  for f in "$TESTS_POOL"/runs/*; do
    name=${f##*/}
    [[ $name =~ $re ]] || continue
    n=${BASH_REMATCH[1]} p=${BASH_REMATCH[2]} k=${BASH_REMATCH[3]}
    kill -0 "$p" 2>/dev/null || continue
    lines="$lines$n $p $k"$'\n'
    plist=$plist${plist:+,}$p
  done
  if [ -n "$lines" ]; then
    # How long ago each started, as " <pid>=<seconds>". A run ps gives no
    # line for has gone since.
    out=$(ps -o pid=,etime= -p "$plist" 2>/dev/null) || true
    while read -r p w; do
      case $p in '' | *[!0-9]*) continue ;; esac
      etime_secs "$w"
      [ -z "$ETIME_SECS" ] || etimes="$etimes$p=$ETIME_SECS "
    done <<< "$out"
    while read -r n p k; do
      case $etimes in *" $p="*) ;; *) continue ;; esac
      w=${etimes#*" $p="}
      took_text "${w%% *}"
      nums+=("$n") pids+=("$p") kinds+=("$k") ages+=("$TOOK") folders+=('') slots+=(0)
    done < <(printf '%s' "$lines" | LC_ALL=C sort -k1,1n -k2,2n)
  fi
  if [ "${#pids[@]}" -gt 0 ]; then
    # The folder each runs in: /proc's link on Linux, or else lsof's word,
    # from /usr/sbin on macOS, which a command Herdr starts may not have on
    # its PATH.
    if [ -L "/proc/$$/cwd" ]; then
      i=0
      while [ "$i" -lt "${#pids[@]}" ]; do
        folders[$i]=$(readlink "/proc/${pids[$i]}/cwd" 2>/dev/null) || folders[$i]=''
        i=$((i + 1))
      done
    else
      PATH=$PATH:/usr/sbin:/sbin
      out=$(lsof -a -d cwd -Fpn -p "$plist" 2>/dev/null) || true
      cur=-1
      while IFS= read -r line; do
        case $line in
          p*) if tests_ls_index "${line#p}"; then cur=$TESTS_I; else cur=-1; fi ;;
          n*) [ "$cur" -lt 0 ] || folders[$cur]=${line#n} ;;
        esac
      done <<< "$out"
    fi
    # Each run's name: its card in a task's folder of one of the spaces, the
    # task folders compared as their real paths, as the folder is given.
    for f in "$SPACES"/*/; do
      [ -d "${f}tasks" ] || continue
      root=$(cd -P "${f}tasks" 2>/dev/null && pwd) || continue
      roots+=("$root")
    done
    i=0
    while [ "$i" -lt "${#pids[@]}" ]; do
      f=${folders[$i]} card=''
      for root in ${roots[@]+"${roots[@]}"}; do
        case $f in "$root"/*) ;; *) continue ;; esac
        task=${f#"$root"/}
        task=${task%%/*}
        if [[ $task =~ $TESTS_TASK_RE ]]; then
          card=$(printf '%s' "${BASH_REMATCH[1]}" | tr '[:lower:]' '[:upper:]')
        fi
        break
      done
      cards[$i]=$card
      if [ -n "$card" ]; then names[$i]=$card
      elif [ -z "$f" ]; then names[$i]="pid ${pids[$i]}"
      elif [ -n "${f##*/}" ]; then names[$i]=${f##*/}
      else names[$i]=$f
      fi
      i=$((i + 1))
    done
    # The cases each has going: its slots whose worker answers.
    re='^[0-9]+\.([1-9][0-9]*)\.([1-9][0-9]*)$'
    for f in "$TESTS_POOL"/slots/*; do
      name=${f##*/}
      [[ $name =~ $re ]] || continue
      w=${BASH_REMATCH[1]} p=${BASH_REMATCH[2]}
      tests_ls_index "$p" || continue
      kill -0 "$w" 2>/dev/null || continue
      slots[$TESTS_I]=$((slots[TESTS_I] + 1))
    done
  fi
  # The processors, as run.sh counts them.
  cpus=$(getconf _NPROCESSORS_ONLN 2>/dev/null) || cpus=''
  case $cpus in '' | *[!0-9]* | 0*) cpus=4 ;; esac

  if [ "$mode" = json ]; then
    [ "${#pids[@]}" -gt 0 ] || note='"No test runs going"'
    tests_ls_str "$SETTINGS"
    printf '{"file":"%s","tests":"%s","cpus":%s,"note":%s,"runs":[' "$TESTS_STR" "$SET_TESTS" "$cpus" "$note"
    i=0
    while [ "$i" -lt "${#pids[@]}" ]; do
      tests_ls_doing "$i"
      printf '%s{"number":%s,"pid":%s' "$sep" "${nums[$i]}" "${pids[$i]}"
      tests_ls_str "${names[$i]}"
      printf ',"name":"%s"' "$TESTS_STR"
      tests_ls_str "${cards[$i]}"
      if [ -n "${cards[$i]}" ]; then printf ',"card":"%s"' "$TESTS_STR"; else printf ',"card":null'; fi
      tests_ls_str "${folders[$i]}"
      if [ -n "${folders[$i]}" ]; then printf ',"folder":"%s"' "$TESTS_STR"; else printf ',"folder":null'; fi
      printf ',"state":"%s","doing":"%s"' "$TESTS_STATE" "$TESTS_DOING"
      if [ -n "$TESTS_MARK" ]; then printf ',"mark":"%s","tip":"%s"' "$TESTS_MARK" "$TESTS_TIP"; else printf ',"mark":null,"tip":null'; fi
      printf ',"age":"%s","slots":%s,"holds":"%s/%s"}' "${ages[$i]}" "${slots[$i]}" "${slots[$i]}" "$cpus"
      sep=,
      i=$((i + 1))
    done
    printf ']}\n'
    return 0
  fi
  if [ "${#pids[@]}" = 0 ]; then
    say "No test runs going. $TESTS_SENTENCE"
    return 0
  fi
  say "$TESTS_SENTENCE"
  # A column for each part, as wide as its widest.
  i=0
  while [ "$i" -lt "${#pids[@]}" ]; do
    tests_ls_doing "$i"
    [ "${#names[$i]}" -le "$wn" ] || wn=${#names[$i]}
    [ "${#TESTS_WORDS}" -le "$wd" ] || wd=${#TESTS_WORDS}
    [ "$((${#ages[$i]} + 4))" -le "$wa" ] || wa=$((${#ages[$i]} + 4))
    i=$((i + 1))
  done
  i=0
  while [ "$i" -lt "${#pids[@]}" ]; do
    tests_ls_doing "$i"
    printf '  %-*s  %-*s  %-*s  %s processors\n' "$wn" "${names[$i]}" "$wd" "$TESTS_WORDS" "$wa" "${ages[$i]} ago" \
      "${slots[$i]}/$cpus"
    i=$((i + 1))
  done
}

# Set TESTS_I to the place in tests_ls's runs of the run whose pid is $1, or
# fail when it is not one of them.
TESTS_I=0
tests_ls_index() {
  TESTS_I=0
  while [ "$TESTS_I" -lt "${#pids[@]}" ]; do
    [ "${pids[$TESTS_I]}" != "$1" ] || return 0
    TESTS_I=$((TESTS_I + 1))
  done
  return 1
}

# Set TESTS_STATE, TESTS_DOING, TESTS_MARK and TESTS_TIP to what tests_ls's
# run $1 is doing, and TESTS_WORDS to its words with its mark, for a person.
# Only the runs going count, so a run with any before it in the list has one
# ahead.
TESTS_STATE='' TESTS_DOING='' TESTS_MARK='' TESTS_TIP='' TESTS_WORDS=''
tests_ls_doing() {
  local i=$1
  TESTS_STATE=${kinds[$i]} TESTS_MARK='' TESTS_TIP=''
  case $SET_TESTS:$TESTS_STATE in
    queue:share)
      if [ "$i" = 0 ]; then
        TESTS_STATE=turn
      else
        TESTS_MARK='old mode' TESTS_TIP='Started before the switch to queue, so it still shares the processors'
      fi
      ;;
    queue:jobs)
      [ "$i" = 0 ] ||
        TESTS_MARK='old mode' TESTS_TIP='Started before the switch to queue, so it still runs beside the runs ahead of it'
      ;;
    share:wait) TESTS_MARK='old mode' TESTS_TIP='Started before the switch to share, so it still waits its turn' ;;
  esac
  case $TESTS_STATE in
    share) TESTS_DOING=sharing ;;
    wait) TESTS_DOING=waiting ;;
    jobs) TESTS_DOING=OCNUS_TEST_JOBS ;;
    turn) TESTS_DOING='its turn' ;;
  esac
  TESTS_WORDS=$TESTS_DOING${TESTS_MARK:+ ($TESTS_MARK)}
}

# Set TESTS_STR to $1 as the inside of a JSON string. Only a string with
# something to escape starts a program, through json_str.
TESTS_STR=''
tests_ls_str() {
  case $1 in
    *[\\\"[:cntrl:]]*) TESTS_STR=$(json_str "$1") ;;
    *) TESTS_STR=$1 ;;
  esac
}

# Set ETIME_SECS to a time as ps's etime gives it, [[dd-]hh:]mm:ss, in
# seconds, or to nothing when it is not one.
ETIME_SECS=''
etime_secs() {
  local t=$1 d=0 h=0 m s x
  ETIME_SECS=''
  case $t in *-*) d=${t%%-*} t=${t#*-} ;; esac
  case $t in *:*:*) h=${t%%:*} t=${t#*:} ;; esac
  case $t in *:*) m=${t%%:*} s=${t#*:} ;; *) return 0 ;; esac
  for x in "$d" "$h" "$m" "$s"; do
    case $x in '' | *[!0-9]*) return 0 ;; esac
  done
  ETIME_SECS=$((10#$d * 86400 + 10#$h * 3600 + 10#$m * 60 + 10#$s))
}

# --- a test run ---------------------------------------------------------------

# ocnus tests run <command> [<arg>...]: run a test command as it is, and
# record it as a test run while recording the host is on. The command's
# output goes straight through, it gets this command's stdin, and this
# command exits as it did. A test run is told from any other command by
# being run through this, in ocnus's repo and in every other.
#
# It is recorded only while the host folder is there, with a card and a repo:
# the card OCNUS_CARD names, a card ID, of the space OCNUS_SPACE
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
# ended by a NUL, as a number. It is the same for the same command,
# and the command's text cannot be read back from it. It is all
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
  perl -e '$SIG{INT} = $SIG{QUIT} = "DEFAULT"; exec { $ARGV[0] } @ARGV or do { print STDERR "ocnus: $ARGV[0]: $!\n"; exit 127 }' \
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
  local space=${OCNUS_SPACE:-} card=${OCNUS_CARD:-} common top line real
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
