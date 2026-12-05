# Tests for the guard on a worktree's copy of ocnus (cli/lib/guard.sh):
# that it runs the commands that read and stops the rest, that it acts on the
# machine when asked, and that the installed copy is never stopped. Sourced by
# test/run.sh.

BLOCK='step: build
status: done
next: review
summary: Built the export.'

# The hand-offs recorded in the case's store.
handoff_rows() { sqlite3 "$HOME/.config/ocnus/ocnus.db" 'select count(*) from handoffs' 2>/dev/null || true; }

# A repo at $1 with one commit on main and no origin.
plain_repo() {
  git init -q -b main "$1"
  git -C "$1" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
}

# A machine with something in each place ocnus changes, made by the usual
# copy: Herdr's links and the skills, a space with a repo and a team, a
# hand-off, a saved Linear key, Claude Code's own file, an agent, and
# stand-ins for hc and Linear. Linear has the card ABC-122, of type feat. Then
# every call to a stand-in so far is forgotten.
guard_machine() {
  claude_state
  "$E" install >/dev/null
  plain_repo "$HOME/Dev/api"
  "$E" space new demo "$HOME/Dev/api" >/dev/null
  "$E" space team demo ABC >/dev/null
  "$E" task handoff demo ABC-122 <<< "$BLOCK" >/dev/null || fail "could not record a hand-off to start from"
  saved_key
  stub claude
  stub hc
  stub_linear
  linear_answers "$(card_answer ABC-122 'Insert task here' feat)"
  rm -f "$TMP"/*-calls.log "$TMP/curl-stdin.log"
}

# Run the worktree's copy with the arguments given, and stdin as it is. It has
# to stop with the guard's message and leave the machine as it was: nothing
# changed under HOME, and nothing asked of Herdr, hc, Linear or the agent.
refused() {
  local before after out log
  as_worktree
  before=$(machine_snapshot)
  if out=$("$E" "$@" 2>&1); then fail "\`$*\` exited zero: $out"; fi
  case $out in
    "ocnus: this is the copy of ocnus in the worktree $REPO."*"OCNUS_LIVE=1"*) ;;
    *) fail "\`$*\` did not stop with the guard's message: $out" ;;
  esac
  after=$(machine_snapshot)
  [ "$after" = "$before" ] ||
    fail "\`$*\` changed the machine: $(diff <(printf '%s\n' "$before") <(printf '%s\n' "$after"))"
  for log in herdr hc curl claude; do
    [ ! -s "$TMP/$log-calls.log" ] || fail "\`$*\` called $log: $(cat "$TMP/$log-calls.log")"
  done
}

# --- what a worktree's copy refuses -----------------------------------------

# One case for each branch of is_read in cli/lib/guard.sh, each refusing
# every command of that branch that changes the machine.

# The top-level commands that change the machine: install and update link
# Herdr's mods and layouts and the skills.
guard_refuses_install_and_update() {
  guard_machine
  refused install
  refused update
  refused update --no-pull
}

# Making a space, adding a repo to one, opening one and setting its teams.
guard_refuses_space_changes() {
  guard_machine
  refused space new other
  plain_repo "$HOME/Dev/web"
  refused space add demo "$HOME/Dev/web"
  refused space open demo
  refused space team demo XYZ
}

# Setting a profile changes the settings file, and the reviewer's file in
# Claude Code's agents folder. Only profile ls reads.
guard_refuses_profile_changes() {
  guard_machine
  refused profile set build effort high
  refused profile set reviewer model sonnet
  refused profile
  refused profile nonsense
}

# Saving a key, and the card skills' writes to Linear: a card's type, a
# section on stdin, making a card's slices and recording the cards that block
# a card, as sdlc-breakdown does once the card is approved, and moving a
# card, as sdlc-pr does once its pull requests are open. Whether archiving is
# on is read in a worktree; turning it on or off changes the settings file,
# so it is refused, and so is anything else after it.
guard_refuses_linear_changes() {
  guard_machine
  refused linear key <<< "lin_api_Other0123456789"
  refused linear type ABC-122 feat
  refused linear section ABC-122 Plan <<< "**Approach:** Build it."
  refused linear section ABC-122 Plan --replace <<< "**Approach:** Build it."
  refused linear section ABC-122 Review --replace <<< "Round 2, on api 3f2a91c. The tests pass."
  refused linear slices ABC-122 <<< "1. Staff can add a note
   A staff member can add a note to an order.
2. Staff can edit a note
   A staff member can change a note they wrote."
  refused linear block ABC-122 ABC-121
  refused linear move ABC-122 review
  refused linear move ABC-122 started
  refused linear move ABC-122 done
  refused linear archive on
  refused linear archive off
  refused linear archive on --json
  refused linear archive nonsense
}

# Starting a card, starting its task, putting its write-up session away,
# recording a hand-off, which leaves the store with the one it started with,
# ocnus's watch on the merges, which records them, answering a question,
# which types into an agent's terminal or merges on GitHub, the hook behind a
# permission prompt, which writes its question, the brief of a card's agent,
# which is a model call and keeps the brief it makes, and starting the task's
# agent, from the task's folder, as its tab does.
guard_refuses_task_changes() {
  guard_machine
  refused task new demo ABC-122
  refused task start demo ABC-122
  refused task close demo ABC-122
  refused task ready demo
  refused task handoff demo ABC-122 <<< "$BLOCK"
  refused task merges
  refused task merges --once
  refused task merges --wake
  refused task answer demo ABC-122 1 approve
  refused task answer demo ABC-122 1 merge
  refused task answer demo ABC-122 p0a1b2c3d allow
  refused task answer
  HC_TERMINAL_ID=t1 refused task hold demo ABC-122 \
    <<< '{"hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"npm test"}}'
  refused task hold
  refused task brief demo ABC-122
  refused task brief demo ABC-122 --json
  refused task brief demo ABC-122 --refresh
  refused task brief demo ABC-122 --json --refresh
  [ "$(handoff_rows)" = 1 ] || fail "the store has $(handoff_rows) hand-offs, not the one it started with"
  mkdir -p "$P/demo/tasks/abc-122-insert-task-here"
  cd "$P/demo/tasks/abc-122-insert-task-here" || return
  refused task build demo ABC-122
}

# Setting how the test runs use the processors changes the settings file, so
# `tests share` and `tests queue` are refused, and so is anything else after
# it. Only `tests` and `tests ls`, each alone or with --json, read. `tests
# run` records a test run in the host's readings, so it is refused too.
tests_is_refused_in_a_worktree() {
  guard_machine
  refused tests share
  refused tests queue
  refused tests queue --json
  refused tests --json queue
  refused tests --json --json
  refused tests nonsense
  refused tests ls share
  refused tests ls --json --json
  refused tests run true
  refused tests run
}

# Turning the breakdown approval off or on changes the settings file, so
# `approval --breakdown off` and `approval --breakdown on` are refused, and
# so is anything else after it. Only `approval` alone, or with --json, reads.
approval_is_refused_in_a_worktree() {
  guard_machine
  refused approval --breakdown off
  refused approval --breakdown on
  refused approval --breakdown off --json
  refused approval --json --breakdown off
  refused approval nonsense
}

# Turning the chain off or on changes the settings file, so `chain off` and
# `chain on` are refused, and so is anything else after it. Only `chain`
# alone, or with --json, reads.
chain_is_refused_in_a_worktree() {
  guard_machine
  refused chain off
  refused chain on
  refused chain off --json
  refused chain --json off
  refused chain nonsense
}

# Setting the billing changes the settings file, and saving a key the env
# file, so `billing api`, `billing subscription` and `billing key` are
# refused, and so is anything else after it. `billing key --print` changes
# nothing, but it prints the saved key, so it is refused too. Only `billing`
# alone, or with --json, reads.
billing_is_refused_in_a_worktree() {
  guard_machine
  refused billing api
  refused billing subscription
  refused billing api --json
  refused billing --json api
  refused billing key
  printf '%s\n' sk-ant-api03-Guarded0123 > "$TMP/key"
  refused billing key < "$TMP/key"
  refused billing key --print
  refused billing nonsense
}

# Saving a usage reading changes the usage file, and with its agent's words
# the cost file too, so `usage record`, which only an agent's statusLine
# runs, is refused, with the words or without, whatever is on stdin, and so
# is anything else after `usage`. Only `usage` alone, or with --json, reads.
usage_record_is_refused_in_a_worktree() {
  guard_machine
  local now
  now=$(date +%s)
  status_json 12 $((now + 3600)) 34 $((now + 86400)) > "$TMP/status.json"
  refused usage record < "$TMP/status.json"
  refused usage record < /dev/null
  refused usage record demo ABC-122 build subscription < "$TMP/status.json"
  refused usage record demo ABC-122 write-up api < "$TMP/status.json"
  refused usage --json record
  refused usage record --json
  refused usage nonsense
  [ ! -e "$(usage_file)" ] || fail "a refused usage record saved a reading: $(cat "$(usage_file)")"
  [ ! -e "$(cost_file)" ] || fail "a refused usage record made a cost file: $(cost_q 'select * from sessions;')"
}

# The guard lists what may run, so a command it does not know is refused,
# such as one added after it. `project` is no command, so its ls is not a
# read either.
guard_refuses_a_command_it_does_not_know() {
  guard_machine
  refused linear nonsense ABC-122
  refused task nonsense demo
  refused space nonsense
  refused project nonsense
  refused project ls
  refused nonsense
}

# A copy in a worktree git itself made is a worktree's copy.
guard_knows_a_worktree_git_made() {
  guard_machine
  plain_repo "$TMP/src"
  git -C "$TMP/src" worktree add -q -b wt "$TMP/wt"
  cp -R "$REPO/cli" "$REPO/herdr" "$REPO/skills" "$REPO/prompts" "$TMP/wt/"
  local before out
  before=$(machine_snapshot)
  if out=$("$TMP/wt/cli/ocnus" space new other 2>&1); then fail "space new exited zero: $out"; fi
  case $out in *"copy of ocnus in the worktree $TMP/wt."*) ;; *) fail "did not stop with the guard's message: $out" ;; esac
  [ "$(machine_snapshot)" = "$before" ] || fail "changed the machine"
}

# --- what a worktree's copy runs --------------------------------------------

# One team's open statuses and one card in each, as Linear answers `task ls`.
TEAM_CARDS='{"data":{
  "teams":{"nodes":[{"key":"ABC"}]},
  "workflowStates":{"nodes":[
    {"name":"Backlog","type":"backlog","position":0,"team":{"key":"ABC"}},
    {"name":"In Progress","type":"started","position":1,"team":{"key":"ABC"}}]},
  "issues":{"nodes":[
    {"identifier":"ABC-2","title":"Second card","url":"https://linear.app/x/issue/ABC-2/second-card","updatedAt":"2024-02-01T00:00:00.000Z","state":{"name":"In Progress","type":"started"}},
    {"identifier":"ABC-1","title":"First card","url":"https://linear.app/x/issue/ABC-1/first-card","updatedAt":"2024-01-01T00:00:00.000Z","state":{"name":"Backlog","type":"backlog"}}],
    "pageInfo":{"hasNextPage":false,"endCursor":null}}}}'

# Every command that only reads, one to a line.
READS='help
status
space ls
space ls --json
space team demo
profile ls
profile ls --json
linear archive
linear archive --json
tests
tests --json
tests ls
tests ls --json
approval
approval --json
billing
billing --json
chain
chain --json
usage
usage --json
task ls demo
task ls demo --json
task log demo
task log demo --json
task log demo ABC-122
task log demo ABC-122 --json
task asks demo
task asks demo --json'

# Run every read, and print what each printed and how it exited. How long a
# card has stood where it is, how old the usage reading is, and how long ago
# a question was asked, count on from now, so they are left out. In the list
# of cards the card's total follows the time.
all_reads() {
  local r code
  while IFS= read -r r; do
    printf '$ ocnus %s\n' "$r"
    # shellcheck disable=SC2086
    "$E" $r 2>&1 && code=0 || code=$?
    printf '[exit %s]\n' "$code"
  done <<< "${1:-$READS}" |
    sed -E -e 's/ for [0-9][0-9dhms ]*(, |$)/ for (time)\1/' -e 's/"for":"[^"]*","seconds":[0-9]+/"for":(time)/g' \
      -e 's/read [0-9][0-9dhms ]* ago/read (time) ago/' -e 's/"age":"[^"]*"/"age":(time)/' \
      -e 's/(asked [0-9TZ:-]+, )[0-9][0-9dhms ]* ago/\1(time) ago/' \
      -e 's/("at":"[^"]*","seconds":)[0-9]+(,"summary")/\1(time)\2/g' \
      -e 's/"waiting":"waiting on the human for [^"]*"/"waiting":(time)/g'
}

# They print what the usual copy prints, and leave the machine exactly as it
# was, the hand-off store and the settings file included.
guard_runs_the_reads_and_changes_nothing() {
  guard_machine
  # A build effort that is not the default, for `profile ls` to read.
  "$E" profile set build effort high >/dev/null || fail "could not set the build's effort to start from"
  linear_answers "$TEAM_CARDS"
  # ABC-122's tab is open, for `task log` to ask hc about.
  herdr_tabs abc-122-insert-task-here:t1
  # A usage reading, as an agent's statusLine saves one, for `usage` to read.
  local now
  now=$(date +%s)
  status_json 12 $((now + 3600)) 34 $((now + 86400)) | "$E" usage record || fail "could not save a usage reading to start from"
  # A question that waits on the human, for `task asks` to list.
  "$E" task handoff demo ABC-7 >/dev/null <<< 'step: build
status: needs-human
question: The export has two formats. Which one?
options: CSV | JSON' || fail "could not record a question to start from"
  rm -f "$TMP"/*-calls.log
  local usual worktree before
  usual=$(all_reads)
  as_worktree
  before=$(machine_snapshot)
  worktree=$(all_reads)
  [ "$(machine_snapshot)" = "$before" ] ||
    fail "the reads changed the machine: $(diff <(printf '%s\n' "$before") <(machine_snapshot))"
  [ "$worktree" = "$usual" ] ||
    fail "a worktree's copy read otherwise: $(diff <(printf '%s\n' "$usual") <(printf '%s\n' "$worktree"))"
  case $usual in *'ABC-2  Second card'*'build done, then review'*'Built the export.'*) ;; *) fail "the reads did not show the cards and the hand-off: $usual" ;; esac
  case $usual in *'$ ocnus linear archive'$'\n''Archiving is off'*'"archive":false'*) ;; *) fail "linear archive did not say archiving is off: $usual" ;; esac
  case $usual in *'build     opus     high'*'"name":"build","model":"opus","effort":"high"'*) ;; *) fail "profile ls did not show the build at high: $usual" ;; esac
  case $usual in *'$ ocnus tests'$'\n''Test runs share the processors'*'"tests":"share"'*) ;; *) fail "tests did not say the test runs share: $usual" ;; esac
  case $usual in *'$ ocnus tests ls'$'\n''No test runs going. Test runs share'*'"note":"No test runs going","runs":[]'*) ;; *) fail "tests ls did not say no test run is going: $usual" ;; esac
  case $usual in *'$ ocnus approval'$'\n''The breakdown approval is on'*'"approval":{"breakdown":true}'*) ;; *) fail "approval did not say the breakdown approval is on: $usual" ;; esac
  case $usual in *'$ ocnus billing'$'\n''Billing is on the subscription'*'"billing":"subscription","key":false'*) ;; *) fail "billing did not say it is on the subscription: $usual" ;; esac
  case $usual in *'$ ocnus chain'$'\n''The chain is on'*'"chain":true'*) ;; *) fail "chain did not say the chain is on: $usual" ;; esac
  case $usual in *'$ ocnus usage'$'\n''Claude usage limits, read (time) ago:'$'\n''  five-hour  12% used'*'"used":34'*) ;; *) fail "usage did not give the reading: $usual" ;; esac
  case $usual in *'ABC-7  choice  '*'asked '*', (time) ago, agent not running'*'    options: CSV | JSON'*'"kind":"choice","text":"The export has two formats. Which one?","options":["CSV","JSON"]'*) ;;
    *) fail "task asks did not list the question: $usual" ;;
  esac
  # `task log` asks Herdr whether it is running and what tabs it has open,
  # herdr-core which terminals are labelled with the space, and hc what each
  # of a card's terminals is doing, and `status` asks herdr-core whether it is
  # running. Each of those only reads, and no read asks Herdr or hc for
  # anything else.
  ! grep -Evx 'status|ls' "$TMP/herdr-calls.log" >/dev/null 2>&1 ||
    fail "a read asked Herdr for more than what it shows: $(grep -Evx 'status|ls' "$TMP/herdr-calls.log")"
  grep -qx 'get t1 --json' "$TMP/hc-calls.log" 2>/dev/null || fail "task log did not ask hc about the card's tab: $(hc_calls)"
  grep -qx 'server status --json' "$TMP/hc-calls.log" 2>/dev/null || fail "status did not ask herdr-core whether it is running: $(hc_calls)"
  ! grep -Evx 'get t1 --json|ls --json --label ocnus\.space=demo|server status --json' "$TMP/hc-calls.log" >/dev/null 2>&1 ||
    fail "a read asked hc for more than what a terminal is doing: $(grep -Evx 'get t1 --json|ls --json --label ocnus\.space=demo|server status --json' "$TMP/hc-calls.log")"
}

# What the agents used is read in a worktree as the usual copy reads it: the
# figures in a card's log, in its JSON and in the space's list, and, with
# billing on api, the spend `usage` gives. The cost file is opened
# read-only, and the machine is left exactly as it was.
guard_reads_what_the_agents_used() {
  guard_machine
  printf '%s\n' sk-ant-api03-Guarded0123 | "$E" billing key >/dev/null || fail "could not save an Anthropic key"
  "$E" billing api >/dev/null || fail "billing api exited non-zero"
  # ABC-7's build agent, on the key, with one turn in its build step.
  sqlite3 "$HOME/.config/ocnus/ocnus.db" "insert into handoffs (at, space, card, step, status, next) values
    ('2026-01-01T10:00:00Z', 'demo', 'ABC-7', 'start', 'done', 'build');" || fail "could not put ABC-7's start in"
  reading ABC-7 build api s1 0
  first_read s1 2026-01-01T10:00:05Z
  turn_line "$(transcript s1)" msg_a 2026-01-01T10:01:00Z 10 100 1000 500
  reading ABC-7 build api s1 1.25
  sqlite3 "$HOME/.config/ocnus/ocnus.db" "insert into handoffs (at, space, card, step, status, next) values
    ('2026-01-01T10:10:00Z', 'demo', 'ABC-7', 'build', 'done', 'review');" || fail "could not put ABC-7's build in"
  local reads='task log demo
task log demo --json
task log demo ABC-7
task log demo ABC-7 --json
usage
usage --json' usual worktree before
  usual=$(all_reads "$reads")
  as_worktree
  before=$(machine_snapshot)
  worktree=$(all_reads "$reads")
  [ "$(machine_snapshot)" = "$before" ] ||
    fail "the reads changed the machine: $(diff <(printf '%s\n' "$before") <(machine_snapshot))"
  [ "$worktree" = "$usual" ] ||
    fail "a worktree's copy read otherwise: $(diff <(printf '%s\n' "$usual") <(printf '%s\n' "$worktree"))"
  case $worktree in *'ABC-7      agent not running            for (time), 2k tokens, $1.25 spent on the API key'*) ;;
    *) fail "the list does not give ABC-7's total: $worktree" ;; esac
  case $worktree in *'    tokens: 2k in (66% from cache), 100 out, $1.25 spent on the API key'*) ;;
    *) fail "ABC-7's log does not give its build step's figures: $worktree" ;; esac
  case $worktree in *'"spent":{"tokens":{"total":1610,'*) ;; *) fail "ABC-7's JSON does not give its total: $worktree" ;; esac
  case $worktree in *'Spent on the API key today: $1.25, most of it on ABC-7 in demo ($1.25)'*'"spend":{"today":{"usd":1.25,'*) ;;
    *) fail "usage does not give what was spent on the key today: $worktree" ;; esac
}

# The space commands that read run in a worktree. Making a space is refused.
guard_runs_the_space_reads() {
  guard_machine
  as_worktree
  local out before
  before=$(machine_snapshot)
  out=$("$E" space ls 2>"$TMP/err") || fail "space ls exited non-zero: $(cat "$TMP/err")"
  case $out in "demo"$'\n'"  $HOME/Dev/api") ;; *) fail "space ls printed: $out" ;; esac
  [ ! -s "$TMP/err" ] || fail "space ls said something on stderr: $(cat "$TMP/err")"
  out=$("$E" space team demo 2>"$TMP/err") || fail "space team exited non-zero: $(cat "$TMP/err")"
  [ "$out" = ABC ] || fail "space team printed: $out"
  [ "$(machine_snapshot)" = "$before" ] || fail "the reads changed the machine"
  [ ! -s "$TMP/herdr-calls.log" ] || fail "a read called Herdr: $(cat "$TMP/herdr-calls.log")"
  refused space new other
}

# A stand-in for sqlite3 that passes each call on to the real one, and notes
# whether it was asked to open the store read-only.
spy_sqlite() {
  local real
  real=$(command -v sqlite3)
  cat > "$TMP/bin/sqlite3" <<EOF
#!/usr/bin/env bash
ro=rw
for a in "\$@"; do [ "\$a" != -readonly ] || ro=ro; done
echo "\$ro" >> "$TMP/sqlite3-calls.log"
exec "$real" "\$@"
EOF
  chmod +x "$TMP/bin/sqlite3"
}

guard_opens_the_store_read_only() {
  guard_machine
  spy_sqlite
  "$E" task log demo ABC-122 >/dev/null || fail "the usual copy's task log exited non-zero"
  [ -s "$TMP/sqlite3-calls.log" ] || fail "the usual copy did not open the store"
  ! grep -qx ro "$TMP/sqlite3-calls.log" || fail "the usual copy opened the store read-only"
  rm -f "$TMP/sqlite3-calls.log"
  as_worktree
  "$E" task log demo ABC-122 >/dev/null || fail "a worktree's task log exited non-zero"
  "$E" task log demo --json >/dev/null || fail "a worktree's task log --json exited non-zero"
  [ -s "$TMP/sqlite3-calls.log" ] || fail "a worktree's copy did not open the store"
  ! grep -qx rw "$TMP/sqlite3-calls.log" || fail "a worktree's copy opened the store to write: $(cat "$TMP/sqlite3-calls.log")"
}

# Whether the host is recorded, and the report on its readings, are read in a
# worktree as the usual copy reads them, and the readings are left as they
# were.
guard_lets_host_report_run() {
  guard_machine
  # Now is the same for both copies, so that their reports are too.
  printf '#!/usr/bin/env bash\n[ "$*" != +%%s ] || { echo 1795953600; exit 0; }\nexec /bin/date "$@"\n' > "$TMP/bin/date"
  chmod +x "$TMP/bin/date"
  mkdir -p "$HOME/.config/ocnus/host"
  sqlite3 "$HOME/.config/ocnus/host/readings.db" "create table readings (at integer not null, secs integer not null,
    agents integer not null, cpu_busy real, mem_pressure integer, disk_free_pct real, cpu_self real);
    insert into readings values (1795953540, 10, 1, 95, 1, 50, 0.3);" ||
    fail "could not make readings to start from"
  local usual worktree before
  usual=$("$E" host 2>&1; "$E" host report 2>&1; "$E" host report 1h 2>&1)
  as_worktree
  before=$(machine_snapshot)
  worktree=$("$E" host 2>&1; "$E" host report 2>&1; "$E" host report 1h 2>&1) || fail "a worktree's host report exited non-zero: $worktree"
  [ "$(machine_snapshot)" = "$before" ] || fail "the host's reads changed the machine: $(diff <(printf '%s\n' "$before") <(machine_snapshot))"
  [ "$worktree" = "$usual" ] || fail "a worktree's copy read otherwise: $(diff <(printf '%s\n' "$usual") <(printf '%s\n' "$worktree"))"
  case $usual in "Recording is on"*'  recorded   10s of 7d 00h'*'  recorded   10s of 1h 00m'*) ;; *) fail "the reads did not show the reading: $usual" ;; esac
}

# A card's readings, step by step, are read in a worktree as the usual copy
# reads them: `host report --card <space> <card> --json`, with --json before
# --card too. Both copies find the same steps and readings, the worktree's
# opens the hand-off store read-only, and the machine is left as it was. A
# report with other words than those is still refused.
guard_lets_a_cards_host_report_run() {
  guard_machine
  local now=1795953600 usual worktree before form
  # Now is the same for both copies, so that the step under way ends at one
  # time in both.
  printf '#!/usr/bin/env bash\n[ "$*" != +%%s ] || { echo %s; exit 0; }\nexec /bin/date "$@"\n' "$now" > "$TMP/bin/date"
  chmod +x "$TMP/bin/date"
  # ABC-122's task started 10 minutes before now, and its build step handed
  # on 5 minutes later to the review step, which is under way.
  sqlite3 "$HOME/.config/ocnus/ocnus.db" "delete from handoffs;
    insert into handoffs (at, space, card, step, status, next) values
      (strftime('%Y-%m-%dT%H:%M:%SZ', $((now - 600)), 'unixepoch'), 'demo', 'ABC-122', 'start', 'done', 'build'),
      (strftime('%Y-%m-%dT%H:%M:%SZ', $((now - 300)), 'unixepoch'), 'demo', 'ABC-122', 'build', 'done', 'review');" ||
    fail "could not put the hand-offs to start from"
  mkdir -p "$HOME/.config/ocnus/host"
  sqlite3 "$HOME/.config/ocnus/host/readings.db" "create table readings (at integer not null, secs integer not null,
    agents integer not null, cpu_busy real, mem_pressure integer, mem_used_mb integer);
    insert into readings values ($((now - 590)), 10, 1, 95.5, 1, 3000), ($((now - 290)), 10, 1, 40.5, 2, 3100),
      ($((now - 10)), 10, 1, 12.5, 4, 3200);" ||
    fail "could not make readings to start from"
  spy_sqlite
  usual=$("$E" host report --card demo ABC-122 --json 2>&1; "$E" host report --json --card demo abc-122 2>&1)
  ! grep -qx ro "$TMP/sqlite3-calls.log" || fail "the usual copy opened the store read-only"
  rm -f "$TMP/sqlite3-calls.log"
  as_worktree
  before=$(machine_snapshot)
  worktree=$("$E" host report --card demo ABC-122 --json 2>&1 && "$E" host report --json --card demo abc-122 2>&1) ||
    fail "a worktree's host report for a card exited non-zero: $worktree"
  [ "$(machine_snapshot)" = "$before" ] ||
    fail "a card's host report changed the machine: $(diff <(printf '%s\n' "$before") <(machine_snapshot))"
  [ "$worktree" = "$usual" ] || fail "a worktree's copy read otherwise: $(diff <(printf '%s\n' "$usual") <(printf '%s\n' "$worktree"))"
  [ -s "$TMP/sqlite3-calls.log" ] || fail "a worktree's copy did not open the store"
  ! grep -qx rw "$TMP/sqlite3-calls.log" || fail "a worktree's copy opened the store to write: $(cat "$TMP/sqlite3-calls.log")"
  # Both forms gave the card's two steps, each with its own readings.
  [ "$(printf '%s\n' "$usual" | wc -l | tr -d ' ')" = 2 ] || fail "the two forms did not print a line each: $usual"
  [ "$(printf '%s\n' "$usual" | sort -u | wc -l | tr -d ' ')" = 1 ] || fail "the two forms printed otherwise: $usual"
  form=$(printf '%s\n' "$usual" | head -n 1 |
    jq -c '[.space, .card, .recording, [.steps[] | [.step, .open, .seconds, .readings, [.points[] | [.cpu_busy, .mem_used_mb, .mem_pressure]]]]]' 2>&1)
  [ "$form" = '["demo","ABC-122",true,[["build",false,300,1,[[95.5,3000,"normal"]]],["review",true,300,2,[[40.5,3100,"warning"],[12.5,3200,"critical"]]]]]' ] ||
    fail "the reads did not give the card's steps and readings: $form, from: $usual"
  for log in herdr hc curl claude; do
    [ ! -s "$TMP/$log-calls.log" ] || fail "a card's host report called $log: $(cat "$TMP/$log-calls.log")"
  done
  # A period beside the form, a word in place of --json, and a form cut short.
  refused host report --card demo ABC-122 --json 7d
  refused host report 7d --card demo ABC-122 --json
  refused host report --card demo ABC-122 7d
  refused host report --card demo ABC-122 --jsno
  refused host report --card demo ABC-122
  refused host report --card demo --json
}

# Turning recording on or off makes or deletes the readings, and the
# recorder writes them.
guard_refuses_host_on() {
  guard_machine
  refused host on
  refused host off
  refused host record
  refused host report 7d 1h
  refused host nonsense
}

# --- asked, a worktree's copy acts on the machine ---------------------------

guard_runs_task_start_when_asked() {
  guard_machine
  as_worktree
  OCNUS_LIVE=1 "$E" task start demo ABC-122 >/dev/null 2>"$TMP/err" || fail "task start exited non-zero: $(cat "$TMP/err")"
  local wt=$P/demo/tasks/abc-122-insert-task-here/api
  [ -d "$wt" ] || fail "made no worktree"
  [ "$(git -C "$wt" rev-parse --abbrev-ref HEAD 2>/dev/null)" = feat/abc-122-insert-task-here ] || fail "the worktree is not on the card's branch"
  [ "$(last_call)" = "do tab.new {\"name\":\"abc-122-insert-task-here\",\"folder\":\"$wt\",\"argv\":[\"/bin/sh\",\"-c\",\"ocnus task build demo ABC-122\"]}" ] ||
    fail "did not ask Herdr for the tab that starts the agent: $(last_call)"
  grep -q '^label t9 ocnus.space=demo ocnus.card=ABC-122 ' "$TMP/hc-calls.log" || fail "did not label the tab's terminal: $(hc_calls)"
}

# Asked, the store is opened to write, so a hand-off is recorded.
guard_records_a_handoff_when_asked() {
  guard_machine
  as_worktree
  OCNUS_LIVE=1 "$E" task handoff demo ABC-122 <<< "$BLOCK" >/dev/null || fail "task handoff exited non-zero"
  [ "$(handoff_rows)" = 2 ] || fail "the store has $(handoff_rows) hand-offs, not 2"
}

# Only 1 asks.
guard_takes_only_1_as_asking() {
  guard_machine
  OCNUS_LIVE=yes refused space new other
  OCNUS_LIVE=0 refused space new other
}

# Asking is for one run. A line in the env file would leave it on for every
# run, so the file cannot set it.
guard_does_not_take_asking_from_the_env_file() {
  guard_machine
  printf 'OCNUS_LIVE=1\n' >> "$(env_file)"
  refused space new other
}

# --- the copy this machine runs is never stopped ----------------------------

# A worktree of some repo, to run commands from.
worktree_folder() {
  plain_repo "$TMP/src"
  git -C "$TMP/src" worktree add -q -b wt "$TMP/wt"
}

# The usual copy, a main checkout's, run from inside a worktree.
guard_never_stops_the_main_checkout() {
  worktree_folder
  cd "$TMP/wt" || return
  "$E" space new demo >/dev/null 2>"$TMP/err" || fail "space new exited non-zero: $(cat "$TMP/err")"
  "$E" task handoff demo ABC-122 <<< "$BLOCK" >/dev/null 2>"$TMP/err" || fail "task handoff exited non-zero: $(cat "$TMP/err")"
  [ "$(handoff_rows)" = 1 ] || fail "the store has $(handoff_rows) hand-offs, not 1"
}

# A copy with no .git, as npm installs it, run from inside a worktree.
guard_never_stops_an_npm_install() {
  rm -rf "$REPO/.git"
  worktree_folder
  cd "$TMP/wt" || return
  "$E" space new demo >/dev/null 2>"$TMP/err" || fail "space new exited non-zero: $(cat "$TMP/err")"
  "$E" task handoff demo ABC-122 <<< "$BLOCK" >/dev/null 2>"$TMP/err" || fail "task handoff exited non-zero: $(cat "$TMP/err")"
  [ "$(handoff_rows)" = 1 ] || fail "the store has $(handoff_rows) hand-offs, not 1"
}

# A .git file that is not a worktree's, such as a submodule's, or one under a
# folder that only happens to be called worktrees, is not guarded.
guard_leaves_other_git_files_alone() {
  rm -rf "$REPO/.git"
  printf 'gitdir: %s\n' "$TMP/super/.git/modules/repo" > "$REPO/.git"
  "$E" space new demo >/dev/null 2>"$TMP/err" || fail "with a submodule's .git: $(cat "$TMP/err")"
  printf 'gitdir: %s\n' "$TMP/worktrees/super/.git/modules/repo" > "$REPO/.git"
  "$E" space new other >/dev/null 2>"$TMP/err" || fail "under a folder called worktrees: $(cat "$TMP/err")"
}

# --- what the message says --------------------------------------------------

# It names the copy to run for the card's own steps, a test case to try a
# command that changes the machine, and the command that runs it for real,
# which does: asked, the worktree's copy makes the space and trusts its
# folder.
guard_says_which_copy_to_run() {
  guard_machine
  as_worktree
  local out want live
  out=$("$E" space new other 2>&1)
  for want in 'run plain `ocnus`' 'write a test case' "OCNUS_LIVE=1 $REPO/cli/ocnus space new other"; do
    case $out in *"$want"*) ;; *) fail "the message does not say '$want': $out" ;; esac
  done
  # Only that command, so that nothing else the output holds is ever run.
  live=$(printf '%s\n' "$out" | tail -n 1)
  live=${live#"${live%%[![:space:]]*}"}
  [ "$live" = "OCNUS_LIVE=1 $REPO/cli/ocnus space new other" ] || { fail "the last line is not the command to run: $out"; return; }
  eval "$live" >/dev/null 2>"$TMP/err" || fail "the command it gives exited non-zero: $live: $(cat "$TMP/err")"
  [ -f "$P/other/SPACE.md" ] || fail "the command it gives made no space: $live"
  is_trusted "$P/other" || fail "the command it gives did not trust the space's folder: $live"
}

# A word with a space in it is quoted, so the command can be pasted.
guard_quotes_the_command_it_gives() {
  guard_machine
  as_worktree
  local out
  out=$("$E" space add demo "$HOME/My repos/web" 2>&1)
  case $out in *"OCNUS_LIVE=1 $REPO/cli/ocnus space add demo '$HOME/My repos/web'") ;; *) fail "did not quote the path: $out" ;; esac
}

CASES="guard_refuses_install_and_update guard_refuses_space_changes
guard_refuses_profile_changes guard_refuses_linear_changes guard_refuses_task_changes
tests_is_refused_in_a_worktree approval_is_refused_in_a_worktree billing_is_refused_in_a_worktree
chain_is_refused_in_a_worktree usage_record_is_refused_in_a_worktree
guard_refuses_a_command_it_does_not_know
guard_lets_host_report_run guard_lets_a_cards_host_report_run guard_refuses_host_on
guard_knows_a_worktree_git_made
guard_runs_the_reads_and_changes_nothing guard_reads_what_the_agents_used guard_runs_the_space_reads guard_opens_the_store_read_only
guard_runs_task_start_when_asked guard_records_a_handoff_when_asked
guard_takes_only_1_as_asking guard_does_not_take_asking_from_the_env_file
guard_never_stops_the_main_checkout guard_never_stops_an_npm_install guard_leaves_other_git_files_alone
guard_says_which_copy_to_run guard_quotes_the_command_it_gives"
