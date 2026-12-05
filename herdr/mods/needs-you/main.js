// Needs you: the questions that wait on the human in the ocnus space that is
// showing, most urgent first, each answered with a click. It fills the right
// column of the vibe layout.
//
// What waits, and what answers it, are the ocnus command's to say:
// `ocnus task asks <space> --json` lists each question with its card, its
// kind, the step its agent is at, how long it has waited, its text and its
// options, and `ocnus task answer <space> <card> <question> <option>`
// answers one, with no one typing in the agent's tab. This mod draws the list
// and runs that command, and holds no rules about questions: which questions
// wait, what kind each is and whether an answer was taken all arrive from the
// command. The one thing it orders is the merges, which it moves after the
// rest. The cards' titles come from `ocnus task ls <space> --json`.
//
// A permission prompt, an approval and a merge show their options as buttons
// in a row, and a merge has an Open PR button for each of its open pull
// requests, which opens it in the browser and answers nothing. An agent's own
// list of options is a stack of numbered rows, the last of them Something
// else, which answers nothing either: it sets Herdr's shared value ocnus.open
// to the card, and the opened agent shows the card it names.
import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { exec, spaces, panes, terminals, theme, window, checking, appHome, setShared } from "herdr";

// How often to see whether another space is showing, or Herdr's tabs in it
// have changed. A change in them is read at once, so a question shows within
// this and a read.
const LOOK_MS = 1000;
const ASKS_MS = 4000; // how often to read the questions again
// A look comes about every LOOK_MS, a little early or late, so the questions
// are read again at the fourth look after the last read began, counted from
// its start: a read that waits ASKS_MS from its end comes every 5 seconds.
const DUE_MS = ASKS_MS - LOOK_MS / 2;
const TITLES_MS = 60000; // how often to read the spaces and the cards' titles again
const TIMEOUT_MS = 10000;
const LIST_TIMEOUT_MS = 30000; // task ls waits up to 20s on Linear
// task answer waits up to 30s for an agent to end its turn and 15s for it to
// start on the answer, and a merge asks GitHub.
const ANSWER_TIMEOUT_MS = 120000;
// How this mod's own link into the repo that ships it ends.
const LINKED_AT = "/herdr/mods/needs-you";
const SPINNER = "mods/workspace-chrome/spinner.svg";

// The lines that stand in place of the questions.
const NOT_A_SPACE = "This space is not an ocnus space.";
const OLD_CLI = "This ocnus cannot list the questions. Run: ocnus update";
const NOTHING = "Nothing needs you.";

// The word each kind of question shows with.
const WORDS = new Map([["permission", "Permission"], ["approval", "Approve?"], ["choice", "Asking"], ["merge", "Merge?"]]);
// The kinds whose options are buttons. Any other kind's are rows.
const HAS_BUTTONS = new Set(["permission", "approval", "merge"]);
// What the options of a permission prompt and of a merge read on their
// buttons. Any other option of theirs has no button. An approval's options
// read as ocnus gives them, with a capital.
const BUTTONS = new Map([
  ["permission", new Map([["allow", "Yes"], ["refuse", "No"], ["allow from now on", "Yes, and don't ask again"]])],
  ["merge", new Map([["merge", "Merge"], ["a change you want made", "Ask for changes"]])],
]);
// The last row of an agent's own options, which opens the agent.
const SOMETHING_ELSE = "Something else";

// `herdr-app check` draws the mod once, with no space showing, which would
// draw one line of text and none of the questions. It is given these to draw
// instead, so a mistake in an entry fails the check: a question of each kind,
// given out of order, with the merge first; a permission prompt with two
// options and one with three; a merge with two pull requests; a choice whose
// own last option is Something else; one being sent, one sent and one
// refused; and a card with no title. It draws each line under them too.
const SAMPLE = {
  space: "demo",
  questions: [
    { id: "41", card: "ABC-1", kind: "merge", step: "pr", seconds: 7300,
      text: "Merge https://github.com/acme/api/pull/7 and https://github.com/acme/web/pull/3. ocnus's watch sees the merge on GitHub and records it; tell me here if you want a change instead.",
      summary: "Opened both pull requests and moved ABC-1 to In Review.",
      options: ["merge", "a change you want made", "stop here"],
      pulls: ["https://github.com/acme/api/pull/7", "https://github.com/acme/web/pull/3"] },
    { id: "pa1b2c3d4", card: "ABC-2", kind: "permission", step: "review", seconds: 30,
      text: "Allow Bash to run: npm test -- orders", summary: null, options: ["allow", "refuse", "allow from now on"] },
    { id: "43", card: "ABC-3", kind: "approval", step: "breakdown", seconds: 200,
      text: "Approve ABC-3 as specified, planned and broken down, and start its build phase?",
      summary: "One piece: one mod and one command.",
      options: ["approve", "change breakdown", "change plan", "change specification"] },
    { id: "44", card: "ABC-4", kind: "choice", step: "plan", seconds: 360,
      text: "Prices arrive in USD, GBP and EUR. How should the importer store them?", summary: null,
      options: ["store each price in its own currency", "convert each to USD as it comes in",
        "keep the price as it came and a USD column beside it, so that the charts stay simple and nothing is lost",
        "something else"] },
    { id: "pe5f6a7b8", card: "ABC-5", kind: "permission", step: null, seconds: 90000,
      text: "Allow Edit on the file: /repo/app.ts", summary: null, options: ["allow", "refuse"] },
    { id: "46", card: "ABC-6", kind: "choice", step: "pr", seconds: 600,
      text: "https://github.com/acme/web/pull/8 is in conflict with main in app.ts. Keep both exports?",
      summary: "The tests fail after the merge of main.", options: ["keep both exports", "keep main's", "stop here"] },
    { id: "47", card: "ABC-7", kind: "approval", step: "breakdown", seconds: 4000,
      text: "Approve ABC-7 as specified, planned and broken down, and start its build phase?", summary: null,
      options: ["approve", "change breakdown", "change plan", "change specification"] },
    { id: "p0c1d2e3f", card: "ABC-8", kind: "permission", step: "build", seconds: 15,
      text: "Allow Bash to run: git push", summary: null, options: ["allow", "refuse"] },
  ],
  titles: {
    "ABC-1": "Export orders as CSV",
    "ABC-2": "Orders page filters",
    "ABC-3": "Held cards show their blockers",
    "ABC-4": "Coach price snapshot importer",
    "ABC-6": "Retry a failed Linear sync",
    "ABC-7": "Space colours in the sidebar",
    "ABC-8": "Push the release notes",
  },
  answers: {
    "demo/ABC-6/46": { state: "sending", label: "keep both exports" },
    "demo/ABC-7/47": { state: "sent", label: "Approve" },
    "demo/ABC-8/p0c1d2e3f": { state: "failed", label: "Yes",
      said: "ABC-8's permission prompt p0c1d2e3f no longer waits: its terminal, t8, is no longer at a prompt, so it was answered in the tab. Nothing was sent." },
  },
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
// An ocnus from before `task asks` answers with its usage line, not JSON.
const failure = (r, what) => {
  const text = said(r);
  return text.startsWith("usage:") ? OLD_CLI : text || `${what} failed`;
};

// The shown space's folder, when that space is on this computer: the only
// place an ocnus space can be.
function shownFolder() {
  const space = spaces().find((s) => s.active);
  return space && !space.machine ? space.folder : null;
}

// What Herdr shows of the tabs in the spaces whose folder is `folder`, on
// this computer: each tab's id and name, and each of its terminals' status
// and app. An agent that asks, or is answered in its tab, changes these, so a
// change in them is read at once. A pane's status has no word for hc's error,
// so each terminal's own word, from terminals(), is in it too.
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

// Most urgent first: the questions in ocnus's order, oldest first, with the
// merges moved after the rest. Nothing else is put out of ocnus's order.
const ordered = (questions) => [
  ...questions.filter((q) => q.kind !== "merge"),
  ...questions.filter((q) => q.kind === "merge"),
];

// What became of a click is kept by the question: its space, its card and
// its id.
const keyOf = (space, q) => `${space}/${q.card}/${q.id}`;

// How long a question has waited, from its seconds: in whole minutes, then
// whole hours, then whole days.
function waited(seconds) {
  const s = Math.max(0, Math.floor(Number(seconds) || 0));
  if (s < 60) return "<1m";
  if (s < 3600) return `${Math.floor(s / 60)}m`;
  if (s < 86400) return `${Math.floor(s / 3600)}h`;
  return `${Math.floor(s / 86400)}d`;
}

// A pull request by its repo and number, as acme/api#7.
function pullName(url) {
  const m = url.match(/^https?:\/\/[^/]+\/(.+?)\/pull\/(\d+)/);
  return m ? `${m[1]}#${m[2]}` : url;
}

// A question's options, as ocnus gives them.
const optionsOf = (q) => (Array.isArray(q.options) ? q.options.filter((o) => typeof o === "string") : []);

// The buttons of a permission prompt, an approval or a merge: [label, option]
// for each option that has one, in the order ocnus gives them.
function choices(q) {
  const options = optionsOf(q);
  if (q.kind === "approval") return options.map((o) => [o.charAt(0).toUpperCase() + o.slice(1), o]);
  const names = BUTTONS.get(q.kind);
  return names ? options.filter((o) => names.has(o)).map((o) => [names.get(o), o]) : [];
}

// An agent's own options, for its rows, in its order. An own last option
// that reads Something else, in any case, is left out: it is the last row.
function ownOptions(q) {
  const options = optionsOf(q);
  const last = options[options.length - 1];
  return last?.trim().toLowerCase() === SOMETHING_ELSE.toLowerCase() ? options.slice(0, -1) : options;
}

export default class NeedsYou extends View {
  init(_props, cx) {
    this.cmd = "ocnus"; // the one on PATH, until that cannot start
    this.listed = null; // the spaces ocnus listed last
    this.listedAt = 0;
    this.key = null; // the folder that the questions on hand were read for
    this.space = null; // the ocnus space the shown Herdr space is, or null
    this.questions = null; // the questions read last, in ocnus's order
    this.error = null;
    this.busy = false;
    this.readAt = 0;
    this.seen = null; // what Herdr showed of the space's tabs when they were read
    this.again = false; // read again at the next look, as once an answer has ended
    this.drawn = null; // what the last redraw showed, to redraw only on a change
    // The titles of the open cards of the space titlesFor, by card ID.
    this.titles = new Map();
    this.titlesFor = null;
    this.titlesAt = 0;
    this.titlesBusy = false;
    // What became of each click, by question (keyOf): sending, sent, or
    // failed with what ocnus said. Kept until ocnus no longer lists the
    // question.
    this.answers = new Map();
    if (checking()) return;
    cx.timer.every(LOOK_MS, (cx) => this.look(cx));
    this.look(cx);
  }

  // Runs the ocnus command. With `fallback`, a command that cannot run is
  // tried again as the copy this mod is linked from (Herdr may have been
  // started without the user's PATH). Only the readings ask for that: they
  // only read, and they have run before there is a question to answer. An
  // answer never does, because its failure may be a timeout with the first
  // run still answering.
  async ocnus(args, { fallback = false, timeout = TIMEOUT_MS } = {}) {
    try {
      return await exec(this.cmd, args, { timeout });
    } catch (e) {
      if (!fallback || this.cmd !== "ocnus") throw e;
      const link = await exec("readlink", [`${appHome()}/mods/needs-you`]);
      const at = link.stdout.trim();
      if (link.code !== 0 || !at.endsWith(LINKED_AT)) throw e;
      this.cmd = `${at.slice(0, -LINKED_AT.length)}/cli/ocnus`;
      return exec(this.cmd, args, { timeout });
    }
  }

  // Read the questions again when another space is showing, when Herdr's
  // tabs in it have changed, once an answer has ended, and every 4 seconds:
  // so is a read that failed, which is tried again. A Herdr space that is not
  // an ocnus space is looked up again only as often as the spaces are
  // listed. Nothing is read while nobody can see the window.
  look(cx) {
    if (window()?.visible === false) return;
    this.lookTitles(cx);
    if (this.busy) return;
    const folder = shownFolder();
    const key = folder ?? "";
    const seen = herdrSees(folder);
    const stale = this.space || this.error
      ? this.again || Date.now() - this.readAt >= DUE_MS || seen !== this.seen
      : Date.now() - this.readAt >= TITLES_MS;
    if (key === this.key && !stale) return;
    this.busy = true;
    this.again = false;
    const started = Date.now();
    cx.spawn(async (cx) => {
      let space = null;
      let questions = null;
      let error = null;
      try {
        if (folder !== null && (!this.listed || key !== this.key || Date.now() - this.listedAt >= TITLES_MS)) {
          const r = await this.ocnus(["space", "ls", "--json"], { fallback: true });
          const list = r.code === 0 ? parse(r.stdout)?.spaces : null;
          if (Array.isArray(list)) {
            this.listed = list;
            this.listedAt = Date.now();
          } else {
            error = r.code === 0 ? OLD_CLI : failure(r, "ocnus space ls");
          }
        }
        if (folder !== null && !error) space = (this.listed ?? []).find((s) => s.folder === folder)?.name ?? null;
        if (space) {
          const r = await this.ocnus(["task", "asks", space, "--json"], { fallback: true });
          const got = r.code === 0 ? parse(r.stdout) : null;
          if (Array.isArray(got?.questions)) questions = got.questions.filter((q) => q !== null && typeof q === "object");
          else error = r.code === 0 ? OLD_CLI : failure(r, "ocnus task asks");
        }
      } catch (e) {
        error = `Could not run ocnus: ${e?.message ?? e}`;
      }
      // A question ocnus no longer lists takes what became of its click with
      // it. One still being sent keeps it until its answer has ended.
      if (space && questions) {
        const listed = new Set(questions.map((q) => keyOf(space, q)));
        for (const [k, a] of this.answers) {
          if (k.startsWith(`${space}/`) && a.state !== "sending" && !listed.has(k)) this.answers.delete(k);
        }
      }
      this.key = key;
      this.space = space;
      this.questions = questions;
      this.error = error;
      this.readAt = started;
      this.seen = seen;
      this.busy = false;
      this.redraw(cx);
      this.lookTitles(cx);
      // A space chosen, or an answer ended, while this was being read is
      // read now, not at the next look.
      if ((shownFolder() ?? "") !== key || this.again) this.look(cx);
    });
  }

  // Read the cards' titles when another space shows and every minute, on
  // their own: `task ls` asks Linear, which may be slow or out of reach, and
  // the questions never wait for it. They are read only for the space that
  // is showing, once its questions have been.
  lookTitles(cx) {
    const space = this.space;
    if (this.titlesBusy || !space || (shownFolder() ?? "") !== this.key) return;
    if (space === this.titlesFor && Date.now() - this.titlesAt < TITLES_MS) return;
    this.titlesBusy = true;
    cx.spawn(async (cx) => {
      const titles = await this.readTitles(space);
      // A read that failed leaves the titles the space's last read gave.
      if (titles || space !== this.titlesFor) this.titles = titles ?? new Map();
      this.titlesFor = space;
      this.titlesAt = Date.now();
      this.titlesBusy = false;
      this.redraw(cx);
    });
  }

  // The titles of the space's open cards, by ID, or null when `task ls`
  // cannot list them.
  async readTitles(space) {
    try {
      const r = await this.ocnus(["task", "ls", space, "--json"], { fallback: true, timeout: LIST_TIMEOUT_MS });
      const statuses = r.code === 0 ? parse(r.stdout)?.statuses : null;
      if (!Array.isArray(statuses)) return null;
      const titles = new Map();
      for (const s of statuses) {
        for (const c of Array.isArray(s?.cards) ? s.cards : []) {
          if (typeof c?.id === "string" && typeof c.title === "string") titles.set(c.id.toUpperCase(), c.title);
        }
      }
      return titles;
    } catch {
      return null;
    }
  }

  // A redraw of a mod redraws the whole window, so only when what it draws
  // has changed. How long a question has waited is drawn in whole minutes.
  redraw(cx) {
    const titles = this.titlesFor === this.space ? this.titles : new Map();
    const drawn = JSON.stringify([this.key, this.space, this.error, (this.questions ?? []).map((q) =>
      [q.id, q.card, q.kind, q.step, waited(q.seconds), q.text, q.summary, q.options, q.pulls,
        titles.get(String(q.card ?? "").toUpperCase()) ?? null])]);
    if (drawn !== this.drawn) {
      this.drawn = drawn;
      cx.notify();
    }
  }

  // Answers a question with one of its options, by `task answer`, with no
  // fallback, as the Cards panel's Start runs `task new`: one that timed out
  // may have answered. From the click the question shows the choice and takes
  // no second answer. Exit 0 is ocnus saying the answer was taken, which
  // shows as ✓ Sent; anything else puts the buttons or rows back, under what
  // ocnus said. Each question has its own state, so one being sent holds no
  // other. The questions are read again as soon as it has ended.
  answer(space, q, option, label, cx) {
    const key = keyOf(space, q);
    const was = this.answers.get(key)?.state;
    if (was === "sending" || was === "sent") return;
    this.answers.set(key, { state: "sending", label });
    cx.notify();
    cx.spawn(async (cx) => {
      let failed = null;
      try {
        const r = await this.ocnus(["task", "answer", space, q.card, q.id, option], { timeout: ANSWER_TIMEOUT_MS });
        if (r.code !== 0) failed = said(r) || "ocnus task answer failed";
      } catch (e) {
        failed = `Could not run ocnus: ${e?.message ?? e}`;
      }
      this.answers.set(key, failed === null ? { state: "sent", label } : { state: "failed", label, said: failed });
      this.again = true;
      cx.notify();
      this.look(cx);
    });
  }

  // Something else: opens the card's agent on its conversation, where the
  // human answers in their own words, by setting Herdr's shared value
  // ocnus.open to the card, which the opened agent shows. It answers nothing
  // and runs no command, and with no opened agent installed nothing reads it.
  open(space, q) {
    setShared("ocnus.open", { space, card: q.card });
  }

  render() {
    const t = theme();
    const sample = checking();
    const space = sample ? SAMPLE.space : this.space;
    // Until the space that is showing has been read, nothing is drawn for it.
    const fresh = sample || (shownFolder() ?? "") === this.key;
    const questions = sample ? SAMPLE.questions : fresh && !this.error ? this.questions : null;
    const titles = sample ? new Map(Object.entries(SAMPLE.titles)) : this.titlesFor === space ? this.titles : new Map();
    const answers = sample ? new Map(Object.entries(SAMPLE.answers)) : this.answers;
    const entries = () => ordered(questions).map((q) => this.entry(space, q,
      titles.get(String(q.card ?? "").toUpperCase()) ?? null, answers.get(keyOf(space, q)) ?? null, t));
    // The one line that stands in place of the questions.
    const line = (text, color) => div().py(4).text_size(12.5).text_color(color).whitespace_normal().child(text);
    let items;
    if (sample) items = [...entries(), line(NOT_A_SPACE, t.dim), line(OLD_CLI, t.blocked), line(NOTHING, t.dim)];
    else if (!fresh) items = [line("Reading…", t.dim)];
    else if (this.error) items = [line(this.error, t.blocked)];
    else if (!space) items = [line(NOT_A_SPACE, t.dim)];
    else if (!questions?.length) items = [line(NOTHING, t.dim)];
    else items = entries();
    const heading = space && Array.isArray(questions) ? `Needs you · ${questions.length}` : "Needs you";
    return v_flex().size_full().min_h(0).bg(t.background).text_size(13).text_color(t.foreground)
      .child(h_flex().h(46).flex_none().px(20).items_center().border_b(1).border_color(t.border)
        .child(div().text_size(14).font_semibold().text_color(questions?.length ? t.blocked : t.muted).child(heading)))
      .child(v_flex().id("needs-you-list").flex_1().min_h(0).px(20).py(16).gap(12)
        .overflow_y_scrollbar().mode("always").children(items));
  }

  // A question: its card's ID and title, the step its agent is at, how long
  // it has waited and its kind's word, then its text and any summary, then
  // its buttons or rows, or what became of a click on them. `title` is null
  // for a card `task ls` did not list. `st` is what became of a click, or
  // null.
  entry(space, q, title, st, t) {
    const color = q.kind === "merge" ? t.done : t.blocked;
    const taken = st?.state === "sending" || st?.state === "sent";
    const when = [q.step, waited(q.seconds)].filter(Boolean).join(" · ");
    return v_flex().id(`ask-${q.id}`).flex_none().gap(10).px(14).py(12).rounded(10)
      .bg(t.surface).border_1().border_color(color + "55")
      .child(h_flex().gap(8).items_center()
        .child(div().flex_none().text_size(11.5).text_color(t.dim).child(String(q.card ?? "")))
        .child(div().id(`ask-title-${q.id}`).flex_1().min_w(0).truncate().font_medium().tooltip(title ?? "")
          .child(title ?? ""))
        .child(div().flex_none().text_size(11.5).text_color(t.muted).child(when))
        .child(div().flex_none().text_size(11.5).font_semibold().text_color(color)
          .child(WORDS.get(q.kind) ?? String(q.kind ?? ""))))
      .child(div().whitespace_normal().child(String(q.text ?? "")))
      .when(Boolean(q.summary), (el) => el.child(div().text_size(12).text_color(t.muted).whitespace_normal()
        .child(String(q.summary))))
      .when(st?.state === "failed", (el) => el.child(div().text_size(12).text_color(t.blocked).whitespace_normal()
        .child(st.said)))
      .when(!taken, (el) => el.child(HAS_BUTTONS.has(q.kind) ? this.buttons(space, q, t) : this.rows(space, q, t)))
      .when(taken, (el) => el.child(this.status(st, t)));
  }

  // A permission prompt's, an approval's or a merge's options as buttons in a
  // row, the first standing out, then a merge's Open PR buttons.
  buttons(space, q, t) {
    const pulls = q.kind === "merge" && Array.isArray(q.pulls) ? q.pulls.filter((u) => typeof u === "string") : [];
    return h_flex().flex_wrap().gap(8).items_center()
      .children(choices(q).map(([label, option], i) => this.button(`ask-${q.id}-${i}`, label, i === 0, t,
        (_e, cx) => this.answer(space, q, option, label, cx))))
      .children(pulls.map((url, i) => this.pull(`ask-${q.id}-pull-${i}`, url, t)));
  }

  button(id, label, primary, t, action) {
    return h_flex().id(id).h(32).flex_none().px(12).items_center().rounded(8).border_1()
      .border_color(primary ? t.solid : t.input).bg(primary ? t.solid : t.raised)
      .text_color(primary ? t.solid_foreground : t.foreground).text_size(12.5).font_medium()
      .cursor_pointer().hover((s) => s.opacity(0.88)).on_click(action).child(label);
  }

  // An Open PR button, named by its pull request's repo and number. It opens
  // the pull request in the browser, answers nothing and runs no command.
  pull(id, url, t) {
    return this.button(id, `Open ${pullName(url)} ↗`, false, t, (_e, cx) => {
      try {
        cx.open_url(url);
      } catch {
        // Not a link the system opens.
      }
    });
  }

  // An agent's own options as a stack of rows, in its order, each with its
  // number and the option as the agent wrote it, on as many lines as it
  // needs; then Something else, numbered after them, which opens the agent.
  rows(space, q, t) {
    const options = ownOptions(q);
    return v_flex().gap(6)
      .children(options.map((o, i) => this.row(`ask-${q.id}-${i}`, i + 1, o, t,
        (_e, cx) => this.answer(space, q, o, o, cx))))
      .child(this.row(`ask-${q.id}-else`, options.length + 1, SOMETHING_ELSE, t, () => this.open(space, q)));
  }

  row(id, n, text, t, action) {
    return h_flex().id(id).w_full().min_h(40).px(10).py(8).gap(10).items_start().rounded(8)
      .border_1().border_color(t.border).bg(t.background).cursor_pointer()
      .hover((s) => s.bg(t.hover)).on_click(action)
      .child(div().size(22).flex_none().rounded(6).bg(t.raised).flex().items_center().justify_center()
        .text_size(11.5).text_color(t.muted).child(String(n)))
      .child(div().flex_1().min_w(0).pt(2).whitespace_normal().child(text));
  }

  // What became of a click: the choice beside a spinner while it is sent,
  // then ✓ Sent and the choice once ocnus says the answer was taken.
  status(st, t) {
    if (st.state === "sending") {
      return h_flex().gap(8).items_center().text_size(12.5).text_color(t.muted)
        .child(svg(SPINNER).size(12).flex_none().text_color(t.working).spin(900))
        .child(div().flex_1().min_w(0).whitespace_normal().child(`Sending: ${st.label}`));
    }
    return div().text_size(12.5).text_color(t.done).whitespace_normal().child(`✓ Sent: ${st.label}`);
  }
}
