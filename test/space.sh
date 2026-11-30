# Tests for spaces. Sourced by test/run.sh.

# A folder that looks like a clone, under the throwaway HOME.
make_repo() { mkdir -p "$1/.git"; }

space_new_creates_from_template() {
  "$E" space new demo >/dev/null || fail "new exited non-zero"
  grep -q '^# demo$' "$P/demo/SPACE.md" || fail "name not put in the doc title"
  grep -qF '<!-- entourage:template -->' "$P/demo/SPACE.md" || fail "template marker missing"
  [ -f "$P/demo/repos" ] && [ ! -s "$P/demo/repos" ] || fail "repos file not created empty"
  is_link_to "$P/demo/CLAUDE.md" SPACE.md || fail "CLAUDE.md not linked to the doc"
  is_link_to "$P/demo/AGENTS.md" SPACE.md || fail "AGENTS.md not linked to the doc"
  [ -f "$P/demo/CLAUDE.md" ] || fail "the CLAUDE.md link does not resolve"
  [ ! -e "$P/demo/PROJECT.md" ] || fail "made a PROJECT.md too"
  [ ! -e "$HOME/.config/entourage/projects" ] || fail "made a projects folder"
}

# A machine set up before spaces were made in spaces/ keeps its spaces in
# projects/, each with a PROJECT.md, for as long as it has no spaces/. Every
# command works there as before, space new included, and nothing is moved.
an_older_machine_keeps_projects() {
  local old=$HOME/.config/entourage/projects before after out
  mkdir -p "$old/demo/links"
  printf '# demo\n' > "$old/demo/PROJECT.md"
  : > "$old/demo/repos"
  ln -s PROJECT.md "$old/demo/CLAUDE.md"
  ln -s PROJECT.md "$old/demo/AGENTS.md"
  before=$(cd "$old/demo" && ls -lAR && cat PROJECT.md)
  out=$("$E" space ls --json) || fail "space ls --json exited non-zero"
  case $out in
    *"{\"name\":\"demo\",\"folder\":\"$old/demo\",\"repos\":[]}"*) ;;
    *) fail "space ls --json did not list the space in projects/: $out" ;;
  esac
  "$E" space new other >/dev/null || fail "space new exited non-zero"
  grep -q '^# other$' "$old/other/PROJECT.md" || fail "space new made no PROJECT.md from the template"
  is_link_to "$old/other/CLAUDE.md" PROJECT.md || fail "CLAUDE.md not linked to PROJECT.md"
  is_link_to "$old/other/AGENTS.md" PROJECT.md || fail "AGENTS.md not linked to PROJECT.md"
  [ ! -e "$old/other/SPACE.md" ] || fail "space new made a SPACE.md"
  out=$("$E" status 2>&1) || true
  case $out in *"Spaces: $old"*) ;; *) fail "status did not look in projects/: $out" ;; esac
  case $out in *"ok         demo"*) ;; *) fail "status did not find demo's PROJECT.md: $out" ;; esac
  case $out in *"other: PROJECT.md is still the template"*) ;; *) fail "status did not check other's PROJECT.md: $out" ;; esac
  printf 'step: define\nstatus: done\nnext: plan\nsummary: Set the type.\n' |
    "$E" task handoff demo ABC-122 >/dev/null || fail "task handoff exited non-zero"
  out=$("$E" task log demo) || fail "task log exited non-zero"
  case $out in *ABC-122*) ;; *) fail "task log did not list the card: $out" ;; esac
  [ ! -e "$HOME/.config/entourage/spaces" ] || fail "made a spaces folder"
  after=$(cd "$old/demo" && ls -lAR && cat PROJECT.md)
  [ "$after" = "$before" ] || fail "the space in projects/ changed:"$'\n'"$before"$'\n'"---"$'\n'"$after"
}

space_new_refuses_existing() {
  "$E" space new demo >/dev/null
  echo mine > "$P/demo/SPACE.md"
  "$E" space new demo >/dev/null 2>&1 && fail "second new exited zero"
  [ "$(cat "$P/demo/SPACE.md")" = mine ] || fail "existing space was overwritten"
}

space_new_refuses_bad_name() {
  for n in Bad_Name ../up "two words" ""; do
    "$E" space new "$n" >/dev/null 2>&1 && fail "accepted the name '$n'"
  done
  [ ! -e "$HOME/.config/entourage/up" ] || fail "wrote outside the spaces folder"
}

# What the Entourage spaces panel runs: the space and its repos in one command.
space_new_takes_repos() {
  make_repo "$HOME/code/api"; make_repo "$HOME/my code/web app"; make_repo "$TMP/elsewhere/tools"
  out=$(cd "$HOME/code" && "$E" space new demo api "$HOME/my code/web app" "$TMP/elsewhere/tools") ||
    fail "new with repos exited non-zero"
  want=$(printf '%s\n' '~/code/api' '~/my code/web app' "$TMP/elsewhere/tools")
  [ "$(cat "$P/demo/repos")" = "$want" ] || fail "repos file is: $(cat "$P/demo/repos")"
  is_link_to "$P/demo/links/api" "$HOME/code/api" || fail "relative path not linked"
  is_link_to "$P/demo/links/web app" "$HOME/my code/web app" || fail "path with spaces not linked"
  is_link_to "$P/demo/links/tools" "$TMP/elsewhere/tools" || fail "repo outside the home folder not linked"
  grep -q '^# demo$' "$P/demo/SPACE.md" || fail "doc not made from the template"
  case $out in *"entourage space add"*) fail "told to add a repo when it has some: $out" ;; esac
  case $out in *"entourage space open demo"*) ;; *) fail "no hint to open it: $out" ;; esac
}

# A dialog that failed must leave nothing to clean up before the next try.
space_new_makes_nothing_when_a_repo_is_bad() {
  make_repo "$HOME/code/api"; make_repo "$HOME/other/api"; mkdir -p "$HOME/code/plain"
  out=$("$E" space new demo "$HOME/code/api" "$HOME/code/plain" 2>&1) && fail "took a folder that is not a repo"
  case $out in *"code/plain is not a git repo"*) ;; *) fail "did not say which folder: $out" ;; esac
  "$E" space new demo "$HOME/code/api" "$HOME/code/nowhere" >/dev/null 2>&1 && fail "took a folder that does not exist"
  out=$("$E" space new demo "$HOME/code/api" "$HOME/code/api" 2>&1) && fail "took the same repo twice"
  case $out in *"twice"*) ;; *) fail "did not say it was given twice: $out" ;; esac
  out=$("$E" space new demo "$HOME/code/api" "$HOME/other/api" 2>&1) && fail "took two repos with the same folder name"
  case $out in *"cannot share a folder name"*) ;; *) fail "did not explain the clash: $out" ;; esac
  [ ! -e "$P/demo" ] || fail "left a space behind"
  "$E" space new demo "$HOME/code/api" >/dev/null || fail "could not make it after the failures"
}

# --- space new: the folder is trusted by Claude Code ------------------------

space_new_trusts_its_folder() {
  claude_state '{"numStartups":3,"cost":0.1234,"at":1764259200123,"name":"café","projects":{"/other":{"allowedTools":["x"],"hasTrustDialogAccepted":false}}}'
  local out
  out=$("$E" space new demo) || fail "new exited non-zero"
  is_trusted "$P/demo" || fail "the space's folder is not trusted: $(cat "$HOME/.claude.json")"
  jq -e '.numStartups == 3 and .cost == 0.1234 and .at == 1764259200123 and .name == "café"
    and .projects["/other"].allowedTools == ["x"] and .projects["/other"].hasTrustDialogAccepted == false' \
    "$HOME/.claude.json" >/dev/null || fail "the rest of the file changed: $(cat "$HOME/.claude.json")"
  case $(ls -l "$HOME/.claude.json") in -rw-------*) ;; *) fail "permissions changed: $(ls -l "$HOME/.claude.json")" ;; esac
  case $'\n'$out in *$'\n'"  trusted   $P/demo "*) ;; *) fail "did not say the folder is trusted: $out" ;; esac
  no_trust_litter
}

space_new_without_claude_state_writes_none() {
  local out
  out=$("$E" space new demo) || fail "new exited non-zero"
  [ -f "$P/demo/SPACE.md" ] || fail "the space was not made"
  [ ! -e "$HOME/.claude.json" ] || fail "made a state file for Claude Code"
  case $out in *"  note      "*"there is no $HOME/.claude.json yet"*) ;; *) fail "did not say why the folder is not trusted: $out" ;; esac
  no_trust_litter
}

space_new_without_jq_leaves_claude_state() {
  claude_state
  cp "$HOME/.claude.json" "$TMP/before"
  hide_jq
  local out
  out=$("$E" space new demo) || fail "new exited non-zero"
  [ -f "$P/demo/SPACE.md" ] || fail "the space was not made"
  cmp -s "$HOME/.claude.json" "$TMP/before" || fail "the state file changed"
  # "may ask": without jq there is no telling whether the folder is trusted already.
  case $out in
    *"Claude Code may ask to trust $P/demo: jq is not installed"*) ;;
    *) fail "did not say jq is missing: $out" ;;
  esac
  no_trust_litter
}

# An rm that cannot remove the temp file, as when the state file is immutable
# and so is every copy of it.
space_new_survives_a_temp_file_it_cannot_remove() {
  claude_state
  cat > "$TMP/bin/rm" <<'EOF'
#!/usr/bin/env bash
for a in "$@"; do
  case $a in *.claude.json.entourage.*) echo "rm: $a: Operation not permitted" >&2; exit 1 ;; esac
done
exec /bin/rm "$@"
EOF
  chmod +x "$TMP/bin/rm"
  local out
  out=$("$E" space new demo 2>&1) || fail "new exited non-zero: $out"
  case $out in *"Made space 'demo'"*) ;; *) fail "the space was not reported made: $out" ;; esac
  case $out in *"Operation not permitted"*) fail "showed a raw error: $out" ;; esac
  is_trusted "$P/demo" || fail "the folder is not trusted"
  [ ! -e "$HOME/.claude.json.lock" ] || fail "left the lock behind"
}

# A sleep that fails, as one that does not take a fraction of a second would.
space_new_survives_a_sleep_that_fails() {
  claude_state
  mkdir "$HOME/.claude.json.lock"
  stub sleep 1
  local out
  out=$("$E" space new demo 2>&1) || fail "new exited non-zero: $out"
  case $out in *"is in use"*"Made space 'demo'"*) ;; *) fail "did not carry on past the wait: $out" ;; esac
}

# Reading through a link is harmless, so a linked file that already trusts the
# folder is nothing to speak of.
space_new_is_quiet_when_a_linked_claude_state_trusts_it() {
  printf '{"projects":{"%s":{"hasTrustDialogAccepted":true}}}\n' "$P/demo" > "$TMP/real.json"
  ln -s "$TMP/real.json" "$HOME/.claude.json"
  local out
  out=$("$E" space new demo) || fail "new exited non-zero"
  case $out in
    # The words of the two trust lines, not any note: another part of the CLI
    # may have a note of its own to print.
    *"Claude Code may ask to trust"* | *"Claude Code will not ask to trust"*)
      fail "spoke of trust for a folder that is trusted already: $out" ;;
  esac
  [ -L "$HOME/.claude.json" ] || fail "the link was replaced"
}

# Not JSON, empty (jq prints nothing for it and exits zero), JSON that is not
# the object Claude Code keeps, and two values where there should be one.
space_new_leaves_broken_claude_state() {
  local name text out
  for name in a b c d e; do
    case $name in
      a) text='{broken' ;; b) text='' ;; c) text='[]' ;; d) text='null' ;;
      e) text='{"a":1} {"b":2}' ;;
    esac
    printf '%s' "$text" > "$HOME/.claude.json"
    cp "$HOME/.claude.json" "$TMP/before"
    out=$("$E" space new "$name") || fail "new exited non-zero with the state file '$text'"
    [ -f "$P/$name/SPACE.md" ] || fail "the space was not made with the state file '$text'"
    cmp -s "$HOME/.claude.json" "$TMP/before" || fail "the state file '$text' changed: $(cat "$HOME/.claude.json")"
    case $out in *"could not be updated"*) ;; *) fail "did not say the state file '$text' was left alone: $out" ;; esac
    no_trust_litter
  done
}

# jq 1.6, which Debian 12 and Ubuntu 22.04 ship, exits zero for an empty file
# even when it is asked to judge its answer. The stand-in (old_jq, in
# helpers.sh) does the same.
space_new_is_not_fooled_by_an_old_jq() {
  local out
  old_jq
  : > "$HOME/.claude.json"
  out=$("$E" space new demo) || fail "new exited non-zero"
  [ ! -s "$HOME/.claude.json" ] || fail "the empty state file changed: $(cat "$HOME/.claude.json")"
  case $out in
    *"could not be updated"*) ;;
    *) fail "took an empty state file for one that trusts the folder: $out" ;;
  esac
  no_trust_litter
}

space_new_leaves_linked_claude_state() {
  echo '{}' > "$TMP/real.json"
  ln -s "$TMP/real.json" "$HOME/.claude.json"
  local out
  out=$("$E" space new demo) || fail "new exited non-zero"
  [ -L "$HOME/.claude.json" ] || fail "the link was replaced"
  [ "$(cat "$TMP/real.json")" = '{}' ] || fail "the linked file changed"
  case $out in *"is a link"*) ;; *) fail "did not say the state file is a link: $out" ;; esac
  no_trust_litter
}

# Claude Code holds a lock, a folder beside the file, while it writes.
space_new_leaves_claude_state_in_use() {
  claude_state
  cp "$HOME/.claude.json" "$TMP/before"
  mkdir "$HOME/.claude.json.lock"
  local out
  out=$("$E" space new demo) || fail "new exited non-zero"
  [ -f "$P/demo/SPACE.md" ] || fail "the space was not made"
  cmp -s "$HOME/.claude.json" "$TMP/before" || fail "the state file changed while another program held it"
  [ -d "$HOME/.claude.json.lock" ] || fail "removed a lock it did not make"
  case $out in *"is in use"*) ;; *) fail "did not say the state file is in use: $out" ;; esac
  set -- "$HOME"/.claude.json.entourage.*
  [ ! -e "$1" ] || fail "left a temp file behind: $1"
}

space_new_trust_honors_claude_config_dir() {
  export CLAUDE_CONFIG_DIR=$TMP/cc
  mkdir "$CLAUDE_CONFIG_DIR"
  echo '{}' > "$CLAUDE_CONFIG_DIR/.claude.json"
  echo '{}' > "$HOME/.claude.json"
  "$E" space new demo >/dev/null || fail "new exited non-zero"
  is_trusted "$P/demo" "$CLAUDE_CONFIG_DIR/.claude.json" || fail "did not use CLAUDE_CONFIG_DIR"
  [ "$(cat "$HOME/.claude.json")" = '{}' ] || fail "wrote to the file in HOME too"
  no_trust_litter "$CLAUDE_CONFIG_DIR"
}

space_new_trusts_a_path_with_quotes() {
  claude_state
  export ENTOURAGE_HOME="$TMP/it's a \"home\""
  "$E" space new demo >/dev/null || fail "new exited non-zero"
  is_trusted "$ENTOURAGE_HOME/spaces/demo" || fail "wrong key for a path with quotes: $(cat "$HOME/.claude.json")"
  no_trust_litter
}

# Claude Code looks a folder up by its real path, and /tmp on macOS is a link.
space_new_trusts_the_real_path() {
  claude_state
  mkdir "$TMP/real"
  ln -s "$TMP/real" "$TMP/link"
  export ENTOURAGE_HOME=$TMP/link
  "$E" space new demo >/dev/null || fail "new exited non-zero"
  is_trusted "$TMP/real/spaces/demo" || fail "the real path is not trusted: $(cat "$HOME/.claude.json")"
  is_trusted "$TMP/link/spaces/demo" && fail "the path through the link was written as a key"
  no_trust_litter
}

space_ls_lists() {
  out=$("$E" space ls) || fail "ls exited non-zero with no spaces"
  case $out in *"No spaces yet"*) ;; *) fail "no hint when empty: $out" ;; esac
  make_repo "$HOME/code/api"
  "$E" space new demo >/dev/null; "$E" space add demo "$HOME/code/api" >/dev/null
  out=$("$E" space ls)
  case $out in *demo*"$HOME/code/api"*) ;; *) fail "ls did not list the space and repo: $out" ;; esac
}

# What the Entourage spaces panel reads: one line of JSON, each space with
# its folder, under the key spaces.
space_ls_json_lists() {
  out=$("$E" space ls --json) || fail "ls --json exited non-zero with no spaces"
  [ "$out" = '{"spaces":[]}' ] || fail "empty listing is: $out"
  make_repo "$HOME/code/api"; make_repo "$HOME/code/we\"b"; make_repo "$HOME/code/back\\slash"
  "$E" space new demo >/dev/null
  "$E" space add demo "$HOME/code/api" >/dev/null
  "$E" space add demo "$HOME/code/we\"b" >/dev/null
  "$E" space add demo "$HOME/code/back\\slash" >/dev/null
  "$E" space new alpha >/dev/null
  rm "$P/alpha/repos"
  out=$("$E" space ls --json) || fail "ls --json exited non-zero"
  want=$(printf '{"spaces":[{"name":"alpha","folder":"%s/alpha","repos":[]},{"name":"demo","folder":"%s/demo","repos":["%s/code/api","%s/code/we\\"b","%s/code/back\\\\slash"]}]}' "$P" "$P" "$HOME" "$HOME" "$HOME")
  [ "$out" = "$want" ] || fail "listing is: $out"
  "$E" space ls --bogus >/dev/null 2>&1 && fail "accepted an unknown option"
}

# The Entourage spaces panel asks for this list every 15 seconds, so names
# and paths that need no escaping must not each start helper programs.
space_ls_json_starts_no_helpers_for_plain_paths() {
  make_repo "$HOME/code/api"
  "$E" space new demo >/dev/null; "$E" space add demo "$HOME/code/api" >/dev/null
  printf '#!/bin/sh\necho x >> "%s"\nexec /usr/bin/awk "$@"\n' "$TMP/awk-calls.log" > "$TMP/bin/awk"
  chmod +x "$TMP/bin/awk"
  out=$("$E" space ls --json) || fail "ls --json exited non-zero"
  [ "$out" = "{\"spaces\":[{\"name\":\"demo\",\"folder\":\"$P/demo\",\"repos\":[\"$HOME/code/api\"]}]}" ] || fail "listing is: $out"
  [ ! -e "$TMP/awk-calls.log" ] ||
    fail "started a helper $(grep -c x "$TMP/awk-calls.log") times for strings that need no escaping"
}

space_add_links_repo() {
  make_repo "$HOME/code/api"
  "$E" space new demo >/dev/null
  "$E" space add demo "$HOME/code/api" >/dev/null || fail "add exited non-zero"
  [ "$(cat "$P/demo/repos")" = '~/code/api' ] || fail "repos file is: $(cat "$P/demo/repos")"
  is_link_to "$P/demo/links/api" "$HOME/code/api" || fail "repo not linked"
}

space_add_takes_a_relative_path() {
  make_repo "$HOME/code/api"
  "$E" space new demo >/dev/null
  (cd "$HOME/code" && "$E" space add demo api >/dev/null) || fail "add exited non-zero"
  is_link_to "$P/demo/links/api" "$HOME/code/api" || fail "relative path not resolved"
}

space_add_refuses_non_repo() {
  mkdir -p "$HOME/code/plain"
  "$E" space new demo >/dev/null
  "$E" space add demo "$HOME/code/plain" >/dev/null 2>&1 && fail "added a folder that is not a repo"
  "$E" space add demo "$HOME/code/nowhere" >/dev/null 2>&1 && fail "added a folder that does not exist"
  [ ! -s "$P/demo/repos" ] || fail "repos file was written"
}

space_add_refuses_duplicates() {
  make_repo "$HOME/code/api"; make_repo "$HOME/other/api"
  "$E" space new demo >/dev/null
  "$E" space add demo "$HOME/code/api" >/dev/null
  "$E" space add demo "$HOME/code/api" >/dev/null 2>&1 && fail "added the same repo twice"
  "$E" space add demo "$HOME/other/api" >/dev/null 2>&1 && fail "added a second repo with the same folder name"
  [ "$(wc -l < "$P/demo/repos" | tr -d ' ')" = 1 ] || fail "repos file has extra lines"
}

space_add_handles_spaces_in_a_path() {
  make_repo "$HOME/my code/web app"
  "$E" space new demo >/dev/null
  "$E" space add demo "$HOME/my code/web app" >/dev/null || fail "add exited non-zero"
  is_link_to "$P/demo/links/web app" "$HOME/my code/web app" || fail "path with spaces not linked"
}

space_add_unknown_space() {
  make_repo "$HOME/code/api"
  out=$("$E" space add nope "$HOME/code/api" 2>&1) && fail "add to an unknown space exited zero"
  case $out in *"entourage space new nope"*) ;; *) fail "no hint to make it: $out" ;; esac
  [ ! -e "$P/nope" ] || fail "created the space"
}

a_repo_can_be_in_two_spaces() {
  make_repo "$HOME/code/api"
  "$E" space new one >/dev/null; "$E" space new two >/dev/null
  "$E" space add one "$HOME/code/api" >/dev/null || fail "first add failed"
  "$E" space add two "$HOME/code/api" >/dev/null || fail "second add failed"
  is_link_to "$P/one/links/api" "$HOME/code/api" && is_link_to "$P/two/links/api" "$HOME/code/api" || fail "not linked in both"
}

stale_link_removed_real_file_kept() {
  make_repo "$HOME/code/api"; make_repo "$HOME/code/web"
  "$E" space new demo >/dev/null
  "$E" space add demo "$HOME/code/api" >/dev/null
  "$E" space add demo "$HOME/code/web" >/dev/null
  echo '~/code/web' > "$P/demo/repos"
  echo mine > "$P/demo/links/notes.txt"
  rm "$P/demo/links/web"; mkdir "$P/demo/links/web"
  out=$("$E" space open demo) || fail "open exited non-zero"
  [ ! -L "$P/demo/links/api" ] || fail "stale link left behind"
  [ -d "$HOME/code/api/.git" ] || fail "the repo itself was touched"
  [ "$(cat "$P/demo/links/notes.txt")" = mine ] || fail "a real file in links/ was removed"
  [ -d "$P/demo/links/web" ] && [ ! -L "$P/demo/links/web" ] || fail "a real folder was replaced"
  case $out in *"a real file is in the way"*) ;; *) fail "no warning about the real folder" ;; esac
}

space_open_makes_space() {
  stub_core
  make_repo "$HOME/code/api"
  "$E" space new demo >/dev/null; "$E" space add demo "$HOME/code/api" >/dev/null
  "$E" space open demo >/dev/null || fail "open exited non-zero"
  grep -qF "do space.new {\"name\":\"demo\",\"folder\":\"$P/demo\"}" "$TMP/herdr-calls.log" || fail "did not make the space: $(cat "$TMP/herdr-calls.log")"
}

space_open_selects_existing() {
  stub_core
  "$E" space new demo >/dev/null
  cat > "$TMP/herdr-ls.json" <<EOF
{
  "spaces": [
    {
      "id": "spcother",
      "name": "demo",
      "folder": "$HOME/somewhere/else",
      "tabs": [
        {
          "id": "tb1",
          "name": "1"
        }
      ]
    },
    {
      "id": "spcmine",
      "name": "renamed",
      "folder": "$P/demo",
      "tabs": [
        {
          "id": "tb2",
          "name": "1"
        }
      ]
    }
  ],
  "recent": []
}
EOF
  "$E" space open demo >/dev/null || fail "open exited non-zero"
  grep -qF 'do space.select {"id":"spcmine"}' "$TMP/herdr-calls.log" || fail "did not select the open space: $(cat "$TMP/herdr-calls.log")"
  grep -q 'space.new' "$TMP/herdr-calls.log" && fail "made a second space"
}

# A closed space is still listed under "recent"; it must not be mistaken for an open one.
space_open_ignores_closed_spaces() {
  stub_core
  "$E" space new demo >/dev/null
  cat > "$TMP/herdr-ls.json" <<EOF
{
  "spaces": [
    {
      "id": "spcother",
      "name": "other",
      "folder": "$HOME/somewhere/else",
      "tabs": []
    }
  ],
  "recent": [
    {
      "name": "demo",
      "folder": "$P/demo"
    }
  ]
}
EOF
  "$E" space open demo >/dev/null || fail "open exited non-zero"
  grep -q 'space.select' "$TMP/herdr-calls.log" && fail "selected another space for a closed space"
  grep -q 'space.new' "$TMP/herdr-calls.log" || fail "did not make a new space"
}

# An agent `task start` started with the app closed is in the Herdr space the
# app made of its herdr.space label, whose folder is the agent's worktree,
# not the space's. space open finds that space by the terminal herdr-core
# labels with the space, and shows it rather than making a second one. A
# space holding another entourage space's terminal is passed over.
space_open_finds_the_space_by_its_terminals() {
  stub_core
  "$E" space new demo >/dev/null
  jq -n --arg wt "$P/demo/tasks/abc-122-fix-it/api" --arg else "$HOME/somewhere/else" '{
    spaces: [
      {id: "spcothers", name: "other", folder: $else, tabs: [{id: "tb1", name: "1", terminals: [{terminal: "t4"}]}]},
      {id: "spcagents", name: "api", folder: $wt, tabs: [
        {id: "tb2", name: "1", terminals: [{terminal: "t3"}]},
        {id: "tb3", name: "2", terminals: [{terminal: "t5"}]}]}],
    recent: [{name: "demo", folder: $else}]}' > "$TMP/herdr-ls.json"
  jq -n '{terminals: [
    {address: "t3", state: "live", labels: {}},
    {address: "t4", state: "live", labels: {"entourage.space": "other", "entourage.tab": "abc-122-fix-it"}},
    {address: "t5", state: "live", labels: {"entourage.space": "demo", "entourage.card": "ABC-122", "entourage.tab": "abc-122-fix-it"}}]}' \
    > "$TMP/hc-ls.json"
  out=$("$E" space open demo 2>&1) || fail "open exited non-zero: $out"
  grep -qF 'do space.select {"id":"spcagents"}' "$TMP/herdr-calls.log" ||
    fail "did not select the space holding the space's terminal: $(cat "$TMP/herdr-calls.log")"
  grep -q 'space.new' "$TMP/herdr-calls.log" && fail "made a second space"
  grep -qF 'ls --json --label entourage.space=demo' "$TMP/hc-calls.log" ||
    fail "did not ask herdr-core for the space's terminals: $(hc_calls)"
  case $out in *"Showing the space for 'demo'"*) ;; *) fail "did not say it showed the space: $out" ;; esac
}

# With the app closed there is no window to show a space in, so space open
# says to open Herdr and changes nothing: no link is made again, and Herdr is
# asked nothing but whether it is open.
space_open_needs_the_app() {
  stub_core
  make_repo "$HOME/code/api"
  "$E" space new demo >/dev/null; "$E" space add demo "$HOME/code/api" >/dev/null
  rm "$P/demo/CLAUDE.md" "$P/demo/AGENTS.md" "$P/demo/links/api"
  touch "$TMP/herdr-closed"
  rm -f "$TMP/herdr-calls.log"
  out=$("$E" space open demo 2>&1); code=$?
  [ "$code" = 1 ] || fail "open exited $code with the app closed, not 1: $out"
  case $out in *"Herdr app is not open"*"Open Herdr, then run this again"*) ;; *) fail "did not say to open Herdr: $out" ;; esac
  ! grep -q '^do ' "$TMP/herdr-calls.log" 2>/dev/null || fail "asked Herdr to do something: $(cat "$TMP/herdr-calls.log")"
  [ ! -e "$P/demo/CLAUDE.md" ] && [ ! -L "$P/demo/CLAUDE.md" ] || fail "made CLAUDE.md again"
  [ ! -e "$P/demo/AGENTS.md" ] && [ ! -L "$P/demo/AGENTS.md" ] || fail "made AGENTS.md again"
  [ ! -L "$P/demo/links/api" ] || fail "made the repo's link again"
}

space_open_warns_missing_repo() {
  stub_core
  make_repo "$HOME/code/api"
  "$E" space new demo >/dev/null; "$E" space add demo "$HOME/code/api" >/dev/null
  rm -rf "$HOME/code/api"
  out=$("$E" space open demo) || fail "open exited non-zero with a missing repo"
  case $out in *"missing or is not a git repo"*) ;; *) fail "no warning: $out" ;; esac
}

space_open_unknown_space() {
  stub_core
  "$E" space open nope >/dev/null 2>&1 && fail "open of an unknown space exited zero"
  [ ! -e "$TMP/herdr-calls.log" ] || fail "called Herdr for an unknown space"
}

status_reports_space_problems() {
  stub_core
  "$E" install >/dev/null
  make_repo "$HOME/code/api"
  "$E" space new demo >/dev/null; "$E" space add demo "$HOME/code/api" >/dev/null
  out=$("$E" status) && fail "status exited zero with an unfinished doc"
  case $out in *"still the template"*) ;; *) fail "did not report the template doc: $out" ;; esac
  echo "# demo" > "$P/demo/SPACE.md"
  "$E" status >/dev/null || fail "status exited non-zero for a good space"
  rm -rf "$HOME/code/api"
  out=$("$E" status) && fail "status exited zero with a missing repo"
  case $out in *"code/api is missing"*) ;; *) fail "did not report the missing repo: $out" ;; esac
}

honors_entourage_home() {
  export ENTOURAGE_HOME=$TMP/custom-ent
  "$E" space new demo >/dev/null || fail "new exited non-zero"
  [ -f "$ENTOURAGE_HOME/spaces/demo/SPACE.md" ] || fail "did not use ENTOURAGE_HOME"
  [ ! -e "$P/demo" ] || fail "wrote to the default folder too"
}

# --- status: what a repo provides -------------------------------------------

# The space "demo" with a filled-in doc and a repo folder for each name
# given, on a machine with herdr-core running.
status_demo() {
  local r
  stub_core
  "$E" install >/dev/null
  "$E" space new demo >/dev/null
  echo "# demo" > "$P/demo/SPACE.md"
  for r in "$@"; do
    make_repo "$HOME/Dev/$r"
    "$E" space add demo "$HOME/Dev/$r" >/dev/null
  done
}

status_notes_a_repo_without_a_justfile() {
  stub_just; status_demo api
  out=$("$E" status) || fail "status exited non-zero for a note"
  case $out in *"note       demo: api has no justfile, so tasks start without setup"*) ;; *) fail "no note: $out" ;; esac
  case $out in *"ok         demo"*) ;; *) fail "the space is no longer ok: $out" ;; esac
}

status_notes_a_justfile_without_setup() {
  stub_just; status_demo api
  printf 'setup-db:\n\techo\npresetup:\n\techo\n' > "$HOME/Dev/api/justfile"
  out=$("$E" status) || fail "status exited non-zero for a note"
  case $out in *"note       demo: api's justfile has no setup recipe"*) ;; *) fail "no note: $out" ;; esac
}

status_is_quiet_when_setup_exists() {
  stub_just; status_demo api web
  printf 'setup:\n\techo\n' > "$HOME/Dev/api/justfile"
  printf 'build:\n\techo\nsetup: build\n\techo\n' > "$HOME/Dev/web/Justfile"
  out=$("$E" status) || fail "status exited non-zero"
  # Up to the Linear key, which has a note of its own when none is saved.
  case ${out%%Linear key:*} in *note*) fail "a note for repos that have setup: $out" ;; esac
}

# entourage's own repo provides what it asks of others: its justfile, copied
# into a repo of the space, gets no note.
status_is_quiet_for_entourages_own_justfile() {
  stub_just; status_demo entourage
  cp "$ROOT/justfile" "$HOME/Dev/entourage/justfile" || fail "entourage has no justfile at its root"
  out=$("$E" status) || fail "status exited non-zero"
  case ${out%%Linear key:*} in *note*) fail "a note for entourage's own justfile: $out" ;; esac
}

status_ignores_a_parent_justfile() {
  stub_just; status_demo api
  printf 'setup:\n\techo\n' > "$HOME/Dev/justfile"
  out=$("$E" status) || fail "status exited non-zero"
  case $out in *"api has no justfile"*) ;; *) fail "used a justfile from the folder above: $out" ;; esac
}

status_notes_an_unreadable_justfile() {
  stub_just; status_demo api
  printf 'BROKEN\nsetup:\n\techo\n' > "$HOME/Dev/api/justfile"
  out=$("$E" status) || fail "status exited non-zero for a note"
  case $out in *"note       demo: api's justfile could not be read by just"*) ;; *) fail "no note: $out" ;; esac
}

status_says_once_when_just_is_missing() {
  status_demo api web
  out=$("$E" status) || fail "status exited non-zero without just"
  [ "$(printf '%s\n' "$out" | grep -c 'just is not installed')" = 1 ] || fail "did not say once that just is missing: $out"
  case $out in *"has no justfile"*) fail "checked recipes without just: $out" ;; esac
}

# A stray file in the spaces folder is not a space.
status_is_quiet_about_just_without_spaces() {
  stub_core
  "$E" install >/dev/null
  mkdir -p "$P"; : > "$P/.DS_Store"
  out=$("$E" status) || fail "status exited non-zero"
  case $out in *"just is not installed"*) fail "mentioned just on a machine with no spaces: $out" ;; esac
}

# --- a space's Linear team --------------------------------------------------

space_team_replaces_the_team() {
  "$E" space new demo >/dev/null
  "$E" space team demo PHY >/dev/null
  "$E" space team demo LAB >/dev/null || fail "the second team exited non-zero"
  [ "$(cat "$P/demo/teams" 2>&1)" = LAB ] || fail "the team file holds: $(cat "$P/demo/teams" 2>&1)"
}

# A space's cards can be spread over several Linear teams, and a team can be
# named by several spaces. Linear writes a team's key in upper case, however
# it is typed here.
space_team_takes_several_teams() {
  "$E" space new demo >/dev/null
  "$E" space team demo PHY lab >/dev/null || fail "team exited non-zero"
  [ "$(cat "$P/demo/teams" 2>&1)" = "$(printf 'PHY\nLAB')" ] ||
    fail "the teams file holds: $(cat "$P/demo/teams" 2>&1)"
}

space_team_prints_every_team() {
  "$E" space new demo >/dev/null
  "$E" space team demo PHY LAB >/dev/null
  out=$("$E" space team demo) || fail "printing the teams exited non-zero"
  [ "$out" = "$(printf 'PHY\nLAB')" ] || fail "printed: $out"
}

space_team_lists_a_team_once() {
  "$E" space new demo >/dev/null
  "$E" space team demo PHY phy >/dev/null || fail "team exited non-zero"
  [ "$(cat "$P/demo/teams" 2>&1)" = PHY ] || fail "the teams file holds: $(cat "$P/demo/teams" 2>&1)"
}

# One bad key must not leave the space with only some of its teams.
space_team_keeps_the_old_teams_when_a_key_is_bad() {
  "$E" space new demo >/dev/null
  "$E" space team demo PHY >/dev/null
  "$E" space team demo LAB "A B" >/dev/null 2>&1 && fail "accepted a bad key among good ones"
  [ "$(cat "$P/demo/teams" 2>&1)" = PHY ] || fail "the teams file holds: $(cat "$P/demo/teams" 2>&1)"
}

# The file is the human's to edit: lower case, spaces, blank lines and
# comments are all read as they mean, and a team named twice is one team.
# `space team` and `task ls` read it with one parser, and both are run on it.
space_team_reads_a_hand_edited_file() {
  "$E" space new demo >/dev/null
  printf '%s\n' '  # our teams' 'abc # ours  ' '' 'ABC' 'lab' > "$P/demo/teams"
  out=$("$E" space team demo) || fail "printing the teams exited non-zero"
  [ "$out" = "$(printf 'ABC\nLAB')" ] || fail "printed: $out"
  saved_key; stub_linear
  linear_answers '{"data":{"teams":{"nodes":[{"key":"ABC"},{"key":"LAB"}]},"workflowStates":{"nodes":[]},"issues":{"nodes":[],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}'
  "$E" task ls demo >/dev/null || fail "task ls exited non-zero"
  case $(curl_calls) in
    *'"teams":["ABC","LAB"]'*) ;;
    *) fail "task ls did not ask for the two teams: $(curl_calls)" ;;
  esac
}

# The mark some editors put at the start of a file is not part of the first
# key, in a UTF-8 locale or not.
space_team_reads_a_teams_file_that_starts_with_a_bom() {
  "$E" space new demo >/dev/null
  printf '\357\273\277ABC\nlab\n' > "$P/demo/teams"
  for locale in C C.UTF-8; do
    out=$(LC_ALL=$locale "$E" space team demo 2>"$TMP/err") ||
      fail "printing the teams exited non-zero in the $locale locale: $(cat "$TMP/err")"
    [ "$out" = "$(printf 'ABC\nLAB')" ] || fail "in the $locale locale printed: $out"
  done
}

# A teams file entourage cannot read stops it in a sentence. It is not taken
# for a space with no team.
space_team_says_when_the_teams_file_cannot_be_read() {
  "$E" space new demo >/dev/null
  "$E" space team demo PHY >/dev/null
  chmod 000 "$P/demo/teams"
  # As root the file can still be read, so there is nothing to test.
  if [ -r "$P/demo/teams" ]; then chmod 600 "$P/demo/teams"; return; fi
  out=$("$E" space team demo 2>&1) && fail "exited zero with a teams file it cannot read"
  chmod 600 "$P/demo/teams"
  case $out in *"cannot read $P/demo/teams"*) ;; *) fail "did not say it cannot read the file: $out" ;; esac
  case $out in *"no Linear team"*) fail "said the space has no team: $out" ;; esac
  case $out in *"line "[0-9]*) fail "gave bash's own message: $out" ;; esac
}

space_team_without_one_says_how_to_set_it() {
  "$E" space new demo >/dev/null
  out=$("$E" space team demo 2>&1) && fail "exited zero for a space with no team"
  case $out in *"entourage space team demo "*) ;; *) fail "did not say how to set it: $out" ;; esac
}

space_team_refuses_what_is_not_a_team_key() {
  "$E" space new demo >/dev/null
  for k in "A B" 12 AB-1 'A"B' 'A/B'; do
    "$E" space team demo "$k" >/dev/null 2>&1 && fail "accepted the team key '$k'"
  done
  [ ! -e "$P/demo/teams" ] || fail "wrote a team file: $(cat "$P/demo/teams")"
}

space_team_unknown_space() {
  "$E" space team nope PHY >/dev/null 2>&1 && fail "set a team on a space that does not exist"
  [ ! -e "$P/nope" ] || fail "made the space"
}

# --- the help ---------------------------------------------------------------

# It lists the five space commands, and none under the old name.
help_lists_space_commands() {
  local out sub
  out=$("$E" help) || fail "help exited non-zero"
  # No pipe: grep -q stops at its match, and under pipefail the cut pipe fails the case.
  for sub in new add open ls team; do
    grep -qE "^  entourage space $sub( |\$)" <<<"$out" || fail "help does not list: entourage space $sub"
  done
  ! grep -E '^ *entourage project( |$)' <<<"$out" >"$TMP/old" ||
    fail "help lists the old name: $(cat "$TMP/old")"
}

# --- no old name ------------------------------------------------------------

# There is no `entourage project` command: a machine starts with spaces. Each
# of the space commands, under that word, is refused as a word entourage does
# not know is, with the usage on stderr and exit 2, and makes nothing.
project_is_not_a_command() {
  local before sub code
  make_repo "$HOME/code/api"
  "$E" space new demo >/dev/null || fail "space new exited non-zero"
  rm -f "$TMP/herdr-calls.log"
  before=$(machine_snapshot)
  for sub in "new other" "add demo $HOME/code/api" "open demo" "ls" "ls --json" "team demo ABC" "team demo" ""; do
    # shellcheck disable=SC2086
    "$E" project $sub >"$TMP/out" 2>"$TMP/err" && code=0 || code=$?
    [ "$code" = 2 ] || fail "\`project $sub\` exited $code, not 2 as for a word entourage does not know"
    [ ! -s "$TMP/out" ] || fail "\`project $sub\` printed: $(cat "$TMP/out")"
    grep -q '^  entourage space new ' "$TMP/err" || fail "\`project $sub\` did not give the usage: $(cat "$TMP/err")"
    ! grep -q 'is now `space`' "$TMP/err" || fail "\`project $sub\` printed a note for an old name"
  done
  [ "$(machine_snapshot)" = "$before" ] || fail "the project word changed the machine"
  [ ! -s "$TMP/herdr-calls.log" ] || fail "the project word asked Herdr: $(cat "$TMP/herdr-calls.log")"
}

# The Entourage spaces, Cards and Steps panels get their spaces from `space
# ls --json`, under its key spaces, and the Entourage spaces panel opens and
# makes one with `space open` and `space new`. None of them runs `entourage
# project`, which is no command, or reads a key called project or projects.
the_panels_run_space() {
  local mod f want
  for mod in entourage-spaces cards steps; do
    f=$ROOT/herdr/mods/$mod/main.js
    [ -f "$f" ] || { fail "there is no herdr/mods/$mod/main.js"; continue; }
    grep -qF '["space", "ls", "--json"]' "$f" || fail "the $mod mod does not list the spaces with space ls --json"
    ! grep -nF '["project"' "$f" >"$TMP/old" || fail "the $mod mod runs entourage project: $(cat "$TMP/old")"
    grep -qE '\)\??\.spaces([^A-Za-z0-9_]|$)' "$f" || fail "the $mod mod does not read the key spaces of space ls --json"
    ! grep -nE '\.projects?([^A-Za-z0-9_]|$)' "$f" >"$TMP/old" || fail "the $mod mod reads a key called project: $(cat "$TMP/old")"
  done
  f=$ROOT/herdr/mods/entourage-spaces/main.js
  for want in '["space", "open", s.name]' '["space", "open", name]' '["space", "new", name, ...this.repos]'; do
    grep -qF -- "$want" "$f" || fail "the entourage-spaces mod does not run $want"
  done
}

# --- the words --------------------------------------------------------------

# A group of repos is a space wherever entourage speaks of one: in its help,
# its two READMEs, the skills, the prompts, the phase profiles and the
# template. Project is left for a Linear project. There is no `entourage
# project` command to name, no projects mod and no --json key called project.
# Each line that says project is read without the Linear project and the old
# names below, and a line that still says it is named. The glossary is not
# read for the word, since its entry for space says what project means.
#
# A space's folder is in spaces/ and its doc is SPACE.md, and the docs, the
# glossary too, say so. The old names, the projects/ folder and PROJECT.md,
# are named only on a line that says what a machine set up before keeps.
words_say_space() {
  local f name n
  "$E" help >"$TMP/help" || fail "help exited non-zero"
  : >"$TMP/left"
  : >"$TMP/old"
  for f in "$TMP/help" "$ROOT/README.md" "$ROOT/herdr/README.md" "$ROOT/GLOSSARY.md" \
      "$ROOT"/skills/*/SKILL.md "$ROOT"/prompts/*.md "$ROOT"/agents/*.md \
      "$ROOT/herdr/spaces/template/SPACE.md"; do
    [ -f "$f" ] || { fail "there is no $f"; continue; }
    name=${f#"$ROOT"/}
    [ "$f" != "$TMP/help" ] || name='entourage help'
    grep -n -E 'PROJECT\.md|projects/|/projects([^A-Za-z]|$)' "$f" | grep -v -i 'set up before' |
      sed "s#^#$name:#" >>"$TMP/old"
    [ "$f" != "$ROOT/GLOSSARY.md" ] || continue
    sed -E \
      -e 's/PROJECT\.md//g' \
      -e 's#[^[:space:]`"(]*/projects##g' \
      -e 's#projects/##g' \
      -e 's/Linear projects?//g' \
      "$f" | grep -n -i project | cut -d: -f1 | while IFS= read -r n; do
        printf '%s:%s: %s\n' "$name" "$n" "$(sed -n "${n}p" "$f")"
      done >>"$TMP/left"
  done
  [ ! -s "$TMP/left" ] || fail "these lines say project for a space:"$'\n'"$(cat "$TMP/left")"
  [ ! -s "$TMP/old" ] || fail "these lines name projects/ or PROJECT.md for no machine set up before:"$'\n'"$(cat "$TMP/old")"
  for f in "$TMP/help" "$ROOT/README.md" "$ROOT/herdr/README.md"; do
    name=${f#"$ROOT"/}
    [ "$f" != "$TMP/help" ] || name='entourage help'
    grep -qF 'SPACE.md' "$f" || fail "$name does not name SPACE.md"
    grep -qF '.config/entourage/spaces' "$f" || fail "$name does not say spaces are in ~/.config/entourage/spaces"
  done
  grep -qF 'SPACE.md' "$ROOT/GLOSSARY.md" || fail "GLOSSARY.md does not name SPACE.md"
}

CASES="status_is_quiet_about_just_without_spaces status_notes_a_repo_without_a_justfile status_notes_a_justfile_without_setup
  status_is_quiet_when_setup_exists status_is_quiet_for_entourages_own_justfile
  status_ignores_a_parent_justfile status_notes_an_unreadable_justfile
  status_says_once_when_just_is_missing
  space_new_creates_from_template an_older_machine_keeps_projects space_new_refuses_existing space_new_refuses_bad_name
  space_new_takes_repos space_new_makes_nothing_when_a_repo_is_bad
  space_new_trusts_its_folder space_new_without_claude_state_writes_none
  space_new_without_jq_leaves_claude_state space_new_leaves_broken_claude_state
  space_new_survives_a_temp_file_it_cannot_remove space_new_survives_a_sleep_that_fails
  space_new_is_quiet_when_a_linked_claude_state_trusts_it space_new_is_not_fooled_by_an_old_jq
  space_new_leaves_linked_claude_state space_new_leaves_claude_state_in_use
  space_new_trust_honors_claude_config_dir space_new_trusts_a_path_with_quotes
  space_new_trusts_the_real_path
  space_ls_lists space_ls_json_lists space_ls_json_starts_no_helpers_for_plain_paths
  space_add_links_repo space_add_takes_a_relative_path
  space_add_refuses_non_repo space_add_refuses_duplicates space_add_handles_spaces_in_a_path
  space_add_unknown_space a_repo_can_be_in_two_spaces stale_link_removed_real_file_kept
  space_open_makes_space space_open_selects_existing space_open_ignores_closed_spaces
  space_open_finds_the_space_by_its_terminals space_open_needs_the_app space_open_warns_missing_repo
  space_open_unknown_space status_reports_space_problems honors_entourage_home
  space_team_replaces_the_team space_team_without_one_says_how_to_set_it
  space_team_takes_several_teams space_team_prints_every_team space_team_lists_a_team_once
  space_team_keeps_the_old_teams_when_a_key_is_bad space_team_reads_a_hand_edited_file
  space_team_reads_a_teams_file_that_starts_with_a_bom space_team_says_when_the_teams_file_cannot_be_read
  space_team_refuses_what_is_not_a_team_key space_team_unknown_space
  help_lists_space_commands project_is_not_a_command the_panels_run_space words_say_space"
