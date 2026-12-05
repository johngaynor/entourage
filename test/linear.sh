# Tests for what ocnus asks of Linear. Sourced by test/run.sh. No case
# reaches Linear: a stand-in curl answers from canned files (stub_linear, in
# helpers.sh).

# What Linear answers when asked who a key belongs to.
VIEWER='{"data":{"viewer":{"id":"u-1","name":"Ada Lovelace"}}}'
# What Linear answers to a key it does not know.
REJECTED='{"errors":[{"message":"Authentication required, not authenticated","extensions":{"type":"authentication error","userError":true,"userPresentableMessage":"You need to authenticate to access this operation."}}]}'

# --- saving the key ---------------------------------------------------------

linear_key_saves_the_key() {
  stub_linear; linear_answers "$VIEWER"
  printf '%s\n' "$KEY" | "$E" linear key >/dev/null || fail "linear key exited non-zero"
  [ "$(key_in_file)" = "$KEY" ] || fail "the env file holds: $(cat "$(env_file)" 2>&1)"
}

linear_key_keeps_the_env_file_private() {
  stub_linear; linear_answers "$VIEWER"
  printf '%s\n' "$KEY" | "$E" linear key >/dev/null
  case $(ls -l "$(env_file)" 2>&1) in
    -rw-------*) ;;
    *) fail "others can read the env file: $(ls -l "$(env_file)" 2>&1)" ;;
  esac
}

# A file that was there before, readable by others, is closed to them too.
linear_key_closes_an_env_file_others_could_read() {
  stub_linear; linear_answers "$VIEWER"
  mkdir -p "$HOME/.config/ocnus"
  echo 'OCNUS_HARNESS=codex' > "$(env_file)"; chmod 644 "$(env_file)"
  printf '%s\n' "$KEY" | "$E" linear key >/dev/null
  case $(ls -l "$(env_file)" 2>&1) in
    -rw-------*) ;;
    *) fail "others can still read the env file: $(ls -l "$(env_file)" 2>&1)" ;;
  esac
}

linear_key_says_whose_key_it_is() {
  stub_linear; linear_answers "$VIEWER"
  out=$(printf '%s\n' "$KEY" | "$E" linear key) || fail "linear key exited non-zero"
  case $out in *"Ada Lovelace"*) ;; *) fail "did not name the key's owner: $out" ;; esac
}

linear_key_never_shows_the_key() {
  stub_linear; linear_answers "$VIEWER"
  out=$(printf '%s\n' "$KEY" | "$E" linear key 2>&1)
  case $out in *"$KEY"*) fail "printed the key: $out" ;; esac
  case $(curl_calls) in *"$KEY"*) fail "passed the key to curl as an argument: $(curl_calls)" ;; esac
}

# The key is checked before it is saved, so curl has to be given it: on
# stdin, where other programs on the machine cannot read it.
linear_key_gives_curl_the_key_on_stdin() {
  stub_linear; linear_answers "$VIEWER"
  printf '%s\n' "$KEY" | "$E" linear key >/dev/null
  [ "$(key_given_to_curl)" = "$KEY" ] ||
    fail "curl was not given the key on stdin: $(cat "$TMP/curl-stdin.log" 2>&1)"
}

# The file is the human's: their other lines stay, and the key has one line.
linear_key_replaces_the_old_key_and_keeps_the_other_lines() {
  stub_linear; linear_answers "$VIEWER"
  mkdir -p "$HOME/.config/ocnus"
  printf '%s\n' '# mine' 'LINEAR_API_KEY=lin_api_old' 'OCNUS_HARNESS=codex' > "$(env_file)"
  printf '%s\n' "$KEY" | "$E" linear key >/dev/null || fail "linear key exited non-zero"
  want=$(printf '%s\n' '# mine' 'OCNUS_HARNESS=codex' "LINEAR_API_KEY=$KEY")
  [ "$(cat "$(env_file)" 2>&1)" = "$want" ] || fail "the env file holds: $(cat "$(env_file)" 2>&1)"
}

# A key exported in the shell is the one ocnus uses, so saving another
# would change nothing. Say so, or the human is left wondering.
linear_key_says_when_an_exported_key_is_used_instead() {
  stub_linear; linear_answers "$VIEWER"
  out=$(printf '%s\n' "$KEY" | LINEAR_API_KEY=lin_api_FromTheShell "$E" linear key 2>&1) ||
    fail "linear key exited non-zero"
  case $out in *"LINEAR_API_KEY"*environment*) ;; *) fail "did not say the exported key is the one used: $out" ;; esac
  case $out in *lin_api_FromTheShell*) fail "printed the exported key: $out" ;; esac
}

linear_key_refuses_a_key_linear_rejects() {
  stub_linear; linear_answers "$REJECTED"; linear_status 401
  out=$(printf '%s\n' "$KEY" | "$E" linear key 2>&1) && fail "exited zero for a rejected key"
  case $out in *rejected*) ;; *) fail "did not say Linear rejected the key: $out" ;; esac
  case $out in *"$KEY"*) fail "printed the key: $out" ;; esac
  [ ! -e "$(env_file)" ] || fail "saved a rejected key: $(cat "$(env_file)")"
}

linear_key_keeps_the_old_key_when_the_new_one_is_rejected() {
  stub_linear; linear_answers "$REJECTED"; linear_status 401
  saved_key lin_api_old
  printf '%s\n' "$KEY" | "$E" linear key >/dev/null 2>&1 && fail "exited zero for a rejected key"
  [ "$(key_in_file)" = lin_api_old ] || fail "the env file holds: $(cat "$(env_file)" 2>&1)"
}

linear_key_saves_nothing_when_linear_is_out_of_reach() {
  stub_linear; echo 6 > "$TMP/linear/exit"
  out=$(printf '%s\n' "$KEY" | "$E" linear key 2>&1) && fail "exited zero with Linear out of reach"
  case $out in *"reach"*) ;; *) fail "did not say Linear could not be reached: $out" ;; esac
  [ ! -e "$(env_file)" ] || fail "saved a key it could not check: $(cat "$(env_file)")"
}

linear_key_refuses_what_is_not_a_key() {
  stub_linear; linear_answers "$VIEWER"
  for k in '' 'two words' 'quote"d' 'back\slash'; do
    printf '%s\n' "$k" | "$E" linear key >/dev/null 2>&1 && fail "accepted the key '$k'"
  done
  [ "$(curl_count)" = 0 ] || fail "asked Linear about something that is not a key: $(curl_calls)"
  [ ! -e "$(env_file)" ] || fail "saved something that is not a key: $(cat "$(env_file)")"
}

# Every command that asks Linear needs curl and jq, and stops in a sentence
# that names the one missing (linear_tools). Each row is the tool, then the
# command and its arguments; each command is given the key on stdin.
linear_commands_say_which_tool_is_missing() {
  local path=$PATH row tool cmd out
  listed_demo
  for row in 'jq linear key' 'jq linear section ABC-122 Plan' 'curl linear key' 'curl task ls demo'; do
    tool=${row%% *} cmd=${row#* }
    export PATH=$path
    stub_linear; linear_answers "$VIEWER"
    rm -rf "$TMP/no$tool"
    hide_cmd "$tool"
    # shellcheck disable=SC2086
    out=$(printf '%s\n' "$KEY" | "$E" $cmd 2>&1) && fail "$cmd exited zero without $tool"
    case $out in *"$tool is not installed"*) ;; *) fail "$cmd did not say $tool is missing: $out" ;; esac
    case $out in *"command not found"*) fail "$cmd gave bash's own message: $out" ;; esac
  done
  export PATH=$path
}

# A linked env file is often kept in a dotfiles repo. Replacing the link
# would cut it loose, and writing through it would put the key in that repo,
# so it is left alone, as Claude Code's own file is.
linear_key_leaves_a_linked_env_file_alone() {
  stub_linear; linear_answers "$VIEWER"
  mkdir -p "$HOME/.config/ocnus" "$TMP/dotfiles"
  echo 'OCNUS_HARNESS=codex' > "$TMP/dotfiles/env"
  ln -s "$TMP/dotfiles/env" "$(env_file)"
  out=$(printf '%s\n' "$KEY" | "$E" linear key 2>&1) && fail "exited zero for a linked env file"
  is_link_to "$(env_file)" "$TMP/dotfiles/env" || fail "the link was replaced"
  [ "$(cat "$TMP/dotfiles/env")" = 'OCNUS_HARNESS=codex' ] ||
    fail "the file it links to holds: $(cat "$TMP/dotfiles/env")"
  case $out in *link*) ;; *) fail "did not say the env file is a link: $out" ;; esac
  case $out in *"$KEY"*) fail "printed the key: $out" ;; esac
  [ "$(curl_count)" = 0 ] || fail "asked Linear before refusing: $(curl_calls)"
}

# A key that cannot be written is not said to be saved, and the old file stays.
linear_key_says_when_the_env_file_cannot_be_written() {
  stub_linear; linear_answers "$VIEWER"
  saved_key lin_api_old
  chmod 500 "$HOME/.config/ocnus"
  # As root the folder can still be written, so there is nothing to test.
  if [ -w "$HOME/.config/ocnus" ]; then chmod 700 "$HOME/.config/ocnus"; return; fi
  out=$(printf '%s\n' "$KEY" | "$E" linear key 2>&1) && fail "exited zero with an env file it could not write"
  chmod 700 "$HOME/.config/ocnus"
  case $out in *"could not write"*) ;; *) fail "did not say the file could not be written: $out" ;; esac
  case $out in *Saved*) fail "said the key was saved: $out" ;; esac
  case $out in *"$KEY"*) fail "printed the key: $out" ;; esac
  [ "$(key_in_file)" = lin_api_old ] || fail "the env file holds: $(cat "$(env_file)" 2>&1)"
  for f in "$(env_file)".*; do [ ! -e "$f" ] || fail "left behind: $f"; done
}

# linear key leaves one key line, whichever way the old one was written.
linear_key_replaces_a_key_line_written_with_spaces() {
  stub_linear; linear_answers "$VIEWER"
  mkdir -p "$HOME/.config/ocnus"
  printf '%s\n' 'LINEAR_API_KEY = lin_api_old' 'OCNUS_HARNESS=codex' > "$(env_file)"
  printf '%s\n' "$KEY" | "$E" linear key >/dev/null 2>&1 || fail "linear key exited non-zero"
  want=$(printf '%s\n' 'OCNUS_HARNESS=codex' "LINEAR_API_KEY=$KEY")
  [ "$(cat "$(env_file)" 2>&1)" = "$want" ] || fail "the env file holds: $(cat "$(env_file)" 2>&1)"
}

# A key line that starts with the mark some editors put at the start of a file
# is read as the key, so it is replaced too. macOS grep, in a UTF-8 locale,
# misses that mark in a file with a NUL byte in it, so this file has one. grep
# calls such a file binary, and then prints a note in place of its lines: none
# of the file's other lines may be lost for that, nor the note written in.
linear_key_replaces_a_key_line_that_starts_with_a_bom() {
  stub_linear; linear_answers "$VIEWER"
  mkdir -p "$HOME/.config/ocnus"
  for locale in C C.UTF-8; do
    printf '\357\273\277LINEAR_API_KEY=lin_api_old\n# a\000b\nOCNUS_HARNESS=codex\n' > "$(env_file)"
    printf '%s\n' "$KEY" | LC_ALL=$locale "$E" linear key >/dev/null 2>&1 ||
      fail "linear key exited non-zero in the $locale locale"
    ! grep -a -q lin_api_old "$(env_file)" || fail "kept the old key in the $locale locale: $(cat -v "$(env_file)")"
    grep -a -q -x 'OCNUS_HARNESS=codex' "$(env_file)" || fail "lost a line in the $locale locale: $(cat -v "$(env_file)")"
    ! grep -a -q 'Binary file' "$(env_file)" ||
      fail "wrote grep's note into the file in the $locale locale: $(cat -v "$(env_file)")"
    [ "$(key_in_file)" = "$KEY" ] || fail "in the $locale locale the env file holds: $(cat -v "$(env_file)")"
  done
}

# GNU Stow links a whole folder into a dotfiles repo when it can, so the env
# file can be a plain file in a git repo, reached through a linked folder. A
# key written there could be committed and pushed, so none is written.
linear_key_keeps_the_key_out_of_a_git_repo() {
  stub_linear; linear_answers "$VIEWER"
  mkdir -p "$TMP/dotfiles/ocnus"
  git init -q -b main "$TMP/dotfiles"
  echo 'OCNUS_HARNESS=codex' > "$TMP/dotfiles/ocnus/.env"
  ln -s "$TMP/dotfiles/ocnus" "$HOME/.config/ocnus"
  out=$(printf '%s\n' "$KEY" | "$E" linear key 2>&1) && fail "exited zero for a folder in a git repo"
  [ "$(cat "$TMP/dotfiles/ocnus/.env")" = 'OCNUS_HARNESS=codex' ] ||
    fail "the file in the repo holds: $(cat "$TMP/dotfiles/ocnus/.env")"
  case $out in *"$TMP/dotfiles"*) ;; *) fail "did not name the repo: $out" ;; esac
  case $out in *"LINEAR_API_KEY=<your key>"*) ;; *) fail "did not say how to add the line by hand: $out" ;; esac
  case $out in *"$KEY"*) fail "printed the key: $out" ;; esac
  [ "$(curl_count)" = 0 ] || fail "asked Linear before refusing: $(curl_calls)"
}

# ocnus's folder may not be made yet. Made inside a linked folder, it
# would be in the repo that folder is in.
linear_key_keeps_the_key_out_of_a_git_repo_it_would_make_its_folder_in() {
  stub_linear; linear_answers "$VIEWER"
  mkdir -p "$TMP/dotfiles/config"
  git init -q -b main "$TMP/dotfiles"
  ln -s "$TMP/dotfiles/config" "$HOME/dots"
  out=$(printf '%s\n' "$KEY" | OCNUS_HOME=$HOME/dots/ocnus "$E" linear key 2>&1) &&
    fail "exited zero for a folder it would make in a git repo"
  [ ! -e "$TMP/dotfiles/config/ocnus" ] ||
    fail "made the folder in the repo: $(ls -A "$TMP/dotfiles/config/ocnus")"
  case $out in *"$TMP/dotfiles"*) ;; *) fail "did not name the repo: $out" ;; esac
  [ "$(curl_count)" = 0 ] || fail "asked Linear before refusing: $(curl_calls)"
}

# A folder where the env file should be is not the file. The key would be
# moved into it, and said to be saved.
linear_key_writes_nothing_into_a_folder_where_the_env_file_should_be() {
  stub_linear; linear_answers "$VIEWER"
  mkdir -p "$(env_file)"; chmod 755 "$(env_file)"
  out=$(printf '%s\n' "$KEY" | "$E" linear key 2>&1) && fail "exited zero for a folder where the env file should be"
  case $(ls -ld "$(env_file)") in
    drwxr-xr-x*) ;;
    *) fail "changed the folder's permissions: $(ls -ld "$(env_file)")" ;;
  esac
  # So that the folder can be looked in, and cleared away after the case.
  chmod 755 "$(env_file)"
  case $out in *Saved*) fail "said the key was saved: $out" ;; esac
  [ -z "$(ls -A "$(env_file)")" ] || fail "wrote into the folder: $(ls -A "$(env_file)")"
  [ "$(curl_count)" = 0 ] || fail "asked Linear before refusing: $(curl_calls)"
}

# jq 1.6 exits zero for -e when it is given no JSON at all (old_jq, in
# helpers.sh). What jq prints decides, so an answer that names nobody is
# still not Linear's word on the key, an empty one included.
linear_key_refuses_an_answer_that_names_no_user_with_an_old_jq() {
  stub_linear; old_jq
  for answer in '' '{"data":null}' '{"data":{"viewer":null}}' '{"data":{}}' '{"data":"hello"}'; do
    linear_answers "$answer"
    printf '%s\n' "$KEY" | "$E" linear key >/dev/null 2>&1 && fail "saved the key on the answer: '$answer'"
  done
  [ ! -e "$(env_file)" ] || fail "saved the key: $(cat "$(env_file)")"
}

# --- listing a space's open cards -------------------------------------------

# The space "demo" on a machine with a key saved. Its Linear teams are the
# ones named, or ABC.
listed_demo() {
  "$E" space new demo >/dev/null
  "$E" space team demo "${@:-ABC}" >/dev/null
  saved_key
  stub_linear
}

# One team's open statuses, out of order as Linear may give them, and three
# cards, newest change first.
ONE_TEAM='{"data":{
  "teams":{"nodes":[{"key":"ABC"}]},
  "workflowStates":{"nodes":[
    {"name":"In Progress","type":"started","position":2,"team":{"key":"ABC"}},
    {"name":"Backlog","type":"backlog","position":0,"team":{"key":"ABC"}},
    {"name":"In Review","type":"started","position":3,"team":{"key":"ABC"}},
    {"name":"Ready for Dev","type":"unstarted","position":1,"team":{"key":"ABC"}},
    {"name":"Triage","type":"triage","position":0,"team":{"key":"ABC"}}]},
  "issues":{"nodes":[
    {"identifier":"ABC-3","title":"Third card","url":"https://linear.app/x/issue/ABC-3/third-card","updatedAt":"2024-03-01T00:00:00.000Z","state":{"name":"In Review","type":"started"}},
    {"identifier":"ABC-1","title":"First card","url":"https://linear.app/x/issue/ABC-1/first-card","updatedAt":"2024-02-01T00:00:00.000Z","state":{"name":"Backlog","type":"backlog"}},
    {"identifier":"ABC-2","title":"Second \"quoted\" card","url":"https://linear.app/x/issue/ABC-2/second-card","updatedAt":"2024-01-01T00:00:00.000Z","state":{"name":"In Progress","type":"started"}}],
    "pageInfo":{"hasNextPage":false,"endCursor":null}}}}'

task_ls_lists_cards_under_their_status() {
  listed_demo; linear_answers "$ONE_TEAM"
  out=$("$E" task ls demo) || fail "task ls exited non-zero"
  want='Triage (0)
Backlog (1)
  ABC-1  First card
Ready for Dev (0)
In Progress (1)
  ABC-2  Second "quoted" card
In Review (1)
  ABC-3  Third card'
  [ "$out" = "$want" ] || fail "listed: $out"
}

task_ls_json_is_one_line_a_program_can_read() {
  listed_demo; linear_answers "$ONE_TEAM"
  out=$("$E" task ls demo --json) || fail "task ls --json exited non-zero"
  [ "$(printf '%s\n' "$out" | grep -c '')" = 1 ] || fail "the JSON is not one line: $out"
  # The whole document, keys in order: a program reads it, and a key the
  # contract does not have must not slip in. Each card's ID, title and URL
  # come first, as they always have. What --json says of a card comes after
  # them, which for these cards, with no parent and no card related to them,
  # is that they have neither. SLICED_WANT pins a card that has both.
  local none='"parent":null,"place":null,"blockedBy":[],"blockersCut":false,"held":false,"waitsOn":[]'
  want='{"space":"demo","teams":["ABC"],"statuses":[{"name":"Triage","type":"triage","cards":[]},{"name":"Backlog","type":"backlog","cards":[{"id":"ABC-1","title":"First card","url":"https://linear.app/x/issue/ABC-1/first-card",'"$none"'}]},{"name":"Ready for Dev","type":"unstarted","cards":[]},{"name":"In Progress","type":"started","cards":[{"id":"ABC-2","title":"Second \"quoted\" card","url":"https://linear.app/x/issue/ABC-2/second-card",'"$none"'}]},{"name":"In Review","type":"started","cards":[{"id":"ABC-3","title":"Third card","url":"https://linear.app/x/issue/ABC-3/third-card",'"$none"'}]}]}'
  [ "$out" = "$want" ] || fail "the JSON is: $out"
  # With no parent to count under and no relation to read, the list is all
  # Linear is asked for.
  [ "$(curl_count)" = 1 ] || fail "asked Linear $(curl_count) times, not once: $(curl_calls)"
}

# Done, cancelled and duplicate cards are never asked for.
task_ls_asks_only_for_open_cards() {
  listed_demo; linear_answers "$ONE_TEAM"
  "$E" task ls demo >/dev/null || fail "task ls exited non-zero"
  case $(curl_calls) in
    *'"types":["triage","backlog","unstarted","started"]'*) ;;
    *) fail "did not ask for the four open kinds of status: $(curl_calls)" ;;
  esac
}

task_ls_asks_for_every_team_of_the_space() {
  listed_demo ABC XYZ
  linear_answers '{"data":{"teams":{"nodes":[{"key":"XYZ"},{"key":"ABC"}]},"workflowStates":{"nodes":[]},"issues":{"nodes":[],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}'
  "$E" task ls demo >/dev/null || fail "task ls exited non-zero"
  case $(curl_calls) in
    *'"teams":["ABC","XYZ"]'*) ;;
    *) fail "did not ask for both teams: $(curl_calls)" ;;
  esac
}

# Two teams that both have a Backlog show one Backlog, holding both teams' cards.
task_ls_puts_a_status_two_teams_share_in_one_group() {
  listed_demo ABC XYZ
  linear_answers '{"data":{
    "teams":{"nodes":[{"key":"ABC"},{"key":"XYZ"}]},
    "workflowStates":{"nodes":[
      {"name":"Backlog","type":"backlog","position":0,"team":{"key":"ABC"}},
      {"name":"Todo","type":"unstarted","position":1,"team":{"key":"XYZ"}},
      {"name":"Backlog","type":"backlog","position":0,"team":{"key":"XYZ"}}]},
    "issues":{"nodes":[
      {"identifier":"ABC-1","title":"First card","url":"https://linear.app/x/issue/ABC-1","state":{"name":"Backlog","type":"backlog"}},
      {"identifier":"XYZ-8","title":"Eighth card","url":"https://linear.app/x/issue/XYZ-8","state":{"name":"Todo","type":"unstarted"}},
      {"identifier":"XYZ-7","title":"Seventh card","url":"https://linear.app/x/issue/XYZ-7","state":{"name":"Backlog","type":"backlog"}}],
      "pageInfo":{"hasNextPage":false,"endCursor":null}}}}'
  out=$("$E" task ls demo) || fail "task ls exited non-zero"
  want='Backlog (2)
  ABC-1  First card
  XYZ-7  Seventh card
Todo (1)
  XYZ-8  Eighth card'
  [ "$out" = "$want" ] || fail "listed: $out"
}

# A status is one group across teams only when its name and its type are both
# the same. A Todo that is unstarted in one team and backlog in another is two.
task_ls_keeps_statuses_of_one_name_and_two_types_apart() {
  listed_demo ABC XYZ
  linear_answers '{"data":{
    "teams":{"nodes":[{"key":"ABC"},{"key":"XYZ"}]},
    "workflowStates":{"nodes":[
      {"name":"Todo","type":"unstarted","position":1,"team":{"key":"ABC"}},
      {"name":"Todo","type":"backlog","position":0,"team":{"key":"XYZ"}}]},
    "issues":{"nodes":[
      {"identifier":"ABC-1","title":"First card","url":"u1","state":{"name":"Todo","type":"unstarted"}},
      {"identifier":"XYZ-7","title":"Seventh card","url":"u7","state":{"name":"Todo","type":"backlog"}}],
      "pageInfo":{"hasNextPage":false,"endCursor":null}}}}'
  out=$("$E" task ls demo) || fail "task ls exited non-zero"
  want='Todo (1)
  XYZ-7  Seventh card
Todo (1)
  ABC-1  First card'
  [ "$out" = "$want" ] || fail "listed: $out"
}

# Linear hands cards over a page at a time.
task_ls_fetches_every_page() {
  listed_demo
  states='"teams":{"nodes":[{"key":"ABC"}]},"workflowStates":{"nodes":[{"name":"Backlog","type":"backlog","position":0,"team":{"key":"ABC"}}]}'
  linear_answers \
    "{\"data\":{$states,\"issues\":{\"nodes\":[{\"identifier\":\"ABC-1\",\"title\":\"First card\",\"url\":\"u1\",\"state\":{\"name\":\"Backlog\",\"type\":\"backlog\"}}],\"pageInfo\":{\"hasNextPage\":true,\"endCursor\":\"cursor-1\"}}}}" \
    "{\"data\":{$states,\"issues\":{\"nodes\":[{\"identifier\":\"ABC-2\",\"title\":\"Second card\",\"url\":\"u2\",\"state\":{\"name\":\"Backlog\",\"type\":\"backlog\"}}],\"pageInfo\":{\"hasNextPage\":false,\"endCursor\":null}}}}"
  out=$("$E" task ls demo) || fail "task ls exited non-zero"
  want='Backlog (2)
  ABC-1  First card
  ABC-2  Second card'
  [ "$out" = "$want" ] || fail "listed: $out"
  [ "$(curl_count)" = 2 ] || fail "asked Linear $(curl_count) times, not twice"
  case $(curl_calls | tail -n 1) in
    *'"after":"cursor-1"'*) ;;
    *) fail "the second question did not start where the first page ended: $(curl_calls | tail -n 1)" ;;
  esac
}

task_ls_without_a_key_says_how_to_save_one() {
  listed_demo; rm "$(env_file)"
  out=$("$E" task ls demo 2>&1) && fail "exited zero with no key saved"
  case $out in *"ocnus linear key"*) ;; *) fail "did not say how to save a key: $out" ;; esac
  [ "$(curl_count)" = 0 ] || fail "asked Linear with no key: $(curl_calls)"
}

# Linear also answers 400 to a key it does not know, and marks the error.
task_ls_knows_a_rejected_key_by_its_error() {
  listed_demo; linear_answers "$REJECTED"; linear_status 400
  out=$("$E" task ls demo 2>&1) && fail "exited zero with a rejected key"
  case $out in *rejected*) ;; *) fail "did not say Linear rejected the key: $out" ;; esac
}

task_ls_when_linear_is_out_of_reach_says_so() {
  listed_demo; echo 6 > "$TMP/linear/exit"
  out=$("$E" task ls demo 2>&1) && fail "exited zero with Linear out of reach"
  case $out in *reach*) ;; *) fail "did not say Linear could not be reached: $out" ;; esac
  case $out in *"$KEY"*) fail "printed the key: $out" ;; esac
}

task_ls_without_a_team_says_how_to_set_it() {
  listed_demo; rm "$P/demo/teams"
  out=$("$E" task ls demo 2>&1) && fail "exited zero for a space with no team"
  case $out in *"ocnus space team demo "*) ;; *) fail "did not say how to set the team: $out" ;; esac
  [ "$(curl_count)" = 0 ] || fail "asked Linear with no team to ask about: $(curl_calls)"
}

task_ls_names_a_team_linear_does_not_have() {
  listed_demo ABC XYZ
  linear_answers '{"data":{"teams":{"nodes":[{"key":"ABC"}]},"workflowStates":{"nodes":[]},"issues":{"nodes":[],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}'
  out=$("$E" task ls demo 2>&1) && fail "exited zero for a team Linear does not have"
  case $out in *XYZ*) ;; *) fail "did not name the missing team: $out" ;; esac
}

task_ls_says_what_linear_said_was_wrong() {
  listed_demo; linear_answers '{"errors":[{"message":"Query too complex","extensions":{"type":"invalid input"}}]}'
  out=$("$E" task ls demo 2>&1) && fail "exited zero for an error from Linear"
  case $out in *"Query too complex"*) ;; *) fail "did not pass on what Linear said: $out" ;; esac
}

# A program reading --json must get JSON or nothing.
task_ls_json_prints_nothing_when_it_fails() {
  listed_demo; rm "$(env_file)"
  out=$("$E" task ls demo --json 2>/dev/null) && fail "exited zero with no key saved"
  [ -z "$out" ] || fail "printed on stdout: $out"
}

task_ls_unknown_space() {
  stub_linear; saved_key
  "$E" task ls nope >/dev/null 2>&1 && fail "listed a space that does not exist"
  [ "$(curl_count)" = 0 ] || fail "asked Linear about a space that does not exist: $(curl_calls)"
}

task_ls_refuses_an_unknown_option() {
  listed_demo; linear_answers "$ONE_TEAM"
  "$E" task ls demo --yaml >/dev/null 2>&1 && fail "accepted --yaml"
  [ "$(curl_count)" = 0 ] || fail "asked Linear before refusing the option: $(curl_calls)"
}

# What Linear says is passed on, but never the key inside it.
task_ls_never_shows_the_key_in_what_linear_said() {
  listed_demo
  linear_answers "{\"errors\":[{\"message\":\"Bad header: Authorization: $KEY\",\"extensions\":{\"type\":\"invalid input\"}}]}"
  out=$("$E" task ls demo 2>&1) && fail "exited zero for an error from Linear"
  case $out in *"$KEY"*) fail "printed the key: $out" ;; esac
  case $out in *"Bad header: Authorization: <the key>"*) ;; *) fail "did not pass on what Linear said: $out" ;; esac
}

# A 401 is about the key, whatever comes with it: Linear's own answer for a
# key it does not know, or a word that says nothing more, which only the
# status can tell from any other failure. The key is never shown, and never
# given to curl as an argument.
task_ls_takes_a_401_as_a_rejected_key() {
  local answer
  listed_demo; linear_status 401
  for answer in 'Unauthorized' "$REJECTED"; do
    linear_answers "$answer"
    out=$("$E" task ls demo 2>&1) && fail "exited zero for HTTP 401 with the answer: $answer"
    case $out in *rejected*) ;; *) fail "did not say Linear rejected the key for the answer '$answer': $out" ;; esac
    case $out in *"$KEY"*) fail "printed the key: $out" ;; esac
  done
  case $(curl_calls) in *"$KEY"*) fail "passed the key to curl as an argument: $(curl_calls)" ;; esac
}

# A 403 that is Linear's own answer is about the key, even when its error
# names no authentication: Linear says Forbidden and nothing more.
task_ls_takes_linears_own_403_as_a_rejected_key() {
  listed_demo; linear_answers '{"errors":[{"message":"Forbidden"}]}'; linear_status 403
  out=$("$E" task ls demo 2>&1) && fail "exited zero for HTTP 403"
  case $out in *rejected*) ;; *) fail "did not say Linear rejected the key: $out" ;; esac
}

# A 403 page from a proxy or a firewall is not, and a new key would not help.
task_ls_does_not_blame_the_key_for_a_page_from_the_network() {
  listed_demo
  linear_answers '<html><head><title>403 Forbidden</title></head><body>Blocked</body></html>'
  linear_status 403
  out=$("$E" task ls demo 2>&1) && fail "exited zero for a page from the network"
  case $out in *rejected* | *"new one"*) fail "blamed the key: $out" ;; esac
  case $out in *403*) ;; *) fail "did not give the HTTP status: $out" ;; esac
}

# jq 1.6 takes an empty 403 for one of Linear's own answers, which would
# blame the key for what a proxy or a firewall sent.
task_ls_does_not_blame_the_key_for_an_empty_403_with_an_old_jq() {
  listed_demo; old_jq
  linear_answers ''; linear_status 403
  out=$("$E" task ls demo 2>&1) && fail "exited zero for an empty 403"
  case $out in *rejected* | *"new one"*) fail "blamed the key: $out" ;; esac
  case $out in *403*) ;; *) fail "did not give the HTTP status: $out" ;; esac
}

# curl reads ~/.curlrc unless its first argument says not to, and a line there
# such as --fail or --include changes what ocnus reads back. The stand-in
# cannot show curl's own behaviour, so this checks the argument it needs.
task_ls_keeps_curl_from_reading_the_humans_curlrc() {
  listed_demo; linear_answers "$ONE_TEAM"
  "$E" task ls demo >/dev/null || fail "task ls exited non-zero"
  case $(curl_calls | head -n 1) in
    '--disable '*) ;;
    *) fail "curl's first argument is not --disable: $(curl_calls | head -n 1)" ;;
  esac
}

# Should Linear send a closed status and its card anyway, neither is listed.
task_ls_never_lists_a_closed_status() {
  listed_demo
  linear_answers '{"data":{"teams":{"nodes":[{"key":"ABC"}]},"workflowStates":{"nodes":[
    {"name":"Done","type":"completed","position":0,"team":{"key":"ABC"}},
    {"name":"Backlog","type":"backlog","position":0,"team":{"key":"ABC"}}]},
    "issues":{"nodes":[
      {"identifier":"ABC-9","title":"Done card","url":"u9","state":{"name":"Done","type":"completed","position":0}},
      {"identifier":"ABC-1","title":"First card","url":"u1","state":{"name":"Backlog","type":"backlog","position":0}}],
    "pageInfo":{"hasNextPage":false,"endCursor":null}}}}'
  out=$("$E" task ls demo) || fail "task ls exited non-zero"
  want='Backlog (1)
  ABC-1  First card'
  [ "$out" = "$want" ] || fail "listed: $out"
}

# One team's Backlog, as the first page of an answer names it.
BACKLOG_ONLY='"teams":{"nodes":[{"key":"ABC"}]},"workflowStates":{"nodes":[{"name":"Backlog","type":"backlog","position":0,"team":{"key":"ABC"}}]}'
# One page of cards: the cards, then whether there are more and where they start.
cards_page() {
  printf '{"data":{%s,"issues":{"nodes":[%s],"pageInfo":{"hasNextPage":%s,"endCursor":%s}}}}' \
    "$BACKLOG_ONLY" "$1" "$2" "$3"
}
backlog_card() {
  printf '{"identifier":"%s","title":"%s","url":"u","state":{"name":"Backlog","type":"backlog","position":0}}' "$1" "$2"
}
# A card in the Backlog that was last changed at $3.
changed_card() {
  printf '{"identifier":"%s","title":"%s","url":"u","updatedAt":"%s","state":{"name":"Backlog","type":"backlog","position":0}}' "$1" "$2" "$3"
}

# With --json, task ls asks Linear up to two more questions once it has the
# list, which the stand-in answers in the order they are asked: the
# sub-issues of the parents the cards name, then the blockers of the cards
# that have a relation and of the parents of not-started cards. These build
# the three answers. Every card in them is titled "Card <ID>", and Linear's
# own id for it is "id-<ID>".

# One page of the list's answer for team ABC, with Lab's open statuses: the
# cards $1, a JSON list of listed_card's, then whether there are more and
# where they start, as for cards_page.
detail_page() {
  jq -cn --argjson cards "$1" --argjson more "${2:-false}" --argjson cursor "${3:-null}" \
    --argjson states "$LAB_STATUSES" '
    {data: {teams: {nodes: [{key: "ABC"}]},
      workflowStates: {nodes: [$states[] | select(.type != "completed" and .type != "canceled")
        | {name, type, position, team: {key: "ABC"}}]},
      issues: {nodes: $cards, pageInfo: {hasNextPage: $more, endCursor: $cursor}}}}'
}
# A card as the list's question names it: the card $1, in Lab's status named
# $2, and a sub-issue of the card $3, or of none when $3 is empty. $4, when
# it is related, says Linear has a card related to it, which may block it.
listed_card() {
  jq -cn --arg card "$1" --arg now "$2" --arg parent "${3:-}" --arg related "${4:-}" \
    --argjson states "$LAB_STATUSES" '
    {id: ("id-" + $card), identifier: $card, title: ("Card " + $card),
     url: ("https://linear.app/x/issue/" + $card), updatedAt: "2024-01-01T00:00:00.000Z",
     state: ($states[] | select(.name == $now) | {name, type, position}),
     parent: (if $parent == "" then null
       else {id: ("id-" + $parent), identifier: $parent, title: ("Card " + $parent)} end),
     inverseRelations: {nodes: (if $related == "related" then [{id: "relation-1"}] else [] end)}}'
}
# A sub-issue as the sub-issues' question names it: the card $1, a sub-issue
# of the card $2, in Lab's status named $3, and made at $4.
sub_issue() {
  jq -cn --arg card "$1" --arg parent "$2" --arg now "$3" --arg at "$4" --argjson states "$LAB_STATUSES" \
    '{identifier: $card, createdAt: $at, state: ($states[] | select(.name == $now) | {type}),
      parent: {id: ("id-" + $parent)}}'
}
# One page of the answer to the sub-issues' question: the sub-issues $1, a
# JSON list of sub_issue's, then whether there are more and where they start.
subs_page() {
  jq -cn --argjson subs "$1" --argjson more "${2:-false}" --argjson cursor "${3:-null}" \
    '{data: {issues: {nodes: $subs, pageInfo: {hasNextPage: $more, endCursor: $cursor}}}}'
}
# A card as the blockers' question answers for it: the card $1, blocked by
# the cards $2, given with their statuses as for blocked_card_answer, like
# {"ABC-121":"In Progress","ABC-120":"Done"}. $3, when it is cut, says Linear
# has more of the card's relations than it sent. Each card is also related to
# ABC-999, which is not done, as a card that does not block it.
blocked_node() {
  local none='{}'
  jq -cn --arg card "$1" --argjson by "${2:-$none}" --arg cut "${3:-}" --argjson states "$LAB_STATUSES" '
    def other($id; $now): {identifier: $id, title: ("Card " + $id),
      state: ($states[] | select(.name == $now) | {name, type})};
    {id: ("id-" + $card),
     inverseRelations: {nodes: ([{type: "related", issue: other("ABC-999"; "Todo")}]
         + [$by | to_entries[] | {type: "blocks", issue: other(.key; .value)}]),
       pageInfo: {hasNextPage: ($cut == "cut")}}}'
}
# The answer to the blockers' question: the cards $1, a JSON list of
# blocked_node's.
blockers_answer() { jq -cn --argjson cards "$1" '{data: {issues: {nodes: $cards}}}'; }

# A blocker as task ls --json gives it: the card $1, in Lab's status named $2.
blocker_json() {
  jq -cn --arg id "$1" --arg now "$2" --argjson states "$LAB_STATUSES" \
    '{id: $id, title: ("Card " + $id), status: ($states[] | select(.name == $now) | {name, type})}'
}
# What task ls --json, whose output is $1, says of the card $2, as one line
# of JSON: the whole of it, or what the jq filter $3 gives of it.
card_in() {
  printf '%s' "$1" | jq -c --arg id "$2" "[.statuses[].cards[] | select(.id == \$id)] | first | ${3:-.}" 2>&1
}
# Whether it says the card $2 is held, and the IDs of the cards it waits on.
held_in() { card_in "$1" "$2" '{held, waitsOn: [.waitsOn[].id]}'; }
# The variables of the Nth question to Linear, as one line of JSON.
sent_vars() { sent_body "$1" | jq -c '.variables' 2>&1; }

# Linear pages through cards in the order it is asked for, each page starting
# from a cursor. An edit changes a card's updatedAt, which would move it onto a
# page already fetched and out of the list. When a card was made never changes.
task_ls_asks_for_cards_in_an_order_an_edit_cannot_change() {
  listed_demo; linear_answers "$ONE_TEAM"
  "$E" task ls demo >/dev/null || fail "task ls exited non-zero"
  case $(curl_calls) in
    *'orderBy: createdAt'*) ;;
    *) fail "did not ask for the cards in the order they were made: $(curl_calls)" ;;
  esac
}

# Within a status the card changed last comes first, whichever page it is on.
task_ls_lists_the_most_recently_changed_card_first() {
  listed_demo
  linear_answers \
    "$(cards_page "$(changed_card ABC-3 'Third card' 2024-01-01T00:00:00.000Z),$(changed_card ABC-2 'Second card' 2024-03-01T00:00:00.000Z)" true '"cursor-1"')" \
    "$(cards_page "$(changed_card ABC-1 'First card' 2024-04-01T00:00:00.000Z)" false null)"
  out=$("$E" task ls demo) || fail "task ls exited non-zero"
  want='Backlog (3)
  ABC-1  First card
  ABC-2  Second card
  ABC-3  Third card'
  [ "$out" = "$want" ] || fail "listed: $out"
}

# A card may be in a status the first page did not name, such as one made
# while the list was being fetched. It is listed, under that status.
task_ls_lists_a_card_in_a_status_the_first_page_did_not_name() {
  listed_demo
  linear_answers \
    "$(cards_page "$(backlog_card ABC-1 'First card')" true '"cursor-1"')" \
    "$(cards_page '{"identifier":"ABC-2","title":"Second card","url":"u","state":{"name":"Doing","type":"started","position":1}}' false null)"
  out=$("$E" task ls demo) || fail "task ls exited non-zero"
  want='Backlog (1)
  ABC-1  First card
Doing (1)
  ABC-2  Second card'
  [ "$out" = "$want" ] || fail "listed: $out"
}

# Linear saying there are more cards but not where they start is not the end
# of the list. Listing what came would pass a part for the whole.
task_ls_fails_when_linear_has_more_cards_and_no_cursor() {
  listed_demo
  linear_answers \
    "$(cards_page "$(backlog_card ABC-1 'First card')" true null)" \
    "$(cards_page "$(backlog_card ABC-2 'Second card')" false null)"
  out=$("$E" task ls demo --json 2>/dev/null) && fail "exited zero with the rest of the cards missing"
  [ -z "$out" ] || fail "printed on stdout: $out"
  [ "$(curl_count)" = 1 ] || fail "asked Linear $(curl_count) times, not once"
}

# A card that moves while the pages are fetched can come on two of them.
task_ls_lists_a_card_on_two_pages_once() {
  listed_demo
  linear_answers \
    "$(cards_page "$(backlog_card ABC-1 'First card')" true '"cursor-1"')" \
    "$(cards_page "$(backlog_card ABC-1 'First card'),$(backlog_card ABC-2 'Second card')" false null)"
  out=$("$E" task ls demo) || fail "task ls exited non-zero"
  want='Backlog (2)
  ABC-1  First card
  ABC-2  Second card'
  [ "$out" = "$want" ] || fail "listed: $out"
}

# Card titles are anyone's text. A newline in one must not forge a row, and an
# escape sequence must not reach the terminal. The JSON keeps them as they are.
task_ls_keeps_control_characters_out_of_the_list() {
  listed_demo
  linear_answers "$(cards_page '{"identifier":"ABC-1","title":"Real\n  ABC-9  Forged","url":"u","state":{"name":"Backlog","type":"backlog","position":0}},{"identifier":"ABC-2","title":"Red \u001b[31mtext\u0007 and\u009b","url":"u","state":{"name":"Backlog","type":"backlog","position":0}}' false null)"
  out=$("$E" task ls demo) || fail "task ls exited non-zero"
  want='Backlog (2)
  ABC-1  Real   ABC-9  Forged
  ABC-2  Red  [31mtext  and '
  [ "$out" = "$want" ] || fail "listed: $(printf '%s' "$out" | od -c | head -n 20)"
  title=$("$E" task ls demo --json | jq -r '.statuses[0].cards[0].title')
  [ "$title" = "$(printf 'Real\n  ABC-9  Forged')" ] || fail "the JSON changed the title: $title"
}

# A line that is not a team key is named, not sent to Linear.
task_ls_names_the_line_of_a_bad_team_key() {
  listed_demo
  printf '%s\n' ABC 'A B' > "$P/demo/teams"
  out=$("$E" task ls demo --json 2>"$TMP/err") && fail "exited zero for a bad team key"
  [ -z "$out" ] || fail "printed on stdout: $out"
  case $(cat "$TMP/err") in *"line 2 of $P/demo/teams"*) ;; *) fail "did not name the line: $(cat "$TMP/err")" ;; esac
  case $(cat "$TMP/err") in *"no Linear team"*) fail "also said there is no team: $(cat "$TMP/err")" ;; esac
  [ "$(curl_count)" = 0 ] || fail "asked Linear: $(curl_calls)"
}

# --- what task ls --json says of each card ----------------------------------

# Each card names its parent by ID and title, whatever the parent's status
# and team: one that is open, and so listed itself, one that is done, and one
# in a team the space does not list. Linear names the parent on the card, so
# the parent need not be in the list. A card with no parent says so.
task_ls_json_names_each_cards_parent() {
  listed_demo
  linear_answers \
    "$(detail_page "[$(listed_card ABC-10 'In Progress'),$(listed_card ABC-11 'In Progress' ABC-10),$(listed_card ABC-21 Backlog ABC-20),$(listed_card ABC-31 Backlog XYZ-5)]")" \
    "$(subs_page "[$(sub_issue ABC-11 ABC-10 'In Progress' 2024-01-01T00:00:00.000Z),$(sub_issue ABC-21 ABC-20 Backlog 2024-01-02T00:00:00.000Z),$(sub_issue ABC-31 XYZ-5 Backlog 2024-01-03T00:00:00.000Z)]")"
  out=$("$E" task ls demo --json) || fail "task ls --json exited non-zero"
  [ "$(card_in "$out" ABC-10 .parent)" = null ] ||
    fail "a card with no parent has the parent: $(card_in "$out" ABC-10 .parent)"
  [ "$(card_in "$out" ABC-11 '.parent | {id, title}')" = '{"id":"ABC-10","title":"Card ABC-10"}' ] ||
    fail "the parent that is open is: $(card_in "$out" ABC-11 .parent)"
  [ "$(card_in "$out" ABC-21 '.parent | {id, title}')" = '{"id":"ABC-20","title":"Card ABC-20"}' ] ||
    fail "the parent that is done, and so not listed, is: $(card_in "$out" ABC-21 .parent)"
  [ "$(card_in "$out" ABC-31 '.parent | {id, title}')" = '{"id":"XYZ-5","title":"Card XYZ-5"}' ] ||
    fail "the parent in a team the space does not list is: $(card_in "$out" ABC-31 .parent)"
  case $(sent_body 1) in
    *'parent { id identifier title }'*) ;;
    *) fail "the list's question did not ask for each card's parent: $(sent_body 1)" ;;
  esac
}

# A card's place is where it comes among its parent's sub-issues in the order
# they were made, whatever order Linear answers in, and the parent's counts
# take in every sub-issue, whatever its status: ABC-10 has four, of which one
# is done, one canceled and two open. Only a done one counts as done. The
# numbers are there under a parent that is not in the list too, ABC-20. Every
# parent's sub-issues are asked for in one question, and it is paged to the
# end, so that no count stops short.
task_ls_json_gives_each_cards_place_and_its_parents_counts() {
  local ten='{"id":"ABC-10","title":"Card ABC-10","subIssues":4,"done":1}'
  listed_demo
  linear_answers \
    "$(detail_page "[$(listed_card ABC-10 'In Progress'),$(listed_card ABC-12 'In Progress' ABC-10),$(listed_card ABC-14 Backlog ABC-10),$(listed_card ABC-22 'In Review' ABC-20)]")" \
    "$(subs_page "[$(sub_issue ABC-14 ABC-10 Backlog 2024-01-04T00:00:00.000Z),$(sub_issue ABC-22 ABC-20 'In Review' 2024-02-02T00:00:00.000Z),$(sub_issue ABC-11 ABC-10 Done 2024-01-01T00:00:00.000Z)]" true '"subs-1"')" \
    "$(subs_page "[$(sub_issue ABC-13 ABC-10 Canceled 2024-01-03T00:00:00.000Z),$(sub_issue ABC-21 ABC-20 Done 2024-02-01T00:00:00.000Z),$(sub_issue ABC-12 ABC-10 'In Progress' 2024-01-02T00:00:00.000Z)]")"
  out=$("$E" task ls demo --json) || fail "task ls --json exited non-zero"
  [ "$(card_in "$out" ABC-12 '{place, parent}')" = "{\"place\":2,\"parent\":$ten}" ] ||
    fail "the second of ABC-10's four sub-issues says: $(card_in "$out" ABC-12 '{place, parent}')"
  [ "$(card_in "$out" ABC-14 '{place, parent}')" = "{\"place\":4,\"parent\":$ten}" ] ||
    fail "the fourth of ABC-10's four sub-issues says: $(card_in "$out" ABC-14 '{place, parent}')"
  [ "$(card_in "$out" ABC-22 '{place, parent}')" = '{"place":2,"parent":{"id":"ABC-20","title":"Card ABC-20","subIssues":2,"done":1}}' ] ||
    fail "the second sub-issue of a parent that is not listed says: $(card_in "$out" ABC-22 '{place, parent}')"
  [ "$(card_in "$out" ABC-10 '{place, parent}')" = '{"place":null,"parent":null}' ] ||
    fail "a card with no parent says: $(card_in "$out" ABC-10 '{place, parent}')"
  [ "$(curl_count)" = 3 ] ||
    fail "asked Linear $(curl_count) times, not three: the list, and two pages of sub-issues: $(curl_calls)"
  [ "$(sent_vars 2 | jq -c '.parents')" = '["id-ABC-10","id-ABC-20"]' ] ||
    fail "did not ask for both parents' sub-issues in one question: $(sent_vars 2)"
  case $(sent_vars 3) in
    *'"parents":["id-ABC-10","id-ABC-20"]'*'"after":"subs-1"'*) ;;
    *) fail "the second page of sub-issues did not start where the first ended: $(sent_vars 3)" ;;
  esac
}

# A card whose parent changes while the list is read is not among the
# sub-issues Linear then answers with for the parent the list named. It gets
# no place among them, rather than a wrong one, and the parent's counts are
# the ones Linear gave.
task_ls_json_gives_no_place_among_sub_issues_that_lack_the_card() {
  local ten='{"id":"ABC-10","title":"Card ABC-10","subIssues":2,"done":1}'
  listed_demo
  linear_answers \
    "$(detail_page "[$(listed_card ABC-11 Backlog ABC-10),$(listed_card ABC-12 Backlog ABC-10)]")" \
    "$(subs_page "[$(sub_issue ABC-13 ABC-10 Done 2024-01-03T00:00:00.000Z),$(sub_issue ABC-12 ABC-10 Backlog 2024-01-02T00:00:00.000Z)]")"
  out=$("$E" task ls demo --json) || fail "task ls --json exited non-zero"
  [ "$(card_in "$out" ABC-11 '{place, parent}')" = "{\"place\":null,\"parent\":$ten}" ] ||
    fail "the card its parent's sub-issues no longer hold says: $(card_in "$out" ABC-11 '{place, parent}')"
  [ "$(card_in "$out" ABC-12 '{place, parent}')" = "{\"place\":1,\"parent\":$ten}" ] ||
    fail "the card they do hold says: $(card_in "$out" ABC-12 '{place, parent}')"
}

# Each card gives the cards that block it, done or not and whatever team
# they are in, each with its ID, title and status. A card that is only
# related to it does not block it. A card no card is related to gives none,
# and Linear is not asked about its blockers.
task_ls_json_lists_the_cards_that_block_each_card() {
  listed_demo
  linear_answers \
    "$(detail_page "[$(listed_card ABC-1 Backlog '' related),$(listed_card ABC-2 Backlog),$(listed_card ABC-3 'In Progress' '' related)]")" \
    "$(blockers_answer "[$(blocked_node ABC-3),$(blocked_node ABC-1 '{"ABC-120":"Done","XYZ-7":"In Progress"}')]")"
  out=$("$E" task ls demo --json) || fail "task ls --json exited non-zero"
  [ "$(card_in "$out" ABC-1 .blockedBy)" = "[$(blocker_json ABC-120 Done),$(blocker_json XYZ-7 'In Progress')]" ] ||
    fail "the card a done card and another team's card block is blocked by: $(card_in "$out" ABC-1 .blockedBy)"
  [ "$(card_in "$out" ABC-2 .blockedBy)" = '[]' ] ||
    fail "the card no card is related to is blocked by: $(card_in "$out" ABC-2 .blockedBy)"
  [ "$(card_in "$out" ABC-3 .blockedBy)" = '[]' ] ||
    fail "the card another is only related to is blocked by: $(card_in "$out" ABC-3 .blockedBy)"
  [ "$(curl_count)" = 2 ] ||
    fail "asked Linear $(curl_count) times, not twice: the list, and the blockers: $(curl_calls)"
  [ "$(sent_vars 2 | jq -c '.ids')" = '["id-ABC-1","id-ABC-3"]' ] ||
    fail "asked for the blockers of: $(sent_vars 2)"
  case $(sent_body 2) in
    *'inverseRelations(first: 20) { nodes { type issue { identifier title state { name type } } } pageInfo { hasNextPage } }'*) ;;
    *) fail "did not ask for 20 of each card's relations, with each blocker's title and status: $(sent_body 2)" ;;
  esac
}

# A card is held when it is in a not-started status and a card that blocks
# it, or its parent, is not done: a blocker in progress holds it, and so does
# a canceled one, and a done one does not. It waits on the blockers that are
# not done, its own and then its parent's. A card in any other status is
# never held, whatever blocks it. The parent of a not-started card is asked
# about once, however many of its sub-issues are listed, and the parent of
# any other card is not.
task_ls_json_says_which_cards_are_held() {
  local open='{"ABC-121":"In Progress"}'
  listed_demo
  linear_answers \
    "$(detail_page "[$(listed_card ABC-1 Todo '' related),$(listed_card ABC-2 Todo '' related),$(listed_card ABC-3 Todo ABC-100),$(listed_card ABC-4 Todo '' related),$(listed_card ABC-5 Backlog '' related),$(listed_card ABC-6 'In Progress' '' related),$(listed_card ABC-7 Todo ABC-100 related),$(listed_card ABC-8 'In Progress' ABC-200)]")" \
    "$(subs_page "[$(sub_issue ABC-3 ABC-100 Todo 2024-01-01T00:00:00.000Z),$(sub_issue ABC-7 ABC-100 Todo 2024-01-02T00:00:00.000Z),$(sub_issue ABC-8 ABC-200 'In Progress' 2024-01-03T00:00:00.000Z)]")" \
    "$(blockers_answer "[$(blocked_node ABC-1 '{"ABC-121":"In Progress","ABC-120":"Done"}'),$(blocked_node ABC-2 '{"ABC-130":"Canceled"}'),$(blocked_node ABC-4 '{"ABC-120":"Done"}'),$(blocked_node ABC-5 "$open"),$(blocked_node ABC-6 "$open"),$(blocked_node ABC-7 "$open"),$(blocked_node ABC-100 '{"ABC-90":"In Review","ABC-91":"Done"}')]")"
  out=$("$E" task ls demo --json) || fail "task ls --json exited non-zero"
  [ "$(held_in "$out" ABC-1)" = '{"held":true,"waitsOn":["ABC-121"]}' ] ||
    fail "a Todo card with a blocker in progress and a done one says: $(held_in "$out" ABC-1)"
  [ "$(card_in "$out" ABC-1 .waitsOn)" = "[$(blocker_json ABC-121 'In Progress')]" ] ||
    fail "the card it waits on is not given as a blocker is: $(card_in "$out" ABC-1 .waitsOn)"
  [ "$(held_in "$out" ABC-2)" = '{"held":true,"waitsOn":["ABC-130"]}' ] ||
    fail "a Todo card with a canceled blocker says: $(held_in "$out" ABC-2)"
  [ "$(held_in "$out" ABC-3)" = '{"held":true,"waitsOn":["ABC-90"]}' ] ||
    fail "a Todo card whose parent has a blocker in review says: $(held_in "$out" ABC-3)"
  [ "$(card_in "$out" ABC-3 .blockedBy)" = '[]' ] ||
    fail "its parent's blockers are given as its own: $(card_in "$out" ABC-3 .blockedBy)"
  [ "$(held_in "$out" ABC-4)" = '{"held":false,"waitsOn":[]}' ] ||
    fail "a Todo card whose blockers are all done says: $(held_in "$out" ABC-4)"
  [ "$(held_in "$out" ABC-5)" = '{"held":false,"waitsOn":[]}' ] ||
    fail "a Backlog card with a blocker in progress says: $(held_in "$out" ABC-5)"
  [ "$(held_in "$out" ABC-6)" = '{"held":false,"waitsOn":[]}' ] ||
    fail "a card in progress with a blocker in progress says: $(held_in "$out" ABC-6)"
  [ "$(card_in "$out" ABC-6 .blockedBy)" = "[$(blocker_json ABC-121 'In Progress')]" ] ||
    fail "a card in progress does not give the card that blocks it: $(card_in "$out" ABC-6 .blockedBy)"
  [ "$(held_in "$out" ABC-7)" = '{"held":true,"waitsOn":["ABC-121","ABC-90"]}' ] ||
    fail "a Todo card with a blocker of its own and one of its parent's says: $(held_in "$out" ABC-7)"
  [ "$(held_in "$out" ABC-8)" = '{"held":false,"waitsOn":[]}' ] ||
    fail "a card in progress under a parent says: $(held_in "$out" ABC-8)"
  [ "$(sent_vars 3 | jq -c '.ids')" = '["id-ABC-1","id-ABC-100","id-ABC-2","id-ABC-4","id-ABC-5","id-ABC-6","id-ABC-7"]' ] ||
    fail "asked for the blockers of: $(sent_vars 3)"
}

# The answers to the three questions of task ls --json that hold the very
# relations an answer to task start's question holds ($1, from
# blocked_card_answer, for ABC-122 in Todo under ABC-100), so that both
# commands are given the same blockers. Each blocker gets a title, which the
# blockers' question reads and task start's does not.
same_blockers_listed() {
  linear_answers \
    "$(detail_page "[$(listed_card ABC-122 Todo ABC-100 related)]")" \
    "$(subs_page "[$(sub_issue ABC-122 ABC-100 Todo 2024-01-01T00:00:00.000Z)]")" \
    "$(printf '%s' "$1" | jq -c 'def titled: .nodes |= map(.issue.title = "A card");
        .data.issues.nodes[0] as $card
        | {data: {issues: {nodes: [
            {id: "id-ABC-122", inverseRelations: ($card.inverseRelations | titled)},
            {id: "id-ABC-100", inverseRelations: ($card.parent.inverseRelations | titled)}]}}}')"
}

# task start and task ls --json hold a card by one rule. Given the same
# blockers, of the card and of its parent, the card task start holds is the
# one task ls marks held, waiting on the cards task start names. And the card
# task start starts, with every blocker done, is not marked held.
task_ls_json_holds_the_card_task_start_holds() {
  local answer named
  answer=$(blocked_card_answer ABC-122 'Insert task here' feat Todo '{"ABC-121":"In Progress","ABC-120":"Done"}' \
    ABC-100 '{"ABC-90":"Canceled","ABC-91":"Done"}')
  card_asked "$answer"
  "$E" space team demo ABC >/dev/null
  "$E" task start demo ABC-122 >/dev/null 2>"$TMP/err" && fail "task start started a card that is blocked"
  grep -q 'ABC-122 is held' "$TMP/err" || fail "task start did not hold the card: $(cat "$TMP/err")"
  named=$(sed -n 's/^  blocker   \([A-Z]*-[0-9]*\),.*/\1/p' "$TMP/err" | tr '\n' ' ')
  [ "$named" = 'ABC-121 ABC-90 ' ] || fail "task start named the blockers: $named"
  rm -f "$TMP/linear/count"
  same_blockers_listed "$answer"
  out=$("$E" task ls demo --json) || fail "task ls --json exited non-zero"
  [ "$(held_in "$out" ABC-122)" = '{"held":true,"waitsOn":["ABC-121","ABC-90"]}' ] ||
    fail "task ls --json says of the card task start holds: $(held_in "$out" ABC-122)"
  # The same cards block it and its parent, and now every one is done.
  answer=$(blocked_card_answer ABC-122 'Insert task here' feat Todo '{"ABC-121":"Done","ABC-120":"Done"}' \
    ABC-100 '{"ABC-90":"Done","ABC-91":"Done"}')
  rm -f "$TMP/linear/count"
  linear_answers "$answer" "$(move_answer ABC-122 Todo)" "$(moved_answer 'In Progress')"
  "$E" task start demo ABC-122 >/dev/null 2>"$TMP/err" ||
    fail "task start held a card whose blockers are all done: $(cat "$TMP/err")"
  rm -f "$TMP/linear/count"
  same_blockers_listed "$answer"
  out=$("$E" task ls demo --json) || fail "task ls --json exited non-zero"
  [ "$(held_in "$out" ABC-122)" = '{"held":false,"waitsOn":[]}' ] ||
    fail "task ls --json says of the card task start starts: $(held_in "$out" ABC-122)"
}

# A sliced card and two of its slices, as the three questions answer: ABC-10,
# in progress, was cut into ABC-11, which is done, ABC-12, in progress and
# blocked by ABC-11, and ABC-13, in Todo and blocked by ABC-12.
sliced_card_answers() {
  linear_answers \
    "$(detail_page "[$(listed_card ABC-10 'In Progress'),$(listed_card ABC-12 'In Progress' ABC-10 related),$(listed_card ABC-13 Todo ABC-10 related)]")" \
    "$(subs_page "[$(sub_issue ABC-13 ABC-10 Todo 2024-01-03T00:00:00.000Z),$(sub_issue ABC-12 ABC-10 'In Progress' 2024-01-02T00:00:00.000Z),$(sub_issue ABC-11 ABC-10 Done 2024-01-01T00:00:00.000Z)]")" \
    "$(blockers_answer "[$(blocked_node ABC-10),$(blocked_node ABC-12 '{"ABC-11":"Done"}'),$(blocked_node ABC-13 '{"ABC-12":"In Progress"}')]")"
}
# What task ls --json prints for them, the whole document. Every key it gives
# for a card is in it, so the README is checked against it below.
SLICED_WANT='{"space":"demo","teams":["ABC"],"statuses":[{"name":"Triage","type":"triage","cards":[]},{"name":"Backlog","type":"backlog","cards":[]},{"name":"Todo","type":"unstarted","cards":[{"id":"ABC-13","title":"Card ABC-13","url":"https://linear.app/x/issue/ABC-13","parent":{"id":"ABC-10","title":"Card ABC-10","subIssues":3,"done":1},"place":3,"blockedBy":[{"id":"ABC-12","title":"Card ABC-12","status":{"name":"In Progress","type":"started"}}],"blockersCut":false,"held":true,"waitsOn":[{"id":"ABC-12","title":"Card ABC-12","status":{"name":"In Progress","type":"started"}}]}]},{"name":"In Progress","type":"started","cards":[{"id":"ABC-10","title":"Card ABC-10","url":"https://linear.app/x/issue/ABC-10","parent":null,"place":null,"blockedBy":[],"blockersCut":false,"held":false,"waitsOn":[]},{"id":"ABC-12","title":"Card ABC-12","url":"https://linear.app/x/issue/ABC-12","parent":{"id":"ABC-10","title":"Card ABC-10","subIssues":3,"done":1},"place":2,"blockedBy":[{"id":"ABC-11","title":"Card ABC-11","status":{"name":"Done","type":"completed"}}],"blockersCut":false,"held":false,"waitsOn":[]}]},{"name":"In Review","type":"started","cards":[]}]}'

# The whole document for a card with a parent and a blocker, keys in order,
# on one line: the ID, title and URL first, then the rest.
task_ls_json_gives_a_sliced_card_whole() {
  listed_demo; sliced_card_answers
  out=$("$E" task ls demo --json) || fail "task ls --json exited non-zero"
  [ "$out" = "$SLICED_WANT" ] || fail "the JSON is: $out"
  [ "$(curl_count)" = 3 ] ||
    fail "asked Linear $(curl_count) times, not three: the list, the sub-issues and the blockers: $(curl_calls)"
}

# The plain list is as it was, for cards with parents and blockers too: it
# says nothing of them, and asks Linear for the list alone.
task_ls_plain_asks_for_the_list_alone() {
  listed_demo; sliced_card_answers
  out=$("$E" task ls demo) || fail "task ls exited non-zero"
  want='Triage (0)
Backlog (0)
Todo (1)
  ABC-13  Card ABC-13
In Progress (2)
  ABC-10  Card ABC-10
  ABC-12  Card ABC-12
In Review (0)'
  [ "$out" = "$want" ] || fail "listed: $out"
  [ "$(curl_count)" = 1 ] || fail "asked Linear $(curl_count) times, not once: $(curl_calls)"
}

# A card with more relations than were read may have a blocker among the
# rest, so it says its blockers may not be all of them, and gives the ones
# that were read. So does a not-started card whose parent has more, since a
# blocker of the parent's holds it, and a card Linear's answer left out, whose
# blockers were not read at all. No other card says so: not a card in
# progress under that parent, which the parent's blockers do not hold.
task_ls_json_says_when_a_cards_blockers_may_not_be_all() {
  listed_demo
  linear_answers \
    "$(detail_page "[$(listed_card ABC-1 Backlog '' related),$(listed_card ABC-2 Todo ABC-100),$(listed_card ABC-3 'In Progress' ABC-100),$(listed_card ABC-4 Todo '' related),$(listed_card ABC-5 Backlog '' related)]")" \
    "$(subs_page "[$(sub_issue ABC-2 ABC-100 Todo 2024-01-01T00:00:00.000Z),$(sub_issue ABC-3 ABC-100 'In Progress' 2024-01-02T00:00:00.000Z)]")" \
    "$(blockers_answer "[$(blocked_node ABC-1 '{"ABC-120":"Done"}' cut),$(blocked_node ABC-100 '{"ABC-90":"Done"}' cut),$(blocked_node ABC-4 '{"ABC-120":"Done"}')]")"
  out=$("$E" task ls demo --json) || fail "task ls --json exited non-zero"
  [ "$(card_in "$out" ABC-1 '{blockersCut, blockedBy: [.blockedBy[].id]}')" = '{"blockersCut":true,"blockedBy":["ABC-120"]}' ] ||
    fail "a card with more relations than were read says: $(card_in "$out" ABC-1 '{blockersCut, blockedBy}')"
  [ "$(card_in "$out" ABC-2 '{blockersCut, held}')" = '{"blockersCut":true,"held":false}' ] ||
    fail "a Todo card whose parent has more relations than were read says: $(card_in "$out" ABC-2 '{blockersCut, held}')"
  [ "$(card_in "$out" ABC-3 .blockersCut)" = false ] ||
    fail "a card in progress under that parent says its blockers may not be all: $(card_in "$out" ABC-3)"
  [ "$(card_in "$out" ABC-4 .blockersCut)" = false ] ||
    fail "a card whose relations were all read says its blockers may not be all: $(card_in "$out" ABC-4)"
  [ "$(card_in "$out" ABC-5 '{blockersCut, blockedBy}')" = '{"blockersCut":true,"blockedBy":[]}' ] ||
    fail "a card Linear's answer left out says: $(card_in "$out" ABC-5 '{blockersCut, blockedBy}')"
}

# Linear saying it has more sub-issues but not where they start is not the
# end of them. A place or a count from what came would pass a part for the
# whole, so nothing is printed.
task_ls_json_fails_when_linear_has_more_sub_issues_and_no_cursor() {
  listed_demo
  linear_answers \
    "$(detail_page "[$(listed_card ABC-11 Backlog ABC-10)]")" \
    "$(subs_page "[$(sub_issue ABC-11 ABC-10 Backlog 2024-01-01T00:00:00.000Z)]" true null)" \
    "$(subs_page "[$(sub_issue ABC-12 ABC-10 Backlog 2024-01-02T00:00:00.000Z)]")"
  out=$("$E" task ls demo --json 2>"$TMP/err") && fail "exited zero with the rest of the sub-issues missing"
  [ -z "$out" ] || fail "printed on stdout: $out"
  case $(cat "$TMP/err") in
    *'more sub-issues but not where the next ones start'*) ;;
    *) fail "did not say the sub-issues would be cut short: $(cat "$TMP/err")" ;;
  esac
  [ "$(curl_count)" = 2 ] || fail "asked Linear $(curl_count) times, not twice: $(curl_calls)"
}

# A program reading --json gets the whole of it or nothing. When a question
# after the list fails, or its answer is not in the form Linear gives, the
# command fails and prints nothing, rather than a list without what was not
# read.
task_ls_json_prints_nothing_when_a_later_question_fails() {
  local list subs
  listed_demo
  list=$(detail_page "[$(listed_card ABC-11 Todo ABC-10 related)]")
  subs=$(subs_page "[$(sub_issue ABC-11 ABC-10 Todo 2024-01-01T00:00:00.000Z)]")
  # Linear answers the sub-issues' question with an error.
  linear_answers "$list" '{"errors":[{"message":"Query too complex","extensions":{"type":"invalid input"}}]}'
  out=$("$E" task ls demo --json 2>"$TMP/err") && fail "exited zero when Linear refused the sub-issues' question"
  [ -z "$out" ] || fail "printed on stdout, with the sub-issues' question refused: $out"
  grep -q 'Query too complex' "$TMP/err" || fail "did not pass on what Linear said: $(cat "$TMP/err")"
  # A sub-issue that does not say when it was made has no place.
  rm -f "$TMP/linear/count"
  linear_answers "$list" '{"data":{"issues":{"nodes":[{"identifier":"ABC-11","state":{"type":"unstarted"},"parent":{"id":"id-ABC-10"}}],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}'
  out=$("$E" task ls demo --json 2>"$TMP/err") && fail "exited zero for a sub-issue it cannot read"
  [ -z "$out" ] || fail "printed on stdout, with a sub-issue it cannot read: $out"
  grep -q 'not one ocnus can read' "$TMP/err" || fail "did not say the answer cannot be read: $(cat "$TMP/err")"
  # Linear goes out of reach before the blockers' question.
  rm -f "$TMP/linear/count"
  linear_answers "$list" "$subs"; linear_gone_from 3
  out=$("$E" task ls demo --json 2>"$TMP/err") && fail "exited zero with Linear out of reach for the blockers"
  [ -z "$out" ] || fail "printed on stdout, with Linear out of reach for the blockers: $out"
  grep -q 'could not reach Linear' "$TMP/err" || fail "did not say Linear could not be reached: $(cat "$TMP/err")"
  # A blocker with no status cannot be told done from not done.
  rm -f "$TMP/linear/count" "$TMP/linear/exit-from"
  linear_answers "$list" "$subs" '{"data":{"issues":{"nodes":[{"id":"id-ABC-11","inverseRelations":{"nodes":[{"type":"blocks","issue":{"identifier":"ABC-9","title":"Ninth card"}}],"pageInfo":{"hasNextPage":false}}}]}}}'
  out=$("$E" task ls demo --json 2>"$TMP/err") && fail "exited zero for a blocker it cannot read"
  [ -z "$out" ] || fail "printed on stdout, with a blocker it cannot read: $out"
  grep -q 'not one ocnus can read' "$TMP/err" || fail "did not say the answer cannot be read: $(cat "$TMP/err")"
  # With every question answered in its form, the same list is printed.
  rm -f "$TMP/linear/count"
  linear_answers "$list" "$subs" "$(blockers_answer "[$(blocked_node ABC-11),$(blocked_node ABC-10)]")"
  out=$("$E" task ls demo --json) || fail "task ls --json exited non-zero with every question answered"
  [ "$(card_in "$out" ABC-11 '{place, held}')" = '{"place":1,"held":false}' ] ||
    fail "with every question answered, the card says: $(card_in "$out" ABC-11)"
}

# The blockers are asked for 50 cards at a time, since Linear caps what one
# question may cost: 120 cards with a relation take three questions, each
# asking for as many cards as it names, and every card's blockers are in the
# list.
task_ls_json_asks_for_blockers_50_cards_at_a_time() {
  local cards nodes n
  listed_demo
  cards=$(jq -cn --argjson card "$(listed_card ABC-0 Backlog '' related)" \
    '[range(1; 121) | . as $n | $card | .id = "id-ABC-\($n)" | .identifier = "ABC-\($n)" | .title = "Card ABC-\($n)"]')
  # Each of the three answers holds every card, which is more than a real
  # one would, so that whichever cards a question asks about, they are there.
  nodes=$(jq -cn --argjson node "$(blocked_node ABC-0 '{"ABC-900":"In Progress"}')" \
    '[range(1; 121) | . as $n | $node | .id = "id-ABC-\($n)"]')
  linear_answers "$(detail_page "$cards")" "$(blockers_answer "$nodes")"
  out=$("$E" task ls demo --json) || fail "task ls --json exited non-zero"
  [ "$(curl_count)" = 4 ] ||
    fail "asked Linear $(curl_count) times, not four: the list, and the blockers of 50, 50 and 20 cards"
  for n in 2 3 4; do
    case $(sent_vars "$n" | jq -c '[(.ids | length), .first]') in
      '[50,50]') [ "$n" != 4 ] || fail "the last question asked about 50 cards, not the 20 that were left" ;;
      '[20,20]') [ "$n" = 4 ] || fail "question $n asked about 20 cards, not 50" ;;
      *) fail "question $n named and asked for this many cards: $(sent_vars "$n" | jq -c '[(.ids | length), .first]')" ;;
    esac
  done
  [ "$(for n in 2 3 4; do sent_vars "$n" | jq -r '.ids[]'; done | sort -u | grep -c '')" = 120 ] ||
    fail "the three questions did not ask about each of the 120 cards once"
  [ "$(printf '%s' "$out" | jq -c '[.statuses[].cards[] | select(.blockedBy == [] or .blockersCut)] | length')" = 0 ] ||
    fail "a card is without the blocker that was read for it"
}

# herdr/README.md says what --json gives for each card: its bullet under
# Seeing a space's cards names every key a card has in the document pinned
# above, the keys of its parent and of a blocker too. The case's copy of the
# repo has no READMEs, so it is read where the tests are.
task_ls_readme_names_every_key_of_a_card() {
  local bullet key
  bullet=$(awk -v section="### Seeing a space's cards" '
    /^#+ / { here = ($0 == section) }
    here && /^- \*\*/ { on = ($0 ~ /^- \*\*`--json` prints the list/) }
    here && on' "$ROOT/herdr/README.md")
  [ -n "$bullet" ] || { fail "herdr/README.md has no --json bullet under Seeing a space's cards"; return; }
  for key in $(printf '%s' "$SLICED_WANT" | jq -r '[.statuses[].cards[] | paths | .[] | strings] | unique | .[]'); do
    case $bullet in
      *"\`$key\`"*) ;;
      *) fail "the --json bullet in herdr/README.md does not name the key \`$key\` that a card has" ;;
    esac
  done
  # The keys this checks for are the ones a card has: all fourteen of them.
  [ "$(printf '%s' "$SLICED_WANT" | jq -c '[.statuses[].cards[] | paths | .[] | strings] | unique')" = '["blockedBy","blockersCut","done","held","id","name","parent","place","status","subIssues","title","type","url","waitsOn"]' ] ||
    fail "the pinned document's cards have the keys: $(printf '%s' "$SLICED_WANT" | jq -c '[.statuses[].cards[] | paths | .[] | strings] | unique')"
}

# --- asking for one card ----------------------------------------------------

# The space "demo" with one repo of one commit, the key saved, and Linear
# answering with $1, for `task start` to ask it about a card.
card_asked() {
  "$E" space new demo >/dev/null
  git init -q -b main "$HOME/Dev/api"
  git -C "$HOME/Dev/api" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  "$E" space add demo "$HOME/Dev/api" >/dev/null
  saved_key; stub_linear; linear_answers "$1"
  stub_core
}
# The repo's branches other than main, one per line.
task_branches() { git -C "$HOME/Dev/api" branch --format='%(refname:short)' | grep -v '^main$' || true; }

# Linear keeps a card as its team's key and a number, so that is how it is
# asked: once, with the key on stdin as for every question. The question
# after it is the card's move, once the task is made.
task_start_asks_linear_for_the_card_by_team_and_number() {
  card_asked "$(card_answer ABC-122 'Export orders' feat)"
  "$E" task start demo abc-122 >/dev/null || fail "task start exited non-zero"
  case $(curl_calls) in *'"team":"ABC"'*) ;; *) fail "did not ask for team ABC: $(curl_calls)" ;; esac
  case $(curl_calls) in *'"number":122'*) ;; *) fail "did not ask for number 122: $(curl_calls)" ;; esac
  [ "$(key_given_to_curl)" = "$KEY" ] || fail "curl was not given the key on stdin"
  case $(curl_calls) in *"$KEY"*) fail "passed the key to curl as an argument" ;; esac
  [ "$(curl_calls | grep -c 'labels')" = 1 ] || fail "asked Linear for the card $(curl_calls | grep -c 'labels') times"
  case $(curl_calls | head -n 1) in *labels*) ;; *) fail "the card was not the first question: $(curl_calls)" ;; esac
}

# The type is the card's label in the Type group. A label in another group,
# or in none, is not a type.
task_start_takes_the_type_from_the_type_group() {
  card_asked '{"data":{"issues":{"nodes":[{"identifier":"ABC-122","title":"Export orders","labels":{"nodes":[
    {"name":"urgent","parent":{"name":"Priority"}},{"name":"feat","parent":null},{"name":"fix","parent":{"name":"Type"}}]}}]}}}'
  "$E" task start demo ABC-122 >/dev/null || fail "task start exited non-zero"
  [ "$(task_branches)" = fix/abc-122-export-orders ] || fail "the task's branch is: $(task_branches)"
}

task_start_finds_no_type_outside_the_type_group() {
  card_asked '{"data":{"issues":{"nodes":[{"identifier":"ABC-122","title":"Export orders","labels":{"nodes":[
    {"name":"feat","parent":{"name":"Kind"}},{"name":"fix"}]}}]}}}'
  "$E" task start demo ABC-122 >/dev/null 2>"$TMP/err" && fail "started a card with no type"
  grep -q 'has no type' "$TMP/err" || fail "did not say the card has no type: $(cat "$TMP/err")"
  [ -z "$(task_branches)" ] || fail "made a branch: $(task_branches)"
}

# An answer with no list of cards in it is not Linear saying it has none.
task_start_says_when_linears_answer_cannot_be_read() {
  card_asked '{"data":{"issues":null}}'
  "$E" task start demo ABC-122 >/dev/null 2>"$TMP/err" && fail "exited zero on an answer it cannot read"
  grep -q 'not one ocnus can read' "$TMP/err" || fail "did not say the answer cannot be read: $(cat "$TMP/err")"
  if grep -q 'has no card' "$TMP/err"; then fail "said Linear has no such card: $(cat "$TMP/err")"; fi
}

task_start_says_when_linear_rejects_the_key() {
  card_asked "$REJECTED"; linear_status 401
  "$E" task start demo ABC-122 >/dev/null 2>"$TMP/err" && fail "exited zero with a rejected key"
  grep -q 'Linear rejected the key' "$TMP/err" || fail "did not say the key was rejected: $(cat "$TMP/err")"
  [ ! -e "$P/demo/tasks" ] || fail "made a tasks folder"
}

CARD_LOOKUP_CASES="task_start_asks_linear_for_the_card_by_team_and_number
  task_start_takes_the_type_from_the_type_group task_start_finds_no_type_outside_the_type_group
  task_start_says_when_linears_answer_cannot_be_read task_start_says_when_linear_rejects_the_key"

# --- where the key comes from: ocnus's env file, or the environment -----

# A key exported in the shell works with no file at all.
task_ls_takes_the_key_from_the_environment() {
  listed_demo; rm "$(env_file)"; linear_answers "$ONE_TEAM"
  LINEAR_API_KEY=lin_api_FromTheShell "$E" task ls demo >/dev/null || fail "task ls exited non-zero"
  [ "$(key_given_to_curl)" = lin_api_FromTheShell ] || fail "curl was given the key: $(key_given_to_curl)"
}

# The file is written by hand too, and this is how people write such lines:
# quotes, export, spaces around the line or around the =, a comment after the
# value or on a line of its own, and the mark some editors start a file with.
# Each row is the whole file, so that the mark is at its start.
env_file_takes_the_ways_people_write_a_line() {
  local nl=$'\n' bom file
  listed_demo; linear_answers "$ONE_TEAM"
  bom=$(printf '\357\273\277')
  for file in "# my key${nl}LINEAR_API_KEY=\"$KEY\"" "# my key${nl}LINEAR_API_KEY='$KEY'" \
      "# my key${nl}export LINEAR_API_KEY=$KEY" "# my key${nl}  LINEAR_API_KEY=$KEY  " \
      "LINEAR_API_KEY=$KEY # my key" "LINEAR_API_KEY = $KEY" "LINEAR_API_KEY= $KEY" \
      "export LINEAR_API_KEY =\"$KEY\"" "${bom}LINEAR_API_KEY=$KEY"; do
    printf '%s\n' "$file" > "$(env_file)"
    : > "$TMP/curl-stdin.log"
    "$E" task ls demo >/dev/null 2>&1 || fail "task ls exited non-zero for the file: $file"
    [ "$(key_given_to_curl)" = "$KEY" ] || fail "for the file '$file' curl was given: $(key_given_to_curl)"
  done
}

# The file is read, never run.
env_file_is_never_run() {
  listed_demo; linear_answers "$ONE_TEAM"
  printf '%s\n' "LINEAR_API_KEY=$KEY" "touch $TMP/ran-a-line" "OCNUS_X=\$(touch $TMP/ran-a-value)" > "$(env_file)"
  "$E" task ls demo >/dev/null 2>&1 || fail "task ls exited non-zero"
  [ ! -e "$TMP/ran-a-line" ] || fail "ran a line of the env file"
  [ ! -e "$TMP/ran-a-value" ] || fail "ran a value in the env file"
}

# Only the variables ocnus reads are taken from the file: a line for
# anything else is skipped. The Linear key from the file is not passed on to
# the programs ocnus starts: it reaches curl on stdin and nowhere else.
# OCNUS_HOME is not taken at all, since it says where the file is.
env_file_keeps_its_lines_from_the_programs_ocnus_starts() {
  listed_demo; linear_answers "$ONE_TEAM"
  cat > "$TMP/bin/curl" <<EOF
#!/usr/bin/env bash
cat >> "$TMP/curl-stdin.log"
printf '%s' "\${NOT_OCNUS:-unset} \${OCNUS_HOME:-unset} \${LINEAR_API_KEY:+set}" > "$TMP/seen-by-curl"
cat "$TMP/linear/1.json"
printf '\n200'
EOF
  printf '%s\n' "LINEAR_API_KEY=$KEY" 'NOT_OCNUS=leaked' "OCNUS_HOME=$TMP/elsewhere" > "$(env_file)"
  "$E" task ls demo >/dev/null 2>&1 || fail "task ls exited non-zero"
  [ "$(key_given_to_curl)" = "$KEY" ] || fail "curl was given the key: $(key_given_to_curl)"
  [ "$(cat "$TMP/seen-by-curl" 2>&1)" = "unset unset " ] ||
    fail "curl saw NOT_OCNUS, OCNUS_HOME and LINEAR_API_KEY as: $(cat "$TMP/seen-by-curl" 2>&1)"
}

# OCNUS_HOME says where the file is, so the file cannot move it.
env_file_cannot_move_ocnus_folder() {
  mkdir -p "$HOME/.config/ocnus"
  echo "OCNUS_HOME=$TMP/elsewhere" > "$(env_file)"
  "$E" space new demo >/dev/null || fail "space new exited non-zero"
  [ -d "$P/demo" ] || fail "the space was not made in the usual folder"
  [ ! -e "$TMP/elsewhere" ] || fail "the env file moved ocnus's folder"
}

# A line added at the end of the file, by hand, is the one that counts.
env_file_takes_the_last_line_for_a_name() {
  listed_demo; linear_answers "$ONE_TEAM"
  printf '%s\n' 'LINEAR_API_KEY=lin_api_Older' "LINEAR_API_KEY=$KEY" > "$(env_file)"
  "$E" task ls demo >/dev/null 2>&1 || fail "task ls exited non-zero"
  [ "$(key_given_to_curl)" = "$KEY" ] || fail "curl was given: $(key_given_to_curl)"
}

# However many lines the file has for it, an exported key still wins.
env_file_lines_never_beat_an_exported_key() {
  listed_demo; linear_answers "$ONE_TEAM"
  printf '%s\n' "LINEAR_API_KEY=$KEY" "LINEAR_API_KEY=$KEY" > "$(env_file)"
  LINEAR_API_KEY=lin_api_FromTheShell "$E" task ls demo >/dev/null 2>&1 || fail "task ls exited non-zero"
  [ "$(key_given_to_curl)" = lin_api_FromTheShell ] || fail "curl was given: $(key_given_to_curl)"
}

# An exported key that is empty counts as none, so the file's key is used.
env_file_is_used_when_the_exported_key_is_empty() {
  listed_demo; linear_answers "$ONE_TEAM"
  LINEAR_API_KEY= "$E" task ls demo >/dev/null 2>&1 || fail "task ls exited non-zero"
  [ "$(key_given_to_curl)" = "$KEY" ] || fail "curl was given: $(key_given_to_curl)"
}

# A line with only a comment after the = sets nothing.
env_file_value_that_is_only_a_comment_is_empty() {
  listed_demo; linear_answers "$ONE_TEAM"
  printf '%s\n' 'LINEAR_API_KEY= # none yet' > "$(env_file)"
  out=$("$E" task ls demo 2>&1) && fail "exited zero with no key"
  case $out in *"no Linear key is saved"*) ;; *) fail "did not say no key is saved: $out" ;; esac
}

# An env file ocnus cannot read stops it, in a sentence. Going on without
# the file would lose its settings, and linear key would write it anew with
# only the key in it.
env_file_that_cannot_be_read_says_so() {
  saved_key; chmod 000 "$(env_file)"
  # As root the file can still be read, so there is nothing to test.
  if [ -r "$(env_file)" ]; then chmod 600 "$(env_file)"; return; fi
  out=$("$E" help 2>&1) && fail "exited zero with an env file it cannot read"
  chmod 600 "$(env_file)"
  case $out in *"cannot read $(env_file)"*) ;; *) fail "did not say it cannot read the file: $out" ;; esac
  case $out in *"line "[0-9]*) fail "gave bash's own message: $out" ;; esac
}

# --- the card skills' writes: linear type and linear section ----------------

# What a question to Linear held: the JSON body of the Nth call to curl.
sent_body() {
  curl_calls | sed -n "${1}p" | sed 's/.*--data-binary \(.*\) --write-out .*/\1/'
}

# Card ABC-122 with the labels given as JSON objects, and the Type labels
# Linear has for that name: team ABC's, another team's, and one for the whole
# workspace when $2 says so.
type_read() {
  local labels=$1 workspace=${2:-}
  local found='{"id":"abc-feat","name":"feat","team":{"key":"ABC"}},{"id":"xyz-feat","name":"feat","team":{"key":"XYZ"}}'
  [ -z "$workspace" ] || found='{"id":"xyz-feat","name":"feat","team":{"key":"XYZ"}},{"id":"all-feat","name":"feat","team":null}'
  printf '{"data":{"issues":{"nodes":[{"id":"uuid-122","identifier":"ABC-122","labels":{"nodes":[%s]}}]},"issueLabels":{"nodes":[%s]}}}' "$labels" "$found"
}
BUG_LABEL='{"id":"abc-bug","name":"Bug","parent":null}'
FIX_LABEL='{"id":"abc-fix","name":"fix","parent":{"name":"Type"}}'
# Linear's answer to the change: the card's labels as they are now.
type_saved() {
  printf '{"data":{"issueUpdate":{"success":true,"issue":{"labels":{"nodes":[%s]}}}}}' "$1"
}

linear_type_sets_the_type_and_keeps_the_other_labels() {
  saved_key; stub_linear
  linear_answers "$(type_read "$BUG_LABEL,$FIX_LABEL")" \
    "$(type_saved '{"name":"Bug","parent":null},{"name":"feat","parent":{"name":"Type"}}')"
  out=$("$E" linear type abc-122 feat) || fail "linear type exited non-zero: $out"
  case $out in *"ABC-122"*feat*fix*) ;; *) fail "did not say the type and the one it replaced: $out" ;; esac
  [ "$(curl_count)" = 2 ] || fail "asked Linear $(curl_count) times, not twice"
  # Only the type labels are named: the card's other labels are never sent.
  got=$(sent_body 2 | jq -c '.variables | {id, add: .input.addedLabelIds, remove: .input.removedLabelIds, all: .input.labelIds}' 2>&1)
  [ "$got" = '{"id":"uuid-122","add":["abc-feat"],"remove":["abc-fix"],"all":null}' ] ||
    fail "sent: $got (all of it: $(sent_body 2))"
}

# A team with no Type group of its own uses the workspace's.
linear_type_takes_a_workspace_label() {
  saved_key; stub_linear
  linear_answers "$(type_read "$BUG_LABEL" workspace)" \
    "$(type_saved '{"name":"Bug","parent":null},{"name":"feat","parent":{"name":"Type"}}')"
  "$E" linear type ABC-122 feat >/dev/null || fail "linear type exited non-zero"
  got=$(sent_body 2 | jq -c '.variables.input.addedLabelIds' 2>&1)
  [ "$got" = '["all-feat"]' ] || fail "added: $got"
}

linear_type_leaves_a_card_that_has_the_type_already() {
  saved_key; stub_linear
  linear_answers "$(type_read "$BUG_LABEL,"'{"id":"abc-feat","name":"feat","parent":{"name":"Type"}}')"
  out=$("$E" linear type ABC-122 feat) || fail "linear type exited non-zero: $out"
  case $out in *already*) ;; *) fail "did not say the card has the type already: $out" ;; esac
  [ "$(curl_count)" = 1 ] || fail "changed a card that needed no change: $(curl_calls)"
}

# ocnus creates nothing in Linear: a missing label is the human's to make.
linear_type_refuses_a_team_without_the_label() {
  saved_key; stub_linear
  linear_answers '{"data":{"issues":{"nodes":[{"id":"uuid-122","identifier":"ABC-122","labels":{"nodes":[]}}]},"issueLabels":{"nodes":[{"id":"xyz-feat","name":"feat","team":{"key":"XYZ"}}]}}}'
  out=$("$E" linear type ABC-122 feat 2>&1) && fail "exited zero with no feat label for team ABC"
  case $out in *ABC*feat*Type* | *ABC*Type*feat*) ;; *) fail "did not name the team, the label and the group: $out" ;; esac
  [ "$(curl_count)" = 1 ] || fail "changed the card anyway: $(curl_calls)"
}

linear_type_refuses_a_type_that_is_not_one() {
  saved_key; stub_linear
  "$E" linear type ABC-122 feature >/dev/null 2>&1 && fail "accepted the type 'feature'"
  "$E" linear type ABC-122 >/dev/null 2>&1 && fail "accepted no type"
  [ "$(curl_count)" = 0 ] || fail "asked Linear about a type that is not one: $(curl_calls)"
}

linear_type_refuses_a_card_linear_does_not_have() {
  saved_key; stub_linear; linear_answers '{"data":{"issues":{"nodes":[]},"issueLabels":{"nodes":[]}}}'
  out=$("$E" linear type ABC-999 feat 2>&1) && fail "exited zero for a card Linear does not have"
  case $out in *"Linear has no card ABC-999"*) ;; *) fail "did not say Linear has no such card: $out" ;; esac
  [ "$(curl_count)" = 1 ] || fail "changed something: $(curl_calls)"
}

# What Linear says it saved is checked: one type, the one asked for.
linear_type_fails_when_linear_keeps_another_type() {
  saved_key; stub_linear
  linear_answers "$(type_read "$FIX_LABEL")" \
    "$(type_saved '{"name":"fix","parent":{"name":"Type"}},{"name":"feat","parent":{"name":"Type"}}')"
  out=$("$E" linear type ABC-122 feat 2>&1) && fail "exited zero when the card was left with two types"
  case $out in *fix*) ;; *) fail "did not say what Linear kept: $out" ;; esac
}

# Card ABC-122 with the description given, as JSON text.
section_read() {
  printf '{"data":{"issues":{"nodes":[{"id":"uuid-122","identifier":"ABC-122","description":%s}]}}}' "$1"
}
# Linear's answer to the change: the description as it now stands.
section_saved() {
  printf '{"data":{"issueUpdate":{"success":true,"issue":{"description":%s}}}}' "$(printf '%s' "$1" | jq -Rs .)"
}
# Linear's answer when card ABC-122 is read whole, for linear read: its type
# and another label, a parent, a Linear project, a description with a
# folded section and an open one, two comments, the newer first and the older
# made by an app, two sub-issues, oldest first, each with when it was made,
# and no relations to other cards. $1, a jq filter, changes the card before
# it is sent.
READ_DESCRIPTION='Managers keep asking for the order list.

+++ ## Specification
**Why:** A manager can download the order list.
+++

## Breakdown
One piece.'
read_answer() {
  jq -cn --arg description "$READ_DESCRIPTION" '
    {identifier: "ABC-122", title: "Export orders as CSV",
     url: "https://linear.app/x/issue/ABC-122/export-orders-as-csv",
     description: $description,
     state: {name: "In Progress", type: "started"},
     labels: {nodes: [{name: "feat", parent: {name: "Type"}}, {name: "urgent", parent: null}],
              pageInfo: {hasNextPage: false}},
     parent: {identifier: "ABC-100", title: "Orders"},
     project: {name: "Shop"},
     comments: {nodes: [
       {body: "Approved.", createdAt: "2024-03-02T10:00:00.000Z", user: {name: "Ada Lovelace"}, botActor: null},
       {body: "Opened a pull request.\n\nhttps://github.com/x/y/pull/1", createdAt: "2024-03-01T09:30:00.000Z",
        user: null, botActor: {name: "GitHub"}}],
       pageInfo: {hasNextPage: false}},
     children: {nodes: [
       {identifier: "ABC-123", title: "Slice one", createdAt: "2024-02-20T08:00:00.000Z", state: {name: "Todo", type: "unstarted"}},
       {identifier: "ABC-124", title: "Slice two", createdAt: "2024-02-20T08:00:01.000Z", state: {name: "Backlog", type: "backlog"}}],
       pageInfo: {hasNextPage: false}},
     relations: {nodes: [], pageInfo: {hasNextPage: false}},
     inverseRelations: {nodes: [], pageInfo: {hasNextPage: false}}}
    | '"${1:-.}"'
    | {data: {issues: {nodes: [.]}}}'
}
ORIGINAL='Managers keep asking for the order list.

Let them download it.'
SPEC_BODY='**Why:** A manager can download the order list.

**Done when:**
- [ ] A Download CSV button is on the orders page.'

linear_section_adds_a_collapsed_section_below_the_description() {
  saved_key; stub_linear
  want="$ORIGINAL

+++ ## Specification
$SPEC_BODY
+++"
  linear_answers "$(section_read "$(printf '%s' "$ORIGINAL" | jq -Rs .)")" "$(section_saved "$want")"
  out=$(printf '%s\n' "$SPEC_BODY" | "$E" linear section ABC-122 Specification) || fail "linear section exited non-zero: $out"
  case $out in *Specification*ABC-122*) ;; *) fail "did not say what it added: $out" ;; esac
  got=$(sent_body 2 | jq -r '.variables.input.description')
  [ "$got" = "$want" ] || fail "sent the description: $got"
  [ "$(sent_body 2 | jq -r '.variables.id')" = uuid-122 ] || fail "did not change the card it read: $(sent_body 2)"
}

# The human reads the Breakdown to approve the card, so it is not folded away.
linear_section_writes_the_breakdown_open() {
  saved_key; stub_linear
  want="$ORIGINAL

## Breakdown
One piece. Already small."
  linear_answers "$(section_read "$(printf '%s' "$ORIGINAL" | jq -Rs .)")" "$(section_saved "$want")"
  printf '%s\n' 'One piece. Already small.' | "$E" linear section ABC-122 Breakdown >/dev/null || fail "linear section exited non-zero"
  [ "$(sent_body 2 | jq -r '.variables.input.description')" = "$want" ] ||
    fail "sent the description: $(sent_body 2 | jq -r '.variables.input.description')"
}

linear_section_writes_into_an_empty_description() {
  saved_key; stub_linear
  want="+++ ## Plan
**Approach:** Like the invoice export.
+++"
  linear_answers "$(section_read null)" "$(section_saved "$want")"
  printf '%s\n' '**Approach:** Like the invoice export.' | "$E" linear section ABC-122 Plan >/dev/null ||
    fail "linear section exited non-zero"
  [ "$(sent_body 2 | jq -r '.variables.input.description')" = "$want" ] ||
    fail "sent the description: $(sent_body 2 | jq -r '.variables.input.description')"
}

# Linear keeps a folded section as +++, however it was written; one written
# by hand as >>> counts too.
linear_section_refuses_a_second_section_of_the_same_name() {
  saved_key; stub_linear
  for mark in '+++' '>>>'; do
    : > "$TMP/curl-calls.log"
    linear_answers "$(section_read "$(printf '%s\n\n%s ## Specification\n\nold\n\n%s' "$ORIGINAL" "$mark" "$mark" | jq -Rs .)")"
    out=$(printf '%s\n' "$SPEC_BODY" | "$E" linear section ABC-122 Specification 2>&1) &&
      fail "exited zero with a Specification already there, folded with $mark"
    case $out in *"--replace"*) ;; *) fail "did not say how to replace it: $out" ;; esac
    [ "$(curl_count)" = 1 ] || fail "changed the card anyway: $(curl_calls)"
  done
}

# --replace swaps the section in place and leaves the sections around it.
linear_section_replaces_a_section_in_place() {
  saved_key; stub_linear
  before='Intro.

+++ ## Specification

old

+++

>>> ## Plan

The plan.

>>>'
  want='Intro.

+++ ## Specification
new
+++

>>> ## Plan

The plan.

>>>'
  linear_answers "$(section_read "$(printf '%s' "$before" | jq -Rs .)")" "$(section_saved "$want")"
  printf '%s\n' new | "$E" linear section ABC-122 Specification --replace >/dev/null || fail "linear section exited non-zero"
  got=$(sent_body 2 | jq -r '.variables.input.description')
  [ "$got" = "$want" ] || fail "sent the description: $got"
}

linear_section_replaces_the_open_breakdown() {
  saved_key; stub_linear
  before='Intro.

## Breakdown

1. **The old slice**'
  want='Intro.

## Breakdown
One piece.'
  linear_answers "$(section_read "$(printf '%s' "$before" | jq -Rs .)")" "$(section_saved "$want")"
  printf '%s\n' 'One piece.' | "$E" linear section ABC-122 Breakdown --replace >/dev/null || fail "linear section exited non-zero"
  got=$(sent_body 2 | jq -r '.variables.input.description')
  [ "$got" = "$want" ] || fail "sent the description: $got"
}

# What Linear saved is read back: the text above the section must be as it was.
linear_section_fails_when_the_text_above_changed() {
  saved_key; stub_linear
  linear_answers "$(section_read "$(printf '%s' "$ORIGINAL" | jq -Rs .)")" \
    "$(section_saved "Someone else's words.

+++ ## Specification
$SPEC_BODY
+++")"
  out=$(printf '%s\n' "$SPEC_BODY" | "$E" linear section ABC-122 Specification 2>&1) && fail "exited zero with the text above changed"
  case $out in *above*) ;; *) fail "did not say the text above changed: $out" ;; esac
}

# Linear rewrites a section as it saves it: a blank line after the heading and
# before the end, * for -, and a mention as a link. Only the text above and
# the heading are held to what was sent.
linear_section_accepts_linears_rewriting_of_the_section() {
  saved_key; stub_linear
  linear_answers "$(section_read "$(printf '%s' "$ORIGINAL" | jq -Rs .)")" \
    "$(section_saved "$ORIGINAL

+++ ## Specification

**Why:** A manager can download the order list, as [ABC-1](https://linear.app/x/issue/ABC-1) asked.

**Done when:**

* [ ] A Download CSV button is on the orders page.

+++")"
  printf '%s\n' "$SPEC_BODY" | "$E" linear section ABC-122 Specification >/dev/null || fail "linear section exited non-zero"
}

linear_section_refuses_what_is_not_a_section() {
  saved_key; stub_linear
  printf '%s\n' body | "$E" linear section ABC-122 Notes >/dev/null 2>&1 && fail "accepted the section 'Notes'"
  printf '' | "$E" linear section ABC-122 Plan >/dev/null 2>&1 && fail "accepted an empty section"
  printf '%s\n' 'one' '>>>' 'two' | "$E" linear section ABC-122 Plan >/dev/null 2>&1 &&
    fail "accepted a body with a >>> line, which would end the section early"
  printf '%s\n' 'one' '+++' 'two' | "$E" linear section ABC-122 Plan >/dev/null 2>&1 &&
    fail "accepted a body with a +++ line, which would end the section early"
  printf '%s\n' body | "$E" linear section ABC-122 Plan --force >/dev/null 2>&1 && fail "accepted --force"
  [ "$(curl_count)" = 0 ] || fail "asked Linear before refusing: $(curl_calls)"
}

# --- what the review of LAB-69 found ----------------------------------------

# Start Linear's answers again, for a case that runs a command more than once.
fresh_answers() {
  rm -f "$TMP/linear/count" "$TMP/curl-calls.log" "$TMP/curl-stdin.log" "$TMP/linear/"*.json
  linear_answers "$@"
}

# The command adds the heading itself, and a line that starts a heading or a
# fold would end the section early, or put a second one on the card. A body
# with either is refused before Linear is asked.
linear_section_refuses_a_body_with_its_own_heading() {
  saved_key; stub_linear
  printf '%s\n' '## Breakdown' 'One piece.' | "$E" linear section ABC-122 Breakdown >/dev/null 2>&1 &&
    fail "accepted a Breakdown body that starts with its own heading"
  printf '%s\n' '+++ ## Plan' 'The plan.' | "$E" linear section ABC-122 Plan >/dev/null 2>&1 &&
    fail "accepted a Plan body that starts with its own heading"
  printf '%s\n' 'Why: x' '' '>>> ## Specification' '' 'more' | "$E" linear section ABC-122 Specification >/dev/null 2>&1 &&
    fail "accepted a Specification body that holds its own heading"
  printf '%s\n' '1. **Slice one**' '## Why this cut' 'Because.' | "$E" linear section ABC-122 Breakdown >/dev/null 2>&1 &&
    fail "accepted a Breakdown body with a heading that would end it early"
  printf '%s\n' '1. **Slice one**' '' '+++ Agent notes' '' 'Cut by layer.' '' '+++' |
    "$E" linear section ABC-122 Breakdown >/dev/null 2>&1 &&
    fail "accepted a Breakdown body with a fold that would end it early"
  [ "$(curl_count)" = 0 ] || fail "asked Linear before refusing: $(curl_count) calls"
}

# --replace takes the place of a section the command can read. With none, it
# says so, rather than add a second one beside a section in another form.
linear_section_replace_refuses_a_card_without_the_section() {
  saved_key; stub_linear
  linear_answers "$(section_read "$(printf '%s' 'Intro.

+++ Specification

old

+++' | jq -Rs .)")"
  out=$(printf '%s\n' new | "$E" linear section ABC-122 Specification --replace 2>&1) &&
    fail "exited zero with no Specification to replace: $out"
  [ "$(curl_count)" = 1 ] || fail "changed the card anyway: $(curl_count) calls"
}

# The open Breakdown is refused a second time too: the skills' retry after
# "could not reach Linear" counts on it.
linear_section_refuses_a_second_breakdown() {
  saved_key; stub_linear
  linear_answers "$(section_read "$(printf '%s\n\n## Breakdown\n\nOne piece.' "$ORIGINAL" | jq -Rs .)")"
  out=$(printf '%s\n' 'One piece.' | "$E" linear section ABC-122 Breakdown 2>&1) &&
    fail "exited zero with a Breakdown already there"
  case $out in *"--replace"*) ;; *) fail "did not say how to replace it: $out" ;; esac
  [ "$(curl_count)" = 1 ] || fail "changed the card anyway: $(curl_count) calls"
}

# What Linear saved must have the section once.
linear_section_fails_when_linear_has_the_section_twice() {
  saved_key; stub_linear
  linear_answers "$(section_read "$(printf '%s' "$ORIGINAL" | jq -Rs .)")" \
    "$(section_saved "$ORIGINAL

+++ ## Specification
$SPEC_BODY
+++

+++ ## Specification
$SPEC_BODY
+++")"
  out=$(printf '%s\n' "$SPEC_BODY" | "$E" linear section ABC-122 Specification 2>&1) &&
    fail "exited zero with the section twice in Linear's copy"
  case $out in *once*) ;; *) fail "did not say the section is not there once: $out" ;; esac
}

# A section folded with >>> ends at its own >>> line: the Plan below stays.
linear_section_replaces_a_section_folded_with_the_other_mark() {
  saved_key; stub_linear
  before='Intro.

>>> ## Specification

old

>>>

+++ ## Plan

The plan.

+++'
  want='Intro.

+++ ## Specification
new
+++

+++ ## Plan

The plan.

+++'
  linear_answers "$(section_read "$(printf '%s' "$before" | jq -Rs .)")" "$(section_saved "$want")"
  printf '%s\n' new | "$E" linear section ABC-122 Specification --replace >/dev/null || fail "linear section exited non-zero"
  got=$(sent_body 2 | jq -r '.variables.input.description')
  [ "$got" = "$want" ] || fail "sent the description: $got"
}

# An open Breakdown ends where the next section starts: what is below it stays.
linear_section_replaces_an_open_breakdown_with_a_section_below() {
  saved_key; stub_linear
  before='Intro.

## Breakdown

1. **The old slice**

+++ ## Notes

kept

+++'
  want='Intro.

## Breakdown
One piece.

+++ ## Notes

kept

+++'
  linear_answers "$(section_read "$(printf '%s' "$before" | jq -Rs .)")" "$(section_saved "$want")"
  printf '%s\n' 'One piece.' | "$E" linear section ABC-122 Breakdown --replace >/dev/null || fail "linear section exited non-zero"
  got=$(sent_body 2 | jq -r '.variables.input.description')
  [ "$got" = "$want" ] || fail "sent the description: $got"
}

# A # heading ends the Breakdown too: the human's notes below it stay.
linear_section_replaces_a_breakdown_with_a_top_heading_below() {
  saved_key; stub_linear
  before='Intro.

## Breakdown

One piece.

# Notes

A note the human added.'
  want='Intro.

## Breakdown
Two pieces.

# Notes

A note the human added.'
  linear_answers "$(section_read "$(printf '%s' "$before" | jq -Rs .)")" "$(section_saved "$want")"
  printf '%s\n' 'Two pieces.' | "$E" linear section ABC-122 Breakdown --replace >/dev/null || fail "linear section exited non-zero"
  got=$(sent_body 2 | jq -r '.variables.input.description')
  [ "$got" = "$want" ] || fail "sent the description: $got"
}

# A folded section that is never closed, with another one after it, cannot be
# told apart from the next: replacing it is refused, not the next one deleted.
linear_section_refuses_to_replace_a_fold_that_is_never_closed() {
  saved_key; stub_linear
  linear_answers "$(section_read "$(printf '%s' 'Intro.

+++ ## Specification

old

+++ ## Plan

The plan.

+++' | jq -Rs .)")"
  out=$(printf '%s\n' new | "$E" linear section ABC-122 Specification --replace 2>&1) &&
    fail "replaced a Specification that is never closed: $out"
  [ "$(curl_count)" = 1 ] || fail "changed the card anyway: $(curl_count) calls"
}

# A heading line inside a code block is the card's text, not its section.
linear_section_skips_a_heading_in_a_code_block() {
  saved_key; stub_linear
  before='How a card looks:

```
+++ ## Specification
body
+++
```'
  want="$before

+++ ## Specification
$SPEC_BODY
+++"
  linear_answers "$(section_read "$(printf '%s' "$before" | jq -Rs .)")" "$(section_saved "$want")"
  out=$(printf '%s\n' "$SPEC_BODY" | "$E" linear section ABC-122 Specification 2>&1) ||
    fail "took the example in a code block for the card's Specification: $out"
  [ "$(sent_body 2 | jq -r '.variables.input.description')" = "$want" ] ||
    fail "sent the description: $(sent_body 2 | jq -r '.variables.input.description')"
}

# A description whose lines end with \r is read the same.
linear_section_reads_a_description_with_cr_line_ends() {
  saved_key; stub_linear
  linear_answers "$(section_read "$(printf 'Intro.\r\n\r\n+++ ## Specification\r\n\r\nold\r\n\r\n+++' | jq -Rs .)")"
  out=$(printf '%s\n' new | "$E" linear section ABC-122 Specification 2>&1) &&
    fail "exited zero with a Specification already there"
  case $out in *"--replace"*) ;; *) fail "did not say how to replace it: $out" ;; esac
  [ "$(curl_count)" = 1 ] || fail "changed the card anyway: $(curl_count) calls"
}

# The text above is sent as it was, \r and all, and the check holds whether
# Linear keeps the \r or drops it.
linear_section_takes_a_description_with_crlf_line_ends() {
  saved_key; stub_linear
  want=$(printf 'Line one\r\nLine two\n\n+++ ## Specification\n%s\n+++' "$SPEC_BODY")
  for saved in "$want" "$(printf '%s' "$want" | tr -d '\r')"; do
    fresh_answers "$(section_read '"Line one\r\nLine two\r\n"')" "$(section_saved "$saved")"
    out=$(printf '%s\n' "$SPEC_BODY" | "$E" linear section ABC-122 Specification 2>&1) || fail "exited non-zero: $out"
    [ "$(sent_body 2 | jq -r '.variables.input.description')" = "$want" ] || fail "sent: $(sent_body 2)"
  done
}

# --- the Review, which sdlc-review writes -----------------------------------

# A card as the review step finds it: written up, approved and built, with
# its Breakdown open at the end.
BUILT_CARD="$ORIGINAL

+++ ## Specification
$SPEC_BODY
+++

+++ ## Plan
**Approach:** Like the invoice export.
+++

## Breakdown
One piece."
REVIEW_BODY='Round 1, on api 3f2a91c. The tests pass.

- **Met.** Button shows for a manager: `OrdersPage.test.tsx` finds it only for the manager.

**Commits:** they follow the repo'"'"'s rules.'

# The Review is folded, like the Specification and the Plan, and goes after
# the open Breakdown, which is left as it was.
linear_section_adds_the_review_folded_after_the_breakdown() {
  saved_key; stub_linear
  want="$BUILT_CARD

+++ ## Review
$REVIEW_BODY
+++"
  linear_answers "$(section_read "$(printf '%s' "$BUILT_CARD" | jq -Rs .)")" "$(section_saved "$want")"
  out=$(printf '%s\n' "$REVIEW_BODY" | "$E" linear section ABC-122 Review) || fail "linear section exited non-zero: $out"
  case $out in *Review*ABC-122*) ;; *) fail "did not say what it added: $out" ;; esac
  got=$(sent_body 2 | jq -r '.variables.input.description')
  [ "$got" = "$want" ] || fail "sent the description: $got"
}

# A later round writes its Review in place of the last one, so the card has
# one Review. A second one is refused without --replace, and the text above
# it, the Breakdown and all, is checked in what Linear saved.
linear_section_replaces_the_review_in_place() {
  saved_key; stub_linear
  # Linear keeps a folded section with a blank line inside each end.
  before="$BUILT_CARD

+++ ## Review

Round 1, on api 3f2a91c. Item 2 is not met.

+++"
  want="$BUILT_CARD

+++ ## Review
$REVIEW_BODY
+++"
  linear_answers "$(section_read "$(printf '%s' "$before" | jq -Rs .)")"
  out=$(printf '%s\n' "$REVIEW_BODY" | "$E" linear section ABC-122 Review 2>&1) &&
    fail "exited zero with a Review already there"
  case $out in *"--replace"*) ;; *) fail "did not say how to replace it: $out" ;; esac
  [ "$(curl_count)" = 1 ] || fail "changed the card anyway: $(curl_calls)"
  fresh_answers "$(section_read "$(printf '%s' "$before" | jq -Rs .)")" "$(section_saved "$want")"
  out=$(printf '%s\n' "$REVIEW_BODY" | "$E" linear section ABC-122 Review --replace) ||
    fail "linear section --replace exited non-zero: $out"
  got=$(sent_body 2 | jq -r '.variables.input.description')
  [ "$got" = "$want" ] || fail "sent the description: $got"
  # Linear's copy with the Breakdown above the Review changed.
  fresh_answers "$(section_read "$(printf '%s' "$before" | jq -Rs .)")" \
    "$(section_saved "${want/One piece./Two pieces.}")"
  out=$(printf '%s\n' "$REVIEW_BODY" | "$E" linear section ABC-122 Review --replace 2>&1) &&
    fail "exited zero with the Breakdown above the Review changed"
  case $out in *above*) ;; *) fail "did not say the text above changed: $out" ;; esac
}

# A key with Read permission alone is refused the change, and the command
# says what Linear said, so the skill can write the Review with its own tools.
linear_section_review_with_a_key_without_write_says_so() {
  saved_key; stub_linear
  linear_answers "$(section_read "$(printf '%s' "$BUILT_CARD" | jq -Rs .)")" "$NO_WRITE"
  linear_status_at 2 400
  out=$(printf '%s\n' "$REVIEW_BODY" | "$E" linear section ABC-122 Review 2>&1) &&
    fail "exited zero when Linear refused the change: $out"
  case $out in
    *'Linear answered with an error: Invalid scope: `write` required'*) ;;
    *) fail "did not say Linear answered with an error: $out" ;;
  esac
}

# The team's label wins over the workspace's, whichever Linear lists first.
linear_type_prefers_the_teams_label_to_the_workspaces() {
  saved_key; stub_linear
  linear_answers '{"data":{"issues":{"nodes":[{"id":"uuid-122","identifier":"ABC-122","labels":{"nodes":[]}}]},"issueLabels":{"nodes":[{"id":"all-feat","name":"feat","team":null},{"id":"abc-feat","name":"feat","team":{"key":"ABC"}}]}}}' \
    "$(type_saved '{"name":"feat","parent":{"name":"Type"}}')"
  "$E" linear type ABC-122 feat >/dev/null || fail "linear type exited non-zero"
  got=$(sent_body 2 | jq -c '.variables.input.addedLabelIds' 2>&1)
  [ "$got" = '["abc-feat"]' ] || fail "added: $got"
}

# Only the card's team's label and the workspace's are asked for, so the
# card's own is never past the first page, however many teams there are.
linear_type_asks_only_for_the_teams_and_the_workspaces_labels() {
  saved_key; stub_linear
  linear_answers "$(type_read "$BUG_LABEL")" "$(type_saved '{"name":"Bug","parent":null},{"name":"feat","parent":{"name":"Type"}}')"
  "$E" linear type ABC-122 feat >/dev/null || fail "linear type exited non-zero"
  case $(sent_body 1 | jq -r '.query') in
    *'or: [{team: {key: {eq: $team}}}, {team: {null: true}}]'*) ;;
    *) fail "did not narrow the labels to the team's and the workspace's: $(sent_body 1)" ;;
  esac
}

# A card with two type labels ends with one: both others come off.
linear_type_takes_off_every_other_type() {
  saved_key; stub_linear
  linear_answers "$(type_read "$FIX_LABEL"',{"id":"abc-chore","name":"chore","parent":{"name":"Type"}}')" \
    "$(type_saved '{"name":"feat","parent":{"name":"Type"}}')"
  "$E" linear type ABC-122 feat >/dev/null || fail "linear type exited non-zero"
  got=$(sent_body 2 | jq -c '.variables.input.removedLabelIds' 2>&1)
  [ "$got" = '["abc-fix","abc-chore"]' ] || fail "removed: $got"
}

# What Linear saved is checked for the card's other labels too.
linear_type_fails_when_linear_drops_another_label() {
  saved_key; stub_linear
  linear_answers "$(type_read "$BUG_LABEL,$FIX_LABEL")" "$(type_saved '{"name":"feat","parent":{"name":"Type"}}')"
  out=$("$E" linear type ABC-122 feat 2>&1) && fail "exited zero with the card's Bug label gone"
  case $out in *Bug*) ;; *) fail "did not name the label Linear dropped: $out" ;; esac
}

# --- reading a card: linear read --------------------------------------------

# The card laid out as it is in Linear: its head, the description as written,
# its comments oldest first, and its sub-issues. Linear is asked once, for
# the card by its team and number, with the key on stdin.
linear_read_prints_the_card_laid_out() {
  saved_key; stub_linear; linear_answers "$(read_answer)"
  out=$("$E" linear read abc-122) || fail "linear read exited non-zero: $out"
  want="ABC-122  Export orders as CSV
Status: In Progress
Labels: feat, urgent
Parent: ABC-100  Orders
Project: Shop
URL:    https://linear.app/x/issue/ABC-122/export-orders-as-csv

$READ_DESCRIPTION

Comments (2)
  GitHub, 2024-03-01T09:30:00Z
    Opened a pull request.

    https://github.com/x/y/pull/1
  Ada Lovelace, 2024-03-02T10:00:00Z
    Approved.

Sub-issues (2)
  ABC-123  Todo  Slice one
  ABC-124  Backlog  Slice two"
  [ "$out" = "$want" ] || fail "printed: $out"
  [ "$(curl_count)" = 1 ] || fail "asked Linear $(curl_count) times, not once: $(curl_calls)"
  [ "$(sent_body 1 | jq -c '.variables')" = '{"team":"ABC","number":122}' ] || fail "asked for: $(sent_body 1)"
  [ "$(key_given_to_curl)" = "$KEY" ] || fail "curl was not given the key on stdin"
}

# A card with no labels, parent, description, comments or sub-issues still
# shows each part, so a reader can tell it has none. A card with no Linear
# project has no line for one, as with no parent.
linear_read_says_what_a_card_has_none_of() {
  saved_key; stub_linear
  linear_answers "$(read_answer '.labels.nodes = [] | .parent = null | .project = null | .description = null | .comments.nodes = [] | .children.nodes = []')"
  out=$("$E" linear read ABC-122) || fail "linear read exited non-zero: $out"
  want='ABC-122  Export orders as CSV
Status: In Progress
Labels: none
URL:    https://linear.app/x/issue/ABC-122/export-orders-as-csv

No description.

Comments (0)

Sub-issues (0)'
  [ "$out" = "$want" ] || fail "printed: $out"
}

# The card is anyone's text. A newline in a title must not forge a line, and
# an escape sequence must not reach the terminal, so a control character
# becomes a space, as in task ls. The description's and the comments' own line
# breaks are kept, without the \r Linear may end a line with.
linear_read_keeps_control_characters_out_of_the_text() {
  saved_key; stub_linear
  linear_answers "$(read_answer '.title = "Real\nStatus: Done"
    | .project.name = "Sh\u001b[2Jop"
    | .description = "One \u001b[31mred\u0007 line\r\nTwo\r\n"
    | .comments.nodes = [{body: "Bell\u0007rings\nSecond line", createdAt: "2024-03-01T09:30:00.000Z", user: {name: "Ada\nLovelace"}, botActor: null}]
    | .children.nodes = [{identifier: "ABC-123", title: "Slice\u009bone", createdAt: "2024-02-20T08:00:00.000Z",
                          state: {name: "To\tdo", type: "unstarted"}}]')"
  out=$("$E" linear read ABC-122) || fail "linear read exited non-zero: $out"
  want='ABC-122  Real Status: Done
Status: In Progress
Labels: feat, urgent
Parent: ABC-100  Orders
Project: Sh [2Jop
URL:    https://linear.app/x/issue/ABC-122/export-orders-as-csv

One  [31mred  line
Two

Comments (1)
  Ada Lovelace, 2024-03-01T09:30:00Z
    Bell rings
    Second line

Sub-issues (1)
  ABC-123  To do  Slice one'
  [ "$out" = "$want" ] || fail "printed: $(printf '%s' "$out" | od -c | head -n 30)"
}

# Linear gives so many comments, sub-issues or labels at a time. When it says
# there are more, printing what came would pass part of the card for the
# whole, so nothing is printed, and it says what there was more of.
linear_read_says_when_linear_has_more_than_it_read() {
  local more
  saved_key; stub_linear
  for more in comments children labels; do
    rm -f "$TMP/linear/"*.json
    linear_answers "$(read_answer ".$more.pageInfo.hasNextPage = true")"
    out=$("$E" linear read ABC-122 --json 2>"$TMP/err") && fail "exited zero with more $more in Linear"
    [ -z "$out" ] || fail "printed part of the card with more $more in Linear: $out"
    case $more in children) more=sub-issues ;; esac
    case $(cat "$TMP/err") in *"more than"*"$more"*) ;; *) fail "did not say Linear has more $more: $(cat "$TMP/err")" ;; esac
  done
  case $(sent_body 1 | jq -r '.query') in
    *'comments(first: 100)'*'children(first: 50)'*) ;;
    *) fail "did not ask for 100 comments and 50 sub-issues: $(sent_body 1 | jq -r '.query')" ;;
  esac
}

linear_read_refuses_a_card_linear_does_not_have() {
  saved_key; stub_linear; linear_answers "$NO_CARD"
  out=$("$E" linear read ABC-999 2>&1) && fail "exited zero for a card Linear does not have"
  case $out in *"Linear has no card ABC-999"*) ;; *) fail "did not say Linear has no such card: $out" ;; esac
}

# An answer with no card in a form ocnus knows is not one it prints.
linear_read_refuses_an_answer_it_cannot_read() {
  saved_key; stub_linear
  for answer in '{"data":{"issues":null}}' "$(read_answer '.comments.nodes = null')" "$(read_answer '.state = null')" \
      "$(read_answer '.project.name = 7')" "$(read_answer 'del(.children.nodes[0].createdAt)')"; do
    rm -f "$TMP/linear/"*.json
    linear_answers "$answer"
    out=$("$E" linear read ABC-122 2>"$TMP/err") && fail "exited zero on the answer: $answer"
    [ -z "$out" ] || fail "printed on the answer $answer: $out"
    grep -q 'not one ocnus can read' "$TMP/err" || fail "did not say the answer cannot be read: $(cat "$TMP/err")"
  done
}

linear_read_refuses_what_is_not_a_read() {
  saved_key; stub_linear; linear_answers "$(read_answer)"
  "$E" linear read >/dev/null 2>&1 && fail "accepted no card"
  "$E" linear read ABC >/dev/null 2>&1 && fail "accepted 'ABC'"
  "$E" linear read ABC-122 --yaml >/dev/null 2>&1 && fail "accepted --yaml"
  "$E" linear read ABC-122 --json extra >/dev/null 2>&1 && fail "accepted a third word"
  [ "$(curl_count)" = 0 ] || fail "asked Linear before refusing: $(curl_calls)"
}

# --json is one line, for a mod. The whole document is compared, keys in
# order: a program reads it, and a key the contract does not have must not
# slip in. The text comes as Linear gave it.
linear_read_json_is_one_line_a_program_can_read() {
  local card
  saved_key; stub_linear
  linear_answers "$(read_answer '.title = "Export orders\nas CSV"')"
  out=$("$E" linear read ABC-122 --json) || fail "linear read --json exited non-zero: $out"
  [ "$(printf '%s\n' "$out" | grep -c '')" = 1 ] || fail "the JSON is not one line: $out"
  card=$(jq -cn --arg description "$READ_DESCRIPTION" '{
    id: "ABC-122", title: "Export orders\nas CSV",
    url: "https://linear.app/x/issue/ABC-122/export-orders-as-csv",
    status: {name: "In Progress", type: "started"}, type: "feat", labels: ["feat", "urgent"],
    parent: {id: "ABC-100", title: "Orders"}, blockedBy: [], blocks: [], project: {name: "Shop"},
    description: $description,
    comments: [
      {author: "GitHub", createdAt: "2024-03-01T09:30:00.000Z", body: "Opened a pull request.\n\nhttps://github.com/x/y/pull/1"},
      {author: "Ada Lovelace", createdAt: "2024-03-02T10:00:00.000Z", body: "Approved."}],
    subIssues: [
      {id: "ABC-123", title: "Slice one", status: {name: "Todo", type: "unstarted"}},
      {id: "ABC-124", title: "Slice two", status: {name: "Backlog", type: "backlog"}}]}')
  [ "$out" = "$card" ] || fail "the JSON is: $out"
  [ "$(printf '%s' "$out" | jq -r '.description')" = "$READ_DESCRIPTION" ] ||
    fail "the description changed: $(printf '%s' "$out" | jq -r '.description')"
  [ "$(printf '%s' "$out" | jq -r '.title')" = "$(printf 'Export orders\nas CSV')" ] ||
    fail "the title changed: $(printf '%s' "$out" | jq -r '.title')"
}

# A card with no parent, no Linear project and no type gives null for each,
# and no description gives an empty one.
linear_read_json_gives_null_for_what_a_card_has_none_of() {
  saved_key; stub_linear
  linear_answers "$(read_answer '.labels.nodes = [{name: "urgent", parent: null}] | .parent = null | .project = null | .description = null')"
  out=$("$E" linear read ABC-122 --json) || fail "linear read --json exited non-zero: $out"
  [ "$(printf '%s' "$out" | jq -c '[.type, .parent, .project, .description, .labels, has("project")]')" = '[null,null,null,"",["urgent"],true]' ] ||
    fail "the JSON is: $out"
}

# A card's sub-issues come oldest first, in the order they were made, which
# is the order linear slices makes a card's slices in, so that the brief can
# count a slice's place among them. Linear may list them in another order, and
# here gives them in none of the orders their IDs, titles or its own give.
linear_read_lists_sub_issues_in_the_order_they_were_made() {
  local subs
  saved_key; stub_linear
  subs='.children.nodes = [
    {identifier: "ABC-124", title: "Slice three", createdAt: "2024-03-01T08:00:00.000Z", state: {name: "Todo", type: "unstarted"}},
    {identifier: "ABC-130", title: "Slice one", createdAt: "2024-02-29T23:59:59.000Z", state: {name: "Done", type: "completed"}},
    {identifier: "ABC-127", title: "Slice two", createdAt: "2024-03-01T07:59:59.500Z", state: {name: "In Progress", type: "started"}}]'
  linear_answers "$(read_answer "$subs")" "$(read_answer "$subs")"
  out=$("$E" linear read ABC-122) || fail "linear read exited non-zero: $out"
  want='Sub-issues (3)
  ABC-130  Done  Slice one
  ABC-127  In Progress  Slice two
  ABC-124  Todo  Slice three'
  [ "$(printf '%s\n' "$out" | sed -n '/^Sub-issues/,$p')" = "$want" ] || fail "printed: $out"
  out=$("$E" linear read ABC-122 --json) || fail "linear read --json exited non-zero: $out"
  [ "$(printf '%s' "$out" | jq -c '[.subIssues[] | .id]')" = '["ABC-130","ABC-127","ABC-124"]' ] ||
    fail "the JSON's sub-issues are not oldest first: $out"
  [ "$(printf '%s' "$out" | jq -c '[.subIssues[] | keys_unsorted] | unique')" = '[["id","title","status"]]' ] ||
    fail "the JSON's sub-issues have other keys than id, title and status: $out"
  case $(sent_body 1 | jq -r '.query') in
    *'children(first: 50) { nodes { '*createdAt*'} pageInfo'*) ;;
    *) fail "did not ask when each sub-issue was made: $(sent_body 1 | jq -r '.query')" ;;
  esac
}

# Card ABC-122's relations to other cards: blocked by ABC-121, in progress,
# and XYZ-7, of another team and done, and blocking ABC-130, in Todo. A
# relation of another kind each way, related and duplicate, blocks nothing.
# XYZ-7's title has a newline in it.
READ_BLOCKS='.inverseRelations.nodes = [
    {type: "blocks", issue: {identifier: "ABC-121", title: "Ship the order list", state: {name: "In Progress", type: "started"}}},
    {type: "related", issue: {identifier: "ABC-999", title: "Something near", state: {name: "Todo", type: "unstarted"}}},
    {type: "blocks", issue: {identifier: "XYZ-7", title: "Sign\nin", state: {name: "Done", type: "completed"}}}]
  | .relations.nodes = [
    {type: "duplicate", relatedIssue: {identifier: "ABC-131", title: "Order notes", state: {name: "Backlog", type: "backlog"}}},
    {type: "blocks", relatedIssue: {identifier: "ABC-130", title: "Notes on orders", state: {name: "Todo", type: "unstarted"}}}]'

# The cards that block the card, and those it blocks, each with its status,
# in the card's head below its parent: one line for each card, done or not,
# with its ID, status and title, as a sub-issue's line has them. Only a
# relation of the kind blocks counts. --json has them as blockedBy and
# blocks, each card as a sub-issue is there. Linear is asked for both kinds
# of relation, with each card's status.
linear_read_shows_the_cards_that_block_it_and_that_it_blocks() {
  saved_key; stub_linear
  linear_answers "$(read_answer "$READ_BLOCKS")" "$(read_answer "$READ_BLOCKS")"
  out=$("$E" linear read ABC-122) || fail "linear read exited non-zero: $out"
  want='ABC-122  Export orders as CSV
Status: In Progress
Labels: feat, urgent
Parent: ABC-100  Orders
Blocked by: ABC-121  In Progress  Ship the order list
Blocked by: XYZ-7  Done  Sign in
Blocks: ABC-130  Todo  Notes on orders
Project: Shop
URL:    https://linear.app/x/issue/ABC-122/export-orders-as-csv'
  [ "$(printf '%s\n' "$out" | sed -n '1,/^URL:/p')" = "$want" ] || fail "printed: $out"
  out=$("$E" linear read ABC-122 --json) || fail "linear read --json exited non-zero: $out"
  [ "$(printf '%s' "$out" | jq -c '{blockedBy, blocks}')" = '{"blockedBy":[{"id":"ABC-121","title":"Ship the order list","status":{"name":"In Progress","type":"started"}},{"id":"XYZ-7","title":"Sign\nin","status":{"name":"Done","type":"completed"}}],"blocks":[{"id":"ABC-130","title":"Notes on orders","status":{"name":"Todo","type":"unstarted"}}]}' ] ||
    fail "the JSON's blockers are: $(printf '%s' "$out" | jq -c '{blockedBy, blocks}')"
  case $(sent_body 1 | jq -r '.query' | tr -s ' \n' ' ') in
    *'relations(first: 50) { nodes { type relatedIssue { identifier title state { name type } } } pageInfo { hasNextPage } }'*) ;;
    *) fail "did not ask for the cards it blocks, with their statuses: $(sent_body 1 | jq -r '.query')" ;;
  esac
  case $(sent_body 1 | jq -r '.query' | tr -s ' \n' ' ') in
    *'inverseRelations(first: 50) { nodes { type issue { identifier title state { name type } } } pageInfo { hasNextPage } }'*) ;;
    *) fail "did not ask for the cards that block it, with their statuses: $(sent_body 1 | jq -r '.query')" ;;
  esac
}

# A card with relations of other kinds alone, and none of the kind blocks,
# has no line for either, and empty lists in --json.
linear_read_shows_no_blockers_for_a_card_with_none() {
  local none
  saved_key; stub_linear
  none='.inverseRelations.nodes = [{type: "related", issue: {identifier: "ABC-999", title: "Something near", state: {name: "Todo", type: "unstarted"}}}]
    | .relations.nodes = [{type: "duplicate", relatedIssue: {identifier: "ABC-131", title: "Order notes", state: {name: "Backlog", type: "backlog"}}}]'
  linear_answers "$(read_answer "$none")" "$(read_answer "$none")"
  out=$("$E" linear read ABC-122) || fail "linear read exited non-zero: $out"
  case $out in *'Blocked by'* | *'Blocks:'* | *ABC-999* | *ABC-131*) fail "printed a relation that blocks nothing: $out" ;; esac
  out=$("$E" linear read ABC-122 --json) || fail "linear read --json exited non-zero: $out"
  [ "$(printf '%s' "$out" | jq -c '[.blockedBy, .blocks]')" = '[[],[]]' ] ||
    fail "the JSON's blockers are: $(printf '%s' "$out" | jq -c '{blockedBy, blocks}')"
}

# A card with more relations than were read could have a blocker among the
# rest, so it is not printed, as with more comments.
linear_read_says_when_linear_has_more_relations_than_it_read() {
  local more
  saved_key; stub_linear
  for more in relations inverseRelations; do
    fresh_answers "$(read_answer ".$more.pageInfo.hasNextPage = true")"
    out=$("$E" linear read ABC-122 --json 2>"$TMP/err") && fail "exited zero with more $more in Linear"
    [ -z "$out" ] || fail "printed part of the card with more $more in Linear: $out"
    case $(cat "$TMP/err") in *"more than 50 relations"*) ;; *) fail "did not say Linear has more relations: $(cat "$TMP/err")" ;; esac
  done
}

# A blocker with no status, or no ID, is not one ocnus prints.
linear_read_refuses_a_blocker_it_cannot_read() {
  local answer
  saved_key; stub_linear
  for answer in "$(read_answer "$READ_BLOCKS | .inverseRelations.nodes[0].issue.state = null")" \
      "$(read_answer "$READ_BLOCKS | del(.relations.nodes[1].relatedIssue.identifier)")" \
      "$(read_answer '.relations.nodes = null')"; do
    fresh_answers "$answer"
    out=$("$E" linear read ABC-122 2>"$TMP/err") && fail "exited zero on the answer: $answer"
    [ -z "$out" ] || fail "printed on the answer $answer: $out"
    grep -q 'not one ocnus can read' "$TMP/err" || fail "did not say the answer cannot be read: $(cat "$TMP/err")"
  done
}

# The skills fall back to the Linear tools on the words these two say.
linear_read_without_a_key_says_how_to_save_one() {
  stub_linear; linear_answers "$(read_answer)"
  out=$("$E" linear read ABC-122 --json 2>"$TMP/err") && fail "exited zero with no key saved"
  [ -z "$out" ] || fail "printed on stdout: $out"
  case $(cat "$TMP/err") in *"no Linear key is saved"*"ocnus linear key"*) ;; *) fail "did not say how to save a key: $(cat "$TMP/err")" ;; esac
  [ "$(curl_count)" = 0 ] || fail "asked Linear with no key: $(curl_calls)"
}

linear_read_with_a_rejected_key_says_so() {
  saved_key; stub_linear; linear_answers "$REJECTED"; linear_status 401
  out=$("$E" linear read ABC-122 2>&1) && fail "exited zero with a rejected key"
  case $out in *"Linear rejected the key"*) ;; *) fail "did not say Linear rejected the key: $out" ;; esac
  case $out in *"$KEY"*) fail "printed the key: $out" ;; esac
}

READ_CASES="linear_read_prints_the_card_laid_out linear_read_says_what_a_card_has_none_of
  linear_read_keeps_control_characters_out_of_the_text linear_read_says_when_linear_has_more_than_it_read
  linear_read_refuses_a_card_linear_does_not_have linear_read_refuses_an_answer_it_cannot_read
  linear_read_refuses_what_is_not_a_read
  linear_read_json_is_one_line_a_program_can_read linear_read_json_gives_null_for_what_a_card_has_none_of
  linear_read_lists_sub_issues_in_the_order_they_were_made
  linear_read_shows_the_cards_that_block_it_and_that_it_blocks linear_read_shows_no_blockers_for_a_card_with_none
  linear_read_says_when_linear_has_more_relations_than_it_read linear_read_refuses_a_blocker_it_cannot_read
  linear_read_without_a_key_says_how_to_save_one linear_read_with_a_rejected_key_says_so"

# --- moving a card: linear move ---------------------------------------------

# A team with one started status, which is both its first and its last.
ONE_STARTED='[{"id":"w-todo","name":"Todo","type":"unstarted","position":1},
  {"id":"w-doing","name":"Doing","type":"started","position":2},
  {"id":"w-done","name":"Done","type":"completed","position":3}]'

# review is the team's last started status by its place, not the last that
# Linear lists: Lab's statuses list In Review first.
linear_move_moves_a_card_to_review() {
  saved_key; stub_linear
  linear_answers "$(move_answer ABC-122 'In Progress')" "$(moved_answer 'In Review')"
  out=$("$E" linear move abc-122 review) || fail "linear move exited non-zero: $out"
  [ "$(curl_count)" = 2 ] || fail "asked Linear $(curl_count) times, not 2: $(curl_calls)"
  case $(changes_sent) in
    *'"id":"id-ABC-122"'*'"stateId":"s-review"'*) ;;
    *) fail "did not move the card to In Review: $(changes_sent)" ;;
  esac
  [ "$out" = 'ABC-122 moved to In Review in Linear (it was In Progress)' ] || fail "did not say the card moved: $out"
}

# The same in a team of other names, whose last started status is Checking.
linear_move_moves_a_card_to_review_in_a_team_of_other_names() {
  saved_key; stub_linear
  linear_answers "$(move_answer ABC-122 Doing "$OTHER_STATUSES")" "$(moved_answer Checking "$OTHER_STATUSES")"
  out=$("$E" linear move ABC-122 review) || fail "linear move exited non-zero: $out"
  case $(changes_sent) in *'"stateId":"o-checking"'*) ;; *) fail "did not move the card to Checking: $(changes_sent)" ;; esac
  case $out in *"ABC-122 moved to Checking in Linear (it was Doing)"*) ;; *) fail "did not say the card moved: $out" ;; esac
}

# A team with three started statuses, listed out of their order: the last by
# place, Shipping, is neither the first nor the last that Linear lists.
THREE_STARTED='[{"id":"t-doing","name":"Doing","type":"started","position":20},
  {"id":"t-shipping","name":"Shipping","type":"started","position":40},
  {"id":"t-checking","name":"Checking","type":"started","position":30},
  {"id":"t-todo","name":"Todo","type":"unstarted","position":10},
  {"id":"t-done","name":"Done","type":"completed","position":50}]'

# review is picked by place, whatever order Linear lists the statuses in.
linear_move_takes_the_last_started_status_by_place() {
  saved_key; stub_linear
  linear_answers "$(move_answer ABC-122 Doing "$THREE_STARTED")" "$(moved_answer Shipping "$THREE_STARTED")"
  out=$("$E" linear move ABC-122 review) || fail "linear move exited non-zero: $out"
  case $(changes_sent) in
    *'"stateId":"t-shipping"'*) ;;
    *) fail "did not move the card to Shipping, the last started status by place: $(changes_sent)" ;;
  esac
  [ "$out" = 'ABC-122 moved to Shipping in Linear (it was Doing)' ] || fail "did not say the card moved: $out"
}

# In a team with one started status, review is that status, so a card in it
# already stays there, and the command has done all it is asked.
linear_move_leaves_a_card_in_a_teams_only_started_status() {
  saved_key; stub_linear
  linear_answers "$(move_answer ABC-122 Doing "$ONE_STARTED")"
  out=$("$E" linear move ABC-122 review 2>&1) || fail "linear move exited non-zero: $out"
  [ "$(curl_count)" = 1 ] || fail "asked Linear $(curl_count) times, not 1: $(curl_calls)"
  [ -z "$(changes_sent)" ] || fail "asked Linear to change the card: $(changes_sent)"
  [ "$out" = 'ABC-122 is in Doing already' ] || fail "did not say the card is there already: $out"
}

# started and done are the moves task start and the merge make.
linear_move_takes_started_and_done() {
  saved_key; stub_linear
  linear_answers "$(move_answer ABC-122 Todo)" "$(moved_answer 'In Progress')" \
    "$(move_answer ABC-122 'In Review')" "$(moved_answer Done)"
  out=$("$E" linear move ABC-122 started) || fail "linear move started exited non-zero: $out"
  case $out in *"moved to In Progress"*) ;; *) fail "did not move the card to In Progress: $out" ;; esac
  out=$("$E" linear move ABC-122 done) || fail "linear move done exited non-zero: $out"
  case $out in *"moved to Done"*) ;; *) fail "did not move the card to Done: $out" ;; esac
  case $(changes_sent | tr '\n' ' ') in
    *'"stateId":"s-progress"'*'"stateId":"s-done"'*) ;;
    *) fail "did not send In Progress, then Done: $(changes_sent)" ;;
  esac
  # Only the approval moves a card's sub-issues, so these never ask for the
  # card's own: only for its parent's, which the merge reads.
  ! curl_calls | grep -v issueUpdate | sed 's/parent {.*//' | grep -qF children ||
    fail "asked Linear for the card's own sub-issues: $(curl_calls)"
}

# --- moving a card: a slice's parent ----------------------------------------

# A slice's start moves the card it was sliced from to its team's first
# started status too, after the slice; a parent there already is left alone.
linear_move_moves_a_slices_parent_to_started() {
  saved_key; stub_linear
  linear_answers "$(move_answer ABC-101 Todo '' '' ABC-100 Todo '{"ABC-101":"Todo","ABC-102":"Todo"}')" \
    "$(moved_answer 'In Progress')" "$(moved_answer 'In Progress')" \
    "$(move_answer ABC-102 Todo '' '' ABC-100 'In Progress' '{"ABC-101":"In Progress","ABC-102":"Todo"}')" \
    "$(moved_answer 'In Progress')"
  out=$("$E" linear move ABC-101 started) || fail "linear move exited non-zero: $out"
  [ "$(curl_count)" = 3 ] || fail "asked Linear $(curl_count) times, not 3: $(curl_calls)"
  case $(changes_sent | tr '\n' ' ') in
    *'"id":"id-ABC-101"'*'"stateId":"s-progress"'*'"id":"id-ABC-100"'*'"stateId":"s-progress"'*) ;;
    *) fail "did not move the slice, then its parent, to In Progress: $(changes_sent)" ;;
  esac
  [ "$out" = 'ABC-101 moved to In Progress in Linear (it was Todo)
ABC-100 moved to In Progress in Linear (it was Todo)' ] || fail "did not say both moved: $out"
  out=$("$E" linear move ABC-102 started) || fail "linear move exited non-zero for the second slice: $out"
  [ "$(curl_count)" = 5 ] || fail "asked Linear $(curl_count) times, not 5: $(curl_calls)"
  [ "$(changes_sent | grep -c 'id-ABC-100')" = 1 ] || fail "moved the parent again: $(changes_sent)"
  [ "$out" = 'ABC-102 moved to In Progress in Linear (it was Todo)
ABC-100 is in In Progress already' ] || fail "did not say the parent is there already: $out"
}

# A slice's merge moves its parent to its team's first completed status once
# every one of its sub-issues is closed: done, canceled or a duplicate. The
# slice counts as closed once it is in Done, whether it moved now or was
# there already.
linear_move_moves_a_parent_to_done_once_its_slices_are_closed() {
  saved_key; stub_linear
  local subs='{"ABC-122":"In Review","ABC-123":"Done","ABC-124":"Canceled","ABC-125":"Duplicate"}'
  linear_answers "$(move_answer ABC-122 'In Review' '' '' ABC-100 'In Progress' "$subs")" \
    "$(moved_answer Done)" "$(moved_answer Done)" \
    "$(move_answer ABC-122 Done '' '' ABC-200 'In Progress' '{"ABC-122":"Done","ABC-123":"Done"}')" \
    "$(moved_answer Done)"
  out=$("$E" linear move ABC-122 done) || fail "linear move exited non-zero: $out"
  [ "$(curl_count)" = 3 ] || fail "asked Linear $(curl_count) times, not 3: $(curl_calls)"
  case $(changes_sent | tr '\n' ' ') in
    *'"id":"id-ABC-122"'*'"stateId":"s-done"'*'"id":"id-ABC-100"'*'"stateId":"s-done"'*) ;;
    *) fail "did not move the slice, then its parent, to Done: $(changes_sent)" ;;
  esac
  [ "$out" = 'ABC-122 moved to Done in Linear (it was In Review)
ABC-100 moved to Done in Linear (it was In Progress)' ] || fail "did not say both moved: $out"
  # The slice in Done already: its parent moves all the same.
  out=$("$E" linear move ABC-122 done) || fail "linear move exited non-zero for a slice in Done: $out"
  [ "$(changes_sent | sed -n 3p | grep -c 'id-ABC-200')" = 1 ] || fail "did not move the parent of a slice in Done: $(changes_sent)"
  [ "$out" = 'ABC-122 is in Done already
ABC-200 moved to Done in Linear (it was In Progress)' ] || fail "did not say the parent moved: $out"
}

# While any other sub-issue is open, the parent stays where it is, and the
# command says how many are open and which. That is not a failure.
linear_move_leaves_a_parent_with_open_slices() {
  saved_key; stub_linear
  linear_answers "$(move_answer ABC-122 'In Review' '' '' ABC-100 'In Progress' \
      '{"ABC-122":"In Review","ABC-123":"In Progress","ABC-124":"Todo"}')" "$(moved_answer Done)" \
    "$(move_answer ABC-122 'In Review' '' '' ABC-100 'In Progress' '{"ABC-122":"In Review","ABC-123":"Backlog"}')" \
    "$(moved_answer Done)"
  out=$("$E" linear move ABC-122 done 2>&1) || fail "linear move exited non-zero: $out"
  [ "$(curl_count)" = 2 ] || fail "asked Linear $(curl_count) times, not 2: $(curl_calls)"
  ! changes_sent | grep -qF 'id-ABC-100' || fail "moved the parent of open slices: $(changes_sent)"
  [ "$out" = 'ABC-122 moved to Done in Linear (it was In Review)
ABC-100 stays in In Progress: 2 of its 3 slices are still open (ABC-123, ABC-124)' ] ||
    fail "did not say which slices are open: $out"
  out=$("$E" linear move ABC-122 done 2>&1) || fail "linear move exited non-zero: $out"
  case $out in
    *$'\nABC-100 stays in In Progress: 1 of its 2 slices is still open (ABC-123)') ;;
    *) fail "did not say the one slice that is open: $out" ;;
  esac
}

# A parent only moves forward: one further on is not moved back, and one that
# is done or canceled is not moved at all, whichever move its slice makes.
linear_move_moves_no_parent_back() {
  saved_key; stub_linear
  linear_answers "$(move_answer ABC-101 Todo '' '' ABC-100 'In Review')" "$(moved_answer 'In Progress')" \
    "$(move_answer ABC-101 Todo '' '' ABC-100 Done)" "$(moved_answer 'In Progress')" \
    "$(move_answer ABC-101 Todo '' '' ABC-100 Canceled)" "$(moved_answer 'In Progress')" \
    "$(move_answer ABC-122 'In Review' '' '' ABC-100 Canceled '{"ABC-122":"In Review"}')" "$(moved_answer Done)" \
    "$(move_answer ABC-122 'In Review' '' '' ABC-100 Done '{"ABC-122":"In Review"}')" "$(moved_answer Done)"
  out=$("$E" linear move ABC-101 started) || fail "linear move exited non-zero for a parent in review: $out"
  case $out in
    *$'\nABC-100 stays in In Review, which is past In Progress: a card only moves forward') ;;
    *) fail "did not say why the parent in review stays: $out" ;;
  esac
  out=$("$E" linear move ABC-101 started) || fail "linear move exited non-zero for a parent that is done: $out"
  case $out in *$'\nABC-100 stays in Done, which is closed'*) ;; *) fail "did not say why the parent that is done stays: $out" ;; esac
  out=$("$E" linear move ABC-101 started) || fail "linear move exited non-zero for a canceled parent: $out"
  case $out in *$'\nABC-100 stays in Canceled, which is closed'*) ;; *) fail "did not say why the canceled parent stays: $out" ;; esac
  out=$("$E" linear move ABC-122 done) || fail "linear move done exited non-zero for a canceled parent: $out"
  case $out in *$'\nABC-100 stays in Canceled, which is closed'*) ;; *) fail "did not say why the canceled parent stays: $out" ;; esac
  out=$("$E" linear move ABC-122 done) || fail "linear move done exited non-zero for a parent that is done: $out"
  case $out in *$'\nABC-100 is in Done already') ;; *) fail "did not say the parent is done already: $out" ;; esac
  [ "$(curl_count)" = 10 ] || fail "asked Linear $(curl_count) times, not 10: $(curl_calls)"
  ! changes_sent | grep -qF 'id-ABC-100' || fail "asked Linear to change the parent: $(changes_sent)"
}

# The parent moves only once its slice is closed, so a slice Linear refused
# to move leaves its parent untried, and the command says so.
linear_move_leaves_the_parent_of_a_slice_it_could_not_move() {
  saved_key; stub_linear
  linear_answers "$(move_answer ABC-122 'In Review' '' '' ABC-100 'In Progress' '{"ABC-122":"In Review"}')" \
    "$NO_WRITE" "$(moved_answer Done)"
  linear_status_at 2 400
  out=$("$E" linear move ABC-122 done 2>"$TMP/err") && fail "exited zero when the slice was not moved"
  [ "$(curl_count)" = 2 ] || fail "asked Linear $(curl_count) times, not 2: $(curl_calls)"
  ! changes_sent | grep -qF 'id-ABC-100' || fail "tried to move the parent: $(changes_sent)"
  [ "$(cat "$TMP/err")" = 'ocnus: ABC-122 was not moved in Linear: Linear answered with an error: Invalid scope: `write` required
ocnus: ABC-100 was not moved in Linear: its slice ABC-122 was not moved' ] ||
    fail "did not say why neither was moved: $(cat "$TMP/err")"
}

# ocnus reads up to 50 of a parent's sub-issues. One with more is not
# moved, since one it did not read may be open.
linear_move_leaves_a_parent_with_more_slices_than_it_reads() {
  saved_key; stub_linear
  linear_answers "$(move_answer ABC-122 'In Review' '' '' ABC-100 'In Progress' '{"ABC-122":"In Review","ABC-123":"Done"}' |
      jq -c '.data.issues.nodes[0].parent.children.pageInfo.hasNextPage = true')" "$(moved_answer Done)"
  out=$("$E" linear move ABC-122 done 2>"$TMP/err") && fail "exited zero when the parent was not moved"
  [ "$(curl_count)" = 2 ] || fail "asked Linear $(curl_count) times, not 2: $(curl_calls)"
  [ "$out" = 'ABC-122 moved to Done in Linear (it was In Review)' ] || fail "did not say the slice moved: $out"
  [ "$(cat "$TMP/err")" = 'ocnus: ABC-100 was not moved in Linear: it has more than 50 sub-issues, more than ocnus reads' ] ||
    fail "did not say why the parent was not moved: $(cat "$TMP/err")"
}

# approved is the move the approval makes: the card to its team's first
# not-started status (Todo in Lab), then each of its sub-issues the same way.
linear_move_moves_an_approved_card_and_its_slices() {
  saved_key; stub_linear
  linear_answers "$(move_answer ABC-122 Backlog '' "[$(move_card ABC-123 Backlog),$(move_card ABC-124 'In Progress')]")" \
    "$(moved_answer Todo)"
  out=$("$E" linear move ABC-122 approved) || fail "linear move approved exited non-zero: $out"
  [ "$(curl_count)" = 3 ] || fail "asked Linear $(curl_count) times, not 3: $(curl_calls)"
  case $(changes_sent | tr '\n' ' ') in
    *'"id":"id-ABC-122"'*'"stateId":"s-todo"'*'"id":"id-ABC-123"'*'"stateId":"s-todo"'*) ;;
    *) fail "did not move the card, then its sub-issue in Backlog, to Todo: $(changes_sent)" ;;
  esac
  [ "$out" = 'ABC-122 moved to Todo in Linear (it was Backlog)
ABC-123 moved to Todo in Linear (it was Backlog)
ABC-124 stays in In Progress, which is past Todo: a card only moves forward' ] || fail "did not say what happened to each card: $out"
}

# The same in a team like PHY's: from Triage to Ready for Dev.
linear_move_moves_an_approved_card_to_ready_for_dev() {
  saved_key; stub_linear
  linear_answers "$(move_answer ABC-122 Triage "$PHY_STATUSES")" "$(moved_answer 'Ready for Dev' "$PHY_STATUSES")"
  out=$("$E" linear move ABC-122 approved) || fail "linear move approved exited non-zero: $out"
  case $(changes_sent) in *'"stateId":"p-ready"'*) ;; *) fail "did not move the card to Ready for Dev: $(changes_sent)" ;; esac
  [ "$out" = 'ABC-122 moved to Ready for Dev in Linear (it was Triage)' ] || fail "did not say the card moved: $out"
}

# A sub-issue that cannot be moved fails the command, which still says what
# happened to each card, and still moves the ones it can.
linear_move_fails_when_a_slice_cannot_be_moved() {
  saved_key; stub_linear
  linear_answers "$(move_answer ABC-122 Backlog '' "[$(move_card ABC-123 Backlog)]")" "$(moved_answer Todo)" "$NO_WRITE"
  linear_status_at 3 400
  out=$("$E" linear move ABC-122 approved 2>"$TMP/err") && fail "exited zero when a sub-issue was not moved"
  [ "$out" = 'ABC-122 moved to Todo in Linear (it was Backlog)' ] || fail "did not say the card moved: $out"
  [ "$(cat "$TMP/err")" = 'ocnus: ABC-123 was not moved in Linear: Linear answered with an error: Invalid scope: `write` required' ] ||
    fail "did not say the sub-issue was not moved, and why: $(cat "$TMP/err")"
}

# The rules of a move hold for review too: a card that is done or canceled
# is never moved.
linear_move_never_moves_a_closed_card() {
  saved_key; stub_linear
  linear_answers "$(move_answer ABC-122 Done)"
  out=$("$E" linear move ABC-122 review 2>&1) || fail "linear move exited non-zero: $out"
  [ -z "$(changes_sent)" ] || fail "asked Linear to change the card: $(changes_sent)"
  case $out in *"ABC-122 stays in Done, which is closed"*) ;; *) fail "did not say why the card stays: $out" ;; esac
}

# The move is the command's whole work, so a move that fails exits non-zero,
# saying that the card was not moved and why.
linear_move_fails_when_linear_is_out_of_reach() {
  saved_key; stub_linear
  echo 6 > "$TMP/linear/exit"
  out=$("$E" linear move ABC-122 review 2>&1) && fail "exited zero when Linear was out of reach: $out"
  case $out in
    *"ABC-122 was not moved in Linear: could not reach Linear (curl: (6) Could not resolve host: api.linear.app)"*) ;;
    *) fail "did not say the card was not moved, and why: $out" ;;
  esac
}

linear_move_fails_when_linear_refuses_the_change() {
  saved_key; stub_linear
  linear_answers "$(move_answer ABC-122 'In Progress')" "$NO_WRITE"
  linear_status_at 2 400
  out=$("$E" linear move ABC-122 review 2>&1) && fail "exited zero when Linear refused the move: $out"
  case $out in
    *'ABC-122 was not moved in Linear: Linear answered with an error: Invalid scope: `write` required'*) ;;
    *) fail "did not say the card was not moved, and why: $out" ;;
  esac
}

linear_move_refuses_what_is_not_a_move() {
  saved_key; stub_linear
  out=$("$E" linear move ABC-122 todo 2>&1) && fail "accepted the move 'todo'"
  case $out in *approved*started*review*done*) ;; *) fail "did not name the moves there are: $out" ;; esac
  "$E" linear move ABC-122 >/dev/null 2>&1 && fail "accepted no move"
  "$E" linear move >/dev/null 2>&1 && fail "accepted no card"
  out=$("$E" linear move ABC review 2>&1) && fail "accepted the card 'ABC'"
  case $out in *"not a card ID"*) ;; *) fail "did not say ABC is not a card ID: $out" ;; esac
  [ "$(curl_count)" = 0 ] || fail "asked Linear about a move that is not one: $(curl_calls)"
}

MOVE_CASES="linear_move_moves_a_card_to_review linear_move_moves_a_card_to_review_in_a_team_of_other_names
  linear_move_takes_the_last_started_status_by_place
  linear_move_leaves_a_card_in_a_teams_only_started_status linear_move_takes_started_and_done
  linear_move_moves_an_approved_card_and_its_slices linear_move_moves_an_approved_card_to_ready_for_dev
  linear_move_fails_when_a_slice_cannot_be_moved
  linear_move_never_moves_a_closed_card linear_move_fails_when_linear_is_out_of_reach
  linear_move_fails_when_linear_refuses_the_change linear_move_refuses_what_is_not_a_move
  linear_move_moves_a_slices_parent_to_started linear_move_moves_a_parent_to_done_once_its_slices_are_closed
  linear_move_leaves_a_parent_with_open_slices linear_move_moves_no_parent_back
  linear_move_leaves_the_parent_of_a_slice_it_could_not_move
  linear_move_leaves_a_parent_with_more_slices_than_it_reads"

REVIEW_CASES="linear_section_refuses_a_body_with_its_own_heading linear_section_replace_refuses_a_card_without_the_section
  linear_section_refuses_a_second_breakdown linear_section_fails_when_linear_has_the_section_twice
  linear_section_replaces_a_section_folded_with_the_other_mark linear_section_replaces_an_open_breakdown_with_a_section_below
  linear_section_replaces_a_breakdown_with_a_top_heading_below linear_section_refuses_to_replace_a_fold_that_is_never_closed
  linear_section_skips_a_heading_in_a_code_block linear_section_reads_a_description_with_cr_line_ends
  linear_section_takes_a_description_with_crlf_line_ends
  linear_type_prefers_the_teams_label_to_the_workspaces linear_type_asks_only_for_the_teams_and_the_workspaces_labels
  linear_type_takes_off_every_other_type linear_type_fails_when_linear_drops_another_label"

WRITE_CASES="$REVIEW_CASES linear_type_sets_the_type_and_keeps_the_other_labels linear_type_takes_a_workspace_label
  linear_type_leaves_a_card_that_has_the_type_already linear_type_refuses_a_team_without_the_label
  linear_type_refuses_a_type_that_is_not_one linear_type_refuses_a_card_linear_does_not_have
  linear_type_fails_when_linear_keeps_another_type
  linear_section_adds_a_collapsed_section_below_the_description linear_section_writes_the_breakdown_open
  linear_section_writes_into_an_empty_description linear_section_refuses_a_second_section_of_the_same_name
  linear_section_replaces_a_section_in_place linear_section_replaces_the_open_breakdown
  linear_section_fails_when_the_text_above_changed linear_section_accepts_linears_rewriting_of_the_section
  linear_section_refuses_what_is_not_a_section
  linear_section_adds_the_review_folded_after_the_breakdown linear_section_replaces_the_review_in_place
  linear_section_review_with_a_key_without_write_says_so"

# --- making a card's slices: linear slices ----------------------------------

# The slices sdlc-breakdown gives for card ABC-122: a line "<n>. <name>" for
# each, and its description indented below it, here with a blank line
# between two slices and a description of two lines.
SLICES='1. Staff can add a note to an order
   A staff member can add a note to an order and see the notes on it.
2. Staff can edit and delete their own notes
   A staff member can change or remove a note they wrote.

3. A note can be shown to the customer
   A staff member can mark a note as one the customer sees,
   and the customer sees it on their order page.'
SLICE_1='Staff can add a note to an order'
SLICE_2='Staff can edit and delete their own notes'
SLICE_3='A note can be shown to the customer'

# Linear's answer to the slices' question: card ABC-122, in team ABC, with
# a Bug label and the type $1 (a label in the Type group, none when it is
# empty, feat when it is not given), and its sub-issues ($2, a JSON list of
# slice_child's, or none). $3, a jq filter, changes the card before it is
# sent.
slices_answer() {
  jq -cn --arg type "${1-feat}" --argjson subs "${2:-[]}" '
    {id: "uuid-122", identifier: "ABC-122", parent: null, team: {id: "team-abc", key: "ABC"},
     labels: {nodes: ([{id: "abc-bug", name: "Bug", parent: null}]
       + (if $type == "" then [] else [{id: ("abc-" + $type), name: $type, parent: {name: "Type"}}] end))},
     children: {nodes: $subs, pageInfo: {hasNextPage: false}}}
    | '"${3:-.}"'
    | {data: {issues: {nodes: [.]}}}'
}
# A sub-issue of ABC-122 as the slices' question lists it: ABC-$1, titled
# $2, and blocked by the cards whose numbers are in $3, apart by spaces. Each
# also has a relation of another kind, which is no blocker.
slice_child() {
  jq -cn --arg n "$1" --arg title "$2" --arg blockers "${3:-}" '
    {id: ("uuid-" + $n), identifier: ("ABC-" + $n), title: $title,
     inverseRelations: {nodes: ([{type: "related", issue: {id: "uuid-999"}}]
       + [$blockers | split(" ")[] | select(. != "") | {type: "blocks", issue: {id: ("uuid-" + .)}}])}}'
}
# Linear's answer to making a slice: ABC-$1, titled $2, a sub-issue of
# ABC-122 of the type $3 (feat when it is not given).
slice_made() {
  jq -cn --arg n "$1" --arg title "$2" --arg type "${3:-feat}" '
    {data: {issueCreate: {success: true, issue: {id: ("uuid-" + $n), identifier: ("ABC-" + $n), title: $title,
      parent: {id: "uuid-122"}, labels: {nodes: [{id: "abc-bug"}, {id: ("abc-" + $type)}]}}}}}'
}
# Linear's answer to marking ABC-$2 as blocked by ABC-$1.
slice_blocked() {
  jq -cn --arg from "$1" --arg to "$2" '
    {data: {issueRelationCreate: {success: true, issueRelation: {type: "blocks",
      issue: {id: ("uuid-" + $from)}, relatedIssue: {id: ("uuid-" + $to)}}}}}'
}
# What each question of one kind sent, one line each, in order: the input of
# each slice made (issueCreate), or of each blocker (issueRelationCreate).
sent_inputs() {
  local n=1 count
  count=$(curl_count)
  while [ "$n" -le "$count" ]; do
    sent_body "$n" | jq -c --arg m "$1" 'select(.query | contains($m)) | .variables.input
      | if $m == "issueCreate" then {teamId, parentId, labelIds, title, description}
        else {issueId, relatedIssueId, type} end'
    n=$((n + 1))
  done
}

# Each slice is made under the card, in order: the card's team, its type
# alone of its labels, the slice's name and description. Each but the first
# is then marked as blocked by the slice before it.
linear_slices_makes_each_slice_under_the_card() {
  saved_key; stub_linear
  linear_answers "$(slices_answer)" \
    "$(slice_made 123 "$SLICE_1")" \
    "$(slice_made 124 "$SLICE_2")" "$(slice_blocked 123 124)" \
    "$(slice_made 125 "$SLICE_3")" "$(slice_blocked 124 125)"
  out=$(printf '%s\n' "$SLICES" | "$E" linear slices abc-122) || fail "linear slices exited non-zero: $out"
  [ "$(curl_count)" = 6 ] || fail "asked Linear $(curl_count) times, not 6: $(curl_calls)"
  [ "$(sent_body 1 | jq -c '.variables')" = '{"team":"ABC","number":122}' ] ||
    fail "did not ask for the card by its team and number: $(sent_body 1)"
  got=$(sent_inputs issueCreate)
  want="{\"teamId\":\"team-abc\",\"parentId\":\"uuid-122\",\"labelIds\":[\"abc-feat\"],\"title\":\"$SLICE_1\",\"description\":\"A staff member can add a note to an order and see the notes on it.\"}
{\"teamId\":\"team-abc\",\"parentId\":\"uuid-122\",\"labelIds\":[\"abc-feat\"],\"title\":\"$SLICE_2\",\"description\":\"A staff member can change or remove a note they wrote.\"}
{\"teamId\":\"team-abc\",\"parentId\":\"uuid-122\",\"labelIds\":[\"abc-feat\"],\"title\":\"$SLICE_3\",\"description\":\"A staff member can mark a note as one the customer sees,\\nand the customer sees it on their order page.\"}"
  [ "$got" = "$want" ] || fail "made the slices with: $got"
  # The first slice is blocked by nothing; each later one by the one before.
  got=$(sent_inputs issueRelationCreate)
  want='{"issueId":"uuid-123","relatedIssueId":"uuid-124","type":"blocks"}
{"issueId":"uuid-124","relatedIssueId":"uuid-125","type":"blocks"}'
  [ "$got" = "$want" ] || fail "set the blockers: $got"
  # A slice is blocked only once the slice before it is made.
  case $(curl_calls | sed -n '4p') in *issueRelationCreate*) ;; *) fail "did not block slice 2 right after making it: $(curl_calls)" ;; esac
  [ "$out" = "Slice 1 of 3: ABC-123 $SLICE_1 (made)
Slice 2 of 3: ABC-124 $SLICE_2 (made, blocked by ABC-123)
Slice 3 of 3: ABC-125 $SLICE_3 (made, blocked by ABC-124)" ] || fail "did not say what it made: $out"
}

# A run that stopped partway left slices 1 and 2, but not 2's blocker, and
# someone has made a sub-issue by hand. A run again makes slice 3 alone, adds
# the blocker, and names the other sub-issue, which it leaves alone. A run
# when all are there makes nothing.
linear_slices_makes_only_the_missing_slices() {
  saved_key; stub_linear
  linear_answers "$(slices_answer feat "[$(slice_child 123 "$SLICE_1"),$(slice_child 130 'Fix the notes font'),$(slice_child 124 "$SLICE_2")]")" \
    "$(slice_blocked 123 124)" "$(slice_made 125 "$SLICE_3")" "$(slice_blocked 124 125)"
  out=$(printf '%s\n' "$SLICES" | "$E" linear slices ABC-122) || fail "linear slices exited non-zero: $out"
  [ "$(curl_count)" = 4 ] || fail "asked Linear $(curl_count) times, not 4: $(curl_calls)"
  got=$(sent_inputs issueCreate | jq -r '.title')
  [ "$got" = "$SLICE_3" ] || fail "made slices other than slice 3: $got"
  got=$(sent_inputs issueRelationCreate)
  want='{"issueId":"uuid-123","relatedIssueId":"uuid-124","type":"blocks"}
{"issueId":"uuid-124","relatedIssueId":"uuid-125","type":"blocks"}'
  [ "$got" = "$want" ] || fail "set the blockers: $got"
  ! curl_calls | grep -q 'uuid-130' || fail "changed the sub-issue made by hand: $(curl_calls)"
  [ "$out" = "Slice 1 of 3: ABC-123 $SLICE_1 (there already)
Slice 2 of 3: ABC-124 $SLICE_2 (there already, now blocked by ABC-123)
Slice 3 of 3: ABC-125 $SLICE_3 (made, blocked by ABC-124)
Left alone: ABC-130 Fix the notes font, a sub-issue of ABC-122 that is not one of its slices" ] ||
    fail "did not say what it made and what it left: $out"
  fresh_answers "$(slices_answer feat "[$(slice_child 123 "$SLICE_1"),$(slice_child 124 "$SLICE_2" 123),$(slice_child 125 "$SLICE_3" 124)]")"
  out=$(printf '%s\n' "$SLICES" | "$E" linear slices ABC-122) || fail "linear slices exited non-zero with every slice there: $out"
  [ "$(curl_count)" = 1 ] || fail "changed something with every slice there: $(curl_calls)"
  [ "$out" = "Slice 1 of 3: ABC-123 $SLICE_1 (there already)
Slice 2 of 3: ABC-124 $SLICE_2 (there already)
Slice 3 of 3: ABC-125 $SLICE_3 (there already)" ] || fail "did not say every slice is there: $out"
}

# Linear goes after slice 2 is made and before it is blocked. The command
# says what it made, and why it stopped; a run again finds slices 1 and 2 by
# their names and makes the rest.
linear_slices_says_what_it_made_when_linear_goes_partway() {
  saved_key; stub_linear
  linear_answers "$(slices_answer)" "$(slice_made 123 "$SLICE_1")" "$(slice_made 124 "$SLICE_2")"
  linear_gone_from 4
  out=$(printf '%s\n' "$SLICES" | "$E" linear slices ABC-122 2>"$TMP/err") && fail "exited zero when Linear went partway"
  [ "$out" = "Slice 1 of 3: ABC-123 $SLICE_1 (made)" ] || fail "did not say what it made: $out"
  case $(cat "$TMP/err") in
    *"made slice 2 of 3, $SLICE_2, as ABC-124, but could not mark it as blocked by ABC-123: could not reach Linear (curl: (6) Could not resolve host: api.linear.app)"*"Run this again with the same slices"*) ;;
    *) fail "did not say where it stopped, and to run it again: $(cat "$TMP/err")" ;;
  esac
  # Linear is back.
  rm -f "$TMP/linear/exit-from"
  fresh_answers "$(slices_answer feat "[$(slice_child 123 "$SLICE_1"),$(slice_child 124 "$SLICE_2")]")" \
    "$(slice_blocked 123 124)" "$(slice_made 125 "$SLICE_3")" "$(slice_blocked 124 125)"
  out=$(printf '%s\n' "$SLICES" | "$E" linear slices ABC-122) || fail "the run again exited non-zero: $out"
  [ "$(sent_inputs issueCreate | jq -r '.title')" = "$SLICE_3" ] || fail "the run again made: $(sent_inputs issueCreate)"
  case $out in *"Slice 3 of 3: ABC-125 $SLICE_3 (made, blocked by ABC-124)") ;; *) fail "the run again did not make slice 3: $out" ;; esac
}

# A key with Read permission alone reads the card, and is refused the first
# slice. The command says what Linear said, so the skill can make the slices
# with its own tools, and it makes nothing more.
linear_slices_with_a_key_without_write_says_so() {
  saved_key; stub_linear
  linear_answers "$(slices_answer)" "$NO_WRITE"
  linear_status_at 2 400
  out=$(printf '%s\n' "$SLICES" | "$E" linear slices ABC-122 2>&1) && fail "exited zero when Linear refused the change: $out"
  case $out in
    *'Linear answered with an error: Invalid scope: `write` required'*) ;;
    *) fail "did not say Linear answered with an error: $out" ;;
  esac
  case $out in *'Slice 1 of 3:'*) fail "said it made a slice: $out" ;; esac
  [ "$(curl_count)" = 2 ] || fail "went on after Linear refused the first slice: $(curl_calls)"
}

# Every slice's name and description are checked before Linear is asked.
linear_slices_refuses_what_is_not_a_list_of_slices() {
  saved_key; stub_linear
  local bad
  for bad in "1. $SLICE_1
   One slice alone." \
    "1. $SLICE_1
   First.
3. $SLICE_3
   Third." \
    "1. $SLICE_1
   First.
2. $SLICE_1
   The same name." \
    "1. $SLICE_1
   First.
2. $SLICE_2" \
    "1. $SLICE_1
   First.
This line is in no slice.
2. $SLICE_2
   Second." \
    "Slices:
1. $SLICE_1
   First.
2. $SLICE_2
   Second." \
    "1.
   First.
2. $SLICE_2
   Second." \
    ''; do
    out=$(printf '%s\n' "$bad" | "$E" linear slices ABC-122 2>&1) && fail "accepted the slices: $bad"
    case $out in *"Nothing was made"*) ;; *) fail "did not say nothing was made: $out" ;; esac
  done
  printf '%s\n' "$SLICES" | "$E" linear slices ABC >/dev/null 2>&1 && fail "accepted the card 'ABC'"
  printf '%s\n' "$SLICES" | "$E" linear slices >/dev/null 2>&1 && fail "accepted no card"
  printf '%s\n' "$SLICES" | "$E" linear slices ABC-122 --replace >/dev/null 2>&1 && fail "accepted --replace"
  [ "$(curl_count)" = 0 ] || fail "asked Linear before refusing: $(curl_calls)"
}

# Each refusal names what is wrong.
linear_slices_says_what_is_wrong_with_the_slices() {
  saved_key; stub_linear
  out=$(printf '%s\n' "1. $SLICE_1" '   First.' | "$E" linear slices ABC-122 2>&1)
  case $out in *"two slices or more"*) ;; *) fail "did not ask for two slices or more: $out" ;; esac
  out=$(printf '%s\n' "1. $SLICE_1" '   First.' "3. $SLICE_3" '   Third.' | "$E" linear slices ABC-122 2>&1)
  case $out in *"numbered 1, 3"*) ;; *) fail "did not give the numbers out of order: $out" ;; esac
  out=$(printf '%s\n' "1. $SLICE_1" '   First.' "2. $SLICE_1" '   Again.' | "$E" linear slices ABC-122 2>&1)
  case $out in *"'$SLICE_1' is given twice"*) ;; *) fail "did not name the slice given twice: $out" ;; esac
  out=$(printf '%s\n' "1. $SLICE_1" '   First.' "2. $SLICE_2" | "$E" linear slices ABC-122 2>&1)
  case $out in *"slice 2, $SLICE_2, has no description"*) ;; *) fail "did not name the slice with no description: $out" ;; esac
  out=$(printf '%s\n' "1. $SLICE_1" '   First.' 'Stray.' "2. $SLICE_2" '   Second.' | "$E" linear slices ABC-122 2>&1)
  case $out in *"line 3 "*) ;; *) fail "did not name the line in no slice: $out" ;; esac
  [ "$(curl_count)" = 0 ] || fail "asked Linear before refusing: $(curl_calls)"
}

# The card has to have one type, since each slice gets it.
linear_slices_refuses_a_card_with_no_type() {
  saved_key; stub_linear
  linear_answers "$(slices_answer '')"
  out=$(printf '%s\n' "$SLICES" | "$E" linear slices ABC-122 2>&1) && fail "exited zero for a card with no type"
  case $out in *"ABC-122 has no type"*"ocnus linear type ABC-122"*"Nothing was made"*) ;; *) fail "did not say the card has no type: $out" ;; esac
  [ "$(curl_count)" = 1 ] || fail "made something: $(curl_calls)"
  fresh_answers "$(slices_answer feat '' '.labels.nodes += [{id: "abc-fix", name: "fix", parent: {name: "Type"}}]')"
  out=$(printf '%s\n' "$SLICES" | "$E" linear slices ABC-122 2>&1) && fail "exited zero for a card with two types"
  case $out in *"more than one type"*feat*fix*) ;; *) fail "did not say the card has two types: $out" ;; esac
  [ "$(curl_count)" = 1 ] || fail "made something: $(curl_calls)"
}

# Slices go one level deep.
linear_slices_refuses_a_card_that_is_a_sub_issue() {
  saved_key; stub_linear
  linear_answers "$(slices_answer feat '' '.parent = {identifier: "ABC-100"}')"
  out=$(printf '%s\n' "$SLICES" | "$E" linear slices ABC-122 2>&1) && fail "exited zero for a sub-issue"
  case $out in *"ABC-122 is itself a sub-issue, of ABC-100"*"Nothing was made"*) ;; *) fail "did not say the card is a sub-issue: $out" ;; esac
  [ "$(curl_count)" = 1 ] || fail "made something: $(curl_calls)"
}

# Two sub-issues of one slice's name: neither can be told for the slice.
linear_slices_refuses_two_sub_issues_of_a_slices_name() {
  saved_key; stub_linear
  linear_answers "$(slices_answer feat "[$(slice_child 123 "$SLICE_1"),$(slice_child 126 "$SLICE_1")]")"
  out=$(printf '%s\n' "$SLICES" | "$E" linear slices ABC-122 2>&1) && fail "exited zero with two sub-issues of one name"
  case $out in *"two sub-issues titled '$SLICE_1'"*ABC-123*ABC-126*"Nothing was made"*) ;; *) fail "did not name the two sub-issues: $out" ;; esac
  [ "$(curl_count)" = 1 ] || fail "made something: $(curl_calls)"
}

linear_slices_refuses_a_card_linear_does_not_have() {
  saved_key; stub_linear
  linear_answers "$NO_CARD"
  out=$(printf '%s\n' "$SLICES" | "$E" linear slices ABC-999 2>&1) && fail "exited zero for a card Linear does not have"
  case $out in *"Linear has no card ABC-999"*) ;; *) fail "did not say Linear has no such card: $out" ;; esac
  [ "$(curl_count)" = 1 ] || fail "made something: $(curl_calls)"
  # A card with more sub-issues than are read: which slices are there is not known.
  fresh_answers "$(slices_answer feat '' '.children.pageInfo.hasNextPage = true')"
  out=$(printf '%s\n' "$SLICES" | "$E" linear slices ABC-122 2>&1) && fail "exited zero with more sub-issues than it read"
  case $out in *"more than 50 sub-issues"*"Nothing was made"*) ;; *) fail "did not say the card has more sub-issues than it reads: $out" ;; esac
  [ "$(curl_count)" = 1 ] || fail "made something: $(curl_calls)"
}

# What Linear made is read back: a sub-issue of the card, with the slice's
# name and the card's type, and the blocker asked for.
linear_slices_checks_what_linear_made() {
  saved_key; stub_linear
  linear_answers "$(slices_answer)" "$(slice_made 123 "$SLICE_1" fix)"
  out=$(printf '%s\n' "$SLICES" | "$E" linear slices ABC-122 2>&1) && fail "exited zero when Linear made the slice of another type"
  case $out in *"ABC-123"*"without the type feat"*) ;; *) fail "did not say the slice lacks the type: $out" ;; esac
  [ "$(curl_count)" = 2 ] || fail "went on after a slice made wrong: $(curl_calls)"
  fresh_answers "$(slices_answer)" "$(slice_made 123 "$SLICE_1" | jq -c '.data.issueCreate.issue.parent = null')"
  out=$(printf '%s\n' "$SLICES" | "$E" linear slices ABC-122 2>&1) && fail "exited zero when Linear made the slice under no card"
  case $out in *"ABC-123"*"not as a sub-issue of ABC-122"*) ;; *) fail "did not say the slice is not under the card: $out" ;; esac
  fresh_answers "$(slices_answer)" "$(slice_made 123 'Another title')"
  out=$(printf '%s\n' "$SLICES" | "$E" linear slices ABC-122 2>&1) && fail "exited zero when Linear made the slice with another title"
  case $out in *"ABC-123"*"Another title"*) ;; *) fail "did not say the slice has another title: $out" ;; esac
  fresh_answers "$(slices_answer)" "$(slice_made 123 "$SLICE_1")" "$(slice_made 124 "$SLICE_2")" "$(slice_blocked 123 125)"
  out=$(printf '%s\n' "$SLICES" | "$E" linear slices ABC-122 2>&1) && fail "exited zero when Linear set another blocker"
  case $out in *"did not mark ABC-124 as blocked by ABC-123"*) ;; *) fail "did not say the blocker is not there: $out" ;; esac
}

SLICE_CASES="linear_slices_makes_each_slice_under_the_card linear_slices_makes_only_the_missing_slices
  linear_slices_says_what_it_made_when_linear_goes_partway linear_slices_with_a_key_without_write_says_so
  linear_slices_refuses_what_is_not_a_list_of_slices linear_slices_says_what_is_wrong_with_the_slices
  linear_slices_refuses_a_card_with_no_type linear_slices_refuses_a_card_that_is_a_sub_issue
  linear_slices_refuses_two_sub_issues_of_a_slices_name linear_slices_refuses_a_card_linear_does_not_have
  linear_slices_checks_what_linear_made"

# --- recording blockers: linear block ---------------------------------------

# Linear's answer to linear block's question about the card $1, like
# ABC-122: its id, uuid-<card>, and the cards that block it, $2, their IDs
# apart by spaces. It is also related to ABC-999, which blocks nothing.
block_read() {
  jq -cn --arg card "$1" --arg blockers "${2:-}" '
    {data: {issues: {nodes: [{id: ("uuid-" + $card), identifier: $card,
      inverseRelations: {nodes: ([{type: "related", issue: {id: "uuid-ABC-999"}}]
          + [$blockers | split(" ")[] | select(. != "") | {type: "blocks", issue: {id: ("uuid-" + .)}}]),
        pageInfo: {hasNextPage: false}}}]}}}'
}
# Linear's answer to recording the card $1 as blocking the card $2.
block_made() {
  jq -cn --arg from "$1" --arg to "$2" '
    {data: {issueRelationCreate: {success: true, issueRelation: {type: "blocks",
      issue: {id: ("uuid-" + $from)}, relatedIssue: {id: ("uuid-" + $to)}}}}}'
}

# Each card is read first, the card and then each blocker, by its team and
# number. Then each blocker the card lacks is recorded, from the blocker to
# the card, and one it has already is skipped. A blocker given twice is
# recorded once, and a relation of another kind is not a blocker. Nothing is
# ever removed. A run again with every blocker there records nothing.
linear_block_records_each_blocker_the_card_lacks() {
  saved_key; stub_linear
  linear_answers "$(block_read ABC-122 ABC-120)" "$(block_read ABC-120)" "$(block_read XYZ-7)" "$(block_read ABC-121)" \
    "$(block_made XYZ-7 ABC-122)" "$(block_made ABC-121 ABC-122)"
  out=$("$E" linear block abc-122 ABC-120 xyz-7 ABC-121 XYZ-7) || fail "linear block exited non-zero: $out"
  [ "$(curl_count)" = 6 ] || fail "asked Linear $(curl_count) times, not 6: $(curl_calls)"
  got=$(for n in 1 2 3 4; do sent_body "$n" | jq -c '.variables'; done)
  want='{"team":"ABC","number":122}
{"team":"ABC","number":120}
{"team":"XYZ","number":7}
{"team":"ABC","number":121}'
  [ "$got" = "$want" ] || fail "did not read each card by its team and number: $got"
  got=$(sent_inputs issueRelationCreate)
  want='{"issueId":"uuid-XYZ-7","relatedIssueId":"uuid-ABC-122","type":"blocks"}
{"issueId":"uuid-ABC-121","relatedIssueId":"uuid-ABC-122","type":"blocks"}'
  [ "$got" = "$want" ] || fail "recorded the blockers: $got"
  ! curl_calls | grep -q issueRelationDelete || fail "removed a relation: $(curl_calls)"
  ! curl_calls | grep -q issueRelationUpdate || fail "changed a relation: $(curl_calls)"
  [ "$out" = 'ABC-122 is blocked by ABC-120 already
ABC-122 is now blocked by XYZ-7
ABC-122 is now blocked by ABC-121' ] || fail "did not say what it recorded: $out"
  fresh_answers "$(block_read ABC-122 'ABC-120 XYZ-7 ABC-121')" "$(block_read ABC-120)" "$(block_read XYZ-7)" "$(block_read ABC-121)"
  out=$("$E" linear block ABC-122 ABC-120 XYZ-7 ABC-121) || fail "linear block exited non-zero with every blocker there: $out"
  [ "$(curl_count)" = 4 ] || fail "changed something with every blocker there: $(curl_calls)"
  [ "$out" = 'ABC-122 is blocked by ABC-120 already
ABC-122 is blocked by XYZ-7 already
ABC-122 is blocked by ABC-121 already' ] || fail "did not say every blocker is there: $out"
}

# What Linear recorded is read back: a relation of the kind blocks, from the
# blocker to the card.
linear_block_checks_what_linear_recorded() {
  local answer
  saved_key; stub_linear
  for answer in "$(block_made ABC-121 ABC-123)" "$(block_made ABC-122 ABC-121)" \
      "$(block_made ABC-121 ABC-122 | jq -c '.data.issueRelationCreate.issueRelation.type = "related"')" \
      '{"data":{"issueRelationCreate":{"success":true,"issueRelation":null}}}'; do
    fresh_answers "$(block_read ABC-122)" "$(block_read ABC-121)" "$answer"
    out=$("$E" linear block ABC-122 ABC-121 2>&1) && fail "exited zero when Linear's answer was: $answer"
    case $out in *"did not record ABC-121 as blocking ABC-122"*) ;; *) fail "did not say the blocker is not there: $out" ;; esac
  done
}

# A card cannot block itself, by its ID in any case or by what Linear says
# it is. The command says so before it records anything.
linear_block_refuses_a_card_blocking_itself() {
  saved_key; stub_linear
  out=$("$E" linear block ABC-122 abc-122 2>&1) && fail "exited zero for a card blocking itself"
  case $out in *"ABC-122 cannot block itself"*"Nothing was recorded"*) ;; *) fail "did not say a card cannot block itself: $out" ;; esac
  "$E" linear block ABC-122 ABC-121 ABC-122 >/dev/null 2>&1 && fail "exited zero for a card among its own blockers"
  [ "$(curl_count)" = 0 ] || fail "asked Linear before refusing: $(curl_calls)"
  # Two IDs that Linear finds as one card.
  linear_answers "$(block_read ABC-122)" "$(block_read ABC-122 | jq -c '.data.issues.nodes[0].identifier = "ABC-121"')"
  out=$("$E" linear block ABC-122 ABC-121 2>&1) && fail "exited zero for two IDs of one card"
  case $out in *"cannot block itself"*"Nothing was recorded"*) ;; *) fail "did not say a card cannot block itself: $out" ;; esac
  ! curl_calls | grep -q issueRelationCreate || fail "recorded a card as its own blocker: $(curl_calls)"
}

# Every ID is checked before Linear is asked.
linear_block_refuses_what_is_not_a_block() {
  saved_key; stub_linear
  "$E" linear block >/dev/null 2>&1 && fail "accepted no card"
  out=$("$E" linear block ABC-122 2>&1) && fail "accepted a card with no blocker"
  case $out in *'usage: ocnus linear block <card> <blocker>'*) ;; *) fail "did not give the usage: $out" ;; esac
  out=$("$E" linear block ABC ABC-121 2>&1) && fail "accepted the card 'ABC'"
  case $out in *"'ABC' is not a card ID"*"Nothing was recorded"*) ;; *) fail "did not name the card that is not one: $out" ;; esac
  out=$("$E" linear block ABC-122 ABC-121 ABC- 2>&1) && fail "accepted the blocker 'ABC-'"
  case $out in *"'ABC-' is not a card ID"*"Nothing was recorded"*) ;; *) fail "did not name the blocker that is not one: $out" ;; esac
  "$E" linear block ABC-122 --replace >/dev/null 2>&1 && fail "accepted --replace"
  [ "$(curl_count)" = 0 ] || fail "asked Linear before refusing: $(curl_calls)"
}

# A card or a blocker Linear does not have stops the command before it
# records anything.
linear_block_refuses_a_card_linear_does_not_have() {
  saved_key; stub_linear
  linear_answers "$NO_CARD"
  out=$("$E" linear block ABC-999 ABC-121 2>&1) && fail "exited zero for a card Linear does not have"
  case $out in *"Linear has no card ABC-999"*"Nothing was recorded"*) ;; *) fail "did not say Linear has no such card: $out" ;; esac
  [ "$(curl_count)" = 1 ] || fail "asked Linear $(curl_count) times, not once: $(curl_calls)"
  fresh_answers "$(block_read ABC-122)" "$(block_read ABC-121)" "$NO_CARD"
  out=$("$E" linear block ABC-122 ABC-121 ABC-998 2>&1) && fail "exited zero for a blocker Linear does not have"
  case $out in *"Linear has no card ABC-998"*"Nothing was recorded"*) ;; *) fail "did not say Linear has no such blocker: $out" ;; esac
  ! curl_calls | grep -q issueRelationCreate || fail "recorded a blocker: $(curl_calls)"
}

# Linear goes after the first blocker is recorded. The command says what it
# recorded, and why it stopped; a run again skips the blocker there now and
# records the rest.
linear_block_says_what_it_recorded_when_linear_goes_partway() {
  saved_key; stub_linear
  linear_answers "$(block_read ABC-122)" "$(block_read ABC-120)" "$(block_read ABC-121)" "$(block_made ABC-120 ABC-122)"
  linear_gone_from 5
  out=$("$E" linear block ABC-122 ABC-120 ABC-121 2>"$TMP/err") && fail "exited zero when Linear went partway"
  [ "$out" = 'ABC-122 is now blocked by ABC-120' ] || fail "did not say what it recorded: $out"
  case $(cat "$TMP/err") in
    *"could not record ABC-121 as blocking ABC-122: could not reach Linear"*"Run this again with the same cards"*) ;;
    *) fail "did not say where it stopped, and to run it again: $(cat "$TMP/err")" ;;
  esac
  rm -f "$TMP/linear/exit-from"
  fresh_answers "$(block_read ABC-122 ABC-120)" "$(block_read ABC-120)" "$(block_read ABC-121)" "$(block_made ABC-121 ABC-122)"
  out=$("$E" linear block ABC-122 ABC-120 ABC-121) || fail "the run again exited non-zero: $out"
  [ "$(sent_inputs issueRelationCreate)" = '{"issueId":"uuid-ABC-121","relatedIssueId":"uuid-ABC-122","type":"blocks"}' ] ||
    fail "the run again recorded: $(sent_inputs issueRelationCreate)"
  [ "$out" = 'ABC-122 is blocked by ABC-120 already
ABC-122 is now blocked by ABC-121' ] || fail "the run again said: $out"
}

# A key with Read permission alone reads the cards, and is refused the first
# blocker. The command says what Linear said, so the skill can record the
# blockers with its own tools.
linear_block_with_a_key_without_write_says_so() {
  saved_key; stub_linear
  linear_answers "$(block_read ABC-122)" "$(block_read ABC-121)" "$NO_WRITE"
  linear_status_at 3 400
  out=$("$E" linear block ABC-122 ABC-121 2>&1) && fail "exited zero when Linear refused the change: $out"
  case $out in
    *'Linear answered with an error: Invalid scope: `write` required'*) ;;
    *) fail "did not say Linear answered with an error: $out" ;;
  esac
  case $out in *'is now blocked'*) fail "said it recorded a blocker: $out" ;; esac
}

BLOCK_CASES="linear_block_records_each_blocker_the_card_lacks linear_block_checks_what_linear_recorded
  linear_block_refuses_a_card_blocking_itself linear_block_refuses_what_is_not_a_block
  linear_block_refuses_a_card_linear_does_not_have linear_block_says_what_it_recorded_when_linear_goes_partway
  linear_block_with_a_key_without_write_says_so"

# --- the cards a merged card was blocking: what the chain reads -------------

# The space demo, whose team is ABC, with ABC-1's task on the repo api, which
# is on GitHub as acme/api, its pull request merged there, and its agent's
# hand-off that asks the human to merge it. So a pass of ocnus's watch
# records the merge, moves ABC-1 to Done, which Linear answers, then asks
# Linear for the cards ABC-1 was blocking, which Linear answers with $1, and
# each question after that with the answers after it, in order. The watch's
# catch-up has just run, so the pass asks Linear nothing else.
blocks_demo() {
  local api=$HOME/Dev/api
  "$E" space new demo >/dev/null
  mkdir -p "$HOME/Dev"
  git init -q -b main "$api.seed"
  git -C "$api.seed" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  git clone -q --bare "$api.seed" "$api.origin.git"
  git clone -q "$api.origin.git" "$api"
  rm -rf "$api.seed"
  "$E" space add demo "$api" >/dev/null
  "$E" space team demo ABC >/dev/null || fail "could not set demo's team"
  saved_key; stub_linear; stub_core; stub_gh; stub_sleep
  linear_answers "$(card_answer ABC-1 X feat)"
  "$E" task start demo ABC-1 >/dev/null 2>&1 || fail "task start exited non-zero"
  git -C "$api" config "url.$api.origin.git.insteadOf" https://github.com/acme/api.git
  git -C "$api" remote set-url origin https://github.com/acme/api.git
  printf 'step: pr\nstatus: needs-human\nquestion: Merge it.\noptions: merged | stop here\n' |
    "$E" task handoff demo ABC-1 >/dev/null || fail "could not record that the pull request waits"
  gh_answers api "$(pr_answer MERGED https://github.com/acme/api/pull/7 600)"
  rm -rf "$TMP/linear" "$TMP/curl-calls.log" "$TMP/curl-stdin.log"
  stub_linear
  linear_answers "$(move_answer ABC-1 'In Review')" "$(moved_answer Done)" "$@"
  ready_ran 0
}
# One pass of the watch, which records ABC-1's merge. What it said is in
# BLOCKS_OUT, and the flags of the merge, as `task log` shows them, in
# BLOCKS_FLAGS.
blocks_pass() {
  BLOCKS_OUT=$(HC_TERMINAL_ID=t9 "$E" task merges --once 2>&1) || fail "the watch exited non-zero: $BLOCKS_OUT"
  BLOCKS_FLAGS=$("$E" task log demo ABC-1 2>&1 | sed -n '/done, then merged/,$p' | sed -n 's/^ *flags: //p')
  case $("$E" task log demo ABC-1 2>&1) in
    *'done, then merged'*) ;;
    *) fail "the watch did not record the merge: $BLOCKS_OUT" ;;
  esac
}

# Once the watch has recorded a card's merge, it asks Linear once for the
# cards that card was blocking, by the card's team and number, as a card is
# looked up: each one's status, its description, which holds its sections,
# the cards that block it and those that block the card it was sliced from,
# and its sub-issues, and the same for the cards its own parent blocks. The
# key goes to curl on stdin, and the question changes nothing.
linear_blocks_asks_for_the_cards_a_card_blocks() {
  blocks_demo "$(blocks_answer ABC-1 Done)"
  blocks_pass
  local asked want
  asked=$(curl_calls | grep -F relatedIssue)
  [ "$(curl_calls | grep -c relatedIssue)" = 1 ] || fail "did not ask once for the cards ABC-1 blocks: $(curl_calls)"
  [ "$(curl_calls | grep -n relatedIssue | cut -d: -f1)" = 3 ] || fail "did not ask after the card's move: $(curl_calls)"
  case $asked in *'"variables":{"team":"ABC","number":1}'*) ;; *) fail "did not ask by ABC-1's team and number: $asked" ;; esac
  for want in 'issues(first: 1, filter: {team: {key: {eq: $team}}, number: {eq: $number}})' \
    'nodes { identifier state { name type }' 'relations(first: 10) {' 'nodes { type relatedIssue {' \
    'identifier description state { name type }' 'inverseRelations(first: 20) {' \
    'nodes { type issue { identifier state { name type } } } pageInfo { hasNextPage } }' \
    'children(first: 20) {' 'nodes { identifier createdAt description state { name type } } pageInfo { hasNextPage } }' \
    'parent { identifier state { name type }'; do
    case $asked in *"$want"*) ;; *) fail "the question does not hold '$want': $asked" ;; esac
  done
  [ "$(printf '%s' "$asked" | grep -o 'relations(first: 10)' | grep -c '')" = 2 ] ||
    fail "did not ask for the cards the card it was sliced from blocks too: $asked"
  case $asked in *mutation*) fail "the question changes something: $asked" ;; esac
  [ "$(key_given_to_curl)" = "$KEY" ] || fail "curl was not given the key on stdin"
  case $(curl_calls) in *"$KEY"*) fail "passed the key to curl as an argument" ;; esac
  [ "$(curl_count)" = 3 ] || fail "asked Linear $(curl_count) times, not 3: $(curl_calls)"
  [ -z "$BLOCKS_FLAGS" ] || fail "a card that blocks nothing put something on the merge's flags: $BLOCKS_FLAGS"
}

# What it reads from the answer, shown by what the watch says of each card.
# A relation of the kind blocks names a card the merged card blocks, and one
# of another kind does not, so ABC-998 is never judged. A section counts in
# the form Linear's own tools write, with \r at the end of each line, and a
# heading inside a code block does not. A card's blockers are its own and
# those of the card it was sliced from, of the kind blocks alone, so ABC-999
# holds nothing. Its sub-issues are read in the order they were made, not
# Linear's. The cards that the card it was sliced from blocks come too, once
# that card is closed. A card twice in the answer is judged once, and what
# is not a card, or has no card's ID, is left out.
linear_blocks_reads_each_card_as_linear_has_it() {
  local done='{"ABC-1":"Done"}' flags
  blocks_demo "$(blocks_answer ABC-1 Done "[$(waiting_card ABC-5 Todo '{"ABC-1":"Done","ABC-2":"In Progress"}' shown),
    $(waiting_card ABC-6 Todo "$done" fenced),
    $(waiting_card ABC-7 Todo "$done" both ABC-200 '{"ABC-3":"Todo"}'),
    $(waiting_card ABC-30 Todo "$done" both '' '' \
      '[["ABC-33","Backlog","both",3],["ABC-31","Done","both",1],["ABC-32","Backlog","both",2]]')]" \
    ABC-100 Done "[$(waiting_card ABC-50 Backlog '{"ABC-100":"Done"}')]" |
    jq -c '.data.issues.nodes[0].relations.nodes as $n
      | .data.issues.nodes[0].relations.nodes += [$n[1], {type: "blocks", relatedIssue: null},
          ($n[1] | .relatedIssue.identifier = "not a card"), ($n[1] | .relatedIssue.identifier = 7),
          ($n[2] | .type = "duplicate" | .relatedIssue.identifier = "ABC-8")]')" \
    "$(comment_answer ABC-5)" "$(comment_answer ABC-7)"
  blocks_pass
  flags=$BLOCKS_FLAGS
  [ "$flags" = "ABC-5 was not started: ABC-2, in In Progress, still blocks it (a comment on it in Linear says so); ABC-6 was not started: it has no Specification and no Plan; ABC-7 was not started: ABC-3, in Todo, still blocks ABC-200, the card it was sliced from (a comment on it in Linear says so); ABC-30 was not started: its first open slice, ABC-32, is in Backlog, so it is not approved yet; ABC-50 was not started: it is in Backlog, so it is not approved yet" ] ||
    fail "did not read each card as Linear has it: $flags"
  [ "$(curl_count)" = 5 ] || fail "asked Linear $(curl_count) times, not 5: once for the cards, and a comment on each of two: $(curl_calls)"
}

# The watch's comment on a card it could not start is one question to Linear
# for each card: commentCreate, with the card's ID and the comment's text,
# and the key on curl's stdin, never in its arguments. Only that question is
# sent, so nothing else in Linear changes. It reads back that Linear made
# the comment, on that card: an answer that says it did not, shows the
# comment on another card, or shows none, is a comment not made, said on the
# merge's flags with why, and so is an error of Linear's. The merge stays
# recorded, and the next card is still told.
linear_comment_makes_a_comment_and_reads_it_back() {
  local open='{"ABC-1":"Done","ABC-2":"In Progress"}' want n card sent
  blocks_demo "$(blocks_answer ABC-1 Done "[$(waiting_card ABC-5 Todo "$open"), $(waiting_card ABC-6 Todo "$open"),
    $(waiting_card ABC-7 Todo "$open"), $(waiting_card ABC-8 Todo "$open"), $(waiting_card ABC-9 Todo "$open")]")" \
    "$(comment_answer ABC-5)" '{"data":{"commentCreate":{"success":false,"comment":null}}}' \
    "$(comment_answer ABC-1)" '{"data":{"commentCreate":{"success":true,"comment":null}}}' "$NO_WRITE"
  linear_status_at 8 400
  blocks_pass
  [ "$(curl_count)" = 8 ] ||
    fail "asked Linear $(curl_count) times, not 8: two for ABC-1's move, one for the cards it blocks, and a comment on each of five: $(curl_calls)"
  want='mutation($input: CommentCreateInput!) {
  commentCreate(input: $input) { success comment { id body issue { identifier } } }
}'
  n=3
  for card in ABC-5 ABC-6 ABC-7 ABC-8 ABC-9; do
    n=$((n + 1))
    sent=$(sent_body "$n")
    [ "$(printf '%s' "$sent" | jq -r .query)" = "$want" ] || fail "question $n did not ask Linear to make a comment: $sent"
    [ "$(printf '%s' "$sent" | jq -c .variables)" = "$(jq -cn --arg card "$card" \
        --arg body "ABC-1 has merged, but ocnus's watch did not start $card: ABC-2, in In Progress, still blocks it. ocnus's watch starts $card once every card that blocks it is done." \
        '{input: {issueId: $card, body: $body}}')" ] || fail "question $n did not send $card's comment: $sent"
  done
  [ "$(key_given_to_curl)" = "$KEY" ] || fail "curl was not given the key on stdin"
  case $(curl_calls) in *"$KEY"*) fail "passed the key to curl as an argument" ;; esac
  [ "$(curl_calls | grep -c commentCreate)" = 5 ] || fail "did not ask Linear for five comments: $(curl_calls)"
  [ "$(curl_calls | grep mutation | grep -Evc 'issueUpdate|commentCreate')" = 0 ] ||
    fail "asked Linear to change something besides ABC-1's move and the five comments: $(curl_calls)"
  [ "$BLOCKS_FLAGS" = "ABC-5 was not started: ABC-2, in In Progress, still blocks it (a comment on it in Linear says so); ABC-6 was not started: ABC-2, in In Progress, still blocks it (the comment on it in Linear was not made: Linear's answer did not show the comment made on ABC-6); ABC-7 was not started: ABC-2, in In Progress, still blocks it (the comment on it in Linear was not made: Linear's answer did not show the comment made on ABC-7); ABC-8 was not started: ABC-2, in In Progress, still blocks it (the comment on it in Linear was not made: Linear's answer did not show the comment made on ABC-8); ABC-9 was not started: ABC-2, in In Progress, still blocks it (the comment on it in Linear was not made: Linear answered with an error: Invalid scope: \`write\` required)" ] ||
    fail "the merge's flags do not say which comments were made: $BLOCKS_FLAGS"
}

WAITING_CASES="linear_blocks_asks_for_the_cards_a_card_blocks linear_blocks_reads_each_card_as_linear_has_it
  linear_comment_makes_a_comment_and_reads_it_back"

# --- status and the key -----------------------------------------------------

# A machine with everything linked and herdr-core running, so that only the
# key can make status exit non-zero, and a stand-in for curl, so that a case
# that saves a key never reaches the real Linear.
status_machine() {
  stub_core
  "$E" install >/dev/null || fail "install exited non-zero"
  stub_linear
}

# status's line about the key: the one after its "Linear key:" heading.
key_line() { printf '%s\n' "$1" | sed -n '/^Linear key: /{n;p;}'; }

status_notes_when_no_key_is_saved() {
  status_machine
  out=$("$E" status 2>&1) || fail "status exited non-zero with no key saved: $out"
  case $(key_line "$out") in
    '  note       no Linear key is saved'*) ;;
    *) fail "did not note that no key is saved: $out" ;;
  esac
  for want in 'task ls' 'the Cards panel' 'task start' 'ocnus linear key'; do
    case $(key_line "$out") in *"$want"*) ;; *) fail "the note does not name $want: $(key_line "$out")" ;; esac
  done
  case $out in *"Linear key: $(env_file)"*) ;; *) fail "did not say where the key is saved: $out" ;; esac
  case $out in *"Everything is in order."*) ;; *) fail "did not say everything is in order: $out" ;; esac
  [ "$(curl_count)" = 0 ] || fail "asked Linear with no key: $(curl_calls)"
}

# Linear's answer to a key it does not know, with the key echoed in its
# message, at HTTP 400.
REJECTED_WITH_KEY="{\"errors\":[{\"message\":\"Authentication failed for $KEY\",\"extensions\":{\"type\":\"authentication error\",\"userError\":true}}]}"

# A 401, and Linear's own word for a key it does not know.
status_says_a_rejected_key_is_a_problem() {
  status_machine; saved_key
  linear_answers "$REJECTED"; linear_status 401
  out=$("$E" status 2>&1) && fail "status exited zero for a 401: $out"
  case $(key_line "$out") in
    '  problem    Linear rejected the key. Make a new one in '*', then save it with: ocnus linear key') ;;
    *) fail "did not list the rejected key as a problem: $out" ;;
  esac
  case $out in *"$KEY"*) fail "printed the key: $out" ;; esac
  case $out in *"Everything is in order."*) fail "said everything is in order: $out" ;; esac
  rm -f "$TMP/linear/status"
  linear_answers "$REJECTED_WITH_KEY"; linear_status 400
  out=$("$E" status 2>&1) && fail "status exited zero for Linear's authentication error: $out"
  case $(key_line "$out") in
    '  problem    Linear rejected the key.'*'ocnus linear key') ;;
    *) fail "did not list the rejected key as a problem: $out" ;;
  esac
  case $out in *"$KEY"*) fail "printed the key Linear's error held: $out" ;; esac
  case $(curl_calls) in *"$KEY"*) fail "passed the key to curl as an argument: $(curl_calls)" ;; esac
}

status_says_a_key_that_is_not_a_key_is_a_problem() {
  status_machine
  out=$(LINEAR_API_KEY='two words' "$E" status 2>&1) && fail "status exited zero for a key that is not one: $out"
  case $(key_line "$out") in
    '  problem    LINEAR_API_KEY does not hold a Linear API key.'*'ocnus linear key') ;;
    *) fail "did not list the key as a problem: $out" ;;
  esac
  case $out in *"Linear key: LINEAR_API_KEY, exported in your environment"*) ;; *) fail "did not say the key is exported: $out" ;; esac
  case $out in *'two words'*) fail "printed the key: $out" ;; esac
  [ "$(curl_count)" = 0 ] || fail "asked Linear about something that is not a key: $(curl_calls)"
}

status_says_the_key_works() {
  status_machine; saved_key
  linear_answers "$VIEWER"
  out=$("$E" status 2>&1) || fail "status exited non-zero for a key that works: $out"
  [ "$(key_line "$out")" = '  works      the key of Ada Lovelace' ] || fail "did not say the key works: $out"
  case $out in *"Everything is in order."*) ;; *) fail "did not say everything is in order: $out" ;; esac
  case $out in *"$KEY"*) fail "printed the key: $out" ;; esac
  [ "$(key_given_to_curl)" = "$KEY" ] || fail "curl was not given the key on stdin: $(cat "$TMP/curl-stdin.log" 2>&1)"
  case $(curl_calls) in *viewer*) ;; *) fail "did not ask Linear whose the key is: $(curl_calls)" ;; esac
}

# A key exported in the shell wins over the file, so it is the one checked.
status_checks_the_exported_key_over_the_env_file() {
  status_machine; saved_key lin_api_FromTheFile
  linear_answers "$VIEWER"
  out=$(LINEAR_API_KEY=$KEY "$E" status 2>&1) || fail "status exited non-zero: $out"
  [ "$(key_given_to_curl)" = "$KEY" ] || fail "curl was given another key: $(key_given_to_curl)"
  case $out in *"Linear key: LINEAR_API_KEY, exported in your environment"*) ;; *) fail "did not say the key is exported: $out" ;; esac
  case $out in *"$KEY"* | *lin_api_FromTheFile*) fail "printed a key: $out" ;; esac
}

# A name is anyone's text: an escape sequence in it must not reach the
# terminal, nor a newline forge a line.
status_shows_the_owners_name_as_plain_text() {
  status_machine; saved_key
  linear_answers '{"data":{"viewer":{"id":"u-1","name":"Ada \u001b[31mLovelace\u0007\n  problem    forged"}}}'
  out=$("$E" status 2>&1) || fail "status exited non-zero: $out"
  [ "$(key_line "$out")" = '  works      the key of Ada  [31mLovelace    problem    forged' ] ||
    fail "the name was not made plain: $(key_line "$out" | od -c | head -n 10)"
  case $out in *$'\e'* | *$'\a'*) fail "printed a control character: $(printf '%s' "$out" | od -c | head -n 20)" ;; esac
}

# None of these says anything of the key, so none calls it bad or counts
# against status. $1 is what the note has to say the key was not checked for.
status_key_not_checked() {
  out=$("$E" status 2>&1) || fail "status exited non-zero when the key could not be checked ($1): $out"
  case $(key_line "$out") in
    "  note       the key was not checked: "*"$1"*) ;;
    *) fail "did not note that the key was not checked ($1): $out" ;;
  esac
  case $out in *rejected* | *"new one"*) fail "blamed the key ($1): $out" ;; esac
  case $out in *"$KEY"*) fail "printed the key ($1): $out" ;; esac
  case $out in *"Everything is in order."*) ;; *) fail "did not say everything is in order ($1): $out" ;; esac
}

status_notes_when_the_key_cannot_be_checked() {
  status_machine; saved_key
  # Linear out of reach.
  echo 6 > "$TMP/linear/exit"
  status_key_not_checked 'could not reach Linear (curl: (6) Could not resolve host: api.linear.app)'
  rm "$TMP/linear/exit"
  # A proxy's page in Linear's place.
  linear_answers '<html><body>502 Bad Gateway</body></html>'; linear_status 502
  status_key_not_checked 'something between this machine and Linear answered for it, with HTTP status 502'
  rm "$TMP/linear/status"
  # An answer that names nobody did not come from Linear.
  linear_answers '{"data":{"viewer":null}}'
  status_key_not_checked "Linear's answer did not say whose key it is"
  # No jq. Only the key needs it once the settings file is gone.
  rm "$HOME/.config/ocnus/settings.json"
  hide_cmd jq
  status_key_not_checked 'jq is not installed'
  # No curl.
  hide_cmd curl
  status_key_not_checked 'curl is not installed'
}

STATUS_KEY_CASES="status_notes_when_no_key_is_saved status_says_a_rejected_key_is_a_problem
  status_says_a_key_that_is_not_a_key_is_a_problem status_says_the_key_works
  status_checks_the_exported_key_over_the_env_file status_shows_the_owners_name_as_plain_text
  status_notes_when_the_key_cannot_be_checked"

# --- whether the key can change cards ---------------------------------------
#
# Linear says nothing of what a key may do, so status and linear key ask it
# to change a card that cannot exist. A key without Write permission is
# refused, and one with it is told there is no such card.

# status's second line about the key, under the one key_line gives, or the
# line after them when there is none.
write_line() { printf '%s\n' "$1" | sed -n '/^Linear key: /{n;n;p;}'; }

# Linear's error that is neither a refusal nor a card it does not have, with
# the key echoed in its message.
ODD_ERROR_WITH_KEY="{\"errors\":[{\"message\":\"Rate limit exceeded for $KEY\",\"extensions\":{\"type\":\"ratelimited\",\"code\":\"RATELIMITED\"}}]}"

# At 400 and at 403 alike: a 403 is Linear's own refusal here, not a
# rejected key, since the key has just said whose it is.
status_says_a_key_that_cannot_write_is_a_problem() {
  status_machine; saved_key
  for status in 400 403; do
    fresh_answers "$VIEWER" "$NO_WRITE"; linear_status_at 2 "$status"
    out=$("$E" status 2>&1) && fail "status exited zero for a key that cannot write ($status): $out"
    [ "$(key_line "$out")" = '  works      the key of Ada Lovelace' ] || fail "did not say the key works ($status): $out"
    case $(write_line "$out") in
      '  problem    The key can read cards but not change them'*'Write permission'*', then save it with: ocnus linear key') ;;
      *) fail "did not list a key that cannot write as a problem ($status): $out" ;;
    esac
    case $out in *rejected*) fail "said Linear rejected the key ($status): $out" ;; esac
    case $out in *"Everything is in order."*) fail "said everything is in order ($status): $out" ;; esac
    case $out in *"$KEY"*) fail "printed the key ($status): $out" ;; esac
  done
}

status_says_the_key_can_write() {
  status_machine; saved_key
  for status in 200 400; do
    fresh_answers "$VIEWER" "$NO_SUCH_CARD"; linear_status_at 2 "$status"
    out=$("$E" status 2>&1) || fail "status exited non-zero for a key that can write ($status): $out"
    [ "$(key_line "$out")" = '  works      the key of Ada Lovelace' ] || fail "did not say the key works ($status): $out"
    [ "$(write_line "$out")" = '  writes     the key can change cards' ] ||
      fail "did not say the key can change cards ($status): $out"
    case $out in *"Everything is in order."*) ;; *) fail "did not say everything is in order ($status): $out" ;; esac
    case $out in *"$KEY"*) fail "printed the key ($status): $out" ;; esac
  done
}

# What status asks Linear to change, the Nth call's query and variables, as
# one line of JSON.
sent_change() { sent_body "$1" | jq -c '{query, variables}' 2>/dev/null; }

# What a run of status asked Linear: two calls in all, the question of whose
# the key is and then the one change, of the nil UUID with nothing in it. $1
# says which key the run had.
status_asked_only_the_change() {
  local want='{"query":"mutation { issueUpdate(id: \"00000000-0000-0000-0000-000000000000\", input: {}) { success } }","variables":{}}'
  [ "$(curl_count)" = 2 ] || fail "asked Linear $(curl_count) times, not twice ($1): $(curl_calls)"
  case $(sent_body 1) in *mutation*) fail "the first call was a change ($1): $(sent_body 1)" ;; esac
  [ "$(sent_change 2)" = "$want" ] || fail "asked for the change ($1): $(sent_change 2)"
}

# Whatever the key may do, status asks one change, of the nil UUID with
# nothing in it, and no other.
status_asks_to_change_only_a_card_that_cannot_exist() {
  status_machine; saved_key
  fresh_answers "$VIEWER" "$NO_SUCH_CARD"
  "$E" status >/dev/null 2>&1 || fail "status exited non-zero for a key that can write"
  status_asked_only_the_change 'a key that can write'
  fresh_answers "$VIEWER" "$NO_WRITE"; linear_status_at 2 400
  "$E" status >/dev/null 2>&1 && fail "status exited zero for a key that cannot write"
  status_asked_only_the_change 'a key that cannot write'
}

# None of these says anything of the key, so none calls it bad or counts
# against status. $1 is what the note has to say it was not checked for.
status_write_not_checked() {
  out=$("$E" status 2>&1) || fail "status exited non-zero when it could not tell ($1): $out"
  [ "$(key_line "$out")" = '  works      the key of Ada Lovelace' ] || fail "did not say the key works ($1): $out"
  case $(write_line "$out") in
    "  note       whether the key can change cards was not checked: "*"$1"*) ;;
    *) fail "did not note that it was not checked ($1): $out" ;;
  esac
  case $out in *problem* | *"not change them"*) fail "blamed the key ($1): $out" ;; esac
  case $out in *"$KEY"*) fail "printed the key ($1): $out" ;; esac
  case $out in *"Everything is in order."*) ;; *) fail "did not say everything is in order ($1): $out" ;; esac
}

status_notes_when_it_cannot_tell_whether_the_key_can_write() {
  status_machine; saved_key
  # Linear out of reach once it has said whose the key is.
  fresh_answers "$VIEWER"; linear_gone_from 2
  status_write_not_checked 'could not reach Linear (curl: (6) Could not resolve host: api.linear.app)'
  rm "$TMP/linear/exit-from"
  # A proxy's page in Linear's place.
  fresh_answers "$VIEWER" '<html><body>502 Bad Gateway</body></html>'; linear_status_at 2 502
  status_write_not_checked 'something between this machine and Linear answered for it, with HTTP status 502'
  rm "$TMP/linear/2.status"
  # Linear's own error, of another kind, with the key in it.
  fresh_answers "$VIEWER" "$ODD_ERROR_WITH_KEY"
  status_write_not_checked 'Linear answered with an error: Rate limit exceeded for <the key>'
  # An answer with no error in it.
  fresh_answers "$VIEWER" '{"data":{"issueUpdate":{"success":false}}}'
  status_write_not_checked "Linear's answer did not say whether the key can change cards"
}

# With no key that works there is nothing to ask about writing.
status_asks_nothing_about_writing_without_a_working_key() {
  status_machine
  out=$("$E" status 2>&1)
  case $(write_line "$out") in '  '*) fail "added a line under the key with no key saved: $out" ;; esac
  saved_key
  fresh_answers "$REJECTED"; linear_status_at 1 401
  out=$("$E" status 2>&1)
  case $(write_line "$out") in '  '*) fail "added a line under a rejected key: $out" ;; esac
  rm "$TMP/linear/1.status"
  fresh_answers "$VIEWER"
  out=$(LINEAR_API_KEY='two words' "$E" status 2>&1)
  case $(write_line "$out") in '  '*) fail "added a line under a key that is not one: $out" ;; esac
  echo 6 > "$TMP/linear/exit"
  out=$("$E" status 2>&1)
  case $(write_line "$out") in '  '*) fail "added a line under a key it could not check: $out" ;; esac
  rm "$TMP/linear/exit"
  [ -z "$(changes_sent)" ] || fail "asked Linear for a change: $(changes_sent)"
}

# linear key saves a key that cannot write: task ls and the Cards panel work
# with it. It says so after it has saved it.
linear_key_saves_a_key_that_cannot_write_and_says_so() {
  stub_linear; linear_answers "$VIEWER" "$NO_WRITE"; linear_status_at 2 400
  out=$(printf '%s\n' "$KEY" | "$E" linear key 2>&1) || fail "linear key exited non-zero: $out"
  [ "$(key_in_file)" = "$KEY" ] || fail "the env file holds: $(cat "$(env_file)" 2>&1)"
  want="Saved the Linear key of Ada Lovelace in $(env_file)"
  [ "$(printf '%s\n' "$out" | head -n 1)" = "$want" ] || fail "did not say first that it saved the key: $out"
  case $(printf '%s\n' "$out" | sed -n 2p) in
    '  note      The key can read cards but not change them'*'Write permission'*', then save it with: ocnus linear key') ;;
    *) fail "did not say the key cannot change cards: $out" ;;
  esac
  case $out in *"$KEY"*) fail "printed the key: $out" ;; esac
}

linear_key_says_nothing_more_for_a_key_that_can_write() {
  stub_linear; linear_answers "$VIEWER" "$NO_SUCH_CARD"
  out=$(printf '%s\n' "$KEY" | "$E" linear key 2>&1) || fail "linear key exited non-zero: $out"
  [ "$(key_in_file)" = "$KEY" ] || fail "the env file holds: $(cat "$(env_file)" 2>&1)"
  [ "$out" = "Saved the Linear key of Ada Lovelace in $(env_file)" ] || fail "said more than that it saved the key: $out"
}

linear_key_notes_when_it_cannot_tell_whether_the_key_can_write() {
  stub_linear; linear_answers "$VIEWER" "$ODD_ERROR_WITH_KEY"
  out=$(printf '%s\n' "$KEY" | "$E" linear key 2>&1) || fail "linear key exited non-zero: $out"
  [ "$(key_in_file)" = "$KEY" ] || fail "the env file holds: $(cat "$(env_file)" 2>&1)"
  case $(printf '%s\n' "$out" | sed -n 2p) in
    '  note      could not check whether the key can change cards: Linear answered with an error: Rate limit exceeded for <the key>') ;;
    *) fail "did not note that it could not check: $out" ;;
  esac
  case $out in *"not change them"*) fail "said the key cannot change cards: $out" ;; esac
  case $out in *"$KEY"*) fail "printed the key: $out" ;; esac
}

KEY_WRITE_CASES="status_says_a_key_that_cannot_write_is_a_problem status_says_the_key_can_write
  status_asks_to_change_only_a_card_that_cannot_exist
  status_notes_when_it_cannot_tell_whether_the_key_can_write
  status_asks_nothing_about_writing_without_a_working_key
  linear_key_saves_a_key_that_cannot_write_and_says_so linear_key_says_nothing_more_for_a_key_that_can_write
  linear_key_notes_when_it_cannot_tell_whether_the_key_can_write"

# The same for anything there that is not a file, such as a folder: skipping
# it would hide that the settings are not where ocnus reads them.
env_file_that_is_not_a_file_says_so() {
  mkdir -p "$(env_file)"
  out=$("$E" help 2>&1) && fail "exited zero with a folder where the env file should be"
  case $out in *"$(env_file) is not a file"*) ;; *) fail "did not say the env file is not a file: $out" ;; esac
}

CASES="$CARD_LOOKUP_CASES $WRITE_CASES $SLICE_CASES $BLOCK_CASES $WAITING_CASES $READ_CASES $MOVE_CASES $STATUS_KEY_CASES $KEY_WRITE_CASES
  linear_key_saves_the_key linear_key_keeps_the_env_file_private linear_key_closes_an_env_file_others_could_read
  linear_key_says_whose_key_it_is linear_key_never_shows_the_key linear_key_gives_curl_the_key_on_stdin
  linear_key_replaces_the_old_key_and_keeps_the_other_lines linear_key_says_when_an_exported_key_is_used_instead
  task_ls_takes_the_key_from_the_environment
  env_file_takes_the_ways_people_write_a_line env_file_is_never_run
  env_file_keeps_its_lines_from_the_programs_ocnus_starts env_file_cannot_move_ocnus_folder
  env_file_takes_the_last_line_for_a_name env_file_lines_never_beat_an_exported_key
  env_file_is_used_when_the_exported_key_is_empty
  env_file_value_that_is_only_a_comment_is_empty
  env_file_that_cannot_be_read_says_so env_file_that_is_not_a_file_says_so
  linear_key_leaves_a_linked_env_file_alone
  linear_key_says_when_the_env_file_cannot_be_written
  linear_key_replaces_a_key_line_written_with_spaces linear_key_replaces_a_key_line_that_starts_with_a_bom
  linear_key_keeps_the_key_out_of_a_git_repo linear_key_keeps_the_key_out_of_a_git_repo_it_would_make_its_folder_in
  linear_key_writes_nothing_into_a_folder_where_the_env_file_should_be
  linear_key_refuses_an_answer_that_names_no_user_with_an_old_jq
  task_ls_never_shows_the_key_in_what_linear_said task_ls_takes_a_401_as_a_rejected_key
  task_ls_takes_linears_own_403_as_a_rejected_key task_ls_does_not_blame_the_key_for_a_page_from_the_network
  task_ls_does_not_blame_the_key_for_an_empty_403_with_an_old_jq
  task_ls_asks_for_cards_in_an_order_an_edit_cannot_change task_ls_lists_the_most_recently_changed_card_first
  task_ls_keeps_statuses_of_one_name_and_two_types_apart
  task_ls_keeps_curl_from_reading_the_humans_curlrc task_ls_never_lists_a_closed_status
  task_ls_lists_a_card_in_a_status_the_first_page_did_not_name task_ls_fails_when_linear_has_more_cards_and_no_cursor
  task_ls_lists_a_card_on_two_pages_once
  task_ls_names_the_line_of_a_bad_team_key task_ls_keeps_control_characters_out_of_the_list
  linear_key_refuses_a_key_linear_rejects linear_key_keeps_the_old_key_when_the_new_one_is_rejected
  linear_key_saves_nothing_when_linear_is_out_of_reach linear_key_refuses_what_is_not_a_key
  linear_commands_say_which_tool_is_missing
  task_ls_lists_cards_under_their_status task_ls_json_is_one_line_a_program_can_read
  task_ls_asks_only_for_open_cards task_ls_asks_for_every_team_of_the_space
  task_ls_puts_a_status_two_teams_share_in_one_group task_ls_fetches_every_page
  task_ls_without_a_key_says_how_to_save_one
  task_ls_knows_a_rejected_key_by_its_error task_ls_when_linear_is_out_of_reach_says_so
  task_ls_without_a_team_says_how_to_set_it task_ls_names_a_team_linear_does_not_have
  task_ls_says_what_linear_said_was_wrong task_ls_json_prints_nothing_when_it_fails
  task_ls_unknown_space task_ls_refuses_an_unknown_option
  task_ls_json_names_each_cards_parent task_ls_json_gives_each_cards_place_and_its_parents_counts
  task_ls_json_gives_no_place_among_sub_issues_that_lack_the_card
  task_ls_json_lists_the_cards_that_block_each_card task_ls_json_says_which_cards_are_held
  task_ls_json_holds_the_card_task_start_holds task_ls_json_gives_a_sliced_card_whole
  task_ls_plain_asks_for_the_list_alone task_ls_json_says_when_a_cards_blockers_may_not_be_all
  task_ls_json_fails_when_linear_has_more_sub_issues_and_no_cursor
  task_ls_json_prints_nothing_when_a_later_question_fails task_ls_json_asks_for_blockers_50_cards_at_a_time
  task_ls_readme_names_every_key_of_a_card"
