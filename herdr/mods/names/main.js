// Gives the spaces and tabs the Herdr app took in from herdr-core the names
// ocnus gave them. A layout places it only so that it runs: on `default`,
// in a block 1px wide, where it draws nothing. Where its block's props have
// `note`, as on the `showcase` layout, a blank block would say nothing, so
// it draws a note saying what it does. `herdr-app check` draws the note too.
//
// An agent that `ocnus task new` or `task start` started while the app
// was closed runs in a herdr-core terminal with Herdr's own labels,
// herdr.space and herdr.tab, so the app shows it as a tab once it opens, and
// with ocnus's, among them ocnus.space, the space's name, and
// ocnus.tab, the tab's. The app makes a space or tab of an id it does not
// know under its own names: a space after where its first terminal is, a tab
// after its place. This mod renames each such space and tab to ocnus's
// name for it.
//
// It names only what nobody has named (`named` in spaces()), so a name the
// person gives stays, and it asks for each name once while it runs, so a
// space or tab given Herdr's own name again keeps it. It holds no rules of
// ocnus's: the names are the labels ocnus put on the terminals.
import { View, div } from "gpui-kit";
import { v_flex } from "gpui-base";
import { checking, props, run, spaces, terminals, theme } from "herdr";

// What the note says the mod does.
const NOTE = "Draws nothing. It gives the spaces and tabs the app takes in from herdr-core the names ocnus gave them.";

// A label's value, when it is a name: a string that is not empty.
function label(labels, key) {
  const value = labels?.[key];
  return typeof value === "string" && value !== "" ? value : null;
}

// What to rename: [command, id, name] for each space and tab on this
// computer that a terminal labelled by ocnus is in and nobody has named.
function unnamed() {
  const spaceOf = new Map();
  const tabOf = new Map();
  for (const space of spaces()) {
    if (space.machine) continue;
    spaceOf.set(space.id, space);
    for (const tab of space.tabs) tabOf.set(tab.id, tab);
  }
  const found = [];
  for (const terminal of terminals()) {
    const labels = terminal.labels;
    const space = spaceOf.get(labels?.["herdr.space"]);
    const tab = tabOf.get(labels?.["herdr.tab"]);
    const spaceName = label(labels, "ocnus.space");
    const tabName = label(labels, "ocnus.tab");
    if (tab && !tab.named && tabName) found.push(["tab.rename", tab.id, tabName]);
    if (space && !space.named && spaceName) found.push(["space.rename", space.id, spaceName]);
  }
  return found;
}

export default class Names extends View {
  init() {
    // The spaces and tabs this copy has asked to rename, by command and id.
    this.asked = new Set();
  }

  // Herdr renders this again whenever its spaces or terminals change, so a
  // terminal it takes in is named as soon as it shows.
  render() {
    if (!checking()) {
      for (const [command, id, name] of unnamed()) {
        const key = `${command} ${id}`;
        if (this.asked.has(key)) continue;
        this.asked.add(key);
        run(command, { id, name });
      }
    }
    // Nothing to see, unless the layout asks for the note.
    return checking() || props()?.note ? this.note() : div();
  }

  // The note: the mod's name, then what it does, wrapping, in a block like
  // the Usage section's, and with its line height, so that three lines fit
  // the 64px the showcase gives its row.
  note() {
    const t = theme();
    return v_flex().size_full().px(14).py(6).gap(2).justify_center().line_height(1.25).overflow_hidden()
      .bg(t.chrome).border_t(1).border_color(t.border).text_size(11)
      .child(div().flex_none().text_color(t.muted).child("names"))
      .child(div().whitespace_normal().text_color(t.dim).child(NOTE));
  }
}
