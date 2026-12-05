// The Memory mod's arithmetic: from what macOS's tools print to a reading,
// and from a reading to what main.js draws of it. It is apart from main.js,
// and imports nothing, so that the tests can run it with node
// (test/memory.sh). So it uses only what any JavaScript has: nothing of
// Herdr's, and nothing of node's.

export const GB = 1024 ** 3;
// What `sysctl kern.memorystatus_vm_pressure_level` prints. macOS has these
// three levels and no other.
const PRESSURE = { 1: "normal", 2: "warning", 4: "critical" };
// The units `sysctl vm.swapusage` writes an amount in, in bytes.
const UNIT = { K: 1024, M: 1024 ** 2, G: GB };
// The counts of vm_stat's that memory used is worked out from, each by the
// name its line starts with.
const COUNTS = ["Anonymous pages", "Pages purgeable", "Pages wired down", "Pages occupied by compressor"];

// One of vm_stat's counts, in pages, or null when it has no line for it.
function pages(vmStat, name) {
  const m = vmStat.match(new RegExp(`^${name}:\\s+(\\d+)\\.?\\s*$`, "m"));
  return m ? Number(m[1]) : null;
}

// The reading that the three tools' output gives:
//   sysctl   what sysctl prints for hw.memsize, vm.swapusage and
//            kern.memorystatus_vm_pressure_level, each after its name
//   vmStat   what vm_stat prints
//   ps       what `ps -axc -o rss=,comm=` prints: each process's resident
//            memory in KB, then its command's name
// It is { total, used, pressure, swap, claude }: bytes, but for the
// pressure, which is "normal", "warning" or "critical".
//
// Memory used is counted as Activity Monitor's Memory Used counts it, which
// is how the host's recorder counts mem_used_mb (cli/lib/host.sh): the
// anonymous pages less the purgeable ones, plus the wired ones and those the
// compressor occupies. claude is the resident memory of every process whose
// command is exactly claude, and 0 when ps lists none.
//
// Without the Mac's total or memory used there is nothing to draw, so the
// reading is { reason } instead: one short line that says which tool gave
// none. Any other value that cannot be read is null, and the rest of the
// reading is kept.
export function reading(sysctl = "", vmStat = "", ps = "") {
  const total = Number(sysctl.match(/^hw\.memsize:\s*(\d+)\s*$/m)?.[1] ?? 0);
  if (!(total > 0)) return { reason: "no reading from sysctl" };

  const page = Number(vmStat.match(/page size of (\d+) bytes/)?.[1] ?? 0);
  const counts = COUNTS.map((name) => pages(vmStat, name));
  if (!(page > 0) || counts.includes(null)) return { reason: "no reading from vm_stat" };
  const [anonymous, purgeable, wired, compressor] = counts;

  const level = sysctl.match(/^kern\.memorystatus_vm_pressure_level:\s*(\d+)\s*$/m)?.[1];
  const swap = sysctl.match(/^vm\.swapusage:.*\bused = (\d+(?:\.\d+)?)([KMG])/m);

  // ps lists every process, so one that lists none did not run.
  let listed = 0;
  let held = 0;
  for (const line of ps.split("\n")) {
    const m = line.match(/^\s*(\d+)\s+(.*?)\s*$/);
    if (!m) continue;
    listed += 1;
    if (m[2] === "claude") held += Number(m[1]) * 1024;
  }

  return {
    total,
    used: (anonymous - purgeable + wired + compressor) * page,
    pressure: PRESSURE[level] ?? null,
    swap: swap ? Math.round(Number(swap[1]) * UNIT[swap[2]]) : null,
    claude: listed ? held : null,
  };
}

// The share of the Mac's memory in use, which is how high a reading's bar
// is: from 0 to 1, whatever the counts say.
export const share = (r) => Math.min(1, Math.max(0, r.used / r.total));

// An amount of memory as the readout writes it, in GB to one decimal: 9.4.
// None at all is 0, so that no claude process, or no swap in use, reads as
// none and not as 0.0, which is an amount too small to show. One that could
// not be read is –.
export function gb(bytes) {
  if (bytes == null) return "–";
  return bytes === 0 ? "0" : (bytes / GB).toFixed(1);
}

// The Mac's total as the readout writes it after memory used: / 16 GB. A
// whole number of GB has no decimal.
export const outOf = (total) => `/ ${Math.round((total / GB) * 10) / 10} GB`;
