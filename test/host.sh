# Tests for recording the host (cli/lib/host.sh): turning it on and off, the
# recorder's readings, and the report. The Mac's own tools are stand-ins
# (stub_host), and so is herdr-core (stub_core). Sourced by test/run.sh.

BLOCK='step: build
status: done
next: review
summary: Built the export.'

# A machine the recorder can run on: the space demo, herdr-core, and the
# Mac's tools as stand-ins. Every call to hc so far is forgotten.
host_demo() {
  "$E" space new demo >/dev/null
  stub_core
  stub_host
  : > "$TMP/hc-calls.log"
}
# Recording on, as `host on` leaves it, with every call to hc forgotten.
recording_on() {
  "$E" host on >/dev/null 2>"$TMP/err" || fail "host on exited non-zero: $(cat "$TMP/err")"
  : > "$TMP/hc-calls.log"
}
# Run the recorder as its terminal does, and fail when it exits non-zero.
record() {
  "$E" host record >"$TMP/out" 2>&1 || fail "host record exited non-zero: $(cat "$TMP/out")"
}
# What the machine holds, leaving out the host folder.
outside_host() { machine_snapshot | grep -v ' \./\.config/entourage/host' || true; }

# --- on and off -------------------------------------------------------------

host_on_makes_the_store_and_wakes_the_recorder() {
  host_demo
  local out
  out=$("$E" host on 2>&1) || fail "host on exited non-zero: $out"
  [ -d "$(host_dir)" ] || fail "made no host folder"
  [ "$(host_rows)" = 0 ] || fail "made no table of readings: $(host_rows)"
  [ "$(recorder_runs)" = "run --bg --no-parent --rm --name entourage-host --cwd $(host_dir) -- $REPO/cli/entourage host record" ] ||
    fail "did not wake the recorder once: $(hc_calls)"
  case $out in *"Recording is on"*"entourage host off"*) ;; *) fail "did not say recording is on, and how to turn it off: $out" ;; esac
}

host_off_stops_the_recorder_and_deletes_every_reading() {
  host_demo; recording_on
  "$E" task handoff demo ABC-1 <<< "$BLOCK" >/dev/null || fail "could not record a hand-off to start from"
  host_sql "insert into readings (at, secs, agents) values (1800000000, 10, 1);" >/dev/null
  # The recorder is live until hc kill has stopped it, which takes one wait.
  printf '%s\n' '{"address":"t3","name":"entourage-host","state":"live"}' > "$TMP/hc-get-entourage-host.json"
  printf '#!/usr/bin/env bash\necho "$*" >> "%s"\nrm -f "%s"\n' "$TMP/sleep-calls.log" "$TMP/hc-get-entourage-host.json" > "$TMP/bin/sleep"
  local out
  out=$("$E" host off 2>&1) || fail "host off exited non-zero: $out"
  [ "$(hc_calls | head -n 2 | tr '\n' '|')" = 'kill entourage-host|get entourage-host --json|' ] ||
    fail "did not stop the recorder, then look whether it had stopped: $(hc_calls)"
  [ "$(sleeps)" = 0.2 ] || fail "did not wait once for the recorder to stop: $(sleeps)"
  [ ! -e "$(host_dir)" ] || fail "left the host folder: $(ls -A "$(host_dir)")"
  case $out in *"Recording is off, and every reading is deleted."*) ;; *) fail "did not say so: $out" ;; esac
  # Read whole before it is matched: task log goes on writing after the
  # hand-off, and grep -q stopping early would break its pipe.
  out=$("$E" task log demo ABC-1 2>&1)
  case $out in *'Built the export.'*) ;; *) fail "deleted a hand-off: $out" ;; esac
}

host_on_when_on() {
  host_demo; recording_on
  host_sql "insert into readings (at, secs, agents) values (1800000000, 10, 1);" >/dev/null
  local out
  out=$("$E" host on 2>&1) || fail "host on exited non-zero when on: $out"
  case $out in *"Recording is already on"*) ;; *) fail "did not say it is on already: $out" ;; esac
  [ "$(host_rows)" = 1 ] || fail "turning it on again lost readings: $(host_rows)"
}

host_off_when_off() {
  host_demo
  local out
  out=$("$E" host off 2>&1) || fail "host off exited non-zero when off: $out"
  case $out in *"Recording is already off"*) ;; *) fail "did not say it is off already: $out" ;; esac
  [ -z "$(hc_calls)" ] || fail "asked herdr-core something: $(hc_calls)"
}

host_on_refuses_another_os() {
  host_demo
  echo Linux > "$TMP/host/uname"
  local before out code=0
  before=$(machine_snapshot)
  out=$("$E" host on 2>&1) || code=$?
  [ "$code" = 1 ] || fail "exited $code on Linux, not 1: $out"
  case $out in *"macOS only"*Linux*) ;; *) fail "did not say why: $out" ;; esac
  [ "$(machine_snapshot)" = "$before" ] || fail "made something: $(diff <(printf '%s\n' "$before") <(machine_snapshot))"
  [ -z "$(hc_calls)" ] || fail "asked herdr-core something: $(hc_calls)"
}

host_says_whether_recording_is_on() {
  host_demo
  local out
  out=$("$E" host 2>&1) || fail "host exited non-zero: $out"
  case $out in "Recording is off"*"entourage host on") ;; *) fail "did not say it is off: $out" ;; esac
  recording_on
  out=$("$E" host 2>&1) || fail "host exited non-zero: $out"
  case $out in "Recording is on"*"readings  none yet"*"recorder  not running"*) ;; *) fail "did not say it is on, with no readings: $out" ;; esac
  host_sql "insert into readings (at, secs, agents) values (1800000000, 10, 1), (1800000010, 10, 1);" >/dev/null
  printf '%s\n' '{"address":"t3","name":"entourage-host","state":"live"}' > "$TMP/hc-get-entourage-host.json"
  out=$(TZ=UTC "$E" host 2>&1) || fail "host exited non-zero: $out"
  case $out in *"readings  2, from 2027-01-15 08:00 to 2027-01-15 08:00"*"recorder  running"*) ;; *) fail "did not say what it has: $out" ;; esac
}

host_on_leaves_nothing_to_start_with_the_machine() {
  host_demo
  stub launchctl; stub crontab
  local before
  before=$(outside_host)
  "$E" host on >/dev/null 2>&1 || fail "host on exited non-zero"
  [ "$(outside_host)" = "$before" ] ||
    fail "made something outside the host folder: $(diff <(printf '%s\n' "$before") <(outside_host))"
  [ ! -e "$HOME/Library/LaunchAgents" ] || fail "made a LaunchAgents folder"
  [ ! -e "$TMP/launchctl-calls.log" ] && [ ! -e "$TMP/crontab-calls.log" ] || fail "asked launchd or cron to start something"
  case $(recorder_runs) in *--keep*) fail "the recorder's terminal comes back after a restart: $(recorder_runs)" ;; esac
  case $(recorder_runs) in *--label*) fail "the recorder's terminal is labelled, so the app could show it: $(recorder_runs)" ;; esac
}

# --- the recorder -----------------------------------------------------------

recorder_reads_every_10_seconds_while_an_agent_is_open() {
  host_demo; recording_on
  local n base=1800000000
  for n in 1 2 3 4; do mac_sample "$n" $((base + 10 * (n - 1))); done
  host_no_agent 4
  record
  [ "$(host_rows)" = 2 ] || fail "expected 2 readings, got $(host_rows)"
  [ "$(sleeps)" = "10 10 10" ] || fail "slept $(sleeps), not 10 10 10"
  [ "$(host_sql 'select group_concat(at || ":" || secs || ":" || agents, " ") from (select * from readings order by at);')" = \
    "$((base + 10)):10:1 $((base + 20)):10:1" ] || fail "wrong readings: $(host_sql 'select * from readings;')"
}

# Two samples of a Mac with an E core and a P core, whose every counter is
# known, give every column of the reading.
recorder_reads_the_host() {
  host_demo; recording_on
  printf '%s\n' "$IOREG_TREE" > "$TMP/host/ioreg-tree"
  host_agent 1; host_agent 2; host_no_agent 3
  host_tool 1 date 1800000000
  host_tool 2 date 1800000010
  # User, system, idle and nice ticks: the E core is 40% busy, 10% in the
  # system, and the P core 90%, 15% in the system.
  host_tool 1 osascript $'1000 500 8000 0\n2000 1000 7000 100'
  host_tool 2 osascript $'1300 600 8600 0\n2700 1150 7100 150'
  host_tool 1 vm_stat "$(vm_stat_out 90000 3000 40000 9000 1000 500)"
  host_tool 2 vm_stat "$(vm_stat_out 100000 4000 50000 10048 1012 503)"
  host_tool 1 sysctl $'1\ntotal = 2048.00M  used = 1000.00M  free = 1048.00M  (encrypted)'
  host_tool 2 sysctl $'2\ntotal = 2048.00M  used = 1024.25M  free = 1023.75M  (encrypted)'
  host_tool 1 ioreg "$(ioreg_out 10485760 20971520; ioreg_out 1048576 1048576)"
  host_tool 2 ioreg "$(ioreg_out 12582912 22020096; ioreg_out 2097152 1048576)"
  host_tool 1 df "$(df_out 1000000 100000)"
  host_tool 2 df "$(df_out 1000000 95000)"
  record
  [ "$(host_rows)" = 1 ] || fail "expected 1 reading, got $(host_rows)"
  # Memory used is anonymous less purgeable, plus wired and compressed:
  # 156048 pages of 16 KB. Disk is the change in both disks' bytes.
  local got want='1800000010|10|1|65.0|12.5|90.0|40.0|2|2438|1024|12|3|157|3072|1024|9.5'
  got=$(host_sql 'select at, secs, agents, cpu_busy, cpu_system, cpu_p, cpu_e, mem_pressure, mem_used_mb,
    swap_used_mb, swap_ins, swap_outs, compressed_mb, disk_read_kb, disk_write_kb, disk_free_pct from readings;')
  [ "$got" = "$want" ] || fail "wrong reading: got $got, want $want"
  # The recorder's own CPU, every tool it ran included, as a share of both
  # cores: what the case's own run took, so a number between none and all.
  host_sql "select typeof(cpu_self) = 'real' and cpu_self >= 0 and cpu_self <= 100 from readings;" | grep -qx 1 ||
    fail "cpu_self is not a share of the cores: $(host_row cpu_self)"
}

recorder_reads_a_mac_without_core_types() {
  host_demo; recording_on
  mac_sample 1 1800000000; mac_sample 2 1800000010; host_no_agent 3
  rm -f "$TMP/host/ioreg-tree"
  record
  [ "$(host_sql 'select typeof(cpu_p), typeof(cpu_e), cpu_busy from readings;')" = 'null|null|40.0' ] ||
    fail "wrong CPU for a Mac without core types: $(host_sql 'select cpu_busy, cpu_p, cpu_e from readings;')"
}

# A tool that fails leaves its own values out of the reading, and only them.
recorder_keeps_a_reading_when_a_tool_fails() {
  host_demo; recording_on
  mac_sample 1 1800000000; mac_sample 2 1800000010; host_no_agent 3
  rm -f "$TMP/host/2/df"
  record
  [ "$(host_sql 'select typeof(disk_free_pct), cpu_busy, disk_read_kb from readings;')" = 'null|40.0|1024' ] ||
    fail "lost more than the disk's free space: $(host_sql 'select * from readings;')"
}

recorder_exits_with_no_agent_open() {
  host_demo; recording_on
  mac_sample 1 1800000000; host_no_agent 1
  record
  [ "$(host_rows)" = 0 ] || fail "took a reading: $(host_rows)"
  [ -z "$(sleeps)" ] || fail "slept: $(sleeps)"
}

recorder_counts_a_tab_with_only_its_shell_as_closed() {
  host_demo; recording_on
  mac_sample 1 1800000000; mac_sample 2 1800000010
  host_agent 1 closed
  record
  [ "$(host_rows)" = 0 ] || fail "took a reading: $(host_rows)"
  [ -z "$(sleeps)" ] || fail "slept: $(sleeps)"
}

recorder_stops_when_the_folder_goes() {
  host_demo; recording_on
  local n
  for n in 1 2 3; do mac_sample "$n" $((1800000000 + 10 * (n - 1))); done
  touch "$TMP/host/2/gone"
  record
  [ "$(sleeps)" = 10 ] || fail "slept $(sleeps), not once"
  [ ! -e "$(host_dir)" ] || fail "made the host folder again: $(ls -A "$(host_dir)")"
}

recorder_stops_on_a_hangup() {
  host_demo; recording_on
  local n
  for n in 1 2 3 4; do mac_sample "$n" $((1800000000 + 10 * (n - 1))); done
  touch "$TMP/host/3/hangup"
  record
  [ "$(sleeps)" = "10 10" ] || fail "slept $(sleeps), not twice"
  [ "$(host_rows)" = 1 ] || fail "expected 1 reading, got $(host_rows)"
}

recorder_starts_again_after_the_host_slept() {
  host_demo; recording_on
  mac_sample 1 1800000000; mac_sample 2 1800003600; mac_sample 3 1800003610; host_no_agent 4
  record
  [ "$(host_sql 'select at || ":" || secs from readings;')" = '1800003610:10' ] ||
    fail "a reading covers the gap, or none came after it: $(host_sql 'select * from readings;')"
}

# --- entourage's agents apart from the rest ---------------------------------

# Two samples of mac_sample's Mac, 10 seconds apart, whose two cores are 40%
# busy, with 2438.25 MB of memory used, and the agent of t1 open: its shell
# is 77. ps prints $1 in sample 1 and $2 in sample 2, then no agent is open,
# so the recorder takes one reading. Each process's CPU time is in seconds,
# so 1 second of it over the 10 is 5% of the two cores.
agents_demo() {
  host_demo; recording_on
  mac_sample 1 1800000000; mac_sample 2 1800000010; host_no_agent 3
  host_tool 1 ps "$1"
  host_tool 2 ps "$2"
}
# The new columns of the reading, as cpu_agents|cpu_rest|mem_agents_mb|mem_rest_mb.
agents_row() { host_sql 'select cpu_agents, cpu_rest, mem_agents_mb, mem_rest_mb from readings;'; }

# The agent's shell, its harness and a test run under the harness are
# entourage's. launchd, the terminals' server and Slack are not, so they
# count only in the rest, and the recorder's own CPU is in neither.
recorder_keeps_the_agents_apart() {
  local ps=$'    1     0  20480\n   60     1  30720\n   77    60   4096\n  500    77 409600\n  600   500 110592\n123456     1 921600'
  agents_demo "$ps" "$ps"
  agent_times 1 77 1.000 500 10.000 600 1.000
  # osascript is never asked for Slack's time, so a time for it is not counted.
  agent_times 2 77 1.000 500 11.500 600 1.500 123456 50.000
  record
  [ "$(host_rows)" = 1 ] || fail "expected 1 reading, got $(host_rows)"
  [ "$(osascript_pids 1)|$(osascript_pids 2)" = '77 500 600|77 500 600' ] ||
    fail "osascript was not asked for the agents' processes alone: $(cat "$TMP/osascript-args.log")"
  # 2 seconds of CPU, and 512 MB of RSS, of 2438.25 MB used.
  [ "$(host_sql 'select cpu_agents, mem_agents_mb, mem_rest_mb from readings;')" = '10.0|512|1926' ] ||
    fail "wrong share for the agents: $(agents_row)"
  # The rest is what was busy less the agents and the recorder, whose own
  # CPU is the case's own run. Each is rounded to 0.01, and cpu_busy and
  # cpu_agents are exact.
  host_sql 'select cpu_self > 0 and abs(cpu_rest - (cpu_busy - cpu_agents - cpu_self)) <= 0.0100001 from readings;' | grep -qx 1 ||
    fail "cpu_rest is not cpu_busy less cpu_agents and cpu_self: $(host_sql 'select cpu_busy, cpu_agents, cpu_self, cpu_rest from readings;')"
}

recorder_counts_a_new_process_under_an_agent() {
  agents_demo $'    1     0  20480\n   77     1   4096\n  500    77 409600' \
    $'    1     0  20480\n   77     1   4096\n  500    77 409600\n  700   500 102400'
  agent_times 1 77 1.000 500 10.000
  agent_times 2 77 1.000 500 10.500 700 1.000
  record
  # The harness's 0.5 seconds, and all of the new process's 1 second.
  [ "$(host_sql 'select cpu_agents, mem_agents_mb from readings;')" = '7.5|504' ] ||
    fail "did not count all of a new process's time: $(agents_row)"
}

# A test run, 600, and its child, 601, are both seen in sample 1, and both
# exit. 601 used 0.5 seconds more, and 600 waited for it; 600 used 0.5 more,
# and the harness, 500, waited for 600. So the harness's time holds their
# 4 seconds, 3 of them counted before, and its own 0.5.
recorder_counts_an_exited_process_once() {
  agents_demo $'    1     0  20480\n   77     1   4096\n  500    77 409600\n  600   500 10240\n  601   600 10240' \
    $'    1     0  20480\n   77     1   4096\n  500    77 409600'
  agent_times 1 77 1.000 500 10.000 600 2.000 601 1.000
  agent_times 2 77 1.000 500 14.500
  record
  [ "$(host_sql 'select cpu_agents from readings;')" = '7.5' ] ||
    fail "did not count the exited processes' time once: $(agents_row)"
}

# 610, under the harness, starts 700 and exits, and launchd takes 700 over.
# 610 used 0.5 seconds more, which the harness waited for and holds, with
# its own 0.2. 700 is no longer under the agent's terminal, so it counts in
# the rest from then on.
recorder_stops_counting_a_process_launchd_takes_over() {
  agents_demo $'    1     0  20480\n   77     1   4096\n  500    77 409600\n  610   500 10240\n  700   610 102400' \
    $'    1     0  20480\n   77     1   4096\n  500    77 409600\n  700     1 102400'
  agent_times 1 77 1.000 500 10.000 610 1.000 700 3.000
  agent_times 2 77 1.000 500 11.700
  record
  [ "$(osascript_pids 2)" = '77 500' ] || fail "osascript was asked for $(osascript_pids 2), not 77 500"
  [ "$(host_sql 'select cpu_agents, mem_agents_mb from readings;')" = '3.5|404' ] ||
    fail "counted the process launchd took over: $(agents_row)"
}

# A second tab, t2, holds only its shell, 88, whose time holds an agent that
# ran in it before. In sample 2 it starts an agent again, 800.
recorder_counts_a_tab_that_starts_again_once() {
  agents_demo $'    1     0  20480\n   77     1   4096\n  500    77 409600\n   88     1   4096' \
    $'    1     0  20480\n   77     1   4096\n  500    77 409600\n   88     1   4096\n  800    88 102400'
  local n
  for n in 1 2; do
    printf '%s\n' '{"terminals":[{"address":"t1","state":"live","labels":{"entourage.space":"demo"}},{"address":"t2","state":"live","labels":{"entourage.space":"demo"}}]}' \
      > "$TMP/host/$n/hc-ls.json"
  done
  cp "$TMP/host/1/hc-ls.json" "$TMP/hc-ls.json"
  printf '%s\n' '{"address":"t2","pid":88,"state":"live"}' > "$TMP/hc-get-t2.json"
  agent_times 1 77 1.000 500 10.000 88 30.000
  agent_times 2 77 1.000 500 10.500 88 30.000 800 2.000
  record
  [ "$(osascript_pids 1)|$(osascript_pids 2)" = '77 88 500|77 88 500 800' ] ||
    fail "osascript was not asked for both tabs' processes: $(cat "$TMP/osascript-args.log")"
  # The harness's 0.5 seconds and the new agent's 2, not the shell's 30.
  [ "$(host_sql 'select agents, cpu_agents from readings;')" = '2|12.5' ] ||
    fail "did not count the tab that started again once: $(host_sql 'select agents, cpu_agents from readings;')"
}

# osascript fails in sample 2, so neither that reading nor the next, which
# has no times to start from, can say what the agents used: each process
# would otherwise count all the time it has ever used.
recorder_leaves_the_agents_cpu_out_when_osascript_fails() {
  local ps=$'    1     0  20480\n   77     1   4096\n  500    77 409600'
  agents_demo "$ps" "$ps"
  mac_sample 3 1800000020; host_tool 3 ps "$ps"; host_no_agent 4
  agent_times 1 77 1.000 500 10.000
  rm -f "$TMP/host/2/osascript"
  agent_times 3 77 1.000 500 11.000
  record
  [ "$(host_sql "select group_concat(typeof(cpu_agents) || ':' || mem_agents_mb, ' ') from (select * from readings order by at);")" = 'null:404 null:404' ] ||
    fail "worked out the agents' CPU without the times: $(host_sql 'select at, cpu_agents, mem_agents_mb from readings;')"
}

recorder_keeps_the_rest_at_zero_or_more() {
  local ps=$'    1     0  20480\n   77     1   4096\n  500    77 3067904'
  agents_demo "$ps" "$ps"
  agent_times 1 77 1.000 500 10.000
  agent_times 2 77 1.000 500 30.000
  record
  # 20 seconds of the two cores' 20, beside 40% busy, and 3000 MB of RSS
  # beside 2438.25 MB used.
  [ "$(agents_row)" = '100.0|0.0|3000|0' ] || fail "the rest went below 0: $(agents_row)"
}

# --- what a reading never holds ---------------------------------------------

readings_hold_only_numbers() {
  host_demo; recording_on
  mac_sample 1 1800000000; mac_sample 2 1800000010; host_no_agent 3
  # Tools that print names, a command line and a secret beside the numbers,
  # as ps does when asked for them, after each process's pid, ppid and RSS.
  host_tool 2 ps $'    1     0  20480 /sbin/launchd\n   77     1   4096 -zsh\n  500    77 409600 claude --token=SECRET-TOKEN\n123456     1 921600 /Applications/Slack.app/Contents/MacOS/Slack'
  agent_times 1 77 1.000 500 10.000
  agent_times 2 77 1.000 500 11.000
  host_tool 2 ioreg "$(ioreg_out 2097152 4194304)
    \"Product Name\" = \"Slack Disk\""
  host_tool 2 df "Filesystem   1024-blocks      Used Available Capacity iused      ifree %iused  Mounted on
/dev/disk3s1 1000000 1 400000 50% 6917751 4724709840    0%   /Volumes/Slack --token=SECRET-TOKEN"
  record
  [ "$(host_rows)" = 1 ] || fail "expected 1 reading, got $(host_rows)"
  local types word
  types=$(host_sql "select group_concat(type, ' ') from pragma_table_info('readings');")
  [ -n "$types" ] && [ -z "$(printf '%s\n' $types | grep -Evx 'INTEGER|REAL')" ] ||
    fail "a column is not a number: $types"
  sqlite3 -init /dev/null "$(host_db)" .dump > "$TMP/dump" 2>&1
  # Slack's pid, 123456, is outside the agents' terminals, so it is neither
  # written down nor asked about.
  for word in Slack SECRET-TOKEN claude zsh launchd Volumes 123456; do
    ! grep -q -- "$word" "$TMP/dump" || fail "a reading holds '$word': $(grep -- "$word" "$TMP/dump")"
    ! grep -rq -- "$word" "$(host_dir)" || fail "the host folder holds '$word': $(grep -rl -- "$word" "$(host_dir)")"
  done
  ! grep -q 123456 "$TMP/osascript-args.log" || fail "osascript was asked about Slack: $(cat "$TMP/osascript-args.log")"
  [ "$(host_sql 'select cpu_agents, mem_agents_mb from readings;')" = '5.0|404' ] ||
    fail "the agents' share is not in the reading: $(host_sql 'select cpu_agents, mem_agents_mb from readings;')"
}

recorder_runs_no_admin_or_network_command() {
  host_demo; recording_on
  local n before tool
  for n in 1 2 3; do mac_sample "$n" $((1800000000 + 10 * (n - 1))); done
  host_no_agent 4
  before=$(outside_host)
  record
  [ "$(host_rows)" = 2 ] || fail "expected 2 readings, got $(host_rows)"
  for tool in sudo powermetrics curl ssh nc; do
    [ ! -e "$TMP/$tool-calls.log" ] || fail "ran $tool: $(cat "$TMP/$tool-calls.log")"
  done
  [ "$(outside_host)" = "$before" ] ||
    fail "wrote outside the host folder: $(diff <(printf '%s\n' "$before") <(outside_host))"
}

recorder_drops_readings_older_than_90_days() {
  host_demo; recording_on
  local now=1800000000
  host_sql "insert into readings (at, secs, agents) values ($((now - 91 * 86400)), 10, 1), ($((now - 89 * 86400)), 10, 1);" >/dev/null
  host_tool 1 date "$now"; host_no_agent 1
  record
  [ "$(host_sql 'select at from readings;')" = "$((now - 89 * 86400))" ] ||
    fail "kept the wrong readings: $(host_sql 'select at from readings;')"
}

# --- the report -------------------------------------------------------------

# 2026-11-29 12:00 UTC: now, for the report.
NOW=1795953600
# Recording on, now NOW, in UTC.
report_demo() {
  export TZ=UTC
  host_demo; recording_on
  host_tool 1 date "$NOW"
}
# A reading at $1 covering the $2 seconds before it, with the CPU busy $3,
# memory pressure $4, the disk free $5, and the recorder's own CPU $6, or
# none.
reading() {
  host_sql "insert into readings (at, secs, agents, cpu_busy, mem_pressure, disk_free_pct, cpu_self)
    values ($1, $2, 1, $3, $4, $5, ${6:-NULL});" >/dev/null
}
# The report for the period $1, or none; fails when it exits non-zero.
report() {
  "$E" host report "$@" 2>&1 || fail "host report $* exited non-zero: $("$E" host report "$@" 2>&1)"
}
# Fail unless the report $1 has the line $2.
has_line() { printf '%s\n' "$1" | grep -qxF -- "$2" || fail "no line '$2' in: $1"; }

report_says_how_often_each_was_at_its_limit() {
  report_demo
  reading $((NOW - 100)) 10 89.9 1 10
  reading $((NOW - 90)) 10 90 2 9.9
  reading $((NOW - 80)) 10 95 4 50
  reading $((NOW - 70)) 10 10 1 50
  local out
  out=$(report 1h)
  has_line "$out" '  recorded   40s of 1h 00m'
  has_line "$out" '  CPU        at its limit 20s, 50.0% of the recorded time (at least 90% busy across all cores)'
  has_line "$out" '  memory     at its limit 20s, 50.0% of the recorded time (memory pressure at warning or critical)'
  has_line "$out" '  disk       at its limit 10s, 25.0% of the recorded time (under 10% free on the disk holding the home folder)'
  has_line "$out" '  2026-11-29  recorded 40s, missing 59m 20s; at its limit: CPU 50.0%, memory 50.0%, disk 25.0%'
}

report_takes_each_kind_of_period() {
  report_demo
  reading $((NOW - 1800)) 10 50 1 50
  reading $((NOW - 86400)) 10 50 1 50
  reading $((NOW - 9 * 86400)) 10 50 1 50
  reading $((NOW - 28 * 86400)) 10 50 1 50
  local out
  out=$(report 1h)
  has_line "$out" 'The host from 2026-11-29 11:00 to 2026-11-29 12:00 (1h)'
  has_line "$out" '  recorded   10s of 1h 00m'
  out=$(report 2d)
  has_line "$out" '  recorded   20s of 2d 00h'
  out=$(report)
  has_line "$out" 'The host from 2026-11-22 12:00 to 2026-11-29 12:00 (7d)'
  has_line "$out" '  recorded   20s of 7d 00h'
  out=$(report 30d)
  has_line "$out" '  recorded   40s of 30d 00h'
  out=$(report 2026-11-28)
  has_line "$out" 'The host from 2026-11-28 00:00 to 2026-11-29 00:00 (2026-11-28)'
  has_line "$out" '  recorded   10s of 1d 00h'
  out=$(report 2026-11-20..2026-11-28)
  has_line "$out" 'The host from 2026-11-20 00:00 to 2026-11-29 00:00 (2026-11-20..2026-11-28)'
  has_line "$out" '  recorded   20s of 9d 00h'
  # Today ends now.
  out=$(report 2026-11-29)
  has_line "$out" 'The host from 2026-11-29 00:00 to 2026-11-29 12:00 (2026-11-29)'
  has_line "$out" '  recorded   10s of 12h 00m'
  # A day is a local one: five hours behind UTC, 2026-11-28 starts at 05:00
  # UTC, so it holds the reading at noon UTC, and not the one the next day.
  export TZ=XST+5
  out=$(report 2026-11-28)
  has_line "$out" 'The host from 2026-11-28 00:00 to 2026-11-29 00:00 (2026-11-28)'
  has_line "$out" '  recorded   10s of 1d 00h'
  out=$(report 2026-11-29)
  has_line "$out" 'The host from 2026-11-29 00:00 to 2026-11-29 07:00 (2026-11-29)'
  has_line "$out" '  recorded   10s of 7h 00m'
}

report_refuses_a_period_it_cannot_read() {
  report_demo
  reading $((NOW - 100)) 10 50 1 50
  local p out code before
  before=$(machine_snapshot)
  for p in 2026-02-30 2026-13-01 2026-1-5 0d 07d 7w 1.5h 1d2h yesterday 2026-11-29..2026-11-01 2026-11-01..2026-02-30 2027-01-01; do
    code=0
    out=$("$E" host report "$p" 2>&1) || code=$?
    [ "$code" = 1 ] || fail "host report $p exited $code, not 1: $out"
    case $out in
      *"'$p' is not a period"* | *"is not a date like"* | *"ends before it starts"* | *"has not started yet"*) ;;
      *) fail "host report $p did not say why: $out" ;;
    esac
  done
  code=0
  out=$("$E" host report 7d 1h 2>&1) || code=$?
  [ "$code" = 1 ] || fail "host report with two periods exited $code, not 1: $out"
  [ "$(machine_snapshot)" = "$before" ] || fail "a refused report changed the machine"
}

report_shows_time_with_no_readings_as_missing() {
  report_demo
  # Two hours of readings on 2026-11-28, from 09:00 to 11:00.
  host_sql "with recursive r(at) as (select $((NOW - 86400 - 3 * 3600 + 10))
      union all select at + 10 from r where at < $((NOW - 86400 - 3600)))
    insert into readings (at, secs, agents, cpu_busy, mem_pressure, disk_free_pct) select at, 10, 1, 20, 1, 50 from r;" >/dev/null
  local out
  out=$(report 2026-11-28)
  has_line "$out" '  recorded   2h 00m of 1d 00h'
  has_line "$out" '  missing    22h 00m, shown as missing, not idle: no reading was taken then'
  has_line "$out" '  2026-11-28  recorded 2h 00m, missing 22h 00m; at its limit: CPU 0.0%, memory 0.0%, disk 0.0%'
  # A day with no reading is missing all through.
  out=$(report 2d)
  has_line "$out" '  2026-11-27  recorded 0s, missing 12h 00m'
  has_line "$out" '  2026-11-28  recorded 2h 00m, missing 22h 00m; at its limit: CPU 0.0%, memory 0.0%, disk 0.0%'
  has_line "$out" '  2026-11-29  recorded 0s, missing 12h 00m'
}

report_with_no_readings_says_so() {
  report_demo
  reading $((NOW - 30 * 86400)) 10 50 1 50
  local out
  out=$(report)
  has_line "$out" 'No readings of this machine from 2026-11-22 12:00 to 2026-11-29 12:00 (7d): all 7d 00h of it is missing.'
  case $out in *"Recording is on"*) ;; *) fail "did not say recording is on: $out" ;; esac
}

report_when_recording_is_off_says_so() {
  export TZ=UTC
  host_demo
  host_tool 1 date "$NOW"
  local out
  out=$(report)
  case $out in "Recording is off, so there are no readings"*"entourage host on") ;; *) fail "did not say recording is off: $out" ;; esac
  [ ! -e "$(host_dir)" ] || fail "made the host folder"
}

report_says_what_recording_cost() {
  report_demo
  reading $((NOW - 100)) 10 50 1 50 0.2
  reading $((NOW - 70)) 30 50 1 50 0.4
  reading $((NOW - 40)) 10 50 1 50
  local out
  out=$(report 1h)
  has_line "$out" '  recording  used 0.35% of the CPU, all cores together, on average'
}

CASES="host_on_makes_the_store_and_wakes_the_recorder host_off_stops_the_recorder_and_deletes_every_reading
host_on_when_on host_off_when_off host_on_refuses_another_os host_says_whether_recording_is_on
host_on_leaves_nothing_to_start_with_the_machine
recorder_reads_every_10_seconds_while_an_agent_is_open recorder_reads_the_host recorder_reads_a_mac_without_core_types
recorder_keeps_a_reading_when_a_tool_fails recorder_exits_with_no_agent_open recorder_counts_a_tab_with_only_its_shell_as_closed
recorder_stops_when_the_folder_goes recorder_stops_on_a_hangup recorder_starts_again_after_the_host_slept
recorder_keeps_the_agents_apart recorder_counts_a_new_process_under_an_agent recorder_counts_an_exited_process_once
recorder_stops_counting_a_process_launchd_takes_over recorder_counts_a_tab_that_starts_again_once
recorder_leaves_the_agents_cpu_out_when_osascript_fails recorder_keeps_the_rest_at_zero_or_more readings_hold_only_numbers recorder_runs_no_admin_or_network_command recorder_drops_readings_older_than_90_days
report_says_how_often_each_was_at_its_limit report_takes_each_kind_of_period report_refuses_a_period_it_cannot_read
report_shows_time_with_no_readings_as_missing report_with_no_readings_says_so report_when_recording_is_off_says_so
report_says_what_recording_cost"
