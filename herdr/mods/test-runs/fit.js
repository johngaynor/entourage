// How tall the Test runs section's block is, and how many of its rows show.
// It is apart from main.js, and imports nothing, so that the tests can run it
// with node (test/test-runs.sh). So it uses only what any JavaScript has:
// nothing of Herdr's, and nothing of node's.
//
// The block is as tall as what it shows: one line with no run going, and a
// row taller for each run going. It takes no more than the room its column
// leaves it, so it never squeezes another section of the sidebar, or a list
// below its min. When the room is short of a row for every run, the rows
// that fit show, and a line says how many more runs there are.

// The section's sizes, in the layout's px, as main.js draws it: the line
// above it, its padding above and below, a line of its 11px text at a line
// height of 1.25, and the gap between two lines. A row is one line.
export const BORDER = 1;
export const PAD = 6;
export const LINE = 11 * 1.25;
export const GAP = 2;

// The block's px for this many lines, rounded up to a whole px: the first
// line, then a line for each row, and one for how many more runs there are.
export const height = (lines) => Math.ceil(BORDER + 2 * PAD + lines * LINE + (lines - 1) * GAP);

// The first node of the layout, in the order it lists them, that passes the
// test, and the node it is a child of: { node, parent }, or null when there
// is none. The root's parent is null.
export function find(node, test, parent = null) {
  if (!node || typeof node !== "object") return null;
  if (test(node)) return { node, parent };
  for (const child of Array.isArray(node.children) ? node.children : []) {
    const found = find(child, test, node);
    if (found) return found;
  }
  return null;
}

// The least height of a layout node: its px, else its min, else what its
// children need, which is all of them in a column and the tallest of them
// otherwise. A hidden node needs none.
export function least(node) {
  if (!node || typeof node !== "object" || node.hidden) return 0;
  const px = node.size?.px;
  if (typeof px === "number") return px;
  if (typeof node.min === "number") return node.min;
  const needs = (Array.isArray(node.children) ? node.children : []).map(least);
  if (!needs.length) return 0;
  return node.type === "column" ? needs.reduce((all, one) => all + one, 0) : Math.max(...needs);
}

// The room the block may take, in px: the window's height less the least
// of every other child of its column. at is the block, as find gives it.
// Null when the block is not a column's child, since its px would then be
// its width, or when the window's height is not known.
export function room(at, tall) {
  if (!at || at.parent?.type !== "column" || !(tall > 0)) return null;
  return at.parent.children.reduce((left, child) => (child === at.node ? left : left - least(child)), tall);
}

// With count runs going and room px for the block, { rows, more, px }: how
// many rows show, how many more runs there are than rows, and the block's
// px. Every row shows when the room holds them all. Otherwise the first rows
// that fit show, and a line under them says how many more there are; with
// no room for that line either, the first line says it. The px is never less
// than one line, which is all it is with no run going. With room null, every
// row shows, and there is no px.
export function fit(count, room) {
  const runs = Math.max(0, Math.floor(Number(count)) || 0);
  if (room === null || room === undefined) return { rows: runs, more: 0, px: null };
  if (!runs || height(1 + runs) <= room) return { rows: runs, more: 0, px: height(1 + runs) };
  let rows = runs - 1;
  while (rows > 0 && height(2 + rows) > room) rows -= 1;
  if (!rows && height(2) > room) return { rows: 0, more: runs, px: height(1) };
  return { rows, more: runs - rows, px: height(2 + rows) };
}

// Whether, in the block fit gives, how many more runs there are has a line
// of its own under the rows. When it does not, the first line says it.
export const below = (shown) => shown.more > 0 && shown.px !== null && shown.px > height(1 + shown.rows);
