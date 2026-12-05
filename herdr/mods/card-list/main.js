// The card list: the cards of the ocnus space that is showing in Herdr, in
// the middle column of the vibe layout, in two views. Agents lists the cards
// that are running, the ones that need the human first. Linear lists every
// open card of the space's teams under its parent card.
//
// Which ocnus space a Herdr space is, which cards are open and how each one
// stands are the ocnus command's to say. `ocnus space ls --json` names the
// space, and `ocnus task ls <space> --json` lists its open cards, each with
// its title, its status in Linear, its parent, its place among the parent's
// sub-issues and whether it is held. `ocnus task log <space> --json` gives
// each card with hand-offs the step it stands on, whether it is running, its
// word, the word's mark, its need, how long it has been so and what its
// agents have used in all, and the steps in order, with its counts. This mod
// joins the two by card ID and draws them. It holds no rules about steps,
// agents or hand-offs: which cards are running, each one's word and colour
// and the order of need all arrive from the command.
//
// A click on a running card's row sets Herdr's shared value `ocnus.open` to
// that card, which the opened agent shows on the right of the layout, and the
// row is drawn selected while that value names it. A card not approved yet
// has Start, which runs `ocnus task new <space> <card>` as the Cards panel's
// Start does.
import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { exec, spaces, panes, terminals, notify, theme, window, checking, appHome, shared, setShared } from "herdr";

// How often to see whether another space is showing, or Herdr's tabs in it
// have changed. A change in them is read at once, so an agent's change of
// state shows within this and a read.
const LOOK_MS = 2000;
const LOG_MS = 6000; // how often to read the log again, for a card's move to another step
const CARDS_MS = 60000; // how often to read the cards again, for a change in Linear
const TIMEOUT_MS = 10000;
const LIST_TIMEOUT_MS = 30000; // task ls waits up to 20s on Linear
const START_TIMEOUT_MS = 60000;
// How this mod's own link into the repo that ships it ends.
const LINKED_AT = "/herdr/mods/card-list";
// The shared value that names the card whose agent is open on the right of
// the layout: { space, card }.
const OPEN = "ocnus.open";
const SPINNER = "mods/workspace-chrome/spinner.svg";
const NOT_A_SPACE = "The shown space is not an ocnus space.";
const OLD_CLI = "This ocnus is too old for the card list. Run: ocnus update";
const READING = "Reading…";
const NONE_RUNNING = "No card is running.";
const NONE_OPEN = "No open card.";
// The statuses of a card not approved yet, by their type in Linear: those
// before its team's first not-started status.
const NOT_STARTED = new Set(["triage", "backlog"]);
// Where a held card stands: approved, with its work not started, as
// `task start` holds it.
const HELD_AT = "start";
const VIEWS = { agents: "running now · needs you first", linear: "every open card · by parent" };

// The colour of each mark, as the Step counts section colours its dots: red
// for a card that is stuck, amber for one that needs the human, green for
// one that is ready to merge and blue for one whose agent is working.
const colors = (t) => ({ stuck: t.ansi1, "needs-human": t.ansi3, ready: t.ansi2, working: t.ansi4 });

// `herdr-app check` draws the mod once, with nothing read, which would show
// one line and none of the rows. It is given these to draw instead: both
// views, one under the other, then each line that stands in place of the
// rows, so that a mistake in any of them fails the check. The log gives
// every word and mark, its cards out of the order of need, a running card
// that the cards do not list, a row with tokens and rows without. The cards
// give a card being started, a held card, an approved card in grey, a
// running parent, a parent with no agent that is not in the list, and cards
// with no parent.
const SAMPLE_STEPS = ["define", "plan", "breakdown", "start", "build", "review", "pr"];
const SAMPLE_LOG = {
  steps: SAMPLE_STEPS,
  cards: [
    { card: "ABC-12", stand: "build", running: true, word: "Working", mark: "working", need: 3, for: "14m 02s",
      agent: null, tokens: { total: 1800000, short: "1.8M" } },
    { card: "ABC-17", stand: "build", running: true, word: "Stuck", mark: "stuck", need: 0, for: "1h 02m",
      agent: { state: "stopped", label: "agent stopped without handing off", for: "12m 30s" }, tokens: { total: 900000, short: "900k" } },
    { card: "ABC-9", stand: "pr", running: true, word: "Merge?", mark: "ready", need: 2, for: "1h 10m",
      agent: null, tokens: { total: 1200000, short: "1.2M" } },
    { card: "ABC-15", stand: "review", running: true, word: "Permission", mark: "needs-human", need: 1, for: "20m 00s",
      agent: { state: "blocked", kind: "permission", label: "agent waiting on a permission prompt", for: "1m 10s" }, tokens: null },
    { card: "ABC-22", stand: "breakdown", running: true, word: "Approve?", mark: "needs-human", need: 1, for: "3m 05s",
      agent: null, tokens: { total: 640000, short: "640k" } },
    { card: "ABC-14", stand: "plan", running: true, word: "Asking", mark: "needs-human", need: 1, for: "6m 40s",
      agent: null, tokens: { total: 520000, short: "520k" } },
    { card: "ABC-30", stand: "define", running: true, word: "Working", mark: "working", need: 3, for: "2m 00s",
      agent: null, tokens: { total: 0, short: "0" } },
    { card: "ABC-5", stand: "pr", running: true, word: "Working", mark: "working", need: 3, for: "40s", agent: null, tokens: null },
    { card: "ABC-19", stand: "pr", running: false, word: "Merge?", mark: "needs-human", need: 2, for: "2h 00m", agent: null, tokens: null },
    { card: "ABC-11", stand: "start", running: false, word: null, mark: null, need: null, for: "1d 02h", agent: null, tokens: null },
    { card: "ABC-13", stand: "start", running: false, word: null, mark: null, need: null, for: "3d 04h", agent: null, tokens: null },
  ],
};
const SAMPLE_PARENT = { id: "ABC-30", title: "Vibe layout in Herdr", subIssues: 4, done: 0 };
const SAMPLE_OTHER = { id: "ABC-8", title: "Sidebar polish", subIssues: 3, done: 1 };
const sampleCard = (id, title, more = {}) => ({ id, title, url: "", parent: null, place: null, held: false, waitsOn: [], ...more });
const SAMPLE_CARDS = {
  space: "sample",
  statuses: [
    { name: "Backlog", type: "backlog", cards: [
      sampleCard("ABC-20", "Board keyboard nav"),
      sampleCard("ABC-21", "Toast when an agent blocks", { parent: SAMPLE_PARENT, place: 4 }),
      sampleCard("ABC-22", "Held cards show their blockers", { parent: SAMPLE_PARENT, place: 3 }),
    ] },
    { name: "Todo", type: "unstarted", cards: [
      sampleCard("ABC-11", "Space marks on the rail", { held: true, waitsOn: [{ id: "ABC-9", title: "Space colors", status: { name: "In Review", type: "started" } }] }),
      sampleCard("ABC-13", "Idle section remembers fold"),
    ] },
    { name: "In Progress", type: "started", cards: [
      sampleCard("ABC-30", "Vibe layout in Herdr"),
      sampleCard("ABC-15", "Brainstorm pane per space", { parent: SAMPLE_PARENT, place: 1 }),
      sampleCard("ABC-16", "Agent board mod", { parent: SAMPLE_PARENT, place: 2 }),
      sampleCard("ABC-12", "Steps timeline for each card", { parent: SAMPLE_OTHER, place: 2 }),
      sampleCard("ABC-17", "Retry failed Linear sync"),
      sampleCard("ABC-14", "Coach price snapshot importer"),
    ] },
    { name: "In Review", type: "started", cards: [
      sampleCard("ABC-9", "Space colors in the sidebar", { parent: SAMPLE_OTHER, place: 1 }),
      sampleCard("ABC-19", "Pin an agent", { parent: SAMPLE_OTHER, place: 3 }),
    ] },
  ],
};
const SAMPLE_STARTING = "ABC-21";
const SAMPLE_OPEN = { space: "sample", card: "ABC-14" };
const SAMPLE_LINES = [
  { line: READING }, { line: NOT_A_SPACE }, { line: OLD_CLI, error: true }, { line: NONE_RUNNING }, { line: NONE_OPEN },
  { line: "no Linear key saved. Run: ocnus linear key", error: true },
];

function parse(text) {
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

// What a failed command said, without the name it starts its errors with.
const said = (r) => (r.stderr || r.stdout).trim().replace(/^ocnus: /, "");
// An ocnus from before --json answers with its usage line, not JSON, and
// one from before the list of cards asks which card.
const failure = (r, what) => {
  const text = said(r);
  return text.startsWith("usage:") || text.startsWith("which card?") ? OLD_CLI : text || `${what} failed`;
};

// The shown space's folder, when that space is on this computer: the only
// place an ocnus space can be.
function shownFolder() {
  const space = spaces().find((s) => s.active);
  return space && !space.machine ? space.folder : null;
}

// What Herdr shows of the tabs in the spaces whose folder is `folder`, on
// this computer: each tab's id and name, and each of its terminals' status
// and app. `task log` works out from these which cards are running and how
// each one's agent is doing, so a change in them is read at once. A pane's
// status has no word for hc's error, so each terminal's own word, from
// terminals(), is in it too.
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

// A card ID's team key and number.
function idParts(id) {
  const text = String(id ?? "").toUpperCase();
  const m = text.match(/^(.*)-([0-9]+)$/);
  return m ? [m[1], Number(m[2])] : [text, 0];
}
// Card IDs in order: by team key, then by number, read as a number, so that
// ABC-9 comes before ABC-17.
function idOrder(a, b) {
  const [ka, na] = idParts(a);
  const [kb, nb] = idParts(b);
  return ka < kb ? -1 : ka > kb ? 1 : na - nb;
}

// What its agents have used, as "640k tok", from the figures `task log`
// gives the card: nothing for a card with none, never 0.
function tokens(c) {
  const t = c?.tokens;
  return t && Number(t.total) > 0 && t.short ? `${t.short} tok` : null;
}

// Which sub-issue of which parent card a card is, as "2/4 of ABC-30" and the
// parent's title, or that it has none.
function parentLine(k) {
  const p = k.parent;
  if (!p?.id) return "no parent card";
  return `${k.place ?? "?"}/${p.subIssues ?? "?"} of ${p.id} ${p.title ?? ""}`.trim();
}

// The row of a running card: its ID and title, with the line about its
// parent when `withParent`, and its steps, word, time and tokens, as the
// log gives them. `k` is the card as `task ls` lists it, or null.
function runningRow(c, k, steps, withParent) {
  return {
    id: c.card, title: k?.title ?? "", parent: withParent && k ? parentLine(k) : null,
    steps, at: steps.indexOf(c.stand), box: c.mark ?? null, tip: c.stand ?? "",
    word: c.word ?? "", tone: c.mark ?? null,
    time: c.agent?.for ?? c.for ?? "", tok: tokens(c), opens: true,
  };
}

// The row of a card in Linear, under its parent's row: `k` as `task ls`
// lists it, with its status, `c` as the log gives it, or null for a card
// with no hand-offs, and `place` its place among its parent's sub-issues,
// undefined for a card with no parent.
// The first that fits: a running card's row; Not started, with Start, for a
// card not approved yet; Held, with what it waits on; else its steps and its
// word, or its status in Linear in grey when it has none.
function linearRow(k, c, steps, place) {
  if (c?.running === true) return { ...runningRow(c, k, steps, false), place };
  const row = { id: k.id, title: k.title ?? "", parent: null, place, steps, time: null, tok: null, opens: false };
  if (NOT_STARTED.has(k.status?.type)) {
    return { ...row, at: -1, box: null, tip: "", word: "Not started", tone: null, start: true };
  }
  if (k.held === true) {
    const waits = (Array.isArray(k.waitsOn) ? k.waitsOn : []).map((w) => w?.id).filter(Boolean);
    return { ...row, at: steps.indexOf(HELD_AT), box: null, tip: HELD_AT, word: "Held", tone: null,
      waits: waits.length ? `waits on ${waits.join(", ")}` : null };
  }
  return { ...row, at: c ? steps.indexOf(c.stand) : -1, box: c?.word ? c.mark ?? null : null, tip: c?.stand ?? "",
    word: c?.word ?? k.status?.name ?? "", tone: c?.word ? c.mark ?? null : null };
}

// The cards that are running, as the log says, in the order of need, and
// then by ID, so that a row moves only when its word changes. A card that
// `task ls` does not list, as every card when it failed, has no title and no
// line about its parent.
function agentRows(log, listed) {
  return log.cards.filter((c) => c?.running === true && typeof c.card === "string")
    .sort((a, b) => (a.need ?? 9) - (b.need ?? 9) || idOrder(a.card, b.card))
    .map((c) => runningRow(c, listed.get(c.card.toUpperCase()) ?? null, log.steps, true));
}

// The cards `task ls` listed, each under its parent's row: the parents by ID,
// the highest number first, each card by its place, then the cards with no
// parent under a line of their own. A parent's row is its ID, its title, its
// word when it is running or "no agent", and how many of its sub-issues have
// merged. A card that is a parent heads its own group alone.
function linearRows(cards, log) {
  const logged = new Map(log.cards.filter((c) => typeof c?.card === "string").map((c) => [c.card.toUpperCase(), c]));
  const heads = new Set(cards.filter((k) => k.parent?.id).map((k) => String(k.parent.id).toUpperCase()));
  const groups = new Map();
  const loose = [];
  for (const k of cards) {
    if (heads.has(k.id.toUpperCase())) continue;
    if (!k.parent?.id) {
      loose.push(k);
      continue;
    }
    const id = String(k.parent.id).toUpperCase();
    if (!groups.has(id)) groups.set(id, { parent: k.parent, kids: [] });
    groups.get(id).kids.push(k);
  }
  const rows = [];
  for (const [id, g] of [...groups].sort((a, b) => idOrder(b[0], a[0]))) {
    const c = logged.get(id) ?? null;
    const running = c?.running === true;
    rows.push({ head: true, id: g.parent.id, title: g.parent.title ?? "", word: running ? c.word ?? "" : "no agent",
      tone: running ? c.mark ?? null : null, merged: `${g.parent.done ?? 0}/${g.parent.subIssues ?? 0} merged`, opens: running });
    g.kids.sort((a, b) => (a.place ?? Infinity) - (b.place ?? Infinity) || idOrder(a.id, b.id));
    for (const k of g.kids) {
      const place = `${k.place ?? "?"}/${g.parent.subIssues ?? "?"}`;
      rows.push(linearRow(k, logged.get(k.id.toUpperCase()) ?? null, log.steps, place));
    }
  }
  if (loose.length) {
    rows.push({ loose: true });
    for (const k of loose.sort((a, b) => idOrder(b.id, a.id))) {
      rows.push(linearRow(k, logged.get(k.id.toUpperCase()) ?? null, log.steps, undefined));
    }
  }
  return rows;
}

// What each view shows of the space in `folder`, from what was read for it:
// `found`, the space, or why it is not known; `got`, its cards as `task ls`
// lists them, or what it said; and `log`, what `task log` gives, or what it
// said. Each view is { rows } or { line }, the one line that stands in their
// place, and counts are how many cards each side of the toggle has: the
// running cards and the open ones, or null when they are not known.
function shape(folder, found, got, log) {
  const line = (text, error = false) => ({ line: text, error });
  const counts = { agents: null, linear: null };
  if (folder === null || (found && !found.space && !found.error)) {
    return { space: null, counts, agents: line(NOT_A_SPACE), linear: line(NOT_A_SPACE) };
  }
  if (!found) return { space: null, counts, agents: line(READING), linear: line(READING) };
  if (found.error) return { space: null, counts, agents: line(found.error, true), linear: line(found.error, true) };
  const cards = [];
  for (const s of got?.statuses ?? []) {
    for (const k of s?.cards ?? []) {
      if (typeof k?.id === "string") cards.push({ ...k, status: { name: s.name, type: s.type } });
    }
  }
  const listed = new Map(cards.map((k) => [k.id.toUpperCase(), k]));
  if (got?.statuses) counts.linear = cards.length;
  let agents;
  if (!log) agents = line(READING);
  else if (log.error) agents = line(log.error, true);
  else {
    const rows = agentRows(log, listed);
    counts.agents = rows.length;
    agents = rows.length ? { rows } : line(NONE_RUNNING);
  }
  let linear;
  if (!got) linear = line(READING);
  else if (got.error) linear = line(got.error, true);
  else if (!log) linear = line(READING);
  else if (log.error) linear = line(log.error, true);
  else {
    const rows = linearRows(cards, log);
    linear = rows.length ? { rows } : line(NONE_OPEN);
  }
  return { space: found.space, counts, agents, linear };
}

export default class CardList extends View {
  init(_props, cx) {
    this.cmd = "ocnus"; // the one on PATH, until that cannot start
    this.view = "agents"; // the view that shows, until the human picks the other
    // The folder of the shown space that the space below was looked up for,
    // and what was found: { space } with its name or null, or { error }.
    this.folder = undefined;
    this.found = null;
    // Its cards, as `task ls` lists them: { statuses } or { error }.
    this.got = null;
    this.cardsAt = 0;
    this.cardsBusy = false;
    // What `task log` gives: { cards, steps } or { error }, for the folder
    // logFor, and what Herdr showed of the space's tabs then.
    this.log = null;
    this.logFor = undefined;
    this.logAt = 0;
    this.logBusy = false;
    this.logAgain = false; // read again as soon as the read under way is done
    this.seen = null;
    this.starting = null; // the card whose `task new` is running
    this.drawn = null; // what the last redraw showed, to redraw only on a change
    if (checking()) return;
    cx.timer.every(LOOK_MS, (cx) => this.look(cx));
    this.look(cx);
  }

  // Runs the ocnus command. With `fallback`, a command that cannot run is
  // tried again as the copy this mod is linked from (Herdr may have been
  // started without the user's PATH). Only the readings ask for that: they
  // only read, and the cards have been listed before there is a card to
  // start. A start never does, because its failure may be a timeout with the
  // first run still opening the tab.
  async ocnus(args, { fallback = false, timeout = TIMEOUT_MS } = {}) {
    try {
      return await exec(this.cmd, args, { timeout });
    } catch (e) {
      if (!fallback || this.cmd !== "ocnus") throw e;
      const link = await exec("readlink", [`${appHome()}/mods/card-list`]);
      const at = link.stdout.trim();
      if (link.code !== 0 || !at.endsWith(LINKED_AT)) throw e;
      this.cmd = `${at.slice(0, -LINKED_AT.length)}/cli/ocnus`;
      return exec(this.cmd, args, { timeout });
    }
  }

  // Read the cards again when another space is showing, or when they are a
  // minute old, and the log as `lookLog` says. When ocnus could not list
  // the spaces, they are tried again as often as the log is read. Nothing is
  // read while nobody can see the window.
  look(cx) {
    if (window()?.visible === false) return;
    const every = this.found?.error ? LOG_MS : CARDS_MS;
    if (shownFolder() !== this.folder || Date.now() - this.cardsAt >= every) this.readCards(cx);
    this.lookLog(cx);
  }

  // Look up the ocnus space of the shown folder, then read its log at once,
  // and its cards, which wait on Linear.
  readCards(cx) {
    if (this.cardsBusy) return;
    this.cardsBusy = true;
    const folder = shownFolder();
    cx.spawn(async (cx) => {
      const found = await this.find(folder);
      if (folder !== this.folder) this.got = null;
      this.folder = folder;
      this.found = found;
      this.logAgain = true;
      this.lookLog(cx);
      this.redraw(cx);
      const got = found.space ? await this.readList(found.space) : null;
      if (folder === this.folder) this.got = got;
      this.cardsAt = Date.now();
      this.cardsBusy = false;
      this.redraw(cx);
      // A space chosen while this was being read is read now, not at the
      // next look.
      if (shownFolder() !== this.folder) this.readCards(cx);
    });
  }

  // Read the log again when Herdr's tabs in the shown space have changed,
  // when it is 6 seconds old, and after the space is looked up. There is
  // nothing to read until the shown folder's space is known.
  lookLog(cx) {
    if (this.logBusy) return;
    const folder = shownFolder();
    const space = folder === this.folder ? this.found?.space : null;
    if (!space) return;
    const seen = herdrSees(folder);
    if (!this.logAgain && folder === this.logFor && seen === this.seen && Date.now() - this.logAt < LOG_MS) return;
    this.logBusy = true;
    this.logAgain = false;
    cx.spawn(async (cx) => {
      const log = await this.readLog(space);
      this.log = log;
      this.logFor = folder;
      this.seen = seen;
      this.logAt = Date.now();
      this.logBusy = false;
      this.redraw(cx);
      if (this.logAgain) this.lookLog(cx);
    });
  }

  // A redraw of a mod redraws the whole window, so only when what the list
  // shows has changed.
  redraw(cx) {
    const drawn = JSON.stringify(this.shown());
    if (drawn === this.drawn) return;
    this.drawn = drawn;
    cx.notify();
  }

  // What both views show of the space that is showing, from what was read
  // for it.
  shown() {
    const folder = shownFolder();
    const mine = folder === this.folder;
    return shape(folder, mine ? this.found : null, mine ? this.got : null, folder === this.logFor ? this.log : null);
  }

  // The ocnus space whose folder is `folder`: { space } with its name, or
  // null when it is none, or { error } when ocnus cannot list the spaces.
  async find(folder) {
    if (folder === null) return { space: null };
    try {
      const r = await this.ocnus(["space", "ls", "--json"], { fallback: true });
      const listed = r.code === 0 ? parse(r.stdout)?.spaces : null;
      if (!Array.isArray(listed)) return { error: r.code === 0 ? OLD_CLI : failure(r, "ocnus space ls") };
      return { space: listed.find((s) => s.folder === folder)?.name ?? null };
    } catch (e) {
      return { error: `Could not run ocnus: ${e?.message ?? e}` };
    }
  }

  // The space's open cards, under their statuses, or what `task ls` said.
  async readList(space) {
    try {
      const r = await this.ocnus(["task", "ls", space, "--json"], { fallback: true, timeout: LIST_TIMEOUT_MS });
      const list = r.code === 0 ? parse(r.stdout) : null;
      if (Array.isArray(list?.statuses)) return { statuses: list.statuses };
      return { error: r.code === 0 ? OLD_CLI : failure(r, "ocnus task ls") };
    } catch (e) {
      return { error: `Could not run ocnus: ${e?.message ?? e}` };
    }
  }

  // The space's cards that have hand-offs, as `task log` gives them, with
  // the steps in order, or what it said. An ocnus from before the card list
  // gives the cards without running.
  async readLog(space) {
    try {
      const r = await this.ocnus(["task", "log", space, "--json"], { fallback: true });
      const got = r.code === 0 ? parse(r.stdout) : null;
      if (!Array.isArray(got?.cards) || !Array.isArray(got?.counts)) return { error: r.code === 0 ? OLD_CLI : failure(r, "ocnus task log") };
      if (got.cards.some((c) => typeof c?.running !== "boolean")) return { error: OLD_CLI };
      return { cards: got.cards, steps: got.counts.map((c) => c?.step).filter((s) => typeof s === "string") };
    } catch (e) {
      return { error: `Could not run ocnus: ${e?.message ?? e}` };
    }
  }

  // Runs `task new` for a card, one at a time, as the Cards panel's Start
  // does. Once it is done, the log is read again: the card's tab is open,
  // and its row a running one.
  start(space, id, cx) {
    if (this.starting) return;
    this.starting = id;
    cx.notify();
    cx.spawn(async (cx) => {
      let failed = null;
      try {
        const r = await this.ocnus(["task", "new", space, id], { timeout: START_TIMEOUT_MS });
        if (r.code !== 0) failed = said(r) || "ocnus task new failed";
      } catch (e) {
        failed = `Could not run ocnus: ${e?.message ?? e}`;
      }
      if (failed !== null) notify({ title: `Could not start ${id}`, body: failed, level: "error" });
      this.starting = null;
      cx.notify();
      this.logAgain = true;
      this.lookLog(cx);
    });
  }

  // Show the view `name`, agents or linear.
  pick(name, cx) {
    if (this.view === name) return;
    this.view = name;
    cx.notify();
  }

  // The toggle, each side with how many cards it has, and what the view that
  // shows lists.
  header(view, counts, t) {
    const side = (name, label, n) => h_flex().id(`card-list-${name}`).flex_none().h(26).px(12).gap(6).items_center()
      .rounded(7).text_size(12.5).font_semibold()
      .when(view === name, (el) => el.bg(t.selected).text_color(t.foreground))
      .when(view !== name, (el) => el.text_color(t.muted).cursor_pointer().hover((s) => s.bg(t.hover))
        .on_click((_e, cx) => this.pick(name, cx)))
      .child(label)
      .when(n !== null, (el) => el.child(div().font_normal().text_color(t.dim).child(String(n))));
    return h_flex().h(48).flex_none().px(16).gap(10).items_center()
      .child(h_flex().flex_none().p(2).gap(2).rounded(9).border_1().border_color(t.border).bg(t.chrome)
        .child(side("agents", "Agents", counts.agents))
        .child(side("linear", "Linear", counts.linear)))
      .child(div().flex_1().min_w(0).truncate().text_size(12).text_color(t.dim).child(VIEWS[view]));
  }

  // The seven boxes of a card's steps: those before the step it stands on as
  // done, that step's in the colour of the card's mark, or in grey with
  // none, and the rest empty, with the step's name in the tooltip. A card
  // that stands on no step has empty boxes and no tooltip.
  bar(key, r, t) {
    const now = colors(t)[r.box] ?? t.muted;
    return h_flex().id(`${key}-steps`).flex_none().gap(3).items_center()
      .when(Boolean(r.tip), (el) => el.tooltip(r.tip))
      .children(r.steps.map((_s, i) => div().flex_none().w(10).h(4).rounded(2)
        .bg(i < r.at ? t.dim : i === r.at ? now : t.border)));
  }

  // Start, for a card not approved yet. One card starts at a time: it reads
  // Starting… while its `task new` runs, and the others wait.
  startButton(space, id, starting, t) {
    const mine = starting === id;
    const waiting = Boolean(starting) && !mine;
    return h_flex().id(`card-list-start-${id}`).h(24).flex_none().px(10).gap(5).items_center().rounded(7)
      .border_1().border_color(t.input).bg(t.raised).text_size(11.5).text_color(t.foreground)
      .when(mine, (el) => el.text_color(t.muted)
        .child(svg(SPINNER).size(10).flex_none().text_color(t.working).spin(900)))
      .when(waiting, (el) => el.opacity(0.45))
      .when(!mine && !waiting, (el) => el.cursor_pointer().tooltip(`Start ${id}: open its tab with the agent running`)
        .hover((s) => s.bg(t.hover)).on_click((_e, cx) => this.start(space, id, cx)))
      .child(mine ? "Starting…" : "Start");
  }

  // A card's row: its place under its parent in Linear, its ID, its title
  // and, in Agents, the line about its parent, its steps, its word, and at
  // the end its time and tokens, Start, or what it waits on, which `wide`
  // makes room for in Linear. Only a running card's row has a click, which
  // opens its agent, and it is drawn selected while its agent is the one
  // open.
  row(r, key, space, open, starting, wide, t) {
    const word = colors(t)[r.tone] ?? t.dim;
    const end = v_flex().w(wide ? 96 : 60).flex_none().items_end().justify_center().text_size(11.5).text_color(t.dim);
    return h_flex().id(key).flex_none().min_h(36).px(10).py(4).gap(10).items_center().rounded(8)
      .when(r.opens && open, (el) => el.bg(t.selected))
      .when(r.opens && !open, (el) => el.cursor_pointer().hover((s) => s.bg(t.hover)))
      .when(r.opens, (el) => el.on_click(() => setShared(OPEN, { space, card: r.id })))
      .when(r.place !== undefined, (el) => el.child(div().w(30).flex_none().text_size(11).text_color(t.muted).child(r.place)))
      .child(div().w(58).flex_none().truncate().text_size(11.5).text_color(t.dim).child(r.id))
      .child(v_flex().flex_1().min_w(0)
        .child(div().truncate().text_color(r.opens ? t.foreground : t.muted).child(r.title))
        .when(r.parent !== null, (el) => el.child(div().truncate().text_size(11).text_color(t.dim).child(r.parent))))
      .child(this.bar(key, r, t))
      .child(div().w(84).flex_none().truncate().text_size(12).text_color(word)
        .when(Boolean(r.tone), (el) => el.font_semibold()).child(r.word))
      .child(r.start
        ? end.child(this.startButton(space, r.id, starting, t))
        : end
          .when(Boolean(r.waits), (el) => el.child(div().w_full().text_right().truncate().text_size(11).child(r.waits)))
          .when(Boolean(r.time), (el) => el.child(div().child(r.time)))
          .when(Boolean(r.tok), (el) => el.child(div().text_size(10.5).child(r.tok))));
  }

  // A parent card's row: its ID, its title, its word when it is running or
  // "no agent", and how many of its sub-issues have merged. It has no steps
  // and no Start. When it is running, a click opens its agent.
  head(r, key, space, open, t) {
    const word = colors(t)[r.tone] ?? t.dim;
    return h_flex().id(key).flex_none().min_h(32).mt(6).px(10).gap(10).items_center().rounded(8)
      .when(r.opens && open, (el) => el.bg(t.selected))
      .when(r.opens && !open, (el) => el.cursor_pointer().hover((s) => s.bg(t.hover)))
      .when(r.opens, (el) => el.on_click(() => setShared(OPEN, { space, card: r.id })))
      .child(div().w(58).flex_none().truncate().text_size(11.5).text_color(t.dim).child(r.id))
      .child(div().flex_1().min_w(0).truncate().font_semibold().text_color(t.foreground).child(r.title))
      .child(h_flex().flex_none().gap(6).items_center().text_size(11.5)
        .child(div().text_color(word).when(Boolean(r.tone), (el) => el.font_semibold()).child(r.word))
        .child(div().text_color(t.dim).child(`· ${r.merged}`)));
  }

  // A view's rows. `view` makes each row's id its own, `opened` is the card
  // whose agent is open, and `starting` the card being started.
  items(rows, view, space, opened, starting, t) {
    const open = (id) => opened?.space === space && opened?.card === id;
    return rows.map((r) => {
      if (r.loose) return div().flex_none().px(10).pt(14).pb(4).text_size(11.5).text_color(t.dim).child("No parent card");
      if (r.head) return this.head(r, `${view}-head-${r.id}`, space, open(r.id), t);
      return this.row(r, `${view}-${r.id}`, space, open(r.id), starting, view === "linear", t);
    });
  }

  // The one line that stands in place of a view's rows.
  line(v, t) {
    return div().flex_none().px(10).py(6).text_size(12.5).text_color(v.error ? t.blocked : t.dim).whitespace_normal()
      .child(v.line);
  }

  render() {
    const t = theme();
    const box = () => v_flex().size_full().min_h(0).bg(t.background).text_size(13).text_color(t.foreground);
    const rows = (items) => v_flex().id("card-list-rows").flex_1().min_h(0).px(10).pb(10).overflow_y_scrollbar()
      .children(items);
    if (checking()) {
      const s = shape("sample", { space: "sample" }, SAMPLE_CARDS, SAMPLE_LOG);
      return box()
        .child(this.header("agents", s.counts, t))
        .child(this.header("linear", s.counts, t))
        .child(rows([
          ...this.items(s.agents.rows, "agents", "sample", SAMPLE_OPEN, SAMPLE_STARTING, t),
          ...this.items(s.linear.rows, "linear", "sample", SAMPLE_OPEN, SAMPLE_STARTING, t),
          ...SAMPLE_LINES.map((v) => this.line(v, t)),
        ]));
    }
    const s = this.shown();
    const v = s[this.view];
    const opened = shared(OPEN);
    return box()
      .child(this.header(this.view, s.counts, t))
      .child(rows(v.rows
        ? this.items(v.rows, this.view, s.space, opened && typeof opened === "object" ? opened : null, this.starting, t)
        : [this.line(v, t)]));
  }
}
