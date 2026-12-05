# Tests for hand-offs: `task handoff`, `task log` and the store behind them.
# They run against the real sqlite3. Sourced by test/run.sh.

STORE() { printf '%s\n' "${OCNUS_HOME:-$HOME/.config/ocnus}/ocnus.db"; }
# Run one query against the store and print its answer.
q() { sqlite3 "$(STORE)" "$1" 2>/dev/null; }
rows() { q 'select count(*) from handoffs' || true; }

demo() { "$E" space new demo >/dev/null; }
# Hand the block in $1 off for ABC-122 in demo.
hand() { printf '%s\n' "$1" | "$E" task handoff demo ABC-122; }

DONE_BLOCK='step: define
status: done
next: plan
summary: Set the type to fix.
flags: Not reproduced.'

handoff_records_a_done_step() {
  demo
  out=$(hand "$DONE_BLOCK") || fail "task handoff exited non-zero"
  [ "$out" = "$DONE_BLOCK" ] || fail "did not print the block back: $out"
  [ "$(rows)" = 1 ] || fail "expected one row, got $(rows)"
  got=$(q "select space || '|' || card || '|' || step || '|' || status || '|' || next || '|' || summary || '|' || flags from handoffs")
  [ "$got" = 'demo|ABC-122|define|done|plan|Set the type to fix.|Not reproduced.' ] || fail "wrong row: $got"
  at=$(q 'select at from handoffs')
  re='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
  [[ $at =~ $re ]] || fail "the time is not UTC in ISO form: $at"
  [ -z "$(q 'select question || options || reason from handoffs')" ] || fail "fields that were not given are not empty"
}

handoff_prints_the_block_in_the_usual_order() {
  demo
  out=$(hand 'flags: Not reproduced.
summary: Set the type to fix.

next: plan
status: done
step: define') || fail "task handoff exited non-zero"
  [ "$out" = "$DONE_BLOCK" ] || fail "did not put the lines in the usual order: $out"
}

handoff_records_a_question() {
  demo
  block='step: breakdown
status: needs-human
summary: fix, one piece.
question: Approve ABC-122 as specified, planned and broken down?
options: approve | change breakdown | change plan | change specification'
  out=$(hand "$block") || fail "task handoff exited non-zero"
  [ "$out" = "$block" ] || fail "did not print the block back: $out"
  got=$(q "select status || '|' || question || '|' || options from handoffs")
  [ "$got" = 'needs-human|Approve ABC-122 as specified, planned and broken down?|approve | change breakdown | change plan | change specification' ] ||
    fail "wrong row: $got"
}

handoff_records_a_failure() {
  demo
  hand 'step: plan
status: failed
reason: The card has no Specification.' >/dev/null || fail "task handoff exited non-zero"
  [ "$(q "select step || '|' || status || '|' || reason from handoffs")" = 'plan|failed|The card has no Specification.' ] ||
    fail "wrong row: $(q 'select * from handoffs')"
}

# The block in $1 must be refused with a message holding $2, and leave no row.
refused() {
  local out
  if out=$(hand "$1" 2>&1); then fail "accepted a block it should refuse: $1"; fi
  case $out in *"$2"*) ;; *) fail "the refusal does not mention '$2': $out" ;; esac
  [ "$(rows)" = 0 ] || [ -z "$(rows)" ] || fail "recorded a refused hand-off: $1"
}

handoff_refuses_a_missing_line() {
  demo
  refused 'step: define
status: done
summary: Done.' 'next'
  refused 'step: define
status: done
next: plan' 'summary'
  refused 'step: define
status: needs-human
question: Which users?' 'options'
  refused 'step: define
status: failed' 'reason'
  refused 'step: define
next: plan
summary: Done.' 'status'
  refused 'status: done
next: plan
summary: Done.' "'step:'"
}

# A step it does not know, as its step or as what comes next, is refused
# with the list of the steps there are.
handoff_refuses_what_it_does_not_know() {
  demo
  local steps='The steps are: define plan breakdown start build review pr merged.'
  refused 'step: define
status: finished
next: plan
summary: Done.' 'finished'
  refused 'step: deploy
status: done
next: plan
summary: Done.' "'deploy' is not a step. $steps"
  refused 'step: define
status: done
next: ship
summary: Done.' "'ship' is not a step that can come next. $steps"
  refused 'step: define
status: done
next: plan
summary: Done.
note: Something else.' 'note'
}

handoff_refuses_a_line_that_does_not_belong() {
  demo
  refused 'step: define
status: done
next: plan
summary: Done.
reason: None.' 'reason'
  refused 'step: define
status: failed
reason: Linear is down.
next: plan' 'next'
  refused 'step: define
status: needs-human
question: Which users?
options: all | admins
flags: None.' 'flags'
}

handoff_refuses_a_value_on_two_lines() {
  demo
  refused 'step: define
status: done
next: plan
summary: Set the type to fix
and wrote the Specification.' 'one line'
}

handoff_refuses_a_repeated_or_empty_line() {
  demo
  refused 'step: define
status: done
next: plan
summary: Done.
summary: Really done.' 'twice'
  refused 'step: define
status: done
next: plan
summary: Done.
flags:' 'flags'
}

handoff_refuses_an_empty_block() {
  demo
  if out=$("$E" task handoff demo ABC-122 </dev/null 2>&1); then fail "accepted no block at all"; fi
  case $out in *'step:'*) ;; *) fail "does not show what a block looks like: $out" ;; esac
  case $out in *'phase'*) fail "the usage still names a phase: $out" ;; esac
}

handoff_refuses_unknown_space_and_bad_card() {
  demo
  if out=$(printf '%s\n' "$DONE_BLOCK" | "$E" task handoff nope ABC-122 2>&1); then fail "accepted an unknown space"; fi
  case $out in *"no ocnus space called 'nope'"*'not recorded'*) ;; *) fail "unhelpful message: $out" ;; esac
  case $out in *"space new"*) fail "invites the agent to make a space: $out" ;; esac
  if out=$(printf '%s\n' "$DONE_BLOCK" | "$E" task handoff demo not-a-card 2>&1); then fail "accepted a bad card"; fi
  case $out in *'not a card ID'*) ;; *) fail "unhelpful message: $out" ;; esac
  if out=$(printf '%s\n' "$DONE_BLOCK" | "$E" task handoff demo 2>&1); then fail "accepted no card"; fi
  [ ! -e "$(STORE)" ] || [ "$(rows)" = 0 ] || fail "recorded something"
}

# An agent's text is full of quotes, backticks and dollars. None of it may be
# run by a shell or read as SQL: it comes back exactly as it went in.
handoff_keeps_awkward_text() {
  demo
  IFS= read -r text <<'EOF'
It's "done"; ran `ls` and $HOME, then '); drop table handoffs; -- 100% \n .shell true
EOF
  block="step: define
status: done
next: plan
summary: $text"
  out=$(hand "$block") || fail "task handoff exited non-zero"
  [ "$out" = "$block" ] || fail "printed it back changed: $out"
  [ "$(q 'select summary from handoffs')" = "$text" ] || fail "stored it changed: $(q 'select summary from handoffs')"
  [ "$(rows)" = 1 ] || fail "the table is gone or has extra rows: $(rows)"
}

handoff_takes_a_lowercase_card() {
  demo
  printf '%s\n' "$DONE_BLOCK" | "$E" task handoff demo abc-122 >/dev/null || fail "task handoff exited non-zero"
  [ "$(q 'select card from handoffs')" = ABC-122 ] || fail "did not record the card's usual form"
}

handoff_honors_ocnus_home() {
  export OCNUS_HOME=$TMP/elsewhere
  demo
  hand "$DONE_BLOCK" >/dev/null || fail "task handoff exited non-zero"
  [ -f "$TMP/elsewhere/ocnus.db" ] || fail "the store is not in OCNUS_HOME"
  [ ! -e "$HOME/.config/ocnus/ocnus.db" ] || fail "made a store in the default folder too"
}

handoff_without_sqlite_says_so() {
  demo
  export OCNUS_SQLITE=no-such-sqlite3
  if out=$(hand "$DONE_BLOCK" 2>&1); then fail "claimed to record without sqlite3"; fi
  case $out in *'not recorded'*) ;; *) fail "does not say the hand-off was not recorded: $out" ;; esac
  # A block that breaks the rules is still refused for that, so the agent hears it.
  if out=$(hand 'step: define
status: done' 2>&1); then fail "accepted a broken block"; fi
  case $out in *'next'*) ;; *) fail "did not check the block first: $out" ;; esac
}

# A machine that is set up, as in the task tests: skills linked, an agent on
# PATH, and herdr-core running.
started_demo() {
  "$E" install >/dev/null
  demo
  stub claude
  stub_core
  : > "$TMP/herdr-calls.log"
}

task_new_records_the_start() {
  started_demo
  "$E" task new demo abc-122 >/dev/null || fail "task new exited non-zero"
  [ "$(q "select card || '|' || step || '|' || status || '|' || next from handoffs")" = 'ABC-122|new|done|define' ] ||
    fail "no starting row: $(q 'select * from handoffs')"
}

task_new_starts_without_sqlite() {
  started_demo
  export OCNUS_SQLITE=no-such-sqlite3
  out=$("$E" task new demo ABC-122) || fail "task new exited non-zero without sqlite3"
  grep -q '^do tab\.new ' "$TMP/herdr-calls.log" || fail "did not open the tab"
  case $out in *sqlite3*) ;; *) fail "did not say hand-offs are not recorded: $out" ;; esac
}

status_notes_missing_sqlite() {
  "$E" install >/dev/null
  demo
  # Fill the doc in, so the space itself is not a problem.
  printf '# demo\n' > "$P/demo/SPACE.md"
  out=$("$E" status) || true
  case $out in *sqlite3*) fail "noted sqlite3 though it is installed: $out" ;; esac
  export OCNUS_SQLITE=no-such-sqlite3
  out=$("$E" status) || true
  case $out in *'sqlite3 is not installed'*) ;; *) fail "no note about sqlite3: $out" ;; esac
}

log_lists_a_cards_handoffs_in_order() {
  demo
  hand "$DONE_BLOCK" >/dev/null
  hand 'step: plan
status: needs-human
question: Reuse the invoice export?
options: yes | write a new one' >/dev/null
  printf 'step: define\nstatus: done\nnext: plan\nsummary: Another card entirely.\n' |
    "$E" task handoff demo ABC-9 >/dev/null
  "$E" space new other >/dev/null
  printf 'step: define\nstatus: done\nnext: plan\nsummary: Another space entirely.\n' |
    "$E" task handoff other ABC-122 >/dev/null
  out=$("$E" task log demo abc-122) || fail "task log exited non-zero"
  first=$(printf '%s\n' "$out" | grep -n 'define' | head -1 | cut -d: -f1)
  second=$(printf '%s\n' "$out" | grep -n 'needs-human' | head -1 | cut -d: -f1)
  [ -n "$first" ] && [ -n "$second" ] && [ "$first" -lt "$second" ] || fail "not in the order they happened: $out"
  # Each field under its own name. The second row has no next, summary or
  # flags: fields that are empty in the middle must not shift the ones after.
  for want in 'define     done, then plan' '    summary: Set the type to fix.' '    flags: Not reproduced.' \
    '    question: Reuse the invoice export?' '    options: yes | write a new one'; do
    printf '%s\n' "$out" | grep -qxF -- "$want" ||
      printf '%s\n' "$out" | grep -qF -- "  $want" ||
      fail "the log has no line '$want': $out"
  done
  printf '%s\n' "$out" | grep -Eq 'plan +needs-human( |$)' || fail "the row with no next is printed wrongly: $out"
  case $out in *'Another card entirely.'*) fail "showed another card's hand-off: $out" ;; esac
  case $out in *'Another space entirely.'*) fail "showed another space's hand-off: $out" ;; esac
}

# A store that cannot be read is an error, not an empty history: for a
# card's log and the space's list, plain or as JSON. And `task log` says what
# it takes when given what it does not.
log_fails_when_the_store_cannot_be_read() {
  demo
  mkdir -p "$HOME/.config/ocnus"
  echo 'not a database' > "$HOME/.config/ocnus/ocnus.db"
  local card json
  for card in ABC-122 ''; do
    for json in '' --json; do
      # shellcheck disable=SC2086
      if out=$("$E" task log demo $card $json 2>&1); then fail "task log $card $json read a file that is not a database: $out"; fi
      case $out in *'could not read'*) ;; *) fail "task log $card $json does not say it could not read the store: $out" ;; esac
      case $out in *'No hand-offs'* | *'"cards":[]'* | *'"steps":[]'*) fail "task log $card $json claimed there are no hand-offs: $out" ;; esac
    done
  done
  if out=$("$E" task log demo --yaml ABC-122 2>&1); then fail "took an option it does not have"; fi
  case $out in *'--json'*) ;; *) fail "does not say which options there are: $out" ;; esac
  if out=$("$E" task log demo ABC-1 ABC-2 2>&1); then fail "took two cards"; fi
  case $out in *'[<card>]'*) ;; *) fail "the usage does not say the card can be left out: $out" ;; esac
}

handoff_says_when_it_cannot_write() {
  demo
  mkdir -p "$HOME/.config/ocnus/ocnus.db"
  if out=$(hand "$DONE_BLOCK" 2>&1); then fail "claimed to record into a folder"; fi
  case $out in *'not recorded'*) ;; *) fail "does not say the hand-off was not recorded: $out" ;; esac
}

task_new_starts_when_the_store_cannot_be_written() {
  started_demo
  mkdir -p "$HOME/.config/ocnus/ocnus.db"
  out=$("$E" task new demo ABC-122) || fail "task new exited non-zero with a store it cannot write"
  grep -q '^do tab\.new ' "$TMP/herdr-calls.log" || fail "did not open the tab"
  case $out in *'could not record'*) ;; *) fail "did not say the start was not recorded: $out" ;; esac
}

handoff_refuses_two_steps_in_one_value() {
  demo
  refused 'step: define plan
status: done
next: plan
summary: Done.' 'define plan'
  refused 'step: define
status: done
next: plan breakdown
summary: Done.' 'plan breakdown'
}

handoff_refuses_a_control_character() {
  demo
  refused "step: define
status: done
next: plan
summary: A tab$(printf '\t')in the middle." 'control character'
}

handoff_takes_crlf_lines() {
  demo
  printf 'step: define\r\nstatus: done\r\nnext: plan\r\nsummary: From a Windows editor.\r\n' |
    "$E" task handoff demo ABC-122 >/dev/null || fail "refused a block with CRLF line ends"
  [ "$(q "select step || '|' || summary from handoffs")" = 'define|From a Windows editor.' ] ||
    fail "kept the carriage returns: $(q 'select hex(summary) from handoffs')"
}

handoff_takes_indented_lines() {
  demo
  out=$(hand '  step: define
  status: done
  next: plan
  summary: Set the type to fix.
  flags: Not reproduced.') || fail "refused an indented block"
  [ "$out" = "$DONE_BLOCK" ] || fail "did not print it back without the indent: $out"
}

# The skills show each line with a hint in angle brackets. One left in is not
# a hand-off.
handoff_refuses_a_placeholder_left_in() {
  demo
  refused 'step: define
status: done
next: plan
summary: <one to three sentences on what you did>' 'placeholder'
}

handoff_refuses_a_very_long_line() {
  demo
  long=$(printf 'x%.0s' $(seq 1 5000))
  refused "step: define
status: done
next: plan
summary: $long" 'characters'
}

# On a Mac the folder demo also answers to Demo. A hand-off under the wrong
# name would never show in the log.
handoff_refuses_a_space_in_the_wrong_case() {
  demo
  if out=$(printf '%s\n' "$DONE_BLOCK" | "$E" task handoff Demo ABC-122 2>&1); then fail "accepted Demo for demo"; fi
  case $out in *'not recorded'*) ;; *) fail "unhelpful message: $out" ;; esac
  [ ! -e "$(STORE)" ] || [ "$(rows)" = 0 ] || fail "recorded a hand-off under the wrong name"
}

log_says_when_nothing_is_recorded() {
  demo
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero with nothing recorded"
  case $out in *'No hand-offs'*) ;; *) fail "does not say there are none: $out" ;; esac
  hand "$DONE_BLOCK" >/dev/null
  out=$("$E" task log demo ABC-7) || fail "task log exited non-zero for a card with none"
  case $out in *'No hand-offs'*) ;; *) fail "does not say there are none for that card: $out" ;; esac
}

# --- answers and times ------------------------------------------------------

handoff_records_an_answer() {
  demo
  block='step: breakdown
status: answered
answer: change specification: the athlete app only'
  out=$(hand "$block") || fail "task handoff exited non-zero"
  [ "$out" = "$block" ] || fail "did not print the block back: $out"
  [ "$(q "select step || '|' || status || '|' || answer from handoffs")" = 'breakdown|answered|change specification: the athlete app only' ] ||
    fail "wrong row: $(q 'select * from handoffs')"
}

handoff_checks_an_answer() {
  demo
  refused 'step: breakdown
status: answered' "'answer:'"
  refused 'step: breakdown
status: answered
answer: approve
summary: They approved.' 'summary'
  refused 'step: define
status: done
next: plan
summary: Done.
answer: approve' "'answer:'"
}

# The block in $2 must be recorded for the card $1 and printed back, and
# `task log` must then show each of the lines after it for that card.
step_logged() {
  local card=$1 block=$2 out want
  shift 2
  out=$(printf '%s\n' "$block" | "$E" task handoff demo "$card" 2>"$TMP/err") ||
    fail "task handoff refused the block: $(cat "$TMP/err")"
  [ "$out" = "$block" ] || fail "did not print the block back: $out"
  out=$("$E" task log demo "$card") || fail "task log exited non-zero"
  for want in "$@"; do
    printf '%s\n' "$out" | grep -qF -- "$want" || fail "the log has no line '$want': $out"
  done
}

# Each step of the build phase hands off as itself, each row for a card of
# its own. The build step hands off as build, with review next when it is
# done. The review hands off as review: when every Done when item is met,
# the pull request is next; when one is not, the build is. The pull request
# hands off as pr, and waits on the human to merge it. Its merge, with merged
# next, is in handoff_moves_the_card_to_done_on_the_merge and
# log_shows_a_pull_request_through_to_its_merge.
handoff_records_the_build_review_and_pr_steps() {
  demo
  step_logged ABC-1 'step: build
status: done
next: review
summary: Built the CSV export and its tests. The tests pass.' \
    'build      done, then review' '    summary: Built the CSV export and its tests. The tests pass.'
  step_logged ABC-2 'step: build
status: needs-human
question: The Plan names a helper that does not exist. Write it, or reuse the invoice export?
options: reuse the invoice export | write the helper' \
    'build      needs-human' \
    '    question: The Plan names a helper that does not exist. Write it, or reuse the invoice export?'
  step_logged ABC-3 'step: build
status: failed
reason: The card has no Plan, so nothing was built.' \
    'build      failed' '    reason: The card has no Plan, so nothing was built.'
  step_logged ABC-4 'step: review
status: done
next: pr
summary: All three Done when items are met, each by its test. The tests pass.' \
    'review     done, then pr' '    summary: All three Done when items are met, each by its test. The tests pass.'
  step_logged ABC-5 'step: review
status: done
next: build
summary: Item 2 is not met: no test checks that the file has one row per order.' \
    'review     done, then build' \
    '    summary: Item 2 is not met: no test checks that the file has one row per order.'
  step_logged ABC-6 'step: review
status: needs-human
question: Item 2 is still not met after one send-back. Build again, or stop?
options: build again | stop' \
    'review     needs-human' \
    '    question: Item 2 is still not met after one send-back. Build again, or stop?'
  step_logged ABC-7 'step: review
status: failed
reason: No worktree has commits ahead of main, so nothing was built.' \
    'review     failed' '    reason: No worktree has commits ahead of main, so nothing was built.'
  step_logged ABC-8 'step: pr
status: needs-human
question: Merge https://github.com/acme/shop/pull/7, then tell me when it has merged.
options: merged | stop here' \
    'pr         needs-human' \
    '    question: Merge https://github.com/acme/shop/pull/7, then tell me when it has merged.'
  step_logged ABC-9 'step: pr
status: failed
reason: gh is not signed in, so nothing was pushed. Run: gh auth login' \
    'pr         failed' '    reason: gh is not signed in, so nothing was pushed. Run: gh auth login'
}

# merged is where a card ends. A step can hand on to it, but nothing hands
# off as it.
handoff_refuses_merged_as_a_step() {
  demo
  refused 'step: merged
status: done
next: pr
summary: Merged.' 'merged'
  refused 'step: merged
status: failed
reason: Not merged.' 'merged'
}

# The line that names the step was called phase. A block that still has one,
# from an agent that started before the rename, is refused with what to write
# instead, even when it has a step: line too.
handoff_refuses_a_phase_line() {
  demo
  refused 'phase: define
status: done
next: plan
summary: Done.' "write 'step:'"
  refused 'step: define
phase: define
status: done
next: plan
summary: Done.' "write 'step:'"
}

# --- the card moves to done on its merge ------------------------------------

MERGE_BLOCK='step: pr
status: done
next: merged
summary: https://github.com/acme/shop/pull/7 has merged into main.'

# Recording the merge moves the card to its team's first completed status.
# It is recorded with no answer from the human before it, as a watch on the
# pull requests would record it. The block is printed as it is, on stdout,
# and what happened to the card goes to stderr.
handoff_moves_the_card_to_done_on_the_merge() {
  demo
  linear_for_moves "$(move_answer ABC-122 'In Review')" "$(moved_answer Done)"
  out=$(hand "$MERGE_BLOCK" 2>"$TMP/err") || fail "task handoff exited non-zero: $(cat "$TMP/err")"
  [ "$out" = "$MERGE_BLOCK" ] || fail "did not print the block back as it is: $out"
  [ "$(rows)" = 1 ] || fail "expected one row, got $(rows)"
  [ "$(curl_count)" = 2 ] || fail "asked Linear $(curl_count) times, not 2: $(curl_calls)"
  case $(changes_sent) in
    *'"id":"id-ABC-122"'*'"stateId":"s-done"'*) ;;
    *) fail "did not move the card to Done: $(changes_sent)" ;;
  esac
  grep -qxF 'ABC-122 moved to Done in Linear (it was In Review)' "$TMP/err" || fail "did not say the card moved: $(cat "$TMP/err")"
}

# A card that is closed is never moved: not to Done, and never back.
handoff_moves_no_closed_card_on_the_merge() {
  demo
  linear_for_moves "$(move_answer ABC-122 Canceled)"
  out=$(hand "$MERGE_BLOCK" 2>"$TMP/err") || fail "task handoff exited non-zero: $(cat "$TMP/err")"
  [ "$out" = "$MERGE_BLOCK" ] || fail "did not print the block back as it is: $out"
  [ "$(curl_count)" = 1 ] || fail "asked Linear $(curl_count) times, not 1: $(curl_calls)"
  [ -z "$(changes_sent)" ] || fail "asked Linear to change the card: $(changes_sent)"
  grep -qF 'ABC-122 stays in Canceled, which is closed' "$TMP/err" || fail "did not say why the card stays: $(cat "$TMP/err")"
}

# Of the pull request's hand-offs, only the merge moves the card. A pull
# request closed without merging hands off failed, or asks the human, and
# Linear is asked nothing; so does a review or a define that is done. (The
# approval moves the card too: see below.)
handoff_moves_the_card_only_on_the_merge() {
  demo
  linear_for_moves "$(move_answer ABC-122 'In Review')" "$(moved_answer Done)"
  local block
  for block in 'step: pr
status: failed
reason: https://github.com/acme/shop/pull/7 was closed without merging.' 'step: pr
status: needs-human
question: https://github.com/acme/shop/pull/7 was closed without merging. Reopen it, or stop here?
options: stop here | reopen it' 'step: pr
status: answered
answer: stop here' 'step: review
status: done
next: pr
summary: Every Done when item is met.' "$DONE_BLOCK"; do
    hand "$block" >/dev/null 2>"$TMP/err" || fail "task handoff refused the block: $block: $(cat "$TMP/err")"
    [ ! -s "$TMP/err" ] || fail "said something on stderr for: $block: $(cat "$TMP/err")"
  done
  [ "$(rows)" = 5 ] || fail "expected five rows, got $(rows)"
  [ "$(curl_count)" = 0 ] || fail "asked Linear: $(curl_calls)"
}

# A card that cannot be moved never costs the hand-off: it is recorded and
# printed, the command exits zero, and stderr says why the card was not moved.
handoff_records_the_merge_when_linear_refuses_the_move() {
  demo
  linear_for_moves "$(move_answer ABC-122 'In Review')" "$NO_WRITE"
  linear_status_at 2 400
  out=$(hand "$MERGE_BLOCK" 2>"$TMP/err") || fail "task handoff exited non-zero: $(cat "$TMP/err")"
  [ "$out" = "$MERGE_BLOCK" ] || fail "did not print the block back as it is: $out"
  [ "$(rows)" = 1 ] || fail "expected one row, got $(rows)"
  grep -qxF 'ABC-122 was not moved in Linear: Linear answered with an error: Invalid scope: `write` required' "$TMP/err" ||
    fail "did not say why the card was not moved: $(cat "$TMP/err")"
}

# With no key saved there is no Linear to ask, which is a note too.
handoff_records_the_merge_with_no_key_saved() {
  demo
  stub_linear
  out=$(hand "$MERGE_BLOCK" 2>"$TMP/err") || fail "task handoff exited non-zero: $(cat "$TMP/err")"
  [ "$out" = "$MERGE_BLOCK" ] || fail "did not print the block back as it is: $out"
  [ "$(rows)" = 1 ] || fail "expected one row, got $(rows)"
  [ "$(curl_count)" = 0 ] || fail "asked Linear with no key: $(curl_calls)"
  grep -qF 'ABC-122 was not moved in Linear: no Linear key is saved' "$TMP/err" ||
    fail "did not say why the card was not moved: $(cat "$TMP/err")"
}

# --- nothing is recorded after the merge ------------------------------------

PR_ANSWER='step: pr
status: answered
answer: merged on GitHub, seen by the watch'
# The rows of ABC-122 in demo that record its merge.
merges_of() { q "select count(*) from handoffs where space = 'demo' and card = 'ABC-122' and status = 'done' and next = 'merged'"; }

# Once the merge is recorded, by the agent or by ocnus's watch, the card's
# run is over: a second answer, a second merge, or any other block for it is
# refused, saying the merge is recorded already, and the store keeps one
# merge. Linear is asked nothing more.
handoff_refuses_a_block_once_the_merge_is_recorded() {
  demo
  stub_linear
  local block out
  for block in "$PR_ANSWER" "$MERGE_BLOCK"; do
    hand "$block" >/dev/null 2>"$TMP/err" || fail "refused a block before the merge: $(cat "$TMP/err")"
  done
  [ "$(rows)" = 2 ] || fail "expected two rows, got $(rows)"
  for block in "$PR_ANSWER" "$MERGE_BLOCK" "$DONE_BLOCK" 'step: pr
status: needs-human
question: Merge https://github.com/acme/shop/pull/7.
options: merged | stop here'; do
    out=$(hand "$block" 2>"$TMP/err") && fail "recorded a block after the merge: $block"
    [ -z "$out" ] || fail "printed the block back as if it were recorded: $out"
    grep -qF "ABC-122's merge is recorded already, so this hand-off was not recorded." "$TMP/err" ||
      fail "did not say the merge is recorded already: $(cat "$TMP/err")"
  done
  [ "$(rows)" = 2 ] || fail "the store has $(rows) rows, not the two it had"
  [ "$(merges_of)" = 1 ] || fail "the store has $(merges_of) merges of the card, not one"
  [ "$(curl_count)" = 0 ] || fail "asked Linear: $(curl_calls)"
}

# Only the card's own latest row counts: another card's merge, or the same
# card's in another space, refuses nothing, and once `task new` starts the
# card again its blocks are recorded.
handoff_refuses_only_the_merged_card() {
  demo
  "$E" space new other >/dev/null
  stub_linear
  printf '%s\n' "$MERGE_BLOCK" | "$E" task handoff demo ABC-1 >/dev/null 2>&1 || fail "could not record ABC-1's merge"
  printf '%s\n' "$MERGE_BLOCK" | "$E" task handoff other ABC-122 >/dev/null 2>&1 || fail "could not record other's merge"
  hand "$PR_ANSWER" >/dev/null 2>"$TMP/err" || fail "refused ABC-122 for another card's merge: $(cat "$TMP/err")"
  hand "$MERGE_BLOCK" >/dev/null 2>"$TMP/err" || fail "refused ABC-122's merge: $(cat "$TMP/err")"
  hand "$DONE_BLOCK" >/dev/null 2>&1 && fail "recorded a block after ABC-122's merge"
  # A new run, as `task new` records its start.
  put "$(date -u +%Y-%m-%dT%H:%M:%SZ)" new done define
  hand "$DONE_BLOCK" >/dev/null 2>"$TMP/err" || fail "refused a block of the card's new run: $(cat "$TMP/err")"
  [ "$(merges_of)" = 1 ] || fail "the store has $(merges_of) merges of ABC-122 in demo"
}

# --- a slice's merge moves its parent ---------------------------------------

# The merge of a slice moves the card it was sliced from to Done too, after
# the slice, once every one of its other sub-issues is closed: done, canceled
# or a duplicate.
handoff_moves_a_slices_parent_to_done_on_the_merge() {
  demo
  linear_for_moves "$(move_answer ABC-122 'In Review' '' '' ABC-100 'In Progress' \
      '{"ABC-123":"Done","ABC-122":"In Review","ABC-124":"Canceled","ABC-125":"Duplicate"}')" \
    "$(moved_answer Done)" "$(moved_answer Done)"
  merge_recorded
  [ "$(curl_count)" = 3 ] || fail "asked Linear $(curl_count) times, not 3: $(curl_calls)"
  case $(changes_sent | tr '\n' ' ') in
    *'"id":"id-ABC-122"'*'"stateId":"s-done"'*'"id":"id-ABC-100"'*'"stateId":"s-done"'*) ;;
    *) fail "did not move the slice, then its parent, to Done: $(changes_sent)" ;;
  esac
  [ "$(cat "$TMP/err")" = 'ABC-122 moved to Done in Linear (it was In Review)
ABC-100 moved to Done in Linear (it was In Progress)' ] || fail "did not say both moved: $(cat "$TMP/err")"
}

# While any other sub-issue is open, the parent stays where it is, and the
# note counts and names the open ones.
handoff_leaves_a_parent_with_open_slices_on_the_merge() {
  demo
  linear_for_moves "$(move_answer ABC-122 'In Review' '' '' ABC-100 'In Progress' \
      '{"ABC-122":"In Review","ABC-123":"In Progress","ABC-124":"Todo"}')" "$(moved_answer Done)"
  merge_recorded
  [ "$(curl_count)" = 2 ] || fail "asked Linear $(curl_count) times, not 2: $(curl_calls)"
  ! changes_sent | grep -qF 'id-ABC-100' || fail "moved the parent of open slices: $(changes_sent)"
  grep -qxF 'ABC-100 stays in In Progress: 2 of its 3 slices are still open (ABC-123, ABC-124)' "$TMP/err" ||
    fail "did not say which slices are open: $(cat "$TMP/err")"
}

# A parent that cannot be moved never costs the hand-off either: here Linear
# goes out of reach once the slice has moved.
handoff_records_the_merge_when_the_parent_cannot_be_moved() {
  demo
  linear_for_moves "$(move_answer ABC-122 'In Review' '' '' ABC-100 'In Progress' '{"ABC-122":"In Review"}')" \
    "$(moved_answer Done)"
  linear_gone_from 3
  merge_recorded
  [ "$(curl_count)" = 3 ] || fail "asked Linear $(curl_count) times, not 3: $(curl_calls)"
  grep -qxF 'ABC-122 moved to Done in Linear (it was In Review)' "$TMP/err" || fail "did not say the slice moved: $(cat "$TMP/err")"
  grep -qxF 'ABC-100 was not moved in Linear: could not reach Linear (curl: (6) Could not resolve host: api.linear.app)' "$TMP/err" ||
    fail "did not say why the parent was not moved: $(cat "$TMP/err")"
}

# --- closed cards are archived on the merge, when archiving is on -----------

# The settings file, with "archive" set to $1 (true or false).
archiving() {
  mkdir -p "$HOME/.config/ocnus"
  printf '{"archive": %s}\n' "$1" > "$HOME/.config/ocnus/settings.json"
}
# The demo space, with the Linear teams given (ABC when none is), archiving
# on, and the move to Done answered: the card goes from In Review to Done.
archive_demo() {
  demo
  "$E" space team demo "${@:-ABC}" >/dev/null || fail "could not set the space's teams"
  archiving true
}
# The Linear answers for the merge: the move to Done, then those given.
linear_for_archive() { linear_for_moves "$(move_answer ABC-122 'In Review')" "$(moved_answer Done)" "$@"; }
# Record the merge, which has to exit zero, print the block as it is and be
# recorded, whatever happens to the cards. What it said of them is in
# $TMP/err.
merge_recorded() {
  out=$(hand "$MERGE_BLOCK" 2>"$TMP/err") || fail "task handoff exited non-zero: $(cat "$TMP/err")"
  [ "$out" = "$MERGE_BLOCK" ] || fail "did not print the block back as it is: $out"
  [ "$(rows)" = 1 ] || fail "expected one row, got $(rows)"
}
# Fail unless the hand-off said the line $1, as it is.
said() { grep -qxF -- "$1" "$TMP/err" || fail "did not say '$1': $(cat "$TMP/err")"; }
# The ids of the cards Linear was asked to archive, in order, on one line.
archived_ids() { archives_sent | sed -n 's/.*"variables":{"id":"\([^"]*\)"}.*/\1/p' | tr '\n' ' ' | sed 's/ $//'; }

# With archiving off, the merge asks Linear for the move alone, as before.
handoff_archives_nothing_with_archiving_off() {
  archive_demo
  archiving false
  linear_for_archive
  merge_recorded
  [ "$(curl_count)" = 2 ] || fail "asked Linear $(curl_count) times, not 2: $(curl_calls)"
  [ -z "$(archives_sent)" ] || fail "asked Linear to archive a card: $(archives_sent)"
  [ "$(cat "$TMP/err")" = 'ABC-122 moved to Done in Linear (it was In Review)' ] ||
    fail "said something of archiving: $(cat "$TMP/err")"
}

# With archiving on, the merged card is archived once the move has put it in
# Done: archived, not deleted, so no trash is asked for.
handoff_archives_the_merged_card() {
  archive_demo
  linear_for_archive "$(archive_card_answer ABC-122 Done)" "$ARCHIVED" "$(closed_page '[]')"
  merge_recorded
  [ "$(curl_count)" = 5 ] || fail "asked Linear $(curl_count) times, not 5: $(curl_calls)"
  [ "$(archived_ids)" = id-ABC-122 ] || fail "did not archive the card alone: $(archives_sent)"
  case $(archives_sent) in *trash*) fail "asked Linear to put the card in the trash: $(archives_sent)" ;; esac
  curl_calls | sed -n 3p | grep -qF '"variables":{"team":"ABC","number":122}' ||
    fail "did not ask Linear about ABC-122: $(curl_calls | sed -n 3p)"
  [ "$(cat "$TMP/err")" = 'ABC-122 moved to Done in Linear (it was In Review)
ABC-122 archived in Linear
Archived 0 other closed cards of ABC in Linear' ] || fail "did not say what was archived: $(cat "$TMP/err")"
}

# Every other card of the space's teams that is done, canceled or a
# duplicate is archived too, from every page Linear has, one call each.
handoff_archives_the_teams_other_closed_cards() {
  archive_demo ABC XYZ
  linear_for_archive "$(archive_card_answer ABC-122 Done)" "$ARCHIVED" \
    "$(closed_page "[$(closed_card ABC-1 Done),$(closed_card ABC-2 Canceled),$(closed_card XYZ-3 Duplicate)]" cursor-1)" \
    "$(closed_page "[$(closed_card ABC-4 Done)]")" "$ARCHIVED"
  merge_recorded
  [ "$(curl_count)" = 10 ] || fail "asked Linear $(curl_count) times, not 10: $(curl_calls)"
  [ "$(archived_ids)" = 'id-ABC-122 id-ABC-1 id-ABC-2 id-XYZ-3 id-ABC-4' ] ||
    fail "did not archive each card once, in order: $(archived_ids)"
  local page
  page=$(curl_calls | sed -n 5p)
  case $page in
    *'"teams":["ABC","XYZ"]'*'"types":["completed","canceled"]'*'"after":null'*) ;;
    *) fail "the first page did not ask for the closed cards of ABC and XYZ: $page" ;;
  esac
  curl_calls | sed -n 6p | grep -qF '"after":"cursor-1"' || fail "did not ask for the second page: $(curl_calls | sed -n 6p)"
  said 'ABC-122 archived in Linear'
  said 'Archived 4 other closed cards of ABC, XYZ in Linear'
}

# A merged card the move left open is not archived, and the other closed
# cards still are.
handoff_archives_no_merged_card_left_open() {
  archive_demo
  linear_for_moves "$(move_answer ABC-122 'In Review')" "$NO_WRITE" "$(archive_card_answer ABC-122 'In Review')" \
    "$(closed_page "[$(closed_card ABC-1 Done)]")" "$ARCHIVED"
  linear_status_at 2 400
  merge_recorded
  [ "$(archived_ids)" = id-ABC-1 ] || fail "did not archive the closed card alone: $(archives_sent)"
  said 'ABC-122 was not archived in Linear: it is in In Review, which is not closed'
  said 'Archived 1 other closed card of ABC in Linear'
}

# With no key saved there is no Linear to ask, which is a note.
handoff_archives_nothing_with_no_key_saved() {
  archive_demo
  stub_linear
  merge_recorded
  [ "$(curl_count)" = 0 ] || fail "asked Linear with no key: $(curl_calls)"
  said 'ABC-122 was not archived in Linear: no Linear key is saved, so ocnus cannot read Linear'
  said 'The other closed cards were not archived in Linear: archiving stopped at ABC-122, and the next merge tries again'
}

# A key that cannot write is refused at the first archive, and archiving
# stops there: the others would be refused the same way.
handoff_archives_nothing_when_the_key_cannot_write() {
  archive_demo
  linear_for_archive "$(archive_card_answer ABC-122 Done)" "$NO_WRITE"
  linear_status_at 4 400
  merge_recorded
  [ "$(curl_count)" = 4 ] || fail "asked Linear $(curl_count) times, not 4: $(curl_calls)"
  said 'ABC-122 was not archived in Linear: Linear answered with an error: Invalid scope: `write` required'
  said 'The other closed cards were not archived in Linear: archiving stopped at ABC-122, and the next merge tries again'
}

# Linear going out of reach part way through stops archiving at the card it
# was on, and says how many were archived.
handoff_archives_until_linear_is_out_of_reach() {
  archive_demo
  linear_for_archive "$(archive_card_answer ABC-122 Done)" "$ARCHIVED" \
    "$(closed_page "[$(closed_card ABC-1 Done),$(closed_card ABC-2 Done),$(closed_card ABC-3 Done)]")" "$ARCHIVED"
  linear_gone_from 7
  merge_recorded
  [ "$(curl_count)" = 7 ] || fail "asked Linear $(curl_count) times, not 7: $(curl_calls)"
  [ "$(archived_ids)" = 'id-ABC-122 id-ABC-1 id-ABC-2' ] || fail "did not stop at ABC-2: $(archived_ids)"
  said 'ABC-2 was not archived in Linear: could not reach Linear (curl: (6) Could not resolve host: api.linear.app)'
  said 'Archived 1 other closed card of ABC in Linear, and stopped at ABC-2: the next merge tries the rest'
}

# Linear out of reach while the closed cards are listed archives none of
# them, and says so.
handoff_archives_none_when_the_list_cannot_be_had() {
  archive_demo
  linear_for_archive "$(archive_card_answer ABC-122 Done)" "$ARCHIVED" \
    "$(closed_page "[$(closed_card ABC-1 Done)]" cursor-1)"
  linear_gone_from 6
  merge_recorded
  [ "$(archived_ids)" = id-ABC-122 ] || fail "archived a card from a list cut short: $(archives_sent)"
  said 'The other closed cards of ABC were not archived in Linear: could not reach Linear (curl: (6) Could not resolve host: api.linear.app)'
}

# A space with no Linear team has no other cards to archive.
handoff_archives_only_the_card_with_no_team() {
  demo
  archiving true
  linear_for_archive "$(archive_card_answer ABC-122 Done)" "$ARCHIVED"
  merge_recorded
  [ "$(curl_count)" = 4 ] || fail "asked Linear $(curl_count) times, not 4: $(curl_calls)"
  [ "$(archived_ids)" = id-ABC-122 ] || fail "did not archive the card: $(archives_sent)"
  said "The other closed cards were not archived in Linear: space 'demo' has no Linear team"
}

# Linear lists so many closed cards a time. Past that many pages, the cards
# listed are archived, and the rest wait for the next merge.
handoff_archives_what_linear_lists_at_most() {
  archive_demo
  local answers=() i
  for i in $(seq 1 50); do answers+=("$(closed_page "[$(closed_card ABC-1 Done)]" "cursor-$i")"); done
  linear_for_archive "$(archive_card_answer ABC-122 Done ABC-100 'In Progress')" "${answers[@]}" "$ARCHIVED"
  merge_recorded
  [ "$(curl_count)" = 54 ] || fail "asked Linear $(curl_count) times, not 54: $(curl_calls | tail -n 3)"
  [ "$(archived_ids)" = id-ABC-1 ] || fail "did not archive the card listed once: $(archived_ids)"
  said 'Archived 1 other closed card of ABC in Linear; Linear has more, which the next merge archives'
}

# A page with a card on it that cannot be read did not come from Linear, so
# no card on it is archived. A status's name is anyone's text: a line break
# in it is a space in the note.
handoff_archives_nothing_from_an_unreadable_answer() {
  archive_demo
  linear_for_archive \
    '{"data":{"issues":{"nodes":[{"id":"id-ABC-122","identifier":"ABC-122","state":{"name":"In\nReview","type":"started"},"parent":null,"children":{"nodes":[]}}]}}}' \
    '{"data":{"issues":{"nodes":[{"id":"id-ABC-1","identifier":"ABC-1","state":{"name":"Done","type":"completed"},"parent":null,"children":{"nodes":[]}},{"id":"id-ABC-2","identifier":"ABC-2","state":"Done","parent":null,"children":{"nodes":[]}}],"pageInfo":{"hasNextPage":false,"endCursor":null}}}}' \
    "$ARCHIVED"
  merge_recorded
  [ -z "$(archives_sent)" ] || fail "archived a card from an answer that cannot be read: $(archives_sent)"
  said 'ABC-122 was not archived in Linear: it is in In Review, which is not closed'
  said "The other closed cards of ABC were not archived in Linear: Linear's answer was not one ocnus can read"
}

# Settings that cannot be read archive nothing, and say why.
handoff_archives_nothing_when_the_settings_are_broken() {
  archive_demo
  printf '{"archive": "yes"}\n' > "$HOME/.config/ocnus/settings.json"
  linear_for_archive
  merge_recorded
  [ "$(curl_count)" = 2 ] || fail "asked Linear $(curl_count) times, not 2: $(curl_calls)"
  said "ABC-122 was not archived in Linear: $HOME/.config/ocnus/settings.json is not valid settings: its \"archive\" is \"yes\", which is not true or false"
}

# --- a sliced card is archived with its slices, once all are closed ----------

# The Linear answers for the merge of ABC-122, the last open slice of ABC-100,
# whose other slices are ABC-123, done, and ABC-124, canceled: the slice moves
# to Done, and then its parent. Then those given.
linear_for_last_slice() {
  linear_for_moves "$(move_answer ABC-122 'In Review' '' '' ABC-100 'In Progress' \
      '{"ABC-122":"In Review","ABC-123":"Done","ABC-124":"Canceled"}')" \
    "$(moved_answer Done)" "$(moved_answer Done)" "$@"
}
# Linear's answer about ABC-100's family once the merge has closed it.
closed_family() { family_answer ABC-100 Done '{"ABC-122":"Done","ABC-123":"Done","ABC-124":"Canceled"}'; }
# How many times Linear was asked about a family: the only question that
# asks for each sub-issue's own sub-issues.
families_asked() { curl_calls | grep -cF 'state { name type } children(first: 1)' || true; }

# The merge that closes a slice's parent archives the whole family, once all
# of it is closed: each slice in Linear's order, and then the parent.
handoff_archives_a_closed_parent_with_its_slices() {
  archive_demo
  linear_for_last_slice "$(archive_card_answer ABC-122 Done ABC-100 Done)" "$(closed_family)" \
    "$ARCHIVED" "$ARCHIVED" "$ARCHIVED" "$ARCHIVED" "$(closed_page '[]')"
  merge_recorded
  [ "$(curl_count)" = 10 ] || fail "asked Linear $(curl_count) times, not 10: $(curl_calls)"
  [ "$(archived_ids)" = 'id-ABC-122 id-ABC-123 id-ABC-124 id-ABC-100' ] ||
    fail "did not archive the slices, then their parent: $(archived_ids)"
  curl_calls | sed -n 5p | grep -qF '"variables":{"team":"ABC","number":100}' ||
    fail "did not ask Linear about ABC-100's family: $(curl_calls | sed -n 5p)"
  [ "$(cat "$TMP/err")" = 'ABC-122 moved to Done in Linear (it was In Review)
ABC-100 moved to Done in Linear (it was In Progress)
ABC-122 archived in Linear
ABC-123 archived in Linear
ABC-124 archived in Linear
ABC-100 archived in Linear
Archived 0 other closed cards of ABC in Linear' ] || fail "did not say what was archived: $(cat "$TMP/err")"
}

# With archiving off, the same merge moves the slice and its parent, and
# archives none of them.
handoff_archives_no_family_with_archiving_off() {
  archive_demo
  archiving false
  linear_for_last_slice
  merge_recorded
  [ "$(curl_count)" = 3 ] || fail "asked Linear $(curl_count) times, not 3: $(curl_calls)"
  [ -z "$(archives_sent)" ] || fail "asked Linear to archive a card: $(archives_sent)"
}

# A merged slice whose parent is still open is not archived, and Linear is not
# asked about the family: the note says the parent is open. A closed slice of
# the same family on the page of closed cards is left out of the rest, since
# the merged card has said why already.
handoff_archives_no_slice_whose_parent_is_open() {
  archive_demo
  linear_for_moves "$(move_answer ABC-122 'In Review' '' '' ABC-100 'In Progress' \
      '{"ABC-122":"In Review","ABC-123":"In Progress","ABC-124":"Canceled"}')" "$(moved_answer Done)" \
    "$(archive_card_answer ABC-122 Done ABC-100 'In Progress')" \
    "$(closed_page "[$(closed_card ABC-124 Canceled ABC-100 'In Progress'),$(closed_card ABC-1 Done)]")" "$ARCHIVED"
  merge_recorded
  [ "$(curl_count)" = 5 ] || fail "asked Linear $(curl_count) times, not 5: $(curl_calls)"
  [ "$(families_asked)" = 0 ] || fail "asked Linear about a family: $(curl_calls)"
  [ "$(archived_ids)" = id-ABC-1 ] || fail "did not archive the card with no family alone: $(archived_ids)"
  [ "$(cat "$TMP/err")" = 'ABC-122 moved to Done in Linear (it was In Review)
ABC-100 stays in In Progress: 1 of its 3 slices is still open (ABC-123)
ABC-122 was not archived in Linear: its parent ABC-100 is in In Progress, which is not closed
Archived 1 other closed card of ABC in Linear' ] || fail "did not say why each card was left: $(cat "$TMP/err")"
}

# The rest of the space's closed cards are taken a family at a time: a closed
# parent whose sub-issues are all closed is archived with them, asking Linear
# about the family once, whichever of them the page lists first. A closed
# parent with a sub-issue open, and a closed slice of an open parent, are left
# as they are, each with a note saying why.
handoff_archives_closed_families_in_the_sweep() {
  archive_demo
  linear_for_archive "$(archive_card_answer ABC-122 Done)" "$ARCHIVED" \
    "$(closed_page "[$(closed_card ABC-8 Done ABC-7 Done),$(closed_card ABC-7 Done '' '' '["ABC-8","ABC-9"]'),$(closed_card ABC-20 Done '' '' '["ABC-21"]'),$(closed_card ABC-9 Canceled ABC-7 Done),$(closed_card ABC-31 Done ABC-30 'In Progress'),$(closed_card ABC-10 Done)]")" \
    "$(family_answer ABC-7 Done '{"ABC-8":"Done","ABC-9":"Canceled"}')" "$ARCHIVED" "$ARCHIVED" "$ARCHIVED" \
    "$(family_answer ABC-20 Done '{"ABC-21":"In Progress"}')" "$ARCHIVED"
  merge_recorded
  [ "$(curl_count)" = 11 ] || fail "asked Linear $(curl_count) times, not 11: $(curl_calls)"
  [ "$(archived_ids)" = 'id-ABC-122 id-ABC-8 id-ABC-9 id-ABC-7 id-ABC-10' ] ||
    fail "did not archive ABC-7's family, then ABC-10: $(archived_ids)"
  [ "$(families_asked)" = 2 ] || fail "did not ask about each family once: $(curl_calls)"
  curl_calls | sed -n 6p | grep -qF '"variables":{"team":"ABC","number":7}' ||
    fail "did not ask Linear about ABC-7's family: $(curl_calls | sed -n 6p)"
  curl_calls | sed -n 10p | grep -qF '"variables":{"team":"ABC","number":20}' ||
    fail "did not ask Linear about ABC-20's family: $(curl_calls | sed -n 10p)"
  [ "$(cat "$TMP/err")" = 'ABC-122 moved to Done in Linear (it was In Review)
ABC-122 archived in Linear
ABC-20 was not archived in Linear: it has 1 of its 1 slices still open (ABC-21)
ABC-31 was not archived in Linear: its parent ABC-30 is in In Progress, which is not closed
Archived 4 other closed cards of ABC in Linear' ] || fail "did not say what happened to each card: $(cat "$TMP/err")"
}

# A family is archived only when it is a parent and its slices, one level
# deep, all of which Linear has listed: a slice with sub-issues of its own, a
# parent with more sub-issues than ocnus reads, and a parent that is a
# sub-issue itself each leave the family as it is.
handoff_archives_a_family_only_one_level_deep() {
  archive_demo
  linear_for_archive "$(archive_card_answer ABC-122 Done)" "$ARCHIVED" \
    "$(closed_page "[$(closed_card ABC-7 Done '' '' '["ABC-8"]'),$(closed_card ABC-20 Done '' '' '["ABC-21"]'),$(closed_card ABC-41 Done ABC-40 Done)]")" \
    "$(family_answer ABC-7 Done '{"ABC-8":"Done"}' '["ABC-8"]')" \
    "$(family_answer ABC-20 Done '{"ABC-21":"Done"}' '[]' true)" \
    "$(family_answer ABC-40 Done '{"ABC-41":"Done"}' '[]' false ABC-39)"
  merge_recorded
  [ "$(curl_count)" = 8 ] || fail "asked Linear $(curl_count) times, not 8: $(curl_calls)"
  [ "$(archived_ids)" = id-ABC-122 ] || fail "archived a family it could not read whole: $(archived_ids)"
  said 'ABC-7 was not archived in Linear: it has a slice with sub-issues of its own (ABC-8)'
  said 'ABC-20 was not archived in Linear: it has more than 50 sub-issues, more than ocnus reads'
  said 'ABC-41 was not archived in Linear: its parent ABC-40 is itself a sub-issue of ABC-39'
  said 'Archived 0 other closed cards of ABC in Linear'
}

# A key that cannot write is refused at the family's first archive. The
# hand-off is recorded all the same, the note names the slice and why, and
# Linear is asked nothing more.
handoff_archives_no_family_when_the_key_cannot_write() {
  archive_demo
  linear_for_last_slice "$(archive_card_answer ABC-122 Done ABC-100 Done)" "$(closed_family)" "$NO_WRITE"
  linear_status_at 6 400
  merge_recorded
  [ "$(curl_count)" = 6 ] || fail "asked Linear $(curl_count) times, not 6: $(curl_calls)"
  said 'ABC-122 was not archived in Linear: Linear answered with an error: Invalid scope: `write` required'
  said 'The other closed cards were not archived in Linear: archiving stopped at ABC-122, and the next merge tries again'
}

# Linear going out of reach part way through a family stops archiving at the
# slice it was on: the slices before it are archived, and nothing after it is
# asked for.
handoff_archives_a_family_until_linear_is_out_of_reach() {
  archive_demo
  linear_for_last_slice "$(archive_card_answer ABC-122 Done ABC-100 Done)" "$(closed_family)" "$ARCHIVED"
  linear_gone_from 7
  merge_recorded
  [ "$(curl_count)" = 7 ] || fail "asked Linear $(curl_count) times, not 7: $(curl_calls)"
  [ "$(archived_ids)" = 'id-ABC-122 id-ABC-123' ] || fail "did not stop at ABC-123: $(archived_ids)"
  said 'ABC-122 archived in Linear'
  said 'ABC-123 was not archived in Linear: could not reach Linear (curl: (6) Could not resolve host: api.linear.app)'
  said 'The other closed cards were not archived in Linear: archiving stopped at ABC-123, and the next merge tries again'
}

# In the rest of the space's closed cards too, Linear out of reach when it is
# asked about a family stops archiving there, naming the family's parent.
handoff_archives_closed_families_until_linear_is_out_of_reach() {
  archive_demo
  linear_for_archive "$(archive_card_answer ABC-122 Done)" "$ARCHIVED" \
    "$(closed_page "[$(closed_card ABC-1 Done),$(closed_card ABC-8 Done ABC-7 Done),$(closed_card ABC-10 Done)]")" "$ARCHIVED"
  linear_gone_from 7
  merge_recorded
  [ "$(curl_count)" = 7 ] || fail "asked Linear $(curl_count) times, not 7: $(curl_calls)"
  [ "$(archived_ids)" = 'id-ABC-122 id-ABC-1' ] || fail "did not stop at ABC-7's family: $(archived_ids)"
  said 'ABC-7 was not archived in Linear: could not reach Linear (curl: (6) Could not resolve host: api.linear.app)'
  said 'Archived 1 other closed card of ABC in Linear, and stopped at ABC-7: the next merge tries the rest'
}

# --- the card and its slices move to not-started on approval ----------------

APPROVE_BLOCK='step: breakdown
status: done
next: start
summary: Approved as one piece.'

# Recording the approval moves the card to its team's first not-started
# status, Todo in Lab. The question asks for the card's sub-issues too. The
# block is printed as it is, on stdout, and what happened to the card goes to
# stderr.
handoff_moves_the_card_to_todo_on_approval() {
  demo
  linear_for_moves "$(move_answer ABC-122 Backlog)" "$(moved_answer Todo)"
  out=$(hand "$APPROVE_BLOCK" 2>"$TMP/err") || fail "task handoff exited non-zero: $(cat "$TMP/err")"
  [ "$out" = "$APPROVE_BLOCK" ] || fail "did not print the block back as it is: $out"
  [ "$(rows)" = 1 ] || fail "expected one row, got $(rows)"
  [ "$(curl_count)" = 2 ] || fail "asked Linear $(curl_count) times, not 2: $(curl_calls)"
  curl_calls | head -n 1 | grep -qF 'children' || fail "did not ask Linear for the card's sub-issues: $(curl_calls | head -n 1)"
  case $(changes_sent) in
    *'"id":"id-ABC-122"'*'"stateId":"s-todo"'*) ;;
    *) fail "did not move the card to Todo: $(changes_sent)" ;;
  esac
  [ "$(cat "$TMP/err")" = 'ABC-122 moved to Todo in Linear (it was Backlog)' ] ||
    fail "did not say the card moved: $(cat "$TMP/err")"
}

# In a team like PHY's, a card starts in Triage, and its first not-started
# status by place is Ready for Dev, whatever order Linear lists them in.
handoff_moves_a_triage_card_to_ready_for_dev_on_approval() {
  demo
  linear_for_moves "$(move_answer ABC-122 Triage "$PHY_STATUSES")" "$(moved_answer 'Ready for Dev' "$PHY_STATUSES")"
  out=$(hand "$APPROVE_BLOCK" 2>"$TMP/err") || fail "task handoff exited non-zero: $(cat "$TMP/err")"
  [ "$out" = "$APPROVE_BLOCK" ] || fail "did not print the block back as it is: $out"
  case $(changes_sent) in
    *'"stateId":"p-ready"'*) ;;
    *) fail "did not move the card to Ready for Dev: $(changes_sent)" ;;
  esac
  grep -qxF 'ABC-122 moved to Ready for Dev in Linear (it was Triage)' "$TMP/err" ||
    fail "did not say the card moved: $(cat "$TMP/err")"
}

# A sliced card's sub-issues move after it, each to its own team's first
# not-started status, and each change is read back.
handoff_moves_the_card_and_its_slices_on_approval() {
  demo
  linear_for_moves "$(move_answer ABC-122 Backlog '' "[$(move_card ABC-123 Backlog),$(move_card PHY-8 Backlog "$PHY_STATUSES")]")" \
    "$(moved_answer Todo)" "$(moved_answer Todo)" "$(moved_answer 'Ready for Dev' "$PHY_STATUSES")"
  out=$(hand "$APPROVE_BLOCK" 2>"$TMP/err") || fail "task handoff exited non-zero: $(cat "$TMP/err")"
  [ "$out" = "$APPROVE_BLOCK" ] || fail "did not print the block back as it is: $out"
  [ "$(curl_count)" = 4 ] || fail "asked Linear $(curl_count) times, not 4: $(curl_calls)"
  case $(changes_sent | tr '\n' ' ') in
    *'"id":"id-ABC-122"'*'"stateId":"s-todo"'*'"id":"id-ABC-123"'*'"stateId":"s-todo"'*'"id":"id-PHY-8"'*'"stateId":"p-ready"'*) ;;
    *) fail "did not move the card, then each sub-issue, to its team's first not-started status: $(changes_sent)" ;;
  esac
  [ "$(cat "$TMP/err")" = 'ABC-122 moved to Todo in Linear (it was Backlog)
ABC-123 moved to Todo in Linear (it was Backlog)
PHY-8 moved to Ready for Dev in Linear (it was Backlog)' ] || fail "did not say each card moved: $(cat "$TMP/err")"
}

# The rules of a move hold for each card on its own: one already there, one
# further along and one that is closed stay where they are, and the others
# still move.
handoff_moves_no_slice_back_on_approval() {
  demo
  linear_for_moves "$(move_answer ABC-122 Todo '' "[$(move_card ABC-123 Backlog),$(move_card ABC-124 'In Progress'),$(move_card ABC-125 Canceled)]")" \
    "$(moved_answer Todo)"
  out=$(hand "$APPROVE_BLOCK" 2>"$TMP/err") || fail "task handoff exited non-zero: $(cat "$TMP/err")"
  [ "$out" = "$APPROVE_BLOCK" ] || fail "did not print the block back as it is: $out"
  [ "$(curl_count)" = 2 ] || fail "asked Linear $(curl_count) times, not 2: $(curl_calls)"
  [ "$(changes_sent | grep -c '')" = 1 ] || fail "asked Linear for more than one change: $(changes_sent)"
  case $(changes_sent) in
    *'"id":"id-ABC-123"'*'"stateId":"s-todo"'*) ;;
    *) fail "did not move the sub-issue in Backlog to Todo: $(changes_sent)" ;;
  esac
  [ "$(cat "$TMP/err")" = 'ABC-122 is in Todo already
ABC-123 moved to Todo in Linear (it was Backlog)
ABC-124 stays in In Progress, which is past Todo: a card only moves forward
ABC-125 stays in Canceled, which is closed: a card that is done or canceled is never moved' ] ||
    fail "did not say what happened to each card: $(cat "$TMP/err")"
}

# A card that cannot be moved never costs the approval: it is recorded and
# printed, the command exits zero, and stderr says why the card was not moved.
handoff_records_the_approval_when_linear_is_out_of_reach() {
  demo
  linear_for_moves
  echo 6 > "$TMP/linear/exit"
  out=$(hand "$APPROVE_BLOCK" 2>"$TMP/err") || fail "task handoff exited non-zero: $(cat "$TMP/err")"
  [ "$out" = "$APPROVE_BLOCK" ] || fail "did not print the block back as it is: $out"
  [ "$(rows)" = 1 ] || fail "expected one row, got $(rows)"
  [ "$(cat "$TMP/err")" = 'ABC-122 was not moved in Linear: could not reach Linear (curl: (6) Could not resolve host: api.linear.app)' ] ||
    fail "did not say why the card was not moved: $(cat "$TMP/err")"
}

# When Linear refuses the changes, the note names each card that was not
# moved, and why.
handoff_records_the_approval_when_linear_refuses_the_moves() {
  demo
  linear_for_moves "$(move_answer ABC-122 Backlog '' "[$(move_card ABC-123 Backlog)]")" "$NO_WRITE" "$NO_WRITE"
  linear_status_at 2 400; linear_status_at 3 400
  out=$(hand "$APPROVE_BLOCK" 2>"$TMP/err") || fail "task handoff exited non-zero: $(cat "$TMP/err")"
  [ "$out" = "$APPROVE_BLOCK" ] || fail "did not print the block back as it is: $out"
  [ "$(rows)" = 1 ] || fail "expected one row, got $(rows)"
  [ "$(curl_count)" = 3 ] || fail "did not try each card: asked Linear $(curl_count) times, not 3: $(curl_calls)"
  [ "$(cat "$TMP/err")" = 'ABC-122 was not moved in Linear: Linear answered with an error: Invalid scope: `write` required
ABC-123 was not moved in Linear: Linear answered with an error: Invalid scope: `write` required' ] ||
    fail "did not name each card that was not moved, and why: $(cat "$TMP/err")"
}

# Each card the approval could not move is kept in its row's flags, after any
# the agent gave, so task log shows it once the tab that said so has gone. A
# card that moved is not, the block printed is still the one given, and an
# approval that moves every card keeps no flags.
handoff_keeps_the_cards_not_moved_in_the_log() {
  demo
  linear_for_moves "$(move_answer ABC-122 Backlog '' "[$(move_card ABC-123 Backlog),$(move_card ABC-124 Backlog)]")" \
    "$NO_WRITE" "$(moved_answer Todo)" "$NO_WRITE" "$(move_answer ABC-122 Backlog)" "$(moved_answer Todo)"
  linear_status_at 2 400; linear_status_at 4 400
  local block="$APPROVE_BLOCK
flags: The human asked for no slices."
  out=$(hand "$block" 2>"$TMP/err") || fail "task handoff exited non-zero: $(cat "$TMP/err")"
  [ "$out" = "$block" ] || fail "did not print the block back as it is: $out"
  local no='was not moved in Linear: Linear answered with an error: Invalid scope: `write` required'
  [ "$(cat "$TMP/err")" = "ABC-122 $no
ABC-123 moved to Todo in Linear (it was Backlog)
ABC-124 $no" ] || fail "did not say what happened to each card: $(cat "$TMP/err")"
  local kept="The human asked for no slices.; ABC-122 $no; ABC-124 $no"
  [ "$(q 'select flags from handoffs')" = "$kept" ] || fail "did not keep the cards not moved: $(q 'select flags from handoffs')"
  out=$(hand "$APPROVE_BLOCK" 2>"$TMP/err") || fail "task handoff exited non-zero: $(cat "$TMP/err")"
  [ "$out" = "$APPROVE_BLOCK" ] || fail "did not print the second block back as it is: $out"
  [ "$(rows)" = 2 ] || fail "expected two rows, got $(rows)"
  [ "$(q 'select count(*) from handoffs where id = 2 and flags is null')" = 1 ] ||
    fail "kept flags for an approval that moved every card: $(q 'select flags from handoffs where id = 2')"
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero: $out"
  printf '%s\n' "$out" | sed -n 2p | grep -Eq '  breakdown  done, then start$' ||
    fail "the log does not show the approval: $out"
  [ "$(printf '%s\n' "$out" | sed -n 4p)" = "    flags: $kept" ] ||
    fail "the log does not show the cards not moved under the approval: $out"
  [ "$(printf '%s\n' "$out" | grep -c 'flags:')" = 1 ] || fail "the log shows flags for the second approval: $out"
}

# Only the approval moves the card: asking for it, the human's answer and a
# breakdown that fails ask Linear nothing.
handoff_moves_the_card_only_on_approval() {
  demo
  linear_for_moves "$(move_answer ABC-122 Backlog)" "$(moved_answer Todo)"
  local block
  for block in 'step: breakdown
status: needs-human
question: Approve ABC-122 as specified, planned and broken down?
options: approve | change breakdown | change plan | change specification' 'step: breakdown
status: answered
answer: approve' 'step: breakdown
status: failed
reason: Could not create the sub-issues.'; do
    hand "$block" >/dev/null 2>"$TMP/err" || fail "task handoff refused the block: $block: $(cat "$TMP/err")"
    [ ! -s "$TMP/err" ] || fail "said something on stderr for: $block: $(cat "$TMP/err")"
  done
  [ "$(rows)" = 3 ] || fail "expected three rows, got $(rows)"
  [ "$(curl_count)" = 0 ] || fail "asked Linear: $(curl_calls)"
}

# Recording the approval puts no write-up session away, for a card of one
# piece or a sliced one: `task start` does, once the build tab is open. So it
# asks neither herdr-core nor the app anything.
handoff_approval_puts_nothing_away() {
  demo
  stub_core
  : > "$TMP/herdr-calls.log"
  local block
  for block in "$APPROVE_BLOCK" 'step: breakdown
status: done
next: start
summary: Approved, and sliced into ABC-123 and ABC-124; ABC-123 is first.'; do
    hand "$block" >/dev/null 2>"$TMP/err" || fail "task handoff refused the approval: $(cat "$TMP/err")"
  done
  [ "$(rows)" = 2 ] || fail "expected two rows, got $(rows)"
  [ ! -s "$TMP/hc-calls.log" ] || fail "asked herdr-core something: $(hc_calls)"
  [ ! -s "$TMP/herdr-calls.log" ] || fail "asked the app something: $(cat "$TMP/herdr-calls.log")"
}

# The step after breakdown is called start, as the row `ocnus task start`
# records is. Breakdown hands on to it, but only that command records it.
handoff_takes_start_only_as_next() {
  demo
  refused 'step: start
status: done
next: build
summary: Started.' 'ocnus task start'
  refused 'step: start
status: failed
reason: Could not start.' 'ocnus task start'
  hand 'step: breakdown
status: done
next: start
summary: Approved as one piece.' >/dev/null 2>&1 || fail "task handoff refused breakdown with next: start"
  [ "$(q "select step || '|' || status || '|' || next from handoffs")" = 'breakdown|done|start' ] ||
    fail "wrong row: $(q 'select * from handoffs')"
}

# --- an approval by the setting ---------------------------------------------

# Breakdown's approval when the setting gave it, with the breakdown approval
# off: no one was asked, so there is no needs-human or answered row, and the
# block says so in its approved line.
SETTING_BLOCK='step: breakdown
status: done
next: start
summary: Approved by the setting, with the breakdown approval off, to start now. One piece.
approved: setting'
# The line task log prints under the row it is on.
SETTING_LINE='    approved: by the setting (ocnus approval --breakdown off), not the human'

# Does the log in $out have the setting's approval line, as it is?
log_has_setting_line() {
  printf '%s\n' "$out" | grep -qxF -- "$SETTING_LINE" || fail "the log does not show the setting's approval: $out"
}

approval_off() { "$E" approval --breakdown off >/dev/null || fail "could not turn the breakdown approval off"; }
# Define's and plan's hand-offs for ABC-122, before breakdown's.
write_up_rows() {
  hand "$DONE_BLOCK" >/dev/null || fail "task handoff refused define's block"
  hand 'step: plan
status: done
next: breakdown
summary: Appended the Plan.' >/dev/null || fail "task handoff refused plan's block"
}

# With the breakdown approval off, breakdown's approval says the setting gave
# it. task log shows it as the one breakdown row, with a line under it saying
# so, and --json carries it on that step. It moves the card and its slices as
# the human's approval does.
handoff_records_the_settings_approval() {
  demo
  approval_off
  linear_for_moves "$(move_answer ABC-122 Backlog '' "[$(move_card ABC-123 Backlog),$(move_card PHY-8 Backlog "$PHY_STATUSES")]")" \
    "$(moved_answer Todo)" "$(moved_answer Todo)" "$(moved_answer 'Ready for Dev' "$PHY_STATUSES")"
  write_up_rows
  out=$(hand "$SETTING_BLOCK" 2>"$TMP/err") || fail "task handoff refused the setting's approval: $(cat "$TMP/err")"
  [ "$out" = "$SETTING_BLOCK" ] || fail "did not print the block back as it is: $out"
  [ "$(rows)" = 3 ] || fail "expected three rows, got $(rows)"
  [ "$(q "select step || '|' || approved from handoffs where approved is not null")" = 'breakdown|setting' ] ||
    fail "did not keep the approved line on breakdown's row alone: $(q 'select step, approved from handoffs')"
  case $(changes_sent | tr '\n' ' ') in
    *'"id":"id-ABC-122"'*'"stateId":"s-todo"'*'"id":"id-ABC-123"'*'"stateId":"s-todo"'*'"id":"id-PHY-8"'*'"stateId":"p-ready"'*) ;;
    *) fail "did not move the card, then each sub-issue, to its team's first not-started status: $(changes_sent)" ;;
  esac
  [ "$(cat "$TMP/err")" = 'ABC-122 moved to Todo in Linear (it was Backlog)
ABC-123 moved to Todo in Linear (it was Backlog)
PHY-8 moved to Ready for Dev in Linear (it was Backlog)' ] || fail "did not say each card moved: $(cat "$TMP/err")"

  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero: $out"
  [ "$(printf '%s\n' "$out" | grep -c '  breakdown  ')" = 1 ] || fail "the log does not have one breakdown row: $out"
  log_has '  breakdown  done, then start +[0-9]+s$'
  case $out in *needs-human* | *answered*) fail "the log shows a question or an answer for the approval: $out" ;; esac
  # The approved line comes under the breakdown row, after its summary, and
  # the last line says what the card's agents used.
  [ "$(printf '%s\n' "$out" | tail -n 3)" = "    summary: Approved by the setting, with the breakdown approval off, to start now. One piece.
$SETTING_LINE
    tokens: not recorded for this card" ] || fail "the log does not end with the setting's approval under the breakdown row: $out"
  [ "$(printf '%s\n' "$out" | grep -c 'approved:')" = 1 ] || fail "the log shows an approved line on another row: $out"

  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero: $out"
  j_is '.steps | length' 3
  j_is '.steps[2].step' breakdown; j_is '.steps[2].approved' setting
  j_is '.steps[0].approved' null; j_is '.steps[1].approved' null
  j_is '[.steps[] | has("approved")] | all' true
}

# The setting counts as it is when breakdown hands off, not when the card was
# started: turned off after define and plan were recorded, it approves the
# card. Before it was turned off, the same block was refused.
handoff_takes_the_settings_approval_once_it_is_turned_off() {
  demo
  write_up_rows
  if out=$(hand "$SETTING_BLOCK" 2>&1); then fail "took the setting's approval while the approval is on"; fi
  [ "$(rows)" = 2 ] || fail "recorded the refused approval: $(rows) rows"
  approval_off
  out=$(hand "$SETTING_BLOCK" 2>"$TMP/err") || fail "task handoff refused the setting's approval once it was off: $(cat "$TMP/err")"
  [ "$out" = "$SETTING_BLOCK" ] || fail "did not print the block back as it is: $out"
  [ "$(q "select step || '|' || status || '|' || next || '|' || approved from handoffs where id = 3")" = 'breakdown|done|start|setting' ] ||
    fail "wrong row: $(q 'select * from handoffs')"
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero: $out"
  log_has_setting_line
}

# A store made before the approved line has no column for it. task log still
# reads it, the same when it cannot write to it, as a worktree's copy opens
# it, and changes nothing. The next block recorded adds the column, and the
# log shows the rows from before and after.
log_reads_a_store_from_before_the_approved_line() {
  demo
  sqlite3 -init /dev/null "$(STORE)" 'create table handoffs (
    id integer primary key, at text not null, space text not null,
    card text not null, step text not null, status text not null,
    next text, summary text, flags text, question text, options text,
    answer text, reason text);' || fail "could not make a store as it was before"
  put 2026-01-01T10:00:00Z define done plan
  put 2026-01-01T10:00:50Z plan done breakdown
  chmod 444 "$(STORE)"
  local sum
  sum=$(cksum < "$(STORE)")
  out=$("$E" task log demo ABC-122) || fail "task log failed on a store from before: $out"
  log_has '^2026-01-01T10:00:00Z  define +done, then plan$'
  log_has '^2026-01-01T10:00:50Z  plan +done, then breakdown +50s$'
  case $out in *approved:*) fail "the log shows an approval nothing recorded: $out" ;; esac
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json failed on a store from before: $out"
  j_is '.steps | length' 2; j_is '.steps[1].approved' null
  # Nor has it a sessions table: the card's sessions are an empty list.
  j_is '.sessions | tojson' '[]'
  j_is '[.steps[] | has("approved")] | all' true
  out=$("$E" task log demo --json) || fail "task log --json with no card failed on a store from before: $out"
  j_is '.cards[0].step' plan
  [ "$(cksum < "$(STORE)")" = "$sum" ] || fail "task log changed a store from before"
  chmod 644 "$(STORE)"
  [ "$(q "select count(*) from pragma_table_info('handoffs') where name = 'approved'")" = 0 ] ||
    fail "task log added the column"

  approval_off
  out=$(hand "$SETTING_BLOCK" 2>"$TMP/err") || fail "task handoff refused a block for a store from before: $(cat "$TMP/err")"
  [ "$out" = "$SETTING_BLOCK" ] || fail "did not print the block back as it is: $out"
  [ "$(rows)" = 3 ] || fail "expected the two rows from before and one more, got $(rows)"
  [ "$(q "select step || '|' || approved from handoffs where id = 3")" = 'breakdown|setting' ] ||
    fail "did not record the approved line: $(q 'select * from handoffs')"
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero once the column was added: $out"
  log_has '^2026-01-01T10:00:00Z  define +done, then plan$'
  log_has '^2026-01-01T10:00:50Z  plan +done, then breakdown +50s$'
  log_has '  breakdown  done, then start '
  log_has_setting_line
  # A block with no approved line is taken as before.
  hand "$DONE_BLOCK" >/dev/null || fail "task handoff refused a block with no approved line"
  [ "$(rows)" = 4 ] || fail "expected four rows, got $(rows)"
}

# The setting approves a card only while the breakdown approval is off: with
# no settings file, with the approval on and with a file that is not valid
# settings, the block is refused, saying the human approves the card, and
# nothing is recorded.
handoff_refuses_the_settings_approval_while_the_approval_is_on() {
  demo
  local settings=$HOME/.config/ocnus/settings.json
  rm -f "$settings"
  refused "$SETTING_BLOCK" 'the breakdown approval is on'
  refused "$SETTING_BLOCK" 'the human approves the card'
  printf '{"approval": {"breakdown": true}}\n' > "$settings"
  refused "$SETTING_BLOCK" 'the breakdown approval is on'
  refused "$SETTING_BLOCK" 'the human approves the card'
  printf '{"approval": {"breakdown": false}\n' > "$settings"
  refused "$SETTING_BLOCK" "$settings is not valid settings"
  refused "$SETTING_BLOCK" 'the human approves the card'
  printf '{"approval": {"breakdown": "off"}}\n' > "$settings"
  refused "$SETTING_BLOCK" 'the human approves the card'
  # Once the file is valid with the approval off, it is taken.
  printf '{"approval": {"breakdown": false}}\n' > "$settings"
  hand "$SETTING_BLOCK" >/dev/null 2>&1 || fail "task handoff refused the setting's approval with the approval off"
  [ "$(rows)" = 1 ] || fail "expected one row, got $(rows)"
}

# Only breakdown's done block with start next says the setting approved the
# card, and only as `approved: setting`. Anywhere else the line is refused,
# with the approval off, saying the human approves the card, and nothing is
# recorded.
handoff_refuses_the_approved_line_anywhere_else() {
  demo
  approval_off
  local block
  for block in "$DONE_BLOCK
approved: setting" 'step: plan
status: done
next: breakdown
summary: Appended the Plan.
approved: setting' 'step: breakdown
status: needs-human
question: Approve ABC-122 as specified, planned and broken down, and start its build phase?
options: approve | change breakdown | change plan | change specification
approved: setting' 'step: breakdown
status: answered
answer: approve
approved: setting' 'step: breakdown
status: failed
reason: Could not create the sub-issues.
approved: setting' 'step: breakdown
status: done
next: build
summary: Approved as one piece.
approved: setting'; do
    refused "$block" "'approved:' goes only on breakdown's done block with next: start"
    refused "$block" 'the human approves the card'
  done
  for block in 'human' 'Setting' 'the setting'; do
    refused "step: breakdown
status: done
next: start
summary: Approved as one piece.
approved: $block" "'approved:' can only be 'setting'"
  done
  refused 'step: breakdown
status: done
next: start
summary: Approved as one piece.
approved: human' 'the human approves the card'
}

# Put a row for a card of demo straight into the store at a set time. The
# store has to exist first, so each case that uses this records one row for
# another card.
#   put_for <card> <time> <step> <status> [<next>] [<answer>]
put_for() {
  q "insert into handoffs (at, space, card, step, status, next, answer)
     values ('$2', 'demo', '$1', '$3', '$4', nullif('${5:-}', ''), nullif('${6:-}', ''));"
}
# The same, for ABC-122.
#   put <time> <step> <status> [<next>] [<answer>]
put() { put_for ABC-122 "$@"; }
# A write-up whose breakdown asked the human, who asked for a change to the
# Specification, so define and plan ran again.
seven_rows() {
  put 2026-01-01T10:00:00Z new done define
  put 2026-01-01T10:00:50Z define done plan
  put 2026-01-01T10:02:34Z plan done breakdown
  put 2026-01-01T10:02:39Z breakdown needs-human
  put 2026-01-01T10:09:43Z breakdown answered '' 'change specification'
  put 2026-01-01T10:10:03Z define done plan
  put 2026-01-01T11:12:03Z plan done breakdown
}
make_store() { printf '%s\n' "$DONE_BLOCK" | "$E" task handoff demo ABC-1 >/dev/null; }
# Does the log in $out have a line matching the extended regex in $1?
log_has() { printf '%s\n' "$out" | grep -Eq -- "$1" || fail "the log has no line like '$1': $out"; }

# Two tasks can hand off at the same moment. Each hand-off must be recorded,
# and what the store held before them kept.
hand_offs_at_once_are_all_recorded() {
  demo; make_store
  local i
  for i in 1 2 3 4 5 6; do
    printf 'step: plan\nstatus: done\nnext: breakdown\nsummary: Writer %s.\n' "$i" |
      "$E" task handoff demo "ABC-$i" >/dev/null 2>&1 &
  done
  wait
  [ "$(q "select count(*) from handoffs where step = 'plan'")" = 6 ] ||
    fail "expected six hand-offs at once, got $(q "select count(*) from handoffs where step = 'plan'")"
  [ "$(rows)" = 7 ] || fail "expected the store's first row and six more, got $(rows)"
  [ "$(q "select card || '|' || step || '|' || summary from handoffs order by id limit 1")" = 'ABC-1|define|Set the type to fix.' ] ||
    fail "lost the store's first row: $(q 'select * from handoffs')"
}

# Reading never changes the store, and one that cannot be written is still
# read: the card's log, its JSON and the space's JSON all show what it holds,
# and the file is the same afterwards.
log_reads_a_store_it_cannot_write() {
  demo; make_store
  put 2026-01-01T10:00:00Z define done plan
  chmod 444 "$(STORE)"
  local sum
  sum=$(cksum < "$(STORE)")
  out=$("$E" task log demo ABC-122) || fail "task log failed on a store it cannot write: $out"
  log_has '^2026-01-01T10:00:00Z  define +done, then plan$'
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json failed on a store it cannot write: $out"
  j_is '.steps | length' 1; j_is '.steps[0].step' define; j_is '.steps[0].next' plan
  # The store has no sessions table, and reading it makes none.
  j_is '.sessions | tojson' '[]'
  out=$("$E" task log demo --json) || fail "task log --json with no card failed on a store it cannot write: $out"
  j_is '[.cards[] | select(.card == "ABC-122") | .step] | join(" ")' define
  [ "$(cksum < "$(STORE)")" = "$sum" ] || fail "task log changed a store it cannot write"
  chmod 644 "$(STORE)"
}

log_shows_how_long_each_step_took() {
  demo; make_store; seven_rows
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero"
  log_has 'new +done, then define$'
  log_has 'define +done, then plan +50s$'
  log_has 'plan +done, then breakdown +1m 44s$'
  log_has 'breakdown +needs-human +5s$'
  # The wait is a line of its own, and the step after it counts only its own time.
  log_has 'breakdown +answered +waited 7m 04s$'
  log_has '^    answer: change specification$'
  log_has 'define +done, then plan +20s$'
  log_has 'plan +done, then breakdown +1h 02m$'
  case $out in *'waiting on the human for'*) fail "says it is waiting, though the last row is not a question: $out" ;; esac
}

# Each review has its own time, after the build before it, and so does the
# wait on the human once the work has been sent back.
log_shows_how_long_each_review_took() {
  demo; make_store
  put 2026-01-01T10:00:00Z build done review
  put 2026-01-01T10:03:20Z review failed
  put 2026-01-01T10:10:00Z build done review
  put 2026-01-01T10:12:30Z review done build
  put 2026-01-01T10:30:30Z build done review
  put 2026-01-01T10:32:15Z review needs-human
  put 2026-01-01T10:39:15Z review answered '' 'build again'
  put 2026-01-01T10:39:25Z review done build
  put 2026-01-01T10:54:25Z build done review
  put 2026-01-01T10:56:25Z review done pr
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero"
  log_has 'review +failed +3m 20s$'
  log_has 'review +done, then build +2m 30s$'
  log_has 'review +needs-human +1m 45s$'
  log_has 'review +answered +waited 7m 00s$'
  log_has 'review +done, then build +10s$'
  log_has 'review +done, then pr +2m 00s$'
}

# The pull request is a step with a time of its own, after the review. The
# time it waits for the human to merge it is a wait, counted in no step, and
# so is the wait after a "merged" that came too soon. Once it has merged, the
# card stands at merged, in its own view, in the list and in their JSON.
log_shows_a_pull_request_through_to_its_merge() {
  demo; make_store
  put 2026-01-01T10:00:00Z start done build
  put 2026-01-01T10:20:00Z build done review
  put 2026-01-01T10:25:00Z review done pr
  put 2026-01-01T10:26:30Z pr needs-human
  put 2026-01-01T10:46:30Z pr answered '' merged
  put 2026-01-01T10:46:45Z pr needs-human
  put 2026-01-01T11:16:45Z pr answered '' merged
  put 2026-01-01T11:17:00Z pr done merged
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero"
  log_has 'review +done, then pr +5m 00s$'
  log_has 'pr +needs-human +1m 30s$'
  log_has 'pr +answered +waited 20m 00s$'
  log_has 'pr +needs-human +15s$'
  log_has 'pr +answered +waited 30m 00s$'
  log_has 'pr +done, then merged +15s$'
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
  j_is .state merged; j_is .waiting null
  j_is '.steps[4].kind' wait; j_is '.steps[4].took' 'waited 20m 00s'
  j_is '.steps[7].label' 'pr done'; j_is '.steps[7].next' merged; j_is '.steps[7].took' 15s
  out=$("$E" task log demo) || fail "task log with no card exited non-zero"
  log_has '^ABC-122 +merged +for '
  out=$("$E" task log demo --json) || fail "task log --json with no card exited non-zero"
  j_is '[.cards[] | select(.card == "ABC-122") | .state] | join(" ")' merged
  j_is '[.cards[] | select(.card == "ABC-122") | .next] | join(" ")' merged
}

# Rows from before answers were recorded: the step after a question cannot be
# told from the wait before it, and the log says so.
log_marks_a_step_that_includes_waiting() {
  demo; make_store
  put 2026-01-01T10:02:39Z breakdown needs-human
  put 2026-01-01T10:10:03Z define done plan
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero"
  log_has 'define +done, then plan +7m 24s, includes waiting on the human$'
  # The view also gives the time alone, for a reader with room for little.
  out=$("$E" task log demo ABC-122 --json)
  j_is '.steps[1].took' '7m 24s, includes waiting on the human'; j_is '.steps[1].short' '7m 24s'
}

# A question asked 125 seconds ago is still waiting, in the log and in its
# JSON.
log_shows_a_question_still_waiting() {
  demo; make_store
  put 2026-01-01T10:00:00Z plan done breakdown
  q "insert into handoffs (at, space, card, step, status, question, options)
     values (strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-125 seconds'), 'demo', 'ABC-122', 'breakdown', 'needs-human', 'Approve?', 'approve | change plan');"
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero"
  log_has '^    waiting on the human for 2m [0-5][0-9]s$'
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
  j_is .state 'waiting on the human'
  j .waiting | grep -Eq '^waiting on the human for 2m [0-5][0-9]s$' || fail "wrong waiting line: $(j .waiting)"
  j_is '.steps[1].question' 'Approve?'
}

# --- the view as JSON, for Herdr --------------------------------------------

# Read one value out of the JSON in $out.
j() { printf '%s' "$out" | jq -r "$1"; }
# The value at jq path $1 must be $2.
j_is() { [ "$(j "$1")" = "$2" ] || fail "$1 is '$(j "$1")', not '$2'"; }

log_json_is_the_same_view_on_one_line() {
  demo; make_store; seven_rows
  out=$("$E" task log demo abc-122 --json) || fail "task log --json exited non-zero"
  [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] || fail "not one line: $out"
  printf '%s' "$out" | jq -e . >/dev/null || fail "not JSON: $out"
  j_is .space demo; j_is .card ABC-122; j_is '.steps | length' 7
  # Every label and time is worked out already: the reader formats nothing.
  j_is '.steps[0].label' started;                      j_is '.steps[0].took' '';  j_is '.steps[0].kind' start
  j_is '.steps[1].label' 'define done';                j_is '.steps[1].took' 50s; j_is '.steps[1].seconds' 50
  # Each step names its step.
  j_is '.steps[1].step' define
  j_is '.steps[2].took' '1m 44s'
  j_is '.steps[3].label' 'breakdown asked a question'; j_is '.steps[3].took' 5s
  j_is '.steps[4].label' answered;                     j_is '.steps[4].took' 'waited 7m 04s'
  j_is '.steps[4].kind' wait;                          j_is '.steps[4].answer' 'change specification'
  j_is '.steps[0].short' '';  j_is '.steps[1].short' 50s;  j_is '.steps[4].short' '7m 04s'
  j_is '.steps[5].took' 20s;                           j_is '.steps[5].kind' step
  j_is '.steps[6].took' '1h 02m';                      j_is '.steps[6].next' breakdown
  j_is .state 'plan done, then breakdown';             j_is .waiting null
  j_is 'has("waiting")' true;                          j_is .run 1
  # And it says what the plain log says.
  text=$("$E" task log demo ABC-122)
  for i in 1 2 3 4 5 6; do
    took=$(j ".steps[$i].took")
    case $text in *"$took"*) ;; *) fail "the plain log does not show '$took': $text" ;; esac
  done
}

log_json_with_nothing_recorded() {
  demo
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero with no store"
  none=$out
  # An empty list, not a missing one, and every key a reader looks for.
  j_is '.steps | type' array; j_is '.steps | length' 0; j_is .card ABC-122; j_is .state null
  j_is '.sessions | tojson' '[]'
  j_is '[has("space", "card", "state", "waiting", "run", "steps", "sessions")] | all' true
  make_store
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero for a card with none"
  j_is '.steps | type' array; j_is '.steps | length' 0; j_is .space demo
  # The store has no sessions table yet, as one made before sessions were
  # recorded has none: the card's sessions are an empty list all the same.
  j_is '.sessions | tojson' '[]'
  # No store and a store with nothing for this card look the same to a reader.
  [ "$(j -S .)" = "$(printf '%s' "$none" | jq -S .)" ] || fail "no store gives $none, an empty one gives $out"
}

# The Claude Code session of each agent ocnus starts on a card is recorded,
# and task log --json lists them, oldest first: the write-up session task new
# started, then each build session task build started, each with its session
# ID, the one claude was given, its phase and when it started. A card with
# none has an empty list, in a store that has other cards' too. An agent
# started in another harness has no session ID, so it is not listed.
log_json_lists_the_cards_sessions() {
  started_demo
  local wt=$P/demo/tasks/abc-122-x/api writeup builds re='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
  mkdir -p "$wt"
  "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero"
  writeup=$(last_call | sed 's/^do tab\.new //' | jq -r '.argv[-1] | ltrimstr("--session-id=")')
  (cd "$wt" && "$E" task build demo ABC-122 >/dev/null) || fail "task build exited non-zero"
  (cd "$wt" && "$E" task build demo ABC-122 >/dev/null) || fail "a second task build exited non-zero"
  # The stand-in claude logs its arguments: the two build sessions, in order.
  builds=$(grep -o -- '--session-id=[0-9a-f-]*' "$TMP/claude-calls.log" | sed 's/^--session-id=//' | tr '\n' ' ')
  # Another card's session, and a start in another harness.
  "$E" task new demo ABC-9 >/dev/null || fail "task new exited non-zero for another card"
  stub codex
  OCNUS_HARNESS=codex "$E" task new demo ABC-122 >/dev/null || fail "task new exited non-zero for another harness"
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
  j_is '.sessions | length' 3
  j_is '[.sessions[].phase] | join(" ")' 'write-up build build'
  j_is '[.sessions[].session] | join(" ") + " "' "$writeup $builds"
  j_is '[.sessions[] | keys == ["at", "phase", "session"]] | all' true
  j_is '[.sessions[].session] | unique | length' 3
  local at
  for at in $(j '.sessions[].at'); do
    [[ $at =~ $re ]] || fail "a session's time is not UTC in ISO form: $at"
  done
  [[ $writeup =~ $UUID4 ]] || fail "the write-up session is not the ID claude was given: $writeup"
  out=$("$E" task log demo ABC-9 --json) || fail "task log --json exited non-zero for another card"
  j_is '.sessions | length' 1; j_is '.sessions[0].phase' write-up
  out=$("$E" task log demo ABC-7 --json) || fail "task log --json exited non-zero for a card with no session"
  j_is '.sessions | tojson' '[]'
  # The list of cards and the plain log are as they were.
  out=$("$E" task log demo --json) || fail "task log --json with no card exited non-zero"
  j_is '[.cards[] | has("sessions")] | any' false
}

log_json_keeps_awkward_text() {
  demo
  IFS= read -r text <<'EOF'
It's "done" \ back\\slash, a `tick`, $HOME, <b>, café 日本語 and a 100% {brace}
EOF
  hand "step: define
status: done
next: plan
summary: $text" >/dev/null || fail "task handoff exited non-zero"
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
  [ "$(j '.steps[0].summary')" = "$text" ] || fail "the summary changed: $(j '.steps[0].summary')"
}

# A card can be written up more than once. The row that starts a run has no
# step before it, so it shows no time, however long ago the run before ended.
a_start_row_shows_no_time() {
  demo; make_store
  put 2026-01-01T10:00:00Z new done define
  put 2026-01-01T10:00:50Z define done plan
  put 2026-01-01T10:24:02Z new done define
  put 2026-01-01T10:24:48Z define done plan
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero"
  [ "$(printf '%s\n' "$out" | grep -Ec 'new +done, then define$')" = 2 ] || fail "a start row shows a time: $out"
  log_has 'define +done, then plan +46s$'
  out=$("$E" task log demo ABC-122 --json)
  j_is '.steps[2].took' ''; j_is '.steps[2].seconds' null; j_is '.steps[3].took' 46s
  j_is '.steps[2] | has("seconds")' true
  # Each step says which run it belongs to, and the view names the latest,
  # so a reader can show that one alone.
  j_is '.steps[0].run' 1; j_is '.steps[1].run' 1; j_is '.steps[2].run' 2; j_is '.steps[3].run' 2
  j_is .run 2
}

# `task start` records a start row. It shows as started, with no time, as a
# write-up's start does, but it begins no new run: the write-up's steps stay
# in the run beside the build's, and the build is timed from it.
a_task_start_row_keeps_the_run() {
  demo; make_store
  put 2026-01-01T10:00:00Z new done define
  put 2026-01-01T10:00:50Z define done plan
  put 2026-01-01T10:02:34Z plan done breakdown
  put 2026-01-01T10:05:00Z breakdown done start
  put 2026-01-01T11:00:00Z start done build
  out=$("$E" task log demo ABC-122 --json)
  j_is '.steps[3].next' start
  j_is '.steps[4].kind' start; j_is '.steps[4].label' started; j_is '.steps[4].seconds' null
  j_is '.steps[4].run' 1; j_is .run 1; j_is .state started
  out=$("$E" task log demo) || fail "task log exited non-zero"
  log_has '^ABC-122 +started +for '
  put 2026-01-01T11:20:00Z build done review
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero"
  log_has 'start +done, then build$'
  log_has 'build +done, then review +20m 00s$'
  log_has 'define +done, then plan +50s$'
  out=$("$E" task log demo ABC-122 --json)
  j_is '.steps[5].run' 1; j_is .run 1
}

# A hand-off recorded before the step after breakdown was called start keeps
# the name it was recorded with, and the log still reads a store that holds one.
an_old_setup_row_is_kept() {
  demo; make_store
  put 2026-01-01T10:02:34Z plan done breakdown
  put 2026-01-01T10:05:00Z breakdown done setup
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero on a store with an old setup row"
  log_has 'breakdown +done, then setup +2m 26s$'
  out=$("$E" task log demo) || fail "task log with no card exited non-zero"
  log_has '^ABC-122 +breakdown done, then setup +for '
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
  j_is '.steps[1].next' setup; j_is .state 'breakdown done, then setup'
  out=$("$E" task log demo --json) || fail "task log --json with no card exited non-zero"
  j_is '[.cards[] | select(.card == "ABC-122") | .next] | join(" ")' setup
  [ "$(q "select step || '|' || status || '|' || next from handoffs where card = 'ABC-122' order by id desc limit 1")" = 'breakdown|done|setup' ] ||
    fail "the old row was changed: $(q "select * from handoffs where card = 'ABC-122'")"
}

# --- the space's cards ------------------------------------------------------

# Three cards of demo, put in so that the order their first rows came in is
# not the order their latest rows came in. ABC-3 is still waiting on a
# question asked 125 seconds ago. The store is made by a hand-off for another
# space's card, which must not be listed.
three_cards() {
  "$E" space new other >/dev/null
  printf 'step: define\nstatus: done\nnext: plan\nsummary: Another space entirely.\n' |
    "$E" task handoff other ABC-9 >/dev/null
  put_for ABC-2 2026-01-01T09:00:00Z new done define
  put_for ABC-1 2026-01-01T10:00:00Z new done define
  put_for ABC-1 2026-01-01T10:01:00Z define done plan
  put_for ABC-1 2026-01-01T10:05:00Z plan done breakdown
  put_for ABC-3 2026-01-01T10:30:00Z new done define
  put_for ABC-2 2026-01-01T11:00:00Z define failed
  q "insert into handoffs (at, space, card, step, status, question, options)
     values (strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-125 seconds'), 'demo', 'ABC-3', 'define', 'needs-human', 'Approve?', 'approve | change');"
}

log_lists_the_spaces_cards_newest_first() {
  demo; three_cards
  out=$("$E" task log demo) || fail "task log with no card exited non-zero"
  [ "$(printf '%s\n' "$out" | grep -Eo 'ABC-[0-9]+' | tr '\n' ' ')" = 'ABC-3 ABC-2 ABC-1 ' ] ||
    fail "not newest first by each card's latest row, or another space's card is shown: $out"
  # Where each stands, and for how long. A time of a day or more is in days.
  log_has '^ABC-3 +waiting on the human +for 2m [0-5][0-9]s, tokens not recorded$'
  log_has '^ABC-2 +define failed +for [0-9]+d [0-9]{2}h, tokens not recorded$'
  log_has '^ABC-1 +plan done, then breakdown +for [0-9]+d [0-9]{2}h, tokens not recorded$'
  text=$out

  out=$("$E" task log demo --json) || fail "task log --json with no card exited non-zero"
  [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] || fail "not one line: $out"
  printf '%s' "$out" | jq -e . >/dev/null || fail "not JSON: $out"
  j_is .space demo; j_is '[.cards[].card] | join(" ")' 'ABC-3 ABC-2 ABC-1'
  j_is '.cards[0].state' 'waiting on the human'; j_is '.cards[0].status' needs-human
  j .cards[0].waiting | grep -Eq '^waiting on the human for 2m [0-5][0-9]s$' || fail "wrong waiting line: $(j .cards[0].waiting)"
  j_is '.cards[1].state' 'define failed';        j_is '.cards[1].waiting' null
  j_is '.cards[1] | has("waiting")' true
  j_is '.cards[2].state' 'plan done, then breakdown'; j_is '.cards[2].next' breakdown
  j_is '.cards[2].step' plan
  j_is '.cards[2].at' 2026-01-01T10:05:00Z
  [ "$(j '.cards[2].seconds')" -gt 86400 ] 2>/dev/null || fail "ABC-1 has stood there for $(j '.cards[2].seconds') seconds"
  # How long, as the plain list words it. Each time is still running, so one
  # read is not compared with another's.
  j '.cards[0].for' | grep -Eq '^2m [0-5][0-9]s$' || fail "ABC-3 has stood there for '$(j '.cards[0].for')'"
  j '.cards[2].for' | grep -Eq '^[0-9]+d [0-9]{2}h$' || fail "ABC-1 has stood there for '$(j '.cards[2].for')'"
  # The plain list says where each card stands as the JSON does, and that
  # is what the card's own view says.
  local i card
  for i in 0 1 2; do
    card=$(j ".cards[$i].card")
    printf '%s\n' "$text" | grep -Eq "^$card +$(j ".cards[$i].state") +for " ||
      fail "the plain list does not say $card is '$(j ".cards[$i].state")': $text"
    [ "$("$E" task log demo "$card" --json | jq -r .state)" = "$(j ".cards[$i].state")" ] ||
      fail "$card's own view does not say '$(j ".cards[$i].state")'"
  done
}

log_list_with_nothing_recorded() {
  demo
  out=$("$E" task log demo) || fail "task log with no card exited non-zero with no store"
  case $out in *"No hand-offs recorded in 'demo'."*) ;; *) fail "does not say there are none: $out" ;; esac
  out=$("$E" task log demo --json) || fail "task log --json with no card exited non-zero with no store"
  none=$out
  j_is .space demo; j_is '.cards | type' array; j_is '.cards | length' 0
  # A store with only another space's cards looks the same to a reader.
  "$E" space new other >/dev/null
  printf '%s\n' "$DONE_BLOCK" | "$E" task handoff other ABC-1 >/dev/null
  out=$("$E" task log demo) || fail "task log with no card exited non-zero"
  case $out in *"No hand-offs recorded in 'demo'."*) ;; *) fail "does not say there are none: $out" ;; esac
  out=$("$E" task log demo --json)
  [ "$(j -S .)" = "$(printf '%s' "$none" | jq -S .)" ] || fail "no store gives $none, an empty one gives $out"
}

# --- the agent on a card's step, as Herdr sees it ---------------------------

# What the label for an agent blocked with the kind $1 reads.
blocked_label() {
  case $1 in
    permission) echo 'agent waiting on a permission prompt' ;;
    question) echo 'agent asking a question in its tab' ;;
    auth) echo 'agent waiting for a sign-in' ;;
    *) echo 'agent waiting on you in its tab' ;;
  esac
}

# ABC-122 in the list's JSON in $out.
CARD='.cards[] | select(.card == "ABC-122")'

# A write-up whose define step is done, with plan under way. It is the only
# card in the store.
planning() {
  demo; make_store
  q 'delete from handoffs'
  put 2026-01-01T10:00:00Z new done define
  put 2026-01-01T10:00:50Z define done plan
}
# The log on stdin, with how long each card has stood where it is
# left out, since that counts on while a case runs. In the list the card's
# total follows the time.
untimed() { sed -E 's/ for [0-9][0-9dhms ]*(, |$)/ for (time)\1/'; }
# The JSON in $out with the agent left out, sorted.
no_agent() { printf '%s' "$out" | jq -cS 'del(.agent)'; }

# When hc says the card's agent is blocked, the log says so in place of where
# the card stands, naming what it is waiting on, and the card's own log ends
# with it. The card's own state keeps its meaning, so a reader can tell the
# two apart.
log_shows_a_blocked_agent() {
  planning
  stub_hc_status
  herdr_tabs ABC-122:t1 1:t5
  local kind label
  for kind in permission question auth ''; do
    hc_term t1 blocked "$kind"
    label=$(blocked_label "$kind")
    rm -f "$TMP/hc-calls.log"
    out=$("$E" task log demo) || fail "task log exited non-zero"
    log_has "^ABC-122 +$label +for 2m [0-5][0-9]s, tokens not recorded$"
    out=$("$E" task log demo --json) || fail "task log --json exited non-zero"
    j_is "$CARD | .agent.state" blocked
    j_is "$CARD | .agent.kind" "${kind:-null}"
    j_is "$CARD | .agent.label" "$label"
    j_is "$CARD | .agent.tab" ABC-122
    j_is "$CARD | .state" 'define done, then plan'
    j "$CARD | .agent.for" | grep -Eq '^2m [0-5][0-9]s$' || fail "the agent has been blocked for '$(j "$CARD | .agent.for")'"
    [ "$(j "$CARD | .agent.seconds")" -ge 125 ] 2>/dev/null || fail "the agent has been blocked for $(j "$CARD | .agent.seconds") seconds"
    out=$("$E" task log demo ABC-122) || fail "task log for the card exited non-zero"
    printf '%s\n' "$out" | tail -n 1 | grep -Eq "^    now: $label, for 2m [0-5][0-9]s$" ||
      fail "the card's log does not end with what its agent is doing: $out"
    log_has 'define +done, then plan +50s$'
    out=$("$E" task log demo ABC-122 --json) || fail "task log --json for the card exited non-zero"
    j_is .agent.state blocked; j_is .agent.kind "${kind:-null}"; j_is .agent.label "$label"
    j_is .state 'define done, then plan'
    # Only the card's own tab, in its space, is asked about, besides
    # herdr-core's list of the space's terminals.
    [ -z "$(hc_calls | grep -v '^get t1 --json$' | grep -vxF 'ls --json --label ocnus.space=demo')" ] ||
      fail "asked hc about another terminal: $(hc_calls)"
  done
}

# An agent that hit an error shows too, and both show for a card waiting on
# the human, whose log ends with it after the wait.
log_shows_an_agent_that_hit_an_error() {
  planning
  stub_hc_status
  herdr_tabs ABC-122:t1
  hc_term t1 error
  out=$("$E" task log demo) || fail "task log exited non-zero"
  log_has '^ABC-122 +agent hit an error +for 2m [0-5][0-9]s, tokens not recorded$'
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
  j_is .agent.state error; j_is .agent.kind null; j_is .agent.label 'agent hit an error'
  put 2026-01-01T10:02:00Z plan needs-human
  for state in error blocked; do
    hc_term t1 "$state" question
    out=$("$E" task log demo ABC-122) || fail "task log exited non-zero"
    log_has '^    waiting on the human for '
    label='agent hit an error'
    [ "$state" = error ] || label=$(blocked_label question)
    printf '%s\n' "$out" | tail -n 1 | grep -Eq "^    now: $label, for 2m [0-5][0-9]s$" ||
      fail "the log of a card waiting on the human does not end with its agent: $out"
    out=$("$E" task log demo --json)
    j_is "$CARD | .state" 'waiting on the human'; j_is "$CARD | .agent.state" "$state"
  done
}

# While a step is under way, an agent whose turn has ended without a hand-off
# has stopped: hc says done, or idle once someone has looked.
log_shows_an_agent_that_stopped() {
  planning
  stub_hc_status
  herdr_tabs ABC-122:t1
  for state in done idle; do
    hc_term t1 "$state"
    out=$("$E" task log demo) || fail "task log exited non-zero"
    log_has '^ABC-122 +agent stopped without handing off +for 2m [0-5][0-9]s, tokens not recorded$'
    out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
    j_is .agent.state stopped; j_is .agent.kind null; j_is .agent.tab ABC-122
    j_is .agent.label 'agent stopped without handing off'
  done
  # A working agent is where it should be, and the card shows as today.
  hc_term t1 working
  out=$("$E" task log demo) || fail "task log exited non-zero"
  log_has '^ABC-122 +define done, then plan +for '
  out=$("$E" task log demo ABC-122 --json); j_is .agent null; j_is 'has("agent")' true
  # So does an answer, which the agent goes on from.
  put 2026-01-01T10:02:00Z plan needs-human
  put 2026-01-01T10:04:00Z plan answered '' approve
  hc_term t1 done
  out=$("$E" task log demo ABC-122 --json); j_is .agent.state stopped
}

# Once the work has started, the card's agent is the build phase's, in the
# tab named after the task's folder. The write-up phase's tab is not looked at.
log_looks_at_the_tab_of_the_step_under_way() {
  demo; make_store
  put 2026-01-01T10:02:34Z plan done breakdown
  put 2026-01-01T10:05:00Z breakdown done start
  put 2026-01-01T11:00:00Z start done build
  stub_hc_status
  herdr_tabs ABC-122:t1 abc-122-fix-it:t2
  hc_term t1 done
  hc_term t2 done
  out=$("$E" task log demo) || fail "task log exited non-zero"
  log_has '^ABC-122 +agent stopped without handing off +for 2m [0-5][0-9]s, tokens not recorded$'
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
  j_is .agent.state stopped; j_is .agent.tab abc-122-fix-it
  [ -z "$(hc_calls | grep -v '^get t2 --json$' | grep -vxF 'ls --json --label ocnus.space=demo')" ] ||
    fail "asked hc about a terminal other than the task's: $(hc_calls)"
  # The task's tab is not taken for another card's whose ID it starts with.
  put_for ABC-12 2026-01-01T11:00:00Z start done build
  out=$("$E" task log demo --json)
  j_is '.cards[] | select(.card == "ABC-12") | .agent.state' 'not running'
  j_is '.cards[] | select(.card == "ABC-12") | .agent.tab' null
  # The review step and the pr step are the build phase's too.
  put 2026-01-01T11:20:00Z build done review
  hc_term t2 idle
  out=$("$E" task log demo ABC-122 --json); j_is .agent.state stopped; j_is .agent.tab abc-122-fix-it
  put 2026-01-01T11:25:00Z review done pr
  out=$("$E" task log demo ABC-122 --json); j_is .agent.state stopped
}

# While a step is under way, an agent whose tab is closed, has exited or never
# started is not running, for as long as the hand-off before it.
log_shows_an_agent_that_is_not_running() {
  planning
  stub_hc_status
  herdr_tabs 1:t5
  out=$("$E" task log demo) || fail "task log exited non-zero"
  log_has '^ABC-122 +agent not running +for [0-9]+d [0-9]{2}h, tokens not recorded$'
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
  j_is .agent.state 'not running'; j_is .agent.tab null; j_is .agent.kind null
  j_is .agent.label 'agent not running'
  j .agent.for | grep -Eq '^[0-9]+d [0-9]{2}h$' || fail "not running for '$(j .agent.for)'"
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero"
  printf '%s\n' "$out" | tail -n 1 | grep -Eq '^    now: agent not running, for [0-9]+d [0-9]{2}h$' ||
    fail "the card's log does not end with its agent: $out"
  # The tab is open, but its shell is in the foreground with no status: the
  # agent has exited, or never started.
  herdr_tabs ABC-122:t1
  hc_term t1 none '' shell
  out=$("$E" task log demo ABC-122 --json)
  j_is .agent.state 'not running'; j_is .agent.tab ABC-122
  # A tab with no terminal in it.
  herdr_tabs ABC-122:
  out=$("$E" task log demo ABC-122 --json); j_is .agent.state 'not running'
  # Something other than its shell is running there but reports no status, as
  # an agent that never reported does: what it is doing is not known, so
  # nothing is said about it.
  herdr_tabs ABC-122:t1
  hc_term t1 none
  out=$("$E" task log demo ABC-122 --json); j_is .agent null
  # A terminal hc cannot answer for says nothing either.
  herdr_tabs ABC-122:t7
  out=$("$E" task log demo ABC-122 --json); j_is .agent null
  # After `task start`, the task's tab missing is the agent not running.
  put 2026-01-01T10:05:00Z breakdown done start
  put 2026-01-01T11:00:00Z start done build
  herdr_tabs ABC-122:t1
  hc_term t1 working
  out=$("$E" task log demo ABC-122 --json); j_is .agent.state 'not running'; j_is .agent.tab null
}

# For 15 seconds after `task new` or `task start` records its start, the
# agent is still starting, so no tab or no status yet says nothing.
log_gives_a_starting_agent_time() {
  demo; make_store
  stub_hc_status
  herdr_tabs 1:t5
  local step next
  for step in new start; do
    next=define
    [ "$step" = new ] || next=build
    q "insert into handoffs (at, space, card, step, status, next)
       values (strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-3 seconds'), 'demo', 'ABC-122', '$step', 'done', '$next');"
    out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
    j_is .agent null; j_is .state started
    out=$("$E" task log demo) || fail "task log exited non-zero"
    log_has '^ABC-122 +started +for [0-9]s, tokens not recorded$'
    q "update handoffs set at = strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-20 seconds') where card = 'ABC-122' and step = '$step';"
    out=$("$E" task log demo ABC-122 --json); j_is .agent.state 'not running'
  done
}

# A card with no step under way (waiting on the human, failed, approved and
# not yet started, or merged) shows as it does today, whatever its tab is
# doing, unless its agent is blocked or hit an error.
log_shows_a_card_with_no_step_under_way_as_today() {
  demo; make_store
  q 'delete from handoffs'
  put_for ABC-1 2026-01-01T10:00:00Z define needs-human
  put_for ABC-2 2026-01-01T10:01:00Z plan failed
  put_for ABC-3 2026-01-01T10:02:00Z breakdown done start
  put_for ABC-4 2026-01-01T10:03:00Z pr done merged
  put_for ABC-5 2026-01-01T10:04:00Z breakdown done setup
  local today
  today=$("$E" task log demo) || fail "task log exited non-zero"
  stub_hc_status
  # Each tab closed.
  herdr_tabs 1:t5
  out=$("$E" task log demo) || fail "task log exited non-zero"
  [ "$out" = "$today" ] || fail "with every tab closed, the list changed: $(diff <(printf '%s\n' "$today") <(printf '%s\n' "$out"))"
  out=$("$E" task log demo --json)
  j_is '[.cards[] | .agent] | unique | tostring' '[null]'
  # Each tab open, with its agent done.
  herdr_tabs ABC-1:t1 ABC-2:t2 ABC-3:t3 abc-4-ship-it:t4 abc-5-old:t6
  for t in t1 t2 t3 t4 t6; do hc_term "$t" done; done
  out=$("$E" task log demo) || fail "task log exited non-zero"
  [ "$out" = "$today" ] || fail "with each agent done, the list changed: $(diff <(printf '%s\n' "$today") <(printf '%s\n' "$out"))"
  out=$("$E" task log demo --json)
  j_is '[.cards[] | .agent] | unique | tostring' '[null]'
  out=$("$E" task log demo ABC-1)
  case $out in *'now:'*) fail "a card waiting on the human says what its agent is doing: $out" ;; esac
  # Blocked still shows.
  hc_term t4 blocked permission
  out=$("$E" task log demo)
  log_has '^ABC-4 +agent waiting on a permission prompt +for 2m [0-5][0-9]s, tokens not recorded$'
}

# With no hc or no jq, or with neither herdr-core nor Herdr able to list the
# space's tabs, every card shows as it does today, and hc is asked about no
# terminal. With Herdr not running, or unable to list its tabs, the agent is
# read from herdr-core.
log_without_herdr_shows_as_today() {
  planning
  local today json
  today=$("$E" task log demo | untimed) || fail "task log exited non-zero"
  out=$("$E" task log demo ABC-122 --json); json=$(no_agent)
  herdr_tabs ABC-122:t1
  hc_term t1 blocked permission
  # No hc.
  out=$("$E" task log demo | untimed); [ "$out" = "$today" ] || fail "with no hc, the list changed: $out"
  out=$("$E" task log demo ABC-122 --json); j_is .agent null; j_is 'has("agent")' true
  [ "$(no_agent)" = "$json" ] || fail "with no hc, the card's view changed: $out"
  # With hc, the agent shows.
  stub_hc_status
  out=$("$E" task log demo --json); j_is "$CARD | .agent.state" blocked
  rm -f "$TMP/hc-calls.log" "$TMP/herdr-calls.log"
  # Herdr not running, and herdr-core unable to list its terminals, as this
  # hc is.
  herdr_as stopped
  out=$("$E" task log demo | untimed); [ "$out" = "$today" ] || fail "with Herdr not running, the list changed: $out"
  out=$("$E" task log demo ABC-122 --json); j_is .agent null
  # Herdr running, but `herdr-app ls` fails.
  herdr_as running 1
  out=$("$E" task log demo | untimed); [ "$out" = "$today" ] || fail "with herdr-app ls failing, the list changed: $out"
  out=$("$E" task log demo --json); j_is "$CARD | .agent" null
  grep -q '^ls' "$TMP/herdr-calls.log" || fail "never asked Herdr for its tabs"
  [ -z "$(hc_calls | grep -vxF 'ls --json --label ocnus.space=demo')" ] ||
    fail "asked hc about a terminal with neither herdr-core nor Herdr listing the tabs: $(hc_calls)"
  # herdr-core lists the agent's terminal, labelled with its tab, so the
  # agent shows with Herdr not running, and with Herdr unable to list its tabs.
  stub_core
  core_terminals ABC-122:t1
  hc_term t1 blocked permission
  herdr_as stopped
  out=$("$E" task log demo --json); j_is "$CARD | .agent.state" blocked; j_is "$CARD | .agent.tab" ABC-122
  out=$("$E" task log demo ABC-122 --json); j_is .agent.state blocked; j_is .agent.kind permission
  herdr_as running 1
  out=$("$E" task log demo --json); j_is "$CARD | .agent.state" blocked
  rm -f "$TMP/hc-calls.log"
  # No jq.
  herdr_as running
  hide_cmd jq
  out=$("$E" task log demo | untimed); [ "$out" = "$today" ] || fail "with no jq, the list changed: $out"
  out=$("$E" task log demo ABC-122)
  case $out in *'now:'*) fail "with no jq, the card's log says what its agent is doing: $out" ;; esac
  json=$("$E" task log demo ABC-122 --json)
  [ -z "$(hc_calls)" ] || fail "asked hc with no jq: $(hc_calls)"
  export PATH=$TMP/bin:/usr/bin:/bin
  out=$json; j_is .agent null; j_is 'has("agent")' true
}

# What the log says about ABC-122's agent, with how long left out: the agent
# in the JSON of the card's own log, the last line of that log, and the list
# of the space's cards.
agent_view() {
  "$E" task log demo ABC-122 --json | jq -c '.agent | if . == null then . else del(.for, .seconds) end'
  "$E" task log demo ABC-122 | tail -n 1 | untimed
  "$E" task log demo | untimed
}

# The view with the Herdr app open and showing the tabs $@, read from the app
# alone, in $open, then with the app closed, read from herdr-core alone, in
# $closed. core_terminals and hc_term have set the terminals, and the two
# views must be the same. $out is left with the closed one's agent, as
# {"agent": ...}.
open_then_closed() {
  mv "$TMP/hc-ls.json" "$TMP/hc-ls.saved"
  rm -f "$TMP/herdr-closed"
  herdr_tabs "$@"
  open=$(agent_view)
  mv "$TMP/hc-ls.saved" "$TMP/hc-ls.json"
  touch "$TMP/herdr-closed"
  closed=$(agent_view)
  [ "$closed" = "$open" ] ||
    fail "with the app closed, the log is not as with it open: $(diff <(printf '%s\n' "$open") <(printf '%s\n' "$closed"))"
  out="{\"agent\":$(printf '%s\n' "$closed" | head -n 1)}"
}

# Does the list in $closed have a line matching the extended regex in $1?
closed_has() { printf '%s\n' "$closed" | grep -Eq -- "$1" || fail "with the app closed, no line like '$1': $closed"; }

# With the Herdr app closed, each card's agent is read from herdr-core: its
# terminals labelled with the space, in the tab each one's label names. The
# log says what it says with the app open, in the list of the space's cards
# and for the card, and a terminal labelled for another space changes
# nothing.
log_reads_agents_from_herdr_core() {
  planning
  stub_core
  local kind label state open closed
  # Blocked, as in log_shows_a_blocked_agent.
  core_terminals ABC-122:t1 1:t5
  for kind in permission question auth ''; do
    hc_term t1 blocked "$kind"
    label=$(blocked_label "$kind")
    open_then_closed ABC-122:t1 1:t5
    j_is .agent.state blocked; j_is .agent.kind "${kind:-null}"; j_is .agent.label "$label"
    j_is .agent.tab ABC-122
    out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
    j .agent.for | grep -Eq '^2m [0-5][0-9]s$' || fail "the agent has been blocked for '$(j .agent.for)'"
    closed_has "^ABC-122 +$label +for \(time\), tokens not recorded$"
    closed_has "^    now: $label, for \(time\)$"
  done
  hc_calls | grep -qx 'ls --json --label ocnus.space=demo' ||
    fail "never asked herdr-core for the space's terminals: $(hc_calls)"
  ! hc_calls | grep -Eq '(^| )ty( |$)' || fail "asked hc about another space's terminal: $(hc_calls)"
  # Stopped, or working, as in log_shows_an_agent_that_stopped.
  core_terminals ABC-122:t1
  for state in done idle; do
    hc_term t1 "$state"
    open_then_closed ABC-122:t1
    j_is .agent.state stopped; j_is .agent.tab ABC-122; j_is .agent.label 'agent stopped without handing off'
    closed_has '^ABC-122 +agent stopped without handing off +for \(time\), tokens not recorded$'
  done
  hc_term t1 working
  open_then_closed ABC-122:t1
  j_is .agent null; j_is 'has("agent")' true
  closed_has '^ABC-122 +define done, then plan +for \(time\), tokens not recorded$'
  put 2026-01-01T10:02:00Z plan needs-human
  put 2026-01-01T10:04:00Z plan answered '' approve
  hc_term t1 done
  open_then_closed ABC-122:t1
  j_is .agent.state stopped
  # Not running, as in log_shows_an_agent_that_is_not_running: no terminal
  # in the card's tab, then its own shell in the foreground with no status.
  core_terminals 1:t5
  open_then_closed 1:t5
  j_is .agent.state 'not running'; j_is .agent.tab null
  closed_has '^ABC-122 +agent not running +for \(time\), tokens not recorded$'
  closed_has '^    now: agent not running, for \(time\)$'
  core_terminals ABC-122:t1
  hc_term t1 none '' shell
  open_then_closed ABC-122:t1
  j_is .agent.state 'not running'; j_is .agent.tab ABC-122
  # A program other than its shell that reports nothing is not known.
  hc_term t1 none
  open_then_closed ABC-122:t1
  j_is .agent null
  # Once the work has started, it is the task's tab, and the write-up
  # phase's is not looked at.
  put 2026-01-01T10:05:00Z breakdown done start
  put 2026-01-01T11:00:00Z start done build
  core_terminals ABC-122:t1 abc-122-fix-it:t2
  hc_term t1 working
  hc_term t2 done
  open_then_closed ABC-122:t1 abc-122-fix-it:t2
  j_is .agent.state stopped; j_is .agent.tab abc-122-fix-it
  core_terminals ABC-122:t1
  hc_term t1 working
  open_then_closed ABC-122:t1
  j_is .agent.state 'not running'; j_is .agent.tab null
  ! hc_calls | grep -Eq '(^| )ty( |$)' || fail "asked hc about another space's terminal: $(hc_calls)"
}

# While the Herdr app is open, its tabs in the space are read as well, so an
# agent in a tab whose terminals have no labels, as one opened before
# ocnus labelled them, is still seen. An unlabelled terminal in the same
# tab as a labelled one counts too, and a terminal both list counts once.
log_reads_an_unlabelled_tab_while_the_app_is_open() {
  planning
  stub_core
  herdr_tabs ABC-122:t1
  hc_term t1 blocked permission
  out=$("$E" task log demo) || fail "task log exited non-zero"
  log_has '^ABC-122 +agent waiting on a permission prompt +for 2m [0-5][0-9]s, tokens not recorded$'
  out=$("$E" task log demo ABC-122) || fail "task log for the card exited non-zero"
  printf '%s\n' "$out" | tail -n 1 | grep -Eq '^    now: agent waiting on a permission prompt, for 2m [0-5][0-9]s$' ||
    fail "the card's log does not end with what its agent is doing: $out"
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
  j_is .agent.state blocked; j_is .agent.kind permission; j_is .agent.tab ABC-122
  hc_term t1 done
  out=$("$E" task log demo ABC-122 --json); j_is .agent.state stopped; j_is .agent.tab ABC-122
  # The task's tab: the agent's terminal is labelled, and a second one,
  # opened beside it in the app, is not.
  put 2026-01-01T10:05:00Z breakdown done start
  put 2026-01-01T11:00:00Z start done build
  core_terminals abc-122-fix-it:t2
  hc_term t2 done
  herdr_tabs abc-122-fix-it:t2,t3
  hc_term t3 blocked question
  rm -f "$TMP/hc-calls.log"
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
  j_is .agent.state blocked; j_is .agent.kind question; j_is .agent.tab abc-122-fix-it
  # t2 is asked about once for its tab's name, and once for what it is doing.
  [ "$(hc_calls | grep -cx 'get t2 --json')" -le 2 ] || fail "t2 counted more than once in its tab: $(hc_calls)"
  [ "$(hc_calls | grep -cx 'get t3 --json')" = 1 ] || fail "t3 was not asked about once: $(hc_calls)"
  hc_term t3 working
  out=$("$E" task log demo ABC-122 --json); j_is .agent null
}

# What Herdr says is read for each run and never stored: the store's rows,
# and how long each step took, are the same with it as without it.
log_stores_none_of_the_agent_state() {
  planning
  put 2026-01-01T10:02:00Z plan needs-human
  put 2026-01-01T10:04:00Z plan answered '' approve
  local rows times sum
  rows=$(q 'select * from handoffs order by id')
  sum=$(cksum < "$(STORE)")
  times=$("$E" task log demo ABC-122 --json | jq -c '[.steps[] | {took, seconds, short}]')
  stub_hc_status
  herdr_tabs ABC-122:t1
  hc_term t1 blocked question
  "$E" task log demo >/dev/null || fail "task log exited non-zero"
  "$E" task log demo --json >/dev/null || fail "task log --json exited non-zero"
  "$E" task log demo ABC-122 >/dev/null || fail "task log for the card exited non-zero"
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json for the card exited non-zero"
  j_is .agent.state blocked
  local now
  now=$(printf '%s' "$out" | jq -c '[.steps[] | {took, seconds, short}]')
  [ "$now" = "$times" ] || fail "the steps' times changed: $times became $now"
  [ "$(q 'select * from handoffs order by id')" = "$rows" ] || fail "the store's rows changed"
  [ "$(cksum < "$(STORE)")" = "$sum" ] || fail "the store changed"
  [ -z "$(q "select name from sqlite_master where name != 'handoffs'")" ] || fail "a table was added to the store"
}

# --- a card's pull requests while they wait on the human --------------------

API7=https://github.com/acme/api/pull/7
WEB8=https://github.com/acme/web/pull/8

# ABC-122's pull requests wait on the human: its latest hand-off is the pr
# step's question. herdr-core is running, and the task's tab is closed. What
# ocnus's watch saw is for each case to write, with merges_alive and
# merges_file.
pr_waits() {
  demo; make_store
  put 2026-01-01T11:00:00Z start done build
  put 2026-01-01T11:20:00Z build done review
  put 2026-01-01T11:25:00Z review done pr
  put 2026-01-01T11:26:30Z pr needs-human
  stub_core
}
# The tab of ABC-122's task, abc-122-fix-it, with t1 in it, as hc_term takes
# it: idle, or shell for its own shell in the foreground. closed closes it.
pr_tab() {
  rm -f "$TMP/hc-ls.json" "$TMP/hc-get-t1.json"
  [ "$1" = closed ] && return 0
  core_terminals abc-122-fix-it:t1
  case $1 in
    shell) hc_term t1 none '' shell ;;
    *) hc_term t1 "$@" ;;
  esac
}
# Read one value out of $out, and fail unless it is $3. $1 says what the
# case is.
pr_is() { [ "$(j "$2")" = "$3" ] || fail "$1: $2 is '$(j "$2")', not '$3'"; }

# Fail unless the log says of ABC-122's agent the label $2, with the state
# $1: in place of where the card stands in the list, in the list's JSON and
# the card's, and on the last line of the card's own log, after now:. The
# card's own state is still that it waits on the human. $3 says what the
# case is. The card's JSON is left in $out.
says_of_pr() {
  local state=$1 label=$2 what=$3 got
  got=$("$E" task log demo | sed -n 's/^ABC-122  *//p' | sed -E 's/ +for [0-9][0-9dhms ]*(, .*)?$//')
  [ "$got" = "$label" ] || fail "$what: the list says '$got', not '$label'"
  got=$("$E" task log demo ABC-122 | tail -n 1 | sed -E 's/, for [0-9][0-9dhms ]*$//')
  [ "$got" = "    now: $label" ] || fail "$what: the card's log ends with '$got', not now: and '$label'"
  out=$("$E" task log demo --json) || fail "$what: task log --json exited non-zero"
  pr_is "$what" "$CARD | .agent.state" "$state"
  pr_is "$what" "$CARD | .agent.label" "$label"
  pr_is "$what" "$CARD | .state" 'waiting on the human'
  out=$("$E" task log demo ABC-122 --json) || fail "$what: task log --json for the card exited non-zero"
  pr_is "$what" .agent.state "$state"
  pr_is "$what" .agent.label "$label"
  pr_is "$what" .agent.kind "$([ "$state" = blocked ] && echo permission || echo null)"
}
# Fail unless ABC-122 shows as it does with no agent state: waiting on the
# human in the list, its agent null in the JSON, and no now: line. $1 says
# what the case is.
pr_as_today() {
  local got
  got=$("$E" task log demo | grep '^ABC-122 ')
  printf '%s\n' "$got" | grep -Eq '^ABC-122 +waiting on the human +for ' ||
    fail "$1: the list does not show the card as waiting on the human: $got"
  got=$("$E" task log demo ABC-122)
  case $got in *'now:'*) fail "$1: the card's log says what its agent is doing: $got" ;; esac
  out=$("$E" task log demo ABC-122 --json) || fail "$1: task log --json exited non-zero"
  pr_is "$1" .agent null
}

# A pull request in conflict with its default branch, or closed without
# merging, while the card has no agent running to wake, since its tab is
# closed or its own shell is back in the foreground: the log names the pull
# request and says that no agent is running, and the JSON gives its URL. An
# agent idle in the tab is the watch's to wake, so it shows as today. Before
# this change, each showed only that the card waits on the human.
log_names_a_pull_request_with_no_agent_to_wake() {
  pr_waits
  merges_alive 10
  local tab tb
  for tab in closed shell; do
    pr_tab "$tab"
    tb=null
    [ "$tab" = closed ] || tb=abc-122-fix-it
    merges_file demo ABC-122 10 "conflict $API7"
    says_of_pr conflict 'acme/api#7 in conflict, no agent running' "tab $tab, in conflict"
    pr_is "tab $tab, in conflict" '.agent.pulls | join(" ")' "$API7"
    pr_is "tab $tab, in conflict" .agent.tab "$tb"
    merges_file demo ABC-122 10 "closed $API7 $WEB8"
    says_of_pr closed 'acme/api#7, acme/web#8 closed without merging, no agent running' "tab $tab, closed"
    pr_is "tab $tab, closed" '.agent.pulls | join(" ")' "$API7 $WEB8"
    out=$("$E" task log demo --json)
    pr_is "tab $tab, closed" "$CARD | .agent.pulls | length" 2
  done
  # With the Herdr app closed too.
  touch "$TMP/herdr-closed"
  says_of_pr closed 'acme/api#7, acme/web#8 closed without merging, no agent running' 'the app closed'
  pr_tab idle
  merges_file demo ABC-122 10 "conflict $API7"
  pr_as_today 'an idle agent, in conflict'
}

# While ABC-122's pull requests wait on the human, and ocnus's watch
# cannot watch them, the log says that nothing is watching
# them, and why: ocnus's watch is not running, gh could not ask GitHub,
# herdr-core is not running, or hc is not installed. That holds with the
# task's tab closed, and with the agent idle in it. Before this change, each
# showed only that the card waits on the human.
log_says_when_nothing_watches_the_pull_requests() {
  pr_waits
  local tab what
  for tab in closed idle; do
    rm -rf "$HOME/.config/ocnus/merges" "$TMP/core-stopped"
    pr_tab "$tab"
    what="tab $tab"
    says_of_pr unwatched "nothing watching its pull requests: ocnus's watch not running" "$what, no watch has run"
    pr_is "$what" '.agent.pulls | length' 0
    merges_alive 600
    merges_file demo ABC-122 600 open
    says_of_pr unwatched "nothing watching its pull requests: ocnus's watch not running" "$what, the watch stopped"
    merges_alive 10
    merges_file demo ABC-122 10 'failed api: HTTP 401: Bad credentials (https://api.github.com/graphql)'
    says_of_pr unwatched 'nothing watching its pull requests: api: HTTP 401: Bad credentials (https://api.github.com/graphql)' \
      "$what, gh refused"
    merges_file demo ABC-122 10 "conflict $API7"
    : > "$TMP/core-stopped"
    says_of_pr unwatched 'nothing watching its pull requests: herdr-core not running' "$what, herdr-core stopped"
  done
  rm -f "$TMP/bin/hc"
  says_of_pr unwatched "nothing watching its pull requests: Herdr's hc not installed" 'no hc'
  pr_is 'no hc' .agent.tab null
}

# While ocnus's watch watches the card and saw no pull request closed or
# in conflict, the card shows as today, unless its agent is blocked or hit an
# error. A process that runs `ocnus task watch` for the card, as one
# started before this change may, changes nothing: what ocnus's watch
# saw is said. So does a card that waits on the human at another step, and,
# with no jq, a card nothing watches.
log_shows_a_watched_pull_request_as_today() {
  pr_waits
  merges_alive 10
  local what
  for what in open merged none; do
    merges_file demo ABC-122 10 "$what"
    pr_as_today "the watch saw $what"
  done
  rm -f "$HOME/.config/ocnus/merges/demo/ABC-122"
  pr_as_today 'the watch has not seen the card yet'
  merges_file demo ABC-122 600 "conflict $API7"
  pr_as_today 'the watch saw a conflict long ago'
  # A task watch in ps: what ocnus's watch saw is said all the same.
  merges_file demo ABC-122 10 "conflict $API7"
  stub_ps 'sleep 60' '/bin/bash /Users/a/.local/bin/ocnus task watch demo abc-122'
  says_of_pr conflict 'acme/api#7 in conflict, no agent running' 'a task watch in ps, in conflict'
  : > "$TMP/core-stopped"
  says_of_pr unwatched 'nothing watching its pull requests: herdr-core not running' 'a task watch in ps, herdr-core stopped'
  rm "$TMP/core-stopped"
  stub_ps 'sleep 60'
  # Blocked or hit an error shows first.
  pr_tab blocked permission
  says_of_pr blocked 'agent waiting on a permission prompt' 'blocked, in conflict'
  merges_alive 600
  says_of_pr blocked 'agent waiting on a permission prompt' 'blocked, no watch'
  pr_tab error
  says_of_pr error 'agent hit an error' 'an error, no watch'
  pr_tab closed
  # Waiting on the human at another step.
  put 2026-01-01T11:40:00Z pr answered '' 'a change'
  put 2026-01-01T11:45:00Z build needs-human
  pr_as_today 'build waiting on the human, no watch'
  merges_alive 10
  pr_as_today 'build waiting on the human, in conflict'
  # No jq: nothing is said.
  put 2026-01-01T11:50:00Z build answered '' yes
  put 2026-01-01T11:55:00Z pr needs-human
  merges_alive 600
  local list log json
  hide_cmd jq
  list=$("$E" task log demo)
  log=$("$E" task log demo ABC-122)
  json=$("$E" task log demo ABC-122 --json)
  export PATH=$TMP/bin:/usr/bin:/bin
  printf '%s\n' "$list" | grep -Eq '^ABC-122 +waiting on the human +for ' ||
    fail "with no jq, the list does not show the card as waiting on the human: $list"
  case $log in *'now:'*) fail "with no jq, the card's log says what its agent is doing: $log" ;; esac
  out=$json; pr_is 'no jq' .agent null
}

# --- what a card's agents used ----------------------------------------------

# Each agent's status line runs `usage record` with its card's words
# (reading, in helpers.sh), which adds what the session's transcript says the
# model turns used to the cost file, and `task log` reads it back beside each
# row. The cases put the hand-offs in at set times on the first of January,
# write each turn into a transcript at a time between them (turn_line), and
# say when each session was first read (first_read).

# The JSON in $out must pass the jq test $1, or the case fails with $2 and
# the part of the JSON at the jq path $3.
j_holds() { jq -e "$1" <<< "$out" >/dev/null 2>&1 || fail "$2: $(jq -c "${3:-.}" <<< "$out" 2>&1)"; }

# ABC-122's write-up, begun at ten: the row `task new` records, and the
# write-up agent's session s1, on the subscription or on the account $1,
# first read five seconds later, before its first turn.
written_up() {
  demo; make_store
  put 2026-01-01T10:00:00Z new done define
  reading ABC-122 write-up "${1:-subscription}" s1 0
  first_read s1 2026-01-01T10:00:05Z
}

# What a card's agents used in all: the tokens, as one total and as input,
# output, cache read and cache write, the share of what went in that was read
# from the cache, and the cost at API prices as Claude Code reported it, in
# the card's JSON and in words. A message written as three lines is one turn,
# and the turns of a subagent the agent started are counted. One call gives
# the totals of every card of the space.
log_gives_what_a_cards_agents_used() {
  written_up
  local t
  t=$(transcript s1)
  turn_line "$t" msg_a 2026-01-01T10:01:00Z 10 2000 300000 20000
  turn_line "$t" msg_a 2026-01-01T10:01:01Z 10 2000 300000 20000
  turn_line "$t" msg_a 2026-01-01T10:01:02Z 10 2000 300000 20000
  turn_line "$t" msg_b 2026-01-01T10:02:00Z 20 3000 320000 10000
  turn_line "$(subagent s1 x1)" msg_c 2026-01-01T10:02:30Z 5 500 0 13000
  turn_line "$(subagent s1 x1)" msg_d 2026-01-01T10:02:40Z 5 1500 13000 2000
  reading ABC-122 write-up subscription s1 1.091234
  put 2026-01-01T10:05:00Z define done plan
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
  j_holds '.spent.tokens == {total: 685040, input: 40, output: 7000, cache_read: 633000, cache_write: 45000,
    cache_share: 0.9336, short: "685k", text: "678k in (93% from cache), 7k out"}' \
    "the card's tokens are not those of its four turns, the subagent's two among them, each counted once" .spent.tokens
  j_holds '.spent.cost == {usd: 1.091234, spent: 0, kind: "api-prices", text: "≈$1.09 at API prices"}' \
    "the card's cost is not the one Claude Code reported for the session" .spent.cost
  j_is .spent.partial false
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero"
  log_has '^    in all: 678k in \(93% from cache\), 7k out, ≈\$1\.09 at API prices$'
  # Another card, whose build agent has used a little, and both in one call.
  put_for ABC-123 2026-01-01T09:00:00Z start done build
  reading ABC-123 build subscription s2 0
  first_read s2 2026-01-01T09:00:05Z
  turn_line "$(transcript s2)" msg_e 2026-01-01T09:10:00Z 100 900 0 1000
  reading ABC-123 build subscription s2 0.05
  out=$("$E" task log demo --json) || fail "task log --json with no card exited non-zero"
  j_holds '[.cards[] | select(.card == "ABC-122") | [.tokens.total, .tokens.short, .cost.text, .partial]]
    == [[685040, "685k", "≈$1.09 at API prices", false]]' "the list's JSON does not give ABC-122's total" .cards
  j_holds '[.cards[] | select(.card == "ABC-123") | [.tokens.total, .tokens.cache_share, .cost.usd, .cost.kind, .partial]]
    == [[2000, 0, 0.05, "api-prices", false]]' "the list's JSON does not give ABC-123's total" .cards
  out=$("$E" task log demo) || fail "task log with no card exited non-zero"
  log_has '^ABC-122 +define done, then plan +for [0-9]+d [0-9]{2}h, 685k tokens, ≈\$1\.09 at API prices$'
  log_has '^ABC-123 +started +for [0-9]+d [0-9]{2}h, 2k tokens, ≈\$0\.05 at API prices$'
}

# Each step's figures are those of the turns between the row before it and
# its own, so they show on the row recorded next, and the rows' figures and
# those of the step the card is in add up to the card's, in tokens and in
# millionths of a dollar. A step with no turn in it shows 0, as the start row
# does when the write-up agent said nothing more once the card was approved.
# A turn of the write-up agent after `task start` recorded its row counts on
# that row, not on the build.
log_gives_each_steps_figures() {
  written_up
  local w b i
  w=$(transcript s1) b=$(transcript s2)
  turn_line "$w" msg_w1 2026-01-01T10:01:00Z 10 100 1000 500
  reading ABC-122 write-up subscription s1 0.10
  put 2026-01-01T10:05:00Z define done plan
  turn_line "$w" msg_w2 2026-01-01T10:06:00Z 20 200 2000 0
  reading ABC-122 write-up subscription s1 0.25
  put 2026-01-01T10:10:00Z plan done breakdown
  turn_line "$w" msg_w3 2026-01-01T10:11:00Z 30 300 3000 0
  reading ABC-122 write-up subscription s1 0.40
  put 2026-01-01T10:12:00Z breakdown needs-human
  put 2026-01-01T10:20:00Z breakdown answered '' approve
  turn_line "$w" msg_w4 2026-01-01T10:20:30Z 40 400 4000 0
  reading ABC-122 write-up subscription s1 0.45
  put 2026-01-01T10:21:00Z breakdown done start
  put 2026-01-01T10:21:30Z start done build
  reading ABC-122 build subscription s2 0
  first_read s2 2026-01-01T10:21:35Z
  turn_line "$b" msg_b1 2026-01-01T10:30:00Z 60 600 6000 0
  reading ABC-122 build subscription s2 0.50
  put 2026-01-01T10:40:00Z build done review
  turn_line "$b" msg_b2 2026-01-01T10:41:00Z 70 700 7000 0
  reading ABC-122 build subscription s2 0.80
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
  j_holds '[.steps[] | .step + " " + .status] == ["new done", "define done", "plan done", "breakdown needs-human",
    "breakdown answered", "breakdown done", "start done", "build done"]' "the rows are not the eight put in" '[.steps[] | .step + " " + .status]'
  j_holds '[.steps[].tokens.total] == [0, 1610, 2220, 3330, 0, 4440, 0, 6660]' \
    "each turn's tokens are not on the row recorded next" '[.steps[].tokens.total]'
  j_holds '[.steps[].cost.usd] == [0, 0.1, 0.15, 0.15, 0, 0.05, 0, 0.5]' \
    "each reading's cost is not on the row recorded next" '[.steps[].cost.usd]'
  j_holds '.steps[1].tokens == {total: 1610, input: 10, output: 100, cache_read: 1000, cache_write: 500,
    cache_share: 0.6623, short: "2k", text: "2k in (66% from cache), 100 out"}' "the define row's tokens" '.steps[1].tokens'
  # The start row, with no turn before it, shows 0, not null.
  j_holds '.steps[6].step == "start" and .steps[6].tokens.total == 0 and .steps[6].tokens.text == "0 in (0% from cache), 0 out"
    and .steps[6].cost == {usd: 0, spent: 0, kind: "api-prices", text: "≈$0.00 at API prices"}' \
    "the start row does not show 0" '.steps[6]'
  j_holds '.current.step == "review" and .current.tokens.total == 7770 and .current.cost.usd == 0.3' \
    "the step the card is in does not show the turn since the latest row" .current
  # The rows and the step the card is in add up to the card's.
  j_holds '([.steps[].tokens, .current.tokens]) as $all | .spent.tokens as $sum
    | [("total", "input", "output", "cache_read", "cache_write") as $k | ($all | map(.[$k]) | add) == $sum[$k]] | all' \
    "the steps' tokens do not add up to the card's" '[.spent.tokens, [.steps[].tokens.total], .current.tokens.total]'
  j_holds '.spent.tokens.total == 26030 and ([.steps[].cost.usd, .current.cost.usd] | map(. * 1000000 | round) | add)
    == (.spent.cost.usd * 1000000 | round) and (.spent.cost.usd * 1000000 | round) == 1250000' \
    "the steps' costs do not add up to the card's, in millionths of a dollar" '[.spent.cost, [.steps[].cost.usd], .current.cost.usd]'
  j_is .spent.partial false
  # In words: a line under each row, then the step the card is in, then the card.
  local json=$out
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero"
  [ "$(printf '%s\n' "$out" | grep -c '^    tokens: ')" = 8 ] || fail "not one tokens line under each of the eight rows: $out"
  for i in 1 5 6 7; do
    printf '%s\n' "$out" | grep -qxF "    tokens: $(jq -r ".steps[$i].tokens.text + \", \" + .steps[$i].cost.text" <<< "$json")" ||
      fail "the log does not give row $i's figures as its JSON words them: $out"
  done
  log_has '^    tokens: 2k in \(66% from cache\), 100 out, ≈\$0\.10 at API prices$'
  log_has '^    so far in review: 7k in \(99% from cache\), 700 out, ≈\$0\.30 at API prices$'
  log_has '^    in all: 24k in \(97% from cache\), 2k out, ≈\$1\.25 at API prices$'
  case $out in *'not the whole card'* | *'not recorded'*) fail "says something is not recorded, though every step is: $out" ;; esac
  # The write-up agent says one thing more, after `task start` recorded its row.
  turn_line "$w" msg_w5 2026-01-01T10:22:00Z 50 500 5000 0
  reading ABC-122 write-up subscription s1 0.47
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
  j_holds '.steps[6].tokens.total == 5550 and .steps[6].cost.usd == 0.02 and .steps[7].tokens.total == 6660
    and .current.tokens.total == 7770 and .spent.tokens.total == 31580' \
    "the write-up agent's turn after the start row is not on that row" '[.steps[6].tokens, .steps[7].tokens.total, .current.tokens.total]'
}

# The figures do not wait for a step to end: a turn with no hand-off after it
# shows at once, in the step the card is in and in the card's total. They are
# still given once the merge is recorded, when no step is under way and what
# the agent said after it is on the merge's row, and once Claude Code no
# longer keeps the transcripts.
log_gives_the_figures_as_the_agent_works_and_keeps_them() {
  demo; make_store
  put 2026-01-01T10:00:00Z start done build
  reading ABC-122 build subscription s2 0
  first_read s2 2026-01-01T10:00:05Z
  local b before
  b=$(transcript s2)
  turn_line "$b" msg_b1 2026-01-01T10:01:00Z 10 100 1000 500
  reading ABC-122 build subscription s2 0.20
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
  j_holds '.current == {step: "build", tokens: .spent.tokens, cost: .spent.cost} and .spent.tokens.total == 1610
    and .spent.cost.usd == 0.2 and .spent.partial == false and .steps[0].tokens.total == 0' \
    "a turn with no hand-off after it does not show at once" '[.current, .spent]'
  out=$("$E" task log demo --json) || fail "task log --json with no card exited non-zero"
  j_holds '[.cards[] | select(.card == "ABC-122") | [.tokens.total, .cost.usd]] == [[1610, 0.2]]' "the list does not show it at once" .cards
  turn_line "$(subagent s2 x1)" msg_b2 2026-01-01T10:02:00Z 20 200 2000 0
  reading ABC-122 build subscription s2 0.30
  put 2026-01-01T10:10:00Z build done review
  put 2026-01-01T10:15:00Z review done pr
  put 2026-01-01T10:16:00Z pr needs-human
  put 2026-01-01T10:30:00Z pr answered '' merged
  put 2026-01-01T10:30:10Z pr done merged
  # What the agent says once its merge is recorded counts on the merge's row.
  turn_line "$b" msg_b3 2026-01-01T10:31:00Z 30 300 3000 0
  reading ABC-122 build subscription s2 0.35
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
  j_is .state merged; j_is .current null
  j_holds '[.steps[].tokens.total] == [0, 3830, 0, 0, 0, 3330] and .spent.tokens.total == 7160
    and (.spent.cost.usd * 1000000 | round) == 350000 and .spent.partial == false' \
    "a merged card does not give its figures, with what was said after the merge on the merge's row" '[[.steps[].tokens.total], .spent]'
  before=$(jq -cS '[(.steps | map([.tokens, .cost])), .current, .spent]' <<< "$out")
  # Claude Code no longer keeps the transcripts, and the agent is read once more.
  rm -rf "$TMP/claude"
  reading ABC-122 build subscription s2 0.35
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero with the transcripts gone"
  [ "$(jq -cS '[(.steps | map([.tokens, .cost])), .current, .spent]' <<< "$out")" = "$before" ] ||
    fail "the figures changed once the transcripts were gone: $before became $(jq -cS '[(.steps | map([.tokens, .cost])), .current, .spent]' <<< "$out")"
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero"
  log_has '^    in all: 7k in \(91% from cache\), 600 out, ≈\$0\.35 at API prices$'
  case $out in *'so far in'*) fail "names a step under way on a merged card: $out" ;; esac
  out=$("$E" task log demo) || fail "task log with no card exited non-zero"
  log_has '^ABC-122 +merged +for [0-9]+d [0-9]{2}h, 7k tokens, ≈\$0\.35 at API prices$'
}

# Each cost says which it is, by the account its agent ran on: what the work
# would cost at API prices, on the subscription, or spend, on an API key. A
# card whose write-up ran on the subscription and whose build ran on a key
# has both, and so has a step whose session was continued on the other
# account. A step that used nothing says what its card's other steps say,
# and at API prices when they say both. `ocnus billing` changes none of it.
log_says_which_cost_each_is() {
  written_up
  turn_line "$(transcript s1)" msg_w1 2026-01-01T10:01:00Z 10 100 1000 500
  reading ABC-122 write-up subscription s1 1.09
  put 2026-01-01T10:05:00Z define done plan
  put 2026-01-01T10:06:00Z breakdown done start
  put 2026-01-01T10:07:00Z start done build
  reading ABC-122 build api s2 0
  first_read s2 2026-01-01T10:07:05Z
  local b before
  b=$(transcript s2)
  turn_line "$b" msg_b1 2026-01-01T10:08:00Z 10 100 1000 0
  reading ABC-122 build api s2 0.40
  put 2026-01-01T10:10:00Z build done review
  # Its session goes on, first on the key and then on the subscription.
  turn_line "$b" msg_b2 2026-01-01T10:11:00Z 10 100 1000 0
  reading ABC-122 build api s2 0.50
  turn_line "$b" msg_b3 2026-01-01T10:12:00Z 10 100 1000 0
  reading ABC-122 build subscription s2 0.75
  put 2026-01-01T10:15:00Z review done pr
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero"
  j_holds '[.steps[] | .step + " " + .cost.kind] == ["new api-prices", "define api-prices", "breakdown api-prices",
    "start api-prices", "build spend", "review both"]' "each row does not say which cost it is" '[.steps[] | .step + " " + .cost.kind]'
  j_holds '.steps[1].cost == {usd: 1.09, spent: 0, kind: "api-prices", text: "≈$1.09 at API prices"}' "the define row's cost" '.steps[1].cost'
  j_holds '.steps[4].cost == {usd: 0.4, spent: 0.4, kind: "spend", text: "$0.40 spent on the API key"}' "the build row's cost" '.steps[4].cost'
  j_holds '.steps[5].cost == {usd: 0.35, spent: 0.1, kind: "both", text: "≈$0.35 at API prices, $0.10 of it spent on the API key"}' \
    "the review row's cost" '.steps[5].cost'
  j_holds '.spent.cost == {usd: 1.84, spent: 0.5, kind: "both", text: "≈$1.84 at API prices, $0.50 of it spent on the API key"}' \
    "the card's cost" .spent.cost
  before=$out
  out=$("$E" task log demo ABC-122) || fail "task log exited non-zero"
  log_has '^    tokens: 2k in \(66% from cache\), 100 out, ≈\$1\.09 at API prices$'
  log_has '^    tokens: 1k in \(99% from cache\), 100 out, \$0\.40 spent on the API key$'
  log_has '^    in all: .*, ≈\$1\.84 at API prices, \$0\.50 of it spent on the API key$'
  "$E" billing api >/dev/null || fail "billing api exited non-zero"
  out=$("$E" task log demo ABC-122 --json) || fail "task log --json exited non-zero with billing on api"
  [ "$out" = "$before" ] || fail "switching billing changed what the card's log gives: $before became $out"
  # A card whose agents all ran on a key: a step that used nothing says spend too.
  put_for ABC-123 2026-01-01T09:00:00Z start done build
  reading ABC-123 build api s3 0
  first_read s3 2026-01-01T09:00:05Z
  turn_line "$(transcript s3)" msg_k1 2026-01-01T09:10:00Z 100 900 0 1000
  reading ABC-123 build api s3 0.05
  out=$("$E" task log demo ABC-123 --json) || fail "task log --json exited non-zero"
  j_holds '.steps[0].cost == {usd: 0, spent: 0, kind: "spend", text: "$0.00 spent on the API key"}
    and .spent.cost == {usd: 0.05, spent: 0.05, kind: "spend", text: "$0.05 spent on the API key"}' \
    "a card whose agents ran on a key alone does not say spend" '[.steps[0].cost, .spent.cost]'
}

# Fail unless ABC-122, with its two rows and no session recorded, shows as
# not recorded: null figures on every row, for the step it is in and for the
# card, in its JSON and the list's, and said once in words. $1 says what the
# case is.
nothing_recorded() {
  out=$("$E" task log demo ABC-122 --json) || fail "$1: task log --json exited non-zero"
  j_holds '(.steps | length) == 2 and ([.steps[] | .tokens, .cost] | all(. == null))
    and ([.steps[] | has("tokens") and has("cost")] | all)' "$1: a row has figures" '[.steps[] | [.tokens, .cost]]'
  j_holds '.current == {step: "plan", tokens: null, cost: null} and .spent == null and has("spent")' \
    "$1: the card has figures" '[.current, .spent]'
  out=$("$E" task log demo ABC-122) || fail "$1: task log exited non-zero"
  [ "$(printf '%s\n' "$out" | grep -c 'tokens')" = 1 ] || fail "$1: the log does not speak of tokens once: $out"
  log_has '^    tokens: not recorded for this card$'
  case $out in *'in all'* | *'so far in'* | *' 0 in '*) fail "$1: the log gives a total for a card with none: $out" ;; esac
  out=$("$E" task log demo --json) || fail "$1: task log --json with no card exited non-zero"
  j_holds '[.cards[] | select(.card == "ABC-122") | [.tokens, .cost, .partial]] == [[null, null, true]]' \
    "$1: the list's JSON gives the card figures" .cards
  out=$("$E" task log demo) || fail "$1: task log with no card exited non-zero"
  log_has '^ABC-122 +define done, then plan +for [0-9]+d [0-9]{2}h, tokens not recorded$'
}

# A step or a card with no figures shows as not recorded, never as 0: a card
# whose agents ran before any session was recorded, with or without a cost
# file, and the write-up rows of a card whose build agent's session alone
# was recorded, whose total says it is not the whole card's.
log_says_when_figures_are_not_recorded() {
  demo; make_store
  put 2026-01-01T10:00:00Z new done define
  put 2026-01-01T10:05:00Z define done plan
  nothing_recorded 'no cost file'
  [ ! -e "$(cost_file)" ] || fail "reading the log made a cost file"
  # The build agent of another card is recorded, from its start on.
  put_for ABC-123 2026-01-01T09:00:00Z new done define
  put_for ABC-123 2026-01-01T09:05:00Z define done plan
  put_for ABC-123 2026-01-01T09:10:00Z plan done breakdown
  put_for ABC-123 2026-01-01T09:15:00Z breakdown done start
  put_for ABC-123 2026-01-01T09:20:00Z start done build
  reading ABC-123 build subscription s2 0
  first_read s2 2026-01-01T09:20:05Z
  turn_line "$(transcript s2)" msg_b1 2026-01-01T09:25:00Z 10 100 1000 500
  reading ABC-123 build subscription s2 0.20
  put_for ABC-123 2026-01-01T09:30:00Z build done review
  nothing_recorded "a cost file with another card's session alone"
  out=$("$E" task log demo ABC-123 --json) || fail "task log --json exited non-zero"
  j_holds '[.steps[] | .step + " " + (.tokens.total | tostring)] == ["new null", "define null", "plan null", "breakdown null",
    "start 0", "build 1610"]' "the write-up rows are not the only ones without figures" '[.steps[] | .step + " " + (.tokens.total | tostring)]'
  j_holds '[.steps[:4][] | .cost] == [null, null, null, null] and .current.tokens.total == 0
    and .spent.partial == true and .spent.tokens.total == 1610 and .spent.cost.usd == 0.2' \
    "the card's total is not the build's alone, marked as part of the card" '[.current, .spent]'
  out=$("$E" task log demo ABC-123) || fail "task log exited non-zero"
  [ "$(printf '%s\n' "$out" | grep -cx '    tokens: not recorded')" = 4 ] || fail "not four rows shown as not recorded: $out"
  log_has '^    in all: 2k in \(66% from cache\), 100 out, ≈\$0\.20 at API prices, not the whole card: 4 steps not recorded$'
  out=$("$E" task log demo --json) || fail "task log --json with no card exited non-zero"
  j_holds '[.cards[] | select(.card == "ABC-123") | [.tokens.total, .partial]] == [[1610, true]]' "the list's JSON for ABC-123" .cards
  out=$("$E" task log demo) || fail "task log with no card exited non-zero"
  log_has '^ABC-123 +build done, then review +for [0-9]+d [0-9]{2}h, 2k tokens, ≈\$0\.20 at API prices, not the whole card$'
}

COST_CASES="log_gives_what_a_cards_agents_used log_gives_each_steps_figures
  log_gives_the_figures_as_the_agent_works_and_keeps_them log_says_which_cost_each_is
  log_says_when_figures_are_not_recorded"

# --- how many cards are at each step, for the Step counts section -----------

# The counts in the list's JSON in $out, a step to a line: its name, how many
# cards are on it, their marks between brackets, with a comma between, and
# its text.
counts() { printf '%s' "$out" | jq -r '.counts[]? | "\(.step) \(.count) [\(.marks | join(","))] \(.text)"'; }
# What they are with no card on any step.
NO_COUNTS='define 0 [] 0
plan 0 [] 0
breakdown 0 [] 0
start 0 [] 0 held
build 0 [] 0
review 0 [] 0
pr 0 [] 0'
# Read demo's list of cards again, into $out, and fail unless its counts have
# the steps $2 and no other with a card on it: each as `<step> <count>
# [<marks>]`, the marks with a comma between, with `; ` between two steps, in
# the order of the steps, or nothing when no step has a card. The counts must
# also name the seven steps in order, each with its count as its text, and
# start with how many are held. $1 says what the case is.
counts_are() {
  local what=$1 got
  out=$("$E" task log demo --json) || { fail "$what: task log --json exited non-zero: $out"; return; }
  got=$(printf '%s' "$out" |
    jq -r '[.counts[]? | select(.count > 0) | "\(.step) \(.count) [\(.marks | join(","))]"] | join("; ")')
  [ "$got" = "$2" ] || fail "$what: the counts are '$got', not '$2'"
  got=$(printf '%s' "$out" | jq -r '[.counts[]? | .step] | join(" ")')
  [ "$got" = 'define plan breakdown start build review pr' ] || fail "$what: the counts name the steps '$got'"
  printf '%s' "$out" | jq -e '[.counts[]? | .text == (if .step == "start" then "\(.count) held" else "\(.count)" end)] | all' >/dev/null ||
    fail "$what: a step's text is not its count: $(counts)"
}

# The list's JSON counts the cards at each step, for the Step counts section:
# counts names the seven steps in order, each with how many cards are on it,
# a mark for each card and its text. With no store, with only another space's
# cards and with only merged ones, every step has 0 and no marks. A card
# stands on the step that comes next after one that is done, or on the step
# of its question, its answer or its failure, and is counted once: it moves
# from define to pr as its hand-offs are recorded, and is on no step once its
# pull requests have merged. With no Herdr to ask, a step under way is marked
# working, a question needs-human and a failure stuck, and so are pull
# requests nothing can watch. Before this change the list had no counts.
log_counts_the_cards_at_each_step() {
  demo
  out=$("$E" task log demo --json) || fail "task log --json exited non-zero with no store"
  [ "$(counts)" = "$NO_COUNTS" ] || fail "with no store, the counts are: $(counts)"
  j_is '.counts | length' 7; j_is '.cards | length' 0
  "$E" space new other >/dev/null
  printf '%s\n' "$DONE_BLOCK" | "$E" task handoff other ABC-1 >/dev/null
  out=$("$E" task log demo --json) || fail "task log --json exited non-zero"
  [ "$(counts)" = "$NO_COUNTS" ] || fail "with only another space's cards, the counts are: $(counts)"
  put_for ABC-7 2026-01-01T09:00:00Z pr done merged
  out=$("$E" task log demo --json) || fail "task log --json exited non-zero"
  [ "$(counts)" = "$NO_COUNTS" ] || fail "with only a merged card, the counts are: $(counts)"
  j_is '.cards | length' 1
  # One card, from its start to its merge.
  put 2026-01-01T10:00:00Z new done define;         counts_are 'started' 'define 1 [working]'
  put 2026-01-01T10:01:00Z define needs-human;      counts_are 'a question at define' 'define 1 [needs-human]'
  put 2026-01-01T10:02:00Z define answered '' yes;  counts_are 'an answer at define' 'define 1 [working]'
  put 2026-01-01T10:03:00Z define done plan;        counts_are 'define done' 'plan 1 [working]'
  put 2026-01-01T10:04:00Z plan failed;             counts_are 'plan failed' 'plan 1 [stuck]'
  put 2026-01-01T10:05:00Z plan done breakdown;     counts_are 'plan done' 'breakdown 1 [working]'
  put 2026-01-01T10:06:00Z breakdown needs-human;   counts_are 'a question at breakdown' 'breakdown 1 [needs-human]'
  put 2026-01-01T10:07:00Z breakdown answered '' approve
  put 2026-01-01T10:08:00Z breakdown done start;    counts_are 'approved' 'start 1 []'
  put 2026-01-01T10:09:00Z start done build;        counts_are 'the work started' 'build 1 [working]'
  put 2026-01-01T10:10:00Z build done review;       counts_are 'build done' 'review 1 [working]'
  put 2026-01-01T10:11:00Z review done build;       counts_are 'sent back to build' 'build 1 [working]'
  put 2026-01-01T10:12:00Z build needs-human;       counts_are 'a question at build' 'build 1 [needs-human]'
  put 2026-01-01T10:13:00Z build answered '' yes
  put 2026-01-01T10:14:00Z build done review
  put 2026-01-01T10:15:00Z review failed;           counts_are 'review failed' 'review 1 [stuck]'
  put 2026-01-01T10:16:00Z review done pr;          counts_are 'review done' 'pr 1 [working]'
  # With no hc, nothing can watch its pull requests.
  put 2026-01-01T10:17:00Z pr needs-human;          counts_are 'its pull requests open, no hc' 'pr 1 [stuck]'
  put 2026-01-01T10:18:00Z pr answered '' merged;   counts_are 'an answer at pr' 'pr 1 [working]'
  put 2026-01-01T10:19:00Z pr done merged;          counts_are 'merged' ''
  [ "$(counts)" = "$NO_COUNTS" ] || fail "once it has merged, the counts are: $(counts)"
  # The plain list is as it was: it has no counts.
  out=$("$E" task log demo) || fail "task log exited non-zero"
  [ "$(printf '%s\n' "$out" | grep -c '')" = 3 ] || fail "the plain list is not its heading and two cards: $out"
  # A space that does not exist is still refused, in words the section shows.
  out=$("$E" task log nosuch --json 2>&1) && fail "task log --json exited zero for a space that does not exist: $out"
  [ "$out" = "ocnus: there is no ocnus space called 'nosuch'. See: ocnus space ls" ] ||
    fail "did not say there is no such space: $out"
}

# Every card on a step is counted and marked, however many there are: twelve
# cards on the build step give a count of 12, the text 12 and twelve marks,
# so that the section can show the dots that fit and "+N" for the rest beside
# the whole count. A card on another step, a merged one and another space's
# are not among them.
log_counts_every_card_on_a_step() {
  demo; make_store
  q 'delete from handoffs'
  "$E" space new other >/dev/null
  local i twelve=''
  for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
    put_for "ABC-$i" 2026-01-01T10:00:00Z start done build
    twelve=$twelve${twelve:+,}working
  done
  put_for ABC-20 2026-01-01T10:00:00Z build done review
  put_for ABC-21 2026-01-01T10:00:00Z pr done merged
  q "insert into handoffs (at, space, card, step, status, next)
     values ('2026-01-01T10:00:00Z', 'other', 'ABC-30', 'start', 'done', 'build');"
  counts_are 'twelve cards on build' "build 12 [$twelve]; review 1 [working]"
  j_is '.counts[] | select(.step == "build") | .count' 12
  j_is '.counts[] | select(.step == "build") | .text' 12
  j_is '.counts[] | select(.step == "build") | .marks | length' 12
  j_is '.cards | length' 14
}

# A card's mark says how its agent is doing, as the section colours its dot:
# needs-human while its agent is blocked on a prompt in its tab, whatever
# kind; working while its step is under way, and for a program in its tab
# that reports no status; and stuck when the log says its agent hit an
# error, stopped without handing off or is not running. A card waiting on
# the human is needs-human whatever its tab is doing, unless its agent hit
# an error. A step that failed is stuck, unless its agent waits on a prompt.
# The marks of a step come most urgent first, whatever order its cards came
# in: stuck, then needs-human, then working.
log_counts_mark_each_card_by_its_agent() {
  planning
  stub_hc_status
  herdr_tabs ABC-122:t1
  local kind state
  for kind in permission question auth ''; do
    hc_term t1 blocked "$kind"
    counts_are "blocked on ${kind:-a prompt of no kind}" 'plan 1 [needs-human]'
    j_is "$CARD | .agent.state" blocked
  done
  hc_term t1 working; counts_are 'working' 'plan 1 [working]'
  hc_term t1 none;    counts_are 'a program that reports no status' 'plan 1 [working]'
  hc_term t1 error;   counts_are 'hit an error' 'plan 1 [stuck]'
  for state in done idle; do
    hc_term t1 "$state"; counts_are "its turn over, $state" 'plan 1 [stuck]'
  done
  herdr_tabs 1:t5;    counts_are 'its tab closed' 'plan 1 [stuck]'
  j_is "$CARD | .agent.state" 'not running'
  # Waiting on the human.
  put 2026-01-01T10:02:00Z plan needs-human
  counts_are 'a question, its tab closed' 'plan 1 [needs-human]'
  herdr_tabs ABC-122:t1
  hc_term t1 idle;             counts_are 'a question, its agent idle' 'plan 1 [needs-human]'
  hc_term t1 blocked question; counts_are 'a question, its agent blocked' 'plan 1 [needs-human]'
  hc_term t1 error;            counts_are 'a question, its agent hit an error' 'plan 1 [stuck]'
  # A step that failed.
  put 2026-01-01T10:03:00Z plan failed
  hc_term t1 idle;               counts_are 'failed, its agent idle' 'plan 1 [stuck]'
  hc_term t1 blocked permission; counts_are 'failed, its agent blocked' 'plan 1 [needs-human]'
  herdr_tabs 1:t5;               counts_are 'failed, its tab closed' 'plan 1 [stuck]'
  # Four cards on build, the working one first: the most urgent mark is first.
  q 'delete from handoffs'
  put_for ABC-1 2026-01-01T11:00:00Z start done build
  put_for ABC-2 2026-01-01T11:01:00Z build needs-human
  put_for ABC-3 2026-01-01T11:02:00Z start done build
  put_for ABC-4 2026-01-01T11:03:00Z build answered '' yes
  herdr_tabs abc-1-x:t1 abc-4-z:t4
  hc_term t1 working
  hc_term t4 blocked permission
  counts_are 'four cards on build' 'build 4 [stuck,needs-human,needs-human,working]'
  j_is '[.cards[] | .agent.state // "none"] | join(" ")' 'blocked not running none none'
}

# A card whose pull requests wait on the human is marked by what can see
# them, as the log says it: stuck when one is closed without merging or in
# conflict with no agent running to wake, and when nothing is watching them;
# needs-human while ocnus's watch watches them and they are open.
log_counts_mark_a_card_by_its_pull_requests() {
  pr_waits
  q "delete from handoffs where card = 'ABC-1'"
  merges_alive 10
  pr_tab closed
  merges_file demo ABC-122 10 open;                     counts_are 'open' 'pr 1 [needs-human]'
  merges_file demo ABC-122 10 "conflict $API7";         counts_are 'in conflict' 'pr 1 [stuck]'
  j_is "$CARD | .agent.state" conflict
  merges_file demo ABC-122 10 "closed $API7 $WEB8";     counts_are 'closed' 'pr 1 [stuck]'
  merges_file demo ABC-122 10 'failed api: HTTP 401: Bad credentials (https://api.github.com/graphql)'
  counts_are 'GitHub could not be asked' 'pr 1 [stuck]'
  merges_file demo ABC-122 10 open
  merges_alive 600;                                     counts_are 'no watch running' 'pr 1 [stuck]'
  j_is "$CARD | .agent.state" unwatched
  merges_alive 10
  : > "$TMP/core-stopped";                              counts_are 'herdr-core stopped' 'pr 1 [stuck]'
  rm "$TMP/core-stopped"
  # An agent idle in the tab is the watch's to wake for a conflict.
  pr_tab idle
  merges_file demo ABC-122 10 "conflict $API7";         counts_are 'in conflict, its agent idle' 'pr 1 [needs-human]'
}

# A card at the pr step is marked ready, which the section shows green, once
# ocnus's watch says its pull requests are ready to merge: its file says
# ready, from a pass in the last three minutes. It is needs-human while the
# file says open, or is older than that, and stuck once the watch itself has
# stopped. An agent blocked or with an error counts first, and an agent idle
# in the tab changes nothing. A ready card has no agent state: the list, the
# card's own log and their JSON show it as waiting on the human, as before.
# Of several cards at pr, ready comes after needs-human and before working.
log_counts_mark_a_card_ready_to_merge() {
  pr_waits
  q "delete from handoffs where card = 'ABC-1'"
  merges_alive 10
  local tab
  for tab in closed idle shell; do
    pr_tab "$tab"
    merges_file demo ABC-122 10 ready; counts_are "ready, tab $tab" 'pr 1 [ready]'
    j_is "$CARD | .agent" null; j_is "$CARD | has(\"agent\")" true
    j_is "$CARD | .state" 'waiting on the human'
    pr_as_today "ready, tab $tab"
    merges_file demo ABC-122 10 open;  counts_are "open, tab $tab" 'pr 1 [needs-human]'
  done
  pr_tab closed
  merges_file demo ABC-122 600 ready;  counts_are 'ready long ago' 'pr 1 [needs-human]'
  merges_alive 600
  merges_file demo ABC-122 10 ready;   counts_are 'ready, the watch stopped' 'pr 1 [stuck]'
  merges_alive 10
  pr_tab blocked permission;           counts_are 'ready, its agent blocked' 'pr 1 [needs-human]'
  pr_tab error;                        counts_are 'ready, its agent hit an error' 'pr 1 [stuck]'
  # Only a card whose pull requests wait on the human is ready.
  pr_tab closed
  put 2026-01-01T11:40:00Z pr answered '' 'a change'
  put 2026-01-01T11:45:00Z build needs-human
  counts_are 'a question at build, its file ready' 'build 1 [needs-human]'
  put 2026-01-01T11:50:00Z build answered '' yes
  put 2026-01-01T11:55:00Z pr needs-human
  counts_are 'at pr again' 'pr 1 [ready]'
  # Four cards at pr: one in conflict, one open, one ready and one whose
  # agent is still opening its pull requests.
  put_for ABC-2 2026-01-01T12:00:00Z review done pr
  put_for ABC-3 2026-01-01T12:01:00Z pr needs-human
  put_for ABC-4 2026-01-01T12:02:00Z pr needs-human
  core_terminals abc-2-y:t2
  hc_term t2 working
  merges_file demo ABC-3 10 open
  merges_file demo ABC-4 10 "conflict $API7"
  counts_are 'four cards at pr' 'pr 4 [stuck,needs-human,ready,working]'
  # With no jq, no agent is read and no card is ready.
  local json
  hide_cmd jq
  json=$("$E" task log demo --json)
  export PATH=$TMP/bin:/usr/bin:/bin
  out=$json
  [ "$(printf '%s' "$out" | jq -r '.counts[] | select(.step == "pr") | "\(.count) [\(.marks | join(","))]"')" = \
    '4 [needs-human,needs-human,needs-human,working]' ] || fail "with no jq, pr's counts are: $(counts)"
}

# The start row has no marks: it counts the cards that are approved and
# held, their work not yet started. A card whose latest hand-off is
# breakdown done with start next, or setup, its old name, is counted there,
# with the text "1 held", whatever its write-up tab is doing: closed, open
# with its agent's turn over, or blocked on a prompt. Once `task start`
# records its start, the card is on build.
log_counts_the_cards_held_at_start() {
  demo; make_store
  q 'delete from handoffs'
  put 2026-01-01T10:02:34Z plan done breakdown
  put 2026-01-01T10:05:00Z breakdown done start
  counts_are 'approved, with no Herdr' 'start 1 []'
  j_is '.counts[] | select(.step == "start") | .text' '1 held'
  stub_hc_status
  herdr_tabs 1:t5;              counts_are 'its write-up tab closed' 'start 1 []'
  herdr_tabs ABC-122:t1
  hc_term t1 done;              counts_are 'its write-up tab open' 'start 1 []'
  hc_term t1 blocked question;  counts_are 'its write-up agent blocked' 'start 1 []'
  j_is "$CARD | .agent.state" blocked
  j_is '.counts[] | select(.step == "start") | .text' '1 held'
  put_for ABC-5 2026-01-01T10:06:00Z breakdown done setup
  counts_are 'a second card, held under its old name' 'start 2 []'
  j_is '.counts[] | select(.step == "start") | .text' '2 held'
  herdr_tabs abc-122-fix-it:t2
  hc_term t2 working
  put 2026-01-01T11:00:00Z start done build
  counts_are 'once task start has recorded its start' 'start 1 []; build 1 [working]'
  j_is '.counts[] | select(.step == "start") | .text' '1 held'
}

# --- what the card list shows of each card ----------------------------------

# The card list in Herdr draws, for each card, what the list's JSON gives it
# beside where it stands and its agent: stand, the step it stands on;
# running, whether a tab ocnus opened for it is open for the phase still
# going on; word, its status in the list; mark, the word's colour, as the
# counts name their marks; and need, the word's place in the order of need.

# What the card list would show of the card $1, ABC-122 when left out, from
# the list's JSON in $out: where it stands, whether it is running, its word,
# its mark and its need, a space between, and null for what it has none of.
card_shows() {
  printf '%s' "$out" | jq -r --arg c "${1:-ABC-122}" \
    '.cards[] | select(.card == $c) | "\(.stand) \(.running) \(.word) \(.mark) \(.need)"'
}
# Read demo's list again, into $out, and fail unless the card list would show
# the card $2 as $3, as card_shows gives it. $1 says what the case is.
shows_are() {
  out=$("$E" task log demo --json) || { fail "$1: task log --json exited non-zero: $out"; return; }
  local got
  got=$(card_shows "$2")
  [ "$got" = "$3" ] || fail "$1: the card list would show $2 as '$got', not '$3'"
}
# Read demo's list again, into $out, and fail unless ABC-122 stands on $2,
# null for none, and the counts have a card on that step alone: it is the
# only card on a step. $1 says what the case is.
stands_on() {
  out=$("$E" task log demo --json) || { fail "$1: task log --json exited non-zero: $out"; return; }
  [ "$(j "$CARD | .stand")" = "$2" ] || fail "$1: ABC-122 stands on '$(j "$CARD | .stand")', not '$2'"
  local counted
  counted=$(j '[.counts[] | select(.count > 0) | .step] | join(" ")')
  [ "$counted" = "${2#null}" ] || fail "$1: the counts have a card on '$counted', and ABC-122 stands on '$2'"
}
# Read demo's list again, into $out, and fail unless ABC-122's running is $2.
# $1 says what the case is.
is_running() {
  out=$("$E" task log demo --json) || { fail "$1: task log --json exited non-zero: $out"; return; }
  [ "$(j "$CARD | .running")" = "$2" ] || fail "$1: ABC-122's running is '$(j "$CARD | .running")', not $2"
}
# Read demo's list again, into $out, and fail unless ABC-122's word, mark and
# need are $2, a space between. $1 says what the case is.
word_is() {
  out=$("$E" task log demo --json) || { fail "$1: task log --json exited non-zero: $out"; return; }
  local got
  got=$(j "$CARD | \"\(.word) \(.mark) \(.need)\"")
  [ "$got" = "$2" ] || fail "$1: ABC-122's word, mark and need are '$got', not '$2'"
}
# ABC-122's step $2 asks the human a question at the time $1, with the
# options $3, as an agent records it.
#   asks_at <time> <step> <options>
asks_at() {
  q "insert into handoffs (at, space, card, step, status, question, options)
     values ('$1', 'demo', 'ABC-122', '$2', 'needs-human', 'Which one?', '$3');"
}
# The options sdlc-breakdown and sdlc-pr record when they ask for the
# approval and wait for the merge, as test/skills.sh pins them.
APPROVE='approve | change breakdown | change plan | change specification'
MERGE='merged | a change you want made | stop here'

# Each card of the list's JSON stands on a step, by the rule the counts
# place it by: the step that comes next after one that is done, with setup,
# start's old name, as start, and otherwise the step that asked, was answered
# or failed. Once its pull requests have merged it stands on none, and its
# stand is null. It is counted on that step, its for is as it was, and the
# plain list says nothing of it. Before this change the list had no stand.
log_gives_the_step_each_card_stands_on() {
  demo; make_store
  q 'delete from handoffs'
  put 2026-01-01T10:00:00Z new done define;        stands_on 'started' define
  put 2026-01-01T10:01:00Z define needs-human;     stands_on 'a question at define' define
  put 2026-01-01T10:02:00Z define answered '' yes; stands_on 'an answer at define' define
  put 2026-01-01T10:03:00Z define done plan;       stands_on 'define done' plan
  put 2026-01-01T10:04:00Z plan failed;            stands_on 'plan failed' plan
  put 2026-01-01T10:05:00Z plan done breakdown;    stands_on 'plan done' breakdown
  put 2026-01-01T10:06:00Z breakdown needs-human;  stands_on 'a question at breakdown' breakdown
  put 2026-01-01T10:07:00Z breakdown answered '' approve
  put 2026-01-01T10:08:00Z breakdown done start;   stands_on 'approved' start
  put 2026-01-01T10:09:00Z start done build;       stands_on 'the work started' build
  put 2026-01-01T10:10:00Z build done review;      stands_on 'build done' review
  put 2026-01-01T10:11:00Z review done build;      stands_on 'sent back to build' build
  put 2026-01-01T10:12:00Z build done review
  put 2026-01-01T10:16:00Z review done pr;         stands_on 'review done' pr
  put 2026-01-01T10:17:00Z pr needs-human;         stands_on 'its pull requests open' pr
  j "$CARD | .for" | grep -Eq '^[0-9]+d [0-9]{2}h$' || fail "ABC-122 has stood there for '$(j "$CARD | .for")'"
  put 2026-01-01T10:19:00Z pr done merged;         stands_on 'merged' null
  j_is "$CARD | .state" merged; j_is "$CARD | has(\"stand\")" true
  q 'delete from handoffs'
  put 2026-01-01T10:08:00Z breakdown done setup;   stands_on 'approved, under the old name' start
  out=$("$E" task log demo) || fail "task log exited non-zero"
  [ "$(printf '%s\n' "$out" | grep -c '')" = 2 ] || fail "the plain list is not its heading and one card: $out"
  log_has '^ABC-122 +breakdown done, then setup +for [0-9]+d [0-9]{2}h, tokens not recorded$'
}

# A card is running while a tab ocnus opened for it is open for the phase
# that is going on, whatever its agent is doing there: its write-up tab until
# the card is approved, and at start while its write-up agent still works, is
# blocked or hit an error; then its task's tab, from the start until its pull
# requests have merged. It is not running with that tab closed, at start once
# its write-up agent's turn is over, once it has merged, and when Herdr's
# tabs cannot be read. Before this change the list had no running.
log_says_which_cards_are_running() {
  planning
  herdr_tabs ABC-122:t1
  hc_term t1 working
  is_running 'no hc' false
  stub_hc_status
  is_running 'its write-up tab open, its agent working' true
  herdr_as stopped;   is_running 'Herdr not running, and herdr-core unable to list its terminals' false
  herdr_as running 1; is_running 'herdr-app ls failing' false
  herdr_as running
  hide_cmd jq
  out=$("$E" task log demo --json)
  export PATH=$TMP/bin:/usr/bin:/bin
  [ "$(j "$CARD | .running")" = false ] || fail "with no jq, ABC-122's running is '$(j "$CARD | .running")'"
  local state
  for state in working idle done error; do
    hc_term t1 "$state"; is_running "its write-up tab open, its agent $state" true
  done
  hc_term t1 blocked question; is_running 'its write-up tab open, its agent blocked' true
  hc_term t1 none '' shell;    is_running 'its write-up tab open, its own shell in front' true
  herdr_tabs 1:t5;             is_running 'its write-up tab closed' false
  put 2026-01-01T10:02:00Z plan needs-human
  herdr_tabs ABC-122:t1
  hc_term t1 idle;             is_running 'a question, its tab open' true
  herdr_tabs 1:t5;             is_running 'a question, its tab closed' false
  put 2026-01-01T10:03:00Z plan answered '' yes
  put 2026-01-01T10:04:00Z plan done breakdown
  put 2026-01-01T10:05:00Z breakdown done start
  herdr_tabs ABC-122:t1
  for state in working blocked error; do
    hc_term t1 "$state"; is_running "at start, its write-up agent $state" true
  done
  for state in done idle; do
    hc_term t1 "$state"; is_running "at start, its write-up agent's turn over, $state" false
  done
  hc_term t1 none '' shell;    is_running 'at start, its write-up agent gone' false
  hc_term t1 none;             is_running 'at start, a program that reports nothing' false
  herdr_tabs 1:t5;             is_running 'at start, its write-up tab closed' false
  put 2026-01-01T11:00:00Z start done build
  herdr_tabs ABC-122:t1 abc-122-fix-it:t2
  hc_term t1 working
  hc_term t2 working;          is_running "the task's tab open, the write-up tab beside it" true
  herdr_tabs abc-122-fix-it:t2; is_running "the task's tab open alone" true
  herdr_tabs ABC-122:t1;       is_running 'the write-up tab open alone, once the work has started' false
  put 2026-01-01T11:20:00Z build done review
  put 2026-01-01T11:25:00Z review done pr
  put 2026-01-01T11:26:30Z pr needs-human
  herdr_tabs abc-122-fix-it:t2
  hc_term t2 idle;             is_running 'its pull requests waiting on the human, its tab open' true
  put 2026-01-01T12:00:00Z pr done merged
  is_running 'merged, its tab still open' false
}

# Each card of the list's JSON has a word, the first of these that holds,
# with its mark and its need:
#   Stuck       stuck        0  the log gives its agent a state other than
#                               blocked, or its step failed
#   Permission  needs-human  1  its agent is blocked on a permission prompt
#   Approve?    needs-human  1  breakdown asks the human to approve the card
#   Asking      needs-human  1  its agent is blocked otherwise, or it asks
#                               another question
#   Working     working      3  it is running
# Before this change the list had none of them.
log_gives_each_card_its_word() {
  planning
  stub_hc_status
  herdr_tabs ABC-122:t1
  hc_term t1 working;            word_is 'its step under way' 'Working working 3'
  hc_term t1 error;              word_is 'its agent hit an error' 'Stuck stuck 0'
  hc_term t1 idle;               word_is 'its agent stopped' 'Stuck stuck 0'
  hc_term t1 none '' shell;      word_is 'its agent gone, its tab open' 'Stuck stuck 0'
  herdr_tabs 1:t5;               word_is 'its tab closed' 'Stuck stuck 0'
  herdr_tabs ABC-122:t1
  hc_term t1 blocked permission; word_is 'a permission prompt' 'Permission needs-human 1'
  local kind
  for kind in question auth ''; do
    hc_term t1 blocked "$kind";  word_is "its agent blocked on ${kind:-a prompt of no kind}" 'Asking needs-human 1'
  done
  hc_term t1 none;               word_is 'a program that reports nothing' 'Working working 3'
  asks_at 2026-01-01T10:02:00Z plan 'show them | hide them'
  hc_term t1 idle;               word_is 'a question' 'Asking needs-human 1'
  herdr_tabs 1:t5;               word_is 'a question, its tab closed' 'Asking needs-human 1'
  asks_at 2026-01-01T10:03:00Z breakdown "$APPROVE"
  word_is 'the approval, its tab closed' 'Approve? needs-human 1'
  herdr_tabs ABC-122:t1
  hc_term t1 idle;               word_is 'the approval' 'Approve? needs-human 1'
  hc_term t1 blocked question;   word_is 'the approval, its agent blocked on a question' 'Approve? needs-human 1'
  hc_term t1 blocked permission; word_is 'the approval, its agent on a permission prompt' 'Permission needs-human 1'
  hc_term t1 error;              word_is 'the approval, its agent hit an error' 'Stuck stuck 0'
  hc_term t1 idle
  asks_at 2026-01-01T10:04:00Z breakdown '  approve it | change plan'
  word_is 'the approval, its first option padded' 'Approve? needs-human 1'
  for kind in 'change plan | approve' 'Approve | change plan' 'approve'; do
    asks_at 2026-01-01T10:05:00Z breakdown "$kind"
    case $kind in approve) word_is 'the approval, its one option' 'Approve? needs-human 1' ;;
      *) word_is "another question at breakdown: $kind" 'Asking needs-human 1' ;; esac
  done
  asks_at 2026-01-01T10:06:00Z plan "$MERGE"
  word_is "a question at plan whose first option is merged" 'Asking needs-human 1'
  put 2026-01-01T10:07:00Z plan failed
  word_is 'failed, its agent idle' 'Stuck stuck 0'
  hc_term t1 blocked permission; word_is 'failed, its agent on a permission prompt' 'Stuck stuck 0'
  herdr_tabs 1:t5;               word_is 'failed, its tab closed' 'Stuck stuck 0'
}

# Pull requests that wait on the human have the word Merge?, and need 2:
# marked needs-human, and ready once ocnus's watch says they are ready to
# merge, as the counts mark it. That holds with the task's tab closed or its
# agent idle, while nothing in the log says otherwise: one closed without
# merging or in conflict with no agent running, or nothing watching them,
# is Stuck, an agent blocked is Permission or Asking, and one that hit an
# error is Stuck. Another question at pr is Asking.
log_words_pull_requests_that_wait_on_the_human() {
  pr_waits
  q "update handoffs set options = '$MERGE' where card = 'ABC-122' and step = 'pr' and status = 'needs-human';"
  merges_alive 10
  local tab
  for tab in closed idle; do
    pr_tab "$tab"
    merges_file demo ABC-122 10 open;  word_is "open, tab $tab" 'Merge? needs-human 2'
    merges_file demo ABC-122 10 ready; word_is "ready, tab $tab" 'Merge? ready 2'
  done
  is_running 'its agent idle in its tab' true
  merges_file demo ABC-122 10 "conflict $API7"; word_is 'in conflict, its agent idle' 'Merge? needs-human 2'
  pr_tab closed
  word_is 'in conflict, no agent running' 'Stuck stuck 0'
  is_running 'its tab closed' false
  merges_file demo ABC-122 10 "closed $API7";   word_is 'closed, no agent running' 'Stuck stuck 0'
  merges_file demo ABC-122 10 ready
  merges_alive 600;                             word_is 'ready, the watch stopped' 'Stuck stuck 0'
  merges_alive 10
  pr_tab blocked question;   word_is 'ready, its agent asking in its tab' 'Asking needs-human 1'
  pr_tab blocked permission; word_is 'ready, its agent on a permission prompt' 'Permission needs-human 1'
  pr_tab error;              word_is 'ready, its agent hit an error' 'Stuck stuck 0'
  pr_tab idle
  q "update handoffs set options = 'push again | stop here' where card = 'ABC-122' and step = 'pr' and status = 'needs-human';"
  word_is 'another question at pr' 'Asking needs-human 1'
}

# A card that is not running has no word, mark or need when nothing else
# holds, and is never Working: an approved card, its write-up tab closed or
# its agent's turn over there; a card just started, its tab not open yet; a
# merged card; and a step under way with no Herdr to ask. With its tab
# closed, a card whose agent is not running is still Stuck, and one whose
# pull requests wait on the human still Merge?. Every card has the five
# keys, with no Linear key saved, as none is in a case.
log_gives_no_word_to_a_card_that_is_not_running() {
  demo; make_store
  q 'delete from handoffs'
  put_for ABC-1 2026-01-01T10:05:00Z breakdown done start
  put_for ABC-2 2026-01-01T10:05:00Z breakdown done start
  q "insert into handoffs (at, space, card, step, status, next)
     values (strftime('%Y-%m-%dT%H:%M:%SZ', 'now', '-3 seconds'), 'demo', 'ABC-3', 'new', 'done', 'define');"
  put_for ABC-4 2026-01-01T11:00:00Z pr done merged
  put_for ABC-5 2026-01-01T11:00:00Z start done build
  put_for ABC-6 2026-01-01T11:00:00Z review done pr
  q "insert into handoffs (at, space, card, step, status, question, options)
     values ('2026-01-01T11:30:00Z', 'demo', 'ABC-6', 'pr', 'needs-human', 'Merge them?', '$MERGE');"
  stub_core
  core_terminals ABC-2:t2
  hc_term t2 idle
  merges_alive 10
  merges_file demo ABC-6 10 open
  shows_are 'approved, its tab closed' ABC-1 'start false null null null'
  shows_are "approved, its agent's turn over" ABC-2 'start false null null null'
  shows_are 'just started, no tab yet' ABC-3 'define false null null null'
  shows_are 'merged' ABC-4 'null false null null null'
  shows_are 'its step under way, its tab closed' ABC-5 'build false Stuck stuck 0'
  shows_are 'its pull requests waiting, its tab closed' ABC-6 'pr false Merge? needs-human 2'
  j_is '[.cards[] | has("stand") and has("running") and has("word") and has("mark") and has("need")] | all' true
  j_is '[.cards[] | .running | type] | unique | join(" ")' boolean
  rm -f "$TMP/bin/hc"
  shows_are 'its step under way, no hc' ABC-5 'build false null null null'
  shows_are 'its pull requests waiting, no hc' ABC-6 'pr false Stuck stuck 0'
}

# The Step counts section draws the counts that `ocnus task log <space>
# --json` gives, for the space that is showing, and holds no rules of its
# own: it names no step, no status and no agent state outside the sample
# that `herdr-app check` draws, counts no card itself, runs ocnus, or the
# copy it is linked from, and nothing else, and reads no file. It looks every
# 2 seconds, reads again every 6, and at once when Herdr's tabs in the space
# have changed, and not while the window is hidden. Each mark has the colour
# the README gives it: red for stuck, amber for needs-human, green for ready
# and blue for working. In place of the rows it has a line for a space that
# is not an ocnus space, and one for an ocnus too old to give the counts. The
# sample holds every mark, a row with more dots than fit, and a held count.
step_counts_mod_asks_ocnus() {
  local f=$ROOT/herdr/mods/step-counts/main.js code sample look runner rest runs want
  [ -f "$f" ] || { fail "there is no herdr/mods/step-counts/main.js"; return; }
  for want in '["task", "log", space, "--json"]' '["space", "ls", "--json"]' \
    'const LINKED_AT = "/herdr/mods/step-counts";' '${appHome()}/mods/step-counts' \
    'cx.timer.every(LOOK_MS, ' '"This space is not an ocnus space."' \
    'const OLD_CLI = "This ocnus is too old for the step counts. Run: ocnus update";' \
    'stuck: t.ansi1' '"needs-human": t.ansi3' 'ready: t.ansi2' 'working: t.ansi4' \
    '.border_t(1).border_color(t.border)' '`+${'; do
    grep -qF -- "$want" "$f" || fail "main.js does not have: $want"
  done
  grep -qE '^const LOOK_MS = 2000;' "$f" || fail "main.js does not look every 2 seconds"
  grep -qE '^const REREAD_MS = 6000;' "$f" || fail "main.js does not read again every 6 seconds"
  # Its code, without comments or the sample `herdr-app check` draws.
  code=$(awk '/^const SAMPLE = /{ skip = 1 } !skip && !/^ *\/\//{ print } skip && /^};/{ skip = 0 }' "$f")
  for want in '"define"' '"plan"' '"breakdown"' '"start"' '"build"' '"review"' '"pr"' '"merged"' '"setup"' \
    held '"done"' '"failed"' '"answered"' '"blocked"' '"error"' '"stopped"' '"not running"' '"unwatched"' \
    '"conflict"' '"closed"' '.cards' '.agent' '.next' ocnus.db readTextFile writeTextFile watchFolder; do
    case $code in *"$want"*) fail "main.js names $want outside its sample: that is ocnus's to say" ;; esac
  done
  # What it reads again for, and when it does not read.
  look=$(printf '%s\n' "$code" | awk '/^  look\(cx\) \{/{ on = 1 } on { print } on && /^  }/{ exit }')
  [ -n "$look" ] || { fail "main.js has no look(cx)"; return; }
  for want in 'herdrSees(' 'Date.now() - this.readAt >= REREAD_MS' 'seen !== this.seen' \
    'window()?.visible === false' 'narrow()'; do
    case $look in *"$want"*) ;; *) fail "look() does not have: $want" ;; esac
  done
  # It runs a command only in ocnus(): ocnus, and readlink to find the copy
  # it is linked from, and nothing else.
  runner=$(printf '%s\n' "$code" | awk '/^  async ocnus\(args\) \{/{ on = 1 } on { print } on && /^  }/{ exit }')
  [ -n "$runner" ] || { fail "main.js has no ocnus(args)"; return; }
  rest=$(printf '%s\n' "$code" | awk '/^  async ocnus\(args\) \{/{ on = 1 } !on { print } on && /^  }/{ on = 0 }')
  case $rest in *'exec('*) fail "main.js runs a command outside ocnus(): $(printf '%s\n' "$rest" | grep -F 'exec(')" ;; esac
  runs=$(printf '%s\n' "$runner" | grep -o 'exec([^,]*' | grep -vx 'exec(this\.cmd' | grep -vx 'exec("readlink"')
  [ -z "$runs" ] || fail "ocnus() runs something other than ocnus: $runs"
  # The sample: every mark, a row of twelve, and a held count.
  sample=$(awk '/^const SAMPLE = /{ on = 1 } on { print } on && /^};/{ exit }' "$f")
  for want in '"stuck"' '"needs-human"' '"ready"' '"working"' 'count: 12' 'held"'; do
    case $sample in *"$want"*) ;; *) fail "main.js's sample does not have: $want" ;; esac
  done
  for want in define plan breakdown start build review pr; do
    case $sample in *"step: \"$want\""*) ;; *) fail "main.js's sample has no row for $want" ;; esac
  done
}

# The code of the method $2 of the mod's code in $1: from its first line,
# which starts with two spaces and $2, to the line that closes it.
mod_method() { printf '%s\n' "$1" | awk -v m="  $2" 'index($0, m) == 1 { on = 1 } on { print } on && /^  }$/ { exit }'; }

# The card list draws what `ocnus task ls <space> --json` and `ocnus task
# log <space> --json` give for the space that is showing, joined by card ID,
# and holds no rules of its own: outside the sample `herdr-app check` draws,
# it names no step but start, where a held card stands, no hand-off status,
# no agent state and no word, and reads no file. It runs ocnus, or the copy
# it is linked from, and nothing else. It starts on Agents, its rows in a
# scroll area; Agents lists the running cards in the order of need, then by
# ID; it looks every 2 seconds, reads the log again every 6 and at once when
# Herdr's tabs in the space have changed, the cards every 60 and for another
# space, and nothing while the window is hidden. Only a running card's row
# has a click, which sets the shared value ocnus.open, and the selected row
# is the one that value names. It runs task new only in start(), one card at
# a time, saying Starting… and with a notification when it fails, and offers
# Start only for a card of a status of type triage or backlog. It has a line
# for a space that is not an ocnus space, an ocnus too old, no card running
# and no open card, and when task ls fails, Linear shows what it said and
# Agents still draws. Each mark has the colour the Step counts section gives
# it. The sample holds every word and mark, and the rows the README names.
card_list_mod_asks_ocnus() {
  local f=$ROOT/herdr/mods/card-list/main.js code sample part runner rest runs want
  [ -f "$f" ] || { fail "there is no herdr/mods/card-list/main.js"; return; }
  jq -e '.place == "none" and .title == "Card list"' "$ROOT/herdr/mods/card-list/mod.json" >/dev/null 2>&1 ||
    fail "herdr/mods/card-list/mod.json is not titled Card list and placed by the layouts alone"
  for want in '["space", "ls", "--json"]' '["task", "ls", space, "--json"]' '["task", "log", space, "--json"]' \
    'const LINKED_AT = "/herdr/mods/card-list";' '${appHome()}/mods/card-list' 'cx.timer.every(LOOK_MS, ' \
    'const OPEN = "ocnus.open";' 'const HELD_AT = "start";' 'const NOT_STARTED = new Set(["triage", "backlog"]);' \
    'stuck: t.ansi1' '"needs-human": t.ansi3' 'ready: t.ansi2' 'working: t.ansi4' \
    'const NOT_A_SPACE = "The shown space is not an ocnus space.";' \
    'const OLD_CLI = "This ocnus is too old for the card list. Run: ocnus update";' \
    'const NONE_RUNNING = "No card is running.";' 'const NONE_OPEN = "No open card.";' \
    '"No parent card"' '"no agent"' '"no parent card"' '"Not started"' '"Held"' '`waits on ${' ' merged`' ' tok`' \
    'Number(t.total) > 0' 'c.agent?.for ?? c.for'; do
    grep -qF -- "$want" "$f" || fail "main.js does not have: $want"
  done
  grep -qE '^const LOOK_MS = 2000;' "$f" || fail "main.js does not look every 2 seconds"
  grep -qE '^const LOG_MS = 6000;' "$f" || fail "main.js does not read the log again every 6 seconds"
  grep -qE '^const CARDS_MS = 60000;' "$f" || fail "main.js does not read the cards again every 60 seconds"
  # Its code, without comments or the sample `herdr-app check` draws.
  code=$(awk '/^const (SAMPLE[A-Z_]*|sampleCard) = /{ skip = 1 } !skip && !/^ *\/\//{ print } skip && /;$/{ skip = 0 }' "$f")
  # A notification's level is "error", which is no agent's state.
  for want in '"define"' '"plan"' '"breakdown"' '"build"' '"review"' '"pr"' '"merged"' '"setup"' '"done"' \
    '"failed"' '"answered"' '"blocked"' '"stopped"' '"not running"' '"unwatched"' '"conflict"' \
    '"closed"' '"permission"' '"Stuck"' '"Permission"' '"Approve?"' '"Asking"' '"Merge?"' '"Working"' \
    '.state' '.next' '.kind' '.ready' 'ocnus.db' readTextFile writeTextFile watchFolder localStorage; do
    case $code in *"$want"*) fail "main.js names $want outside its sample: that is ocnus's to say" ;; esac
  done
  # It starts on Agents, kept in the instance, and its rows scroll.
  case $(mod_method "$code" 'init(') in *'this.view = "agents";'*) ;; *) fail "init() does not start on Agents" ;; esac
  grep -qF 'v_flex().id("card-list-rows").flex_1().min_h(0).px(10).pb(10).overflow_y_scrollbar()' "$f" ||
    fail "main.js does not put the rows in a scroll area"
  # Agents: the running cards, in the order of need, then by ID.
  part=$(printf '%s\n' "$code" | awk '/^function agentRows\(/{ on = 1 } on { print } on && /^}$/{ exit }')
  for want in 'c?.running === true' '.sort((a, b) => (a.need ?? 9) - (b.need ?? 9) || idOrder(a.card, b.card))'; do
    case $part in *"$want"*) ;; *) fail "agentRows() does not have: $want" ;; esac
  done
  # When it reads, and that it reads nothing while the window is hidden.
  part=$(mod_method "$code" 'look(cx)')
  for want in 'window()?.visible === false' 'shownFolder() !== this.folder' 'Date.now() - this.cardsAt >= every' \
    'this.readCards(cx)' 'this.lookLog(cx)'; do
    case $part in *"$want"*) ;; *) fail "look() does not have: $want" ;; esac
  done
  part=$(mod_method "$code" 'lookLog(cx)')
  for want in 'herdrSees(folder)' 'seen === this.seen' 'Date.now() - this.logAt < LOG_MS'; do
    case $part in *"$want"*) ;; *) fail "lookLog() does not have: $want" ;; esac
  done
  # Only a running card's row has a click, and it opens the card's agent.
  [ "$(printf '%s\n' "$code" | grep -cF 'on_click(() => setShared(OPEN, { space, card: r.id }))')" = 2 ] ||
    fail "main.js does not open a card from its row and its parent's row alone"
  [ -z "$(printf '%s\n' "$code" | grep -F 'setShared(' | grep -vF '.when(r.opens, (el) => el.on_click(() => setShared(OPEN, { space, card: r.id })))')" ] ||
    fail "main.js sets ocnus.open other than from a running card's row: $(printf '%s\n' "$code" | grep -F 'setShared(')"
  [ "$(printf '%s\n' "$code" | grep -cE 'opens: (true|running|false)')" = 3 ] ||
    fail "a row opens other than when its card is running: $(printf '%s\n' "$code" | grep -F 'opens:')"
  grep -qF 'const opened = shared(OPEN);' "$f" || fail "main.js does not draw the selected row from shared(\"ocnus.open\")"
  # Start: task new in start() alone, one card at a time, and only for a
  # card of a status not approved yet.
  part=$(mod_method "$code" 'start(space, id, cx)')
  for want in 'if (this.starting) return;' '["task", "new", space, id]' 'notify({' 'this.starting = null;'; do
    case $part in *"$want"*) ;; *) fail "start() does not have: $want" ;; esac
  done
  [ "$(printf '%s\n' "$code" | grep -cF '"new"')" = 1 ] || fail "main.js runs task new other than in start()"
  [ "$(printf '%s\n' "$code" | grep -cF 'start: true')" = 1 ] &&
    printf '%s\n' "$code" | grep -B1 -F 'start: true' | grep -qF 'if (NOT_STARTED.has(k.status?.type)) {' ||
    fail "main.js offers Start for a card other than one whose status is of type triage or backlog"
  part=$(mod_method "$code" 'startButton(')
  case $part in *'"Starting…"'*) ;; *) fail "startButton() does not say Starting…" ;; esac
  # When task ls fails, Linear shows what it said, and Agents still draws.
  part=$(printf '%s\n' "$code" | awk '/^function shape\(/{ on = 1 } on { print } on && /^}$/{ exit }')
  for want in 'else if (got.error) linear = line(got.error, true);' 'const rows = agentRows(log, listed);'; do
    case $part in *"$want"*) ;; *) fail "shape() does not have: $want" ;; esac
  done
  # It runs a command only in ocnus(): ocnus, and readlink to find the copy
  # it is linked from, and nothing else.
  runner=$(printf '%s\n' "$code" | awk '/^  async ocnus\(args/{ on = 1 } on { print } on && /^  }/{ exit }')
  [ -n "$runner" ] || { fail "main.js has no ocnus(args)"; return; }
  rest=$(printf '%s\n' "$code" | awk '/^  async ocnus\(args/{ on = 1 } !on { print } on && /^  }/{ on = 0 }')
  case $rest in *'exec('*) fail "main.js runs a command outside ocnus(): $(printf '%s\n' "$rest" | grep -F 'exec(')" ;; esac
  runs=$(printf '%s\n' "$runner" | grep -o 'exec([^,]*' | grep -vx 'exec(this\.cmd' | grep -vx 'exec("readlink"')
  [ -z "$runs" ] || fail "ocnus() runs something other than ocnus: $runs"
  # The sample: every word and mark, and the rows it is to have.
  sample=$(awk '/^const (SAMPLE[A-Z_]*|sampleCard) = /{ on = 1 } on { print } on && /;$/{ on = 0 }' "$f")
  for want in '"Working"' '"Stuck"' '"Permission"' '"Approve?"' '"Asking"' '"Merge?"' '"working"' '"stuck"' \
    '"needs-human"' '"ready"' 'running: false' 'held: true' 'tokens: null' 'tokens: { total: 0' \
    'const SAMPLE_STARTING = ' 'type: "backlog"' 'type: "unstarted"' 'SAMPLE_OTHER' 'SAMPLE_LINES'; do
    case $sample in *"$want"*) ;; *) fail "main.js's sample does not have: $want" ;; esac
  done
}

CASES="handoff_records_a_done_step handoff_prints_the_block_in_the_usual_order
  handoff_records_a_question handoff_records_a_failure handoff_refuses_a_missing_line
  handoff_refuses_what_it_does_not_know handoff_refuses_a_line_that_does_not_belong
  handoff_refuses_a_value_on_two_lines handoff_refuses_a_repeated_or_empty_line
  handoff_refuses_an_empty_block handoff_refuses_unknown_space_and_bad_card
  handoff_keeps_awkward_text handoff_takes_a_lowercase_card handoff_honors_ocnus_home
  handoff_without_sqlite_says_so task_new_records_the_start task_new_starts_without_sqlite
  status_notes_missing_sqlite log_lists_a_cards_handoffs_in_order
  log_says_when_nothing_is_recorded log_fails_when_the_store_cannot_be_read
  handoff_says_when_it_cannot_write task_new_starts_when_the_store_cannot_be_written
  handoff_refuses_two_steps_in_one_value handoff_refuses_a_control_character
  handoff_takes_crlf_lines handoff_takes_indented_lines
  handoff_refuses_a_placeholder_left_in handoff_refuses_a_very_long_line
  handoff_refuses_a_space_in_the_wrong_case handoff_records_an_answer
  handoff_checks_an_answer handoff_records_the_build_review_and_pr_steps
  handoff_refuses_merged_as_a_step
  handoff_refuses_a_phase_line
  handoff_moves_the_card_to_done_on_the_merge handoff_moves_no_closed_card_on_the_merge
  handoff_moves_the_card_only_on_the_merge handoff_records_the_merge_when_linear_refuses_the_move
  handoff_records_the_merge_with_no_key_saved
  handoff_refuses_a_block_once_the_merge_is_recorded handoff_refuses_only_the_merged_card
  handoff_moves_a_slices_parent_to_done_on_the_merge handoff_leaves_a_parent_with_open_slices_on_the_merge
  handoff_records_the_merge_when_the_parent_cannot_be_moved
  handoff_archives_nothing_with_archiving_off handoff_archives_the_merged_card
  handoff_archives_the_teams_other_closed_cards handoff_archives_no_merged_card_left_open
  handoff_archives_nothing_with_no_key_saved
  handoff_archives_nothing_when_the_key_cannot_write handoff_archives_until_linear_is_out_of_reach
  handoff_archives_none_when_the_list_cannot_be_had handoff_archives_only_the_card_with_no_team
  handoff_archives_what_linear_lists_at_most handoff_archives_nothing_from_an_unreadable_answer
  handoff_archives_nothing_when_the_settings_are_broken
  handoff_archives_a_closed_parent_with_its_slices handoff_archives_no_family_with_archiving_off
  handoff_archives_no_slice_whose_parent_is_open handoff_archives_closed_families_in_the_sweep
  handoff_archives_a_family_only_one_level_deep handoff_archives_no_family_when_the_key_cannot_write
  handoff_archives_a_family_until_linear_is_out_of_reach
  handoff_archives_closed_families_until_linear_is_out_of_reach
  handoff_moves_the_card_to_todo_on_approval handoff_moves_a_triage_card_to_ready_for_dev_on_approval
  handoff_moves_the_card_and_its_slices_on_approval handoff_moves_no_slice_back_on_approval
  handoff_records_the_approval_when_linear_is_out_of_reach
  handoff_records_the_approval_when_linear_refuses_the_moves handoff_moves_the_card_only_on_approval
  handoff_keeps_the_cards_not_moved_in_the_log handoff_approval_puts_nothing_away
  handoff_takes_start_only_as_next an_old_setup_row_is_kept
  handoff_records_the_settings_approval handoff_takes_the_settings_approval_once_it_is_turned_off
  log_reads_a_store_from_before_the_approved_line
  handoff_refuses_the_settings_approval_while_the_approval_is_on
  handoff_refuses_the_approved_line_anywhere_else
  hand_offs_at_once_are_all_recorded log_reads_a_store_it_cannot_write
  log_shows_how_long_each_step_took log_shows_how_long_each_review_took
  log_shows_a_pull_request_through_to_its_merge
  log_marks_a_step_that_includes_waiting
  log_shows_a_question_still_waiting
  log_json_is_the_same_view_on_one_line log_json_with_nothing_recorded log_json_lists_the_cards_sessions
  log_json_keeps_awkward_text
  a_start_row_shows_no_time a_task_start_row_keeps_the_run
  log_lists_the_spaces_cards_newest_first log_list_with_nothing_recorded
  log_shows_a_blocked_agent log_shows_an_agent_that_hit_an_error
  log_shows_an_agent_that_stopped log_looks_at_the_tab_of_the_step_under_way
  log_shows_an_agent_that_is_not_running log_gives_a_starting_agent_time
  log_shows_a_card_with_no_step_under_way_as_today log_without_herdr_shows_as_today
  log_reads_agents_from_herdr_core log_reads_an_unlabelled_tab_while_the_app_is_open
  log_stores_none_of_the_agent_state
  log_names_a_pull_request_with_no_agent_to_wake log_says_when_nothing_watches_the_pull_requests
  log_shows_a_watched_pull_request_as_today
  log_counts_the_cards_at_each_step log_counts_every_card_on_a_step
  log_counts_mark_each_card_by_its_agent log_counts_mark_a_card_by_its_pull_requests
  log_counts_mark_a_card_ready_to_merge log_counts_the_cards_held_at_start
  step_counts_mod_asks_ocnus
  log_gives_the_step_each_card_stands_on log_says_which_cards_are_running
  log_gives_each_card_its_word log_words_pull_requests_that_wait_on_the_human
  log_gives_no_word_to_a_card_that_is_not_running card_list_mod_asks_ocnus
  $COST_CASES"
