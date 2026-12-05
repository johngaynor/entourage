# Tests for tasks. Sourced by test/run.sh.

# --- tasks: writing a card up -----------------------------------------------

# The space "demo" on a machine that is set up: skills linked, an agent on PATH,
# and herdr-core running.
card_demo() {
  "$E" install >/dev/null
  "$E" space new demo >/dev/null
  stub claude
  stub_core
  : > "$TMP/herdr-calls.log"
}
# 0 too when nothing has asked Herdr anything, so there is no log.
tab_calls() { cat "$TMP/herdr-calls.log" 2>/dev/null | grep -c '^do tab\.new ' || true; }
# How many agents herdr-core was asked to start.
hc_runs() { hc_calls | grep -c '^run ' || true; }
# The command of the statusLine claude is given, which saves the usage
# limits Claude Code hands it (usage.sh) and records what the session used as
# the card $2's of the space $1, in the phase $3, on the account $4 (cost.sh),
# as the case's copy of ocnus, told where the case's ocnus folder is.
#   usage_line <space> <card> <phase> <account>
usage_line() {
  printf "OCNUS_HOME=%s %s usage record '%s' '%s' '%s' '%s'" "'$HOME/.config/ocnus'" "'$REPO/cli/ocnus'" "$1" "$2" "$3" "$4"
}
# The --settings= claude is given on the subscription while the host is not
# recorded, for the card $2 of the space $1 in the phase $3: the hook behind
# its permission prompts, `task hold` for that card (asks.sh), and the
# statusLine, whose command is usage_line's for the same words and the
# account $4. Each runs the case's copy of ocnus, told where the case's
# ocnus folder is.
#   usage_settings <space> <card> <phase> <account>
usage_settings() {
  printf -- '--settings={"hooks":{"PermissionRequest":[{"matcher":"*","hooks":[{"type":"command","command":"OCNUS_HOME=%s %s task hold %s %s","timeout":604800}]}]},"statusLine":{"type":"command","command":"%s"}}' \
    "'$HOME/.config/ocnus'" "'$REPO/cli/ocnus'" "$1" "$2" "$(usage_line "$@")"
}
# The same, as a string in JSON.
usage_settings_json() { printf '"%s"' "$(usage_settings "$@" | sed 's/"/\\"/g')"; }

task_new_starts_an_agent() {
  card_demo
  "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero"
  call=$(last_call)
  # The argv ends with the session ID, which is new at each start, so the
  # call is matched with the one it holds.
  sid=$(printf '%s' "$call" | sed -n 's/.*"--session-id=\([0-9a-f-]*\)".*/\1/p')
  case $call in
    "do tab.new {\"name\":\"ABC-122\",\"folder\":\"$P/demo\",\"argv\":[\"env\",\"-u\",\"ANTHROPIC_API_KEY\",\"-u\",\"ANTHROPIC_AUTH_TOKEN\",\"claude\",\"--agent=ocnus-write-up\",\"--strict-mcp-config\",\"--mcp-config=$REPO/agents/linear-mcp.json\",\"--model=opus\",\"--effort=xhigh\",$(usage_settings_json demo ABC-122 write-up subscription),\"--session-id=$sid\"],\"task\":\""*"\"}") ;;
    *) fail "wrong last call: $call" ;;
  esac
  # The first message has several lines; the call must still be one line of JSON.
  [ "$(tab_calls)" = 1 ] || fail "expected one tab.new line, got $(tab_calls)"
  printf '%s' "${call#do tab.new }" | jq -e '.task | contains("\n")' >/dev/null 2>&1 ||
    fail "the call is not valid JSON with a task of several lines: $call"
  for want in "Linear card ABC-122" sdlc-define sdlc-plan sdlc-breakdown "ocnus task start demo ABC-122"; do
    case $call in *"$want"*) ;; *) fail "the first message does not mention '$want': $call" ;; esac
  done
  case $call in *"{card}"* | *"{space}"*) fail "a placeholder was left in the first message: $call" ;; esac
  sed '$d' "$TMP/herdr-calls.log" | grep -qF "do space.new {\"name\":\"demo\",\"folder\":\"$P/demo\"}" ||
    fail "did not make the space before the tab: $(cat "$TMP/herdr-calls.log")"
  # The app opened the tab, so herdr-core starts no agent of its own, and the
  # tab's terminal, which tab.new names, gets ocnus's labels once.
  [ "$(hc_runs)" = 0 ] || fail "started an agent in herdr-core too: $(hc_calls)"
  [ "$(hc_calls | grep '^label ')" = 'label t9 ocnus.space=demo ocnus.card=ABC-122 ocnus.tab=ABC-122' ] ||
    fail "did not label the tab's terminal once: $(hc_calls)"
}

task_new_takes_a_lowercase_card() {
  card_demo
  "$E" task new demo abc-122 >/dev/null || fail "task new exited non-zero"
  case $(last_call) in *'"name":"ABC-122"'*"Linear card ABC-122"*) ;; *) fail "did not use the card's usual form: $(last_call)" ;; esac
}

task_new_makes_no_task_folder() {
  card_demo
  "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero"
  [ ! -e "$P/demo/tasks" ] || fail "made a tasks folder"
}

task_new_selects_an_open_space() {
  card_demo
  cat > "$TMP/herdr-ls.json" <<EOF
{
  "spaces": [
    {
      "id": "spcmine",
      "name": "demo",
      "folder": "$P/demo",
      "tabs": []
    }
  ],
  "recent": []
}
EOF
  "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero"
  grep -qF 'do space.select {"id":"spcmine"}' "$TMP/herdr-calls.log" || fail "did not select the open space"
  grep -q 'space.new' "$TMP/herdr-calls.log" && fail "made a second space"
  case $(last_call) in "do tab.new "*) ;; *) fail "the tab was not opened last: $(last_call)" ;; esac
}

# Nothing is started for any of these. The last is a branch, which is what
# `task start` takes, so the message points there.
task_new_refuses_a_bad_card() {
  card_demo
  for c in "" 122 abc abc- -122 "abc 122" abc_122 ABC-12x 'ABC-1"2' feat/abc-122-x; do
    "$E" task new demo "$c" >/dev/null 2>"$TMP/err" && fail "accepted the card '$c'"
    case $c in
      */*) grep -q 'ocnus task start demo' "$TMP/err" || fail "did not point the branch '$c' to task start: $(cat "$TMP/err")" ;;
    esac
  done
  [ "$(tab_calls)" = 0 ] || fail "opened a tab for a refused card"
}

task_new_refuses_unknown_space() {
  card_demo
  "$E" task new nope ABC-122 >/dev/null 2>&1 && fail "accepted a space that does not exist"
  [ ! -e "$P/nope" ] || fail "made a space folder"
  [ "$(tab_calls)" = 0 ] || fail "opened a tab"
}

task_new_needs_the_skills_linked() {
  "$E" space new demo >/dev/null
  stub claude
  stub_core
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" && fail "started an agent with no skills linked"
  grep -q 'ocnus update' "$TMP/err" || fail "did not say how to link the skills: $(cat "$TMP/err")"
  [ "$(tab_calls)" = 0 ] || fail "opened a tab"
}

task_new_needs_a_harness() {
  "$E" install >/dev/null
  "$E" space new demo >/dev/null
  stub_core
  : > "$TMP/herdr-calls.log"
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" && fail "exited zero with no harness on PATH"
  grep -q 'OCNUS_HARNESS' "$TMP/err" || fail "did not name the setting: $(cat "$TMP/err")"
  [ "$(tab_calls)" = 0 ] || fail "opened a tab"
}

# Another harness starts as it always has: no profile, and none needed.
task_new_honors_the_harness_setting() {
  card_demo
  stub codex
  rm "$AG/ocnus-write-up.md"
  # Nor are the profiles' settings read: a broken file does not stop it.
  echo 'not json' > "$HOME/.config/ocnus/settings.json"
  OCNUS_HARNESS=codex "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero"
  case $(last_call) in *'"argv":["codex"],'*) ;; *) fail "did not start the chosen harness alone: $(last_call)" ;; esac
}

# claude starts with the write-up profile, so without it nothing is started.
task_new_needs_the_write_up_profile_linked() {
  card_demo
  rm "$AG/ocnus-write-up.md"
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" && fail "started an agent with no write-up profile linked"
  grep -q ocnus-write-up "$TMP/err" && grep -q 'ocnus update' "$TMP/err" ||
    fail "did not say the write-up profile is missing: $(cat "$TMP/err")"
  [ "$(tab_calls)" = 0 ] || fail "opened a tab"
  ! grep -q '^do space\.' "$TMP/herdr-calls.log" || fail "showed the space first: $(cat "$TMP/herdr-calls.log")"
}

# An app that answers with no layout, as with its window closed, is no reason
# to stop: herdr-core runs the agent.
task_new_runs_with_the_app_closed() {
  card_demo
  printf '#!/usr/bin/env bash\necho "$*" >> "%s"\nexit 0\n' "$TMP/herdr-calls.log" > "$TMP/bin/herdr-app"
  "$E" task new demo ABC-122 >"$TMP/out" 2>"$TMP/err" || fail "exited non-zero with the app closed: $(cat "$TMP/err")"
  ! grep -q 'not running' "$TMP/out" "$TMP/err" || fail "said something is not running: $(cat "$TMP/out" "$TMP/err")"
  [ "$(tab_calls)" = 0 ] || fail "opened a tab"
  [ "$(hc_runs)" = 1 ] || fail "did not start the agent in herdr-core: $(hc_calls)"
}

# --- tasks: writing a card up with the Herdr app closed ---------------------

# The Herdr app with its window closed. herdr-core still runs.
app_closed() { : > "$TMP/herdr-closed"; }
# The first message task new gives the agent for the card $1.
first_message() { sed -e "s/{card}/$1/g" -e "s/{space}/demo/g" "$REPO/prompts/task-new.md"; }
# Whether the card $1's log has the row task new records when it starts.
# The log is read whole first: grep -q stops at the row, and the log goes on
# after it, which a pipe would end with SIGPIPE.
start_logged() { grep -Eq '  new +done, then define$' <<< "$("$E" task log demo "$1" 2>/dev/null)"; }
HEX32='[0-9a-f]{32}'

task_new_starts_in_herdr_core() {
  card_demo; app_closed
  out=$(SHELL=/bin/zsh "$E" task new demo ABC-122 2>"$TMP/err") || fail "task new exited non-zero: $(cat "$TMP/err")"
  [ "$(hc_runs)" = 1 ] || fail "expected one hc run, got $(hc_runs): $(hc_calls)"
  [ "$(tab_calls)" = 0 ] || fail "asked the closed app for a tab: $(cat "$TMP/herdr-calls.log")"
  ! grep -q '^do ' "$TMP/herdr-calls.log" || fail "asked the closed app to do something: $(cat "$TMP/herdr-calls.log")"
  local opts want flag
  opts=$(hc_run_opts)
  for flag in --bg --keep --no-parent --json; do
    jq -e --arg f "$flag" 'index($f) != null' <<< "$opts" >/dev/null || fail "hc run has no $flag: $opts"
  done
  jq -e --arg d "$P/demo" '.[index("--cwd") + 1] == $d' <<< "$opts" >/dev/null ||
    fail "hc run is not in the space's folder: $opts"
  for want in ocnus.space=demo ocnus.card=ABC-122 ocnus.tab=ABC-122; do
    [ "$(hc_run_label "${want%%=*}")" = "${want#*=}" ] || fail "no label $want: $opts"
  done
  hc_run_label herdr.space | grep -Eqx "sp$HEX32" || fail "herdr.space is not an id of Herdr's form: $opts"
  hc_run_label herdr.tab | grep -Eqx "tb$HEX32" || fail "herdr.tab is not an id of Herdr's form: $opts"
  # The wrapper Herdr's tab.new puts around an argv, then env's words, the
  # harness, its profile's flags, the settings and the first message, as
  # task_new_starts_an_agent has them.
  want=$(jq -cn --arg mcp "--mcp-config=$REPO/agents/linear-mcp.json" --arg msg "$(first_message ABC-122)" \
    --arg usage "$(usage_settings demo ABC-122 write-up subscription)" \
    '["/bin/zsh", "-lic", "\"$@\"; exec \"$0\" -li", "/bin/zsh",
      "env", "-u", "ANTHROPIC_API_KEY", "-u", "ANTHROPIC_AUTH_TOKEN",
      "claude", "--agent=ocnus-write-up", "--strict-mcp-config", $mcp, "--model=opus", "--effort=xhigh", $usage, $msg]')
  [ "$(hc_run_argv)" = "$want" ] || fail "wrong command: $(hc_run_argv)"
  start_logged ABC-122 || fail "the start was not recorded: $("$E" task log demo ABC-122 2>&1)"
  case $out in *herdr-core*'hc attach t9'*) ;; *) fail "did not say where the agent is, and how to see it: $out" ;; esac
  ! grep -q 'not running' "$TMP/err" || fail "said something is not running: $(cat "$TMP/err")"
}

# With no SHELL, the login shell around the argv is /bin/sh. Bash fills in a
# SHELL that is not set at all, from the login shell, so it is set empty here.
task_new_starts_in_herdr_core_with_no_shell() {
  card_demo; app_closed
  SHELL= "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero"
  jq -e '.[0] == "/bin/sh" and .[3] == "/bin/sh" and .[4] == "env" and .[9] == "claude"' <<< "$(hc_run_argv)" >/dev/null ||
    fail "did not run the argv in /bin/sh: $(hc_run_argv)"
}

# The words claude starts after, which take ANTHROPIC_API_KEY and
# ANTHROPIC_AUTH_TOKEN out of its environment, then claude.
NO_ANTHROPIC='["env","-u","ANTHROPIC_API_KEY","-u","ANTHROPIC_AUTH_TOKEN","claude"]'

# The write-up agent runs on the Claude subscription: either variable would put
# claude on the API instead. The tab's login shell reads the human's profile,
# which can export them, before it runs the argv, so the argv starts claude
# through env, which leaves them out. With the app open, tab.new's argv starts
# with env's words. With it closed, the argv herdr-core runs, from env on, is
# run with both exported, as such a profile would leave them, and the agent
# sees neither; from claude on, it sees both.
task_new_leaves_anthropic_keys_out() {
  card_demo
  agent_stub claude
  "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero"
  [ "$(tab_argv | jq -c '.[:6]')" = "$NO_ANTHROPIC" ] ||
    fail "the tab does not start claude through env without the Anthropic variables: $(tab_argv)"
  app_closed
  "$E" task new demo ABC-123 >/dev/null || fail "task new exited non-zero with the app closed"
  # Nothing is run without them: the argv before env is the login shell.
  jq -e --argjson want "$NO_ANTHROPIC" 'index("env") as $i | $i != null and .[$i:$i + 6] == $want' \
    <<< "$(hc_run_argv)" >/dev/null || {
    fail "herdr-core does not start claude through env without the Anthropic variables: $(hc_run_argv)"
    return
  }
  local cmd
  eval "cmd=($(hc_run_argv | jq -r '.[index("env"):] | @sh'))"
  # shellcheck disable=SC2016
  ANTHROPIC_API_KEY=sk-ant-made-up ANTHROPIC_AUTH_TOKEN=made-up-token sh -c '"$@"' sh "${cmd[@]}" ||
    fail "the agent's command exited non-zero"
  [ "$(cat "$TMP/agent-anthropic" 2>/dev/null)" = 'unset|unset' ] ||
    fail "the agent was started with the Anthropic variables: $(cat "$TMP/agent-anthropic" 2>/dev/null)"
  # shellcheck disable=SC2016
  ANTHROPIC_API_KEY=sk-ant-made-up ANTHROPIC_AUTH_TOKEN=made-up-token sh -c '"$@"' sh "${cmd[@]:5}" ||
    fail "claude's own command exited non-zero"
  [ "$(cat "$TMP/agent-anthropic" 2>/dev/null)" = 'sk-ant-made-up|made-up-token' ] ||
    fail "the agent stub did not see the variables claude alone is given: $(cat "$TMP/agent-anthropic" 2>/dev/null)"
}

# The new terminal goes in the Herdr space the space's terminals are in, so
# that the app shows them together: the one a terminal labelled with the space
# has, else the one a terminal in the space's folder has.
task_new_reuses_the_spaces_herdr_id() {
  card_demo; app_closed
  local mine=sp11111111111111111111111111111111 other=sp22222222222222222222222222222222
  local inside=sp33333333333333333333333333333333 near=sp44444444444444444444444444444444 t
  # A terminal of another space, one in a folder whose name starts with the
  # space's, one in a folder above it, and one in a task's worktree.
  jq -n --arg dir "$P/demo" --arg tmp "$TMP" '{terminals: [
    {address: "t1", cwd: "/elsewhere", labels: {"ocnus.space": "other"}},
    {address: "t2", cwd: ($dir + "2")},
    {address: "t3", cwd: $tmp},
    {address: "t4", cwd: ($dir + "/tasks/abc-1-x/api")}]}' > "$TMP/hc-ls.json"
  for t in t1:$other t2:$near t3:$near t4:$inside; do
    printf '{"address":"%s","labels":{"herdr.space":"%s","herdr.tab":"tb1"}}\n' "${t%%:*}" "${t#*:}" > "$TMP/hc-get-${t%%:*}.json"
  done
  "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero"
  [ "$(hc_run_label herdr.space)" = "$inside" ] ||
    fail "did not take the Herdr space of the terminal in the space's folder: $(hc_run_label herdr.space)"
  # A live terminal labelled for demo comes first. One labelled for demo
  # with no herdr.space of its own is passed over.
  jq '.terminals = [{address: "t5", cwd: "/somewhere", labels: {"ocnus.space": "demo"}},
                    {address: "t6", cwd: "/somewhere", labels: {"ocnus.space": "demo"}}] + .terminals' \
    "$TMP/hc-ls.json" > "$TMP/hc-ls.new" && mv "$TMP/hc-ls.new" "$TMP/hc-ls.json"
  printf '{"address":"t5","labels":{"ocnus.space":"demo"}}\n' > "$TMP/hc-get-t5.json"
  printf '{"address":"t6","labels":{"ocnus.space":"demo","herdr.space":"%s"}}\n' "$mine" > "$TMP/hc-get-t6.json"
  "$E" task new demo ABC-123 >/dev/null || fail "task new exited non-zero"
  [ "$(hc_run_label herdr.space)" = "$mine" ] ||
    fail "did not take the Herdr space of the terminal labelled for demo: $(hc_run_label herdr.space)"
  hc_calls | grep -qx 'ls --json --label ocnus.space=demo' || fail "did not ask for demo's terminals by label: $(hc_calls)"
  # With none, the id is a new one.
  rm "$TMP/hc-ls.json"
  "$E" task new demo ABC-124 >/dev/null || fail "task new exited non-zero"
  case $(hc_run_label herdr.space) in "$mine" | "$inside" | "$near" | "$other") fail "reused an id with no terminals" ;; esac
  hc_run_label herdr.space | grep -Eqx "sp$HEX32" || fail "the new herdr.space is not of Herdr's form: $(hc_run_label herdr.space)"
}

# herdr-core stopped: task new starts it, then goes on, with the app open or
# closed.
task_new_starts_herdr_core() {
  card_demo; : > "$TMP/core-stopped"
  out=$("$E" task new demo ABC-122 2>"$TMP/err") || fail "task new exited non-zero: $(cat "$TMP/err")"
  hc_calls | grep -qx 'server start' || fail "did not start herdr-core: $(hc_calls)"
  [ ! -e "$TMP/core-stopped" ] || fail "herdr-core is still stopped"
  [ "$(tab_calls)" = 1 ] || fail "opened no tab once herdr-core was started"
  case $out in *"Started herdr-core"*) ;; *) fail "did not say it started herdr-core: $out" ;; esac
  : > "$TMP/core-stopped"; app_closed; : > "$TMP/hc-calls.log"
  "$E" task new demo ABC-123 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero with the app closed: $(cat "$TMP/err")"
  [ "$(hc_calls | grep -E '^(server start|run )' | cut -d' ' -f1 | tr '\n' ' ')" = 'server run ' ] ||
    fail "did not start herdr-core, then the agent: $(hc_calls)"
}

# Run from inside a Claude Code session, as an agent runs it, task new hands
# hc and herdr-app none of the session's variables. herdr-core, which it
# starts here, would keep them for every terminal it runs, and a claude that
# sees CLAUDE_CODE_CHILD_SESSION saves no transcript. With herdr-core
# stopped, with the app open, then closed.
task_new_leaves_claude_variables_out_of_herdr() {
  in_claude_session
  card_demo; : > "$TMP/core-stopped"; env_logs_afresh
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero: $(cat "$TMP/err")"
  local calls want
  calls=$(env_calls hc | tr '\n' ',')
  for want in 'server status' 'server start' 'label t9'; do
    case ",$calls" in *",$want,"*) ;; *) fail "hc was not asked for $want with the app open: $calls" ;; esac
  done
  calls=$(env_calls herdr | tr '\n' ',')
  for want in status 'do space.new' 'do tab.new'; do
    case ",$calls" in *",$want,"*) ;; *) fail "herdr-app was not asked for $want with the app open: $calls" ;; esac
  done
  saw_no_session hc "app open"
  saw_no_session herdr "app open"
  : > "$TMP/core-stopped"; app_closed; env_logs_afresh
  "$E" task new demo ABC-123 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero with the app closed: $(cat "$TMP/err")"
  calls=$(env_calls hc | tr '\n' ',')
  for want in 'server status' 'server start' 'run --bg'; do
    case ",$calls" in *",$want,"*) ;; *) fail "hc was not asked for $want with the app closed: $calls" ;; esac
  done
  saw_no_session hc "app closed"
  saw_no_session herdr "app closed"
}

# herdr-core does not start: stop before anything is started, and say what hc
# said and how to start it. Never that Herdr is not running.
task_new_says_when_herdr_core_will_not_start() {
  card_demo; : > "$TMP/core-stopped"; : > "$TMP/core-wont-start"
  local closed
  for closed in no yes; do
    [ "$closed" = no ] || app_closed
    : > "$TMP/herdr-calls.log"; : > "$TMP/hc-calls.log"
    "$E" task new demo ABC-122 >"$TMP/out" 2>"$TMP/err"
    [ "$?" = 1 ] || fail "did not exit 1 when herdr-core would not start (app closed: $closed)"
    grep -q 'herdr-core' "$TMP/err" && grep -q 'hc server start' "$TMP/err" ||
      fail "did not name herdr-core and hc server start: $(cat "$TMP/err")"
    grep -q 'address already in use' "$TMP/err" || fail "did not say what hc said: $(cat "$TMP/err")"
    ! grep -q 'Herdr is not running' "$TMP/out" "$TMP/err" || fail "said Herdr is not running: $(cat "$TMP/err")"
    [ "$(hc_runs)" = 0 ] || fail "started an agent in herdr-core: $(hc_calls)"
    [ "$(tab_calls)" = 0 ] || fail "opened a tab"
    ! grep -q '^do ' "$TMP/herdr-calls.log" || fail "asked the app to do something: $(cat "$TMP/herdr-calls.log")"
    ! start_logged ABC-122 || fail "recorded a start"
  done
}

# herdr-app and hc both come with Herdr, so either one missing is Herdr not
# installed: say how to install it, and start nothing.
task_new_without_herdr() {
  card_demo
  mkdir "$TMP/away"
  local gone c
  for gone in "herdr-app hc" hc herdr-app; do
    for c in $gone; do mv "$TMP/bin/$c" "$TMP/away/$c"; done
    : > "$TMP/herdr-calls.log"; : > "$TMP/hc-calls.log"
    "$E" task new demo ABC-122 >"$TMP/out" 2>"$TMP/err"
    [ "$?" = 1 ] || fail "did not exit 1 with no $gone"
    grep -qF 'curl -fsSL https://releases.herdr.dev/app/install.sh | sh' "$TMP/err" ||
      fail "did not give the install line with no $gone: $(cat "$TMP/err")"
    ! grep -q 'not running' "$TMP/out" "$TMP/err" || fail "said something is not running with no $gone: $(cat "$TMP/err")"
    [ ! -s "$TMP/herdr-calls.log" ] && [ ! -s "$TMP/hc-calls.log" ] ||
      fail "asked Herdr something with no $gone: $(cat "$TMP/herdr-calls.log" "$TMP/hc-calls.log")"
    ! start_logged ABC-122 || fail "recorded a start with no $gone"
    for c in $gone; do mv "$TMP/away/$c" "$TMP/bin/$c"; done
  done
}

task_new_says_when_the_tab_fails() {
  card_demo
  cat > "$TMP/bin/herdr-app" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/herdr-calls.log"
[ "\$1" = status ] && echo '  "layout": "test",'
[ "\$2" = tab.new ] && exit 1
exit 0
EOF
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" && fail "exited zero when the tab could not be opened"
  grep -q 'ABC-122' "$TMP/err" || fail "did not name the card: $(cat "$TMP/err")"
}

# A folder name with a quote and a space must still give valid JSON.
task_new_escapes_the_folder() {
  export OCNUS_HOME="$TMP/od\"d home"
  card_demo
  "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero"
  case $(last_call) in
    *"\"folder\":\"$TMP/od\\\"d home/spaces/demo\""*) ;;
    *) fail "the folder was not escaped: $(last_call)" ;;
  esac
}

# The agent starts in the space's folder, so Claude Code has to trust it by
# then. `space new` does that; `task new` checks again.
task_new_trusts_before_the_tab_opens() {
  card_demo
  claude_state
  # A stub Herdr that notes whether the folder is trusted when a tab is asked for.
  cat > "$TMP/bin/herdr-app" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/herdr-calls.log"
[ "\$1" = status ] && echo '  "layout": "test",'
if [ "\$2" = tab.new ]; then
  jq -e --arg d "$P/demo" '.projects[\$d].hasTrustDialogAccepted == true' "$HOME/.claude.json" >/dev/null 2>&1 &&
    : > "$TMP/trusted-at-tab"
  echo '  "terminal": "t9"'
fi
exit 0
EOF
  "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero"
  [ "$(tab_calls)" = 1 ] || fail "no tab was opened"
  [ -e "$TMP/trusted-at-tab" ] || fail "the tab was opened before the folder was trusted"
  no_trust_litter
}

task_new_leaves_trusted_claude_state_alone() {
  claude_state
  card_demo
  is_trusted "$P/demo" || fail "space new did not trust the folder"
  local before out
  before=$(ls -i "$HOME/.claude.json")
  out=$("$E" task new demo ABC-122) || fail "task new exited non-zero"
  [ "$(ls -i "$HOME/.claude.json")" = "$before" ] || fail "rewrote a state file that already trusts the folder"
  case $out in
    # The words of the two trust lines, not any note: another part of the CLI
    # may have a note of its own to print, as it does without sqlite3.
    *"Claude Code may ask to trust"* | *"Claude Code will not ask to trust"*)
      fail "spoke of trust when there was nothing to do: $out" ;;
  esac
}

# A space name that is a link leads to a folder ocnus did not make,
# perhaps a repo. ocnus answers only for folders it made.
task_new_does_not_trust_a_linked_space() {
  card_demo
  mv "$P/demo" "$TMP/elsewhere"
  ln -s "$TMP/elsewhere" "$P/demo"
  claude_state
  cp "$HOME/.claude.json" "$TMP/before"
  "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero"
  [ "$(tab_calls)" = 1 ] || fail "no tab was opened"
  cmp -s "$HOME/.claude.json" "$TMP/before" ||
    fail "trusted a folder ocnus did not make: $(cat "$HOME/.claude.json")"
}

task_new_starts_when_trust_cannot_be_written() {
  card_demo
  printf '{broken' > "$HOME/.claude.json"
  local out
  out=$("$E" task new demo ABC-122) || fail "task new exited non-zero"
  [ "$(tab_calls)" = 1 ] || fail "no tab was opened"
  [ "$(cat "$HOME/.claude.json")" = '{broken' ] || fail "the state file changed"
  case $out in *"could not be updated"*) ;; *) fail "did not say why the folder is not trusted: $out" ;; esac
}

# --- tasks: starting the work -----------------------------------------------

task_start_refuses_unknown_space() {
  "$E" task start nope ABC-1 >/dev/null 2>&1 && fail "accepted a space that does not exist"
  [ ! -e "$P/nope" ] || fail "made a space folder"
}

task_usage_on_unknown_subcommand() {
  "$E" task >/dev/null 2>&1 && fail "bare 'task' exited zero"
  "$E" task frob >/dev/null 2>&1 && fail "'task frob' exited zero"
}

# A real repo at $1 with one commit on main, cloned from a bare origin at $1.origin.git.
make_git_repo() {
  mkdir -p "$(dirname "$1")"
  git init -q -b main "$1.seed"
  git -C "$1.seed" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  git clone -q --bare "$1.seed" "$1.origin.git"
  git clone -q "$1.origin.git" "$1"
  rm -rf "$1.seed"
}
branch_of() { git -C "$1" rev-parse --abbrev-ref HEAD; }
head_of() { git -C "$1" rev-parse "${2:-HEAD}"; }
has_branch() { git -C "$1" show-ref --verify --quiet "refs/heads/$2"; }

# The space "demo" with a real repo for each name given, a Linear that has
# the card ABC-1, titled X, of type feat, whose task is on feat/abc-1-x, and
# herdr-core running.
task_demo() {
  local r
  "$E" space new demo >/dev/null
  for r in "$@"; do
    make_git_repo "$HOME/Dev/$r"
    "$E" space add demo "$HOME/Dev/$r" >/dev/null
  done
  API=$HOME/Dev/api T=$P/demo/tasks
  linear_has_card ABC-1 X feat
  stub_core
}

# The call task start makes of the app for the tab of the task $1, in the
# folder $2: its command is /bin/sh running the line $3, or the one that
# starts ABC-1's agent. Neither may hold a " or a \.
start_tab() {
  printf 'do tab.new {"name":"%s","folder":"%s","argv":["/bin/sh","-c","%s"]}' \
    "$1" "$2" "${3:-ocnus task build demo ABC-1}"
}
# The line that the last tab the app was asked for runs, with /bin/sh -c and
# no first message, or what its argv is instead.
tab_line() {
  grep '^do tab\.new ' "$TMP/herdr-calls.log" 2>/dev/null | tail -n 1 | sed 's/^do tab\.new //' |
    jq -r 'if (.argv | length) == 3 and .argv[0] == "/bin/sh" and .argv[1] == "-c" and (has("task") | not)
      then .argv[2] else "not /bin/sh -c <line> alone: \(.)" end' 2>&1
}
# The labels on the terminal of ABC-1's task, as `hc label` is given them.
TASK_LABELS='ocnus.space=demo ocnus.card=ABC-1 ocnus.tab=abc-1-x'
# How `task start` asks herdr-core for demo's tabs, to find a write-up
# session to put away, which asks about no terminal of its own.
SPACE_TABS_READ='ls --json --label ocnus.space=demo'

# --- tasks: the card a task is started from ---------------------------------

# task start must stop before it makes anything, and say what to do: its
# message holds $1. The rest are task start's arguments after the space.
start_refused() {
  local want=$1 out
  shift
  if out=$("$E" task start demo "$@" 2>&1); then fail "task start exited zero: $out"; fi
  case $out in *"$want"*) ;; *) fail "the message does not say '$want': $out" ;; esac
  [ ! -e "$P/demo/tasks" ] || fail "made a tasks folder"
  ! grep -q '^do tab\.new ' "$TMP/herdr-calls.log" 2>/dev/null || fail "asked Herdr for a tab"
}

# The branch is named from the card in Linear: the type its label gives, its
# ID, and the first four words of its title, in lowercase with hyphens. a, an
# and the are left out, and so is anything a branch name cannot hold.
task_start_names_the_branch_from_the_card() {
  task_demo api
  linear_answers "$(card_answer ABC-122 "The project's \`task start\` takes a Card, at last!" feat)"
  out=$("$E" task start demo ABC-122) || fail "task start exited non-zero: $out"
  local task=abc-122-projects-task-start-takes
  [ "$(branch_of "$T/$task/api")" = "feat/$task" ] || fail "the worktree is not on feat/$task: $(ls "$T" 2>&1)"
  [ "$(last_call)" = "$(start_tab "$task" "$T/$task/api" 'ocnus task build demo ABC-122')" ] || fail "wrong last call: $(last_call)"
  case $out in *"feat/$task"*) ;; *) fail "did not say which branch: $out" ;; esac
}

# The branch's type is the card's, whichever of them it is. After each card
# comes the move's question, about a card in progress already.
task_start_takes_the_cards_type() {
  task_demo api
  linear_answers "$(card_answer ABC-1 X feat)" "$(move_answer ABC-1 'In Progress')" \
    "$(card_answer ABC-2 X fix)" "$(move_answer ABC-2 'In Progress')" "$(card_answer ABC-3 X chore)"
  local n=0 type
  for type in feat fix chore; do
    n=$((n + 1))
    "$E" task start demo "ABC-$n" >/dev/null 2>&1 || fail "task start exited non-zero for a $type card"
    [ "$(branch_of "$T/abc-$n-x/api")" = "$type/abc-$n-x" ] || fail "the $type card's task is not on $type/abc-$n-x"
  done
}

# A title with nothing a branch name can hold leaves the card's ID alone.
task_start_with_a_title_of_no_plain_words() {
  task_demo api
  linear_answers "$(card_answer ABC-1 '✨ — a ✨' feat)"
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  [ "$(branch_of "$T/abc-1/api")" = feat/abc-1 ] || fail "the task is not abc-1 on feat/abc-1: $(ls "$T" 2>&1)"
}

task_start_takes_a_lowercase_card() {
  task_demo api
  "$E" task start demo abc-1 >/dev/null || fail "task start exited non-zero"
  [ "$(branch_of "$T/abc-1-x/api")" = feat/abc-1-x ] || fail "no task for the card"
}

# A branch was what task start took before. Say what it takes now.
task_start_refuses_a_branch() {
  task_demo api
  start_refused 'ocnus task start demo ABC-122' feat/abc-122-short-title
  start_refused 'takes the card' fix/x
  [ "$(curl_count)" = 0 ] || fail "asked Linear about a branch"
}

task_start_refuses_a_bad_card() {
  task_demo api
  start_refused 'which card' ''
  local c
  for c in abc ABC- -1 'ABC 1' ABC-1x '1-ABC'; do
    start_refused 'not a card ID like ABC-122' "$c"
  done
  [ "$(curl_count)" = 0 ] || fail "asked Linear about something that is not a card"
}

# Everything Linear is asked comes before anything is made, so a card it
# cannot find leaves no branch behind either.
task_start_refuses_a_card_linear_does_not_have() {
  task_demo api
  linear_answers "$NO_CARD"
  start_refused 'Linear has no card ABC-1' ABC-1
  [ -z "$(git -C "$API" branch --list 'feat/*')" ] || fail "made a branch: $(git -C "$API" branch --list)"
}

task_start_refuses_a_card_with_no_type() {
  task_demo api
  linear_answers "$(card_answer ABC-1 X)"
  start_refused 'ocnus task new demo ABC-1' ABC-1
  start_refused 'has no type' ABC-1
}

task_start_refuses_a_type_that_is_not_a_branch_type() {
  task_demo api
  linear_answers "$(card_answer ABC-1 X docs)"
  start_refused "'docs'" ABC-1
}

task_start_needs_a_saved_key() {
  task_demo api
  unset LINEAR_API_KEY
  start_refused 'ocnus linear key' ABC-1
  # It also says the card can be started with its type and title given.
  start_refused "ocnus task start demo ABC-1 --type <type> --title '<title>'" ABC-1
  [ "$(curl_count)" = 0 ] || fail "asked Linear with no key"
}

task_start_stops_when_linear_is_out_of_reach() {
  task_demo api
  echo 6 > "$TMP/linear/exit"
  start_refused 'could not reach Linear' ABC-1
}

# --- tasks: the card moves to its team's first started status ---------------

# Make each call to Linear note, in tabs-at-call.log, how many tabs Herdr had
# been asked for by then.
tabs_at_each_call() {
  mv "$TMP/bin/curl" "$TMP/bin/curl-stub"
  cat > "$TMP/bin/curl" <<EOF
#!/usr/bin/env bash
n=\$(grep -c '^do tab\.new ' "$TMP/herdr-calls.log" 2>/dev/null) || true
echo "\${n:-0}" >> "$TMP/tabs-at-call.log"
exec "$TMP/bin/curl-stub" "\$@"
EOF
  chmod +x "$TMP/bin/curl"
}

# Once the task is made and its tab open, the card moves to the started
# status that comes first in its team's order, not the first Linear lists.
task_start_moves_the_card_to_started() {
  task_demo api
  tabs_at_each_call
  linear_answers "$(card_answer ABC-1 X feat)" "$(move_answer ABC-1 Todo)" "$(moved_answer 'In Progress')"
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero: $out"
  [ -d "$T/abc-1-x/api" ] || fail "no worktree"
  [ "$(curl_count)" = 3 ] || fail "asked Linear $(curl_count) times, not 3: $(curl_calls)"
  case $(changes_sent) in
    *'"id":"id-ABC-1"'*'"stateId":"s-progress"'*) ;;
    *) fail "did not move the card to In Progress: $(changes_sent)" ;;
  esac
  [ "$(tr '\n' ' ' < "$TMP/tabs-at-call.log")" = '0 1 1 ' ] ||
    fail "the card was not moved after its tab was opened: $(tr '\n' ' ' < "$TMP/tabs-at-call.log")"
  case $out in *"card      ABC-1 moved to In Progress in Linear (it was Todo)"*) ;; *) fail "did not say the card moved: $out" ;; esac
}

# The status is picked by its kind and its place, whatever the team calls it.
task_start_moves_the_card_in_a_team_of_other_names() {
  task_demo api
  linear_answers "$(card_answer ABC-1 X feat)" "$(move_answer ABC-1 Waiting "$OTHER_STATUSES")" \
    "$(moved_answer Doing "$OTHER_STATUSES")"
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero: $out"
  case $(changes_sent) in *'"stateId":"o-doing"'*) ;; *) fail "did not move the card to Doing: $(changes_sent)" ;; esac
  case $out in *"ABC-1 moved to Doing in Linear (it was Waiting)"*) ;; *) fail "did not say the card moved: $out" ;; esac
}

# A card further along, in review or done, is never moved back.
task_start_moves_no_card_back() {
  task_demo api
  linear_answers "$(card_answer ABC-1 X feat)" "$(move_answer ABC-1 'In Review')" \
    "$(card_answer ABC-2 Y feat)" "$(move_answer ABC-2 Done)"
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero for a card in review: $out"
  case $out in *"ABC-1 stays in In Review, which is past In Progress"*) ;; *) fail "did not say why the card in review stays: $out" ;; esac
  out=$("$E" task start demo ABC-2) || fail "task start exited non-zero for a card that is done: $out"
  case $out in *"ABC-2 stays in Done, which is closed"*) ;; *) fail "did not say why the card that is done stays: $out" ;; esac
  [ "$(curl_count)" = 4 ] || fail "asked Linear $(curl_count) times, not 4: $(curl_calls)"
  [ -z "$(changes_sent)" ] || fail "asked Linear to change a card: $(changes_sent)"
}

# The task is made before the card moves, so a move that fails is a note.
task_start_goes_on_when_the_card_cannot_be_moved() {
  task_demo api
  linear_gone_from 2
  out=$("$E" task start demo ABC-1 2>&1) || fail "task start exited non-zero when the move could not be made: $out"
  [ -d "$T/abc-1-x/api" ] || fail "no worktree"
  [ "$(last_call)" = "$(start_tab abc-1-x "$T/abc-1-x/api")" ] || fail "did not open the tab: $(last_call)"
  case $out in
    *"note      ABC-1 was not moved in Linear: could not reach Linear (curl: (6) Could not resolve host: api.linear.app)"$'\n'*) ;;
    *) fail "did not say the card was not moved, and why: $out" ;;
  esac
  case $out in *"run this again"*) fail "said to run task start again: $out" ;; esac
  case $out in *"Opened task 'abc-1-x'"*) ;; *) fail "did not say the task was opened: $out" ;; esac
}

# Each note task start prints that still needs the human is kept as its start
# row's flags, so task log shows it once the tab that printed it has gone: here
# a repo Claude Code has not trusted, and a card a key that cannot write could
# not move. The case runs task start from no Herdr terminal, so the notes are
# kept whoever ran it: the write-up agent in its tab, or the human.
task_start_keeps_its_notes_in_the_log() {
  claude_state; task_demo api
  linear_answers "$(card_answer ABC-1 X feat)" "$(move_answer ABC-1 Todo)" "$NO_WRITE"
  linear_status_at 3 400
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero: $out"
  local trust='Claude Code will ask once in the tab whether to trust api. It asks once for each repo.'
  local moved='ABC-1 was not moved in Linear: Linear answered with an error: Invalid scope: `write` required'
  for want in "$trust" "$moved"; do
    case $out in *"note      $want"$'\n'*) ;; *) fail "task start did not say: $want: $out" ;; esac
  done
  out=$("$E" task log demo ABC-1) || fail "task log exited non-zero: $out"
  printf '%s\n' "$out" | sed -n 2p | grep -Eq '  start      done, then build$' ||
    fail "the log does not show the start: $out"
  [ "$(printf '%s\n' "$out" | sed -n 3p)" = "    flags: $trust; $moved" ] ||
    fail "the log does not show task start's notes under its row: $out"
  out=$("$E" task log demo ABC-1 --json) || fail "task log --json exited non-zero: $out"
  [ "$(printf '%s' "$out" | jq -r '.steps[0].flags')" = "$trust; $moved" ] ||
    fail "the JSON does not show task start's notes: $out"
  # With the repo trusted and the card moved, there is nothing to keep.
  claude_state "{\"projects\":{\"$HOME/Dev/api\":{\"hasTrustDialogAccepted\":true}}}"
  linear_answers "$(card_answer ABC-1 X feat)" "$(move_answer ABC-1 Todo)" "$NO_WRITE" \
    "$(card_answer ABC-2 Y feat)" "$(move_answer ABC-2 Todo)" "$(moved_answer 'In Progress')"
  out=$("$E" task start demo ABC-2) || fail "task start exited non-zero for a card with no notes: $out"
  case $out in *"note "*) fail "task start printed a note: $out" ;; esac
  out=$("$E" task log demo ABC-2 --json) || fail "task log --json exited non-zero: $out"
  [ "$(printf '%s' "$out" | jq -r '.steps[0].flags')" = null ] ||
    fail "kept flags for a task start with no notes: $out"
}

# A slice's start moves the card it was sliced from to In Progress too, after
# the slice. A second slice, with the parent there already, leaves it alone.
task_start_moves_a_slices_parent_to_started() {
  task_demo api
  linear_answers "$(card_answer ABC-101 X feat ABC-100)" \
    "$(move_answer ABC-101 Todo '' '' ABC-100 Todo '{"ABC-101":"Todo","ABC-102":"Todo"}')" \
    "$(moved_answer 'In Progress')" "$(moved_answer 'In Progress')" \
    "$(card_answer ABC-102 Y feat ABC-100)" \
    "$(move_answer ABC-102 Todo '' '' ABC-100 'In Progress' '{"ABC-101":"In Progress","ABC-102":"Todo"}')" \
    "$(moved_answer 'In Progress')"
  out=$("$E" task start demo ABC-101) || fail "task start exited non-zero: $out"
  [ "$(curl_count)" = 4 ] || fail "asked Linear $(curl_count) times, not 4: $(curl_calls)"
  case $(changes_sent | tr '\n' ' ') in
    *'"id":"id-ABC-101"'*'"stateId":"s-progress"'*'"id":"id-ABC-100"'*'"stateId":"s-progress"'*) ;;
    *) fail "did not move the slice, then its parent, to In Progress: $(changes_sent)" ;;
  esac
  case $out in
    *"card      ABC-101 moved to In Progress in Linear (it was Todo)"$'\n'"  card      ABC-100 moved to In Progress in Linear (it was Todo)"$'\n'*) ;;
    *) fail "did not say the slice and its parent moved: $out" ;;
  esac
  case $out in *"note      ABC-"*) fail "task start printed a note on a card: $out" ;; esac
  out=$("$E" task start demo ABC-102) || fail "task start exited non-zero for the second slice: $out"
  [ "$(curl_count)" = 7 ] || fail "asked Linear $(curl_count) times, not 7: $(curl_calls)"
  [ "$(changes_sent | grep -c 'id-ABC-100')" = 1 ] || fail "moved the parent again: $(changes_sent)"
  case $out in *"card      ABC-100 is in In Progress already"$'\n'*) ;; *) fail "did not say the parent is there already: $out" ;; esac
}

# A parent that cannot be moved is a note like the card's own, kept in the
# start row's flags, and the task is still made and its tab opened.
task_start_keeps_a_parent_it_could_not_move_in_the_log() {
  task_demo api
  claude_state "{\"projects\":{\"$HOME/Dev/api\":{\"hasTrustDialogAccepted\":true}}}"
  linear_answers "$(card_answer ABC-101 X feat ABC-100)" \
    "$(move_answer ABC-101 Todo '' '' ABC-100 Todo '{"ABC-101":"Todo"}')" "$(moved_answer 'In Progress')" "$NO_WRITE"
  linear_status_at 4 400
  out=$("$E" task start demo ABC-101) || fail "task start exited non-zero: $out"
  [ -d "$T/abc-101-x/api" ] || fail "no worktree"
  [ "$(last_call)" = "$(start_tab abc-101-x "$T/abc-101-x/api" 'ocnus task build demo ABC-101')" ] || fail "did not open the tab: $(last_call)"
  local moved='ABC-100 was not moved in Linear: Linear answered with an error: Invalid scope: `write` required'
  case $out in
    *"card      ABC-101 moved to In Progress in Linear (it was Todo)"$'\n'"  note      $moved"$'\n'*) ;;
    *) fail "did not say the slice moved and its parent was not moved, and why: $out" ;;
  esac
  case $out in *"Opened task 'abc-101-x'"*) ;; *) fail "did not say the task was opened: $out" ;; esac
  out=$("$E" task log demo ABC-101) || fail "task log exited non-zero: $out"
  [ "$(printf '%s\n' "$out" | sed -n 3p)" = "    flags: $moved" ] ||
    fail "the log does not show the parent that was not moved under the start's row: $out"
}

CARD_MOVE_CASES="task_start_moves_the_card_to_started task_start_moves_the_card_in_a_team_of_other_names
  task_start_moves_no_card_back task_start_goes_on_when_the_card_cannot_be_moved
  task_start_keeps_its_notes_in_the_log task_start_moves_a_slices_parent_to_started
  task_start_keeps_a_parent_it_could_not_move_in_the_log"

# --- tasks: a card started with its type and title given --------------------

# With no key saved, the type and title given name the branch as Linear's
# would, and Linear is asked nothing. The card is not moved, which the note
# says as it does for any card that cannot be moved, and the task stays open.
task_start_names_the_branch_from_the_given_type_and_title() {
  task_demo api
  unset LINEAR_API_KEY
  out=$("$E" task start demo ABC-122 --type fix --title "The project's \`task start\` takes a Card, at last!" 2>&1) ||
    fail "task start exited non-zero: $out"
  local task=abc-122-projects-task-start-takes
  [ "$(branch_of "$T/$task/api" 2>&1)" = "fix/$task" ] || fail "the worktree is not on fix/$task: $(ls "$T" 2>&1)"
  [ "$(last_call)" = "$(start_tab "$task" "$T/$task/api" 'ocnus task build demo ABC-122')" ] || fail "did not open the tab: $(last_call)"
  [ "$(curl_count)" = 0 ] || fail "asked Linear with no key: $(curl_calls)"
  case $out in
    *"note      the branch is named from the type and title given, since no Linear key is saved"*) ;;
    *) fail "did not say why the given ones name the branch: $out" ;;
  esac
  case $out in
    *"note      ABC-122 was not moved in Linear: no Linear key is saved"*) ;;
    *) fail "did not say the card was not moved, and why: $out" ;;
  esac
  case $out in *"Opened task '$task' on branch fix/$task"*) ;; *) fail "did not say the task was opened: $out" ;; esac
}

# The title is given as sdlc-breakdown gives it: between single quotes, with
# each ' in it written as '\''. Pasted into a shell, that runs as it is, and
# nothing in the title is run or expanded.
task_start_takes_a_title_quoted_for_the_shell() {
  task_demo api
  unset LINEAR_API_KEY
  # Should the backticks run, this is what they would start.
  printf '#!/usr/bin/env bash\n: > "%s"\n' "$TMP/title-ran" > "$TMP/bin/task"
  chmod +x "$TMP/bin/task"
  cat > "$TMP/start.sh" <<'EOF'
"$E" task start demo ABC-1 --type feat --title 'Ada'\''s `task start` $HOME'
EOF
  out=$(E=$E bash -c "$(cat "$TMP/start.sh")" 2>&1) || fail "the command did not run as pasted: $out"
  local task=abc-1-adas-task-start-home
  [ "$(branch_of "$T/$task/api" 2>&1)" = "feat/$task" ] || fail "the worktree is not on feat/$task: $(ls "$T" 2>&1)"
  [ ! -e "$TMP/title-ran" ] || fail "ran the backticks in the title"
}

# Targets work as they do without the type and title, wherever the two flags
# are among them.
task_start_takes_targets_with_the_given_type_and_title() {
  task_demo api web db
  unset LINEAR_API_KEY
  "$E" task start demo ABC-1 --type feat --title X web >/dev/null 2>&1 || fail "exited non-zero with the flags before a target"
  [ "$(ls "$T/abc-1-x" 2>&1)" = web ] || fail "the flags before a target: $(ls "$T/abc-1-x" 2>&1)"
  "$E" task start demo ABC-2 api --type feat db --title Y >/dev/null 2>&1 || fail "exited non-zero with the flags between targets"
  [ -d "$T/abc-2-y/api" ] && [ -d "$T/abc-2-y/db" ] && [ ! -e "$T/abc-2-y/web" ] ||
    fail "the flags between targets: $(ls "$T/abc-2-y" 2>&1)"
  "$E" task start demo ABC-3 web --type feat --title Z >/dev/null 2>&1 || fail "exited non-zero with the flags after a target"
  [ "$(ls "$T/abc-3-z" 2>&1)" = web ] || fail "the flags after a target: $(ls "$T/abc-3-z" 2>&1)"
  [ "$(branch_of "$T/abc-2-y/db" 2>&1)" = feat/abc-2-y ] || fail "a worktree is not on the branch the flags name"
}

# With a key Linear accepts, Linear's type and title name the branch, and a
# note says which given one differs. Linear's title is made plain in it, as
# task ls makes it.
task_start_prefers_linears_type_and_title() {
  task_demo api
  local esc=$'\033'
  linear_answers "$(card_answer ABC-1 X feat)" "$(move_answer ABC-1 'In Progress')" \
    "$(card_answer ABC-2 'Z\u001b[2J' feat)" "$(move_answer ABC-2 'In Progress')"
  out=$("$E" task start demo ABC-1 --type fix --title Y 2>&1) || fail "task start exited non-zero: $out"
  [ "$(branch_of "$T/abc-1-x/api" 2>&1)" = feat/abc-1-x ] || fail "the branch is not Linear's feat/abc-1-x: $(ls "$T" 2>&1)"
  case $out in
    *"note      the type given is fix, but ABC-1's in Linear is feat: the branch is named from Linear's"*) ;;
    *) fail "did not say the type differs: $out" ;;
  esac
  case $out in
    *"note      the title given is not ABC-1's in Linear, which is 'X': the branch is named from Linear's"*) ;;
    *) fail "did not say the title differs: $out" ;;
  esac
  out=$("$E" task start demo ABC-2 --type feat --title Z 2>&1) || fail "task start exited non-zero: $out"
  case $out in *"$esc"*) fail "printed Linear's title with its escape sequence: $out" ;; esac
  case $out in
    *"which is 'Z [2J'"*) ;;
    *) fail "did not name Linear's title, made plain: $out" ;;
  esac
  case $out in *"type given"*) fail "said a type differs that does not: $out" ;; esac
}

task_start_says_nothing_when_the_given_ones_match() {
  task_demo api
  out=$("$E" task start demo ABC-1 --type feat --title X 2>&1) || fail "task start exited non-zero: $out"
  [ "$(branch_of "$T/abc-1-x/api" 2>&1)" = feat/abc-1-x ] || fail "no task on feat/abc-1-x: $(ls "$T" 2>&1)"
  [ "$(curl_count)" -ge 1 ] || fail "did not ask Linear"
  case $out in *"given"*) fail "gave a note when the given ones match Linear's: $out" ;; esac
}

# With a key Linear accepts, Linear's own checks still stop it: a card it does
# not have, and a card with no type, whatever type and title are given.
task_start_keeps_linears_checks_with_the_given_ones() {
  task_demo api
  linear_answers "$NO_CARD"
  start_refused 'Linear has no card ABC-1' ABC-1 --type feat --title X
  linear_answers "$(card_answer ABC-1 X)"
  start_refused 'has no type' ABC-1 --type feat --title X
}

# A saved key that fails is no reason to stop when the type and title are
# given: they name the branch, with a note on why Linear was not used, and the
# key is never shown.
task_start_goes_on_when_linear_cannot_be_asked() {
  task_demo api
  local n=0 why
  while IFS= read -r why; do
    n=$((n + 1))
    case $n in
      1) linear_answers '{"errors":[{"message":"Authentication required, not authenticated","extensions":{"type":"authentication error"}}]}'
         linear_status 401 ;;
      2) rm "$TMP/linear/status"; echo 6 > "$TMP/linear/exit" ;;
      3) rm "$TMP/linear/exit"; export LINEAR_API_KEY='two words' ;;
      4) export LINEAR_API_KEY=$KEY; hide_cmd curl ;;
    esac
    out=$("$E" task start demo "ABC-$n" --type fix --title Y 2>&1 </dev/null) || fail "exited non-zero when $why: $out"
    [ "$(branch_of "$T/abc-$n-y/api" 2>&1)" = "fix/abc-$n-y" ] || fail "no task on fix/abc-$n-y when $why: $(ls "$T" 2>&1)"
    case $out in
      *"note      the branch is named from the type and title given, since Linear could not be asked: $why"*) ;;
      *) fail "did not say why Linear was not used when $why: $out" ;;
    esac
    case $out in *"$KEY"* | *"two words"*) fail "printed the key when $why: $out" ;; esac
    case $out in *"run this again"*) fail "said to run task start again when $why: $out" ;; esac
  done <<'EOF'
Linear rejected the key
could not reach Linear (curl: (6) Could not resolve host: api.linear.app)
LINEAR_API_KEY does not hold a Linear API key
curl is not installed
EOF
}

# A type Linear's would be refused for, only one of the two, a flag with no
# value or one task start does not know stops it before Herdr or Linear is
# asked anything.
task_start_refuses_bad_given_ones() {
  task_demo api
  : > "$TMP/herdr-calls.log"
  start_refused "'docs' is not a branch type" ABC-1 --type docs --title X
  start_refused 'give --type and --title together' ABC-1 --type feat
  start_refused 'give --type and --title together' ABC-1 --title X
  start_refused '--type needs a value' ABC-1 --type
  start_refused '--title needs a value' ABC-1 --type feat --title
  start_refused "unknown option for task start: --colour" ABC-1 --colour red
  start_refused '--type is given twice' ABC-1 --type feat --type fix --title X
  start_refused '[--type <type> --title <title>]' ABC-1 --colour red
  [ "$(curl_count)" = 0 ] || fail "asked Linear: $(curl_calls)"
  [ ! -s "$TMP/herdr-calls.log" ] || fail "asked Herdr: $(cat "$TMP/herdr-calls.log")"
}

# --- tasks: a card held for the cards that block it -------------------------

# Fail if task start made anything for ABC-122's task or moved a card: no
# tasks folder, branch, worktree, tab or start row, and Linear asked once,
# for the card, and asked to change nothing.
made_nothing() {
  [ ! -e "$T" ] || fail "made a tasks folder: $(ls -R "$T" 2>&1)"
  [ -z "$(git -C "$API" branch --list 'feat/*')" ] || fail "made a branch: $(git -C "$API" branch --list)"
  [ "$(git -C "$API" worktree list | grep -c '')" = 1 ] || fail "made a worktree: $(git -C "$API" worktree list)"
  ! grep -q '^do tab\.new ' "$TMP/herdr-calls.log" 2>/dev/null || fail "asked Herdr for a tab: $(cat "$TMP/herdr-calls.log")"
  [ "$(hc_runs)" = 0 ] || fail "started a terminal in herdr-core: $(hc_calls)"
  [ "$(curl_count)" = 1 ] || fail "asked Linear $(curl_count) times, not once for the card: $(curl_calls)"
  [ -z "$(changes_sent)" ] || fail "asked Linear to change a card: $(changes_sent)"
  ! grep -q '  start ' <<< "$("$E" task log demo "$1" 2>/dev/null)" || fail "recorded a start: $("$E" task log demo "$1" 2>&1)"
}

# A card that a card not done yet blocks is held: task start makes nothing,
# exits non-zero, names each blocker that is not done, with its status, and
# says the card stays in its status. A blocker that is done, and a card that
# is only related, hold nothing and are not named.
task_start_holds_a_card_a_card_blocks() {
  task_demo api
  linear_answers "$(blocked_card_answer ABC-122 'Insert task here' feat Todo \
    '{"ABC-121":"In Progress","ABC-120":"Done","ABC-119":"Backlog"}')"
  out=$("$E" task start demo ABC-122 2>&1) && fail "task start exited zero for a held card: $out"
  case $out in
    *"ABC-122 is held: a card that blocks it is not done yet, so no task was made for it."*) ;;
    *) fail "did not say the card is held: $out" ;;
  esac
  case $out in
    *"  blocker   ABC-121, in In Progress, blocks ABC-122"$'\n'"  blocker   ABC-119, in Backlog, blocks ABC-122"$'\n'*) ;;
    *) fail "did not name each blocker that is not done, with its status: $out" ;;
  esac
  case $out in *"ABC-122 stays in Todo."*) ;; *) fail "did not say the card stays in Todo: $out" ;; esac
  case $out in *ABC-120* | *ABC-999*) fail "named a card that holds nothing: $out" ;; esac
  case $out in *"Making task"* | *"Opened task"*) fail "spoke of making the task: $out" ;; esac
  made_nothing ABC-122
}

# A card whose parent, the card it was sliced from, is blocked by a card not
# done yet is held too, even when its own blockers are done.
task_start_holds_a_card_whose_parent_is_blocked() {
  task_demo api
  linear_answers "$(blocked_card_answer ABC-122 'Insert task here' feat Todo '{"ABC-121":"Done"}' \
    ABC-100 '{"ABC-90":"In Review","ABC-91":"Done"}')"
  out=$("$E" task start demo ABC-122 2>&1) && fail "task start exited zero for a card whose parent is blocked: $out"
  case $out in
    *"ABC-122 is held"*"  blocker   ABC-90, in In Review, blocks ABC-100, the card ABC-122 was sliced from"$'\n'*"ABC-122 stays in Todo."*) ;;
    *) fail "did not name the parent's open blocker: $out" ;;
  esac
  case $out in *ABC-121* | *ABC-91*) fail "named a blocker that is done: $out" ;; esac
  made_nothing ABC-122
}

# A card whose blockers, and whose parent's, are all done starts as before,
# with no note about them, and moves to In Progress. After it, a second
# card's answers.
task_start_starts_a_card_whose_blockers_are_done() {
  task_demo api
  linear_answers "$(blocked_card_answer ABC-122 'Insert task here' feat Todo '{"ABC-121":"Done"}' \
    ABC-100 '{"ABC-90":"Done"}')" "$(move_answer ABC-122 Todo)" "$(moved_answer 'In Progress')" \
    "$(blocked_card_answer ABC-123 Y feat Todo '{"ABC-121":"Done"}' '' '' cut)" "$(move_answer ABC-123 Todo)" \
    "$(moved_answer 'In Progress')"
  out=$("$E" task start demo ABC-122 2>&1) || fail "task start exited non-zero: $out"
  [ "$(branch_of "$T/abc-122-insert-task-here/api" 2>&1)" = feat/abc-122-insert-task-here ] ||
    fail "no task on feat/abc-122-insert-task-here: $(ls "$T" 2>&1)"
  [ "$(last_call)" = "$(start_tab abc-122-insert-task-here "$T/abc-122-insert-task-here/api" 'ocnus task build demo ABC-122')" ] ||
    fail "did not open the tab: $(last_call)"
  case $out in *held* | *blocker* | *"not checked"*) fail "spoke of blockers: $out" ;; esac
  case $(changes_sent) in *'"stateId":"s-progress"'*) ;; *) fail "did not move the card to In Progress: $(changes_sent)" ;; esac
  # A card with more relations than were read starts too, saying its
  # blockers may not all have been checked.
  out=$("$E" task start demo ABC-123 2>&1) || fail "task start exited non-zero for a card with more relations: $out"
  [ -d "$T/abc-123-y/api" ] || fail "no worktree for a card with more relations: $(ls "$T" 2>&1)"
  case $out in
    *"note      ABC-123 or the card it was sliced from has more relations in Linear than ocnus reads, so a card that blocks it may not have been checked"*) ;;
    *) fail "did not say its blockers may not all have been checked: $out" ;;
  esac
}

# When Linear is not asked, the card starts from the type and title given,
# with a note that its blockers were not checked, kept in the start's row.
task_start_says_the_blockers_were_not_checked() {
  task_demo api
  unset LINEAR_API_KEY
  local note="ABC-1's blockers were not checked, since Linear was not asked: it starts whether or not a card that blocks it is done"
  out=$("$E" task start demo ABC-1 --type feat --title X 2>&1) || fail "task start exited non-zero with no key: $out"
  [ -d "$T/abc-1-x/api" ] || fail "no worktree with no key: $(ls "$T" 2>&1)"
  case $out in *"note      $note"$'\n'*) ;; *) fail "did not say the blockers were not checked with no key: $out" ;; esac
  case $("$E" task log demo ABC-1 2>&1) in *"$note"*) ;; *) fail "the log does not keep the note: $("$E" task log demo ABC-1 2>&1)" ;; esac
  # The same when a key is saved but Linear cannot be reached.
  export LINEAR_API_KEY=$KEY
  echo 6 > "$TMP/linear/exit"
  out=$("$E" task start demo ABC-2 --type feat --title Y 2>&1) || fail "task start exited non-zero with Linear out of reach: $out"
  [ -d "$T/abc-2-y/api" ] || fail "no worktree with Linear out of reach: $(ls "$T" 2>&1)"
  case $out in
    *"note      ABC-2's blockers were not checked, since Linear was not asked"*) ;;
    *) fail "did not say the blockers were not checked with Linear out of reach: $out" ;;
  esac
}

HELD_CASES="task_start_holds_a_card_a_card_blocks task_start_holds_a_card_whose_parent_is_blocked
  task_start_starts_a_card_whose_blockers_are_done task_start_says_the_blockers_were_not_checked"

GIVEN_CASES="task_start_names_the_branch_from_the_given_type_and_title task_start_takes_a_title_quoted_for_the_shell
  task_start_takes_targets_with_the_given_type_and_title task_start_prefers_linears_type_and_title
  task_start_says_nothing_when_the_given_ones_match task_start_keeps_linears_checks_with_the_given_ones
  task_start_goes_on_when_linear_cannot_be_asked task_start_refuses_bad_given_ones"

CARD_START_CASES="task_start_names_the_branch_from_the_card task_start_takes_the_cards_type
  task_start_with_a_title_of_no_plain_words task_start_takes_a_lowercase_card
  task_start_refuses_a_branch task_start_refuses_a_bad_card
  task_start_refuses_a_card_linear_does_not_have task_start_refuses_a_card_with_no_type
  task_start_refuses_a_type_that_is_not_a_branch_type task_start_needs_a_saved_key
  task_start_stops_when_linear_is_out_of_reach"

# --- tasks: starting the work, continued ------------------------------------

task_start_starts_from_the_latest_default_branch() {
  task_demo api
  git clone -q "$API.origin.git" "$TMP/other"
  git -C "$TMP/other" -c user.name=t -c user.email=t@t commit -q --allow-empty -m newer
  git -C "$TMP/other" push -q origin main
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  [ "$(head_of "$T/abc-1-x/api")" = "$(head_of "$TMP/other")" ] || fail "did not start from the fetched commit"
}

task_start_works_offline() {
  task_demo api
  git -C "$API" remote set-url origin "$TMP/gone.git"
  local out
  out=$("$E" task start demo ABC-1 2>/dev/null) || fail "task start exited non-zero offline"
  case $out in *warning*) ;; *) fail "no warning about the failed fetch: $out" ;; esac
  [ -d "$T/abc-1-x/api" ] || fail "no worktree made offline"
}

task_start_without_origin_uses_local_default() {
  task_demo api
  git -C "$API" remote remove origin
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero with no origin"
  [ "$(head_of "$T/abc-1-x/api")" = "$(head_of "$API" main)" ] || fail "not cut from local main"
}

task_start_refuses_no_repos() {
  task_demo
  "$E" task start demo ABC-1 >/dev/null 2>&1 && fail "accepted a space with no repos"
  [ ! -e "$T" ] || fail "made a tasks folder"
}

task_start_refuses_missing_repo() {
  task_demo api
  echo "$HOME/Dev/gone" >> "$P/demo/repos"
  "$E" task start demo ABC-1 >/dev/null 2>&1 && fail "accepted a missing repo"
  [ ! -e "$T" ] || fail "made a tasks folder"
  has_branch "$API" feat/abc-1-x && fail "made a branch in the repo that exists"
}

# The second time, the card's type has changed: the task's name is the same,
# and its branch is not. The first task, and the work in it, are kept.
task_start_refuses_existing_task() {
  task_demo api
  linear_answers "$(card_answer ABC-1 X feat)" "$(card_answer ABC-1 X fix)"
  "$E" task start demo ABC-1 >/dev/null || fail "first task start exited non-zero"
  echo work > "$T/abc-1-x/api/work.txt"
  "$E" task start demo ABC-1 >/dev/null 2>&1 && fail "made a second task with the same name"
  has_branch "$API" fix/abc-1-x && fail "made the second task's branch"
  [ "$(cat "$T/abc-1-x/api/work.txt" 2>/dev/null)" = work ] || fail "the first task's work is gone"
  [ "$(branch_of "$T/abc-1-x/api")" = feat/abc-1-x ] || fail "the first task's worktree is gone"
}

# The branch that was already there is kept, where it was.
task_start_refuses_existing_branch() {
  task_demo api
  git -C "$API" branch feat/abc-1-x
  local before
  before=$(head_of "$API" feat/abc-1-x)
  "$E" task start demo ABC-1 >/dev/null 2>&1 && fail "reused an existing branch"
  [ ! -e "$T/abc-1-x" ] || fail "made a task folder"
  has_branch "$API" feat/abc-1-x || fail "deleted the branch that was already there"
  [ "$(head_of "$API" feat/abc-1-x)" = "$before" ] || fail "moved the branch that was already there"
}

task_start_refuses_branch_on_origin() {
  task_demo api
  git -C "$API.origin.git" branch feat/abc-1-x
  "$E" task start demo ABC-1 >/dev/null 2>&1 && fail "reused a branch that is on origin"
  [ ! -e "$T/abc-1-x" ] || fail "made a task folder"
  has_branch "$API" feat/abc-1-x && fail "made a local branch"
}

task_start_leaves_the_main_checkout_alone() {
  task_demo api
  git -C "$API" checkout -q -b wip
  echo mine > "$API/untracked.txt"
  local before
  before=$(branch_of "$API"):$(git -C "$API" status --porcelain)
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  [ "$(branch_of "$API"):$(git -C "$API" status --porcelain)" = "$before" ] || fail "the main checkout changed"
}

task_start_several_repos() {
  task_demo api web
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  [ "$(branch_of "$T/abc-1-x/api")" = feat/abc-1-x ] || fail "api worktree not on feat/abc-1-x"
  [ "$(branch_of "$T/abc-1-x/web")" = feat/abc-1-x ] || fail "web worktree not on feat/abc-1-x"
  is_link_to "$T/abc-1-x/CLAUDE.md" ../../SPACE.md || fail "CLAUDE.md not linked to the space doc"
  is_link_to "$T/abc-1-x/AGENTS.md" ../../SPACE.md || fail "AGENTS.md not linked to the space doc"
  [ -f "$T/abc-1-x/CLAUDE.md" ] || fail "the CLAUDE.md link does not resolve"
}

# A machine set up before keeps its spaces in projects/, each with a
# PROJECT.md, so a task of several repos links that.
task_start_several_repos_on_an_older_machine() {
  P=$HOME/.config/ocnus/projects
  mkdir -p "$P"
  task_demo api web
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  [ "$(branch_of "$T/abc-1-x/web")" = feat/abc-1-x ] || fail "web worktree not on feat/abc-1-x"
  is_link_to "$T/abc-1-x/CLAUDE.md" ../../PROJECT.md || fail "CLAUDE.md not linked to PROJECT.md"
  is_link_to "$T/abc-1-x/AGENTS.md" ../../PROJECT.md || fail "AGENTS.md not linked to PROJECT.md"
  [ -f "$T/abc-1-x/CLAUDE.md" ] || fail "the CLAUDE.md link does not resolve"
  [ ! -e "$HOME/.config/ocnus/spaces" ] || fail "made a spaces folder"
}

task_start_one_repo_has_no_links() {
  task_demo api
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  [ ! -e "$T/abc-1-x/CLAUDE.md" ] && [ ! -L "$T/abc-1-x/CLAUDE.md" ] || fail "linked CLAUDE.md beside a single repo"
}

task_start_undoes_a_failed_run() {
  task_demo api web
  # A file where git keeps its worktrees makes `git worktree add` fail in web.
  : > "$HOME/Dev/web/.git/worktrees"
  "$E" task start demo ABC-1 >/dev/null 2>&1 && fail "exited zero when a worktree could not be made"
  rm -f "$HOME/Dev/web/.git/worktrees"
  [ ! -e "$T/abc-1-x" ] || fail "left the task folder behind"
  has_branch "$API" feat/abc-1-x && fail "left the branch behind in api"
  has_branch "$HOME/Dev/web" feat/abc-1-x && fail "left the branch behind in web"
  [ "$(git -C "$API" worktree list | wc -l | tr -d ' ')" = 1 ] || fail "left the worktree behind in api"
}

# With the app open, the app opens the task's tab, as it always has. Its
# command is /bin/sh running the line that starts the agent, so nothing is
# typed into a shell, and hc labels the terminal that tab.new names.
task_start_opens_a_tab_one_repo() {
  task_demo api
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  [ "$(last_call)" = "$(start_tab abc-1-x "$T/abc-1-x/api")" ] || fail "wrong last call: $(last_call)"
  sed '$d' "$TMP/herdr-calls.log" | grep -qF "do space.new {\"name\":\"demo\",\"folder\":\"$P/demo\"}" ||
    fail "did not make the space before the tab: $(cat "$TMP/herdr-calls.log")"
  opened_by_the_app
}

task_start_opens_a_tab_several_repos() {
  task_demo api web
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  [ "$(last_call)" = "$(start_tab abc-1-x "$T/abc-1-x")" ] || fail "wrong last call: $(last_call)"
  opened_by_the_app
}

# What hc was asked once the app opened the task's tab: to label its
# terminal, once, and nothing typed into it or started beside it.
opened_by_the_app() {
  [ "$(tab_calls)" = 1 ] || fail "expected one tab.new, got $(tab_calls)"
  [ "$(hc_calls | grep '^label ')" = "label t9 $TASK_LABELS" ] || fail "did not label the tab's terminal once: $(hc_calls)"
  ! hc_calls | grep -q '^send ' || fail "typed into the tab: $(hc_calls)"
  [ "$(hc_runs)" = 0 ] || fail "started a terminal in herdr-core too: $(hc_calls)"
}

task_start_selects_an_open_space() {
  task_demo api
  cat > "$TMP/herdr-ls.json" <<EOF
{
  "spaces": [
    {
      "id": "spcmine",
      "name": "demo",
      "folder": "$P/demo",
      "tabs": []
    }
  ],
  "recent": []
}
EOF
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  grep -qF 'do space.select {"id":"spcmine"}' "$TMP/herdr-calls.log" || fail "did not select the open space"
  grep -q 'space.new' "$TMP/herdr-calls.log" && fail "made a second space"
  case $(last_call) in "do tab.new "*) ;; *) fail "the tab was not opened last: $(last_call)" ;; esac
}

# An app that answers with no layout, as with its window closed, is no reason
# to stop: herdr-core runs the agent.
task_start_runs_with_the_app_closed() {
  task_demo api
  printf '#!/usr/bin/env bash\necho "$*" >> "%s"\nexit 0\n' "$TMP/herdr-calls.log" > "$TMP/bin/herdr-app"
  "$E" task start demo ABC-1 >"$TMP/out" 2>"$TMP/err" || fail "exited non-zero with the app closed: $(cat "$TMP/err")"
  ! grep -q 'not running' "$TMP/out" "$TMP/err" || fail "said something is not running: $(cat "$TMP/out" "$TMP/err")"
  [ -d "$T/abc-1-x/api" ] || fail "made no task"
  [ "$(tab_calls)" = 0 ] || fail "opened a tab"
  [ "$(hc_runs)" = 1 ] || fail "did not start the agent in herdr-core: $(hc_calls)"
}

task_start_repo_path_with_a_space() {
  "$E" space new demo >/dev/null
  make_git_repo "$HOME/Dev/my api"
  "$E" space add demo "$HOME/Dev/my api" >/dev/null
  linear_has_card ABC-1 X feat
  stub_core
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  [ "$(branch_of "$P/demo/tasks/abc-1-x/my api")" = feat/abc-1-x ] || fail "no worktree at a path with a space"
  [ "$(last_call)" = "$(start_tab abc-1-x "$P/demo/tasks/abc-1-x/my api")" ] || fail "wrong last call: $(last_call)"
}

# The tab could not be opened: the task is kept, and the message says where it is.
task_start_keeps_the_task_when_the_tab_fails() {
  task_demo api
  cat > "$TMP/bin/herdr-app" <<'EOF'
#!/usr/bin/env bash
[ "$1" = status ] && echo '  "layout": "test",'
[ "$2" = tab.new ] && exit 1
exit 0
EOF
  "$E" task start demo ABC-1 >/dev/null 2>"$TMP/err" && fail "exited zero when the tab could not be opened"
  [ -d "$T/abc-1-x/api" ] || fail "removed the task"
  grep -qF "$T/abc-1-x/api" "$TMP/err" || fail "did not say where the task is: $(cat "$TMP/err")"
}

# With the app closed, herdr-core could not start the task's terminal: the
# task is kept in the same way, and hc's own words are passed on.
task_start_keeps_the_task_when_herdr_core_fails() {
  task_demo api; app_closed
  core_run_fails
  "$E" task start demo ABC-1 >/dev/null 2>"$TMP/err" && fail "exited zero when herdr-core could not start the terminal"
  [ -d "$T/abc-1-x/api" ] || fail "removed the task"
  has_branch "$API" feat/abc-1-x || fail "deleted the branch"
  grep -qF "$T/abc-1-x/api" "$TMP/err" || fail "did not say where the task is: $(cat "$TMP/err")"
  grep -q 'no room for another terminal' "$TMP/err" || fail "did not say what hc said: $(cat "$TMP/err")"
}

# The hc that stub_core makes, except that `hc run` fails as herdr-core does
# when it cannot start a terminal.
core_run_fails() {
  mv "$TMP/bin/hc" "$TMP/bin/hc-core"
  cat > "$TMP/bin/hc" <<EOF
#!/usr/bin/env bash
if [ "\$1" = run ]; then
  echo "\$*" >> "$TMP/hc-calls.log"
  echo '{"error":{"kind":"unavailable","message":"no room for another terminal"}}' >&2
  exit 1
fi
exec "$TMP/bin/hc-core" "\$@"
EOF
  chmod +x "$TMP/bin/hc"
}

# --- tasks: starting the work with the Herdr app closed ---------------------

# With the app closed, the task is made as it is with the app open, and
# herdr-core starts its terminal itself: in the worktree, labelled for the
# task, in the wrapper the app's tabs have, running the line that the app's
# tab would run.
task_start_starts_in_herdr_core() {
  task_demo api; app_closed
  linear_answers "$(card_answer ABC-122 'Insert task here' feat)"
  out=$(SHELL=/bin/zsh "$E" task start demo ABC-122 2>"$TMP/err") || fail "task start exited non-zero: $(cat "$TMP/err")"
  local task=abc-122-insert-task-here wt opts flag want
  wt=$T/$task/api
  [ "$(branch_of "$wt" 2>&1)" = "feat/$task" ] || fail "no worktree on feat/$task: $(ls "$T" 2>&1)"
  [ "$(head_of "$wt")" = "$(head_of "$API" origin/main)" ] || fail "not cut from origin/main"
  [ "$(hc_runs)" = 1 ] || fail "expected one hc run, got $(hc_runs): $(hc_calls)"
  [ "$(tab_calls)" = 0 ] || fail "asked the closed app for a tab: $(cat "$TMP/herdr-calls.log")"
  ! grep -q '^do ' "$TMP/herdr-calls.log" || fail "asked the closed app to do something: $(cat "$TMP/herdr-calls.log")"
  opts=$(hc_run_opts)
  for flag in --bg --keep --no-parent --json; do
    jq -e --arg f "$flag" 'index($f) != null' <<< "$opts" >/dev/null || fail "hc run has no $flag: $opts"
  done
  jq -e --arg d "$wt" '.[index("--cwd") + 1] == $d' <<< "$opts" >/dev/null || fail "hc run is not in the worktree: $opts"
  for want in ocnus.space=demo ocnus.card=ABC-122 "ocnus.tab=$task"; do
    [ "$(hc_run_label "${want%%=*}")" = "${want#*=}" ] || fail "no label $want: $opts"
  done
  hc_run_label herdr.space | grep -Eqx "sp$HEX32" || fail "herdr.space is not an id of Herdr's form: $opts"
  hc_run_label herdr.tab | grep -Eqx "tb$HEX32" || fail "herdr.tab is not an id of Herdr's form: $opts"
  want=$(jq -cn '["/bin/zsh", "-lic", "\"$@\"; exec \"$0\" -li", "/bin/zsh", "/bin/sh", "-c", "ocnus task build demo ABC-122"]')
  [ "$(hc_run_argv)" = "$want" ] || fail "wrong command: $(hc_run_argv)"
  case $out in *"agent     starting in the tab: ocnus task build demo ABC-122"*) ;; *) fail "did not say the agent is starting: $out" ;; esac
  case $out in *herdr-core*'hc attach t9'*) ;; *) fail "did not say where the agent is, and how to see it: $out" ;; esac
  case $out in *"Opened task '$task' on branch feat/$task"*) ;; *) fail "did not say the task was opened: $out" ;; esac
  ! grep -q 'not running' "$TMP/err" || fail "said something is not running: $(cat "$TMP/err")"
  # The log is read whole before grep: grep -q stops at the start row, and the
  # notes under it would then find the pipe closed.
  out=$("$E" task log demo ABC-122 2>&1) || fail "task log exited non-zero: $out"
  printf '%s\n' "$out" | grep -q 'start      done, then build' || fail "the start was not recorded: $out"
}

# With several repos the terminal is in the task folder, as the app's tab is,
# and setup runs in it first when it is on.
task_start_starts_in_herdr_core_several_repos() {
  setup_on
  stub_just; task_demo api web; give_setup api; app_closed
  out=$("$E" task start demo ABC-1 2>"$TMP/err") || fail "task start exited non-zero: $(cat "$TMP/err")"
  [ -d "$T/abc-1-x/api" ] && [ -d "$T/abc-1-x/web" ] || fail "missing a worktree: $(ls "$T/abc-1-x" 2>&1)"
  [ "$(hc_runs)" = 1 ] || fail "expected one hc run, got $(hc_runs): $(hc_calls)"
  jq -e --arg d "$T/abc-1-x" '.[index("--cwd") + 1] == $d' <<< "$(hc_run_opts)" >/dev/null ||
    fail "hc run is not in the task folder: $(hc_run_opts)"
  [ "$(hc_run_label ocnus.tab)" = abc-1-x ] || fail "the terminal is not labelled for the task: $(hc_run_opts)"
  jq -e --arg l "(cd ./'api' && just setup) && ocnus task build demo ABC-1" '.[4:] == ["/bin/sh", "-c", $l]' \
    <<< "$(hc_run_argv)" >/dev/null || fail "the terminal does not run setup, then the agent: $(hc_run_argv)"
  case $out in *"setup     api (running in the tab)"*) ;; *) fail "did not report setup: $out" ;; esac
  case $out in *"setup     web skipped: no justfile"*) ;; *) fail "did not report the skipped repo: $out" ;; esac
}

# herdr-core stopped: task start starts it before it makes the task, with the
# app open or closed.
task_start_starts_herdr_core() {
  task_demo api; : > "$TMP/core-stopped"
  linear_answers "$(card_answer ABC-1 X feat)" "$(card_answer ABC-2 Y feat)"
  out=$("$E" task start demo ABC-1 2>"$TMP/err") || fail "task start exited non-zero: $(cat "$TMP/err")"
  hc_calls | grep -qx 'server start' || fail "did not start herdr-core: $(hc_calls)"
  [ ! -e "$TMP/core-stopped" ] || fail "herdr-core is still stopped"
  [ -d "$T/abc-1-x/api" ] || fail "made no task once herdr-core was started"
  [ "$(tab_calls)" = 1 ] || fail "opened no tab once herdr-core was started"
  case $out in *"Started herdr-core"*"Making task 'abc-1-x'"*) ;; *) fail "did not start herdr-core, then make the task: $out" ;; esac
  : > "$TMP/core-stopped"; app_closed; : > "$TMP/hc-calls.log"
  "$E" task start demo ABC-2 >/dev/null 2>"$TMP/err" || fail "task start exited non-zero with the app closed: $(cat "$TMP/err")"
  [ -d "$T/abc-2-y/api" ] || fail "made no task with the app closed"
  [ "$(hc_calls | grep -E '^(server start|run )' | cut -d' ' -f1 | tr '\n' ' ')" = 'server run ' ] ||
    fail "did not start herdr-core, then the agent: $(hc_calls)"
}

# Run from inside a Claude Code session, as a write-up agent runs it, task
# start hands hc and herdr-app none of the session's variables, as task new
# does (task_new_leaves_claude_variables_out_of_herdr). With herdr-core
# stopped, with the app open, then closed.
task_start_leaves_claude_variables_out_of_herdr() {
  in_claude_session
  task_demo api; : > "$TMP/core-stopped"; env_logs_afresh
  linear_answers "$(card_answer ABC-1 X feat)" "$(card_answer ABC-2 Y feat)"
  "$E" task start demo ABC-1 >/dev/null 2>"$TMP/err" || fail "task start exited non-zero: $(cat "$TMP/err")"
  [ -d "$T/abc-1-x/api" ] || fail "made no task with the app open"
  local calls want
  calls=$(env_calls hc | tr '\n' ',')
  for want in 'server status' 'server start' 'label t9'; do
    case ",$calls" in *",$want,"*) ;; *) fail "hc was not asked for $want with the app open: $calls" ;; esac
  done
  calls=$(env_calls herdr | tr '\n' ',')
  for want in status 'do space.new' 'do tab.new'; do
    case ",$calls" in *",$want,"*) ;; *) fail "herdr-app was not asked for $want with the app open: $calls" ;; esac
  done
  saw_no_session hc "app open"
  saw_no_session herdr "app open"
  : > "$TMP/core-stopped"; app_closed; env_logs_afresh
  "$E" task start demo ABC-2 >/dev/null 2>"$TMP/err" || fail "task start exited non-zero with the app closed: $(cat "$TMP/err")"
  [ -d "$T/abc-2-y/api" ] || fail "made no task with the app closed"
  calls=$(env_calls hc | tr '\n' ',')
  for want in 'server status' 'server start' 'run --bg'; do
    case ",$calls" in *",$want,"*) ;; *) fail "hc was not asked for $want with the app closed: $calls" ;; esac
  done
  saw_no_session hc "app closed"
  saw_no_session herdr "app closed"
}

# What a task start for ABC-1 that stopped before it made anything has left:
# no task folder, no branch, nothing opened in the app or started in
# herdr-core, and no start in the log. $1 says which run it was.
nothing_started() {
  [ ! -e "$T" ] || fail "made a tasks folder ($1)"
  has_branch "$API" feat/abc-1-x && fail "made a branch ($1)"
  [ "$(hc_runs)" = 0 ] || fail "started a terminal in herdr-core ($1): $(hc_calls)"
  ! grep -q '^do ' "$TMP/herdr-calls.log" 2>/dev/null || fail "asked the app to do something ($1): $(cat "$TMP/herdr-calls.log")"
  # Read whole first, as in task_start_starts_in_herdr_core: a start row with
  # notes under it would close the pipe on them, and the check would pass.
  local log
  log=$("$E" task log demo ABC-1 2>/dev/null) || true
  ! printf '%s\n' "$log" | grep -q 'start      done' || fail "recorded a start ($1)"
}

# herdr-core does not start: stop before anything is made, and say what hc
# said and how to start it. Never that Herdr is not running.
task_start_says_when_herdr_core_will_not_start() {
  task_demo api; : > "$TMP/core-stopped"; : > "$TMP/core-wont-start"
  local closed
  for closed in no yes; do
    [ "$closed" = no ] || app_closed
    : > "$TMP/herdr-calls.log"; : > "$TMP/hc-calls.log"
    "$E" task start demo ABC-1 >"$TMP/out" 2>"$TMP/err"
    [ "$?" = 1 ] || fail "did not exit 1 when herdr-core would not start (app closed: $closed)"
    grep -q 'herdr-core' "$TMP/err" && grep -q 'hc server start' "$TMP/err" ||
      fail "did not name herdr-core and hc server start: $(cat "$TMP/err")"
    grep -q 'address already in use' "$TMP/err" || fail "did not say what hc said: $(cat "$TMP/err")"
    ! grep -q 'Herdr is not running' "$TMP/out" "$TMP/err" || fail "said Herdr is not running: $(cat "$TMP/err")"
    nothing_started "app closed: $closed"
  done
}

# herdr-app and hc both come with Herdr, so either one missing is Herdr not
# installed: say how to install it, and make nothing.
task_start_without_herdr() {
  task_demo api
  mkdir "$TMP/away"
  local gone c
  for gone in "herdr-app hc" hc herdr-app; do
    for c in $gone; do mv "$TMP/bin/$c" "$TMP/away/$c"; done
    : > "$TMP/herdr-calls.log"; : > "$TMP/hc-calls.log"
    "$E" task start demo ABC-1 >"$TMP/out" 2>"$TMP/err"
    [ "$?" = 1 ] || fail "did not exit 1 with no $gone"
    grep -qF 'curl -fsSL https://releases.herdr.dev/app/install.sh | sh' "$TMP/err" ||
      fail "did not give the install line with no $gone: $(cat "$TMP/err")"
    ! grep -q 'not running' "$TMP/out" "$TMP/err" || fail "said something is not running with no $gone: $(cat "$TMP/err")"
    [ ! -s "$TMP/herdr-calls.log" ] && [ ! -s "$TMP/hc-calls.log" ] ||
      fail "asked Herdr something with no $gone: $(cat "$TMP/herdr-calls.log" "$TMP/hc-calls.log")"
    nothing_started "no $gone"
    for c in $gone; do mv "$TMP/away/$c" "$TMP/bin/$c"; done
  done
}

CORE_START_CASES="task_start_starts_in_herdr_core task_start_starts_in_herdr_core_several_repos
  task_start_starts_herdr_core task_start_leaves_claude_variables_out_of_herdr
  task_start_says_when_herdr_core_will_not_start task_start_without_herdr"

# --- tasks: waking the recorder ---------------------------------------------

# Recording on, as `host on` leaves it: the host folder is there.
host_recording_on() { mkdir -p "$HOME/.config/ocnus/host"; }
# The call that starts the recorder in herdr-core, in the host folder.
wake_line() {
  printf 'run --bg --no-parent --rm --name ocnus-host --cwd %s -- %s host record' \
    "$HOME/.config/ocnus/host" "$REPO/cli/ocnus"
}

task_new_starts_no_recorder_while_off() {
  card_demo
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero: $(cat "$TMP/err")"
  app_closed
  "$E" task new demo ABC-123 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero with the app closed: $(cat "$TMP/err")"
  [ -z "$(recorder_runs)" ] || fail "started the recorder while recording is off: $(recorder_runs)"
  [ ! -e "$HOME/.config/ocnus/host" ] || fail "made the host folder"
}

task_new_wakes_the_recorder() {
  card_demo; host_recording_on
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero: $(cat "$TMP/err")"
  [ "$(recorder_runs)" = "$(wake_line)" ] || fail "did not wake the recorder once: $(hc_calls)"
  # With the app closed, after the agent's own terminal has started.
  : > "$TMP/hc-calls.log"
  app_closed
  "$E" task new demo ABC-123 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero with the app closed: $(cat "$TMP/err")"
  [ "$(recorder_runs)" = "$(wake_line)" ] || fail "did not wake the recorder once with the app closed: $(hc_calls)"
  [ "$(hc_calls | grep '^run ' | tail -n 1)" = "$(wake_line)" ] || fail "woke the recorder before the agent started: $(hc_calls)"
}

task_start_wakes_the_recorder() {
  task_demo api; host_recording_on
  "$E" task start demo ABC-1 >/dev/null 2>"$TMP/err" || fail "task start exited non-zero: $(cat "$TMP/err")"
  [ "$(recorder_runs)" = "$(wake_line)" ] || fail "did not wake the recorder once: $(hc_calls)"
}

task_build_wakes_the_recorder() {
  build_demo; stub_core; host_recording_on
  (cd "$WT" && "$E" task build demo ABC-1) || fail "task build exited non-zero"
  agent_ran || fail "the agent did not start"
  [ "$(recorder_runs)" = "$(wake_line)" ] || fail "did not wake the recorder once: $(hc_calls)"
}

task_new_goes_on_when_the_recorder_cannot_start() {
  card_demo; host_recording_on
  # herdr-core refuses the recorder, as it does while one already runs
  # under its name.
  mv "$TMP/bin/hc" "$TMP/bin/hc-core"
  cat > "$TMP/bin/hc" <<EOF
#!/usr/bin/env bash
case " \$* " in
  *" --name ocnus-host "*)
    echo "\$*" >> "$TMP/hc-calls.log"
    echo 'error: a live terminal is already called ocnus-host' >&2
    exit 1 ;;
esac
exec "$TMP/bin/hc-core" "\$@"
EOF
  chmod +x "$TMP/bin/hc"
  local out
  out=$("$E" task new demo ABC-122 2>&1) || fail "task new exited non-zero: $out"
  [ -n "$(recorder_runs)" ] || fail "did not try to wake the recorder: $(hc_calls)"
  case $out in *"Started ABC-122"*) ;; *) fail "did not say the agent started: $out" ;; esac
  case $out in *ocnus-host* | *"already called"*) fail "said something about the recorder: $out" ;; esac
  start_logged ABC-122 || fail "the start was not recorded: $("$E" task log demo ABC-122 2>&1)"
}

# --- tasks: marking the agent's time while recording ------------------------

# The hooks of the --settings= argument among the arguments on stdin, one
# argument a line, a line each, as "<event> <matcher, or -> <type>
# <command>", in the order given; nothing when there is none.
hooks_in() {
  sed -n 's/^--settings=//p' | jq -r '.hooks | to_entries[] | .key as $e | .value[]
    | (.matcher // "-") as $m | .hooks[] | "\($e) \($m) \(.type) \(.command)"' 2>&1
}
# The hooks an agent starts with while recording is on, as hooks_in prints
# them: the ones that mark its time in the marks file $1, and beside the one
# that marks a permission prompt, the hook behind the prompt, `task hold` for
# the card the marks file is named after (asks.sh).
want_hooks() {
  local m="'$REPO/cli/host-mark'" f="'$1'" card=${1##*/}
  card=${card%.*}
  printf '%s\n' "SessionStart startup|resume command $m start $f" "UserPromptSubmit - command $m prompt $f" \
    "PreToolUse * command $m pre $f" "PostToolUse * command $m post $f" "PostToolUseFailure * command $m post $f" \
    "PermissionRequest * command $m ask $f" \
    "PermissionRequest * command OCNUS_HOME='$HOME/.config/ocnus' '$REPO/cli/ocnus' task hold demo $card" \
    "Stop - command $m stop $f" "StopFailure - command $m stop $f" "SessionEnd - command $m stop $f"
}
# The marks file of the card $1 of the space demo, in the phase $2.
marks_file() { printf '%s' "$HOME/.config/ocnus/host/marks/demo/$1.$2"; }
# Each argument the build agent was given, a line each.
agent_args() {
  local n
  for n in $(seq 1 "$(cat "$TMP/agent-argc")"); do agent_arg "$n"; echo; done
}

# While recording is on, the write-up agent starts with hooks that mark its
# time in its card's write-up marks file, each running host-mark, in the tab
# the app opens and in the terminal herdr-core starts. Each hook's command
# runs as a shell runs it, and writes its mark; the hook behind a permission
# prompt, which is beside them, writes none.
task_new_marks_the_agents_time_while_recording() {
  card_demo; host_recording_on
  local f c
  f=$(marks_file ABC-122 write-up)
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero: $(cat "$TMP/err")"
  [ "$(tab_argv | jq -r '.[]' | hooks_in)" = "$(want_hooks "$f")" ] ||
    fail "the agent did not start with the hooks: $(diff <(want_hooks "$f") <(tab_argv | jq -r '.[]' | hooks_in))"
  [ "$(tab_argv | jq -r '.[-2]' | cut -c1-9)" = --effort= ] && [ "$(tab_argv | jq -r '.[-1]' | cut -c1-11)" = --settings= ] ||
    fail "the hooks are not last, after the profile's flags: $(tab_argv)"
  [ -d "${f%/*}" ] && [ ! -e "$f" ] || fail "did not make the space's marks folder alone: $(find "$HOME/.config/ocnus/host")"
  while IFS= read -r c; do
    sh -c "${c#* * command }" </dev/null || fail "the hook failed: $c"
  done <<< "$(tab_argv | jq -r '.[]' | hooks_in)"
  [ "$(cut -d' ' -f1 "$f" 2>&1 | tr '\n' ' ')" = 'start prompt pre post post ask stop stop stop ' ] ||
    fail "the hooks did not write their marks: $(cat "$f" 2>&1)"
  app_closed
  : > "$TMP/hc-runs.jsonl"
  "$E" task new demo ABC-123 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero with the app closed: $(cat "$TMP/err")"
  [ "$(head -n 1 "$TMP/hc-runs.jsonl" | jq -r '.[]' | hooks_in)" = "$(want_hooks "$(marks_file ABC-123 write-up)")" ] ||
    fail "the agent herdr-core started did not have the hooks: $(head -n 1 "$TMP/hc-runs.jsonl")"
}

# While recording is on, the build agent starts with hooks that mark its
# time in its card's build marks file, when it starts and when it is
# continued.
task_build_marks_the_agents_time_while_recording() {
  build_demo; stub_core; host_recording_on
  local f
  f=$(marks_file ABC-1 build)
  (cd "$WT" && "$E" task build demo abc-1) || fail "task build exited non-zero"
  agent_ran || fail "the agent did not start"
  [ "$(agent_args | hooks_in)" = "$(want_hooks "$f")" ] ||
    fail "the agent did not start with the hooks: $(diff <(want_hooks "$f") <(agent_args | hooks_in))"
  [ "$(cat "$TMP/agent-argc")" = 7 ] && [ "$(agent_arg 6 | cut -c1-11)" = --settings= ] ||
    fail "the hooks are not after the profile's flags: $(agent_args)"
  (cd "$WT" && "$E" task build demo ABC-1 --continue msg) || fail "task build --continue exited non-zero"
  [ "$(agent_args | hooks_in)" = "$(want_hooks "$f")" ] ||
    fail "the continued agent did not have the hooks: $(agent_args)"
  [ "$(agent_arg 7)" = --continue ] && [ "$(agent_arg 8)" = msg ] || fail "the hooks are not before --continue: $(agent_args)"
}

# While recording is off, the agent starts with none of the hooks that mark
# its time, only the one behind its permission prompts, and no marks folder
# is made.
task_new_adds_no_hooks_while_off() {
  card_demo
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero: $(cat "$TMP/err")"
  [ "$(tab_argv | jq -r '.[-1]')" = "$(usage_settings demo ABC-122 write-up subscription)" ] || fail "the agent started with hooks that mark its time: $(tab_argv)"
  [ ! -e "$HOME/.config/ocnus/host" ] || fail "made the host folder: $(find "$HOME/.config/ocnus/host")"
  agent_stub claude
  WT=$P/demo/tasks/abc-1-x/api
  mkdir -p "$WT"
  (cd "$WT" && "$E" task build demo ABC-1) || fail "task build exited non-zero"
  agent_ran || fail "the build agent did not start"
  [ "$(agent_args | grep -e --settings)" = "$(usage_settings demo ABC-1 build subscription)" ] ||
    fail "the build agent started with hooks that mark its time: $(agent_args)"
}

# Another harness has no Claude Code hooks, so its agent starts with none,
# and its steps have no split.
task_build_adds_no_hooks_for_another_harness() {
  build_demo; stub_core; host_recording_on
  agent_stub codex
  (cd "$WT" && OCNUS_HARNESS=codex "$E" task build demo ABC-1) || fail "task build exited non-zero"
  agent_ran || fail "the agent did not start"
  [ "$(cat "$TMP/agent-argc")" = 1 ] || fail "codex was given flags: $(agent_args)"
  [ ! -e "$HOME/.config/ocnus/host/marks" ] || fail "made a marks folder: $(find "$HOME/.config/ocnus/host/marks")"
}

HOST_WAKE_CASES="task_new_starts_no_recorder_while_off task_new_wakes_the_recorder task_start_wakes_the_recorder
  task_build_wakes_the_recorder task_new_goes_on_when_the_recorder_cannot_start
  task_new_marks_the_agents_time_while_recording task_build_marks_the_agents_time_while_recording
  task_new_adds_no_hooks_while_off task_build_adds_no_hooks_for_another_harness"

# --- tasks: what must survive, and what must not be left half-made ----------

task_start_refuses_a_repo_with_no_commits() {
  task_demo api
  git init -q -b main "$HOME/Dev/web"
  "$E" space add demo "$HOME/Dev/web" >/dev/null
  "$E" task start demo ABC-1 >/dev/null 2>&1 && fail "accepted a repo with no commits"
  [ ! -e "$T" ] || fail "left a tasks folder behind"
  has_branch "$API" feat/abc-1-x && fail "left the branch behind in api"
}

# web's post-checkout hook interrupts ocnus while it is making worktrees.
task_start_undoes_an_interrupted_run() {
  task_demo api web
  mkdir -p "$HOME/Dev/web/.git/hooks"
  printf '#!/bin/sh\nkill -TERM "$(ps -o ppid= -p $PPID | tr -d " ")"\n' > "$HOME/Dev/web/.git/hooks/post-checkout"
  chmod +x "$HOME/Dev/web/.git/hooks/post-checkout"
  "$E" task start demo ABC-1 >/dev/null 2>&1 && fail "exited zero after being interrupted"
  [ ! -e "$T" ] || fail "left a tasks folder behind: $(ls "$T" "$T"/* 2>/dev/null | tr '\n' ' ')"
  has_branch "$API" feat/abc-1-x && fail "left the branch behind in api"
  has_branch "$HOME/Dev/web" feat/abc-1-x && fail "left the branch behind in web"
}

# The space could not be shown: the task is kept, and the message says where it is.
task_start_keeps_the_task_when_the_space_fails() {
  task_demo api
  cat > "$TMP/bin/herdr-app" <<'STUB'
#!/usr/bin/env bash
[ "$1" = status ] && echo '  "layout": "test",'
[ "$2" = space.new ] && exit 1
exit 0
STUB
  "$E" task start demo ABC-1 >/dev/null 2>"$TMP/err" && fail "exited zero when the space could not be shown"
  [ -d "$T/abc-1-x/api" ] || fail "removed the task"
  grep -qF "$T/abc-1-x/api" "$TMP/err" || fail "did not say where the task is: $(cat "$TMP/err")"
}

task_start_branch_has_no_upstream() {
  task_demo api
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  git -C "$T/abc-1-x/api" rev-parse -q --verify '@{u}' >/dev/null 2>&1 && fail "the new branch tracks $(git -C "$T/abc-1-x/api" rev-parse --abbrev-ref '@{u}')"
}

# A task folder deleted by hand leaves git thinking its worktree is still there.
task_start_over_a_folder_deleted_by_hand() {
  task_demo api
  linear_answers "$(card_answer ABC-1 X feat)" "$(card_answer ABC-1 X fix)"
  "$E" task start demo ABC-1 >/dev/null || fail "first task start exited non-zero"
  rm -rf "$T/abc-1-x"
  "$E" task start demo ABC-1 >/dev/null 2>&1 || fail "could not make a task where one was deleted by hand"
  [ "$(branch_of "$T/abc-1-x/api")" = fix/abc-1-x ] || fail "no worktree on fix/abc-1-x"
}

# A worktree whose folder is away for a while (an unmounted drive) must still work when it is back.
task_start_leaves_other_worktrees_alone() {
  task_demo api
  mkdir -p "$TMP/drive"
  git -C "$API" worktree add -q -b other "$TMP/drive/other" main
  echo staged > "$TMP/drive/other/f.txt"; git -C "$TMP/drive/other" add f.txt
  mv "$TMP/drive" "$TMP/drive.away"
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  mv "$TMP/drive.away" "$TMP/drive"
  [ "$(git -C "$TMP/drive/other" status --porcelain 2>/dev/null)" = "A  f.txt" ] || fail "another worktree was broken: $(git -C "$TMP/drive/other" status --porcelain 2>&1)"
}

# ocnus's variables can be set in its env file. Herdr starts commands
# without a shell's exports, so the file is the only place a mod's run of
# `task new` can find them.
task_new_takes_the_harness_from_the_env_file() {
  card_demo; stub myharness
  echo 'OCNUS_HARNESS=myharness' > "$(env_file)"
  "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero"
  case $(last_call) in
    *'"argv":["myharness"]'*) ;;
    *) fail "did not start the harness the env file names: $(last_call)" ;;
  esac
}

task_new_prefers_an_exported_harness_to_the_env_file() {
  card_demo; stub myharness; stub other
  echo 'OCNUS_HARNESS=myharness' > "$(env_file)"
  OCNUS_HARNESS=other "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero"
  case $(last_call) in
    *'"argv":["other"]'*) ;;
    *) fail "did not start the exported harness: $(last_call)" ;;
  esac
}

# --- task new checks the card with Linear -----------------------------------

# What Linear answers when it has the card. NO_CARD, for when it has none, is
# in helpers.sh.
HAS_CARD=$(card_answer ABC-122 'Export orders as CSV' feat)

# A mistyped card ID stops it before anything is opened, so no agent is left
# looking for a card that is not there.
task_new_refuses_a_card_linear_does_not_have() {
  card_demo; saved_key; stub_linear; linear_answers "$NO_CARD"
  out=$("$E" task new demo ABC-999 2>&1) && fail "exited zero for a card Linear does not have"
  case $out in *"Linear has no card ABC-999"*) ;; *) fail "did not say Linear has no such card: $out" ;; esac
  [ "$(tab_calls)" = 0 ] || fail "opened a tab: $(cat "$TMP/herdr-calls.log")"
  ! grep -q '^do space\.' "$TMP/herdr-calls.log" || fail "showed the space first: $(cat "$TMP/herdr-calls.log")"
}

# The card is looked up by its team's key and its number, as Linear keeps it.
task_new_starts_a_card_linear_has() {
  card_demo; saved_key; stub_linear; linear_answers "$HAS_CARD"
  "$E" task new demo abc-122 >/dev/null || fail "task new exited non-zero"
  [ "$(tab_calls)" = 1 ] || fail "expected one tab, got $(tab_calls)"
  [ "$(curl_count)" = 1 ] || fail "asked Linear $(curl_count) times, not once"
  case $(curl_calls) in
    *'"team":"ABC"'*'"number":122'*) ;;
    *) fail "did not ask for team ABC and number 122: $(curl_calls)" ;;
  esac
  # The stand-in answers the same whatever is asked, so the question itself is
  # checked: one card, of that team, with exactly that number.
  case $(curl_calls) in
    *'filter: {team: {key: {eq: $team}}, number: {eq: $number}}'*) ;;
    *) fail "did not filter on the team's key and the number: $(curl_calls)" ;;
  esac
}

# With no key saved, Linear is not asked, and the card starts as before: no
# note, even on a machine without curl.
task_new_asks_linear_nothing_without_a_key() {
  card_demo; stub_linear; linear_answers "$NO_CARD"
  out=$("$E" task new demo ABC-122 2>&1) || fail "task new exited non-zero: $out"
  [ "$(tab_calls)" = 1 ] || fail "expected one tab, got $(tab_calls)"
  [ "$(curl_count)" = 0 ] || fail "asked Linear with no key saved: $(curl_calls)"
  case $out in *"could not check"*) fail "printed a note with no key saved: $out" ;; esac
  hide_cmd curl
  out=$("$E" task new demo ABC-122 2>&1) || fail "task new exited non-zero without curl: $out"
  case $out in *"could not check"*) fail "printed a note with no key saved and no curl: $out" ;; esac
}

# An answer with no list of cards in it is not Linear saying it has none. Only
# something answering in Linear's place sends one, and the card starts.
task_new_starts_anyway_when_the_answer_lists_no_cards() {
  card_demo; saved_key; stub_linear
  for answer in '{"data":{}}' '{"data":{"issues":null}}' '{"data":{"issues":{"nodes":null}}}' '{"data":{"issues":{"nodes":{}}}}'; do
    linear_answers "$answer"; : > "$TMP/herdr-calls.log"
    out=$("$E" task new demo ABC-122 2>&1) || fail "stopped on the answer $answer: $out"
    [ "$(tab_calls)" = 1 ] || fail "opened no tab on the answer $answer"
    case $out in *"could not check ABC-122"*) ;; *) fail "did not say the card was not checked on $answer: $out" ;; esac
  done
}

task_new_starts_anyway_without_curl() {
  card_demo; saved_key; hide_cmd curl
  out=$("$E" task new demo ABC-122 2>&1) || fail "task new exited non-zero: $out"
  [ "$(tab_calls)" = 1 ] || fail "expected one tab, got $(tab_calls)"
  case $out in *"could not check ABC-122 with Linear: curl is not installed"*) ;; *) fail "did not say curl is missing: $out" ;; esac
}

task_new_starts_anyway_without_jq() {
  # The stand-in curl goes first on PATH, before jq is hidden. With a
  # settings file and no jq it stops (task_new_needs_jq_only_for_a_settings_file).
  card_demo; saved_key; stub_linear; hide_cmd jq
  rm "$HOME/.config/ocnus/settings.json"
  out=$("$E" task new demo ABC-122 2>&1) || fail "task new exited non-zero: $out"
  [ "$(tab_calls)" = 1 ] || fail "expected one tab, got $(tab_calls)"
  [ "$(curl_count)" = 0 ] || fail "asked Linear with no jq to read the answer: $(curl_calls)"
  case $out in *"could not check ABC-122 with Linear: jq is not installed"*) ;; *) fail "did not say jq is missing: $out" ;; esac
}

# Only a definite no stops it. When Linear cannot be asked, the card starts
# with a note: the network is no reason to keep an agent from starting.
task_new_starts_anyway_when_linear_is_out_of_reach() {
  card_demo; saved_key; stub_linear; echo 6 > "$TMP/linear/exit"
  out=$("$E" task new demo ABC-122 2>&1) || fail "task new exited non-zero: $out"
  [ "$(tab_calls)" = 1 ] || fail "expected one tab, got $(tab_calls)"
  case $out in *"could not check ABC-122"*) ;; *) fail "did not say the card was not checked: $out" ;; esac
  # The card has started, so advice to run it again would open a second agent.
  case $out in *"run this again"*) fail "said to run it again, though the card started: $out" ;; esac
  case $out in *..*) fail "the note has a doubled full stop: $out" ;; esac
}

task_new_starts_anyway_with_a_key_linear_rejects() {
  card_demo; saved_key; stub_linear
  linear_answers '{"errors":[{"message":"Authentication required, not authenticated","extensions":{"type":"authentication error"}}]}'
  linear_status 401
  out=$("$E" task new demo ABC-122 2>&1) || fail "task new exited non-zero: $out"
  [ "$(tab_calls)" = 1 ] || fail "expected one tab, got $(tab_calls)"
  case $out in *"could not check ABC-122"*rejected*) ;; *) fail "did not say why the card was not checked: $out" ;; esac
  case $out in *"$KEY"*) fail "printed the key: $out" ;; esac
}

# --- tasks: the profile's model and effort ----------------------------------

# The argv of the last tab task new opened, as one line of JSON. The session
# ID it gives claude, as --session-id=<ID>, is new at each start, so it is
# set aside: the ID alone goes in $TMP/tab-session, which is empty when the
# argv had none, and the argv is printed without it.
tab_argv() {
  last_call | sed 's/^do tab\.new //' |
    jq -r '.argv[] | select(startswith("--session-id=")) | ltrimstr("--session-id=")' > "$TMP/tab-session" 2>/dev/null
  last_call | sed 's/^do tab\.new //' | jq -c '.argv | map(select(startswith("--session-id=") | not))' 2>&1
}

# The write-up runs on the write-up's model and effort from the settings
# file, the defaults when there is no file, and never on the build's.
task_new_starts_with_the_write_up_settings() {
  card_demo
  local mcp="--mcp-config=$REPO/agents/linear-mcp.json"
  rm "$HOME/.config/ocnus/settings.json"
  "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero with no settings file"
  [ "$(tab_argv)" = "[\"env\",\"-u\",\"ANTHROPIC_API_KEY\",\"-u\",\"ANTHROPIC_AUTH_TOKEN\",\"claude\",\"--agent=ocnus-write-up\",\"--strict-mcp-config\",\"$mcp\",\"--model=opus\",\"--effort=xhigh\",$(usage_settings_json demo ABC-122 write-up subscription)]" ] ||
    fail "with no settings file the write-up did not start on opus at xhigh: $(tab_argv)"
  "$E" profile set write-up model sonnet >/dev/null && "$E" profile set write-up effort high >/dev/null &&
    "$E" profile set build model haiku >/dev/null && "$E" profile set build effort low >/dev/null ||
    fail "could not set the profiles"
  "$E" task new demo ABC-123 >/dev/null || fail "task new exited non-zero"
  [ "$(tab_argv)" = "[\"env\",\"-u\",\"ANTHROPIC_API_KEY\",\"-u\",\"ANTHROPIC_AUTH_TOKEN\",\"claude\",\"--agent=ocnus-write-up\",\"--strict-mcp-config\",\"$mcp\",\"--model=sonnet\",\"--effort=high\",$(usage_settings_json demo ABC-123 write-up subscription)]" ] ||
    fail "the write-up did not start on sonnet at high: $(tab_argv)"
}

# A file that is not valid settings stops it before anything is opened, and
# says which file and what is wrong.
task_new_stops_on_a_broken_settings_file() {
  card_demo
  local f=$HOME/.config/ocnus/settings.json body want
  while IFS='|' read -r body want; do
    printf '%s\n' "$body" > "$f"
    : > "$TMP/herdr-calls.log"
    "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" && fail "task new exited zero with the file '$body'"
    grep -qF "$f is not valid settings: $want" "$TMP/err" || fail "the file '$body' did not give '$want': $(cat "$TMP/err")"
    [ "$(tab_calls)" = 0 ] || fail "opened a tab with the file '$body'"
    ! grep -q '^do space\.' "$TMP/herdr-calls.log" || fail "showed the space first: $(cat "$TMP/herdr-calls.log")"
  done <<'EOF'
not json|it is not JSON
{"profiles":{"write-up":{"effort":"extreme"}}}|the effort of write-up is "extreme"
EOF
}

# Without jq the file cannot be read, so it stops; with no file there is
# nothing to read, and it starts on the defaults.
task_new_needs_jq_only_for_a_settings_file() {
  card_demo
  hide_cmd jq
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" && fail "task new exited zero with a settings file and no jq"
  grep -q 'jq is not installed' "$TMP/err" || fail "did not say jq is missing: $(cat "$TMP/err")"
  [ "$(tab_calls)" = 0 ] || fail "opened a tab"
  rm "$HOME/.config/ocnus/settings.json"
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero with no settings file and no jq: $(cat "$TMP/err")"
  # The permission hook and the statusLine are put together without jq too,
  # and so is the session ID after them, which is new at each start: the call
  # is matched with the one it holds.
  local sid
  sid=$(last_call | sed -n 's/.*"--session-id=\([0-9a-f-]*\)".*/\1/p')
  case $(last_call) in *'"--model=opus","--effort=xhigh",'"$(usage_settings_json demo ABC-122 write-up subscription),\"--session-id=$sid\"]"*) ;; *) fail "did not start on the defaults: $(last_call)" ;; esac
}

PROFILE_CASES="task_new_starts_with_the_write_up_settings task_new_stops_on_a_broken_settings_file
  task_new_needs_jq_only_for_a_settings_file task_build_starts_with_the_build_settings
  task_build_stops_on_a_broken_settings_file"

# --- tasks: billing ---------------------------------------------------------

# An Anthropic API key saved in the env file, as `billing key` saves it, and
# another, exported where ocnus runs, as a human's shell profile could.
SAVED_ANTHROPIC=sk-ant-api03-Saved0123456789_abc
EXPORTED_ANTHROPIC=sk-ant-api03-Exported9876543210
save_anthropic_key() {
  printf '%s\n' "$SAVED_ANTHROPIC" | "$E" billing key >/dev/null || fail "could not save an Anthropic key"
}
export_other_keys() { export ANTHROPIC_API_KEY=$EXPORTED_ANTHROPIC ANTHROPIC_AUTH_TOKEN=made-up-token; }

# The value of the --settings= argument in the JSON argv on stdin, or
# nothing when it has none.
settings_arg() { jq -r '[.[] | strings | select(startswith("--settings="))] | .[0] // empty | ltrimstr("--settings=")'; }

# Fail unless the JSON $1 has an apiKeyHelper, a command that names the
# case's copy of ocnus and not the key, and, run with sh -c as claude runs
# it, prints the saved key, while another key is exported. $2 says which run
# it was.
helper_prints_the_key() {
  local helper out
  helper=$(printf '%s' "$1" | jq -er 'select(type == "object") | .apiKeyHelper | strings' 2>/dev/null) ||
    { fail "the --settings= JSON has no apiKeyHelper ($2): $1"; return; }
  case $helper in *"$REPO/cli/ocnus"*) ;; *) fail "the apiKeyHelper does not run the case's ocnus ($2): $helper" ;; esac
  case $helper in *"$SAVED_ANTHROPIC"*) fail "the apiKeyHelper holds the key ($2): $helper" ;; esac
  out=$(ANTHROPIC_API_KEY=$EXPORTED_ANTHROPIC ANTHROPIC_AUTH_TOKEN=made-up-token sh -c "$helper" 2>&1) ||
    { fail "the apiKeyHelper exited non-zero ($2): $out"; return; }
  [ "$out" = "$SAVED_ANTHROPIC" ] || fail "the apiKeyHelper did not print the saved key ($2): $out"
}

# Fail if the saved key is anywhere the case can see what hc, herdr-app or
# the agent were given: their calls, the environment each saw, and the
# agent's arguments and environment. $1 says which run it was.
key_seen_nowhere() {
  local f
  for f in "$TMP/hc-calls.log" "$TMP/hc-env.log" "$TMP/hc-runs.jsonl" "$TMP/herdr-calls.log" "$TMP/herdr-env.log" \
      "$TMP"/agent-arg.* "$TMP/agent-environ" "$TMP/agent-anthropic"; do
    [ -e "$f" ] || continue
    ! grep -qF "$SAVED_ANTHROPIC" "$f" || fail "the saved key is in ${f##*/} ($1)"
  done
}

# Fail unless the --settings= JSON $1 is the apiKeyHelper, the hook behind
# the agent's permission prompts and the statusLine alone, whose command is
# usage_line's for the space $2, the card $3 and the phase $4 on the account
# api. $5 says which run it was.
helper_and_line() {
  jq -e --arg line "$(usage_line "$2" "$3" "$4" api)" \
    'keys == ["apiKeyHelper", "hooks", "statusLine"] and (.hooks | keys) == ["PermissionRequest"]
     and .statusLine == {type: "command", command: $line}' <<< "$1" >/dev/null 2>&1 ||
    fail "the --settings= JSON is not the apiKeyHelper, the permission hook and the statusLine for $3 on api ($5): $1"
}

# With billing on api, the write-up agent runs on the saved key: claude
# starts through env's words, with the profile's flags as on the
# subscription, and one --settings= whose apiKeyHelper asks ocnus for the
# key, beside the permission hook and the statusLine with the card's words
# and the account, api. Neither the key nor an exported one is in an
# argument, or the environment, of hc, herdr-app or claude. With the app
# open, the tab's argv says so; with it closed, the argv herdr-core runs is
# run from env on, as the login shell around it would, with another key
# exported.
task_new_runs_on_the_api_key() {
  card_demo
  agent_stub claude
  save_anthropic_key
  "$E" billing api >/dev/null || fail "billing api exited non-zero"
  export_other_keys
  local mcp="--mcp-config=$REPO/agents/linear-mcp.json" argv cmd
  "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero"
  argv=$(tab_argv)
  jq -e --argjson env "$NO_ANTHROPIC" --arg mcp "$mcp" \
    '.[:6] == $env and .[6:11] == ["--agent=ocnus-write-up", "--strict-mcp-config", $mcp, "--model=opus", "--effort=xhigh"]
     and length == 12 and (.[11] | startswith("--settings="))' <<< "$argv" >/dev/null ||
    fail "the tab does not start claude on its profile with an apiKeyHelper: $argv"
  helper_prints_the_key "$(settings_arg <<< "$argv")" "the app open"
  helper_and_line "$(settings_arg <<< "$argv")" demo ABC-122 write-up "the app open"
  key_seen_nowhere "the app open"
  app_closed
  "$E" task new demo ABC-123 >/dev/null || fail "task new exited non-zero with the app closed"
  argv=$(hc_run_argv)
  jq -e --argjson env "$NO_ANTHROPIC" --arg mcp "$mcp" --arg msg "$(first_message ABC-123)" \
    'index("env") as $i | $i != null and .[$i:$i + 6] == $env
     and .[$i + 6:$i + 11] == ["--agent=ocnus-write-up", "--strict-mcp-config", $mcp, "--model=opus", "--effort=xhigh"]
     and (.[$i + 11] | startswith("--settings=")) and .[$i + 12:] == [$msg]' <<< "$argv" >/dev/null || {
    fail "herdr-core does not start claude on its profile with an apiKeyHelper: $argv"
    return
  }
  helper_prints_the_key "$(settings_arg <<< "$argv")" "the app closed"
  helper_and_line "$(settings_arg <<< "$argv")" demo ABC-123 write-up "the app closed"
  eval "cmd=($(jq -r '.[index("env"):] | @sh' <<< "$argv"))"
  # shellcheck disable=SC2016
  sh -c '"$@"' sh "${cmd[@]}" || fail "the agent's command exited non-zero"
  [ "$(cat "$TMP/agent-anthropic" 2>/dev/null)" = 'unset|unset' ] ||
    fail "the agent was started with the Anthropic variables: $(cat "$TMP/agent-anthropic" 2>/dev/null)"
  case $(agent_arg 6) in --settings=*) ;; *) fail "the agent's sixth argument is not --settings=: $(agent_arg 6)" ;; esac
  key_seen_nowhere "the app closed"
}

# With billing on api, the build agent runs on the saved key, as the
# write-up agent does, with the statusLine in the same --settings=, and so
# does a session continued with --continue.
task_build_runs_on_the_api_key() {
  build_demo
  save_anthropic_key
  "$E" billing api >/dev/null || fail "billing api exited non-zero"
  export_other_keys
  (cd "$WT" && "$E" task build demo ABC-1) || fail "task build exited non-zero"
  agent_ran || { fail "the agent did not start"; return; }
  [ "$(cat "$TMP/agent-argc")" = 7 ] || fail "the agent was given $(cat "$TMP/agent-argc") arguments, not 7"
  [ "$(agent_arg 1)" = --agent=ocnus-build ] || fail "the first argument is '$(agent_arg 1)'"
  [ "$(agent_arg 2)" = --strict-mcp-config ] || fail "the second argument is '$(agent_arg 2)'"
  [ "$(agent_arg 3)" = "--mcp-config=$REPO/agents/linear-mcp.json" ] || fail "the third argument is '$(agent_arg 3)'"
  [ "$(agent_arg 4)" = --model=opus ] || fail "the fourth argument is '$(agent_arg 4)'"
  [ "$(agent_arg 5)" = --effort=xhigh ] || fail "the fifth argument is '$(agent_arg 5)'"
  case $(agent_arg 6) in --settings=*) ;; *) fail "the sixth argument is not --settings=: $(agent_arg 6)" ;; esac
  [ "$(agent_arg 7)" = "$(cat "$TMP/agent-message")" ] || fail "the first message is not the last argument"
  case $(agent_arg 7) in *"Linear card ABC-1"*) ;; *) fail "the last argument is not the first message: $(agent_arg 7)" ;; esac
  [ "$(cat "$TMP/agent-anthropic" 2>/dev/null)" = 'unset|unset' ] ||
    fail "the agent was started with the Anthropic variables: $(cat "$TMP/agent-anthropic" 2>/dev/null)"
  helper_prints_the_key "$(agent_arg 6 | sed 's/^--settings=//')" "task build"
  helper_and_line "$(agent_arg 6 | sed 's/^--settings=//')" demo ABC-1 build "task build"
  key_seen_nowhere "task build"
  (cd "$WT" && "$E" task build demo ABC-1 --continue msg) || fail "task build --continue exited non-zero"
  [ "$(cat "$TMP/agent-argc")" = 8 ] || fail "the continued agent was given $(cat "$TMP/agent-argc") arguments, not 8"
  case $(agent_arg 6) in --settings=*) ;; *) fail "the continued agent's sixth argument is not --settings=: $(agent_arg 6)" ;; esac
  [ "$(agent_arg 7)" = --continue ] && [ "$(agent_arg 8)" = msg ] ||
    fail "the session was not continued with the message: '$(agent_arg 7)' '$(agent_arg 8)'"
  [ "$(cat "$TMP/agent-anthropic" 2>/dev/null)" = 'unset|unset' ] ||
    fail "the agent was continued with the Anthropic variables: $(cat "$TMP/agent-anthropic" 2>/dev/null)"
  helper_prints_the_key "$(agent_arg 6 | sed 's/^--settings=//')" "task build --continue"
  helper_and_line "$(agent_arg 6 | sed 's/^--settings=//')" demo ABC-1 build "task build --continue"
  key_seen_nowhere "task build --continue"
}

# On the subscription, a saved key changes nothing: the one --settings= is
# the permission hook and the statusLine alone, with no apiKeyHelper, and the
# key is nowhere the agents see, for task build or task new.
task_build_leaves_the_key_out_on_the_subscription() {
  build_demo
  stub_core
  save_anthropic_key
  "$E" billing subscription >/dev/null || fail "billing subscription exited non-zero"
  (cd "$WT" && "$E" task build demo ABC-1) || fail "task build exited non-zero"
  agent_ran || { fail "the agent did not start"; return; }
  [ "$(cat "$TMP/agent-argc")" = 7 ] || fail "the agent was given $(cat "$TMP/agent-argc") arguments, not 7"
  [ "$(agent_args | grep -c -e '^--settings')" = 1 ] && [ "$(agent_arg 6)" = "$(usage_settings demo ABC-1 build subscription)" ] ||
    fail "the agent was not given the permission hook and the statusLine alone: $(agent_args)"
  case $(agent_args) in *apiKeyHelper*) fail "the agent was given an apiKeyHelper: $(agent_args)" ;; esac
  [ "$(cat "$TMP/agent-anthropic" 2>/dev/null)" = 'unset|unset' ] ||
    fail "the agent was started with the Anthropic variables: $(cat "$TMP/agent-anthropic" 2>/dev/null)"
  key_seen_nowhere "task build"
  : > "$TMP/herdr-calls.log"
  "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero"
  [ "--settings=$(tab_argv | settings_arg)" = "$(usage_settings demo ABC-122 write-up subscription)" ] ||
    fail "task new gave claude more than the permission hook and the statusLine on the subscription: $(tab_argv)"
  [ "$(tab_argv | jq -c 'length')" = 12 ] || fail "task new's tab does not start claude as on the subscription: $(tab_argv)"
  key_seen_nowhere "task new"
}

# With billing on api and no key saved, task new stops before anything is
# opened or started, with the app open or closed, and says how to save one.
task_new_stops_on_api_with_no_key() {
  card_demo
  "$E" billing api >/dev/null || fail "billing api exited non-zero"
  export_other_keys
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" && fail "task new exited zero on api with no key saved"
  grep -qF 'ocnus billing key' "$TMP/err" || fail "did not say how to save a key: $(cat "$TMP/err")"
  [ "$(tab_calls)" = 0 ] || fail "opened a tab"
  ! grep -q '^do ' "$TMP/herdr-calls.log" || fail "asked Herdr to do something: $(cat "$TMP/herdr-calls.log")"
  app_closed
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" && fail "task new exited zero on api with no key saved, the app closed"
  grep -qF 'ocnus billing key' "$TMP/err" || fail "did not say how to save a key with the app closed: $(cat "$TMP/err")"
  [ "$(hc_runs)" = 0 ] || fail "started an agent in herdr-core: $(hc_calls)"
  start_logged ABC-122 && fail "recorded a start"
}

# The same for task build, and for a session it would continue.
task_build_stops_on_api_with_no_key() {
  build_demo
  "$E" billing api >/dev/null || fail "billing api exited non-zero"
  export_other_keys
  (cd "$WT" && "$E" task build demo ABC-1) >/dev/null 2>"$TMP/err" && fail "task build exited zero on api with no key saved"
  grep -qF 'ocnus billing key' "$TMP/err" || fail "did not say how to save a key: $(cat "$TMP/err")"
  (cd "$WT" && "$E" task build demo ABC-1 --continue msg) >/dev/null 2>"$TMP/err" &&
    fail "task build --continue exited zero on api with no key saved"
  grep -qF 'ocnus billing key' "$TMP/err" || fail "--continue did not say how to save a key: $(cat "$TMP/err")"
  agent_ran && fail "the agent started"
}

BILLING_CASES="task_new_runs_on_the_api_key task_build_runs_on_the_api_key
  task_build_leaves_the_key_out_on_the_subscription
  task_new_stops_on_api_with_no_key task_build_stops_on_api_with_no_key"

# --- tasks: the usage status line -------------------------------------------

# Fail unless the --settings= JSON $1 gives claude the statusLine that saves
# the usage limits and records what the session used as the card $4's of the
# space $3, in the phase $5, on the account $6, and the command in it, run
# with sh -c as claude runs it and handed a status line JSON on stdin, exits
# zero, prints nothing, saves the limits for `usage --json` and records the
# session as that card's, from anywhere and with no OCNUS_HOME of its own.
# $2 says which run it was.
#   status_line_saves_the_usage <JSON> <which run> <space> <card> <phase> <account>
status_line_saves_the_usage() {
  local line out now
  line=$(printf '%s' "$1" | jq -er '.statusLine | select(.type == "command") | .command | strings' 2>/dev/null) ||
    { fail "the --settings= JSON has no statusLine command ($2): $1"; return; }
  [ "$line" = "$(usage_line "$3" "$4" "$5" "$6")" ] ||
    fail "the statusLine does not run the case's ocnus usage record with the card's words ($2): $line"
  rm -f "$(usage_file)" "$(cost_file)"
  now=$(date +%s)
  out=$(status_json 37 $((now + 3600)) 64 $((now + 86400)) | jq -c --arg t "$TMP/t.jsonl" '.transcript_path = $t' |
    (cd / && env -u OCNUS_HOME sh -c "$line") 2>&1) ||
    { fail "the statusLine exited non-zero ($2): $out"; return; }
  [ -z "$out" ] || fail "the statusLine printed something ($2): $out"
  jq -e '.five_hour.used == 37 and .seven_day.used == 64' <<< "$("$E" usage --json 2>&1)" >/dev/null ||
    fail "the statusLine did not save the usage ($2): $("$E" usage --json 2>&1)"
  [ "$(cost_q "select space || ' ' || card || ' ' || phase from sessions where id = '0b1c2d3e';")" = "$3 $4 $5" ] ||
    fail "the statusLine did not record the session as $4's ($2): $(cost_q 'select * from sessions;')"
}

# On the subscription, the write-up agent starts with a --settings= whose
# statusLine saves the usage limits Claude Code hands it, after the profile's
# flags, in the tab the app opens and in the terminal herdr-core starts.
task_new_gives_the_agent_the_usage_status_line() {
  card_demo
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero: $(cat "$TMP/err")"
  [ "$(tab_argv | jq -r '.[-1]')" = "$(usage_settings demo ABC-122 write-up subscription)" ] && [ "$(tab_argv | jq -r '.[-2]')" = --effort=xhigh ] ||
    fail "the agent did not start with the statusLine after its profile's flags: $(tab_argv)"
  status_line_saves_the_usage "$(tab_argv | settings_arg)" "the app open" demo ABC-122 write-up subscription
  app_closed
  "$E" task new demo ABC-123 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero with the app closed: $(cat "$TMP/err")"
  jq -e --arg usage "$(usage_settings demo ABC-123 write-up subscription)" '.[-2] == $usage and .[-3] == "--effort=xhigh"' <<< "$(hc_run_argv)" >/dev/null ||
    fail "herdr-core did not start the agent with the statusLine before its first message: $(hc_run_argv)"
  status_line_saves_the_usage "$(hc_run_argv | settings_arg)" "the app closed" demo ABC-123 write-up subscription
}

# On the subscription, the build agent starts with the statusLine too, and
# so does a session continued with --continue.
task_build_gives_the_agent_the_usage_status_line() {
  build_demo
  (cd "$WT" && "$E" task build demo ABC-1) || fail "task build exited non-zero"
  agent_ran || { fail "the agent did not start"; return; }
  [ "$(agent_arg 6)" = "$(usage_settings demo ABC-1 build subscription)" ] || fail "the agent did not start with the statusLine: $(agent_args)"
  status_line_saves_the_usage "$(agent_arg 6 | sed 's/^--settings=//')" "task build" demo ABC-1 build subscription
  (cd "$WT" && "$E" task build demo ABC-1 --continue msg) || fail "task build --continue exited non-zero"
  [ "$(agent_arg 6)" = "$(usage_settings demo ABC-1 build subscription)" ] || fail "the continued agent did not have the statusLine: $(agent_args)"
}

# While the host is recorded, the hooks and the statusLine are in one
# --settings=, for task new and task build.
task_agents_get_the_hooks_and_the_status_line_in_one_settings() {
  build_demo; stub_core; host_recording_on
  local f
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero: $(cat "$TMP/err")"
  [ "$(tab_argv | jq '[.[] | select(startswith("--settings="))] | length')" = 1 ] ||
    fail "task new gave claude more than one --settings=: $(tab_argv)"
  f=$(marks_file ABC-122 write-up)
  [ "$(tab_argv | jq -r '.[]' | hooks_in)" = "$(want_hooks "$f")" ] || fail "task new's agent lost its hooks: $(tab_argv)"
  tab_argv | settings_arg | jq -e 'keys == ["hooks", "statusLine"]' >/dev/null ||
    fail "task new's --settings= is not the hooks and the statusLine: $(tab_argv | settings_arg)"
  status_line_saves_the_usage "$(tab_argv | settings_arg)" "task new" demo ABC-122 write-up subscription
  (cd "$WT" && "$E" task build demo ABC-1) || fail "task build exited non-zero"
  [ "$(cat "$TMP/agent-argc")" = 7 ] && [ "$(agent_args | grep -c -e '^--settings=')" = 1 ] ||
    fail "task build did not give claude one --settings=: $(agent_args)"
  [ "$(agent_args | hooks_in)" = "$(want_hooks "$(marks_file ABC-1 build)")" ] || fail "task build's agent lost its hooks: $(agent_args)"
  status_line_saves_the_usage "$(agent_arg 6 | sed 's/^--settings=//')" "task build" demo ABC-1 build subscription
}

# On the API there are no usage limits to read, but each agent's statusLine
# records what its session used all the same, as spend: both agents get it,
# with the account api, whether the host is recorded or not. It is in the
# one --settings= that holds the apiKeyHelper and the hooks, the permission
# hook among them, since Claude Code reads only the last one it is given.
task_agents_get_the_status_line_on_api() {
  build_demo; stub_core
  save_anthropic_key
  "$E" billing api >/dev/null || fail "billing api exited non-zero"
  local rec keys='["apiKeyHelper", "hooks", "statusLine"]'
  for rec in off on; do
    [ "$rec" = off ] || host_recording_on
    : > "$TMP/herdr-calls.log"
    "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero, recording $rec: $(cat "$TMP/err")"
    [ "$(tab_argv | jq '[.[] | select(startswith("--settings="))] | length')" = 1 ] ||
      fail "task new gave claude more than one --settings= on the API, recording $rec: $(tab_argv)"
    tab_argv | settings_arg | jq -e "keys == $keys" >/dev/null ||
      fail "task new's --settings= on the API is not $keys, recording $rec: $(tab_argv | settings_arg)"
    helper_prints_the_key "$(tab_argv | settings_arg)" "task new, recording $rec"
    status_line_saves_the_usage "$(tab_argv | settings_arg)" "task new, recording $rec" demo ABC-122 write-up api
    (cd "$WT" && "$E" task build demo ABC-1) || fail "task build exited non-zero, recording $rec"
    [ "$(cat "$TMP/agent-argc")" = 7 ] && [ "$(agent_args | grep -c -e '^--settings=')" = 1 ] ||
      fail "task build did not give claude one --settings= on the API, recording $rec: $(agent_args)"
    agent_arg 6 | sed 's/^--settings=//' | jq -e "keys == $keys" >/dev/null ||
      fail "task build's --settings= on the API is not $keys, recording $rec: $(agent_arg 6)"
    helper_prints_the_key "$(agent_arg 6 | sed 's/^--settings=//')" "task build, recording $rec"
    status_line_saves_the_usage "$(agent_arg 6 | sed 's/^--settings=//')" "task build, recording $rec" demo ABC-1 build api
  done
  [ "$(tab_argv | jq -r '.[]' | hooks_in)" = "$(want_hooks "$(marks_file ABC-122 write-up)")" ] ||
    fail "task new's agent lost its hooks on the API: $(tab_argv)"
  [ "$(agent_args | hooks_in)" = "$(want_hooks "$(marks_file ABC-1 build)")" ] || fail "task build's agent lost its hooks on the API: $(agent_args)"
}

USAGE_LINE_CASES="task_new_gives_the_agent_the_usage_status_line task_build_gives_the_agent_the_usage_status_line
  task_agents_get_the_hooks_and_the_status_line_in_one_settings task_agents_get_the_status_line_on_api"

CARD_CASES="task_new_refuses_a_card_linear_does_not_have task_new_starts_a_card_linear_has
  task_new_asks_linear_nothing_without_a_key task_new_starts_anyway_when_linear_is_out_of_reach
  task_new_starts_anyway_with_a_key_linear_rejects task_new_starts_anyway_when_the_answer_lists_no_cards
  task_new_starts_anyway_without_curl task_new_starts_anyway_without_jq
  task_new_takes_the_harness_from_the_env_file task_new_prefers_an_exported_harness_to_the_env_file
  task_new_starts_an_agent task_new_takes_a_lowercase_card
  task_new_makes_no_task_folder task_new_selects_an_open_space
  task_new_refuses_a_bad_card task_new_refuses_unknown_space task_new_needs_the_skills_linked
  task_new_needs_a_harness task_new_honors_the_harness_setting task_new_needs_the_write_up_profile_linked
  task_new_runs_with_the_app_closed task_new_starts_in_herdr_core task_new_starts_in_herdr_core_with_no_shell
  task_new_leaves_anthropic_keys_out
  task_new_reuses_the_spaces_herdr_id task_new_starts_herdr_core task_new_leaves_claude_variables_out_of_herdr
  task_new_says_when_herdr_core_will_not_start
  task_new_without_herdr
  task_new_says_when_the_tab_fails task_new_escapes_the_folder
  task_new_trusts_before_the_tab_opens
  task_new_leaves_trusted_claude_state_alone task_new_starts_when_trust_cannot_be_written
  task_new_does_not_trust_a_linked_space"

# --- tasks: setup -----------------------------------------------------------

# Give a repo made by task_demo a justfile on its default branch, here and on
# its origin. $2 is the justfile's text; the default has a setup recipe.
give_setup() {
  local repo=$HOME/Dev/$1
  printf '%b' "${2:-setup:\n\techo\n}" > "$repo/justfile"
  git -C "$repo" add justfile
  git -C "$repo" -c user.name=t -c user.email=t@t commit -q -m justfile
  git -C "$repo" push -q origin main
}

# Setup is off unless OCNUS_SETUP is 1. The cases about what it does turn
# it on.
setup_on() { export OCNUS_SETUP=1; }

task_start_leaves_setup_off() {
  stub_just; task_demo api; give_setup api
  linear_answers "$(card_answer ABC-1 X feat)" "$(card_answer ABC-2 Y feat)"
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero"
  [ -d "$T/abc-1-x/api" ] || fail "no worktree"
  [ "$(last_call)" = "$(start_tab abc-1-x "$T/abc-1-x/api")" ] || fail "did not open the tab with the agent alone: $(last_call)"
  case $out in *"setup     not run"*"OCNUS_SETUP=1"*) ;; *) fail "did not say setup is off: $out" ;; esac
  case $out in *"running in the tab"*) fail "said setup is running: $out" ;; esac
  # Only 1 turns it on.
  OCNUS_SETUP=0 "$E" task start demo ABC-2 >/dev/null || fail "task start exited non-zero with OCNUS_SETUP=0"
  [ "$(tab_line)" = "ocnus task build demo ABC-2" ] || fail "OCNUS_SETUP=0 put setup in the tab: $(tab_line)"
}

task_start_turns_setup_on_from_the_env_file() {
  stub_just; task_demo api; give_setup api
  mkdir -p "$(dirname "$(env_file)")"
  echo 'OCNUS_SETUP=1' > "$(env_file)"; chmod 600 "$(env_file)"
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  [ "$(tab_line)" = "just setup && ocnus task build demo ABC-1" ] || fail "the env file did not turn setup on: $(tab_line)"
}

task_start_runs_setup_one_repo() {
  setup_on
  stub_just; task_demo api; give_setup api
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero"
  [ "$(tab_line)" = "just setup && ocnus task build demo ABC-1" ] || fail "wrong line for the tab: $(tab_line)"
  case $out in *"setup     api (running in the tab)"*) ;; *) fail "did not report setup: $out" ;; esac
}

# Setup goes to the new tab as part of its command, never typed into it, and
# the terminal tab.new names is the one hc labels.
task_start_sends_setup_to_the_new_tab() {
  setup_on
  stub_just; task_demo api; give_setup api
  cat > "$TMP/bin/herdr-app" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/herdr-calls.log"
[ "\$1" = status ] && echo '  "layout": "test",'
[ "\$2" = tab.new ] && printf '{\n  "space": "sp1",\n  "tab": "tb1",\n  "terminal": "t42"\n}\n'
exit 0
EOF
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  [ "$(last_call)" = "$(start_tab abc-1-x "$T/abc-1-x/api" 'just setup && ocnus task build demo ABC-1')" ] ||
    fail "the tab does not run setup, then the agent: $(last_call)"
  [ "$(hc_calls | grep -v '^server ' | grep -vxF "$SPACE_TABS_READ")" = "label t42 $TASK_LABELS" ] ||
    fail "did not label the terminal tab.new named, and only that: $(hc_calls)"
}

task_start_runs_setup_several_repos() {
  setup_on
  stub_just; task_demo api web docs; give_setup api; give_setup docs
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero"
  [ "$(tab_line)" = "(cd ./'api' && just setup) && (cd ./'docs' && just setup) && ocnus task build demo ABC-1" ] || fail "wrong line for the tab: $(tab_line)"
  case $out in *"setup     web skipped: no justfile"*) ;; *) fail "did not report the skipped repo: $out" ;; esac
  case $out in *"setup     docs (running in the tab)"*) ;; *) fail "did not report docs: $out" ;; esac
}

# ocnus's own repo provides what it asks of others: with its justfile, a
# task on it runs `just setup` in the tab and skips nothing. Without the file,
# give_setup would fall back to its own recipe, so the case checks first.
task_start_runs_ocnus_own_setup() {
  setup_on
  [ -f "$ROOT/justfile" ] || { fail "ocnus has no justfile at its root"; return; }
  stub_just; task_demo ocnus; give_setup ocnus "$(cat "$ROOT/justfile")"
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero"
  [ "$(tab_line)" = "just setup && ocnus task build demo ABC-1" ] || fail "did not run just setup in the tab: $(tab_line)"
  case $out in *"setup     ocnus (running in the tab)"*) ;; *) fail "did not report setup: $out" ;; esac
  case $out in *skipped*) fail "said setup was skipped: $out" ;; esac
}

task_start_skips_setup_without_a_recipe() {
  setup_on
  stub_just; task_demo api; give_setup api 'setup-db:\n\techo\npresetup:\n\techo\n'
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero"
  [ "$(tab_line)" = "ocnus task build demo ABC-1" ] || fail "put setup in the tab: $(tab_line)"
  case $out in *"setup     api skipped: its justfile has no setup recipe"*) ;; *) fail "did not say why: $out" ;; esac
}

task_start_skips_an_unreadable_justfile() {
  setup_on
  stub_just; task_demo api; give_setup api 'BROKEN\nsetup:\n\techo\n'
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero"
  [ "$(tab_line)" = "ocnus task build demo ABC-1" ] || fail "put setup in the tab: $(tab_line)"
  case $out in *"setup     api skipped: its justfile could not be read by just"*) ;; *) fail "did not say why: $out" ;; esac
}

task_start_ignores_a_parent_justfile() {
  setup_on
  export OCNUS_HOME=$TMP/outer
  mkdir -p "$OCNUS_HOME"
  printf 'setup:\n\techo\n' > "$OCNUS_HOME/justfile"
  stub_just; task_demo api
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero"
  [ -d "$OCNUS_HOME/spaces/demo/tasks/abc-1-x/api" ] || fail "no worktree"
  [ "$(tab_line)" = "ocnus task build demo ABC-1" ] || fail "ran a justfile from above the task: $(tab_line)"
  case $out in *"setup     api skipped: no justfile"*) ;; *) fail "did not report the skip: $out" ;; esac
}

task_start_quotes_repo_names() {
  setup_on
  stub_just; task_demo "my api" "it's"; give_setup "my api"; give_setup "it's"
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  [ "$(tab_line)" = "(cd ./'my api' && just setup) && (cd ./'it'\\''s' && just setup) && ocnus task build demo ABC-1" ] || fail "wrong line for the tab: $(tab_line)"
}

task_start_without_just() {
  setup_on
  task_demo api; give_setup api
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero without just"
  [ -d "$T/abc-1-x/api" ] || fail "no worktree"
  [ "$(tab_line)" = "ocnus task build demo ABC-1" ] || fail "put setup in the tab: $(tab_line)"
  case $out in *"just is not installed"*"https://just.systems"*) ;; *) fail "did not say just is missing: $out" ;; esac
}

# Without hc, Herdr is not installed, setup or not: task start stops before it
# makes anything, and says how to install Herdr.
task_start_without_hc() {
  setup_on
  stub_just; task_demo api; give_setup api
  hide_cmd hc
  "$E" task start demo ABC-1 >"$TMP/out" 2>"$TMP/err" && fail "task start exited zero without hc"
  grep -qF 'curl -fsSL https://releases.herdr.dev/app/install.sh | sh' "$TMP/err" || fail "did not give the install line: $(cat "$TMP/err")"
  nothing_started "no hc"
  case $(cat "$TMP/out") in *"running in the tab"* | *"starting in the tab"*) fail "said setup or the agent is running: $(cat "$TMP/out")" ;; esac
}

# tab.new names no terminal: the tab runs setup and the agent all the same,
# since they are its command, and only the labels are missing.
task_start_without_a_terminal() {
  setup_on
  stub_just; task_demo api; give_setup api
  cat > "$TMP/bin/herdr-app" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/herdr-calls.log"
[ "\$1" = status ] && echo '  "layout": "test",'
exit 0
EOF
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero with no terminal"
  [ -d "$T/abc-1-x/api" ] || fail "no worktree"
  [ "$(tab_line)" = "just setup && ocnus task build demo ABC-1" ] || fail "wrong line for the tab: $(tab_line)"
  [ -z "$(hc_calls | grep -v '^server ' | grep -vxF "$SPACE_TABS_READ")" ] || fail "asked hc about a terminal it was not given: $(hc_calls)"
  case $out in *"could not label the tab's terminal"*) ;; *) fail "did not say the terminal is not labelled: $out" ;; esac
  case $out in *"setup     api (running in the tab)"*"agent     starting in the tab"*) ;; *) fail "did not say setup and the agent are running: $out" ;; esac
}

# hc cannot label the tab's terminal: that is a note, and the task and its
# agent go on, since the tab already runs them.
task_start_when_the_terminal_cannot_be_labelled() {
  setup_on
  stub_just; task_demo api; give_setup api
  mv "$TMP/bin/hc" "$TMP/bin/hc-core"
  cat > "$TMP/bin/hc" <<EOF
#!/usr/bin/env bash
[ "\$1" = label ] && { echo "\$*" >> "$TMP/hc-calls.log"; exit 3; }
exec "$TMP/bin/hc-core" "\$@"
EOF
  chmod +x "$TMP/bin/hc"
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero when hc could not label the terminal"
  [ -d "$T/abc-1-x/api" ] || fail "no worktree"
  hc_calls | grep -qx "label t9 $TASK_LABELS" || fail "did not try to label the terminal: $(hc_calls)"
  case $out in *"could not label the tab's terminal"*) ;; *) fail "did not say the terminal is not labelled: $out" ;; esac
  case $out in *"setup     api (running in the tab)"*"agent     starting in the tab"*) ;; *) fail "did not say setup and the agent are running: $out" ;; esac
  case $out in *"Opened task 'abc-1-x'"*) ;; *) fail "did not say the task was opened: $out" ;; esac
}

SETUP_CASES="task_start_leaves_setup_off task_start_turns_setup_on_from_the_env_file
  task_start_runs_setup_one_repo task_start_sends_setup_to_the_new_tab
  task_start_runs_setup_several_repos task_start_runs_ocnus_own_setup
  task_start_skips_setup_without_a_recipe
  task_start_skips_an_unreadable_justfile task_start_ignores_a_parent_justfile
  task_start_quotes_repo_names task_start_without_just task_start_without_hc
  task_start_without_a_terminal task_start_when_the_terminal_cannot_be_labelled"

# --- tasks: the agent in the task's tab -------------------------------------

# The task's tab runs `ocnus task build` as its command, after setup when
# setup runs, so the agent starts on the card with no one typing there.
task_start_starts_the_agent_in_the_tab() {
  task_demo api
  out=$("$E" task start demo abc-1) || fail "task start exited non-zero"
  [ "$(tab_line)" = "ocnus task build demo ABC-1" ] || fail "wrong line for the tab: $(tab_line)"
  ! hc_calls | grep -q '^send ' || fail "typed into the tab: $(hc_calls)"
  case $out in *"agent     starting in the tab: ocnus task build demo ABC-1"*) ;; *) fail "did not say the agent is starting: $out" ;; esac
}

# No tab could be opened for the task, with the app open or closed: the agent
# did not start, so the message says how to start it.
task_start_says_how_to_start_the_agent_when_the_tab_fails() {
  setup_on
  stub_just; task_demo api; give_setup api
  linear_answers "$(card_answer ABC-1 X feat)" "$(card_answer ABC-2 Y feat)"
  cat > "$TMP/bin/herdr-app" <<EOF
#!/usr/bin/env bash
[ -e "$TMP/herdr-closed" ] && exit 1
[ "\$1" = status ] && echo '  "layout": "test",'
[ "\$2" = tab.new ] && exit 1
exit 0
EOF
  "$E" task start demo ABC-1 >"$TMP/out" 2>"$TMP/err" && fail "exited zero when the tab could not be opened"
  grep -qF "just setup && ocnus task build demo ABC-1" "$TMP/err" || fail "did not say how to start the agent: $(cat "$TMP/err")"
  app_closed; core_run_fails
  "$E" task start demo ABC-2 >"$TMP/out" 2>"$TMP/err" && fail "exited zero when herdr-core could not start the terminal"
  grep -qF "just setup && ocnus task build demo ABC-2" "$TMP/err" || fail "did not say how to start the agent: $(cat "$TMP/err")"
  case $(cat "$TMP/out") in *"starting in the tab"* | *"running in the tab"*) fail "said the agent is starting: $(cat "$TMP/out")" ;; esac
}

# A worktree takes the trust of its repo's own checkout, never of the space
# folder above it. task start only reads Claude Code's file, and says when the
# agent will be asked.
task_start_notes_a_repo_claude_code_has_not_trusted() {
  claude_state; task_demo api
  cp "$HOME/.claude.json" "$TMP/before"
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero"
  case $out in *"Claude Code will ask once in the tab whether to trust api"*) ;; *) fail "did not say Claude Code will ask: $out" ;; esac
  cmp -s "$HOME/.claude.json" "$TMP/before" || fail "wrote Claude Code's file: $(cat "$HOME/.claude.json")"
}

task_start_says_nothing_of_a_trusted_repo() {
  task_demo api
  claude_state "{\"projects\":{\"$HOME/Dev/api\":{\"hasTrustDialogAccepted\":true}}}"
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero"
  case $out in *"whether to trust"*) fail "spoke of trust for a repo Claude Code trusts: $out" ;; esac
}

# With several repos the tab is in the task folder, inside the space folder
# that space new trusts.
task_start_says_nothing_of_trust_for_several_repos() {
  claude_state; task_demo api web
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero"
  case $out in *"whether to trust"*) fail "spoke of trust for a tab in the task folder: $out" ;; esac
}

# The log shows when the work was started, and reads straight through from the
# approval to the build: breakdown hands on to start, and start is the row
# task start records.
task_start_follows_breakdown_by_one_name() {
  task_demo api
  printf 'step: breakdown\nstatus: done\nnext: start\nsummary: Approved as one piece.\n' |
    "$E" task handoff demo ABC-1 >/dev/null 2>&1 || fail "task handoff refused breakdown with next: start"
  out=$("$E" task log demo) || fail "task log with no card exited non-zero"
  printf '%s\n' "$out" | grep -Eq '^ABC-1 +breakdown done, then start +for ' ||
    fail "the card list does not show breakdown done, then start: $out"
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  out=$("$E" task log demo ABC-1) || fail "task log exited non-zero"
  printf '%s\n' "$out" | grep -Eq '  breakdown  done, then start( |$)' ||
    fail "the log does not show breakdown done, then start: $out"
  printf '%s\n' "$out" | grep -Eq '  start      done, then build$' ||
    fail "the log does not show start done, then build: $out"
  [ "$(printf '%s\n' "$out" | grep -Eo '(breakdown|start) +done, then [a-z]+' | tr -s ' ' | tr '\n' '|')" = \
    'breakdown done, then start|start done, then build|' ] || fail "not breakdown, then start, in that order: $out"
}

# A store that cannot be written never stops the task.
task_start_starts_when_the_store_cannot_be_written() {
  task_demo api
  mkdir -p "$HOME/.config/ocnus/ocnus.db"
  out=$("$E" task start demo ABC-1) || fail "task start exited non-zero with a store it cannot write"
  [ -d "$T/abc-1-x/api" ] || fail "no worktree"
  case $out in *"could not record"*) ;; *) fail "did not say the start was not recorded: $out" ;; esac
}

# The space "demo" as task start leaves it for the card ABC-1: skills
# linked, the task's folder with a worktree's folder in it, and an agent on
# PATH that notes where it ran and what it was told.
build_demo() {
  "$E" install >/dev/null
  "$E" space new demo >/dev/null
  agent_stub claude
  WT=$P/demo/tasks/abc-1-x/api
  mkdir -p "$WT"
}
agent_ran() { [ -e "$TMP/agent-folder" ]; }

# An agent on PATH, named $1, that notes where it ran, how many arguments it
# was given, each one in agent-arg.<n>, its last, the first message, in
# agent-message, the space and card it was named, as
# OCNUS_SPACE|OCNUS_CARD, in agent-env, the Anthropic variables
# that would put it on the API, as ANTHROPIC_API_KEY|ANTHROPIC_AUTH_TOKEN, in
# agent-anthropic, and the whole environment it sees, as env prints it, in
# agent-environ.
#
# The session ID claude is given, as --session-id=<ID>, is new at each start,
# so it is set aside: it is not counted or kept among the arguments. The ID
# alone goes in agent-session, and where the flag stood, with how many
# arguments there were with it, in agent-session-at, as `7 8` for the seventh
# of eight. An agent given none leaves neither file.
agent_stub() {
  cat > "$TMP/bin/$1" <<EOF
#!/usr/bin/env bash
pwd -P > "$TMP/agent-folder"
env > "$TMP/agent-environ"
printf '%s|%s' "\${OCNUS_SPACE-unset}" "\${OCNUS_CARD-unset}" > "$TMP/agent-env"
printf '%s|%s' "\${ANTHROPIC_API_KEY-unset}" "\${ANTHROPIC_AUTH_TOKEN-unset}" > "$TMP/agent-anthropic"
rm -f "$TMP"/agent-arg.* "$TMP/agent-session" "$TMP/agent-session-at"
n=0 i=0
for a in "\$@"; do
  i=\$((i + 1))
  case \$a in
    --session-id=*)
      printf '%s' "\${a#--session-id=}" > "$TMP/agent-session"
      echo "\$i \$#" > "$TMP/agent-session-at"
      continue ;;
  esac
  n=\$((n + 1)); printf '%s' "\$a" > "$TMP/agent-arg.\$n"
done
echo "\$n" > "$TMP/agent-argc"
printf '%s' "\$a" > "$TMP/agent-message"
EOF
  chmod +x "$TMP/bin/$1"
}
agent_arg() { cat "$TMP/agent-arg.$1" 2>/dev/null; }

task_build_starts_the_agent() {
  build_demo
  (cd "$WT" && "$E" task build demo abc-1) || fail "task build exited non-zero"
  agent_ran || fail "the agent did not start"
  [ "$(cat "$TMP/agent-folder")" = "$WT" ] || fail "the agent started in $(cat "$TMP/agent-folder")"
  local msg want d
  # The build profile, the Linear server alone, the build's model and
  # effort, the settings, then the first message last.
  [ "$(cat "$TMP/agent-argc")" = 7 ] || fail "the agent was given $(cat "$TMP/agent-argc") arguments, not 7"
  [ "$(agent_arg 1)" = --agent=ocnus-build ] || fail "the first argument is '$(agent_arg 1)'"
  [ "$(agent_arg 2)" = --strict-mcp-config ] || fail "the second argument is '$(agent_arg 2)'"
  [ "$(agent_arg 3)" = "--mcp-config=$REPO/agents/linear-mcp.json" ] || fail "the third argument is '$(agent_arg 3)'"
  [ "$(agent_arg 4)" = --model=opus ] || fail "the fourth argument is '$(agent_arg 4)'"
  [ "$(agent_arg 5)" = --effort=xhigh ] || fail "the fifth argument is '$(agent_arg 5)'"
  [ "$(agent_arg 6)" = "$(usage_settings demo ABC-1 build subscription)" ] || fail "the sixth argument is not the settings: $(agent_arg 6)"
  msg=$(cat "$TMP/agent-message")
  [ "$(agent_arg 7)" = "$msg" ] || fail "the first message is not the last argument"
  for want in "Linear card ABC-1" "ocnus space \`demo\`" sdlc-build sdlc-review sdlc-pr "ocnus task handoff demo ABC-1"; do
    case $msg in *"$want"*) ;; *) fail "the first message does not mention '$want': $msg" ;; esac
  done
  case $msg in *"{card}"* | *"{space}"*) fail "a placeholder was left in the first message: $msg" ;; esac
  # The task folder of several repos, and that of a card whose title had no
  # plain words, are the card's too.
  mkdir -p "$P/demo/tasks/abc-1"
  for d in "$P/demo/tasks/abc-1-x" "$P/demo/tasks/abc-1"; do
    (cd "$d" && "$E" task build demo ABC-1) || fail "task build refused $d"
    [ "$(cat "$TMP/agent-folder")" = "$d" ] || fail "the agent started in $(cat "$TMP/agent-folder"), not $d"
  done
}

# With --continue and a message, and no build session recorded, task build
# continues claude's last session in the task, with that message: the build profile, the Linear server alone,
# the build's model and effort, the statusLine, then --continue and the
# message, as
# ocnus's watch has the tab's shell run it to wake an agent that has
# exited. A bare `claude --continue` would lose the profile. Another harness
# refuses it, and so does --continue with no message, or anything else
# after the card.
task_build_continues_the_agents_last_session() {
  build_demo
  (cd "$WT" && "$E" task build demo ABC-1 --continue msg) || fail "task build --continue exited non-zero"
  agent_ran || fail "the agent did not start"
  [ "$(cat "$TMP/agent-folder")" = "$WT" ] || fail "the agent started in $(cat "$TMP/agent-folder")"
  [ "$(cat "$TMP/agent-argc")" = 8 ] || fail "the agent was given $(cat "$TMP/agent-argc") arguments, not 8"
  [ "$(agent_arg 1)" = --agent=ocnus-build ] || fail "the first argument is '$(agent_arg 1)'"
  [ "$(agent_arg 2)" = --strict-mcp-config ] || fail "the second argument is '$(agent_arg 2)'"
  [ "$(agent_arg 3)" = "--mcp-config=$REPO/agents/linear-mcp.json" ] || fail "the third argument is '$(agent_arg 3)'"
  [ "$(agent_arg 4)" = --model=opus ] || fail "the fourth argument is '$(agent_arg 4)'"
  [ "$(agent_arg 5)" = --effort=xhigh ] || fail "the fifth argument is '$(agent_arg 5)'"
  [ "$(agent_arg 6)" = "$(usage_settings demo ABC-1 build subscription)" ] || fail "the sixth argument is '$(agent_arg 6)', not the settings"
  [ "$(agent_arg 7)" = --continue ] || fail "the seventh argument is '$(agent_arg 7)', not --continue"
  [ "$(agent_arg 8)" = msg ] || fail "the last argument is '$(agent_arg 8)', not the message"
  [ "$(cat "$TMP/agent-env" 2>/dev/null)" = 'demo|ABC-1' ] ||
    fail "the agent was not named its space and card: $(cat "$TMP/agent-env" 2>/dev/null)"
  rm -f "$TMP/agent-folder"
  agent_stub codex
  (cd "$WT" && OCNUS_HARNESS=codex "$E" task build demo ABC-1 --continue msg) >/dev/null 2>"$TMP/err" &&
    fail "codex was started with --continue"
  grep -qF -- '--continue is Claude Code' "$TMP/err" || fail "did not say --continue is Claude Code's: $(cat "$TMP/err")"
  local args
  for args in '--continue' "--continue ''" 'msg' '--continue msg more'; do
    eval "set -- $args"
    (cd "$WT" && "$E" task build demo ABC-1 "$@") >/dev/null 2>"$TMP/err" && fail "started the agent with: $args"
    grep -qF 'usage: ocnus task build <space> <card> [--continue <message>]' "$TMP/err" ||
      fail "did not give the usage for: $args: $(cat "$TMP/err")"
  done
  agent_ran && fail "the agent started"
}

# The build agent is named its space and card, so that every command it
# runs has them: `ocnus tests run` records its test runs as the card's.
# The card is in its usual upper-case form, whatever form it was given in.
task_build_names_the_card_and_space_to_the_agent() {
  build_demo
  (cd "$WT" && "$E" task build demo abc-1) || fail "task build exited non-zero"
  agent_ran || fail "the agent did not start"
  [ "$(cat "$TMP/agent-env" 2>/dev/null)" = 'demo|ABC-1' ] ||
    fail "the agent was not named its space and card: $(cat "$TMP/agent-env" 2>/dev/null)"
}

# The build agent runs on the Claude subscription: an ANTHROPIC_API_KEY or
# ANTHROPIC_AUTH_TOKEN exported where task build runs would put claude on the
# API instead, so claude starts without them, and continues without them too.
task_build_leaves_anthropic_keys_out() {
  build_demo
  export ANTHROPIC_API_KEY=sk-ant-made-up ANTHROPIC_AUTH_TOKEN=made-up-token
  (cd "$WT" && "$E" task build demo ABC-1) || fail "task build exited non-zero"
  [ "$(cat "$TMP/agent-anthropic" 2>/dev/null)" = 'unset|unset' ] ||
    fail "the agent was started with the Anthropic variables: $(cat "$TMP/agent-anthropic" 2>/dev/null)"
  rm -f "$TMP/agent-anthropic"
  (cd "$WT" && "$E" task build demo ABC-1 --continue msg) || fail "task build --continue exited non-zero"
  [ "$(cat "$TMP/agent-anthropic" 2>/dev/null)" = 'unset|unset' ] ||
    fail "the agent was continued with the Anthropic variables: $(cat "$TMP/agent-anthropic" 2>/dev/null)"
  [ "$(agent_arg 7)" = --continue ] && [ "$(agent_arg 8)" = msg ] ||
    fail "the session was not continued with the message: '$(agent_arg 7)' '$(agent_arg 8)'"
}

# The agent works where it starts, so that has to be the card's own task.
task_build_refuses_outside_the_cards_task() {
  build_demo
  mkdir -p "$P/demo/tasks/abc-2-y" "$P/demo/tasks/abc-12-z" "$TMP/elsewhere"
  local d
  for d in "$P/demo" "$P/demo/tasks" "$P/demo/tasks/abc-2-y" "$P/demo/tasks/abc-12-z" "$TMP/elsewhere"; do
    (cd "$d" && "$E" task build demo ABC-1) >/dev/null 2>"$TMP/err" && fail "started the agent in $d"
    grep -qF 'ocnus task start demo ABC-1' "$TMP/err" || fail "did not say how to start the task, in $d: $(cat "$TMP/err")"
  done
  agent_ran && fail "the agent started"
}

task_build_needs_a_harness() {
  build_demo
  hide_cmd claude
  (cd "$WT" && "$E" task build demo ABC-1) >/dev/null 2>"$TMP/err" && fail "exited zero with no harness on PATH"
  grep -q OCNUS_HARNESS "$TMP/err" || fail "did not name the setting: $(cat "$TMP/err")"
}

task_build_needs_the_skills_linked() {
  build_demo
  rm "$SK/sdlc-review"
  (cd "$WT" && "$E" task build demo ABC-1) >/dev/null 2>"$TMP/err" && fail "started the agent without sdlc-review"
  grep -q sdlc-review "$TMP/err" && grep -q 'ocnus update' "$TMP/err" || fail "did not say sdlc-review is missing: $(cat "$TMP/err")"
  ln -s "$REPO/skills/sdlc-review" "$SK/sdlc-review"
  rm "$SK/sdlc-build"
  (cd "$WT" && "$E" task build demo ABC-1) >/dev/null 2>"$TMP/err" && fail "started the agent without sdlc-build"
  grep -q sdlc-build "$TMP/err" && grep -q 'ocnus update' "$TMP/err" || fail "did not say sdlc-build is missing: $(cat "$TMP/err")"
  ln -s "$REPO/skills/sdlc-build" "$SK/sdlc-build"
  rm "$SK/sdlc-pr"
  (cd "$WT" && "$E" task build demo ABC-1) >/dev/null 2>"$TMP/err" && fail "started the agent without sdlc-pr"
  grep -q sdlc-pr "$TMP/err" && grep -q 'ocnus update' "$TMP/err" || fail "did not say sdlc-pr is missing: $(cat "$TMP/err")"
  agent_ran && fail "the agent started"
}

# claude starts with the build profile, so without it nothing is started.
task_build_needs_the_build_profile_linked() {
  build_demo
  rm "$AG/ocnus-build.md"
  (cd "$WT" && "$E" task build demo ABC-1) >/dev/null 2>"$TMP/err" && fail "started the agent with no build profile linked"
  grep -q ocnus-build "$TMP/err" && grep -q 'ocnus update' "$TMP/err" ||
    fail "did not say the build profile is missing: $(cat "$TMP/err")"
  agent_ran && fail "the agent started"
}

# Another harness starts as it always has: the first message alone, no
# profile, and none needed.
task_build_starts_another_harness_with_no_profile() {
  build_demo
  agent_stub codex
  rm "$AG/ocnus-build.md"
  # Nor are the profiles' settings read: a broken file does not stop it.
  echo 'not json' > "$HOME/.config/ocnus/settings.json"
  (cd "$WT" && OCNUS_HARNESS=codex "$E" task build demo ABC-1) || fail "task build exited non-zero"
  agent_ran || fail "the harness did not start"
  [ "$(cat "$TMP/agent-argc")" = 1 ] || fail "codex was given $(cat "$TMP/agent-argc") arguments, not the first message alone: $(agent_arg 1)"
  case $(cat "$TMP/agent-message") in *"Linear card ABC-1"*) ;; *) fail "codex was not given the first message: $(cat "$TMP/agent-message")" ;; esac
}

# The env file names the harness for `task build` too. claude is taken off
# PATH, so only the harness the file names can start.
task_build_takes_the_harness_from_the_env_file() {
  build_demo
  agent_stub myharness
  hide_cmd claude
  echo 'OCNUS_HARNESS=myharness' > "$(env_file)"
  (cd "$WT" && "$E" task build demo ABC-1) 2>"$TMP/err" || fail "task build exited non-zero: $(cat "$TMP/err")"
  agent_ran || fail "the harness did not start"
  [ "$(cat "$TMP/agent-argc")" = 1 ] || fail "myharness was given $(cat "$TMP/agent-argc") arguments, not the first message alone: $(agent_arg 1)"
}

# The build runs on the build's model and effort from the settings file, and
# never on the write-up's.
task_build_starts_with_the_build_settings() {
  build_demo
  "$E" profile set build model sonnet >/dev/null && "$E" profile set build effort high >/dev/null &&
    "$E" profile set write-up model haiku >/dev/null && "$E" profile set write-up effort low >/dev/null ||
    fail "could not set the profiles"
  (cd "$WT" && "$E" task build demo ABC-1) || fail "task build exited non-zero"
  [ "$(cat "$TMP/agent-argc")" = 7 ] || fail "the agent was given $(cat "$TMP/agent-argc") arguments, not 7"
  [ "$(agent_arg 4)" = --model=sonnet ] || fail "the fourth argument is '$(agent_arg 4)', not --model=sonnet"
  [ "$(agent_arg 5)" = --effort=high ] || fail "the fifth argument is '$(agent_arg 5)', not --effort=high"
}

task_build_stops_on_a_broken_settings_file() {
  build_demo
  local f=$HOME/.config/ocnus/settings.json
  printf '%s\n' '{"profiles":{"build":{"model":"gpt-5"}}}' > "$f"
  (cd "$WT" && "$E" task build demo ABC-1) >/dev/null 2>"$TMP/err" && fail "task build exited zero with a broken settings file"
  grep -qF "$f is not valid settings: the model of build is \"gpt-5\"" "$TMP/err" || fail "did not say what is wrong: $(cat "$TMP/err")"
  agent_ran && fail "the agent started"
}

BUILD_CASES="task_start_starts_the_agent_in_the_tab task_start_says_how_to_start_the_agent_when_the_tab_fails
  task_start_notes_a_repo_claude_code_has_not_trusted task_start_says_nothing_of_a_trusted_repo
  task_start_says_nothing_of_trust_for_several_repos
  task_start_follows_breakdown_by_one_name
  task_start_starts_when_the_store_cannot_be_written task_build_starts_the_agent task_build_names_the_card_and_space_to_the_agent
  task_build_continues_the_agents_last_session task_build_leaves_anthropic_keys_out
  task_build_refuses_outside_the_cards_task task_build_needs_a_harness task_build_needs_the_skills_linked
  task_build_needs_the_build_profile_linked task_build_starts_another_harness_with_no_profile
  task_build_takes_the_harness_from_the_env_file"

# --- tasks: the agent's Claude Code session ---------------------------------

# The sessions recorded for the card $1 of demo, oldest first, a line each:
# the phase, the harness and the session ID, or - for a row with none.
# Nothing when the store, or its sessions table, is not there.
sessions_of() {
  local db=$HOME/.config/ocnus/ocnus.db
  [ -e "$db" ] || return 0
  sqlite3 -init /dev/null -batch "$db" \
    "select phase || ' ' || harness || ' ' || coalesce(session, '-') from sessions where card = '$1' order by id" 2>/dev/null
}

# task new chooses the session ID of the claude it starts: a new version 4
# UUID in lower case, given as --session-id=<ID>, the last flag before the
# first message, in the tab the app opens and in the terminal herdr-core
# starts. Each start gets an ID of its own, and each is recorded as a
# write-up session of its card, in the order they started.
task_new_gives_claude_a_session_id() {
  card_demo
  local raw first second third
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero: $(cat "$TMP/err")"
  raw=$(last_call | sed 's/^do tab\.new //')
  # Herdr puts the first message, tab.new's task, after the argv.
  first=$(jq -r '.argv[-1]' <<< "$raw")
  case $first in --session-id=*) ;; *) fail "the tab's last flag before the first message is not --session-id=: $raw" ;; esac
  first=${first#--session-id=}
  [[ $first =~ $UUID4 ]] || fail "the session ID is not a version 4 UUID in lower case: $first"
  [ "$(jq '[.argv[] | select(startswith("--session-id"))] | length' <<< "$raw")" = 1 ] ||
    fail "the tab's claude was not given one --session-id=: $raw"
  jq -e '.argv[-2] | startswith("--settings=")' <<< "$raw" >/dev/null ||
    fail "the session ID does not come after the profile's flags: $raw"
  tab_argv >/dev/null
  [ "$(cat "$TMP/tab-session")" = "$first" ] || fail "tab_argv did not set the session ID aside: $(cat "$TMP/tab-session" 2>&1)"
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" || fail "a second task new exited non-zero: $(cat "$TMP/err")"
  second=$(last_call | sed 's/^do tab\.new //' | jq -r '.argv[-1] | ltrimstr("--session-id=")')
  [[ $second =~ $UUID4 ]] || fail "the second session ID is not a version 4 UUID in lower case: $second"
  [ "$second" != "$first" ] || fail "two starts were given one session ID: $first"
  app_closed
  "$E" task new demo ABC-123 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero with the app closed: $(cat "$TMP/err")"
  jq -e --arg msg "$(first_message ABC-123)" \
    '.[-1] == $msg and (.[-2] | startswith("--session-id=")) and (.[-3] | startswith("--settings="))
     and ([.[] | select(startswith("--session-id"))] | length) == 1' "$TMP/hc-run.json" >/dev/null ||
    fail "herdr-core's claude was not given --session-id= as its last flag before the first message: $(cat "$TMP/hc-run.json")"
  third=$(jq -r '.[-2] | ltrimstr("--session-id=")' "$TMP/hc-run.json")
  [[ $third =~ $UUID4 ]] || fail "herdr-core's session ID is not a version 4 UUID in lower case: $third"
  hc_run_argv >/dev/null
  [ "$(cat "$TMP/hc-session")" = "$third" ] || fail "hc_run_argv did not set the session ID aside: $(cat "$TMP/hc-session" 2>&1)"
  [ "$(sessions_of ABC-122)" = "write-up claude $first
write-up claude $second" ] || fail "ABC-122's write-up sessions were not recorded in order: $(sessions_of ABC-122)"
  [ "$(sessions_of ABC-123)" = "write-up claude $third" ] ||
    fail "ABC-123's write-up session was not recorded: $(sessions_of ABC-123)"
}

# task build chooses the session ID of the claude it starts too, given as the
# last flag before the first message. A build agent started again gets an ID
# of its own, and each is recorded as a build session of the card.
task_build_gives_claude_a_session_id() {
  build_demo
  local first second
  (cd "$WT" && "$E" task build demo ABC-1) || fail "task build exited non-zero"
  agent_ran || { fail "the agent did not start"; return; }
  first=$(cat "$TMP/agent-session" 2>/dev/null)
  [[ $first =~ $UUID4 ]] || fail "the session ID is not a version 4 UUID in lower case: '$first'"
  # Seven arguments without it: it is the seventh of eight, before the first message.
  [ "$(cat "$TMP/agent-session-at" 2>/dev/null)" = '7 8' ] ||
    fail "--session-id= is not the last flag before the first message: argument $(cat "$TMP/agent-session-at" 2>&1)"
  [ "$(agent_arg 6 | cut -c1-11)" = --settings= ] && [ "$(agent_arg 7)" = "$(cat "$TMP/agent-message")" ] ||
    fail "the session ID is not between the profile's flags and the first message: $(agent_args)"
  (cd "$WT" && "$E" task build demo ABC-1) || fail "a second task build exited non-zero"
  second=$(cat "$TMP/agent-session" 2>/dev/null)
  [[ $second =~ $UUID4 ]] || fail "the second session ID is not a version 4 UUID in lower case: '$second'"
  [ "$second" != "$first" ] || fail "a build agent started again was given the session ID of the one before: $first"
  [ "$(sessions_of ABC-1)" = "build claude $first
build claude $second" ] || fail "the build sessions were not recorded in order: $(sessions_of ABC-1)"
}

# --session-id= is Claude Code's, so another harness is given none, by task
# new or by task build. Its start is recorded with no session ID.
task_gives_another_harness_no_session_id() {
  card_demo
  agent_stub codex
  WT=$P/demo/tasks/abc-1-x/api
  mkdir -p "$WT"
  OCNUS_HARNESS=codex "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero: $(cat "$TMP/err")"
  case $(last_call) in *'"argv":["codex"],'*) ;; *) fail "codex was not started alone: $(last_call)" ;; esac
  case $(last_call) in *session-id*) fail "task new gave codex a session ID: $(last_call)" ;; esac
  (cd "$WT" && OCNUS_HARNESS=codex "$E" task build demo ABC-1) || fail "task build exited non-zero"
  agent_ran || fail "the harness did not start"
  [ ! -e "$TMP/agent-session" ] || fail "task build gave codex a session ID: $(cat "$TMP/agent-session")"
  [ "$(cat "$TMP/agent-argc")" = 1 ] || fail "codex was given $(cat "$TMP/agent-argc") arguments, not the first message alone"
  [ "$(sessions_of ABC-122)" = 'write-up codex -' ] || fail "task new's start was not recorded with no session ID: $(sessions_of ABC-122)"
  [ "$(sessions_of ABC-1)" = 'build codex -' ] || fail "task build's start was not recorded with no session ID: $(sessions_of ABC-1)"
}

# task build --continue continues the card's newest build session by its ID,
# with --resume=<ID> where --continue stood, once ocnus has recorded one and
# Claude Code still keeps its transcript. With none recorded, as for an agent
# started before sessions were, or with its transcript gone, it is given
# --continue, as it always was. Either way it is given no new session ID, and
# no session is recorded: it is the same conversation.
task_build_continues_the_recorded_session() {
  build_demo; stub_core
  local first second
  (cd "$WT" && "$E" task build demo ABC-1 --continue msg) || fail "task build --continue exited non-zero with no session recorded"
  [ "$(cat "$TMP/agent-argc")" = 8 ] && [ "$(agent_arg 7)" = --continue ] && [ "$(agent_arg 8)" = msg ] ||
    fail "with no session recorded the agent was not given --continue and the message: $(agent_args)"
  [ ! -e "$TMP/agent-session" ] || fail "a continued session was given a new session ID: $(cat "$TMP/agent-session")"
  [ -z "$(sessions_of ABC-1)" ] || fail "--continue recorded a session: $(sessions_of ABC-1)"
  (cd "$WT" && "$E" task build demo ABC-1) || fail "task build exited non-zero"
  first=$(cat "$TMP/agent-session")
  (cd "$WT" && "$E" task build demo ABC-1) || fail "a second task build exited non-zero"
  second=$(cat "$TMP/agent-session")
  # Claude Code keeps neither transcript: there is nothing to continue by ID.
  (cd "$WT" && "$E" task build demo ABC-1 --continue msg) || fail "task build --continue exited non-zero with no transcript"
  [ "$(agent_arg 7)" = --continue ] && [ "$(agent_arg 8)" = msg ] ||
    fail "with no transcript the agent was not given --continue and the message: $(agent_args)"
  write_transcript "$first" "$WT" >/dev/null
  write_transcript "$second" "$WT" >/dev/null
  # Another card's session, and this card's write-up session, are not its
  # build session, however new.
  "$E" task new demo ABC-1 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero: $(cat "$TMP/err")"
  write_transcript "$(last_call | sed 's/^do tab\.new //' | jq -r '.argv[-1] | ltrimstr("--session-id=")')" "$P/demo" >/dev/null
  rm -f "$TMP/agent-folder"
  (cd "$WT" && "$E" task build demo ABC-1 --continue msg) || fail "task build --continue exited non-zero"
  agent_ran || fail "the agent did not start"
  [ "$(cat "$TMP/agent-argc")" = 8 ] || fail "the agent was given $(cat "$TMP/agent-argc") arguments, not 8: $(agent_args)"
  [ "$(agent_arg 6)" = "$(usage_settings demo ABC-1 build subscription)" ] || fail "the sixth argument is '$(agent_arg 6)', not the settings"
  [ "$(agent_arg 7)" = "--resume=$second" ] ||
    fail "the agent was not given --resume= with the newest build session, $second, where --continue stood: $(agent_args)"
  [ "$(agent_arg 8)" = msg ] || fail "the last argument is '$(agent_arg 8)', not the message"
  case $(agent_args) in *--continue*) fail "the agent was given --continue too: $(agent_args)" ;; esac
  [ ! -e "$TMP/agent-session" ] || fail "a continued session was given a new session ID: $(cat "$TMP/agent-session")"
  [ "$(sessions_of ABC-1 | grep -c '^build ')" = 2 ] || fail "--continue recorded a session: $(sessions_of ABC-1)"
}

# A session that cannot be recorded never stops the agent: with no sqlite3,
# or a store that cannot be written, task build says so and starts it all the
# same, with its session ID.
task_build_starts_when_the_session_cannot_be_recorded() {
  build_demo
  local out
  out=$(cd "$WT" && OCNUS_SQLITE=no-such-sqlite3 "$E" task build demo ABC-1 2>&1) || fail "task build exited non-zero without sqlite3: $out"
  agent_ran || fail "the agent did not start without sqlite3"
  [[ $(cat "$TMP/agent-session" 2>/dev/null) =~ $UUID4 ]] || fail "the agent was given no session ID without sqlite3"
  case $out in *"session is not recorded"*) ;; *) fail "did not say the session is not recorded: $out" ;; esac
  rm -f "$TMP/agent-folder"
  mkdir -p "$HOME/.config/ocnus/ocnus.db"
  out=$(cd "$WT" && "$E" task build demo ABC-1 2>&1) || fail "task build exited non-zero with a store it cannot write: $out"
  agent_ran || fail "the agent did not start with a store it cannot write"
  case $out in *"could not record the agent's session"*) ;; *) fail "did not say the session was not recorded: $out" ;; esac
}

SESSION_CASES="task_new_gives_claude_a_session_id task_build_gives_claude_a_session_id
  task_gives_another_harness_no_session_id task_build_continues_the_recorded_session
  task_build_starts_when_the_session_cannot_be_recorded"

# --- tasks: targets ---------------------------------------------------------

task_start_one_target_with_a_group() {
  setup_on
  stub_just; task_demo api web; give_setup api
  out=$("$E" task start demo ABC-1 api:athlete) || fail "task start exited non-zero"
  [ "$(branch_of "$T/abc-1-x/api")" = feat/abc-1-x ] || fail "no worktree for the named repo"
  [ ! -e "$T/abc-1-x/web" ] || fail "made a worktree for a repo that was not named"
  has_branch "$HOME/Dev/web" feat/abc-1-x && fail "made a branch in a repo that was not named"
  [ ! -e "$T/abc-1-x/CLAUDE.md" ] && [ ! -L "$T/abc-1-x/CLAUDE.md" ] || fail "linked the space doc beside one repo"
  [ "$(last_call)" = "$(start_tab abc-1-x "$T/abc-1-x/api" 'just setup athlete && ocnus task build demo ABC-1')" ] ||
    fail "the tab is not in the worktree, running setup for the group: $(last_call)"
  case $out in *"setup     api athlete (running in the tab)"*) ;; *) fail "did not report the group: $out" ;; esac
}

task_start_several_groups() {
  setup_on
  stub_just; task_demo api; give_setup api
  "$E" task start demo ABC-1 api:athlete,coach >/dev/null || fail "task start exited non-zero"
  [ "$(tab_line)" = "just setup athlete coach && ocnus task build demo ABC-1" ] || fail "wrong line for the tab: $(tab_line)"
}

task_start_several_targets() {
  setup_on
  stub_just; task_demo api web docs; give_setup api; give_setup web
  "$E" task start demo ABC-1 web:coach api >/dev/null || fail "task start exited non-zero"
  [ "$(tab_line)" = "(cd ./'api' && just setup) && (cd ./'web' && just setup coach) && ocnus task build demo ABC-1" ] || fail "wrong line for the tab: $(tab_line)"
  [ -d "$T/abc-1-x/api" ] && [ -d "$T/abc-1-x/web" ] || fail "missing a named repo's worktree"
  [ ! -e "$T/abc-1-x/docs" ] || fail "made a worktree for a repo that was not named"
  is_link_to "$T/abc-1-x/CLAUDE.md" ../../SPACE.md || fail "no space doc link for a task of several repos"
  [ "$(tab_calls)" = 1 ] && grep '^do tab\.new ' "$TMP/herdr-calls.log" | sed 's/^do tab\.new //' |
    jq -e --arg d "$T/abc-1-x" '.name == "abc-1-x" and .folder == $d' >/dev/null ||
    fail "the tab is not in the task folder: $(last_call)"
}

task_start_a_target_without_a_group() {
  setup_on
  stub_just; task_demo api web; give_setup web
  "$E" task start demo ABC-1 web >/dev/null || fail "task start exited non-zero"
  [ "$(tab_line)" = "just setup && ocnus task build demo ABC-1" ] || fail "wrong line for the tab: $(tab_line)"
  [ "$(branch_of "$T/abc-1-x/web")" = feat/abc-1-x ] || fail "no worktree for the named repo"
  [ ! -e "$T/abc-1-x/api" ] || fail "made a worktree for a repo that was not named"
}

# A repo the task did not name can be broken without stopping it.
task_start_ignores_an_unnamed_broken_repo() {
  task_demo api web
  rm -rf "$HOME/Dev/web"
  "$E" task start demo ABC-1 api >/dev/null 2>&1 || fail "a missing repo that was not named stopped the task"
  [ -d "$T/abc-1-x/api" ] || fail "no worktree"
}

task_start_refuses_bad_targets() {
  task_demo api web
  local t
  for t in nope api:athlete,nope/x "api:" "api:a,,b" "api:Athlete" "api:a b" "api:a;b" 'api:$x' "api:a'b" "api:-a" ":athlete" \
           "api:a:b" "api:a
b" "api:a
"; do
    "$E" task start demo ABC-1 "$t" >/dev/null 2>&1 && fail "accepted the target '$t'"
    [ ! -e "$T" ] || { fail "made a tasks folder for the target '$t'"; rm -rf "$T"; }
    has_branch "$API" feat/abc-1-x && fail "made a branch for the target '$t'"
  done
}

# What counts as a letter must not depend on the caller's locale: in some, a
# range like a-z takes in uppercase letters and even shell punctuation.
task_start_refuses_bad_groups_in_any_locale() {
  task_demo api
  local loc t
  for loc in en_US.ISO8859-1 en_US.US-ASCII kk_KZ.PT154; do
    for t in "api:Athlete" 'api:a$(id)' "api:a|b" "api:a&&b"; do
      LC_ALL=$loc "$E" task start demo ABC-1 "$t" >/dev/null 2>&1 && fail "accepted '$t' under $loc"
      [ ! -e "$T" ] || { fail "made a tasks folder for '$t' under $loc"; rm -rf "$T"; git -C "$API" worktree prune; git -C "$API" branch -q -D feat/abc-1-x; }
    done
  done
}

# A repo the task did not name is not fetched either.
task_start_does_not_fetch_an_unnamed_repo() {
  task_demo api web
  git clone -q "$HOME/Dev/web.origin.git" "$TMP/other"
  git -C "$TMP/other" -c user.name=t -c user.email=t@t commit -q --allow-empty -m newer
  git -C "$TMP/other" push -q origin main
  local before
  before=$(head_of "$HOME/Dev/web" origin/main)
  "$E" task start demo ABC-1 api >/dev/null || fail "task start exited non-zero"
  [ "$(head_of "$HOME/Dev/web" origin/main)" = "$before" ] || fail "fetched a repo that was not named"
}

task_start_refuses_a_repo_named_twice() {
  task_demo api web
  "$E" task start demo ABC-1 api:athlete api:coach >/dev/null 2>"$TMP/err" && fail "accepted a repo named twice"
  grep -q comma "$TMP/err" || fail "did not say to use a comma: $(cat "$TMP/err")"
  [ ! -e "$T" ] || fail "made a tasks folder"
}

task_start_lists_repos_for_an_unknown_target() {
  task_demo api web
  "$E" task start demo ABC-1 nope >/dev/null 2>"$TMP/err" && fail "accepted an unknown repo"
  grep -q api "$TMP/err" && grep -q web "$TMP/err" || fail "did not list the space's repos: $(cat "$TMP/err")"
}

TARGET_CASES="task_start_refuses_bad_groups_in_any_locale task_start_does_not_fetch_an_unnamed_repo
  task_start_one_target_with_a_group task_start_several_groups task_start_several_targets
  task_start_a_target_without_a_group task_start_ignores_an_unnamed_broken_repo
  task_start_refuses_bad_targets task_start_refuses_a_repo_named_twice
  task_start_lists_repos_for_an_unknown_target"

# --- tasks: finishing -------------------------------------------------------

# Commit a file on the branch of the worktree $1: $2 is the file, $3 the
# commit's message.
commit_in() {
  mkdir -p "$(dirname "$1/$2")"
  echo "$2" > "$1/$2"
  git -C "$1" add "$2"
  git -C "$1" -c user.name=t -c user.email=t@t commit -q -m "${3:-add $2}"
}

# Push the branch of the worktree $1 to origin, then merge it there with a
# merge commit, as GitHub merges a pull request.
merge_on_origin() {
  local branch clone=$TMP/merging
  branch=$(branch_of "$1")
  git -C "$1" push -q origin "HEAD:refs/heads/$branch"
  git clone -q "$(git -C "$1" remote get-url origin)" "$clone"
  git -C "$clone" -c user.name=t -c user.email=t@t merge -q --no-ff -m "Merge $branch" "origin/$branch"
  git -C "$clone" push -q origin main
  rm -rf "$clone"
}

# Herdr shows the space with the card's write-up tab and the task's
# tab, tbtask. A space with another folder has a tab of the same name, and so
# does a closed space in "recent": neither is the task's.
herdr_shows_the_task() {
  cat > "$TMP/herdr-ls.json" <<EOF
{
  "spaces": [
    {
      "id": "spother",
      "name": "other",
      "folder": "$TMP/elsewhere",
      "tabs": [{"id": "tbother", "name": "abc-1-x"}]
    },
    {
      "id": "spdemo",
      "name": "demo",
      "folder": "$P/demo",
      "tabs": [{"id": "tbcard", "name": "ABC-1"}, {"id": "tbtask", "name": "abc-1-x"}]
    }
  ],
  "recent": [
    {"id": "spold", "name": "demo", "folder": "$P/demo", "tabs": [{"id": "tbold", "name": "abc-1-x"}]}
  ]
}
EOF
}
tab_closes() { grep -c '^do tab\.close ' "$TMP/herdr-calls.log" 2>/dev/null || true; }
worktrees_of() { git -C "$1" worktree list | wc -l | tr -d ' '; }

# The space demo with the repos named, and the task for ABC-1 started on them.
finish_demo() {
  task_demo "$@"
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
}

# Give a repo made by task_demo a .gitignore and a justfile on its default
# branch, here and on its origin, before its task is started. $2 is the
# justfile's text, and $3, if given, more lines for the .gitignore.
give_ignores() {
  local repo=$HOME/Dev/$1
  printf 'node_modules/\n.env\ndocs/\n%b' "${3:-}" > "$repo/.gitignore"
  printf '%b' "$2" > "$repo/justfile"
  git -C "$repo" add .gitignore justfile
  git -C "$repo" -c user.name=t -c user.email=t@t commit -q -m ignores
  git -C "$repo" push -q origin main
}

# Give the repo ocnus, made by task_demo, this checkout's own justfile,
# .gitignore and herdr/.gitignore on its default branch, here and on its
# origin, before its task is started.
give_ocnus_ignores() {
  local repo=$HOME/Dev/ocnus
  mkdir -p "$repo/herdr"
  cp "$ROOT/justfile" "$repo/justfile"
  cp "$ROOT/.gitignore" "$repo/.gitignore"
  cp "$ROOT/herdr/.gitignore" "$repo/herdr/.gitignore"
  git -C "$repo" add justfile .gitignore herdr/.gitignore
  git -C "$repo" -c user.name=t -c user.email=t@t commit -q -m ignores
  git -C "$repo" push -q origin main
}

# Write what `herdr-app check` writes into a mod folder it checks, for the
# mods cards and steps of ocnus's worktree $1.
herdr_check_wrote() {
  local mod
  for mod in cards steps; do
    mkdir -p "$1/herdr/mods/$mod"
    echo '{}' > "$1/herdr/mods/$mod/jsconfig.json"
    echo 'export {};' > "$1/herdr/mods/$mod/gpui-kit.d.ts"
  done
}

# Write what gpui-shell writes into the folder $1 of a mod it runs: a
# gpui-kit.d.ts and a jsconfig.json, each starting as gpui-shell's do.
gpui_shell_ran() {
  mkdir -p "$1"
  printf '%s\n' '// Auto-generated — add `gpui-kit.d.ts` to your .gitignore.' 'export {};' > "$1/gpui-kit.d.ts"
  printf '%s\n' '{' '  "// why": [' '    "Written once by gpui-shell, then yours: an existing jsconfig.json or"' \
    '  ],' '  "compilerOptions": { "checkJs": true }' '}' > "$1/jsconfig.json"
}

task_finish_removes_the_task() {
  finish_demo api
  local wt=$T/abc-1-x/api out
  commit_in "$wt" f.txt
  merge_on_origin "$wt"
  herdr_shows_the_task
  out=$("$E" task finish demo ABC-1 2>&1) || fail "task finish exited non-zero: $out"
  [ ! -e "$T/abc-1-x" ] || fail "the task folder is still there: $(ls -A "$T/abc-1-x" 2>&1)"
  [ "$(worktrees_of "$API")" = 1 ] || fail "git still lists the worktree: $(git -C "$API" worktree list)"
  has_branch "$API" feat/abc-1-x && fail "the branch is still there"
  [ "$(branch_of "$API")" = main ] || fail "the repo's own checkout moved to $(branch_of "$API")"
  [ "$(last_call)" = 'do tab.close {"id":"tbtask"}' ] || fail "did not close the task's tab last: $(last_call)"
  [ "$(tab_closes)" = 1 ] || fail "closed more than the task's tab: $(cat "$TMP/herdr-calls.log")"
  case $out in *"Finished task 'abc-1-x'"*) ;; *) fail "did not say it finished: $out" ;; esac
}

task_finish_removes_a_task_of_two_repos() {
  finish_demo api web
  local web=$HOME/Dev/web out
  commit_in "$T/abc-1-x/api" a.txt; merge_on_origin "$T/abc-1-x/api"
  commit_in "$T/abc-1-x/web" w.txt; merge_on_origin "$T/abc-1-x/web"
  herdr_shows_the_task
  out=$("$E" task finish demo ABC-1 2>&1) || fail "task finish exited non-zero: $out"
  [ ! -e "$T/abc-1-x" ] && [ ! -L "$T/abc-1-x/CLAUDE.md" ] || fail "the task folder or its links are still there: $(ls -A "$T/abc-1-x" 2>&1)"
  [ "$(worktrees_of "$API")" = 1 ] && [ "$(worktrees_of "$web")" = 1 ] || fail "git still lists a worktree"
  has_branch "$API" feat/abc-1-x && fail "the branch is still there in api"
  has_branch "$web" feat/abc-1-x && fail "the branch is still there in web"
  [ -f "$P/demo/SPACE.md" ] || fail "the space doc the links pointed to is gone"
  [ "$(last_call)" = 'do tab.close {"id":"tbtask"}' ] || fail "did not close the task's tab last: $(last_call)"
}

# A task whose branch has no commits of its own loses nothing. With no tab
# open for it, it says so and finishes.
task_finish_removes_a_branch_with_no_commits() {
  finish_demo api
  local out
  out=$("$E" task finish demo ABC-1 2>&1) || fail "task finish exited non-zero: $out"
  [ ! -e "$T/abc-1-x" ] || fail "the task folder is still there"
  has_branch "$API" feat/abc-1-x && fail "the branch is still there"
  [ "$(tab_closes)" = 0 ] || fail "closed a tab that is not the task's: $(cat "$TMP/herdr-calls.log")"
  case $out in *"tab"*"abc-1-x"*) ;; *) fail "did not say the task had no tab: $out" ;; esac
}

task_finish_refuses_uncommitted_changes() {
  finish_demo api
  local wt=$T/abc-1-x/api out
  commit_in "$wt" tracked.txt
  merge_on_origin "$wt"
  echo changed >> "$wt/tracked.txt"
  echo staged > "$wt/staged.txt"; git -C "$wt" add staged.txt
  mkdir -p "$wt/new"; echo untracked > "$wt/new/untracked.txt"
  echo notes > "$T/abc-1-x/notes.md"
  out=$("$E" task finish demo ABC-1 2>&1) && fail "finished a task with changes that are not committed"
  local change
  for change in " M tracked.txt" "A  staged.txt" "?? new/untracked.txt"; do
    case $out in *api*"$change"*) ;; *) fail "did not name api and the change '$change': $out" ;; esac
  done
  case $out in *"task folder"*"notes.md"*) ;; *) fail "did not name the file outside any worktree: $out" ;; esac
  [ "$(cat "$wt/new/untracked.txt" 2>/dev/null)" = untracked ] || fail "the untracked file is gone"
  [ -f "$T/abc-1-x/notes.md" ] || fail "the file in the task folder is gone"
  has_branch "$API" feat/abc-1-x || fail "deleted the branch"
}

# The branch was merged, then a fix was pushed to it (the PR 22 case): the
# fix is on origin's copy of the branch but not in main. Another repo has a
# commit that was never pushed at all.
task_finish_refuses_unmerged_commits() {
  finish_demo api web
  local a=$T/abc-1-x/api w=$T/abc-1-x/web out late local_
  commit_in "$a" one.txt; merge_on_origin "$a"
  commit_in "$a" late.txt "fix: pushed after the merge"
  git -C "$a" push -q origin HEAD:refs/heads/feat/abc-1-x
  commit_in "$w" local.txt "feat: never pushed"
  late=$(git -C "$a" rev-parse --short HEAD) local_=$(git -C "$w" rev-parse --short HEAD)
  out=$("$E" task finish demo ABC-1 2>&1) && fail "finished a task with commits that are not in main"
  case $out in *api*"$late fix: pushed after the merge"*web*"$local_ feat: never pushed"*) ;; *) fail "did not name each repo and its commits: $out" ;; esac
  case $out in *"origin/main"*) ;; *) fail "did not say what the commits are not in: $out" ;; esac
  case $out in *"one.txt"*) fail "named a commit that is in main: $out" ;; esac
  has_branch "$API" feat/abc-1-x && has_branch "$HOME/Dev/web" feat/abc-1-x || fail "deleted a branch"
  [ -d "$a" ] && [ -d "$w" ] || fail "removed a worktree"
}

task_finish_refuses_ignored_files() {
  stub_just; task_demo api
  give_ignores api 'made-by-setup:\n\t@echo node_modules/\n'
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  local wt=$T/abc-1-x/api out
  mkdir -p "$wt/node_modules/pkg" "$wt/docs"
  echo x > "$wt/node_modules/pkg/index.js"; echo secret > "$wt/.env"; echo notes > "$wt/docs/notes.md"
  out=$("$E" task finish demo ABC-1 2>&1) && fail "finished a task with ignored files that are work"
  case $out in *api*".env"*) ;; *) fail "did not name api and .env: $out" ;; esac
  case $out in *"docs/notes.md"*) ;; *) fail "did not name docs/notes.md: $out" ;; esac
  case $out in *node_modules*) fail "named what setup makes again: $out" ;; esac
  [ "$(cat "$wt/.env" 2>/dev/null)" = secret ] || fail "the ignored file is gone"
  [ -f "$wt/node_modules/pkg/index.js" ] || fail "removed what setup makes before refusing"
}

task_finish_removes_what_setup_makes() {
  stub_just; task_demo api
  give_ignores api 'setup:\n\t@echo installing\n\nmade-by-setup:\n\t@echo node_modules/\n'
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  local wt=$T/abc-1-x/api out
  mkdir -p "$wt/node_modules/pkg/lib"; echo x > "$wt/node_modules/pkg/lib/index.js"
  out=$("$E" task finish demo ABC-1 2>&1) || fail "task finish exited non-zero: $out"
  [ ! -e "$T/abc-1-x" ] || fail "the task folder is still there"
  has_branch "$API" feat/abc-1-x && fail "the branch is still there"
  grep -qx -- "--justfile $wt/justfile made-by-setup" "$TMP/just-calls.log" ||
    fail "did not run the worktree's made-by-setup recipe: $(cat "$TMP/just-calls.log")"
  case $out in *node_modules*) fail "said a word about what setup makes again: $out" ;; esac
}

task_finish_without_just_keeps_ignored_files() {
  task_demo api
  give_ignores api 'made-by-setup:\n\t@echo node_modules/\n'
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  local wt=$T/abc-1-x/api out
  mkdir -p "$wt/node_modules/pkg"; echo x > "$wt/node_modules/pkg/index.js"
  out=$("$E" task finish demo ABC-1 2>&1) && fail "finished a task with ignored files and no just to ask"
  case $out in *api*"node_modules/pkg/index.js"*) ;; *) fail "did not name the ignored file: $out" ;; esac
  case $out in *"just is not installed"*) ;; *) fail "did not say why every ignored file counts: $out" ;; esac
  [ -f "$wt/node_modules/pkg/index.js" ] || fail "removed the ignored file"
}

# What gpui-shell writes into each mod folder it runs a mod from is not work
# in any repo, even with no just to ask, so a task that ran its mods finishes,
# and says nothing of those files.
task_finish_removes_what_gpui_shell_writes() {
  task_demo api
  give_ignores api 'made-by-setup:\n\t@echo node_modules/\n' 'gpui-kit.d.ts\njsconfig.json\n'
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  local wt=$T/abc-1-x/api out
  gpui_shell_ran "$wt/mods/one"; gpui_shell_ran "$wt"
  out=$("$E" task finish demo ABC-1 2>&1) || fail "task finish exited non-zero: $out"
  [ ! -e "$T/abc-1-x" ] || fail "the task folder is still there: $(ls -A "$T/abc-1-x" 2>&1)"
  has_branch "$API" feat/abc-1-x && fail "the branch is still there"
  case $out in *jsconfig.json* | *gpui-kit.d.ts*) fail "named what gpui-shell writes: $out" ;; esac
}

# Only what gpui-shell wrote goes: another ignored file is still work, and so
# is a jsconfig.json that is the repo's own, with no gpui-kit.d.ts beside it
# or no longer as gpui-shell wrote it.
task_finish_keeps_other_ignored_files_beside_gpui_shells() {
  task_demo api
  give_ignores api 'made-by-setup:\n\t@echo node_modules/\n' 'gpui-kit.d.ts\njsconfig.json\n'
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  local wt=$T/abc-1-x/api out
  gpui_shell_ran "$wt/mods/one"; gpui_shell_ran "$wt/mods/two"
  echo '{"compilerOptions": {}}' > "$wt/mods/two/jsconfig.json"
  mkdir -p "$wt/web"; cp "$wt/mods/one/jsconfig.json" "$wt/web/jsconfig.json"
  echo secret > "$wt/.env"
  out=$("$E" task finish demo ABC-1 2>&1) && fail "finished a task with ignored files that are work"
  case $out in *api*".env"*) ;; *) fail "did not name api and .env: $out" ;; esac
  case $out in *"mods/two/jsconfig.json"*) ;; *) fail "did not name the jsconfig.json that was changed: $out" ;; esac
  case $out in *"web/jsconfig.json"*) ;; *) fail "did not name the jsconfig.json with no gpui-kit.d.ts: $out" ;; esac
  case $out in *gpui-kit.d.ts* | *"mods/one/jsconfig.json"*) fail "named what gpui-shell writes: $out" ;; esac
  [ "$(cat "$wt/.env" 2>/dev/null)" = secret ] || fail "the ignored file is gone"
  [ -f "$wt/mods/one/gpui-kit.d.ts" ] || fail "removed what gpui-shell writes before refusing"
}

# ocnus's own repo says that what `herdr-app check` writes into a mod
# folder is made again, so a task that checked its mods finishes, and says
# nothing of those files.
task_finish_removes_what_herdr_check_writes() {
  stub_just; task_demo ocnus; give_ocnus_ignores
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  local wt=$T/abc-1-x/ocnus out
  herdr_check_wrote "$wt"
  out=$("$E" task finish demo ABC-1 2>&1) || fail "task finish exited non-zero: $out"
  [ ! -e "$T/abc-1-x" ] || fail "the task folder is still there: $(ls -A "$T/abc-1-x" 2>&1)"
  has_branch "$HOME/Dev/ocnus" feat/abc-1-x && fail "the branch is still there"
  case $out in *jsconfig.json* | *gpui-kit.d.ts*) fail "named what herdr-app check writes: $out" ;; esac
}

# Only what herdr-app check writes goes without a word: a note in ocnus's
# ignored docs/ is still work.
task_finish_keeps_other_ignored_files_of_ocnus() {
  stub_just; task_demo ocnus; give_ocnus_ignores
  "$E" task start demo ABC-1 >/dev/null || fail "task start exited non-zero"
  local wt=$T/abc-1-x/ocnus out
  herdr_check_wrote "$wt"
  mkdir -p "$wt/docs"; echo notes > "$wt/docs/notes.md"
  out=$("$E" task finish demo ABC-1 2>&1) && fail "finished a task with a note in docs/"
  case $out in *ocnus*"docs/notes.md"*) ;; *) fail "did not name ocnus and docs/notes.md: $out" ;; esac
  case $out in *jsconfig.json* | *gpui-kit.d.ts*) fail "named what herdr-app check writes: $out" ;; esac
  [ "$(cat "$wt/docs/notes.md" 2>/dev/null)" = notes ] || fail "the note is gone"
}

# What herdr/.gitignore ignores is what herdr-app check writes, so ocnus's
# made-by-setup has to print each of its patterns as seen from the repo's
# root. A pattern added there alone would count as work at task finish.
task_finish_knows_every_pattern_herdr_ignores() {
  stub_just
  local made line n=0
  made=$(just --justfile "$ROOT/justfile" made-by-setup 2>&1) ||
    { fail "ocnus's justfile has no made-by-setup recipe: $made"; return; }
  while IFS= read -r line || [ -n "$line" ]; do
    case ${line//[[:space:]]/} in '' | '#'*) continue ;; esac
    n=$((n + 1))
    printf '%s\n' "$made" | grep -qxF -- "herdr/$line" ||
      fail "made-by-setup does not print herdr/$line, as herdr/.gitignore has it: $made"
  done < "$ROOT/herdr/.gitignore"
  [ "$n" -gt 0 ] || fail "found no pattern in herdr/.gitignore"
}

# A locked worktree may have something still working in it, and a worktree on
# another branch is not the task's to delete.
task_finish_refuses_a_locked_or_moved_worktree() {
  finish_demo api web
  local out
  git -C "$API" worktree lock --reason "a session is in it" "$T/abc-1-x/api"
  git -C "$T/abc-1-x/web" switch -q -c other
  out=$("$E" task finish demo ABC-1 2>&1) && fail "finished a locked worktree and one on another branch"
  case $out in *api*"locked (a session is in it)"*web*"other"*) ;; *) fail "did not name the lock and the branch: $out" ;; esac
  has_branch "$HOME/Dev/web" other && has_branch "$HOME/Dev/web" feat/abc-1-x || fail "deleted a branch"
  [ -d "$T/abc-1-x/api" ] && [ -d "$T/abc-1-x/web" ] || fail "removed a worktree"
}

# Problems in two repos are both named in one run, and nothing changes: the
# task folder, each repo's worktrees and branches, and the tab.
task_finish_refusal_changes_nothing() {
  finish_demo api web
  local a=$T/abc-1-x/api w=$T/abc-1-x/web web=$HOME/Dev/web out before
  commit_in "$a" f.txt "feat: not merged"
  echo x > "$w/untracked.txt"
  herdr_shows_the_task
  snapshot() {
    (cd "$T" && find . -print | LC_ALL=C sort)
    git -C "$API" worktree list --porcelain; git -C "$web" worktree list --porcelain
    git -C "$API" for-each-ref refs/heads; git -C "$web" for-each-ref refs/heads
  }
  before=$(snapshot)
  out=$("$E" task finish demo ABC-1 2>&1) && fail "finished a task that would lose work"
  case $out in *api*"feat: not merged"*web*"untracked.txt"*) ;; *) fail "did not name both repos' problems in one run: $out" ;; esac
  case $out in *"othing was removed"*) ;; *) fail "did not say that nothing was removed: $out" ;; esac
  [ "$(snapshot)" = "$before" ] || fail "something changed: $(diff <(echo "$before") <(snapshot))"
  [ "$(tab_closes)" = 0 ] || fail "closed the tab: $(cat "$TMP/herdr-calls.log")"
}

# Closing the tab the command runs in hangs up its shell, and the command with
# it. Everything else has been done by then, and said.
task_finish_from_its_own_tab() {
  finish_demo api
  local wt=$T/abc-1-x/api rc=0
  commit_in "$wt" f.txt
  merge_on_origin "$wt"
  herdr_shows_the_task
  cat > "$TMP/bin/herdr-app" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/herdr-calls.log"
[ "\$1" = status ] && echo '  "layout": "test",'
[ "\$1" = ls ] && cat "$TMP/herdr-ls.json"
[ "\$2" = tab.close ] && kill -HUP "\$PPID"
exit 0
EOF
  (cd "$wt" && "$E" task finish demo ABC-1) > "$TMP/out" 2>&1 || rc=$?
  [ "$rc" = 129 ] || fail "the command was not hung up by its tab closing (exit $rc): $(cat "$TMP/out")"
  [ ! -e "$T/abc-1-x" ] || fail "the task folder is still there"
  [ "$(worktrees_of "$API")" = 1 ] || fail "git still lists the worktree"
  has_branch "$API" feat/abc-1-x && fail "the branch is still there"
  grep -q "Finished task 'abc-1-x'" "$TMP/out" || fail "did not say it finished before its tab closed: $(cat "$TMP/out")"
  [ "$(last_call)" = 'do tab.close {"id":"tbtask"}' ] || fail "closing the tab was not the last call: $(last_call)"
}

# With the app closed, the task's tab is its terminals in herdr-core, found by
# their labels. Each is ended, the one the command runs in last, since ending
# it ends the command. Another task's terminal, and one of another space with
# a tab of the same name, are left running.
task_finish_kills_the_terminals_with_the_app_closed() {
  finish_demo api
  local wt=$T/abc-1-x/api out
  commit_in "$wt" f.txt
  merge_on_origin "$wt"
  jq -n '{terminals: [
    {address: "t1", labels: {"ocnus.space": "demo", "ocnus.card": "ABC-1", "ocnus.tab": "abc-1-x"}},
    {address: "t2", labels: {"ocnus.space": "demo", "ocnus.card": "ABC-1", "ocnus.tab": "abc-1-x"}},
    {address: "t3", labels: {"ocnus.space": "demo", "ocnus.card": "ABC-2", "ocnus.tab": "abc-2-y"}},
    {address: "t4", labels: {"ocnus.space": "other", "ocnus.card": "ABC-1", "ocnus.tab": "abc-1-x"}}]}' > "$TMP/hc-ls.json"
  app_closed; : > "$TMP/herdr-calls.log"; : > "$TMP/hc-calls.log"
  out=$(HC_TERMINAL_ID=t1 "$E" task finish demo ABC-1 2>&1) || fail "task finish exited non-zero: $out"
  [ ! -e "$T/abc-1-x" ] || fail "the task folder is still there"
  has_branch "$API" feat/abc-1-x && fail "the branch is still there"
  hc_calls | grep -qx 'ls --json --label ocnus.space=demo --label ocnus.tab=abc-1-x' ||
    fail "did not ask herdr-core for the task's terminals by their labels: $(hc_calls)"
  [ "$(hc_calls | grep '^kill ' | tr '\n' ' ')" = 'kill t2 kill t1 ' ] ||
    fail "did not end the task's two terminals, its own last: $(hc_calls)"
  [ "$(tab_closes)" = 0 ] || fail "asked the closed app to close a tab: $(cat "$TMP/herdr-calls.log")"
  case $out in *"Finished task 'abc-1-x'"*"t2"*"t1"*) ;; *) fail "did not say it finished, then which terminals it ended: $out" ;; esac
  case $out in *"not running"*) fail "said something is not running: $out" ;; esac
}

task_finish_with_no_task() {
  task_demo api
  # ABC-12's task is not ABC-1's.
  linear_answers "$(card_answer ABC-12 Y feat)"
  "$E" task start demo ABC-12 >/dev/null || fail "task start exited non-zero"
  local before out
  before=$(machine_snapshot)
  out=$("$E" task finish demo ABC-1 2>&1) && fail "task finish exited zero with no task"
  case $out in *ABC-1[!0-9]*) ;; *) fail "the message does not name the card: $out" ;; esac
  [ "$(machine_snapshot)" = "$before" ] || fail "changed the machine"
  [ -d "$T/abc-12-y/api" ] || fail "touched another card's task"
}

# --- tasks: putting the write-up session away -------------------------------

# What hc says about the terminal $1, labelled as core_terminals labelled it:
# its agent's status $2 (working, done, idle, blocked or error), shell for
# its own shell back in the foreground with no status, as once the agent has
# exited, or program for another program that reports none. With $3,
# after-wait or after-send, it is what hc says once `hc wait` or `hc send`
# has been run for the terminal (stub_core).
close_term() {
  local t=$1 state=$2 file=$TMP/hc-get-$1.json status=null fgpid=4201 labels
  [ -z "${3:-}" ] || file=$TMP/hc-get-$1.$3.json
  case $state in
    shell) fgpid=4200 ;;
    program) ;;
    *) status="{\"app\":\"claude-code\",\"state\":\"$state\"}" ;;
  esac
  labels=$(jq -c --arg t "$t" 'first(.terminals[]? | select(.address == $t) | .labels) // {}' "$TMP/hc-ls.json")
  printf '{"address":"%s","pid":4200,"state":"live","argv":["/bin/zsh","-lic","\\"$@\\"; exec \\"$0\\" -li"],"labels":%s,"foreground":{"pid":%s,"name":"2.1.332"},"status":%s,"status_ms":null}\n' \
    "$t" "$labels" "$fgpid" "$status" > "$file"
}

# The herdr-app that setup makes, but each call also goes on a line of
# hc-calls.log, as app <arguments>, so that what was asked of herdr-core and
# of the app shows in one order.
app_in_hc_log() {
  mv "$TMP/bin/herdr-app" "$TMP/bin/herdr-app-stub"
  cat > "$TMP/bin/herdr-app" <<EOF
#!/usr/bin/env bash
echo "app \$*" >> "$TMP/hc-calls.log"
exec "$TMP/bin/herdr-app-stub" "\$@"
EOF
  chmod +x "$TMP/bin/herdr-app"
}

# demo's tabs, open in the app and in herdr-core: ABC-122's write-up tab,
# whose agent is in t1, in the state $1; ABC-2's write-up tab, t2, whose
# agent's turn has ended; and ABC-122's build tab, abc-122-x, t3, whose agent
# is working. Another space has a write-up tab of ABC-122 too: tx in the app,
# ty in herdr-core.
write_up_tabs() {
  core_terminals ABC-122:t1 ABC-2:t2 abc-122-x:t3
  herdr_tabs ABC-122:t1 ABC-2:t2 abc-122-x:t3
  close_term t1 "$1"; close_term t2 done; close_term t3 working
}

# The space demo, with the tabs write_up_tabs opens, for `task close`. sleep
# returns at once.
close_demo() {
  "$E" space new demo >/dev/null
  stub_core; stub_sleep
  write_up_tabs "$1"
  app_in_hc_log
  : > "$TMP/hc-calls.log"; : > "$TMP/herdr-calls.log"
}

# What `task close` asked of t1 and of the app, in order: each hc get, wait,
# send and kill of t1, each kill, and each thing the app was asked to do,
# with a repeated line once.
close_order() {
  grep -E '^(get t1 |wait t1|send t1 |kill |app do )' "$TMP/hc-calls.log" 2>/dev/null | uniq
}

# Fail if anything was asked of a terminal or tab other than ABC-122's
# write-up: t2, ABC-2's write-up; t3, the build tab; tx and ty, the other
# space's write-up tab.
close_left_the_rest() {
  local t
  for t in t2 t3 tx ty; do
    ! grep -Eq "^(wait|send|kill|keys|interrupt) $t( |\$)" "$TMP/hc-calls.log" ||
      fail "asked something of $t, which is not ABC-122's write-up: $(cat "$TMP/hc-calls.log")"
  done
  ! grep '^app do ' "$TMP/hc-calls.log" | grep -vqxF 'app do tab.close {"id":"tb-ABC-122"}' ||
    fail "asked the app to do more than close ABC-122's write-up tab: $(grep '^app do ' "$TMP/hc-calls.log")"
}

# The hc run that started `task close` for the card $1, as a JSON list, or
# nothing.
close_run() { grep -F "\"ocnus-close-$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')\"" "$TMP/hc-runs.jsonl" 2>/dev/null; }

# Fail unless the run $1 started `task close demo <card $2>`, detached, with
# no labels, so that neither the app nor `host` counts it as an agent.
close_started() {
  local run=$1 card=$2 low want
  low=$(printf '%s' "$card" | tr '[:upper:]' '[:lower:]')
  want=$(jq -cn --arg e "$REPO/cli/ocnus" --arg c "$card" '[$e, "task", "close", "demo", $c]')
  [ "$(jq -c '.[(index("--") + 1):]' <<< "$run")" = "$want" ] || fail "did not start task close demo $card: $run"
  jq -e --arg n "ocnus-close-$low" '.[:index("--")] as $o
    | ($o | index("--bg")) and ($o | index("--no-parent")) and ($o | index("--rm"))
      and $o[($o | index("--name")) + 1] == $n and ($o | index("--label") | not) and ($o | index("--keep") | not)' \
    <<< "$run" >/dev/null || fail "task close for $card was not started detached, named ocnus-close-$low and with no labels: $run"
}

# Once the build tab is open, `task start` starts `task close` for the
# card's write-up session, after the build tab, and says so, with the app
# open or closed, run in the write-up tab, as the write-up agent runs it.
task_start_puts_the_write_up_away() {
  task_demo api
  linear_answers "$(card_answer ABC-122 'Insert task here' feat)"
  write_up_tabs working
  local run out
  out=$(HC_TERMINAL_ID=t1 "$E" task start demo ABC-122 2>"$TMP/err") || fail "task start exited non-zero: $(cat "$TMP/err")"
  run=$(close_run ABC-122)
  [ -n "$run" ] || { fail "did not start task close for ABC-122: $(cat "$TMP/hc-runs.jsonl" 2>&1)"; return; }
  close_started "$run" ABC-122
  [ "$(grep -c '' "$TMP/hc-runs.jsonl")" = 1 ] || fail "started more than task close: $(cat "$TMP/hc-runs.jsonl")"
  case $out in
    *"agent     starting in the tab"*"write-up  ABC-122's write-up session is put away once its agent's turn ends"*"Opened task"*) ;;
    *) fail "did not say the write-up session is put away, after the build tab: $out" ;;
  esac
  ! grep -Eq '^(send|wait|kill) ' "$TMP/hc-calls.log" || fail "task start itself asked an agent something: $(hc_calls)"
  # With the app closed, the build tab is a run of its own, and comes first.
  rm -rf "$T" "$TMP/hc-runs.jsonl"; git -C "$API" worktree prune; git -C "$API" branch -q -D feat/abc-122-insert-task-here
  app_closed
  out=$(HC_TERMINAL_ID=t1 "$E" task start demo ABC-122 2>"$TMP/err") || fail "task start exited non-zero with the app closed: $(cat "$TMP/err")"
  [ "$(grep -c '' "$TMP/hc-runs.jsonl")" = 2 ] || { fail "expected the build tab, then task close: $(cat "$TMP/hc-runs.jsonl")"; return; }
  [ "$(sed -n 1p "$TMP/hc-runs.jsonl" | jq -r '.[-1]')" = 'ocnus task build demo ABC-122' ] ||
    fail "the build tab was not started first: $(cat "$TMP/hc-runs.jsonl")"
  close_started "$(sed -n 2p "$TMP/hc-runs.jsonl")" ABC-122
}

# When `task start` stopped before it opened the build tab, for anything but
# a card it held, the write-up session stays open, and its agent is idle
# when the human runs `task start` again, once what stopped it is fixed, in
# any terminal: it starts the same `task close`.
task_start_later_puts_the_write_up_away() {
  task_demo api
  linear_answers "$(card_answer ABC-122 'Insert task here' feat)"
  write_up_tabs idle
  local run out
  out=$(unset HC_TERMINAL_ID; "$E" task start demo ABC-122 2>"$TMP/err") || fail "task start exited non-zero: $(cat "$TMP/err")"
  run=$(close_run ABC-122)
  [ -n "$run" ] || { fail "did not start task close for ABC-122: $(cat "$TMP/hc-runs.jsonl" 2>&1)"; return; }
  close_started "$run" ABC-122
  case $out in *"write-up  ABC-122's write-up session is put away"*) ;; *) fail "did not say so: $out" ;; esac
}

# A sub-issue's write-up session is its parent's, in the tab named after the
# parent. A card with no write-up tab open starts as it does today.
task_start_puts_the_parents_write_up_away() {
  task_demo api
  linear_answers "$(card_answer ABC-122 'Insert task here' feat ABC-100)"
  local out
  out=$("$E" task start demo ABC-122 2>"$TMP/err") || fail "task start exited non-zero: $(cat "$TMP/err")"
  [ ! -s "$TMP/hc-runs.jsonl" ] || [ -z "$(close_run ABC-100)$(close_run ABC-122)" ] ||
    fail "started task close with no write-up tab open: $(cat "$TMP/hc-runs.jsonl")"
  case $out in *write-up*) fail "spoke of a write-up session with none open: $out" ;; esac
  rm -rf "$T" "$TMP/hc-runs.jsonl"; git -C "$API" worktree prune; git -C "$API" branch -q -D feat/abc-122-insert-task-here
  core_terminals ABC-100:t1 ABC-2:t2
  herdr_tabs ABC-100:t1 ABC-2:t2
  close_term t1 working; close_term t2 done
  out=$("$E" task start demo ABC-122 2>"$TMP/err") || fail "task start exited non-zero: $(cat "$TMP/err")"
  close_started "$(close_run ABC-100)" ABC-100
  [ -z "$(close_run ABC-122)" ] || fail "started task close for ABC-122, which has no write-up tab"
  case $out in *"write-up  ABC-100's write-up session is put away once its agent's turn ends"*) ;; *) fail "did not say the parent's is put away: $out" ;; esac
  # Without a key, Linear names no parent, so it stays open.
  rm -rf "$T" "$TMP/hc-runs.jsonl"; git -C "$API" worktree prune; git -C "$API" branch -q -D feat/abc-122-insert-task-here
  unset LINEAR_API_KEY
  "$E" task start demo ABC-122 --type feat --title 'Insert task here' >/dev/null 2>"$TMP/err" ||
    fail "task start exited non-zero with no key: $(cat "$TMP/err")"
  [ -z "$(close_run ABC-100)" ] || fail "started task close for the parent with no key to name it"
}

# A card `task start` holds, because a card that blocks it is not done yet,
# waits in Linear, which holds all there is to know of it: nothing is made
# for it and no build tab is opened. Its write-up session is put away all the
# same, as it is once a build tab opens, and for a sub-issue the session of
# the card it was sliced from, since the watch opens a new build tab when it
# starts the card. It says so after it says the card is held, and that the
# watch starts the card; with the chain off, it says to start it yourself.
# Before this change the write-up session stayed open until `task start` was
# run again.
task_start_that_holds_puts_the_write_up_away() {
  task_demo api
  linear_answers "$(blocked_card_answer ABC-122 'Insert task here' feat Todo '{"ABC-121":"In Progress"}')"
  write_up_tabs working
  local run out
  out=$(HC_TERMINAL_ID=t1 "$E" task start demo ABC-122 2>&1) && fail "task start exited zero for a held card: $out"
  run=$(close_run ABC-122)
  [ -n "$run" ] || { fail "did not start task close for a held card: $(cat "$TMP/hc-runs.jsonl" 2>&1) $out"; return; }
  close_started "$run" ABC-122
  [ "$(grep -c '' "$TMP/hc-runs.jsonl")" = 1 ] || fail "started more than task close: $(cat "$TMP/hc-runs.jsonl")"
  case $out in
    *"ABC-122 is held: a card that blocks it is not done yet, so no task was made for it."*"  blocker   ABC-121, in In Progress, blocks ABC-122"*"ABC-122 stays in Todo. ocnus's watch starts it once the cards that block it are done."*"  write-up  ABC-122's write-up session is put away once its agent's turn ends"*) ;;
    *) fail "did not say the card is held, that the watch starts it, then that the write-up session is put away: $out" ;;
  esac
  case $out in *'Run this again'*) fail "still says to run task start again: $out" ;; esac
  [ ! -e "$T" ] || fail "made a tasks folder for a held card: $(ls -R "$T" 2>&1)"
  [ -z "$(git -C "$API" branch --list 'feat/*')" ] || fail "made a branch for a held card: $(git -C "$API" branch --list)"
  ! grep -q '^do tab\.new ' "$TMP/herdr-calls.log" 2>/dev/null || fail "opened a build tab for a held card: $(cat "$TMP/herdr-calls.log")"
  ! grep -Eq '^(send|wait|kill) ' "$TMP/hc-calls.log" || fail "task start itself asked an agent something: $(hc_calls)"
  [ "$(curl_count)" = 1 ] || fail "asked Linear $(curl_count) times, not once for the card: $(curl_calls)"
  [ -z "$(changes_sent)" ] || fail "asked Linear to change a held card: $(changes_sent)"
  ! "$E" task log demo ABC-122 2>/dev/null | grep -q '  start ' || fail "recorded a start for a held card"

  # A sub-issue was written up in the tab of the card it was sliced from.
  rm -f "$TMP/hc-runs.jsonl"
  core_terminals ABC-100:t1 ABC-2:t2
  herdr_tabs ABC-100:t1 ABC-2:t2
  close_term t1 working; close_term t2 done
  linear_answers "$(blocked_card_answer ABC-122 'Insert task here' feat Todo '' ABC-100 '{"ABC-90":"Todo"}')"
  out=$(HC_TERMINAL_ID=t1 "$E" task start demo ABC-122 2>&1) && fail "task start exited zero for a sub-issue whose parent is blocked: $out"
  close_started "$(close_run ABC-100)" ABC-100
  [ -z "$(close_run ABC-122)" ] || fail "started task close for ABC-122, which has no write-up tab"
  [ -z "$(close_run ABC-2)" ] || fail "started task close for another card's write-up"
  case $out in *"  write-up  ABC-100's write-up session is put away once its agent's turn ends"*) ;; *) fail "did not say the parent's write-up session is put away: $out" ;; esac

  # With the chain off, the watch will not start the card, and it says so.
  rm -f "$TMP/hc-runs.jsonl"
  "$E" chain off >/dev/null || fail "chain off exited non-zero"
  out=$(HC_TERMINAL_ID=t1 "$E" task start demo ABC-122 2>&1) && fail "task start exited zero for a held card with the chain off: $out"
  case $out in
    *"ABC-122 stays in Todo. The chain is off, so ocnus's watch will not start it"*'ocnus chain on'*) ;;
    *) fail "did not say the watch will not start the card with the chain off: $out" ;;
  esac
  close_started "$(close_run ABC-100)" ABC-100
}

# A task start that stops starts no `task close`, and asks no agent anything:
# before it makes the task, and after it has made it but could not open its
# tab.
task_start_that_stops_leaves_the_write_up_open() {
  task_demo api
  linear_answers "$(card_answer ABC-122 'Insert task here' feat)"
  write_up_tabs done
  git -C "$API" branch -q feat/abc-122-insert-task-here
  HC_TERMINAL_ID=t1 "$E" task start demo ABC-122 >/dev/null 2>"$TMP/err" && fail "task start exited zero with the branch there"
  [ -z "$(close_run ABC-122)" ] || fail "started task close when it stopped before making the task"
  git -C "$API" branch -q -D feat/abc-122-insert-task-here
  cat > "$TMP/bin/herdr-app" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/herdr-calls.log"
[ "\$1" = status ] && echo '  "layout": "test",'
[ "\$1" = ls ] && cat "$TMP/herdr-ls.json"
[ "\$2" = tab.new ] && exit 1
exit 0
EOF
  HC_TERMINAL_ID=t1 "$E" task start demo ABC-122 >/dev/null 2>"$TMP/err" && fail "task start exited zero when the tab could not be opened"
  [ -d "$T/abc-122-insert-task-here/api" ] || fail "did not make the task"
  [ -z "$(close_run ABC-122)" ] || fail "started task close when the build tab did not open"
  ! grep -Eq '^(send|wait|kill) ' "$TMP/hc-calls.log" || fail "asked an agent something: $(hc_calls)"
  ! grep -q 'tab\.close' "$TMP/herdr-calls.log" || fail "closed a tab: $(cat "$TMP/herdr-calls.log")"
}

# With the app open, `task close` waits while the write-up agent's turn goes
# on, then ends the session with /exit, waits for its shell to come back,
# and only then closes the tab named after the card. Then it ends what is
# still labelled for that tab in herdr-core. Nothing else is touched, and no
# file on the machine changes.
task_close_waits_for_the_turn_then_exits() {
  close_demo working
  close_term t1 done after-wait
  close_term t1 shell after-send
  local before out
  before=$(machine_snapshot)
  out=$(unset HC_TERMINAL_ID; "$E" task close demo ABC-122 2>&1) || fail "task close exited non-zero: $out"
  [ "$(close_order)" = 'get t1 --json
wait t1
get t1 --json
send t1 /exit
get t1 --json
app do tab.close {"id":"tb-ABC-122"}
kill t1' ] || fail "did not wait for the turn, send /exit, wait for the shell, then close the tab: $(close_order)"
  close_left_the_rest
  [ "$(machine_snapshot)" = "$before" ] || fail "changed a file on the machine"
  case $out in *"ABC-122"*"/exit"*"closing ABC-122"*) ;; *) fail "did not say what it did: $out" ;; esac
}

# With the app closed, the write-up tab is its terminals in herdr-core. An
# agent whose turn has ended, as with a card task start held, gets /exit at
# once, with no wait, and its terminal is ended once its shell is back. The
# app is asked nothing.
task_close_ends_the_terminals_with_the_app_closed() {
  close_demo idle
  close_term t1 shell after-send
  app_closed
  local out
  out=$(unset HC_TERMINAL_ID; "$E" task close demo ABC-122 2>&1) || fail "task close exited non-zero: $out"
  [ "$(close_order)" = 'get t1 --json
send t1 /exit
get t1 --json
kill t1' ] || fail "did not send /exit at once, then end the terminal once its shell was back: $(close_order)"
  ! grep -v '^status' "$TMP/herdr-calls.log" | grep -q . || fail "asked the closed app something: $(cat "$TMP/herdr-calls.log")"
  close_left_the_rest
  case $out in *"ending t1 in herdr-core"*) ;; *) fail "did not say it ended t1: $out" ;; esac
}

# While the agent has not exited, nothing is ended: after /exit, it checks
# every second for 30 seconds, then leaves the tab open and says so. A
# program in the tab that reports no status is not ended either.
task_close_ends_nothing_while_the_agent_runs() {
  close_demo done
  local out
  out=$(unset HC_TERMINAL_ID; "$E" task close demo ABC-122 2>&1) && fail "task close exited zero with the agent still running: $out"
  [ "$(grep -c '^send t1 /exit$' "$TMP/hc-calls.log")" = 1 ] || fail "did not send /exit once: $(hc_calls)"
  [ "$(sleeps)" = "$(printf '1 %.0s' $(seq 30) | sed 's/ $//')" ] || fail "did not check every second for 30 seconds: $(sleeps)"
  ! grep -Eq '^(kill |app do )' "$TMP/hc-calls.log" || fail "ended something while the agent ran: $(close_order)"
  case $out in *"t1"*"30 seconds"*) ;; *) fail "did not say the agent did not exit: $out" ;; esac
  : > "$TMP/hc-calls.log"
  close_term t1 program
  out=$(unset HC_TERMINAL_ID; "$E" task close demo ABC-122 2>&1) && fail "task close exited zero with a program in the tab: $out"
  ! grep -Eq '^(send |kill |app do )' "$TMP/hc-calls.log" || fail "ended a program that reports no status: $(close_order)"
}

# Run in the write-up tab itself, it would wait on its own turn: it refuses,
# and changes nothing. With no write-up tab open, there is nothing to do.
task_close_refuses_its_own_tab() {
  close_demo done
  close_term t1 shell after-send
  local before out
  before=$(machine_snapshot)
  out=$(HC_TERMINAL_ID=t1 "$E" task close demo ABC-122 2>&1) && fail "task close exited zero in the write-up tab: $out"
  case $out in *"ABC-122"*"write-up tab"*) ;; *) fail "did not say why: $out" ;; esac
  ! grep -Eq '^(wait|send|kill) |^app do ' "$TMP/hc-calls.log" || fail "did something: $(close_order)"
  [ "$(machine_snapshot)" = "$before" ] || fail "changed a file on the machine"
  out=$(unset HC_TERMINAL_ID; "$E" task close demo ABC-9 2>&1) || fail "task close exited non-zero with no write-up tab: $out"
  case $out in *"ABC-9"*) ;; *) fail "did not say there is no write-up tab of ABC-9: $out" ;; esac
  out=$("$E" task close demo 2>&1) && fail "task close exited zero with no card"
  out=$("$E" task close demo abc 2>&1) && fail "task close exited zero for a bad card"
}

CLOSE_CASES="task_start_puts_the_write_up_away task_start_later_puts_the_write_up_away
  task_start_puts_the_parents_write_up_away task_start_that_holds_puts_the_write_up_away
  task_start_that_stops_leaves_the_write_up_open
  task_close_waits_for_the_turn_then_exits task_close_ends_the_terminals_with_the_app_closed
  task_close_ends_nothing_while_the_agent_runs task_close_refuses_its_own_tab"

# --- tasks: watching the pull requests --------------------------------------

API_PR=https://github.com/acme/api/pull/7
WEB_PR=https://github.com/acme/web/pull/8

# The space demo with the repos named, the task for ABC-1 started on them,
# and stand-ins for gh and sleep. Each repo's origin is on GitHub (on_github).
watch_demo() {
  local r
  finish_demo "$@"
  for r in "$@"; do on_github "$HOME/Dev/$r"; done
  stub_gh
  stub_sleep
}
# Give the repo $1, made by make_git_repo, the origin
# https://github.com/acme/<its folder's name>.git, which is what GitHub is
# asked about. git turns it into the repo's local origin, $1.origin.git
# (url.<base>.insteadOf), so that it still pushes to and fetches from there.
on_github() {
  local url=https://github.com/acme/${1##*/}.git
  git -C "$1" config "url.$1.origin.git.insteadOf" "$url"
  git -C "$1" remote set-url origin "$url"
}

# `task watch` is gone, --once and all: ocnus's watch on the merges is the
# only one. It is refused as any unknown subcommand is, asking GitHub
# nothing, and neither the usage nor the help names it. Before this change
# it watched the card's pull requests until they had merged.
task_watch_is_gone() {
  watch_demo api
  gh_answers api "$(pr_answer OPEN "$API_PR" 60)"
  local out args
  for args in '' --once; do
    # shellcheck disable=SC2086
    out=$("$E" task watch demo ABC-1 $args 2>&1) && fail "task watch ${args:-alone} exited zero: $out"
    case $out in
      *'usage: ocnus task ls '*) ;;
      *) fail "task watch ${args:-alone} was not refused as an unknown subcommand: $out" ;;
    esac
    case $out in *'task watch'*) fail "the usage for task watch ${args:-alone} still names task watch: $out" ;; esac
  done
  [ "$(gh_count)" = 0 ] || fail "asked GitHub: $(gh_calls)"
  out=$("$E" help 2>&1) || fail "help exited non-zero: $out"
  case $out in *'task watch'*) fail "the help still names task watch: $(printf '%s\n' "$out" | grep -F 'task watch')" ;; esac
}

# --- tasks: ocnus's watch on the merges ---------------------------------

# One statement against the hand-off store.
store_q() { sqlite3 -init /dev/null -batch "$HOME/.config/ocnus/ocnus.db" "$1" 2>&1; }
# Every row of ABC-1 in demo, a line each, oldest first.
abc1_rows() { store_q "select step || ' ' || status || ' ' || coalesce(next, '') from handoffs where card = 'ABC-1' order by id"; }

# ABC-1's task on the repos named, its pull requests open, and its agent's
# hand-off ten minutes ago that asks the human to merge them, the card's
# latest. It is put straight into the store, so nothing has woken a watch.
# Its tab is closed, and Linear answers a move of ABC-1 from In Review to
# Done.
merges_demo() {
  MERGES_REPOS="$*"
  watch_demo "$@"
  store_q "update handoffs set at = strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-1 hour') where card = 'ABC-1';
    insert into handoffs (at, space, card, step, status, question, options)
    values (strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-10 minutes'), 'demo', 'ABC-1', 'pr', 'needs-human',
      'Merge them.', 'merged | stop here');" >/dev/null
  merges_reset
}
# Forget what a pass recorded, and what it asked of GitHub, Linear and hc, for
# another pass in the same case. A pass that recorded the merge finished the
# task, so the task is put back, as task_back does. Linear answers the move,
# then the chain's question about the cards ABC-1 blocks: none that waits.
merges_reset() {
  store_q "delete from handoffs where card = 'ABC-1' and id > (select max(id) from handoffs
    where card = 'ABC-1' and step = 'pr' and status = 'needs-human');" >/dev/null
  gh_reset
  rm -rf "$TMP/linear" "$TMP/curl-calls.log" "$TMP/curl-stdin.log" "$TMP/hc-calls.log"
  linear_for_moves "$(move_answer ABC-1 'In Review')" "$(moved_answer Done)" "$(blocks_answer ABC-1 Done)"
  task_back
}
# Put ABC-1's task back once a pass has finished it: a worktree of each repo
# merges_demo named, on the task's branch from the default branch, as `task
# start` makes it. It records nothing, so the card still waits on its merge.
task_back() {
  local r
  [ ! -d "$T/abc-1-x" ] || return 0
  for r in $MERGES_REPOS; do
    git -C "$HOME/Dev/$r" worktree add -q --no-track -b feat/abc-1-x "$T/abc-1-x/$r" main ||
      fail "could not put back the task's worktree of $r"
  done
}
# Both of ABC-1's pull requests have merged.
both_merged() {
  gh_answers api "$(pr_answer MERGED "$API_PR" 600)"
  gh_answers web "$(pr_answer MERGED "$WEB_PR" 600)"
}
# Run ocnus's watch with the arguments given, leaving what it said in
# MERGES_OUT and its exit code in MERGES_CODE. It runs in a terminal of its
# own, none of the task's.
merges() {
  MERGES_CODE=0
  MERGES_OUT=$(HC_TERMINAL_ID=t9 "$E" task merges "$@" 2>&1) || MERGES_CODE=$?
}
# Fail unless ABC-1's merge is recorded, once, as the agent records it: the
# log shows the card as merged, with how long the pull requests waited on the
# human, and Linear was asked to move it to Done. $1 says what the case is.
merge_recorded_once() {
  local out
  [ "$(abc1_rows | grep -c '^pr done merged$')" = 1 ] ||
    fail "$1: the merge is not recorded once: $(abc1_rows) $MERGES_OUT"
  out=$("$E" task log demo 2>&1)
  printf '%s\n' "$out" | grep -Eq '^ABC-1 +merged +for ' || fail "$1: the log does not show ABC-1 as merged: $out"
  out=$("$E" task log demo ABC-1 2>&1)
  printf '%s\n' "$out" | grep -Eq '  pr +answered +waited 10m [0-9]{2}s$' ||
    fail "$1: the card's log does not show how long the pull requests waited on the human: $out"
  printf '%s\n' "$out" | grep -Eq '  pr +done, then merged( |$)' || fail "$1: the card's log has no merge: $out"
  case $(changes_sent) in
    *'"id":"id-ABC-1"'*'"stateId":"s-done"'*) ;;
    *) fail "$1: did not move the card to Done: $(changes_sent)" ;;
  esac
}
# Fail unless the pass recorded nothing for ABC-1, whose rows were $2 before
# it. $1 says what the case is.
nothing_recorded() {
  [ "$(abc1_rows)" = "$2" ] || fail "$1: recorded something: $(abc1_rows) $MERGES_OUT"
  [ -z "$(changes_sent)" ] || fail "$1: asked Linear to change the card: $(changes_sent)"
}

# The pull requests merge while no agent is at work on the card: its tab is
# closed, the agent has exited, leaving its shell in the tab, or its turn has
# ended. With the Herdr app closed or open, a pass of ocnus's watch
# records the merge, as the human's answer and then the merge, and moves the
# card to Done. Before `task merges` there was nothing to record it, and the
# card stayed waiting on the human.
task_merges_records_a_merge_no_agent_watches() {
  merges_demo api web
  local agent herdr
  for agent in closed exited idle; do
    rm -f "$TMP/hc-ls.json" "$TMP"/hc-get-t1.json
    herdr_tabs 1:t5
    case $agent in
      exited) core_terminals abc-1-x:t1; hc_term t1 none '' shell; herdr_tabs abc-1-x:t1 ;;
      idle) core_terminals abc-1-x:t1; hc_term t1 idle; herdr_tabs abc-1-x:t1 ;;
    esac
    for herdr in stopped running; do
      merges_reset
      herdr_as "$herdr"
      both_merged
      merges --once
      [ "$MERGES_CODE" = 0 ] || fail "agent $agent, Herdr $herdr: exited $MERGES_CODE: $MERGES_OUT"
      merge_recorded_once "agent $agent, Herdr $herdr"
      abc1_rows | tail -n 2 | tr '\n' ' ' | grep -qx 'pr answered  pr done merged ' ||
        fail "agent $agent, Herdr $herdr: did not record the answer, then the merge: $(abc1_rows)"
    done
  done
  # What it recorded, as the agent would: the answer, then the merge with
  # each pull request.
  [ "$(store_q "select answer from handoffs where card = 'ABC-1' and status = 'answered'")" = \
    "merged on GitHub, seen by ocnus's watch" ] || fail "recorded another answer: $(store_q 'select * from handoffs')"
  case $(store_q "select summary from handoffs where card = 'ABC-1' and next = 'merged'") in
    *"$API_PR"*"$WEB_PR"*) ;;
    *) fail "the merge does not name each pull request: $(store_q "select summary from handoffs where next = 'merged'")" ;;
  esac
}

# Fail unless ABC-1's task is gone, as `task finish` removes it: its folder,
# and its worktree and branch in each repo. $1 says what the case is.
task_finished() {
  local r
  [ ! -e "$T/abc-1-x" ] || fail "$1: the task folder is still there: $(ls -A "$T/abc-1-x" 2>&1)"
  for r in $MERGES_REPOS; do
    [ "$(worktrees_of "$HOME/Dev/$r")" = 1 ] || fail "$1: git still lists a worktree of $r: $(git -C "$HOME/Dev/$r" worktree list)"
    ! has_branch "$HOME/Dev/$r" feat/abc-1-x || fail "$1: the branch is still there in $r"
  done
}
# Fail unless ABC-1's task is whole: its worktree and branch in each repo.
# $1 says what the case is.
task_whole() {
  local r
  for r in $MERGES_REPOS; do
    [ "$(branch_of "$T/abc-1-x/$r" 2>/dev/null)" = feat/abc-1-x ] || fail "$1: the worktree of $r is gone: $MERGES_OUT"
    has_branch "$HOME/Dev/$r" feat/abc-1-x || fail "$1: the branch is gone in $r"
  done
}
# The line of hc-calls.log that first matches the pattern $1, or nothing.
hc_line_of() { grep -nE "$1" "$TMP/hc-calls.log" 2>/dev/null | head -n 1 | cut -d: -f1; }

# Once the merge is recorded, the task is finished with `task finish`, which
# no agent runs now: its worktrees, its branch in each repo and its
# folder are removed, then its tab is closed in the app, or with the app
# closed its terminals are ended in herdr-core. An agent idle in the tab is
# ended first with /exit, as `task close` ends one; with the tab closed, or
# its own shell in the foreground, no /exit is sent. Before this change the
# task stayed on the machine until the human finished it.
task_merges_finishes_the_task() {
  merges_demo api web
  local agent herdr what exit close
  for agent in closed exited idle; do
    for herdr in running stopped; do
      what="agent $agent, Herdr $herdr"
      merges_reset
      rm -f "$TMP/hc-ls.json" "$TMP"/hc-get-t1*.json
      herdr_tabs 1:t5
      case $agent in
        exited) core_terminals abc-1-x:t1; hc_term t1 none '' shell; herdr_tabs abc-1-x:t1 ;;
        idle) core_terminals abc-1-x:t1; hc_term t1 idle; close_term t1 shell after-send; herdr_tabs abc-1-x:t1 ;;
      esac
      herdr_as "$herdr"; app_in_hc_log; : > "$TMP/herdr-calls.log"
      both_merged
      merges --once
      [ "$MERGES_CODE" = 0 ] || fail "$what: exited $MERGES_CODE: $MERGES_OUT"
      merge_recorded_once "$what"
      task_finished "$what"
      exit=$(hc_line_of '^send t1 /exit$')
      if [ "$agent" = idle ]; then
        [ -n "$exit" ] || fail "$what: did not end the idle agent with /exit: $(hc_calls)"
      else
        [ -z "$exit" ] || fail "$what: sent /exit with no agent running: $(hc_calls)"
      fi
      ! grep -q '^kill t1$' "$TMP/hc-calls.log" || [ "$herdr" = stopped ] ||
        fail "$what: killed a terminal with the app open: $(hc_calls)"
      [ "$agent" != closed ] || continue
      case $herdr in
        running)
          grep -qxF 'do tab.close {"id":"tb-abc-1-x"}' "$TMP/herdr-calls.log" ||
            fail "$what: did not close the task's tab: $(cat "$TMP/herdr-calls.log")"
          close=$(hc_line_of '^app do tab\.close ') ;;
        stopped) close=$(hc_line_of '^kill t1$') ;;
      esac
      [ -n "$close" ] || { fail "$what: did not close the tab or end its terminal: $(hc_calls)"; continue; }
      [ -z "$exit" ] || [ "$exit" -lt "$close" ] || fail "$what: closed the tab before the agent exited: $(hc_calls)"
    done
  done
}

# A task that cannot be finished is left whole, nothing in its tab is closed
# or killed, and the merge's flags say what is in the way, so `task log`
# shows it: an agent idle in the tab that does not exit after /exit, one that
# has started a turn since the pass looked, which is left at once with no
# /exit and no wait, a program beside the agent that reports no status, and
# a file in api that is not committed. Each time the merge is still recorded
# once.
task_merges_leaves_a_task_it_cannot_finish() {
  merges_demo api web
  local herdr what out
  core_terminals abc-1-x:t1; herdr_tabs abc-1-x:t1
  for herdr in running stopped; do
    what="agent that does not exit, Herdr $herdr"
    merges_reset
    hc_term t1 idle
    herdr_as "$herdr"; : > "$TMP/herdr-calls.log"
    both_merged
    merges --once
    [ "$MERGES_CODE" = 0 ] || fail "$what: exited $MERGES_CODE: $MERGES_OUT"
    merge_recorded_once "$what"
    task_whole "$what"
    [ "$(grep -c '^send t1 /exit$' "$TMP/hc-calls.log")" = 1 ] || fail "$what: did not send /exit once: $(hc_calls)"
    ! grep -q '^kill ' "$TMP/hc-calls.log" || fail "$what: killed a terminal: $(hc_calls)"
    ! grep -q 'tab\.close' "$TMP/herdr-calls.log" || fail "$what: closed the tab: $(cat "$TMP/herdr-calls.log")"
    out=$("$E" task log demo ABC-1 2>&1)
    printf '%s\n' "$out" | grep -qxF '    flags: task not finished: its agent did not exit' ||
      fail "$what: the log does not say what is in the way: $out"
  done

  # The agent starts a turn once the pass has seen it idle, while Linear is
  # asked to move the card.
  what='agent busy since the pass looked'
  merges_reset
  hc_term t1 idle
  mv "$TMP/bin/curl" "$TMP/bin/curl-stub"
  cat > "$TMP/bin/curl" <<EOF
#!/usr/bin/env bash
sed 's/"state":"idle"/"state":"working"/' "$TMP/hc-get-t1.json" > "$TMP/hc-get-t1.busy"
mv "$TMP/hc-get-t1.busy" "$TMP/hc-get-t1.json"
exec "$TMP/bin/curl-stub" "\$@"
EOF
  chmod +x "$TMP/bin/curl"
  : > "$TMP/sleep-calls.log"
  both_merged
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "$what: exited $MERGES_CODE: $MERGES_OUT"
  merge_recorded_once "$what"
  task_whole "$what"
  ! grep -Eq '^(send|wait|kill) ' "$TMP/hc-calls.log" || fail "$what: asked the agent something: $(hc_calls)"
  [ -z "$(sleeps)" ] || fail "$what: waited on its turn: $(sleeps)"
  out=$("$E" task log demo ABC-1 2>&1)
  printf '%s\n' "$out" | grep -qxF '    flags: task not finished: its agent did not exit' ||
    fail "$what: the log does not say what is in the way: $out"

  # Beside the idle agent, a program in the tab that reports no status: the
  # tab cannot be closed, so the agent is not ended either.
  what='a program that reports no status beside the agent'
  merges_reset
  core_terminals abc-1-x:t1,t2; herdr_tabs abc-1-x:t1,t2
  hc_term t1 idle; close_term t1 shell after-send; hc_term t2 none
  both_merged
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "$what: exited $MERGES_CODE: $MERGES_OUT"
  merge_recorded_once "$what"
  task_whole "$what"
  ! grep -Eq '^(send|wait|kill) ' "$TMP/hc-calls.log" || fail "$what: asked a terminal something: $(hc_calls)"
  out=$("$E" task log demo ABC-1 2>&1)
  printf '%s\n' "$out" | grep -qxF '    flags: task not finished: t2, in its tab, runs a program that reports no status, so it is left running' ||
    fail "$what: the log does not say what is in the way: $out"

  what='a file not committed'
  rm -f "$TMP/hc-ls.json" "$TMP/hc-get-t1.json"; herdr_tabs 1:t5
  merges_reset
  echo notes > "$T/abc-1-x/api/notes.txt"
  herdr_as running; : > "$TMP/herdr-calls.log"
  both_merged
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "$what: exited $MERGES_CODE: $MERGES_OUT"
  merge_recorded_once "$what"
  task_whole "$what"
  [ "$(cat "$T/abc-1-x/api/notes.txt" 2>/dev/null)" = notes ] || fail "$what: the file is gone"
  ! grep -q 'tab\.close' "$TMP/herdr-calls.log" || fail "$what: closed the tab: $(cat "$TMP/herdr-calls.log")"
  out=$("$E" task log demo ABC-1 2>&1)
  printf '%s\n' "$out" | grep -Eq '^    flags: task not finished: .*api.*notes\.txt' ||
    fail "$what: the log does not name the file: $out"
}

# The calls that started ocnus's watch on the merges, from every `hc run`
# made, one line each, as JSON lists of their arguments.
merges_runs() { grep -F '"ocnus-merges"' "$TMP/hc-runs.jsonl" 2>/dev/null || true; }
# The one call that should start it: detached, with no parent, removed once
# it ends, named, in ocnus's folder, with no labels and no --keep, running
# `ocnus task merges` with the PATH of what woke it.
merges_run_want() {
  jq -cn --arg home "$HOME/.config/ocnus" --arg path "PATH=$PATH" --arg e "$REPO/cli/ocnus" \
    '["--bg", "--no-parent", "--rm", "--name", "ocnus-merges", "--cwd", $home,
      "--", "/usr/bin/env", $path, $e, "task", "merges"]'
}
# Forget every call to hc, and every run it was asked for.
hc_forget() { rm -f "$TMP/hc-calls.log" "$TMP/hc-run.json" "$TMP/hc-runs.jsonl"; }
# The block an agent records once the pull requests are open.
PR_WAITS='step: pr
status: needs-human
question: Merge https://github.com/acme/api/pull/7.
options: merged | a change you want made | stop here'

# The watch checks a minute after each pass, however long the pull requests
# have waited, by running itself again, and records the merge in the pass
# that first sees it. Each pass asks GitHub once about both pull requests.
# It ends once no card waits: after the merge, the pass that follows finds
# none, asks GitHub nothing and does not sleep.
task_merges_checks_every_minute_until_no_card_waits() {
  merges_demo api web
  herdr_as stopped
  stub_sleep_ends_at 3
  gh_answers api "$(pr_answer OPEN "$API_PR" 18000)" "$(pr_answer MERGED "$API_PR" 18000)"
  gh_answers web "$(pr_answer OPEN "$WEB_PR" 18000)" "$(pr_answer MERGED "$WEB_PR" 18000)"
  merges
  [ "$MERGES_CODE" = 0 ] || fail "exited $MERGES_CODE: $MERGES_OUT"
  [ "$(sleeps)" = '60 60' ] || fail "slept '$(sleeps)', not a minute after each of the two passes"
  [ "$(gh_count)" = 2 ] || fail "asked GitHub $(gh_count) times, not once in each of two passes: $(gh_calls)"
  merge_recorded_once 'merged at the second check'
}

# Recording the agent's question with the pull requests' links wakes the
# watch, and nothing else it records does. herdr-core not running, it starts
# nothing, and the hand-off is recorded all the same.
task_handoff_wakes_the_merges_watch() {
  watch_demo api
  hc_forget
  local out block
  for block in 'step: build
status: needs-human
question: Build on top of it?
options: yes | no' 'step: pr
status: done
next: merged
summary: Merged.'; do
    out=$(printf '%s\n' "$block" | "$E" task handoff demo ABC-9 2>&1) || fail "task handoff exited non-zero: $out"
  done
  [ -z "$(merges_runs)" ] || fail "woke the watch with no card waiting on its merge: $(merges_runs)"
  out=$(printf '%s\n' "$PR_WAITS" | "$E" task handoff demo ABC-1 2>&1) || fail "task handoff exited non-zero: $out"
  [ "$out" = "$PR_WAITS" ] || fail "did not print the block back as it is: $out"
  [ "$(hc_run_opts)" = "$(merges_run_want | jq -c '.[:index("--")]')" ] || fail "did not start the watch as it should: $(hc_run_opts)"
  [ "$(hc_run_argv)" = "$(merges_run_want | jq -c '.[(index("--") + 1):]')" ] ||
    fail "the watch does not run task merges: $(hc_run_argv)"
  [ "$(merges_runs | grep -c '')" = 1 ] || fail "did not start the watch once: $(merges_runs)"
  hc_forget
  : > "$TMP/core-stopped"
  out=$(printf '%s\n' "$PR_WAITS" | "$E" task handoff demo ABC-1 2>&1) || fail "with herdr-core stopped, task handoff exited non-zero: $out"
  [ -z "$(merges_runs)" ] || fail "woke the watch with herdr-core stopped: $(merges_runs)"
  ! hc_calls | grep -q '^server start' || fail "started herdr-core: $(hc_calls)"
  [ "$(store_q "select count(*) from handoffs where card = 'ABC-1' and status = 'needs-human'")" = 2 ] ||
    fail "did not record both hand-offs: $(abc1_rows)"
}

# `task merges --wake`, which the launchd agent runs every minute, wakes the
# watch as the other wakes do: it starts ocnus-merges while a card waits
# on its merge, herdr-core runs and no watch runs. It starts nothing with no
# card waiting, while a watch holds the name, which hc refuses a second
# terminal, or with herdr-core stopped, which it never starts. It says
# nothing, and exits zero, whatever it found.
task_merges_wake_starts_the_watch_only_when_needed() {
  watch_demo api
  hc_forget
  local out
  out=$("$E" task merges --wake 2>&1) || fail "exited non-zero with no card waiting: $out"
  [ -z "$out" ] || fail "said something with no card waiting: $out"
  [ -z "$(merges_runs)" ] || fail "started the watch with no card waiting: $(merges_runs)"

  store_q "insert into handoffs (at, space, card, step, status, question, options)
    values (strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-10 minutes'), 'demo', 'ABC-1', 'pr', 'needs-human',
      'Merge them.', 'merged | stop here');" >/dev/null
  hc_forget
  out=$("$E" task merges --wake 2>&1) || fail "exited non-zero with a card waiting: $out"
  [ -z "$out" ] || fail "said something when it started the watch: $out"
  [ "$(merges_runs | grep -c '')" = 1 ] || fail "did not start the watch once: $(merges_runs) $(hc_calls)"
  [ "$(hc_run_opts)" = "$(merges_run_want | jq -c '.[:index("--")]')" ] || fail "did not start the watch as it should: $(hc_run_opts)"
  [ "$(hc_run_argv)" = "$(merges_run_want | jq -c '.[(index("--") + 1):]')" ] ||
    fail "the watch does not run task merges: $(hc_run_argv)"

  hc_forget
  : > "$TMP/hc-live-ocnus-merges"
  out=$("$E" task merges --wake 2>&1) || fail "exited non-zero with a watch running: $out"
  [ -z "$out" ] || fail "said something with a watch running: $out"
  hc_calls | grep -q -- '^run .*--name ocnus-merges' || fail "did not ask hc for the watch by its name: $(hc_calls)"
  [ -z "$(merges_runs)" ] || fail "started a second watch: $(merges_runs)"

  rm -f "$TMP/hc-live-ocnus-merges"
  hc_forget
  : > "$TMP/core-stopped"
  out=$("$E" task merges --wake 2>&1) || fail "exited non-zero with herdr-core stopped: $out"
  [ -z "$out" ] || fail "said something with herdr-core stopped: $out"
  [ -z "$(merges_runs)" ] || fail "started the watch with herdr-core stopped: $(merges_runs)"
  ! hc_calls | grep -q '^server start' || fail "started herdr-core: $(hc_calls)"

  out=$("$E" task merges --wake --once 2>&1) && fail "took --once after --wake: $out"
  case $out in *'usage: ocnus task merges [--once | --wake]'*) ;; *) fail "did not give the usage: $out" ;; esac
}

# With the agent idle in its tab, the merge is recorded and the task
# finished, without a turn from the agent: ocnus's watch is the only one,
# so a process that still runs `ocnus task watch demo abc-1`, as an
# agent started before this change may, keeps nothing from it. With the
# Herdr app closed or open, the agent is ended with /exit, the task removed
# and its tab closed. Before this change, such a card was left to the
# agent's own watch.
task_merges_records_a_merge_with_an_idle_agent() {
  merges_demo api web
  local herdr what
  for herdr in stopped running; do
    what="Herdr $herdr"
    merges_reset
    rm -f "$TMP/hc-ls.json" "$TMP"/hc-get-t1*.json
    herdr_tabs 1:t5
    core_terminals abc-1-x:t1; hc_term t1 idle; close_term t1 shell after-send; herdr_tabs abc-1-x:t1
    herdr_as "$herdr"; app_in_hc_log; : > "$TMP/herdr-calls.log"
    stub_ps 'sleep 60' '/bin/bash /Users/a/.local/bin/ocnus task watch demo abc-1'
    both_merged
    merges --once
    [ "$MERGES_CODE" = 0 ] || fail "$what: exited $MERGES_CODE: $MERGES_OUT"
    [ "$(gh_count)" = 1 ] || fail "$what: did not ask GitHub once: $(gh_calls)"
    merge_recorded_once "$what"
    task_finished "$what"
    [ -n "$(hc_line_of '^send t1 /exit$')" ] || fail "$what: did not end the idle agent with /exit: $(hc_calls)"
    case $MERGES_OUT in
      *'no agent is watching'*) fail "$what: still says no agent is watching: $MERGES_OUT" ;;
    esac
  done
  case $(store_q "select summary from handoffs where card = 'ABC-1' and next = 'merged'") in
    *'no agent was watching'*) fail "the merge still says no agent was watching: $(store_q "select summary from handoffs where next = 'merged'")" ;;
  esac
}

# An agent that works, waits on a person or hit an error is left to go on;
# so is a program in the tab that reports no status. Once its turn has ended,
# the merge is recorded.
task_merges_leaves_a_busy_agent() {
  merges_demo api web
  herdr_as stopped
  core_terminals abc-1-x:t1
  local before state
  before=$(abc1_rows)
  for state in working blocked error none; do
    merges_reset
    hc_term t1 "$state" permission
    both_merged
    merges --once
    [ "$MERGES_CODE" = 0 ] || fail "with the agent $state, exited $MERGES_CODE: $MERGES_OUT"
    nothing_recorded "with the agent $state" "$before"
  done
  merges_reset
  hc_term t1 done
  both_merged
  merges --once
  merge_recorded_once 'once the turn has ended'
}

# The human's answer that they have merged, as the agent records it once told
# in the tab, before it asks again.
AGENT_ANSWER='step: pr
status: answered
answer: merged, says the human'

# An agent that has recorded the human's answer itself keeps it: the card's
# latest row is no longer the question, so the watch records nothing. That
# holds when the agent records it while the watch is asking GitHub, after
# the watch has read the store: the log holds the agent's answer alone.
task_merges_leaves_a_card_the_agent_has_answered_for() {
  merges_demo api web
  herdr_as stopped
  local before
  printf '%s\n' "$AGENT_ANSWER" | "$E" task handoff demo ABC-1 >/dev/null || fail "could not record the agent's answer"
  before=$(abc1_rows)
  both_merged
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "exited $MERGES_CODE: $MERGES_OUT"
  nothing_recorded 'after the agent answered' "$before"
  [ "$(gh_count)" = 0 ] || fail "asked GitHub about a card that waits on nothing: $(gh_calls)"
  # The agent answers while GitHub is asked about the pull requests.
  store_q "delete from handoffs where card = 'ABC-1' and status = 'answered'" >/dev/null
  merges_reset
  mv "$TMP/bin/gh" "$TMP/bin/gh-stub"
  cat > "$TMP/bin/gh" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$AGENT_ANSWER" | "$E" task handoff demo ABC-1 >/dev/null
exec "$TMP/bin/gh-stub" "\$@"
EOF
  chmod +x "$TMP/bin/gh"
  both_merged
  AGENT_ANSWER=$AGENT_ANSWER merges --once
  [ "$MERGES_CODE" = 0 ] || fail "with the agent answering meanwhile, exited $MERGES_CODE: $MERGES_OUT"
  [ "$(gh_calls)" = 'graphql acme/api:feat/abc-1-x acme/web:feat/abc-1-x' ] ||
    fail "did not ask GitHub about both pull requests in one call: $(gh_calls)"
  [ "$(abc1_rows)" = "$before" ] || fail "recorded more than the agent's answer: $(abc1_rows)"
  [ -z "$(changes_sent)" ] || fail "asked Linear to change the card: $(changes_sent)"
}

# Until every pull request has merged, nothing is recorded and nothing is
# pushed: one still open, one closed without merging, one in conflict, or
# one GitHub could not be asked about.
task_merges_records_nothing_until_every_pull_request_has_merged() {
  merges_demo api web
  herdr_as stopped
  local before origin web
  before=$(abc1_rows)
  origin=$(git -C "$API" ls-remote origin)
  for web in "$(pr_answer OPEN "$WEB_PR" 600)" "$(pr_answer CLOSED "$WEB_PR" 600)" \
    "$(pr_answer OPEN "$WEB_PR" 600 CONFLICTING)" fails; do
    merges_reset
    gh_answers api "$(pr_answer MERGED "$API_PR" 600)"
    if [ "$web" = fails ]; then gh_fails_at web 1; else gh_answers web "$web"; fi
    merges --once
    [ "$MERGES_CODE" = 0 ] || fail "with web $web, exited $MERGES_CODE: $MERGES_OUT"
    nothing_recorded "with web $web" "$before"
  done
  [ "$(git -C "$API" ls-remote origin)" = "$origin" ] || fail "changed what origin has: $(git -C "$API" ls-remote origin)"
  [ -z "$(git -C "$T/abc-1-x/api" status --porcelain)" ] || fail "changed the worktree"
}

# A card that cannot be checked is passed over, and the others are still
# checked: a card with no task on this machine, and one in a space that has
# gone.
task_merges_passes_over_a_card_it_cannot_check() {
  merges_demo api web
  herdr_as stopped
  store_q "insert into handoffs (at, space, card, step, status, question, options) values
    (strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-1 day'), 'demo', 'ABC-7', 'pr', 'needs-human', 'Merge it.', 'merged'),
    (strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-1 day'), 'gone', 'ABC-1', 'pr', 'needs-human', 'Merge it.', 'merged');" >/dev/null
  both_merged
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "exited $MERGES_CODE: $MERGES_OUT"
  merge_recorded_once 'beside cards it cannot check'
  [ "$(store_q "select count(*) from handoffs where card = 'ABC-7' or space = 'gone'")" = 2 ] ||
    fail "recorded something for a card it could not check: $(store_q 'select * from handoffs')"
}

# A card that was waiting on its merge before ocnus's watch was there,
# whose agent has gone: nothing ever woke a watch for it. `ocnus update`,
# which follows a change to ocnus, wakes the watch, and the watch it
# starts records the merge.
task_merges_covers_a_card_from_before_this_change() {
  merges_demo api web
  herdr_as stopped
  both_merged
  hc_forget
  local out cmd=() arg
  out=$("$E" update --no-pull 2>&1) || fail "update exited non-zero: $out"
  [ "$(merges_runs)" = "$(merges_run_want)" ] || fail "update did not wake the watch once: $(merges_runs)"
  # What update started, run as herdr-core would run it.
  while IFS= read -r arg; do cmd+=("$arg"); done < <(hc_run_argv | jq -r '.[]')
  out=$("${cmd[@]}" 2>&1) || fail "the watch exited non-zero: $out"
  merge_recorded_once 'woken by update'
  [ "$(sleeps)" = 60 ] || fail "slept '$(sleeps)', not once before the pass that found no card waiting"
}

# A card that waits on its merge, recorded with no hc to wake a watch.
card_waits() {
  local hc=$TMP/bin/hc
  [ ! -e "$hc" ] || mv "$hc" "$hc.away"
  printf '%s\n' "$PR_WAITS" | "$E" task handoff demo ABC-9 >/dev/null || fail "could not record ABC-9's question"
  [ ! -e "$hc.away" ] || mv "$hc.away" "$hc"
  hc_forget
}

# With a card waiting on its merge, starting an agent wakes the watch too,
# as it wakes the host recorder.
task_new_start_and_build_wake_the_merges_watch() {
  task_demo api
  card_waits
  "$E" task start demo ABC-1 >/dev/null 2>"$TMP/err" || fail "task start exited non-zero: $(cat "$TMP/err")"
  [ "$(merges_runs)" = "$(merges_run_want)" ] || fail "task start did not wake the watch once: $(merges_runs)"
  hc_forget
  stub claude
  "$E" install >/dev/null
  "$E" task new demo ABC-2 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero: $(cat "$TMP/err")"
  [ "$(merges_runs)" = "$(merges_run_want)" ] || fail "task new did not wake the watch once: $(merges_runs)"
  hc_forget
  agent_stub claude
  (cd "$T/abc-1-x/api" && "$E" task build demo ABC-1) || fail "task build exited non-zero"
  agent_ran || fail "the agent did not start"
  [ "$(merges_runs)" = "$(merges_run_want)" ] || fail "task build did not wake the watch once: $(merges_runs)"
}

# Once the merge is recorded, `task new` starts the card again, and the
# blocks of that run are recorded.
task_new_starts_a_new_run_after_the_merge() {
  merges_demo api web
  herdr_as stopped
  both_merged
  merges --once
  merge_recorded_once 'before task new'
  stub claude
  "$E" install >/dev/null
  "$E" task new demo ABC-1 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero: $(cat "$TMP/err")"
  start_logged ABC-1 || fail "the new run was not recorded: $("$E" task log demo ABC-1 2>&1)"
  printf 'step: define\nstatus: done\nnext: plan\nsummary: Set the type.\n' | "$E" task handoff demo ABC-1 >/dev/null ||
    fail "refused a block of the new run"
}

# --- tasks: ocnus's watch asks GitHub once a pass -----------------------

API9=https://github.com/acme/api/pull/9
WEB10=https://github.com/acme/web/pull/10

# The card $2, in the space $1, waits on its merge: its agent asked the human
# to merge its pull requests ten minutes ago, its latest hand-off.
#   merge_asked <space> <card>
merge_asked() {
  store_q "insert into handoffs (at, space, card, step, status, question, options)
    values (strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-10 minutes'), '$1', '$2', 'pr', 'needs-human',
      'Merge them.', 'merged | stop here');" >/dev/null
}
# The card $2, in the space $1, waits on its merge, with a task in the folder
# $3 of the space's tasks: a worktree of each repo named after it, made under
# $HOME/Dev, on the branch feat/$3, as `task start` makes it.
#   card_waits_in <space> <card> <the task's folder> <repo>...
card_waits_in() {
  local space=$1 card=$2 folder=$3 r
  shift 3
  for r in "$@"; do
    git -C "$HOME/Dev/$r" worktree add -q --no-track -b "feat/$folder" "$P/$space/tasks/$folder/$r" main ||
      fail "could not make $card's worktree of $r"
  done
  merge_asked "$space" "$card"
}
# Fail unless the last pass left, in the file of the card $2 of the space $1,
# what it saw: $3. $4 says what the case is.
card_saw() {
  local at what
  { read -r at what < "$HOME/.config/ocnus/merges/$1/$2"; } 2>/dev/null ||
    { fail "$4: left no file for $2 in $1: $MERGES_OUT"; return; }
  [ "$what" = "$3" ] || fail "$4: $2's file says '$what', not '$3': $MERGES_OUT"
}

# A pass asks GitHub about the pull requests of every card that waits on its
# merge in one call, however many cards wait, in however many spaces and
# repos: ABC-1 in demo, on api and web, ABC-2 in demo, on api, and ABC-3 in
# the space other, on web. The call names each worktree's repo and branch,
# GitHub answers each for its own branch, and each card's file says what it
# saw of its own. The next pass makes one call again. Before this change, a
# pass asked once for each worktree: four calls.
task_merges_asks_github_once_a_pass() {
  merges_demo api web
  herdr_as stopped
  "$E" space new other >/dev/null || fail "could not make the space other"
  "$E" space add other "$HOME/Dev/web" >/dev/null || fail "could not add web to other"
  card_waits_in demo ABC-2 abc-2-y api
  card_waits_in other ABC-3 abc-3-z web
  gh_answers api "$(pr_all "$(pr_on feat/abc-1-x "$(pr_answer OPEN "$API_PR" 600)")" \
    "$(pr_on feat/abc-2-y "$(pr_answer OPEN "$API9" 600 CONFLICTING)")")"
  gh_answers web "$(pr_all "$(pr_on feat/abc-1-x "$(pr_answer OPEN "$WEB_PR" 600)")" \
    "$(pr_on feat/abc-3-z "$(pr_answer CLOSED "$WEB10" 600)")")"
  stub_sleep_ends_at 2
  merges
  [ "$MERGES_CODE" = 0 ] || fail "exited $MERGES_CODE: $MERGES_OUT"
  [ "$(sleeps)" = '60 60' ] || fail "did not make two passes: slept '$(sleeps)'"
  local call='graphql acme/api:feat/abc-1-x acme/web:feat/abc-1-x acme/api:feat/abc-2-y acme/web:feat/abc-3-z'
  [ "$(gh_calls)" = "$call
$call" ] || fail "did not ask GitHub about every card's branches in one call a pass: $(gh_calls)"
  card_saw demo ABC-1 open 'ABC-1, open in both repos'
  card_saw demo ABC-2 "conflict $API9" 'ABC-2, in conflict'
  card_saw other ABC-3 "closed $WEB10" 'ABC-3, closed'
}

# Of a branch's pull requests, only the newest counts:
# one closed before another was opened is over, whichever GitHub lists
# first. An open one whose mergeable GitHub has not worked out yet, UNKNOWN,
# is open. A closed one is closed, though GitHub says it conflicts, and it
# comes before one in conflict in the other repo, in either repo.
task_merges_reads_each_branchs_newest_pull_request() {
  merges_demo api web
  herdr_as stopped
  local old=${API_PR%/*}/3
  gh_answers api "$(jq -cn --arg old "$old" --arg new "$API_PR" \
    '[{url: $old, state: "CLOSED", mergeable: "MERGEABLE", createdAt: "2026-01-01T00:00:00Z"},
      {url: $new, state: "OPEN", mergeable: "UNKNOWN", createdAt: "2026-01-02T00:00:00Z"}]')"
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "exited $MERGES_CODE: $MERGES_OUT"
  abc1_saw open 'an old one closed, the newest open with UNKNOWN, none in web'
  merges_reset
  gh_answers api "$(pr_answer CLOSED "$API_PR" 600 CONFLICTING)"
  gh_answers web "$(pr_answer OPEN "$WEB_PR" 600 CONFLICTING)"
  merges --once
  abc1_saw "closed $API_PR" 'api closed and said to conflict, web in conflict'
  merges_reset
  gh_answers api "$(pr_answer OPEN "$API_PR" 600 CONFLICTING)"
  gh_answers web "$(pr_answer CLOSED "$WEB_PR" 600)"
  merges --once
  abc1_saw "closed $WEB_PR" 'api in conflict, web closed'
  merges_reset
  gh_answers api "$(jq -cn --arg old "$old" --arg new "$API_PR" \
    '[{url: $new, state: "MERGED", mergeable: "UNKNOWN", createdAt: "2026-01-02T00:00:00Z"},
      {url: $old, state: "OPEN", mergeable: "CONFLICTING", createdAt: "2026-01-01T00:00:00Z"}]')"
  gh_answers web "$(pr_answer MERGED "$WEB_PR" 600)"
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "with the newest merged, exited $MERGES_CODE: $MERGES_OUT"
  merge_recorded_once 'the newest merged, listed before an older one in conflict'
}

# A repo that GitHub answers with an error, such as one it cannot find, and
# a worktree whose origin is not on GitHub, fail only their own card, which
# records nothing, though its other pull requests have merged; the other
# cards are answered from the same call. Here ABC-1 is on api and web, ABC-2
# on api, and ABC-3 on ops, whose origin is on this machine. A call refused
# as a whole, with gh signed out or its token refused, fails every card it
# asked about, with gh's words, and the watch says to sign in.
task_merges_marks_only_the_card_github_could_not_answer() {
  merges_demo api web
  herdr_as stopped
  make_git_repo "$HOME/Dev/ops"
  "$E" space add demo "$HOME/Dev/ops" >/dev/null || fail "could not add ops to demo"
  card_waits_in demo ABC-2 abc-2-y api
  card_waits_in demo ABC-3 abc-3-z ops
  local before not_github how
  before=$(abc1_rows)
  not_github="failed ops: its origin, $HOME/Dev/ops.origin.git, is not on GitHub"
  gh_answers api "$(pr_all "$(pr_on feat/abc-1-x "$(pr_answer MERGED "$API_PR" 600)")" \
    "$(pr_on feat/abc-2-y "$(pr_answer OPEN "$API9" 600)")")"
  gh_no_repo_at web 1
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "with web not found, exited $MERGES_CODE: $MERGES_OUT"
  [ "$(gh_calls)" = 'graphql acme/api:feat/abc-1-x acme/web:feat/abc-1-x acme/api:feat/abc-2-y' ] ||
    fail "did not ask GitHub about the cards on GitHub in one call: $(gh_calls)"
  abc1_saw "failed web: Could not resolve to a Repository with the name 'acme/web'." 'web not found'
  nothing_recorded 'web not found' "$before"
  card_saw demo ABC-2 open 'web not found'
  card_saw demo ABC-3 "$not_github" 'web not found'
  for how in signed_out refused; do
    merges_reset
    gh_answers api "$(pr_answer MERGED "$API_PR" 600)"
    gh_answers web "$(pr_answer MERGED "$WEB_PR" 600)"
    "gh_${how}_at" web 1
    merges --once
    [ "$MERGES_CODE" = 0 ] || fail "gh $how: exited $MERGES_CODE: $MERGES_OUT"
    [ "$(gh_count)" = 1 ] || fail "gh $how: asked GitHub $(gh_count) times, not once: $(gh_calls)"
    nothing_recorded "gh $how" "$before"
    case $how in
      signed_out) abc1_saw 'failed api: To get started with GitHub CLI, please run:  gh auth login' "gh $how"
        card_saw demo ABC-2 'failed api: To get started with GitHub CLI, please run:  gh auth login' "gh $how" ;;
      refused) abc1_saw 'failed api: HTTP 401: Bad credentials (https://api.github.com/graphql)' "gh $how"
        card_saw demo ABC-2 'failed api: HTTP 401: Bad credentials (https://api.github.com/graphql)' "gh $how" ;;
    esac
    card_saw demo ABC-3 "$not_github" "gh $how"
    case $MERGES_OUT in
      *'gh needs signing in'*'gh auth login'*) ;;
      *) fail "gh $how: did not say gh needs signing in, with gh auth login: $MERGES_OUT" ;;
    esac
  done
}

# More than 100 worktrees are asked about in calls of 100: ABC-1's 2 and
# ABC-2's 99, in two calls, the first of 100 and the second of 1. Each card
# is answered from its own, though ABC-2's are in both calls.
task_merges_asks_about_100_worktrees_a_call() {
  merges_demo api web
  herdr_as stopped
  local n
  for ((n = 1; n <= 99; n++)); do
    git -C "$HOME/Dev/api" worktree add -q --no-track -b "feat/abc-2-y-$n" "$T/abc-2-y/api-$n" main ||
      fail "could not make ABC-2's worktree $n"
  done
  merge_asked demo ABC-2
  gh_answers api "$(pr_all "$(pr_answer OPEN "$API_PR" 600)" \
    "$(pr_on feat/abc-2-y-99 "$(pr_answer CLOSED "$API9" 60)")")"
  gh_answers web "$(pr_answer OPEN "$WEB_PR" 600)"
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "exited $MERGES_CODE: $MERGES_OUT"
  [ "$(gh_count)" = 2 ] || fail "asked GitHub $(gh_count) times about 101 worktrees, not twice: $(gh_calls)"
  [ "$(gh_calls | awk '{ print NF - 1 }' | tr '\n' ' ')" = '100 1 ' ] ||
    fail "did not ask about 100 worktrees, then 1: $(gh_calls | awk '{ print NF - 1 }' | tr '\n' ' ')"
  [ "$(gh_calls | tail -n 1)" = 'graphql acme/api:feat/abc-2-y-99' ] || fail "the second call is not for the last worktree: $(gh_calls | tail -n 1)"
  abc1_saw open 'ABC-1, in the first call'
  card_saw demo ABC-2 "closed $API9" 'ABC-2, its last in the second call'
}

# --- tasks: ocnus's watch wakes the agent -------------------------------

# What ocnus's watch tells ABC-1's agent when its pull request in api is
# in conflict with its default branch, or was closed without merging: what
# was seen, and what to do as sdlc-pr says, with no watch to start.
WAKE_CONFLICT="ocnus-merges: $API_PR is in conflict with its default branch. Bring it up to date, as sdlc-pr says."
WAKE_CLOSED="ocnus-merges: $API_PR was closed without merging. Ask the human whether to stop, as sdlc-pr says."

# GitHub answers that api's pull request is in the state $1: CONFLICTING, or
# OPEN, CLOSED or MERGED. web's is open.
api_is() {
  if [ "$1" = CONFLICTING ]; then
    gh_answers api "$(pr_answer OPEN "$API_PR" 600 CONFLICTING)"
  else
    gh_answers api "$(pr_answer "$1" "$API_PR" 600)"
  fi
  gh_answers web "$(pr_answer OPEN "$WEB_PR" 600)"
}
# ABC-1's agent in its task's tab, in t1, with its status $1 as hc_term takes
# it, or exited, with the tab's own shell in the foreground, for shell.
agent_in_tab() {
  core_terminals abc-1-x:t1
  case $1 in
    shell) hc_term t1 none '' shell ;;
    *) hc_term t1 "$1" ;;
  esac
}
# What was sent to a terminal, as hc logs it, a line each.
sends() { grep '^send ' "$TMP/hc-calls.log" 2>/dev/null || true; }
# Where ocnus's watch notes what it woke ABC-1's agent for.
abc1_woke() { printf '%s' "$HOME/.config/ocnus/merges/demo/ABC-1.woke"; }
# Forget what the watch woke the agent for, for a case that starts again.
forget_wakes() { rm -rf "$HOME/.config/ocnus/merges"; }
# One pass of the watch after merges_reset, with api's pull request in the
# state $1, as api_is takes it.
wake_pass() {
  merges_reset
  api_is "$1"
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "with api $1, exited $MERGES_CODE: $MERGES_OUT"
}
# Put ABC-1's rows back to the first time it asked the human to merge.
abc1_back() {
  store_q "delete from handoffs where card = 'ABC-1' and id > (select min(id) from handoffs
    where card = 'ABC-1' and step = 'pr' and status = 'needs-human');" >/dev/null
}
# Record a block for ABC-1, given a line each.
abc1_block() { printf '%s\n' "$@" | "$E" task handoff demo ABC-1 >/dev/null || fail "could not record: $*"; }

# A pull request in conflict with its default branch, or closed without
# merging: an agent idle in the task's tab, or whose turn is done, is told
# what was seen and to bring it up to date, or to ask the human whether to
# stop, with the Herdr app open or closed. The message starts no watch: it
# names no `task watch`. Nothing is recorded or pushed. Before ocnus's
# watch it sat there until the human looked.
task_merges_wakes_an_idle_agent() {
  merges_demo api web
  local before origin herdr state api want what
  before=$(abc1_rows)
  origin=$(git -C "$API" ls-remote origin)
  herdr_tabs abc-1-x:t1
  for herdr in stopped running; do
    herdr_as "$herdr"
    for state in idle done; do
      for api in CONFLICTING CLOSED; do
        what="Herdr $herdr, agent $state, api $api"
        forget_wakes
        agent_in_tab "$state"
        wake_pass "$api"
        want=$WAKE_CONFLICT
        [ "$api" = CONFLICTING ] || want=$WAKE_CLOSED
        [ "$(sends)" = "send t1 $want" ] || fail "$what: did not tell the agent once: $(sends) $MERGES_OUT"
        case $(sends) in *'task watch'*) fail "$what: the message names task watch: $(sends)" ;; esac
        nothing_recorded "$what" "$before"
      done
    done
  done
  case $WAKE_CONFLICT in *'Bring it up to date'*) ;; *) fail "the message for a conflict does not say to bring it up to date" ;; esac
  case $WAKE_CLOSED in *'Ask the human whether to stop'*) ;; *) fail "the message for a closed one does not say to ask the human whether to stop" ;; esac
  [ "$(git -C "$API" ls-remote origin)" = "$origin" ] || fail "changed what origin has: $(git -C "$API" ls-remote origin)"
  [ -z "$(git -C "$T/abc-1-x/api" status --porcelain)" ] || fail "changed the worktree"
}

# An agent that has exited, with the tab's own shell in the foreground, is
# started again there: the shell is given `ocnus task build demo ABC-1
# --continue` and the message, quoted, so that the shell reads it back as
# one word. Nothing is recorded or pushed.
task_merges_starts_an_exited_agent_again() {
  merges_demo api web
  herdr_as stopped
  local before origin api want sent got
  before=$(abc1_rows)
  origin=$(git -C "$API" ls-remote origin)
  for api in CONFLICTING CLOSED; do
    forget_wakes
    agent_in_tab shell
    wake_pass "$api"
    want=$WAKE_CONFLICT
    [ "$api" = CONFLICTING ] || want=$WAKE_CLOSED
    sent=$(sends)
    case $sent in
      "send t1 ocnus task build demo ABC-1 --continue '"*) ;;
      *) fail "with api $api, did not start the agent again with task build --continue: $sent $MERGES_OUT"; continue ;;
    esac
    # What the shell runs, word by word.
    got=$(ocnus() { printf '%s\n' "$@"; }; eval "${sent#send t1 }")
    [ "$got" = "$(printf '%s\n' task build demo ABC-1 --continue "$want")" ] ||
      fail "with api $api, the shell would run another command: $got"
    nothing_recorded "with api $api" "$before"
  done
  [ "$(git -C "$API" ls-remote origin)" = "$origin" ] || fail "changed what origin has: $(git -C "$API" ls-remote origin)"
}

# The agent is woken once for each conflict or closed pull request: later
# passes that see it still so send nothing. Once GitHub shows the pull
# request in another state, a new conflict wakes the agent again, and so does
# a closed one after a conflict. A pull request closed without merging, after
# it was open, wakes it once too, to ask the human whether to stop. A process
# that still runs `ocnus task watch` for the card, as one started before
# this change may, keeps no wake from it. A card whose agent has recorded
# what it was woken for no longer waits, so what the watch noted for it goes.
task_merges_wakes_the_agent_once_for_each() {
  merges_demo api web
  herdr_as stopped
  agent_in_tab idle
  wake_pass CONFLICTING
  [ "$(sends)" = "send t1 $WAKE_CONFLICT" ] || fail "the first pass did not wake the agent: $(sends) $MERGES_OUT"
  wake_pass CONFLICTING
  [ -z "$(sends)" ] || fail "a second pass with the same conflict woke the agent again: $(sends)"
  wake_pass CONFLICTING
  [ -z "$(sends)" ] || fail "a third pass with the same conflict woke the agent again: $(sends)"
  wake_pass OPEN
  [ -z "$(sends)" ] || fail "woke the agent for an open pull request: $(sends)"
  wake_pass CONFLICTING
  [ "$(sends)" = "send t1 $WAKE_CONFLICT" ] || fail "a new conflict, once it was open, did not wake the agent: $(sends)"
  wake_pass CLOSED
  [ "$(sends)" = "send t1 $WAKE_CLOSED" ] || fail "a closed pull request after a conflict did not wake the agent: $(sends)"
  wake_pass CLOSED
  [ -z "$(sends)" ] || fail "a second pass with it closed woke the agent again: $(sends)"
  # Closed without merging after it was open, with no conflict before.
  forget_wakes
  wake_pass OPEN
  [ -z "$(sends)" ] || fail "woke the agent for an open pull request: $(sends)"
  wake_pass CLOSED
  [ "$(sends)" = "send t1 $WAKE_CLOSED" ] || fail "a pull request closed after it was open did not wake the agent: $(sends) $MERGES_OUT"
  case $(sends) in *'Ask the human whether to stop'*) ;; *) fail "the wake for a closed one does not ask the human whether to stop: $(sends)" ;; esac
  wake_pass CLOSED
  [ -z "$(sends)" ] || fail "a second pass with it closed woke the agent again: $(sends)"
  # A process that runs `task watch` for the card does not stand in the way.
  forget_wakes
  stub_ps 'sleep 60' 'bash /x/cli/ocnus task watch demo ABC-1'
  wake_pass CONFLICTING
  [ "$(sends)" = "send t1 $WAKE_CONFLICT" ] || fail "a task watch in ps kept the agent from being woken: $(sends) $MERGES_OUT"
  [ -e "$(abc1_woke)" ] || fail "noted nothing of the wake"
  # The agent records what it was woken for: the card no longer waits.
  merges_reset
  abc1_block 'step: pr' 'status: answered' "answer: in conflict on GitHub, seen by ocnus's watch, $API_PR"
  merges --once
  [ ! -e "$(abc1_woke)" ] || fail "kept what it woke the agent for once the card no longer waits: $(cat "$(abc1_woke)")"
  [ ! -e "$HOME/.config/ocnus/merges" ] || fail "left the folder: $(ls -R "$HOME/.config/ocnus/merges")"
}

# An agent that works, waits on a person or hit an error is not woken, nor is
# a program in the tab that reports no status, nor a tab that is closed. At
# the next pass, with the agent idle, it is woken.
task_merges_wakes_a_busy_agent_once_its_turn_ends() {
  merges_demo api web
  herdr_as stopped
  local state
  for state in working blocked error none closed; do
    rm -f "$TMP/hc-ls.json" "$TMP/hc-get-t1.json"
    [ "$state" = closed ] || agent_in_tab "$state"
    wake_pass CONFLICTING
    [ -z "$(sends)" ] || fail "woke the agent with it $state: $(sends)"
  done
  agent_in_tab idle
  wake_pass CONFLICTING
  [ "$(sends)" = "send t1 $WAKE_CONFLICT" ] || fail "did not wake the agent once its turn ended: $(sends) $MERGES_OUT"
}

# A send that hc refuses is not noted as a wake, so it is sent again at the
# next pass, and only once taken is the agent left alone.
task_merges_wakes_again_when_hc_refuses_the_send() {
  merges_demo api web
  herdr_as stopped
  agent_in_tab idle
  : > "$TMP/hc-send-fails"
  wake_pass CONFLICTING
  [ "$(sends)" = "send t1 $WAKE_CONFLICT" ] || fail "did not try to wake the agent: $(sends) $MERGES_OUT"
  case $MERGES_OUT in *'could not wake'*) ;; *) fail "did not say it could not wake the agent: $MERGES_OUT" ;; esac
  [ ! -e "$(abc1_woke)" ] || fail "noted a wake hc refused: $(cat "$(abc1_woke)")"
  rm "$TMP/hc-send-fails"
  wake_pass CONFLICTING
  [ "$(sends)" = "send t1 $WAKE_CONFLICT" ] || fail "did not wake the agent at the next pass: $(sends) $MERGES_OUT"
  wake_pass CONFLICTING
  [ -z "$(sends)" ] || fail "woke the agent again once hc took the wake: $(sends)"
}

# An agent that has seen the pull request so itself, since the card's latest
# hand-off of another step, is not woken for it: it recorded the closed one
# and is asking the human whether to stop, or recorded the conflict and it
# cannot be settled without the human, as when ocnus's watch woke it, or
# as an agent recorded it before this change, when its own watch saw it.
# One it saw before the review step checked its work again is over: a
# conflict now is a new one. So is an answer that names another pull
# request.
task_merges_wakes_no_agent_that_saw_it_itself() {
  merges_demo api web
  herdr_as stopped
  agent_in_tab idle
  abc1_block 'step: pr' 'status: answered' "answer: closed on GitHub, $API_PR"
  abc1_block 'step: pr' 'status: needs-human' "question: $API_PR was closed. Stop here?" 'options: stop here | keep it'
  wake_pass CLOSED
  [ -z "$(sends)" ] || fail "woke the agent for a closed one it is asking about: $(sends)"
  # The human answers, and the agent asks again: it still knows.
  abc1_block 'step: pr' 'status: answered' 'answer: wait'
  abc1_block 'step: pr' 'status: needs-human' 'question: Tell me once it is reopened.' 'options: reopened | stop here'
  wake_pass CLOSED
  [ -z "$(sends)" ] || fail "woke the agent for a closed one it asked about before: $(sends)"
  abc1_back
  abc1_block 'step: pr' 'status: answered' "answer: in conflict on GitHub, seen by ocnus's watch, $API_PR"
  abc1_block 'step: pr' 'status: needs-human' 'question: The conflict cannot be settled. How?' 'options: ours | theirs'
  wake_pass CONFLICTING
  [ -z "$(sends)" ] || fail "woke the agent for a conflict it is asking about: $(sends)"
  abc1_back
  abc1_block 'step: pr' 'status: answered' "answer: in conflict on GitHub, $API_PR"
  abc1_block 'step: review' 'status: done' 'next: pr' 'summary: Checked the merge.'
  abc1_block 'step: pr' 'status: needs-human' "question: Merge $API_PR." 'options: merged | stop here'
  wake_pass CONFLICTING
  [ "$(sends)" = "send t1 $WAKE_CONFLICT" ] || fail "did not wake the agent for a new conflict: $(sends) $MERGES_OUT"
  abc1_back
  forget_wakes
  abc1_block 'step: pr' 'status: answered' "answer: closed on GitHub, ${API_PR}1"
  abc1_block 'step: pr' 'status: needs-human' "question: ${API_PR}1 was closed. Stop here?" 'options: stop here | keep it'
  wake_pass CLOSED
  [ "$(sends)" = "send t1 $WAKE_CLOSED" ] || fail "an answer for another pull request kept the agent from being woken: $(sends) $MERGES_OUT"
}

# A card that was waiting on its merge before ocnus's watch was there,
# whose agent sits idle, with nothing done to it by hand: `ocnus
# update` wakes ocnus's watch, and its first pass wakes the agent for the
# conflict.
task_merges_wakes_an_agent_from_before_this_change() {
  merges_demo api web
  herdr_as stopped
  agent_in_tab idle
  api_is CONFLICTING
  stub_sleep_ends_at 1
  hc_forget
  local before out cmd=() arg
  before=$(abc1_rows)
  out=$("$E" update --no-pull 2>&1) || fail "update exited non-zero: $out"
  [ "$(merges_runs)" = "$(merges_run_want)" ] || fail "update did not wake the watch once: $(merges_runs)"
  # What update started, run as herdr-core would run it.
  while IFS= read -r arg; do cmd+=("$arg"); done < <(hc_run_argv | jq -r '.[]')
  out=$("${cmd[@]}" 2>&1) || fail "the watch exited non-zero: $out"
  [ "$(sends)" = "send t1 $WAKE_CONFLICT" ] || fail "the watch did not wake the agent: $(sends) $out"
  nothing_recorded 'woken by update' "$before"
}

# --- tasks: what ocnus's watch leaves for task log ----------------------

# Fail unless the last pass left, in ABC-1's file, the time of the pass and
# $1, and in .alive the time it began, both within the last minute. $2 says
# what the case is.
abc1_saw() {
  local dir=$HOME/.config/ocnus/merges at what now
  now=$(date +%s)
  { read -r at what < "$dir/demo/ABC-1"; } 2>/dev/null || { fail "$2: left no file for ABC-1: $MERGES_OUT"; return; }
  [ "$what" = "$1" ] || fail "$2: the file says '$what', not '$1'"
  case $at in '' | *[!0-9]*) fail "$2: the file's time is '$at'" ;; *) [ $((now - at)) -le 60 ] || fail "$2: the file's time is $at, not now" ;; esac
  { read -r at < "$dir/.alive"; } 2>/dev/null || { fail "$2: left no .alive"; return; }
  case $at in '' | *[!0-9]*) fail "$2: .alive's time is '$at'" ;; *) [ $((now - at)) -le 60 ] || fail "$2: .alive's time is $at, not now" ;; esac
}
# Fail unless the last pass left in merges/.gh, for status, the time it
# began, within the last minute, then $1, sign-in or failed, and gh's words,
# $2. $3 says what the case is.
gh_left() {
  local at how words now
  now=$(date +%s)
  { read -r at how words < "$HOME/.config/ocnus/merges/.gh"; } 2>/dev/null || { fail "$3: left no .gh: $MERGES_OUT"; return; }
  [ "$how $words" = "$1 $2" ] || fail "$3: .gh says '$how $words', not '$1 $2'"
  case $at in '' | *[!0-9]*) fail "$3: .gh's time is '$at'" ;; *) [ $((now - at)) -le 60 ] || fail "$3: .gh's time is $at, not now" ;; esac
}
# Fail unless the last pass left no merges/.gh. $1 says what the case is.
no_gh_left() {
  [ ! -e "$HOME/.config/ocnus/merges/.gh" ] || fail "$1: left .gh: $(cat "$HOME/.config/ocnus/merges/.gh")"
}

# Each pass leaves for `task log` the time it began, in merges/.alive, and
# for each card waiting on its merge, in merges/<space>/<card>, the time and
# what it saw: the pull requests closed or in conflict, gh's error when
# GitHub could not be asked about one, open, or none for a card it did not
# check, as one whose task is not on this machine. So with the task's tab
# closed, `task log` names the pull
# request in conflict. A pass whose call to GitHub failed leaves, for
# status, in merges/.gh, the time, whether gh needs signing in, and gh's
# words; the next pass whose call worked removes it. Once no card waits, all
# of them go.
task_merges_leaves_what_it_saw_for_task_log() {
  merges_demo api web
  herdr_as stopped
  local out
  wake_pass CONFLICTING
  abc1_saw "conflict $API_PR" 'in conflict'
  no_gh_left 'in conflict'
  out=$("$E" task log demo 2>&1)
  printf '%s\n' "$out" | grep -Eq '^ABC-1 +acme/api#7 in conflict, no agent running +for ' ||
    fail "task log does not name the pull request in conflict: $out"
  wake_pass CLOSED
  abc1_saw "closed $API_PR" 'closed'
  merges_reset
  gh_fails_at api 1
  gh_answers web "$(pr_answer OPEN "$WEB_PR" 600)"
  merges --once
  abc1_saw 'failed api: error connecting to api.github.com' 'gh failing'
  gh_left failed 'error connecting to api.github.com' 'gh failing'
  merges_reset
  gh_signed_out_at api 1
  merges --once
  abc1_saw 'failed api: To get started with GitHub CLI, please run:  gh auth login' 'gh signed out'
  gh_left sign-in 'To get started with GitHub CLI, please run:  gh auth login' 'gh signed out'
  out=$("$E" task log demo ABC-1 2>&1)
  printf '%s\n' "$out" | tail -n 1 |
    grep -Eq '^    now: nothing watching its pull requests: api: To get started with GitHub CLI, please run:  gh auth login, for ' ||
    fail "task log does not say that nothing is watching them: $out"
  wake_pass OPEN
  abc1_saw open 'open'
  no_gh_left 'the call after gh was signed in again'
  merges_reset
  gh_refused_at api 1
  merges --once
  gh_left sign-in 'HTTP 401: Bad credentials (https://api.github.com/graphql)' 'token refused'
  # The task is not on this machine: GitHub is asked nothing.
  mv "$T/abc-1-x" "$TMP/abc-1-x.away"
  gh_reset
  merges --once
  abc1_saw none 'no task'
  [ "$(gh_count)" = 0 ] || fail "asked GitHub about a card with no task: $(gh_calls)"
  no_gh_left 'a pass that asked GitHub nothing'
  mv "$TMP/abc-1-x.away" "$T/abc-1-x"
  # The card no longer waits.
  merges_reset
  abc1_block 'step: pr' 'status: answered' 'answer: stop here'
  merges --once
  [ ! -e "$HOME/.config/ocnus/merges" ] || fail "left the folder once no card waits: $(ls -AR "$HOME/.config/ocnus/merges")"
}

# The marks of demo's cards at the pr step, as `task log --json` counts them
# for the Step counts section, with a comma between.
pr_marks() { "$E" task log demo --json | jq -r '.counts[] | select(.step == "pr") | .marks | join(",")'; }
# One pass of the watch after merges_reset. api's pull request is open, with
# its mergeable $1 and its checks $2, as pr_answer takes them, and web's is
# open with $3 and $4, or web has no pull request when they are left out.
ready_pass() {
  merges_reset
  gh_answers api "$(pr_answer OPEN "$API_PR" 600 "$1" "$2")"
  [ $# -lt 4 ] || gh_answers web "$(pr_answer OPEN "$WEB_PR" 600 "$3" "$4")"
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "with api $1 $2 and web ${3:-with no pull request} ${4:-}, exited $MERGES_CODE: $MERGES_OUT"
}

# A pass says ready, in the card's file, once every pull request of the card
# is open and ready to merge: GitHub says that each can be merged, MERGEABLE,
# and that its checks passed, SUCCESS, or that it has none, as in a repo with
# no checks. So `task log --json` marks the card ready at the pr step, which
# the Step counts section shows green, while the list still shows it as
# waiting on the human. Nothing is recorded: the card still waits on its
# merge, in one call to GitHub a pass. Before this change the pass said open,
# and GitHub was not asked what the checks came to.
task_merges_says_when_a_card_is_ready_to_merge() {
  merges_demo api web
  herdr_as stopped
  local before out
  before=$(abc1_rows)
  ready_pass MERGEABLE SUCCESS MERGEABLE SUCCESS
  abc1_saw ready 'both passed'
  [ "$(pr_marks)" = ready ] || fail "with both passed, task log marks the card: $(pr_marks)"
  out=$("$E" task log demo 2>&1)
  printf '%s\n' "$out" | grep -Eq '^ABC-1 +waiting on the human +for ' ||
    fail "the list does not show the ready card as waiting on the human: $out"
  nothing_recorded 'both passed' "$before"
  [ "$(gh_calls)" = 'graphql acme/api:feat/abc-1-x acme/web:feat/abc-1-x' ] ||
    fail "did not ask GitHub about both branches in one call: $(gh_calls)"
  ready_pass MERGEABLE SUCCESS MERGEABLE none
  abc1_saw ready 'api passed, web has no checks'
  ready_pass MERGEABLE none MERGEABLE none
  abc1_saw ready 'neither has checks'
  [ "$(pr_marks)" = ready ] || fail "with no checks, task log marks the card: $(pr_marks)"
  ready_pass MERGEABLE SUCCESS
  abc1_saw ready 'api passed, web has no pull request'
  nothing_recorded 'api passed, web has no pull request' "$before"
}

# A pass says open, as before, while a pull request of the card is open and
# not ready to merge: its checks are still running, PENDING or EXPECTED, or
# one failed, FAILURE or ERROR; GitHub has not yet said whether it can merge,
# UNKNOWN; or another pull request of the card has merged already. `task log
# --json` marks such a card needs-human. One in conflict is conflict, though
# its checks passed. A pull request whose checks GitHub will not give, as
# when gh's token may not read them, is open too: never ready, with nothing
# counted as failed. Nothing is recorded for any of them, and the merge of a
# card whose pull requests were ready is recorded as before, once they
# merge, whether or not their checks can be read.
task_merges_says_open_until_every_pull_request_is_ready() {
  merges_demo api web
  herdr_as stopped
  local before checks
  before=$(abc1_rows)
  for checks in PENDING EXPECTED FAILURE ERROR; do
    ready_pass MERGEABLE SUCCESS MERGEABLE "$checks"
    abc1_saw open "web's checks $checks"
    [ "$(pr_marks)" = needs-human ] || fail "with web's checks $checks, task log marks the card: $(pr_marks)"
    ready_pass MERGEABLE "$checks"
    abc1_saw open "api's checks $checks, web has no pull request"
  done
  ready_pass UNKNOWN SUCCESS MERGEABLE SUCCESS
  abc1_saw open 'api not yet known to merge'
  ready_pass MERGEABLE SUCCESS UNKNOWN none
  abc1_saw open 'web not yet known to merge, with no checks'
  ready_pass CONFLICTING SUCCESS MERGEABLE SUCCESS
  abc1_saw "conflict $API_PR" 'api in conflict, its checks passed'
  [ "$(pr_marks)" = stuck ] || fail "with api in conflict and no agent running, task log marks the card: $(pr_marks)"
  # GitHub will not say what api's checks came to.
  ready_pass MERGEABLE forbidden MERGEABLE SUCCESS
  abc1_saw open "api's checks cannot be read"
  no_gh_left "api's checks cannot be read"
  [ "$(pr_marks)" = needs-human ] || fail "with api's checks not readable, task log marks the card: $(pr_marks)"
  nothing_recorded "api's checks cannot be read" "$before"
  # One has merged and the other is ready: the card still waits, not ready.
  merges_reset
  gh_answers api "$(pr_answer MERGED "$API_PR" 600 MERGEABLE SUCCESS)"
  gh_answers web "$(pr_answer OPEN "$WEB_PR" 600 MERGEABLE SUCCESS)"
  merges --once
  abc1_saw open 'api merged, web ready'
  [ "$(pr_marks)" = needs-human ] || fail "with api merged and web ready, task log marks the card: $(pr_marks)"
  nothing_recorded 'api merged, web ready' "$before"
  # Ready, then merged.
  ready_pass MERGEABLE SUCCESS MERGEABLE SUCCESS
  abc1_saw ready 'both ready'
  nothing_recorded 'both ready' "$before"
  merges_reset
  gh_answers api "$(pr_answer MERGED "$API_PR" 600 MERGEABLE forbidden)"
  gh_answers web "$(pr_answer MERGED "$WEB_PR" 600)"
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "with both merged, exited $MERGES_CODE: $MERGES_OUT"
  merge_recorded_once "ready, then merged, api's checks not readable"
}

# --- tasks: ocnus's watch starts the cards a merge frees ----------------

# ABC-1's task on api, in the space demo, whose team is ABC, with its pull
# request merged on GitHub and its tab closed. The watch's catch-up has just
# run, so a pass asks Linear only what recording the merge asks: the move of
# ABC-1 to Done, which Linear answers, then the answers given, the first to
# the chain's question about the cards ABC-1 blocks.
chain_demo() {
  merges_demo api
  "$E" space team demo ABC >/dev/null || fail "could not set demo's team"
  chain_answers "$@"
}
# What a pass finds: ABC-1's pull request merged, a catch-up that has just
# run, and Linear's answers, as chain_demo gives them.
chain_answers() {
  ready_ran 0
  gh_answers api "$(pr_answer MERGED "$API_PR" 600)"
  linear_answers "$(move_answer ABC-1 'In Review')" "$(moved_answer Done)" "$@"
}
# Forget what the last pass recorded and asked, as merges_reset does, for
# another pass in the same case, with the answers given.
chain_again() {
  merges_reset
  chain_answers "$@"
}
# What Linear answers a `task start` of the card $1, titled $2, of the type
# feat, in Todo: the card, blocked by the cards $3, given with their statuses
# as blocked_card_answer takes them, with $4 the card it was sliced from,
# blocked by the cards $5; then the question and the answer of its move to In
# Progress. They are added to STARTS, an answer each.
STARTS=()
start_answers() {
  STARTS+=("$(blocked_card_answer "$1" "$2" feat Todo "${3:-}" "${4:-}" "${5:-}")"
    "$(move_answer "$1" Todo)" "$(moved_answer 'In Progress')")
}
# The flags of ABC-1's merge, which `task log` shows under it.
merged_flags() { store_q "select coalesce(flags, '') from handoffs where card = 'ABC-1' and next = 'merged'"; }
# How many start rows the card $1 has: the rows `task start` records, done
# with build next. The question ocnus's watch asks about a card it could not
# start is no start.
start_rows() { store_q "select count(*) from handoffs where card = '$1' and step = 'start' and status = 'done'"; }
# Every row of the card $1, a line each, oldest first.
rows_of() { store_q "select step || ' ' || status || ' ' || coalesce(next, '') from handoffs where card = '$1' order by id"; }
# Fail if Linear was asked to remove or change a relation between two cards:
# nothing does, whatever the chain finds. $1 says what the case is.
no_relation_changed() {
  [ -z "$(relations_changed)" ] || fail "$1: asked Linear to remove or change a relation: $(relations_changed)"
}
# Fail unless the card $1 was started: its task, $2, has a worktree of the
# repo $5, api when left out, on its branch, in the space $4, demo when left
# out, a tab that runs its build step, and a start row. No relation in Linear
# was removed or changed. $3 says what the case is.
chain_started() {
  local card=$1 task=$2 what=$3 space=${4:-demo} repo=${5:-api} folder
  folder=$P/$space/tasks/$task/$repo
  [ "$(branch_of "$folder" 2>&1)" = "feat/$task" ] ||
    fail "$what: $card has no task on feat/$task in '$space': $(ls "$P/$space/tasks" 2>&1) ${MERGES_OUT:-}"
  grep -qxF "$(start_tab "$task" "$folder" "ocnus task build $space $card")" "$TMP/herdr-calls.log" 2>/dev/null ||
    fail "$what: no tab was opened for $card: $(grep '^do ' "$TMP/herdr-calls.log" 2>&1)"
  [ "$(start_rows "$card")" = 1 ] || fail "$what: $card has $(start_rows "$card") start rows, not one"
  no_relation_changed "$what"
}
# Fail if anything was started for the card $1: a task folder in any space, a
# branch, a tab, a terminal in herdr-core, a start row or a change in Linear;
# or if a relation in Linear was removed or changed. $2 says what the case is.
chain_left() {
  local card=$1 what=$2 low
  low=$(printf '%s' "$card" | tr '[:upper:]' '[:lower:]')
  [ -z "$(find "$P"/*/tasks -maxdepth 1 -name "$low-*" 2>/dev/null)" ] ||
    fail "$what: made a task for $card: $(ls "$P"/*/tasks 2>&1)"
  [ -z "$(git -C "$API" branch --list "*/$low-*")" ] || fail "$what: made a branch for $card: $(git -C "$API" branch --list)"
  ! grep "^do tab\.new " "$TMP/herdr-calls.log" 2>/dev/null | grep -qi "\"$low-" || fail "$what: opened a tab for $card"
  ! grep -qi "task build [a-z]* $card\"" "$TMP/hc-runs.jsonl" 2>/dev/null || fail "$what: started $card in herdr-core"
  [ "$(start_rows "$card")" = 0 ] || fail "$what: recorded a start for $card"
  case $(changes_sent) in *"id-$card\""*) fail "$what: asked Linear to change $card: $(changes_sent)" ;; esac
  no_relation_changed "$what"
}
# Fail unless the flags of ABC-1's merge, and what the watch said, hold $1.
flag_says() {
  case $(merged_flags) in *"$1"*) ;; *) fail "the merge's flags do not say '$1': $(merged_flags)" ;; esac
  case $MERGES_OUT in *"$1"*) ;; *) fail "the watch did not say '$1': $MERGES_OUT" ;; esac
}
# Fail if the flags of ABC-1's merge name the card $1.
flag_leaves_out() {
  case $(merged_flags) in *"$1"*) fail "the merge's flags name $1: $(merged_flags)" ;; esac
}
# One pass of the watch, which records ABC-1's merge, and removes or changes no
# relation in Linear. $1 says what the case is.
chain_pass() {
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "$1: exited $MERGES_CODE: $MERGES_OUT"
  merge_recorded_once "$1"
  [ ! -e "$T/abc-1-x" ] || fail "$1: the merged card's task folder is still there: $(ls -A "$T/abc-1-x" 2>&1)"
  no_relation_changed "$1"
}

# Once ABC-1's merge is recorded and its task finished, the watch asks Linear
# once for the cards ABC-1 was blocking, and starts each one that is ready:
# in Todo, in a team of a space, with a Specification and a Plan, and with
# every card that blocks it, or the card it was sliced from, done. ABC-5, a
# slice of another parent, gets a task, a tab and a start row, and its
# worktree is cut from origin's default branch as it is after the merge, with
# a commit pushed since this machine last fetched. ABC-30, which was sliced,
# starts through ABC-32, the first of its slices, in the order they were
# made, that is not started, done or canceled. A card ABC-1 is only related
# to is not started, though it is ready. The merge's flags name each card
# started, so `task log` shows them. Before this change nothing started them.
task_merges_starts_the_cards_the_merge_frees() {
  local card
  STARTS=()
  start_answers ABC-5 'Next slice' '{"ABC-1":"Done","ABC-3":"Done"}' ABC-200 '{"ABC-2":"Done"}'
  start_answers ABC-32 'Second part' '{"ABC-31":"Done"}' ABC-30 '{"ABC-1":"Done"}'
  chain_demo "$(blocks_answer ABC-1 Done "[$(waiting_card ABC-5 Todo '{"ABC-1":"Done","ABC-3":"Done"}' shown ABC-200 '{"ABC-2":"Done"}'),
    $(waiting_card ABC-30 Todo '{"ABC-1":"Done"}' both '' '' \
      '[["ABC-33","Todo","both",3],["ABC-32","Todo","both",2],["ABC-31","Done","both",1]]')]")" "${STARTS[@]}"
  git clone -q "$API.origin.git" "$TMP/other"
  git -C "$TMP/other" -c user.name=t -c user.email=t@t commit -q --allow-empty -m 'after the merge'
  git -C "$TMP/other" push -q origin main
  [ "$(head_of "$API" origin/main)" != "$(head_of "$TMP/other")" ] || fail "the commit pushed after the merge is fetched already"
  chain_pass 'a merge that frees two cards'
  ! has_branch "$API" feat/abc-1-x || fail "the merged card's branch is still there"
  chain_started ABC-5 abc-5-next-slice 'a slice of another parent'
  [ "$(head_of "$T/abc-5-next-slice/api")" = "$(head_of "$TMP/other")" ] ||
    fail "ABC-5 was not cut from origin's default branch as it is after the merge: $(git -C "$T/abc-5-next-slice/api" log --oneline -n 2 2>&1)"
  chain_started ABC-32 abc-32-second-part 'the first open slice of a sliced card'
  chain_left ABC-30 'a sliced card'
  chain_left ABC-31 'a slice that is done'
  chain_left ABC-33 'a later slice'
  chain_left ABC-998 'a card that is only related'
  [ "$(curl_count)" = 9 ] ||
    fail "asked Linear $(curl_count) times, not 9: two for the move, one for the cards ABC-1 blocks, three for each start: $(curl_calls)"
  [ "$(curl_calls | grep -c 'relatedIssue')" = 1 ] || fail "did not ask once for the cards ABC-1 blocks: $(curl_calls)"
  flag_says 'ABC-5 was started'
  flag_says 'ABC-32 was started, the first open slice of ABC-30'
  [ "$(merged_flags)" = 'ABC-5 was started; ABC-32 was started, the first open slice of ABC-30' ] ||
    fail "the merge's flags are not the two starts, in order: $(merged_flags)"
  for card in ABC-31 ABC-33 ABC-998 ABC-999; do flag_leaves_out "$card"; done
  case $("$E" task log demo ABC-1 2>&1) in
    *"flags: "*"ABC-5 was started"*) ;;
    *) fail "task log does not show what was started: $("$E" task log demo ABC-1 2>&1)" ;;
  esac
}

# The watch starts no card that is not ready, and the merge's flags name each
# one, with why: a card in Backlog, which is not approved; a card with no
# Plan, with no Specification, or with neither, a heading inside a code block
# being the card's text and no section; a card whose team no space lists; and
# a card that a card not done yet still blocks, itself or the card it was
# sliced from, a canceled blocker among them. A card that is started, done or
# canceled already does not wait, so it is not named. Linear is asked nothing
# more than the one question, and a comment on each card another card still
# holds, which the cases after this one look at.
task_merges_names_each_card_it_does_not_start() {
  local card done='{"ABC-1":"Done"}'
  chain_demo "$(blocks_answer ABC-1 Done "[$(waiting_card ABC-5 Backlog "$done"),
    $(waiting_card ABC-6 Todo "$done" spec), $(waiting_card ABC-7 Todo "$done" plan),
    $(waiting_card ABC-8 Todo "$done" none), $(waiting_card ABC-9 Todo "$done" fenced),
    $(waiting_card XYZ-10 Todo "$done"),
    $(waiting_card ABC-11 Todo '{"ABC-1":"Done","ABC-2":"In Progress","ABC-3":"Todo"}'),
    $(waiting_card ABC-12 Todo "$done" both ABC-200 '{"ABC-4":"Canceled"}'),
    $(waiting_card ABC-13 Triage "$done"),
    $(waiting_card ABC-14 'In Progress' "$done"), $(waiting_card ABC-15 Done "$done"),
    $(waiting_card ABC-16 Canceled "$done")]")" "$(comment_answer ABC-11)" "$(comment_answer ABC-12)"
  chain_pass 'cards that are not ready'
  for card in ABC-5 ABC-6 ABC-7 ABC-8 ABC-9 XYZ-10 ABC-11 ABC-12 ABC-13 ABC-14 ABC-15 ABC-16 ABC-998; do
    chain_left "$card" "a card that is not ready, $card"
  done
  flag_says 'ABC-5 was not started: it is in Backlog, so it is not approved yet'
  flag_says 'ABC-6 was not started: it has no Plan'
  flag_says 'ABC-7 was not started: it has no Specification'
  flag_says 'ABC-8 was not started: it has no Specification and no Plan'
  flag_says 'ABC-9 was not started: it has no Specification and no Plan'
  flag_says 'XYZ-10 was not started: its team, XYZ, is in the teams of no space'
  flag_says 'ABC-11 was not started: ABC-2, in In Progress, still blocks it, and ABC-3, in Todo, still blocks it (a comment on it in Linear says so)'
  flag_says 'ABC-12 was not started: ABC-4, in Canceled, still blocks ABC-200, the card it was sliced from (a comment on it in Linear asks you what to do, and task log shows it waiting on you)'
  flag_says 'ABC-13 was not started: it is in Triage, so it is not approved yet'
  for card in ABC-14 ABC-15 ABC-16 ABC-998 ABC-999; do flag_leaves_out "$card"; done
  [ "$(curl_count)" = 5 ] || fail "asked Linear $(curl_count) times, not 5: once for the cards, and a comment on each of two: $(curl_calls)"
  [ "$(comments_sent | cut -f 1 | tr '\n' ' ')" = 'ABC-11 ABC-12 ' ] ||
    fail "did not comment on the two cards another card still holds alone: $(comments_sent)"
  case $("$E" task log demo ABC-1 2>&1) in
    *'ABC-5 was not started: it is in Backlog'*) ;;
    *) fail "task log does not show the cards that were not started: $("$E" task log demo ABC-1 2>&1)" ;;
  esac
}

# A card the merge frees in part, which a card not done yet still blocks,
# itself or the card it was sliced from, gets a comment from the watch in
# Linear: it names each card that still blocks it, and says the watch starts
# it once they are done. The merge's flags say a comment was left. Nothing
# is started and nothing is recorded for the card, since the watch starts it
# by itself, and no relation is removed. A comment Linear does not make is a
# note on the flags, with why, and the merge stays recorded. Before this
# change only the merge's flags named such a card.
task_merges_comments_on_a_card_still_blocked() {
  chain_demo "$(blocks_answer ABC-1 Done "[$(waiting_card ABC-11 Todo '{"ABC-1":"Done","ABC-2":"In Progress"}'),
    $(waiting_card ABC-12 Todo '{"ABC-1":"Done"}' both ABC-200 '{"ABC-3":"Todo"}')]")" \
    "$(comment_answer ABC-11)" "$(comment_answer ABC-12)"
  chain_pass 'cards another card still blocks'
  chain_left ABC-11 'a card another card still blocks'
  chain_left ABC-12 'a card another card still blocks through the card it was sliced from'
  [ "$(comments_sent)" = "ABC-11	ABC-1 has merged, but ocnus's watch did not start ABC-11: ABC-2, in In Progress, still blocks it. ocnus's watch starts ABC-11 once every card that blocks it is done.
ABC-12	ABC-1 has merged, but ocnus's watch did not start ABC-12: ABC-3, in Todo, still blocks ABC-200, the card it was sliced from. ocnus's watch starts ABC-12 once every card that blocks it, or the card it was sliced from, is done." ] ||
    fail "did not comment on each card, naming what still blocks it: $(comments_sent)"
  [ "$(curl_count)" = 5 ] ||
    fail "asked Linear $(curl_count) times, not 5: two for the move, one for the cards ABC-1 blocks, one for each comment: $(curl_calls)"
  [ "$(curl_calls | sed -n 4,5p | grep -c commentCreate)" = 2 ] || fail "the comments were not the last two questions: $(curl_calls)"
  flag_says 'ABC-11 was not started: ABC-2, in In Progress, still blocks it (a comment on it in Linear says so)'
  flag_says 'ABC-12 was not started: ABC-3, in Todo, still blocks ABC-200, the card it was sliced from (a comment on it in Linear says so)'
  [ "$(store_q "select count(*) from handoffs where card in ('ABC-11', 'ABC-12')")" = 0 ] ||
    fail "recorded something for a card the watch starts by itself: $(rows_of ABC-11) $(rows_of ABC-12)"

  # Linear does not make the comment: the key cannot write.
  chain_again "$(blocks_answer ABC-1 Done "[$(waiting_card ABC-11 Todo '{"ABC-1":"Done","ABC-2":"In Progress"}')]")" "$NO_WRITE"
  linear_status_at 4 400
  chain_pass 'a comment Linear does not make'
  flag_says 'ABC-11 was not started: ABC-2, in In Progress, still blocks it (the comment on it in Linear was not made: Linear answered with an error: Invalid scope: `write` required)'
  chain_left ABC-11 'a card whose comment was not made'
  [ "$(store_q "select count(*) from handoffs where card = 'ABC-11'")" = 0 ] || fail "recorded something for ABC-11: $(rows_of ABC-11)"
}

# A card the merge frees in part, which a canceled card blocks, can never
# start by itself, since a canceled card is never done. So the watch asks the
# human what to do about it. A comment on it in Linear names each canceled
# card, says the card cannot start while that relation stays, names each
# card not done yet that blocks it too, and says what to do: remove the
# relation in Linear, then start the card, through its first open slice when
# it was sliced, or cancel it. No relation is removed. The same question is
# recorded as a hand-off of the card's, start needs-human, so that `task log`
# shows the card waiting on the human, its JSON gives the question as an
# agent state the Cards panel marks, and `task asks` lists it. The merge's
# flags say both. A later merge that frees it in part again comments again,
# and says when Linear does not make the comment, but does not record the
# question twice. Before this change only the merge's flags named such a
# card.
task_merges_asks_about_a_card_whose_blocker_was_canceled() {
  local q12 q13 q14 out card ask12
  q12='ABC-4, which blocks ABC-12, was canceled, so ABC-12 cannot start while that relation stays. What should happen to ABC-12?'
  q13='ABC-5, which blocks ABC-200, the card ABC-13 was sliced from, was canceled, so ABC-13 cannot start while that relation stays. What should happen to ABC-13?'
  q14='ABC-7, which blocks ABC-14, and ABC-8, which blocks ABC-14, were canceled, so ABC-14 cannot start while those relations stay. What should happen to ABC-14?'
  ask12='remove the relation in Linear, then start ABC-12 with: ocnus task start demo ABC-12 | cancel ABC-12 in Linear'
  chain_demo "$(blocks_answer ABC-1 Done "[$(waiting_card ABC-12 Todo '{"ABC-1":"Done","ABC-4":"Canceled"}'),
    $(waiting_card ABC-13 Todo '{"ABC-1":"Done"}' both ABC-200 '{"ABC-5":"Duplicate","ABC-6":"In Progress"}'),
    $(waiting_card ABC-14 Todo '{"ABC-1":"Done","ABC-7":"Canceled","ABC-8":"Canceled"}' both '' '' \
      '[["ABC-141","Done","both",1],["ABC-142","Todo","both",2]]')]")" \
    "$(comment_answer ABC-12)" "$(comment_answer ABC-13)" "$(comment_answer ABC-14)"
  chain_pass 'cards a canceled card blocks'
  for card in ABC-12 ABC-13 ABC-14 ABC-142; do chain_left "$card" "a card a canceled card holds, $card"; done
  [ "$(comments_sent)" = "ABC-12	ABC-1 has merged, but ocnus's watch did not start ABC-12: ${q12% What should*} What should happen to ABC-12? Remove the relation in Linear, then start ABC-12 with: \`ocnus task start demo ABC-12\`. Or cancel ABC-12.
ABC-13	ABC-1 has merged, but ocnus's watch did not start ABC-13: ${q13% What should*} ABC-6, in In Progress, still blocks ABC-200, the card it was sliced from, too. What should happen to ABC-13? Remove the relation in Linear, then start ABC-13 with: \`ocnus task start demo ABC-13\`. Or cancel ABC-13.
ABC-14	ABC-1 has merged, but ocnus's watch did not start ABC-14: ${q14% What should*} What should happen to ABC-14? Remove those relations in Linear, then start ABC-142, its first open slice, with: \`ocnus task start demo ABC-142\`. Or cancel ABC-14." ] ||
    fail "did not ask the human about each card, naming what was canceled: $(comments_sent)"
  [ "$(curl_count)" = 6 ] ||
    fail "asked Linear $(curl_count) times, not 6: two for the move, one for the cards ABC-1 blocks, one for each comment: $(curl_calls)"
  flag_says 'ABC-12 was not started: ABC-4, in Canceled, still blocks it (a comment on it in Linear asks you what to do, and task log shows it waiting on you)'
  flag_says 'ABC-13 was not started: ABC-5, in Duplicate, still blocks ABC-200, the card it was sliced from, and ABC-6, in In Progress, still blocks ABC-200, the card it was sliced from (a comment on it in Linear asks you what to do, and task log shows it waiting on you)'
  flag_says 'ABC-14 was not started: ABC-7, in Canceled, still blocks it, and ABC-8, in Canceled, still blocks it (a comment on it in Linear asks you what to do, and task log shows it waiting on you)'
  # The question, recorded once for each card, as the comment asks it.
  for card in ABC-12 ABC-13 ABC-14; do
    [ "$(rows_of "$card")" = 'start needs-human ' ] || fail "did not record one question for $card: $(rows_of "$card")"
  done
  [ "$(store_q "select question || '|' || options || '|' || summary || '|' || coalesce(next, '')
      from handoffs where card = 'ABC-12'")" = "$q12|$ask12|ABC-1 has merged, but ocnus's watch did not start ABC-12: ABC-4, in Canceled, still blocks it. Recorded by ocnus's watch. A comment on ABC-12 in Linear asks the same.|" ] ||
    fail "the question recorded for ABC-12 is not the one the comment asks: $(store_q "select * from handoffs where card = 'ABC-12'")"
  [ "$(store_q "select question from handoffs where card = 'ABC-13'")" = "$q13" ] ||
    fail "the question recorded for ABC-13 is not the one the comment asks: $(store_q "select question from handoffs where card = 'ABC-13'")"
  [ "$(store_q "select question || '|' || options from handoffs where card = 'ABC-14'")" = \
    "$q14|remove those relations in Linear, then start ABC-142, its first open slice, with: ocnus task start demo ABC-142 | cancel ABC-14 in Linear" ] ||
    fail "the question recorded for ABC-14 is not the one the comment asks: $(store_q "select question, options from handoffs where card = 'ABC-14'")"
  # task log shows the card waiting on the human, with the question.
  out=$("$E" task log demo 2>&1) || fail "task log exited non-zero: $out"
  printf '%s\n' "$out" | grep -F "waiting on the human: $q12 for " | grep -q '^ABC-12 ' ||
    fail "task log does not show ABC-12 waiting on the human, with the question: $out"
  out=$("$E" task log demo --json 2>&1) || fail "task log --json exited non-zero: $out"
  [ "$(printf '%s' "$out" | jq -c '.cards[] | select(.card == "ABC-12")
      | [.state, .step, .status, .agent.state, .agent.label, .agent.kind, .agent.tab, .agent.pulls]')" = \
    "$(jq -cn --arg q "waiting on the human: $q12" '["waiting on the human", "start", "needs-human", "asked", $q, null, null, []]')" ] ||
    fail "task log --json does not show ABC-12 waiting on the human, with the question as its agent's label: $out"
  out=$("$E" task log demo ABC-12 2>&1) || fail "task log for ABC-12 exited non-zero: $out"
  printf '%s\n' "$out" | grep -Eq '^[0-9TZ:-]+  start +needs-human$' || fail "the card's log does not show the question's row: $out"
  printf '%s\n' "$out" | grep -qxF "    question: $q12" || fail "the card's log does not give the question: $out"
  printf '%s\n' "$out" | grep -qxF "    options: $ask12" || fail "the card's log does not give the options: $out"
  printf '%s\n' "$out" | grep -q '^    waiting on the human for ' || fail "the card's log does not say it waits on the human: $out"
  printf '%s\n' "$out" | tail -n 1 | grep -qF "    now: waiting on the human: $q12, for " ||
    fail "the card's log does not end with the question: $out"
  out=$("$E" task asks demo --json 2>&1) || fail "task asks exited non-zero: $out"
  [ "$(printf '%s' "$out" | jq -c '.questions[] | select(.card == "ABC-12") | [.kind, .text, .options, .running]')" = \
    "$(jq -cn --arg q "$q12" '["choice", $q, ["remove the relation in Linear, then start ABC-12 with: ocnus task start demo ABC-12", "cancel ABC-12 in Linear"], true]')" ] ||
    fail "task asks does not list the question about ABC-12: $out"

  # A later merge frees ABC-12 in part again, and Linear does not make the
  # comment: the question waits already, so it is not recorded again.
  chain_again "$(blocks_answer ABC-1 Done "[$(waiting_card ABC-12 Todo '{"ABC-1":"Done","ABC-4":"Canceled"}')]")" "$NO_WRITE"
  linear_status_at 4 400
  chain_pass 'a later merge that frees it in part again'
  [ "$(comments_sent | cut -f 1)" = ABC-12 ] || fail "did not comment on ABC-12 again: $(comments_sent)"
  flag_says 'ABC-12 was not started: ABC-4, in Canceled, still blocks it (the comment on it in Linear was not made: Linear answered with an error: Invalid scope: `write` required, but task log shows it waiting on you)'
  [ "$(rows_of ABC-12)" = 'start needs-human ' ] || fail "recorded the question about ABC-12 again: $(rows_of ABC-12)"
  chain_left ABC-12 'a card a canceled card holds, at a later merge'
}

# The wait on the human that the watch's question begins ends once the card
# starts: here the human removes the relation in Linear, then starts the card
# with `task start`, as the question says, which records its start. `task
# log` shows the card started, with no agent state of the question's, `task
# asks` no longer lists it, and the card's log keeps the question before the
# start.
task_merges_question_waits_until_the_card_starts() {
  local out
  chain_demo "$(blocks_answer ABC-1 Done "[$(waiting_card ABC-12 Todo '{"ABC-1":"Done","ABC-4":"Canceled"}')]")" \
    "$(comment_answer ABC-12)"
  chain_pass 'a card a canceled card holds'
  [ "$(rows_of ABC-12)" = 'start needs-human ' ] || fail "the watch did not ask about ABC-12: $(rows_of ABC-12) $MERGES_OUT"
  STARTS=()
  start_answers ABC-12 'Held card' '{"ABC-1":"Done"}'
  ready_answers "${STARTS[@]}"
  out=$("$E" task start demo ABC-12 2>&1) || fail "task start exited non-zero once the relation was removed: $out"
  chain_started ABC-12 abc-12-held-card 'the card the human started'
  [ "$(rows_of ABC-12)" = 'start needs-human '$'\n''start done build' ] || fail "the question and the start are not ABC-12's rows: $(rows_of ABC-12)"
  out=$("$E" task log demo 2>&1) || fail "task log exited non-zero: $out"
  printf '%s\n' "$out" | grep -Eq '^ABC-12 +started +for ' || fail "task log does not show ABC-12 started: $out"
  out=$("$E" task log demo --json 2>&1) || fail "task log --json exited non-zero: $out"
  [ "$(printf '%s' "$out" | jq -c '.cards[] | select(.card == "ABC-12") | [.state, .waiting, (.agent.state // "none") != "asked"]')" = \
    '["started",null,true]' ] || fail "task log --json still shows ABC-12 waiting on the human: $out"
  out=$("$E" task asks demo --json 2>&1) || fail "task asks exited non-zero: $out"
  [ "$(printf '%s' "$out" | jq -c '[.questions[] | select(.card == "ABC-12")]')" = '[]' ] ||
    fail "task asks still lists the question about ABC-12: $out"
  out=$("$E" task log demo ABC-12 2>&1) || fail "task log for ABC-12 exited non-zero: $out"
  case $out in
    *'  start      needs-human'*'question: '*'  start      done, then build'*) ;;
    *) fail "the card's log does not keep the question before the start: $out" ;;
  esac
}

# A merge that closes the card it was sliced from frees the cards that card
# blocks too: ABC-1 is the last open slice of ABC-100, which blocks ABC-50,
# so ABC-50 starts. While the card it was sliced from is still open, as
# ABC-100 is with another slice to go, it still blocks them, so they are
# neither started nor named.
task_merges_frees_what_the_card_it_closed_blocks() {
  STARTS=()
  start_answers ABC-50 'Later card' '{"ABC-100":"Done"}'
  chain_demo "$(blocks_answer ABC-1 Done '[]' ABC-100 Done "[$(waiting_card ABC-50 Todo '{"ABC-100":"Done"}')]")" \
    "${STARTS[@]}"
  chain_pass 'a merge that closes its parent'
  chain_started ABC-50 abc-50-later-card 'a card the closed parent blocked'
  flag_says 'ABC-50 was started'

  chain_again "$(blocks_answer ABC-1 Done '[]' ABC-100 'In Progress' "[$(waiting_card ABC-51 Todo '{"ABC-100":"In Progress"}')]")"
  chain_pass 'a merge that leaves its parent open'
  chain_left ABC-51 'a card the open parent still blocks'
  [ -z "$(merged_flags)" ] || fail "a parent that is still open put something on the merge's flags: $(merged_flags)"
}

# A start that stops is a card not started, with why, and stops nothing
# else: the merge stays recorded, and the next ready card still starts. Here
# ABC-5's branch is in the repo already, so `task start` refuses it. A card
# that `task start` holds, because it reads a blocker the watch did not, is
# named with the cards that hold it: ABC-32, the first open slice of ABC-30,
# which ABC-31 still blocks.
task_merges_says_when_a_start_stops() {
  STARTS=("$(blocked_card_answer ABC-5 'Next slice' feat Todo '{"ABC-1":"Done"}')")
  STARTS+=("$(blocked_card_answer ABC-32 'Second part' feat Todo '{"ABC-31":"In Progress"}' ABC-30 '{"ABC-1":"Done"}')")
  start_answers ABC-6 'Another slice' '{"ABC-1":"Done"}'
  chain_demo "$(blocks_answer ABC-1 Done "[$(waiting_card ABC-5 Todo '{"ABC-1":"Done"}'),
    $(waiting_card ABC-30 Todo '{"ABC-1":"Done"}' both '' '' '[["ABC-31","In Progress","both",1],["ABC-32","Todo","both",2]]'),
    $(waiting_card ABC-6 Todo '{"ABC-1":"Done"}')]")" "${STARTS[@]}"
  git -C "$API" branch feat/abc-5-next-slice main
  chain_pass 'a start that stops'
  [ ! -e "$T/abc-5-next-slice" ] || fail "made a task for a card whose start stopped"
  [ "$(start_rows ABC-5)" = 0 ] || fail "recorded a start for a card whose start stopped"
  flag_says "ABC-5 was not started: task start stopped: branch 'feat/abc-5-next-slice' already exists in"
  chain_left ABC-32 'a slice task start holds'
  flag_says 'ABC-32 was not started, the first open slice of ABC-30: ABC-31, in In Progress, blocks ABC-32'
  chain_started ABC-6 abc-6-another-slice 'the card after a start that stopped'
  flag_says 'ABC-6 was started'
}

# When Linear cannot say which cards the merge frees, the merge is still
# recorded and its task finished, nothing is started, and the merge's flags
# say why: Linear out of reach, an answer that is not Linear's, and a card
# Linear does not have. A card that blocks more cards than are read is said
# too, and those that were read still start.
task_merges_says_when_linear_cannot_say_what_the_merge_frees() {
  chain_demo "$(blocks_answer ABC-1 Done)"
  linear_gone_from 3
  chain_pass 'Linear out of reach'
  flag_says 'the cards ABC-1 was blocking were not looked for: '
  [ "$(store_q "select count(*) from handoffs where step = 'start' and card != 'ABC-1'")" = 0 ] || fail "started a card with Linear out of reach"

  chain_again '{"data":{"viewer":{"id":"u1"}}}'
  chain_pass 'an answer that is not about cards'
  flag_says "the cards ABC-1 was blocking were not looked for: Linear's answer was not one ocnus can read"

  chain_again '{"data":{"issues":{"nodes":[]}}}'
  chain_pass 'a card Linear does not have'
  flag_says 'the cards ABC-1 was blocking were not looked for: Linear has no card ABC-1 that the saved key can see'

  STARTS=()
  start_answers ABC-5 'Next slice' '{"ABC-1":"Done"}'
  chain_again "$(blocks_answer ABC-1 Done "[$(waiting_card ABC-5 Todo '{"ABC-1":"Done"}')]" '' '' '[]' cut)" "${STARTS[@]}"
  chain_pass 'more cards than are read'
  flag_says 'ABC-1 blocks more cards in Linear than ocnus reads at once, so some were not looked at'
  chain_started ABC-5 abc-5-next-slice 'a card that was read'
}

# A card whose relations were not all read may have a blocker among the
# rest, so it is not started, and neither is a sliced card whose sub-issues
# were not all read, a sliced card whose first open slice is not approved or
# has no Plan, or a card that has a task already or whose merge is recorded
# here, whatever Linear says of it. A sliced card with every slice started
# or closed does not wait, so it is not named.
task_merges_starts_nothing_it_cannot_be_sure_of() {
  local card done='{"ABC-1":"Done"}'
  chain_demo "$(blocks_answer ABC-1 Done "[$(waiting_card ABC-5 Todo "$done" both '' '' '[]' cut),
    $(waiting_card ABC-30 Todo "$done" both '' '' '[["ABC-31","Done","both",1],["ABC-32","Backlog","both",2],["ABC-33","Todo","both",3]]'),
    $(waiting_card ABC-40 Todo "$done" both '' '' '[["ABC-41","Canceled","both",1],["ABC-42","Todo","spec",2]]'),
    $(waiting_card ABC-60 Todo "$done" both '' '' '[["ABC-61","Done","both",1],["ABC-62","In Progress","both",2]]'),
    $(waiting_card ABC-7 Todo "$done"), $(waiting_card ABC-8 Todo "$done")]" |
    jq -c '.data.issues.nodes[0].relations.nodes += [.data.issues.nodes[0].relations.nodes[5]
      | .relatedIssue.identifier = "ABC-70" | .relatedIssue.children.pageInfo.hasNextPage = true]')"
  mkdir -p "$T/abc-7-made-before"
  store_q "insert into handoffs (at, space, card, step, status, next)
    values ('2026-01-01T00:00:00Z', 'demo', 'ABC-8', 'pr', 'done', 'merged');" >/dev/null
  chain_pass 'cards the watch cannot be sure of'
  for card in ABC-5 ABC-30 ABC-31 ABC-32 ABC-33 ABC-40 ABC-41 ABC-42 ABC-60 ABC-61 ABC-62 ABC-70 ABC-8; do
    chain_left "$card" "a card the watch cannot be sure of, $card"
  done
  [ "$(start_rows ABC-7)" = 0 ] || fail "recorded a start for a card that has a task already"
  flag_says 'ABC-5 was not started: it, or the card it was sliced from, has more relations in Linear than ocnus reads, so a card that blocks it may be among the rest'
  flag_says 'ABC-30 was not started: its first open slice, ABC-32, is in Backlog, so it is not approved yet'
  flag_says 'ABC-40 was not started: its first open slice, ABC-42, has no Plan'
  flag_says "ABC-7 was not started: it has a task in 'demo' already, though Linear has it as a card that waits"
  flag_says "ABC-8 was not started: its merge is recorded in 'demo', though Linear has it as a card that waits"
  flag_says 'ABC-70 was not started: it has more sub-issues in Linear than ocnus reads, so its first open slice may be among the rest'
  flag_leaves_out ABC-60
  [ "$(curl_count)" = 3 ] || fail "asked Linear $(curl_count) times, not 3: $(curl_calls)"
}

# A card starts in the merged card's own space when its teams hold the
# card's team, or else in the one space that lists the team: XYZ-5 starts in
# other, whose team is XYZ, and ABC-5 in demo, though both spaces list ABC. A
# team that two other spaces list is in no one space, so its card is not
# started, and the flags name the spaces.
task_merges_starts_each_card_in_the_space_of_its_team() {
  local done='{"ABC-1":"Done"}'
  STARTS=()
  start_answers ABC-5 'Next slice' "$done"
  start_answers XYZ-5 'Elsewhere' "$done"
  chain_demo "$(blocks_answer ABC-1 Done "[$(waiting_card ABC-5 Todo "$done"), $(waiting_card XYZ-5 Todo "$done"),
    $(waiting_card QRS-5 Todo "$done")]")" "${STARTS[@]}"
  make_git_repo "$HOME/Dev/web"
  "$E" space new other >/dev/null && "$E" space add other "$HOME/Dev/web" >/dev/null &&
    "$E" space team other XYZ ABC QRS >/dev/null || fail "could not make the space other"
  "$E" space new third >/dev/null && "$E" space team third QRS >/dev/null || fail "could not make the space third"
  chain_pass 'cards of other teams'
  chain_started ABC-5 abc-5-next-slice 'a card of a team the merged card'"'"'s space lists'
  chain_started XYZ-5 xyz-5-elsewhere 'a card of a team one other space lists' other web
  [ ! -e "$P/other/tasks/abc-5-next-slice" ] || fail "started ABC-5 in the other space that lists its team"
  chain_left QRS-5 'a card of a team two other spaces list'
  flag_says 'ABC-5 was started'
  flag_says 'XYZ-5 was started'
  flag_says 'QRS-5 was not started: its team, QRS, is in the teams of more than one space (other, third), so ocnus cannot tell which one to start it in'
}

# With the chain off, the watch starts no card after a merge, and asks
# Linear nothing about the cards the merge frees: the merge is recorded as it
# was before the chain. Turned on again, the next merge starts them.
task_merges_starts_no_card_with_the_chain_off() {
  STARTS=()
  start_answers ABC-5 'Next slice' '{"ABC-1":"Done"}'
  chain_demo "$(blocks_answer ABC-1 Done "[$(waiting_card ABC-5 Todo '{"ABC-1":"Done"}')]")" "${STARTS[@]}"
  "$E" chain off >/dev/null || fail "chain off exited non-zero"
  chain_pass 'the chain off'
  chain_left ABC-5 'a ready card, with the chain off'
  [ "$(curl_count)" = 2 ] || fail "asked Linear $(curl_count) times with the chain off, not 2: $(curl_calls)"
  [ -z "$(merged_flags)" ] || fail "the chain, off, put something on the merge's flags: $(merged_flags)"

  "$E" chain on >/dev/null || fail "chain on exited non-zero"
  chain_again "$(blocks_answer ABC-1 Done "[$(waiting_card ABC-5 Todo '{"ABC-1":"Done"}')]")" "${STARTS[@]}"
  chain_pass 'the chain on again'
  chain_started ABC-5 abc-5-next-slice 'a ready card, with the chain on again'
}

# With no Linear key saved, Linear is not used on this machine, so the watch
# looks for no card to start and says nothing of it: the note on the card's
# move says no key is saved already.
task_merges_looks_for_no_card_without_a_key() {
  merges_demo api
  "$E" space team demo ABC >/dev/null || fail "could not set demo's team"
  gh_answers api "$(pr_answer MERGED "$API_PR" 600)"
  rm -rf "$TMP/linear" "$TMP/curl-calls.log"
  unset LINEAR_API_KEY
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "exited $MERGES_CODE: $MERGES_OUT"
  [ "$(abc1_rows | grep -c '^pr done merged$')" = 1 ] || fail "the merge is not recorded once: $(abc1_rows) $MERGES_OUT"
  [ "$(curl_count)" = 0 ] || fail "asked Linear with no key saved: $(curl_calls)"
  case $(merged_flags) in *'blocking'* | *'not started'*) fail "the chain put a note on the merge with no key saved: $(merged_flags)" ;; esac
}

# --- tasks: the catch-up, task ready ----------------------------------------

# The space demo, whose team is ABC, on the repo api, with herdr-core running
# and Linear answering what is given: the cards that wait, a page to an
# answer, then what each start asks.
ready_demo() {
  task_demo api
  "$E" space team demo ABC >/dev/null || fail "could not set demo's team"
  ready_answers "$@"
}
# Forget what Linear was asked, and have it answer what is given from now on.
ready_answers() {
  rm -rf "$TMP/linear" "$TMP/curl-calls.log" "$TMP/curl-stdin.log"
  stub_linear
  linear_answers "$@"
}
# Run `task ready` with the arguments given, leaving what it printed on
# stdout in READY_OUT, all it said in READY_ALL and its exit code in
# READY_CODE. It fails if a relation in Linear was removed or changed, or a
# comment made: only a merge comments on a card.
ready() {
  READY_CODE=0
  READY_OUT=$("$E" task ready "$@" 2>"$TMP/ready.err") || READY_CODE=$?
  READY_ALL=$READY_OUT$'\n'$(cat "$TMP/ready.err")
  no_relation_changed "task ready $*"
  [ -z "$(comments_sent)" ] || fail "task ready $*: commented on a card: $(comments_sent)"
}
# The questions that asked Linear for the cards that wait, a line each.
waiting_asked() { curl_calls | grep -F 'query($teams' || true; }

# `task ready` asks Linear once for the cards of the space's teams that
# wait, and starts each one that is ready, whatever freed it: ABC-5's
# blocker was moved to Done by hand, with no merge recorded here, and ABC-8
# has no blocker at all. Each gets a task, a tab and a start row, as from
# `task start`. A sliced card starts through its first open slice, once,
# though that slice is on the list itself. It says what became of every card
# that waits, a line each, in the order Linear gave them. Before this change
# there was no `task ready`.
task_ready_starts_each_card_that_is_ready() {
  local card
  STARTS=()
  start_answers ABC-5 'Next slice' '{"ABC-4":"Done"}'
  start_answers ABC-32 'Second part' '{"ABC-31":"Done"}' ABC-30 '{"ABC-4":"Done"}'
  start_answers ABC-8 'Alone' ''
  ready_demo "$(waiting_page "[$(waiting_card ABC-5 Todo '{"ABC-4":"Done"}'),
    $(waiting_card ABC-6 Todo '{"ABC-4":"Done","ABC-2":"In Review"}'),
    $(waiting_card ABC-7 Todo '' spec),
    $(waiting_card ABC-30 Todo '{"ABC-4":"Done"}' both '' '' \
      '[["ABC-33","Todo","both",3],["ABC-31","Done","both",1],["ABC-32","Todo","both",2]]'),
    $(waiting_card ABC-32 Todo '{"ABC-31":"Done"}' both ABC-30 '{"ABC-4":"Done"}'),
    $(waiting_card ABC-33 Todo '{"ABC-32":"Todo"}' both ABC-30 '{"ABC-4":"Done"}'),
    $(waiting_card ABC-8 Todo)]")" "${STARTS[@]}"
  ready demo
  [ "$READY_CODE" = 0 ] || fail "exited $READY_CODE: $READY_ALL"
  [ "$READY_OUT" = "ABC-5 was started
ABC-6 was not started: ABC-2, in In Review, still blocks it
ABC-7 was not started: it has no Plan
ABC-32 was started, the first open slice of ABC-30
ABC-33 was not started: ABC-32, in Todo, still blocks it
ABC-8 was started" ] || fail "did not say what became of each card that waits: $READY_OUT"
  chain_started ABC-5 abc-5-next-slice 'a card whose blocker was closed by hand'
  chain_started ABC-32 abc-32-second-part 'the first open slice of a sliced card'
  chain_started ABC-8 abc-8-alone 'a card nothing blocks'
  for card in ABC-6 ABC-7 ABC-30 ABC-31 ABC-33 ABC-999; do chain_left "$card" "a card that is not ready, $card"; done
  [ "$(waiting_asked | grep -c '')" = 1 ] || fail "did not ask once for the cards that wait: $(curl_calls)"
  case $(waiting_asked) in
    *'"variables":{"teams":["ABC"],"types":["unstarted"],"first":20,"after":null}'*) ;;
    *) fail "did not ask for the cards of ABC that are not started: $(waiting_asked)" ;;
  esac
  case $(curl_calls | head -n 1) in *'query($teams'*) ;; *) fail "the cards that wait were not the first question: $(curl_calls)" ;; esac
  [ "$(curl_count)" = 10 ] || fail "asked Linear $(curl_count) times, not 10: once for the cards, three for each start: $(curl_calls)"
  case $READY_ALL in *"Starting ABC-5 in 'demo'"*"Opened task 'abc-5-next-slice'"*) ;; *) fail "did not show the start as task start says it: $READY_ALL" ;; esac
}

# `task ready` leaves the cards the watch leaves at a merge, and says why
# for each: one that is not approved, one with no Specification or no Plan,
# one a card still blocks, one whose relations or sub-issues were not all
# read, one with a task already, and one whose merge is recorded here. A
# sliced card whose first open slice waits in its own right, and is not
# ready, is left to that slice's own line: no `task start` is run for it. Its
# space is the one named, so a card whose team another space lists too still
# starts in it.
task_ready_leaves_what_the_watch_leaves() {
  local card done='{"ABC-4":"Done"}'
  STARTS=()
  start_answers ABC-20 'Shared team' "$done"
  ready_demo "$(waiting_page "[$(waiting_card ABC-5 Backlog "$done"), $(waiting_card ABC-6 Todo "$done" none),
    $(waiting_card ABC-7 Todo "$done" fenced), $(waiting_card ABC-9 Todo "$done" both ABC-200 '{"ABC-3":"In Progress"}'),
    $(waiting_card ABC-10 Todo "$done" both '' '' '[]' cut),
    $(waiting_card ABC-11 Todo "$done"), $(waiting_card ABC-12 Todo "$done"),
    $(waiting_card ABC-40 Todo "$done" both '' '' '[["ABC-41","Done","both",1],["ABC-42","Todo","plan",2]]'),
    $(waiting_card ABC-50 Todo "$done" both '' '' '[["ABC-51","Todo","both",1]]'),
    $(waiting_card ABC-51 Todo '{"ABC-3":"In Progress"}' both ABC-50 "$done"),
    $(waiting_card ABC-20 Todo "$done")]")" "${STARTS[@]}"
  "$E" space new other >/dev/null && "$E" space team other ABC >/dev/null || fail "could not make the space other"
  mkdir -p "$T/abc-11-made-before"
  # A hand-off makes the store, for the merge of ABC-12 to go in as the watch
  # records one.
  printf 'step: build\nstatus: done\nnext: review\nsummary: Built it.\n' | "$E" task handoff demo ABC-12 >/dev/null ||
    fail "could not record a hand-off for ABC-12"
  store_q "insert into handoffs (at, space, card, step, status, next)
    values ('2026-01-01T00:00:00Z', 'demo', 'ABC-12', 'pr', 'done', 'merged');" >/dev/null
  [ "$(store_q "select count(*) from handoffs where card = 'ABC-12' and next = 'merged'")" = 1 ] ||
    fail "could not put ABC-12's merge in the store"
  ready demo
  [ "$READY_CODE" = 0 ] || fail "exited $READY_CODE: $READY_ALL"
  [ "$READY_OUT" = "ABC-5 was not started: it is in Backlog, so it is not approved yet
ABC-6 was not started: it has no Specification and no Plan
ABC-7 was not started: it has no Specification and no Plan
ABC-9 was not started: ABC-3, in In Progress, still blocks ABC-200, the card it was sliced from
ABC-10 was not started: it, or the card it was sliced from, has more relations in Linear than ocnus reads, so a card that blocks it may be among the rest
ABC-11 was not started: it has a task in 'demo' already, though Linear has it as a card that waits
ABC-12 was not started: its merge is recorded in 'demo', though Linear has it as a card that waits
ABC-40 was not started: its first open slice, ABC-42, has no Specification
ABC-51 was not started: ABC-3, in In Progress, still blocks it
ABC-20 was started" ] || fail "did not say why each card was left: $READY_OUT"
  for card in ABC-5 ABC-6 ABC-7 ABC-9 ABC-10 ABC-12 ABC-40 ABC-41 ABC-42 ABC-50 ABC-51; do chain_left "$card" "a card that is left, $card"; done
  [ "$(curl_count)" = 4 ] || fail "asked Linear $(curl_count) times, not 4: once for the cards, three for the one start: $(curl_calls)"
  chain_started ABC-20 abc-20-shared-team 'a card of a team another space lists too'
  [ ! -e "$P/other/tasks" ] || fail "started a card in the space that was not named: $(ls "$P/other/tasks")"
}

# The cards that wait come a page at a time, and every page is read before
# any card is judged: a card on the second page starts as one on the first
# does. With no card waiting, it says so and starts nothing.
task_ready_reads_every_page() {
  STARTS=()
  start_answers ABC-5 'Next slice' ''
  start_answers ABC-6 'Later page' ''
  ready_demo "$(waiting_page "[$(waiting_card ABC-5 Todo)]" cursor-1)" "$(waiting_page "[$(waiting_card ABC-6 Todo)]")" "${STARTS[@]}"
  ready demo
  [ "$READY_CODE" = 0 ] || fail "exited $READY_CODE: $READY_ALL"
  [ "$READY_OUT" = "ABC-5 was started"$'\n'"ABC-6 was started" ] || fail "did not start the card of each page: $READY_OUT"
  [ "$(waiting_asked | grep -c '')" = 2 ] || fail "did not ask for two pages: $(curl_calls)"
  case $(waiting_asked | sed -n 2p) in *'"after":"cursor-1"'*) ;; *) fail "the second page did not start where the first ended: $(waiting_asked)" ;; esac
  case $(curl_calls | sed -n 2p) in *'query($teams'*) ;; *) fail "started a card before every page was read: $(curl_calls)" ;; esac

  ready_answers "$(waiting_page '[]')"
  ready demo
  [ "$READY_CODE" = 0 ] || fail "exited $READY_CODE with no card waiting: $READY_ALL"
  [ "$READY_OUT" = "No card of 'demo' waits to start." ] || fail "did not say no card waits: $READY_OUT"
  [ "$(curl_count)" = 1 ] || fail "asked Linear $(curl_count) times with no card waiting"
}

# A card that is ready and cannot be started is named with why, the others
# still start, and `task ready` exits non-zero. A card `task start` holds is
# not one that failed. It starts the cards with the chain off too: the human
# ran it.
task_ready_says_when_a_start_stops() {
  STARTS=("$(blocked_card_answer ABC-5 'Next slice' feat Todo '')")
  start_answers ABC-6 'Another slice' ''
  ready_demo "$(waiting_page "[$(waiting_card ABC-5 Todo), $(waiting_card ABC-6 Todo)]")" "${STARTS[@]}"
  git -C "$API" branch feat/abc-5-next-slice main
  "$E" chain off >/dev/null || fail "chain off exited non-zero"
  ready demo
  [ "$READY_CODE" = 1 ] || fail "exited $READY_CODE, not 1, when a start stopped: $READY_ALL"
  case $READY_OUT in
    "ABC-5 was not started: task start stopped: branch 'feat/abc-5-next-slice' already exists in"*$'\n'"ABC-6 was started") ;;
    *) fail "did not say which start stopped and which card started: $READY_OUT" ;;
  esac
  chain_started ABC-6 abc-6-another-slice 'the card after a start that stopped, with the chain off'

  git -C "$API" branch -D feat/abc-5-next-slice >/dev/null
  ready_answers "$(waiting_page "[$(waiting_card ABC-5 Todo)]")" \
    "$(blocked_card_answer ABC-5 'Next slice' feat Todo '{"ABC-4":"In Progress"}')"
  ready demo
  [ "$READY_CODE" = 0 ] || fail "exited $READY_CODE for a card task start held: $READY_ALL"
  [ "$READY_OUT" = 'ABC-5 was not started: ABC-4, in In Progress, blocks ABC-5' ] || fail "did not name what holds the card: $READY_OUT"
  chain_left ABC-5 'a card task start holds'
}

# What it needs is checked before anything is started, and each lack is said:
# a space, and only a space, a Linear team for it, a Linear key, a Linear
# that answers, and herdr-core, which is asked for before Linear is.
task_ready_says_what_it_lacks() {
  local out
  ready_demo "$(waiting_page "[$(waiting_card ABC-5 Todo)]")"
  out=$("$E" task ready 2>&1) && fail "exited zero with no space: $out"
  case $out in *'which space?'*) ;; *) fail "did not ask which space: $out" ;; esac
  out=$("$E" task ready nowhere 2>&1) && fail "exited zero for a space that is not there: $out"
  case $out in *"no space called 'nowhere'"*) ;; *) fail "did not say there is no such space: $out" ;; esac
  out=$("$E" task ready demo ABC-5 2>&1) && fail "exited zero with a card after the space: $out"
  case $out in *'usage: ocnus task ready <space>'*) ;; *) fail "did not give the usage: $out" ;; esac
  [ "$(curl_count)" = 0 ] || fail "asked Linear before the arguments were checked: $(curl_calls)"

  : > "$TMP/core-stopped"
  printf '#!/usr/bin/env bash\necho "$*" >> "%s"\ncase $1 in server) echo "hc: no server" >&2; exit 1 ;; esac\n' "$TMP/hc-calls.log" > "$TMP/bin/hc"
  out=$("$E" task ready demo 2>&1) && fail "exited zero with herdr-core stopped: $out"
  case $out in *'herdr-core is not running'*) ;; *) fail "did not say herdr-core is not running: $out" ;; esac
  [ "$(curl_count)" = 0 ] || fail "asked Linear with herdr-core stopped: $(curl_calls)"
  rm -f "$TMP/core-stopped"
  stub_core

  linear_gone_from 1
  out=$("$E" task ready demo 2>&1) && fail "exited zero with Linear out of reach: $out"
  case $out in *'Linear'*) ;; *) fail "did not say Linear could not be asked: $out" ;; esac
  [ ! -e "$T" ] || fail "started a card with Linear out of reach: $(ls "$T")"

  ready_answers '{"data":{"viewer":{"id":"u1"}}}'
  out=$("$E" task ready demo 2>&1) && fail "exited zero for an answer that is not about cards: $out"
  case $out in *"Linear's answer was not one ocnus can read"*) ;; *) fail "did not say the answer could not be read: $out" ;; esac

  ready_answers "$(waiting_page "[$(waiting_card ABC-5 Todo)]")"
  out=$(LINEAR_API_KEY='' "$E" task ready demo 2>&1) && fail "exited zero with no key saved: $out"
  case $out in *'no Linear key is saved'*) ;; *) fail "did not say no key is saved: $out" ;; esac
  [ "$(curl_count)" = 0 ] || fail "asked Linear with no key saved: $(curl_calls)"

  rm -f "$P/demo/teams"
  out=$("$E" task ready demo 2>&1) && fail "exited zero for a space with no team: $out"
  case $out in *"space 'demo' has no Linear team, so there are no cards to start. Set it with: ocnus space team demo <team key>"*) ;; *) fail "did not say how to set the team: $out" ;; esac
  [ "$(curl_count)" = 0 ] || fail "asked Linear for a space with no team: $(curl_calls)"
}

# --- tasks: the watch's catch-up --------------------------------------------

# ABC-1's task waits on its pull request, which is still open, in the space
# demo, whose team is ABC, and Linear answers what is given: the cards that
# wait, then what each start asks.
catch_up_demo() {
  merges_demo api
  "$E" space team demo ABC >/dev/null || fail "could not set demo's team"
  catch_up_answers "$@"
}
catch_up_answers() {
  gh_reset
  gh_answers api "$(pr_answer OPEN "$API_PR" 60)"
  ready_answers "$@"
}
# When the watch's last catch-up began, as it noted it, or nothing.
ready_noted() { cat "$HOME/.config/ocnus/merges/.ready" 2>/dev/null || true; }

# Each pass of the watch looks for ready cards once its last look is half an
# hour old, and not before, so Linear is asked once for each space each half
# hour and not each minute. It starts a card whose blocker was closed with no
# merge to see, and notes when it looked, so the next pass does not look
# again. With no note, as on a machine that has never looked, it looks. A
# card it leaves is said in the watch's terminal, and nothing is recorded for
# it, or said on it in Linear, whatever holds it: only a merge tells the
# human about a card, so that a card that waits is not told the same every
# half hour.
task_merges_looks_for_ready_cards_each_half_hour() {
  STARTS=()
  start_answers ABC-5 'Next slice' '{"ABC-4":"Done"}'
  catch_up_demo "$(waiting_page "[$(waiting_card ABC-5 Todo '{"ABC-4":"Done"}'),
    $(waiting_card ABC-6 Todo '{"ABC-2":"In Progress"}'), $(waiting_card ABC-7 Todo '{"ABC-3":"Canceled"}')]")" "${STARTS[@]}"
  local before
  before=$(abc1_rows)
  ready_ran 1740
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "exited $MERGES_CODE: $MERGES_OUT"
  [ "$(curl_count)" = 0 ] || fail "asked Linear 29 minutes after the last look: $(curl_calls)"
  chain_left ABC-5 'a ready card, 29 minutes after the last look'

  ready_ran 1800
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "exited $MERGES_CODE: $MERGES_OUT"
  [ "$(waiting_asked | grep -c '')" = 1 ] || fail "did not ask once for the cards that wait, half an hour after the last look: $(curl_calls)"
  chain_started ABC-5 abc-5-next-slice 'a ready card, half an hour after the last look'
  chain_left ABC-6 'a card that is still blocked'
  chain_left ABC-7 'a card a canceled card holds'
  case $MERGES_OUT in
    *"Looking for the cards of 'demo' that are ready to start"*'ABC-5 was started'*'ABC-6 was not started: ABC-2, in In Progress, still blocks it'*'ABC-7 was not started: ABC-3, in Canceled, still blocks it'*) ;;
    *) fail "the watch did not say what it found: $MERGES_OUT" ;;
  esac
  [ $(($(date +%s) - $(ready_noted))) -lt 60 ] || fail "did not note when it looked: '$(ready_noted)'"
  [ "$(store_q "select count(*) from handoffs where card in ('ABC-6', 'ABC-7')")" = 0 ] || fail "recorded something for a card it left"
  [ -z "$(comments_sent)" ] || fail "the watch's look commented on a card it left: $(comments_sent)"
  [ "$(abc1_rows)" = "$before" ] || fail "a pass that looked for ready cards recorded something for the card that waits: $(abc1_rows)"

  catch_up_answers "$(waiting_page '[]')"
  merges --once
  [ "$(curl_count)" = 0 ] || fail "asked Linear again in the pass after it looked: $(curl_calls)"

  rm -f "$HOME/.config/ocnus/merges/.ready"
  merges --once
  [ "$(waiting_asked | grep -c '')" = 1 ] || fail "did not look with no note of a last look: $(curl_calls)"
  [ -n "$(ready_noted)" ] || fail "did not note its first look"
  printf 'soon\n' > "$HOME/.config/ocnus/merges/.ready"
  catch_up_answers "$(waiting_page '[]')"
  merges --once
  [ "$(waiting_asked | grep -c '')" = 1 ] || fail "did not look with a note it cannot read: $(curl_calls)"
}

# The watch looks for ready cards with no card waiting on its merge too:
# then nothing else needs it, so `task merges --wake`, which launchd runs
# every minute, starts it once a look is due, and it ends when it has
# looked. A wake starts nothing for it while the last look is under half an
# hour old, with the chain off, with no Linear key saved, or with no space
# that has a team. Before this change a wake started the watch only while a
# card waited on its merge.
task_merges_wake_starts_the_watch_for_a_look_that_is_due() {
  STARTS=()
  start_answers ABC-5 'Next slice' '{"ABC-4":"Done"}'
  watch_demo api
  "$E" space team demo ABC >/dev/null || fail "could not set demo's team"
  ready_answers "$(waiting_page "[$(waiting_card ABC-5 Todo '{"ABC-4":"Done"}')]")" "${STARTS[@]}"
  local out
  wake() {
    hc_forget
    out=$("$E" task merges --wake 2>&1) || fail "$1: exited non-zero: $out"
    [ -z "$out" ] || fail "$1: said something: $out"
  }
  wake 'a look that is due'
  [ "$(merges_runs | grep -c '')" = 1 ] || fail "did not start the watch for a look that is due: $(hc_calls)"
  [ "$(hc_run_argv)" = "$(merges_run_want | jq -c '.[(index("--") + 1):]')" ] || fail "the watch does not run task merges: $(hc_run_argv)"
  [ "$(curl_count)" = 0 ] || fail "a wake asked Linear itself: $(curl_calls)"

  merges
  [ "$MERGES_CODE" = 0 ] || fail "exited $MERGES_CODE: $MERGES_OUT"
  chain_started ABC-5 abc-5-next-slice 'a ready card, with no card waiting on its merge'
  [ -z "$(sleeps)" ] || fail "the watch went on after its look with no card waiting: slept '$(sleeps)'"
  [ "$(gh_count)" = 0 ] || fail "asked GitHub with no card waiting: $(gh_calls)"
  [ ! -e "$HOME/.config/ocnus/merges/.alive" ] || fail "noted a pass with no card waiting, so status would show a watch"
  [ -n "$(ready_noted)" ] || fail "did not note when it looked"

  wake 'a look made just now'
  [ -z "$(merges_runs)" ] || fail "started the watch again right after its look: $(merges_runs)"
  ready_ran 1740
  wake 'a look 29 minutes old'
  [ -z "$(merges_runs)" ] || fail "started the watch 29 minutes after its look: $(merges_runs)"
  ready_ran 1800
  wake 'a look half an hour old'
  [ "$(merges_runs | grep -c '')" = 1 ] || fail "did not start the watch half an hour after its look: $(hc_calls)"

  "$E" chain off >/dev/null || fail "chain off exited non-zero"
  wake 'the chain off'
  [ -z "$(merges_runs)" ] || fail "started the watch for a look with the chain off: $(merges_runs)"
  ready_answers "$(waiting_page "[$(waiting_card ABC-6 Todo)]")"
  merges --once
  [ "$(curl_count)" = 0 ] || fail "the watch looked for ready cards with the chain off: $(curl_calls)"
  "$E" chain on >/dev/null || fail "chain on exited non-zero"

  out=$(LINEAR_API_KEY='' "$E" task merges --wake 2>&1) || fail "exited non-zero with no key saved: $out"
  hc_forget
  LINEAR_API_KEY='' "$E" task merges --wake >/dev/null 2>&1
  [ -z "$(merges_runs)" ] || fail "started the watch for a look with no Linear key saved: $(merges_runs)"
  LINEAR_API_KEY='' "$E" task merges --once >/dev/null 2>&1 || fail "the watch exited non-zero with no key saved"
  [ "$(curl_count)" = 0 ] || fail "the watch looked for ready cards with no key saved: $(curl_calls)"

  rm -f "$P/demo/teams"
  wake 'no space with a team'
  [ -z "$(merges_runs)" ] || fail "started the watch for a look with no team in any space: $(merges_runs)"
  merges --once
  [ "$(curl_count)" = 0 ] || fail "the watch looked for ready cards with no team in any space: $(curl_calls)"
}

# The watch looks in every space that has a team, and asks Linear once for
# each. It names no space of its own, so it starts no card whose team more
# than one space lists, and says so. Linear out of reach for one space does
# not stop the look in the next, or the pass.
task_merges_looks_in_every_space() {
  STARTS=()
  start_answers XYZ-5 'Elsewhere' ''
  catch_up_demo "$(waiting_page "[$(waiting_card ABC-5 Todo), $(waiting_card QRS-5 Todo)]")" \
    "$(waiting_page "[$(waiting_card XYZ-5 Todo), $(waiting_card QRS-6 Todo)]")" "${STARTS[@]}"
  make_git_repo "$HOME/Dev/web"
  "$E" space new other >/dev/null && "$E" space add other "$HOME/Dev/web" >/dev/null &&
    "$E" space team other XYZ QRS >/dev/null || fail "could not make the space other"
  "$E" space team demo ABC QRS >/dev/null || fail "could not set demo's teams"
  "$E" space new empty >/dev/null || fail "could not make the space empty"
  linear_status_at 1 500
  ready_ran 3600
  local before
  before=$(abc1_rows)
  merges --once
  [ "$MERGES_CODE" = 0 ] || fail "exited $MERGES_CODE: $MERGES_OUT"
  [ "$(waiting_asked | grep -c '')" = 2 ] || fail "did not ask once for each space that has a team: $(curl_calls)"
  case $(waiting_asked | sed -n 1p) in *'"teams":["ABC","QRS"]'*) ;; *) fail "did not ask for demo's teams first: $(waiting_asked)" ;; esac
  case $(waiting_asked | sed -n 2p) in *'"teams":["XYZ","QRS"]'*) ;; *) fail "did not ask for other's teams: $(waiting_asked)" ;; esac
  chain_left ABC-5 'a card of a space Linear did not answer for'
  chain_started XYZ-5 xyz-5-elsewhere 'a card of the next space' other web
  chain_left QRS-6 'a card of a team two spaces list'
  case $MERGES_OUT in
    *"QRS-6 was not started: its team, QRS, is in the teams of more than one space (demo, other), so ocnus cannot tell which one to start it in"*) ;;
    *) fail "did not say why a card of a team two spaces list was left: $MERGES_OUT" ;;
  esac
  case $MERGES_OUT in *"Looking for the cards of 'empty'"*) fail "looked in a space with no team: $MERGES_OUT" ;; esac
  [ "$(abc1_rows)" = "$before" ] || fail "a pass that looked in every space recorded something for the card that waits: $(abc1_rows)"
}

READY_CASES="task_ready_starts_each_card_that_is_ready task_ready_leaves_what_the_watch_leaves
  task_ready_reads_every_page task_ready_says_when_a_start_stops task_ready_says_what_it_lacks
  task_merges_looks_for_ready_cards_each_half_hour task_merges_wake_starts_the_watch_for_a_look_that_is_due
  task_merges_looks_in_every_space"

CHAIN_CASES="task_merges_starts_the_cards_the_merge_frees task_merges_names_each_card_it_does_not_start
  task_merges_comments_on_a_card_still_blocked task_merges_asks_about_a_card_whose_blocker_was_canceled
  task_merges_question_waits_until_the_card_starts
  task_merges_frees_what_the_card_it_closed_blocks task_merges_says_when_a_start_stops
  task_merges_says_when_linear_cannot_say_what_the_merge_frees task_merges_starts_nothing_it_cannot_be_sure_of
  task_merges_starts_each_card_in_the_space_of_its_team task_merges_starts_no_card_with_the_chain_off
  task_merges_looks_for_no_card_without_a_key"

SEEN_CASES="task_merges_leaves_what_it_saw_for_task_log task_merges_says_when_a_card_is_ready_to_merge
  task_merges_says_open_until_every_pull_request_is_ready"

WAKE_CASES="task_merges_wakes_an_idle_agent task_merges_starts_an_exited_agent_again
  task_merges_wakes_the_agent_once_for_each
  task_merges_wakes_a_busy_agent_once_its_turn_ends task_merges_wakes_again_when_hc_refuses_the_send
  task_merges_wakes_no_agent_that_saw_it_itself task_merges_wakes_an_agent_from_before_this_change"

MERGES_CASES="task_merges_records_a_merge_no_agent_watches task_merges_finishes_the_task
  task_merges_leaves_a_task_it_cannot_finish task_merges_checks_every_minute_until_no_card_waits
  task_handoff_wakes_the_merges_watch task_merges_wake_starts_the_watch_only_when_needed
  task_merges_records_a_merge_with_an_idle_agent task_watch_is_gone
  task_merges_leaves_a_busy_agent task_merges_leaves_a_card_the_agent_has_answered_for
  task_merges_records_nothing_until_every_pull_request_has_merged task_merges_passes_over_a_card_it_cannot_check
  task_merges_covers_a_card_from_before_this_change task_new_start_and_build_wake_the_merges_watch
  task_new_starts_a_new_run_after_the_merge task_merges_asks_github_once_a_pass
  task_merges_reads_each_branchs_newest_pull_request task_merges_marks_only_the_card_github_could_not_answer
  task_merges_asks_about_100_worktrees_a_call $CHAIN_CASES $READY_CASES"

FINISH_CASES="task_finish_removes_the_task task_finish_removes_a_task_of_two_repos
  task_finish_removes_a_branch_with_no_commits task_finish_refuses_uncommitted_changes
  task_finish_refuses_unmerged_commits task_finish_refuses_ignored_files
  task_finish_removes_what_setup_makes task_finish_without_just_keeps_ignored_files
  task_finish_removes_what_gpui_shell_writes task_finish_keeps_other_ignored_files_beside_gpui_shells
  task_finish_removes_what_herdr_check_writes task_finish_keeps_other_ignored_files_of_ocnus
  task_finish_knows_every_pattern_herdr_ignores
  task_finish_refuses_a_locked_or_moved_worktree task_finish_refusal_changes_nothing
  task_finish_from_its_own_tab task_finish_kills_the_terminals_with_the_app_closed task_finish_with_no_task"

CASES="$MERGES_CASES $WAKE_CASES $SEEN_CASES $FINISH_CASES $CLOSE_CASES $TARGET_CASES $SETUP_CASES $BUILD_CASES $SESSION_CASES $CORE_START_CASES $HOST_WAKE_CASES $CARD_CASES $CARD_START_CASES $CARD_MOVE_CASES $GIVEN_CASES $HELD_CASES $PROFILE_CASES $BILLING_CASES $USAGE_LINE_CASES
  task_start_refuses_a_repo_with_no_commits task_start_undoes_an_interrupted_run
  task_start_keeps_the_task_when_the_space_fails task_start_branch_has_no_upstream
  task_start_over_a_folder_deleted_by_hand task_start_leaves_other_worktrees_alone
  task_start_opens_a_tab_one_repo task_start_opens_a_tab_several_repos task_start_selects_an_open_space
  task_start_runs_with_the_app_closed task_start_repo_path_with_a_space task_start_keeps_the_task_when_the_tab_fails
  task_start_keeps_the_task_when_herdr_core_fails
  task_start_several_repos task_start_several_repos_on_an_older_machine
  task_start_one_repo_has_no_links task_start_undoes_a_failed_run
  task_start_refuses_unknown_space task_usage_on_unknown_subcommand
  task_start_starts_from_the_latest_default_branch
  task_start_works_offline task_start_without_origin_uses_local_default task_start_refuses_no_repos
  task_start_refuses_missing_repo task_start_refuses_existing_task task_start_refuses_existing_branch
  task_start_refuses_branch_on_origin task_start_leaves_the_main_checkout_alone"
