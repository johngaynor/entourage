// The Test runs section: the runs of ocnus's own tests going on this
// machine, a row each, and which way `ocnus tests` is set. It sits under CPU
// in the default layout's sidebar, and is as tall as what it shows: one line
// with no run going, and a row taller for each run going.
//
// All of that is worked out by `ocnus tests ls --json`, which reads the pool
// test/run.sh keeps the runs in. This mod draws what that command returns
// and holds no rules about the runs: each run's name, what it is doing, its
// mark and what the mark means, how long ago it started and the processors
// it holds all arrive as text, and so does the line to show with no run
// going. How tall the block may grow, and how many rows show, is worked out
// in fit.js, which the tests run with node. The mod resizes its own block to
// that, and Herdr keeps the size as a click of the layout's, never in the
// layout's file.
import { View, div } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import { exec, run, theme, window, layout, settings, checking, appHome } from "herdr";
import { find, room, fit, below, height } from "./fit.js";

// A run that starts, ends or gets its turn shows within this and a read.
const READ_MS = 2000;
const TIMEOUT_MS = 10000;
// The mod, as a layout's block names it.
const MOD = "test-runs";
// How this mod's own link into the repo that ships it ends.
const LINKED_AT = "/herdr/mods/test-runs";

// `herdr-app check` draws the mod once, with nothing read. It is given
// this to draw, so a mistake in a row fails the check: a run in each state,
// two of them marked old mode, and more runs than there is room for.
const SAMPLE = {
  tests: "queue", cpus: 10, note: null,
  runs: [
    { number: 1, pid: 101, name: "LAB-248", state: "turn", doing: "its turn", mark: null, tip: null, age: "4m 10s", holds: "10/10" },
    { number: 2, pid: 102, name: "ocnus", state: "share", doing: "sharing", mark: "old mode",
      tip: "Started before the switch to queue, so it still shares the processors", age: "3m 02s", holds: "2/10" },
    { number: 3, pid: 103, name: "LAB-7", state: "jobs", doing: "OCNUS_TEST_JOBS", mark: "old mode",
      tip: "Started before the switch to queue, so it still runs beside the runs ahead of it", age: "1m 05s", holds: "4/10" },
    { number: 4, pid: 104, name: "ABC-9", state: "wait", doing: "waiting", mark: null, tip: null, age: "50s", holds: "0/10" },
    { number: 5, pid: 105, name: "LAB-12", state: "wait", doing: "waiting", mark: null, tip: null, age: "12s", holds: "0/10" },
    { number: 6, pid: 106, name: "LAB-13", state: "wait", doing: "waiting", mark: null, tip: null, age: "3s", holds: "0/10" },
  ],
};
// Room for four of the sample's six rows, and the line that says there are
// two more.
const SAMPLE_FIT = fit(6, height(6));

function parse(text) {
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

// What a failed command said, without the name it starts its errors with.
const said = (r) => (r.stderr || r.stdout).trim().replace(/^ocnus: /, "");

const OLD_CLI = "This ocnus is too old for Test runs. Run: ocnus update";
// An ocnus from before `tests ls` answers `tests ls --json` with the usage
// of `tests`, and one from before `tests` with its help, not JSON.
const failure = (r) => {
  const text = said(r);
  return text.startsWith("set up and maintain") || text.startsWith("usage:") ? OLD_CLI : text || "ocnus tests ls failed";
};

// The sidebar's rail goes by its width, as in Herdr's own lists.
const narrow = () => (find(layout(), (n) => n.id === "sidebar")?.node.size?.px ?? Infinity) < 160;

export default class TestRuns extends View {
  init(_props, cx) {
    this.cmd = "ocnus"; // the one on PATH, until that cannot start
    this.view = null;
    this.error = null;
    this.busy = false;
    this.loaded = false; // whether a read has ended yet
    this.tall = null; // the window's height in the layout's px, as last drawn
    this.shown = fit(0, null); // how many rows show, how many more there are, and the block's px
    this.drawn = null; // what the last redraw showed, to redraw only on a change
    if (checking()) return;
    cx.timer.every(READ_MS, (cx) => this.look(cx));
    this.look(cx);
  }

  // Runs the ocnus command. One that cannot run is tried again as the
  // copy this mod is linked from: Herdr may have been started without the
  // user's PATH. `tests ls --json` only reads, so twice is safe.
  async ocnus(args) {
    try {
      return await exec(this.cmd, args, { timeout: TIMEOUT_MS });
    } catch (e) {
      if (this.cmd !== "ocnus") throw e;
      const link = await exec("readlink", [`${appHome()}/mods/${MOD}`]);
      const to = link.stdout.trim();
      if (link.code !== 0 || !to.endsWith(LINKED_AT)) throw e;
      this.cmd = `${to.slice(0, -LINKED_AT.length)}/cli/ocnus`;
      return exec(this.cmd, args, { timeout: TIMEOUT_MS });
    }
  }

  // Read the runs again, unless a read is in flight or nobody can see the
  // window, then fit the block to what it shows.
  look(cx) {
    if (this.busy || window()?.visible === false) return;
    this.busy = true;
    cx.spawn(async (cx) => {
      let view = null;
      let error = null;
      try {
        const r = await this.ocnus(["tests", "ls", "--json"]);
        const got = r.code === 0 ? parse(r.stdout) : null;
        if (got && typeof got === "object" && Array.isArray(got.runs)) view = got;
        else error = r.code === 0 ? OLD_CLI : failure(r);
      } catch (e) {
        error = `Could not run ocnus: ${e?.message ?? e}`;
      }
      this.view = view;
      this.error = error;
      this.loaded = true;
      this.busy = false;
      this.size();
      // A redraw of a mod redraws the whole window, so only when what it
      // shows has changed, such as the age of a run going.
      const drawn = JSON.stringify([view, error, this.shown]);
      if (drawn !== this.drawn) {
        this.drawn = drawn;
        cx.notify();
      }
    });
  }

  // Fit the block to what it shows: a row for each run going, when the
  // window has room for them all, and never less than one line, which is
  // all it is on the sidebar's rail and when the runs cannot be read. Its
  // block is the one of the shown layout that places this mod.
  size() {
    const count = this.error || narrow() ? 0 : this.view?.runs.length ?? 0;
    const at = find(layout(), (n) => n.content?.mod === MOD);
    this.shown = fit(count, room(at, this.tall));
    const px = this.shown.px;
    if (px === null || !at?.node.id || Math.abs((at.node.size?.px ?? 0) - px) < 0.5) return;
    try {
      run("layout.resize", { id: at.node.id, px });
    } catch {
      // The block keeps the size it has, and shows what fits in it.
    }
  }

  // Note the window's height in the layout's px, which the block's room is
  // worked out from. Herdr's own global window gives it, only while a mod
  // draws; the window this mod imports from Herdr hides that name.
  measure() {
    try {
      const tall = globalThis.window.viewport_size().height / (Number(settings().zoom) || 1);
      if (tall > 0) this.tall = tall;
    } catch {
      // A Herdr without it: the block keeps the size it has.
    }
  }

  // A run on one line: its name, what it is doing with its mark after it,
  // how long ago it started, and the processors it holds. What the mark
  // means is the row's tooltip.
  row(r, t) {
    return h_flex().id(`test-run-${r.number}-${r.pid}`).flex_none().gap(6).items_center()
      .when(Boolean(r.tip), (el) => el.tooltip(r.tip))
      .child(div().w(56).flex_none().text_color(t.foreground).truncate().child(r.name ?? ""))
      .child(h_flex().flex_1().min_w(0).gap(4).items_center()
        .child(div().min_w(0).text_color(t.muted).truncate().child(r.doing ?? ""))
        .when(Boolean(r.mark), (el) => el.child(div().flex_none().text_color(t.ansi3).child(r.mark))))
      .child(div().flex_none().text_color(t.dim).child(r.age ?? ""))
      .child(h_flex().min_w(30).flex_none().justify_end().text_color(t.muted).child(r.holds ?? ""));
  }

  // The section: its first line, a row for each run that shows, in the order
  // the command gives them, and how many more runs there are. view is what
  // `tests ls --json` gave, error what went wrong reading it, and shown what
  // fit gives for it. With 11px text at a line height of 1.25, every line is
  // as tall as fit.js counts it.
  face(t, view, error, shown, loaded) {
    const runs = error ? [] : view?.runs ?? [];
    const more = `+${shown.more} more`;
    const note = (text, color) => div().flex_1().min_w(0).text_color(color).truncate().child(text);
    // Between the title and the setting: that it is reading, what went
    // wrong, that no run is going, or how many more runs there are when the
    // block has no line for that.
    let middle = div().flex_1();
    if (!loaded) middle = note("Reading…", t.dim);
    else if (error) middle = div().id("test-runs-error").flex_1().min_w(0).text_color(t.blocked).truncate().tooltip(error).child(error);
    else if (view?.note) middle = note(view.note, t.dim);
    else if (shown.more > 0 && !below(shown)) middle = note(more, t.dim);
    return v_flex().size_full().px(14).py(6).gap(2).line_height(1.25).overflow_hidden()
      .text_size(11).bg(t.chrome).border_t(1).border_color(t.border)
      .child(h_flex().flex_none().gap(8).items_center()
        .child(div().flex_none().text_color(t.muted).child("Test runs"))
        .child(middle)
        .child(div().flex_none().text_color(t.dim).child(error ? "" : view?.tests ?? "")))
      .children(runs.slice(0, shown.rows).map((r) => this.row(r, t)))
      .when(below(shown), (el) => el.child(div().flex_none().text_color(t.dim).child(more)));
  }

  // On the sidebar's rail there is no room for the rows: how many runs are
  // going, on its one line, or a mark when they cannot be read, with the
  // words in its tooltip.
  rail(t, view, error, loaded) {
    const count = view?.runs.length ?? 0;
    const words = view?.note ?? `${count} test run${count === 1 ? "" : "s"} going`;
    return v_flex().size_full().py(6).line_height(1.25).overflow_hidden().items_center()
      .text_size(11).bg(t.chrome).border_t(1).border_color(t.border)
      .child(error
        ? div().id("test-runs-error").text_color(t.blocked).tooltip(error).child("!")
        : div().id("test-runs-count").text_color(count ? t.foreground : t.dim)
          .tooltip(loaded ? words : "Reading…").child(loaded ? String(count) : "…"));
  }

  // What `herdr-app check` draws: each face of the section once, so that a
  // mistake in any of them fails the check. The sample, with a line for how
  // many more runs there are; no run going; a failure; the sample in one
  // line, which then says how many more there are; reading; and the rail.
  checked(t) {
    const one = height(1);
    const none = { tests: "share", cpus: 10, note: "No test runs going", runs: [] };
    const tight = fit(SAMPLE.runs.length, one);
    const face = (shown, view, error, loaded = true) =>
      div().h(shown.px).flex_none().child(this.face(t, view, error, shown, loaded));
    return v_flex().size_full()
      .child(face(SAMPLE_FIT, SAMPLE, null))
      .child(face(fit(0, one), none, null))
      .child(face(fit(0, one), null, OLD_CLI))
      .child(face(tight, SAMPLE, null))
      .child(face(fit(0, one), null, null, false))
      .child(div().w(44).h(one).flex_none().child(this.rail(t, SAMPLE, null, true)));
  }

  render() {
    const t = theme();
    if (checking()) return this.checked(t);
    this.measure();
    if (narrow()) return this.rail(t, this.view, this.error, this.loaded);
    return this.face(t, this.view, this.error, this.shown, this.loaded);
  }
}
