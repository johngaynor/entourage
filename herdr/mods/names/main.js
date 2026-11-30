// Gives the spaces and tabs the Herdr app took in from herdr-core the names
// entourage gave them. It draws nothing: a layout places it only so that it
// runs.
//
// An agent that `entourage task new` or `task start` started while the app
// was closed runs in a herdr-core terminal with Herdr's own labels,
// herdr.space and herdr.tab, so the app shows it as a tab once it opens, and
// with entourage's, among them entourage.space, the space's name, and
// entourage.tab, the tab's. The app makes a space or tab of an id it does not
// know under its own names: a space after where its first terminal is, a tab
// after its place. This mod renames each such space and tab to entourage's
// name for it.
//
// It names only what nobody has named (`named` in spaces()), so a name the
// person gives stays, and it asks for each name once while it runs, so a
// space or tab given Herdr's own name again keeps it. It holds no rules of
// entourage's: the names are the labels entourage put on the terminals.
import { View, div } from "gpui-kit";
import { checking, run, spaces, terminals } from "herdr";

// A label's value, when it is a name: a string that is not empty.
function label(labels, key) {
  const value = labels?.[key];
  return typeof value === "string" && value !== "" ? value : null;
}

// What to rename: [command, id, name] for each space and tab on this
// computer that a terminal labelled by entourage is in and nobody has named.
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
    const spaceName = label(labels, "entourage.space");
    const tabName = label(labels, "entourage.tab");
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
    return div();
  }
}
