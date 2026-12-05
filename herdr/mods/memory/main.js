// Live memory use, drawn as a scrolling history like the CPU mod's, which it
// sits above: memory used out of the Mac's total, a bar a reading whose
// colour is macOS's memory pressure, what the claude processes hold, and the
// swap in use.
//
// macOS only. It reads what macOS's own sysctl, vm_stat and ps print, and
// nothing that the host's recorder keeps, so it shows the same whether
// recording is on or off. What a reading is worked out from, and how, is in
// reading.js, which the tests run with node.
import { View, div } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import { exec, theme, window, checking, settings } from "herdr";
import { GB, reading, share, gb, outOf } from "./reading.js";

const SAMPLE_MS = 2000; // one reading every two seconds
const TIMEOUT_MS = 10000;
const BAR = 3; // px per reading
const GAP = 1;
const KEEP = 600; // readings kept, enough for a very wide panel
const HEIGHT = 64; // the block's own, as the layout gives it

// `herdr-app check` draws the mod once, and a reading there would run
// macOS's tools for nothing. It draws these instead: a reading at each
// pressure, so that a bar of each colour is drawn.
const SAMPLE = [
  { total: 16 * GB, used: 9.4 * GB, pressure: "normal", swap: 0, claude: 3.3 * GB },
  { total: 16 * GB, used: 13.1 * GB, pressure: "warning", swap: 1.5 * GB, claude: 4.2 * GB },
  { total: 16 * GB, used: 15.2 * GB, pressure: "critical", swap: 6 * GB, claude: 4.4 * GB },
];

// What a tool printed, or nothing when it could not be run or took too long.
// reading.js then says which tool gave no reading, in a line short enough to
// show whole, which Herdr's own words for a tool that is not there are not.
const printed = (run) => run.then((r) => r.stdout, () => "");

export default class Memory extends View {
  init(_props, cx) {
    this.samples = [];
    this.busy = false;
    this.error = null;
    this.graph = { width: 240, height: 40 };
    if (checking()) return;
    cx.timer.every(SAMPLE_MS, (cx) => this.sample(cx));
    this.sample(cx);
  }

  sample(cx) {
    // Skip while a reading is in flight or nobody can see the window.
    if (this.busy || window()?.visible === false) return;
    this.busy = true;
    cx.spawn(async (cx) => {
      try {
        const [sysctl, vmStat, ps] = await Promise.all([
          printed(exec("/usr/sbin/sysctl", ["hw.memsize", "kern.memorystatus_vm_pressure_level", "vm.swapusage"], { timeout: TIMEOUT_MS })),
          printed(exec("/usr/bin/vm_stat", [], { timeout: TIMEOUT_MS })),
          printed(exec("/bin/ps", ["-axc", "-o", "rss=,comm="], { timeout: TIMEOUT_MS })),
        ]);
        const r = reading(sysctl, vmStat, ps);
        if (r.reason) {
          this.error = r.reason;
        } else {
          this.samples.push(r);
          if (this.samples.length > KEEP) this.samples.shift();
          this.error = null;
        }
      } catch (e) {
        this.error = String(e?.message ?? e);
      }
      this.busy = false;
      cx.notify();
    });
  }

  render() {
    if (checking()) {
      // Both faces, so that a check draws each of them once: the figures
      // beside a bar of each colour, and the line that takes the figures'
      // place when there is no reading.
      return v_flex().size_full()
        .child(div().h(HEIGHT).child(this.face(SAMPLE, null, "sample")))
        .child(div().h(HEIGHT).child(this.face([], "no reading from sysctl", "none")));
    }
    return this.face(this.samples, this.error, "memory");
  }

  // The readout, and the history beside it.
  //   samples   the readings to draw, the newest last
  //   error     why there is no reading now, or null
  //   key       what the ids in it start with
  face(samples, error, key) {
    const t = theme();
    // Activity Monitor's colours for memory pressure. A reading whose
    // pressure could not be read has none of them.
    const colors = { normal: t.ansi2, warning: t.ansi3, critical: t.ansi1 };
    // With no reading now, the last one's figures would be stale.
    const last = error ? null : samples.at(-1);

    const fit = Math.max(1, Math.floor(this.graph.width / (BAR + GAP)));
    const shown = samples.slice(-fit);
    const h = Math.max(1, this.graph.height);

    const readout = v_flex().flex_none().w(132).gap(2).justify_center()
      .child(h_flex().gap(8).items_end()
        .child(div().text_size(11).text_color(t.muted).child("MEM"))
        .child(div().text_size(20).font_semibold().text_color(t.foreground).child(last ? gb(last.used) : "–"))
        .when(Boolean(last), (el) => el.child(div().text_size(11).text_color(t.muted).child(outOf(last.total)))))
      .child(error
        ? div().text_size(11).text_color(t.blocked).truncate().child(error)
        : h_flex().gap(10).text_size(11).text_color(t.muted)
            .child(div().child(last ? `claude ${gb(last.claude)}` : "claude"))
            .child(div().child(last ? `swap ${gb(last.swap)}` : "swap")));

    const bars = h_flex().id(`${key}-graph`).flex_1().h_full().min_w(0).overflow_hidden()
      .items_end().justify_end().gap(GAP).rounded(4).bg(t.surface)
      .on_size_change((size, cx) => {
        const zoom = Number(settings().zoom) || 1;
        this.graph = { width: size.width / zoom, height: size.height / zoom };
        cx.notify();
      })
      .children(shown.map((s) =>
        div().flex_none().w(BAR).h(Math.round(share(s) * h)).bg(colors[s.pressure] ?? t.muted)));

    return h_flex().size_full().px(14).py(8).gap(12).items_center()
      .bg(t.chrome).border_t(1).border_color(t.border)
      .child(readout)
      .child(bars);
  }
}
