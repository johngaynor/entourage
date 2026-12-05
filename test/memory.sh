# Tests for the Memory mod (herdr/mods/memory): the reading it works out from
# what macOS's tools print, what it runs and draws, and what the docs say of
# it. The reading is worked out in reading.js, which imports nothing, so node
# runs it here on canned text: no case runs sysctl, vm_stat or ps. What
# main.js runs and draws is read from its source, since only Herdr can run
# it. Sourced by test/run.sh.

MEMORY=$ROOT/herdr/mods/memory

# node, which runs reading.js: the binary of the one on the PATH the run
# starts with. setup narrows the PATH to /usr/bin and /bin, where node rarely
# is, and a version manager's stand-in for node would not run with that PATH
# and a throwaway home. Empty when there is no node.
NODE=$(node -p 'process.execPath' 2>/dev/null) || NODE=

# A Mac's memory, as sysctl's hw.memsize gives it: 16 GB in bytes.
GB16=17179869184

# What sysctl prints for the three values the mod asks it for: the Mac's
# memory in bytes, $1, the pressure level, $2, and the swap in use as
# vm.swapusage writes it, $3, such as 512.00M.
sysctl_out() {
  printf 'hw.memsize: %s\nkern.memorystatus_vm_pressure_level: %s\nvm.swapusage: total = 8192.00M  used = %s  free = 1024.00M  (encrypted)\n' "$1" "$2" "$3"
}

# The vm_stat that recorder_reads_the_host, in test/host.sh, gives the
# recorder for the reading it checks: 156048 pages of 16 KB in use, which the
# recorder writes down as 2438 MB.
vm_out() { vm_stat_out 100000 4000 50000 10048 1012 503; }

# What `ps -axc -o rss=,comm=` prints: each process's resident memory in KB,
# then its command's name, which can hold spaces. Two of these are claude.
PS_OUT=' 18672 launchd
346400 claude
243328 Claude
377792 Claude Helper (Renderer)
 51200 claude-x
 99999 node
466128 claude'

# reading_js <sysctl> <vm_stat> <ps> <checks>: what node prints for the
# checks, which are JavaScript run after reading.js as one module, so they
# call what it exports by name. r is the reading of the three texts. Fails,
# saying why, when there is no node or no reading.js.
reading_js() {
  [ -n "$NODE" ] ||
    { echo "there is no node on the PATH the tests started with, and it takes one to run reading.js"; return 1; }
  [ -f "$MEMORY/reading.js" ] || { echo "there is no herdr/mods/memory/reading.js"; return 1; }
  {
    cat "$MEMORY/reading.js"
    printf '\n%s\n%s\n' 'const r = reading(process.env.MEM_SYSCTL, process.env.MEM_VM_STAT, process.env.MEM_PS);' "$4"
  } | MEM_SYSCTL=$1 MEM_VM_STAT=$2 MEM_PS=$3 "$NODE" --input-type=module 2>&1
}

# The mod's code in the files named, without the lines that are comments.
memory_code() {
  local f
  for f in "$@"; do grep -v '^ *//' "$MEMORY/$f"; done
}

# --- the reading ------------------------------------------------------------

# Memory used is counted as the recorder counts mem_used_mb: anonymous pages
# less purgeable, plus wired and the compressor's. So the recorder's 2438 MB
# is 2438 MB here, and reads 2.4 of the 16 GB.
memory_used_is_what_the_recorder_records() {
  local out
  out=$(reading_js "$(sysctl_out "$GB16" 1 0.00M)" "$(vm_out)" "$PS_OUT" \
    'console.log(Math.round(r.used / 1048576), r.total, gb(r.used), outOf(r.total));') || { fail "$out"; return; }
  [ "$out" = "2438 $GB16 2.4 / 16 GB" ] ||
    fail "the recorder's 2438 MB of a 16 GB Mac is not 2438 MB, read as 2.4 and / 16 GB: $out"
  # The card's own example, and a total that is not a whole number of GB.
  out=$(reading_js '' '' '' \
    'console.log(gb(9.4 * 1024 ** 3), outOf(16 * 1024 ** 3) + ",", gb(10 * 1024 ** 3), outOf(6.5 * 1024 ** 3));') ||
    { fail "$out"; return; }
  [ "$out" = '9.4 / 16 GB, 10.0 / 6.5 GB' ] || fail "9.4 of 16 GB and 10 of 6.5 GB do not read as that: $out"
}

# A bar is as high as the share of the Mac's memory in use, and its colour is
# macOS's memory pressure at that reading: levels 1, 2 and 4 are normal,
# warning and critical, which main.js draws in the theme's green, yellow and
# red. It takes a reading every two seconds, and none while nobody can see
# the window, as the CPU mod does.
memory_bar_is_the_share_in_use_coloured_by_pressure() {
  local out level f=$MEMORY/main.js want sample
  out=$(reading_js "$(sysctl_out "$GB16" 1 0.00M)" "$(vm_out)" "$PS_OUT" \
    'console.log(share(r).toFixed(4), r.pressure);') || { fail "$out"; return; }
  [ "$out" = '0.1488 normal' ] || fail "156048 pages of 16 KB are not 0.1488 of 16 GB, at normal pressure: $out"
  # More in use than the Mac has, as its total read wrongly would give: a
  # bar as high as the history, and no higher.
  out=$(reading_js "$(sysctl_out 1073741824 1 0.00M)" "$(vm_out)" "$PS_OUT" 'console.log(share(r));') ||
    { fail "$out"; return; }
  [ "$out" = 1 ] || fail "2.4 GB in use of 1 GB is a share of $out, not 1"
  # A level macOS does not have, or none, is no pressure the mod can name.
  for level in '2 warning' '4 critical' '3 null' ' null'; do
    out=$(reading_js "$(sysctl_out "$GB16" "${level%% *}" 0.00M)" "$(vm_out)" "$PS_OUT" 'console.log(r.pressure);') ||
      { fail "$out"; return; }
    [ "$out" = "${level#* }" ] || fail "pressure level '${level%% *}' is $out, not ${level#* }"
  done
  [ -f "$f" ] || { fail "there is no herdr/mods/memory/main.js"; return; }
  for want in 'const SAMPLE_MS = 2000;' 'cx.timer.every(SAMPLE_MS, ' 'window()?.visible === false' \
    'normal: t.ansi2' 'warning: t.ansi3' 'critical: t.ansi1' 'share(s)' 'if (checking()) return;'; do
    grep -qF -- "$want" "$f" || fail "main.js does not have: $want"
  done
  # What `herdr-app check` draws, where no reading is taken: a bar of each colour.
  sample=$(awk '/^const SAMPLE = /{ on = 1 } on { print } on && /^\];/{ exit }' "$f")
  for want in normal warning critical; do
    case $sample in *"\"$want\""*) ;; *) fail "main.js's sample for herdr-app check has no bar at $want pressure: $sample" ;; esac
  done
}

# What the claude processes hold is the resident memory of every process
# whose command is exactly claude: not the Claude app or its helpers, and not
# a command that only starts with it. With none, and with no swap in use,
# the figure is 0. Swap is read as vm.swapusage writes it, in M, G or K.
memory_counts_claude_and_swap() {
  local out swap
  out=$(reading_js "$(sysctl_out "$GB16" 1 512.00M)" "$(vm_out)" "$PS_OUT" \
    'console.log(r.claude / 1024, gb(r.claude), r.swap, gb(r.swap));') || { fail "$out"; return; }
  [ "$out" = '812528 0.8 536870912 0.5' ] ||
    fail "the two claude processes do not hold 812528 KB, read as 0.8, beside 512 MB of swap, read as 0.5: $out"
  out=$(reading_js "$(sysctl_out "$GB16" 1 0.00M)" "$(vm_out)" "$(printf '%s\n' "$PS_OUT" | grep -v ' claude$')" \
    'console.log(r.claude, gb(r.claude), r.swap, gb(r.swap));') || { fail "$out"; return; }
  [ "$out" = '0 0 0 0' ] || fail "no claude process and no swap in use are not 0, read as 0: $out"
  for swap in '1.50G 1610612736 1.5' '2048.00K 2097152 0.0' '0.00M 0 0'; do
    # shellcheck disable=SC2086
    set -- $swap
    out=$(reading_js "$(sysctl_out "$GB16" 1 "$1")" "$(vm_out)" "$PS_OUT" 'console.log(r.swap, gb(r.swap));') ||
      { fail "$out"; return; }
    [ "$out" = "$2 $3" ] || fail "swap of $1 is not $2 bytes, read as $3: $out"
  done
}

# Without the Mac's total, or without one of vm_stat's counts, there is no
# reading: one short line says which tool gave none, and no figure is worked
# out from what is missing. A value the mod can do without, such as swap, is
# left unknown, and the rest of the reading is kept.
memory_without_a_reading_gives_a_reason() {
  local out text sysctl vm show='console.log(JSON.stringify(r), Object.values(r).some(Number.isNaN));'
  sysctl=$(sysctl_out "$GB16" 1 0.00M)
  vm=$(vm_out)
  # sysctl printed nothing, as where it is not macOS's, the other two values
  # alone, or a total that is no amount of memory.
  for text in '' "$(printf '%s\n' "$sysctl" | grep -v '^hw\.memsize')" "$(sysctl_out 0 1 0.00M)" "$(sysctl_out '' 1 0.00M)"; do
    out=$(reading_js "$text" "$vm" "$PS_OUT" "$show") || { fail "$out"; return; }
    [ "$out" = '{"reason":"no reading from sysctl"} false' ] ||
      fail "sysctl without the Mac's total gave something other than a reason: $out, from: $text"
  done
  # vm_stat printed nothing, its first line alone, no page size, or all but
  # one of the four counts.
  for text in '' "$(printf '%s\n' "$vm" | head -n 1)" "$(printf '%s\n' "$vm" | sed 1d)" \
    "$(printf '%s\n' "$vm" | grep -v '^Anonymous pages')" "$(printf '%s\n' "$vm" | grep -v '^Pages purgeable')" \
    "$(printf '%s\n' "$vm" | grep -v '^Pages wired down')" "$(printf '%s\n' "$vm" | grep -v '^Pages occupied by compressor')"; do
    out=$(reading_js "$sysctl" "$text" "$PS_OUT" "$show") || { fail "$out"; return; }
    [ "$out" = '{"reason":"no reading from vm_stat"} false' ] ||
      fail "vm_stat without a count gave something other than a reason: $out, from: $text"
  done
  # The total alone from sysctl, and nothing from ps: memory used is known,
  # and the pressure, the swap and what claude holds are not.
  out=$(reading_js "hw.memsize: $GB16" "$vm" '' \
    'console.log(JSON.stringify(r), Object.values(r).some(Number.isNaN), gb(r.used), gb(r.swap), gb(r.claude));') ||
    { fail "$out"; return; }
  [ "$out" = "{\"total\":$GB16,\"used\":2556690432,\"pressure\":null,\"swap\":null,\"claude\":null} false 2.4 – –" ] ||
    fail "a reading without the pressure, the swap and ps did not keep the rest, with the unknown as –: $out"
  # main.js draws the reason where the claude and swap figures go, as the CPU
  # mod draws its error, with – for memory used.
  [ -f "$MEMORY/main.js" ] || { fail "there is no herdr/mods/memory/main.js"; return; }
  grep -qF 'text_color(t.blocked).truncate().child(error)' "$MEMORY/main.js" ||
    fail "main.js does not draw the reason on one line, in the colour the CPU mod draws its error in"
}

# --- what it runs -----------------------------------------------------------

# The mod reads macOS itself, so it shows the same whether recording is on or
# off: its code runs sysctl, vm_stat and ps, each by its full path, and
# nothing else, and it names nothing of ocnus's or of the recorder's.
# reading.js imports nothing, which is what lets node run it here.
memory_mod_reads_macos_alone() {
  local f code runs want from
  for f in main.js reading.js; do
    [ -f "$MEMORY/$f" ] || { fail "there is no herdr/mods/memory/$f"; return; }
  done
  code=$(memory_code main.js reading.js)
  runs=$(grep -o 'exec([^,)]*' <<< "$code" | LC_ALL=C sort | tr '\n' ' ')
  [ "$runs" = 'exec("/bin/ps" exec("/usr/bin/vm_stat" exec("/usr/sbin/sysctl" ' ] ||
    fail "the mod does not run sysctl, vm_stat and ps alone, once each: $runs"
  for want in '"hw.memsize", "kern.memorystatus_vm_pressure_level", "vm.swapusage"' '"-axc", "-o", "rss=,comm="'; do
    grep -qF -- "$want" "$MEMORY/main.js" || fail "main.js does not ask for: $want"
  done
  for want in ocnus readings.db sqlite3 herdr-app; do
    ! grep -qiF -- "$want" <<< "$code" || fail "the mod's code names $want: $(grep -iF -- "$want" <<< "$code")"
  done
  ! grep -qw hc <<< "$code" || fail "the mod's code names hc: $(grep -w hc <<< "$code")"
  from=$(memory_code main.js | sed -n 's/^import .* from "\(.*\)";$/\1/p' | LC_ALL=C sort | tr '\n' ' ')
  [ "$from" = './reading.js gpui-base gpui-kit herdr ' ] ||
    fail "main.js imports from something other than Herdr's modules and reading.js: $from"
  ! grep -qE '^import |require\(|process\.' <<< "$(memory_code reading.js)" ||
    fail "reading.js imports something, or reads the process it runs in, so node cannot run it as Herdr does"
}

# --- the docs ---------------------------------------------------------------

# herdr/README.md's table has a row for the mod, which says which processes
# count as claude and that it is for macOS only, and its row for the default
# layout names the mod. README.md's sentence on Linux names it with the CPU
# mod. A sentence may wrap onto the next line, so README.md is read as one.
readmes_describe_the_memory_mod() {
  local row
  row=$(grep -F '| `mods/memory/` |' "$ROOT/herdr/README.md") || row=
  [ -n "$row" ] || fail "herdr/README.md's table has no row for mods/memory/"
  case $row in *'every process whose command is `claude`'*) ;;
    *) fail "the row for mods/memory/ does not say which processes count as claude: $row" ;; esac
  case $row in *'macOS only'*) ;; *) fail "the row for mods/memory/ does not say it is for macOS only: $row" ;; esac
  row=$(grep -F '| `layouts/default.json` |' "$ROOT/herdr/README.md") || row=
  case $row in *'the Memory mod'*) ;; *) fail "herdr/README.md's row for layouts/default.json does not name the Memory mod: $row" ;; esac
  grep -qE 'On +Linux, .{0,200}the Memory mod' <<< "$(tr '\n' ' ' < "$ROOT/README.md")" ||
    fail "README.md's sentence on Linux does not name the Memory mod"
}

CASES="memory_used_is_what_the_recorder_records memory_bar_is_the_share_in_use_coloured_by_pressure
  memory_counts_claude_and_swap memory_without_a_reading_gives_a_reason
  memory_mod_reads_macos_alone readmes_describe_the_memory_mod"
