# Tests for `ocnus task brief` (cli/lib/brief.sh), which gives the brief of
# a card's agent from outside its tab. claude makes it in a copy of the
# agent's Claude Code session, which ocnus records as it starts the agent
# (cli/lib/sessions.sh). The cases run against the real sqlite3, jq and git,
# with stand-ins for claude, hc, the Herdr app and Linear. Sourced by
# test/run.sh.

# The stand-in claude's answer: a line before the brief, So far on three
# lines, and the agent's question asked again after Now, which the brief
# leaves out. Then the three parts as task brief gives them, one line each.
BRIEF_TASK='ABC-122, export the orders as CSV, slice 2 of 3 of ABC-100 Orders.'
BRIEF_SO_FAR='Written up, approved and started. The build step made the export in api, in one commit. The tests pass.'
BRIEF_NOW="Checking the work against the card's Done when, item 2 of 3."
BRIEF_ANSWER="Here is the brief.

- **Task:** $BRIEF_TASK
- **So far:** Written up, approved and started.
  The build step made the export in api, in one commit.
  The tests pass.
- **Now:** $BRIEF_NOW

Shall I go on to the pull request?"
# What claude answers where /brief is not expanded, as where the skill is not
# installed: it still exits zero.
NO_SKILL_ANSWER="/brief isn't available in this environment."
# A time as task log --json gives one: UTC, to the second.
UTC_RE='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
# The Anthropic API key saved with `billing key`, and one exported where
# ocnus runs.
BRIEF_SAVED_KEY=sk-ant-api03-Saved0123456789_brief
BRIEF_EXPORTED_KEY=sk-ant-api03-Exported9876543210

# One statement against the case's hand-off store, and its answer.
brief_q() { sqlite3 -init /dev/null -batch "$HOME/.config/ocnus/ocnus.db" "$1" 2>&1; }
# The newest session recorded for ABC-122 in the phase $1.
session_of() { brief_q "select session from sessions where card = 'ABC-122' and phase = '$1' order by id desc limit 1"; }

# A real repo at $1 with one commit on main, cloned from a bare origin at
# $1.origin.git.
brief_repo() {
  git init -q -b main "$1.seed"
  git -C "$1.seed" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  git clone -q --bare "$1.seed" "$1.origin.git"
  git clone -q "$1.origin.git" "$1"
  rm -rf "$1.seed"
}

# Linear's answer when the card $1, titled $2, is read whole for linear read:
# a slice of $3, titled $4, when they are given, with the sub-issues $5, a
# JSON list of [ID, title, status] lists, oldest first.
read_card_answer() {
  jq -cn --arg id "$1" --arg title "$2" --arg parent "${3:-}" --arg ptitle "${4:-}" --argjson subs "${5:-[]}" '
    def status($name): {name: $name, type: (if $name == "Done" then "completed" else "unstarted" end)};
    {identifier: $id, title: $title, url: ("https://linear.app/x/issue/" + $id),
     description: ("Managers keep asking for " + $title + "."),
     state: {name: "In Progress", type: "started"},
     labels: {nodes: [{name: "feat", parent: {name: "Type"}}], pageInfo: {hasNextPage: false}},
     parent: (if $parent == "" then null else {identifier: $parent, title: $ptitle} end),
     project: {name: "Shop"},
     comments: {nodes: [], pageInfo: {hasNextPage: false}},
     children: {nodes: [$subs | to_entries[] | {identifier: .value[0], title: .value[1],
       createdAt: ("2026-01-0" + (.key + 1 | tostring) + "T10:00:00.000Z"), state: status(.value[2])}],
       pageInfo: {hasNextPage: false}},
     relations: {nodes: [], pageInfo: {hasNextPage: false}},
     inverseRelations: {nodes: [], pageInfo: {hasNextPage: false}}}
    | {data: {issues: {nodes: [.]}}}'
}

# A Linear that has ABC-122, the second of ABC-100's three slices, and a key
# to ask it with: each run of task brief reads the card, then its parent.
linear_has_the_cards() {
  export LINEAR_API_KEY=$KEY
  stub_linear
  linear_answers "$(read_card_answer ABC-122 'Export orders as CSV' ABC-100 Orders)" \
    "$(read_card_answer ABC-100 Orders '' '' '[["ABC-121","Orders list","Done"],["ABC-122","Export orders as CSV","In Progress"],["ABC-123","Print orders","Todo"]]')"
}

# The space demo with the repo api, on a machine that is set up, with
# herdr-core running, a stand-in claude that answers a brief, and a Linear
# that has ABC-122 and its parent.
brief_machine() {
  "$E" install >/dev/null
  brief_repo "$HOME/Dev/api"
  "$E" space new demo "$HOME/Dev/api" >/dev/null
  stub_core
  stub_brief_claude
  printf '%s\n' "$BRIEF_ANSWER" > "$TMP/brief-answer"
  T=$P/demo/tasks/abc-122-export-orders-as-csv
  WT=$T/api
}

# ABC-122's write-up agent, started by task new, whose session's transcript
# Claude Code keeps, in WRITEUP and WRITEUP_FILE.
brief_written_up() {
  "$E" task new demo ABC-122 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero: $(cat "$TMP/err")"
  WRITEUP=$(session_of write-up)
  WRITEUP_FILE=$(write_transcript "$WRITEUP" "$P/demo")
}

# ABC-122's task as task start leaves it, on its branch in a worktree of api,
# with one commit, and the start task start records, ten minutes ago, as are
# the rows before it, so that its agent is no longer starting.
brief_started() {
  git -C "$HOME/Dev/api" worktree add -q --no-track -b feat/abc-122-export-orders-as-csv "$WT" origin/main ||
    fail "could not make the task's worktree"
  printf 'id,total\n' > "$WT/export.csv"
  git -C "$WT" add export.csv
  git -C "$WT" -c user.name=t -c user.email=t@t commit -q -m 'feat: export the orders as CSV'
  brief_q "insert into handoffs (at, space, card, step, status, next) values ('', 'demo', 'ABC-122', 'start', 'done', 'build');
    update handoffs set at = strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-10 minutes') where card = 'ABC-122';" >/dev/null
}

# A build agent started by task build in ABC-122's task, whose session's
# transcript Claude Code keeps, in BUILD and BUILD_FILE.
brief_built() {
  (cd "$WT" && "$E" task build demo ABC-122 >/dev/null 2>"$TMP/err") || fail "task build exited non-zero: $(cat "$TMP/err")"
  BUILD=$(session_of build)
  BUILD_FILE=$(write_transcript "$BUILD" "$WT")
}

# ABC-122 as its build agent leaves it while it works: written up, started,
# and built in one commit. Then every call to a stand-in so far is forgotten.
brief_demo() {
  brief_machine
  brief_written_up
  brief_started
  brief_built
  linear_has_the_cards
  rm -f "$TMP/hc-calls.log" "$TMP/herdr-calls.log" "$TMP/curl-calls.log" "$TMP/curl-stdin.log"
}

# Run `task brief demo <card>` with the options given, for ABC-122 unless
# BRIEF_CARD names another: what it printed in out, what it said on stderr
# in err, and its exit code in code. Linear answers each run from its first
# answer.
run_brief() {
  rm -f "$TMP/linear/count"
  code=0
  out=$("$E" task brief demo "${BRIEF_CARD:-ABC-122}" "$@" 2>"$TMP/brief-err") || code=$?
  err=$(cat "$TMP/brief-err")
}

# The arguments the stand-in claude was last run with, as a JSON list.
brief_argv() { cat "$TMP/brief-argv.json" 2>/dev/null; }
# Whether it was last run with the argument $1.
brief_given() { jq -e --arg a "$1" 'index($a) != null' "$TMP/brief-argv.json" >/dev/null 2>&1; }
# The text under the heading $1 in the last prompt, without the heading or the
# empty lines around it.
prompt_part() {
  awk -v h="## $1" '$0 == h { on = 1; next } on && /^## / { exit } on' "$TMP/brief-prompt" 2>/dev/null |
    sed '/./,$!d' | awk 'NF { for (; blanks > 0; blanks--) print ""; print; next } { blanks++ }'
}
# A line of task log without how long it has been so, which goes on while a
# case runs.
without_for() { sed 's/,\{0,1\} for [0-9][0-9dhms ]*$//'; }
# A value in the JSON in out.
bj() { printf '%s' "$out" | jq -r "$1" 2>&1; }

# --- one command gives the brief --------------------------------------------

# The brief of a card's agent, as the agent would give it in its tab: the
# stand-in answers with a line before the brief, So far on three lines and
# the agent's question after Now, and the command gives the three parts
# alone, a line each, under a line that names the card, its agent's phase and
# when the brief was made. With --json it is one line, with the three parts
# and when it was made. The prompt claude is given starts with the brief skill
# and `ocnus task brief`, and holds what the skill would read: the card's log,
# the card and its parent from Linear, and the commits on the task's branch.
task_brief_gives_the_agents_brief() {
  brief_demo
  run_brief
  [ "$code" = 0 ] || { fail "task brief exited $code: $err"; return; }
  [ "$(printf '%s\n' "$out" | grep -c '')" = 4 ] || fail "it did not give a first line and the three parts: $out"
  printf '%s\n' "$out" | sed -n 1p | grep -Eq "^Brief of ABC-122's build agent, made [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$" ||
    fail "the first line does not name the card, its agent's phase and when the brief was made: $out"
  [ "$(printf '%s\n' "$out" | sed -n 2p)" = "Task: $BRIEF_TASK" ] || fail "the second line is not the task: $out"
  [ "$(printf '%s\n' "$out" | sed -n 3p)" = "So far: $BRIEF_SO_FAR" ] || fail "the third line is not what has happened so far, on one line: $out"
  [ "$(printf '%s\n' "$out" | sed -n 4p)" = "Now: $BRIEF_NOW" ] || fail "the fourth line is not what the agent is doing now: $out"
  case $out in *'Here is the brief'* | *'Shall I go on'*) fail "it gave more than the brief: $out" ;; esac
  [ -z "$err" ] || fail "it said something on stderr: $err"
  run_brief --json --refresh
  [ "$code" = 0 ] || fail "task brief --json exited $code: $err"
  [ "$(printf '%s\n' "$out" | grep -c '')" = 1 ] || fail "--json is not one line: $out"
  [ "$(bj .task)" = "$BRIEF_TASK" ] && [ "$(bj .so_far)" = "$BRIEF_SO_FAR" ] && [ "$(bj .now)" = "$BRIEF_NOW" ] ||
    fail "--json does not give the three parts: $out"
  [[ $(bj .at) =~ $UTC_RE ]] || fail "--json does not say when the brief was made: $out"
  [ "$(bj '.space + " " + .card + " " + .phase + " " + .session')" = "demo ABC-122 build $BUILD" ] ||
    fail "--json does not name the card, and its agent's phase and session: $out"
  [ "$(bj .kept)" = false ] && [ "$(bj .why)" = null ] || fail "--json says a new brief is kept, or why there is none: $out"
  case $out in *'Here is the brief'* | *'Shall I go on'*) fail "--json gave more than the brief: $out" ;; esac
  # The prompt.
  [ "$(head -n 1 "$TMP/brief-prompt")" = '/brief ocnus task brief demo ABC-122' ] ||
    fail "the prompt does not start with the brief skill and ocnus task brief: $(head -n 1 "$TMP/brief-prompt")"
  local part
  part=$(prompt_part 'ocnus task log demo ABC-122')
  printf '%s\n' "$part" | grep -Eq '  new +done, then define$' && printf '%s\n' "$part" | grep -Eq '  start +done, then build$' ||
    fail "the prompt does not hold the card's log: $part"
  part=$(prompt_part 'ocnus linear read ABC-122')
  case $part in
    *'ABC-122  Export orders as CSV'*'Parent: ABC-100  Orders'*'Managers keep asking for Export orders as CSV.'*) ;;
    *) fail "the prompt does not hold the card from Linear: $part" ;;
  esac
  part=$(prompt_part "ocnus linear read ABC-100, ABC-122's parent")
  case $part in
    *'ABC-100  Orders'*'ABC-121  Done  Orders list'*'ABC-122  In Progress  Export orders as CSV'*'ABC-123  Todo  Print orders'*) ;;
    *) fail "the prompt does not hold the card's parent from Linear, with its slices: $part" ;;
  esac
  part=$(prompt_part "The commits on the task's branch")
  case $part in
    *'api, on feat/abc-122-export-orders-as-csv: git log --oneline origin/main..HEAD'*'feat: export the orders as CSV'*) ;;
    *) fail "the prompt does not hold the commits on the task's branch: $part" ;;
  esac
}

# A card's ID is taken in any case, and a brief needs a space and a card.
# Nothing else is taken, and claude is not run for what is refused.
task_brief_takes_a_space_and_a_card() {
  brief_demo
  local args
  BRIEF_CARD=abc-122 run_brief
  [ "$code" = 0 ] || fail "a card in lower case was refused: $err"
  printf '%s\n' "$out" | sed -n 1p | grep -q "^Brief of ABC-122's build agent" || fail "the card is not in its usual form: $out"
  rm -f "$TMP/brief-runs"
  for args in '' 'demo' 'demo abc' 'nope ABC-122' 'demo ABC-122 --yaml' 'demo ABC-122 ABC-123' 'demo ABC-122 -r'; do
    # shellcheck disable=SC2086
    if out=$("$E" task brief $args 2>&1); then fail "task brief $args exited zero: $out"; fi
    case $args in
      '' | *--yaml | *ABC-123 | *-r)
        case $out in *'usage: ocnus task brief <space> <card> [--json] [--refresh]'*) ;; *) fail "task brief $args did not give the usage: $out" ;; esac ;;
      demo) case $out in *'which card?'*) ;; *) fail "task brief demo did not ask which card: $out" ;; esac ;;
      'demo abc') case $out in *'not a card ID'*) ;; *) fail "task brief demo abc did not say it is not a card: $out" ;; esac ;;
      nope*) case $out in *"no ocnus space called 'nope'"*) ;; *) fail "task brief nope did not say there is no such space: $out" ;; esac ;;
    esac
  done
  [ "$(brief_runs)" = 0 ] || fail "claude was run for what was refused"
  out=$("$E" task 2>&1) || true
  case $out in
    *'ocnus task brief <space> <card> [--json] [--refresh]'*) ;;
    *) fail "the task command's usage does not name task brief: $out" ;;
  esac
}

# --- it changes nothing but the brief it keeps ------------------------------

# Getting a brief changes nothing but the brief ocnus keeps. claude runs on a
# copy of the recorded session, forked and never saved, with no tools, and
# not on the session itself; nothing is sent to the agent's tab, as hc is
# asked only what task log asks it; Linear is sent no change; no hand-off is
# recorded, and task log reads the same but for its times; and the
# transcript, the worktree and its branch are as they were.
task_brief_changes_nothing_but_the_kept_brief() {
  brief_demo
  local rows sessions log transcript status head asked
  rows=$(brief_q 'select * from handoffs order by id')
  sessions=$(brief_q 'select * from sessions order by id')
  log=$("$E" task log demo ABC-122 --json | jq -cS 'del(.waiting, .agent.for, .agent.seconds) | .steps |= map(del(.took, .short, .seconds, .waiting))')
  transcript=$(cksum < "$BUILD_FILE")
  status=$(git -C "$WT" status --porcelain)
  head=$(git -C "$WT" rev-parse HEAD)
  rm -f "$TMP/hc-calls.log"
  "$E" task log demo ABC-122 >/dev/null
  asked=$(hc_calls | sort -u)
  rm -f "$TMP/hc-calls.log" "$TMP/curl-calls.log"
  run_brief
  [ "$code" = 0 ] || { fail "task brief exited $code: $err"; return; }
  local a
  for a in -p "--resume=$BUILD" --fork-session --no-session-persistence --tools= --strict-mcp-config; do
    brief_given "$a" || fail "claude was not given $a: $(brief_argv)"
  done
  jq -e '[.[] | select(. == "--continue" or startswith("--session-id") or (startswith("--resume") and . != "--resume=" + $s))] == []' \
    --arg s "$BUILD" "$TMP/brief-argv.json" >/dev/null || fail "claude was given another session to run: $(brief_argv)"
  [ "$(hc_calls | sort -u)" = "$asked" ] ||
    fail "hc was asked more than task log asks it: $(diff <(printf '%s\n' "$asked") <(hc_calls | sort -u))"
  ! hc_calls | grep -q '^send ' || fail "something was sent to the agent's tab: $(hc_calls)"
  [ -z "$(changes_sent)" ] || fail "Linear was asked to change a card: $(changes_sent)"
  [ "$(brief_q 'select * from handoffs order by id')" = "$rows" ] || fail "the hand-offs changed: $(brief_q 'select * from handoffs')"
  [ "$(brief_q 'select * from sessions order by id')" = "$sessions" ] || fail "a session was recorded: $(brief_q 'select * from sessions')"
  [ "$("$E" task log demo ABC-122 --json | jq -cS 'del(.waiting, .agent.for, .agent.seconds) | .steps |= map(del(.took, .short, .seconds, .waiting))')" = "$log" ] ||
    fail "task log reads otherwise after the brief"
  [ "$(cksum < "$BUILD_FILE")" = "$transcript" ] || fail "the session's transcript changed"
  [ "$(git -C "$WT" status --porcelain)" = "$status" ] || fail "the worktree changed: $(git -C "$WT" status --porcelain)"
  [ "$(git -C "$WT" rev-parse HEAD)" = "$head" ] || fail "a commit was made: $(git -C "$WT" log --oneline -3)"
  [ "$(brief_q 'select count(*) from briefs')" = 1 ] || fail "the brief was not kept: $(brief_q 'select * from briefs')"
}

# --- the newest agent, whatever it is doing ---------------------------------

# The brief is of the card's newest agent: its write-up agent until task
# build has started one, then the build agent started last, and still that
# one's conversation after task build --continue, which continues it by its
# ID. It is given whatever the agent is doing: working, waiting on a
# permission prompt, stopped without handing off, or with its tab closed. The
# prompt's log is the log task log prints then, which ends with what Herdr
# sees of the agent.
task_brief_is_of_the_newest_agent() {
  brief_machine
  linear_has_the_cards
  brief_written_up
  run_brief
  [ "$code" = 0 ] || fail "task brief exited $code after task new: $err"
  brief_given "--resume=$WRITEUP" || fail "after task new, claude did not resume the write-up session: $(brief_argv)"
  printf '%s\n' "$out" | sed -n 1p | grep -q "^Brief of ABC-122's write-up agent" || fail "it did not name the write-up agent: $out"
  brief_started
  brief_built
  local first=$BUILD second
  run_brief
  [ "$code" = 0 ] || fail "task brief exited $code after task build: $err"
  brief_given "--resume=$first" || fail "after task build, claude did not resume the build session: $(brief_argv)"
  printf '%s\n' "$out" | sed -n 1p | grep -q "^Brief of ABC-122's build agent" || fail "it did not name the build agent: $out"
  brief_built
  second=$BUILD
  [ "$second" != "$first" ] || fail "the build agent started again has the session of the one before"
  run_brief
  brief_given "--resume=$second" || fail "after a second task build, claude did not resume the second session: $(brief_argv)"
  (cd "$WT" && "$E" task build demo ABC-122 --continue msg >/dev/null 2>"$TMP/err") || fail "task build --continue exited non-zero: $(cat "$TMP/err")"
  [ "$(tail -n 1 "$TMP/agent-calls.jsonl" | jq -c '.[-2:]')" = "[\"--resume=$second\",\"msg\"]" ] ||
    fail "task build --continue did not continue the second session with the message: $(tail -n 1 "$TMP/agent-calls.jsonl")"
  run_brief --refresh
  [ "$code" = 0 ] || fail "task brief exited $code after task build --continue: $err"
  brief_given "--resume=$second" || fail "after task build --continue, claude did not resume the second session: $(brief_argv)"
  local state want log last
  core_terminals abc-122-export-orders-as-csv:t1
  for state in working blocked stopped closed; do
    case $state in
      working) hc_term t1 working; want='' ;;
      blocked) hc_term t1 blocked permission; want='    now: agent waiting on a permission prompt' ;;
      stopped) hc_term t1 idle; want='    now: agent stopped without handing off' ;;
      closed) rm -f "$TMP/hc-ls.json" "$TMP/hc-get-t1.json"; want='    now: agent not running' ;;
    esac
    run_brief --refresh
    [ "$code" = 0 ] || { fail "with the agent $state, task brief exited $code: $err"; continue; }
    [ "$(printf '%s\n' "$out" | sed -n 4p)" = "Now: $BRIEF_NOW" ] || fail "with the agent $state, no brief was given: $out"
    log=$("$E" task log demo ABC-122)
    last=$(prompt_part 'ocnus task log demo ABC-122' | tail -n 1 | without_for)
    [ "$last" = "$(printf '%s\n' "$log" | tail -n 1 | without_for)" ] ||
      fail "with the agent $state, the prompt's log does not end as task log does: '$last', not '$(printf '%s\n' "$log" | tail -n 1)'"
    if [ -n "$want" ]; then
      [ "$last" = "$want" ] || fail "with the agent $state, the prompt's log does not end with '$want': '$last'"
    else
      case $last in *now:*) fail "with the agent $state, the prompt's log ends with a now: line: '$last'" ;; esac
    fi
  done
}

# --- a merged card ----------------------------------------------------------

# A card that has merged, with its task finished, still gets a brief, of its
# build agent's session, while Claude Code keeps its transcript. The last row
# of the prompt's log is the merge, as the brief skill says: only what the
# agents used comes under it, on indented lines. The prompt says there is no
# task folder for the commits.
task_brief_gives_a_merged_cards_brief() {
  brief_demo
  brief_q "insert into handoffs (at, space, card, step, status, question, options) values
      (strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-3 minutes'), 'demo', 'ABC-122', 'pr', 'needs-human', 'Merge them.', 'merged | stop');
    insert into handoffs (at, space, card, step, status, answer) values
      (strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-1 minutes'), 'demo', 'ABC-122', 'pr', 'answered', 'merged on GitHub');
    insert into handoffs (at, space, card, step, status, next) values
      (strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-1 minutes'), 'demo', 'ABC-122', 'pr', 'done', 'merged');" >/dev/null
  git -C "$HOME/Dev/api" worktree remove --force "$WT" && rm -rf "$T" || fail "could not remove the task as task finish does"
  run_brief
  [ "$code" = 0 ] || { fail "task brief exited $code for a merged card: $err"; return; }
  brief_given "--resume=$BUILD" || fail "claude did not resume the build session: $(brief_argv)"
  [ "$(printf '%s\n' "$out" | sed -n 4p)" = "Now: $BRIEF_NOW" ] || fail "no brief was given: $out"
  prompt_part 'ocnus task log demo ABC-122' | grep -v '^ ' | tail -n 1 | grep -Eq '  pr +done, then merged( |$)' ||
    fail "the last row of the prompt's log is not the merge: $(prompt_part 'ocnus task log demo ABC-122')"
  case $(prompt_part "The commits on the task's branch") in
    *'ABC-122 has no task on this machine'*) ;;
    *) fail "the prompt does not say the task is not there: $(prompt_part "The commits on the task's branch")" ;;
  esac
}

# --- paid for as the agents are, and kept -----------------------------------

# On the subscription, claude starts with neither Anthropic variable, though
# both are exported where ocnus runs, and with no --settings=, on haiku at
# low effort, in the space's folder.
task_brief_runs_on_the_subscription() {
  brief_demo
  export ANTHROPIC_API_KEY=$BRIEF_EXPORTED_KEY ANTHROPIC_AUTH_TOKEN=made-up-token
  run_brief
  [ "$code" = 0 ] || { fail "task brief exited $code: $err"; return; }
  ! grep -Eq '^ANTHROPIC_(API_KEY|AUTH_TOKEN)=' "$TMP/brief-environ" ||
    fail "claude started with an Anthropic variable: $(grep '^ANTHROPIC_' "$TMP/brief-environ")"
  jq -e '[.[] | select(startswith("--settings"))] == []' "$TMP/brief-argv.json" >/dev/null ||
    fail "claude was given --settings= on the subscription: $(brief_argv)"
  brief_given --model=haiku && brief_given --effort=low || fail "claude was not run on haiku at low effort: $(brief_argv)"
  [ "$(cat "$TMP/brief-folder")" = "$(cd -P "$P/demo" && pwd)" ] || fail "claude ran in $(cat "$TMP/brief-folder"), not the space's folder"
}

# Run from inside a Claude Code session, as when the human asks an agent for
# another card's brief, claude starts without that session's variables, but
# with CLAUDE_CONFIG_DIR, where the skills are and its transcripts are kept.
task_brief_leaves_a_claude_sessions_variables_out() {
  in_claude_session
  brief_demo
  run_brief
  [ "$code" = 0 ] || { fail "task brief exited $code: $err"; return; }
  local leaked
  leaked=$(grep '^CLAUDE' "$TMP/brief-environ" | grep -v '^CLAUDE_CONFIG_DIR=') || true
  [ -z "$leaked" ] || fail "claude started with the session's variables: $(printf '%s' "$leaked" | tr '\n' ' ')"
  grep -qxF "CLAUDE_CONFIG_DIR=$CLAUDE_CONFIG_DIR" "$TMP/brief-environ" || fail "claude did not get CLAUDE_CONFIG_DIR"
  case $BUILD_FILE in "$CLAUDE_CONFIG_DIR"/*) ;; *) fail "the transcript is not in CLAUDE_CONFIG_DIR: $BUILD_FILE" ;; esac
}

# With billing on api, claude starts with an apiKeyHelper that prints the
# saved key, and the key is in no argument, no variable and no prompt. With
# no key saved, it stops before claude is run, and says how to save one.
task_brief_runs_on_the_api_key() {
  brief_demo
  printf '%s\n' "$BRIEF_SAVED_KEY" | "$E" billing key >/dev/null || fail "could not save an Anthropic key"
  "$E" billing api >/dev/null || fail "billing api exited non-zero"
  export ANTHROPIC_API_KEY=$BRIEF_EXPORTED_KEY ANTHROPIC_AUTH_TOKEN=made-up-token
  run_brief
  [ "$code" = 0 ] || { fail "task brief exited $code on api: $err"; return; }
  local helper said f
  helper=$(jq -r '[.[] | select(startswith("--settings="))] | if length == 1 then .[0] | ltrimstr("--settings=") | fromjson
    | select(keys == ["apiKeyHelper"]) | .apiKeyHelper else empty end' "$TMP/brief-argv.json" 2>/dev/null)
  [ -n "$helper" ] || fail "claude was not given an apiKeyHelper alone: $(brief_argv)"
  case $helper in *"$REPO/cli/ocnus"*) ;; *) fail "the apiKeyHelper does not run the case's ocnus: $helper" ;; esac
  said=$(sh -c "$helper" 2>&1) || fail "the apiKeyHelper exited non-zero: $said"
  [ "$said" = "$BRIEF_SAVED_KEY" ] || fail "the apiKeyHelper did not print the saved key: $said"
  for f in "$TMP/brief-argv.json" "$TMP/brief-environ" "$TMP/brief-prompt"; do
    ! grep -qF "$BRIEF_SAVED_KEY" "$f" || fail "the saved key is in ${f##*/}"
  done
  ! grep -Eq '^ANTHROPIC_(API_KEY|AUTH_TOKEN)=' "$TMP/brief-environ" || fail "claude started with an Anthropic variable on api"
  rm -f "$(env_file)" "$TMP/brief-runs"
  run_brief --refresh
  [ "$code" = 1 ] || fail "task brief exited $code on api with no key saved"
  case $err in *'ocnus billing key'*) ;; *) fail "it did not say how to save a key: $err" ;; esac
  [ "$(brief_runs)" = 0 ] || fail "claude was run on api with no key saved"
}

# The brief is made on haiku at low effort, or on the model OCNUS_BRIEF_MODEL
# names, exported or in the env file. One that is not a model stops it
# before claude is run.
task_brief_runs_on_the_model_asked_for() {
  brief_demo
  OCNUS_BRIEF_MODEL=sonnet run_brief
  [ "$code" = 0 ] || fail "task brief exited $code with OCNUS_BRIEF_MODEL=sonnet: $err"
  brief_given --model=sonnet && brief_given --effort=low || fail "claude was not run on sonnet at low effort: $(brief_argv)"
  printf 'OCNUS_BRIEF_MODEL=claude-opus-5-5\n' >> "$(env_file)"
  run_brief --refresh
  brief_given --model=claude-opus-5-5 || fail "claude was not run on the env file's model: $(brief_argv)"
  rm -f "$TMP/brief-runs"
  OCNUS_BRIEF_MODEL=gpt-5 run_brief --refresh
  [ "$code" = 1 ] || fail "task brief exited $code with OCNUS_BRIEF_MODEL=gpt-5"
  case $err in *"OCNUS_BRIEF_MODEL is 'gpt-5'"*) ;; *) fail "it did not say OCNUS_BRIEF_MODEL is not a model: $err" ;; esac
  [ "$(brief_runs)" = 0 ] || fail "claude was run on a model that is not one"
}

# The last brief is kept. Asked again before the card's next hand-off, the
# command gives the kept one, saying when it was made, with no model call.
# Once another hand-off is recorded, with --refresh, and once the build agent
# is started again, it makes a new one.
task_brief_keeps_the_last_brief() {
  brief_demo
  run_brief --json
  [ "$code" = 0 ] || { fail "task brief exited $code: $err"; return; }
  local first=$out at
  at=$(bj .at)
  run_brief --json
  [ "$(bj .kept)" = true ] || fail "asked again, it did not give the kept brief: $out"
  [ "$(printf '%s' "$out" | jq -c 'del(.kept)')" = "$(printf '%s' "$first" | jq -c 'del(.kept)')" ] ||
    fail "the kept brief is not the one it made: $out, not $first"
  run_brief
  [ "$code" = 0 ] || fail "task brief exited $code with a brief kept: $err"
  [ "$(printf '%s\n' "$out" | sed -n 1p)" = "Brief of ABC-122's build agent, kept from $at: no hand-off since, so no model call (--refresh makes a new one)" ] ||
    fail "it did not say the brief is the kept one, and when it was made: $out"
  [ "$(printf '%s\n' "$out" | sed -n 4p)" = "Now: $BRIEF_NOW" ] || fail "it did not give the kept brief: $out"
  [ "$(brief_runs)" = 1 ] || fail "claude ran $(brief_runs) times, not once, for a brief kept"
  printf 'step: build\nstatus: done\nnext: review\nsummary: Built the export.\n' | "$E" task handoff demo ABC-122 >/dev/null ||
    fail "could not record a hand-off"
  run_brief --json
  [ "$(brief_runs)" = 2 ] && [ "$(bj .kept)" = false ] || fail "after another hand-off, it did not make a new brief: $out"
  run_brief --json --refresh
  [ "$(brief_runs)" = 3 ] && [ "$(bj .kept)" = false ] || fail "with --refresh, it did not make a new brief: $out"
  run_brief
  [ "$(brief_runs)" = 3 ] || fail "after --refresh, it did not keep the new brief"
  brief_built
  run_brief --json
  [ "$(brief_runs)" = 4 ] && [ "$(bj .session)" = "$BUILD" ] || fail "with the build agent started again, it did not make a new brief: $out"
  brief_given "--resume=$BUILD" || fail "the new brief is not of the new build agent: $(brief_argv)"
}

# --- no session, or a failure -----------------------------------------------

# With no session to brief from, the command gives no brief, says why on
# stderr, and in why with --json, with the parts null, and exits 1, without
# running claude: for a card no agent was started on, one whose agent was
# started in another harness, and one whose transcript Claude Code no longer
# keeps.
task_brief_says_why_there_is_none() {
  brief_demo
  stub codex
  OCNUS_HARNESS=codex "$E" task new demo ABC-7 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero for codex: $(cat "$TMP/err")"
  rm -f "$BUILD_FILE"
  local card want phase session
  for card in ABC-9 ABC-7 ABC-122; do
    case $card in
      ABC-9) want="ocnus has recorded no Claude Code session of ABC-9's agent" phase=null session=null ;;
      ABC-7) want="ABC-7's write-up agent was started in codex, not claude" phase=write-up session=null ;;
      ABC-122) want="Claude Code no longer keeps the transcript of ABC-122's build session, $BUILD" phase=build session=$BUILD ;;
    esac
    BRIEF_CARD=$card run_brief
    [ "$code" = 1 ] || fail "$card: task brief exited $code, not 1: $out"
    [ -z "$out" ] || fail "$card: it printed a brief: $out"
    case $err in "ocnus: $want"*) ;; *) fail "$card: it did not say '$want' on stderr: $err" ;; esac
    BRIEF_CARD=$card run_brief --json
    [ "$code" = 1 ] || fail "$card: task brief --json exited $code, not 1: $out"
    case $(bj .why) in "$want"*) ;; *) fail "$card: --json's why is not '$want': $out" ;; esac
    [ "$(bj '[.task, .so_far, .now, .at] | map(tostring) | join(" ")')" = 'null null null null' ] ||
      fail "$card: --json gives a part of a brief: $out"
    [ "$(bj '.phase // "null"') $(bj '.session // "null"') $(bj .kept)" = "$phase $session false" ] ||
      fail "$card: --json does not give the agent's phase and session as they are: $out"
  done
  [ "$(brief_runs)" = 0 ] || fail "claude was run with no session to brief from"
}

# When claude exits non-zero, answers with an error, or answers with no brief,
# as where /brief is not expanded, the command says so, with what Claude Code
# said, and exits 1. No brief is kept, so the next call runs claude again.
task_brief_says_when_claude_could_not_make_it() {
  brief_demo
  echo 1 > "$TMP/brief-exit"
  printf 'No conversation found with session ID: %s\n' "$BUILD" > "$TMP/brief-stderr"
  run_brief
  [ "$code" = 1 ] || fail "task brief exited $code with claude exiting 1"
  case $err in *"No conversation found with session ID: $BUILD"*) ;; *) fail "it did not say what claude said: $err" ;; esac
  run_brief --json
  [ "$code" = 1 ] || fail "task brief --json exited $code with claude exiting 1"
  case $(bj .why) in *'No conversation found with session ID'*) ;; *) fail "--json's why is not what claude said: $out" ;; esac
  [ "$(bj .task)" = null ] || fail "--json gives a part of a brief: $out"
  [ "$(brief_runs)" = 2 ] || fail "claude was not run again: $(brief_runs) runs"
  rm -f "$TMP/brief-exit"
  printf '%s\n' "$NO_SKILL_ANSWER" > "$TMP/brief-answer"
  run_brief
  [ "$code" = 1 ] || fail "task brief exited $code with an answer that is no brief: $out"
  case $err in *"$NO_SKILL_ANSWER"*) ;; *) fail "it did not say what claude answered: $err" ;; esac
  run_brief
  [ "$(brief_runs)" = 4 ] || fail "claude was not run again after an answer that is no brief: $(brief_runs) runs"
  : > "$TMP/brief-is-error"
  printf 'Credit balance is too low\n' > "$TMP/brief-answer"
  run_brief
  [ "$code" = 1 ] || fail "task brief exited $code with an answer marked as an error"
  case $err in *'Credit balance is too low'*) ;; *) fail "it did not say what claude answered: $err" ;; esac
  [ "$(brief_q "select count(*) from sqlite_master where name = 'briefs'")" = 0 ] || [ "$(brief_q 'select count(*) from briefs')" = 0 ] ||
    fail "a brief was kept: $(brief_q 'select * from briefs')"
  rm -f "$TMP/brief-is-error"
  printf '%s\n' "$BRIEF_ANSWER" > "$TMP/brief-answer"
  run_brief
  [ "$code" = 0 ] || fail "task brief exited $code once claude answered with a brief: $err"
}

# A card with a kept brief whose transcript Claude Code has since dropped
# still gets the kept one, until its next hand-off.
task_brief_keeps_a_brief_whose_transcript_has_gone() {
  brief_demo
  run_brief
  [ "$code" = 0 ] || { fail "task brief exited $code: $err"; return; }
  rm -f "$BUILD_FILE"
  run_brief
  [ "$code" = 0 ] || fail "task brief exited $code with a brief kept and no transcript: $err"
  printf '%s\n' "$out" | sed -n 1p | grep -q ', kept from ' || fail "it did not give the kept brief: $out"
  printf 'step: build\nstatus: done\nnext: review\nsummary: Built the export.\n' | "$E" task handoff demo ABC-122 >/dev/null ||
    fail "could not record a hand-off"
  run_brief
  [ "$code" = 1 ] || fail "task brief exited $code after the next hand-off, with no transcript"
  case $err in *'no longer keeps the transcript'*) ;; *) fail "it did not say the transcript has gone: $err" ;; esac
  [ "$(brief_runs)" = 1 ] || fail "claude ran $(brief_runs) times, not once"
}

# --- the docs ---------------------------------------------------------------

# The help and README say how to get an agent's brief from outside its tab,
# that a new one is a model call, when the kept one is given again, and
# --refresh. herdr/README.md names each key of task brief's JSON, read from the
# JSON itself. The glossary's Brief covers a brief made this way, and no longer
# says a brief is in the session only.
task_brief_is_in_the_docs() {
  local help tasks key glossary
  help=$("$E" help) || fail "help exited non-zero"
  case $help in *'ocnus task brief <space> <card> [--json] [--refresh]'*) ;; *) fail "ocnus help does not list task brief" ;; esac
  tasks=$(awk '/^## / { on = ($0 == "## Tasks") } on' "$ROOT/README.md")
  for key in 'ocnus task brief my-space ABC-122' 'A new brief is a model call' 'gives the kept one' '`--refresh`'; do
    case $tasks in *"$key"*) ;; *) fail "README.md's Tasks section does not say: $key" ;; esac
  done
  brief_demo
  run_brief --json
  [ "$code" = 0 ] || { fail "task brief --json exited $code: $err"; return; }
  for key in $(bj 'keys[]'); do
    grep -qF "\`$key\`" "$ROOT/herdr/README.md" || fail "herdr/README.md does not name task brief's key \`$key\`"
  done
  glossary=$(awk '/^## / { on = ($0 == "## Brief") } on' "$ROOT/GLOSSARY.md")
  case $glossary in *'ocnus task brief'*) ;; *) fail "the glossary's Brief does not name ocnus task brief: $glossary" ;; esac
  case $glossary in *'in the session only'*) fail "the glossary's Brief still says a brief is in the session only" ;; esac
}

CASES="task_brief_gives_the_agents_brief task_brief_takes_a_space_and_a_card
  task_brief_changes_nothing_but_the_kept_brief task_brief_is_of_the_newest_agent
  task_brief_gives_a_merged_cards_brief task_brief_runs_on_the_subscription
  task_brief_leaves_a_claude_sessions_variables_out task_brief_runs_on_the_api_key
  task_brief_runs_on_the_model_asked_for task_brief_keeps_the_last_brief
  task_brief_says_why_there_is_none task_brief_says_when_claude_could_not_make_it
  task_brief_keeps_a_brief_whose_transcript_has_gone task_brief_is_in_the_docs"
