// The Step counts section: how many cards are at each step, in the ocnus
// space that is showing, and how each card's agent is doing. It sits above
// Usage in the default layout's sidebar, and is about as small.
//
// All of that is worked out by `ocnus task log <space> --json`, whose
// `counts` are the steps in order, each with how many cards are on it, a mark
// for each of those cards and the text to show at its right. This mod draws
// those counts and holds no rules about hand-offs, steps or agents: where a
// card stands, what its mark is and what a step's text says all arrive from
// the command. What is its own is the drawing: a dot of its colour for each
// mark, as many dots as fit in the row, and "+N" for the rest.
import { View, div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { exec, spaces, panes, terminals, theme, layout, window, checking, appHome, settings } from "herdr";

// How often to see whether another space is showing, or Herdr's tabs have
// changed. A change in them is read at once, so an agent's state shows within
// this and a read.
const LOOK_MS = 2000;
const REREAD_MS = 6000; // how often to read the counts again
const SPACES_MS = 60000; // spaces change rarely
const TIMEOUT_MS = 10000;
// How this mod's own link into the repo that ships it ends.
const LINKED_AT = "/herdr/mods/step-counts";

const LEFT = 4; // the steps in the left column; the rest are in the right one
const COLUMN_GAP = 12;
const NAME_CH = 6.6; // px a letter of a step's name takes, to line a column's dots up
const DOT = 6; // px across a mark's dot
const DOT_GAP = 3;
const MORE_CH = 7; // px kept for each character of "+N"
const ROOM = 36; // px a row's dots are taken to have, until the row is measured

// The colour of each mark's dot: red for a card whose agent is stuck or has
// stopped, amber for one that needs the human, green for one that is ready to
// merge, and blue for one whose agent is working.
const colors = (t) => ({ stuck: t.ansi1, "needs-human": t.ansi3, ready: t.ansi2, working: t.ansi4 });

// `herdr-app check` draws the mod once, with nothing read, which would show
// one line of text and none of the rows. It is given these to draw, so a
// mistake in a row fails the check: every mark, a row with more dots than
// fit, a row with none, and a count of cards that are held. It draws a line
// under them too, as one stands in place of the rows.
const SAMPLE = {
  space: "demo",
  counts: [
    { step: "define", count: 1, marks: ["working"], text: "1" },
    { step: "plan", count: 0, marks: [], text: "0" },
    { step: "breakdown", count: 1, marks: ["needs-human"], text: "1" },
    { step: "start", count: 2, marks: [], text: "2 held" },
    { step: "build", count: 12, text: "12",
      marks: ["stuck", "needs-human", "needs-human", "working", "working", "working", "working", "working",
        "working", "working", "working", "working"] },
    { step: "review", count: 2, marks: ["needs-human", "working"], text: "2" },
    { step: "pr", count: 3, marks: ["stuck", "needs-human", "ready"], text: "3" },
  ],
};

function find(node, id) {
  if (node?.id === id) return node;
  for (const child of node?.children ?? []) {
    const found = find(child, id);
    if (found) return found;
  }
  return null;
}

// The sidebar's rail goes by its width, as in Herdr's own lists.
const narrow = () => (find(layout(), "sidebar")?.size?.px ?? Infinity) < 160;

function parse(text) {
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

// What Herdr shows of the tabs in the spaces whose folder is `folder`, on
// this computer: each tab's id and name, and each of its terminals' status
// and app. `task log` works out each card's mark from these, so a change in
// them is read at once. A pane's status has no word for hc's error, so each
// terminal's own word, from terminals(), is in it too.
function herdrSees(folder) {
  if (folder === null) return "";
  const word = new Map(terminals().map((t) => [t.address, t.status ?? null]));
  const tabs = new Set();
  const seen = [];
  for (const space of spaces()) {
    if (space.machine || space.folder !== folder) continue;
    for (const tab of space.tabs) {
      tabs.add(tab.id);
      seen.push([tab.id, tab.name]);
    }
  }
  for (const p of panes()) {
    if (p.terminal && tabs.has(p.tab)) seen.push([p.tab, p.terminal, p.status, p.app, word.get(p.terminal) ?? null]);
  }
  return JSON.stringify(seen);
}

// What a failed command said, without the name it starts its errors with.
const said = (r) => (r.stderr || r.stdout).trim().replace(/^ocnus: /, "");

const OLD_CLI = "This ocnus is too old for the step counts. Run: ocnus update";
const NOT_OCNUS = "This space is not an ocnus space.";
// An ocnus from before --json answers with its usage line, not JSON, and
// one from before the list of cards asks which card.
const failure = (r, what) => {
  const text = said(r);
  return text.startsWith("usage:") || text.startsWith("which card?") ? OLD_CLI : text || `${what} failed`;
};

// The folder of the space that is showing on this computer, or null.
const selected = () => spaces().find((s) => s.active && !s.machine)?.folder ?? null;

// How many dots to draw for a row of `marks` marks in `room` px: all of
// them when they fit, and else as many as fit beside the "+N" that stands
// for the rest.
function fit(marks, room) {
  const wide = (n) => n * DOT + Math.max(0, n - 1) * DOT_GAP;
  if (wide(marks) <= room) return marks;
  for (let n = marks - 1; n > 0; n--) {
    const more = (String(marks - n).length + 1) * MORE_CH;
    if (wide(n) + DOT_GAP + more <= room) return n;
  }
  return 0;
}

export default class StepCounts extends View {
  init(_props, cx) {
    this.cmd = "ocnus"; // the one on PATH, until that cannot start
    this.listed = null; // the spaces ocnus listed last
    this.listedAt = 0;
    this.key = null; // the folder that the counts on hand were read for
    this.space = null; // the ocnus space the shown Herdr space is, or null
    this.counts = null; // the counts read last
    this.error = null;
    this.busy = false;
    this.readAt = 0;
    this.seen = null; // what Herdr showed of the space's tabs when it was read
    this.drawn = null; // what the last redraw showed, to redraw only on a change
    this.room = {}; // the px each row has for its dots, as measured, by the row's place
    if (checking()) return;
    cx.timer.every(LOOK_MS, (cx) => this.look(cx));
    this.look(cx);
  }

  // Runs the ocnus command. One that cannot run is tried again as the
  // copy this mod is linked from: Herdr may have been started without the
  // user's PATH. Everything this mod runs only reads, so twice is safe.
  async ocnus(args) {
    try {
      return await exec(this.cmd, args, { timeout: TIMEOUT_MS });
    } catch (e) {
      if (this.cmd !== "ocnus") throw e;
      const link = await exec("readlink", [`${appHome()}/mods/step-counts`]);
      const at = link.stdout.trim();
      if (link.code !== 0 || !at.endsWith(LINKED_AT)) throw e;
      this.cmd = `${at.slice(0, -LINKED_AT.length)}/cli/ocnus`;
      return exec(this.cmd, args, { timeout: TIMEOUT_MS });
    }
  }

  // Read the counts again when another space is showing, when Herdr's tabs
  // in the space have changed, or when what is on hand is stale: so does a
  // read that failed, which is tried again. A space that is not an ocnus
  // space is looked up again only as often as the spaces are listed. Nothing
  // is read while nobody can see the section.
  look(cx) {
    if (this.busy || window()?.visible === false || narrow()) return;
    const folder = selected();
    const key = folder ?? "";
    const seen = herdrSees(folder);
    const stale = this.space || this.error
      ? Date.now() - this.readAt >= REREAD_MS || seen !== this.seen
      : Date.now() - this.readAt >= SPACES_MS;
    if (key === this.key && !stale) return;
    this.busy = true;
    cx.spawn(async (cx) => {
      let space = null;
      let counts = null;
      let error = null;
      try {
        if (!this.listed || Date.now() - this.listedAt >= SPACES_MS) {
          const r = await this.ocnus(["space", "ls", "--json"]);
          const list = r.code === 0 ? parse(r.stdout)?.spaces : null;
          if (Array.isArray(list)) {
            this.listed = list;
            this.listedAt = Date.now();
          } else {
            error = r.code === 0 ? OLD_CLI : failure(r, "ocnus space ls");
          }
        }
        space = (this.listed ?? []).find((s) => s.folder === folder)?.name ?? null;
        if (!error && space) {
          const r = await this.ocnus(["task", "log", space, "--json"]);
          const got = r.code === 0 ? parse(r.stdout) : null;
          // An ocnus from before the counts gives the list without them.
          if (Array.isArray(got?.counts)) counts = got.counts;
          else error = r.code === 0 ? OLD_CLI : failure(r, "ocnus task log");
        }
      } catch (e) {
        error = `Could not run ocnus: ${e?.message ?? e}`;
      }
      this.key = key;
      this.space = space;
      this.counts = counts;
      this.error = error;
      this.readAt = Date.now();
      this.seen = seen;
      this.busy = false;
      // A redraw of a mod redraws the whole window, so only when what it
      // shows has changed.
      const drawn = JSON.stringify([key, space, counts, error]);
      if (drawn !== this.drawn) {
        this.drawn = drawn;
        cx.notify();
      }
      // A space chosen while this was being read is read now, not at the
      // next look.
      if ((selected() ?? "") !== key) this.look(cx);
    });
  }

  // One step, on one line: its name, a dot for each of its cards, as many as
  // fit, with "+N" for the rest, and its text at the right. `i` is its place
  // among the steps, and `name` the px its column gives a name.
  row(c, i, t, name) {
    const marks = Array.isArray(c.marks) ? c.marks : [];
    const color = colors(t);
    const shown = fit(marks.length, this.room[i] ?? ROOM);
    const rest = marks.length - shown;
    return h_flex().flex_none().gap(6).items_center()
      .child(div().flex_none().min_w(name).text_color(t.muted).child(String(c.step ?? "")))
      .child(h_flex().id(`dots-${i}`).flex_1().min_w(0).gap(DOT_GAP).items_center().overflow_hidden()
        // The room the dots have, measured. The size is in window px.
        .on_size_change((size, cx) => {
          const room = size.width / (Number(settings().zoom) || 1);
          const was = this.room[i] ?? ROOM;
          this.room[i] = room;
          if (fit(marks.length, room) !== fit(marks.length, was)) cx.notify();
        })
        .children(marks.slice(0, shown).map((m) =>
          div().flex_none().size(DOT).rounded(DOT / 2).bg(color[m] ?? t.dim)))
        .when(rest > 0, (el) => el.child(div().flex_none().text_color(t.dim).child(`+${rest}`))))
      .child(div().flex_none().text_color(c.count > 0 ? t.foreground : t.dim).child(String(c.text ?? "")));
  }

  render() {
    const t = theme();
    // The block and the line above it, as Usage and CPU have theirs.
    const block = () => v_flex().size_full().bg(t.chrome).border_t(1).border_color(t.border);
    // The sidebar's rail has room for the line alone.
    if (narrow()) return block();
    const sample = checking();
    const counts = (sample ? SAMPLE.counts : this.counts) ?? [];
    // A column of rows, with the room for a name that its longest one needs.
    const column = (from, to) => {
      const rows = counts.slice(from, to);
      const name = Math.ceil(Math.max(0, ...rows.map((c) => String(c.step ?? "").length)) * NAME_CH);
      return v_flex().flex_1().min_w(0).overflow_hidden()
        .children(rows.map((c, i) => this.row(c, from + i, t, name)));
    };
    const rows = () => h_flex().flex_none().gap(COLUMN_GAP).items_start()
      .child(column(0, LEFT))
      .child(column(LEFT, counts.length));
    // The one line that stands in place of the rows.
    const line = (text, color) => div().flex_none().text_color(color).whitespace_normal().child(text);
    let body;
    if (sample) body = [rows(), line(NOT_OCNUS, t.dim)];
    else if ((selected() ?? "") !== this.key) body = [line("Reading…", t.dim)];
    else if (this.error) body = [line(this.error, t.blocked)];
    else if (!this.space) body = [line(NOT_OCNUS, t.dim)];
    else body = [rows()];
    // A line height of its own, so that the four rows of the left column fit
    // the 72px the layout gives the section, whatever the default is.
    return block().px(14).py(6).justify_center().line_height(1.25).overflow_hidden().text_size(11)
      .children(body);
  }
}
