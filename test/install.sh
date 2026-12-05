# Tests for install, update and status. Sourced by test/run.sh.

install_links_everything() {
  "$E" install >/dev/null || fail "install exited non-zero"
  is_link_to "$APP/mods/cpu" "$REPO/herdr/mods/cpu" || fail "cpu mod not linked"
  is_link_to "$APP/mods/layout-switch" "$REPO/herdr/mods/layout-switch" || fail "layout-switch not linked"
  is_link_to "$APP/layouts/default.json" "$REPO/herdr/layouts/default.json" || fail "default layout not linked"
  is_link_to "$APP/layouts/test.json" "$REPO/herdr/layouts/test.json" || fail "test layout not linked"
  is_link_to "$HOME/.local/bin/ocnus" "$REPO/cli/ocnus" || fail "ocnus not linked onto PATH"
}

install_is_repeatable() {
  "$E" install >/dev/null
  out=$("$E" install) || fail "second install exited non-zero"
  case $out in *"nothing new to link"*) ;; *) fail "second install linked something: $out" ;; esac
}

works_through_the_path_link() {
  stub_core
  "$E" install >/dev/null
  "$HOME/.local/bin/ocnus" status >/dev/null || fail "status through the PATH link failed"
}

# What is new in the repo since install is linked by update: a mod, a skill
# and a profile, each with a name no real one has.
update_links_what_is_new() {
  "$E" install >/dev/null
  mkdir "$REPO/herdr/mods/made-up-mod" && echo x > "$REPO/herdr/mods/made-up-mod/main.js"
  echo '{}' > "$REPO/herdr/mods/made-up-mod/mod.json"
  mkdir "$REPO/skills/made-up-skill" && echo x > "$REPO/skills/made-up-skill/SKILL.md"
  echo x > "$REPO/agents/made-up-profile.md"
  "$E" update --no-pull >/dev/null || fail "update exited non-zero"
  is_link_to "$APP/mods/made-up-mod" "$REPO/herdr/mods/made-up-mod" || fail "new mod not linked"
  is_link_to "$SK/made-up-skill" "$REPO/skills/made-up-skill" || fail "new skill not linked"
  is_link_to "$AG/made-up-profile.md" "$REPO/agents/made-up-profile.md" || fail "new profile not linked"
}

update_removes_stale_links() {
  "$E" install >/dev/null
  rm -rf "$REPO/herdr/mods/cpu"
  rm "$REPO/herdr/layouts/test.json"
  "$E" update --no-pull >/dev/null || fail "update exited non-zero"
  [ ! -L "$APP/mods/cpu" ] || fail "stale mod link left behind"
  [ ! -L "$APP/layouts/test.json" ] || fail "stale layout link left behind"
  [ -L "$APP/mods/layout-switch" ] || fail "a live link was removed"
}

# On a clone, git leaves a renamed or removed mod's folder behind when it
# still holds the files herdr-app check writes, which herdr/.gitignore
# ignores. update drops the link and leaves the folder.
update_drops_a_mod_left_without_mod_json() {
  "$E" install >/dev/null
  rm "$REPO/herdr/mods/cpu/main.js" "$REPO/herdr/mods/cpu/mod.json"
  echo '{}' > "$REPO/herdr/mods/cpu/jsconfig.json"
  echo '// types' > "$REPO/herdr/mods/cpu/gpui-kit.d.ts"
  out=$("$E" update --no-pull) || fail "update exited non-zero: $out"
  [ ! -L "$APP/mods/cpu" ] && [ ! -e "$APP/mods/cpu" ] || fail "the cpu mod's link is still there"
  case $out in *"removed  mods/cpu (herdr/mods/cpu has no mod.json; the folder is left in the repo)"*) ;;
    *) fail "update did not say it removed the cpu mod's link: $out" ;; esac
  [ "$(ls "$REPO/herdr/mods/cpu" | tr '\n' ' ')" = "gpui-kit.d.ts jsconfig.json " ] ||
    fail "the folder left in the repo holds: $(ls "$REPO/herdr/mods/cpu")"
  is_link_to "$APP/mods/layout-switch" "$REPO/herdr/mods/layout-switch" || fail "a live mod's link was removed"
}

# What LAB-134 left on a machine: the projects mod's link, into a folder of
# the repo that holds only a file herdr-app check wrote.
status_does_not_call_a_mod_without_mod_json_linked() {
  "$E" install >/dev/null
  mkdir "$REPO/herdr/mods/projects" && echo '{}' > "$REPO/herdr/mods/projects/jsconfig.json"
  ln -s "$REPO/herdr/mods/projects" "$APP/mods/projects"
  out=$("$E" status)
  case $out in *"linked     mods/projects"*) fail "status calls the projects mod linked: $out" ;; esac
  case $out in *"linked     mods/cpu"*) ;; *) fail "status does not call the cpu mod linked: $out" ;; esac
}

# The mod that lists the spaces was called projects, and is ocnus-spaces
# now: Herdr ships a mod of its own called spaces, its sidebar list, as a real
# folder. On a machine set up before, an update drops the link to the old
# folder, links the new one, and leaves Herdr's spaces mod as it is.
update_swaps_the_projects_mod_for_ocnus_spaces() {
  [ ! -e "$ROOT/herdr/mods/projects" ] || fail "herdr/mods/projects is still in the repo"
  [ -f "$ROOT/herdr/mods/ocnus-spaces/main.js" ] || { fail "there is no herdr/mods/ocnus-spaces/main.js"; return; }
  cp -R "$ROOT/herdr/mods/ocnus-spaces" "$REPO/herdr/mods/ocnus-spaces"
  # The link the old mod left, into a folder of the repo that is gone.
  ln -s "$REPO/herdr/mods/projects" "$APP/mods/projects"
  rm -rf "$APP/mods/spaces"; mkdir "$APP/mods/spaces"
  echo herdr > "$APP/mods/spaces/main.js"; echo '{"title":"Spaces"}' > "$APP/mods/spaces/mod.json"
  out=$("$E" update --no-pull) || fail "update exited non-zero: $out"
  [ ! -L "$APP/mods/projects" ] && [ ! -e "$APP/mods/projects" ] || fail "the projects mod's link is still there"
  case $out in *"removed  mods/projects"*) ;; *) fail "update did not say it removed the projects mod: $out" ;; esac
  is_link_to "$APP/mods/ocnus-spaces" "$REPO/herdr/mods/ocnus-spaces" || fail "ocnus-spaces is not linked"
  [ -d "$APP/mods/spaces" ] && [ ! -L "$APP/mods/spaces" ] || fail "Herdr's spaces mod is not a real folder any more"
  [ "$(ls "$APP/mods/spaces" | tr '\n' ' ')" = "main.js mod.json " ] || fail "Herdr's spaces mod holds: $(ls "$APP/mods/spaces")"
  [ "$(cat "$APP/mods/spaces/main.js")" = herdr ] || fail "Herdr's spaces mod was changed"
  case $out in *mods/spaces*) fail "update did something with Herdr's spaces mod: $out" ;; esac
}

# The default layout holds ocnus's panels: the Ocnus spaces panel in
# the sidebar, in place of Herdr's own list of spaces, the spaces mod, and
# only a layout places it; the Layout dropdown, Cards, Steps, the step
# counts, Usage, Memory and CPU in the sidebar, with the step counts right
# above Usage, in a block of 72px, a line taller, Usage right above Memory
# and Memory right above CPU, all three as small, 64px, and the step counts,
# Usage and Memory placed by the layouts alone; and the settings button at
# the end of the tab bar, with only the names mod, which draws nothing, after
# it. Herdr's Agents section, the agents mod, is on it nowhere.
default_layout_places_ocnus_panels() {
  local layout=$ROOT/herdr/layouts/default.json
  jq -e '
    def nodes: ., (.children[]? | nodes);
    [nodes | select(.content.mod? == "ocnus-spaces")] as $ours
    | ($ours | length) == 1 and $ours[0].id == "ocnus-spaces" and $ours[0].type == "block"
      and ([nodes | select(.content.mod? == "projects" or .content.mod? == "spaces")] | length) == 0
      and ([nodes | select(.id == "sidebar") | .. | objects | select(.content.mod? == "ocnus-spaces")] | length) == 1' \
    "$layout" >/dev/null ||
    fail "default.json does not place ocnus-spaces in the sidebar, once and with no projects or spaces mod"
  local mod
  for mod in layout-switch cards steps step-counts usage memory cpu; do
    jq -e --arg mod "$mod" '
      [.. | objects | select(.id? == "sidebar") | .. | objects | select(.content.mod? == $mod)] | length == 1' \
      "$layout" >/dev/null || fail "default.json does not place the $mod mod in the sidebar, once"
    jq -e --arg mod "$mod" '[.. | objects | select(.content.mod? == $mod)] | length == 1' "$layout" >/dev/null ||
      fail "default.json places the $mod mod more than once"
  done
  # Usage is the sidebar's own child right before Memory, so it shows right
  # above it, in a block as small.
  jq -e '
    [.. | objects | select(.id? == "sidebar")][0].children as $side
    | ([$side[].id] | index("memory")) as $memory
    | $memory != null and $memory > 0 and $side[$memory - 1].id == "usage" and $side[$memory - 1].type == "block"
      and $side[$memory - 1].content.mod == "usage" and $side[$memory - 1].size == {px: 64}
      and $side[$memory].size == {px: 64}' \
    "$layout" >/dev/null ||
    fail "default.json does not place the usage mod in a block of 64px, as small as Memory, right above it in the sidebar"
  # The step counts are the sidebar's own child right before Usage, so they
  # show right above it, in a block of 72px.
  jq -e '
    [.. | objects | select(.id? == "sidebar")][0].children as $side
    | ([$side[].id] | index("usage")) as $usage
    | $usage != null and $usage > 0 and $side[$usage - 1].id == "step-counts" and $side[$usage - 1].type == "block"
      and $side[$usage - 1].content.mod == "step-counts" and $side[$usage - 1].size == {px: 72}' \
    "$layout" >/dev/null ||
    fail "default.json does not place the step-counts mod in a block of 72px right above Usage in the sidebar"
  jq -e '.place == "none" and .title == "Step counts"' "$ROOT/herdr/mods/step-counts/mod.json" >/dev/null 2>&1 ||
    fail "herdr/mods/step-counts/mod.json is not titled Step counts and placed by the layouts alone: $(cat "$ROOT/herdr/mods/step-counts/mod.json" 2>&1)"
  [ "$(jq '[.. | objects | select(.content.mod? == "agents" or .id? == "agents")] | length' "$layout")" = 0 ] ||
    fail "default.json still places Herdr's agents mod"
  jq -e '.place == "none" and .title == "Usage"' "$ROOT/herdr/mods/usage/mod.json" >/dev/null 2>&1 ||
    fail "herdr/mods/usage/mod.json is not titled Usage and placed by the layouts alone: $(cat "$ROOT/herdr/mods/usage/mod.json" 2>&1)"
  # Memory is the sidebar's own child right before CPU, so it shows right
  # above it, and both are blocks of 64px.
  jq -e '
    [.. | objects | select(.id? == "sidebar")][0].children as $side
    | ($side | map(.content.mod? // "") | index("memory")) as $at
    | $at != null and $side[$at + 1].content.mod? == "cpu"
      and ([$side[$at], $side[$at + 1]] | map(.type == "block" and .size == {px: 64}) | all)' \
    "$layout" >/dev/null 2>&1 ||
    fail "default.json does not place the memory mod in a block of 64px, as small as CPU, right above it in the sidebar"
  jq -e '.place == "none" and .title == "Memory"' "$ROOT/herdr/mods/memory/mod.json" >/dev/null 2>&1 ||
    fail "herdr/mods/memory/mod.json is not titled Memory and placed by the layouts alone: $(cat "$ROOT/herdr/mods/memory/mod.json" 2>&1)"
  jq -e '
    [.. | objects | select(.id? == "top")] as $top
    | ($top | length) == 1 and $top[0].type == "row"
      and ([$top[0].children[].content.mod?] == ["tabs", "agent-settings", "names"])' \
    "$layout" >/dev/null ||
    fail "default.json's tab bar is not Herdr's tabs, the settings button, then the names mod"
  jq -e '.place == "none" and .title == "Ocnus spaces"' "$ROOT/herdr/mods/ocnus-spaces/mod.json" >/dev/null 2>&1 ||
    fail "herdr/mods/ocnus-spaces/mod.json is not titled Ocnus spaces and placed by the layouts alone: $(cat "$ROOT/herdr/mods/ocnus-spaces/mod.json" 2>&1)"
}

# The vibe layout sets ocnus's mods out in three columns of the root row, so
# each is the window's full height. The left one is the sidebar, as wide as
# default's and with nothing between its children: the brand with the names
# mod beside it, which draws nothing and runs only while a layout places it,
# the Layout dropdown, which is how the human goes back to default, the Ocnus
# spaces panel, and at the bottom the step-counts section, the Usage section,
# the Memory mod and the CPU mod, each the size default gives it. The middle
# one holds the places for the card list and for Brainstorm, and the right
# one the place for Needs you: columns with nothing in them, which each of
# those mods' cards swaps for its block. So vibe names no mod that is not
# here, which Herdr would count as missing. It has no Files panel, no Changes
# panel, no tab bar and no block for a tab's terminals, shown or hidden. Its
# picture for Herdr's Settings is the .svg beside it.
vibe_layout_places_ocnus_mods() {
  local layout=$ROOT/herdr/layouts/vibe.json default=$ROOT/herdr/layouts/default.json mod size
  [ -f "$layout" ] || { fail "there is no herdr/layouts/vibe.json"; return; }
  jq -e 'type == "object"' "$layout" >/dev/null 2>&1 || { fail "herdr/layouts/vibe.json is not a JSON object"; return; }
  jq -e '
    .type == "row" and (has("padding") | not) and ([.children[].id] == ["sidebar", "middle", "right"])
      and all(.children[]; .type == "column" and (.hidden | not))' \
    "$layout" >/dev/null ||
    fail "vibe.json's root is not a row, with no padding, of three shown columns, sidebar, middle and right: $(jq -c '[.type, .padding, [.children[]? | [.id, .type]]]' "$layout")"
  jq -e '
    .children[0] | .size == {px: 268} and has("gap") == false and has("padding") == false and has("divider") == false' \
    "$layout" >/dev/null ||
    fail "vibe.json's sidebar is not 268px wide with no gap, padding or divider: $(jq -c '.children[0] | del(.children)' "$layout")"
  [ "$(jq -c '[.children[0].children[-4:][] | .id]' "$layout")" = '["step-counts","usage","memory","cpu"]' ] ||
    fail "vibe.json's sidebar does not end with step-counts, usage, memory and cpu: $(jq -c '[.children[0].children[]?.id]' "$layout")"
  for mod in step-counts usage memory cpu; do
    size=$(jq -c --arg id "$mod" '[.. | objects | select(.id? == $id)][0].size' "$default")
    jq -e --arg mod "$mod" --argjson size "$size" '
      [.children[0].children[-4:][] | select(.id == $mod)][0]
      | .type == "block" and .content.mod == $mod and (.hidden | not)
        and $size != null and ($size | has("px")) and .size == $size' \
      "$layout" >/dev/null ||
      fail "vibe.json's $mod is not a shown block of the $mod mod with the px size default.json gives its own, $size: $(jq -c --arg mod "$mod" '[.. | objects | select(.id? == $mod)][0]' "$layout")"
  done
  jq -e '
    .children[0].children[-5]
    | .id == "ocnus-spaces" and .type == "block" and .content.mod == "ocnus-spaces" and (.hidden | not)' \
    "$layout" >/dev/null ||
    fail "vibe.json's sidebar does not have the Ocnus spaces panel, shown, right above step-counts: $(jq -c '[.children[0].children[]?.id]' "$layout")"
  # Placed once in the whole layout, in a block that shows: neither it nor
  # anything it is in is hidden.
  for mod in ocnus-spaces layout-switch names; do
    jq -e --arg mod "$mod" '
      def nodes: ., (.children[]? | nodes);
      def shown: select(.hidden | not) | ., (.children[]? | shown);
      ([nodes | select(.content.mod? == $mod)] | length) == 1
        and ([.children[0] | shown | select(.type == "block" and .content.mod? == $mod)] | length) == 1' \
      "$layout" >/dev/null || fail "vibe.json does not place the $mod mod once, in a shown block of the sidebar"
  done
  jq -e '
    def nodes: ., (.children[]? | nodes);
    [nodes | select(.content.mod? == "names")][0] | .id == "names" and .size == {px: 1}' \
    "$layout" >/dev/null || fail "vibe.json's names block is not 1px wide, as small as a block can be"
  jq -e '.place == "none"' "$ROOT/herdr/mods/names/mod.json" >/dev/null 2>&1 ||
    fail "herdr/mods/names/mod.json is not placed by the layouts alone: $(cat "$ROOT/herdr/mods/names/mod.json" 2>&1)"
  jq -e '
    def places: [.children[] | [.id, .type, .children, (.hidden | not)]];
    (.children[1] | places) == [["card-list", "column", [], true], ["brainstorm", "column", [], true]]
      and (.children[2] | places) == [["needs-you", "column", [], true]]' \
    "$layout" >/dev/null ||
    fail "vibe.json's middle is not the empty columns card-list then brainstorm, and its right the empty column needs-you: $(jq -c '[.children[1:][] | .children]' "$layout")"
  # A mod that is not installed is a missing mod to Herdr, unless its block
  # is hidden. workspace-chrome is Herdr's own.
  for mod in $(jq -r '[.. | objects | select(has("content") and (.hidden | not)) | .content.mod? | strings] | unique[]' "$layout"); do
    [ "$mod" = workspace-chrome ] || [ -f "$ROOT/herdr/mods/$mod/mod.json" ] ||
      fail "vibe.json names the $mod mod in a block that is not hidden, and there is no herdr/mods/$mod/mod.json"
  done
  [ "$(jq -c '[.. | objects | select(has("content")) | select(.content.mod? == "files" or .content.mod? == "changes" or .content.mod? == "tabs" or (.content | objects | has("tab"))) | .id]' "$layout")" = '[]' ] ||
    fail "vibe.json has a Files panel, a Changes panel, a tab bar or a block for a tab's terminals: $(jq -c '[.. | objects | select(has("content")) | {id, content}]' "$layout")"
  [ "$(jq -r '.preview' "$layout")" = layouts/vibe.svg ] ||
    fail "vibe.json's preview is not layouts/vibe.svg: $(jq -c '.preview' "$layout")"
  [ -f "$ROOT/herdr/layouts/vibe.svg" ] || { fail "there is no herdr/layouts/vibe.svg"; return; }
  case $(head -c 4 "$ROOT/herdr/layouts/vibe.svg") in '<svg') ;;
    *) fail "herdr/layouts/vibe.svg does not open with <svg: $(head -c 40 "$ROOT/herdr/layouts/vibe.svg")" ;; esac
}

# ocnus has three layouts: default; showcase, which places every mod ocnus
# links; and vibe, with its picture for Herdr's Settings. The package ships
# herdr/ whole, so what the repo holds is what the package holds, and install
# links those four files alone. status lists each as linked, as Herdr's Layout
# dropdown lists each layout Herdr holds.
the_repo_ships_its_layouts() {
  local want='default.json showcase.json vibe.json vibe.svg ' f out
  [ "$(ls -A "$ROOT/herdr/layouts" | tr '\n' ' ')" = "$want" ] ||
    fail "herdr/layouts does not hold default.json, showcase.json, vibe.json and vibe.svg alone: $(ls -A "$ROOT/herdr/layouts" | tr '\n' ' ')"
  rm -rf "$REPO/herdr/layouts"
  cp -R "$ROOT/herdr/layouts" "$REPO/herdr/layouts"
  "$E" install >/dev/null || fail "install exited non-zero"
  [ "$(ls -A "$APP/layouts" | tr '\n' ' ')" = "$want" ] ||
    fail "install did not leave default.json, showcase.json, vibe.json and vibe.svg alone in Herdr's layouts: $(ls -A "$APP/layouts" | tr '\n' ' ')"
  out=$("$E" status 2>&1)
  for f in $want; do
    is_link_to "$APP/layouts/$f" "$REPO/herdr/layouts/$f" || fail "layouts/$f is not linked"
    grep -qx "  linked     layouts/$f" <<<"$out" || fail "status does not list layouts/$f as linked: $out"
  done
}

# A machine installed before the showcase, with default alone, gets its link
# from the next update, as it would any new layout, and keeps default's.
update_links_the_showcase() {
  local out
  [ -f "$ROOT/herdr/layouts/showcase.json" ] || { fail "there is no herdr/layouts/showcase.json"; return; }
  rm -rf "$REPO/herdr/layouts"
  mkdir "$REPO/herdr/layouts"
  cp "$ROOT/herdr/layouts/default.json" "$REPO/herdr/layouts/default.json"
  "$E" install >/dev/null || fail "install exited non-zero"
  [ ! -e "$APP/layouts/showcase.json" ] || fail "install linked a showcase the repo did not hold yet"
  # What the update brings.
  cp "$ROOT/herdr/layouts/showcase.json" "$REPO/herdr/layouts/showcase.json"
  out=$("$E" update --no-pull 2>&1) || fail "update exited non-zero: $out"
  is_link_to "$APP/layouts/showcase.json" "$REPO/herdr/layouts/showcase.json" || fail "update did not link the showcase layout: $out"
  case $out in *"  linked   layouts/showcase.json"*) ;; *) fail "update did not say it linked layouts/showcase.json: $out" ;; esac
  is_link_to "$APP/layouts/default.json" "$REPO/herdr/layouts/default.json" || fail "update left default unlinked: $out"
}

# A layout's picture, the .svg its "preview" names, is beside it in
# herdr/layouts, where Herdr looks for it, and is linked as the layout is:
# by install, listed by status, and its link removed by update once the file
# is gone. A file there that is neither a layout nor a picture is not linked.
install_links_a_layouts_picture() {
  stub_core
  echo '<svg xmlns="http://www.w3.org/2000/svg"/>' > "$REPO/herdr/layouts/test.svg"
  echo notes > "$REPO/herdr/layouts/notes.txt"
  out=$("$E" install) || fail "install exited non-zero: $out"
  is_link_to "$APP/layouts/test.svg" "$REPO/herdr/layouts/test.svg" || fail "the layout's picture is not linked"
  case $out in *"  linked   layouts/test.svg"*) ;; *) fail "install did not say it linked the picture: $out" ;; esac
  [ ! -e "$APP/layouts/notes.txt" ] && [ ! -L "$APP/layouts/notes.txt" ] ||
    fail "install linked a file that is neither .json nor .svg"
  [ "$(ls -A "$APP/layouts" | tr '\n' ' ')" = 'default.json test.json test.svg ' ] ||
    fail "install did not leave the two layouts and the picture alone in Herdr's layouts: $(ls -A "$APP/layouts" | tr '\n' ' ')"
  out=$("$E" status) || fail "status exited non-zero with the picture linked: $out"
  case $out in *"  linked     layouts/test.svg"*) ;; *) fail "status did not list the picture as linked: $out" ;; esac
  case $out in *notes.txt*) fail "status listed a file that is neither .json nor .svg: $out" ;; esac
  rm "$REPO/herdr/layouts/test.svg"
  out=$("$E" update --no-pull) || fail "update exited non-zero: $out"
  [ ! -L "$APP/layouts/test.svg" ] && [ ! -e "$APP/layouts/test.svg" ] ||
    fail "the picture's link is still there once the file is gone"
  case $out in *"  removed  layouts/test.svg (no longer in the repo)"*) ;;
    *) fail "update did not say it removed the picture's link: $out" ;; esac
  is_link_to "$APP/layouts/test.json" "$REPO/herdr/layouts/test.json" || fail "update removed the link of a layout that is still there"
  out=$("$E" status) || fail "status exited non-zero once the picture was gone: $out"
  case $out in *layouts/test.svg*) fail "status still lists the picture once it is gone: $out" ;; esac
}

# install ends by telling the human to switch Herdr to default, and that
# ctrl-shift-l does it from Herdr's own layout, which has no Layout dropdown,
# whether Herdr is running or not.
install_says_to_pick_default() {
  local out last
  : >"$TMP/herdr-closed"
  out=$("$E" install) || fail "install exited non-zero with Herdr closed"
  case $out in *"the Herdr app is not open"*) ;; *) fail "install did not see Herdr closed: $out" ;; esac
  last=$(printf '%s\n' "$out" | tail -n 1)
  case $last in *"the default layout"*ctrl-shift-l*"Herdr's own layout"*) ;;
    *) fail "install's last line with Herdr closed does not say to pick default, with ctrl-shift-l from Herdr's own layout: $last" ;; esac
  rm "$TMP/herdr-closed"
  out=$("$E" install) || fail "install exited non-zero with Herdr running"
  case $out in *"refreshed Herdr"*) ;; *) fail "install did not see Herdr running: $out" ;; esac
  last=$(printf '%s\n' "$out" | tail -n 1)
  case $last in *"the default layout"*ctrl-shift-l*"Herdr's own layout"*) ;;
    *) fail "install's last line with Herdr running does not say to pick default, with ctrl-shift-l from Herdr's own layout: $last" ;; esac
}

# The READMEs describe ocnus's layouts, default, showcase and vibe: nothing
# says ocnus has one layout, and nothing names the test layout, which is gone.
# Their set-up steps send the human to default. herdr/README.md's table of
# what is here has a row for the showcase that says it places every mod, and
# a row for vibe that names what its columns hold: the Ocnus spaces panel, and
# the places for the card list, Brainstorm and Needs you. A phrase may wrap
# onto the next line, so each file is read as one.
readmes_name_the_layouts() {
  local f row want
  : >"$TMP/wrong-layouts"
  for f in "$ROOT/README.md" "$ROOT/herdr/README.md"; do
    tr '\n' ' ' <"$f" |
      grep -o -i -E '.{0,30}(test\.json|`test` +layout|a +layout +\(a +whole-window|the +layout +we +own|its +own +mods +and +layout([^s]|$)).{0,30}' |
      sed "s#^#${f#"$ROOT"/}: #" >>"$TMP/wrong-layouts"
  done
  [ ! -s "$TMP/wrong-layouts" ] ||
    fail "these passages name the test layout, or say ocnus has one layout:"$'\n'"$(cat "$TMP/wrong-layouts")"
  row=$(grep -F '| `layouts/showcase.json` |' "$ROOT/herdr/README.md") || row=
  [ -n "$row" ] || fail "herdr/README.md's table has no row for layouts/showcase.json"
  case $row in '' | *'every mod'*) ;; *) fail "herdr/README.md's row for layouts/showcase.json does not say it places every mod: $row" ;; esac
  # No pipe: grep -q stops at its match, and under pipefail the cut pipe fails the case.
  grep -qF '`default`' <<<"$(awk '/^## / { on = ($0 == "## Set up a clean machine") } on' "$ROOT/herdr/README.md")" ||
    fail "herdr/README.md's Set up a clean machine does not name the default layout"
  grep -qF '`default`' <<<"$(awk '/^## / { on = ($0 == "## Setting up a machine") } on' "$ROOT/README.md")" ||
    fail "README.md's Setting up a machine does not name the default layout"
  # A row of a table is one line.
  row=$(awk '/^## / { on = ($0 == "## What'"'"'s here") } on' "$ROOT/herdr/README.md" | grep -F '| `layouts/vibe.json` |')
  [ "$(printf '%s' "$row" | grep -c '')" = 1 ] ||
    { fail "herdr/README.md's What's here does not have one row for layouts/vibe.json: $row"; return; }
  for want in 'Ocnus spaces panel' 'card list' 'Brainstorm' 'Needs you'; do
    case $row in *"$want"*) ;; *) fail "herdr/README.md's row for layouts/vibe.json does not name $want: $row" ;; esac
  done
}

# The value of the attribute $2 in the tag $1, or nothing when the tag has none.
tag_attr() { printf '%s\n' "$1" | sed -n "s/.*[[:space:]]$2=\"\([^\"]*\)\".*/\1/p"; }

# How many frames the GIF $1 holds, counted from its own blocks: the header,
# the screen descriptor and its colour table, then extensions and images, each
# ending in a run of sub-blocks, up to the trailer. For a file that is not a
# whole GIF89a, why it is not.
gif_frames() {
  od -An -v -tu1 "$1" | awk '
    { for (i = 1; i <= NF; i++) b[n++] = $i + 0 }
    END {
      if (b[0] " " b[1] " " b[2] " " b[3] " " b[4] " " b[5] != "71 73 70 56 57 97") {
        print "it does not start with GIF89a"
        exit
      }
      p = 13
      if (b[10] >= 128) p += 3 * 2 ^ (b[10] % 8 + 1)
      while (p < n && b[p] != 59) {
        if (b[p] == 33) p += 2
        else if (b[p] == 44) {
          frames++
          flags = b[p + 9]
          p += 10
          if (flags >= 128) p += 3 * 2 ^ (flags % 8 + 1)
          p++
        } else break
        while (p < n && b[p] > 0) p += b[p] + 1
        p++
      }
      if (p != n - 1 || b[p] != 59) {
        print "its blocks stop making sense at byte " p " of " n
        exit
      }
      print frames + 0
    }'
}

# README.md opens with the banner of Ocnus and his donkey, above its title and
# everything else: a <picture> whose <source>s give GitHub the dark GIF for a
# reader on a dark theme and the light GIF for one on a light theme. Their
# paths are relative, so GitHub shows the GIFs of the branch it is showing.
# npmjs.com shows the README too, and the package leaves the GIFs out
# (package_leaves_out_the_banner in test/release.sh), so the <img>, which is
# what is left where the <source>s are dropped, names the light GIF by where
# GitHub serves it from main. The banner moves, so each GIF has more than one
# frame. The <img>'s alt text is what a screen reader gets of the banner, and
# a reader whose images do not load.
readme_opens_with_the_banner() {
  local readme=$ROOT/README.md top tags names theme tag gif frames img repo want
  grep -qx '# ocnus' "$readme" || { fail "README.md has no '# ocnus' title"; return; }
  # All that is above the title, as one line, then its tags, a line each.
  top=$(awk '$0 == "# ocnus" { exit } { print }' "$readme" | tr '\n' ' ')
  tags=$(printf '%s\n' "$top" | grep -o '<[^>]*>')
  names=$(printf '%s\n' "$tags" | sed 's/^<\([^[:space:]>]*\).*/\1/' | tr '\n' ' ' | sed 's/ $//')
  [ "$names" = 'p picture source source img /picture /p' ] ||
    fail "README.md does not open with the banner, a <picture> of two <source>s and an <img> inside a <p>: the tags above its title are '$names'"
  [ -z "$(printf '%s\n' "$top" | sed 's/<[^>]*>//g' | tr -d '[:space:]')" ] ||
    fail "README.md has more than the banner above its title: $top"

  for theme in dark light; do
    tag=$(printf '%s\n' "$tags" | grep '^<source ' | grep -F "media=\"(prefers-color-scheme: $theme)\"")
    [ "$(tag_attr "$tag" srcset)" = "assets/banner-$theme.gif" ] ||
      fail "README.md's banner does not give a reader on a $theme theme assets/banner-$theme.gif, in one <source> of its own: $(printf '%s\n' "$tags" | grep '^<source ' | tr '\n' ' ')"
    gif=$ROOT/assets/banner-$theme.gif
    [ -f "$gif" ] || { fail "there is no assets/banner-$theme.gif"; continue; }
    frames=$(gif_frames "$gif")
    case $frames in
      '' | *[!0-9]*) fail "assets/banner-$theme.gif is not a whole GIF: $frames" ;;
      0 | 1) fail "assets/banner-$theme.gif does not move: it has no second frame" ;;
    esac
  done

  img=$(printf '%s\n' "$tags" | grep '^<img ')
  [ -n "$(tag_attr "$img" alt | tr -d '[:space:]')" ] ||
    fail "README.md's banner has no alt text to say what it shows: $img"
  repo=$(jq -r '.repository.url' "$ROOT/package.json")
  repo=${repo#git+}
  repo=${repo%.git}
  case $repo in
    https://github.com/*/*) ;;
    *) fail "package.json's repository is not a repo on GitHub: $repo"; return ;;
  esac
  want=https://raw.githubusercontent.com/${repo#https://github.com/}/main/assets/banner-light.gif
  [ "$(tag_attr "$img" src)" = "$want" ] ||
    fail "README.md's banner <img> does not name the light GIF by where GitHub serves it from main, $want, which npmjs.com needs: $img"
}

# The default layout places the names mod, which runs only while a layout
# places it: once, as a block in the tab bar's row beside agent-settings, as
# small as a block can be, since it draws nothing. Only a layout places it.
default_layout_places_names() {
  jq -e '
    def nodes: ., (.children[]? | nodes);
    [nodes | select(.content.mod? == "names")] as $ours
    | ($ours | length) == 1
      and ($ours[0] | .id == "names" and .type == "block" and (.hidden | not) and .size.px == 1)
      and ([nodes | select(.type == "row" and ([.children[]? | .content.mod] | index(["agent-settings", "names"])))] | length) == 1' \
    "$ROOT/herdr/layouts/default.json" >/dev/null ||
    fail "default.json does not place the names mod once, in a 1px block beside agent-settings"
  jq -e '.place == "none"' "$ROOT/herdr/mods/names/mod.json" >/dev/null 2>&1 ||
    fail "herdr/mods/names/mod.json is not placed by the layouts alone: $(cat "$ROOT/herdr/mods/names/mod.json" 2>&1)"
  [ -f "$ROOT/herdr/mods/names/main.js" ] || fail "there is no herdr/mods/names/main.js"
}

# --- the showcase layout ----------------------------------------------------

# jq's `shown`: the blocks of a layout that show as it opens, those not
# hidden, under no hidden node, and not under a child of a stack other than
# its active one. A floating block is none of them: it covers what is under
# it, and may peek from its edge.
SHOWN_JQ='
  def shown_from($on):
    ($on and (.hidden | not)) as $on
    | if .type == "block" then select($on)
      elif .type == "stack" then .active as $active | .children[]? | shown_from($on and .id == $active)
      else .children[]? | shown_from($on)
      end;
  def shown: shown_from(true);'

# What the showcase layout of the herdr folder $1 leaves out: each folder
# under $1/mods that holds a mod.json, which is what is_linkable in
# cli/lib/links.sh links, and is not the mod of exactly one shown block of
# $1/layouts/showcase.json. Prints one message that names each such mod and
# says to add a block for it, or nothing when there is none.
showcase_misses() {
  local m placed missing='' why=''
  placed=$(jq -r "$SHOWN_JQ"' [shown | .content.mod? | strings] | group_by(.) | map(select(length == 1) | .[0]) | .[]' \
    "$1/layouts/showcase.json" 2>&1) || { why=", which could not be read ($placed),"; placed=; }
  for m in "$1"/mods/*/; do
    m=${m%/}
    [ -f "$m/mod.json" ] || continue
    grep -qxF "${m##*/}" <<<"$placed" || missing="$missing${missing:+, }${m##*/}"
  done
  [ -z "$missing" ] ||
    printf '%s\n' "herdr/layouts/showcase.json$why does not show these mods, which ocnus install links, each in a block of its own: $missing. Add a block for each to herdr/layouts/showcase.json, one that shows as the layout opens: not hidden, under no hidden node, not behind another child of a stack, and the only one for its mod."
}

# The showcase places every mod ocnus install links, each in a block of its
# own that shows as the layout opens, so a card that adds a mod has to add it
# there too. $1 is the herdr folder to look at: the repo's own when the case
# runs, and a copy when showcase_names_a_mod_it_does_not_place runs it.
showcase_places_every_mod() {
  local out
  out=$(showcase_misses "${1:-$ROOT/herdr}")
  [ -z "$out" ] || fail "$out"
}

# The mods showcase_misses names in its message $1, sorted, a line each.
showcase_named() {
  sed -n 's/.* each in a block of its own: \(.*\)\. Add a block for each to .*/\1/p' <<<"$1" | tr ',' '\n' | tr -d ' ' | sort
}

# showcase_misses on the copy of herdr in $TMP/herdr, once its showcase is
# $TMP/showcase.json changed by the jq program $2: fails unless it names the
# mods $1, each followed by a space, and no other.
showcase_names_with() {
  local out
  jq "$2" "$TMP/showcase.json" >"$TMP/herdr/layouts/showcase.json" || { fail "could not change the copy with: $2"; return; }
  out=$(showcase_misses "$TMP/herdr")
  [ "$(showcase_named "$out" | tr '\n' ' ')" = "$1" ] ||
    fail "with the copy changed by $2, showcase_misses does not name ${1:-no mod}, and only that: $out"
}

# showcase_misses names each mod the showcase does not show: one it does not
# place, one whose block is hidden or under a hidden node, one behind a
# stack's other child, and one placed twice. It does not name a folder with
# no mod.json, which install does not link, nor a mod in a stack's active
# child. Its one message says to add a block to herdr/layouts/showcase.json,
# and showcase_places_every_mod fails with it. It runs on a copy of herdr in
# the case's own folder, its showcase changed in one place at a time.
showcase_names_a_mod_it_does_not_place() {
  local h=$TMP/herdr out got
  [ -f "$ROOT/herdr/layouts/showcase.json" ] || { fail "there is no herdr/layouts/showcase.json"; return; }
  mkdir "$h"
  cp -R "$ROOT/herdr/mods" "$ROOT/herdr/layouts" "$h/"
  cp "$h/layouts/showcase.json" "$TMP/showcase.json"
  out=$(showcase_misses "$h")
  [ -z "$out" ] || { fail "the copy of herdr misses a mod before it is changed: $out"; return; }

  mkdir "$h/mods/made-up-mod" "$h/mods/no-mod-json"
  echo x >"$h/mods/made-up-mod/main.js"
  echo '{}' >"$h/mods/made-up-mod/mod.json"
  echo '{}' >"$h/mods/no-mod-json/jsconfig.json"
  out=$(showcase_misses "$h")
  [ "$(showcase_named "$out")" = made-up-mod ] ||
    fail "showcase_misses does not name the made-up mod alone, the folder with no mod.json left out: $out"
  case $out in *'Add a block for each to herdr/layouts/showcase.json'*) ;;
    *) fail "showcase_misses does not say to add a block to herdr/layouts/showcase.json: $out" ;; esac
  [ "$(wc -l <<<"$out" | tr -d ' ')" = 1 ] || fail "showcase_misses printed more than one message: $out"
  got=$(case_name=showcase_places_every_mod; showcase_places_every_mod "$h")
  [ "$got" = "FAIL: showcase_places_every_mod: $out" ] ||
    fail "showcase_places_every_mod does not fail with what showcase_misses prints: $got"
  rm -rf "$h/mods/made-up-mod"

  # The cpu mod's block hidden, then under a hidden node.
  showcase_names_with 'cpu ' 'walk(if type == "object" and .content.mod? == "cpu" then . + {hidden: true} else . end)'
  showcase_names_with 'cpu ' 'walk(if type == "object" and .content.mod? == "cpu"
    then {id: "cpu-hider", type: "column", hidden: true, children: [.]} else . end)'
  # The memory mod's block behind a stack's active child, then the active one.
  showcase_names_with 'memory ' 'walk(if type == "object" and .content.mod? == "memory"
    then {id: "memory-stack", type: "stack", active: "memory-front",
      children: [{id: "memory-front", type: "block", content: {mod: "files"}}, .]} else . end)'
  showcase_names_with '' 'walk(if type == "object" and .content.mod? == "memory"
    then {id: "memory-stack", type: "stack", active: "memory",
      children: [{id: "memory-back", type: "block", content: {mod: "files"}}, .]} else . end)'
  # The cpu mod placed twice, in two shown blocks.
  showcase_names_with 'cpu ' 'walk(if type == "object" and (.children | type) == "array" and any(.children[]; .content.mod? == "cpu")
    then .children += [.children[] | select(.content.mod? == "cpu") | .id = "cpu-again"] else . end)'
}

# The showcase is default's look with ocnus's mods themselves on it, each
# running on this machine's data: no block gives one of ocnus's mods props,
# but names its note. Herdr's tabs are on it, and a block of the active tab,
# where a card's Open shows its tab. The Layout dropdown is on it, to go back
# by. Each node has an id of its own, and each mod it names is ocnus's, with
# a mod.json, or one of Herdr's that default places. The sidebar keeps its id
# and default's width, so ocnus's lists, which find it by its id and draw a
# rail when it is narrow, draw what they draw on default.
showcase_layout_shows_the_mods_working() {
  local layout=$ROOT/herdr/layouts/showcase.json default=$ROOT/herdr/layouts/default.json out m props
  [ -f "$layout" ] || { fail "there is no herdr/layouts/showcase.json"; return; }
  jq -e 'type == "object"' "$layout" >/dev/null 2>&1 ||
    { fail "herdr/layouts/showcase.json is not a layout: $(jq -c . "$layout" 2>&1 | head -c 300)"; return; }
  jq -n -e --slurpfile s "$layout" --slurpfile d "$default" '
    [$s[0], $d[0]] | map({id, type, background, terminal_padding, divider, titlebar, traffic_lights}) | .[0] == .[1]' >/dev/null ||
    fail "herdr/layouts/showcase.json's root does not look as default.json's does"
  ! jq -e 'has("cloned_from")' "$layout" >/dev/null || fail "herdr/layouts/showcase.json says it is a clone Herdr made"

  out=$(jq -r 'def nodes: ., ((.children[]?, .floating[]?) | nodes);
    [nodes | .id] as $ids
    | ([$ids[] | select(type != "string")] | length) as $none
    | ([$ids[] | strings] | group_by(.) | map(select(length > 1) | .[0])) as $twice
    | (if $none > 0 then ["\($none) with no id"] else [] end) + $twice | join(", ")' "$layout")
  [ -z "$out" ] || fail "herdr/layouts/showcase.json does not give each node an id of its own: $out"

  for m in $(jq -r '[.. | objects | .mod? | strings] | unique | .[]' "$layout"); do
    [ -f "$ROOT/herdr/mods/$m/mod.json" ] || grep -qxF "$m" <<<"$(jq -r '.. | objects | .mod? | strings' "$default")" ||
      fail "herdr/layouts/showcase.json names the mod $m, which is neither ocnus's nor one of Herdr's that default.json places"
  done

  while IFS=$'\t' read -r m props; do
    [ -f "$ROOT/herdr/mods/$m/mod.json" ] || continue
    [ "$m" = names ] && [ "$props" = '{"note":true}' ] && continue
    fail "herdr/layouts/showcase.json gives the $m mod the props $props, though only names is given one, its note"
  done <<<"$(jq -r '.. | objects | select(.content.props? != null) | [.content.mod // "", (.content.props | tojson)] | @tsv' "$layout")"

  jq -e "$SHOWN_JQ"' [shown | select(.content.mod? == "tabs")] | length == 1' "$layout" >/dev/null ||
    fail "herdr/layouts/showcase.json does not place Herdr's tabs once, in a shown block"
  jq -e "$SHOWN_JQ"' [shown | select(.content.tab? == "active")] | length == 1' "$layout" >/dev/null ||
    fail "herdr/layouts/showcase.json has no shown block of the active tab, where a card's Open shows its tab"
  jq -e "$SHOWN_JQ"' [shown | select(.content.mod? == "layout-switch")] | length == 1' "$layout" >/dev/null ||
    fail "herdr/layouts/showcase.json does not place the Layout dropdown once, in a shown block"

  jq -n -e --slurpfile s "$layout" --slurpfile d "$default" '
    [$s[0] | .. | objects | select(.id? == "sidebar")] as $side
    | ($side | length) == 1 and $side[0].type == "column"
      and $side[0].size == ([$d[0] | .. | objects | select(.id? == "sidebar")][0].size)
      and ([$side[0] | .. | objects | .content.mod? | strings] | contains(["ocnus-spaces", "cards", "steps"]))' >/dev/null ||
    fail "herdr/layouts/showcase.json has no sidebar of default.json's width, under the id sidebar, holding the Ocnus spaces, Cards and Steps panels"
}

# Where the showcase places names, which draws nothing on default, it draws a
# note saying so, and what the mod does, in place of a blank block: its block
# is shown, is given the prop note, and is more than 1px. The mod reads its
# props, holds the note's words, and renames before it chooses what to draw,
# so that it names the spaces and tabs on either layout.
showcase_says_what_names_does() {
  local layout=$ROOT/herdr/layouts/showcase.json f=$ROOT/herdr/mods/names/main.js code render ran chose
  [ -f "$layout" ] || { fail "there is no herdr/layouts/showcase.json"; return; }
  jq -e "$SHOWN_JQ"' [shown | select(.content.mod? == "names")] as $b
    | ($b | length) == 1 and $b[0].content.props == {note: true} and ($b[0].size.px // 2) > 1' "$layout" >/dev/null 2>&1 ||
    fail "herdr/layouts/showcase.json does not place names once, in a shown block more than 1px that gives it the prop note: $(jq -c '[.. | objects | select(.content.mod? == "names")]' "$layout" 2>&1)"
  [ -f "$f" ] || { fail "there is no herdr/mods/names/main.js"; return; }
  # Its code, without its comments.
  code=$(grep -v '^ *//' "$f")
  case $code in *'props()'*) ;; *) fail "herdr/mods/names/main.js does not read its props" ;; esac
  case $code in *'"Draws nothing. It gives the spaces and tabs the app takes in from herdr-core the names ocnus gave them."'*) ;;
    *) fail "herdr/mods/names/main.js does not hold the note's words" ;; esac
  render=$(awk '/^  render\(\) \{/{ on = 1 } on { print } on && /^  }/{ exit }' <<<"$code")
  [ -n "$render" ] || { fail "herdr/mods/names/main.js has no render()"; return; }
  ran=$(grep -n -m 1 'run(' <<<"$render" | cut -d: -f1)
  chose=$(grep -n -m 1 'props()' <<<"$render" | cut -d: -f1)
  [ -n "$ran" ] && [ -n "$chose" ] && [ "$ran" -lt "$chose" ] ||
    fail "render() in herdr/mods/names/main.js does not rename before it chooses what to draw: $render"
}

update_leaves_other_links_alone() {
  mkdir -p "$TMP/elsewhere/mine"
  ln -s "$TMP/elsewhere/mine" "$APP/mods/mine"
  ln -s "$TMP/elsewhere/gone" "$APP/mods/dangling"
  "$E" update --no-pull >/dev/null
  [ -L "$APP/mods/mine" ] || fail "someone else's link was removed"
  [ -L "$APP/mods/dangling" ] || fail "someone else's dangling link was removed"
}

real_file_is_never_replaced() {
  rm -rf "$APP/mods/cpu"; mkdir "$APP/mods/cpu"; echo mine > "$APP/mods/cpu/main.js"
  echo mine > "$APP/layouts/default.json"
  out=$("$E" install) || fail "install exited non-zero"
  [ "$(cat "$APP/mods/cpu/main.js")" = mine ] || fail "real mod folder was replaced"
  [ "$(cat "$APP/layouts/default.json")" = mine ] || fail "real layout file was replaced"
  case $out in *"a real file is in the way"*) ;; *) fail "no warning about the real file" ;; esac
}

update_refreshes_herdr() {
  "$E" install >/dev/null
  : > "$TMP/herdr-calls.log"
  "$E" update --no-pull >/dev/null
  grep -q 'layout.switch {"name":"main"}' "$TMP/herdr-calls.log" || fail "did not switch away"
  grep -q 'layout.switch {"name":"test"}' "$TMP/herdr-calls.log" || fail "did not switch back to the shown layout"
}

# --- update wakes ocnus's watch on the merges ---------------------------

# The block an agent records once its pull requests are open.
PR_WAITS='step: pr
status: needs-human
question: Merge https://github.com/acme/api/pull/7.
options: merged | stop here'
# Record a block for a card of demo, with no hc on PATH, so that nothing is
# woken: as on a machine where the card waited before ocnus's watch was
# there.
record_unwoken() {
  local hc=$TMP/bin/hc
  [ ! -e "$hc" ] || mv "$hc" "$hc.away"
  printf '%s\n' "$2" | "$E" task handoff demo "$1" >/dev/null || fail "could not record $1's block"
  [ ! -e "$hc.away" ] || mv "$hc.away" "$hc"
}
# The calls to hc that started a terminal.
hc_starts() { hc_calls | grep '^run ' || true; }

# A card that waited on its merge before ocnus's watch was there, with
# nothing ever woken for it: update wakes the watch, in herdr-core, with no
# labels and no --keep, running `ocnus task merges` with update's PATH.
update_wakes_the_merges_watch() {
  "$E" install >/dev/null
  "$E" space new demo >/dev/null
  record_unwoken ABC-1 "$PR_WAITS"
  stub_core
  out=$("$E" update --no-pull 2>&1) || fail "update exited non-zero: $out"
  [ "$(hc_starts | grep -c '')" = 1 ] || fail "did not start one terminal: $(hc_calls)"
  [ "$(hc_run_opts)" = "$(jq -cn --arg home "$HOME/.config/ocnus" \
    '["--bg", "--no-parent", "--rm", "--name", "ocnus-merges", "--cwd", $home]')" ] ||
    fail "did not start the watch as it should: $(hc_run_opts)"
  [ "$(hc_run_argv)" = "$(jq -cn --arg path "PATH=$PATH" --arg e "$REPO/cli/ocnus" '["/usr/bin/env", $path, $e, "task", "merges"]')" ] ||
    fail "the watch does not run task merges: $(hc_run_argv)"
  case $out in *ocnus-merges*) fail "update said something of the watch: $out" ;; esac
}

# update never starts herdr-core to wake the watch, and wakes nothing while no
# card waits on its merge: none has hand-offs, or the latest is no question
# from the pr step.
update_wakes_nothing_while_no_card_waits() {
  "$E" install >/dev/null
  "$E" space new demo >/dev/null
  stub_core
  "$E" update --no-pull >/dev/null 2>&1 || fail "update exited non-zero with no store"
  [ -z "$(hc_starts)" ] || fail "started a terminal with no store: $(hc_calls)"
  record_unwoken ABC-1 "$PR_WAITS"
  record_unwoken ABC-1 'step: pr
status: answered
answer: merged on GitHub, seen by the watch'
  record_unwoken ABC-2 'step: build
status: needs-human
question: Build on top of it?
options: yes | no'
  "$E" update --no-pull >/dev/null 2>&1 || fail "update exited non-zero"
  [ -z "$(hc_starts)" ] || fail "started a terminal with no card waiting on its merge: $(hc_calls)"
  record_unwoken ABC-3 "$PR_WAITS"
  : > "$TMP/core-stopped"
  : > "$TMP/hc-calls.log"
  "$E" update --no-pull >/dev/null 2>&1 || fail "update exited non-zero with herdr-core stopped"
  [ -z "$(hc_starts)" ] || fail "started a terminal with herdr-core stopped: $(hc_calls)"
  ! hc_calls | grep -q '^server start' || fail "started herdr-core: $(hc_calls)"
}

# --- the launchd agent that wakes ocnus's watch ---------------------------

# The launchd agent's label, and the file install and update write for it.
LAUNCHD_LABEL=com.johngaynor.ocnus.merges
launchd_plist() { printf '%s' "$HOME/Library/LaunchAgents/$LAUNCHD_LABEL.plist"; }
# The service launchctl knows it as, in the user's own domain.
launchd_service() { printf 'gui/%s/%s' "$(id -u)" "$LAUNCHD_LABEL"; }
# The line after <key>$1</key> in the plist, with its tags and the tabs
# before it taken off: the key's value, as ocnus writes the file, a tag
# a line.
launchd_value() {
  grep -A1 -xF "$(printf '\t')<key>$1</key>" "$(launchd_plist)" | tail -n 1 |
    sed -e 's/^[[:space:]]*//' -e 's/^<[a-z]*>//' -e 's/<\/[a-z]*>$//'
}
# The value of the variable $1 that the plist gives the agent, or nothing.
launchd_env() {
  sed -n '/<key>EnvironmentVariables<\/key>/,/<\/dict>/p' "$(launchd_plist)" |
    grep -A1 -xF "$(printf '\t\t')<key>$1</key>" | tail -n +2 |
    sed -e 's/^[[:space:]]*<string>//' -e 's/<\/string>$//' -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&amp;/\&/g'
}
# The program launchd runs and its arguments, a line each, as the plist
# holds them.
launchd_argv() {
  sed -n '/<key>ProgramArguments<\/key>/,/<\/array>/p' "$(launchd_plist)" |
    sed -n 's/^[[:space:]]*<string>\(.*\)<\/string>$/\1/p' |
    sed -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&amp;/\&/g'
}
# Run the agent's command as launchd runs it: with only HOME and the
# variables the plist gives it.
launchd_run() {
  local argv=() line env=(HOME="$HOME" PATH="$(launchd_env PATH)") home
  [ -f "$(launchd_plist)" ] || { echo "there is no plist to run"; return 1; }
  while IFS= read -r line; do argv+=("$line"); done < <(launchd_argv)
  home=$(launchd_env OCNUS_HOME)
  [ -z "$home" ] || env+=(OCNUS_HOME="$home")
  env -i "${env[@]}" "${argv[@]}" </dev/null 2>&1
}
# Fail unless the plist is one launchd reads, where macOS's plutil is there
# to say so. $1 says what the case is.
launchd_lint() {
  [ -x /usr/bin/plutil ] || return 0
  /usr/bin/plutil -lint "$(launchd_plist)" >/dev/null 2>&1 ||
    fail "$1: the plist is not one launchd reads: $(/usr/bin/plutil -lint "$(launchd_plist)" 2>&1)"
}

# install writes the launchd agent that wakes ocnus's watch on the
# merges: launchd runs it once it is loaded and every minute after, with the
# PATH install ran with, which has hc and gh, and with no OCNUS_HOME when
# none is set. It runs `ocnus task merges --wake` through sh, naming its
# own plist and service, so that it can remove itself. install loads it into
# the user's own domain. A second install leaves it as it is, loaded.
install_writes_the_launchd_agent() {
  local plist
  plist=$(launchd_plist)
  out=$("$E" install) || fail "install exited non-zero: $out"
  [ -f "$plist" ] || { fail "wrote no launchd agent: $out"; return; }
  launchd_lint "install"
  [ "$(launchd_value Label)" = "$LAUNCHD_LABEL" ] || fail "the agent's label is '$(launchd_value Label)'"
  [ "$(grep -A1 -F '<key>RunAtLoad</key>' "$plist" | tail -n 1 | tr -d '[:space:]')" = '<true/>' ] ||
    fail "launchd does not run it once loaded: $(cat "$plist")"
  [ "$(launchd_value StartInterval)" = 60 ] || fail "launchd does not run it every minute: $(cat "$plist")"
  [ "$(launchd_env PATH)" = "$PATH" ] || fail "the agent's PATH is '$(launchd_env PATH)', not install's: $PATH"
  [ -z "$(launchd_env OCNUS_HOME)" ] || fail "gave the agent an OCNUS_HOME that was not set: $(launchd_env OCNUS_HOME)"
  local want
  want="/bin/sh
-c
$(launchd_argv | sed -n 3p)
$REPO/cli/ocnus
$plist
$(launchd_service)"
  [ "$(launchd_argv)" = "$want" ] || fail "the agent does not run sh with ocnus, its plist and its service: $(launchd_argv)"
  case $(launchd_argv | sed -n 3p) in
    *'exec "$0" task merges --wake'*) ;;
    *) fail "the agent does not run task merges --wake: $(launchd_argv | sed -n 3p)" ;;
  esac
  [ "$(launchctl_calls)" = "print $(launchd_service)
bootstrap gui/$(id -u) $plist" ] || fail "did not load the agent into the user's domain: $(launchctl_calls)"
  case $out in *"  loaded   $plist"*) ;; *) fail "install did not say it loaded the agent: $out" ;; esac

  : > "$TMP/launchctl-calls.log"
  local before
  before=$(cksum < "$plist")
  out=$("$E" install) || fail "a second install exited non-zero: $out"
  [ "$(cksum < "$plist")" = "$before" ] || fail "a second install changed the plist"
  [ "$(launchctl_calls)" = "print $(launchd_service)" ] || fail "a second install loaded the agent again: $(launchctl_calls)"
  case $out in *"  already loaded $plist"*) ;; *) fail "a second install did not say the agent is loaded: $out" ;; esac
}

# update loads the agent again only when what it would write has changed:
# here the PATH, and an OCNUS_HOME that is set. It boots the old one out
# first, since launchd keeps what it loaded. An agent booted out by hand,
# its plist unchanged, is loaded again with nothing booted out.
update_reloads_a_changed_launchd_agent() {
  local plist more=$TMP/more home=$TMP/elsewhere/ocnus
  plist=$(launchd_plist)
  "$E" install >/dev/null || fail "install exited non-zero"
  : > "$TMP/launchctl-calls.log"
  out=$("$E" update --no-pull) || fail "update exited non-zero: $out"
  [ "$(launchctl_calls)" = "print $(launchd_service)" ] || fail "update loaded an unchanged agent again: $(launchctl_calls)"
  case $out in *"  already loaded $plist"*) ;; *) fail "update did not say the agent is loaded: $out" ;; esac

  mkdir -p "$more" "$home"
  : > "$TMP/launchctl-calls.log"
  out=$(PATH=$more:$PATH OCNUS_HOME=$home "$E" update --no-pull) || fail "update with a new PATH exited non-zero: $out"
  [ "$(launchctl_calls)" = "print $(launchd_service)
bootout $(launchd_service)
bootstrap gui/$(id -u) $plist" ] || fail "did not boot out the old agent, then load the new one: $(launchctl_calls)"
  [ "$(launchd_env PATH)" = "$more:$PATH" ] || fail "the agent's PATH is not update's: $(launchd_env PATH)"
  [ "$(launchd_env OCNUS_HOME)" = "$home" ] || fail "the agent's OCNUS_HOME is not update's: $(launchd_env OCNUS_HOME)"
  launchd_lint "update"
  case $out in *"  reloaded $plist (it had changed)"*) ;; *) fail "update did not say it reloaded the agent: $out" ;; esac

  rm -f "$TMP/launchctl-print"
  : > "$TMP/launchctl-calls.log"
  out=$(PATH=$more:$PATH OCNUS_HOME=$home "$E" update --no-pull) || fail "update with the agent booted out exited non-zero: $out"
  [ "$(launchctl_calls)" = "print $(launchd_service)
bootstrap gui/$(id -u) $plist" ] || fail "did not load the booted out agent, and only that: $(launchctl_calls)"
  case $out in *"  loaded   $plist"*) ;; *) fail "update did not say it loaded the agent: $out" ;; esac

  # launchctl refuses to load it: update says so, and does not stop.
  rm -f "$TMP/launchctl-print"
  : > "$TMP/launchctl-fails"
  out=$(PATH=$more:$PATH OCNUS_HOME=$home "$E" update --no-pull) || fail "update exited non-zero when launchctl refused: $out"
  case $out in *"  problem  launchctl could not load $plist (Bootstrap failed: 5: Input/output error), so ocnus's watch on the merges does not come back after a restart on its own. Run: ocnus update"*) ;;
    *) fail "update did not say launchctl refused: $out" ;; esac
}

# The agent's command, run as launchd runs it, wakes the watch while
# ocnus is there: with a card waiting on its merge and herdr-core
# running, it starts ocnus-merges, with the plist's PATH. Once the
# ocnus it names is gone, as after `npm uninstall`, it removes its plist
# and boots itself out of launchd, and wakes nothing.
launchd_agent_removes_itself_once_ocnus_is_gone() {
  local plist
  plist=$(launchd_plist)
  "$E" install >/dev/null || fail "install exited non-zero"
  "$E" space new demo >/dev/null
  record_unwoken ABC-1 "$PR_WAITS"
  stub_core
  : > "$TMP/launchctl-calls.log"
  out=$(launchd_run) || fail "the agent's command exited non-zero: $out"
  [ "$(hc_starts | grep -c '')" = 1 ] || fail "the agent did not start the watch: $(hc_calls) $out"
  [ "$(hc_run_argv)" = "$(jq -cn --arg path "PATH=$PATH" --arg e "$REPO/cli/ocnus" '["/usr/bin/env", $path, $e, "task", "merges"]')" ] ||
    fail "the watch the agent started does not run task merges with its PATH: $(hc_run_argv)"
  [ -f "$plist" ] || fail "the agent removed its plist with ocnus there"
  [ -z "$(launchctl_calls)" ] || fail "the agent called launchctl with ocnus there: $(launchctl_calls)"

  rm "$REPO/cli/ocnus"
  : > "$TMP/hc-calls.log"
  out=$(launchd_run) || fail "the agent's command exited non-zero with ocnus gone: $out"
  [ ! -e "$plist" ] || fail "the agent left its plist with ocnus gone"
  [ "$(launchctl_calls)" = "bootout $(launchd_service)" ] || fail "the agent did not boot itself out: $(launchctl_calls)"
  [ -z "$(hc_starts)" ] || fail "the agent woke something with ocnus gone: $(hc_calls)"
}

# A machine with no launchctl, as one that is not a Mac, has no launchd:
# install and update write no agent, and say that ocnus's watch does not
# come back after a restart on its own.
install_without_launchctl_says_so() {
  hide_cmd launchctl
  local said="  skipped  launchctl is not on this machine, so ocnus's watch on the merges does not come back after a restart on its own"
  out=$("$E" install) || fail "install exited non-zero: $out"
  [ ! -e "$(launchd_plist)" ] || fail "install wrote the agent with no launchctl"
  case $out in *"$said"*) ;; *) fail "install did not say why it wrote no agent: $out" ;; esac
  out=$("$E" update --no-pull) || fail "update exited non-zero: $out"
  [ ! -e "$(launchd_plist)" ] || fail "update wrote the agent with no launchctl"
  case $out in *"$said"*) ;; *) fail "update did not say why it wrote no agent: $out" ;; esac
  [ -z "$(launchctl_calls)" ] || fail "called a launchctl that is not there: $(launchctl_calls)"
}

fails_without_herdr() {
  rm "$TMP/bin/herdr-app"
  out=$("$E" install 2>&1) && fail "install exited zero without Herdr"
  case $out in *"releases.herdr.dev/app/install.sh"*) ;; *) fail "no install hint" ;; esac
  [ ! -e "$APP/mods/cpu" ] || fail "linked something without Herdr"
}

# Herdr makes its folder on its first start. Before that, install and update
# set up everything else, say once that the mods and layouts wait, and make
# nothing in Herdr's folder, which the app would then find made already.
HERDR_WAITS='  waiting  mods and layouts: Herdr has not been opened yet. Open it once, then run: ocnus update'

# Fail unless what install or update printed, $2, is what it says and does
# before Herdr's first run. $1 names the command.
set_up_before_herdr() {
  local s
  [ ! -e "$APP" ] || fail "$1 made Herdr's folder: $(ls -AR "$APP")"
  for s in sdlc-define sdlc-build sdlc-pr; do
    is_link_to "$SK/$s" "$REPO/skills/$s" || fail "$1 did not link $s"
  done
  is_link_to "$AG/ocnus-build.md" "$REPO/agents/ocnus-build.md" || fail "$1 did not link the build profile"
  is_link_to "$AG/ocnus-write-up.md" "$REPO/agents/ocnus-write-up.md" || fail "$1 did not link the write-up profile"
  settings_are_the_defaults
  [ "$(printf '%s\n' "$2" | grep -cxF "$HERDR_WAITS")" = 1 ] || fail "$1 did not say once that the mods and layouts wait: $2"
  case $2 in *"mods/"* | *"layouts/"*) fail "$1 named a mod or a layout: $2" ;; esac
  # The app picks up nothing when it starts until update has linked it.
  case $2 in *"picks everything up"* | *"refreshed Herdr"*) fail "$1 said Herdr picks the mods up: $2" ;; esac
  ! grep -q layout.switch "$TMP/herdr-calls.log" 2>/dev/null || fail "$1 switched Herdr's layout: $(cat "$TMP/herdr-calls.log")"
}

install_before_herdr_first_run() {
  rm -rf "$APP"
  out=$("$E" install 2>&1) || fail "install exited non-zero before Herdr's first run: $out"
  set_up_before_herdr install "$out"
}

update_before_herdr_first_run() {
  rm -rf "$APP"
  out=$("$E" update --no-pull 2>&1) || fail "update exited non-zero before Herdr's first run: $out"
  set_up_before_herdr update "$out"
}

# Once Herdr has been opened, its folder is there whether or not the app is
# open now, and update links into it as it always has. With the app closed
# there is nothing to refresh: it reads the links when it starts.
update_links_mods_with_the_app_closed() {
  : > "$TMP/herdr-closed"
  out=$("$E" update --no-pull 2>&1) || fail "update exited non-zero with the app closed: $out"
  is_link_to "$APP/mods/cpu" "$REPO/herdr/mods/cpu" || fail "cpu mod not linked"
  is_link_to "$APP/mods/layout-switch" "$REPO/herdr/mods/layout-switch" || fail "layout-switch not linked"
  is_link_to "$APP/layouts/default.json" "$REPO/herdr/layouts/default.json" || fail "default layout not linked"
  case $out in *"  the Herdr app is not open; it picks everything up when it starts"*) ;;
    *) fail "update did not say the Herdr app is not open: $out" ;; esac
  case $out in *waiting*) fail "update said the mods and layouts wait: $out" ;; esac
  ! grep -q layout.switch "$TMP/herdr-calls.log" 2>/dev/null || fail "update switched layouts with the app closed"
}

install_links_mods_with_the_app_closed() {
  : > "$TMP/herdr-closed"
  out=$("$E" install 2>&1) || fail "install exited non-zero with the app closed: $out"
  is_link_to "$APP/mods/cpu" "$REPO/herdr/mods/cpu" || fail "cpu mod not linked"
  is_link_to "$APP/mods/layout-switch" "$REPO/herdr/mods/layout-switch" || fail "layout-switch not linked"
  is_link_to "$APP/layouts/default.json" "$REPO/herdr/layouts/default.json" || fail "default layout not linked"
  case $out in *"  the Herdr app is not open; it picks everything up when it starts"*) ;;
    *) fail "install did not say the Herdr app is not open: $out" ;; esac
  case $out in *waiting*) fail "install said the mods and layouts wait: $out" ;; esac
  ! grep -q layout.switch "$TMP/herdr-calls.log" 2>/dev/null || fail "install switched layouts with the app closed"
}

# --- status: Herdr and herdr-core -------------------------------------------

# herdr-core runs each agent's terminal, so status asks it whether it is
# running. Not running is in order, since ocnus starts it when a task
# needs it.
status_says_herdr_core_is_running() {
  stub_core
  "$E" install >/dev/null
  out=$("$E" status) || fail "status exited non-zero with herdr-core running: $out"
  printf '%s\n' "$out" | grep -qx '  herdr-core running' || fail "status did not say herdr-core is running: $out"
  case $out in *"Everything is in order."*) ;; *) fail "status did not say everything is in order: $out" ;; esac
  grep -qx 'server status --json' "$TMP/hc-calls.log" || fail "status did not ask herdr-core: $(hc_calls)"
}

status_says_herdr_core_is_not_running() {
  stub_core
  "$E" install >/dev/null
  : > "$TMP/core-stopped"
  out=$("$E" status) || fail "status exited non-zero with herdr-core not running: $out"
  printf '%s\n' "$out" | grep -qx '  herdr-core not running; ocnus starts it when a task needs it' ||
    fail "status did not say herdr-core is not running: $out"
  case $out in *"Everything is in order."*) ;; *) fail "status did not say everything is in order: $out" ;; esac
  [ -e "$TMP/core-stopped" ] && ! grep -q 'server start' "$TMP/hc-calls.log" || fail "status started herdr-core: $(hc_calls)"
}

# Run from inside a Claude Code session, status hands hc none of the
# session's variables: any hc command can start herdr-core, which would keep
# them for every terminal it runs, as task new's would
# (task_new_leaves_claude_variables_out_of_herdr). status asks the app
# nothing.
status_leaves_claude_variables_out_of_herdr() {
  in_claude_session
  stub_core
  "$E" install >/dev/null
  : > "$TMP/core-stopped"; env_logs_afresh
  out=$("$E" status) || fail "status exited non-zero from inside a Claude Code session: $out"
  [ "$(env_calls hc)" = 'server status' ] || fail "status did not ask herdr-core once: $(env_calls hc)"
  saw_no_session hc status
}

# With no hc there is no herdr-core either: Herdr is not installed.
status_says_herdr_is_not_installed() {
  "$E" install >/dev/null
  out=$("$E" status) && fail "status exited zero with Herdr not installed: $out"
  case $out in *"  problem    Herdr is not installed. Install it: curl -fsSL https://releases.herdr.dev/app/install.sh | sh"*) ;;
    *) fail "status did not list Herdr not installed as a problem, with the install line: $out" ;; esac
  case $out in *"Everything is in order."*) fail "status said everything is in order: $out" ;; esac
}

# status never asks the app anything, so the app being closed changes nothing.
status_in_order_with_the_app_closed() {
  stub_core
  "$E" install >/dev/null
  : > "$TMP/herdr-closed"
  out=$("$E" status) || fail "status exited non-zero with the app closed: $out"
  case $out in *"linked     mods/cpu"*"linked     layouts/default.json"*) ;; *) fail "status did not list the mods and layouts linked: $out" ;; esac
  case $out in *"Everything is in order."*) ;; *) fail "status did not say everything is in order: $out" ;; esac
}

# Before Herdr's first run the mods and layouts wait, which is in order.
status_in_order_before_herdr_first_run() {
  stub_core
  rm -rf "$APP"
  "$E" install >/dev/null
  out=$("$E" status) || fail "status exited non-zero before Herdr's first run: $out"
  case $out in *"  waiting    mods/cpu"*"  waiting    layouts/default.json"*) ;;
    *) fail "status did not list the mods and layouts as waiting: $out" ;; esac
  case $out in *"Herdr has not been opened yet, so the mods and layouts wait. Open it once, then run: ocnus update"*) ;;
    *) fail "status did not say why they wait: $out" ;; esac
  case $out in *"missing    mods/"* | *"not linked or not up to date"*) fail "status counted a waiting mod as a problem: $out" ;; esac
  printf '%s\n' "$out" | grep -qx '  herdr-core running' || fail "status did not say herdr-core is running: $out"
  case $out in *"Everything is in order."*) ;; *) fail "status did not say everything is in order: $out" ;; esac
  [ ! -e "$APP" ] || fail "status made Herdr's folder"
}

# --- status: ocnus's watch on the merges --------------------------------

# A machine set up, with herdr-core running and the space demo, and the cards
# given waiting on their merge, recorded with nothing woken. What status asks
# of hc and launchctl is logged afresh from here.
watch_machine() {
  local card
  stub_core
  "$E" install >/dev/null || fail "install exited non-zero"
  "$E" space new demo >/dev/null
  # A space whose doc is still the template is a problem of its own.
  echo "# demo" > "$P/demo/SPACE.md"
  for card in "$@"; do record_unwoken "$card" "$PR_WAITS"; done
  : > "$TMP/hc-calls.log"
  : > "$TMP/launchctl-calls.log"
}
# status's line for the watch, the first after its heading, and for the
# launchd agent, the last before the next heading.
watch_line() { printf '%s\n' "$1" | sed -n '/^Watch on the merges: /{n;p;}'; }
launchd_line() { printf '%s\n' "$1" | sed -n '/^Watch on the merges: /,/^[^ ]/{/^  /p;}' | tail -n 1; }
# Fail unless status started nothing: no terminal in herdr-core, nor
# herdr-core itself, nor the launchd agent. $1 says what the case is.
status_started_nothing() {
  ! hc_calls | grep -Eq '^(run|server start)( |$)' || fail "$1: status started something in herdr-core: $(hc_calls)"
  ! launchctl_calls | grep -q '^bootstrap' || fail "$1: status loaded the launchd agent: $(launchctl_calls)"
}

# status shows ocnus's watch on the merges, under a heading of its own,
# and never starts it: running, with when its last pass began and how many
# cards wait on their merge, or not running with no card waiting. Either one
# is in order.
status_shows_the_merges_watch() {
  watch_machine
  out=$("$E" status 2>&1) || fail "status exited non-zero with no card waiting: $out"
  case $out in *"Watch on the merges: ocnus-merges, in herdr-core"*) ;; *) fail "status has no heading for the watch: $out" ;; esac
  [ "$(watch_line "$out")" = '  watch      not running; no card waits on its merge, so nothing needs it' ] ||
    fail "did not say the watch is not running and that nothing needs it: $out"
  case $out in *"Everything is in order."*) ;; *) fail "status did not say everything is in order with no card waiting: $out" ;; esac
  status_started_nothing 'no card waiting'

  record_unwoken ABC-1 "$PR_WAITS"
  record_unwoken ABC-2 "$PR_WAITS"
  merges_alive 30
  : > "$TMP/hc-calls.log"
  out=$("$E" status 2>&1) || fail "status exited non-zero with the watch running: $out"
  watch_line "$out" | grep -Eqx '  watch      running: its last pass began 3[0-2]s ago, and 2 cards wait on their merge' ||
    fail "did not say the watch is running, when its last pass began and that 2 cards wait: $out"
  case $out in *"Everything is in order."*) ;; *) fail "status did not say everything is in order with the watch running: $out" ;; esac
  status_started_nothing 'the watch running'

  record_unwoken ABC-2 'step: pr
status: answered
answer: stop here'
  out=$("$E" status 2>&1) || fail "status exited non-zero with one card waiting: $out"
  watch_line "$out" | grep -Eqx '  watch      running: its last pass began 3[0-2]s ago, and 1 card waits on its merge' ||
    fail "did not say that 1 card waits: $out"
}

# While cards wait on their merge, the watch not running is a problem, and
# status exits non-zero naming ocnus update, which wakes it: with no pass
# begun, or the last one begun more than 3 minutes ago. One begun 2 minutes
# ago is in order. With herdr-core stopped, the line says to start it first,
# since an update never starts it. A last pass that found gh signed out is a
# problem naming gh auth login; one that could not reach GitHub is a note,
# since the watch asks again each minute.
status_says_when_the_merges_watch_is_a_problem() {
  watch_machine ABC-1 ABC-2
  out=$("$E" status 2>&1) && fail "status exited zero with no watch and 2 cards waiting: $out"
  [ "$(watch_line "$out")" = '  problem    the watch is not running, and 2 cards wait on their merge. Run: ocnus update' ] ||
    fail "did not say the watch is not running, naming ocnus update: $out"
  case $out in *"Everything is in order."*) fail "status said everything is in order with no watch: $out" ;; esac
  status_started_nothing 'no pass begun'

  merges_alive 240
  out=$("$E" status 2>&1) && fail "status exited zero with the last pass begun 4 minutes ago: $out"
  watch_line "$out" | grep -Eqx '  problem    the watch has not begun a pass for 4m 0[0-2]s, and 2 cards wait on their merge. Run: ocnus update' ||
    fail "did not say the watch has not begun a pass for 4 minutes, naming ocnus update: $out"

  merges_alive 120
  out=$("$E" status 2>&1) || fail "status exited non-zero with the last pass begun 2 minutes ago: $out"
  watch_line "$out" | grep -Eqx '  watch      running: its last pass began 2m 0[0-2]s ago, and 2 cards wait on their merge' ||
    fail "did not say the watch is running with its last pass 2 minutes ago: $out"

  : > "$TMP/core-stopped"
  : > "$TMP/hc-calls.log"
  out=$("$E" status 2>&1) && fail "status exited zero with herdr-core stopped and 2 cards waiting: $out"
  [ "$(watch_line "$out")" = '  problem    the watch is not running, and 2 cards wait on their merge. It runs in herdr-core, which is not running, and an update never starts it. Start it with: hc server start, then run: ocnus update' ] ||
    fail "did not say to start herdr-core, then run ocnus update: $out"
  status_started_nothing 'herdr-core stopped'
  rm "$TMP/core-stopped"

  merges_alive 30
  merges_gh 30 sign-in 'To get started with GitHub CLI, please run:  gh auth login'
  out=$("$E" status 2>&1) && fail "status exited zero with gh signed out: $out"
  printf '%s\n' "$out" | grep -qxF '  problem    gh needs signing in to GitHub, so the watch cannot see the pull requests of the cards that wait on their merge (To get started with GitHub CLI, please run:  gh auth login). Sign in with: gh auth login' ||
    fail "did not say gh needs signing in, naming gh auth login: $out"
  watch_line "$out" | grep -q '^  watch      running: ' || fail "did not say the watch is running with gh signed out: $out"

  merges_gh 30 failed 'error connecting to api.github.com'
  out=$("$E" status 2>&1) || fail "status exited non-zero with GitHub out of reach: $out"
  printf '%s\n' "$out" | grep -qxF "  note       the watch's last pass could not ask GitHub (error connecting to api.github.com), and it asks again each minute" ||
    fail "did not note that the last pass could not ask GitHub: $out"

  # What a pass more than 3 minutes ago found is not counted.
  merges_gh 240 sign-in 'To get started with GitHub CLI, please run:  gh auth login'
  out=$("$E" status 2>&1) || fail "status counted gh signed out from a pass 4 minutes ago: $out"
  case $out in *"gh needs signing in"*) fail "status said gh needs signing in from a pass 4 minutes ago: $out" ;; esac

  # Nor is anything once no card waits.
  merges_gh 30 sign-in 'To get started with GitHub CLI, please run:  gh auth login'
  record_unwoken ABC-1 'step: pr
status: answered
answer: stop here'
  record_unwoken ABC-2 'step: pr
status: answered
answer: stop here'
  out=$("$E" status 2>&1) || fail "status exited non-zero with no card waiting: $out"
  case $out in *"gh needs signing in"*) fail "status said gh needs signing in with no card waiting: $out" ;; esac
}

# status shows the launchd agent that brings the watch back after a restart:
# written, when its plist is what update would write, with the PATH the
# plist has, whatever PATH status runs with. Missing, or changed in any other
# way, it is a problem naming ocnus update. With no launchctl, the
# machine has no launchd, which a note says. status never loads it.
status_says_a_missing_launchd_agent_is_a_problem() {
  local plist
  plist=$(launchd_plist)
  watch_machine
  out=$("$E" status 2>&1) || fail "status exited non-zero with the launchd agent written: $out"
  [ "$(launchd_line "$out")" = "  launchd    written: $plist" ] || fail "did not say the launchd agent is written: $out"
  out=$(PATH=$TMP/elsewhere:$PATH "$E" status 2>&1) || fail "status exited non-zero with another PATH: $out"
  [ "$(launchd_line "$out")" = "  launchd    written: $plist" ] || fail "did not say the launchd agent is written, with another PATH: $out"

  sed 's/<integer>60</<integer>300</' "$plist" > "$TMP/plist" && mv "$TMP/plist" "$plist"
  out=$("$E" status 2>&1) && fail "status exited zero with the launchd agent changed: $out"
  [ "$(launchd_line "$out")" = "  problem    the launchd agent that brings the watch back after a restart is out of date: $plist. Run: ocnus update" ] ||
    fail "did not say the launchd agent is out of date, naming ocnus update: $out"

  rm "$plist"
  out=$("$E" status 2>&1) && fail "status exited zero with the launchd agent missing: $out"
  [ "$(launchd_line "$out")" = "  problem    the launchd agent that brings the watch back after a restart is missing: $plist. Run: ocnus update" ] ||
    fail "did not say the launchd agent is missing, naming ocnus update: $out"
  status_started_nothing 'the launchd agent missing'
  [ ! -e "$plist" ] || fail "status wrote the launchd agent"

  "$E" update --no-pull >/dev/null 2>&1 || fail "update exited non-zero"
  out=$("$E" status 2>&1) || fail "status exited non-zero once update wrote the launchd agent again: $out"
  [ "$(launchd_line "$out")" = "  launchd    written: $plist" ] || fail "did not say the launchd agent is written after update: $out"

  hide_cmd launchctl
  out=$("$E" status 2>&1) || fail "status exited non-zero with no launchctl: $out"
  [ "$(launchd_line "$out")" = "  note       launchctl is not on this machine, so the watch does not come back after a restart on its own" ] ||
    fail "did not note that there is no launchctl: $out"
}

# An npm install has no .git: it must not link itself onto PATH (npm did that).
npm_install_skips_path_link() {
  rmdir "$REPO/.git"
  "$E" install >/dev/null || fail "install exited non-zero"
  is_link_to "$APP/mods/cpu" "$REPO/herdr/mods/cpu" || fail "cpu mod not linked"
  [ ! -e "$HOME/.local/bin/ocnus" ] || fail "linked itself onto PATH in an npm install"
}

# An npm install updates through npm, then hands over to the new copy.
npm_install_updates_through_npm() {
  rmdir "$REPO/.git"
  stub npm; stub ocnus
  "$E" update >/dev/null || fail "update exited non-zero"
  grep -q 'install -g @johngaynor/ocnus' "$TMP/npm-calls.log" 2>/dev/null || fail "did not reinstall through npm"
  grep -q 'update --no-pull' "$TMP/ocnus-calls.log" 2>/dev/null || fail "did not hand over to the new copy"
}

npm_update_failure_changes_nothing() {
  rmdir "$REPO/.git"
  stub npm 1
  out=$("$E" update 2>&1) && fail "update exited zero when npm failed"
  [ ! -e "$APP/mods/cpu" ] || fail "linked after a failed npm install"
}

honors_herdr_app_home() {
  export HERDR_APP_HOME=$TMP/custom
  mkdir -p "$HERDR_APP_HOME"
  "$E" install >/dev/null || fail "install exited non-zero"
  is_link_to "$HERDR_APP_HOME/mods/cpu" "$REPO/herdr/mods/cpu" || fail "did not link into HERDR_APP_HOME"
  [ ! -e "$APP/mods/cpu" ] || fail "linked into the default folder too"
}

# --- skills -----------------------------------------------------------------

install_links_skills() {
  "$E" install >/dev/null || fail "install exited non-zero"
  for s in sdlc-define sdlc-plan sdlc-breakdown sdlc-build sdlc-review sdlc-pr brief; do
    is_link_to "$SK/$s" "$REPO/skills/$s" || fail "$s not linked"
    [ -f "$SK/$s/SKILL.md" ] || fail "$s has no SKILL.md through the link"
  done
}

status_lists_skills() {
  stub_core
  out=$("$E" status) && fail "status exited zero with no skills linked"
  case $out in *"missing    skills/sdlc-define"*) ;; *) fail "status did not report the missing skill: $out" ;; esac
  "$E" install >/dev/null
  out=$("$E" status) || fail "status exited non-zero after install"
  case $out in *"linked     skills/sdlc-define"*) ;; *) fail "status did not list the linked skill: $out" ;; esac
}

update_removes_a_stale_skill_link() {
  "$E" install >/dev/null
  rm -rf "$REPO/skills/sdlc-plan"
  "$E" update --no-pull >/dev/null || fail "update exited non-zero"
  [ ! -L "$SK/sdlc-plan" ] || fail "stale skill link left behind"
  [ -L "$SK/sdlc-define" ] || fail "a live skill link was removed"
}

# A skill folder left in the repo with no SKILL.md is not a skill any more:
# update drops its link and leaves the folder.
update_drops_a_skill_left_without_skill_file() {
  "$E" install >/dev/null
  rm "$REPO/skills/sdlc-plan/SKILL.md"
  echo x > "$REPO/skills/sdlc-plan/notes.md"
  out=$("$E" update --no-pull) || fail "update exited non-zero: $out"
  [ ! -L "$SK/sdlc-plan" ] && [ ! -e "$SK/sdlc-plan" ] || fail "the skill's link is still there"
  case $out in *"removed  skills/sdlc-plan (skills/sdlc-plan has no SKILL.md; the folder is left in the repo)"*) ;;
    *) fail "update did not say it removed the skill's link: $out" ;; esac
  [ -f "$REPO/skills/sdlc-plan/notes.md" ] || fail "the folder left in the repo was changed"
  is_link_to "$SK/sdlc-define" "$REPO/skills/sdlc-define" || fail "a live skill's link was removed"
}

a_folder_without_a_skill_file_is_not_linked() {
  mkdir "$REPO/skills/notes" && echo x > "$REPO/skills/notes/README.md"
  "$E" install >/dev/null || fail "install exited non-zero"
  [ ! -e "$SK/notes" ] || fail "linked a folder that has no SKILL.md"
}

a_mod_folder_without_mod_json_is_not_linked() {
  mkdir "$REPO/herdr/mods/half-made" && echo x > "$REPO/herdr/mods/half-made/main.js"
  "$E" install >/dev/null || fail "install exited non-zero"
  [ ! -L "$APP/mods/half-made" ] && [ ! -e "$APP/mods/half-made" ] || fail "install linked a mod folder that has no mod.json"
  "$E" update --no-pull >/dev/null || fail "update exited non-zero"
  [ ! -L "$APP/mods/half-made" ] && [ ! -e "$APP/mods/half-made" ] || fail "update linked a mod folder that has no mod.json"
}

honors_claude_config_dir() {
  export CLAUDE_CONFIG_DIR=$TMP/claude
  "$E" install >/dev/null || fail "install exited non-zero"
  is_link_to "$CLAUDE_CONFIG_DIR/skills/sdlc-define" "$REPO/skills/sdlc-define" || fail "did not link into CLAUDE_CONFIG_DIR"
  [ ! -e "$SK/sdlc-define" ] || fail "linked into the default folder too"
  is_link_to "$CLAUDE_CONFIG_DIR/agents/ocnus-build.md" "$REPO/agents/ocnus-build.md" ||
    fail "did not link the profiles into CLAUDE_CONFIG_DIR"
  [ ! -e "$HOME/.claude/agents/ocnus-build.md" ] || fail "linked a profile into the default folder too"
}

# --- agent profiles ---------------------------------------------------------

install_links_the_profiles() {
  "$E" install >/dev/null || fail "install exited non-zero"
  for a in ocnus-write-up.md ocnus-build.md; do
    is_link_to "$AG/$a" "$REPO/agents/$a" || fail "$a not linked into $AG"
    [ -f "$AG/$a" ] || fail "$a cannot be read through the link"
  done
  # The MCP config is handed to the agent by its path in the repo, not linked.
  [ ! -e "$AG/linear-mcp.json" ] && [ ! -L "$AG/linear-mcp.json" ] || fail "linked linear-mcp.json"
}

status_lists_the_profiles() {
  stub_core
  out=$("$E" status) && fail "status exited zero with no profiles linked"
  case $out in *"missing    agents/ocnus-write-up.md"*) ;; *) fail "status did not report the missing profile: $out" ;; esac
  case $out in *"Agents: $HOME/.claude/agents"*) ;; *) fail "status did not say where profiles are linked: $out" ;; esac
  "$E" install >/dev/null
  out=$("$E" status) || fail "status exited non-zero after install"
  case $out in *"linked     agents/ocnus-build.md"*) ;; *) fail "status did not list the linked profile: $out" ;; esac
  case $out in *linear-mcp*) fail "status lists linear-mcp.json: $out" ;; esac
}

update_removes_a_stale_profile_link() {
  "$E" install >/dev/null
  rm "$REPO/agents/ocnus-build.md"
  out=$("$E" update --no-pull) || fail "update exited non-zero"
  [ ! -L "$AG/ocnus-build.md" ] || fail "stale profile link left behind"
  [ -L "$AG/ocnus-write-up.md" ] || fail "a live profile link was removed"
  case $out in *"removed  agents/ocnus-build.md"*) ;; *) fail "did not say the stale link was removed: $out" ;; esac
}

someone_elses_agents_are_left_alone() {
  mkdir -p "$AG" "$TMP/elsewhere"
  echo mine > "$AG/mine.md"
  echo theirs > "$TMP/elsewhere/theirs.md"
  ln -s "$TMP/elsewhere/theirs.md" "$AG/theirs.md"
  ln -s "$TMP/elsewhere/gone.md" "$AG/dangling.md"
  echo mine > "$AG/ocnus-build.md"
  out=$("$E" install) || fail "install exited non-zero"
  "$E" update --no-pull >/dev/null
  [ "$(cat "$AG/mine.md")" = mine ] || fail "someone's own agent was changed"
  [ -L "$AG/theirs.md" ] || fail "someone else's agent link was removed"
  [ -L "$AG/dangling.md" ] || fail "someone else's dangling agent link was removed"
  [ "$(cat "$AG/ocnus-build.md")" = mine ] || fail "a real agent file was replaced"
  case $out in *"agents/ocnus-build.md (a real file is in the way"*) ;; *) fail "no warning about the real agent file: $out" ;; esac
}

# --- the settings file ------------------------------------------------------

# Fail unless the settings file gives every profile Opus at xhigh, and names
# no other profile.
settings_are_the_defaults() {
  local f=$HOME/.config/ocnus/settings.json p
  [ -f "$f" ] || { fail "there is no $f"; return; }
  [ "$(jq -r '.profiles | keys | join(" ")' "$f" 2>&1)" = "build reviewer verifier write-up" ] ||
    fail "the file does not name the four profiles: $(cat "$f")"
  for p in write-up build reviewer verifier; do
    [ "$(jq -r --arg p "$p" '.profiles[$p] | "\(.model) \(.effort)"' "$f" 2>&1)" = "opus xhigh" ] ||
      fail "$p is not on opus at xhigh: $(cat "$f")"
  done
}

install_makes_the_settings_file() {
  [ ! -e "$HOME/.config/ocnus/settings.json" ] || fail "the case started with a settings file"
  out=$("$E" install) || fail "install exited non-zero: $out"
  settings_are_the_defaults
  case $out in *"made     $HOME/.config/ocnus/settings.json"*) ;; *) fail "did not say it made the file: $out" ;; esac
}

update_makes_a_missing_settings_file() {
  "$E" install >/dev/null
  rm "$HOME/.config/ocnus/settings.json"
  "$E" update --no-pull >/dev/null || fail "update exited non-zero"
  settings_are_the_defaults
}

# A file that is there is the human's, even one that is not valid settings.
install_and_update_leave_the_settings_file_alone() {
  local f=$HOME/.config/ocnus/settings.json before body
  mkdir -p "$HOME/.config/ocnus"
  for body in '{ "profiles" : {"build": {"effort":"high"}},
"mine": 1 }' 'not json at all'; do
    printf '%s' "$body" > "$f"
    before=$(cksum < "$f")
    out=$("$E" install 2>&1) || fail "install exited non-zero with the file '$body': $out"
    "$E" update --no-pull >/dev/null 2>&1 || fail "update exited non-zero with the file '$body'"
    [ "$(cksum < "$f")" = "$before" ] || fail "the file '$body' was changed: $(cat "$f")"
    case $out in *"made     "*settings.json*) fail "said it made a file that was there: $out" ;; esac
  done
}

# --- the review subagents ---------------------------------------------------

# The frontmatter of a profile, without its --- lines, and what comes after it.
front() { awk 'NR == 1 { next } $0 == "---" { exit } { print }' "$1"; }
body() { awk 'h >= 2 { print; next } $0 == "---" { h++ }' "$1"; }

# A clone writes the reviewer and the verifier into Claude Code's agents
# folder: the source in the repo, with the model and effort the settings file
# names for it, and a mark naming the source.
install_writes_the_review_profiles() {
  mkdir -p "$HOME/.config/ocnus"
  echo '{"profiles":{"reviewer":{"model":"sonnet","effort":"high"}}}' > "$HOME/.config/ocnus/settings.json"
  out=$("$E" install) || fail "install exited non-zero: $out"
  local spec p model effort src dst fm
  for spec in reviewer:sonnet:high verifier:opus:xhigh; do
    IFS=: read -r p model effort <<< "$spec"
    src=$REPO/.claude/profiles/ocnus-$p.md dst=$AG/ocnus-$p.md
    [ -f "$dst" ] && [ ! -L "$dst" ] || { fail "ocnus-$p.md was not written into $AG"; continue; }
    [ "$(body "$dst")" = "$(body "$src")" ] || fail "ocnus-$p.md does not have its source's instructions"
    [ -n "$(body "$dst")" ] || fail "ocnus-$p.md has no instructions"
    fm=$(front "$dst")
    printf '%s\n' "$fm" | grep -qx "model: $model" || fail "ocnus-$p.md is not on $model: $fm"
    printf '%s\n' "$fm" | grep -qx "effort: $effort" || fail "ocnus-$p.md is not at $effort: $fm"
    printf '%s\n' "$fm" | grep -qxF "# Written by ocnus from $src" || fail "ocnus-$p.md does not name its source: $fm"
    [ "$(printf '%s\n' "$fm" | grep -v -e '^model: ' -e '^effort: ' -e '^#')" = "$(front "$src")" ] ||
      fail "ocnus-$p.md does not keep its source's frontmatter: $fm"
    [ "$(printf '%s\n' "$fm" | grep -A1 '^tools:' | tail -n 1)" = "model: $model" ] || fail "the model does not come after the tools: $fm"
    case $out in *"wrote    agents/ocnus-$p.md ($model, $effort effort)"*) ;; *) fail "did not say it wrote ocnus-$p.md: $out" ;; esac
  done
  # A person's own reviewer has the plain names; ocnus takes neither.
  [ ! -e "$AG/reviewer.md" ] && [ ! -e "$AG/verifier.md" ] || fail "wrote reviewer.md or verifier.md"
  "$E" install >/dev/null || fail "a second install exited non-zero"
  out=$("$E" install) || fail "a third install exited non-zero"
  case $out in *"ocnus-reviewer"*) fail "a second install wrote the reviewer again: $out" ;; esac
}

# A review subagent is stale when the settings or its source have changed
# since it was written. update writes it again, and only it.
update_rewrites_a_stale_review_profile() {
  stub_core
  "$E" install >/dev/null
  local f=$HOME/.config/ocnus/settings.json
  jq '.profiles.reviewer.effort = "high"' "$f" > "$f.new" && mv "$f.new" "$f"
  out=$("$E" status) && fail "status exited zero with a stale reviewer"
  case $out in *"stale      agents/ocnus-reviewer.md"*"written    agents/ocnus-verifier.md"*) ;; *) fail "status did not show the reviewer stale: $out" ;; esac
  out=$("$E" update --no-pull) || fail "update exited non-zero: $out"
  grep -qx 'effort: high' "$AG/ocnus-reviewer.md" || fail "the reviewer was not written at high: $(cat "$AG/ocnus-reviewer.md")"
  case $out in *"wrote    agents/ocnus-reviewer.md (opus, high effort)"*) ;; *) fail "did not say it wrote the reviewer: $out" ;; esac
  case $out in *"ocnus-verifier"*) fail "wrote the verifier, which was not stale: $out" ;; esac
  "$E" status >/dev/null || fail "status exited non-zero after update"
  echo "One more rule." >> "$REPO/.claude/profiles/ocnus-verifier.md"
  "$E" update --no-pull >/dev/null || fail "update exited non-zero"
  [ "$(tail -n 1 "$AG/ocnus-verifier.md")" = "One more rule." ] || fail "the verifier was not written again from its changed source"
}

# A file ocnus did not write is someone's own, and is never changed:
# one with no mark, or a link.
a_persons_reviewer_file_is_left_alone() {
  stub_core
  mkdir -p "$AG" "$TMP/elsewhere"
  printf -- '---\nname: ocnus-reviewer\nmodel: haiku\n---\nmine\n' > "$AG/ocnus-reviewer.md"
  echo theirs > "$TMP/elsewhere/verifier.md"
  ln -s "$TMP/elsewhere/verifier.md" "$AG/ocnus-verifier.md"
  echo mine > "$AG/reviewer.md"
  local before
  before=$(machine_snapshot | grep '/\.claude/agents/')
  out=$("$E" install) || fail "install exited non-zero: $out"
  "$E" update --no-pull >/dev/null || fail "update exited non-zero"
  "$E" profile set reviewer effort low >/dev/null || fail "profile set exited non-zero"
  [ "$(machine_snapshot | grep '/\.claude/agents/' | grep -v 'ocnus-build\|ocnus-write-up')" = "$before" ] ||
    fail "a person's file was changed: $(machine_snapshot | grep '/\.claude/agents/')"
  case $out in *"skipped  agents/ocnus-reviewer.md (a file of your own is there"*) ;; *) fail "did not say the reviewer was skipped: $out" ;; esac
  case $out in *"skipped  agents/ocnus-verifier.md (a file of your own is there"*) ;; *) fail "did not say the verifier was skipped: $out" ;; esac
  out=$("$E" status) && fail "status exited zero with the review subagents skipped"
  case $out in *"skipped    agents/ocnus-reviewer.md"*) ;; *) fail "status did not show the reviewer skipped: $out" ;; esac
}

# Only a clone works on ocnus, so an npm install writes neither, and
# status does not list them.
npm_install_writes_no_review_profiles() {
  stub_core
  rmdir "$REPO/.git"
  out=$("$E" install) || fail "install exited non-zero: $out"
  [ ! -e "$AG/ocnus-reviewer.md" ] && [ ! -e "$AG/ocnus-verifier.md" ] || fail "an npm install wrote a review subagent"
  out=$("$E" status) || fail "status exited non-zero: $out"
  case $out in *ocnus-reviewer* | *ocnus-verifier*) fail "status lists the review subagents: $out" ;; esac
  "$E" profile set reviewer model sonnet >/dev/null || fail "profile set exited non-zero"
  [ ! -e "$AG/ocnus-reviewer.md" ] || fail "profile set wrote the reviewer on an npm install"
}

status_lists_the_review_profiles() {
  stub_core
  out=$("$E" status) && fail "status exited zero with nothing written"
  case $out in *"missing    agents/ocnus-reviewer.md"*"missing    agents/ocnus-verifier.md"*) ;; *) fail "status did not list them as missing: $out" ;; esac
  "$E" install >/dev/null
  out=$("$E" status) || fail "status exited non-zero after install: $out"
  case $out in *"written    agents/ocnus-reviewer.md"*"written    agents/ocnus-verifier.md"*) ;; *) fail "status did not list them as written: $out" ;; esac
}

# One ocnus wrote from a source that has left the repo is removed. One
# written from another clone is that clone's, and is left.
update_removes_a_review_profile_whose_source_is_gone() {
  "$E" install >/dev/null
  printf -- '---\nname: ocnus-other\n# Written by ocnus from %s\n---\n' "$TMP/other/.claude/profiles/ocnus-other.md" > "$AG/ocnus-other.md"
  rm "$REPO/.claude/profiles/ocnus-verifier.md"
  out=$("$E" update --no-pull) || fail "update exited non-zero: $out"
  [ ! -e "$AG/ocnus-verifier.md" ] || fail "the verifier was left behind"
  [ -f "$AG/ocnus-reviewer.md" ] || fail "the reviewer was removed"
  [ -f "$AG/ocnus-other.md" ] || fail "another clone's file was removed"
  case $out in *"removed  agents/ocnus-verifier.md (no longer in the repo)"*) ;; *) fail "did not say the verifier was removed: $out" ;; esac
}

# A file that is not valid settings stops task new and task build, so status
# says so, on an npm install too.
status_says_the_settings_file_is_not_valid() {
  stub_core
  rmdir "$REPO/.git"
  "$E" install >/dev/null
  "$E" status >/dev/null || fail "status exited non-zero with valid settings"
  echo '{"profiles":{"build":{"effort":"extreme"}}}' > "$HOME/.config/ocnus/settings.json"
  out=$("$E" status) && fail "status exited zero with a broken settings file: $out"
  case $out in *"problem    $HOME/.config/ocnus/settings.json is not valid settings: the effort of build is \"extreme\""*) ;;
    *) fail "status did not say what is wrong with the file: $out" ;; esac
}

# --- status: billing ----------------------------------------------------------

# An Anthropic API key for these cases. No test reaches Anthropic.
STATUS_ANTHROPIC_KEY=sk-ant-api03-Status0123456789_abc-DEF

# Fail unless status printed the line $2, whole, saying $1 is missing.
status_said() {
  printf '%s\n' "$out" | grep -qxF -- "$2" || fail "status did not say $1: $out"
}

# status says which account the agents run on, below the Linear key, and
# whether an Anthropic API key is saved, never the key itself. Neither the
# subscription, with a key or without, nor the API with a key saved, is a
# problem. With a settings file it cannot read, which is a problem of its
# own, it says nothing of billing.
status_shows_billing() {
  local settings=$HOME/.config/ocnus/settings.json env=$HOME/.config/ocnus/.env
  local on_sub='  mode       subscription: every agent task new and task build start runs on the Claude subscription Claude Code is signed in to'
  local on_api='  mode       api: every agent task new and task build start runs on an Anthropic API key'
  local saved="  key        an Anthropic API key is saved in $env"
  stub_core
  "$E" install >/dev/null
  out=$("$E" status) || fail "status exited non-zero on the subscription with no key saved: $out"
  status_said "where billing is set" "Billing: $settings"
  case $out in *$'\n'"Linear key: "*$'\n'"Billing: $settings"$'\n'*) ;; *) fail "status did not say billing below the Linear key: $out" ;; esac
  status_said "it is on the subscription" "$on_sub"
  status_said "no key is saved" '  key        no Anthropic API key is saved, and the subscription needs none'
  case $out in *"Everything is in order."*) ;; *) fail "status did not say everything is in order: $out" ;; esac

  printf '%s\n' "$STATUS_ANTHROPIC_KEY" | "$E" billing key >/dev/null 2>&1 || fail "could not save a key"
  "$E" billing api >/dev/null || fail "could not set billing to api"
  out=$("$E" status) || fail "status exited non-zero on the API with a key saved: $out"
  status_said "it is on the API" "$on_api"
  status_said "the key is saved" "$saved"
  case $out in *"$STATUS_ANTHROPIC_KEY"*) fail "status printed the key: $out" ;; esac
  case $out in *"  problem "*) fail "status listed a problem on the API with a key saved: $out" ;; esac
  case $out in *"Everything is in order."*) ;; *) fail "status did not say everything is in order on the API: $out" ;; esac

  "$E" billing subscription >/dev/null || fail "could not set billing back to the subscription"
  out=$("$E" status) || fail "status exited non-zero on the subscription with a key saved: $out"
  status_said "it is on the subscription again" "$on_sub"
  status_said "the key is still saved" "$saved"

  echo '{"billing":"metered"}' > "$settings"
  out=$("$E" status) && fail "status exited zero with a billing it does not take: $out"
  case $out in *"problem    $settings is not valid settings: its \"billing\" is \"metered\""*) ;;
    *) fail "status did not say what is wrong with the file: $out" ;; esac
  case $out in *"Billing: "* | *"  mode       "*) fail "status said billing from a file it cannot read: $out" ;; esac
}

# On the API with no key saved, task new and task build stop before an agent
# starts, so status lists it as a problem, saying how to save one, and exits
# non-zero. A key exported in the shell is not a saved key.
status_says_api_without_a_key_is_a_problem() {
  local problem='  problem    no Anthropic API key is saved, so task new and task build stop before an agent starts. Save one with: ocnus billing key, or go back to the subscription with: ocnus billing subscription'
  stub_core
  "$E" install >/dev/null
  "$E" billing api >/dev/null 2>&1 || fail "could not set billing to api"
  out=$("$E" status) && fail "status exited zero on the API with no key saved: $out"
  status_said "it is on the API" '  mode       api: every agent task new and task build start runs on an Anthropic API key'
  status_said "the missing key is a problem" "$problem"
  [ "$(printf '%s\n' "$out" | grep -c '^  problem ')" = 1 ] || fail "status listed another problem: $out"
  case $out in *"Everything is in order."*) fail "status said everything is in order: $out" ;; esac
  out=$(ANTHROPIC_API_KEY=$STATUS_ANTHROPIC_KEY "$E" status) && fail "status took an exported key for a saved one: $out"
  status_said "the missing key is a problem with one exported" "$problem"
  # Saving one puts it in order.
  printf '%s\n' "$STATUS_ANTHROPIC_KEY" | "$E" billing key >/dev/null 2>&1 || fail "could not save a key"
  out=$("$E" status) || fail "status exited non-zero once a key was saved: $out"
}

CASES="install_links_everything install_is_repeatable works_through_the_path_link
  update_links_what_is_new update_removes_stale_links
  update_drops_a_mod_left_without_mod_json status_does_not_call_a_mod_without_mod_json_linked
  update_swaps_the_projects_mod_for_ocnus_spaces default_layout_places_ocnus_panels
  vibe_layout_places_ocnus_mods
  the_repo_ships_its_layouts update_links_the_showcase install_links_a_layouts_picture
  install_says_to_pick_default readmes_name_the_layouts
  readme_opens_with_the_banner
  default_layout_places_names showcase_places_every_mod showcase_names_a_mod_it_does_not_place
  showcase_layout_shows_the_mods_working showcase_says_what_names_does update_leaves_other_links_alone
  real_file_is_never_replaced update_refreshes_herdr
  fails_without_herdr install_before_herdr_first_run update_before_herdr_first_run
  update_links_mods_with_the_app_closed install_links_mods_with_the_app_closed
  status_says_herdr_core_is_running
  status_says_herdr_core_is_not_running status_leaves_claude_variables_out_of_herdr
  status_says_herdr_is_not_installed
  status_in_order_with_the_app_closed status_in_order_before_herdr_first_run
  status_shows_the_merges_watch status_says_when_the_merges_watch_is_a_problem
  status_says_a_missing_launchd_agent_is_a_problem
  npm_install_skips_path_link
  npm_install_updates_through_npm npm_update_failure_changes_nothing honors_herdr_app_home
  install_links_skills status_lists_skills
  update_removes_a_stale_skill_link update_drops_a_skill_left_without_skill_file
  a_folder_without_a_skill_file_is_not_linked
  a_mod_folder_without_mod_json_is_not_linked
  honors_claude_config_dir install_links_the_profiles status_lists_the_profiles
  update_removes_a_stale_profile_link someone_elses_agents_are_left_alone
  install_makes_the_settings_file update_makes_a_missing_settings_file
  install_and_update_leave_the_settings_file_alone
  install_writes_the_review_profiles update_rewrites_a_stale_review_profile
  a_persons_reviewer_file_is_left_alone npm_install_writes_no_review_profiles
  status_lists_the_review_profiles update_removes_a_review_profile_whose_source_is_gone
  status_says_the_settings_file_is_not_valid
  status_shows_billing status_says_api_without_a_key_is_a_problem
  update_wakes_the_merges_watch update_wakes_nothing_while_no_card_waits
  install_writes_the_launchd_agent update_reloads_a_changed_launchd_agent
  launchd_agent_removes_itself_once_ocnus_is_gone install_without_launchctl_says_so"
