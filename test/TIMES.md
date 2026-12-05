# Where a test run's time goes

A whole run of ocnus's tests takes a slot for each processor, yet leaves the
CPU mostly idle. This report measures where a run's time goes and what would
make it finish sooner (LAB-246). It changes nothing a run does: each change it
recommends goes on a card of its own.

Every number here was taken on one Mac on 5 December 2026, from commit
`ba02dba`. Each run has a name, such as M1, and
[How the numbers were taken](#how-the-numbers-were-taken) gives each run's
command, when it went, what else was going and what the probe printed, with
the scripts that took the numbers.

## The short answer

- **A whole run alone took 355 s (M1), and its cases spent 83% of that time
  waiting for macOS to check a program.** macOS checks each program file the
  first time it is run, and the program waits until the check is done. Each
  case runs its own copy of `cli/ocnus` and stand-ins written for it alone,
  such as `herdr-app`, `hc` and `curl`, so each case's programs are new to
  macOS: about 3 for each case, 2,554 or more in the run.
- **macOS checks about 8 programs a second, however many are waiting.** While
  M1 went, `XprotectService` used 0.8 of a processor, and 8.8 programs were
  waiting for it on average. At 8 a second, a run's checks take about as long
  as the whole run: the check sets the pace, and the processors sat 63% idle.
- **Running more cases at a time does not help.** At 15 and 20 cases at a
  time, whole runs took 340 to 359 s, as at 10.
- **Nor does a second run sharing the processors.** Two runs of the `task`
  area at once took 227 s each, against 117 s for one alone: the check went
  no faster, and each run's cases spent half their time waiting for a slot.
- **Sleeps, polls and timeouts come to under 1% of a run alone, and waiting
  for a slot to nothing.** Starting processes such as `bash`, `jq` and
  `sqlite3` comes to about 6%.
- **Checking each program once a run, not once a case, takes two thirds off a
  run.** A throwaway patch that gives each case a hard link to the run's one
  copy of each program ran the whole suite in 117 s and 114 s, every case
  passing. With it, the processors are what a run waits for.

The [recommendation](#recommendation), at the end, gives the changes in order
of the time each would take off a whole run.

## A whole run alone

M1 is a whole run, `npm test`, with no other test run going: 355 s from its
turn in the pool to its last line. All 931 cases passed. J10a and J10b, two
more runs alone at 10 cases at a time, as M1 was, took 342 s and 340 s.

While M1 went, the processors were 19.1% user, 17.7% sys and 63.2% idle
(`iostat`, the whole machine, each second of the run). Of the 3,530
processor-seconds the machine had meanwhile, the run's cases used 451, user
191 and sys 260; macOS's check of new programs 290, nearly all of it in
`XprotectService`; and everything else on the machine, Herdr and the other
cards' agents among it, about 560: the busy share of the 3,530, less the
cases' and the check's (`summary.sh`).

The cases' wall times add up to 3,528 s, ten cases' worth of the run's 355 s:
ten cases were going all through it. Their CPU time is 13% of their wall time.
Each area's cases add up to:

| Area | Cases | Wall (s) | User (s) | Sys (s) | CPU (s) | CPU share of wall |
|---|--:|--:|--:|--:|--:|--:|
| `install` | 64 | 266.0 | 9.3 | 13.3 | 22.6 | 8% |
| `space` | 60 | 140.9 | 4.5 | 5.2 | 9.7 | 7% |
| `task` | 214 | 1222.8 | 74.8 | 97.6 | 172.3 | 14% |
| `skills` | 72 | 6.6 | 1.8 | 3.9 | 5.7 | 86% |
| `handoff` | 109 | 239.9 | 28.3 | 35.1 | 63.4 | 26% |
| `linear` | 168 | 402.0 | 16.6 | 21.5 | 38.1 | 9% |
| `runner` | 31 | 73.4 | 4.4 | 9.2 | 13.6 | 18% |
| `release` | 23 | 8.4 | 1.3 | 2.5 | 3.8 | 46% |
| `guard` | 25 | 106.3 | 14.5 | 24.6 | 39.1 | 37% |
| `after-merge` | 13 | 25.1 | 4.0 | 9.6 | 13.6 | 54% |
| `profile` | 46 | 132.6 | 10.1 | 11.0 | 21.1 | 16% |
| `host` | 88 | 884.7 | 18.7 | 23.8 | 42.5 | 5% |
| `usage` | 12 | 17.4 | 1.5 | 1.4 | 3.0 | 17% |
| `memory` | 6 | 2.2 | 1.3 | 0.8 | 2.1 | 95% |
| **All** | **931** | **3528.3** | **191.1** | **259.5** | **450.7** | **13%** |

The areas whose cases run none of the programs they write, `skills` and
`memory`, spend most of their time on a processor; `host`, `space`, `install`
and `linear` spend under a tenth. 18 of the 20 slowest cases are the `host`
area's cases for its recorder, each about 17 s with under a second of CPU:

| Case | Area | Wall (s) | User (s) | Sys (s) |
|---|---|--:|--:|--:|
| `history_names_work_only_by_card_phase_step_and_repo` | host | 21.99 | 0.44 | 0.61 |
| `task_merges_finishes_the_task` | task | 19.79 | 3.17 | 3.99 |
| `recorder_ends_a_run_whose_process_went` | host | 18.23 | 0.24 | 0.32 |
| `recorder_runs_no_admin_or_network_command` | host | 17.95 | 0.33 | 0.50 |
| `recorder_reads_the_host_on_battery_in_low_power_mode_and_hot` | host | 17.50 | 0.19 | 0.26 |
| `recorder_adds_the_new_columns_to_an_older_store` | host | 17.43 | 0.27 | 0.37 |
| `recorder_splits_each_agents_time` | host | 17.31 | 0.42 | 0.62 |
| `recorder_records_each_wait_on_the_model` | host | 17.14 | 0.41 | 0.59 |
| `recorder_keeps_a_reading_when_a_tool_fails` | host | 17.13 | 0.22 | 0.28 |
| `recorder_starts_again_after_the_host_slept` | host | 17.11 | 0.27 | 0.36 |
| `recorder_counts_an_agent_with_no_status_as_waiting` | host | 17.10 | 0.34 | 0.50 |
| `recorder_reads_every_10_seconds_while_an_agent_is_open` | host | 17.05 | 0.28 | 0.39 |
| `recorder_stops_counting_a_process_launchd_takes_over` | host | 16.99 | 0.23 | 0.31 |
| `recorder_stops_when_the_folder_goes` | host | 16.98 | 0.18 | 0.23 |
| `recorder_counts_the_rest_of_a_run_that_ended` | host | 16.98 | 0.36 | 0.51 |
| `recorder_stops_on_a_hangup` | host | 16.95 | 0.22 | 0.29 |
| `recorder_leaves_out_a_label_that_is_not_a_card` | host | 16.94 | 0.30 | 0.39 |
| `recorder_reads_a_mac_without_core_types` | host | 16.91 | 0.23 | 0.31 |
| `recorder_reads_a_wired_host` | host | 16.91 | 0.23 | 0.34 |
| `recorder_asks_hc_no_more_than_before` | host | 16.88 | 0.33 | 0.47 |

## Where the time goes

While M1 went, `sample.sh` listed every process under the run once a second:
344 samples, one every 1.03 s, each with 10.0 of the run's workers going.
`classify.awk` puts each worker, in each sample, in the first of these that
applies to it: no case going; a program of its case waiting on the check; a
`sleep` going; a process running; waiting on something else. A class's
samples, times the 1.03 s between them, are its worker-seconds. The run had
3,544 worker-seconds in all, ten workers for its 355 s, so a cause's
worker-seconds divided by ten are about the seconds it added to the run.

| Cause | Worker-seconds | Share of the run | Seconds of the run's 355 | How it was taken |
|---|--:|--:|--:|---|
| Waiting for macOS to check a new program | 2,954 | 83.3% | 295 | Samples: a process of the case is `/usr/bin/env <interpreter> <program>`, which is how a script shows while macOS checks it |
| Running on a processor | 397 | 11.2% | 40 | Samples: a process of the case is running (`R`) |
| Starting processes, such as `bash`, `jq` and `sqlite3` | 199 | 5.6% | 20 | Worked out: the counting run's starts of each program, times what one start of it costs on a quiet machine (`startcost.sh`); most of it is inside the row above |
| Sleeping or polling | 14 | 0.4% | 1 | Samples: a process of the case is `sleep`, less the timeouts below |
| Timeouts and fixed waits | 10 | 0.3% | 1 | Worked out from the tests' code: the waits that run their full length in a run that passes |
| Waiting for a slot, alone | 0 | 0% | 0 | The slot-wait patch, in TA: the 214 cases of `task` alone waited 0.3 s in all (`heldsum.sh`) |
| Waiting for a slot, with a second run sharing | 1,103 and 1,108 | 50% | 113 of each run's 227 | The slot-wait patch, in TP1 and TP2, two runs of `task` at once: their workers' waits, and the share of their samples with no case going (`heldsum.sh`) |
| A worker starting and ending | 28 | 0.8% | 3 | Samples: the worker has no case going |
| Not accounted for | 142 | 4.0% | 14 | Samples: no process of the case is running, sleeping or waiting on the check |

The rows of M1's samples add up to its 3,544 worker-seconds. Starting
processes is worked out another way and overlaps them, and the wait for a
slot with a second run sharing is from TP1 and TP2, not M1.

### macOS's check of new programs

macOS checks a program file the first time it is run: the process that runs
it waits until `XprotectService` has looked at the file. A copy of a program
already checked is a new file and is checked again; a hard link to it is not.
`probe.sh` shows this on its own, away from any test run: on a quiet machine,
20 new scripts took 3.5 s to run the first time and 0.05 s the second; 20
copies of one already run took 2.8 s, and 20 hard links to it 0.07 s.

The cases run a great many new programs, because each case makes its own:
`setup` in `test/helpers.sh` copies `cli/ocnus` into the case's folder and
writes stand-ins for `herdr-app` and `launchctl` there, and other helpers
write more, such as `hc`, `curl` and the `host` area's stand-ins for the
commands the recorder reads the host with. Every one is a file of the case's
own, made new for it, so every case's programs are checked again. Of M1's
worker-seconds waiting on the check, these programs had the most:

| Program | Worker-seconds waiting on its check | Written by |
|---|--:|---|
| `cli/ocnus` | 793 | `setup`, a copy for each case |
| `herdr-app` | 409 | `setup`, and `herdr_as` |
| `hc` | 396 | `stub_core` and `stub_hc_status` |
| `curl` | 339 | `stub_linear` |
| `launchctl` | 230 | `stub_launchctl`, from `setup` |
| `uname`, `date`, `sleep`, `ioreg`, `ps`, `vm_stat`, `scutil`, `pmset`, `df`, `sysctl`, `osascript`, `nettop`, `netstat` | 34 to 91 each, 607 in all | `stub_host`, for the `host` area |
| `test/run.sh`, `just`, `gh`, `claude` and others | 180 in all | the `runner` area's copies of the runner, `stub_just`, `stub_gh` and others |

The check goes at about 8 programs a second, however many wait for it. In
M1's 355 s it checked 2,891 programs, 8.1 a second, with 8.8 waiting on
average, and each waited 1.1 s on average (`summary.sh`), against 0.15 s on
a quiet machine, in the held turn's half minute with no test run going
(`heldsum.sh`). At least 2,554 of them were the run's own, about 3 a case:
that many of its cases' programs were seen waiting in the samples
(`checked.awk`), and a check shorter than a second can fall between two
samples. The rest were the other work on the machine, which had about 2
programs a second checked while no test run went, 1.7 in that half minute.
`XprotectService` spent 0.097 s of CPU on each, 281 s in all, 0.8 of a
processor through the whole run. The `task` area alone had 7.8 programs a
second checked, and two runs of it at once 7.7 a second between them
(`heldsum.sh`). So a run takes about as long as its programs take to check
at 8 a second: M1's 2,891 take 361 s, and M1 took 355 s; the 912 while
`task` went alone take 114 s, and it took 117 s. Running more cases at a
time, or sharing with a second run, gives the check more programs at once,
not more speed.

That is also why the slowest cases are slow. Each of the recorder's cases in
the `host` area runs, one after another, up to 15 new programs: its
`cli/ocnus`, `hc`, and 13 stand-ins for the commands the recorder reads the
host with. Of the 18 among the 20 slowest, 15 were seen waiting on the check
for all 15 in M1's samples, and the other three for 12 or 14, since a check
can fall between two samples (`waited.awk`). 15 checks at 1.1 s each are
17 s; each case's CPU time is under a second.

### Running on a processor, and starting processes

In 11.2% of the samples, 397 worker-seconds, a case had a process running.
The cases' own CPU time, from the times file, is 451 s: user 191 s and sys
260 s.

Much of that is starting processes. C1, the counting run, is a whole run in
which a wrapper in front of each common program notes the program, then runs
it. Its cases started 110,087 of them, 118 a case. Each start costs what
`starts.sh` measured on a quiet machine: 1.1 ms for a program such as
`mkdir`, 1.3 ms for `sed`, `awk`, `grep` or `cat`, 2.1 ms for `sqlite3`,
2.7 ms for `jq`, 2.7 ms for a `bash` script started through
`#!/usr/bin/env bash`, and 6.4 ms for `git`, whose `/usr/bin/git` is a shim
that finds the real git, which takes 2.7 ms by itself (`gitshim.sh`). Worked
out that way, the cases spent 199 worker-seconds starting programs, about
20 s of the run (`startcost.sh`):

| Program | Starts | A case | Each (ms) | Worker-seconds |
|---|--:|--:|--:|--:|
| `jq` | 14,949 | 16.1 | 2.65 | 39.6 |
| `bash`, a script | 11,824 | 12.7 | 2.67 | 31.6 |
| `git` | 4,857 | 5.2 | 6.43 | 31.2 |
| `cat` | 13,398 | 14.4 | 1.30 | 17.5 |
| `sqlite3` | 5,012 | 5.4 | 2.06 | 10.3 |
| `sed` | 7,942 | 8.5 | 1.30 | 10.3 |
| `mkdir` | 7,575 | 8.1 | 1.10 | 8.3 |
| `cksum` | 6,105 | 6.6 | 1.10 | 6.7 |
| `readlink` | 5,348 | 5.7 | 1.10 | 5.9 |
| `env` | 4,812 | 5.2 | 1.10 | 5.3 |
| `dirname` | 4,743 | 5.1 | 1.10 | 5.2 |
| `ln` | 4,556 | 4.9 | 1.10 | 5.0 |
| 22 others | 18,966 | 20.4 | 1.10 to 2.34 | 22.2 |
| **All** | **110,087** | **118.2** | | **199.1** |

A `bash` start is a script's, such as a stand-in or the case's `cli/ocnus`,
and costs more when the script is long: a start of `cli/ocnus`, which reads
all of `cli/lib/` first, used 23 ms more CPU than a script that does nothing
(`clistart.sh`). Most `cksum` starts, and some `readlink` ones, are the tests'
`machine_snapshot`, which starts one for each file under a case's home.
Programs started by their full path, and subshells and command substitutions,
which start no program, are not in this count.

### Sleeping, polling and timeouts

In 0.7% of the samples, 24 worker-seconds, a case had a `sleep` going and no
program waiting on the check. Nearly all are in the `runner` area, whose
cases start runs of their own and poll them. They are of two kinds:

- **Polls**, which end as soon as what they wait for happens: the loops of
  the runs the `runner` cases start, which look for a free slot every 0.2 s
  and for a case's end every 0.05 s; the `runner` cases' own `within` and
  `there`, every 0.1 s; the CLI's wait for a lock on Claude Code's state,
  every 0.1 s; and `ocnus tests run`'s watch on its run, every second. The
  measured run's own loops are not in these numbers: they run in no case, and
  a case that ends frees its slot at once.
- **Timeouts and fixed waits**, which run their full length in a run that
  passes. Worked out from the tests' code, they come to about 10
  worker-seconds, 1 s of the run:
  - a second in each of `runner_says_where_it_was_stopped`,
    `runner_runs_one_at_a_time_in_the_order_they_started` and
    `runner_waits_its_turn_with_its_own_number`, to show that nothing
    happens meanwhile: 3 s;
  - a one-second case in the run `runner_reports_cases_in_the_order_listed`
    starts, and in each of the two `runner_writes_each_case_times_when_asked`
    starts: 3 s;
  - 0.2 s in each of the 16 `busy` cases in the runs that
    `runner_shares_the_processors_between_runs`,
    `runner_counts_a_run_of_its_own_number_for_the_others` and
    `runner_runs_one_at_a_time_in_the_order_they_started` start, which run
    them one or two at a time: 2 s;
  - a second that `runner_runs_one_at_a_time_when_asked` waits for a meeting
    that cannot happen, 10 tries 0.1 s apart: 1 s;
  - and 0.9 s that `space_new_leaves_claude_state_in_use` waits for a lock it
    never gets, 10 tries with 0.1 s between them.

C1's wrapper for `sleep` noted each one's length: 1,213 sleeps, asking for
122 s in all, 577 of 0.05 s, 544 of 0.1 s, 66 of 0.2 s and 26 of 1 s
(`sleeps.sh`). Most go on beside other work in their case, as a run's polls
do while its cases go, so they add far less to a case than they ask for.

### Waiting for a slot, alone and with a second run sharing

A worker takes a slot in the pool before it starts its case. A run alone
always finds one: the 214 workers of a run of the `task` area alone waited
0.3 s for theirs in all, none more than 0.01 s (the slot-wait patch, in TA;
`heldsum.sh`).
M1's samples show 28 worker-seconds, 0.8%, with no case going, which is
mostly each worker starting and ending.

A second run sharing the processors halves each run's slots. Two runs of
`task` at once, in a pool of their own (TP1 and TP2), each took 227 s,
against 117 s for the area alone, and their workers waited 1,103 s and
1,108 s for a slot, 5.2 s a case on average and up to 107 s, half of all
their samples (`heldsum.sh`). Together they took 227 s for what takes 234 s
one after the other: sharing finished the pair 3% sooner, and each run 94%
later.

### Not accounted for

In 4.0% of the samples, 142 worker-seconds, no process of the case was
running, sleeping or waiting on the check: each was waiting on something
else, such as the disk or a pipe. That is the time this report does not
split further.

## 10, 15 and 20 cases at a time

Each of these is a whole run with `OCNUS_TEST_JOBS` set, alone in the pool:
no other test run went while it did, in any of its samples. M1, with no
setting, ran 10 at a time too, one for each processor, and took 355 s.

| Cases at a time | Run | Wall | Programs waiting for the check, on average | Cases' wall, added up | Cases' CPU |
|--:|---|--:|--:|--:|--:|
| 10 | J10a | 342 s | 8.6 | 3,399 s | 454 s |
| 10 | J10b | 340 s | 8.5 | 3,379 s | 460 s |
| 15 | J15a | 344 s | 13.8 | 5,137 s | 457 s |
| 15 | J15b | 342 s | 13.8 | 5,101 s | 459 s |
| 20 | J20a | 359 s | 19.6 | 7,129 s | 461 s |
| 20 | J20b | 340 s | 18.8 | 6,763 s | 461 s |

**Running more cases than processors does not make a run finish sooner.** At
15 cases at a time a whole run took 342 s and 344 s, and at 20, 340 s and
359 s, against 340 s and 342 s at 10. J20a is the slowest, and it had 44
more programs to check than the others: a trial of this report's counting
patch went while it did. `count-starts.sh` wrote its 44 wrappers and ran
each once, which has macOS check it, from 03:14:04 to 03:15:57 by the times
of the wrappers' files, inside J20a's turn: at 8 a second, about 5 s of the
check's time. The extra cases only wait longer for the check, which went at
8.2 to 8.4 programs a second in all six runs: at 15 cases at a time, 13.8
programs were waiting for it on average, against 8.5 and 8.6 at 10, and the
cases' wall times added up to half as much again, for the same CPU time.

Once each program is checked once a run (below), more cases still would not
help: the processors are then the limit, 96% busy at 10 cases at a time.

## Each program checked once a run

F1 and F2 are whole runs of a checkout with a throwaway patch, `exe-once.sh`,
never committed, that has macOS check each program once a run rather than
once a case. The runner makes a folder for the run's programs. Each program a
case writes into its `bin` folder, and its copies of `cli/ocnus`,
`cli/host-mark` and `test/run.sh`, becomes a hard link to the run's one copy
of that program: the case's folder, wherever it is written into a program,
becomes the folder the program is in, one up, worked out as the program runs.
A program a case writes again gets a file of its own first, so that the write
does not reach the other cases.

| Run | Patch | Wall | Cases passed | User, sys, idle | Cases' CPU | Waiting on the check |
|---|---|--:|--:|---|--:|--:|
| M1 | none | 355 s | 931 | 19.1%, 17.7%, 63.2% | 451 s | 2,954 worker-seconds |
| J10a | none | 342 s | 931 | 17.9%, 17.2%, 64.9% | 454 s | 2,835 worker-seconds |
| F1 | `exe-once.sh` | 117 s | 931 | 32.5%, 63.0%, 4.4% | 758 s | 47 worker-seconds |
| F2 | `exe-once.sh` | 114 s | 931 | 32.4%, 63.3%, 4.2% | 751 s | 53 worker-seconds |

With the patch, macOS checked 134 and 137 programs on the whole machine in
F1's and F2's runs, against 2,891 in M1's. The runs' workers had a process
running in 70% and 69% of their samples, against 11%, and the processors were
96% busy, most of it sys time: they, not the check, are what a run waits for
now. The cases' CPU rose from 451 s to 758 s and 751 s. Part of that is the
patch's own work, which starts 6 to 8 more programs for each program a case
writes, those `exe_once` starts in `exe-once.sh`; part is likely the
processors' being busy, which makes each start cost more. A fix that writes
each program once, in the runner, would leave out the patch's work.

## How the numbers were taken

**The machine:** an Apple M4 with 10 processors, 4 performance and 6
efficiency, and 16 GB of memory, on macOS 26.5.2 (25F84), with bash 3.2.57,
jq 1.8.2, sqlite3 3.51.0, git 2.50.1 (Apple Git-155, from the Command Line
Tools) and perl 5.34.1. Every number was taken on 5 December 2026, between
01:17 and 03:52 EST.

**The commit:** every run is of commit `ba02dba`, the first commit of the pull
request that brings this report, which adds `OCNUS_TEST_TIMES` and changes
nothing else a run does. Each run is of a checkout of it, made with
`git worktree add --detach <folder> ba02dba`; the experiments add a
throwaway patch to theirs, given below and never committed.

**What else was running:** test runs on this machine go one at a time
(`ocnus tests queue`), so each run waited its turn behind other cards' runs,
then had the pool to itself: in every sample taken after its turn came, no
other run was going and no other run held a slot (`alone.sh`). The other
cards' agents went on working meanwhile, about ten Claude Code sessions in
Herdr, as did Herdr and its mods. In the held turn's half minute with no test
run going, the machine started 343 programs a second and macOS checked 1.7
of them a second (`heldsum.sh`). `top` listed the busiest processes in each
run's `.meta` file, as the run was queued and as it ended: `XprotectService`
and `kernel_task` were among the four busiest in all 20 lists, Herdr in 15
and `fseventsd` in 11 (`busiest.sh`).

**The probe:** `probe.sh` times the first and the second run of 20 new
scripts: when the first takes far longer than the second, macOS's check is
on. It was on for every run here. Run on a quiet machine, in the held turn
below, it printed 3.5 s for the first run and 0.05 s for the second. Run
beside a test run, as it was when each run below was queued and at its end,
the first took up to 53 s, since the new scripts wait their turn behind the
run's programs; the second never took more than 0.14 s.

**The runs:** each whole run is `measure.sh <checkout> <name> [<setting>]`,
run in the folder its files go in. It runs `ocnus tests run npm test` in the
checkout, with `OCNUS_TEST_TIMES` set and the setting when there is one, and
writes the probe, the load and the pool's runs into `<name>.meta` before and
after. A run's wall time is from its turn in the pool, in its samples, to
its end, which `measure.sh` notes (`turn.sh`). `summary.sh <name>` gives a
run's numbers, `areas.sh <name>.times` its areas and its 20 slowest cases,
`alone.sh <name>` whether another run went beside it, and `inside.sh <name>`
the probes in it. The runs were queued one or two at a time, each once the
one before it had its turn, so the probe of a run queued behind another went
while that other run did: the "probes in it" below, 40 new programs each,
about 5 s of the check's time.

| Run | Turn to end | Setting, or patch on the checkout | Wall | Cases | Other runs going, of the samples after its turn | Probe when queued; at its end (first run, second run) | Probes in it | Programs checked: the run's own seen waiting, of all on the machine |
|---|---|---|--:|---|---|---|--:|---|
| M1 | 01:31:39 to 01:37:34 | none | 355 s | 931 passed | 0 of 344 | 27.1 s, 0.06 s; 27.0 s, 0.06 s | 1 | 2,554 of 2,891 |
| J10a | 02:28:46 to 02:34:28 | `OCNUS_TEST_JOBS=10` | 342 s | 931 passed | 0 of 331 | 25.6 s, 0.06 s; 26.6 s, 0.05 s | 1 | 2,524 of 2,798 |
| F1 | 02:53:11 to 02:55:08 | `exe-once.sh` | 117 s | 931 passed | 0 of 112 | 27.0 s, 0.05 s; 40.3 s, 0.05 s | 1 | 45 of 134 |
| J15a | 02:55:08 to 03:00:52 | `OCNUS_TEST_JOBS=15` | 344 s | 931 passed | 0 of 333 | 25.7 s, 0.07 s; 26.4 s, 0.05 s | 2 | 2,696 of 2,819 |
| J20a | 03:12:44 to 03:18:43 | `OCNUS_TEST_JOBS=20` | 359 s | 931 passed | 0 of 348 | 3.1 s, 0.10 s; 27.0 s, 0.06 s | 1, and 44 wrappers | 2,703 of 2,939 |
| J10b | 03:20:26 to 03:26:06 | `OCNUS_TEST_JOBS=10` | 340 s | 931 passed | 0 of 329 | 39.8 s, 0.06 s; 40.5 s, 0.05 s | 1 | 2,489 of 2,843 |
| J15b | 03:26:06 to 03:31:48 | `OCNUS_TEST_JOBS=15` | 342 s | 931 passed | 0 of 330 | 49.4 s, 0.09 s; 52.9 s, 0.14 s | 2 | 2,688 of 2,814 |
| J20b | 03:31:49 to 03:37:29 | `OCNUS_TEST_JOBS=20` | 340 s | 931 passed | 0 of 328 | 26.4 s, 0.05 s; 26.2 s, 0.06 s | 2 | 2,702 of 2,815 |
| C1 | 03:43:29 to 03:49:14 | `count-starts.sh`, with `OCNUS_COUNT_WRAP` | 345 s | 931 passed | 0 of 334 | 40.3 s, 0.06 s; 5.1 s, 0.12 s | 0 | 2,280 of 2,743 |
| F2 | 03:49:14 to 03:51:08 | `exe-once.sh` | 114 s | 931 passed | 0 of 109 | 52.7 s, 0.10 s; 26.6 s, 0.05 s | 1 | 48 of 137 |

The held turn, from 02:14:49 to 02:23:13, was one turn in the queue, held
by a run of a single case that waits, so that no other test run went while
it lasted. In it went half a minute of nothing, then the probe and
`starts.sh`, then these runs of the `task` area, in a pool of their own
(`OCNUS_HOME` set to an empty folder), on a checkout with the slot-wait patch,
which times each worker's wait for its slot. The two runs at once in that
pool shared the processors as two runs set to share do. `held.sh` does all of
it, and `heldsum.sh` gives its numbers: each run's turn to end, from its
first and last samples, or from `held.log` for TC, which has none; and what
macOS's check did on the whole machine in the quiet half minute and while
each part went, from the counters `asp.sh` wrote, between the times
`held.log` gives.

| Run | Turn to end | What | Wall | Cases | Programs checked: the run's own seen waiting, of all on the machine |
|---|---|---|--:|---|---|
| TA | 02:15:32 to 02:17:29 | `task` alone | 117 s | 214 passed | 823 of 912 |
| TP1 | 02:17:29 to 02:21:16 | `task`, with TP2 at once | 227 s | 214 passed | 811 of 1,755, between them |
| TP2 | 02:17:29 to 02:21:15 | `task`, with TP1 at once | 226 s | 214 passed | 803 of 1,755, between them |
| TC | 02:21:16 to 02:23:13 | `task`, counting, with `count-starts.sh` | 117 s | 214 passed | 876 on the machine |

**The other instruments:** `starts.sh` and the quiet probe ran in the held
turn, with no test run going. `gitshim.sh` ran at 02:47, beside another
card's test run, and `clistart.sh` at 03:50, beside F2, on a checkout whose
`cli/` is `ba02dba`'s. `clicalls.sh` counts the places in `ba02dba`'s tests
that start the CLI, `waited.awk` reads M1's samples, and `startcost.sh` and
`sleeps.sh` read C1's log of the programs its cases started.

### The instruments

Put these in one folder, make them executable, and run them from the folder
the results should go in. Only the three patches change anything, and only in
the checkout they are given, which should be a throwaway one.

They are the scripts that took the numbers, tidied, and each gives the same
numbers from the files the runs here left, which this repo does not keep.
Those runs had one `asp.sh` going for the whole session, from 01:27 to
03:52, rather than one for each run and one for the held turn, and its log
stands in for each run's `.asp` file and for `held.asp`. The held turn's
parts were run with its two patches on two checkouts, one each, rather than
both on one.

<details>
<summary><code>probe.sh</code>: whether macOS checks new programs, from the first and second runs of 20 new scripts</summary>

```sh
#!/bin/bash
# Times the first and second runs of 20 newly written scripts, then the first
# runs of 20 copies of a script already run, and of 20 hard links to it.
d=$(mktemp -d)
n=20
TIMEFORMAT=%R
for i in $(seq $n); do
  printf '#!/bin/sh\n# %s %s\n' "$d" "$i" > "$d/new$i"
  chmod +x "$d/new$i"
done
first=$( { time for i in $(seq $n); do "$d/new$i"; done; } 2>&1 )
second=$( { time for i in $(seq $n); do "$d/new$i"; done; } 2>&1 )
for i in $(seq $n); do cp "$d/new1" "$d/copy$i"; ln "$d/new1" "$d/link$i"; done
copies=$( { time for i in $(seq $n); do "$d/copy$i"; done; } 2>&1 )
links=$( { time for i in $(seq $n); do "$d/link$i"; done; } 2>&1 )
echo "$n new scripts, first run: ${first} s, second run: ${second} s; $n copies of one already run: ${copies} s; $n hard links to it: ${links} s"
rm -rf "$d"
```

</details>

<details>
<summary><code>measure.sh</code>: one whole run, measured, with the probe before and after</summary>

```sh
#!/bin/bash
# measure.sh <checkout> <name> [<VAR=value>...]: one test run of the checkout,
# `ocnus tests run npm test`, with each VAR=value in its environment, its
# cases' times in <name>.times in the current folder and its output in
# <name>.out. Beside it go sample.sh into <name>.ps, cpu.sh into <name>.cpu
# and asp.sh into <name>.asp. Before it and after it, <name>.meta gets the
# time, the load, the pool's runs, the busiest processes and what probe.sh
# prints.
K=$(cd "$(dirname "$0")" && pwd)
here=$PWD dir=$1 name=$2
shift 2
meta() {
  {
    echo "== $1 $(date '+%Y-%m-%d %H:%M:%S %Z') $(date +%s)"
    uptime
    echo "runs: $(ls "$HOME/.config/ocnus/test-runs/runs" 2>/dev/null | tr '\n' ' ')"
    top -l 2 -s 1 -n 12 -o cpu -stats pid,cpu,time,command | awk '/^PID/ { n++ } n == 2'
    "$K/probe.sh"
  } >> "$here/$name.meta" 2>&1
}
meta before
(cd "$dir" && exec env "$@" OCNUS_TEST_TIMES="$here/$name.times" ocnus tests run npm test) > "$name.out" 2>&1 &
job=$!
"$K/sample.sh" "$job" "$name.ps" &
"$K/cpu.sh" "$job" "$name.cpu" &
"$K/asp.sh" "$job" "$name.asp" &
wait "$job"
echo "exit $?" >> "$name.meta"
meta after
```

</details>

<details>
<summary><code>sample.sh</code>: every process under a run, once a second, with the pool's entries</summary>

```sh
#!/bin/bash
# sample.sh <pid> <file>: once a second while the process <pid> goes, add to
# <file> a line "@ <seconds since 1970> <CPU seconds of XprotectService and
# syspolicyd so far> <the pool's entries>", then a line for each process
# under <pid>: its pid, ppid, state and command.
root=$1 out=$2 pool=$HOME/.config/ocnus/test-runs
while kill -0 "$root" 2>/dev/null; do
  ps -axo pid=,ppid=,stat=,time=,command= | awk -v root="$root" -v now="$(date +%s)" -v pool="$(cd "$pool" 2>/dev/null && ls -d runs/* slots/* 2>/dev/null | tr '\n' ' ')" '
    function secs(t,  a, n) { n = split(t, a, ":"); return n == 2 ? a[1] * 60 + a[2] : a[1] * 3600 + a[2] * 60 + a[3] }
    /XprotectService$/ { xp += secs($4) } / \/usr\/libexec\/syspolicyd$/ { sp += secs($4) }
    { t = $4; $4 = ""; line[$1] = substr($0, 1, 400); kids[$2] = kids[$2] " " $1 }
    END { printf "@ %s %.2f %.2f %s\n", now, xp, sp, pool
          q[1] = root; t = 1
          for (h = 1; h <= t; h++) { n = split(kids[q[h]], c, " "); for (i = 1; i <= n; i++) q[++t] = c[i] }
          for (h = 2; h <= t; h++) print line[q[h]] }' >> "$out"
  sleep 1
done
```

</details>

<details>
<summary><code>cpu.sh</code>: the CPU's split between user, sys and idle, once a second</summary>

```sh
#!/bin/bash
# cpu.sh <pid> <file>: once a second while the process <pid> goes, add a line
# "<seconds since 1970> <user> <sys> <idle>" to <file>: the CPU's split over
# that second, in percent, from iostat. iostat's first line covers the time
# since the machine started, so it is left out.
iostat -n 0 -w 1 | while read -r us sy id rest; do
  kill -0 "$1" 2>/dev/null || exit 0
  case $us in '' | *[!0-9]*) continue ;; esac
  [ -n "${seen:-}" ] || { seen=1; continue; }
  echo "$(date +%s) $us $sy $id"
done >> "$2"
```

</details>

<details>
<summary><code>asp.sh</code>: macOS's counters for its check of new programs, once a second</summary>

```sh
#!/bin/bash
# asp.sh <pid> <file>: once a second while the process <pid> goes, add a line
# to <file>: seconds since 1970, then these counters of macOS's Apple System
# Policy, which checks each program as it starts: the execs it has seen, the
# microseconds execs have spent asleep in it, waiting on the check, and
# working in it, the programs it has added to its cache of those checked,
# and the execs waiting on it right now.
while kill -0 "$1" 2>/dev/null; do
  printf '%s %s\n' "$(date +%s)" "$(sysctl -n security.mac.asp.stats.exec_hook_count \
    security.mac.asp.stats.exec_hook_sleep_time security.mac.asp.stats.exec_hook_work_time \
    security.mac.asp.stats.cache_allocation_count security.mac.asp.stats.pending_evaluation_count | tr '\n' ' ')" >> "$2"
  sleep 1
done
```

</details>

<details>
<summary><code>turn.sh</code>: when a measured run had its turn and when it ended</summary>

```sh
#!/bin/bash
# turn.sh <name>: the run measure.sh ran as <name>, in the folder it wrote
# the run's files in: the pid of its runner, when it had its turn in the pool
# and when it ended, in seconds since 1970. Its turn is the first of its
# samples to show its own entry in the pool, not waiting; its end is the time
# measure.sh noted after it, or else its last sample.
n=$1
pid=$(awk '$(NF - 1) == "bash" && $NF == "test/run.sh" { print $1; exit }' "$n.ps")
[ -n "$pid" ] || pid=$(awk '$(NF - 2) == "bash" && $(NF - 1) == "test/run.sh" { print $1; exit }' "$n.ps")
t0=$(awk -v p="$pid" '/^@ / { for (i = 5; i <= NF; i++) if ($i ~ "^runs/[0-9]+\\." p "\\.(share|jobs)$") { print $2; exit } }' "$n.ps")
t1=$(awk '/^== after / { print $NF }' "$n.meta" 2>/dev/null)
[ -n "$t1" ] || t1=$(awk '/^@ / { t = $2 } END { print t }' "$n.ps")
echo "$pid $t0 $t1"
```

</details>

<details>
<summary><code>checks.sh</code>: what macOS's check did on the whole machine between two times</summary>

```sh
#!/bin/bash
# checks.sh <asp file> <from> <to>: what macOS's check of new programs did on
# the whole machine between two times, in seconds since 1970, from the lines
# asp.sh wrote then: the programs started, and the programs checked, which
# are those added to the check's cache of programs already checked, each in
# all and a second; the seconds programs spent asleep, waiting on the check,
# in all and for each program checked; and how many programs were waiting on
# it, on average.
awk -v a="$2" -v b="$3" '
  $1 >= a && $1 <= b {
    if (t0 == "") { t0 = $1; e0 = $2; s0 = $3; c0 = $5 }
    t1 = $1; e1 = $2; s1 = $3; c1 = $5; p += $6; k++
  }
  END {
    if (k < 2) { print "checks.sh: the file has fewer than two lines between those times" > "/dev/stderr"; exit 1 }
    d = t1 - t0; c = c1 - c0; z = (s1 - s0) / 1e6
    printf "%d s: %d programs started, %.0f a second; %d checked, %.1f a second; %.1f s asleep in the check, %.2f s for each checked; %.1f waiting on it on average\n", d, e1 - e0, (e1 - e0) / d, c, c / d, z, c ? z / c : 0, p / k
  }' "$1"
```

</details>

<details>
<summary><code>summary.sh</code>: a measured run's numbers</summary>

```sh
#!/bin/bash
# summary.sh <name>: in the folder measure.sh wrote the run's files in, the
# run's numbers: when it had its turn and when it ended (turn.sh), its wall
# time, the CPU's split meanwhile and what used the processors' time, what
# macOS's check of new programs did meanwhile (checks.sh), its cases' times
# added up (areas.sh), and what its workers were doing (classify.awk). Run it
# on the machine the run went on, whose processors it counts.
K=$(cd "$(dirname "$0")" && pwd)
n=$1
read -r pid t0 t1 <<< "$("$K/turn.sh" "$n")"
echo "run $n: pid $pid, turn at $t0 ($(date -r "$t0" '+%H:%M:%S')), ended at $t1 ($(date -r "$t1" '+%H:%M:%S')), wall $((t1 - t0)) s"
echo "result: $(tail -n 1 "$n.out")"
# The CPU time XprotectService and syspolicyd used while the run went, and
# its cases', in seconds.
read -r xp sp <<< "$(awk -v a="$t0" -v b="$t1" '/^@ / && $2 >= a && $2 <= b { if (x0 == "") { x0 = $3; y0 = $4 }; x1 = $3; y1 = $4 } END { printf "%.0f %.0f\n", x1 - x0, y1 - y0 }' "$n.ps")"
cases=$(awk '$1 != "-" { s += $2 + $3 } END { printf "%.0f\n", s }' "$n.times")
awk -v a="$t0" -v b="$t1" -v cpus="$(sysctl -n hw.ncpu)" -v cases="$cases" -v xp="$xp" -v sp="$sp" '
  $1 >= a && $1 < b { n++; u += $2; s += $3; i += $4 }
  END {
    if (!n) exit
    printf "CPU while it ran (%d s of iostat): user %.1f%%, sys %.1f%%, idle %.1f%%\n", n, u / n, s / n, i / n
    busy = (u + s) / 100 * cpus
    printf "processor-seconds meanwhile: %d, %d s on %d processors, %.0f of them busy: the cases %d, XprotectService %d and syspolicyd %d, everything else %.0f\n", n * cpus, n, cpus, busy, cases, xp, sp, busy - cases - xp - sp
  }' "$n.cpu"
checks=$("$K/checks.sh" "$n.asp" "$t0" "$t1")
echo "macOS's check, the whole machine: $checks"
awk -v xp="$xp" -v c="$(echo "$checks" | sed -E 's/.*; ([0-9]+) checked,.*/\1/')" 'BEGIN { if (c) printf "XprotectService used %d s of CPU, %.3f s for each program checked\n", xp, xp / c }'
"$K/areas.sh" "$n.times" | sed -n '/^all /p'
awk '{ c[$4]++ } END { printf "cases: %d passed, %d failed\n", c["passed"], c["failed"] }' "$n.times"
awk -f "$K/classify.awk" "$n.ps"
```

</details>

<details>
<summary><code>areas.sh</code>: each area's cases added up, and the 20 slowest cases, from a times file</summary>

```sh
#!/bin/bash
# areas.sh <times file>: each area's cases added up, in the order of the
# runner's AREAS, then all of them: cases, failed, wall, user, sys and CPU
# (user + sys), in seconds, and CPU as a share of wall; then the 20 slowest
# cases.
awk 'BEGIN { split("install space task skills handoff linear runner release guard after-merge profile host usage memory", order, " ") }
  $1 == "-" { nt++ }
  { n[$5]++; if ($4 == "failed") f[$5]++; w[$5] += $1; u[$5] += $2; s[$5] += $3; W += $1; U += $2; S += $3; if ($4 == "failed") F++ }
  END {
    printf "%-12s %5s %6s %9s %9s %9s %9s %8s\n", "area", "cases", "failed", "wall", "user", "sys", "cpu", "cpu/wall"
    for (i = 1; i in order; i++) { a = order[i]; if (!(a in n)) continue
      printf "%-12s %5d %6d %9.1f %9.1f %9.1f %9.1f %7.0f%%\n", a, n[a], f[a], w[a], u[a], s[a], u[a] + s[a], w[a] ? 100 * (u[a] + s[a]) / w[a] : 0 }
    printf "%-12s %5d %6d %9.1f %9.1f %9.1f %9.1f %7.0f%%\n", "all", NR, F, W, U, S, U + S, W ? 100 * (U + S) / W : 0
    if (nt) printf "cases with no times: %d\n", nt
  }' "$1"
echo
echo "the 20 slowest: wall user sys cpu area case"
sort -rn -k1,1 "$1" | head -20 | awk '{ printf "%8.2f %7.2f %7.2f %7.2f  %s %s\n", $1, $2, $3, $2 + $3, $5, $6 }'
```

</details>

<details>
<summary><code>classify.awk</code>: what each worker was doing in each sample</summary>

```awk
# awk -f classify.awk <run>.ps: sort each worker of the run, in each sample
# sample.sh took, by what it is doing then, first that applies:
#   slot   no case yet: waiting for a slot, or starting or ending
#   check  a process of its case is /usr/bin/env <interpreter> <program>:
#          the program is new, and macOS is checking it before it runs
#   sleep  a process of its case is sleep
#   cpu    a process of its case is running (state R)
#   wait   its case waits on something else: a pipe, a file, a child
# Then prints the worker-seconds in each, and which programs waited on the
# check and which sleeps slept, by what started them.
function flush(   p, q, h, t, n, i, c, w, cls, nk, prog, k, a, parent) {
  if (!have) return
  run = ""; xa = ""
  for (p in cmd) if (cmd[p] ~ /^bash test\/run\.sh( |$)/) run = p
  if (run != "") for (p in cmd) if (pp[p] == run && cmd[p] ~ /^xargs /) xa = p
  if (xa != "") {
    samples++; if (first == "") first = now; last = now
    for (w in cmd) {
      if (pp[w] != xa) continue
      workers++
      # the worker's processes, the worker itself left out
      delete sub_; q[1] = w; t = 1
      for (h = 1; h <= t; h++) { n = split(kids[q[h]], c, " "); for (i = 1; i <= n; i++) { q[++t] = c[i]; sub_[c[i]] = 1 } }
      cls = "slot"
      for (p in sub_) if (cmd[p] ~ /run\.sh --case /) cls = "case"
      if (cls == "case") {
        cls = "wait"
        for (p in sub_) if (cmd[p] ~ /^\/usr\/bin\/env /) { cls = "check"; prog = cmd[p]; sub(/^\/usr\/bin\/env [^ ]+ /, "", prog); sub(/ .*/, "", prog)
          n = split(prog, a, "/"); prog = (n >= 2 && a[n - 1] == "cli") ? "cli/" a[n] : (n >= 2 && a[n - 1] == "test") ? "test/" a[n] : a[n] }
        if (cls == "check") { checkprog[prog]++ }
        else {
          for (p in sub_) if (cmd[p] ~ /^(\/bin\/)?sleep / || cmd[p] == "(sleep)") { cls = "sleep"; parent = cmd[pp[p]]; k = cmd[p] " <- " substr(parent, 1, 90); sleepby[k]++ }
          if (cls != "sleep") for (p in sub_) if (st[p] ~ /^R/) cls = "cpu"
        }
      }
      count[cls]++
    }
  }
  delete cmd; delete pp; delete st; delete kids; have = 0
}
/^@ / { flush(); have = 1; now = $2; next }
{ p = $1; pp[p] = $2; st[p] = $3; c = $0; sub(/^ *[0-9]+ +[0-9]+ +[^ ]+ +/, "", c); cmd[p] = c; kids[$2] = kids[$2] " " p }
END {
  flush()
  if (!samples) { print "no samples of the run's workers"; exit }
  span = last - first; every = span / (samples > 1 ? samples - 1 : 1)
  printf "samples of the run's workers: %d over %d s (one every %.2f s); %.1f workers on average\n", samples, span, every, workers / samples
  printf "%-6s %9s %7s\n", "class", "worker-s", "share"
  split("slot check sleep cpu wait", order, " ")
  for (i = 1; i <= 5; i++) printf "%-6s %9.0f %6.1f%%\n", order[i], count[order[i]] * every, 100 * count[order[i]] / workers
  print "\nprograms waiting on the check, worker-seconds:"
  for (k in checkprog) printf "%9.0f  %s\n", checkprog[k] * every, k | "sort -rn | head -25"
  close("sort -rn | head -25")
  print "\nsleeps, by what started them, worker-seconds:"
  for (k in sleepby) printf "%9.0f  %s\n", sleepby[k] * every, k | "sort -rn | head -25"
}
```

</details>

<details>
<summary><code>checked.awk</code>: the run's own programs seen waiting on the check</summary>

```awk
# awk -f checked.awk <run>.ps: the run's own programs seen waiting on macOS's
# check, each counted once: a program file of a case's own, seen in one sample
# or more. A check shorter than the time between two samples can be missed,
# so this is at least the run's number of checks.
/^@ / { flush(); next }
{ p = $1; pp[p] = $2; c = $0; sub(/^ *[0-9]+ +[0-9]+ +[^ ]+ +/, "", c); cmd[p] = c }
function flush(   p, q, prog, inrun) {
  for (p in cmd) if (cmd[p] ~ /^\/usr\/bin\/env /) {
    inrun = 0
    for (q = p; q in pp; q = pp[q]) if (cmd[q] ~ /run\.sh --case /) { inrun = 1; break }
    if (!inrun) continue
    prog = cmd[p]; sub(/^\/usr\/bin\/env [^ ]+ /, "", prog); sub(/ .*/, "", prog)
    seen[prog] = 1
  }
  delete cmd; delete pp
}
END { flush(); for (f in seen) n++; print n }
```

</details>

<details>
<summary><code>waited.awk</code>: each case's own programs seen waiting on the check</summary>

```awk
# awk [-v only=<case>] -f waited.awk <run>.ps: the programs of each case's
# own seen waiting on macOS's check, each counted once: for each case, how
# many, or, with only=<case>, which. A check shorter than the time between two
# samples can be missed, so these are at least the case's programs checked.
/^@ / { flush(); next }
{ p = $1; pp[p] = $2; c = $0; sub(/^ *[0-9]+ +[0-9]+ +[^ ]+ +/, "", c); cmd[p] = c }
function flush(   p, q, cs, prog, n, a) {
  for (p in cmd) if (cmd[p] ~ /^\/usr\/bin\/env /) {
    cs = ""
    for (q = p; q in pp; q = pp[q]) if (cmd[q] ~ /run\.sh --case /) { cs = cmd[q]; break }
    if (cs == "") continue
    # "<area> <case>", from "... run.sh --case <area> <case> <count file>"
    sub(/.*run\.sh --case /, "", cs); sub(/ [^ ]*$/, "", cs)
    prog = cmd[p]; sub(/^\/usr\/bin\/env [^ ]+ /, "", prog); sub(/ .*/, "", prog)
    if ((cs, prog) in seen) continue
    seen[cs, prog] = 1; many[cs]++
    n = split(prog, a, "/"); which[cs] = which[cs] " " a[n - 1] "/" a[n]
  }
  delete cmd; delete pp
}
END {
  flush()
  if (only != "") {
    for (cs in many) if (cs ~ (" " only "$")) printf "%s: %d programs seen waiting:%s\n", cs, many[cs], which[cs]
    exit
  }
  for (cs in many) printf "%3d  %s\n", many[cs], cs | "sort -k2"
}
```

</details>

<details>
<summary><code>alone.sh</code>: whether a run had the pool to itself</summary>

```sh
#!/bin/bash
# alone.sh <name>: whether the run measure.sh ran as <name> had the pool to
# itself: of the samples in <name>.ps taken after its turn came, how many
# show another run's entry that is not waiting, or a slot another run holds.
awk '
  /^@ / {
    if (!pid) next
    mine = 0; other = 0
    for (i = 5; i <= NF; i++) {
      split($i, a, "/"); split(a[2], b, ".")
      if (a[1] == "runs" && b[2] == pid && b[3] != "wait") mine = 1
      if (a[1] == "runs" && b[2] != pid && b[3] != "wait") other = 1
      if (a[1] == "slots" && b[3] != pid) other = 1
    }
    if (mine) { n++; if (other) o++ }
    next
  }
  !pid && $(NF - 1) == "bash" && $NF == "test/run.sh" { pid = $1 }
  END { printf "%d samples after its turn, %d with another run going\n", n, o }' "$1.ps"
```

</details>

<details>
<summary><code>inside.sh</code>: the other runs' probes that went while a run did</summary>

```sh
#!/bin/bash
# inside.sh <name>: in the folder measure.sh wrote its runs' files in, the
# probes it ran for the other runs while the run <name> went, from its turn
# to its end (turn.sh). Each probe runs 40 new programs, 20 new scripts and
# 20 copies, which macOS checks beside the run's own. A probe goes from the
# time its block in a .meta file starts to that time plus the times it
# printed, and 5 s more for what measure.sh runs before it.
K=$(cd "$(dirname "$0")" && pwd)
read -r _ a b <<< "$("$K/turn.sh" "$1")"
for f in *.meta; do
  [ "$f" = "$1.meta" ] && continue
  awk -v r="${f%.meta}" -v a="$a" -v b="$b" '
    function took(after,   s, x) { s = $0; sub(".*" after, "", s); split(s, x, /[^0-9.]+/); return x[1] }
    /^== / { at = $NF; w = $2 }
    /new scripts, first run/ {
      e = at + 5 + took("first run: ") + took("second run: ") + took("already run: ") + took("hard links to it: ")
      if (at < b && e > a) printf "%+5d s to %+4d s of its turn: the probe %s %s\n", at - a, e - a, w, r
    }' "$f"
done | sort -n | awk -v r="$1" '{ print } END { printf "%d probes went while %s did\n", NR, r }'
```

</details>

<details>
<summary><code>busiest.sh</code>: the busiest processes as each run was queued and as it ended</summary>

```sh
#!/bin/bash
# busiest.sh: in the folder measure.sh wrote its runs' files in, the
# processes top named among the four busiest each time measure.sh noted
# them, before each run and after it, with how many of those lists each is in.
for f in *.meta; do
  awk '/^== / { on = 0 } /^PID/ { on = 1; k = 0; next }
    on && NF >= 4 && k < 4 { k++; c = $4; for (i = 5; i <= NF; i++) c = c " " $i; print c }' "$f"
done | sort | uniq -c | sort -rn
```

</details>

<details>
<summary><code>starts.sh</code>: what starting a process costs</summary>

```sh
#!/bin/bash
# starts.sh [<n>]: what starting a process costs. Each line below is run <n>
# times (200 unless given), and the wall, user and sys time each took are
# printed in milliseconds, with how many execs macOS counted for each.
n=${1:-200}
d=$(mktemp -d)
printf '#!/usr/bin/env bash\nexit 0\n' > "$d/script"
chmod +x "$d/script"
"$d/script"                      # its check, once, before any timing
sqlite3 -init /dev/null -batch "$d/db" 'create table t (a); insert into t values (1);'
printf '{"a":1}\n' > "$d/j.json"
TIMEFORMAT='%R %U %S'
execs() { sysctl -n security.mac.asp.stats.exec_hook_count; }
one() {
  local label=$1 t e0 e1 i
  shift
  e0=$(execs)
  t=$( { time for ((i = 0; i < n; i++)); do eval "$*"; done >/dev/null 2>&1; } 2>&1 )
  e1=$(execs)
  set -- $t
  awk -v l="$label" -v n="$n" -v r="$1" -v u="$2" -v s="$3" -v e="$((e1 - e0 - 2))" \
    'BEGIN { printf "%-40s %7.2f %7.2f %7.2f %6.1f\n", l, r * 1000 / n, u * 1000 / n, s * 1000 / n, e / n }'
}
printf '%-40s %7s %7s %7s %6s\n' "per start" "wall ms" "user ms" "sys ms" "execs"
one 'a subshell: ( : )' '( : )'
one 'a command substitution: $(:)' 'x=$(:)'
one 'true (fork and exec)' '/usr/bin/true'
one 'bash -c :' '/bin/bash -c :'
one '/usr/bin/env bash -c :' '/usr/bin/env bash -c :'
one 'a bash script, already checked' '"$d/script"'
one 'jq -n 1' 'jq -n 1'
one 'jq . on a small file' 'jq . "$d/j.json"'
one 'sqlite3 select on a file' 'sqlite3 -init /dev/null -batch "$d/db" "select a from t;"'
one 'perl -e 1' 'perl -e 1'
one 'git --version' 'git --version'
one 'sed, awk, grep and cat, all four' 'sed -n 1p /dev/null; awk "BEGIN{}"; grep -q x /dev/null; cat /dev/null'
one 'mktemp -d and rm -rf' 'rm -rf "$(mktemp -d)"'
rm -rf "$d"
```

</details>

<details>
<summary><code>gitshim.sh</code>: git through /usr/bin/git, and the git it finds</summary>

```sh
#!/bin/bash
# gitshim.sh: 200 starts of git through /usr/bin/git, a shim that finds the
# real one, then 200 of the real one, twice: wall seconds for the 200.
real=$(xcrun -f git)
echo "the git /usr/bin/git finds: $real"
TIMEFORMAT=%R
for k in 1 2; do
  echo "200 through /usr/bin/git:"
  time for i in $(seq 200); do /usr/bin/git --version > /dev/null; done
  echo "200 of $real:"
  time for i in $(seq 200); do "$real" --version > /dev/null; done
done
```

</details>

<details>
<summary><code>clistart.sh</code>: what one start of the CLI costs</summary>

```sh
#!/bin/bash
# clistart.sh <checkout>: what one start of the checkout's CLI costs, as
# `help`, 20 times, against a bash script that does nothing, 20 times: wall,
# user and sys, in seconds, for the 20.
TIMEFORMAT='%R %U %S'
d=$(mktemp -d)
printf '#!/usr/bin/env bash\nexit 0\n' > "$d/script"
chmod +x "$d/script"
"$d/script"                          # their checks, once, before any timing
"$1/cli/ocnus" help > /dev/null
echo "20 starts of cli/ocnus help:"
time for i in $(seq 20); do "$1/cli/ocnus" help > /dev/null; done
echo "20 starts of a bash script that does nothing:"
time for i in $(seq 20); do "$d/script"; done
rm -f "$d/script"
rmdir "$d"
```

</details>

<details>
<summary><code>clicalls.sh</code>: the places in the tests that start the CLI</summary>

```sh
#!/bin/bash
# clicalls.sh <checkout>: how many places in the checkout's tests start a
# case's copy of the CLI, which setup in test/helpers.sh names $E: each "$E",
# or $E and a space, in the test files.
cd "$1/test" && grep -o -E '"\$E"|\$E ' ./*.sh | wc -l
```

</details>

<details>
<summary><code>startcost.sh</code>: the time a counting run's cases spent starting programs</summary>

```sh
#!/bin/bash
# startcost.sh <starts.log> <cases>: the time the cases of a counting run
# (count-starts.sh) spent starting the programs they started, worked out as
# the number of each program's starts times what one start of it took on a
# quiet machine (starts.sh, in milliseconds). A bash is a script that starts
# with `#!/usr/bin/env bash`, env and bash both; sed, awk, grep and cat are
# a quarter of the four together; any other program is /usr/bin/true's.
awk -v cases="$2" '
  BEGIN { ms["jq"] = 2.65; ms["bash"] = 2.67; ms["git"] = 6.43; ms["sqlite3"] = 2.06; ms["perl"] = 2.34
          ms["sed"] = ms["awk"] = ms["grep"] = ms["cat"] = 5.21 / 4; other = 1.10 }
  { n[$1]++ }
  END {
    printf "%-10s %8s %9s %8s %10s\n", "program", "starts", "a case", "ms each", "seconds"
    for (p in n) { m = (p in ms) ? ms[p] : other; s = n[p] * m / 1000; t += s; N += n[p]
      printf "%-10s %8d %9.1f %8.2f %10.1f\n", p, n[p], n[p] / cases, m, s | "sort -k5 -rn" }
    close("sort -k5 -rn")
    printf "%-10s %8d %9.1f %8s %10.1f\n", "all", N, N / cases, "", t
  }' "$1"
```

</details>

<details>
<summary><code>sleeps.sh</code>: the sleeps a counting run's cases started, and their lengths</summary>

```sh
#!/bin/bash
# sleeps.sh <starts.log>: the sleeps the cases of a counting run started,
# which count-starts.sh notes with their lengths: how many of each length,
# and the seconds they asked for, then all of them.
awk '$1 == "sleep" { n[$2]++; s[$2] += $2; N++; T += $2 }
  END {
    for (k in n) printf "sleep %-6s %6d %8.1f s\n", k, n[k], s[k] | "sort -k3 -rn"
    close("sort -k3 -rn")
    printf "all          %6d %8.1f s asked for\n", N, T
  }' "$1"
```

</details>

<details>
<summary><code>held.sh</code>: the held turn: the quiet probe, starts.sh, and one area alone, two runs of it at once, and a run of it that counts</summary>

```sh
#!/bin/bash
# held.sh <checkout> <area>: take a turn in the machine's queue of test runs
# with a run whose one case holds it, then, with no other test run going:
# half a minute of nothing, probe.sh and starts.sh, then <area> alone in a
# pool of its own, then two runs of it at once in that pool, each with its
# cases' times, its workers' waits for a slot (slot-waits.sh) and samples,
# then <area> alone again, counting the programs its cases start
# (count-starts.sh, with its wrappers in ./wrap and its log ./starts.log).
# Then give the turn back. Everything goes in the current folder: held.log
# says when each part began and ended, and asp.sh writes macOS's counters
# into held.asp all the while, for heldsum.sh. The checkout needs
# slot-waits.sh first. count-starts.sh is applied here, before the turn, so
# that macOS checks its wrappers then, not in the counting run.
K=$(cd "$(dirname "$0")" && pwd)
M=$PWD C=$1 area=$2 H=$PWD/holder P=$PWD/pool
log() { echo "$(date +%s) $(date '+%H:%M:%S') $*" >> "$M/held.log"; }
"$K/count-starts.sh" "$C" "$M/wrap" "$M/starts.log"
# The holder: a copy of the runner whose one area has one case, which holds
# the turn until $HOLD/release is there.
mkdir -p "$H/test"
cp "$C/test/run.sh" "$C/test/helpers.sh" "$H/test/"
for d in cli herdr skills prompts agents .claude; do ln -sfn "$C/$d" "$H/$d"; done
cat > "$H/test/install.sh" <<'CASE'
# One case, which holds its turn in the pool until $HOLD/release is there,
# for at most two hours.
hold() {
  local n=0
  : > "$HOLD/held"
  until [ -e "$HOLD/release" ] || [ "$n" -ge 7200 ]; do sleep 1; n=$((n + 1)); done
}
CASES=hold
CASE
(cd "$H" && HOLD=$H OCNUS_TEST_JOBS=1 exec bash test/run.sh install) > "$M/holder.out" 2>&1 &
holder=$!
"$K/asp.sh" "$holder" "$M/held.asp" &
log "holder started"
until [ -e "$H/held" ]; do kill -0 "$holder" 2>/dev/null || exit 1; sleep 2; done
log "held; runs: $(ls "$HOME/.config/ocnus/test-runs/runs" | tr '\n' ' ')"
sleep 30
log "quiet half minute over"
"$K/probe.sh" >> "$M/held.log" 2>&1
log "probe done"
"$K/starts.sh" >> "$M/held.log" 2>&1
log "starts done"
rm -rf "$P"
mkdir -p "$P"
run() {
  (cd "$C" && exec env OCNUS_HOME="$P" OCNUS_TEST_TIMES="$M/$1.times" OCNUS_SLOT_WAITS="$M/$1.slots" "${@:2}" ocnus tests run npm test -- "$area") > "$M/$1.out" 2>&1
}
log "alone: $area"
run alone & j=$!
"$K/sample.sh" "$j" "$M/alone.ps" &
wait "$j"
log "alone done: $(tail -n 1 "$M/alone.out")"
log "pair: $area"
run first & a=$!
run second & b=$!
"$K/sample.sh" "$a" "$M/first.ps" &
"$K/sample.sh" "$b" "$M/second.ps" &
wait "$a"
log "pair a done: $(tail -n 1 "$M/first.out")"
wait "$b"
log "pair b done: $(tail -n 1 "$M/second.out")"
log "counting: $area"
: > "$M/starts.log"
run counted OCNUS_COUNT_WRAP="$M/wrap"
log "counting done: $(tail -n 1 "$M/counted.out")"
: > "$H/release"
wait "$holder"
log "released; runs: $(ls "$HOME/.config/ocnus/test-runs/runs" | tr '\n' ' ')"
```

</details>

<details>
<summary><code>heldsum.sh</code>: the held turn's numbers</summary>

```sh
#!/bin/bash
# heldsum.sh: in the folder held.sh wrote its files in, the held turn's
# numbers. What macOS's check did on the whole machine in the quiet half
# minute and while each part's runs went, from held.asp between the times
# held.log gives (checks.sh), and what the probe printed then. Then, for each
# run: its turn to end, from its first and last samples, or from held.log for
# the counting run, which has none; its result; its own programs seen waiting
# on the check (checked.awk); what its workers were doing (classify.awk); and
# its workers' waits for a slot: in all, on average and the longest.
K=$(cd "$(dirname "$0")" && pwd)
# at <words>: the time of the first line of held.log that starts with them.
at() { awk -v w="$1" '{ t = $0; sub(/^[0-9]+ [0-9:]+ /, "", t) } index(t, w) == 1 { print $1; exit }' held.log; }
hm() { date -r "$1" '+%H:%M:%S'; }
echo "macOS's check, the whole machine:"
for w in "the quiet half minute|held;|quiet half minute over" "alone|alone:|alone done" \
  "two at once|pair:|pair b done" "counting|counting:|counting done"; do
  IFS='|' read -r what from to <<< "$w"
  echo "  $what, $(hm "$(at "$from")") to $(hm "$(at "$to")"): $("$K/checks.sh" held.asp "$(at "$from")" "$(at "$to")")"
done
echo "the probe: $(grep -m 1 'new scripts, first run' held.log)"
for r in alone first second; do
  echo
  read -r a b <<< "$(awk '/^@ / { if (!a) a = $2; b = $2 } END { print a, b }' "$r.ps")"
  echo "$r: $(hm "$a") to $(hm "$b"), $((b - a)) s, from its first sample to its last"
  echo "result: $(tail -n 1 "$r.out")"
  echo "its own programs seen waiting on the check: $(awk -f "$K/checked.awk" "$r.ps")"
  awk '{ n++; s += $1; if ($1 > m) m = $1 } END { printf "its workers waited %.1f s for a slot in all, %d of them, %.2f s each on average, at most %.2f s\n", s, n, s / n, m }' "$r.slots"
  awk -f "$K/classify.awk" "$r.ps" | sed -n '1,7p'
done
echo
echo "counted: $(hm "$(at "counting:")") to $(hm "$(at "counting done")"), $(( $(at "counting done") - $(at "counting:") )) s, from held.log"
echo "result: $(tail -n 1 counted.out)"
```

</details>

<details>
<summary><code>slot-waits.sh</code>: a throwaway patch: each worker's wait for its slot</summary>

```sh
#!/bin/bash
# slot-waits.sh <checkout>: a throwaway patch, never to be committed. With
# OCNUS_SLOT_WAITS=<file> set, each worker adds a line to the file: how long
# it waited for its slot, in seconds, then the area and the case it was for.
perl -0pi -e 's{  take_slot "\$3" "\$4" \|\| exit 0\n}{  # (experiment) How long the worker waited for its slot, and for which case.\n  TIMEFORMAT="%R \$6 \$7"\n  { time take_slot "\$3" "\$4"; } 2>> "\${OCNUS_SLOT_WAITS:-/dev/null}" || exit 0\n}' "$1/test/run.sh"
```

</details>

<details>
<summary><code>count-starts.sh</code>: a throwaway patch: wrappers that count the programs the cases start</summary>

```sh
#!/bin/bash
# count-starts.sh <checkout> <folder> <log>: a throwaway patch, never to be
# committed. With OCNUS_COUNT_WRAP=<folder> set, each case finds in <folder>,
# after its own stand-ins, a wrapper for each program below, which adds the
# program's name to <log>, with its arguments for sleep, and runs it.
perl -0pi -e 's{(  stub_launchctl\n  export PATH=\$TMP/bin):/usr/bin:/bin\n}{$1\${OCNUS_COUNT_WRAP:+:\$OCNUS_COUNT_WRAP}:/usr/bin:/bin\n}' "$1/test/helpers.sh"
mkdir -p "$2"
for p in bash jq sqlite3 git perl sed awk grep cat date mktemp rm cp mv ln mkdir chmod sort tr cut \
  head tail wc find ls touch sleep basename dirname readlink uname tee shasum cksum stat ps xargs comm \
  paste diff cmp env printf true; do
  for d in /usr/bin /bin; do
    [ -x "$d/$p" ] || continue
    if [ "$p" = sleep ]; then
      printf '#!/bin/sh\necho "sleep $*" >> %s\nexec %s "$@"\n' "$3" "$d/$p" > "$2/$p"
    else
      printf '#!/bin/sh\necho %s >> %s\nexec %s "$@"\n' "$p" "$3" "$d/$p" > "$2/$p"
    fi
    chmod +x "$2/$p"
    "$2/$p" --version > /dev/null 2>&1 < /dev/null   # its own check, now
    break
  done
done
: > "$3"
```

</details>

<details>
<summary><code>exe-once.sh</code>: a throwaway patch, the experiment: each program checked once a run</summary>

```sh
#!/bin/bash
# exe-once.sh <checkout>: the throwaway patch for the experiment, never to be
# committed. Each program a case writes into its bin folder, and its copies of
# cli/ocnus and cli/host-mark and of test/run.sh, become hard links to one
# copy per run, so that macOS checks each once a run rather than once a case.
cd "$1/test" || exit 1
# The run makes the folder the copies go in, and names it to the cases.
perl -0pi -e 's{(OUT=\$\(mktemp -d\)\n)}{$1mkdir "\$OUT/exe" && export OCNUS_EXE_CACHE=\$OUT/exe\n}' run.sh
# exe_once makes a file a link to the run's copy: the case's folder, written
# into a program, becomes the folder the program is in, one up. exe_fresh
# gives a program a case writes again a file of its own first, and chmod
# makes each program a case writes into its bin folder a link.
perl -0pi -e 's{(\nis_link_to\(\) )}{\nexe_once() {
  local f=\$1 norm key c
  [ -n "\${OCNUS_EXE_CACHE:-}" ] && [ -d "\$OCNUS_EXE_CACHE" ] && [ -f "\$f" ] && [ ! -L "\$f" ] || return 0
  norm=\$OCNUS_EXE_CACHE/.new.\$\$.\$RANDOM
  /usr/bin/sed "s|\$TMP|\\\${0%/bin/*}|g" "\$f" > "\$norm" || { /bin/rm -f "\$norm"; return 0; }
  key=\$(/usr/bin/cksum < "\$norm" | /usr/bin/tr " " -)
  c=\$OCNUS_EXE_CACHE/\$key
  if [ ! -e "\$c" ]; then /bin/chmod "\${2:-555}" "\$norm"; /bin/ln "\$norm" "\$c" 2>/dev/null; fi
  /bin/rm -f "\$norm"
  [ -e "\$c" ] && /bin/rm -f "\$f" && /bin/ln "\$c" "\$f"
}
exe_fresh() {
  [ -e "\$1" ] || return 0
  /bin/rm -f "\$1" && : > "\$1" && /bin/chmod 755 "\$1"
}
chmod() {
  /bin/chmod "\$@" || return
  local f
  for f in "\$@"; do
    case \$f in "\$TMP"/bin/*) exe_once "\$f" ;; esac
  done
  return 0
}
$1}' helpers.sh
perl -0pi -e 's{(  cp "\$ROOT/cli/host-mark" "\$REPO/cli/host-mark"\n)}{$1  exe_once "\$REPO/cli/ocnus" 755\n  exe_once "\$REPO/cli/host-mark" 755\n}; s{(  mkdir -p "\$TMP/gh"\n)}{$1  exe_fresh "\$TMP/bin/gh"\n}' helpers.sh
perl -0pi -e 's{(  cp "\$ROOT/test/run.sh" "\$ROOT/test/helpers.sh" "\$R/test/"\n)}{$1  exe_once "\$R/test/run.sh" 755\n}' runner.sh
# Every line that writes a program into a case's bin folder gets one first.
perl -pi -e 's{^(\s*)(?=(?:cat|printf|\{ printf)\b.*?>\s*"(\$TMP/bin/[^"]+)")}{$1exe_fresh "$2"; }' ./*.sh
```

</details>

## Recommendation

The changes worth making, in order of the wall time each would take off a
whole run alone, which takes 340 to 355 s today (M1, J10a, J10b):

1. **Have macOS check each program once a run, not once a case: about 230 s
   off, two thirds of a run.** Measured, with a throwaway patch.
   - *What would change:* the test helpers that make a case's programs, in
     `test/helpers.sh` and the area files. Each stand-in is written once a
     run, outside the cases' folders, with no case's folder written into it:
     it finds the case's folder as it runs, from its own path or from the
     environment. Each case gets a hard link to it, or finds it on its
     `PATH`. A case's `cli/ocnus` and `cli/host-mark` become hard links to
     one copy rather than copies of their own. A program a case changes for
     itself stays a file of its own.
   - *The number:* F1 and F2, whole runs with `exe-once.sh`, which does
     this, took 117 s and 114 s, against 340 to 355 s for M1, J10a and J10b,
     with every case passing. Their cases waited on the check for 47 and 53
     worker-seconds, against 2,954 in M1. The patch does it the slow way, in
     each case, starting 6 to 8 more programs for each program a case
     writes, so a fix in the runner should do at least as well.
   - *Then:* the processors are the limit. They were 96% busy through F1 and
     F2, most of it sys time, which is why item 3 counts only once this is
     done.
2. **Or have macOS skip the check for what the agents start: about the same,
   with no change to the tests.** Worked out, not measured.
   - *What would change:* a setting only the human can make. macOS skips this
     check for programs started under an app given the Developer Tools
     permission, in System Settings under Privacy & Security. Given to
     herdr-core, which runs each tab's terminal, it would cover every test
     run the agents start, of every repo, and everything else they run: it
     trades a security check for the time.
   - *The number:* with no check, a run would wait on it no more than F1's
     and F2's cases did, and without the patch's own work: about 115 s or
     less, so about 230 s off. The probe shows whether it took effect: with
     the check off, the first run of 20 new scripts takes about as long as
     the second.
3. **Start fewer processes: about 6 s off, once item 1 or 2 is done.** Worked
   out.
   - *What would change:* three things, each on its own. The cases find the
     real git ahead of `/usr/bin/git`, say through a link to `xcrun -f git`
     in a folder of the run's at the front of their `PATH`: 3.8 ms less for
     each of 4,857 starts, about 2 s, as `gitshim.sh` took 6.5 ms for a start
     through `/usr/bin/git` and 2.7 ms for one of the real git, on average
     over its two rounds. `cli/ocnus` reads only the files in `cli/lib/` that
     its command needs, rather than all of them: up to 23 ms of CPU less for
     each start (`clistart.sh`), and the tests start it in about 1,200 places
     (`clicalls.sh`), about 3 s if each runs once. `machine_snapshot` starts
     one program for a whole snapshot rather than one for each file: up to
     6,105 starts of `cksum` and some of the 5,348 of `readlink`, about 1 s.
   - *The number:* worked out from C1's counts and what one start cost in
     `starts.sh`, on a quiet machine, and in `gitshim.sh` and `clistart.sh`,
     beside a test run, divided by the 10 processors, which are then the
     limit. It is rough: a start costs more with every processor busy, and a
     fix may leave some of the starts it aims at.

These would take little or nothing off, so they are not worth making now:

- **More cases at a time than processors.** Measured: at 15 and 20 cases at
  a time a whole run took 340 to 359 s, as long as at 10, since the check
  sets the pace. Once it no longer does, the processors are 96% busy at 10
  cases at a time, so more cases would only wait for them.
- **Fewer sleeps, polls or timeouts.** They come to 24 worker-seconds in M1,
  about 2 s of the run, and 36 and 30 in F1 and F2, 3 to 4 s of theirs,
  nearly all in the `runner` area's cases, which test the runner's own
  waiting and need them.

And one that takes nothing off a run alone, but off a run that meets
another: keep test runs going one at a time, as `ocnus tests queue` has them
do on this machine, rather than sharing the processors. Two runs of `task`
sharing them each took 227 s; one at a time, the first would have ended at
117 s and the second at 234 s. That holds while the check sets the pace,
since two runs get it no faster than one, and after item 1, when the
processors do.
