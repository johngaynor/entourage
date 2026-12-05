// The Usage section: how much of the Claude subscription's five-hour and
// weekly usage limits is used, and when each resets. It sits above CPU in
// the default layout's sidebar, and is as small.
//
// All of that is worked out by `ocnus usage --json`, which reads what the
// status line of the agents ocnus starts on the subscription last saved.
// This mod draws what that command returns and holds no rules about the
// limits: each reset time and the reading's age arrive as text, and so does
// the one line to show when there are no numbers. A reading older than ten
// minutes says how old it is.
import { View, div } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import { exec, theme, window, checking, appHome } from "herdr";

// The reading changes at most once an agent's turn, so a read every half
// minute is fresh enough.
const READ_MS = 30000;
const TIMEOUT_MS = 10000;
// How this mod's own link into the repo that ships it ends.
const LINKED_AT = "/herdr/mods/usage";
// A limit this used shows in the warning colours.
const HIGH = 75;
const FULL = 90;

// `herdr-app check` draws the mod once, with nothing read. It is given
// this to draw, so a mistake in a row fails the check: a stale reading, one
// limit nearly used and the other reset since.
const SAMPLE = {
  read_at: 1, age: "12m", stale: true, note: null,
  five_hour: { used: 92.4, resets_at: 1, reset: false, resets: "3:40pm" },
  seven_day: { used: null, resets_at: 1, reset: true, resets: "Tue 9am" },
};

function parse(text) {
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

// What a failed command said, without the name it starts its errors with.
const said = (r) => (r.stderr || r.stdout).trim().replace(/^ocnus: /, "");

const OLD_CLI = "This ocnus is too old for Usage. Run: ocnus update";
// An ocnus from before `usage` answers with its help, not JSON.
const failure = (r) => {
  const text = said(r);
  return text.startsWith("set up and maintain") || text.startsWith("usage:") ? OLD_CLI : text || "ocnus usage failed";
};

export default class Usage extends View {
  init(_props, cx) {
    this.cmd = "ocnus"; // the one on PATH, until that cannot start
    this.view = null;
    this.error = null;
    this.busy = false;
    this.loaded = false; // whether a read has ended yet
    this.drawn = null; // what the last redraw showed, to redraw only on a change
    if (checking()) return;
    cx.timer.every(READ_MS, (cx) => this.look(cx));
    this.look(cx);
  }

  // Runs the ocnus command. One that cannot run is tried again as the
  // copy this mod is linked from: Herdr may have been started without the
  // user's PATH. `usage --json` only reads, so twice is safe.
  async ocnus(args) {
    try {
      return await exec(this.cmd, args, { timeout: TIMEOUT_MS });
    } catch (e) {
      if (this.cmd !== "ocnus") throw e;
      const link = await exec("readlink", [`${appHome()}/mods/usage`]);
      const at = link.stdout.trim();
      if (link.code !== 0 || !at.endsWith(LINKED_AT)) throw e;
      this.cmd = `${at.slice(0, -LINKED_AT.length)}/cli/ocnus`;
      return exec(this.cmd, args, { timeout: TIMEOUT_MS });
    }
  }

  // Read the usage again, unless a read is in flight or nobody can see the
  // window.
  look(cx) {
    if (this.busy || window()?.visible === false) return;
    this.busy = true;
    cx.spawn(async (cx) => {
      let view = null;
      let error = null;
      try {
        const r = await this.ocnus(["usage", "--json"]);
        const got = r.code === 0 ? parse(r.stdout) : null;
        if (got && typeof got === "object" && "five_hour" in got && "seven_day" in got) view = got;
        else error = r.code === 0 ? OLD_CLI : failure(r);
      } catch (e) {
        error = `Could not run ocnus: ${e?.message ?? e}`;
      }
      this.view = view;
      this.error = error;
      this.loaded = true;
      this.busy = false;
      // A redraw of a mod redraws the whole window, so only when what it
      // shows has changed: the age counts on, and shows only once stale.
      const drawn = JSON.stringify([view && { ...view, age: view.stale ? view.age : null }, error]);
      if (drawn !== this.drawn) {
        this.drawn = drawn;
        cx.notify();
      }
    });
  }

  // One limit, on one line: its name, how much is used, a bar of it, and
  // when it resets. A limit whose reset has passed since the reading shows
  // no number, and when it reset.
  row(name, w, t) {
    const on = w && !w.reset && typeof w.used === "number";
    const used = on ? Math.max(0, Math.min(100, w.used)) : 0;
    const color = used >= FULL ? t.blocked : used >= HIGH ? t.ansi3 : t.ansi4;
    const when = !w ? "" : w.reset ? `reset ${w.resets ?? ""}` : w.resets ?? "";
    return h_flex().flex_none().gap(8).items_center()
      .child(div().w(46).flex_none().text_size(11).text_color(t.muted).child(name))
      .child(div().w(34).flex_none().text_size(12).font_semibold()
        .text_color(on && used >= FULL ? t.blocked : t.foreground)
        .child(on ? `${Math.round(used)}%` : "–"))
      .child(div().flex_1().min_w(0).h(4).rounded(2).bg(t.surface).overflow_hidden()
        .child(div().h_full().rounded(2).bg(color).w(`${used}%`)))
      .child(div().flex_none().text_size(11).text_color(w?.reset ? t.dim : t.muted).child(when));
  }

  render() {
    const t = theme();
    const sample = checking();
    const view = sample ? SAMPLE : this.view;
    const line = (text, color) =>
      div().text_size(11).text_color(color).truncate().child(text);
    let body;
    if (!sample && !this.loaded) body = [line("Reading…", t.dim)];
    else if (!sample && this.error) body = [line(this.error, t.blocked)];
    else if (view.note) body = [line(view.note, t.dim)];
    else body = [this.row("5-hour", view.five_hour, t), this.row("Weekly", view.seven_day, t)];
    // A line height of its own, so that its three lines fit the 64px the
    // layout gives it, as small as CPU, whatever the default is.
    return v_flex().size_full().px(14).py(6).gap(2).justify_center().line_height(1.25).overflow_hidden()
      .bg(t.chrome).border_t(1).border_color(t.border)
      .child(h_flex().flex_none().justify_between().items_center().text_size(11)
        .child(div().text_color(t.muted).child("Usage"))
        .child(div().text_color(t.dim).child(view?.stale && view.age ? `read ${view.age} ago` : "")))
      .children(body);
  }
}
