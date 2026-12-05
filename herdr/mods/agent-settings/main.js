// Ocnus's settings: a cog at the right end of the tab bar, and the popup
// it opens, which shows them and changes them. One mod, two faces: the popup
// is the same mod again, with props { menu: true }.
//
// The popup shows the model and effort each of ocnus's agent profiles
// runs on, then the breakdown approval, whether the watch starts blocked
// cards, archiving, how the test runs use the processors and which account
// the agents run on. What the profiles are,
// what each is set to, and which models and efforts there are to choose
// from, are the ocnus command's to say: `ocnus profile ls --json`. A
// change is made with `ocnus profile set <profile> <model|effort>
// <value>`, which refuses a value it does not take. Each of the other five is
// read with its own command's --json and set with that command, as SETTINGS
// lists. This mod draws what ocnus answers and holds no rules of its
// own: it reads no file, so it and the command cannot disagree.
import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { exec, theme, props, openOverlay, closeOverlay, checking, appHome } from "herdr";

const TIMEOUT_MS = 10000;
const ROW = 28;
const DIVIDER = 9; // the line between the profiles and the settings, with its margins
const ERROR_LINE = 36; // one line of what ocnus said, with its margin and padding
const WIDTH = 330;
// Tall enough to show the header, the four profiles, the divider and the
// five settings without scrolling, with one line of error below them: ten
// rows, the 1px gap between each two of the body's eleven children, and the
// popup's padding, 4px at the top and at the bottom.
const HEIGHT = 10 * ROW + DIVIDER + 10 * 1 + ERROR_LINE + 2 * 4;
// The width of a setting's two values, which share it evenly: wide enough
// for "subscription".
const SWITCH = 168;
// How this mod's own link into the repo that ships it ends.
const LINKED_AT = "/herdr/mods/agent-settings";
const OLD_CLI = "This ocnus cannot show its settings in Herdr. Run: ocnus update";

// The settings below the profiles. Each is read with its command's --json,
// and value() takes what it is set to from that JSON. A setting has two
// values, and a click on the one not set runs its command.
const SETTINGS = [
  {
    key: "approval",
    name: "Breakdown approval",
    hint: "Whether breakdown asks you to approve each card. Off, it approves a card it has no doubt about and starts its build phase",
    read: ["approval", "--json"],
    value: (got) => got?.approval?.breakdown,
    values: [
      { is: true, label: "on", set: ["approval", "--breakdown", "on"] },
      { is: false, label: "off", set: ["approval", "--breakdown", "off"] },
    ],
  },
  {
    key: "chain",
    name: "Start blocked cards",
    hint: "Whether ocnus's watch starts each card once the cards that block it are done. Off, a card task start held waits in Todo until you start it",
    read: ["chain", "--json"],
    value: (got) => got?.chain,
    values: [
      { is: true, label: "on", set: ["chain", "on"] },
      { is: false, label: "off", set: ["chain", "off"] },
    ],
  },
  {
    key: "archive",
    name: "Archiving",
    hint: "Whether recording a card's merge archives it in Linear, and every other closed card of the space's teams",
    read: ["linear", "archive", "--json"],
    value: (got) => got?.archive,
    values: [
      { is: true, label: "on", set: ["linear", "archive", "on"] },
      { is: false, label: "off", set: ["linear", "archive", "off"] },
    ],
  },
  {
    key: "tests",
    name: "Test runs",
    hint: "Whether the runs of ocnus's own tests on this machine share its processors, or go one at a time",
    read: ["tests", "--json"],
    value: (got) => got?.tests,
    values: [
      { is: "share", label: "share", set: ["tests", "share"] },
      { is: "queue", label: "queue", set: ["tests", "queue"] },
    ],
  },
  {
    key: "billing",
    name: "Billing",
    hint: "Which account the agents task new and task build start run on: your Claude subscription, or the Anthropic API key saved with ocnus billing key",
    read: ["billing", "--json"],
    value: (got) => got?.billing,
    values: [
      { is: "subscription", label: "subscription", set: ["billing", "subscription"] },
      { is: "api", label: "API key", set: ["billing", "api"] },
    ],
  },
];

// `herdr-app check` draws the mod once, with no ocnus to ask. It draws
// the button, the popup's list, its choices and the settings from these
// instead.
const SAMPLE = {
  profiles: [
    { name: "write-up", model: "opus", effort: "xhigh", for: "task new" },
    { name: "build", model: "sonnet", effort: "high", for: "task build" },
    { name: "reviewer", model: "claude-opus-5-5", effort: "xhigh", for: "the ocnus-reviewer subagent" },
    { name: "verifier", model: "opus", effort: "max", for: "the ocnus-verifier subagent" },
  ],
  models: ["fable", "opus", "sonnet", "haiku"],
  efforts: ["low", "medium", "high", "xhigh", "max"],
  values: { approval: true, chain: true, archive: false, tests: "share", billing: "subscription" },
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
// An ocnus from before `profile`, or `approval`, answers with its help
// text, not JSON, and one from before `tests --json` refuses the --json.
const failure = (r, what) => {
  const text = said(r);
  return text.startsWith("usage:") || text.startsWith("set up and maintain") || text.startsWith("'--json' is not")
    ? OLD_CLI : text || `${what} failed`;
};

// The choices for a profile's model or effort: ocnus's list, and for a
// model the profile's own when it is a full name the list does not have.
function choices(list, profile, field) {
  if (field === "effort") return list.efforts ?? [];
  const models = [...(list.models ?? [])];
  if (profile.model && !models.includes(profile.model)) models.push(profile.model);
  return models;
}

export default class AgentSettings extends View {
  init(_props, cx) {
    this.cmd = "ocnus"; // the one on PATH, until that cannot start
    this.list = null; // what `profile ls --json` answered
    this.values = {}; // what each setting is set to, by its key; none when its read failed
    this.error = null; // what went wrong last, in ocnus's words
    this.picking = null; // { profile, field } whose choices are shown
    this.busy = false; // a read or a change is running
    if (checking() || !props()?.menu) return;
    this.refresh(cx);
  }

  // Runs the ocnus command. One that cannot start is tried again as the
  // copy this mod is linked from: Herdr may have been started without the
  // user's PATH, so the first run never happened. The reads run side by side,
  // so each goes by the command it tried, not by this.cmd, which another may
  // have changed since.
  async ocnus(args) {
    const tried = this.cmd;
    try {
      return await exec(tried, args, { timeout: TIMEOUT_MS });
    } catch (e) {
      if (tried !== "ocnus") throw e;
      const link = await exec("readlink", [`${appHome()}/mods/agent-settings`]);
      const at = link.stdout.trim();
      if (link.code !== 0 || !at.endsWith(LINKED_AT)) throw e;
      this.cmd = `${at.slice(0, -LINKED_AT.length)}/cli/ocnus`;
      return exec(this.cmd, args, { timeout: TIMEOUT_MS });
    }
  }

  // Reads the profiles and the settings, all at the same time. Keeps what
  // each answered; a setting whose read failed has no value until the next
  // read. Returns what went wrong, each message once, or null.
  async read() {
    const [profiles, ...settings] = await Promise.all([
      this.ask(["profile", "ls", "--json"], (got) => (Array.isArray(got?.profiles) ? got : undefined)),
      ...SETTINGS.map((setting) => this.ask(setting.read, setting.value)),
    ]);
    if (profiles.got !== undefined) this.list = profiles.got;
    SETTINGS.forEach((setting, i) => { this.values[setting.key] = settings[i].got; });
    const errors = [...new Set([profiles, ...settings].map((a) => a.error).filter(Boolean))];
    return errors.length ? errors.join("\n") : null;
  }

  // Runs one read, and answers { got }, what take() finds in the JSON it
  // printed, or { error }, in ocnus's words.
  async ask(args, take) {
    try {
      const r = await this.ocnus(args);
      const got = r.code === 0 ? take(parse(r.stdout)) : undefined;
      if (got !== undefined) return { got };
      return { error: r.code === 0 ? OLD_CLI : failure(r, `ocnus ${args.join(" ")}`) };
    } catch (e) {
      return { error: `Could not run ocnus: ${e?.message ?? e}` };
    }
  }

  refresh(cx) {
    if (this.busy) return;
    this.busy = true;
    cx.spawn(async (cx) => {
      this.error = await this.read();
      this.busy = false;
      cx.notify();
    });
  }

  // Sets one value with ocnus, then reads the profiles and the settings
  // again, so what is shown is what the file now holds.
  set(profile, field, value, cx) {
    this.picking = null;
    if (this.busy || profile[field] === value) {
      cx.notify();
      return;
    }
    this.busy = true;
    cx.notify();
    cx.spawn(async (cx) => {
      let failed = null;
      try {
        const r = await this.ocnus(["profile", "set", profile.name, field, value]);
        if (r.code !== 0) failed = failure(r, "ocnus profile set");
      } catch (e) {
        failed = `Could not run ocnus: ${e?.message ?? e}`;
      }
      const unread = await this.read();
      this.error = failed ?? unread;
      this.busy = false;
      cx.notify();
    });
  }

  // Sets a setting to one of its values with its command, then reads
  // everything again, as set() does, so what is shown is what the file now
  // holds.
  toggle(setting, to, cx) {
    if (this.busy || this.values[setting.key] === undefined || this.values[setting.key] === to.is) return;
    this.busy = true;
    cx.notify();
    cx.spawn(async (cx) => {
      let failed = null;
      try {
        const r = await this.ocnus(to.set);
        if (r.code !== 0) failed = failure(r, `ocnus ${to.set.join(" ")}`);
      } catch (e) {
        failed = `Could not run ocnus: ${e?.message ?? e}`;
      }
      const unread = await this.read();
      this.error = failed ?? unread;
      this.busy = false;
      cx.notify();
    });
  }

  render() {
    if (checking()) {
      // Every face, so that a check draws each of them once.
      // The last is a read going on, with the tests setting unread.
      const { tests: _unread, ...some } = SAMPLE.values;
      return v_flex().size_full().child(div().h(42).child(this.button()))
        .child(this.menu({ list: SAMPLE, values: SAMPLE.values, error: "A sample of what ocnus says when it refuses.\nAnd a second thing it said.", picking: null, busy: false }, "rows"))
        .child(this.menu({ list: SAMPLE, values: SAMPLE.values, error: null, picking: { profile: "reviewer", field: "model" }, busy: true }, "pick"))
        .child(this.menu({ list: SAMPLE, values: some, error: null, picking: null, busy: true }, "busy"));
    }
    if (!props()?.menu) return this.button();
    return this.menu(this, "menu");
  }

  // The button, at the right end of the tab bar, drawn as the tab bar is: a
  // cog, which takes the colour of the text around it.
  button() {
    const t = theme();
    return h_flex().size_full().px(10).items_center().justify_end().bg(t.chrome).border_b(1).border_color(t.border)
      .child(h_flex().id("agent-settings").h(26).px(8).gap(6).flex_none().items_center().rounded(6)
        .text_size(12).text_color(t.muted).tooltip("Open ocnus's settings")
        .accessibility_label("Open ocnus's settings")
        .hover((s) => s.bg(t.hover).text_color(t.foreground))
        .on_click(() => openOverlay({
          mod: "agent-settings", kind: "popup", width: WIDTH, height: HEIGHT, props: { menu: true },
        }))
        .child(svg("mods/agent-settings/cog.svg").size(14).flex_none())
        .child(div().text_color(t.dim).child("▾")));
  }

  // The popup: a row for each profile, then one for each setting, or the
  // choices for one of a profile's values.
  //   s     what to draw: { list, values, error, picking, busy }
  //   key   what the ids in it start with
  menu(s, key) {
    const t = theme();
    const profiles = s.list?.profiles ?? [];
    const picked = s.picking && profiles.find((p) => p.name === s.picking.profile);
    const title = picked ? `${picked.name}: ${s.picking.field}` : "Ocnus settings";
    const header = h_flex().h(ROW).flex_none().px(8).gap(8).items_center()
      .when(Boolean(picked), (el) => el.child(div().id(`${key}-back`).flex_none().px(4).rounded(4)
        .text_color(t.muted).cursor_pointer().hover((h) => h.bg(t.hover).text_color(t.foreground))
        .on_click((_e, cx) => { this.picking = null; cx.notify(); })
        .child("‹")))
      .child(div().flex_1().min_w(0).truncate().text_color(t.foreground).font_medium().child(title))
      .child(div().flex_none().text_size(11).text_color(t.dim)
        .child(s.busy ? "Saving…" : picked ? "" : "model · effort"));
    const items = [];
    if (picked) {
      const current = picked[s.picking.field];
      for (const value of choices(s.list, picked, s.picking.field)) {
        const on = value === current;
        items.push(h_flex().id(`${key}-choice-${value}`).h(ROW).flex_none().px(8).gap(8).items_center().rounded(4)
          .cursor_pointer().hover((h) => h.bg(t.hover))
          .on_click((_e, cx) => this.set(picked, s.picking.field, value, cx))
          .child(div().w(12).flex_none().text_color(t.accent).child(on ? "✓" : ""))
          .child(div().flex_1().min_w(0).truncate().text_color(on ? t.foreground : t.muted).child(value)));
      }
    } else if (!s.list && !s.error) {
      items.push(div().px(8).py(6).text_color(t.dim).child("Loading…"));
    } else {
      for (const p of profiles) items.push(this.row(p, s.busy, key, t));
      items.push(div().h(1).flex_none().mx(8).my(4).bg(t.border));
      for (const setting of SETTINGS) items.push(this.settingRow(setting, s.values?.[setting.key], s.busy, key, t));
    }
    if (s.error) {
      items.push(v_flex().id(`${key}-error`).mt(6).px(8).py(4).gap(4).text_size(11.5).text_color(t.blocked)
        .children(s.error.split("\n").map((line) => div().whitespace_normal().child(line))));
    }
    return v_flex().size_full().min_h(0).p(4).bg(t.popover).text_size(12)
      .child(header)
      .child(v_flex().id(`${key}-body`).flex_1().min_h(0).gap(1).overflow_y_scrollbar().children(items));
  }

  // A profile's row: its name, and its model and effort, each a button that
  // shows the choices for it.
  row(p, busy, key, t) {
    const value = (field, width) => h_flex().id(`${key}-${p.name}-${field}`).w(width).h(22).flex_none().px(7)
      .items_center().rounded(5).border_1().border_color(t.input).bg(t.raised).text_color(t.foreground)
      .when(busy, (el) => el.opacity(0.5))
      .when(!busy, (el) => el.cursor_pointer().hover((h) => h.bg(t.hover))
        .on_click((_e, cx) => { this.picking = { profile: p.name, field }; cx.notify(); }))
      .child(div().flex_1().min_w(0).truncate().child(p[field]))
      .child(div().flex_none().text_color(t.dim).child("▾"));
    return h_flex().id(`${key}-${p.name}`).h(ROW).flex_none().px(8).gap(6).items_center()
      .child(div().id(`${key}-${p.name}-name`).flex_1().min_w(0).truncate().text_color(t.foreground)
        .tooltip(p.for ? `Runs ${p.for}` : p.name).child(p.name))
      .child(value("model", 128))
      .child(value("effort", 74));
  }

  // A setting's row: its name, which says what it does on hover, and its two
  // values side by side, the one it is set to marked. A click on the other
  // sets it. With no value, when ocnus could not read it, neither is
  // marked and neither can be clicked.
  settingRow(setting, current, busy, key, t) {
    const known = current !== undefined;
    const choice = (v) => {
      const on = known && v.is === current;
      return div().id(`${key}-${setting.key}-${v.label}`).flex_1().h_full().flex().items_center().justify_center()
        .rounded(3).text_color(on ? t.foreground : t.muted)
        .when(on, (el) => el.bg(t.selected))
        .when(known && !on && !busy, (el) => el.cursor_pointer().hover((h) => h.bg(t.hover).text_color(t.foreground))
          .on_click((_e, cx) => this.toggle(setting, v, cx)))
        .child(v.label);
    };
    return h_flex().id(`${key}-${setting.key}`).h(ROW).flex_none().px(8).gap(6).items_center()
      .child(div().id(`${key}-${setting.key}-name`).flex_1().min_w(0).truncate().text_color(t.foreground)
        .tooltip(setting.hint).child(setting.name))
      .child(h_flex().w(SWITCH).h(22).flex_none().p(2).gap(2).rounded(5).border_1().border_color(t.input).bg(t.raised)
        .when(busy || !known, (el) => el.opacity(0.5))
        .children(setting.values.map(choice)));
  }
}
