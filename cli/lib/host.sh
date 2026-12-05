# Recording the host: how hard the machine ocnus runs on works while its
# agents are open. Sourced by cli/ocnus.
#
# Recording is off until the human turns it on with `host on`, and it is on
# while the host folder is there. `host off` stops the recorder and deletes
# the folder, every reading with it. While it is on, the recorder is one
# terminal in herdr-core, named ocnus-host, running `ocnus host
# record`. `task new`, `task start` and `task build` wake it (host_wake), so
# it starts with the first agent. It takes a reading every 10 seconds while
# an agent is open, and exits once none is. Nothing starts it with the
# machine: no launchd agent, no login item, and no --keep on its terminal, so
# after a restart it starts again only with the next agent.
#
# A reading is numbers only: CPU, memory, disk, network, and power and heat,
# from macOS's own tools, run as the human, with no admin rights, and nothing
# sent off the machine. It holds no app's name, command line, window title,
# file or prompt, and no address, host or site reached, or the network's
# name. It keeps the CPU and memory of ocnus's agents, every process
# under a terminal labelled with a space, apart from everything else on the
# host, which is one number each, and the recorder's own CPU apart from both.
# A process outside those terminals is never written down, not even its pid.
#
# With each reading go the shares of those terminals, one each: the CPU and
# memory of every process under it, the commands its agent started included,
# so that no process counts toward two, and the shares add up to the agents'
# totals. A share names its terminal's work by the card its labels give, the
# phase its tab gives, and the step that card is in, from the hand-off store,
# which the recorder only ever reads. `host report` ranks the steps and
# phases by them.
#
# Each reading also counts the agents open as working or waiting, and each
# share says which its agent was. An agent is working while it takes its
# turn, as herdr-core's status for its terminal says, and waiting while it is
# open but its turn has ended, it waits on the human in its tab, it hit an
# error, or it reports no status. A tab that holds its shell alone is not
# open, so it is neither. `host report` shows, for each number of agents
# working, how much of the time the host was at its limit, and from which
# number the host was the limit.
#
# Beside the readings go the test runs: each run of a repo's tests that an
# agent starts through `ocnus tests run` (tests.sh), with its card and
# repo, when it started, how long it took, the CPU it used and the most
# memory it held at once. A test run is named by its card and repo alone.
# Its command is kept only as a fingerprint, a number the same for the same
# command and from which its text cannot be read back, and nothing else of
# its command line is kept. `host report` ranks the test runs too, and sets
# runs of the same command in the same repo against each other to say how
# much slower they were with more agents working.
#
# With each reading go the shares of the test runs going then, too, each
# worked out as a terminal's is, from the processes under the run's job,
# which are in their terminal's share as well. A run that ended since the
# reading before gets the rest of its CPU in the next one. `host report`
# names the cards' steps and the test runs going in the longest stretches
# when the CPU or memory was at its limit.
#
# While recording is on, `task new` and `task build` start claude with hooks
# that mark its agent's time (host_hooks): cli/host-mark appends a word and
# the time, to the millisecond, to a file for the agent's card and phase, as
# the session starts and stops, a prompt is given, a tool starts and ends,
# and a tool asks for permission. It never reads what the hook is given, so
# a marks file holds no prompt, reply, command, file or tool output. With
# each reading goes the split of each open agent's seconds, worked out from
# those marks (host_splits): on the host, while its tools run, and waiting
# on the model. The rest of the time its agent was open is neither, such as
# waiting on the human. `host report` says where the steps' time went by
# them, and ends with its verdict on the host, which weighs each reading by
# the agents' time on the host in it: what to upgrade first, if anything.
#
# From the same marks, each wait on the model is kept too, as its start and
# end alone, by the reading it ended in. A wait is slow at over twice the
# median of every wait kept. When slow waits came while the CPU, memory and
# disk were all below their limit, `host report` says the network may be the
# cause, and when they were at least a tenth of the period's waits, and no
# resource was the one to upgrade, its verdict is that the network was the
# limit.
#
# `host report --card <space> <card> --json` gives a program the readings
# taken while each of a card's steps ran, as one line of JSON (host_card):
# the whole host's CPU and memory, with each step's start and end from the
# hand-off store, which it only reads.
#
# A share's card, phase and step, a split's, a wait's, and a test run's card
# and repo, are the only text the readings hold, and only the values
# ocnus gives them: a card ID, a phase, a step of it, and the name of
# one of the space's repos.
#
# Readings go in a SQLite file of their own, not the hand-off store, so that
# `host off` can delete every one of them and never a hand-off.

HOST_DIR=$ENT_HOME/host
HOST_DB=$HOST_DIR/readings.db
# The marks of the agents' time: a folder for each space, holding a file for
# each card's phase, as ABC-1.build.
HOST_MARKS=$HOST_DIR/marks
# The recorder's terminal in herdr-core. hc lets one live terminal hold a
# name, so a second wake fails, and there is never more than one recorder.
HOST_TERMINAL=ocnus-host
# Seconds between readings, and the longest gap a reading may cover: after a
# longer one, such as the machine sleeping, the recorder starts again from
# the new sample, with no reading for the gap.
HOST_EVERY=10
HOST_GAP=30
# Readings older than this many days are deleted, when a run starts and
# every HOST_PRUNE_EVERY readings.
HOST_KEEP_DAYS=90
HOST_PRUNE_EVERY=360

# One row a reading, each covering the secs before its at (seconds since
# 1970). Every column is a number, so no reading can hold a name.
#
# And one row a terminal labelled with a space, for each reading, by its at:
# the share of all cores' time its processes used, cpu, and the memory they
# held, mem_mb, which add up to the reading's cpu_agents and mem_agents_mb;
# whether its agent was open, as 1 or 0; whether it was working, as 1 or 0,
# in a column HOST_ADDED gives it; and its work. That is the card its
# ocnus.card label names, when it is a card ID; its phase, write-up when
# its tab is named after that card, as `task new` names it, and build
# otherwise; and the step that card is in, when it is one of that phase's.
# Each is empty when it is not known, and they are the only columns that are
# not numbers.
#
# And one row a test run (tests.sh): its card and its repo, the folder name
# the space's repos file gives, the only columns that are not numbers; when
# it started and ended, in seconds since 1970; how long it took, secs, to
# 0.01 s; the CPU its command and everything that command waited for used,
# cpu_secs; the most memory its processes held at once, mem_mb; the CPU that
# watching it used, watch_secs, which counts as recording's own; the pid of
# its job while it runs; cut, 1 when the recorder ended it, as its process
# had gone with no end written, after kill -9, and 0 otherwise; and the
# fingerprint of its command, cmd, in a column HOST_ADDED gives it. A value
# not known is empty. A cut run's CPU is what the recorder counted of it,
# and empty when it counted none.
#
# And one row a test run going, for each reading, by its at: run, the id of
# its row in test_runs; the share of all cores' time its processes used,
# cpu, and the memory they held, mem_mb, as for a terminal's share, which
# holds them too. The reading after a run ended has the rest of its CPU, and
# the most memory it held at once, its row's mem_mb.
#
# And one row an open agent with marks of its time, for each reading, by its
# at: its work, card, phase and step, as its share names it, and the seconds
# of the reading it was on the host, host_secs, and waiting on the model,
# model_secs, to the millisecond. The rest of the reading's secs is neither.
#
# And one row a wait on the model, written by the reading it ended in: the
# work of the agent that waited, card, phase and step, as its split names
# it, and when the wait started and ended, in seconds since 1970, to the
# millisecond. A wait that started before the reading keeps its real start.
HOST_TABLE='create table if not exists readings (
  at integer not null, secs integer not null, agents integer not null,
  cpu_busy real, cpu_system real, cpu_p real, cpu_e real, cpu_self real,
  cpu_agents real, cpu_rest real,
  mem_pressure integer, mem_used_mb integer, mem_agents_mb integer, mem_rest_mb integer,
  swap_used_mb integer, swap_ins integer, swap_outs integer, compressed_mb integer,
  disk_read_kb integer, disk_write_kb integer, disk_free_pct real);
create index if not exists readings_at on readings (at);
create table if not exists shares (
  at integer not null, card text, phase text, step text,
  open integer not null, cpu real, mem_mb integer);
create index if not exists shares_at on shares (at);
create table if not exists test_runs (
  id integer primary key, card text not null, repo text not null,
  started integer not null, ended integer, secs real, cpu_secs real,
  mem_mb integer, watch_secs real, pid integer, cut integer not null default 0);
create index if not exists test_runs_started on test_runs (started);
create table if not exists run_shares (
  at integer not null, run integer not null, cpu real, mem_mb integer);
create index if not exists run_shares_at on run_shares (at);
create table if not exists splits (
  at integer not null, card text, phase text, step text, host_secs real, model_secs real);
create index if not exists splits_at on splits (at);
create table if not exists model_waits (
  card text, phase text, step text, started real not null, ended real not null);
create index if not exists model_waits_ended on model_waits (ended);'
# The steps of each phase, as a share names them.
HOST_WRITE_UP_STEPS='define plan breakdown'
HOST_BUILD_STEPS='build review pr'
# The columns added since, each as its table and its name, with its type, one
# a line. host_table gives them to a store made before them, as to a new one.
HOST_ADDED='readings.net_in_kb integer
readings.net_out_kb integer
readings.net_wifi integer
readings.net_resent_pct real
readings.wifi_rssi integer
readings.wifi_noise integer
readings.on_battery integer
readings.low_power integer
readings.thermal integer
readings.cores integer
readings.working integer
readings.waiting integer
shares.working integer
test_runs.cmd integer'
# cores is how many cores the reading counted, so that a share of all cores'
# time can be made CPU time again: share * secs * cores / 100 seconds.
# working and waiting are how many of the agents open were working and how
# many were waiting (host_agents), and a share's working is 1 when its agent
# was working and 0 otherwise. A reading or share made before them has none.
# A test run's cmd is the fingerprint of its command (tests_run), and one
# made before it has none.
HOST_COLUMNS='at, secs, agents, cpu_busy, cpu_system, cpu_p, cpu_e, cpu_self,
  cpu_agents, cpu_rest, mem_pressure, mem_used_mb, mem_agents_mb, mem_rest_mb,
  swap_used_mb, swap_ins, swap_outs, compressed_mb,
  disk_read_kb, disk_write_kb, disk_free_pct,
  net_in_kb, net_out_kb, net_wifi, net_resent_pct, wifi_rssi, wifi_noise,
  on_battery, low_power, thermal, cores, working, waiting'

# Make the tables, and add the HOST_ADDED columns they do not have, all of
# them in one go.
host_table() {
  local have name type sql=
  store "$HOST_DB" "$HOST_TABLE" || return 1
  have=$(store "$HOST_DB" "select ' ' || (select group_concat('readings.' || name, ' ') from pragma_table_info('readings'))
    || ' ' || (select group_concat('shares.' || name, ' ') from pragma_table_info('shares'))
    || ' ' || (select group_concat('test_runs.' || name, ' ') from pragma_table_info('test_runs')) || ' ';") || return 1
  while read -r name type; do
    case $have in *" $name "*) ;; *) sql="${sql}alter table ${name%%.*} add column ${name#*.} $type; " ;; esac
  done <<< "$HOST_ADDED"
  [ -z "$sql" ] || store "$HOST_DB" "begin; ${sql}commit;"
}

HOST_USAGE='usage: ocnus host [on|off|report [<period>]|report --card <space> <card> --json] (see: ocnus help)'
HOST_PERIODS='a period is <n>d or <n>h back from now, like 7d or 12h; a day, like 2026-11-29; or two days and every day between, like 2026-11-01..2026-11-29'

# --- on and off -------------------------------------------------------------

# Say whether recording is on, and what it has.
host_show() {
  local row count first last state
  if [ ! -d "$HOST_DIR" ]; then
    say "Recording is off: ocnus keeps no readings of this machine. Turn it on with: ocnus host on"
    return 0
  fi
  say "Recording is on: a reading of CPU, memory, disk, network, and power and heat every $HOST_EVERY seconds while an ocnus agent is open."
  if have_sqlite && [ -f "$HOST_DB" ] &&
      row=$(store "$HOST_DB" "select count(*), coalesce(strftime('%Y-%m-%d %H:%M', min(at), 'unixepoch', 'localtime'), ''),
          coalesce(strftime('%Y-%m-%d %H:%M', max(at), 'unixepoch', 'localtime'), '') from readings;"); then
    IFS='|' read -r count first last <<< "$row"
    if [ "${count:-0}" -gt 0 ] 2>/dev/null; then say "  readings  $count, from $first to $last"
    else say "  readings  none yet"
    fi
  fi
  state=$(hc_cmd get "$HOST_TERMINAL" --json 2>/dev/null) || state=
  case $state in
    *'"state":"live"'* | *'"state": "live"'*) say "  recorder  running, as the terminal $HOST_TERMINAL in herdr-core" ;;
    *) say "  recorder  not running: it starts with the next agent" ;;
  esac
  say "  report    ocnus host report [<period>]"
  say "  off       ocnus host off, which deletes every reading"
}

host_on() {
  local os
  [ "$#" -eq 0 ] || die "$HOST_USAGE"
  os=$(uname -s 2>/dev/null) || os=
  [ "$os" = Darwin ] ||
    die "recording reads macOS's own tools, so it works on macOS only, and this machine is ${os:-not one uname can name}. Nothing was turned on."
  if [ -d "$HOST_DIR" ]; then
    say "Recording is already on. See it with: ocnus host report"
    host_wake
    return 0
  fi
  have_sqlite ||
    die "$SQLITE is not installed, and the readings are kept with it. Install it, then run this again."
  command -v jq >/dev/null 2>&1 ||
    die "jq is not installed, and the recorder reads herdr-core's terminals with it. Install it, then run this again."
  have_hc ||
    die "Herdr's hc is not installed, and the recorder runs in herdr-core. Install Herdr, then run this again:
  $HERDR_INSTALL"
  mkdir -p "$HOST_DIR" && chmod 700 "$HOST_DIR" || die "could not make $HOST_DIR, so recording is still off."
  host_table || {
    rm -rf "$HOST_DIR"
    die "could not make $HOST_DB, so recording is still off."
  }
  say "Recording is on: a reading of CPU, memory, disk, network, and power and heat every $HOST_EVERY seconds while an ocnus agent is open."
  say "  readings  $HOST_DB, kept for $HOST_KEEP_DAYS days"
  say "  report    ocnus host report [<period>]"
  say "  off       ocnus host off, which deletes every reading"
  host_wake
}

host_off() {
  local tries=0
  [ "$#" -eq 0 ] || die "$HOST_USAGE"
  if [ ! -d "$HOST_DIR" ]; then
    say "Recording is already off: ocnus keeps no readings of this machine."
    return 0
  fi
  # Stop the recorder before its folder goes, so that it writes nothing more.
  # hc kill hangs it up; --rm removes its terminal once it has exited.
  if have_hc; then
    hc_cmd kill "$HOST_TERMINAL" >/dev/null 2>&1 || true
    while host_recording; do
      tries=$((tries + 1))
      [ "$tries" -le 50 ] ||
        die "the recorder, the terminal $HOST_TERMINAL in herdr-core, did not stop, so recording is still on. Stop it with: hc kill $HOST_TERMINAL, then run this again."
      sleep 0.2
    done
  fi
  rm -rf "$HOST_DIR" 2>/dev/null || rm -rf "$HOST_DIR" 2>/dev/null || true
  [ ! -e "$HOST_DIR" ] || die "could not delete $HOST_DIR, so its readings are still there. Delete it, then run this again."
  say "Recording is off, and every reading is deleted."
}

# Whether the recorder's terminal is live in herdr-core.
host_recording() {
  local state
  state=$(hc_cmd get "$HOST_TERMINAL" --json 2>/dev/null) || return 1
  case $state in *'"state":"live"'* | *'"state": "live"'*) return 0 ;; *) return 1 ;; esac
}

# Start the recorder while recording is on, unless it is running already. An
# agent never waits on it: it starts in the background, and a wake that
# fails, as a second one does since the name is taken, is ignored. Its
# terminal has no herdr.space label, so the Herdr app never shows it; no
# parent, so it goes on when the tab that woke it closes; and no --keep, so
# nothing brings it back after a restart.
host_wake() {
  [ -d "$HOST_DIR" ] || return 0
  have_hc || return 0
  hc_cmd run --bg --no-parent --rm --name "$HOST_TERMINAL" --cwd "$HOST_DIR" \
    -- "$REPO/cli/ocnus" host record </dev/null >/dev/null 2>&1 || true
}

# Print the settings, as one line of JSON for claude's --settings=, whose
# Claude Code hooks mark the time of the agent of the space $1 on the card $2
# in the phase $3, while recording is on, or fail when it is off or they
# cannot be given. Each hook runs cli/host-mark with its mark and the card's
# marks file for that phase, each path quoted for the shell that runs it, and
# the space's folder of marks is made here, as host-mark makes none. A
# SessionStart marks a start only as the session starts or is continued: one
# after /clear or a compaction is no new start.
host_hooks() {
  local space=$1 card=$2 phase=$3 dir
  [ -d "$HOST_DIR" ] || return 1
  valid_name "$space" && [[ $card =~ $CARD_RE ]] || return 1
  case $phase in write-up | build) ;; *) return 1 ;; esac
  command -v jq >/dev/null 2>&1 && command -v perl >/dev/null 2>&1 || return 1
  dir=$HOST_MARKS/$space
  mkdir -p "$dir" 2>/dev/null || return 1
  jq -cn --arg mark "$REPO/cli/host-mark" --arg file "$dir/$card.$phase" '
    def run($m): [{type: "command", command: "\($mark | @sh) \($m) \($file | @sh)"}];
    def on($m): [{hooks: run($m)}];
    def tools($m): [{matcher: "*", hooks: run($m)}];
    {hooks: {
      SessionStart: [{matcher: "startup|resume", hooks: run("start")}],
      UserPromptSubmit: on("prompt"),
      PreToolUse: tools("pre"), PostToolUse: tools("post"), PostToolUseFailure: tools("post"),
      PermissionRequest: tools("ask"),
      Stop: on("stop"), StopFailure: on("stop"), SessionEnd: on("stop")}}'
}

# --- the recorder -----------------------------------------------------------

# Each core's user, system, idle and nice ticks since the machine started,
# one core a line, from the Mach call top and Activity Monitor read. Then a
# line @time, and a line for each pid it is given, one of the agents'
# processes: the pid and its CPU time in seconds. That is its own user and
# system time and those of its children that have exited and been waited
# for, grandchildren included, from proc_pid_rusage: ri_user_time,
# ri_system_time, ri_child_user_time and ri_child_system_time, the 64-bit
# words 2, 3, 12 and 13 of a rusage_info_v2. They are in Mach ticks, so many
# nanoseconds each as mach_timebase_info says, and each is 64 bits, which JXA
# joins as text unless made a Number. It reads only the human's own
# processes, so it needs no admin rights, and a pid it cannot read, such as
# one that has exited, gets no line. JXA binds every call, so no compiler or
# helper is needed.
#
# Then a line @wifi, and after it the Wi-Fi interface's name with its signal
# and noise in dBm, from CoreWLAN, when the Mac has one: "en0 -61 -92". It
# asks the interface for those three alone, and never for the network it has
# joined. Last a line @power, and after it the thermal state, 0 nominal to 3
# critical, and 1 when Low Power Mode is on, from NSProcessInfo: "0 0". Each
# is left out when it cannot be read, and the rest is not.
HOST_JXA='function run(argv) {
ObjC.bindFunction("mach_host_self", ["unsigned int", []]);
ObjC.bindFunction("host_processor_info", ["int", ["unsigned int", "int", "unsigned int *", "int **", "unsigned int *"]]);
var count = Ref(), info = Ref(), size = Ref(), out = [];
if ($.host_processor_info($.mach_host_self(), 2, count, info, size) == 0)
  for (var i = 0; i < count[0]; i++)
    out.push([0, 1, 2, 3].map(function (s) { return info[0][i * 4 + s] >>> 0; }).join(" "));
ObjC.bindFunction("mach_timebase_info", ["int", ["unsigned int *"]]);
ObjC.bindFunction("calloc", ["unsigned int *", ["unsigned long", "unsigned long"]]);
ObjC.bindFunction("malloc", ["unsigned long long *", ["unsigned long"]]);
ObjC.bindFunction("proc_pid_rusage", ["int", ["int", "int", "unsigned long long *"]]);
var tb = $.calloc(2, 4), ru = $.malloc(512);
if ($.mach_timebase_info(tb) == 0 && tb[1] > 0) {
  out.push("@time");
  argv.forEach(function (p) {
    if (/^[0-9]+$/.test(p) && $.proc_pid_rusage(Number(p), 2, ru) == 0)
      out.push(p + " " + ([2, 3, 12, 13].reduce(function (t, k) { return t + Number(ru[k]); }, 0) * tb[0] / tb[1] / 1e9).toFixed(3));
  });
}
try {
  ObjC.import("CoreWLAN");
  var w = $.CWWiFiClient.sharedWiFiClient.interface, wifi = ["@wifi"];
  if (w && !w.isNil()) wifi.push(ObjC.unwrap(w.interfaceName) + " " + w.rssiValue + " " + w.noiseMeasurement);
  out = out.concat(wifi);
} catch (e) {}
try {
  var pi = $.NSProcessInfo.processInfo;
  out.push("@power", pi.thermalState + " " + (pi.isLowPowerModeEnabled ? 1 : 0));
} catch (e) {}
return out.join("\n");
}'

# Each core's type, E or P, in the order of its logical id, from the device
# tree: "E E E E P P P P" on an M1. Nothing on a Mac whose cores have no type.
host_core_types() {
  ioreg -l -p IODeviceTree 2>/dev/null | LC_ALL=C awk '
    function flush() { if (incpu && id != "" && (type == "E" || type == "P")) t[id] = type; id = ""; type = "" }
    /\+-o / { flush(); incpu = ($0 ~ /\+-o cpu[0-9]+@/); next }
    incpu && /"logical-cpu-id" = / { id = $NF; if (id !~ /^[0-9]+$/) id = "" }
    incpu && /"cluster-type" = / { type = $0; sub(/.*<"/, "", type); sub(/">.*/, "", type) }
    END { flush(); for (i = 0; i in t; i++) printf "%s%s", (i ? " " : ""), t[i]; print "" }'
}

# The terminals seen so far in this run, by the terminal's address, as
# "t7=1234,demo,ABC-1,write-up ": its process, its space, and the card and
# phase its labels give, either empty when they give none. A terminal's
# process and labels do not change while it lives, so hc is asked once.
HOST_TERMS=' '
# How many agents are open, the pids of ocnus's agents' processes, and
# each of them with the process of the terminal it is under, as
# "500:77 600:77": host_agents sets them. And each terminal's work, by its
# process, as " 77=ABC-1,write-up,plan ": host_work sets it.
HOST_AGENTS=0
HOST_PROCS=
HOST_ROOTS=
HOST_WORK=' '
# nettop's counts in the sample before, as the recorder's awk printed them,
# kept here and never in a file.
HOST_NET=

# What hc says of the terminal $1, of the space $2, as host_agents keeps it:
# "1234,demo,ABC-1,write-up". The card is its ocnus.card label, in its
# usual upper-case form, when that is a card ID, and empty otherwise. Its
# phase is write-up when its ocnus.tab label is the card, as `task new`
# names the write-up tab, and build otherwise: `task start` names the tab
# after the task. With no card, it has no phase. jq turns every character a
# card ID cannot hold into ?, so that no label can split the line it prints.
# Fails when hc gives no pid.
host_term() {
  local line pid card tab phase='' space=$2
  line=$(hc_cmd get "$1" --json 2>/dev/null | jq -r '[(.pid // ""), (.labels["ocnus.card"] // ""), (.labels["ocnus.tab"] // "")]
      | map(tostring | gsub("[^A-Za-z0-9-]"; "?") | if . == "" then "-" else . end) | join(" ")' 2>/dev/null) || return 1
  read -r pid card tab <<< "$line"
  case $pid in '' | *[!0-9]*) return 1 ;; esac
  if [[ $card =~ $CARD_RE ]]; then
    read -r card tab <<< "$(printf '%s %s\n' "$card" "$tab" | tr '[:lower:]' '[:upper:]')"
    if [ "$tab" = "$card" ]; then phase=write-up; else phase=build; fi
  else
    card=
  fi
  valid_name "$space" || space=
  printf '%s,%s,%s,%s\n' "$pid" "$space" "$card" "$phase"
}

# An awk function for a program that reads ps's lines, each process's pid,
# ppid and RSS, into there[pid] and kids[ppid], a list of its children's pids
# each after a space: walk(n, p) finds every process under the n roots p[1]
# to p[n] that are there, the roots included, from each root down. It puts
# them in procs[0] onward, and returns how many there are. Each is under one
# root alone, the first that reaches it, which mine[pid] names.
HOST_WALK='
function walk(n, p,   i, h, m, j, k) {
  q = 0
  for (i = 1; i <= n; i++) if ((p[i] in there) && !(p[i] in mine)) { mine[p[i]] = p[i]; procs[q++] = p[i] }
  for (h = 0; h < q; h++) {
    m = split(kids[procs[h]], k, " ")
    for (j = 1; j <= m; j++) if (!(k[j] in mine)) { mine[k[j]] = mine[procs[h]]; procs[q++] = k[j] }
  }
  return q
}'

# Count the open agents: the terminals labelled with a space, in every space,
# whose process has a child in ps's list, $1, of each process's pid, ppid and
# RSS. While an agent runs, its terminal's shell is its parent; once it has
# exited, the tab holds only a login shell, with no child. Every process
# under those terminals, their shells included, whether an agent is running
# in them or not, is ocnus's: HOST_PROCS. Each is under one terminal
# alone, the first that reaches it, whose process it is tagged with in
# HOST_ROOTS. A ps line that does not start with three numbers is skipped.
# HOST_TERMS_NOW is what host_term gave for each terminal listed.
#
# The same list from hc gives each terminal's status, which changes from one
# sample to the next, so it is read every time: HOST_WORKING holds the
# process of each terminal whose status is working, as " 77 88 ". An open
# agent is working while it takes its turn, and waiting otherwise: its turn
# has ended (idle or done), it waits on the human in its tab (blocked), it
# hit an error, or it has reported no status. hc's list gives the status as
# a word, and hc get as an object holding it, so either is read. A terminal
# that is not open, its shell alone, is neither, whatever its status.
#
# Before the walk, host_work reads each terminal's work and the test runs,
# as of $2, the time of this sample. Each process under the job of a test
# run going, among those under the terminals, is tagged with that run too,
# the first run that reaches it, so HOST_ROOTS holds each process as
# "pid:terminal's process", or "pid:terminal's process:run".
HOST_TERMS_NOW=
HOST_WORKING=' '
host_agents() {
  local d t status info out pids=' ' working=' '
  HOST_TERMS_NOW=
  for d in "$SPACES"/*/; do
    [ -d "$d" ] || continue
    d=${d%/}
    # Each terminal as "address:status", the status with every character
    # but a-z taken out, so that neither can split the list.
    for t in $(hc_cmd ls --json --label "ocnus.space=${d##*/}" 2>/dev/null |
        jq -r '.terminals[]? | select(.address) | "\(.address):\((.status | if type == "object" then .state else . end) // ""
          | tostring | gsub("[^a-z]"; ""))"' 2>/dev/null); do
      status=${t##*:} t=${t%:*}
      case $t in '' | *[!A-Za-z0-9_/-]*) continue ;; esac
      case $HOST_TERMS in
        *" $t="*) info=${HOST_TERMS#*" $t="}; info=${info%% *} ;;
        *)
          info=$(host_term "$t" "${d##*/}") || continue
          HOST_TERMS="$HOST_TERMS$t=$info "
          ;;
      esac
      pids="$pids${info%%,*} "
      [ "$status" != working ] || working="$working${info%%,*} "
      HOST_TERMS_NOW="$HOST_TERMS_NOW$info "
    done
  done
  HOST_WORKING=$working
  if [ -n "$HOST_TERMS_NOW" ]; then
    # shellcheck disable=SC2086
    host_work "$2" $HOST_TERMS_NOW
  else
    HOST_WORK=' ' HOST_OPEN_RUNS='' HOST_ENDED_RUNS=''
  fi
  # It prints the count, then the processes, from each terminal down, and on
  # a second line each process with its terminal's, and its run's.
  out=$(printf '%s\n' "$1" | LC_ALL=C awk -v pids="$pids" -v runs="$HOST_OPEN_RUNS" "$HOST_WALK"'
    BEGIN { n = split(pids, p, " "); for (i = 1; i <= n; i++) want[p[i]] = 1 }
    !($1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/) { next }
    { there[$1] = 1; kids[$2] = kids[$2] " " $1 }
    ($2 in want) && !($2 in seen) { seen[$2] = 1; open++ }
    END {
      q = walk(n, p)
      nr = split(runs, rr, " ")
      for (i = 1; i <= nr; i++) {
        if (split(rr[i], g, ":") != 2 || !(g[2] in mine) || (g[2] in runof)) continue
        runof[g[2]] = g[1]; t = 0; todo[t++] = g[2]
        for (h = 0; h < t; h++) {
          m = split(kids[todo[h]], k, " ")
          for (j = 1; j <= m; j++) if ((k[j] in mine) && !(k[j] in runof)) { runof[k[j]] = g[1]; todo[t++] = k[j] }
        }
      }
      printf "%d", open + 0
      for (h = 0; h < q; h++) printf " %s", procs[h]
      print ""
      for (h = 0; h < q; h++) printf "%s%s:%s%s", (h ? " " : ""), procs[h], mine[procs[h]], ((procs[h] in runof) ? ":" runof[procs[h]] : "")
      print ""
    }') || out=0
  HOST_ROOTS=
  case $out in *$'\n'*) HOST_ROOTS=${out#*$'\n'}; out=${out%%$'\n'*} ;; esac
  HOST_AGENTS=${out%% *}
  case $out in *' '*) HOST_PROCS=${out#* } ;; *) HOST_PROCS= ;; esac
}

# Set HOST_WORK to the work of each terminal host_agents listed, $2 onward as
# HOST_TERMS_NOW holds them, by its process: its card and phase, and the step
# that card is in. That is what its latest hand-off in its space says: the
# step it names as next when it is done, as a `new` row names define and a
# `start` row build, and its own step otherwise. A step that is not one
# of the terminal's phase's is left empty, as for a write-up tab still open
# once `task start` has started the build phase. One sqlite3 reads every
# card's step, on the readings, with the hand-off store attached read-only,
# so that it is never changed, nor made when there is none. When it cannot be
# read, every step is empty, and the cards and phases are kept.
#
# The same sqlite3 lists the test runs first, so that they are listed when
# the hand-off store cannot be read: those with no end, as "id:pid" in
# HOST_OPEN_RUNS, and those not cut short that ended in the HOST_GAP +
# HOST_EVERY seconds before $1, the time of this sample, as
# "id:cpu:mem:started" in HOST_ENDED_RUNS, with the CPU their row says they
# used and the most memory they held, each - when it is not known, and when
# they started. That reaches back past the sample before, so that a run
# whose end was written as that one was taken is not missed. The recorder's
# awk gives each the rest of its CPU once.
HOST_OPEN_RUNS='' HOST_ENDED_RUNS=''
host_work() {
  local at=$1 info pid space card phase want='' sql out line mark id run cpu mem steps='' found step uri
  shift
  HOST_WORK=' ' HOST_OPEN_RUNS='' HOST_ENDED_RUNS=''
  for info in "$@"; do
    IFS=, read -r pid space card phase <<< "$info"
    [ -n "$space" ] && [ -n "$card" ] || continue
    want="$want${want:+, }($(sql_str "$space"), $(sql_str "$card"))"
  done
  sql="select '@run ' || id || ' ' || pid from test_runs where ended is null and pid is not null;"
  case $at in
    '' | *[!0-9]*) ;;
    *)
      sql="$sql select '@ran ' || id || ' ' || case when cpu_secs is null then '-' else printf('%.2f', cpu_secs) end
        || ' ' || case when mem_mb is null then '-' else printf('%d', mem_mb) end || ' ' || started
        from test_runs where ended >= $at - $((HOST_GAP + HOST_EVERY)) and cut = 0;"
      ;;
  esac
  if [ -n "$want" ] && [ -f "$STORE" ]; then
    # In a URI, % starts an escape, ? the options and # the end.
    uri=${STORE//\%/%25}; uri=${uri//\?/%3F}; uri=${uri//\#/%23}
    sql="$sql attach $(sql_str "file:$uri?mode=ro") as h;
      with want(space, card) as (values $want)
      select w.space || ',' || w.card || ',' || case when x.status = 'done' then coalesce(x.next, '') else x.step end
      from want w join h.handoffs x on x.id = (select max(id) from h.handoffs where space = w.space and card = w.card);"
  fi
  out=$(store "$HOST_DB" "$sql") || true
  while IFS= read -r line; do
    case $line in
      '@run '*)
        read -r mark id run <<< "$line"
        case $id in '' | *[!0-9]*) continue ;; esac
        case $run in '' | *[!0-9]*) continue ;; esac
        HOST_OPEN_RUNS="$HOST_OPEN_RUNS${HOST_OPEN_RUNS:+ }$id:$run"
        ;;
      '@ran '*)
        read -r mark id cpu mem run <<< "$line"
        case $id in '' | *[!0-9]*) continue ;; esac
        case $cpu in '' | *[!0-9.-]*) continue ;; esac
        case $mem in '' | *[!0-9-]*) continue ;; esac
        case $run in '' | *[!0-9]*) continue ;; esac
        HOST_ENDED_RUNS="$HOST_ENDED_RUNS${HOST_ENDED_RUNS:+ }$id:$cpu:$mem:$run"
        ;;
      ?*) steps="$steps$line"$'\n' ;;
    esac
  done <<< "$out"
  for info in "$@"; do
    IFS=, read -r pid space card phase <<< "$info"
    step=
    found=$'\n'$steps$'\n'
    case $found in
      *$'\n'"$space,$card,"*) [ -z "$card" ] || { step=${found#*$'\n'"$space,$card,"}; step=${step%%$'\n'*}; } ;;
    esac
    case $phase in
      write-up) in_list "$step" "$HOST_WRITE_UP_STEPS" || step= ;;
      build) in_list "$step" "$HOST_BUILD_STEPS" || step= ;;
      *) step= ;;
    esac
    HOST_WORK="$HOST_WORK$pid=$card,$phase,$step "
  done
}

# What one reading is worked out from, each tool's output after a line
# naming it, and last the ps that host_agents read, $1. osascript is given
# the agents' processes, HOST_PROCS, which are numbers alone, so they are
# split on spaces unquoted. A tool that fails leaves its values out of the
# reading, and never the rest: with pipefail on, the last tool's failure
# would fail the whole pipeline into awk.
#
# The interface the host's traffic goes by is the first on scutil's
# "Network interfaces:" line. Its name alone goes on, for netstat's count of
# its bytes: the addresses scutil prints beside it go nowhere. With none,
# the host is offline, and netstat and nettop are not run. nettop gives each
# process's TCP bytes out and bytes sent again, since it started, by its
# name and pid. Its name is never kept, and its pid and counts are kept in
# the recorder's memory, HOST_NET, until the next sample: never in a file.
host_sample() {
  local nwi iface='' re='Network interfaces: ([A-Za-z0-9]+)'
  # shellcheck disable=SC2086
  echo @cpu; osascript -l JavaScript -e "$HOST_JXA" $HOST_PROCS 2>/dev/null
  echo @vm; vm_stat 2>/dev/null
  echo @sysctl; sysctl -n kern.memorystatus_vm_pressure_level vm.swapusage 2>/dev/null
  echo @io; ioreg -r -c IOBlockStorageDriver -k Statistics -d 1 2>/dev/null
  echo @df; df -k "$HOME" 2>/dev/null
  nwi=$(scutil --nwi 2>/dev/null) || nwi=
  if [[ $nwi =~ $re ]]; then iface=${BASH_REMATCH[1]}; fi
  echo @nwi; [ -z "$iface" ] || printf '%s\n' "$iface"
  if [ -n "$iface" ]; then
    echo @netstat; netstat -ibn -I "$iface" 2>/dev/null
    echo @nettop; nettop -m tcp -P -L 1 -n -x -J bytes_out,re-tx 2>/dev/null
  fi
  echo @netwas; printf '%s\n' "$HOST_NET"
  echo @pmset; pmset -g batt 2>/dev/null
  echo @ps; printf '%s\n' "$1"
  return 0
}

# The reading, worked out by one awk from this sample and the one before.
# It reads the sample on stdin, the sample before from the file prev, and the
# recorder's own time from the file self, which bash's `times` wrote: its
# own CPU, then that of every program it has run and waited for. It writes
# this sample to the file out, and prints the reading's values for SQL, or
# nothing when there is no reading: the first sample of a run, or one after
# a gap of over HOST_GAP seconds. A value it cannot work out is NULL. It
# keeps numbers alone: whatever else a tool prints is never kept.
#
# The agents' processes are procs, which host_agents found. Their CPU is
# what their times, from osascript, grew by since the sample before, which
# keeps a proc line for each of them, with its ppid and its time then. A
# process not there then counts all of its time, as does one whose time went
# down, which means its pid was used again. A process seen then that has
# exited since had its time taken into the nearest of its ancestors then
# that is still there, when that ancestor waited for it, so when that one is
# among the agents' processes, its time then is taken away again, and counts
# once. One still in ps but no longer under the terminals, such as one
# launchd took over when its parent exited, counts in the rest from then on.
# Without the times in this sample or the one before, such as when osascript
# failed, the agents' CPU is NULL: each process would otherwise count all the
# time it has ever used. The rest is what was busy or used less the agents
# and, for the CPU, the recorder. None of the four is ever below 0. A process
# outside procs counts only in the rest, and is never written down.
#
# roots tags each of procs with the process of the terminal it is under, as
# host_agents found it, and each terminal's share is worked out by the same
# rules from the processes under it: their CPU, with an exited process's time
# taken away again from the terminal whose process waited for it, which is
# the one it was under, and their RSS. Each share is rounded, then never
# below 0, and the agents' CPU and memory are what the shares add up to.
# After the reading it prints a line for each terminal: its process, 1 when
# its agent is open and 0 when its shell is alone, its CPU, its memory, and
# 1 when its agent is working and 0 otherwise. working names the processes
# of the terminals whose status is working, and an agent works when its
# terminal is one of them and it is open. The reading counts the agents
# working, and the agents open less those as waiting.
#
# roots also tags some of procs with the test run whose job they are under,
# and each run going, of openruns, gets a share by the same rules, from the
# processes tagged with it. An exited process's time is taken away again
# from a run only when the process that waited for it is in the run it was
# in, which its proc line in the sample says. Those processes are under a
# terminal too, so a run's share is in its terminal's.
#
# The sample keeps, for each run going, the CPU counted of it so far: what
# the readings gave it, on top of what its processes had used by the first
# sample that saw them, when that gave no reading, as the first of a run of
# the recorder does, and one after a gap. Otherwise the run's time before
# would all count in the reading after its end. A run that ended since the
# sample before, of endruns, gets the rest of its CPU in this reading: what
# its row says it used less what was counted, never below 0, with the most
# memory it held as its memory. The sample notes each one, so that it gets
# the rest once, though endruns names it again in the samples after. One
# with nothing counted gets it only when it started after the sample before,
# a run between two samples: one going then, uncounted, was under no
# terminal, and has no share.
#
# After the terminals' lines it prints a line for each run's share: "run",
# the run, its CPU and its memory. Then, for each run going that was
# counted, "counted", the run and the CPU counted of it so far, in seconds,
# which a run the recorder cuts short gets as its CPU.
#
# Its first line, before the reading, is nettop's counts for HOST_NET:
# "nettop" and a pid,out,again for each process, or nothing when nettop did
# not answer. The share sent again is what every process's bytes sent again
# grew by over what its bytes out grew by, since the sample before; a
# process not there then, or whose counts went down, as when its
# connections closed, counts all it has now. The network's bytes are its
# interface's, and only while it is the same one as in the sample before,
# by its link's number. The signal is the Wi-Fi's only while that is the
# interface in use. Offline, every network value is NULL.
HOST_AWK='
function isnum(v) { return v ~ /^[0-9]+(\.[0-9]+)?$/ }
function sint(v) { return v ~ /^-?[0-9]+$/ }
function still(x) { return (x in tnow) && (x in was) && tnow[x] + 0 >= was[x] + 0 }
function gone(x) { return !(x in there) || ((x in mine) && !still(x)) }
function took(t,   m, s) { m = t; sub(/m.*/, "", m); s = t; sub(/^[0-9]*m/, "", s); sub(/s$/, "", s); return m * 60 + s }
function mb(v,   u) { u = substr(v, length(v)); v = substr(v, 1, length(v) - 1)
  if (!isnum(v)) return ""
  return u == "G" ? v * 1024 : u == "K" ? v / 1024 : u == "M" ? v : "" }
function int0(v) { return v == "" ? "NULL" : sprintf("%.0f", v) }
function dec(v) { return v == "" ? "NULL" : sprintf("%.2f", v) }
function share(a, b) { return b > 0 ? 100 * a / b : "" }
function grew(k) { return (k in now_) && (k in prev) && now_[k] + 0 >= prev[k] + 0 ? now_[k] - prev[k] : "" }
# Write each run going that has been counted, with the CPU counted of it so
# far, into the sample, and each run that ended. known is 1 when this
# reading worked out the CPU of each run, rspent.
function runlines(known,   r, x, c) {
  for (r in going) {
    if (known && ((r in isrun) || (r in counted))) c = ((r in counted) ? counted[r] : 0) + (rspent[r] > 0 ? rspent[r] : 0)
    else if (gottime && (r in isrun)) { c = 0; for (x in tnow) if ((x in runof) && runof[x] == r) c += tnow[x] }
    else if (r in counted) c = counted[r]
    else continue
    sofar[r] = c
    print "run", r, sprintf("%.3f", c) > outfile
  }
  for (r in ended_) print "ran", r > outfile
}
BEGIN {
  cores = pcores = 0
  while ((getline line < prevfile) > 0) {
    n = split(line, f, " ")
    if (f[1] == "core" && n == 5) { pb[f[2]] = f[3]; psy[f[2]] = f[4]; pt[f[2]] = f[5]; pcores++ }
    else if (f[1] == "proc" && (n == 4 || n == 5) && isnum(f[4])) { wasof[f[2]] = f[3]; was[f[2]] = f[4]; if (n == 5) wasrun[f[2]] = f[5] }
    else if (f[1] == "run" && n == 3 && isnum(f[3])) counted[f[2]] = f[3]
    else if (f[1] == "ran" && n == 2) given[f[2]] = 1
    else if (n == 2 && isnum(f[2])) prev[f[1]] = f[2]
  }
  close(prevfile)
  n = split(procs, f, " ")
  for (i = 1; i <= n; i++) mine[f[i]] = 1
  n = split(roots, f, " ")
  for (i = 1; i <= n; i++) {
    m = split(f[i], g, ":")
    if ((m == 2 || m == 3) && (g[1] in mine)) {
      rootof[g[1]] = g[2]; isroot[g[2]] = 1
      if (m == 3) { runof[g[1]] = g[3]; isrun[g[3]] = 1 }
    }
  }
  n = split(working, f, " ")
  for (i = 1; i <= n; i++) isworking[f[i]] = 1
  n = split(openruns, f, " ")
  for (i = 1; i <= n; i++) if (split(f[i], g, ":") == 2) going[g[1]] = 1
  n = split(endruns, f, " ")
  for (i = 1; i <= n; i++) if (split(f[i], g, ":") == 4 && !(g[1] in going)) { ended_[g[1]] = 1; endcpu[g[1]] = g[2]; endmem[g[1]] = g[3]; endstart[g[1]] = g[4] }
  got = 0; self = 0
  while ((getline line < selffile) > 0) {
    n = split(line, f, " ")
    for (i = 1; i <= n; i++) if (f[i] ~ /^[0-9]+m[0-9.]+s$/) { self += took(f[i]); got = 1 }
  }
  close(selffile)
  if (got) now_["self"] = self
  ntypes = split(types, type, " ")
}
/^@/ { sect = substr($0, 2); if (sect == "time") gottime = 1; if (sect == "wifi") gotwifi = 1; next }
sect == "wifi" && wifiname == "" && NF == 3 && $1 ~ /^[A-Za-z0-9]+$/ && sint($2) && sint($3) { wifiname = $1; rssi_ = $2; noise_ = $3 }
sect == "power" && thermal == "" && NF == 2 && $1 ~ /^[0-3]$/ && $2 ~ /^[01]$/ { thermal = $1; lowpower = $2 }
sect == "nwi" && iface == "" && NF == 1 && $1 ~ /^[A-Za-z0-9]+$/ { iface = $1 }
# Bytes in and out are counted from the end, as the address before them can
# be empty.
sect == "netstat" && !("netlink" in now_) && $1 == iface && $3 ~ /^<Link#[0-9]+>$/ && NF >= 10 && isnum($(NF - 4)) && isnum($(NF - 1)) {
  v = $3; gsub(/[^0-9]/, "", v); now_["netlink"] = v; now_["netin"] = $(NF - 4); now_["netout"] = $(NF - 1) }
sect == "nettop" && /^,bytes_out,re-tx,?$/ { gotnettop = 1 }
sect == "nettop" && match($0, /\.[0-9]+,[0-9]+,[0-9]+,?$/) {
  v = substr($0, RSTART + 1); sub(/,$/, "", v); split(v, g, ","); sent[g[1]] = g[2]; again[g[1]] = g[3] }
sect == "netwas" && $1 == "nettop" {
  gotnetwas = 1
  for (i = 2; i <= NF; i++) if (split($i, g, ",") == 3 && isnum(g[1]) && isnum(g[2]) && isnum(g[3])) { wassent[g[1]] = g[2]; wasagain[g[1]] = g[3] }
}
sect == "pmset" && !pmset { pmset = 1; if (/Battery Power/) batt = 1; else if (/^Now drawing from /) batt = 0 }
sect == "cpu" && NF == 4 && isnum($1) && isnum($2) && isnum($3) && isnum($4) {
  b[cores] = $1 + $2 + $4; sy[cores] = $2; t[cores] = $1 + $2 + $3 + $4; cores++ }
sect == "time" && NF == 2 && ($1 in mine) && isnum($2) { tnow[$1] = $2 }
sect == "ps" && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ {
  there[$1] = 1; gotps = 1
  if ($2 in isroot) opened[$2] = 1
  if ($1 in mine) { par[$1] = $2; trss[rootof[$1]] += $3; if ($1 in runof) rrss[runof[$1]] += $3 } }
sect == "vm" && /page size of/ { for (i = 1; i < NF; i++) if ($i == "of" && isnum($(i + 1))) page = $(i + 1) }
sect == "vm" && /:/ { k = $0; sub(/:.*/, "", k); v = $NF; sub(/\.$/, "", v); if (isnum(v)) vm[k] = v }
sect == "sysctl" && /^[0-9]+$/ { pressure = $0 }
sect == "sysctl" && /used = / { v = $0; sub(/.*used = /, "", v); sub(/ .*/, "", v); swap = mb(v) }
sect == "io" {
  line = $0
  while (match(line, /"Bytes \((Read|Write)\)"=[0-9]+/)) {
    m = substr(line, RSTART, RLENGTH); line = substr(line, RSTART + RLENGTH)
    v = m; sub(/.*=/, "", v)
    if (m ~ /Read/) { rd += v; gotrd = 1 } else { wr += v; gotwr = 1 }
  }
}
# The first percentage is the capacity; one after it is of inodes.
sect == "df" && size == "" { for (i = 4; i <= NF; i++) if ($i ~ /^[0-9]+%$/ && isnum($(i - 3)) && isnum($(i - 1))) { size = $(i - 3); avail = $(i - 1); break } }
END {
  line = gotnettop ? "nettop" : ""
  if (gotnettop) for (x in sent) line = line " " x "," sent[x] "," again[x]
  print line
  if (("Swapins" in vm)) now_["swin"] = vm["Swapins"]
  if (("Swapouts" in vm)) now_["swout"] = vm["Swapouts"]
  if (gotrd) now_["rd"] = rd
  if (gotwr) now_["wr"] = wr
  print "pid", pid > outfile
  print "at", at > outfile
  for (k in now_) print k, sprintf("%.3f", now_[k]) > outfile
  for (c = 0; c < cores; c++) print "core", c, b[c], sy[c], t[c] > outfile
  if (gottime) print "times", 1 > outfile
  for (x in tnow) { pp = par[x]; r = (x in runof) ? " " runof[x] : ""; print "proc", x, pp, sprintf("%.3f", tnow[x]) r > outfile }

  reading = 1
  if (prev["pid"] != pid || !("at" in prev)) reading = 0
  else { secs = at - prev["at"]; if (secs <= 0 || secs > gap) reading = 0 }
  if (!reading) { runlines(0); close(outfile); exit }

  busy = sysp = cpu_p = cpu_e = ""
  if (cores > 0 && cores == pcores) {
    ok = 1
    for (c = 0; c < cores; c++) {
      db = b[c] - pb[c]; ds = sy[c] - psy[c]; dt = t[c] - pt[c]
      if (db < 0 || ds < 0 || dt < 0) { ok = 0; break }
      tb += db; ts += ds; tt += dt
      if (ntypes == cores && type[c + 1] == "P") { Pb += db; Pt += dt; typed = 1 }
      if (ntypes == cores && type[c + 1] == "E") { Eb += db; Et += dt; typed = 1 }
    }
    if (ok) {
      busy = share(tb, tt); sysp = share(ts, tt)
      if (typed) { cpu_p = share(Pb, Pt); cpu_e = share(Eb, Et) }
    }
  }
  selfd = grew("self")
  cpu_self = (selfd != "" && cores > 0) ? 100 * selfd / (secs * cores) : ""
  cpu_agents = cpu_rest = ""
  cpuknown = 0
  if (gottime && ("times" in prev) && cores > 0) {
    for (x in tnow) {
      dx = ((x in was) && tnow[x] + 0 >= was[x] + 0) ? tnow[x] - was[x] : tnow[x]
      spent[rootof[x]] += dx
      if (x in runof) rspent[runof[x]] += dx
    }
    for (x in was) {
      if (!gone(x)) continue
      a = wasof[x]; hops = 0
      while ((a in was) && gone(a) && hops++ < 100000) a = wasof[a]
      if (still(a)) {
        spent[rootof[a]] -= was[x]
        if ((x in wasrun) && (a in runof) && runof[a] == wasrun[x]) rspent[runof[a]] -= was[x]
      }
    }
    cpu_agents = 0
    for (r in isroot) if (r in there) {
      tcpu[r] = spent[r] > 0 ? sprintf("%.2f", 100 * spent[r] / (secs * cores)) + 0 : 0
      cpu_agents += tcpu[r]
    }
    for (r in isrun) rcpu[r] = rspent[r] > 0 ? sprintf("%.2f", 100 * rspent[r] / (secs * cores)) + 0 : 0
    cpuknown = 1
    if (busy != "" && cpu_self != "") { cpu_rest = busy - cpu_agents - cpu_self; if (cpu_rest < 0) cpu_rest = 0 }
  }
  for (r in ended_) if (!(r in given)) {
    if (!(r in counted) && endstart[r] + 0 < prev["at"] - 2) { given[r] = 1; continue }
    restcpu[r] = ""
    if (isnum(endcpu[r]) && cores > 0) {
      rest = endcpu[r] - ((r in counted) ? counted[r] : 0)
      restcpu[r] = rest > 0 ? sprintf("%.2f", 100 * rest / (secs * cores)) + 0 : 0
    }
    restmem[r] = isnum(endmem[r]) ? endmem[r] : ""
  }
  runlines(cpuknown)
  close(outfile)

  used = compressed = ""
  if (isnum(page) && ("Anonymous pages" in vm) && ("Pages wired down" in vm) && ("Pages occupied by compressor" in vm)) {
    used = (vm["Anonymous pages"] - vm["Pages purgeable"] + vm["Pages wired down"] + vm["Pages occupied by compressor"]) * page / 1048576
    compressed = vm["Pages occupied by compressor"] * page / 1048576
  }
  mem_agents = ""
  if (gotps) {
    mem_agents = 0
    for (r in isroot) if (r in there) { tmem[r] = sprintf("%.0f", trss[r] / 1024) + 0; mem_agents += tmem[r] }
    for (r in isrun) rmem[r] = sprintf("%.0f", rrss[r] / 1024) + 0
  }
  mem_rest = ""
  if (used != "" && mem_agents != "") { mem_rest = used - mem_agents; if (mem_rest < 0) mem_rest = 0 }
  rdk = grew("rd"); wrk = grew("wr")
  free = size > 0 ? 100 * avail / size : ""

  nin = nout = wifi = resent = rssi = noise = ""
  if (iface != "") {
    if (("netlink" in now_) && ("netlink" in prev) && now_["netlink"] + 0 == prev["netlink"] + 0) { nin = grew("netin"); nout = grew("netout") }
    if (gotwifi) wifi = iface == wifiname ? 1 : 0
    if (wifi == 1 && rssi_ + 0 < 0) rssi = rssi_
    if (wifi == 1 && noise_ + 0 < 0) noise = noise_
    if (gotnettop && gotnetwas) {
      out = re = 0
      for (x in sent) {
        if ((x in wassent) && sent[x] + 0 >= wassent[x] + 0 && again[x] + 0 >= wasagain[x] + 0) { out += sent[x] - wassent[x]; re += again[x] - wasagain[x] }
        else { out += sent[x]; re += again[x] }
      }
      resent = share(re, out)
      if (resent != "" && resent > 100) resent = 100
    }
  }

  nworking = 0
  for (r in isroot) if ((r in there) && (r in opened) && (r in isworking)) { works[r] = 1; nworking++ }
  nwaiting = agents - nworking
  if (nwaiting < 0) nwaiting = 0

  printf "%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s\n",
    int0(at), int0(secs), int0(agents), dec(busy), dec(sysp), dec(cpu_p), dec(cpu_e), dec(cpu_self),
    dec(cpu_agents), dec(cpu_rest), int0(pressure), int0(used), int0(mem_agents), int0(mem_rest),
    int0(swap), int0(grew("swin")), int0(grew("swout")), int0(compressed),
    int0(rdk == "" ? "" : rdk / 1024), int0(wrk == "" ? "" : wrk / 1024), dec(free),
    int0(nin == "" ? "" : nin / 1024), int0(nout == "" ? "" : nout / 1024), int0(wifi), dec(resent),
    int0(rssi), int0(noise), int0(batt), int0(lowpower), int0(thermal), int0(cores > 0 ? cores : ""),
    int0(nworking), int0(nwaiting)
  for (r in isroot) if (r in there)
    print r, (r in opened) ? 1 : 0, dec(cpu_agents == "" ? "" : tcpu[r]), int0(mem_agents == "" ? "" : tmem[r]), (r in works) ? 1 : 0
  for (r in isrun) print "run", r, dec(cpuknown ? rcpu[r] : ""), int0(mem_agents == "" ? "" : rmem[r])
  for (r in ended_) if (!(r in given)) print "run", r, dec(restcpu[r]), int0(restmem[r])
  for (r in sofar) print "counted", r, sprintf("%.3f", sofar[r])
}'

# Delete the readings older than HOST_KEEP_DAYS, as of $1, their shares,
# their splits and their test runs' shares, the waits on the model that
# ended before then, and the test runs that started before then. And the
# marks files untouched for HOST_KEEP_DAYS days, by the clock, as their
# times are: an agent appends to its file as it works.
host_prune() {
  case $1 in '' | *[!0-9]*) return 0 ;; esac
  store "$HOST_DB" "delete from readings where at < $1 - $((HOST_KEEP_DAYS * 86400));
    delete from shares where at < $1 - $((HOST_KEEP_DAYS * 86400));
    delete from splits where at < $1 - $((HOST_KEEP_DAYS * 86400));
    delete from model_waits where ended < $1 - $((HOST_KEEP_DAYS * 86400));
    delete from run_shares where at < $1 - $((HOST_KEEP_DAYS * 86400));
    delete from test_runs where started < $1 - $((HOST_KEEP_DAYS * 86400));" || true
  [ ! -d "$HOST_MARKS" ] || find "$HOST_MARKS" -type f -mtime +"$HOST_KEEP_DAYS" -exec rm -f {} + 2>/dev/null || true
}

# The ids of the test runs in $2 onward, each as host_work lists one,
# "id:pid", whose pid is not in ps's list, $1, joined by commas.
host_gone() {
  local ps=$1
  shift
  [ "$#" -gt 0 ] || return 0
  printf '%s\n' "$ps" | LC_ALL=C awk -v runs="$*" '
    $1 ~ /^[0-9]+$/ { there[$1] = 1 }
    END {
      n = split(runs, r, " ")
      for (i = 1; i <= n; i++) if (split(r[i], f, ":") == 2 && !(f[2] in there)) printf "%s%s", (c++ ? "," : ""), f[1]
    }'
}

# The SQL of the lines the recorder's awk printed after the reading, $2, for
# the reading at $1. HOST_SHARE_VALUES are the values of the terminals'
# shares, each of whose process gives its work, from HOST_WORK, and
# HOST_RUN_VALUES those of the test runs' shares. HOST_CUT_CPU gives each
# run going the CPU counted of it, by its id, or NULL when none was, for a
# run the recorder cuts short. Every value but a share's card, phase and
# step is a number the awk printed. It sets them in this shell, not in a
# subshell.
HOST_SHARE_VALUES='' HOST_RUN_VALUES='' HOST_CUT_CPU=NULL
host_shares() {
  local at=$1 a b c d e work card phase step cut=''
  HOST_SHARE_VALUES='' HOST_RUN_VALUES='' HOST_CUT_CPU=NULL
  while read -r a b c d e; do
    case $a in
      run)
        # The run, its CPU and its memory.
        case $b in '' | *[!0-9]*) continue ;; esac
        HOST_RUN_VALUES="$HOST_RUN_VALUES${HOST_RUN_VALUES:+, }($at, $b, $c, $d)"
        ;;
      counted)
        # The run, and the CPU counted of it so far.
        case $b in '' | *[!0-9]*) continue ;; esac
        cut="$cut when $b then $c"
        ;;
      '' | *[!0-9]*) ;;
      *)
        # A terminal's process, whether its agent is open, its CPU, its
        # memory, and whether its agent is working.
        work=
        case $HOST_WORK in *" $a="*) work=${HOST_WORK#*" $a="}; work=${work%% *} ;; esac
        IFS=, read -r card phase step <<< "$work"
        HOST_SHARE_VALUES="$HOST_SHARE_VALUES${HOST_SHARE_VALUES:+, }($at, $(sql_str "$card"), $(sql_str "$phase"), $(sql_str "$step"), $b, $c, $d, $e)"
        ;;
    esac
  done <<< "$2"
  [ -z "$cut" ] || HOST_CUT_CPU="case id$cut end"
}

# One agent's split of a reading, from its marks file on stdin, a mark and
# its time a line: of the seconds the reading covers, between the awk
# variables from and to, those it was on the host and those it waited on the
# model, to the millisecond, as "<host> <model>". It replays the file from
# its start, so nothing is kept between readings:
#   pre     raises the count of tools running: on the host while it is above 0
#   post    lowers it, never below 0, and ends an ask: at 0, on the model
#   prompt  on the model, with the count at 0
#   ask     the rest, until the next post: the human is asked for permission
#   start, stop
#           the rest, with the count at 0
# Before the first mark is the rest too. A time that goes back, as two hooks
# writing at once can leave, counts as the time before it. A line that is
# not a known mark and a time is skipped.
#
# After it, a line "<start> <end>" for each wait on the model that ended in
# the reading's seconds, after from and by to, to the millisecond. A wait
# starts as the agent comes to wait on the model, with a prompt or a post
# that leaves no tool running, and ends as it stops, with a pre, an ask, a
# start or a stop. Replayed from the file's start, a wait that began before
# the reading keeps its real start, and one that spans readings is written
# once, by the reading it ends in.
HOST_MARKS_AWK='
function part(a, b,   lo, hi) {
  lo = a > from ? a : from; hi = b < to ? b : to
  if (hi <= lo || asking) return
  if (count > 0) host += hi - lo
  else if (onmodel) model += hi - lo
}
NF != 2 || $2 !~ /^[0-9]+(\.[0-9]+)?$/ { next }
$1 == "start" || $1 == "prompt" || $1 == "pre" || $1 == "post" || $1 == "ask" || $1 == "stop" {
  t = $2 + 0
  if (seen && t < last) t = last
  if (seen) part(last, t)
  last = t; seen = 1
  if ($1 == "pre") count++
  else if ($1 == "post") { if (count > 0) count--; asking = 0; if (count == 0) onmodel = 1 }
  else if ($1 == "ask") asking = 1
  else { count = 0; asking = 0; onmodel = ($1 == "prompt") }
  if (count == 0 && onmodel && !asking) { if (!waiting) { waiting = 1; began = t } }
  else if (waiting) {
    waiting = 0
    if (t > from && t <= to) waits = waits sprintf("%.3f %.3f\n", began, t)
  }
}
END { if (seen) part(last, to); printf "%.3f %.3f\n%s", host + 0, model + 0, waits }'

# Set HOST_SPLIT_VALUES to the SQL values of the splits of the reading at
# $1, which covers the $2 seconds before it: one for each terminal, of the
# lines the recorder's awk printed after the reading, $3, whose agent is
# open and has a card and a phase, from HOST_TERMS_NOW, and a marks file for
# them. Its step is its share's, from HOST_WORK. Two terminals of one
# card's phase share its marks, so the split is given once. And
# HOST_WAIT_VALUES to those of the waits on the model that ended in the
# reading, each with the work its agent's split names. It sets them in this
# shell, not in a subshell.
HOST_SPLIT_VALUES='' HOST_WAIT_VALUES=''
host_splits() {
  local at=$1 secs=$2 terms=" $HOST_TERMS_NOW" a b rest info space card phase step work file out host model seen=' '
  local waits began ended
  HOST_SPLIT_VALUES='' HOST_WAIT_VALUES=''
  case $at in '' | *[!0-9]*) return 0 ;; esac
  case $secs in '' | 0 | *[!0-9]*) return 0 ;; esac
  while read -r a b rest; do
    case $a in '' | *[!0-9]*) continue ;; esac
    [ "$b" = 1 ] || continue
    case $terms in *" $a,"*) info=${terms#*" $a,"}; info=${info%% *} ;; *) continue ;; esac
    IFS=, read -r space card phase <<< "$info"
    valid_name "$space" && [[ $card =~ $CARD_RE ]] || continue
    case $phase in write-up | build) ;; *) continue ;; esac
    file=$HOST_MARKS/$space/$card.$phase
    [ -f "$file" ] || continue
    case $seen in *" $file "*) continue ;; esac
    seen="$seen$file "
    out=$(LC_ALL=C awk -v from=$((at - secs)) -v to="$at" "$HOST_MARKS_AWK" < "$file" 2>/dev/null) || continue
    read -r host model <<< "$out"
    case $host in '' | *[!0-9.]*) continue ;; esac
    case $model in '' | *[!0-9.]*) continue ;; esac
    work=
    case $HOST_WORK in *" $a="*) work=${HOST_WORK#*" $a="}; work=${work%% *} ;; esac
    step=${work##*,}
    HOST_SPLIT_VALUES="$HOST_SPLIT_VALUES${HOST_SPLIT_VALUES:+, }($at, $(sql_str "$card"), $(sql_str "$phase"), $(sql_str "$step"), $host, $model)"
    # The awk's lines after the split, a wait each.
    case $out in *$'\n'*) waits=${out#*$'\n'} ;; *) continue ;; esac
    while read -r began ended; do
      case $began in '' | *[!0-9.]*) continue ;; esac
      case $ended in '' | *[!0-9.]*) continue ;; esac
      HOST_WAIT_VALUES="$HOST_WAIT_VALUES${HOST_WAIT_VALUES:+, }($(sql_str "$card"), $(sql_str "$phase"), $(sql_str "$step"), $began, $ended)"
    done <<< "$waits"
  done <<< "$3"
}

# The recorder: `host record`, which host_wake starts in its terminal. It
# takes a reading every HOST_EVERY seconds while an agent is open, and exits
# once none is, once the host folder has gone, or when hc kill hangs it up.
host_record() {
  local ps at out row shares secs gone types readings=0
  [ "$#" -eq 0 ] || die "$HOST_USAGE"
  [ -d "$HOST_DIR" ] || return 0
  # hc may start it without the folders macOS keeps sysctl and ioreg in.
  PATH=$PATH:/usr/sbin:/sbin
  trap 'exit 0' HUP TERM
  have_sqlite && host_table || return 0
  host_prune "$(date +%s)"
  types=$(host_core_types) || types=
  while :; do
    [ -d "$HOST_DIR" ] || return 0
    # exec: ps is the recorder's own child, as every tool it runs is. RSS is
    # in KB.
    ps=$(exec ps -A -o pid=,ppid=,rss=) || return 0
    at=$(date +%s) || return 0
    case $at in '' | *[!0-9]*) return 0 ;; esac
    host_agents "$ps" "$at"
    [ "$HOST_AGENTS" -gt 0 ] || return 0
    # The shell's own CPU, and that of every program it has run: a builtin,
    # so it is run here and not in a subshell, which would count only its own.
    times > "$HOST_DIR/self" 2>/dev/null || return 0
    out=$(host_sample "$ps" | LC_ALL=C awk -v pid="$$" -v at="$at" -v agents="$HOST_AGENTS" -v types="$types" \
      -v procs="$HOST_PROCS" -v roots="$HOST_ROOTS" -v working="$HOST_WORKING" \
      -v openruns="$HOST_OPEN_RUNS" -v endruns="$HOST_ENDED_RUNS" \
      -v gap="$HOST_GAP" -v prevfile="$HOST_DIR/sample" \
      -v selffile="$HOST_DIR/self" -v outfile="$HOST_DIR/sample.next" "$HOST_AWK" 2>/dev/null) || out=
    mv -f "$HOST_DIR/sample.next" "$HOST_DIR/sample" 2>/dev/null || true
    # nettop's counts first, then the reading, if there is one, then a line
    # for each terminal's share of it, and each test run's. Each open agent
    # with marks of its time gets its split of the reading too, and its
    # waits on the model that ended in it.
    HOST_NET=${out%%$'\n'*}
    case $out in *$'\n'*) row=${out#*$'\n'} ;; *) row= ;; esac
    shares=
    case $row in *$'\n'*) shares=${row#*$'\n'}; row=${row%%$'\n'*} ;; esac
    if [ -n "$row" ]; then
      host_shares "$at" "$shares"
      # The reading's secs, its second value, is the window of its splits.
      secs=${row#*, }
      host_splits "$at" "${secs%%,*}" "$shares"
      # A test run with no end whose process was not in this sample's ps has
      # gone without finishing its row, as after kill -9: it ended by now,
      # was cut short, and its CPU is what was counted of it. One that
      # started in the last seconds may have started after ps was read, so
      # it waits for the next reading.
      # shellcheck disable=SC2086
      gone=$(host_gone "$ps" $HOST_OPEN_RUNS) || gone=
      if store "$HOST_DB" "begin; insert into readings ($HOST_COLUMNS) values ($row);
          ${HOST_SHARE_VALUES:+insert into shares (at, card, phase, step, open, cpu, mem_mb, working) values $HOST_SHARE_VALUES;}
          ${HOST_RUN_VALUES:+insert into run_shares (at, run, cpu, mem_mb) values $HOST_RUN_VALUES;}
          ${HOST_SPLIT_VALUES:+insert into splits (at, card, phase, step, host_secs, model_secs) values $HOST_SPLIT_VALUES;}
          ${HOST_WAIT_VALUES:+insert into model_waits (card, phase, step, started, ended) values $HOST_WAIT_VALUES;}
          ${gone:+update test_runs set ended = $at, secs = $at - started, cut = 1, cpu_secs = $HOST_CUT_CPU
            where id in ($gone) and ended is null and started < $at - 2;} commit;"; then
        readings=$((readings + 1))
        [ $((readings % HOST_PRUNE_EVERY)) != 0 ] || host_prune "$at"
      fi
    fi
    sleep "$HOST_EVERY"
  done
}

# --- the report -------------------------------------------------------------

# Set DAY_START and DAY_END to the first second of the local day $1, a date
# like 2026-11-29, and the first of the day after, or fail when $1 is not a
# date. SQLite rolls a date like 2026-02-30 over into March, so a date that
# does not come back as itself is not one.
DAY_START='' DAY_END=''
host_day() {
  local row ok
  [[ $1 =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || return 1
  row=$(store ':memory:' "select date('$1') = '$1', strftime('%s', '$1', 'utc'), strftime('%s', '$1', '+1 day', 'utc');") || return 1
  IFS='|' read -r ok DAY_START DAY_END <<< "$row"
  [ "$ok" = 1 ] && [ -n "$DAY_START" ] && [ -n "$DAY_END" ]
}

# How the CPU, memory and disk were, over a period: how much of the time it
# was recorded, and how much of that each was at its limit. Time with no
# reading is shown as missing, never as idle. It ends with whether the
# network may be the cause of slow waits on the model, and the verdict on
# the host: what to upgrade first, if anything (host_verdict_sql).
host_report() {
  local period=${1:-7d} now start end n first last row works runs working shared splits power slower waits
  # A card's readings, as JSON, are a form of their own.
  for n in "$@"; do
    case $n in --card | --json) host_card "$@"; return ;; esac
  done
  [ "$#" -le 1 ] || die "$HOST_USAGE"
  now=$(date +%s)
  case $period in
    *d | *h)
      n=${period%?}
      case $n in '' | 0* | *[!0-9]*) die "'$period' is not a period: $HOST_PERIODS." ;; esac
      [ "${#n}" -le 6 ] || die "'$period' is not a period: $HOST_PERIODS."
      if [ "${period#"$n"}" = d ]; then start=$((now - n * 86400)); else start=$((now - n * 3600)); fi
      end=$now
      ;;
    *..*)
      first=${period%%..*} last=${period#*..}
      host_day "$first" || die "'$first' is not a date like 2026-11-29: $HOST_PERIODS."
      start=$DAY_START
      host_day "$last" || die "'$last' is not a date like 2026-11-29: $HOST_PERIODS."
      end=$DAY_END
      [ "$start" -lt "$end" ] || die "'$period' ends before it starts: give the earlier day first."
      ;;
    *)
      host_day "$period" || die "'$period' is not a period: $HOST_PERIODS."
      start=$DAY_START end=$DAY_END
      ;;
  esac
  [ "$start" -lt "$now" ] || die "'$period' has not started yet, so it has no readings."
  [ "$end" -le "$now" ] || end=$now
  if [ ! -d "$HOST_DIR" ]; then
    say "Recording is off, so there are no readings of this machine. Turn it on with: ocnus host on"
    return 0
  fi
  have_sqlite || die "$SQLITE is not installed, and the readings are kept with it."
  [ -f "$HOST_DB" ] && row=$(store "$HOST_DB" "select count(*) from readings where at > $start and at < $end + $HOST_GAP and at - secs < $end;") ||
    row=0
  if [ "${row:-0}" = 0 ]; then
    store ':memory:' "select 'No readings of this machine from ' || strftime('%Y-%m-%d %H:%M', $start, 'unixepoch', 'localtime')
      || ' to ' || strftime('%Y-%m-%d %H:%M', $end, 'unixepoch', 'localtime') || ' ($period): all ' || $(sql_took "($end - $start)")
      || ' of it is missing.';"
    say "Recording is on, and takes a reading every $HOST_EVERY seconds while an ocnus agent is open."
    return 0
  fi
  # A store the recorder has not opened since the shares, the cores, the
  # test runs and their shares, the agents working, the splits, the power
  # state, the fingerprints of the test runs' commands, and the waits on the
  # model came has none of them: one digit each, 1 for what it has, and for
  # the power state how many of its 3 columns it has. The report only reads
  # the store, so it never adds them, and leaves out what is missing.
  row=$(store "$HOST_DB" "select (select count(*) from pragma_table_info('readings') where name = 'cores')
    || (select count(*) from sqlite_master where type = 'table' and name = 'shares')
    || (select count(*) from sqlite_master where type = 'table' and name = 'test_runs')
    || (select count(*) from sqlite_master where type = 'table' and name = 'run_shares')
    || (select count(*) from pragma_table_info('readings') where name = 'working')
    || (select count(*) from pragma_table_info('shares') where name = 'working')
    || (select count(*) from sqlite_master where type = 'table' and name = 'splits')
    || (select count(*) from pragma_table_info('readings') where name in ('on_battery', 'low_power', 'thermal'))
    || (select count(*) from pragma_table_info('test_runs') where name = 'cmd')
    || (select count(*) from sqlite_master where type = 'table' and name = 'model_waits');") || row=
  works=0 runs=0 working=0 shared=0 splits=0 power=0 slower=0 waits=0
  case $row in ?1????????) works=1 ;; esac
  case $row in ??11??????) runs=1 ;; esac
  case $row in ????1?????) working=1 ;; esac
  case $row in ?1???1????) shared=1 ;; esac
  case $row in ?1????1???) splits=1 ;; esac
  case $row in ???????3??) power=1 ;; esac
  case $row in ????1???1?) slower=1 ;; esac
  case $row in ?????????1) waits=1 ;; esac
  case $row in 111???????) row=1 ;; *) row=0 ;; esac
  store "$HOST_DB" "$(host_report_sql "$start" "$end" "$period" "$row")" ||
    die "could not read $HOST_DB"
  store "$HOST_DB" "$(host_working_sql "$start" "$end" "$working" "$slower")" ||
    die "could not read $HOST_DB"
  store "$HOST_DB" "$(host_peaks_sql "$start" "$end" "$works" "$runs" "$shared")" ||
    die "could not read $HOST_DB"
  if [ "$row" = 1 ]; then
    store "$HOST_DB" "$(host_ranks_sql "$start" "$end")" || die "could not read $HOST_DB"
  else
    say ''
    say 'No step, phase or test run was recorded in this period.'
  fi
  store "$HOST_DB" "$(host_split_sql "$start" "$end" "$works" "$splits")" || die "could not read $HOST_DB"
  store "$HOST_DB" "$(host_verdict_sql "$start" "$end" "$splits" "$power" "$waits")" || die "could not read $HOST_DB"
}

# The report's query, for the period from $1 to $2, named $3. A reading
# covers the secs before its at, so each one counts for the part of that
# which falls in the period, and in each day. With $4 as 1, the store has
# test runs and the readings their cores, and what watching the test runs
# that started in the period used counts as recording's own CPU, as a share
# of the cores the readings counted over the recorded time.
host_report_sql() {
  local s=$1 e=$2 name=$3 watch=0
  [ "${4:-0}" != 1 ] ||
    watch="coalesce(100.0 * (select sum(watch_secs) from test_runs where started >= $s and started < $e)
      / (select nullif(max(cores), 0) from readings where at > $s and at < $e + $HOST_GAP and at - secs < $e), 0)"
  cat <<EOF
with recursive
  days(day, ds, de) as (
    select date($s, 'unixepoch', 'localtime'),
      max($s, cast(strftime('%s', date($s, 'unixepoch', 'localtime'), 'utc') as integer)),
      min($e, cast(strftime('%s', date($s, 'unixepoch', 'localtime'), '+1 day', 'utc') as integer))
    union all
    select date(day, '+1 day'),
      cast(strftime('%s', date(day, '+1 day'), 'utc') as integer),
      min($e, cast(strftime('%s', date(day, '+2 days'), 'utc') as integer))
    from days where de < $e),
  parts(day, len, d, cpu_busy, mem_pressure, disk_free_pct, cpu_self) as (
    select days.day, days.de - days.ds,
      max(0, min(at, days.de) - max(at - secs, days.ds)), cpu_busy, mem_pressure, disk_free_pct, cpu_self
    from days left join readings on at > days.ds and at < days.de + $HOST_GAP and at - secs < days.de),
  byday(day, len, rec, cpu, mem, disk, self_time, self_d) as (
    select day, len, cast(coalesce(sum(d), 0) as integer),
      cast(coalesce(sum(case when cpu_busy >= 90 then d end), 0) as integer),
      cast(coalesce(sum(case when mem_pressure >= 2 then d end), 0) as integer),
      cast(coalesce(sum(case when disk_free_pct < 10 then d end), 0) as integer),
      coalesce(sum(cpu_self * d), 0), coalesce(sum(case when cpu_self is not null then d end), 0)
    from parts group by day),
  total(len, rec, cpu, mem, disk, self) as (
    select $e - $s, sum(rec), sum(cpu), sum(mem), sum(disk),
      case when sum(self_d) > 0 then (sum(self_time) + $watch) / sum(self_d) end
    from byday),
  shown(len, rec, missing, cpu, mem, disk, self) as (
    select len, rec, max(0, len - rec), cpu, mem, disk, self from total),
  lines(n, k, line) as (
    select 1, '', 'The host from ' || strftime('%Y-%m-%d %H:%M', $s, 'unixepoch', 'localtime') || ' to '
      || strftime('%Y-%m-%d %H:%M', $e, 'unixepoch', 'localtime') || ' ($name)' from shown
    union all select 2, '', '  recorded   ' || $(sql_took rec) || ' of ' || $(sql_took len) from shown
    union all select 3, '', '  missing    ' || $(sql_took missing) || ', shown as missing, not idle: no reading was taken then' from shown
    union all select 4, '', '  CPU        at its limit ' || $(sql_took cpu) || ', ' || printf('%.1f%%', 100.0 * cpu / rec)
      || ' of the recorded time (at least 90% busy across all cores)' from shown
    union all select 5, '', '  memory     at its limit ' || $(sql_took mem) || ', ' || printf('%.1f%%', 100.0 * mem / rec)
      || ' of the recorded time (memory pressure at warning or critical)' from shown
    union all select 6, '', '  disk       at its limit ' || $(sql_took disk) || ', ' || printf('%.1f%%', 100.0 * disk / rec)
      || ' of the recorded time (under 10% free on the disk holding the home folder)' from shown
    union all select 7, '', '  recording  ' || case when self is null then 'its own use of the CPU was not read'
      else 'used ' || printf('%.2f%%', self) || ' of the CPU, all cores together, on average' end from shown
    union all select 8, '', '' union all select 9, '', 'By day:'
    union all select 10, day, '  ' || day || '  recorded ' || $(sql_took rec) || ', missing ' || $(sql_took "max(0, len - rec)")
        || case when rec > 0 then '; at its limit: CPU ' || printf('%.1f%%', 100.0 * cpu / rec)
          || ', memory ' || printf('%.1f%%', 100.0 * mem / rec) || ', disk ' || printf('%.1f%%', 100.0 * disk / rec)
          else '' end
      from byday)
select line from lines order by n, k;
EOF
}

# The agents working at once, from $1 to $2: for each number of agents
# working that the readings counted, from none up, how long that many were
# working, and how much of that time the CPU or the memory was at its limit,
# as the report counts it. Each reading counts for the part of it in the
# period. A reading from before the agents working were counted has no
# count, and nor has any when $3 is not 1, as the store has no column for
# them yet: it is left out, never counted as none working, and its time is
# on a line of its own. Last, the fewest working at which the CPU or memory
# was at its limit for at least a quarter of the time is named as the number
# from which the host was the limit; or it says there is no such number, or
# that no reading counted the agents working.
#
# Under each number from 2 up, with $4 as 1, which says the store has the
# fingerprints of the test runs' commands, comes how much slower test runs
# were than with one working. A test run that started in the period counts
# at the number working that covers most of its time, over the readings
# that counted them, and at the larger number on a tie. A run that was cut
# short, is still going, has no fingerprint, as one from before they were
# kept, or overlaps no reading with a count, is left out. A command is a
# repo and a fingerprint, so only runs of the same command in the same repo
# are set against each other, and a command counts at a number when it ran
# at least 3 times with that many working and 3 times with one. Its ratio is
# its runs' median time with that many working over their median time with
# one, and the figure is the median of the commands' ratios, so one odd run,
# such as one that failed early, does not move it. With no such command, it
# says it cannot tell yet.
host_working_sql() {
  local s=$1 e=$2 working=working slower=0 runs='select null, null, null, null, null where 0' counted=null
  [ "${3:-0}" = 1 ] || working=null
  if [ "$working" = working ] && [ "${4:-0}" = 1 ]; then
    slower=1 counted=g.working
    runs="select id, repo, cmd, started, secs from test_runs
      where started >= $s and started < $e and ended is not null and cut = 0 and cmd is not null and secs is not null"
  fi
  cat <<EOF
with
  parts(n, d, lim) as (
    select $working, max(0, min(at, $e) - max(at - secs, $s)), coalesce(cpu_busy >= 90 or mem_pressure >= 2, 0)
    from readings where at > $s and at < $e + $HOST_GAP and at - secs < $e),
  counts(n, len, lim) as (
    select n, sum(d), sum(case when lim then d else 0 end) from parts where n is not null group by n),
  uncounted(len) as (select coalesce(sum(d), 0) from parts where n is null),
  fewest(n) as (select min(n) from counts where len > 0 and 4 * lim >= len),
  runs(id, repo, cmd, started, secs) as ($runs),
  -- A cross join keeps the runs outside, so that each one looks up only its
  -- own readings by their at, never every reading for each run.
  over(id, n, d) as (
    select r.id, $counted, sum(max(0, min(g.at, r.started + r.secs) - max(g.at - g.secs, r.started)))
    from runs r cross join readings g
      on g.at > r.started and g.at < r.started + r.secs + $HOST_GAP and g.at - g.secs < r.started + r.secs
    where $counted is not null group by r.id, $counted),
  at_n(id, n) as (
    select id, n from (select id, n, row_number() over (partition by id order by d desc, n desc) k from over) where k = 1),
  timed(repo, cmd, n, secs, i, c) as (
    select r.repo, r.cmd, a.n, r.secs, row_number() over (partition by r.repo, r.cmd, a.n order by r.secs),
      count(*) over (partition by r.repo, r.cmd, a.n)
    from runs r join at_n a on a.id = r.id),
  medians(repo, cmd, n, runs, secs) as (
    select repo, cmd, n, max(c), avg(secs) from timed where i in ((c + 1) / 2, (c + 2) / 2) group by repo, cmd, n),
  ratios(n, ratio, runs, base, i, c) as (
    select m.n, m.secs / b.secs, m.runs, b.runs, row_number() over (partition by m.n order by m.secs / b.secs),
      count(*) over (partition by m.n)
    from medians m join medians b on b.repo = m.repo and b.cmd = m.cmd and b.n = 1
    where m.n >= 2 and m.runs >= 3 and b.runs >= 3 and b.secs > 0),
  slower(n, ratio) as (select n, avg(ratio) from ratios where i in ((c + 1) / 2, (c + 2) / 2) group by n),
  rested(n, cmds, runs, base) as (select n, count(*), sum(runs), sum(base) from ratios group by n),
  lines(part, n, o, line) as (
    select 0, 0, 0, ''
    union all select 0, 1, 0, 'Agents working at once:'
    union all
    select 1, n, 0, '  ' || printf('%-11s', n || ' working') || ' ' || $(sql_took len) || ', CPU or memory at its limit '
      || $(sql_took lim) || ', ' || printf('%.1f%%', 100.0 * lim / nullif(len, 0)) || ' of it'
      from counts
    union all
    select 1, c.n, 1, '              test runs' || case when s.ratio is null
        then ': cannot tell yet, as no command ran at least 3 times with ' || c.n || ' working and 3 times with 1'
        else ' ' || case when s.ratio >= 1 then printf('%.0f%% slower', 100.0 * (s.ratio - 1))
          else printf('%.0f%% faster', 100.0 * (1 - s.ratio)) end
          || ' than with 1 working, from ' || r.runs || ' runs of ' || r.cmds || case when r.cmds = 1 then ' command' else ' commands' end
          || ' against ' || r.base || ' with 1 working' end
      from counts c left join slower s on s.n = c.n left join rested r on r.n = c.n
      where c.n >= 2 and $slower
    union all
    select 2, 0, 0, '  not counted ' || $(sql_took len) || ', by readings from before the agents working were counted'
      from uncounted where len > 0
    union all
    select 3, 0, 0, case
      when not exists (select 1 from counts) then '  No reading in this period counted the agents working.'
      when n is null then '  The host was not the limit at any number of working agents in this period: at each, the CPU or memory was at its limit for under a quarter of the time.'
      else '  The host was the limit from ' || n || ' working ' || case when n = 1 then 'agent' else 'agents' end
        || ': the fewest at which the CPU or memory was at its limit for at least a quarter of the time.' end
      from fewest)
select line from lines order by part, n, o;
EOF
}

# The longest stretches from $1 to $2 when the CPU or the memory was at its
# limit, as the report counts it, five at most, longest first. A stretch is
# readings in a row at the limit, each starting where the one before ended,
# and each counts for the part of it in the period, as the report counts a
# reading. Each says when it started, how long it lasted and which of the
# two was at its limit, then the work going in it: each card's step, or its
# phase when its card is in none, from the shares when $3 is 1, then each
# test run, from their shares when $4 is 1. Each has its share of all cores
# over the stretch, its share in each reading counted for that reading's
# part, and the most memory it held in one reading. Each card also has how
# much of the stretch its agent was working: the parts of the readings in
# which a share of its was working, over the stretch's length. With $5 not 1,
# the shares have no column for it, and with no share that says, as from
# before the agents working were told apart, it says it was not read. A
# share that names no card is left out. With no stretch, it says the host was
# never at its limit.
host_peaks_sql() {
  local s=$1 e=$2 shares runs
  shares='select at, card, phase, step, cpu, mem_mb, working from shares'
  [ "${5:-0}" = 1 ] || shares='select at, card, phase, step, cpu, mem_mb, null from shares'
  [ "${3:-0}" = 1 ] || shares='select null, null, null, null, null, null, null where 0'
  runs='select r.at, r.run, t.card, t.repo, t.started, r.cpu, r.mem_mb from run_shares r join test_runs t on t.id = r.run'
  [ "${4:-0}" = 1 ] || runs='select null, null, null, null, null, null, null where 0'
  cat <<EOF
with
  lim(at, start, d, cpu, mem, new) as (
    select at, max(at - secs, $s), max(0, min(at, $e) - max(at - secs, $s)),
      coalesce(cpu_busy >= 90, 0), coalesce(mem_pressure >= 2, 0),
      case when lag(at) over (order by at) = at - secs then 0 else 1 end
    from readings
    where at > $s and at < $e + $HOST_GAP and at - secs < $e and (cpu_busy >= 90 or mem_pressure >= 2)),
  grouped(at, start, d, cpu, mem, n) as (
    select at, start, d, cpu, mem, sum(new) over (order by at rows between unbounded preceding and current row) from lim),
  stretches(n, start, len, cpu, mem) as (
    select n, min(start), sum(d), max(cpu), max(mem) from grouped group by n),
  ranked(k, n, start, len, cpu, mem) as (
    select row_number() over (order by len desc, start), n, start, len, cpu, mem from stretches),
  top(k, n, start, len, cpu, mem) as (select k, n, start, len, cpu, mem from ranked where k <= 5),
  parts(k, len, at, d) as (select t.k, t.len, g.at, g.d from top t join grouped g on g.n = t.n),
  sh(at, card, phase, step, cpu, mem, working) as ($shares),
  rs(at, run, card, repo, started, cpu, mem) as ($runs),
  cards(k, len, at, d, name, cpu, mem, working) as (
    select p.k, p.len, p.at, p.d, sh.card || ' ' || coalesce(sh.step || ' step', sh.phase || ' phase'), sum(sh.cpu), sum(sh.mem),
      max(sh.working)
    from parts p join sh on sh.at = p.at
    where sh.card is not null and coalesce(sh.step, sh.phase) is not null
    group by p.k, p.at, sh.card, sh.step, sh.phase),
  work(k, part, name, cpu, mem, working) as (
    select k, 1, name, sum(1.0 * cpu * d) / len, max(mem),
      case when count(working) > 0 then 100.0 * sum(case when working = 1 then d else 0 end) / len end
    from cards group by k, name
    union all
    select p.k, 2, rs.card || ' ' || rs.repo || ' test run ' || strftime('%Y-%m-%d %H:%M', rs.started, 'unixepoch', 'localtime'),
      sum(1.0 * rs.cpu * p.d) / p.len, max(rs.mem), null
    from parts p join rs on rs.at = p.at group by p.k, rs.run),
  lines(k, part, o, line) as (
    select -1, 0, 0, ''
    union all select 0, 0, 0, 'Longest stretches with CPU or memory at its limit:' where exists (select 1 from top)
    union all select 0, 0, 0, 'The host was never at its limit for CPU or memory in this period.' where not exists (select 1 from top)
    union all
    select k, 0, 0, '  ' || strftime('%Y-%m-%d %H:%M:%S', start, 'unixepoch', 'localtime') || ' for ' || $(sql_took len) || ', '
      || case when cpu and mem then 'CPU and memory at their limit' when cpu then 'CPU at its limit' else 'memory at its limit' end
      from top
    union all
    select k, part, row_number() over (partition by k, part order by cpu desc, name),
      '    ' || printf('%-44s', name) || ' ' || case when cpu is null then 'CPU not read' else 'CPU ' || printf('%.1f%%', cpu) end
      || ', ' || case when mem is null then 'memory not read' else 'memory ' || mem || ' MB' end
      || case when part = 2 then '' when working is null then ', working not read'
        else ', working ' || printf('%.0f%%', working) || ' of it' end
      from work
    union all
    select k, 3, 0, '    no card or test run was going' from top t where not exists (select 1 from work w where w.k = t.k))
select line from lines order by k, part, o;
EOF
}

# The steps and the phases that used the most CPU time, and that held the
# most memory at once, from $1 to $2: ten of each, each one card's own. Each
# counts what its shares say for the part of their reading in the period,
# as the report counts a reading: its CPU time is its share of all cores
# times that part times the cores, its memory the most its shares held in one
# reading, and its time those parts together.
#
# Then the ten test runs that started in the period and used the most CPU
# time, and the ten that held the most memory at once, each named by its
# card, its repo and when it started, with how long it ran. A run the
# recorder cut short says so, and has as its CPU what the recorder counted
# of it: with none counted, it is only ranked by its memory. One still going
# says that in place of its time. With no step, phase or test run in the
# period, it says so in place of the lists.
host_ranks_sql() {
  local s=$1 e=$2 name ran
  name="'  ' || printf('%-32s', card || ' ' || repo || ' ' || strftime('%Y-%m-%d %H:%M', started, 'unixepoch', 'localtime'))"
  ran="case when ended is null then ', still going'
    else ', ran ' || $(sql_took "cast(round(secs) as integer)") || case when cut = 1 then ', cut short' else '' end end"
  cat <<EOF
with
  runs(card, repo, started, ended, secs, cpu, mem, cut) as (
    select card, repo, started, ended, secs, cpu_secs, mem_mb, cut from test_runs where started >= $s and started < $e),
  parts(at, d, cores) as (
    select at, max(0, min(at, $e) - max(at - secs, $s)), cores from readings
    where at > $s and at < $e + $HOST_GAP and at - secs < $e),
  owned(kind, card, what, at, d, cpu, mem) as (
    select 'step', s.card, s.step, p.at, p.d, s.cpu * p.d * p.cores / 100.0, s.mem_mb
      from parts p join shares s on s.at = p.at where s.card is not null and s.step is not null
    union all
    select 'phase', s.card, s.phase, p.at, p.d, s.cpu * p.d * p.cores / 100.0, s.mem_mb
      from parts p join shares s on s.at = p.at where s.card is not null and s.phase is not null),
  once(kind, card, what, d, cpu, mem) as (
    select kind, card, what, max(d), sum(cpu), sum(mem) from owned group by kind, card, what, at),
  totals(kind, card, what, ran, cpu, mem) as (
    select kind, card, what, sum(d), cast(round(sum(cpu)) as integer), max(mem) from once group by kind, card, what),
  ranked(n, k, line) as (
    select case kind when 'step' then 1 else 3 end, row_number() over (partition by kind order by cpu desc, card, what),
      '  ' || printf('%-24s', card || ' ' || what || ' ' || kind) || ' CPU time ' || $(sql_took cpu) || ', ran ' || $(sql_took ran)
      from totals where cpu is not null
    union all
    select case kind when 'step' then 2 else 4 end, row_number() over (partition by kind order by mem desc, card, what),
      '  ' || printf('%-24s', card || ' ' || what || ' ' || kind) || ' memory ' || mem || ' MB, ran ' || $(sql_took ran)
      from totals where mem is not null
    union all
    select 5, row_number() over (order by cpu desc, started, card, repo),
      $name || ' CPU time ' || $(sql_took "cast(round(cpu) as integer)") || $ran
      from runs where cpu is not null
    union all
    select 6, row_number() over (order by mem desc, started, card, repo),
      $name || ' memory ' || mem || ' MB' || $ran
      from runs where mem is not null),
  heads(n, head) as (values (1, 'Steps that used the most CPU time:'), (2, 'Steps that held the most memory at once:'),
    (3, 'Phases that used the most CPU time:'), (4, 'Phases that held the most memory at once:'),
    (5, 'Test runs that used the most CPU time:'), (6, 'Test runs that held the most memory at once:')),
  found(yes) as (select exists (select 1 from totals) or exists (select 1 from runs)),
  lines(n, k, line) as (
    select 0, 0, ''
    union all select 0, 1, 'No step, phase or test run was recorded in this period.' from found where not yes
    union all select n, 0, head from heads, found where yes
    union all select n, 1, '  none recorded' from heads h, found
      where yes and not exists (select 1 from ranked r where r.n = h.n)
    union all select n, k, line from ranked where k <= 10)
select line from lines order by n, k;
EOF
}

# Where the steps' time went from $1 to $2, from the shares when $3 is 1 and
# the splits when $4 is 1: first the agents' time in all on the host,
# waiting on the model and the rest, over the splits, then the same for the
# 10 steps open longest with a split, each one card's own, longest first.
# Each split counts for the part of its reading in the period, as the report
# counts a reading: its seconds on the host and on the model in that
# proportion, and the rest is that part less the two. Each line says how
# long it was open, and its three parts, to the second, which add up to
# that. Then how many steps were open in the period with no split. With no
# split, it says no step was split, and why.
HOST_NO_SPLIT="an agent's time is split only when it starts in Claude Code while recording is on"
host_split_sql() {
  local s=$1 e=$2 shares splits line why
  why=$(sql_str "$HOST_NO_SPLIT")
  shares='select at, card, step, open from shares'
  [ "${3:-0}" = 1 ] || shares='select null, null, null, null where 0'
  splits='select at, card, step, host_secs, model_secs from splits'
  [ "${4:-0}" = 1 ] || splits='select null, null, null, null, null where 0'
  line="'  ' || printf('%-24s', name) || ' open ' || $(sql_took d) || ': on the host ' || $(sql_took h)
    || ', waiting on the model ' || $(sql_took m) || ', the rest ' || $(sql_took r)"
  cat <<EOF
with
  parts(at, secs, d) as (
    select at, secs, max(0, min(at, $e) - max(at - secs, $s)) from readings
    where at > $s and at < $e + $HOST_GAP and at - secs < $e and secs > 0),
  sh(at, card, step, open) as ($shares),
  x(at, card, step, host, model) as ($splits),
  sp(card, step, d, host, model) as (
    select x.card, x.step, p.d, 1.0 * x.host * p.d / p.secs, 1.0 * x.model * p.d / p.secs
    from parts p join x on x.at = p.at),
  steps(card, step, d, host, model) as (
    select card, step, sum(d), sum(host), sum(model) from sp
    where card is not null and step is not null group by card, step),
  shown(k, name, d, host, model) as (
    select 0, 'all agents', d, host, model from (select count(*) n, sum(d) d, sum(host) host, sum(model) model from sp) where n > 0
    union all
    select row_number() over (order by d desc, card, step), card || ' ' || step || ' step', d, host, model from steps),
  timed(k, name, d, h, m, r) as (
    select k, name, d, cast(round(host) as integer),
      cast(round(host + model) as integer) - cast(round(host) as integer),
      max(0, d - cast(round(host + model) as integer))
    from shown where k <= 10),
  unsplit(n) as (
    select count(*) from (
      select distinct sh.card, sh.step from parts p join sh on sh.at = p.at
        where sh.open = 1 and sh.card is not null and sh.step is not null
      except select card, step from steps)),
  lines(k, line) as (
    select -2, '' union all select -1, 'Where the steps'' time went:'
    union all select k, $line from timed
    union all select 11, '  ' || n || case when n = 1 then ' step' else ' steps' end
        || ' had no split, as ' || $why from unsplit
      where n > 0 and exists (select 1 from sp)
    union all select 0, '  no step was split, as ' || $why where not exists (select 1 from sp))
select line from lines order by k;
EOF
}

# The verdict on the host from $1 to $2, from the splits when $3 is 1, and
# the power state of the readings when $4 is 1, and the waits on the model
# when $5 is 1: the report's last line, after the network line when there
# is one.
#
# A wait on the model is slow when it took over twice the median of every
# wait in model_waits, so 90 days at most: the wait halfway in order of
# length, the later of the two for an even count. A slow wait counts for the
# network when there is a reading over it, and every reading over it, in
# whole or in part, had the CPU, memory and disk below their limit, as the
# report counts it. The period's waits are those that ended in it. With any
# that count, the network line, between blank lines, says the network may
# be the cause: how many of the period's waits were slow while the host was
# below its limit, and the median. A store with no waits on the model has
# none.
#
# The agents' time on the host is their splits' seconds on the host, an
# agent's second each, each split counted for the part of its reading in the
# period, as the report counts a reading. The verdict is the first of these
# that holds:
#   - too little data yet, with under HOST_VERDICT_STEPS steps with a split
#     in the period, each one card's own, or under HOST_VERDICT_SECS of the
#     agents' time on the host. It says how many and how long, against them.
#   - of the CPU, memory and disk, the one at its limit, as the report counts
#     it, for the most of the agents' time on the host, and for at least
#     HOST_VERDICT_PCT% of it, the CPU before memory before the disk when two
#     were as long: the power state was the limit, when over half of that
#     one's time at its limit was on battery, in Low Power Mode or with the
#     thermal state at serious or critical, and otherwise it is the one to
#     upgrade first.
#   - the network was the limit, when the waits that count for it are at
#     least HOST_VERDICT_PCT% of the period's waits on the model. It gives
#     that share and the median.
#   - no upgrade is needed.
# All but the first say how much of the agents' time on the host each was at
# its limit. A store with no splits has too little data, and one whose
# readings have no power state counts them as on power, as a reading with
# none of it does.
HOST_VERDICT_STEPS=10
HOST_VERDICT_SECS=3600
HOST_VERDICT_PCT=10
host_verdict_sql() {
  local s=$1 e=$2 splits power waits took median
  splits='select at, card, step, host_secs from splits'
  [ "${3:-0}" = 1 ] || splits='select null, null, null, null where 0'
  power='coalesce(on_battery = 1 or low_power = 1 or thermal >= 2, 0)'
  [ "${4:-0}" = 1 ] || power=0
  waits='select ended - started, started, ended from model_waits'
  [ "${5:-0}" = 1 ] || waits='select null, null, null where 0'
  took=$(sql_took 'cast(round(t.host) as integer)')
  # A median under a minute is given to a tenth of a second.
  median="case when m < 59.95 then printf('%.1fs', m) else $(sql_took 'cast(round(m) as integer)') end"
  cat <<EOF
with
  parts(at, secs, d, cpu, mem, disk, power) as (
    select at, secs, max(0, min(at, $e) - max(at - secs, $s)),
      coalesce(cpu_busy >= 90, 0), coalesce(mem_pressure >= 2, 0), coalesce(disk_free_pct < 10, 0), $power
    from readings where at > $s and at < $e + $HOST_GAP and at - secs < $e and secs > 0),
  x(at, card, step, host) as ($splits),
  sp(card, step, host, cpu, mem, disk, power) as (
    select x.card, x.step, 1.0 * coalesce(x.host, 0) * p.d / p.secs, p.cpu, p.mem, p.disk, p.power
    from parts p join x on x.at = p.at),
  total(steps, host) as (
    select (select count(*) from (select distinct card, step from sp where card is not null and step is not null)),
      coalesce(sum(host), 0) from sp),
  res(o, name, lim, pow) as (
    select 1, 'the CPU', coalesce(sum(case when cpu then host end), 0), coalesce(sum(case when cpu and power then host end), 0) from sp
    union all
    select 2, 'memory', coalesce(sum(case when mem then host end), 0), coalesce(sum(case when mem and power then host end), 0) from sp
    union all
    select 3, 'the disk', coalesce(sum(case when disk then host end), 0), coalesce(sum(case when disk and power then host end), 0) from sp),
  pcts(cpu, mem, disk) as (
    select max(case when o = 1 then pct end), max(case when o = 2 then pct end), max(case when o = 3 then pct end)
    from (select o, printf('%.1f%%', 100.0 * lim / nullif(t.host, 0)) pct from res, total t)),
  named(o, name, lim, pow) as (
    select o, name, lim, pow from res, total t
    where lim > 0 and 100.0 * lim >= $HOST_VERDICT_PCT * t.host order by lim desc, o limit 1),
  w(d, started, ended) as ($waits),
  med(m) as (select d from w order by d limit 1 offset (select count(*) / 2 from w)),
  inp(d, started, ended) as (select d, started, ended from w where ended >= $s and ended < $e),
  slow(started, ended) as (select i.started, i.ended from inp i, med where i.d > 2 * med.m),
  span(secs) as (select coalesce(max(secs), 0) from readings),
  below(n) as (
    select count(*) from slow, span
    where exists (select 1 from readings r
        where r.at > slow.started and r.at < slow.ended + span.secs and r.at - r.secs < slow.ended)
      and not exists (select 1 from readings r
        where r.at > slow.started and r.at < slow.ended + span.secs and r.at - r.secs < slow.ended
          and (coalesce(r.cpu_busy >= 90, 0) or coalesce(r.mem_pressure >= 2, 0) or coalesce(r.disk_free_pct < 10, 0)))),
  net(n, total, median) as (select b.n, (select count(*) from inp), $median from below b, med),
  lines(k, line) as (
    select 0, ''
    union all
    select 1, 'The network may be the cause: ' || n || ' of ' || total || case when total = 1 then ' wait' else ' waits' end
      || ' on the model ' || case when n = 1 then 'was' else 'were' end || ' slow (over twice the median of ' || median
      || ') while CPU, memory and disk were below their limit.'
    from net where n > 0
    union all
    select 2, '' from net where n > 0
    union all
    select 3, 'Verdict: ' || case
      when t.steps < $HOST_VERDICT_STEPS or t.host < $HOST_VERDICT_SECS then
        'too little data yet: ' || t.steps || case when t.steps = 1 then ' step had its' else ' steps had their' end
        || ' time split, with ' || $took || ' of the agents'' time on the host, and a verdict takes at least '
        || '$HOST_VERDICT_STEPS steps and ' || $(sql_took $HOST_VERDICT_SECS) || '.'
      when f.o is not null then
        case when 2 * f.pow > f.lim then 'the power state was the limit, not ' || f.name else 'upgrade ' || f.name || ' first' end
        || ': it was at its limit for ' || printf('%.1f%%', 100.0 * f.lim / t.host) || ' of the agents'' ' || $took || ' on the host'
        || case when 2 * f.pow > f.lim then ', ' || printf('%.1f%%', 100.0 * f.pow / f.lim)
          || ' of that on battery, in Low Power Mode or with the thermal state at serious or critical' else '' end
        || ' (' || case f.o when 1 then 'memory ' || p.mem || ', disk ' || p.disk
          when 2 then 'CPU ' || p.cpu || ', disk ' || p.disk else 'CPU ' || p.cpu || ', memory ' || p.mem end || ').'
      when nt.n > 0 and 100 * nt.n >= $HOST_VERDICT_PCT * nt.total then
        'the network was the limit: ' || printf('%.1f%%', 100.0 * nt.n / nt.total) || ' of the ' || nt.total
        || case when nt.total = 1 then ' wait on the model was' else ' waits on the model were' end
        || ' slow (over twice the median of ' || nt.median || ') while CPU, memory and disk were below their limit,'
        || ' and each was at its limit for under $HOST_VERDICT_PCT% of the agents'' ' || $took
        || ' on the host (CPU ' || p.cpu || ', memory ' || p.mem || ', disk ' || p.disk || ').'
      else
        'no upgrade is needed: CPU, memory and disk were each at their limit for under $HOST_VERDICT_PCT% of the agents'' '
        || $took || ' on the host (CPU ' || p.cpu || ', memory ' || p.mem || ', disk ' || p.disk || ').'
      end
    from total t left join named f on 1 left join pcts p on 1 left join net nt on 1)
select line from lines order by k;
EOF
}

# The readings taken while each of a card's steps ran, as one line of JSON:
# `host report --card <space> <card> --json`. Anything else it is asked is
# refused on stderr, with nothing on stdout, so that a program never reads
# words as JSON.
#
# A step is each time the card was in it: hand-offs of one step in a row,
# from the hand-off before the first to the last, so the time it waited on
# the human is inside it. The times are log_view's, as `task log` shows
# them, so the two cannot disagree. A `new` or a `start` row has no time
# there, so it has no entry here. The step under way runs to now and is
# open: the one the log counts as under way (card_agent in agents.sh), or
# one whose question still waits.
#
# A reading counts for its seconds inside the step, as the report counts
# one in a period. A step with more than HOST_CARD_POINTS readings is cut
# into that many equal parts, to the second, and each part with a reading in
# it gives one point: the average CPU and memory over its recorded seconds,
# and the worst memory pressure in it. Time with no reading gives no point,
# so it is never a number. With recording off, or with no readings kept, the
# steps are still listed, each with none.
HOST_CARD_POINTS=60
HOST_CARD_FORM='ocnus host report --card <space> <card> --json'
host_card() {
  local name='' card='' json=0 asked=0
  while [ "$#" -gt 0 ]; do
    case $1 in
      --json)
        [ "$json" = 0 ] || die "--json is given once: $HOST_CARD_FORM"
        json=1
        ;;
      --card)
        [ "$asked" = 0 ] || die "--card is given once, for one card: $HOST_CARD_FORM"
        asked=1
        case ${2:-} in '' | --*) die "--card takes a space and a card: $HOST_CARD_FORM" ;; esac
        case ${3:-} in '' | --*) die "--card takes a space and a card: $HOST_CARD_FORM" ;; esac
        name=$2 card=$3
        shift 2
        ;;
      *)
        [ "$asked" = 1 ] || case " $* " in *' --card '*) asked=1 ;; esac
        [ "$asked" = 1 ] ||
          die "--json needs --card: only a card's readings come as JSON, with $HOST_CARD_FORM. The report on a period is in words."
        die "'$1' does not go with --card: a card's readings are those of its steps, whatever the period. Ask with: $HOST_CARD_FORM"
        ;;
    esac
    shift
  done
  [ "$asked" = 1 ] ||
    die "--json needs --card: only a card's readings come as JSON, with $HOST_CARD_FORM. The report on a period is in words."
  [ "$json" = 1 ] || die "--card needs --json: a card's readings come as JSON alone. Ask with: $HOST_CARD_FORM"
  space_named "$name" || die "there is no ocnus space called '$name'. See: ocnus space ls"
  [[ $card =~ $CARD_RE ]] || die "'$card' is not a card ID like ABC-122."
  card=$(printf '%s' "$card" | tr '[:lower:]' '[:upper:]')
  have_sqlite || die "$SQLITE is not installed, and the hand-offs and the readings are kept with it."

  local recording=false now uri attach='' out
  [ ! -d "$HOST_DIR" ] || recording=true
  # As `task log --json` with no store: the same keys, and no steps.
  if [ ! -e "$STORE" ]; then
    printf '{"space":"%s","card":"%s","recording":%s,"steps":[]}\n' "$(json_str "$name")" "$(json_str "$card")" "$recording"
    return
  fi
  now=$(date +%s)
  # With no readings kept, a table with none stands in for them.
  local readings='(select 0 as at, 0 as secs, null as cpu_busy, null as mem_used_mb, null as mem_pressure where 0)'
  if [ -e "$HOST_DB" ]; then
    # In a URI, % starts an escape, ? the options and # the end.
    uri=${HOST_DB//\%/%25}; uri=${uri//\?/%3F}; uri=${uri//\#/%23}
    attach="attach $(sql_str "file:$uri?mode=ro") as host;"
    readings=host.readings
  fi
  # Each table is worked out once, whatever the card's length:
  #   flagged, grouped  the card's rows, numbered by the time it was in a step
  #   spans, latest     each of those times' first and last row, and the
  #                     card's latest row with the step under way, if any
  #   ended, steps      the steps, in order, the one under way running to now
  #   inside, counts    each reading's seconds inside each step, and how
  #                     many readings a step has
  #   spread, pieces    for a step to thin, each reading's seconds in each of
  #                     the equal parts it reaches: the first and the last of
  #                     them are worked out, so no reading is tried against
  #                     every part
  #   points, drawn     each step's points, and all of them as one array
  # SQLite builds the JSON, so no value is escaped by hand.
  out=$(store "$STORE" "$attach
    $(log_view "$name" "$card"),
    flagged(id, run, step, kind, status, next, after, t, prev_t, first) as (
      select id, run, step, kind, status, next, after,
        cast(strftime('%s', at) as integer), cast(strftime('%s', prev_at) as integer),
        case when lag(step) over (order by id) is step then 0 else 1 end
      from shown),
    grouped(id, run, step, kind, status, next, after, t, prev_t, g) as (
      select id, run, step, kind, status, next, after, t, prev_t,
        sum(first) over (order by id rows between unbounded preceding and current row)
      from flagged),
    spans(g, first_id, last_id) as (
      select g, min(id), max(id) from grouped where kind != 'start' group by g),
    latest(run, step, t, under) as (
      select run, step, t, case when status in ('answered', 'needs-human') then step
        when status = 'done' and coalesce(next, '') not in ('', 'start', 'setup', 'merged') then next end
      from grouped where after is null),
    ended(o, run, step, s, e, open) as (
      select sp.g, l.run, l.step, coalesce(f.prev_t, f.t), l.t, l.after is null and l.step is u.under
      from spans sp join grouped f on f.id = sp.first_id join grouped l on l.id = sp.last_id left join latest u on 1
      union all
      select (select max(g) from grouped) + 1, run, under, t, t, 1 from latest
      where under is not null and under is not step),
    steps(n, run, step, s, e, open) as (
      select row_number() over (order by o), run, step, s, case when open then max($now, e) else e end, open from ended),
    inside(n, at, a, b, cpu, mem, pressure) as (
      select st.n, g.at, max(g.at - g.secs, st.s), min(g.at, st.e), g.cpu_busy, g.mem_used_mb, g.mem_pressure
      from steps st cross join $readings g
        on g.at > st.s and g.at < st.e + $HOST_GAP and g.at - g.secs < st.e
      where min(g.at, st.e) > max(g.at - g.secs, st.s)),
    counts(n, readings, recorded) as (select n, count(*), sum(b - a) from inside group by n),
    spread(n, k, last, s, len, a, b, cpu, mem, pressure) as (
      select p.n, ($HOST_CARD_POINTS * (p.a - st.s + 1) - 1) / (st.e - st.s), ($HOST_CARD_POINTS * (p.b - st.s) - 1) / (st.e - st.s),
        st.s, st.e - st.s, p.a, p.b, p.cpu, p.mem, p.pressure
      from inside p join counts c on c.n = p.n and c.readings > $HOST_CARD_POINTS join steps st on st.n = p.n
      union all
      select n, k + 1, last, s, len, a, b, cpu, mem, pressure from spread where k < last),
    pieces(n, k, lo, hi, d, cpu, mem, pressure) as (
      select n, k, lo, hi, min(b, hi) - max(a, lo), cpu, mem, pressure from (
        select n, k, s + len * k / $HOST_CARD_POINTS as lo, s + len * (k + 1) / $HOST_CARD_POINTS as hi, a, b, cpu, mem, pressure
        from spread)
      where min(b, hi) > max(a, lo)),
    points(n, o, a, b, d, cpu, mem, pressure) as (
      select p.n, p.at, p.a, p.b, p.b - p.a, p.cpu, p.mem, p.pressure
      from inside p join counts c on c.n = p.n and c.readings <= $HOST_CARD_POINTS
      union all
      select n, k, lo, hi, sum(d), 1.0 * sum(cpu * d) / sum(case when cpu is not null then d end),
        cast(round(1.0 * sum(mem * d) / sum(case when mem is not null then d end)) as integer), max(pressure)
      from pieces group by n, k),
    drawn(n, i, points) as (
      select n, row_number() over (partition by n order by o),
        json_group_array(json_object(
          'start', strftime('%Y-%m-%dT%H:%M:%SZ', a, 'unixepoch'),
          'end', strftime('%Y-%m-%dT%H:%M:%SZ', b, 'unixepoch'), 'seconds', d,
          'cpu_busy', round(cpu, 1), 'mem_used_mb', mem,
          'mem_pressure', case when pressure >= 4 then 'critical' when pressure >= 2 then 'warning'
            when pressure is not null then 'normal' end))
          over (partition by n order by o rows between unbounded preceding and unbounded following)
      from points)
    select json_object('space', $(sql_str "$name"), 'card', $(sql_str "$card"), 'recording', json('$recording'),
      'steps', json((select json_group_array(json(entry)) from (
        select json_object('run', st.run, 'step', st.step,
          'start', strftime('%Y-%m-%dT%H:%M:%SZ', st.s, 'unixepoch'),
          'end', strftime('%Y-%m-%dT%H:%M:%SZ', st.e, 'unixepoch'),
          'seconds', max(st.e - st.s, 0), 'open', json(case when st.open then 'true' else 'false' end),
          'readings', coalesce(c.readings, 0), 'recorded', coalesce(c.recorded, 0),
          'points', json(coalesce(d.points, '[]'))) as entry
        from steps st left join counts c on c.n = st.n left join drawn d on d.n = st.n and d.i = 1
        order by st.n))));") || {
    # Which of the two it could not read: the hand-offs alone are tried again.
    [ -n "$attach" ] && store "$STORE" 'select count(*) from handoffs where 0;' >/dev/null ||
      die "could not read the hand-offs in $STORE. It may not be ocnus's store."
    die "could not read the readings in $HOST_DB. They may not be the ones ocnus host records."
  }
  [ -n "$out" ] || die "could not read the hand-offs in $STORE. It may not be ocnus's store."
  say "$out"
}

cmd_host() {
  case ${1:-} in
    '') [ "$#" -le 1 ] || die "$HOST_USAGE"; host_show ;;
    on) shift; host_on "$@" ;;
    off) shift; host_off "$@" ;;
    report) shift; host_report "$@" ;;
    record) shift; host_record "$@" ;;
    *) die "$HOST_USAGE" ;;
  esac
}
