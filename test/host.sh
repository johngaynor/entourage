# Tests for recording the host (cli/lib/host.sh): turning it on and off, the
# recorder's readings, the report, and a card's readings as JSON. The Mac's
# own tools are stand-ins (stub_host), and so is herdr-core (stub_core).
# Sourced by test/run.sh.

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
outside_host() { machine_snapshot | grep -v ' \./\.config/ocnus/host' || true; }

# --- on and off -------------------------------------------------------------

host_on_makes_the_store_and_wakes_the_recorder() {
  host_demo
  local out
  out=$("$E" host on 2>&1) || fail "host on exited non-zero: $out"
  [ -d "$(host_dir)" ] || fail "made no host folder"
  [ "$(host_rows)" = 0 ] || fail "made no table of readings: $(host_rows)"
  [ "$(recorder_runs)" = "run --bg --no-parent --rm --name ocnus-host --cwd $(host_dir) -- $REPO/cli/ocnus host record" ] ||
    fail "did not wake the recorder once: $(hc_calls)"
  case $out in *"Recording is on"*"ocnus host off"*) ;; *) fail "did not say recording is on, and how to turn it off: $out" ;; esac
}

host_off_stops_the_recorder_and_deletes_every_reading() {
  host_demo; recording_on
  "$E" task handoff demo ABC-1 <<< "$BLOCK" >/dev/null || fail "could not record a hand-off to start from"
  host_sql "insert into readings (at, secs, agents) values (1800000000, 10, 1);
    insert into shares (at, card, phase, step, open, cpu, mem_mb) values (1800000000, 'ABC-1', 'build', 'build', 1, 5, 100);" >/dev/null
  host_test_run ABC-1 api 1800000000 12 4 300 0.1
  split_at 1800000010 ABC-1 build build 2 3
  wait_at 1800000008 3
  host_marks ABC-1 build pre 1800000001.000 post 1800000003.000
  local counts='select count(*) from shares; select count(*) from test_runs; select count(*) from splits; select count(*) from model_waits;'
  [ "$(host_sql "$counts" | tr '\n' ' ')" = '2 1 1 1 ' ] ||
    fail "could not store a share, a test run, a split and a wait on the model to start from: $(host_sql "$counts")"
  # The recorder is live until hc kill has stopped it, which takes one wait.
  printf '%s\n' '{"address":"t3","name":"ocnus-host","state":"live"}' > "$TMP/hc-get-ocnus-host.json"
  printf '#!/usr/bin/env bash\necho "$*" >> "%s"\nrm -f "%s"\n' "$TMP/sleep-calls.log" "$TMP/hc-get-ocnus-host.json" > "$TMP/bin/sleep"
  local out
  out=$("$E" host off 2>&1) || fail "host off exited non-zero: $out"
  [ "$(hc_calls | head -n 2 | tr '\n' '|')" = 'kill ocnus-host|get ocnus-host --json|' ] ||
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
  case $out in "Recording is off"*"ocnus host on") ;; *) fail "did not say it is off: $out" ;; esac
  recording_on
  out=$("$E" host 2>&1) || fail "host exited non-zero: $out"
  case $out in "Recording is on"*"readings  none yet"*"recorder  not running"*) ;; *) fail "did not say it is on, with no readings: $out" ;; esac
  host_sql "insert into readings (at, secs, agents) values (1800000000, 10, 1), (1800000010, 10, 1);" >/dev/null
  printf '%s\n' '{"address":"t3","name":"ocnus-host","state":"live"}' > "$TMP/hc-get-ocnus-host.json"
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

# --- ocnus's agents apart from the rest ---------------------------------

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
# ocnus's. launchd, the terminals' server and Slack are not, so they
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
    printf '%s\n' '{"terminals":[{"address":"t1","state":"live","labels":{"ocnus.space":"demo"}},{"address":"t2","state":"live","labels":{"ocnus.space":"demo"}}]}' \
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

# --- each agent's card, phase and step --------------------------------------

# Sample $1 of mac_sample's Mac, at the time $2, with no terminal yet, and ps
# showing launchd alone: host_terminal adds each terminal and its processes.
work_sample() {
  mac_sample "$1" "$2"
  echo '{"terminals":[]}' > "$TMP/host/$1/hc-ls.json"
  host_tool "$1" ps '    1     0  20480'
  [ "$1" != 1 ] || cp "$TMP/host/1/hc-ls.json" "$TMP/hc-ls.json"
}
# A hand-off row for the card $1 of demo, put straight into the store, which
# a hand-off recorded for another card makes first:
#   handoff_row <card> <step> <status> [<next>]
handoff_row() {
  local db=$HOME/.config/ocnus/ocnus.db
  [ -f "$db" ] || "$E" task handoff demo ZZZ-9 <<< "$BLOCK" >/dev/null || fail "could not make the store"
  sqlite3 -init /dev/null "$db" "insert into handoffs (at, space, card, step, status, next)
    values (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'), 'demo', '$1', '$2', '$3', nullif('${4:-}', ''));" ||
    fail "could not put a hand-off for $1"
}
# Each share of the reading at $1, or of every reading, a line each, in
# order of card, phase and step: card|phase|step|open|cpu|mem_mb, with an
# empty value as -.
shares_of() {
  host_sql "select coalesce(card, '-') || '|' || coalesce(phase, '-') || '|' || coalesce(step, '-') || '|' || open
      || '|' || coalesce(cpu, '-') || '|' || coalesce(mem_mb, '-')
    from shares ${1:+where at = $1} order by card, phase, step;"
}
# Whether the shares of each reading add up to its cpu_agents and
# mem_agents_mb, or are empty when it is: 1 for each reading that they do.
shares_add_up() {
  host_sql 'select (select round(sum(cpu), 2) from shares s where s.at = r.at) is round(r.cpu_agents, 2)
      and (select sum(mem_mb) from shares s where s.at = r.at) is r.mem_agents_mb
    from readings r order by at;'
}

# A write-up tab, ABC-1, on its card's plan step, and a build tab, named
# after its task, whose card task start has just started. Each has a tree of
# processes of its own: the shell, the harness and, for the build agent, a
# test run.
recorder_ties_each_agent_to_its_card_phase_and_step() {
  host_demo; recording_on
  handoff_row ABC-1 new done define
  handoff_row ABC-1 define done plan
  handoff_row ABC-2 start done build
  local n
  for n in 1 2; do
    work_sample "$n" $((1800000000 + 10 * (n - 1)))
    host_terminal "$n" t1 ABC-1 ABC-1 '77 1 4096' '500 77 409600'
    host_terminal "$n" t2 ABC-2 abc-2-export '88 1 4096' '800 88 204800' '801 800 102400'
  done
  host_no_agent 3
  agent_times 1 77 1.000 500 10.000 88 1.000 800 20.000 801 5.000
  agent_times 2 77 1.000 500 11.000 88 1.000 800 22.000 801 6.000
  record
  [ "$(host_rows)" = 1 ] || fail "expected 1 reading, got $(host_rows)"
  # 1 second, and 3, of the two cores' 20; 404 MB, and 304.
  [ "$(shares_of | tr '\n' ' ')" = 'ABC-1|write-up|plan|1|5.0|404 ABC-2|build|build|1|15.0|304 ' ] ||
    fail "wrong share for each agent: $(shares_of | tr '\n' ' ')"
  [ "$(host_sql 'select cpu_agents, mem_agents_mb, cores from readings;')" = '20.0|708|2' ] ||
    fail "wrong totals for the agents: $(host_sql 'select cpu_agents, mem_agents_mb, cores from readings;')"
  [ "$(shares_add_up)" = 1 ] || fail "the shares do not add up to the agents' totals: $(agents_row)"
}

# Under the build agent's harness, 800, a test run, 810, and its child, 811,
# exit, and the harness waited for them; a new process, 900, starts. Their
# time counts in ABC-2's share, and in no other: the harness's 4.5 seconds
# hold their 3 counted before, and the new one's 1 second is all its own.
recorder_counts_what_an_agent_ran_as_its_own() {
  host_demo; recording_on
  handoff_row ABC-1 define done plan
  handoff_row ABC-2 start done build
  work_sample 1 1800000000; work_sample 2 1800000010; host_no_agent 3
  host_terminal 1 t1 ABC-1 ABC-1 '77 1 4096' '500 77 409600'
  host_terminal 1 t2 ABC-2 abc-2-export '88 1 4096' '800 88 409600' '810 800 10240' '811 810 10240'
  host_terminal 2 t1 ABC-1 ABC-1 '77 1 4096' '500 77 409600'
  host_terminal 2 t2 ABC-2 abc-2-export '88 1 4096' '800 88 409600' '900 800 102400'
  agent_times 1 77 1.000 500 10.000 88 1.000 800 10.000 810 2.000 811 1.000
  agent_times 2 77 1.000 500 10.500 88 1.000 800 14.500 900 1.000
  record
  # ABC-1's harness used 0.5 seconds, and ABC-2's agent 2.5.
  [ "$(shares_of | tr '\n' ' ')" = 'ABC-1|write-up|plan|1|2.5|404 ABC-2|build|build|1|12.5|504 ' ] ||
    fail "did not count what the build agent ran as its own: $(shares_of | tr '\n' ' ')"
  [ "$(shares_add_up)" = 1 ] || fail "the shares do not add up to the agents' totals: $(agents_row)"
}

# ABC-1's write-up tab is still open after task start, beside its build tab,
# so its card is on the build step: the write-up agent is on no step of its
# phase. ABC-3's pull requests have merged, which is in no phase, and ABC-4
# has no hand-off. A tab that holds its shell alone has a share too, with
# open 0, so that the shares still add up.
recorder_leaves_out_a_step_outside_the_agents_phase() {
  host_demo; recording_on
  handoff_row ABC-1 define done plan
  handoff_row ABC-1 start done build
  handoff_row ABC-3 pr done merged
  local n
  for n in 1 2; do
    work_sample "$n" $((1800000000 + 10 * (n - 1)))
    host_terminal "$n" t1 ABC-1 ABC-1 '77 1 4096' '500 77 409600'
    host_terminal "$n" t2 ABC-1 abc-1-export '88 1 4096' '800 88 409600'
    host_terminal "$n" t3 ABC-3 abc-3-fix '99 1 4096' '900 99 409600'
    host_terminal "$n" t4 ABC-4 abc-4-new '66 1 4096'
  done
  host_no_agent 3
  record
  [ "$(shares_of | cut -d'|' -f1-4 | tr '\n' ' ')" = 'ABC-1|build|build|1 ABC-1|write-up|-|1 ABC-3|build|-|1 ABC-4|build|-|0 ' ] ||
    fail "gave an agent a step outside its phase: $(shares_of | tr '\n' ' ')"
  [ "$(host_sql 'select agents from readings;')" = 3 ] || fail "counted the tab with its shell alone as open: $(host_sql 'select agents from readings;')"
  [ "$(shares_add_up)" = 1 ] || fail "the shares do not add up to the agents' totals: $(agents_row)"
}

# A card label that is not a card ID, as ocnus gives none, ties the
# agent to no card, so to no phase or step; its share is kept, so that the
# shares still add up. A lower-case one is a card's, in its usual form.
recorder_leaves_out_a_label_that_is_not_a_card() {
  host_demo; recording_on
  handoff_row ABC-5 define done plan
  local n
  for n in 1 2; do
    work_sample "$n" $((1800000000 + 10 * (n - 1)))
    host_terminal "$n" t1 'abc 1' 'abc 1' '77 1 4096' '500 77 409600'
    host_terminal "$n" t2 ABC- ABC- '88 1 4096' '800 88 409600'
    host_terminal "$n" t3 '' abc-3-fix '99 1 4096' '900 99 409600'
    host_terminal "$n" t4 abc-5 abc-5 '66 1 4096' '600 66 409600'
  done
  host_no_agent 3
  record
  [ "$(shares_of | cut -d'|' -f1-4 | tr '\n' ' ')" = '-|-|-|1 -|-|-|1 -|-|-|1 ABC-5|write-up|plan|1 ' ] ||
    fail "kept a label that is not a card: $(shares_of | tr '\n' ' ')"
  [ "$(shares_add_up)" = 1 ] || fail "the shares do not add up to the agents' totals: $(agents_row)"
}

# --- working or waiting -----------------------------------------------------

# How many agents each reading counts as working and as waiting, as
# agents|working|waiting, a reading a line.
working_rows() { host_sql "select agents || '|' || coalesce(working, '-') || '|' || coalesce(waiting, '-') from readings order by at;"; }
# Each share's card and whether its agent was working, as ABC-1:1, in order
# of reading and card, on one line, with an empty value as -.
working_shares() {
  host_sql "select coalesce(card, '-') || ':' || coalesce(working, '-') from shares order by at, card;" | tr '\n' ' ' | sed 's/ $//'
}

# Four terminals: t1's agent is taking its turn, t2's has ended its turn,
# t3's waits on the human in its tab, and t4's tab holds its shell alone,
# though hc still says it is working. Three agents are open: one working and
# two waiting. t4's is neither, and its share is not working.
recorder_counts_the_agents_working_and_waiting() {
  host_demo; recording_on
  local n
  for n in 1 2; do
    work_sample "$n" $((1800000000 + 10 * (n - 1)))
    HOST_STATUS=working host_terminal "$n" t1 ABC-1 abc-1-export '77 1 4096' '500 77 409600'
    HOST_STATUS=idle host_terminal "$n" t2 ABC-2 abc-2-fix '88 1 4096' '800 88 409600'
    HOST_STATUS=blocked host_terminal "$n" t3 ABC-3 abc-3-new '99 1 4096' '900 99 409600'
    HOST_STATUS=working host_terminal "$n" t4 ABC-4 abc-4-old '66 1 4096'
  done
  host_no_agent 3
  record
  [ "$(working_rows)" = '3|1|2' ] || fail "wrong agents working and waiting: $(working_rows)"
  [ "$(working_shares)" = 'ABC-1:1 ABC-2:0 ABC-3:0 ABC-4:0' ] || fail "wrong share working: $(working_shares)"
}

# An open agent that reports no status, as one that has not started its
# first turn, waits, and so does one that hit an error, or whose turn is
# done. The count follows each sample's statuses: t2 works in the second.
recorder_counts_an_agent_with_no_status_as_waiting() {
  host_demo; recording_on
  local n
  for n in 1 2 3; do
    work_sample "$n" $((1800000000 + 10 * (n - 1)))
    host_terminal "$n" t1 ABC-1 abc-1-export '77 1 4096' '500 77 409600'
    HOST_STATUS=error host_terminal "$n" t2 ABC-2 abc-2-fix '88 1 4096' '800 88 409600'
    HOST_STATUS=done host_terminal "$n" t3 ABC-3 abc-3-new '99 1 4096' '900 99 409600'
  done
  HOST_STATUS=working host_terminal 3 t4 ABC-4 abc-4-old '66 1 4096' '600 66 409600'
  jq -c '(.terminals[] | select(.address == "t2") | .status) = "working"' "$TMP/host/3/hc-ls.json" > "$TMP/ls" &&
    mv "$TMP/ls" "$TMP/host/3/hc-ls.json"
  host_no_agent 4
  record
  [ "$(working_rows | tr '\n' ' ')" = '3|0|3 4|2|2 ' ] || fail "wrong agents working and waiting: $(working_rows | tr '\n' ' ')"
  [ "$(working_shares)" = 'ABC-1:0 ABC-2:0 ABC-3:0 ABC-1:0 ABC-2:1 ABC-3:0 ABC-4:1' ] ||
    fail "wrong share working: $(working_shares)"
}

# The statuses are on the list of each space's terminals that the recorder
# asks hc for in every sample already, so it asks for nothing more: one ls
# of the space a sample, the last with none open, and one get of each
# terminal, the first time it is listed. Over two readings, with three
# terminals, two of them working.
recorder_asks_hc_no_more_than_before() {
  host_demo; recording_on
  local n want
  for n in 1 2 3; do
    work_sample "$n" $((1800000000 + 10 * (n - 1)))
    HOST_STATUS=working host_terminal "$n" t1 ABC-1 abc-1-export '77 1 4096' '500 77 409600'
    HOST_STATUS=idle host_terminal "$n" t2 ABC-2 abc-2-fix '88 1 4096' '800 88 409600'
    HOST_STATUS=working host_terminal "$n" t3 ABC-3 abc-3-new '99 1 4096' '900 99 409600'
  done
  host_no_agent 4
  : > "$TMP/hc-calls.log"
  record
  [ "$(working_rows | tr '\n' ' ')" = '3|2|1 3|2|1 ' ] || fail "wrong agents working and waiting: $(working_rows | tr '\n' ' ')"
  want=$(printf '%s\n' 'get t1 --json' 'get t2 --json' 'get t3 --json' \
    'ls --json --label ocnus.space=demo' 'ls --json --label ocnus.space=demo' \
    'ls --json --label ocnus.space=demo' 'ls --json --label ocnus.space=demo')
  [ "$(hc_calls | sort)" = "$want" ] || fail "asked hc more than before: $(diff <(printf '%s\n' "$want") <(hc_calls | sort))"
}

# --- each test run's share --------------------------------------------------

# Each test run's share of every reading, as run|at|cpu|mem_mb, in order of
# run and reading, with an empty value as -, on one line.
run_shares_of() {
  host_sql "select run || '|' || at || '|' || coalesce(cpu, '-') || '|' || coalesce(mem_mb, '-')
    from run_shares order by run, at;" | tr '\n' ' ' | sed 's/ $//'
}
# A test run of ABC-2's in api, started at $1, as `tests run` writes its row
# while its job, the process $2, runs.
going_run() {
  host_sql "insert into test_runs (card, repo, started, pid) values ('ABC-2', 'api', $1, $2);" >/dev/null
}

# ABC-2's test run, run 1, is its job, 810, under the build agent's harness,
# 800, and a child, 811. Its share is their CPU and memory, and the agent's
# share holds it too. Run 2's process, 4343, is under no terminal, so it has
# no share, and osascript is never asked about it.
recorder_names_the_test_runs_going() {
  host_demo; recording_on
  handoff_row ABC-2 start done build
  going_run 1799999995 810
  going_run 1799999995 4343
  local n
  for n in 1 2; do
    work_sample "$n" $((1800000000 + 10 * (n - 1)))
    printf '%5s %5s %6s\n' 4343 1 51200 >> "$TMP/host/$n/ps"
    host_terminal "$n" t2 ABC-2 abc-2-export '88 1 4096' '800 88 409600' '810 800 102400' '811 810 204800'
  done
  host_no_agent 3
  agent_times 1 88 1.000 800 20.000 810 2.000 811 1.000
  agent_times 2 88 1.000 800 21.000 810 3.000 811 3.000
  record
  [ "$(host_rows)" = 1 ] || fail "expected 1 reading, got $(host_rows)"
  # 3 seconds of the two cores' 20, and 300 MB.
  [ "$(run_shares_of)" = '1|1800000010|15.0|300' ] || fail "wrong share for the test run: $(run_shares_of)"
  # The harness's second, and the run's 3; 704 MB.
  [ "$(shares_of | tr '\n' ' ')" = 'ABC-2|build|build|1|20.0|704 ' ] ||
    fail "the agent's share does not hold the test run's: $(shares_of | tr '\n' ' ')"
  [ "$(shares_add_up)" = 1 ] || fail "the shares do not add up to the agents' totals: $(agents_row)"
  ! grep -q 4343 "$TMP/osascript-args.log" || fail "osascript was asked about a run under no terminal: $(cat "$TMP/osascript-args.log")"
  [ "$(host_sql 'select count(*) from test_runs where ended is null;')" = 2 ] || fail "ended a run that is going: $(test_runs)"
}

# ABC-2's test run, run 1, 810, is in the first two samples, and has ended
# by the third, as its row says: 7 seconds of CPU in all. 3 of them were
# used before the first sample, and the first reading counted 2. The second
# reading gets the rest, 2 seconds, with the most memory the run held. Run
# 3 started and ended between the second sample and the third, so that
# reading gets all its CPU, 1 second. The agent's share holds both: what its
# harness waited for, less what was counted. Run 2's process, 4343, was
# under no terminal, so it has no share, before its end or after. The third
# reading gives none of them anything, though each ended in the seconds the
# recorder looks back over.
recorder_counts_the_rest_of_a_run_that_ended() {
  host_demo; recording_on
  handoff_row ABC-2 start done build
  going_run 1799999995 810
  going_run 1799999995 4343
  local n
  for n in 1 2 3 4; do
    work_sample "$n" $((1800000000 + 10 * (n - 1)))
    if [ "$n" -le 2 ]; then
      printf '%5s %5s %6s\n' 4343 1 51200 >> "$TMP/host/$n/ps"
      host_terminal "$n" t2 ABC-2 abc-2-export '88 1 4096' '800 88 409600' '810 800 102400' '811 810 204800'
    else
      host_terminal "$n" t2 ABC-2 abc-2-export '88 1 4096' '800 88 409600'
    fi
  done
  host_no_agent 5
  echo "update test_runs set ended = 1800000015, secs = 20, cpu_secs = 7, mem_mb = 400 where id = 1;
    update test_runs set ended = 1800000015, secs = 20, cpu_secs = 30, mem_mb = 50 where id = 2;
    insert into test_runs (card, repo, started, ended, secs, cpu_secs, mem_mb, pid, cut)
      values ('ABC-2', 'web', 1800000012, 1800000014, 2, 1, 80, 900, 0);" > "$TMP/host/3/sql"
  agent_times 1 88 1.000 800 20.000 810 2.000 811 1.000
  agent_times 2 88 1.000 800 20.000 810 3.000 811 2.000
  agent_times 3 88 1.000 800 28.000
  agent_times 4 88 1.000 800 28.000
  record
  [ "$(host_rows)" = 3 ] || fail "expected 3 readings, got $(host_rows)"
  [ "$(run_shares_of)" = '1|1800000010|10.0|300 1|1800000020|10.0|400 3|1800000020|5.0|80' ] ||
    fail "did not give each run the rest of its CPU once, and the run under no terminal none: $(run_shares_of)"
  [ "$(shares_of 1800000020)" = 'ABC-2|build|build|1|15.0|404' ] ||
    fail "the agent's share does not hold the rest: $(shares_of 1800000020)"
  [ "$(host_sql 'select group_concat(cpu_secs || ":" || cut, " ") from (select * from test_runs order by id);')" = '7.0:0 30.0:0 1.0:0' ] ||
    fail "changed a run's row: $(test_runs)"
}

# --- each agent's time on the host and waiting on the model -----------------

# Each split, as at|card|phase|step|host_secs|model_secs, and the rest, the
# reading's seconds less the two, each to the millisecond, a line each, in
# order of reading and card, on one line.
splits_of() {
  host_sql "select x.at || '|' || x.card || '|' || x.phase || '|' || coalesce(x.step, '-') || '|'
      || printf('%.3f|%.3f|%.3f', x.host_secs, x.model_secs, r.secs - x.host_secs - x.model_secs)
    from splits x join readings r on r.at = x.at order by x.at, x.card;" | tr '\n' ' ' | sed 's/ $//'
}
# Samples 1 to $1 of mac_sample's Mac, 10 seconds apart from 1800000000,
# each with ABC-1's write-up agent on its plan step and ABC-2's build agent
# on its build step, and no agent in the sample after: $1 - 1 readings.
split_samples() {
  local n
  handoff_row ABC-1 define done plan
  handoff_row ABC-2 start done build
  for n in $(seq 1 "$1"); do
    work_sample "$n" $((1800000000 + 10 * (n - 1)))
    host_terminal "$n" t1 ABC-1 ABC-1 '77 1 4096' '500 77 409600'
    host_terminal "$n" t2 ABC-2 abc-2-export '88 1 4096' '800 88 409600'
  done
  host_no_agent $(($1 + 1))
}

# ABC-2's build agent's marks cover three readings: its tools run, it waits
# on the model, and it stops for the human, then is given a prompt again.
# Each reading's split gives, to the millisecond, its seconds on the host
# and waiting on the model, and with the rest they add up to the reading's.
# ABC-1's write-up agent has no marks, as one started in another harness,
# so it has no split.
recorder_splits_each_agents_time() {
  host_demo; recording_on
  split_samples 4
  host_marks ABC-2 build start 1799999990.000 prompt 1799999991.500 pre 1800000002.251 post 1800000007.125 \
    pre 1800000009.000 post 1800000012.500 stop 1800000015.000 prompt 1800000021.000 pre 1800000025.000
  record
  [ "$(host_rows)" = 3 ] || fail "expected 3 readings, got $(host_rows)"
  [ "$(splits_of)" = '1800000010|ABC-2|build|build|5.874|4.126|0.000 1800000020|ABC-2|build|build|2.500|2.500|5.000 1800000030|ABC-2|build|build|5.000|4.000|1.000' ] ||
    fail "did not split each reading of the agent's time: $(splits_of)"
  [ "$(host_sql "select count(*) from shares where card = 'ABC-2' and open = 1;")" = 3 ] ||
    fail "the agent was not open in each reading: $(shares_of | tr '\n' ' ')"
}

# Two tools run side by side, from 1 to 4 and from 2 to 6 seconds into the
# reading: on the host 5 seconds, not 7. A mark after a tool's end with no
# tool running, as when a tool's end is marked twice, leaves the count of
# tools at 0, so the next tool, from 7 to 7.5, is on the host.
recorder_counts_tools_run_side_by_side_once() {
  host_demo; recording_on
  split_samples 2
  host_marks ABC-2 build prompt 1799999999.000 pre 1800000001.000 pre 1800000002.000 post 1800000004.000 \
    post 1800000006.000 post 1800000006.500 pre 1800000007.000 post 1800000007.500 stop 1800000008.000
  record
  [ "$(splits_of)" = '1800000010|ABC-2|build|build|5.500|2.500|2.000' ] ||
    fail "did not count the tools run side by side once: $(splits_of)"
}

# A tool that asks for permission at 2 seconds runs once it is given, and
# ends at 6: from the ask to its end is the rest, as the human is asked.
recorder_counts_a_permission_wait_as_the_rest() {
  host_demo; recording_on
  split_samples 2
  host_marks ABC-2 build prompt 1799999999.000 pre 1800000001.000 ask 1800000002.000 post 1800000006.000 \
    pre 1800000007.000 post 1800000008.000
  record
  [ "$(splits_of)" = '1800000010|ABC-2|build|build|2.000|4.000|4.000' ] ||
    fail "did not count the wait for permission as the rest: $(splits_of)"
}

# ABC-2's agent was ended in the middle of a tool, with no end marked, and
# is continued: from its start it is the rest until its prompt, and its
# tools are counted from none. ABC-3's tab holds its shell alone, so it has
# no split, though it has marks.
recorder_starts_a_continued_session_from_the_rest() {
  host_demo; recording_on
  split_samples 2
  handoff_row ABC-3 start done build
  host_terminal 1 t3 ABC-3 abc-3-fix '99 1 4096'
  host_terminal 2 t3 ABC-3 abc-3-fix '99 1 4096'
  host_marks ABC-2 build start 1799999940.000 prompt 1799999941.000 pre 1799999950.000 \
    start 1799999999.000 prompt 1800000003.000 pre 1800000005.000 post 1800000006.000 stop 1800000008.000
  host_marks ABC-3 build prompt 1799999999.000 pre 1800000001.000 post 1800000002.000
  record
  [ "$(splits_of)" = '1800000010|ABC-2|build|build|1.000|4.000|5.000' ] ||
    fail "did not start the continued session from the rest: $(splits_of)"
}

# Each wait on the model, as started|ended|card|phase|step, to the
# millisecond, in order of its start, on one line.
waits_of() {
  host_sql "select printf('%.3f|%.3f|', started, ended) || card || '|' || phase || '|' || coalesce(step, '-')
    from model_waits order by started;" | tr '\n' ' ' | sed 's/ $//'
}

# ABC-2's build agent waits on the model five times over three readings.
# The first wait ends before the first reading's seconds, so no reading
# writes it. The second starts before them and ends in the first reading:
# it keeps its real start. The third starts once the last of two tools side
# by side has ended, and ends in the second reading, so it spans two. The
# fourth ends with the turn, and the fifth has not ended by the last
# reading. Three waits are written, each once, by the reading it ends in,
# with its card, phase and step. ABC-1's write-up agent has no marks, and no
# waits.
recorder_records_each_wait_on_the_model() {
  host_demo; recording_on
  split_samples 4
  host_marks ABC-2 build start 1799999980.000 prompt 1799999981.000 pre 1799999985.000 \
    post 1799999995.250 pre 1800000003.125 pre 1800000004.000 post 1800000005.000 post 1800000006.500 \
    pre 1800000014.750 post 1800000016.000 stop 1800000017.000 prompt 1800000025.000
  record
  [ "$(host_rows)" = 3 ] || fail "expected 3 readings, got $(host_rows)"
  [ "$(waits_of)" = '1799999995.250|1800000003.125|ABC-2|build|build 1800000006.500|1800000014.750|ABC-2|build|build 1800000016.000|1800000017.000|ABC-2|build|build' ] ||
    fail "did not record each wait on the model once, with its real start and end: $(waits_of)"
}

# --- the network, and power and heat ----------------------------------------

# The cores' ticks of mac_sample's sample $1, for an osascript written again.
mac_ticks() { printf '%s %s %s 0\n' $((300 * $1)) $((100 * $1)) $((600 * $1)) $((300 * $1)) $((100 * $1)) $((600 * $1)); }
# The network, power and heat columns of the reading, in order, as typeof()
# gives each when $1 is typeof, and as values otherwise.
net_row() {
  local c cols=
  for c in net_in_kb net_out_kb net_wifi net_resent_pct wifi_rssi wifi_noise on_battery low_power thermal; do
    if [ "${1:-}" = typeof ]; then cols="$cols${cols:+, }typeof($c)"; else cols="$cols${cols:+, }$c"; fi
  done
  host_sql "select $cols from readings;"
}

# Two samples of mac_sample's Mac, on Wi-Fi, whose network counters are
# known. Its interface took in 5 MB and sent 1 MB. Of the processes nettop
# lists, Slack sent 400000 bytes, 20000 of them again; curl's count went
# down, as its connections closed, so its 10000 now are all new; 777 is new,
# and its name has dots in it; and 888 has exited, so counts no more.
recorder_reads_the_network_and_power() {
  host_demo; recording_on
  mac_sample 1 1800000000; mac_sample 2 1800000010; host_no_agent 3
  host_tool 1 netstat "$(netstat_out en0 12 10485760 2097152)"
  host_tool 2 netstat "$(netstat_out en0 12 15728640 3145728)"
  host_tool 1 nettop $',bytes_out,re-tx,\nSlack.123456,1000000,1000,\ncurl.555,50000,0,\nssh.888,7000,7000,'
  host_tool 2 nettop $',bytes_out,re-tx,\nSlack.123456,1400000,21000,\ncurl.555,10000,0,\nHelper.app.777,90000,0,'
  # The reading holds this sample's signal and heat, not the one before's.
  host_tool 2 osascript "$(mac_ticks 2)"; wifi_power 2 en0 -61 -92 1 0
  record
  [ "$(host_rows)" = 1 ] || fail "expected 1 reading, got $(host_rows)"
  # 20000 bytes sent again of 500000 sent.
  [ "$(net_row)" = '5120|1024|1|4.0|-61|-92|0|0|1' ] || fail "wrong network, power or heat: $(net_row)"
  grep -qx 'netstat -ibn -I en0' "$TMP/host-calls.log" || fail "netstat was not asked for en0: $(cat "$TMP/host-calls.log")"
  grep -qx 'nettop -m tcp -P -L 1 -n -x -J bytes_out,re-tx' "$TMP/host-calls.log" ||
    fail "nettop was not asked for each process's TCP bytes out and sent again: $(cat "$TMP/host-calls.log")"
  grep -qx 'pmset -g batt' "$TMP/host-calls.log" || fail "pmset was not asked for the power source: $(cat "$TMP/host-calls.log")"
}

# A wired host's interface in use, en5, is not the Wi-Fi one, en0, though
# Wi-Fi is joined too, so the reading holds no signal. Its link's line has no
# address, so netstat's counts are read from the end of the line.
recorder_reads_a_wired_host() {
  host_demo; recording_on
  local n
  for n in 1 2; do
    mac_sample "$n" $((1800000000 + 10 * (n - 1)))
    host_tool "$n" scutil "$(nwi_out en5)"
    host_tool "$n" netstat "$(netstat_out en5 18 $((2097152 * n)) $((1048576 * n)) nomac)"
  done
  host_no_agent 3
  record
  [ "$(host_sql 'select net_in_kb, net_out_kb, net_wifi, typeof(wifi_rssi), typeof(wifi_noise), net_resent_pct from readings;')" = \
    '2048|1024|0|null|null|1.0' ] || fail "wrong reading for a wired host: $(net_row)"
  grep -qx 'netstat -ibn -I en5' "$TMP/host-calls.log" || fail "netstat was not asked for en5: $(cat "$TMP/host-calls.log")"
}

# With no interface in use, every network column is empty, and netstat and
# nettop are not run. Power and heat are still read.
recorder_reads_an_offline_host() {
  host_demo; recording_on
  mac_sample 1 1800000000; mac_sample 2 1800000010; host_no_agent 3
  host_tool 1 scutil "$(nwi_out)"; host_tool 2 scutil "$(nwi_out)"
  record
  [ "$(host_rows)" = 1 ] || fail "expected 1 reading, got $(host_rows)"
  [ "$(net_row typeof)" = 'null|null|null|null|null|null|integer|integer|integer' ] ||
    fail "wrong reading for an offline host: $(net_row typeof)"
  ! grep -Eq '^(netstat|nettop) ' "$TMP/host-calls.log" || fail "asked for the network's counts: $(cat "$TMP/host-calls.log")"
}

recorder_reads_the_host_on_battery_in_low_power_mode_and_hot() {
  host_demo; recording_on
  mac_sample 1 1800000000; mac_sample 2 1800000010; host_no_agent 3
  host_tool 2 pmset "$(pmset_out Battery)"
  host_tool 2 osascript "$(mac_ticks 2)"; wifi_power 2 en0 -60 -90 3 1
  record
  [ "$(host_sql 'select on_battery, low_power, thermal from readings;')" = '1|1|3' ] ||
    fail "did not read the host on battery, in Low Power Mode and hot: $(net_row)"
}

# A store made before readings held the network, power and heat, before
# test runs, and before the agents working were counted, gains their columns
# and table when the recorder starts, and keeps its readings and shares.
recorder_adds_the_new_columns_to_an_older_store() {
  host_demo; recording_on
  host_sql 'drop table readings;
    drop table test_runs;
    drop table shares;
    create table readings (at integer not null, secs integer not null, agents integer not null,
      cpu_busy real, cpu_system real, cpu_p real, cpu_e real, cpu_self real, cpu_agents real, cpu_rest real,
      mem_pressure integer, mem_used_mb integer, mem_agents_mb integer, mem_rest_mb integer,
      swap_used_mb integer, swap_ins integer, swap_outs integer, compressed_mb integer,
      disk_read_kb integer, disk_write_kb integer, disk_free_pct real);
    create table shares (at integer not null, card text, phase text, step text,
      open integer not null, cpu real, mem_mb integer);
    insert into readings (at, secs, agents, cpu_busy) values (1799999990, 10, 1, 95);' >/dev/null
  share_in 1799999990 ABC-1 build build 20 100
  mac_sample 1 1800000000; mac_sample 2 1800000010; host_no_agent 3
  # The report reads it as it is, before the recorder has added them, and
  # changes nothing in it.
  local out schema
  schema=$(sqlite3 -init /dev/null "$(host_db)" .schema 2>&1)
  out=$("$E" host report 1h 2>&1) || fail "host report exited non-zero on an older store: $out"
  has_line "$out" '  recorded   10s of 1h 00m'
  has_line "$out" "$(uncounted_line 10s)"
  has_line "$out" "$NOT_COUNTED"
  has_line "$out" "$(stretch_line 'ABC-1 build step' 20.0 100 'not read')"
  has_line "$out" 'No step, phase or test run was recorded in this period.'
  [ "$(sqlite3 -init /dev/null "$(host_db)" .schema 2>&1)" = "$schema" ] ||
    fail "the report changed the store: $(diff <(printf '%s\n' "$schema") <(sqlite3 -init /dev/null "$(host_db)" .schema 2>&1))"
  record
  [ "$(host_sql "select count(*) from sqlite_master where name = 'test_runs';")" = 1 ] || fail "did not make the table of test runs"
  [ "$(host_sql "select group_concat(at || ':' || coalesce(net_wifi, '-') || ':' || coalesce(thermal, '-') || ':' || coalesce(cores, '-'), ' ')
      from (select * from readings order by at);")" = '1799999990:-:-:- 1800000010:1:0:2' ] ||
    fail "did not add the columns and keep the reading: $(host_sql 'select * from readings;')"
  # mac_sample's agent, t1, reports no status, so it is waiting.
  [ "$(working_rows | tr '\n' ' ')" = '1|-|- 1|0|1 ' ] || fail "did not count the agents working: $(working_rows | tr '\n' ' ')"
  # Its terminal has no card label, so its share names no work.
  [ "$(shares_of | tr '\n' ' ')" = '-|-|-|1|-|404 ABC-1|build|build|1|20.0|100 ' ] || fail "did not add the shares: $(shares_of)"
  [ "$(working_shares)" = 'ABC-1:- -:0' ] || fail "did not mark the share working or not: $(working_shares)"
}

# --- what a reading never holds ---------------------------------------------

# Every value is a number but the card, phase and step of a share, a split
# and a wait on the model, and a test run's card and repo, which hold only
# the values ocnus gives them.
history_names_work_only_by_card_phase_step_and_repo() {
  host_demo; recording_on
  mac_sample 1 1800000000; mac_sample 2 1800000010; host_no_agent 3
  # Tools that print names, a command line and a secret beside the numbers,
  # as ps does when asked for them, after each process's pid, ppid and RSS.
  host_tool 2 ps $'    1     0  20480 /sbin/launchd\n   77     1   4096 -zsh\n  500    77 409600 claude --token=SECRET-TOKEN\n123456     1 921600 /Applications/Slack.app/Contents/MacOS/Slack'
  # The agent's terminal, t1, has a card label that holds a quote and a
  # space, and a second agent, t2, is on its card's build step, in a tab named
  # after its task.
  printf '%s\n' '{"address":"t1","pid":77,"state":"live","labels":{"ocnus.space":"demo","ocnus.card":"EVIL'"'"' ONE","ocnus.tab":"EVIL'"'"' ONE"}}' \
    > "$TMP/hc-get-t1.json"
  handoff_row ABC-2 start done build
  host_terminal 1 t2 ABC-2 abc-2-export '88 1 4096' '800 88 102400'
  host_terminal 2 t2 ABC-2 abc-2-export '88 1 4096' '800 88 102400'
  agent_times 1 77 1.000 500 10.000 88 1.000 800 2.000
  agent_times 2 77 1.000 500 11.000 88 1.000 800 3.000
  host_tool 2 ioreg "$(ioreg_out 2097152 4194304)
    \"Product Name\" = \"Slack Disk\""
  host_tool 2 df "Filesystem   1024-blocks      Used Available Capacity iused      ifree %iused  Mounted on
/dev/disk3s1 1000000 1 400000 50% 6917751 4724709840    0%   /Volumes/Slack --token=SECRET-TOKEN"
  # The network's name, addresses and the hosts and sites reached, beside the
  # interface in use, each process's bytes and the Wi-Fi signal.
  host_tool 2 scutil "$(nwi_out en0)
   network    : CoffeeShopWiFi
   server     : api.example.com 2603:900a:14f0:b6"
  host_tool 2 nettop $',bytes_out,re-tx,\ncurl.555,200000,2000,\nSlack.123456,500000,0,\ntcp4 192.168.77.20:52000<->api.example.com:443,40000,0,'
  printf '%s\n' @wifi 'CoffeeShopWiFi 192.168.77.1 router.home' >> "$TMP/host/2/osascript"
  # The marks of ABC-2's agent's time, as its hooks write them, each hook
  # given a prompt, a reply and what a tool was called with, as Claude Code
  # gives them.
  local mark marks=$HOME/.config/ocnus/host/marks/demo/ABC-2.build
  mkdir -p "${marks%/*}"
  for mark in start prompt pre post stop; do
    printf '%s\n' '{"prompt":"read SECRET-TOKEN","last_assistant_message":"done with suite","tool_input":{"command":"claude --token=SECRET-TOKEN"},"tool_response":"export hunter2"}' |
      "$REPO/cli/host-mark" "$mark" "$marks" || fail "host-mark $mark exited non-zero"
  done
  # The hooks mark the time now, before the reading, so a wait on the model
  # in the reading is marked as they would mark it then.
  host_marks ABC-2 build prompt 1800000002.000 pre 1800000005.000
  record
  [ "$(host_rows)" = 1 ] || fail "expected 1 reading, got $(host_rows)"
  [ "$(host_sql "select card || '|' || phase || '|' || step from splits;")" = 'ABC-2|build|build' ] ||
    fail "did not split the agent's time: $(host_sql 'select * from splits;')"
  [ "$(host_sql "select card || '|' || phase || '|' || step || '|' || (ended - started) from model_waits;")" = 'ABC-2|build|build|3.0' ] ||
    fail "did not record the wait on the model: $(host_sql 'select * from model_waits;')"
  [ -z "$(grep -Evx '(start|prompt|pre|post|ask|stop) [0-9]+\.[0-9]{3}' "$marks")" ] && [ "$(grep -c '' "$marks")" = 7 ] ||
    fail "the marks hold more than a mark and its time: $(cat "$marks")"
  # A test run of ABC-2's, whose command line holds a secret, in the task's
  # worktree of api, on its branch.
  run_repo
  stub_time 1.00 0.50 0.10 1048576
  (cd "$WT" && "$E" tests run "$TMP/suite" 0 --token=hunter2 </dev/null >/dev/null) || fail "tests run exited non-zero"
  [ "$(host_sql 'select card, repo from test_runs;')" = 'ABC-2|api' ] || fail "did not record the test run: $(test_runs)"
  local table types word card phase step
  for table in readings shares test_runs run_shares splits model_waits; do
    types=$(host_sql "select group_concat(type, ' ') from pragma_table_info('$table') where name not in ('card', 'phase', 'step', 'repo');")
    [ -n "$types" ] && [ -z "$(printf '%s\n' $types | grep -Evx 'INTEGER|REAL')" ] ||
      fail "a column of $table is not a number: $types"
  done
  for table in shares splits model_waits; do
    [ "$(host_sql "select group_concat(name || ':' || type, ' ') from pragma_table_info('$table') where type not in ('INTEGER', 'REAL');")" = \
      'card:TEXT phase:TEXT step:TEXT' ] || fail "a column of $table but card, phase and step is not a number: $(host_sql "select * from pragma_table_info('$table');")"
  done
  [ "$(host_sql "select group_concat(name || ':' || type, ' ') from pragma_table_info('test_runs') where type not in ('INTEGER', 'REAL');")" = \
    'card:TEXT repo:TEXT' ] || fail "a column of test_runs but card and repo is not a number: $(host_sql "select * from pragma_table_info('test_runs');")"
  while IFS='|' read -r card phase step; do
    [ -z "$card" ] || [[ $card =~ ^[A-Z][A-Z0-9]*-[0-9]+$ ]] || fail "a share's card is not a card ID: $card"
    case $phase in '' | write-up | build) ;; *) fail "a share's phase is not a phase: $phase" ;; esac
    case $step in '' | define | plan | breakdown | build | review | pr) ;; *) fail "a share's step is not a step of a phase: $step" ;; esac
  done <<< "$(host_sql 'select card, phase, step from shares union all select card, phase, step from splits
    union all select card, phase, step from model_waits;')"
  # t1's label names no card, so its share names no work.
  [ "$(shares_of | tr '\n' ' ')" = '-|-|-|1|5.0|404 ABC-2|build|build|1|5.0|104 ' ] ||
    fail "wrong share for each agent: $(shares_of | tr '\n' ' ')"
  sqlite3 -init /dev/null "$(host_db)" .dump > "$TMP/dump" 2>&1
  # Slack's pid, 123456, is outside the agents' terminals, so it is neither
  # written down nor asked about, though nettop lists it with its bytes. The
  # tab's name and the space's are never kept, nor anything of the test
  # run's command line, its folder or its branch.
  for word in Slack SECRET-TOKEN claude zsh launchd Volumes 123456 CoffeeShopWiFi 192.168.77 2603:900a example.com router.home \
      EVIL export demo hunter2 suite abc-2-x tasks; do
    ! grep -q -- "$word" "$TMP/dump" || fail "a reading holds '$word': $(grep -- "$word" "$TMP/dump")"
    ! grep -rq -- "$word" "$(host_dir)" || fail "the host folder holds '$word': $(grep -rl -- "$word" "$(host_dir)")"
  done
  ! grep -q 123456 "$TMP/osascript-args.log" || fail "osascript was asked about Slack: $(cat "$TMP/osascript-args.log")"
  [ "$(host_sql 'select cpu_agents, mem_agents_mb from readings;')" = '10.0|508' ] ||
    fail "the agents' share is not in the reading: $(host_sql 'select cpu_agents, mem_agents_mb from readings;')"
  # curl sent 100000 bytes, 1000 of them again, and Slack's 500000 are new.
  [ "$(host_sql 'select net_wifi, wifi_rssi, net_resent_pct from readings;')" = '1|-60|0.17' ] ||
    fail "the network is not in the reading: $(net_row)"
}

# Claude Code gives a hook what the tool was called with on its stdin, and
# host-mark never reads it: it appends the mark and the time, to the
# millisecond, and nothing else. It prints nothing, since what some hooks
# print goes into the agent's context, and exits 0 whatever happens, since a
# hook that exits 2 stops the tool. A mark it does not know is not written,
# and once the folder has gone, as after `host off`, it writes nothing.
host_mark_reads_nothing_of_the_tool_call() {
  local dir=$HOME/.config/ocnus/host/marks/demo f out code=0 before after
  f=$dir/ABC-1.build
  mkdir -p "$dir"
  before=$(/bin/date +%s)
  out=$(printf '%s\n' '{"session_id":"s1","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"echo hunter2"}}' |
    "$REPO/cli/host-mark" pre "$f" 2>&1) || code=$?
  after=$(/bin/date +%s)
  [ "$code" = 0 ] || fail "exited $code"
  [ -z "$out" ] || fail "printed something: $out"
  grep -Eqx 'pre [0-9]+\.[0-9]{3}' "$f" && [ "$(grep -c '' "$f")" = 1 ] ||
    fail "did not write one mark with its time to the millisecond: $(cat "$f" 2>&1)"
  awk -v a="$before" -v b="$after" '{ exit !($2 >= a && $2 < b + 1) }' "$f" || fail "the time is not now: $(cat "$f") not in $before..$after"
  ! grep -q hunter2 "$f" || fail "wrote what the tool was called with: $(cat "$f")"
  for out in "post $f" "ask $f" "lunch $f" "pre" ""; do
    # shellcheck disable=SC2086
    out=$("$REPO/cli/host-mark" $out </dev/null 2>&1) || fail "exited non-zero with: $out"
    [ -z "$out" ] || fail "printed something: $out"
  done
  [ "$(cut -d' ' -f1 "$f" | tr '\n' ' ')" = 'pre post ask ' ] || fail "wrong marks: $(cat "$f")"
  rm -rf "$HOME/.config/ocnus/host"
  out=$("$REPO/cli/host-mark" stop "$f" </dev/null 2>&1) || fail "exited non-zero once the folder had gone: $out"
  [ -z "$out" ] || fail "printed something once the folder had gone: $out"
  [ ! -e "$HOME/.config/ocnus/host" ] || fail "wrote once the folder had gone: $(find "$HOME/.config/ocnus/host")"
}

# CoreWLAN can say which network the Wi-Fi has joined, but the recorder
# never asks it.
recorder_never_asks_for_the_network_name() {
  local jxa
  jxa=$(sed -n "/^HOST_JXA='/,/^}'/p" "$REPO/cli/lib/host.sh")
  case $jxa in *CWWiFiClient*) ;; *) fail "found no JXA that reads the Wi-Fi in cli/lib/host.sh: $jxa" ;; esac
  ! printf '%s\n' "$jxa" | grep -qi ssid || fail "the JXA asks for the network's name: $(printf '%s\n' "$jxa" | grep -i ssid)"
}

# With an agent tied to its card's step, which the recorder reads from the
# hand-off store, a test run going under it, and the marks of its time: the
# store is read, and never written to.
recorder_runs_no_admin_or_network_command() {
  host_demo; recording_on
  handoff_row ABC-2 start done build
  going_run 1799999995 810
  host_marks ABC-2 build prompt 1799999999.000 pre 1800000004.000 post 1800000016.000
  local n before tool
  for n in 1 2 3; do
    mac_sample "$n" $((1800000000 + 10 * (n - 1)))
    host_terminal "$n" t2 ABC-2 abc-2-export '88 1 4096' '800 88 102400' '810 800 10240'
  done
  host_no_agent 4
  before=$(outside_host)
  record
  [ "$(host_rows)" = 2 ] || fail "expected 2 readings, got $(host_rows)"
  [ "$(host_sql "select count(*) from shares where card = 'ABC-2' and step = 'build';")" = 2 ] ||
    fail "did not tie the agent to its step: $(shares_of | tr '\n' ' ')"
  [ "$(splits_of)" = '1800000010|ABC-2|build|build|6.000|4.000|0.000 1800000020|ABC-2|build|build|6.000|4.000|0.000' ] ||
    fail "did not split the agent's time: $(splits_of)"
  [ "$(host_sql 'select count(*) from run_shares where run = 1;')" = 2 ] || fail "did not give the test run a share: $(run_shares_of)"
  for tool in sudo powermetrics wdutil curl ssh nc; do
    [ ! -e "$TMP/$tool-calls.log" ] || fail "ran $tool: $(cat "$TMP/$tool-calls.log")"
  done
  [ "$(outside_host)" = "$before" ] ||
    fail "wrote outside the host folder: $(diff <(printf '%s\n' "$before") <(outside_host))"
}

recorder_drops_readings_older_than_90_days() {
  host_demo; recording_on
  local now=1800000000
  host_sql "insert into readings (at, secs, agents) values ($((now - 91 * 86400)), 10, 1), ($((now - 89 * 86400)), 10, 1);
    insert into shares (at, card, phase, step, open, cpu, mem_mb) values
      ($((now - 91 * 86400)), 'ABC-1', 'build', 'build', 1, 5, 100), ($((now - 89 * 86400)), 'ABC-1', 'build', 'review', 1, 5, 100);" >/dev/null
  host_test_run ABC-1 api $((now - 91 * 86400)) 12 4 300
  host_test_run ABC-1 web $((now - 89 * 86400)) 12 4 300
  host_sql "insert into run_shares (at, run, cpu, mem_mb) values ($((now - 91 * 86400)), 1, 5, 100), ($((now - 89 * 86400)), 2, 5, 100);
    insert into splits (at, card, phase, step, host_secs, model_secs) values
      ($((now - 91 * 86400)), 'ABC-1', 'build', 'build', 2, 3), ($((now - 89 * 86400)), 'ABC-1', 'build', 'review', 2, 3);" >/dev/null
  # A wait on the model that started over 90 days ago and ended under, is
  # kept, and one that ended over 90 days ago is not.
  wait_at $((now - 91 * 86400)) 4 ABC-1 build build
  wait_at $((now - 90 * 86400 + 2)) 5 ABC-1 build review
  # A marks file untouched for 100 days, and one touched 80 days ago. Their
  # age is by the clock, as the files' times are.
  host_marks ABC-1 build pre 1.000
  host_marks ABC-2 build pre 1.000
  perl -e 'utime $ARGV[0], $ARGV[0], $ARGV[1] or die; utime $ARGV[2], $ARGV[2], $ARGV[3] or die' \
    $(($(/bin/date +%s) - 100 * 86400)) "$(host_dir)/marks/demo/ABC-1.build" \
    $(($(/bin/date +%s) - 80 * 86400)) "$(host_dir)/marks/demo/ABC-2.build" || fail "could not age the marks files"
  host_tool 1 date "$now"; host_no_agent 1
  record
  [ "$(host_sql 'select at || step from splits;')" = "$((now - 89 * 86400))review" ] ||
    fail "kept the wrong splits: $(host_sql 'select * from splits;')"
  [ "$(host_sql 'select cast(ended as integer) || step from model_waits;')" = "$((now - 90 * 86400 + 2))review" ] ||
    fail "kept the wrong waits on the model: $(host_sql 'select * from model_waits;')"
  [ "$(cd "$(host_dir)/marks" && find . -type f | sort | tr '\n' ' ')" = './demo/ABC-2.build ' ] ||
    fail "kept the wrong marks files: $(cd "$(host_dir)/marks" && find . -type f)"
  [ "$(host_sql 'select at from readings;')" = "$((now - 89 * 86400))" ] ||
    fail "kept the wrong readings: $(host_sql 'select at from readings;')"
  [ "$(host_sql 'select at || step from shares;')" = "$((now - 89 * 86400))review" ] ||
    fail "kept the wrong shares: $(host_sql 'select * from shares;')"
  [ "$(host_sql 'select repo from test_runs;')" = web ] || fail "kept the wrong test runs: $(test_runs)"
  [ "$(run_shares_of)" = "2|$((now - 89 * 86400))|5.0|100" ] || fail "kept the wrong test runs' shares: $(run_shares_of)"
}

# --- test runs --------------------------------------------------------------

# Recording on, and the space demo with one repo, api, a git repo at
# $API, and the task's worktree of it at $WT, as `task start` makes it for
# the card ABC-2. The commands run here are named the card and space, as
# `task build` names them to its agent. The Mac's tools are the real ones
# but uname, so that `host on` runs, and time, which stub_time gives.
# $TMP/suite is a test command: it prints its second argument and the first
# line of its stdin, and exits with its first.
run_demo() {
  host_demo; recording_on
  run_repo
}
# What run_demo adds to host_demo with recording on.
run_repo() {
  rm -f "$TMP/bin/ps" "$TMP/bin/sleep" "$TMP/bin/date"
  API=$HOME/Dev/api
  git init -q -b main "$API"
  git -C "$API" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  "$E" space add demo "$API" >/dev/null || fail "could not add api to demo"
  WT=$P/demo/tasks/abc-2-x/api
  mkdir -p "${WT%/*}"
  git -C "$API" worktree add -q -b feat/abc-2-x "$WT" main
  export OCNUS_SPACE=demo OCNUS_CARD=ABC-2
  cat > "$TMP/suite" <<'EOF'
#!/usr/bin/env bash
line=
read -r line || true
printf '%s %s\n' "${2:-}" "$line"
exit "${1:-0}"
EOF
  chmod +x "$TMP/suite"
}
# The rows of test_runs, a line each in order of id.
test_runs() { host_sql 'select * from test_runs order by id;'; }

tests_run_records_a_test_run() {
  run_demo
  stub_time 12.34 3.00 1.00 209715200
  local out code=0 before after row
  before=$(date +%s)
  out=$(cd "$WT" && printf 'from stdin\n' | "$E" tests run "$TMP/suite" 3 'a line') || code=$?
  after=$(date +%s)
  [ "$code" = 3 ] || fail "exited $code, not 3 as the command did"
  [ "$out" = 'a line from stdin' ] || fail "did not print what the command printed, with its stdin: $out"
  case $(time_calls) in
    "-l -o $(host_dir)/run."*" $TMP/suite 3 a line") ;;
    *) fail "did not run the command under time -l, with its file in the host folder: $(time_calls)" ;;
  esac
  row=$(host_sql "select card, repo, started between $before and $after, ended between started and $after, secs, cpu_secs,
    mem_mb, typeof(watch_secs), watch_secs >= 0, pid > 0, cut from test_runs;")
  [ "$row" = 'ABC-2|api|1|1|12.34|4.0|200|real|1|1|0' ] || fail "wrong row: $(test_runs)"
  # time's file is gone with the run.
  [ -z "$(ls "$(host_dir)" | grep -v '^readings\.db')" ] || fail "left a file in the host folder: $(ls -A "$(host_dir)")"
  # From any folder in the worktree, and from the repo's own checkout, the
  # repo is api: the folder of its git common dir.
  mkdir -p "$WT/sub"
  (cd "$WT/sub" && "$E" tests run "$TMP/suite" 0 </dev/null >/dev/null) || fail "a run in a folder of the worktree exited non-zero"
  (cd "$API" && "$E" tests run "$TMP/suite" 0 </dev/null >/dev/null) || fail "a run in the repo's checkout exited non-zero"
  [ "$(host_sql 'select group_concat(card || " " || repo, ",") from test_runs;')" = 'ABC-2 api,ABC-2 api,ABC-2 api' ] ||
    fail "did not record each run as api's: $(test_runs)"
}

# Each run keeps a fingerprint of its command: the first 15 hex digits of
# the SHA-256 of its arguments, each ended by a NUL, as a number, so its text
# cannot be read back from it. The same command gets the same one, from the
# task's worktree and from the repo's own checkout. One argument changed, or
# the same words split into other arguments, gets another.
tests_run_keeps_a_fingerprint_of_its_command() {
  run_demo
  stub_time 1.00 0.50 0.10 1048576
  local want
  (cd "$WT" && "$E" tests run "$TMP/suite" 0 a b </dev/null >/dev/null) || fail "the first run exited non-zero"
  (cd "$WT" && "$E" tests run "$TMP/suite" 0 a b </dev/null >/dev/null) || fail "the second run exited non-zero"
  (cd "$API" && "$E" tests run "$TMP/suite" 0 a b </dev/null >/dev/null) || fail "the run in the repo's checkout exited non-zero"
  (cd "$WT" && "$E" tests run "$TMP/suite" 0 a c </dev/null >/dev/null) || fail "the run with another argument exited non-zero"
  (cd "$WT" && "$E" tests run "$TMP/suite" 0 'a b' </dev/null >/dev/null) || fail "the run with the words split otherwise exited non-zero"
  want=$((16#$(printf '%s\0' "$TMP/suite" 0 a b | /usr/bin/shasum -a 256 | cut -c1-15)))
  [ "$(host_sql 'select group_concat(typeof(cmd), " ") from (select cmd from test_runs order by id);')" = \
    'integer integer integer integer integer' ] || fail "a run's fingerprint is not a number: $(test_runs)"
  [ "$(host_sql 'select cmd from test_runs where id = 1;')" = "$want" ] ||
    fail "the fingerprint is not the start of the SHA-256 of the arguments, $want: $(test_runs)"
  [ "$(host_sql 'select count(distinct cmd) from test_runs where id <= 3;')" = 1 ] ||
    fail "the same command got another fingerprint: $(test_runs)"
  [ "$(host_sql 'select count(distinct cmd) from test_runs;')" = 3 ] ||
    fail "another command got the same fingerprint: $(test_runs)"
}

# A run that starts and ends between two readings, with no recorder going,
# is there too, with the peak time saw as its memory.
tests_run_records_a_run_between_two_readings() {
  run_demo
  stub_time 0.40 0.10 0.05 209715200
  (cd "$WT" && "$E" tests run "$TMP/suite" 0 </dev/null >/dev/null) || fail "tests run exited non-zero"
  [ "$(host_rows)" = 0 ] || fail "took a reading: $(host_rows)"
  [ "$(host_sql 'select secs, cpu_secs, mem_mb from test_runs;')" = '0.4|0.15|200' ] || fail "wrong row: $(test_runs)"
  [ -z "$(recorder_runs)" ] || fail "started the recorder: $(hc_calls)"
}

# time's peak is the largest process's. The run's processes held more than
# that at once: the job, 100 MB, and two workers under it, 300 MB each, as
# ps prints them while it runs. The most it saw is kept.
tests_run_keeps_the_most_memory_it_saw() {
  run_demo
  stub_time 1.00 0.50 0.10 209715200
  touch "$TMP/time-waits"
  { printf '#!/usr/bin/env bash\nT=%q\n' "$TMP"; cat <<'STUB'; } > "$TMP/bin/ps"
echo "$*" >> "$T/ps-calls.log"
job=$(cat "$T/time-pid" 2>/dev/null) || job=
[ -n "$job" ] || exit 0
printf '%5s %5s %6s\n' 1 0 20480 "$job" 1 102400 90001 "$job" 307200 90002 90001 307200
touch "$T/ps-saw-job"
STUB
  chmod +x "$TMP/bin/ps"
  (cd "$WT" && "$E" tests run "$TMP/suite" 0 </dev/null >/dev/null) || fail "tests run exited non-zero"
  [ -e "$TMP/ps-saw-job" ] || fail "never asked ps about the run's processes: $(cat "$TMP/ps-calls.log" 2>/dev/null)"
  grep -qx -- '-A -o pid=,ppid=,rss=' "$TMP/ps-calls.log" || fail "did not ask ps for each process's RSS: $(cat "$TMP/ps-calls.log")"
  [ "$(host_sql 'select mem_mb from test_runs;')" = 700 ] || fail "did not keep the most memory it saw: $(test_runs)"
}

# A TERM to `tests run` goes on to the command, and the row is finished.
tests_run_finishes_its_row_when_stopped() {
  run_demo
  stub_time 2.00 0.50 0.10 1048576
  cat > "$TMP/suite" <<EOF
#!/usr/bin/env bash
trap 'echo TERM > "$TMP/suite-got"; exit 143' TERM
: > "$TMP/suite-started"
while :; do sleep 0.1; done
EOF
  local pid code=0 n=0
  (cd "$WT" && exec "$E" tests run "$TMP/suite" </dev/null >/dev/null 2>&1) &
  pid=$!
  until [ -e "$TMP/suite-started" ] || [ "$n" -ge 200 ]; do sleep 0.05; n=$((n + 1)); done
  [ -e "$TMP/suite-started" ] || fail "the command did not start"
  kill -TERM "$pid"
  wait "$pid" || code=$?
  [ "$code" = 143 ] || fail "exited $code, not 143 as the command did"
  [ "$(cat "$TMP/suite-got" 2>/dev/null)" = TERM ] || fail "the TERM did not reach the command"
  [ "$(host_sql 'select ended >= started, secs, cpu_secs, cut from test_runs;')" = '1|2.0|0.6|0' ] ||
    fail "did not finish the row: $(test_runs)"
}

tests_run_runs_the_command_alone_while_recording_is_off() {
  run_demo
  "$E" host off >/dev/null 2>&1 || fail "host off exited non-zero"
  stub_time 1.00 0.50 0.10 1048576
  local out code=0
  out=$(cd "$WT" && printf 'in\n' | "$E" tests run "$TMP/suite" 4 off) || code=$?
  [ "$code" = 4 ] || fail "exited $code, not 4 as the command did"
  [ "$out" = 'off in' ] || fail "did not print what the command printed: $out"
  [ ! -e "$(host_dir)" ] || fail "made the host folder: $(ls -A "$(host_dir)")"
  [ -z "$(time_calls)" ] || fail "ran the command under time: $(time_calls)"
}

# Run $TMP/suite through `tests run`, with stdin, as run_demo leaves things
# but for $1, which says what is missing, and exit as it did.
run_outside() {
  cd "$WT" || return 99
  case $1 in
    'no card') unset OCNUS_CARD ;;
    'no space') unset OCNUS_SPACE ;;
    'not a card') export OCNUS_CARD='ABC 2' ;;
    'no such space') export OCNUS_SPACE=nope ;;
    'outside a repo') cd "$TMP/elsewhere" || return 99 ;;
    "another space's repo") cd "$TMP/other" || return 99 ;;
    'the env file')
      unset OCNUS_SPACE OCNUS_CARD
      printf 'OCNUS_SPACE=demo\nOCNUS_CARD=ABC-2\n' > "$(env_file)" ;;
  esac
  printf 'in\n' | "$E" tests run "$TMP/suite" 5 out
}

# With no card, a card or space ocnus would not give, or a folder that is
# not in one of the space's repos, the command runs as it is, and nothing is
# recorded. The env file cannot name the card and space either.
tests_run_records_nothing_outside_a_task() {
  run_demo
  stub_time 1.00 0.50 0.10 1048576
  mkdir -p "$TMP/elsewhere"
  git init -q -b main "$TMP/other"
  local out code how
  for how in 'no card' 'no space' 'not a card' 'no such space' 'outside a repo' "another space's repo" 'the env file'; do
    code=0
    out=$(run_outside "$how") || code=$?
    rm -f "$(env_file)"
    [ "$code" = 5 ] || fail "$how: exited $code, not 5 as the command did"
    [ "$out" = 'out in' ] || fail "$how: did not print what the command printed: $out"
  done
  [ "$(host_sql 'select count(*) from test_runs;')" = 0 ] || fail "recorded a run: $(test_runs)"
  [ -z "$(time_calls)" ] || fail "ran the command under time: $(time_calls)"
}

# A run with no end whose process has gone, as after kill -9, is ended by
# the recorder at its next reading, as cut short, with the CPU the recorder
# counted of it as its CPU. api's, 610, under the agent's harness, used 2
# seconds before the first sample, and the first reading counted 1 more,
# and it has gone by the third sample. db's, 4242, was never seen, so the
# recorder counted none of it, and it has no CPU. web's, 620, whose process
# is still there, is left going.
recorder_ends_a_run_whose_process_went() {
  host_demo; recording_on
  local ps=$'    1     0  20480\n   77     1   4096\n  500    77 409600\n  610   500 10240\n  620   500 10240'
  mac_sample 1 1800000000; mac_sample 2 1800000010; mac_sample 3 1800000020; host_no_agent 4
  host_tool 1 ps "$ps"; host_tool 2 ps "$ps"
  host_tool 3 ps $'    1     0  20480\n   77     1   4096\n  500    77 409600\n  620   500 10240'
  agent_times 1 77 1.000 500 10.000 610 2.000 620 1.000
  agent_times 2 77 1.000 500 10.000 610 3.000 620 1.000
  agent_times 3 77 1.000 500 10.000 620 1.000
  host_sql "insert into test_runs (card, repo, started, pid, mem_mb) values
    ('ABC-2', 'api', 1799999990, 610, 300), ('ABC-2', 'web', 1799999995, 620, 100),
    ('ABC-2', 'db', 1799999990, 4242, 200);" >/dev/null
  record
  [ "$(host_sql "select repo || ':' || coalesce(ended, '-') || ':' || coalesce(secs, '-') || ':' || coalesce(cpu_secs, '-')
      || ':' || mem_mb || ':' || cut from test_runs order by id;" | tr '\n' ' ')" = \
    'api:1800000020:30.0:3.0:300:1 web:-:-:-:100:0 db:1800000010:20.0:-:200:1 ' ] ||
    fail "did not end the runs whose process went, and only them, with the CPU counted: $(test_runs)"
}

# What a test run never runs: no admin command, and nothing that reaches
# another machine. It writes nothing outside the host folder.
tests_run_runs_no_admin_or_network_command() {
  run_demo
  stub_time 1.00 0.50 0.10 1048576
  local before tool
  before=$(outside_host)
  (cd "$WT" && "$E" tests run "$TMP/suite" 0 </dev/null >/dev/null) || fail "tests run exited non-zero"
  [ "$(host_sql 'select count(*) from test_runs;')" = 1 ] || fail "did not record the run: $(test_runs)"
  for tool in sudo powermetrics wdutil curl ssh nc; do
    [ ! -e "$TMP/$tool-calls.log" ] || fail "ran $tool: $(cat "$TMP/$tool-calls.log")"
  done
  [ "$(outside_host)" = "$before" ] ||
    fail "wrote outside the host folder: $(diff <(printf '%s\n' "$before") <(outside_host))"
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
# none. It has no count of the agents working, as a reading from before they
# were counted: working_readings makes readings that have one.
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
  case $out in "Recording is off, so there are no readings"*"ocnus host on") ;; *) fail "did not say recording is off: $out" ;; esac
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
  # On 4 cores, the recorder used 0.56 seconds of CPU over the 40 recorded,
  # and watching the test runs in the period 0.8: 1.36 of 160 core-seconds.
  # A run before the period does not count.
  host_sql 'update readings set cores = 4;' >/dev/null
  host_test_run ABC-1 api $((NOW - 300)) 60 30 500 0.5
  host_test_run ABC-1 web $((NOW - 200)) 60 30 500 0.3
  host_test_run ABC-1 api $((NOW - 7200)) 60 30 500 50
  out=$(report 1h)
  has_line "$out" '  recording  used 0.85% of the CPU, all cores together, on average'
}

# --- the agents working at once ---------------------------------------------

# $3 readings in a row, 10 seconds each, the first at $1, each with $2
# agents working and one waiting, on a Mac of 4 cores. The first $4 of them
# are at the limit, by turns for the CPU and for memory, and the rest under
# it: working_readings <at> <working> <readings> <at the limit>.
working_readings() {
  host_sql "with recursive r(i) as (select 0 union all select i + 1 from r where i + 1 < $3)
    insert into readings (at, secs, agents, working, waiting, cpu_busy, mem_pressure, disk_free_pct, cores)
    select $1 + 10 * i, 10, $2 + 1, $2, 1, case when i < $4 and i % 2 = 0 then 95 else 50 end,
      case when i < $4 and i % 2 = 1 then 2 else 1 end, 50, 4 from r;" >/dev/null
}
# A line of the agents working at once: how many, $1, how long that many
# were working, $2, and how long the CPU or memory was at its limit then, $3,
# and how much of it that was, $4.
working_line() { printf '  %-11s %s, CPU or memory at its limit %s, %s of it\n' "$1 working" "$2" "$3" "$4"; }
# The line for the recorded time with no count of the agents working, $1.
uncounted_line() { printf '  not counted %s, by readings from before the agents working were counted\n' "$1"; }
# The report $1's lines from the heading of the agents working at once to
# the blank line after them.
working_of() { printf '%s\n' "$1" | sed -n '/^Agents working at once:$/,/^$/p'; }
# The line under the agents working that says how much slower test runs
# were than with one working, $1, as 30% slower, from $2 runs of $3
# commands, against $4 runs with one working.
slower_line() {
  local cmds=commands
  [ "$3" != 1 ] || cmds=command
  printf '              test runs %s than with 1 working, from %s runs of %s %s against %s with 1 working\n' "$1" "$2" "$3" "$cmds" "$4"
}
# The line under $1 working that says it cannot tell yet.
cannot_tell_line() {
  printf '              test runs: cannot tell yet, as no command ran at least 3 times with %s working and 3 times with 1\n' "$1"
}
# A test run of ABC-1's in the repo $1, of the command whose fingerprint is
# $2, $3 seconds long, starting at each of the times after them:
#   timed_runs <repo> <cmd> <secs> <started>...
timed_runs() {
  local repo=$1 cmd=$2 secs=$3 started
  shift 3
  for started in "$@"; do host_test_run ABC-1 "$repo" "$started" "$secs" 1 100 '' "$cmd"; done
}
# The lines that say whether the host was the limit.
NOT_THE_LIMIT='  The host was not the limit at any number of working agents in this period: at each, the CPU or memory was at its limit for under a quarter of the time.'
NOT_COUNTED='  No reading in this period counted the agents working.'

# For each number of agents working, from none up, how long that many were
# working, and how much of that the CPU or memory was at its limit: 0%, 10%,
# 25% and 60%. From 2, the host was the limit, as exactly a quarter of the
# time counts. The readings are not in the order of their numbers. With no
# test run, each number from 2 up cannot tell yet how much slower they were.
report_shows_each_number_of_agents_working() {
  report_demo
  working_readings $((NOW - 3000)) 3 20 12
  working_readings $((NOW - 2000)) 1 20 2
  working_readings $((NOW - 1500)) 0 20 0
  working_readings $((NOW - 1000)) 2 20 5
  local out want
  out=$(report 1h)
  want=$(
    echo 'Agents working at once:'
    working_line 0 '3m 20s' 0s 0.0%
    working_line 1 '3m 20s' 20s 10.0%
    working_line 2 '3m 20s' 50s 25.0%
    cannot_tell_line 2
    working_line 3 '3m 20s' '2m 00s' 60.0%
    cannot_tell_line 3
    echo '  The host was the limit from 2 working agents: the fewest at which the CPU or memory was at its limit for at least a quarter of the time.')
  [ "$(working_of "$out")" = "$want" ] ||
    fail "wrong agents working: $(diff <(printf '%s\n' "$want") <(working_of "$out"))"
  # They come after the days, and before the stretches.
  case $out in *'By day:'*'2026-11-29  recorded '*'Agents working at once:'*'Longest stretches with CPU or memory'*) ;;
    *) fail "the agents working are not between the days and the stretches: $out" ;; esac
  # With one agent working, the host was the limit from 1, as from 1 alone.
  host_sql 'update readings set cpu_busy = 95 where working = 1;' >/dev/null
  out=$(report 1h)
  has_line "$out" '  The host was the limit from 1 working agent: the fewest at which the CPU or memory was at its limit for at least a quarter of the time.'
}

# Each number working was at its limit under a quarter of its time, 24% at
# most: the host was not the limit at any of them. A number never seen, 0,
# has no line.
report_says_the_host_was_not_the_limit_at_any_number() {
  report_demo
  working_readings $((NOW - 3000)) 1 10 0
  working_readings $((NOW - 2000)) 2 25 6
  local out want
  out=$(report 1h)
  want=$(
    echo 'Agents working at once:'
    working_line 1 '1m 40s' 0s 0.0%
    working_line 2 '4m 10s' '1m 00s' 24.0%
    cannot_tell_line 2
    echo "$NOT_THE_LIMIT")
  [ "$(working_of "$out")" = "$want" ] ||
    fail "wrong agents working: $(diff <(printf '%s\n' "$want") <(working_of "$out"))"
}

# Readings from before the agents working were counted have no count. Each
# is left out of the figures, and its time is on a line of its own: never as
# no agent working, though every one of them was at the limit. With only
# those in the period, no reading counted the agents working. A reading
# counts for the part of it in the period.
report_leaves_out_readings_from_before() {
  report_demo
  local i out want
  for i in 1 2 3 4 5 6; do reading $((NOW - 3600 + 10 * i - 5)) 10 95 1 50; done
  working_readings $((NOW - 2000)) 0 10 0
  working_readings $((NOW - 1000)) 1 10 1
  out=$(report 1h)
  want=$(
    echo 'Agents working at once:'
    working_line 0 '1m 40s' 0s 0.0%
    working_line 1 '1m 40s' 10s 10.0%
    uncounted_line 55s
    echo "$NOT_THE_LIMIT")
  [ "$(working_of "$out")" = "$want" ] ||
    fail "wrong agents working: $(diff <(printf '%s\n' "$want") <(working_of "$out"))"
  host_sql 'delete from readings where working is not null;' >/dev/null
  out=$(report 1h)
  want=$(
    echo 'Agents working at once:'
    uncounted_line 55s
    echo "$NOT_COUNTED")
  [ "$(working_of "$out")" = "$want" ] ||
    fail "counted the readings from before: $(diff <(printf '%s\n' "$want") <(working_of "$out"))"
}

# --- how much slower test runs were -----------------------------------------

# The command 101 ran in api 3 times in 10 seconds with one agent working,
# and 3 times in 13 with 2: test runs were 30% slower with 2. The command
# 202 ran only twice with 2, and so does not count, though it was 3 times
# slower. Nor do the runs of 101 in web, which ran only twice with one: set
# against api's, they would make it 215% slower. With 3 working, no command
# ran at all, so it cannot tell yet. With 2 working faster, it says so.
report_says_how_much_slower_test_runs_were() {
  report_demo
  working_readings $((NOW - 3000)) 1 30 0
  working_readings $((NOW - 2000)) 2 30 0
  working_readings $((NOW - 1000)) 3 10 0
  timed_runs api 101 10 $((NOW - 3000)) $((NOW - 2980)) $((NOW - 2960))
  timed_runs api 101 13 $((NOW - 2000)) $((NOW - 1980)) $((NOW - 1960))
  timed_runs api 202 10 $((NOW - 2940)) $((NOW - 2920)) $((NOW - 2900))
  timed_runs api 202 30 $((NOW - 1940)) $((NOW - 1920))
  timed_runs web 101 10 $((NOW - 2880)) $((NOW - 2860))
  timed_runs web 101 50 $((NOW - 1900)) $((NOW - 1880)) $((NOW - 1860))
  local out want
  out=$(report 1h)
  want=$(
    echo 'Agents working at once:'
    working_line 1 '5m 00s' 0s 0.0%
    working_line 2 '5m 00s' 0s 0.0%
    slower_line '30% slower' 3 1 3
    working_line 3 '1m 40s' 0s 0.0%
    cannot_tell_line 3
    echo "$NOT_THE_LIMIT")
  [ "$(working_of "$out")" = "$want" ] ||
    fail "wrong slowdown: $(diff <(printf '%s\n' "$want") <(working_of "$out"))"
  host_sql "update test_runs set secs = 8 where repo = 'api' and cmd = 101 and secs = 13;" >/dev/null
  out=$(report 1h)
  has_line "$out" "$(slower_line '20% faster' 3 1 3)"
}

# With one agent working, the command ran 3 times, and with 2 only twice:
# it cannot tell yet. A third run with 2 working is enough, and with one of
# the runs with one working gone, it cannot tell again.
report_cannot_tell_yet_with_too_few_runs() {
  report_demo
  working_readings $((NOW - 3000)) 1 30 0
  working_readings $((NOW - 2000)) 2 30 0
  timed_runs api 101 10 $((NOW - 3000)) $((NOW - 2980)) $((NOW - 2960))
  timed_runs api 101 13 $((NOW - 2000)) $((NOW - 1980))
  local out want
  out=$(report 1h)
  want=$(
    echo 'Agents working at once:'
    working_line 1 '5m 00s' 0s 0.0%
    working_line 2 '5m 00s' 0s 0.0%
    cannot_tell_line 2
    echo "$NOT_THE_LIMIT")
  [ "$(working_of "$out")" = "$want" ] ||
    fail "told with too few runs: $(diff <(printf '%s\n' "$want") <(working_of "$out"))"
  timed_runs api 101 13 $((NOW - 1960))
  out=$(report 1h)
  has_line "$out" "$(slower_line '30% slower' 3 1 3)"
  host_sql 'delete from test_runs where id = 1;' >/dev/null
  out=$(report 1h)
  has_line "$out" "$(cannot_tell_line 2)"
}

# A run counts at the number of agents working that covers most of its time,
# and at the larger number on a tie. One run is 4 seconds over readings with
# one working and 9 over readings with 2, and another 6 over each: both count
# at 2, beside one run all at 2, against 3 runs at 1. Left out are a run cut
# short, a run still going, a run with no fingerprint, as from before they
# were kept, and a run over readings with no count of the agents working.
# Counted at 2, any of them would make it more than 3 runs, and either run
# over both numbers counted at 1 would leave too few at 2.
report_counts_a_run_at_the_number_working_for_most_of_it() {
  report_demo
  local b=$((NOW - 3000)) i
  working_readings "$b" 1 10 0
  working_readings $((b + 100)) 2 10 0
  working_readings $((b + 200)) 1 10 0
  for i in 1 2 3; do reading $((NOW - 1000 + 10 * i)) 10 50 1 50; done
  timed_runs api 101 10 $((b - 10)) $((b + 10)) $((b + 30))
  timed_runs api 101 13 $((b + 120)) $((b + 86))
  timed_runs api 101 12 $((b + 184))
  host_sql "insert into test_runs (card, repo, started, ended, secs, mem_mb, pid, cut, cmd) values
    ('ABC-1', 'api', $((b + 100)), $((b + 180)), 80, 100, 4242, 1, 101);
    insert into test_runs (card, repo, started, pid, cmd) values ('ABC-1', 'api', $((b + 110)), 4243, 101);" >/dev/null
  host_test_run ABC-1 api $((b + 130)) 13 1 100
  timed_runs api 101 13 $((NOW - 1005))
  local out
  out=$(report 1h)
  has_line "$out" "$(slower_line '30% slower' 3 1 3)"
}

# A store whose test runs are from before they kept a fingerprint has no
# column for it. The report reads it as it is, leaves out how much slower
# the test runs were, and changes nothing in it. The next test run adds it.
report_leaves_out_the_slowdown_in_an_older_store() {
  report_demo
  host_sql 'drop table test_runs;
    create table test_runs (id integer primary key, card text not null, repo text not null,
      started integer not null, ended integer, secs real, cpu_secs real,
      mem_mb integer, watch_secs real, pid integer, cut integer not null default 0);' >/dev/null
  working_readings $((NOW - 3000)) 1 10 0
  working_readings $((NOW - 2000)) 2 10 0
  local out want schema
  schema=$(sqlite3 -init /dev/null "$(host_db)" .schema 2>&1)
  out=$(report 1h)
  want=$(
    echo 'Agents working at once:'
    working_line 1 '1m 40s' 0s 0.0%
    working_line 2 '1m 40s' 0s 0.0%
    echo "$NOT_THE_LIMIT")
  [ "$(working_of "$out")" = "$want" ] ||
    fail "wrong agents working in an older store: $(diff <(printf '%s\n' "$want") <(working_of "$out"))"
  [ "$(sqlite3 -init /dev/null "$(host_db)" .schema 2>&1)" = "$schema" ] ||
    fail "the report changed the store: $(diff <(printf '%s\n' "$schema") <(sqlite3 -init /dev/null "$(host_db)" .schema 2>&1))"
  run_repo
  stub_time 1.00 0.50 0.10 1048576
  (cd "$WT" && "$E" tests run "$TMP/suite" 0 </dev/null >/dev/null) || fail "tests run exited non-zero"
  [ "$(host_sql 'select typeof(cmd) from test_runs;')" = integer ] || fail "did not add the fingerprint: $(test_runs)"
}

# --- the steps and phases that used the most ------------------------------

# A reading at $1 covering the 10 seconds before it, on a Mac of 4 cores,
# with one agent, whose share is the card $2, the phase $3 and the step $4,
# at $5% of the cores and $6 MB.
#   share_at <at> <card> <phase> <step> <cpu> <mem>
share_at() {
  host_sql "insert into readings (at, secs, agents, cores) values ($1, 10, 1, 4);
    insert into shares (at, card, phase, step, open, cpu, mem_mb)
      values ($1, nullif('$2', ''), nullif('$3', ''), nullif('$4', ''), 1, $5, $6);" >/dev/null
}
# A line of the report's lists: a step or phase, $1, with its CPU time, $2,
# or the most memory it held at once, in MB, and how long it ran, $3, or a
# minute.
cpu_line() { printf '  %-24s CPU time %s, ran %s\n' "$1" "$2" "${3:-1m 00s}"; }
mem_line() { printf '  %-24s memory %s MB, ran %s\n' "$1" "$2" "${3:-1m 00s}"; }
# The report $1's lines from the heading $2 to the blank line that ends its
# part, or to the end.
report_from() { printf '%s\n' "$1" | sed -n "/^$2\$/,/^\$/{/^\$/!p;}"; }
# A line of the report's lists of test runs: a run, $1, as its card, repo
# and start, with its CPU time, $2, or the most memory it held at once, in
# MB, and how long it ran, $3.
run_cpu_line() { printf '  %-32s CPU time %s, ran %s\n' "$1" "$2" "$3"; }
run_mem_line() { printf '  %-32s memory %s MB, ran %s\n' "$1" "$2" "$3"; }
# A number of seconds under an hour, as the report words it: 50s, 1m 04s.
took() { if [ "$1" -lt 60 ]; then echo "${1}s"; else printf '%dm %02ds\n' $(($1 / 60)) $(($1 % 60)); fi; }

# 12 steps, across 6 cards and both phases, each with six readings, a minute
# of them. Step i used 5i% of the 4 cores, 12i seconds of CPU time over its
# minute, and held 100 * (13 - i) MB at most in one reading, 50 less in the
# rest. ABC-6's build phase holds two steps, so it ran for 2 minutes, and its
# CPU time is theirs together.
report_ranks_steps_and_phases() {
  report_demo
  local i j card phase step out want
  for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
    card=ABC-$(((i + 1) / 2)) phase=write-up step=plan
    [ $((i % 2)) = 1 ] || phase=build step=build
    [ "$i" -lt 11 ] || { card=ABC-6 phase=build step=build; }
    [ "$i" != 12 ] || step=review
    for j in 0 1 2 3 4 5; do
      share_at $((NOW - 3600 + 60 * i + 10 * j)) "$card" "$phase" "$step" $((5 * i)) $((100 * (13 - i) - (j > 0 ? 50 : 0)))
    done
  done
  out=$(report 1h)
  want=$(
    echo 'Steps that used the most CPU time:'
    cpu_line 'ABC-6 review step' '2m 24s'; cpu_line 'ABC-6 build step' '2m 12s'; cpu_line 'ABC-5 build step' '2m 00s'
    cpu_line 'ABC-5 plan step' '1m 48s'; cpu_line 'ABC-4 build step' '1m 36s'; cpu_line 'ABC-4 plan step' '1m 24s'
    cpu_line 'ABC-3 build step' '1m 12s'; cpu_line 'ABC-3 plan step' '1m 00s'; cpu_line 'ABC-2 build step' 48s; cpu_line 'ABC-2 plan step' 36s
    echo 'Steps that held the most memory at once:'
    mem_line 'ABC-1 plan step' 1200; mem_line 'ABC-1 build step' 1100; mem_line 'ABC-2 plan step' 1000; mem_line 'ABC-2 build step' 900
    mem_line 'ABC-3 plan step' 800; mem_line 'ABC-3 build step' 700; mem_line 'ABC-4 plan step' 600; mem_line 'ABC-4 build step' 500
    mem_line 'ABC-5 plan step' 400; mem_line 'ABC-5 build step' 300
    echo 'Phases that used the most CPU time:'
    cpu_line 'ABC-6 build phase' '4m 36s' '2m 00s'; cpu_line 'ABC-5 build phase' '2m 00s'; cpu_line 'ABC-5 write-up phase' '1m 48s'
    cpu_line 'ABC-4 build phase' '1m 36s'; cpu_line 'ABC-4 write-up phase' '1m 24s'; cpu_line 'ABC-3 build phase' '1m 12s'
    cpu_line 'ABC-3 write-up phase' '1m 00s'; cpu_line 'ABC-2 build phase' 48s; cpu_line 'ABC-2 write-up phase' 36s; cpu_line 'ABC-1 build phase' 24s
    echo 'Phases that held the most memory at once:'
    mem_line 'ABC-1 write-up phase' 1200; mem_line 'ABC-1 build phase' 1100; mem_line 'ABC-2 write-up phase' 1000; mem_line 'ABC-2 build phase' 900
    mem_line 'ABC-3 write-up phase' 800; mem_line 'ABC-3 build phase' 700; mem_line 'ABC-4 write-up phase' 600; mem_line 'ABC-4 build phase' 500
    mem_line 'ABC-5 write-up phase' 400; mem_line 'ABC-5 build phase' 300
    echo 'Test runs that used the most CPU time:'; echo '  none recorded'
    echo 'Test runs that held the most memory at once:'; echo '  none recorded')
  [ "$(report_from "$out" 'Steps that used the most CPU time:')" = "$want" ] ||
    fail "wrong steps and phases: $(diff <(printf '%s\n' "$want") <(report_from "$out" 'Steps that used the most CPU time:'))"
  # They come after the days.
  case $out in *'By day:'*'2026-11-29  recorded 12m 00s'*'Steps that used the most CPU time:'*) ;;
    *) fail "the steps and phases are not after the days: $out" ;; esac
  case $out in *'No step, phase or test run'*) fail "said there was no step, phase or test run: $out" ;; esac
}

# Readings with no share, a share that names no work, and a step and a test
# run outside the period: no step, phase or test run was recorded in it.
report_says_when_no_work_was_recorded() {
  report_demo
  reading $((NOW - 100)) 10 50 1 50
  share_at $((NOW - 90)) '' '' '' 20 500
  share_at $((NOW - 7200)) ABC-1 build build 20 500
  host_test_run ABC-1 api $((NOW - 7100)) 12 4 300
  local out
  out=$(report 1h)
  has_line "$out" '  recorded   20s of 1h 00m'
  has_line "$out" 'No step, phase or test run was recorded in this period.'
  case $out in *'Steps that'* | *'Phases that'* | *'Test runs that'*) fail "listed steps, phases or test runs: $out" ;; esac
  out=$(report 3h)
  has_line "$out" "$(cpu_line 'ABC-1 build step' 8s 10s)"
  has_line "$out" "$(run_cpu_line 'ABC-1 api 2026-11-29 10:01' 4s 12s)"
  # With test runs alone, the steps and phases say none was recorded.
  host_sql 'delete from shares;' >/dev/null
  out=$(report 3h)
  has_line "$out" "$(run_cpu_line 'ABC-1 api 2026-11-29 10:01' 4s 12s)"
  [ "$(report_from "$out" 'Steps that used the most CPU time:' | sed -n 2p)" = '  none recorded' ] ||
    fail "did not say no step was recorded: $out"
  case $out in *'No step, phase or test run'*) fail "said nothing was recorded: $out" ;; esac
}

# 12 test runs, of 3 cards and 2 repos, each started a minute after the one
# before. Run i ran 10i seconds, used 5i seconds of CPU and held
# 100 * (13 - i) MB at most. The two that started before the period, or
# after it, are not listed. Each is named by its card, its repo and when it
# started, with how long it ran. One the recorder cut short has no CPU, and
# says so.
report_ranks_test_runs() {
  report_demo
  reading $((NOW - 100)) 10 50 1 50
  local i card repo start want out
  for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
    card=ABC-$(((i + 3) / 4)) repo=api
    [ $((i % 2)) = 1 ] || repo=web
    host_test_run "$card" "$repo" $((NOW - 3600 + 60 * i)) $((10 * i)) $((5 * i)) $((100 * (13 - i)))
  done
  host_test_run ABC-9 api $((NOW - 3700)) 10 9999 9999
  host_test_run ABC-9 api $((NOW + 100)) 10 9999 9999
  host_sql "insert into test_runs (card, repo, started, ended, secs, mem_mb, pid, cut)
    values ('ABC-4', 'api', $((NOW - 1800)), $((NOW - 1700)), 100, 50, 4242, 1);" >/dev/null
  out=$(report 1h)
  want=$(
    echo 'Test runs that used the most CPU time:'
    for i in 12 11 10 9 8 7 6 5 4 3; do
      card=ABC-$(((i + 3) / 4)) repo=api; [ $((i % 2)) = 1 ] || repo=web
      start=$(printf '2026-11-29 11:%02d' "$i")
      run_cpu_line "$card $repo $start" "$(took $((5 * i)))" "$(took $((10 * i)))"
    done
    echo 'Test runs that held the most memory at once:'
    for i in 1 2 3 4 5 6 7 8 9 10; do
      card=ABC-$(((i + 3) / 4)) repo=api; [ $((i % 2)) = 1 ] || repo=web
      start=$(printf '2026-11-29 11:%02d' "$i")
      run_mem_line "$card $repo $start" $((100 * (13 - i))) "$(took $((10 * i)))"
    done)
  [ "$(report_from "$out" 'Test runs that used the most CPU time:')" = "$want" ] ||
    fail "wrong test runs: $(diff <(printf '%s\n' "$want") <(report_from "$out" 'Test runs that used the most CPU time:'))"
  # They come after the steps and phases.
  case $out in *'Phases that held the most memory at once:'*'Test runs that used the most CPU time:'*) ;;
    *) fail "the test runs are not after the phases: $out" ;; esac
  case $out in *9999*) fail "listed a test run outside the period: $out" ;; esac
  # 11 runs held more than the cut one's 50 MB, so it is not in the ten, and
  # it has no CPU to rank: in a period of its own, it is listed, as cut.
  out=$(report 2026-11-29)
  case $out in *"ABC-4 api 2026-11-29 11:30"*) fail "ranked the cut run among the first ten: $out" ;; esac
  host_sql "delete from test_runs where cut = 0;" >/dev/null
  out=$(report 1h)
  has_line "$out" "$(run_mem_line 'ABC-4 api 2026-11-29 11:30' 50 '1m 40s'), cut short"
  [ "$(report_from "$out" 'Test runs that used the most CPU time:' | sed -n 2p)" = '  none recorded' ] ||
    fail "ranked the cut run by its CPU: $out"
}

# --- the longest stretches at the limit -------------------------------------

# A reading at $1 covering the $4 seconds before it, or 10, on a Mac of 4
# cores, with the CPU busy $2 and memory pressure $3: limit_reading <at>
# <cpu busy> <mem pressure> [<secs>].
limit_reading() {
  host_sql "insert into readings (at, secs, agents, cpu_busy, mem_pressure, disk_free_pct, cores)
    values ($1, ${4:-10}, 1, $2, $3, 50, 4);" >/dev/null
}
# A share of the reading at $1, of the card $2, in the phase $3 and the step
# $4, or none, at $5% of the cores and $6 MB, with its agent working when $7
# is 1 and waiting when it is 0, or neither, as a share from before they were
# told apart: share_in <at> <card> <phase> <step> <cpu> <mem> [<working>].
share_in() {
  if [ -n "${7:-}" ]; then
    host_sql "insert into shares (at, card, phase, step, open, cpu, mem_mb, working)
      values ($1, nullif('$2', ''), nullif('$3', ''), nullif('$4', ''), 1, $5, $6, $7);" >/dev/null
  else
    host_sql "insert into shares (at, card, phase, step, open, cpu, mem_mb)
      values ($1, nullif('$2', ''), nullif('$3', ''), nullif('$4', ''), 1, $5, $6);" >/dev/null
  fi
}
# The test run $2's share of the reading at $1, at $3% of the cores and $4 MB.
run_share_in() { host_sql "insert into run_shares (at, run, cpu, mem_mb) values ($1, $2, $3, $4);" >/dev/null; }
# A line of the work going in a stretch: its name, $1, its share of all
# cores, $2, the most memory it held in the stretch, in MB, $3, and for a
# card, how much of the stretch its agent was working, $4, as 50%, or 'not
# read'. A test run has no $4.
stretch_line() {
  local working=
  case ${4:-} in '') ;; 'not read') working=', working not read' ;; *) working=", working $4 of it" ;; esac
  printf '    %-44s CPU %s%%, memory %s MB%s\n' "$1" "$2" "$3" "$working"
}
# The report $1's lines from the heading of the stretches to the blank line
# after them.
stretches_of() { printf '%s\n' "$1" | sed -n '/^Longest stretches with CPU or memory at its limit:$/,/^$/p'; }

# Seven stretches at the limit, the k-th starting 5k minutes into the hour
# and k readings long, each followed by a reading under the limit. The sixth
# is at the limit for memory alone, and the seventh for the CPU, then for
# both. The five longest are listed, longest first, each with the work going
# then: each card's step, or its phase when it has none, and each test run,
# with its share of all cores over the stretch, each reading's share counted
# for its seconds, and the most memory it held in one reading. Each card
# says for how much of the stretch its agent was working, or that it was not
# read. A share that names no card is left out, and so is the work of the
# two shortest, and of a reading under the limit.
report_names_the_longest_stretches_at_the_limit() {
  report_demo
  local k j at start want out
  for k in 1 2 3 4 5 6 7; do
    start=$((NOW - 3600 + 300 * k))
    for ((j = 1; j <= k; j++)); do
      at=$((start + 10 * j))
      case $k in
        6) limit_reading "$at" 50 2 ;;
        7) if [ "$j" -le 3 ]; then limit_reading "$at" 95 1; else limit_reading "$at" 92 4; fi ;;
        *) limit_reading "$at" 95 1 ;;
      esac
      case $k in
        1 | 2) share_in "$at" ABC-9 build build 90 9000 ;;
        3) [ "$j" = 3 ] || share_in "$at" ABC-5 build pr 15 50 1 ;;
        5) share_in "$at" ABC-4 build review 50 1000 1; share_in "$at" '' '' '' 30 500 1 ;;
        6) share_in "$at" ABC-1 build build 20 800 0 ;;
        7)
          share_in "$at" ABC-1 build build $((10 * j)) $((100 * j)) $((j % 2))
          [ "$j" -gt 2 ] || share_in "$at" ABC-2 write-up plan 35 500 1
          share_in "$at" ABC-3 build '' 5 300
          [ "$j" = 1 ] || run_share_in "$at" 1 21 250
          ;;
      esac
    done
    limit_reading $((start + 10 * k + 10)) 50 1
  done
  share_in $((NOW - 3600 + 2100 + 80)) ABC-8 build build 90 9000
  host_test_run ABC-1 api $((NOW - 3600 + 2040)) 70 20 250
  out=$(report 1h)
  want=$(
    echo 'Longest stretches with CPU or memory at its limit:'
    echo '  2026-11-29 11:35:00 for 1m 10s, CPU and memory at their limit'
    stretch_line 'ABC-1 build step' 40.0 700 57%
    stretch_line 'ABC-2 plan step' 10.0 500 29%
    stretch_line 'ABC-3 build phase' 5.0 300 'not read'
    stretch_line 'ABC-1 api test run 2026-11-29 11:34' 18.0 250
    echo '  2026-11-29 11:30:00 for 1m 00s, memory at its limit'
    stretch_line 'ABC-1 build step' 20.0 800 0%
    echo '  2026-11-29 11:25:00 for 50s, CPU at its limit'
    stretch_line 'ABC-4 review step' 50.0 1000 100%
    echo '  2026-11-29 11:20:00 for 40s, CPU at its limit'
    echo '    no card or test run was going'
    echo '  2026-11-29 11:15:00 for 30s, CPU at its limit'
    stretch_line 'ABC-5 pr step' 10.0 50 67%)
  [ "$(stretches_of "$out")" = "$want" ] ||
    fail "wrong stretches: $(diff <(printf '%s\n' "$want") <(stretches_of "$out"))"
  # They come after the days, and before the steps.
  case $out in *'By day:'*'2026-11-29  recorded '*'Longest stretches with CPU or memory'*'Steps that used the most CPU time:'*) ;;
    *) fail "the stretches are not between the days and the steps: $out" ;; esac
}

# With two stretches, both are listed, and no more.
report_names_fewer_stretches_when_there_are_fewer() {
  report_demo
  limit_reading $((NOW - 600)) 95 1
  limit_reading $((NOW - 300)) 95 1
  limit_reading $((NOW - 290)) 99 1
  limit_reading $((NOW - 280)) 50 1
  share_in $((NOW - 600)) ABC-1 build build 10 100 1
  local out want
  out=$(report 1h)
  want=$(
    echo 'Longest stretches with CPU or memory at its limit:'
    echo '  2026-11-29 11:54:50 for 20s, CPU at its limit'
    echo '    no card or test run was going'
    echo '  2026-11-29 11:49:50 for 10s, CPU at its limit'
    stretch_line 'ABC-1 build step' 10.0 100 100%)
  [ "$(stretches_of "$out")" = "$want" ] ||
    fail "wrong stretches: $(diff <(printf '%s\n' "$want") <(stretches_of "$out"))"
}

# In a stretch of 4 readings, ABC-1's agent works in 2 and waits in the
# others: working 50% of it. ABC-2's is in one reading, working, which is
# 25% of the stretch, not all of its own time in it. ABC-3's shares are from
# before the agents working were told apart, so its working is not read. The
# cards are still listed by their share of the CPU, most first.
report_says_how_much_of_a_stretch_each_agent_worked() {
  report_demo
  local j at out want
  for j in 1 2 3 4; do
    at=$((NOW - 600 + 10 * j))
    limit_reading "$at" 95 1
    share_in "$at" ABC-1 build build 10 100 $((j <= 2 ? 1 : 0))
    share_in "$at" ABC-3 write-up plan 30 300
  done
  share_in $((NOW - 580)) ABC-2 build review 60 200 1
  limit_reading $((NOW - 550)) 50 1
  out=$(report 1h)
  want=$(
    echo 'Longest stretches with CPU or memory at its limit:'
    echo '  2026-11-29 11:50:00 for 40s, CPU at its limit'
    stretch_line 'ABC-3 plan step' 30.0 300 'not read'
    stretch_line 'ABC-2 review step' 15.0 200 25%
    stretch_line 'ABC-1 build step' 10.0 100 50%)
  [ "$(stretches_of "$out")" = "$want" ] ||
    fail "wrong stretches: $(diff <(printf '%s\n' "$want") <(stretches_of "$out"))"
}

# Neither CPU nor memory was at its limit, though the disk was: the report
# says so in place of the stretches. A reading at the limit outside the
# period is not one of them.
report_says_when_the_host_was_never_at_its_limit() {
  report_demo
  limit_reading $((NOW - 7200)) 95 4
  host_sql "insert into readings (at, secs, agents, cpu_busy, mem_pressure, disk_free_pct)
    values ($((NOW - 100)), 10, 1, 89.9, 1, 5);" >/dev/null
  local out
  out=$(report 1h)
  has_line "$out" '  disk       at its limit 10s, 100.0% of the recorded time (under 10% free on the disk holding the home folder)'
  has_line "$out" 'The host was never at its limit for CPU or memory in this period.'
  case $out in *'Longest stretches'*) fail "listed a stretch: $out" ;; esac
  # It comes after the days.
  case $out in *'By day:'*'2026-11-29  recorded '*'The host was never at its limit'*) ;;
    *) fail "did not say so after the days: $out" ;; esac
}

# A stretch is readings in a row, each starting where the one before ended.
# Two readings at the limit with a gap between them are two stretches, and
# one that covers 30 seconds, from the end of the one before, carries a
# stretch on.
report_keeps_a_gap_between_two_stretches() {
  report_demo
  limit_reading $((NOW - 600)) 95 1
  limit_reading $((NOW - 570)) 95 1
  limit_reading $((NOW - 540)) 95 1 30
  local out want
  out=$(report 1h)
  want=$(
    echo 'Longest stretches with CPU or memory at its limit:'
    echo '  2026-11-29 11:50:20 for 40s, CPU at its limit'
    echo '    no card or test run was going'
    echo '  2026-11-29 11:49:50 for 10s, CPU at its limit'
    echo '    no card or test run was going')
  [ "$(stretches_of "$out")" = "$want" ] ||
    fail "wrong stretches: $(diff <(printf '%s\n' "$want") <(stretches_of "$out"))"
}

# --- where the steps' time went ---------------------------------------------

# The heading of where the steps' time went.
SPLIT_HEAD="Where the steps' time went:"
# Why a step has no split.
NO_SPLIT="an agent's time is split only when it starts in Claude Code while recording is on"
# A line of where the steps' time went: a step, or all agents, $1, the
# seconds it was open, $2, and of them on the host, $3, waiting on the
# model, $4, and the rest, $5.
split_line() {
  printf '  %-24s open %s: on the host %s, waiting on the model %s, the rest %s\n' \
    "$1" "$(took "$2")" "$(took "$3")" "$(took "$4")" "$(took "$5")"
}

# 11 steps, of 11 cards, in both phases. Step i was open for i readings of
# 10 seconds, each split into 3.25 seconds on the host, 4.5 waiting on the
# model and 2.25 for the rest. ABC-1's one reading starts 6 seconds before
# the hour, so 4 of its seconds count, and that part of its split. ABC-13's
# write-up agent is on no step of its phase, and counts in the agents'
# totals alone. The 10 steps open longest are listed, longest first, each
# with its three parts, to the second, which add up to the time it was
# open. ABC-12's review step has no split, and is counted.
report_splits_where_the_steps_time_went() {
  report_demo
  local i j phase step want out h hm
  split_at $((NOW - 3600 + 4)) ABC-1 write-up plan 3.25 4.5
  for i in 2 3 4 5 6 7 8 9 10 11; do
    phase=write-up step=plan
    [ $((i % 2)) = 1 ] || phase=build step=build
    for j in $(seq 1 "$i"); do split_at $((NOW - 3600 + 300 * (i - 1) + 10 * j)) "ABC-$i" "$phase" "$step" 3.25 4.5; done
  done
  split_at $((NOW - 120)) ABC-13 write-up '' 1 2
  share_at $((NOW - 60)) ABC-12 build review 5 100
  out=$(report 1h)
  # In all, 664 seconds: on the host 213.55, waiting on the model 296.3.
  want=$(
    echo "$SPLIT_HEAD"
    split_line 'all agents' 664 214 296 154
    for i in 11 10 9 8 7 6 5 4 3 2; do
      step=plan
      [ $((i % 2)) = 1 ] || step=build
      h=$(((325 * i + 50) / 100)) hm=$(((775 * i + 50) / 100))
      split_line "ABC-$i $step step" $((10 * i)) "$h" $((hm - h)) $((10 * i - hm))
    done
    echo "  1 step had no split, as $NO_SPLIT")
  [ "$(report_from "$out" "$SPLIT_HEAD")" = "$want" ] ||
    fail "wrong split of the steps' time: $(diff <(printf '%s\n' "$want") <(report_from "$out" "$SPLIT_HEAD"))"
  # It comes after the lists.
  case $out in *'Test runs that held the most memory at once:'*"$SPLIT_HEAD"*) ;;
    *) fail "the split is not after the lists: $out" ;; esac
}

# Steps with no split, as of agents started in another harness, a split
# outside the period, and a reading with no share: no step was split in the
# period. A store made before the splits has none, and says the same.
report_says_when_no_step_was_split() {
  report_demo
  reading $((NOW - 100)) 10 50 1 50
  share_at $((NOW - 90)) ABC-1 build build 20 500
  share_at $((NOW - 80)) ABC-2 write-up plan 20 500
  split_at $((NOW - 7200)) ABC-1 build build 2 3
  local out want
  want=$(echo "$SPLIT_HEAD"; echo "  no step was split, as $NO_SPLIT")
  out=$(report 1h)
  [ "$(report_from "$out" "$SPLIT_HEAD")" = "$want" ] ||
    fail "did not say no step was split: $(report_from "$out" "$SPLIT_HEAD")"
  case $out in *'all agents'*) fail "gave the agents' totals: $out" ;; esac
  out=$(report 3h)
  has_line "$out" "$(split_line 'ABC-1 build step' 10 2 3 5)"
  has_line "$out" "  1 step had no split, as $NO_SPLIT"
  host_sql 'drop table splits;' >/dev/null
  out=$(report 3h)
  [ "$(report_from "$out" "$SPLIT_HEAD")" = "$want" ] ||
    fail "did not say no step was split with a store made before the splits: $(report_from "$out" "$SPLIT_HEAD")"
  has_line "$out" "$(cpu_line 'ABC-1 build step' 10s 20s)"
}

# --- the verdict ------------------------------------------------------------

# The report $1's verdict: its last line.
verdict_of() { printf '%s\n' "$1" | tail -n 1; }
# The verdicts, as the report words them. Too little data yet: how many
# steps had their time split, $1, and the agents' time on the host, $2.
little_verdict() {
  local steps="$1 steps had their"
  [ "$1" != 1 ] || steps='1 step had its'
  printf "Verdict: too little data yet: %s time split, with %s of the agents' time on the host, and a verdict takes at least 10 steps and 1h 00m.\n" "$steps" "$2"
}
# Upgrade $1 first, at its limit for $2 of the agents' $3 on the host, and
# the other two at theirs for $4.
upgrade_verdict() {
  printf "Verdict: upgrade %s first: it was at its limit for %s of the agents' %s on the host (%s).\n" "$1" "$2" "$3" "$4"
}
# The power state was the limit, not $1, at its limit for $2 of the agents'
# $3 on the host, $4 of that in the power state, and the other two at
# theirs for $5.
power_verdict() {
  printf "Verdict: the power state was the limit, not %s: it was at its limit for %s of the agents' %s on the host, %s of that on battery, in Low Power Mode or with the thermal state at serious or critical (%s).\n" \
    "$1" "$2" "$3" "$4" "$5"
}
# No upgrade is needed, with the agents' $1 on the host, and how much of it
# each was at its limit, $2.
none_verdict() {
  printf "Verdict: no upgrade is needed: CPU, memory and disk were each at their limit for under 10%% of the agents' %s on the host (%s).\n" "$1" "$2"
}
# Fail unless the report $1 ends with the verdict $2, saying $3.
verdict_is() { [ "$(verdict_of "$1")" = "$2" ] || fail "$3: $(verdict_of "$1")"; }

# 100 readings in a row, the last at NOW, each of 100 seconds with one agent
# on the host all through: 10000 seconds of the agents' time on the host,
# 2h 46m, of which each reading is 1%. Reading i, from 1 to 100, is at
# NOW - 100 * (100 - i), and its agent is in the build step of one of
# ABC-1 to ABC-10, 10 readings each. Each is under its limit for CPU, memory
# and disk, on power, with Low Power Mode off and the thermal state nominal,
# until readings_set sets it otherwise.
verdict_readings() {
  host_sql "with recursive r(i) as (select 1 union all select i + 1 from r where i < 100)
    insert into readings (at, secs, agents, cores, cpu_busy, mem_pressure, disk_free_pct, on_battery, low_power, thermal)
      select $NOW - 100 * (100 - i), 100, 1, 4, 50, 1, 50, 0, 0, 0 from r;
    insert into splits (at, card, phase, step, host_secs, model_secs)
      select at, 'ABC-' || (($NOW - at) / 1000 + 1), 'build', 'build', 100, 0 from readings;" >/dev/null
}
# Set the readings of verdict_readings from the one numbered $1 to the one
# numbered $2, as the SQL $3 says:
#   readings_set <first> <last> <column = value, ...>
readings_set() {
  host_sql "update readings set $3 where at between $NOW - 100 * (100 - $1) and $NOW - 100 * (100 - $2);" >/dev/null
}
# Give the agent of the reading numbered $1 $2 seconds on the host.
host_secs_set() { host_sql "update splits set host_secs = $2 where at = $NOW - 100 * (100 - $1);" >/dev/null; }

# With no split, 1, and 9 steps with a split, the verdict is too little data
# yet, though each was at its limit all through. A split with no step, as of
# a write-up agent on none of its phase's steps, counts for the agents' time
# on the host, and not as a step. Then 10 steps with 47m 30s on the host:
# the first's reading starts 150 seconds before the hour, so only half of
# its split counts. At 1 h on the host it is no longer too little. A store
# made before the splits has none.
report_says_too_little_data_yet() {
  report_demo
  local i out
  reading $((NOW - 7000)) 10 95 4 3
  out=$(report 2h)
  verdict_is "$out" "$(little_verdict 0 0s)" 'did not say there was too little data with no split'
  split_at $((NOW - 6000)) ABC-1 build build 6 2
  out=$(report 2h)
  verdict_is "$out" "$(little_verdict 1 6s)" 'did not say there was too little data with one step'
  host_sql 'delete from readings; delete from shares; delete from splits;' >/dev/null
  for i in 1 2 3 4 5 6 7 8 9; do split_at $((NOW - 600 * (i - 1))) "ABC-$i" build build 600 0 600; done
  split_at $((NOW - 5400)) ABC-10 write-up '' 600 0 600
  host_sql 'update readings set cpu_busy = 95, mem_pressure = 4, disk_free_pct = 3;' >/dev/null
  out=$(report 2h)
  verdict_is "$out" "$(little_verdict 9 '1h 40m')" 'did not say there was too little data with 9 steps'
  host_sql 'delete from readings; delete from shares; delete from splits;' >/dev/null
  for i in 1 2 3 4 5 6 7 8 9 10; do split_at $((NOW - 3600 + 150 + 300 * (i - 1))) "ABC-$i" build build 300 0 300; done
  out=$(report 1h)
  verdict_is "$out" "$(little_verdict 10 '47m 30s')" 'did not say there was too little data with 47m 30s on the host'
  split_at "$NOW" ABC-10 build build 750 0 750
  out=$(report 1h)
  verdict_is "$out" "$(none_verdict '1h 00m' 'CPU 0.0%, memory 0.0%, disk 0.0%')" 'said there was too little data with 1 h on the host'
  host_sql 'drop table splits;' >/dev/null
  out=$(report 1h)
  verdict_is "$out" "$(little_verdict 0 0s)" 'did not say there was too little data with a store made before the splits'
}

# The verdict is the report's last line, after where the steps' time went
# and a blank line, and there is only one.
report_ends_with_one_verdict() {
  report_demo
  reading $((NOW - 300)) 10 95 2 50
  share_at $((NOW - 200)) ABC-1 build build 20 500
  split_at $((NOW - 100)) ABC-2 build review 4 5
  host_test_run ABC-1 ocnus $((NOW - 250)) 60 30 500
  local out
  out=$(report 1h)
  verdict_is "$out" "$(little_verdict 1 4s)" 'the report does not end with its verdict'
  [ "$(printf '%s\n' "$out" | grep -c '^Verdict: ')" = 1 ] || fail "the report has more than one verdict: $out"
  [ -z "$(printf '%s\n' "$out" | tail -n 2 | head -n 1)" ] || fail "no blank line before the verdict: $out"
  case $out in *"$SPLIT_HEAD"*'Verdict: '*) ;; *) fail "the verdict is not after where the steps' time went: $out" ;; esac
}

# Memory at its limit for 23% of the agents' time on the host and the CPU
# for 12%: upgrade memory first. Then the disk for 30%: the disk first. The
# CPU alone at exactly 10% is named, and at 9.9% nothing is.
report_names_the_resource_to_upgrade_first() {
  report_demo
  verdict_readings
  readings_set 1 23 'mem_pressure = 2'
  readings_set 24 35 'cpu_busy = 90'
  local out
  out=$(report 1d)
  verdict_is "$out" "$(upgrade_verdict memory 23.0% '2h 46m' 'CPU 12.0%, disk 0.0%')" 'did not name memory to upgrade first'
  readings_set 36 65 'disk_free_pct = 9.9'
  out=$(report 1d)
  verdict_is "$out" "$(upgrade_verdict 'the disk' 30.0% '2h 46m' 'CPU 12.0%, memory 23.0%')" 'did not name the disk to upgrade first'
  readings_set 1 100 'cpu_busy = 50, mem_pressure = 1, disk_free_pct = 50'
  readings_set 1 10 'cpu_busy = 95'
  out=$(report 1d)
  verdict_is "$out" "$(upgrade_verdict 'the CPU' 10.0% '2h 46m' 'memory 0.0%, disk 0.0%')" 'did not name the CPU at 10%'
  host_secs_set 10 90
  host_secs_set 11 110
  out=$(report 1d)
  verdict_is "$out" "$(none_verdict '2h 46m' 'CPU 9.9%, memory 0.0%, disk 0.0%')" 'named the CPU at 9.9%'
}

# Memory at its limit for 23% of the agents' time on the host, 12 of its 23
# readings on battery: the power state was the limit. So it was in Low Power
# Mode, with the thermal state serious or critical, and with some of each,
# each reading counted once; not with it fair. At exactly half, 11 of 22, it
# is an upgrade, however long the host was on battery while memory was not
# at its limit. A store whose readings have no power state counts them as
# on power.
report_says_the_limit_was_the_power_state() {
  report_demo
  verdict_readings
  readings_set 1 23 'mem_pressure = 2'
  readings_set 24 35 'cpu_busy = 95'
  readings_set 1 12 'on_battery = 1'
  local out want old
  want=$(power_verdict memory 23.0% '2h 46m' 52.2% 'CPU 12.0%, disk 0.0%')
  out=$(report 1d)
  verdict_is "$out" "$want" 'did not say the limit was being on battery'
  readings_set 1 12 'on_battery = 0, low_power = 1'
  out=$(report 1d)
  verdict_is "$out" "$want" 'did not say the limit was Low Power Mode'
  readings_set 1 12 'low_power = 0, thermal = 2'
  out=$(report 1d)
  verdict_is "$out" "$want" 'did not say the limit was the thermal state at serious'
  readings_set 1 12 'thermal = 3'
  out=$(report 1d)
  verdict_is "$out" "$want" 'did not say the limit was the thermal state at critical'
  readings_set 1 12 'thermal = 0'
  readings_set 1 4 'on_battery = 1, low_power = 1, thermal = 3'
  readings_set 5 8 'low_power = 1'
  readings_set 9 12 'thermal = 2'
  out=$(report 1d)
  verdict_is "$out" "$want" 'did not count each reading in the power state once'
  readings_set 1 12 'on_battery = 0, low_power = 0, thermal = 1'
  out=$(report 1d)
  verdict_is "$out" "$(upgrade_verdict memory 23.0% '2h 46m' 'CPU 12.0%, disk 0.0%')" 'counted the thermal state at fair'
  readings_set 1 11 'on_battery = 1'
  readings_set 23 23 'mem_pressure = 1'
  readings_set 24 100 'on_battery = 1'
  out=$(report 1d)
  verdict_is "$out" "$(upgrade_verdict memory 22.0% '2h 46m' 'CPU 12.0%, disk 0.0%')" 'said the power state at exactly half'
  readings_set 12 12 'on_battery = 1'
  out=$(report 1d)
  verdict_is "$out" "$(power_verdict memory 22.0% '2h 46m' 54.5% 'CPU 12.0%, disk 0.0%')" 'did not say the power state over half'
  old='at, secs, agents, cpu_busy, cpu_system, cpu_p, cpu_e, cpu_self, cpu_agents, cpu_rest,
    mem_pressure, mem_used_mb, mem_agents_mb, mem_rest_mb, swap_used_mb, swap_ins, swap_outs, compressed_mb,
    disk_read_kb, disk_write_kb, disk_free_pct'
  host_sql "create table old as select $old from readings; drop table readings; alter table old rename to readings;" >/dev/null
  out=$(report 1d)
  verdict_is "$out" "$(upgrade_verdict memory 22.0% '2h 46m' 'CPU 12.0%, disk 0.0%')" 'did not count readings with no power state as on power'
}

# CPU, memory and disk each at their limit for under 10% of the agents' time
# on the host: no upgrade is needed, with the three shares. A reading whose
# agent was not on the host, and one with no split, count for none of it,
# though at their limit.
report_says_no_upgrade_is_needed() {
  report_demo
  verdict_readings
  readings_set 1 5 'cpu_busy = 95'
  readings_set 6 14 'mem_pressure = 4'
  readings_set 15 16 'disk_free_pct = 3'
  local out want
  want=$(none_verdict '2h 46m' 'CPU 5.0%, memory 9.0%, disk 2.0%')
  out=$(report 1d)
  verdict_is "$out" "$want" 'did not say no upgrade is needed'
  host_secs_set 20 0
  host_secs_set 21 200
  readings_set 20 20 'cpu_busy = 95, mem_pressure = 4, disk_free_pct = 3'
  reading $((NOW - 20000)) 100 95 4 3
  out=$(report 1d)
  verdict_is "$out" "$want" 'counted time at the limit when the agents were not on the host'
}

# --- the network ------------------------------------------------------------

# The line that says the network may be the cause: $1 of the $2 waits on the
# model in the period were slow, over twice the median of $3.
network_line() {
  local waits="$2 waits" were=were
  [ "$2" != 1 ] || waits='1 wait'
  [ "$1" != 1 ] || were=was
  printf 'The network may be the cause: %s of %s on the model %s slow (over twice the median of %s) while CPU, memory and disk were below their limit.\n' \
    "$1" "$waits" "$were" "$3"
}
# The verdict that the network was the limit: $1 of the $2 waits on the
# model were slow, over twice the median of $3, and CPU, memory and disk
# were each at their limit for under 10% of the agents' $4 on the host, $5.
network_verdict() {
  printf "Verdict: the network was the limit: %s of the %s waits on the model were slow (over twice the median of %s) while CPU, memory and disk were below their limit, and each was at its limit for under 10%% of the agents' %s on the host (%s).\n" \
    "$1" "$2" "$3" "$4" "$5"
}
# Fail when the report $1 says the network may be the cause, saying $2.
no_network_line() {
  case $1 in *'The network may be the cause'*) fail "$2: $(printf '%s\n' "$1" | grep 'The network may be the cause')" ;; esac
}

# 10 readings of 10 seconds, to NOW, each below its limit for CPU, memory
# and disk. 10 waits on the model of 2 seconds, one of exactly twice that,
# and three of 5 seconds, all in the readings, and one more of 5 seconds in
# the period with no reading over it: the median of the 15 is 2 seconds,
# and the four of 5 are slow, but the one with no reading over it does not
# count, though it is one of the period's waits. The line comes after where
# the steps' time went, between blank lines, before the verdict. Then 20
# waits of 1 second, two hours before, outside the period: the median of
# every wait is 1 second, and the wait of 4 seconds is slow too.
report_says_the_network_may_be_the_cause() {
  report_demo
  local i out
  for i in 1 2 3 4 5 6 7 8 9 10; do reading $((NOW - 100 + 10 * i)) 10 50 1 50; done
  for i in 1 2 3 4 5 6 7 8 9 10; do wait_at $((NOW - 95 + 5 * i)) 2; done
  wait_at $((NOW - 40)) 4
  wait_at $((NOW - 30)) 5; wait_at $((NOW - 20)) 5; wait_at $((NOW - 10)) 5
  wait_at $((NOW - 1000)) 5
  out=$(report 1h)
  [ "$(printf '%s\n' "$out" | tail -n 4 | head -n 3)" = "$(printf '\n%s\n' "$(network_line 3 15 2.0s)")" ] ||
    fail "did not say the network may be the cause, between blank lines before the verdict: $(printf '%s\n' "$out" | tail -n 4)"
  case $out in *"$SPLIT_HEAD"*'The network may be the cause'*'Verdict: '*) ;;
    *) fail "the network line is not between where the steps' time went and the verdict: $out" ;; esac
  for i in $(seq 1 20); do wait_at $((NOW - 7200 + 10 * i)) 1; done
  out=$(report 1h)
  has_line "$out" "$(network_line 4 15 1.0s)"
}

# Readings to NOW, with the CPU at its limit in one, memory in another and
# the disk in a third. A slow wait in each of those readings, and one that
# spans a reading below the limit and the one with memory at it, do not
# count, so the report does not say the network may be the cause. A slow
# wait that starts as the reading with the CPU at its limit ends counts.
report_leaves_out_slow_waits_while_at_the_limit() {
  report_demo
  local i out
  for i in 1 2 3 4 5 6 7 8 9 10; do reading $((NOW - 100 + 10 * i)) 10 50 1 50; done
  host_sql "update readings set cpu_busy = 90 where at = $((NOW - 60));
    update readings set mem_pressure = 2 where at = $((NOW - 40));
    update readings set disk_free_pct = 9.9 where at = $((NOW - 20));" >/dev/null
  for i in 1 2 3 4 5 6 7 8 9 10; do wait_at $((NOW - 3000 + 10 * i)) 2; done
  wait_at $((NOW - 61)) 5
  wait_at $((NOW - 48)) 5
  wait_at $((NOW - 21)) 5
  out=$(report 1h)
  no_network_line "$out" 'counted slow waits while the host was at its limit'
  wait_at $((NOW - 55)) 5
  out=$(report 1h)
  has_line "$out" "$(network_line 1 14 2.0s)"
}

# A wait on the model in each of verdict_readings' readings, from 10
# seconds into it, of 2 seconds, or of 10 seconds in the readings numbered
# $1 to $2: of the 100, the median is 2 seconds, and those are slow.
verdict_waits() {
  host_sql "delete from model_waits;
    insert into model_waits (card, phase, step, started, ended)
      select card, phase, step, at - 90, at - 90 + case when ($NOW - at) / 100 between 100 - $2 and 100 - $1 then 10 else 2 end
      from splits;" >/dev/null
}

# CPU, memory and disk each below their limit all through, and 12 of the 100
# waits on the model slow: the network was the limit. So it was at exactly
# 10%, and at 9% no upgrade is needed, though the report says the network
# may be the cause. With memory at its limit for 23% of the agents' time on
# the host, memory is named first. A store with no waits on the model gives
# the verdict as it was before them.
report_says_the_limit_was_the_network() {
  report_demo
  verdict_readings
  verdict_waits 50 61
  local out none
  none=$(none_verdict '2h 46m' 'CPU 0.0%, memory 0.0%, disk 0.0%')
  out=$(report 1d)
  verdict_is "$out" "$(network_verdict 12.0% 100 2.0s '2h 46m' 'CPU 0.0%, memory 0.0%, disk 0.0%')" 'did not say the limit was the network'
  has_line "$out" "$(network_line 12 100 2.0s)"
  verdict_waits 50 59
  out=$(report 1d)
  verdict_is "$out" "$(network_verdict 10.0% 100 2.0s '2h 46m' 'CPU 0.0%, memory 0.0%, disk 0.0%')" 'did not say the limit was the network at 10%'
  verdict_waits 50 58
  out=$(report 1d)
  verdict_is "$out" "$none" 'said the limit was the network at 9%'
  has_line "$out" "$(network_line 9 100 2.0s)"
  verdict_waits 50 61
  readings_set 1 23 'mem_pressure = 2'
  out=$(report 1d)
  verdict_is "$out" "$(upgrade_verdict memory 23.0% '2h 46m' 'CPU 0.0%, disk 0.0%')" 'did not name memory before the network'
  has_line "$out" "$(network_line 12 100 2.0s)"
  readings_set 1 23 'mem_pressure = 1'
  host_sql 'drop table model_waits;' >/dev/null
  out=$(report 1d)
  verdict_is "$out" "$none" 'did not give the verdict as before with a store made before the waits on the model'
  no_network_line "$out" 'said the network may be the cause with a store made before the waits on the model'
}

# --- a card's readings, step by step ----------------------------------------

# 2026-11-29 11:00 UTC, an hour before NOW: when these cases' cards start.
BEGAN=$((NOW - 3600))

# A hand-off of the card $2 of demo at the time $1, in seconds since 1970,
# put straight into the store, as handoff_row puts one at the time it runs:
#   handoff_at <at> <card> <step> <status> [<next>]
handoff_at() {
  local db=$HOME/.config/ocnus/ocnus.db
  [ -f "$db" ] || "$E" task handoff demo ZZZ-9 <<< "$BLOCK" >/dev/null || fail "could not make the store"
  sqlite3 -init /dev/null "$db" "insert into handoffs (at, space, card, step, status, next)
    values (strftime('%Y-%m-%dT%H:%M:%SZ', $1, 'unixepoch'), 'demo', '$2', '$3', '$4', nullif('${5:-}', ''));" ||
    fail "could not put a hand-off for $2"
}
# ABC-1's hand-offs from its start at BEGAN to its merge, 16 minutes and 41
# seconds later, each at so many seconds after BEGAN: a question in plan
# that waited 3 minutes, 3 minutes between its approval and `task start`, a
# review step that sent the work back to the build step, and pull requests
# that waited on the human.
card_handoffs() {
  local secs rest
  while read -r secs rest; do
    # shellcheck disable=SC2086
    handoff_at $((BEGAN + secs)) ABC-1 $rest
  done <<'EOF'
0 new done define
65 define done plan
120 plan needs-human
300 plan answered
360 plan done breakdown
420 breakdown done start
600 start done build
700 build done review
760 review done build
800 build done review
840 review done pr
900 pr needs-human
1000 pr answered
1001 pr done merged
EOF
}
# A reading at $1 covering the $2 seconds before it, with the CPU $3% busy,
# $4 MB of memory used and memory pressure $5: 1 normal, 2 warning, 4
# critical. Each is NULL for a figure that was not read.
#   host_reading <at> <secs> <cpu busy> <mem used MB> <mem pressure>
host_reading() {
  host_sql "insert into readings (at, secs, agents, cpu_busy, mem_used_mb, mem_pressure) values ($1, $2, 1, $3, $4, $5);" >/dev/null
}
# $2 readings in a row, 10 seconds each, the first at $1, with normal memory
# pressure. The CPU of the reading numbered i, from 1, is $3% busy, and its
# memory used $4 MB, each a number or SQL that works it out from i: 20.5 and
# 3000 when left out. No case gives the CPU a whole number where it reads
# it back, since a jq before 1.7 prints 20.0 as 20.
#   readings_in_a_row <first at> <count> [<cpu busy> [<mem used MB>]]
readings_in_a_row() {
  host_sql "with recursive r(i) as (select 1 union all select i + 1 from r where i < $2)
    insert into readings (at, secs, agents, cpu_busy, mem_used_mb, mem_pressure)
    select $1 + 10 * (i - 1), 10, 1, ${3:-20.5}, ${4:-3000}, 1 from r;" >/dev/null
}
# The readings of ABC-1's steps as JSON, or of the card $1's; fails when it
# exits non-zero. The line goes to stderr, so that it is not taken for JSON.
card_report() {
  "$E" host report --card demo "${1:-ABC-1}" --json 2>"$TMP/err" ||
    fail "host report --card demo ${1:-ABC-1} --json exited non-zero: $(cat "$TMP/err")" >&2
}
# Fail unless jq's filter $2 gives $3, on one line, for the JSON $1.
json_is() {
  local got
  got=$(printf '%s' "$1" | jq -c "$2" 2>&1)
  [ "$got" = "$3" ] || fail "$2 is $got, not $3, in: $1"
}
# Each step of the JSON $1 on a line, without its points.
steps_of() {
  printf '%s' "$1" | jq -c '.steps[] | [.run, .step, .start, .end, .seconds, .open, .readings, .recorded]' 2>&1
}
# Each point of the step numbered $2, from 0, of the JSON $1, on a line.
points_of() {
  printf '%s' "$1" | jq -c ".steps[$2].points[] | [.start, .end, .seconds, .cpu_busy, .mem_used_mb, .mem_pressure]" 2>&1
}
# Fail unless the steps of the JSON $1 are $2, as steps_of prints them. $3
# says when.
steps_are() {
  [ "$(steps_of "$1")" = "$2" ] || fail "wrong steps $3: $(steps_of "$1"), not $2, in: $1"
}

# Each step runs from the hand-off before its first to its last, as `task
# log` times it, so plan holds its wait on the human, and the time between
# the approval and `task start` is no step's. A reading counts for the part
# of it in the step, and its figures are the whole host's: not those of the
# agents, nor of the card's share.
card_report_gives_each_steps_readings() {
  report_demo
  card_handoffs
  # A reading every 10 seconds from BEGAN, for 16 minutes and 50 seconds.
  readings_in_a_row $((BEGAN + 10)) 101 'i * 0.5 + 0.26' '3000 + i'
  host_sql "update readings set mem_pressure = 2 where at = $((BEGAN + 30));
    update readings set mem_pressure = 4 where at = $((BEGAN + 50));
    update readings set cpu_busy = null, mem_used_mb = null, mem_pressure = null where at = $((BEGAN + 60));
    update readings set cpu_agents = 77.7, cpu_rest = 1.1, mem_agents_mb = 7, mem_rest_mb = 9;
    insert into shares (at, card, phase, step, open, cpu, mem_mb) select at, 'ABC-1', 'build', 'build', 1, 88.8, 8 from readings;" >/dev/null
  local out log want
  out=$(card_report)
  [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] || fail "not one line: $out"
  json_is "$out" '[.space, .card, .recording]' '["demo","ABC-1",true]'
  want='[1,"define","2026-11-29T11:00:00Z","2026-11-29T11:01:05Z",65,false,7,65]
[1,"plan","2026-11-29T11:01:05Z","2026-11-29T11:06:00Z",295,false,30,295]
[1,"breakdown","2026-11-29T11:06:00Z","2026-11-29T11:07:00Z",60,false,6,60]
[1,"build","2026-11-29T11:10:00Z","2026-11-29T11:11:40Z",100,false,10,100]
[1,"review","2026-11-29T11:11:40Z","2026-11-29T11:12:40Z",60,false,6,60]
[1,"build","2026-11-29T11:12:40Z","2026-11-29T11:13:20Z",40,false,4,40]
[1,"review","2026-11-29T11:13:20Z","2026-11-29T11:14:00Z",40,false,4,40]
[1,"pr","2026-11-29T11:14:00Z","2026-11-29T11:16:41Z",161,false,17,161]'
  steps_are "$out" "$want" 'for a merged card'
  # The same spans from `task log --json` alone: a step starts at the `at`
  # of the row before its first and ends at the `at` of its last, and its
  # seconds are its rows' together, its wait's included.
  log=$("$E" task log demo ABC-1 --json 2>&1) || fail "task log --json exited non-zero: $log"
  want=$(printf '%s' "$log" | jq -c '.steps as $r | reduce range(0; $r | length) as $i ([];
    if $r[$i].kind == "start" then .
    elif $i > 0 and $r[$i - 1].step == $r[$i].step
    then .[:-1] + [.[-1] | .end = $r[$i].at | .seconds += ($r[$i].seconds // 0)]
    else . + [{step: $r[$i].step, start: $r[[$i - 1, 0] | max].at, end: $r[$i].at, seconds: ($r[$i].seconds // 0)}] end)' 2>&1)
  json_is "$out" '[.steps[] | {step, start, end, seconds}]' "$want"
  [ "$(printf '%s' "$log" | jq -c '[.steps[] | select(.kind == "wait") | [.step, .seconds]]')" = '[["plan",180],["pr",100]]' ] ||
    fail "task log does not time the waits this case counts on: $log"
  # define's readings, one by one: the last is the 5 seconds of its reading
  # that are in define, and the rest of that reading is plan's first.
  want='["2026-11-29T11:00:00Z","2026-11-29T11:00:10Z",10,0.8,3001,"normal"]
["2026-11-29T11:00:10Z","2026-11-29T11:00:20Z",10,1.3,3002,"normal"]
["2026-11-29T11:00:20Z","2026-11-29T11:00:30Z",10,1.8,3003,"warning"]
["2026-11-29T11:00:30Z","2026-11-29T11:00:40Z",10,2.3,3004,"normal"]
["2026-11-29T11:00:40Z","2026-11-29T11:00:50Z",10,2.8,3005,"critical"]
["2026-11-29T11:00:50Z","2026-11-29T11:01:00Z",10,null,null,null]
["2026-11-29T11:01:00Z","2026-11-29T11:01:05Z",5,3.8,3007,"normal"]'
  [ "$(points_of "$out" 0)" = "$want" ] || fail "wrong points for define: $(points_of "$out" 0)"
  json_is "$out" '.steps[1].points[0] | [.start, .end, .seconds, .cpu_busy, .mem_used_mb, .mem_pressure]' \
    '["2026-11-29T11:01:05Z","2026-11-29T11:01:10Z",5,3.8,3007,"normal"]'
  # A reading taken while plan waited on the human is plan's.
  json_is "$out" '[.steps[1].points[] | select(.end == "2026-11-29T11:03:20Z") | [.start, .seconds, .cpu_busy, .mem_used_mb]]' \
    '[["2026-11-29T11:03:10Z",10,10.3,3020]]'
  # The last second of pr is the first of the reading after its merge.
  json_is "$out" '.steps[7].points[-1] | [.start, .end, .seconds, .cpu_busy, .mem_used_mb, .mem_pressure]' \
    '["2026-11-29T11:16:40Z","2026-11-29T11:16:41Z",1,50.8,3101,"normal"]'
  # Every step's points are its readings, and their seconds its recorded time.
  json_is "$out" '[.steps[] | (.points | length) == .readings and ([.points[].seconds] | add) == .recorded] | all' true
  # No reading between the approval and `task start` is in any step.
  json_is "$out" '[.steps[].points[] | select(.end > "2026-11-29T11:07:00Z" and .end <= "2026-11-29T11:10:00Z")] | length' 0
}

# The step a card is in now runs to now, is marked open, and has its
# readings so far: the step the latest hand-off names as next, when an agent
# runs it, as `task new`'s row names define and `task start`'s the build
# step. A card that is approved and not yet started, or whose step failed,
# is in none.
card_report_gives_the_step_under_way_so_far() {
  report_demo
  # A reading every 10 seconds for the 5 minutes from BEGAN.
  readings_in_a_row $((BEGAN + 10)) 30
  local out define='[1,"define","2026-11-29T11:00:00Z","2026-11-29T11:01:00Z",60,false,6,60]' rest
  handoff_at "$BEGAN" ABC-2 new done define
  steps_are "$(card_report ABC-2)" '[1,"define","2026-11-29T11:00:00Z","2026-11-29T12:00:00Z",3600,true,30,300]' 'with task new alone'
  handoff_at $((BEGAN + 60)) ABC-2 define done plan
  out=$(card_report ABC-2)
  steps_are "$out" "$define
[1,\"plan\",\"2026-11-29T11:01:00Z\",\"2026-11-29T12:00:00Z\",3540,true,24,240]" 'with plan under way'
  json_is "$out" '.steps[1].points | [length, .[0].start, .[-1].end]' '[24,"2026-11-29T11:01:00Z","2026-11-29T11:05:00Z"]'
  # Later, the step has run for longer, and has the readings taken since.
  host_tool 1 date $((NOW + 100))
  host_reading $((NOW + 50)) 10 35.5 3100 2
  out=$(card_report ABC-2)
  steps_are "$out" "$define
[1,\"plan\",\"2026-11-29T11:01:00Z\",\"2026-11-29T12:01:40Z\",3640,true,25,250]" 'with plan under way, 100 seconds later'
  json_is "$out" '.steps[1].points[-1] | [.start, .end, .seconds, .cpu_busy, .mem_used_mb, .mem_pressure]' \
    '["2026-11-29T12:00:40Z","2026-11-29T12:00:50Z",10,35.5,3100,"warning"]'
  host_tool 1 date "$NOW"
  # Approved, and not yet started: `task start` is no step an agent runs.
  handoff_at $((BEGAN + 120)) ABC-2 plan done breakdown
  handoff_at $((BEGAN + 180)) ABC-2 breakdown done start
  rest="$define
[1,\"plan\",\"2026-11-29T11:01:00Z\",\"2026-11-29T11:02:00Z\",60,false,6,60]
[1,\"breakdown\",\"2026-11-29T11:02:00Z\",\"2026-11-29T11:03:00Z\",60,false,6,60]"
  steps_are "$(card_report ABC-2)" "$rest" 'for a card approved and not yet started'
  handoff_at $((BEGAN + 240)) ABC-2 start done build
  steps_are "$(card_report ABC-2)" "$rest
[1,\"build\",\"2026-11-29T11:04:00Z\",\"2026-11-29T12:00:00Z\",3360,true,6,60]" 'with task start alone'
  handoff_at $((BEGAN + 300)) ABC-2 build failed
  rest="$rest
[1,\"build\",\"2026-11-29T11:04:00Z\",\"2026-11-29T11:05:00Z\",60,false,6,60]"
  steps_are "$(card_report ABC-2)" "$rest" 'for a card whose build step failed'
  # `task new` again starts another run of the card, and its define step.
  handoff_at $((BEGAN + 400)) ABC-2 new done define
  steps_are "$(card_report ABC-2)" "$rest
[2,\"define\",\"2026-11-29T11:06:40Z\",\"2026-11-29T12:00:00Z\",3200,true,0,0]" 'for a card started again'
}

# A step whose question still waits runs to now and is open, and so does one
# whose question was answered, until its next hand-off: the time it waited
# on the human is the step's.
card_report_gives_a_step_whose_question_waits() {
  report_demo
  readings_in_a_row $((BEGAN + 10)) 30
  local out define='[1,"define","2026-11-29T11:00:00Z","2026-11-29T11:01:00Z",60,false,6,60]'
  local open="$define
[1,\"plan\",\"2026-11-29T11:01:00Z\",\"2026-11-29T12:00:00Z\",3540,true,24,240]"
  handoff_at "$BEGAN" ABC-3 new done define
  handoff_at $((BEGAN + 60)) ABC-3 define done plan
  handoff_at $((BEGAN + 120)) ABC-3 plan needs-human
  out=$(card_report ABC-3)
  steps_are "$out" "$open" 'with a question waiting'
  # The readings taken since the question are the step's too.
  json_is "$out" '.steps[1].points | [length, .[0].start, .[-1].end]' '[24,"2026-11-29T11:01:00Z","2026-11-29T11:05:00Z"]'
  handoff_at $((BEGAN + 200)) ABC-3 plan answered
  steps_are "$(card_report ABC-3)" "$open" 'with the question answered'
  handoff_at $((BEGAN + 260)) ABC-3 plan done breakdown
  steps_are "$(card_report ABC-3)" "$define
[1,\"plan\",\"2026-11-29T11:01:00Z\",\"2026-11-29T11:04:20Z\",200,false,20,200]
[1,\"breakdown\",\"2026-11-29T11:04:20Z\",\"2026-11-29T12:00:00Z\",3340,true,4,40]" 'once plan handed on'
}

# A card whose pull requests have merged, and whose task is finished, its
# folder gone, still gives its steps and their readings: they come from the
# hand-offs and the readings alone.
card_report_outlives_the_task() {
  report_demo
  card_handoffs
  readings_in_a_row $((BEGAN + 10)) 101
  [ -z "$(ls -A "$P/demo/tasks" 2>/dev/null)" ] || fail "the space has a task: $(ls -A "$P/demo/tasks")"
  local out
  out=$(card_report)
  json_is "$out" '[.steps[] | .step]' '["define","plan","breakdown","build","review","build","review","pr"]'
  json_is "$out" '[.steps[] | .open] | any' false
  json_is "$out" '[.steps[] | .readings]' '[7,30,6,10,6,4,4,17]'
  json_is "$out" '[.steps[] | .points | length]' '[7,30,6,10,6,4,4,17]'
}

# Each point of the step numbered $2, from 0, of the JSON $1 whose figures
# are not the 20.5%, 3000 MB and normal pressure readings_in_a_row gives:
# its number, from 0, and its figures.
odd_points() {
  printf '%s' "$1" | jq -c "[.steps[$2].points | to_entries[]
    | select(.value.cpu_busy != 20.5 or .value.mem_used_mb != 3000 or .value.mem_pressure != \"normal\")
    | [.key, .value.cpu_busy, .value.mem_used_mb, .value.mem_pressure]]" 2>&1
}

# A step of 2 hours and 30 minutes with a reading every 10 seconds, 900 of
# them, comes back as 60 points, each standing for 150 seconds of it and its
# 15 readings: their average CPU and memory, and the worst memory pressure.
card_report_thins_a_long_step_to_60_points() {
  report_demo
  handoff_at $((NOW - 9600)) ABC-4 new done define
  handoff_at $((NOW - 600)) ABC-4 define done plan
  readings_in_a_row $((NOW - 9590)) 900
  local out
  out=$(card_report ABC-4)
  json_is "$out" '.steps[0] | [.step, .seconds, .readings, .recorded, (.points | length)]' '["define",9000,900,9000,60]'
  # Every reading's seconds are in a point: together they are the recorded time.
  json_is "$out" '[.steps[0].points[] | .seconds] | [unique, add]' '[[150],9000]'
  # The points say the part of the step each stands for, one after the other, from the
  # step's start to its end.
  json_is "$out" '.steps[0].points | [.[0].start, .[0].end, .[1].start, .[59].start, .[59].end]' \
    '["2026-11-29T09:20:00Z","2026-11-29T09:22:30Z","2026-11-29T09:22:30Z","2026-11-29T11:47:30Z","2026-11-29T11:50:00Z"]'
  json_is "$out" '.steps[0].points | [range(1; length) as $i | .[$i].start == .[$i - 1].end] | all' true
  [ "$(odd_points "$out" 0)" = '[]' ] || fail "a point's figures are not its readings': $(odd_points "$out" 0)"
  # One reading in 15 with more CPU and memory, and critical pressure, raises
  # its own point's average, and no other: the 100th is in the 7th part.
  host_sql "update readings set cpu_busy = 95.5, mem_used_mb = 6000, mem_pressure = 4 where at = $((NOW - 8600));
    update readings set mem_pressure = 2 where at = $((NOW - 4600));" >/dev/null
  out=$(card_report ABC-4)
  [ "$(odd_points "$out" 0)" = '[[6,25.5,3200,"critical"],[33,20.5,3000,"warning"]]' ] ||
    fail "one reading did not count toward its own point alone: $(odd_points "$out" 0)"
  json_is "$out" '[.steps[0].points[] | .seconds] | [unique, add]' '[[150],9000]'
  # A figure that some of a point's readings lack is the average of the
  # rest, and one that none of them has is null, not 0: the 11th part has
  # no CPU, and the 14th one reading with no memory.
  host_sql "update readings set cpu_busy = null where at > $((NOW - 8100)) and at <= $((NOW - 7950));
    update readings set mem_used_mb = null where at = $((NOW - 7600));" >/dev/null
  out=$(card_report ABC-4)
  [ "$(odd_points "$out" 0)" = '[[6,25.5,3200,"critical"],[10,null,3000,"normal"],[33,20.5,3000,"warning"]]' ] ||
    fail "a figure no reading in a point had is not null: $(odd_points "$out" 0)"
  json_is "$out" '.steps[0].points[10] | [.start, .end, .seconds]' '["2026-11-29T09:45:00Z","2026-11-29T09:47:30Z",150]'
}

# A step with 60 readings comes back reading by reading, however long it
# ran, and one with 61 as 60 points: a reading that two parts share
# counts toward each for its seconds in it.
card_report_gives_60_readings_one_by_one() {
  report_demo
  handoff_at "$BEGAN" ABC-5 new done define
  handoff_at $((BEGAN + 1200)) ABC-5 define done plan
  handoff_at $((BEGAN + 1810)) ABC-5 plan done breakdown
  # 60 readings in the first 10 of define's 20 minutes, and 61 in plan's 10
  # minutes and 10 seconds, the 7th of them busier.
  readings_in_a_row $((BEGAN + 10)) 60
  readings_in_a_row $((BEGAN + 1210)) 61
  host_sql "update readings set cpu_busy = 86.5 where at = $((BEGAN + 1270));" >/dev/null
  local out
  out=$(card_report ABC-5)
  json_is "$out" '.steps[0] | [.step, .seconds, .readings, .recorded, (.points | length)]' '["define",1200,60,600,60]'
  json_is "$out" '.steps[0].points | [(map(.seconds) | unique), .[0].start, .[59].end]' \
    '[[10],"2026-11-29T11:00:00Z","2026-11-29T11:10:00Z"]'
  json_is "$out" '.steps[1] | [.step, .seconds, .readings, .recorded, (.points | length)]' '["plan",610,61,610,60]'
  json_is "$out" '[.steps[1].points[] | .seconds] | add' 610
  # Each part is a 60th of the 610 seconds, to the second: the 6th is 11
  # seconds, the 6th reading and the first second of the 7th, and the 7th
  # part the other 9 seconds of that reading and the first of the 8th.
  json_is "$out" '[.steps[1].points[5, 6] | [.start, .end, .seconds, .cpu_busy]]' \
    '[["2026-11-29T11:20:50Z","2026-11-29T11:21:01Z",11,26.5],["2026-11-29T11:21:01Z","2026-11-29T11:21:11Z",10,79.9]]'
  json_is "$out" '[.steps[1].points | to_entries[] | select(.value.cpu_busy != 20.5) | .key]' '[5,6]'
}

# Time with no reading has no point, so it is never given as idle or as 0:
# in a step given reading by reading, in one that is thinned, where a
# part with no reading gives no point and one recorded for some of its seconds says for
# how many of its seconds, and in a step with no reading at all.
card_report_gives_no_figures_for_missing_time() {
  report_demo
  handoff_at $((NOW - 7200)) ABC-6 new done define
  handoff_at $((NOW - 6600)) ABC-6 define done plan
  handoff_at $((NOW - 600)) ABC-6 plan done breakdown
  # define's 10 minutes have readings in their first and last 30 seconds.
  readings_in_a_row $((NOW - 7190)) 3
  readings_in_a_row $((NOW - 6620)) 3
  # plan's 100 minutes have them in their first 7 minutes and 30 seconds, and
  # in their last 5 minutes: 75 readings, so its points are parts of 100
  # seconds.
  readings_in_a_row $((NOW - 6590)) 45
  readings_in_a_row $((NOW - 890)) 30
  local out
  out=$(card_report ABC-6)
  json_is "$out" '.steps[0] | [.step, .seconds, .readings, .recorded]' '["define",600,6,60]'
  json_is "$out" '[.steps[0].points[] | .start]' \
    '["2026-11-29T10:00:00Z","2026-11-29T10:00:10Z","2026-11-29T10:00:20Z","2026-11-29T10:09:30Z","2026-11-29T10:09:40Z","2026-11-29T10:09:50Z"]'
  json_is "$out" '.steps[1] | [.step, .seconds, .readings, .recorded]' '["plan",6000,75,750]'
  [ "$(printf '%s' "$out" | jq -c '.steps[1].points[] | [.start, .end, .seconds]')" = '["2026-11-29T10:10:00Z","2026-11-29T10:11:40Z",100]
["2026-11-29T10:11:40Z","2026-11-29T10:13:20Z",100]
["2026-11-29T10:13:20Z","2026-11-29T10:15:00Z",100]
["2026-11-29T10:15:00Z","2026-11-29T10:16:40Z",100]
["2026-11-29T10:16:40Z","2026-11-29T10:18:20Z",50]
["2026-11-29T11:45:00Z","2026-11-29T11:46:40Z",100]
["2026-11-29T11:46:40Z","2026-11-29T11:48:20Z",100]
["2026-11-29T11:48:20Z","2026-11-29T11:50:00Z",100]' ] ||
    fail "a part with no reading has a point, or one recorded for some of its seconds does not say so: $(printf '%s' "$out" | jq -c '.steps[1].points[] | [.start, .end, .seconds]')"
  # Its figures are those of the readings it has: none is brought down by
  # the time with none.
  json_is "$out" '[.steps[0, 1].points[] | [.cpu_busy, .mem_used_mb, .mem_pressure]] | unique' '[[20.5,3000,"normal"]]'
  # breakdown is under way, with no reading yet.
  json_is "$out" '.steps[2] | [.step, .open, .seconds, .readings, .recorded, .points]' '["breakdown",true,600,0,0,[]]'
  json_is "$out" '[.steps[].points[] | select(.seconds == 0 or .cpu_busy == 0 or .mem_used_mb == 0)] | length' 0
}

# With recording off, the JSON says so, and still lists the card's steps,
# each with no readings. So it does with recording on and the readings gone.
# Neither makes the host folder or the readings.
card_report_says_when_recording_is_off() {
  export TZ=UTC
  host_demo
  host_tool 1 date "$NOW"
  card_handoffs
  local out before steps='["define","plan","breakdown","build","review","build","review","pr"]'
  before=$(machine_snapshot)
  out=$(card_report)
  printf '%s' "$out" | jq -e . >/dev/null || fail "not JSON with recording off: $out"
  [ ! -s "$TMP/err" ] || fail "said something on stderr with recording off: $(cat "$TMP/err")"
  json_is "$out" '[.space, .card, .recording]' '["demo","ABC-1",false]'
  json_is "$out" '[.steps[] | .step]' "$steps"
  json_is "$out" '.steps[1] | [.start, .end, .seconds, .open]' '["2026-11-29T11:01:05Z","2026-11-29T11:06:00Z",295,false]'
  json_is "$out" '[.steps[] | [.readings, .recorded, .points]] | unique' '[[0,0,[]]]'
  [ ! -e "$(host_dir)" ] || fail "made the host folder with recording off"
  [ "$(machine_snapshot)" = "$before" ] ||
    fail "changed the machine with recording off: $(diff <(printf '%s\n' "$before") <(machine_snapshot))"
  recording_on
  rm -f "$(host_db)"
  out=$(card_report)
  json_is "$out" '[.space, .card, .recording]' '["demo","ABC-1",true]'
  json_is "$out" '[.steps[] | .step]' "$steps"
  json_is "$out" '[.steps[] | [.readings, .recorded, .points]] | unique' '[[0,0,[]]]'
  [ ! -e "$(host_db)" ] || fail "made the readings with none there"
}

# A card with no hand-offs has no steps: with no store, which it does not
# make, and with a store that holds other cards' alone. A reader finds the
# same keys either way, as from `task log --json`.
card_report_with_no_handoffs_has_no_steps() {
  export TZ=UTC
  host_demo
  host_tool 1 date "$NOW"
  local out none='{"space":"demo","card":"ABC-1","recording":false,"steps":[]}'
  out=$(card_report)
  [ "$out" = "$none" ] || fail "with no store, printed: $out"
  [ ! -e "$HOME/.config/ocnus/ocnus.db" ] || fail "made the hand-off store"
  handoff_at "$BEGAN" ABC-2 new done define
  out=$(card_report)
  [ "$out" = "$none" ] || fail "with no hand-offs for the card, printed: $out"
  # A card ID is taken in lower case too, as the task commands take it.
  out=$("$E" host report --card demo abc-2 --json 2>&1) || fail "exited non-zero for a card in lower case: $out"
  json_is "$out" '[.card, (.steps | length), .steps[0].step]' '["ABC-2",1,"define"]'
  recording_on
  out=$(card_report)
  [ "$out" = '{"space":"demo","card":"ABC-1","recording":true,"steps":[]}' ] || fail "with recording on, printed: $out"
}

# The card form only reads. After it has given a merged card's steps, and a
# step under way that it thins, nothing on the machine has changed, the
# hand-offs and the readings included, and herdr-core was asked nothing.
card_report_changes_nothing() {
  report_demo
  card_handoffs
  # ABC-4's define step is under way, 2 hours and 40 minutes long, with
  # readings for all but its last 10 minutes: 60 parts of 160 seconds,
  # the last 3 of them with no reading.
  handoff_at $((NOW - 9600)) ABC-4 new done define
  readings_in_a_row $((NOW - 9590)) 900
  : > "$TMP/hc-calls.log"
  local before out
  before=$(machine_snapshot)
  out=$(card_report)
  json_is "$out" '[.steps[] | .readings]' '[7,30,6,10,6,4,4,17]'
  out=$(card_report ABC-4)
  json_is "$out" '.steps[0] | [.step, .open, .seconds, .readings, .recorded, (.points | length)]' '["define",true,9600,900,9000,57]'
  [ "$(machine_snapshot)" = "$before" ] ||
    fail "the card form changed the machine: $(diff <(printf '%s\n' "$before") <(machine_snapshot))"
  [ -z "$(hc_calls)" ] || fail "asked herdr-core something: $(hc_calls)"
}

# Fail unless `host report` with the arguments after $1 exits 1, prints
# nothing on stdout, and says on stderr what was wrong: words that match $1,
# a pattern as `case` reads one.
#   card_refused <pattern> <argument>...
card_refused() {
  local want=$1 out code=0
  shift
  out=$("$E" host report "$@" 2>"$TMP/err") || code=$?
  [ "$code" = 1 ] || fail "host report $* exited $code, not 1: $(cat "$TMP/err")"
  [ -z "$out" ] || fail "host report $* printed on stdout: $out"
  # shellcheck disable=SC2254
  case $(cat "$TMP/err") in
    $want) ;;
    *) fail "host report $* did not say what was wrong, as in $want: $(cat "$TMP/err")" ;;
  esac
}

# A request the card form cannot make sense of is refused, with exit 1, a
# message on stderr that says what was wrong, and nothing on stdout, so that
# a program never reads words as JSON. Nothing on the machine changes.
card_report_refuses_what_it_cannot_read() {
  report_demo
  card_handoffs
  readings_in_a_row $((BEGAN + 10)) 30
  local before store=$HOME/.config/ocnus/ocnus.db
  before=$(machine_snapshot)
  # --card without a space and a card.
  card_refused '*--card takes a space and a card*' --card
  card_refused '*--card takes a space and a card*' --card --json
  card_refused '*--card takes a space and a card*' --card demo
  card_refused '*--card takes a space and a card*' --card demo --json
  card_refused '*--card takes a space and a card*' --json --card demo
  # --card without --json, and --json without --card.
  card_refused '*--card needs --json*' --card demo ABC-1
  card_refused '*--json needs --card*' --json
  card_refused '*--json needs --card*' 7d --json
  card_refused '*--json needs --card*' --json 2026-11-29
  # A period beside them, or any other word, and either of them twice.
  card_refused "*'7d' does not go with --card*" 7d --card demo ABC-1 --json
  card_refused "*'7d' does not go with --card*" --card demo ABC-1 --json 7d
  card_refused "*'2026-11-01..2026-11-29' does not go with --card*" --card demo ABC-1 2026-11-01..2026-11-29 --json
  card_refused "*'--from' does not go with --card*" --card demo ABC-1 --json --from
  card_refused '*--card is given once*' --card demo ABC-1 --card demo ABC-2 --json
  card_refused '*--json is given once*' --card demo ABC-1 --json --json
  # A space that does not exist, and a card that is not a card ID.
  card_refused "*no ocnus space called 'nope'*" --card nope ABC-1 --json
  card_refused "*no ocnus space called 'Demo'*" --card Demo ABC-1 --json
  card_refused "*'ABC' is not a card ID*" --card demo ABC --json
  card_refused "*'7d' is not a card ID*" --card demo 7d --json
  card_refused "*is not a card ID*" --card demo "ABC-1' or '1' = '1" --json
  # Each message names the form.
  card_refused '*ocnus host report --card <space> <card> --json*' --card demo
  card_refused '*ocnus host report --card <space> <card> --json*' --json
  card_refused '*ocnus host report --card <space> <card> --json*' --card demo ABC-1
  # sqlite3 is not there to read the stores with.
  OCNUS_SQLITE=no-such-sqlite3 card_refused '*no-such-sqlite3 is not installed*' --card demo ABC-1 --json
  [ "$(machine_snapshot)" = "$before" ] ||
    fail "a refused request changed the machine: $(diff <(printf '%s\n' "$before") <(machine_snapshot))"

  # A store that cannot be read is an error, not a card with no readings or
  # no steps. The readings first: a file that is no database, then a
  # database whose readings are not the recorder's.
  cp "$(host_db)" "$TMP/readings.db"
  printf 'not a database\n' > "$(host_db)"
  before=$(machine_snapshot)
  card_refused "*could not read the readings in $(host_db)*" --card demo ABC-1 --json
  rm -f "$(host_db)"
  sqlite3 -init /dev/null "$(host_db)" 'create table readings (at integer, secs integer, cpu_busy real);' ||
    fail "could not make readings of another shape"
  card_refused "*could not read the readings in $(host_db)*" --card demo ABC-1 --json
  cp "$TMP/readings.db" "$(host_db)"
  card_report >/dev/null
  # Then the hand-offs, with the readings as they were.
  printf 'not a database\n' > "$store"
  before=$(machine_snapshot)
  card_refused "*could not read the hand-offs in $store*" --card demo ABC-1 --json
  [ "$(machine_snapshot)" = "$before" ] ||
    fail "a store it could not read was changed: $(diff <(printf '%s\n' "$before") <(machine_snapshot))"
}

# The keys that the table numbered $1, from 1, of those headed Key names, in
# the section of a README kept in $TMP/section: each word in backticks in a
# row's first cell, sorted, with a space after each.
doc_keys() {
  awk -v want="$1" '
    /^ *[|] Key [|]/ { n++; on = 1; next }
    on && !/^ *[|]/ { on = 0 }
    on && n == want && !/^ *[|]-/ { split($0, cell, "|"); print cell[2] }' "$TMP/section" |
    grep -o '`[a-z_]*`' | tr -d '`' | LC_ALL=C sort | tr '\n' ' '
}

# `ocnus help` and both READMEs' sections on recording the host give the
# form that asks for a card's readings, and so does the usage a wrong `host`
# command gets. The section of herdr/README.md has a table for the top of
# the JSON, one for a step and one for a point, and each names every key the
# JSON has there, and no other: the keys are read from the JSON itself, so
# one added later is found missing. The case's copy of the repo has no
# READMEs, so they are read where the tests run from.
card_report_is_in_the_help_and_the_readmes() {
  report_demo
  card_handoffs
  readings_in_a_row $((BEGAN + 10)) 101
  local form='ocnus host report --card <space> <card> --json' f out level filter want got
  "$E" help >"$TMP/help" 2>&1 || fail "help exited non-zero"
  grep -qF -- "$form" "$TMP/help" || fail "ocnus help does not give the form: $form"
  out=$("$E" host nonsense 2>&1) && fail "host nonsense exited zero"
  case $out in *'report --card <space> <card> --json'*) ;; *) fail "the usage of host does not name the form: $out" ;; esac
  for f in README.md herdr/README.md; do
    [ -f "$ROOT/$f" ] || { fail "there is no $f"; continue; }
    awk '/^## / { on = ($0 == "## Recording the host") } on' "$ROOT/$f" > "$TMP/section"
    [ -s "$TMP/section" ] || fail "$f has no section called Recording the host"
    grep -qF -- "$form" "$TMP/section" || fail "$f's Recording the host does not give the form: $form"
  done
  # $TMP/section is herdr/README.md's from here on.
  grep -F -A 3 'In a worktree' "$TMP/section" | grep -qF -- 'host report --card' ||
    fail "herdr/README.md's In a worktree line does not name the card form"
  out=$(card_report)
  level=0
  for filter in 'keys' '[.steps[] | keys[]] | unique' '[.steps[].points[] | keys[]] | unique'; do
    level=$((level + 1))
    want=$(printf '%s' "$out" | jq -r "$filter | .[]" 2>&1 | LC_ALL=C sort | tr '\n' ' ')
    got=$(doc_keys "$level")
    [ -n "$want" ] || fail "the JSON has no keys at level $level: $out"
    [ "$got" = "$want" ] ||
      fail "herdr/README.md's table $level of the card form's keys names '$got', and the JSON has '$want'"
  done
}

CASES="host_on_makes_the_store_and_wakes_the_recorder host_off_stops_the_recorder_and_deletes_every_reading
host_on_when_on host_off_when_off host_on_refuses_another_os host_says_whether_recording_is_on
host_on_leaves_nothing_to_start_with_the_machine
recorder_reads_every_10_seconds_while_an_agent_is_open recorder_reads_the_host recorder_reads_a_mac_without_core_types
recorder_keeps_a_reading_when_a_tool_fails recorder_exits_with_no_agent_open recorder_counts_a_tab_with_only_its_shell_as_closed
recorder_stops_when_the_folder_goes recorder_stops_on_a_hangup recorder_starts_again_after_the_host_slept
recorder_keeps_the_agents_apart recorder_counts_a_new_process_under_an_agent recorder_counts_an_exited_process_once
recorder_stops_counting_a_process_launchd_takes_over recorder_counts_a_tab_that_starts_again_once
recorder_leaves_the_agents_cpu_out_when_osascript_fails recorder_keeps_the_rest_at_zero_or_more
recorder_ties_each_agent_to_its_card_phase_and_step recorder_counts_what_an_agent_ran_as_its_own
recorder_leaves_out_a_step_outside_the_agents_phase recorder_leaves_out_a_label_that_is_not_a_card
recorder_counts_the_agents_working_and_waiting recorder_counts_an_agent_with_no_status_as_waiting recorder_asks_hc_no_more_than_before
recorder_names_the_test_runs_going recorder_counts_the_rest_of_a_run_that_ended
recorder_splits_each_agents_time recorder_counts_tools_run_side_by_side_once recorder_counts_a_permission_wait_as_the_rest
recorder_starts_a_continued_session_from_the_rest recorder_records_each_wait_on_the_model
recorder_reads_the_network_and_power recorder_reads_a_wired_host recorder_reads_an_offline_host
recorder_reads_the_host_on_battery_in_low_power_mode_and_hot recorder_adds_the_new_columns_to_an_older_store
history_names_work_only_by_card_phase_step_and_repo host_mark_reads_nothing_of_the_tool_call
recorder_never_asks_for_the_network_name recorder_runs_no_admin_or_network_command recorder_drops_readings_older_than_90_days
tests_run_records_a_test_run tests_run_records_a_run_between_two_readings tests_run_keeps_the_most_memory_it_saw
tests_run_finishes_its_row_when_stopped tests_run_runs_the_command_alone_while_recording_is_off tests_run_records_nothing_outside_a_task
recorder_ends_a_run_whose_process_went tests_run_runs_no_admin_or_network_command tests_run_keeps_a_fingerprint_of_its_command
report_says_how_often_each_was_at_its_limit report_takes_each_kind_of_period report_refuses_a_period_it_cannot_read
report_shows_time_with_no_readings_as_missing report_with_no_readings_says_so report_when_recording_is_off_says_so
report_says_what_recording_cost
report_shows_each_number_of_agents_working report_says_the_host_was_not_the_limit_at_any_number report_leaves_out_readings_from_before
report_says_how_much_slower_test_runs_were report_cannot_tell_yet_with_too_few_runs
report_counts_a_run_at_the_number_working_for_most_of_it report_leaves_out_the_slowdown_in_an_older_store
report_ranks_steps_and_phases report_says_when_no_work_was_recorded report_ranks_test_runs
report_names_the_longest_stretches_at_the_limit report_names_fewer_stretches_when_there_are_fewer
report_says_how_much_of_a_stretch_each_agent_worked
report_says_when_the_host_was_never_at_its_limit report_keeps_a_gap_between_two_stretches
report_splits_where_the_steps_time_went report_says_when_no_step_was_split
report_says_too_little_data_yet report_ends_with_one_verdict report_names_the_resource_to_upgrade_first
report_says_the_limit_was_the_power_state report_says_no_upgrade_is_needed
report_says_the_network_may_be_the_cause report_leaves_out_slow_waits_while_at_the_limit report_says_the_limit_was_the_network
card_report_gives_each_steps_readings card_report_gives_the_step_under_way_so_far card_report_gives_a_step_whose_question_waits
card_report_outlives_the_task card_report_thins_a_long_step_to_60_points card_report_gives_60_readings_one_by_one
card_report_gives_no_figures_for_missing_time card_report_says_when_recording_is_off card_report_with_no_handoffs_has_no_steps
card_report_changes_nothing card_report_refuses_what_it_cannot_read card_report_is_in_the_help_and_the_readmes"
