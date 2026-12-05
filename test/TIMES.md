# Where a test run's time goes

A whole run of ocnus's tests holds a slot per processor but leaves the CPU
mostly idle. This report measures where a run's time goes and what would make
a run finish sooner (LAB-246). It changes nothing: each change it recommends
goes on a card of its own.

The numbers are being taken. Each section below says what it will hold.

## How the numbers are taken

Each case's times come from the runner itself, asked with
`OCNUS_TEST_TIMES=<file>` (see the comment at the top of `test/run.sh`).
Everything else comes from the scripts below, which change nothing in the
repo. Put them in one folder, make them executable, and run `measure.sh`
from the folder the results should go in.

`probe.sh` times the first and the second run of 20 newly written scripts,
then the first run of 20 copies of a script already run, and of 20 hard links
to it. macOS checks a program file the first time it is run: when the first
figure is far above the second, the check is on.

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

`sample.sh` writes, once a second, every process under the run with its
state, the CPU time XprotectService and syspolicyd have used so far, and the
pool's entries.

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

`cpu.sh` writes the CPU's split between user, sys and idle each second.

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

`measure.sh` runs one whole run with the other three beside it.

```sh
#!/bin/bash
# measure.sh <checkout> <name> [<VAR=value>...]: one test run of the checkout,
# `ocnus tests run npm test`, with each VAR=value in its environment and its
# cases' times in <name>.times, in the current folder. Its output goes in
# <name>.out, sample.sh's samples in <name>.ps and cpu.sh's split in
# <name>.cpu. Before it and after it, <name>.meta gets the time, the load,
# the pool's runs, the busiest processes and what probe.sh prints.
K=$(cd "$(dirname "$0")" && pwd)
dir=$1 name=$2
shift 2
meta() {
  {
    echo "== $1 $(date '+%Y-%m-%d %H:%M:%S %Z') $(date +%s)"
    uptime
    echo "runs: $(ls "$HOME/.config/ocnus/test-runs/runs" 2>/dev/null | tr '\n' ' ')"
    top -l 2 -s 1 -n 12 -o cpu -stats pid,cpu,time,command | awk '/^PID/ { n++ } n == 2'
    "$K/probe.sh"
  } >> "$name.meta" 2>&1
}
meta before
(cd "$dir" && exec env "$@" OCNUS_TEST_TIMES="$PWD/$name.times" ocnus tests run npm test) > "$name.out" 2>&1 &
job=$!
"$K/sample.sh" "$job" "$name.ps" &
"$K/cpu.sh" "$job" "$name.cpu" &
wait "$job"
echo "exit $?" >> "$name.meta"
meta after
```

## A whole run alone

To come: the run's wall time, the CPU's split while it ran, each area's
cases added up, and the 20 slowest cases.

## Where the time goes

To come: the run's time split by cause, with a number for each.

## 10, 15 and 20 cases at a time

To come: a whole run's wall time at `OCNUS_TEST_JOBS=10`, `15` and `20`.

## Recommendation

To come: the changes worth making, in order of the wall time each would take
off a whole run.
