# Tests for the questions that wait on the human (cli/lib/asks.sh): `task
# asks`, which lists them, `task answer`, which answers one with no one typing
# in the agent's tab, and `task hold`, the hook behind a permission prompt.
# They run against the real sqlite3, jq and git, with stand-ins for hc, gh
# and sleep. Sourced by test/run.sh.

# One statement against the hand-off store.
store_q() { sqlite3 -init /dev/null -batch "$HOME/.config/ocnus/ocnus.db" "$1" 2>&1; }
# The id of the latest hand-off of the card $1 in demo: a question's id, while
# that hand-off is one.
row_id() { store_q "select id from handoffs where space = 'demo' and card = '$1' order by id desc limit 1"; }
# Every row of the card $1 in demo, a line each, oldest first.
card_rows() { store_q "select step || ' ' || status || ' ' || coalesce(next, '') from handoffs where card = '$1' order by id"; }

# The real sleep, whatever stand-in the case has put on PATH.
real_sleep() { PATH=/usr/bin:/bin sleep "$1"; }

# A stand-in for sleep that logs the seconds it was given, as stub_sleep's
# does, and pauses a moment whatever they are: a fiftieth of a second for a
# hook that hold_start started, which names ASKS_PAUSE to what it runs, so
# that it does not spin, and a tenth for anything else, so that a wait of
# half a minute is soon over. An answer's second is five of its hook's, so
# the hook has many looks in which to take an option before the answer gives
# up, however busy the machine is.
stub_short_sleep() {
  printf '#!/usr/bin/env bash\necho "$*" >> "%s"\nPATH=/usr/bin:/bin exec sleep "${ASKS_PAUSE:-0.1}"\n' \
    "$TMP/sleep-calls.log" > "$TMP/bin/sleep"
  chmod +x "$TMP/bin/sleep"
}

# The space demo, with a stand-in for herdr-core that runs no terminal yet,
# and a sleep that is over at once.
asks_demo() {
  "$E" space new demo >/dev/null
  stub_core
  stub_short_sleep
  T=$P/demo/tasks
  ASKS_HOME=$HOME/.config/ocnus/asks
}

# Record the block $2 for the card $1 in demo, as its agent does.
hand() { printf '%s\n' "$2" | "$E" task handoff demo "$1" >/dev/null 2>&1 || fail "could not record a hand-off for $1: $2"; }

# The block a skill records, read from the skill itself: the first one in
# skills/$1/SKILL.md whose options line starts with $2, from its step line
# to its options line, with each hint in angle brackets on the question line
# put in place by $3, and no summary line.
skill_block() {
  awk -v first="options: $2" -v put="$3" '
    /^step: / { block = ""; on = 1 }
    on && /^summary: / { next }
    on && /^question: / { gsub(/<[^>]*>/, put) }
    on { block = block $0 "\n" }
    on && /^options: / { if (index($0, first) == 1) { printf "%s", block; exit } on = 0 }' \
    "$REPO/skills/$1/SKILL.md"
}

API_PR=https://github.com/acme/api/pull/7
WEB_PR=https://github.com/acme/web/pull/8

# ABC-1 waits on its approval, as sdlc-breakdown asks for it.
approval_waits() { hand ABC-1 "$(skill_block sdlc-breakdown approve ABC-1)"; }
# ABC-2 waits on a question of its agent's own, which sdlc-pr asks about a
# conflict, with a summary.
choice_waits() {
  hand ABC-2 'step: pr
status: needs-human
summary: The tests fail after the merge of main.
question: '"$WEB_PR"' is in conflict with main in app.ts. Keep both exports?
options: keep both exports | keep main'"'"'s | stop here'
}
# ABC-3 waits on its merge, as sdlc-pr asks for it, naming both pull requests.
merge_waits() { hand ABC-3 "$(skill_block sdlc-pr merged "$API_PR and $WEB_PR")"; }

# The tabs of the agents that asked, each with its agent's turn ended: t1 in
# ABC-1's write-up tab, which `task new` names after the card, t2 in ABC-2's
# task tab, and with any argument t3 in ABC-3's task tab too.
tabs_open() {
  if [ "$#" -gt 0 ]; then
    core_terminals ABC-1:t1 abc-2-fix-it:t2 abc-3-x:t3
    hc_term t3 done
  else
    core_terminals ABC-1:t1 abc-2-fix-it:t2
  fi
  hc_term t1 done
  hc_term t2 idle
}

# What hc says of the terminal $1 once it has taken a send, or once a wait on
# it has ended, as hc_term says it: the stand-in puts it in place then.
#   hc_after <terminal> <send|wait> <state> [<kind> [<agent|shell>]]
hc_after() {
  local t=$1 on=$2
  shift 2
  mv "$TMP/hc-get-$t.json" "$TMP/hc-get-$t.now"
  hc_term "$t" "$@"
  mv "$TMP/hc-get-$t.json" "$TMP/hc-get-$t.after-$on.json"
  mv "$TMP/hc-get-$t.now" "$TMP/hc-get-$t.json"
}

# What Claude Code hands a PermissionRequest hook: the Bash command $1 it
# asks to run, and its suggestions for allowing it from now on, the JSON list
# $2, or none.
permission_input() {
  jq -cn --arg cmd "$1" --argjson suggestions "${2:-[]}" '{session_id: "0b1c2d3e",
    transcript_path: "/tmp/t.jsonl", cwd: "/tmp", permission_mode: "default",
    hook_event_name: "PermissionRequest", tool_name: "Bash",
    tool_input: {command: $cmd, description: "Run the tests"}, permission_suggestions: $suggestions}'
}
# The suggestions Claude Code makes for a Bash command: a rule to add.
SUGGESTIONS='[{"type":"addRules","rules":[{"toolName":"Bash","ruleContent":"npm test:*"}],"behavior":"allow","destination":"localSettings"}]'

# Start the hook for the card $1 in the terminal $2 with the input $3, as
# Claude Code runs it beside a prompt, and wait until it has written its
# question. HOOK_PID is its process, HOOK_T its terminal and HOOK_ID its
# question's id, which is empty when it wrote none within 5 seconds.
hold_start() {
  local card=$1 n=0 f up
  up=$(printf '%s' "$1" | tr '[:lower:]' '[:upper:]')
  HOOK_T=$2 HOOK_ID=''
  printf '%s' "$3" > "$TMP/hook-in-$HOOK_T"
  HC_TERMINAL_ID=$HOOK_T ASKS_PAUSE=0.02 "$E" task hold demo "$card" < "$TMP/hook-in-$HOOK_T" \
    > "$TMP/hook-out-$HOOK_T" 2> "$TMP/hook-err-$HOOK_T" &
  HOOK_PID=$!
  while [ "$n" -lt 100 ]; do
    for f in "$ASKS_HOME/demo/$up"/p*.json; do
      [ -f "$f" ] && [ "$(jq -r .pid "$f" 2>/dev/null)" = "$HOOK_PID" ] || continue
      HOOK_ID=${f##*/}
      HOOK_ID=${HOOK_ID%.json}
      return 0
    done
    real_sleep 0.05
    n=$((n + 1))
  done
  fail "the hook for $card wrote no question within 5 seconds: $(cat "$TMP/hook-err-$HOOK_T")"
}
# Whether the process $1 has ended within 5 seconds.
ended() {
  local n=0
  while kill -0 "$1" 2>/dev/null; do
    [ "$n" -lt 100 ] || return 1
    real_sleep 0.05
    n=$((n + 1))
  done
}
# Wait for the hook hold_start started to end, and leave what it printed in
# HOOK_OUT and its exit code in HOOK_CODE. One still waiting after 5 seconds
# is stopped, and the case fails. $1 says what the case is.
hold_ends() {
  ended "$HOOK_PID" || { kill "$HOOK_PID" 2>/dev/null; fail "$1: the hook did not end"; }
  HOOK_CODE=0
  wait "$HOOK_PID" 2>/dev/null || HOOK_CODE=$?
  HOOK_OUT=$(cat "$TMP/hook-out-$HOOK_T")
  [ ! -s "$TMP/hook-err-$HOOK_T" ] || fail "$1: the hook wrote to stderr: $(cat "$TMP/hook-err-$HOOK_T")"
}
# Stop the hooks given by their processes, at the end of a case that leaves
# one waiting.
hold_stop() {
  local pid
  for pid in "$@"; do
    kill -CONT "$pid" 2>/dev/null
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
  done
}
# Every file ocnus keeps for the questions, a line each, or nothing.
asks_files() { [ ! -d "$ASKS_HOME" ] || (cd "$ASKS_HOME" && find . -type f | LC_ALL=C sort); }

# ABC-3's task, as `task start` makes it: a real repo for each name given,
# in demo, whose origin is on GitHub as acme/<name>, with a worktree on the
# task's branch, feat/abc-3-x, in the task's folder. git turns the origin's
# URL into the repo's local origin, a bare repo beside it, so that it still
# fetches from there. And a stand-in for gh.
merge_task() {
  local r repo
  for r in "$@"; do
    repo=$HOME/Dev/$r
    mkdir -p "$HOME/Dev"
    git init -q -b main "$repo.seed"
    git -C "$repo.seed" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
    git clone -q --bare "$repo.seed" "$repo.origin.git"
    git clone -q "$repo.origin.git" "$repo"
    rm -rf "$repo.seed"
    "$E" space add demo "$repo" >/dev/null || fail "could not add the repo $r to demo"
    git -C "$repo" worktree add -q --no-track -b feat/abc-3-x "$T/abc-3-x/$r" main ||
      fail "could not make the task's worktree of $r"
    git -C "$repo" config "url.$repo.origin.git.insteadOf" "https://github.com/acme/$r.git"
    git -C "$repo" remote set-url origin "https://github.com/acme/$r.git"
  done
  stub_gh
}
# How many times ocnus's watch on the merges was woken: each `hc run` of it.
watch_wakes() { grep -cF '"ocnus-merges"' "$TMP/hc-runs.jsonl" 2>/dev/null || true; }

# Run `task answer` with the arguments given, leaving what it said in OUT and
# its exit code in CODE.
answer() {
  CODE=0
  OUT=$("$E" task answer "$@" 2>&1) || CODE=$?
}
# Fail unless the answer was refused: a non-zero exit, with $2 in what it
# said. $1 says what the case is.
refused_with() {
  [ "$CODE" != 0 ] || fail "$1: task answer exited zero: $OUT"
  case $OUT in *"$2"*) ;; *) fail "$1: did not say '$2': $OUT" ;; esac
}

# The sends made through the stand-in hc, a line each: the terminal, then the
# text. And every call that types into a terminal, send or keys.
hc_sends() { grep '^send ' "$TMP/hc-calls.log" 2>/dev/null | sed 's/^send //' || true; }
hc_typed() { grep -E '^(send|keys) ' "$TMP/hc-calls.log" 2>/dev/null || true; }

# Run `task asks demo --json` into ASKS, and fail when it exits non-zero or
# does not print JSON.
asks_json() {
  ASKS=$("$E" task asks demo --json 2>&1) || fail "task asks --json exited non-zero: $ASKS"
  printf '%s' "$ASKS" | jq -e . >/dev/null 2>&1 || fail "task asks --json did not print JSON: $ASKS"
}
# A value of the question of the card $1 in ASKS, as jq prints the filter $2.
ask_of() { printf '%s' "$ASKS" | jq -c --arg c "$1" ".questions[] | select(.card == \$c) | $2" 2>&1; }

# --- the list ---------------------------------------------------------------

# With no question waiting, in a space with no hand-offs or with none that
# waits, `task asks` says so and the JSON's list is empty. Before this change
# there was no such command.
asks_says_when_none_waits() {
  asks_demo
  local out
  out=$("$E" task asks demo 2>&1) || fail "task asks exited non-zero with no store: $out"
  [ "$out" = "No questions waiting on you in 'demo'." ] || fail "did not say that none waits, with no store: $out"
  out=$("$E" task asks demo --json 2>&1) || fail "task asks --json exited non-zero with no store: $out"
  [ "$out" = '{"space":"demo","questions":[]}' ] || fail "the JSON's list is not empty, with no store: $out"
  hand ABC-1 'step: define
status: done
next: plan
summary: Set the type to fix.'
  out=$("$E" task asks demo 2>&1) || fail "task asks exited non-zero: $out"
  [ "$out" = "No questions waiting on you in 'demo'." ] || fail "did not say that none waits: $out"
  out=$("$E" task asks --json demo 2>&1) || fail "task asks --json exited non-zero: $out"
  [ "$out" = '{"space":"demo","questions":[]}' ] || fail "the JSON's list is not empty: $out"
  # A question that has been answered no longer waits.
  approval_waits
  hand ABC-1 'step: breakdown
status: answered
answer: approve'
  out=$("$E" task asks demo --json 2>&1) || fail "task asks --json exited non-zero: $out"
  [ "$out" = '{"space":"demo","questions":[]}' ] || fail "listed a question that was answered: $out"
}

# It takes a space and --json alone, and names what it was given wrongly.
asks_checks_its_arguments() {
  asks_demo
  local out
  out=$("$E" task asks 2>&1) && fail "task asks exited zero with no space"
  case $out in *'usage: ocnus task asks <space> [--json]'*) ;; *) fail "no usage with no space: $out" ;; esac
  out=$("$E" task asks demo extra 2>&1) && fail "task asks exited zero with a word too many"
  case $out in *'usage: ocnus task asks <space> [--json]'*) ;; *) fail "no usage with a word too many: $out" ;; esac
  out=$("$E" task asks demo --all 2>&1) && fail "task asks exited zero with an option it does not have"
  out=$("$E" task asks nope 2>&1) && fail "task asks exited zero for a space that is not there"
  case $out in *"no ocnus space called 'nope'"*) ;; *) fail "did not say there is no such space: $out" ;; esac
  out=$("$E" task frob 2>&1) && fail "'task frob' exited zero"
  case $out in *'ocnus task asks <space> [--json]'*'ocnus task answer <space> <card> <question> <answer>'*) ;;
    *) fail "the usage of task does not name task asks and task answer: $out" ;; esac
  out=$("$E" help 2>&1) || fail "help exited non-zero"
  case $out in *'ocnus task asks <space> [--json]'*'ocnus task answer <space> <card> <question> <answer>'*) ;;
    *) fail "the help does not name task asks and task answer" ;; esac
}

# One question of each hand-off kind waits in the space: an approval, a
# choice and a merge. `task asks` lists each with its card, its kind, its
# text, its options and when it was asked, oldest first, and --json gives the
# same to a program, the options as a list.
asks_lists_each_question() {
  asks_demo
  approval_waits
  choice_waits
  merge_waits
  tabs_open
  local out a c m
  a=$(row_id ABC-1) c=$(row_id ABC-2) m=$(row_id ABC-3)
  store_q "update handoffs set at = strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-10 minutes') where card = 'ABC-1';
    update handoffs set at = strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-2 hours') where card = 'ABC-2';" >/dev/null
  asks_json
  [ "$(printf '%s' "$ASKS" | jq -c '[.space, (.questions | map(.card))]')" = '["demo",["ABC-2","ABC-1","ABC-3"]]' ] ||
    fail "the JSON does not list the three cards, oldest first: $ASKS"
  [ "$(ask_of ABC-1 '[.id, .kind, .text, .options, .summary, .words, .running]')" = \
    "[\"$a\",\"approval\",\"Approve ABC-1 as specified, planned and broken down, and start its build phase?\",[\"approve\",\"change breakdown\",\"change plan\",\"change specification\"],null,true,true]" ] ||
    fail "wrong approval: $(ask_of ABC-1 .)"
  [ "$(ask_of ABC-2 '[.id, .kind, .text, .options, .summary, .words, .running]')" = \
    "[\"$c\",\"choice\",\"$WEB_PR is in conflict with main in app.ts. Keep both exports?\",[\"keep both exports\",\"keep main's\",\"stop here\"],\"The tests fail after the merge of main.\",true,true]" ] ||
    fail "wrong choice: $(ask_of ABC-2 .)"
  [ "$(ask_of ABC-3 '[.id, .kind, .options, .pulls, .words]')" = \
    "[\"$m\",\"merge\",[\"merge\",\"a change you want made\",\"stop here\"],[\"$API_PR\",\"$WEB_PR\"],true]" ] ||
    fail "wrong merge: $(ask_of ABC-3 .)"
  case $(ask_of ABC-3 .text) in "\"Merge $API_PR and $WEB_PR. ocnus's watch sees the merge on GitHub"*) ;;
    *) fail "the merge's text is not sdlc-pr's question: $(ask_of ABC-3 .text)" ;; esac
  # When each was asked: the hand-off's own time, and the seconds since.
  [ "$(ask_of ABC-1 .at)" = "\"$(store_q "select at from handoffs where id = $a")\"" ] ||
    fail "the approval's time is not its hand-off's: $(ask_of ABC-1 .at)"
  local secs
  secs=$(ask_of ABC-1 .seconds)
  [ "$secs" -ge 600 ] && [ "$secs" -lt 660 ] || fail "the approval was asked 10 minutes ago, not $secs seconds"
  secs=$(ask_of ABC-2 .seconds)
  [ "$secs" -ge 7200 ] && [ "$secs" -lt 7260 ] || fail "the choice was asked 2 hours ago, not $secs seconds"
  # Only a permission prompt names a tool, and only a merge its pull requests.
  [ "$(printf '%s' "$ASKS" | jq -c '[.questions[] | [has("tool"), has("pulls")]]')" = '[[false,false],[false,false],[false,true]]' ] ||
    fail "a question has a tool or pull requests that is not its kind's: $ASKS"

  out=$("$E" task asks demo 2>&1) || fail "task asks exited non-zero: $out"
  case $out in "Questions waiting on you in 'demo', oldest first"*) ;; *) fail "no heading: $out" ;; esac
  printf '%s\n' "$out" | grep -Eq "^ABC-2  choice  $c  asked [0-9T:Z-]+, 2h 00m ago\$" || fail "no line for the choice: $out"
  printf '%s\n' "$out" | grep -Eq "^ABC-1  approval  $a  asked [0-9T:Z-]+, 10m [0-9]{2}s ago\$" || fail "no line for the approval: $out"
  printf '%s\n' "$out" | grep -Eq "^ABC-3  merge  $m  asked [0-9T:Z-]+, [0-9]+s ago, agent not running\$" || fail "no line for the merge: $out"
  printf '%s\n' "$out" | grep -qxF '    Approve ABC-1 as specified, planned and broken down, and start its build phase?' ||
    fail "the approval's text is not listed: $out"
  printf '%s\n' "$out" | grep -qxF '    options: approve | change breakdown | change plan | change specification' ||
    fail "the approval's options are not listed: $out"
  printf '%s\n' "$out" | grep -qxF '    summary: The tests fail after the merge of main.' || fail "the choice's summary is not listed: $out"
  printf '%s\n' "$out" | grep -qxF "    options: keep both exports | keep main's | stop here" || fail "the choice's options are not listed: $out"
  printf '%s\n' "$out" | grep -qxF "    pull requests: $API_PR $WEB_PR" || fail "the merge's pull requests are not listed: $out"
  printf '%s\n' "$out" | grep -qxF '    options: merge | a change you want made | stop here' || fail "the merge's options are not listed: $out"
  case $out in *"ocnus task answer demo <card> <question> <answer>"*) ;; *) fail "does not say how to answer one: $out" ;; esac
  # The cards come in the same order as in the JSON.
  [ "$(printf '%s\n' "$out" | grep -E '^ABC-[0-9]+  ' | cut -d' ' -f1 | tr '\n' ' ')" = 'ABC-2 ABC-1 ABC-3 ' ] ||
    fail "the list is not oldest first: $out"
  # It only reads: nothing was typed into a terminal, and no row was added.
  [ -z "$(hc_typed)" ] || fail "task asks typed into a terminal: $(hc_typed)"
  [ "$(store_q 'select count(*) from handoffs')" = 3 ] || fail "task asks changed the store: $(store_q 'select count(*) from handoffs')"
  [ ! -e "$HOME/.config/ocnus/asks" ] || fail "task asks made a folder for questions"
}

# A permission prompt waits in two tabs. Claude Code runs the hook beside
# each, and `task asks` lists it with its tool and what it would do, and with
# three options when the prompt came with suggestions for allowing it from
# now on, and two when it did not. It is listed only while its hook waits and
# hc says its terminal is blocked: once the prompt is answered in the tab,
# the hook ends with no decision, and its question is gone.
asks_lists_a_permission_prompt() {
  asks_demo
  core_terminals abc-4-x:t4 abc-5-x:t5
  hc_term t4 blocked permission
  hc_term t5 blocked permission
  local with without pid4 pid5 out secs
  hold_start ABC-4 t4 "$(permission_input 'npm test -- asks' "$SUGGESTIONS")"
  with=$HOOK_ID pid4=$HOOK_PID
  hold_start abc-5 t5 "$(permission_input $'git status\ngit diff')"
  without=$HOOK_ID pid5=$HOOK_PID
  [ -n "$with" ] && [ -n "$without" ] || { hold_stop "$pid4" "$pid5"; return; }
  asks_json
  [ "$(ask_of ABC-4 '[.id, .kind, .tool, .text, .options, .summary, .words, .running]')" = \
    "[\"$with\",\"permission\",\"Bash\",\"Allow Bash to run: npm test -- asks\",[\"allow\",\"refuse\",\"allow from now on\"],null,false,true]" ] ||
    fail "wrong prompt with suggestions: $(ask_of ABC-4 .)"
  [ "$(ask_of ABC-5 '[.id, .kind, .tool, .text, .options, .words]')" = \
    "[\"$without\",\"permission\",\"Bash\",\"Allow Bash to run: git status\\ngit diff\",[\"allow\",\"refuse\"],false]" ] ||
    fail "wrong prompt without suggestions: $(ask_of ABC-5 .)"
  [[ $(ask_of ABC-4 .at) =~ ^\"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\"$ ]] ||
    fail "the prompt's time is not UTC in ISO form: $(ask_of ABC-4 .at)"
  secs=$(ask_of ABC-4 .seconds)
  [ "$secs" -ge 0 ] && [ "$secs" -lt 60 ] || fail "the prompt was asked just now, not $secs seconds ago"
  [ "$(printf '%s' "$ASKS" | jq -c '[.questions[] | has("pulls")]')" = '[false,false]' ] ||
    fail "a permission prompt has pull requests: $ASKS"
  [ "$(printf '%s' "$ASKS" | jq -c '[.questions[] | keys] | add | unique')" = \
    '["at","card","id","kind","options","running","seconds","step","summary","text","tool","words"]' ] ||
    fail "a permission prompt has other fields than the list's: $ASKS"
  [[ $with =~ ^p[0-9a-f]{8}$ ]] || fail "the prompt's id is not p and eight hex digits: $with"
  # The question copies a command, so only the human can read it.
  [ "$(ls -ld "$ASKS_HOME/demo/ABC-4/$with.json" | cut -c1-10)" = '-rw-------' ] ||
    fail "the question is not the human's alone: $(ls -ld "$ASKS_HOME/demo/ABC-4/$with.json")"
  [ "$(ls -ld "$ASKS_HOME/demo/ABC-4" | cut -c1-10)" = 'drwx------' ] ||
    fail "the folder of questions is not the human's alone: $(ls -ld "$ASKS_HOME/demo/ABC-4")"
  # A narrow terminal hides no prompt: the command line of each hook, which
  # says that it is one, is read whole.
  out=$(COLUMNS=20 "$E" task asks demo --json 2>&1) || fail "task asks --json exited non-zero in a narrow terminal: $out"
  [ "$(printf '%s' "$out" | jq -c '[.questions[].card] | sort')" = '["ABC-4","ABC-5"]' ] ||
    fail "a narrow terminal hides a prompt: $out"

  out=$("$E" task asks demo 2>&1) || fail "task asks exited non-zero: $out"
  printf '%s\n' "$out" | grep -Eq "^ABC-4  permission  $with  asked [0-9T:Z-]+, [0-9]+s ago\$" || fail "no line for the prompt: $out"
  printf '%s\n' "$out" | grep -qxF '    Allow Bash to run: npm test -- asks' || fail "the tool and its command are not listed: $out"
  printf '%s\n' "$out" | grep -qxF '    options: allow | refuse | allow from now on' || fail "the three options are not listed: $out"
  # A command of two lines is one line of the list.
  printf '%s\n' "$out" | grep -qxF '    Allow Bash to run: git status git diff' || fail "the second prompt's command is not listed on one line: $out"
  printf '%s\n' "$out" | grep -qxF '    options: allow | refuse' || fail "the two options are not listed: $out"
  # The hook keeps the question and nothing else of what it was handed, and
  # has decided nothing.
  ! grep -rqE 'transcript|session_id|permission_suggestions|Run the tests' "$ASKS_HOME" ||
    fail "the hook kept more than the question: $(cat "$ASKS_HOME"/demo/*/*.json)"
  [ ! -s "$TMP/hook-out-t4" ] || fail "the hook decided before any answer: $(cat "$TMP/hook-out-t4")"
  [ -z "$(hc_typed)" ] || fail "something was typed into a terminal: $(hc_typed)"

  # The prompt in t4 is answered in its tab: the agent goes on.
  hc_term t4 working
  HOOK_PID=$pid4 HOOK_T=t4
  hold_ends 'answered in the tab'
  [ -z "$HOOK_OUT" ] && [ "$HOOK_CODE" = 0 ] || fail "the hook decided, or failed, for a prompt answered in the tab: exit $HOOK_CODE, $HOOK_OUT"
  asks_json
  [ "$(printf '%s' "$ASKS" | jq -c '[.questions[].card]')" = '["ABC-5"]' ] || fail "still lists the prompt answered in the tab: $ASKS"
  [ "$(asks_files)" = "./demo/ABC-5/$without.json" ] || fail "the hook left its question behind: $(asks_files)"
  # A terminal that hc no longer says is blocked lists nothing, though its
  # hook, held still here, has not looked yet.
  kill -STOP "$pid5"
  hc_term t5 working
  asks_json
  [ "$ASKS" = '{"space":"demo","questions":[]}' ] || fail "lists a prompt whose terminal is not blocked: $ASKS"
  hold_stop "$pid5"
  [ ! -e "$ASKS_HOME" ] || fail "the folder of questions is left behind: $(asks_files)"
}

# What the list says a prompt would do, for tools other than Bash: the file
# a tool would change, the address one would fetch, or the tool's input.
asks_says_what_each_tool_would_do() {
  asks_demo
  core_terminals abc-4-x:t4
  hc_term t4 blocked permission
  local tool input want pids=''
  while IFS='|' read -r tool input want; do
    hold_start ABC-4 t4 "$(permission_input x | jq -c --arg t "$tool" --argjson in "$input" '.tool_name = $t | .tool_input = $in')"
    pids="$pids $HOOK_PID"
    asks_json
    [ "$(printf '%s' "$ASKS" | jq -r --arg id "$HOOK_ID" '.questions[] | select(.id == $id) | "\(.tool)|\(.text)"')" = "$tool|$want" ] ||
      fail "wrong text for $tool: $ASKS"
  done <<'EOF'
Edit|{"file_path":"/repo/app.ts","old_string":"a","new_string":"b"}|Allow Edit on the file: /repo/app.ts
Write|{"file_path":"/repo/new file.md","content":"x"}|Allow Write on the file: /repo/new file.md
NotebookEdit|{"notebook_path":"/repo/n.ipynb","new_source":"1"}|Allow NotebookEdit on the notebook: /repo/n.ipynb
WebFetch|{"url":"https://example.com/docs","prompt":"read it"}|Allow WebFetch to fetch: https://example.com/docs
mcp__linear__save_issue|{"id":"ABC-4","title":"New"}|Allow mcp__linear__save_issue with: {"id":"ABC-4","title":"New"}
Skill|{}|Allow Skill
EOF
  # Several prompts of one card wait at once, each with an id of its own.
  [ "$(printf '%s' "$ASKS" | jq -c '[.questions[].id] | (length == 6) and (unique | length == 6)')" = true ] ||
    fail "six prompts of one card are not six questions: $ASKS"
  # shellcheck disable=SC2086
  hold_stop $pids
}

# Each question gives the step its agent is at, as `step`. An approval, a
# choice and a merge give the step of their hand-off. A permission prompt
# gives the step its card stands on, as the Step counts section places a
# card: the step that comes next when the card's latest hand-off is done,
# with setup, start's old name, counted as start, and that hand-off's own
# step otherwise, as after an answer. A card with no hand-off stands on no
# step. The plain list does not show it.
asks_gives_each_question_its_step() {
  asks_demo
  approval_waits
  merge_waits
  hand ABC-2 'step: plan
status: needs-human
question: Keep the old exporter?
options: keep it | remove it'
  # ABC-4 has done its build step, ABC-5's question has been answered, ABC-6
  # was started before start had its name, and ABC-7 has no hand-off.
  hand ABC-4 'step: build
status: done
next: review
summary: Built it in one commit.'
  hand ABC-5 'step: review
status: needs-human
question: Build again?
options: build again | stop here'
  hand ABC-5 'step: review
status: answered
answer: build again'
  store_q "insert into handoffs (at, space, card, step, status, next)
    values (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'), 'demo', 'ABC-6', 'breakdown', 'done', 'setup');" >/dev/null
  core_terminals abc-4-x:t4 abc-5-x:t5 abc-6-x:t6 abc-7-x:t7
  local t pids='' out
  for t in 4 5 6 7; do
    hc_term "t$t" blocked permission
    hold_start "ABC-$t" "t$t" "$(permission_input "npm test -- $t")"
    pids="$pids $HOOK_PID"
  done
  asks_json
  [ "$(printf '%s' "$ASKS" | jq -c '[.questions[] | [.card, .kind, .step]] | sort')" = \
    '[["ABC-1","approval","breakdown"],["ABC-2","choice","plan"],["ABC-3","merge","pr"],["ABC-4","permission","review"],["ABC-5","permission","review"],["ABC-6","permission","start"],["ABC-7","permission",null]]' ] ||
    fail "wrong steps: $(printf '%s' "$ASKS" | jq -c '[.questions[] | [.card, .kind, .step]]')"
  # Only the step is new: what only task answer reads is still left out.
  [ "$(printf '%s' "$ASKS" | jq -c '[.questions[] | select(.kind != "permission") | keys] | add | unique')" = \
    '["at","card","id","kind","options","pulls","running","seconds","step","summary","text","words"]' ] ||
    fail "a hand-off's question has other fields than the list's: $ASKS"
  out=$("$E" task asks demo 2>&1) || fail "task asks exited non-zero: $out"
  printf '%s\n' "$out" | grep -Eq '^ABC-4  permission  p[0-9a-f]{8}  asked [0-9T:Z-]+, [0-9]+s ago$' ||
    fail "the plain list's line for a prompt changed: $out"
  ! printf '%s\n' "$out" | grep -Eq 'step|review' || fail "the plain list shows the step: $out"
  # shellcheck disable=SC2086
  hold_stop $pids
}

# The hook decides nothing, says nothing and exits zero for the prompts only
# the person in the tab can answer, AskUserQuestion and ExitPlanMode, with no
# terminal to ask hc about, for an input it cannot read or that is another
# hook's, for arguments that are not a space and a card, and for a prompt
# that never shows in its terminal. Each leaves the prompt in the tab as it
# was, and no question.
hold_leaves_other_prompts_alone() {
  asks_demo
  core_terminals abc-4-x:t4
  hc_term t4 blocked question
  local tool out
  for tool in AskUserQuestion ExitPlanMode; do
    out=$(permission_input x | jq -c --arg t "$tool" '.tool_name = $t' | HC_TERMINAL_ID=t4 "$E" task hold demo ABC-4 2>&1) ||
      fail "the hook exited non-zero for $tool: $out"
    [ -z "$out" ] || fail "the hook said something for $tool: $out"
  done
  [ -z "$(hc_calls)" ] || fail "the hook asked hc about a prompt it leaves alone: $(hc_calls)"
  out=$(permission_input x | (unset HC_TERMINAL_ID; "$E" task hold demo ABC-4) 2>&1) || fail "exited non-zero with no terminal: $out"
  [ -z "$out" ] || fail "said something with no terminal: $out"
  out=$(echo 'not json' | HC_TERMINAL_ID=t4 "$E" task hold demo ABC-4 2>&1) || fail "exited non-zero for an input that is not JSON: $out"
  [ -z "$out" ] || fail "said something for an input that is not JSON: $out"
  out=$(permission_input x | jq -c '.hook_event_name = "PreToolUse"' | HC_TERMINAL_ID=t4 "$E" task hold demo ABC-4 2>&1) ||
    fail "exited non-zero for another hook's input: $out"
  [ -z "$out" ] || fail "said something for another hook's input: $out"
  out=$(permission_input x | HC_TERMINAL_ID=t4 "$E" task hold demo 2>&1) || fail "exited non-zero with no card: $out"
  [ -z "$out" ] || fail "said something with no card: $out"
  out=$(permission_input x | HC_TERMINAL_ID=t4 "$E" task hold 'No Such' ABC-4 2>&1) || fail "exited non-zero for a bad space: $out"
  [ -z "$out" ] || fail "said something for a bad space: $out"
  [ ! -e "$ASKS_HOME" ] || fail "a prompt the hook leaves alone left a question: $(asks_files)"
  [ -z "$(hc_calls)" ] || fail "the hook asked hc about an input it cannot use: $(hc_calls)"
  # A prompt that does not show in the terminal: hc never says it is blocked.
  hc_term t4 working
  out=$(permission_input 'npm test' | HC_TERMINAL_ID=t4 "$E" task hold demo ABC-4 2>&1) || fail "exited non-zero for a prompt that never showed: $out"
  [ -z "$out" ] || fail "decided for a prompt that never showed: $out"
  [ "$(grep -c '^get t4 --json$' "$TMP/hc-calls.log")" = 10 ] || fail "did not look 10 times for the prompt: $(hc_calls)"
  [ ! -e "$ASKS_HOME" ] || fail "a prompt that never showed left a question: $(asks_files)"
  [ -z "$(hc_typed)" ] || fail "the hook typed into a terminal: $(hc_typed)"
}

# A hook that was killed leaves its question's file. It is not listed, since
# its hook is not alive, an answer to it is refused, and the next hook of the
# card removes it, with any other file there that is no live hook's question.
hold_removes_what_a_killed_hook_left() {
  asks_demo
  core_terminals abc-4-x:t4
  hc_term t4 blocked permission
  local dead
  hold_start ABC-4 t4 "$(permission_input 'npm test')"
  dead=$HOOK_ID
  [ -n "$dead" ] || { hold_stop "$HOOK_PID"; return; }
  kill -9 "$HOOK_PID"
  wait "$HOOK_PID" 2>/dev/null
  [ "$(asks_files)" = "./demo/ABC-4/$dead.json" ] || fail "the killed hook's question is not there to start from: $(asks_files)"
  asks_json
  [ "$ASKS" = '{"space":"demo","questions":[]}' ] || fail "lists the question of a hook that is not alive: $ASKS"
  [ "$(asks_files)" = "./demo/ABC-4/$dead.json" ] || fail "task asks changed the questions' files: $(asks_files)"
  answer demo ABC-4 "$dead" allow
  refused_with 'a killed hook' "ABC-4 has no permission prompt $dead waiting"
  [ "$(asks_files)" = "./demo/ABC-4/$dead.json" ] || fail "an answer to a dead prompt left a file: $(asks_files)"
  # Nor is a file that is not a question a hook wrote, and the list still
  # works with one there.
  echo 'not a question' > "$ASKS_HOME/demo/ABC-4/p00000000.json"
  echo '{"id":"p11111111"}' > "$ASKS_HOME/demo/ABC-4/p11111111.json"
  asks_json
  [ "$ASKS" = '{"space":"demo","questions":[]}' ] || fail "lists a file that is no hook's question: $ASKS"
  hold_start ABC-4 t4 "$(permission_input 'npm run lint')"
  [ "$(asks_files)" = "./demo/ABC-4/$HOOK_ID.json" ] || fail "the next hook did not remove what the killed one left: $(asks_files)"
  hold_stop "$HOOK_PID"
}

# --- answering ---------------------------------------------------------------

# `task answer` takes a space, a card, a question's id and an answer, and
# names what it was given wrongly. Nothing is sent.
answer_checks_its_arguments() {
  asks_demo
  approval_waits
  tabs_open
  local a
  a=$(row_id ABC-1)
  answer
  refused_with 'no arguments' 'usage: ocnus task answer <space> <card> <question> <answer>'
  answer demo ABC-1 "$a"
  refused_with 'no answer' 'usage: ocnus task answer <space> <card> <question> <answer>'
  answer demo ABC-1 "$a" '  '
  refused_with 'an empty answer' 'the answer is empty'
  answer nope ABC-1 "$a" approve
  refused_with 'no such space' "no ocnus space called 'nope'"
  answer demo nocard "$a" approve
  refused_with 'a bad card' "'nocard' is not a card ID"
  answer demo ABC-1 first approve
  refused_with 'a bad id' "'first' is not a question's id"
  answer demo ABC-1 "$a" "$(printf 'approve\033[201~')"
  refused_with 'a control character' 'control character'
  answer demo ABC-9 "$a" approve
  refused_with "another card's id" "ABC-9 has no question $a"
  answer demo ABC-1 999 approve
  refused_with 'an id that is no row' 'ABC-1 has no question 999'
  [ -z "$(hc_typed)" ] || fail "something was typed into a terminal: $(hc_typed)"
  [ ! -e "$ASKS_HOME" ] || fail "a refused answer left a file: $(asks_files)"
}

# An approval and a choice are answered with one of their options: the
# option goes to the agent's terminal with one `hc send`, as if typed in its
# tab, the write-up tab for an approval and the task's tab for a choice, and
# the command exits zero once hc shows the agent working. The card is taken
# in either case, and no row is recorded: the agent records the answer.
answer_sends_an_option_to_the_agent() {
  asks_demo
  approval_waits
  choice_waits
  tabs_open
  local a c
  a=$(row_id ABC-1) c=$(row_id ABC-2)
  hc_after t1 send working
  answer demo ABC-1 "$a" approve
  [ "$CODE" = 0 ] || fail "answering the approval exited $CODE: $OUT"
  [ "$(hc_sends)" = 't1 approve' ] || fail "the approval's option was not sent once to t1: $(hc_calls)"
  case $OUT in *"ABC-1's agent, in t1, took the answer: approve"*) ;; *) fail "did not say the agent took it: $OUT" ;; esac
  hc_after t2 send working
  answer demo abc-2 "$c" "keep main's"
  [ "$CODE" = 0 ] || fail "answering the choice exited $CODE: $OUT"
  [ "$(hc_sends | tail -n 1)" = "t2 keep main's" ] || fail "the choice's option was not sent to t2: $(hc_calls)"
  [ "$(hc_sends | grep -c .)" = 2 ] || fail "expected two sends in all: $(hc_sends)"
  ! grep -q '^keys ' "$TMP/hc-calls.log" || fail "pressed keys in a terminal: $(hc_calls)"
  [ "$(store_q 'select count(*) from handoffs')" = 2 ] || fail "task answer recorded a row: $(store_q 'select step, status from handoffs')"
  [ ! -e "$ASKS_HOME" ] || fail "an answer left a file behind: $(asks_files)"
  # An agent that has come to a prompt in the turn the answer began has
  # taken it too.
  hand ABC-2 'step: pr
status: answered
answer: keep main'"'"'s'
  choice_waits
  c=$(row_id ABC-2)
  hc_term t2 done
  hc_after t2 send blocked permission
  answer demo ABC-2 "$c" 'stop here'
  [ "$CODE" = 0 ] || fail "an answer taken by an agent now at a prompt exited $CODE: $OUT"
  [ "$(hc_sends | tail -n 1)" = 't2 stop here' ] || fail "the option was not sent: $(hc_sends)"
}

# An agent still ending its turn, as one that has just recorded its question,
# is waited for: the answer goes to it once its turn has ended. One still at
# work after half a minute gets nothing, and the command says so.
answer_waits_for_an_agent_ending_its_turn() {
  asks_demo
  choice_waits
  tabs_open
  local c
  c=$(row_id ABC-2)
  hc_term t2 working
  answer demo ABC-2 "$c" 'stop here'
  refused_with 'an agent still at work' "ABC-2's agent is still working after 30 seconds, so nothing was sent"
  [ "$(sleeps)" = '1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1' ] || fail "did not wait 30 seconds, a second at a time: $(sleeps)"
  [ -z "$(hc_typed)" ] || fail "typed into the terminal of an agent at work: $(hc_typed)"
  [ ! -e "$ASKS_HOME" ] || fail "a refused answer left a file: $(asks_files)"
  # Its turn ends at the third look: the sleep stand-in has hc say so.
  hc_after t2 ended done
  cat > "$TMP/bin/sleep" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/sleep-calls.log"
[ "\$(grep -c '' "$TMP/sleep-calls.log")" != 2 ] || mv "$TMP/hc-get-t2.after-ended.json" "$TMP/hc-get-t2.json"
EOF
  rm -f "$TMP/sleep-calls.log"
  hc_term t2 done
  hc_after t2 send working
  hc_term t2 working
  mv "$TMP/hc-get-t2.json" "$TMP/hc-get-t2.working"
  hc_term t2 done
  mv "$TMP/hc-get-t2.json" "$TMP/hc-get-t2.after-ended.json"
  mv "$TMP/hc-get-t2.working" "$TMP/hc-get-t2.json"
  answer demo ABC-2 "$c" 'stop here'
  [ "$CODE" = 0 ] || fail "an answer to an agent whose turn ended while it waited exited $CODE: $OUT"
  [ "$(hc_sends)" = 't2 stop here' ] || fail "the answer was not sent once the turn ended: $(hc_calls)"
  [ "$(sleeps)" = '1 1' ] || fail "did not stop waiting once the turn ended: $(sleeps)"
  case $OUT in *'still ending its turn'*) ;; *) fail "did not say it was waiting for the turn to end: $OUT" ;; esac
}

# A permission prompt is answered with one of its options: the hook that
# waits beside it prints the decision that closes it, allow, deny with a
# message and no interrupt, or allow with the prompt's own suggestions, and
# nothing is typed into the agent's terminal.
answer_decides_a_permission_prompt() {
  asks_demo
  core_terminals abc-4-x:t4
  hc_term t4 blocked permission
  local option want
  for option in allow refuse 'allow from now on'; do
    hold_start ABC-4 t4 "$(permission_input 'npm test -- asks' "$SUGGESTIONS")"
    [ -n "$HOOK_ID" ] || { hold_stop "$HOOK_PID"; return; }
    answer demo ABC-4 "$HOOK_ID" "$option"
    [ "$CODE" = 0 ] || fail "answering with '$option' exited $CODE: $OUT"
    case $OUT in *"ABC-4's permission prompt: $option"*) ;; *) fail "did not say the prompt was given '$option': $OUT" ;; esac
    hold_ends "answered with '$option'"
    [ "$HOOK_CODE" = 0 ] || fail "the hook exited $HOOK_CODE for '$option'"
    case $option in
      allow) want='{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}' ;;
      refuse) want='{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"The human refused this, with ocnus task answer."}}}' ;;
      *) want="{\"hookSpecificOutput\":{\"hookEventName\":\"PermissionRequest\",\"decision\":{\"behavior\":\"allow\",\"updatedPermissions\":$SUGGESTIONS}}}" ;;
    esac
    [ "$HOOK_OUT" = "$want" ] || fail "wrong decision for '$option': $HOOK_OUT"
    [ ! -e "$ASKS_HOME" ] || fail "'$option' left a file behind: $(asks_files)"
  done
  [ -z "$(hc_typed)" ] || fail "typed into the agent's terminal: $(hc_typed)"
  # From now on is an option only of a prompt that came with suggestions.
  hold_start ABC-4 t4 "$(permission_input 'npm test')"
  answer demo ABC-4 "$HOOK_ID" 'allow from now on'
  refused_with 'no suggestions' 'takes only one of its options, not your own words: allow | refuse.'
  [ ! -s "$TMP/hook-out-t4" ] || fail "the hook decided for an option its prompt does not have: $(cat "$TMP/hook-out-t4")"
  hold_stop "$HOOK_PID"
}

# An approval, a choice and a merge are each answered in the human's own
# words, which go to the agent as their reply, and for a merge GitHub is
# asked nothing. A permission prompt given words is refused, naming its
# options, and its hook goes on waiting.
answer_takes_the_humans_own_words() {
  asks_demo
  merge_task api
  approval_waits
  choice_waits
  merge_waits
  tabs_open with-the-merge
  local a c m
  a=$(row_id ABC-1) c=$(row_id ABC-2) m=$(row_id ABC-3)
  hc_after t1 send working
  hc_after t2 send working
  hc_after t3 send working
  answer demo ABC-1 "$a" 'change plan: keep the old exporter, and say why'
  [ "$CODE" = 0 ] || fail "words for the approval exited $CODE: $OUT"
  # Words given unquoted are joined.
  answer demo ABC-2 "$c" neither, rename the export first
  [ "$CODE" = 0 ] || fail "words for the choice exited $CODE: $OUT"
  # Words of two lines go as they are, in one send.
  answer demo ABC-3 "$m" 'Not yet: add a line to the changelog
and push again'
  [ "$CODE" = 0 ] || fail "words for the merge exited $CODE: $OUT"
  [ "$(hc_sends)" = 't1 change plan: keep the old exporter, and say why
t2 neither, rename the export first
t3 Not yet: add a line to the changelog' ] || fail "the words were not sent as they are: $(hc_sends)"
  [ "$(grep -c '^send ' "$TMP/hc-calls.log")" = 3 ] && grep -qx 'and push again' "$TMP/hc-calls.log" ||
    fail "the words of two lines did not go in one send: $(hc_calls)"
  [ "$(gh_count)" = 0 ] || fail "asked GitHub for a merge answered in words: $(gh_calls)"
  # An option of a merge other than merge is words too.
  hand ABC-3 'step: pr
status: answered
answer: asked for a change'
  merge_waits
  m=$(row_id ABC-3)
  hc_term t3 done
  hc_after t3 send working
  answer demo ABC-3 "$m" 'stop here'
  [ "$CODE" = 0 ] || fail "stop here for the merge exited $CODE: $OUT"
  [ "$(hc_sends | tail -n 1)" = 't3 stop here' ] || fail "stop here was not sent to the agent: $(hc_sends)"
  [ "$(gh_count)" = 0 ] || fail "asked GitHub for a merge answered with stop here: $(gh_calls)"

  core_terminals abc-4-x:t4
  hc_term t4 blocked permission
  hold_start ABC-4 t4 "$(permission_input 'npm test' "$SUGGESTIONS")"
  answer demo ABC-4 "$HOOK_ID" 'only this once, please'
  refused_with 'words for a permission prompt' 'takes only one of its options, not your own words: allow | refuse | allow from now on.'
  kill -0 "$HOOK_PID" 2>/dev/null || fail "the hook ended when its prompt was given words"
  [ ! -s "$TMP/hook-out-t4" ] || fail "the hook decided when its prompt was given words: $(cat "$TMP/hook-out-t4")"
  [ "$(asks_files)" = "./demo/ABC-4/$HOOK_ID.json" ] || fail "words for a permission prompt left an option: $(asks_files)"
  asks_json
  [ "$(ask_of ABC-4 .id)" = "\"$HOOK_ID\"" ] || fail "the prompt is no longer listed: $ASKS"
  hold_stop "$HOOK_PID"
}

# Answering a merge with merge merges each of the card's open pull requests
# on GitHub, by the method GitHub's merge button would use for the human in
# that repo and at the commit it saw, with one call that asks and one
# mutation each. The watch is woken, and its next pass records the merge, as
# it does when the human merges on GitHub. It merges with the card's tab
# closed, nothing is sent to an agent, and no call names auto-merge.
answer_merges_the_pull_requests() {
  asks_demo
  merge_task api web
  merge_waits
  local m wakes out
  m=$(row_id ABC-3)
  gh_answers api "$(pr_merge_state "$(pr_answer OPEN "$API_PR" 600)" CLEAN aaa111)"
  gh_answers web "$(pr_merge_state "$(pr_answer OPEN "$WEB_PR" 600)" UNSTABLE bbb222)"
  gh_method api SQUASH
  gh_method web MERGE
  # No tab is open for the card: the list marks it, and merge still merges.
  asks_json
  [ "$(ask_of ABC-3 .running)" = false ] || fail "the merge's agent is not marked as not running: $ASKS"
  wakes=$(watch_wakes)
  answer demo ABC-3 "$m" merge
  [ "$CODE" = 0 ] || fail "answering the merge exited $CODE: $OUT"
  [ "$(gh_calls)" = "graphql mergeable acme/api:feat/abc-3-x acme/web:feat/abc-3-x
graphql merge PR_api_7 SQUASH aaa111
graphql merge PR_web_8 MERGE bbb222" ] || fail "did not ask once, then merge each by its method at its commit: $(gh_calls)"
  case $OUT in *"merged   $API_PR by squash"*"merged   $WEB_PR with a merge commit"*) ;; *) fail "did not say what it merged, and how: $OUT" ;; esac
  [ "$(watch_wakes)" = $((wakes + 1)) ] || fail "the watch was not woken once: $(watch_wakes) wakes, from $wakes"
  [ -z "$(hc_typed)" ] || fail "typed into a terminal: $(hc_typed)"
  ! grep -qi 'automerge' "$TMP/gh-queries.log" || fail "a call names auto-merge: $(grep -i automerge "$TMP/gh-queries.log")"
  [ "$(card_rows ABC-3)" = 'pr needs-human ' ] || fail "task answer recorded a row: $(card_rows ABC-3)"
  [ ! -e "$ASKS_HOME" ] || fail "the merge left a file behind: $(asks_files)"
  # The watch's next pass sees them merged, and records it.
  linear_for_moves "$(move_answer ABC-3 'In Review')" "$(moved_answer Done)"
  out=$(HC_TERMINAL_ID=t9 "$E" task merges --once 2>&1) || fail "the watch's pass exited non-zero: $out"
  [ "$(card_rows ABC-3 | tail -n 2 | tr '\n' '|')" = 'pr answered |pr done merged|' ] ||
    fail "the watch's pass did not record the merge: $(card_rows ABC-3) $out"
}

# Only the open pull requests are merged: a repo the work did not change has
# none, and one that has merged already is left as it is.
answer_merges_only_the_open_ones() {
  asks_demo
  merge_task api web docs
  merge_waits
  local m
  m=$(row_id ABC-3)
  gh_answers api "$(pr_answer MERGED "$API_PR" 600)"
  gh_answers web "$(pr_merge_state "$(pr_answer OPEN "$WEB_PR" 600)" HAS_HOOKS ccc333)"
  gh_method web REBASE
  answer demo ABC-3 "$m" merge
  [ "$CODE" = 0 ] || fail "merging the one open pull request exited $CODE: $OUT"
  [ "$(gh_merges)" = 'PR_web_8 REBASE ccc333' ] || fail "did not merge the open one alone, by rebase: $(gh_calls)"
  [ "$(gh_count)" = 2 ] || fail "expected one call that asks and one merge: $(gh_calls)"
  case $OUT in *"merged   $WEB_PR by rebase"*) ;; *) fail "did not say what it merged, and how: $OUT" ;; esac
}

# When GitHub would not merge one of the card's pull requests as it stands,
# in conflict, blocked by a required check, behind, a draft, closed, or not
# worked out yet, none is merged: the command names that pull request and
# why, and exits non-zero. So it does when GitHub cannot be asked, when
# every pull request has merged already, and when GitHub refuses the merge
# itself. Nothing is forced, and no call names auto-merge.
answer_merges_nothing_github_would_not() {
  asks_demo
  merge_task api web
  merge_waits
  local m state why wakes
  m=$(row_id ABC-3)
  while IFS='|' read -r state why; do
    gh_reset
    gh_answers api "$(pr_merge_state "$(pr_answer OPEN "$API_PR" 600)" CLEAN aaa111)"
    gh_answers web "$(pr_merge_state "$(pr_answer OPEN "$WEB_PR" 600)" "$state" bbb222)"
    answer demo ABC-3 "$m" merge
    refused_with "a pull request that is $state" "  $WEB_PR: $why"
    case $OUT in *'None was merged, nothing was forced and no auto-merge was turned on.'*) ;; *) fail "$state: did not say that none was merged: $OUT" ;; esac
    case $OUT in *"$API_PR"*) fail "$state: named the pull request GitHub would merge: $OUT" ;; esac
    [ -z "$(gh_merges)" ] || fail "$state: merged something: $(gh_calls)"
    [ "$(gh_count)" = 1 ] || fail "$state: asked GitHub more than once: $(gh_calls)"
    ! grep -qi 'automerge' "$TMP/gh-queries.log" || fail "$state: a call names auto-merge"
  done <<'EOF'
DIRTY|it is in conflict with its base branch
BLOCKED|GitHub blocks its merge, as with a required check not passed or a required review missing
BEHIND|it is behind its base branch, and its repo wants it up to date first
DRAFT|it is a draft
UNKNOWN|GitHub has not worked out yet whether it can be merged; try again in a moment
EOF
  # One closed without merging.
  gh_reset
  gh_answers api "$(pr_merge_state "$(pr_answer OPEN "$API_PR" 600)" CLEAN aaa111)"
  gh_answers web "$(pr_answer CLOSED "$WEB_PR" 600)"
  answer demo ABC-3 "$m" merge
  refused_with 'a closed pull request' "  $WEB_PR: it was closed without merging"
  [ -z "$(gh_merges)" ] || fail "merged beside a closed pull request: $(gh_calls)"
  # GitHub cannot be asked: gh is signed out.
  gh_reset
  gh_signed_out_at api 1
  answer demo ABC-3 "$m" merge
  refused_with 'gh signed out' 'GitHub could not be asked about it'
  case $OUT in *'gh auth login'*) ;; *) fail "did not say to sign in: $OUT" ;; esac
  [ -z "$(gh_merges)" ] || fail "merged with gh signed out: $(gh_calls)"
  # Every pull request has merged already: nothing to merge, and the watch
  # is woken to record it.
  gh_reset
  gh_answers api "$(pr_answer MERGED "$API_PR" 600)"
  gh_answers web "$(pr_answer MERGED "$WEB_PR" 600)"
  wakes=$(watch_wakes)
  answer demo ABC-3 "$m" merge
  refused_with 'all merged already' "ABC-3's pull requests have merged already, so nothing was merged"
  [ -z "$(gh_merges)" ] || fail "merged what had merged: $(gh_calls)"
  [ "$(watch_wakes)" = $((wakes + 1)) ] || fail "the watch was not woken for pull requests that had merged"
  # No pull request at all.
  gh_reset
  answer demo ABC-3 "$m" merge
  refused_with 'no pull request' 'ABC-3 has no pull request to merge'
  # A push reached one since GitHub was asked: GitHub refuses its merge, at
  # the commit it was asked about, and the command says so.
  gh_reset
  gh_answers api "$(pr_merge_state "$(pr_answer OPEN "$API_PR" 600)" CLEAN aaa111)"
  gh_head_moved api fff999
  answer demo ABC-3 "$m" merge
  refused_with 'a head commit that moved' "GitHub did not merge $API_PR: Head branch was modified. Review and try the merge again."
  [ "$(gh_merges)" = 'PR_api_7 MERGE aaa111' ] || fail "did not ask for the merge at the commit GitHub gave: $(gh_calls)"
  # GitHub refuses the second merge itself: the first has merged by then, and
  # the command says so.
  gh_reset
  gh_answers api "$(pr_merge_state "$(pr_answer OPEN "$API_PR" 600)" CLEAN aaa111)"
  gh_answers web "$(pr_merge_state "$(pr_answer OPEN "$WEB_PR" 600)" CLEAN bbb222)"
  gh_merge_refused web 'Required status check "ci" is expected.'
  wakes=$(watch_wakes)
  answer demo ABC-3 "$m" merge
  refused_with 'a merge GitHub refuses' "GitHub did not merge $WEB_PR: Required status check \"ci\" is expected."
  case $OUT in *"Merged before it: $API_PR"*) ;; *) fail "did not say what had merged before it: $OUT" ;; esac
  [ "$(gh_merges | grep -c .)" = 2 ] || fail "did not stop at the merge GitHub refused: $(gh_calls)"
  # A repo that merges through a queue takes the merge and leaves the pull
  # request open: that is not merged.
  gh_reset
  gh_answers api "$(pr_merge_state "$(pr_answer OPEN "$API_PR" 600)" CLEAN aaa111)"
  : > "$TMP/gh/api/merge.queued"
  answer demo ABC-3 "$m" merge
  refused_with 'a merge queue' "GitHub did not merge $API_PR: GitHub took the merge, but the pull request is still OPEN"
  ! grep -qi 'automerge' "$TMP/gh-queries.log" || fail "a call names auto-merge"
  [ -z "$(hc_typed)" ] || fail "typed into a terminal: $(hc_typed)"
  [ "$(card_rows ABC-3)" = 'pr needs-human ' ] || fail "task answer recorded a row: $(card_rows ABC-3)"
  [ ! -e "$ASKS_HOME" ] || fail "a refused merge left a file behind: $(asks_files)"
}

# A merge needs gh: without it nothing is merged, and the command says what
# to install.
answer_merge_needs_gh() {
  asks_demo
  merge_task api
  rm -f "$TMP/bin/gh"
  merge_waits
  answer demo ABC-3 "$(row_id ABC-3)" merge
  refused_with 'no gh' 'gh is not installed'
  case $OUT in *'Nothing was merged'*) ;; *) fail "did not say that nothing was merged: $OUT" ;; esac
}

# --- one question, still waiting ---------------------------------------------

# An answer is for one question, the one the list showed. One answered in the
# tab since, or that the agent has asked past, gets nothing: the command says
# why and exits non-zero. The question that waits now takes its answer.
answer_refuses_a_question_that_no_longer_waits() {
  asks_demo
  merge_task api
  approval_waits
  merge_waits
  tabs_open with-the-merge
  local a b m
  a=$(row_id ABC-1) m=$(row_id ABC-3)
  gh_answers api "$(pr_merge_state "$(pr_answer OPEN "$API_PR" 600)" CLEAN aaa111)"
  # Answered in the tab: the agent has recorded the answer.
  hand ABC-1 'step: breakdown
status: answered
answer: change plan'
  hand ABC-3 'step: pr
status: answered
answer: asked for a change'
  answer demo ABC-1 "$a" approve
  refused_with 'an approval answered in the tab' "ABC-1's question $a no longer waits: it was answered already, in the tab or by an earlier answer. Nothing was sent or merged."
  answer demo ABC-3 "$m" merge
  refused_with 'a merge answered in the tab' "ABC-3's question $m no longer waits: it was answered already"
  # The agent has asked another since.
  hand ABC-1 'step: plan
status: needs-human
question: Keep the old exporter?
options: keep it | remove it'
  b=$(row_id ABC-1)
  answer demo ABC-1 "$a" approve
  refused_with 'a question the agent has asked past' "ABC-1's question $a no longer waits: its agent has asked another since, question $b."
  [ -z "$(hc_typed)" ] || fail "typed into a terminal for a question that no longer waits: $(hc_typed)"
  [ "$(gh_count)" = 0 ] || fail "asked GitHub for a merge that no longer waits: $(gh_calls)"
  [ ! -e "$ASKS_HOME" ] || fail "a refused answer left a file: $(asks_files)"
  # The list shows the question that waits now, and it takes its answer.
  asks_json
  [ "$(ask_of ABC-1 '[.id, .kind, .options]')" = "[\"$b\",\"choice\",[\"keep it\",\"remove it\"]]" ] || fail "the list does not show the newer question: $ASKS"
  hc_after t1 send working
  answer demo ABC-1 "$b" 'remove it'
  [ "$CODE" = 0 ] || fail "answering the newer question exited $CODE: $OUT"
  [ "$(hc_sends)" = 't1 remove it' ] || fail "the newer question's answer was not the only send: $(hc_sends)"
}

# A second answer to a question, given while the agent works on the first and
# has recorded nothing yet, is not sent: once the agent's turn has ended, the
# question is found answered.
answer_is_not_sent_twice() {
  asks_demo
  choice_waits
  tabs_open
  local c
  c=$(row_id ABC-2)
  hc_after t2 send working
  answer demo ABC-2 "$c" 'keep both exports'
  [ "$CODE" = 0 ] || fail "the first answer exited $CODE: $OUT"
  # The agent records the first answer and ends its turn while the second
  # waits: the sleep stand-in has it do so at its first call.
  hc_term t2 done
  mv "$TMP/hc-get-t2.json" "$TMP/hc-get-t2.ended.json"
  hc_term t2 working
  cat > "$TMP/bin/sleep" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/sleep-calls.log"
[ -e "$TMP/hc-get-t2.ended.json" ] || exit 0
PATH=/usr/bin:/bin sqlite3 -init /dev/null -batch "$HOME/.config/ocnus/ocnus.db" "insert into handoffs (at, space, card, step, status, answer)
  values (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'), 'demo', 'ABC-2', 'pr', 'answered', 'keep both exports');" >/dev/null 2>&1
mv "$TMP/hc-get-t2.ended.json" "$TMP/hc-get-t2.json"
EOF
  answer demo ABC-2 "$c" "keep main's"
  refused_with 'a second answer' "ABC-2's question $c no longer waits: it was answered already, in the tab or by an earlier answer."
  [ "$(hc_sends)" = 't2 keep both exports' ] || fail "the second answer was sent: $(hc_sends)"
  [ ! -e "$ASKS_HOME" ] || fail "a refused answer left a file: $(asks_files)"
}

# An answer goes to a running agent. With the tab closed, or its own shell
# in the foreground, the list marks the question, and an answer is refused.
# So is one for an agent at a prompt, with an error, or whose state is not
# known. The command exits non-zero when hc refuses the send, and when the
# agent does not start on what it was sent.
answer_needs_a_running_agent() {
  asks_demo
  approval_waits
  choice_waits
  local a c out
  a=$(row_id ABC-1) c=$(row_id ABC-2)
  # No tab is open.
  answer demo ABC-1 "$a" approve
  refused_with 'a closed tab' "ABC-1's agent is not running"
  case $OUT in *'nothing was sent'*) ;; *) fail "did not say that nothing was sent: $OUT" ;; esac
  # The tab holds its own shell alone: the agent has exited.
  core_terminals ABC-1:t1 abc-2-fix-it:t2
  hc_term t1 none '' shell
  hc_term t2 idle
  answer demo ABC-1 "$a" approve
  refused_with "the tab's own shell" "ABC-1's agent is not running"
  asks_json
  [ "$(ask_of ABC-1 .running)" = false ] && [ "$(ask_of ABC-2 .running)" = true ] || fail "the list does not mark the question whose agent is not running: $ASKS"
  out=$("$E" task asks demo 2>&1)
  printf '%s\n' "$out" | grep -Eq "^ABC-1  approval  $a  asked .* ago, agent not running\$" || fail "the list's text does not mark it: $out"
  printf '%s\n' "$out" | grep -Eq "^ABC-2  choice  $c  asked .* ago\$" || fail "the list's text marks a running agent: $out"
  # At a prompt, with an error, and running a program that reports nothing.
  hc_term t2 blocked permission
  answer demo ABC-2 "$c" 'stop here'
  refused_with 'an agent at a prompt' "ABC-2's agent waits on a prompt in its tab"
  hc_term t2 error
  answer demo ABC-2 "$c" 'stop here'
  refused_with 'an agent with an error' "ABC-2's agent hit an error in its tab"
  hc_term t2 none '' agent
  answer demo ABC-2 "$c" 'stop here'
  refused_with 'an agent whose state is not known' "what ABC-2's agent is doing is not known"
  [ -z "$(hc_typed)" ] || fail "typed into a terminal that could not take the answer: $(hc_typed)"
  # hc refuses the send.
  hc_term t2 idle
  : > "$TMP/hc-send-fails"
  answer demo ABC-2 "$c" 'stop here'
  refused_with 'hc refusing the send' "hc did not send the answer to ABC-2's agent in t2"
  rm -f "$TMP/hc-send-fails"
  # The agent does not start on what it was sent.
  rm -f "$TMP/sleep-calls.log"
  answer demo ABC-2 "$c" 'stop here'
  refused_with 'an agent that does not start' "the agent has not started on it after 15 seconds"
  [ "$(grep -c '' "$TMP/sleep-calls.log")" = 15 ] || fail "did not wait 15 seconds for the agent to start: $(sleeps)"
  [ ! -e "$ASKS_HOME" ] || fail "a refused answer left a file: $(asks_files)"
  [ "$(store_q 'select count(*) from handoffs')" = 2 ] || fail "a refused answer changed the store"
}

# A permission prompt that no longer waits gets nothing. One whose terminal
# is no longer at a prompt, as when it was answered in the tab, is refused.
# An option its hook does not take is withdrawn, so that nothing is allowed
# or refused later, and the command exits non-zero. A second answer beside
# one being taken is refused, as is an id of another card.
answer_refuses_a_prompt_that_no_longer_waits() {
  asks_demo
  core_terminals abc-4-x:t4
  hc_term t4 blocked permission
  hold_start ABC-4 t4 "$(permission_input 'npm test' "$SUGGESTIONS")"
  local id=$HOOK_ID pid=$HOOK_PID
  [ -n "$id" ] || { hold_stop "$pid"; return; }
  # The hook is held still, as one between two looks: it takes nothing.
  kill -STOP "$pid"
  # Answered in the tab meanwhile: the terminal is no longer at a prompt.
  hc_term t4 working
  answer demo ABC-4 "$id" allow
  refused_with 'a prompt answered in the tab' 'is no longer at a prompt, so it was answered in the tab. Nothing was sent.'
  [ "$(asks_files)" = "./demo/ABC-4/$id.json" ] || fail "an answer to a prompt that is gone left an option: $(asks_files)"
  # Still at a prompt, but the hook does not take the option.
  hc_term t4 blocked permission
  answer demo ABC-4 "$id" 'allow from now on'
  refused_with 'a hook that does not take the option' 'did not take the answer within 15 seconds, so the answer was withdrawn: nothing was allowed or refused.'
  [ "$(asks_files)" = "./demo/ABC-4/$id.json" ] || fail "the option was not withdrawn: $(asks_files)"
  # An answer is there already.
  echo refuse > "$ASKS_HOME/demo/ABC-4/$id.answer"
  answer demo ABC-4 "$id" allow
  refused_with 'a second answer' 'has an answer already'
  [ "$(cat "$ASKS_HOME/demo/ABC-4/$id.answer")" = refuse ] || fail "the second answer replaced the first: $(cat "$ASKS_HOME/demo/ABC-4/$id.answer")"
  rm -f "$ASKS_HOME/demo/ABC-4/$id.answer"
  # The id is the prompt of another card.
  answer demo ABC-5 "$id" allow
  refused_with "another card's prompt" "ABC-5 has no permission prompt $id waiting"
  # The hook goes on, having decided nothing, and ends once the prompt has
  # gone from its terminal. An answer after that finds no prompt.
  kill -CONT "$pid"
  hc_term t4 working
  HOOK_PID=$pid HOOK_T=t4
  hold_ends 'a prompt answered in the tab'
  [ -z "$HOOK_OUT" ] || fail "the hook decided, though every answer was refused or withdrawn: $HOOK_OUT"
  answer demo ABC-4 "$id" allow
  refused_with 'a prompt that is gone' "ABC-4 has no permission prompt $id waiting"
  [ -z "$(hc_typed)" ] || fail "typed into a terminal: $(hc_typed)"
  [ ! -e "$ASKS_HOME" ] || fail "a file is left behind: $(asks_files)"
}

# --- only the human answers --------------------------------------------------

# Run from inside the session of an agent ocnus started, with the variables
# such a session has, `task answer` sends nothing, merges nothing and leaves
# no option for a hook, whatever the kind, and says so. `task asks` still
# lists there. A session of the human's own is not an agent's.
answer_refuses_inside_an_agents_session() {
  asks_demo
  merge_task api
  approval_waits
  merge_waits
  core_terminals ABC-1:t1 abc-3-x:t3 abc-4-x:t4
  hc_term t1 done
  hc_term t3 done
  hc_term t4 blocked permission
  gh_answers api "$(pr_merge_state "$(pr_answer OPEN "$API_PR" 600)" CLEAN aaa111)"
  hold_start ABC-4 t4 "$(permission_input 'npm test')"
  local a m p=$HOOK_ID session out said='only the human answers a question. Nothing was sent and nothing was merged.'
  [ -n "$p" ] || { hold_stop "$HOOK_PID"; return; }
  a=$(row_id ABC-1) m=$(row_id ABC-3)
  for session in 'CLAUDE_CODE_AGENT=ocnus-write-up' 'CLAUDE_CODE_AGENT=ocnus-build OCNUS_SPACE=demo OCNUS_CARD=ABC-9' \
    'OCNUS_SPACE=demo OCNUS_CARD=ABC-1' 'OCNUS_CARD=ABC-3'; do
    # shellcheck disable=SC2086
    {
      CODE=0; OUT=$(env $session "$E" task answer demo ABC-1 "$a" approve 2>&1) || CODE=$?
      refused_with "an approval, with $session" "$said"
      CODE=0; OUT=$(env $session "$E" task answer demo ABC-1 "$a" change the plan, please 2>&1) || CODE=$?
      refused_with "words, with $session" "$said"
      CODE=0; OUT=$(env $session "$E" task answer demo ABC-3 "$m" merge 2>&1) || CODE=$?
      refused_with "a merge, with $session" "$said"
      CODE=0; OUT=$(env $session "$E" task answer demo ABC-4 "$p" allow 2>&1) || CODE=$?
      refused_with "a permission prompt, with $session" "$said"
      out=$(env $session "$E" task asks demo --json 2>&1) || fail "task asks exited non-zero with $session: $out"
    }
    [ "$(printf '%s' "$out" | jq -c '[.questions[].kind] | sort')" = '["approval","merge","permission"]' ] ||
      fail "task asks does not list with $session: $out"
  done
  [ -z "$(hc_typed)" ] || fail "typed into a terminal from an agent's session: $(hc_typed)"
  [ "$(gh_count)" = 0 ] || fail "asked GitHub from an agent's session: $(gh_calls)"
  [ "$(asks_files)" = "./demo/ABC-4/$p.json" ] || fail "left an option from an agent's session: $(asks_files)"
  [ ! -s "$TMP/hook-out-t4" ] || fail "the hook decided from an agent's session: $(cat "$TMP/hook-out-t4")"
  [ "$(store_q 'select count(*) from handoffs')" = 2 ] || fail "an agent's session changed the store"
  # The human's own Claude Code session, with a profile of their own, answers.
  hc_after t1 send working
  CODE=0
  OUT=$(env CLAUDECODE=1 CLAUDE_CODE_AGENT=my-own "$E" task answer demo ABC-1 "$a" approve 2>&1) || CODE=$?
  [ "$CODE" = 0 ] || fail "the human's own session could not answer: $OUT"
  [ "$(hc_sends)" = 't1 approve' ] || fail "the human's own answer was not sent: $(hc_sends)"
  hold_stop "$HOOK_PID"
}

# --- what the list reads from the watch, and the hook an agent starts with ----

# ocnus's watch on the merges keeps the pull requests it saw for a card
# that waits on its merge, and the list gives the ones still open, one in
# conflict among them, in place of every link in the question's text. The
# file goes once the card no longer waits.
asks_lists_the_open_pull_requests_the_watch_saw() {
  asks_demo
  merge_task api web
  merge_waits
  local out f=$HOME/.config/ocnus/merges/demo/ABC-3.pulls
  # Before the watch's first pass: the links in the question's own text.
  asks_json
  [ "$(ask_of ABC-3 .pulls)" = "[\"$API_PR\",\"$WEB_PR\"]" ] || fail "the links are not the text's before a pass: $ASKS"
  gh_answers api "$(pr_answer OPEN "$API_PR" 600 CONFLICTING)"
  gh_answers web "$(pr_answer MERGED "$WEB_PR" 600)"
  out=$(HC_TERMINAL_ID=t9 "$E" task merges --once 2>&1) || fail "the watch's pass exited non-zero: $out"
  [ "$(cat "$f" 2>&1)" = "conflict $API_PR
merged $WEB_PR" ] || fail "the pass did not keep the pull requests it saw: $(cat "$f" 2>&1)"
  asks_json
  [ "$(ask_of ABC-3 .pulls)" = "[\"$API_PR\"]" ] || fail "the list does not give the open pull request alone: $ASKS"
  out=$("$E" task asks demo 2>&1) || fail "task asks exited non-zero: $out"
  printf '%s\n' "$out" | grep -qxF "    pull requests: $API_PR" || fail "the list's text does not give the open pull request alone: $out"
  # A pass that cannot ask GitHub leaves the file as it was.
  gh_reset
  gh_fails_at api 1
  gh_fails_at web 1
  out=$(HC_TERMINAL_ID=t9 "$E" task merges --once 2>&1) || fail "the watch's pass exited non-zero with GitHub out of reach: $out"
  [ "$(cat "$f" 2>&1)" = "conflict $API_PR
merged $WEB_PR" ] || fail "a pass that could not ask GitHub changed the file: $(cat "$f" 2>&1)"
  # The card no longer waits: the next pass removes the file.
  hand ABC-3 'step: pr
status: answered
answer: stop here'
  out=$(HC_TERMINAL_ID=t9 "$E" task merges --once 2>&1) || fail "the watch's pass exited non-zero with no card waiting: $out"
  [ ! -e "$HOME/.config/ocnus/merges" ] || fail "the pull requests' file was not removed: $(find "$HOME/.config/ocnus/merges")"
}

# Every claude that `task new` and `task build` start is given the hook, in
# its one --settings=: a command that runs this copy of ocnus as `task hold`
# for its space and card, for every tool, with a week for Claude Code to let
# it wait. Run as Claude Code runs it, beside a prompt, the command lists
# the prompt and takes its answer.
agents_start_with_the_permission_hook() {
  "$E" install >/dev/null
  asks_demo
  stub claude
  : > "$TMP/herdr-calls.log"
  local settings cmd out
  "$E" task new demo ABC-4 >/dev/null 2>"$TMP/err" || fail "task new exited non-zero: $(cat "$TMP/err")"
  settings=$(sed -n 's/^do tab\.new //p' "$TMP/herdr-calls.log" | tail -n 1 |
    jq -r '[.argv[] | select(startswith("--settings="))] | if length == 1 then .[0] | ltrimstr("--settings=") else empty end')
  [ -n "$settings" ] || fail "task new did not give claude one --settings=: $(cat "$TMP/herdr-calls.log")"
  [ "$(printf '%s' "$settings" | jq -c '.hooks.PermissionRequest | [length, .[0].matcher, (.[0].hooks | length), .[0].hooks[0].type, .[0].hooks[0].timeout]')" = \
    '[1,"*",1,"command",604800]' ] || fail "the hook is not one command for every tool, with a week to wait: $settings"
  cmd=$(printf '%s' "$settings" | jq -r '.hooks.PermissionRequest[0].hooks[0].command')
  [ "$cmd" = "OCNUS_HOME='$HOME/.config/ocnus' '$REPO/cli/ocnus' task hold demo ABC-4" ] || fail "wrong command for the hook: $cmd"
  printf '%s' "$settings" | jq -e 'keys == ["hooks", "statusLine"]' >/dev/null || fail "the settings are not the hook and the statusLine: $settings"
  # The build agent gets the same, for its own card.
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" > "%s"\n' "$TMP/agent-args" > "$TMP/bin/claude"
  chmod +x "$TMP/bin/claude"
  mkdir -p "$T/abc-5-x/api"
  (cd "$T/abc-5-x/api" && "$E" task build demo abc-5 >/dev/null 2>"$TMP/err") || fail "task build exited non-zero: $(cat "$TMP/err")"
  [ "$(grep -c -e '^--settings=' "$TMP/agent-args")" = 1 ] || fail "task build did not give claude one --settings=: $(cat "$TMP/agent-args")"
  [ "$(sed -n 's/^--settings=//p' "$TMP/agent-args" | jq -r '.hooks.PermissionRequest[0].hooks[0].command')" = \
    "OCNUS_HOME='$HOME/.config/ocnus' '$REPO/cli/ocnus' task hold demo ABC-5" ] || fail "wrong command for the build agent's hook: $(cat "$TMP/agent-args")"

  # As Claude Code runs it: by a shell, in the agent's terminal, the prompt on stdin.
  core_terminals ABC-4:t4
  hc_term t4 blocked permission
  permission_input 'npm test' > "$TMP/hook-in"
  HC_TERMINAL_ID=t4 sh -c "$cmd" < "$TMP/hook-in" > "$TMP/hook-out" 2> "$TMP/hook-err" &
  local pid=$! n=0 id=''
  while [ "$n" -lt 100 ] && [ -z "$id" ]; do
    id=$("$E" task asks demo --json 2>/dev/null | jq -r '.questions[0].id // empty' 2>/dev/null)
    [ -n "$id" ] || real_sleep 0.05
    n=$((n + 1))
  done
  [ -n "$id" ] || { kill "$pid" 2>/dev/null; fail "the hook's command listed no prompt: $(cat "$TMP/hook-err")"; return; }
  answer demo ABC-4 "$id" allow
  [ "$CODE" = 0 ] || fail "the prompt of the hook's command could not be answered: $OUT"
  ended "$pid" || { kill "$pid" 2>/dev/null; fail "the hook's command did not end once answered"; }
  wait "$pid" 2>/dev/null
  [ "$(cat "$TMP/hook-out")" = '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}' ] ||
    fail "the hook's command did not print the decision: $(cat "$TMP/hook-out") $(cat "$TMP/hook-err")"
}

# --- the Needs you mod --------------------------------------------------------

# A method of the Needs you mod's code, NEEDS_YOU_CODE: from the line that
# starts with $1 after a method's indent to the line that ends it.
needs_you_method() {
  printf '%s\n' "$NEEDS_YOU_CODE" | awk -v m="  $1" 'index($0, m) == 1 { on = 1 } on { print } on && /^  }/{ exit }'
}
# The Needs you mod's code but the method that starts with $1.
needs_you_rest() {
  printf '%s\n' "$NEEDS_YOU_CODE" | awk -v m="  $1" 'index($0, m) == 1 { on = 1 } !on { print } on && /^  }/{ on = 0 }'
}

# The Needs you mod draws what `ocnus task asks <space> --json` lists for the
# space that is showing, and answers with `ocnus task answer`, holding no
# rules about questions, since no test can run a mod's code. Its heading
# counts the questions, and the one thing it orders is the merges, which it
# moves after the rest: nothing else is put out of ocnus's order. A question
# shows its card's title from `task ls <space> --json`, and its kind's word.
# Its buttons answer with a permission prompt's options as asks.sh has them,
# and a merge's with sdlc-pr's change. Open PR opens the pull request and
# runs nothing, and so does Something else, which sets ocnus.open for the
# opened agent. task answer runs only in answer(), with the question's card,
# its id and the option and no fallback, and the mod runs nothing but ocnus
# and readlink. ✓ Sent comes from exit 0 alone, and a refusal shows what
# ocnus said and puts the buttons back. It looks every second, reads every 4
# seconds, at once when Herdr's tabs change and once an answer has ended, and
# not while the window is hidden. It has a line for each thing that stands in
# place of the list, and its sample, which `herdr-app check` draws, has a
# question of each kind and each state of a click.
needs_you_mod_asks_ocnus() {
  local dir=$ROOT/herdr/mods/needs-you f sample body runner rest runs want allow refuse always change cards titled
  f=$dir/main.js
  [ -f "$f" ] || { fail "there is no herdr/mods/needs-you/main.js"; return; }
  jq -e '.place == "none" and .title == "Needs you"' "$dir/mod.json" >/dev/null 2>&1 ||
    fail "herdr/mods/needs-you/mod.json is not titled Needs you and placed by the layouts alone: $(cat "$dir/mod.json" 2>&1)"
  # Its code, without comments or the sample `herdr-app check` draws.
  NEEDS_YOU_CODE=$(awk '/^const SAMPLE = /{ skip = 1 } !skip && !/^ *\/\//{ print } skip && /^};/{ skip = 0 }' "$f")
  for want in '["space", "ls", "--json"]' '["task", "asks", space, "--json"]' '["task", "ls", space, "--json"]' \
    'const LINKED_AT = "/herdr/mods/needs-you";' '${appHome()}/mods/needs-you' 'cx.timer.every(LOOK_MS, ' \
    '`Needs you · ${questions.length}`' 'ordered(questions).map((q) => this.entry(' \
    '["permission", "Permission"]' '["approval", "Approve?"]' '["choice", "Asking"]' '["merge", "Merge?"]' \
    'q.kind === "merge" ? t.done : t.blocked' \
    'const NOT_A_SPACE = "This space is not an ocnus space.";' \
    'const OLD_CLI = "This ocnus cannot list the questions. Run: ocnus update";' \
    'const NOTHING = "Nothing needs you.";' 'failure(r, "ocnus task asks")' \
    'line(NOT_A_SPACE, ' 'line(OLD_CLI, ' 'line(this.error, ' 'line(NOTHING, '; do
    case $NEEDS_YOU_CODE in *"$want"*) ;; *) fail "main.js does not have: $want" ;; esac
  done
  grep -qE '^const LOOK_MS = 1000;' "$f" || fail "main.js does not look every second"
  grep -qE '^const ASKS_MS = 4000;' "$f" && grep -qE '^const DUE_MS = ASKS_MS - LOOK_MS / 2;' "$f" ||
    fail "main.js does not read the questions every 4 seconds, at the fourth look"
  grep -qE '^const TITLES_MS = 60000;' "$f" || fail "main.js does not read the titles every minute"
  # Which questions wait, and what became of an answer, are ocnus's to say.
  for want in ocnus.db readTextFile writeTextFile watchFolder 'asks/' '"needs-human"' '"answered"' '"merged"' \
    '"task", "log"' '"task", "hold"' 'hc(' '.sort(' '.reverse(' '.toSorted(' '.toReversed('; do
    case $NEEDS_YOU_CODE in *"$want"*) fail "main.js names $want outside its sample: that is ocnus's to say" ;; esac
  done
  # Most urgent first: the entries are drawn from ordered(), which is the
  # questions that are not merges, in ocnus's order, oldest first, then the
  # merges, in the same order.
  body=$(printf '%s\n' "$NEEDS_YOU_CODE" | awk '/^const ordered = /{ on = 1 } on { print } on && /^\];/{ exit }')
  [ "$body" = 'const ordered = (questions) => [
  ...questions.filter((q) => q.kind !== "merge"),
  ...questions.filter((q) => q.kind === "merge"),
];' ] || fail "ordered() does not keep ocnus's order with the merges moved after the rest: $body"

  # The buttons answer with the options as ocnus gives them.
  allow=$(sed -n "s/^ASK_ALLOW='\([^']*\)'.*/\1/p" "$ROOT/cli/lib/asks.sh")
  refuse=$(sed -n "s/.* ASK_REFUSE='\([^']*\)'.*/\1/p" "$ROOT/cli/lib/asks.sh")
  always=$(sed -n "s/.* ASK_ALWAYS='\([^']*\)'.*/\1/p" "$ROOT/cli/lib/asks.sh")
  change=$(sed -n 's/^options: merged | \([^|]*[^| ]\) | .*/\1/p' "$ROOT/skills/sdlc-pr/SKILL.md" | head -n 1)
  [ -n "$allow" ] && [ -n "$refuse" ] && [ -n "$always" ] ||
    fail "could not read a permission prompt's options from cli/lib/asks.sh: '$allow' '$refuse' '$always'"
  [ -n "$change" ] || fail "could not read the change a merge asks for from skills/sdlc-pr/SKILL.md"
  for want in "[\"$allow\", \"Yes\"]" "[\"$refuse\", \"No\"]" "[\"$always\", \"Yes, and don't ask again\"]" \
    '["merge", "Merge"]' "[\"$change\", \"Ask for changes\"]" 'o.charAt(0).toUpperCase() + o.slice(1)'; do
    case $NEEDS_YOU_CODE in *"$want"*) ;; *) fail "main.js does not have: $want" ;; esac
  done
  # Open PR, and Something else, answer nothing and run no command.
  body=$(needs_you_method 'buttons(')
  case $body in *'q.kind === "merge" && Array.isArray(q.pulls)'*'this.pull('*) ;;
    *) fail "a merge has no Open PR button for each of its pull requests: $body" ;; esac
  body=$(needs_you_method 'pull(')
  case $body in *'cx.open_url(url)'*) ;; *) fail "Open PR does not open the pull request with open_url: $body" ;; esac
  for want in 'this.ocnus(' 'exec(' 'this.answer(' 'setShared('; do
    case $body in *"$want"*) fail "Open PR does more than open the pull request: $want" ;; esac
  done
  body=$(needs_you_method 'open(')
  case $body in *'setShared("ocnus.open", { space, card: q.card })'*) ;;
    *) fail "Something else does not set ocnus.open to the card: $body" ;; esac
  for want in 'this.ocnus(' 'exec(' 'this.answer('; do
    case $body in *"$want"*) fail "Something else does more than open the agent: $want" ;; esac
  done
  body=$(needs_you_method 'rows(')
  for want in '(_e, cx) => this.answer(space, q, o, o, cx)' 'options.length + 1, SOMETHING_ELSE, t, () => this.open(space, q))'; do
    case $body in *"$want"*) ;; *) fail "rows() does not have: $want" ;; esac
  done
  for want in 'const SOMETHING_ELSE = "Something else";' '.toLowerCase() === SOMETHING_ELSE.toLowerCase()'; do
    case $NEEDS_YOU_CODE in *"$want"*) ;; *) fail "main.js does not have: $want" ;; esac
  done

  # task answer runs only in answer(), with no fallback, and ✓ Sent comes
  # from its exit 0 alone. Anything else puts the buttons or rows back, under
  # what ocnus said.
  body=$(needs_you_method 'answer(')
  [ -n "$body" ] || { fail "main.js has no answer()"; return; }
  case $body in *'this.ocnus(["task", "answer", space, q.card, q.id, option], { timeout: ANSWER_TIMEOUT_MS })'*) ;;
    *) fail "answer() does not run task answer with the question's card, its id and the option: $body" ;; esac
  case $body in *fallback*) fail "answer() runs task answer with a fallback: $body" ;; esac
  case $(needs_you_rest 'answer(') in *'"answer"'*) fail "main.js runs task answer outside answer()" ;; esac
  grep -qE '^const ANSWER_TIMEOUT_MS = 120000;' "$f" || fail "answer() does not give task answer 120 seconds"
  for want in 'if (r.code !== 0) failed = said(r)' 'failed = `Could not run ocnus: ' \
    'failed === null ? { state: "sent", label } : { state: "failed", label, said: failed }' \
    'this.again = true;' 'this.look(cx);'; do
    case $body in *"$want"*) ;; *) fail "answer() does not have: $want" ;; esac
  done
  [ "$(printf '%s\n' "$NEEDS_YOU_CODE" | grep -c 'state: "sent"')" = 1 ] || fail "something other than answer() marks a question sent"
  body=$(needs_you_method 'entry(')
  for want in 'const taken = st?.state === "sending" || st?.state === "sent";' 'st?.state === "failed"' '.child(st.said)' \
    '.when(!taken, (el) => el.child(HAS_BUTTONS.has(q.kind) ? this.buttons(space, q, t) : this.rows(space, q, t)))' \
    '.when(taken, (el) => el.child(this.status(st, t)))'; do
    case $body in *"$want"*) ;; *) fail "entry() does not have: $want" ;; esac
  done
  case $(needs_you_method 'status(') in *'`✓ Sent: ${st.label}`'*) ;; *) fail "status() does not show ✓ Sent and the choice" ;; esac
  [ "$(printf '%s\n' "$NEEDS_YOU_CODE" | grep -c '✓ Sent')" = 1 ] || fail "main.js shows ✓ Sent outside status()"

  # It looks every second, and reads nothing while the window is hidden.
  body=$(needs_you_method 'look(')
  [ -n "$body" ] || { fail "main.js has no look(cx)"; return; }
  [ "$(printf '%s\n' "$body" | sed -n 2p)" = '    if (window()?.visible === false) return;' ] ||
    fail "look() does not stop first while the window is hidden: $body"
  # A read is due 4 seconds after the last one began, not after it ended.
  for want in 'herdrSees(' 'seen !== this.seen' 'Date.now() - this.readAt >= DUE_MS' 'this.again ||' \
    'const started = Date.now();' 'this.readAt = started;'; do
    case $body in *"$want"*) ;; *) fail "look() does not have: $want" ;; esac
  done
  # It runs a command only in ocnus(): ocnus, and readlink to find the copy
  # it is linked from, and nothing else.
  runner=$(needs_you_method 'async ocnus(')
  [ -n "$runner" ] || { fail "main.js has no ocnus(args)"; return; }
  rest=$(needs_you_rest 'async ocnus(')
  case $rest in *'exec('*) fail "main.js runs a command outside ocnus(): $(printf '%s\n' "$rest" | grep -F 'exec(')" ;; esac
  runs=$(printf '%s\n' "$runner" | grep -o 'exec([^,]*' | grep -vx 'exec(this\.cmd' | grep -vx 'exec("readlink"')
  [ -z "$runs" ] || fail "ocnus() runs something other than ocnus: $runs"

  # The sample: each kind, the merge first, prompts with two options and with
  # three, a merge with two pull requests, an own last Something else, each
  # state of a click, and a card with no title.
  sample=$(awk '/^const SAMPLE = /{ on = 1 } on { print } on && /^};/{ exit }' "$f")
  for want in 'kind: "permission"' 'kind: "approval"' 'kind: "choice"' 'kind: "merge"' \
    'options: ["allow", "refuse"]' 'options: ["allow", "refuse", "allow from now on"]' '"something else"]' \
    'state: "sending"' 'state: "sent"' 'state: "failed"'; do
    case $sample in *"$want"*) ;; *) fail "main.js's sample does not have: $want" ;; esac
  done
  [ "$(printf '%s\n' "$sample" | grep -o 'kind: "[a-z]*"' | head -n 1)" = 'kind: "merge"' ] ||
    fail "the sample's first question is not a merge, for the order to move"
  printf '%s\n' "$sample" | grep -qE 'pulls: \["[^"]+", "[^"]+"\]' || fail "the sample has no merge with two pull requests"
  cards=$(printf '%s\n' "$sample" | grep -oE 'card: "[A-Z]+-[0-9]+"' | sed 's/^card: //' | LC_ALL=C sort -u)
  titled=$(printf '%s\n' "$sample" | grep -oE '^    "[A-Z]+-[0-9]+": "' | sed -E 's/^    ("[^"]+").*/\1/' | LC_ALL=C sort -u)
  [ -n "$(LC_ALL=C comm -23 <(printf '%s\n' "$cards") <(printf '%s\n' "$titled"))" ] || fail "the sample has no card without a title"
}

CASES="asks_says_when_none_waits asks_checks_its_arguments asks_lists_each_question
  asks_lists_a_permission_prompt asks_says_what_each_tool_would_do asks_gives_each_question_its_step
  hold_leaves_other_prompts_alone hold_removes_what_a_killed_hook_left answer_checks_its_arguments
  answer_sends_an_option_to_the_agent answer_waits_for_an_agent_ending_its_turn
  answer_decides_a_permission_prompt answer_takes_the_humans_own_words
  answer_merges_the_pull_requests answer_merges_only_the_open_ones answer_merges_nothing_github_would_not
  answer_merge_needs_gh answer_refuses_a_question_that_no_longer_waits answer_is_not_sent_twice
  answer_needs_a_running_agent answer_refuses_a_prompt_that_no_longer_waits answer_refuses_inside_an_agents_session
  asks_lists_the_open_pull_requests_the_watch_saw agents_start_with_the_permission_hook needs_you_mod_asks_ocnus"
