# Recording the host: how hard the machine entourage runs on works while its
# agents are open. Sourced by cli/entourage.
#
# Recording is off until the human turns it on with `host on`, and it is on
# while the host folder is there. `host off` stops the recorder and deletes
# the folder, every reading with it. While it is on, the recorder is one
# terminal in herdr-core, named entourage-host, running `entourage host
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
# name. It keeps the CPU and memory of entourage's agents, every process
# under a terminal labelled with a space, apart from everything else on the
# host, which is one number each, and the recorder's own CPU apart from both.
# A process outside those terminals is never written down, not even its pid.
# Readings go in a SQLite file of their own, not the hand-off store, so that
# `host off` can delete every one of them and never a hand-off.

HOST_DIR=$ENT_HOME/host
HOST_DB=$HOST_DIR/readings.db
# The recorder's terminal in herdr-core. hc lets one live terminal hold a
# name, so a second wake fails, and there is never more than one recorder.
HOST_TERMINAL=entourage-host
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
HOST_TABLE='create table if not exists readings (
  at integer not null, secs integer not null, agents integer not null,
  cpu_busy real, cpu_system real, cpu_p real, cpu_e real, cpu_self real,
  cpu_agents real, cpu_rest real,
  mem_pressure integer, mem_used_mb integer, mem_agents_mb integer, mem_rest_mb integer,
  swap_used_mb integer, swap_ins integer, swap_outs integer, compressed_mb integer,
  disk_read_kb integer, disk_write_kb integer, disk_free_pct real);
create index if not exists readings_at on readings (at);'
# The columns added since, each with its type, one a line. host_table gives
# them to a store made before them, as to a new one.
HOST_ADDED='net_in_kb integer
net_out_kb integer
net_wifi integer
net_resent_pct real
wifi_rssi integer
wifi_noise integer
on_battery integer
low_power integer
thermal integer'
HOST_COLUMNS='at, secs, agents, cpu_busy, cpu_system, cpu_p, cpu_e, cpu_self,
  cpu_agents, cpu_rest, mem_pressure, mem_used_mb, mem_agents_mb, mem_rest_mb,
  swap_used_mb, swap_ins, swap_outs, compressed_mb,
  disk_read_kb, disk_write_kb, disk_free_pct,
  net_in_kb, net_out_kb, net_wifi, net_resent_pct, wifi_rssi, wifi_noise,
  on_battery, low_power, thermal'

# Make the table of readings, and add the HOST_ADDED columns it does not
# have, all of them in one go.
host_table() {
  local have name type sql=
  store "$HOST_DB" "$HOST_TABLE" || return 1
  have=$(store "$HOST_DB" "select ' ' || group_concat(name, ' ') || ' ' from pragma_table_info('readings');") || return 1
  while read -r name type; do
    case $have in *" $name "*) ;; *) sql="${sql}alter table readings add column $name $type; " ;; esac
  done <<< "$HOST_ADDED"
  [ -z "$sql" ] || store "$HOST_DB" "begin; ${sql}commit;"
}

HOST_USAGE='usage: entourage host [on|off|report [<period>]] (see: entourage help)'
HOST_PERIODS='a period is <n>d or <n>h back from now, like 7d or 12h; a day, like 2026-11-29; or two days and every day between, like 2026-11-01..2026-11-29'

# --- on and off -------------------------------------------------------------

# Say whether recording is on, and what it has.
host_show() {
  local row count first last state
  if [ ! -d "$HOST_DIR" ]; then
    say "Recording is off: entourage keeps no readings of this machine. Turn it on with: entourage host on"
    return 0
  fi
  say "Recording is on: a reading of CPU, memory, disk, network, and power and heat every $HOST_EVERY seconds while an entourage agent is open."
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
  say "  report    entourage host report [<period>]"
  say "  off       entourage host off, which deletes every reading"
}

host_on() {
  local os
  [ "$#" -eq 0 ] || die "$HOST_USAGE"
  os=$(uname -s 2>/dev/null) || os=
  [ "$os" = Darwin ] ||
    die "recording reads macOS's own tools, so it works on macOS only, and this machine is ${os:-not one uname can name}. Nothing was turned on."
  if [ -d "$HOST_DIR" ]; then
    say "Recording is already on. See it with: entourage host report"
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
  say "Recording is on: a reading of CPU, memory, disk, network, and power and heat every $HOST_EVERY seconds while an entourage agent is open."
  say "  readings  $HOST_DB, kept for $HOST_KEEP_DAYS days"
  say "  report    entourage host report [<period>]"
  say "  off       entourage host off, which deletes every reading"
  host_wake
}

host_off() {
  local tries=0
  [ "$#" -eq 0 ] || die "$HOST_USAGE"
  if [ ! -d "$HOST_DIR" ]; then
    say "Recording is already off: entourage keeps no readings of this machine."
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
    -- "$REPO/cli/entourage" host record </dev/null >/dev/null 2>&1 || true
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

# The terminals' processes, by the terminal's address, as "t7=1234 ", for
# each terminal seen so far in this run. A terminal's process does not
# change while it lives, so hc is asked once.
HOST_PIDS=' '
# How many agents are open, and the pids of entourage's agents' processes:
# host_agents sets them.
HOST_AGENTS=0
HOST_PROCS=
# nettop's counts in the sample before, as the recorder's awk printed them,
# kept here and never in a file.
HOST_NET=

# Count the open agents: the terminals labelled with a space, in every space,
# whose process has a child in ps's list, $1, of each process's pid, ppid and
# RSS. While an agent runs, its terminal's shell is its parent; once it has
# exited, the tab holds only a login shell, with no child. Every process
# under those terminals, their shells included, whether an agent is running
# in them or not, is entourage's: HOST_PROCS. A ps line that does not start
# with three numbers is skipped.
host_agents() {
  local d t pid out pids=' '
  for d in "$SPACES"/*/; do
    [ -d "$d" ] || continue
    d=${d%/}
    for t in $(hc_cmd ls --json --label "entourage.space=${d##*/}" 2>/dev/null |
        jq -r '.terminals[]? | .address // empty' 2>/dev/null); do
      case $t in *[!A-Za-z0-9_/-]*) continue ;; esac
      case $HOST_PIDS in
        *" $t="*) pid=${HOST_PIDS#*" $t="}; pid=${pid%% *} ;;
        *)
          pid=$(hc_cmd get "$t" --json 2>/dev/null | jq -r '.pid // empty' 2>/dev/null) || pid=
          case $pid in '' | *[!0-9]*) continue ;; esac
          HOST_PIDS="$HOST_PIDS$t=$pid "
          ;;
      esac
      pids="$pids$pid "
    done
  done
  # It prints the count, then the processes, from each terminal down.
  out=$(printf '%s\n' "$1" | LC_ALL=C awk -v pids="$pids" '
    BEGIN { n = split(pids, p, " "); for (i = 1; i <= n; i++) want[p[i]] = 1 }
    !($1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/) { next }
    { there[$1] = 1; kids[$2] = kids[$2] " " $1 }
    ($2 in want) && !($2 in seen) { seen[$2] = 1; open++ }
    END {
      q = 0
      for (i = 1; i <= n; i++) if ((p[i] in there) && !(p[i] in mine)) { mine[p[i]] = 1; procs[q++] = p[i] }
      for (h = 0; h < q; h++) {
        m = split(kids[procs[h]], k, " ")
        for (j = 1; j <= m; j++) if (!(k[j] in mine)) { mine[k[j]] = 1; procs[q++] = k[j] }
      }
      printf "%d", open + 0
      for (h = 0; h < q; h++) printf " %s", procs[h]
      print ""
    }') || out=0
  HOST_AGENTS=${out%% *}
  case $out in *' '*) HOST_PROCS=${out#* } ;; *) HOST_PROCS= ;; esac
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
BEGIN {
  cores = pcores = 0
  while ((getline line < prevfile) > 0) {
    n = split(line, f, " ")
    if (f[1] == "core" && n == 5) { pb[f[2]] = f[3]; psy[f[2]] = f[4]; pt[f[2]] = f[5]; pcores++ }
    else if (f[1] == "proc" && n == 4 && isnum(f[4])) { wasof[f[2]] = f[3]; was[f[2]] = f[4] }
    else if (n == 2 && isnum(f[2])) prev[f[1]] = f[2]
  }
  close(prevfile)
  n = split(procs, f, " ")
  for (i = 1; i <= n; i++) mine[f[i]] = 1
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
  if ($1 in mine) { par[$1] = $2; rss += $3 } }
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
  for (x in tnow) { pp = par[x]; print "proc", x, pp, sprintf("%.3f", tnow[x]) > outfile }
  close(outfile)

  if (prev["pid"] != pid || !("at" in prev)) exit
  secs = at - prev["at"]
  if (secs <= 0 || secs > gap) exit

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
  if (gottime && ("times" in prev) && cores > 0) {
    spent = 0
    for (x in tnow) spent += ((x in was) && tnow[x] + 0 >= was[x] + 0) ? tnow[x] - was[x] : tnow[x]
    for (x in was) {
      if (!gone(x)) continue
      a = wasof[x]; hops = 0
      while ((a in was) && gone(a) && hops++ < 100000) a = wasof[a]
      if (still(a)) spent -= was[x]
    }
    cpu_agents = spent > 0 ? 100 * spent / (secs * cores) : 0
    if (busy != "" && cpu_self != "") { cpu_rest = busy - cpu_agents - cpu_self; if (cpu_rest < 0) cpu_rest = 0 }
  }

  used = compressed = ""
  if (isnum(page) && ("Anonymous pages" in vm) && ("Pages wired down" in vm) && ("Pages occupied by compressor" in vm)) {
    used = (vm["Anonymous pages"] - vm["Pages purgeable"] + vm["Pages wired down"] + vm["Pages occupied by compressor"]) * page / 1048576
    compressed = vm["Pages occupied by compressor"] * page / 1048576
  }
  mem_agents = gotps ? rss / 1024 : ""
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

  printf "%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s\n",
    int0(at), int0(secs), int0(agents), dec(busy), dec(sysp), dec(cpu_p), dec(cpu_e), dec(cpu_self),
    dec(cpu_agents), dec(cpu_rest), int0(pressure), int0(used), int0(mem_agents), int0(mem_rest),
    int0(swap), int0(grew("swin")), int0(grew("swout")), int0(compressed),
    int0(rdk == "" ? "" : rdk / 1024), int0(wrk == "" ? "" : wrk / 1024), dec(free),
    int0(nin == "" ? "" : nin / 1024), int0(nout == "" ? "" : nout / 1024), int0(wifi), dec(resent),
    int0(rssi), int0(noise), int0(batt), int0(lowpower), int0(thermal)
}'

# Delete the readings older than HOST_KEEP_DAYS, as of $1.
host_prune() {
  case $1 in '' | *[!0-9]*) return 0 ;; esac
  store "$HOST_DB" "delete from readings where at < $1 - $((HOST_KEEP_DAYS * 86400));" || true
}

# The recorder: `host record`, which host_wake starts in its terminal. It
# takes a reading every HOST_EVERY seconds while an agent is open, and exits
# once none is, once the host folder has gone, or when hc kill hangs it up.
host_record() {
  local ps at out row types readings=0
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
    host_agents "$ps"
    [ "$HOST_AGENTS" -gt 0 ] || return 0
    at=$(date +%s) || return 0
    case $at in '' | *[!0-9]*) return 0 ;; esac
    # The shell's own CPU, and that of every program it has run: a builtin,
    # so it is run here and not in a subshell, which would count only its own.
    times > "$HOST_DIR/self" 2>/dev/null || return 0
    out=$(host_sample "$ps" | LC_ALL=C awk -v pid="$$" -v at="$at" -v agents="$HOST_AGENTS" -v types="$types" \
      -v procs="$HOST_PROCS" -v gap="$HOST_GAP" -v prevfile="$HOST_DIR/sample" -v selffile="$HOST_DIR/self" \
      -v outfile="$HOST_DIR/sample.next" "$HOST_AWK" 2>/dev/null) || out=
    mv -f "$HOST_DIR/sample.next" "$HOST_DIR/sample" 2>/dev/null || true
    # nettop's counts first, then the reading, if there is one.
    HOST_NET=${out%%$'\n'*}
    case $out in *$'\n'*) row=${out#*$'\n'} ;; *) row= ;; esac
    if [ -n "$row" ] && store "$HOST_DB" "insert into readings ($HOST_COLUMNS) values ($row);"; then
      readings=$((readings + 1))
      [ $((readings % HOST_PRUNE_EVERY)) != 0 ] || host_prune "$at"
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
# reading is shown as missing, never as idle.
host_report() {
  local period=${1:-7d} now start end n first last row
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
    say "Recording is off, so there are no readings of this machine. Turn it on with: entourage host on"
    return 0
  fi
  have_sqlite || die "$SQLITE is not installed, and the readings are kept with it."
  [ -f "$HOST_DB" ] && row=$(store "$HOST_DB" "select count(*) from readings where at > $start and at < $end + $HOST_GAP and at - secs < $end;") ||
    row=0
  if [ "${row:-0}" = 0 ]; then
    store ':memory:' "select 'No readings of this machine from ' || strftime('%Y-%m-%d %H:%M', $start, 'unixepoch', 'localtime')
      || ' to ' || strftime('%Y-%m-%d %H:%M', $end, 'unixepoch', 'localtime') || ' ($period): all ' || $(sql_took "($end - $start)")
      || ' of it is missing.';"
    say "Recording is on, and takes a reading every $HOST_EVERY seconds while an entourage agent is open."
    return 0
  fi
  store "$HOST_DB" "$(host_report_sql "$start" "$end" "$period")" ||
    die "could not read $HOST_DB"
}

# The report's query, for the period from $1 to $2, named $3. A reading
# covers the secs before its at, so each one counts for the part of that
# which falls in the period, and in each day.
host_report_sql() {
  local s=$1 e=$2 name=$3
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
      case when sum(self_d) > 0 then sum(self_time) / sum(self_d) end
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
