# The chain: starting each card once the cards that block it are done.
# Sourced by cli/ocnus.

# sdlc-breakdown records in Linear the cards a card needs merged first, as its
# blockers, and `task start` holds a card while one of them is not done
# (task.sh). The chain is what starts a held card once they all are, so that
# the human does not have to come back and run `task start` again. It runs at
# two points:
#
#   - At a merge. Once ocnus's watch on the merges has recorded a card's
#     merge and finished its task (merge_record in merges.sh), merge_chain
#     asks Linear once for the cards that card was blocking, and starts each
#     one that is ready.
#   - At the catch-up. A start can be missed at the merge: `task start`
#     stopped, Linear could not be asked, the chain was off, or the last
#     blocker was closed some other way, such as by hand in Linear. So `ocnus
#     task ready <space>` asks Linear for every card of the space's teams that
#     waits, and starts each one that is ready (ready_cards). The human can
#     run it, and the watch runs it for every space once the last catch-up is
#     READY_EVERY seconds old (merges.sh).
#
# A card is ready when it is in a not-started status, such as Todo, which is
# where the approval puts it; its team is in a space's teams; its description
# has a Specification and a Plan; and every card that blocks it, or the card
# it was sliced from, is in a completed status. A blocker that was canceled
# is not completed, so it still holds the card. A ready card starts with
# `task start <space> <card>`, the command the human would run, so it gets
# what any card gets: a branch cut from each repo's default branch as it is on
# origin now, which is after the merge, a tab that runs its build phase, and a
# start row. A ready card that was sliced starts through its first sub-issue
# that is not started, done or canceled, as sdlc-breakdown picks one.
#
# Every other card that waits is named, with why it was not started. At a
# merge, each start and each card not started goes on the merge's flags, so
# that `task log` shows them (merge_record).
#
# At a merge, the watch also tells the human, on the card in Linear, about a
# card the merge freed in part that another card still holds (chain_tell):
#
#   - A card that a card not done yet still blocks, itself or the card it was
#     sliced from, gets a comment naming each one, and saying the watch starts
#     it once they are done.
#   - A card that a canceled card blocks can never start by itself, since a
#     canceled card is never done. The comment asks the human what to do:
#     remove the relation in Linear, then start the card, or cancel it. The
#     same question is recorded as a hand-off of the card's, start
#     needs-human, so that `task log`, `task asks` and the Cards panel show
#     the card waiting on the human (agents.sh). The card starting, which
#     records its start, or the human's answer, which `task answer` records
#     as start answered (asks.sh), ends the wait.
#
# Nothing removes a relation: ocnus has no way to. The catch-up comments on
# nothing and records nothing, so that a card that waits is not told the same
# every half hour.
#
# The chain is on unless the settings file says "chain": false (settings.sh),
# which `ocnus chain off` writes. Off, the watch starts no card, at a merge
# or at a catch-up. `task ready` starts the ready cards whatever the setting
# says, since the human ran it.

# What `chain` takes after it.
TAKES_CHAIN='on or off, or nothing to say whether the chain is on (--json for programs)'

# --- the setting ------------------------------------------------------------

# ocnus chain [on|off|--json]: say whether the chain is on, or turn it on
# or off. --json prints it as one line for programs, with the file it is kept
# in, for a Herdr mod. on and off write "chain" into the settings file as
# archive_set writes "archive": everything is checked before the file is
# touched, and the new file is checked before it takes the old one's place,
# so a refusal or a failure leaves the file as it was.
cmd_chain() {
  local usage="usage: ocnus chain [on|off|--json]: it takes $TAKES_CHAIN"
  case $# in
    0) chain_show plain ;;
    1)
      case $1 in
        --json) chain_show json ;;
        on) chain_set true ;;
        off) chain_set false ;;
        *) die "'$1' is not on or off. ocnus chain takes $TAKES_CHAIN." ;;
      esac
      ;;
    *) die "$usage" ;;
  esac
}

# Say whether the chain is on: plain, for a person, or json, for programs.
chain_show() {
  need_jq
  settings_check
  if [ "$1" = json ]; then
    printf '{"file":"%s","chain":%s}\n' "$(json_str "$SETTINGS")" "$SET_CHAIN"
  elif [ "$SET_CHAIN" = true ]; then
    say "The chain is on: once ocnus's watch has recorded a card's merge, it starts each card that card was blocking that is ready. A card is ready when it is in Todo, has a Specification and a Plan, and every card that blocks it is done."
    say "Every half hour, the watch also starts the ready cards a merge did not start. To start them now: ocnus task ready <space>"
    say "Turn it off with: ocnus chain off"
  else
    say "The chain is off: ocnus's watch starts no card. A card that task start held waits in Todo until you start it."
    say "To start the cards that are ready: ocnus task ready <space>"
    say "Turn it on with: ocnus chain on"
  fi
}

# Write "chain": true or false into the settings file. With no file yet, the
# new one starts from the defaults, so that it names every profile.
chain_set() {
  local want=$1 tmp ok=0
  need_jq
  settings_check
  mkdir -p "${SETTINGS%/*}"
  tmp=$SETTINGS.ocnus.$$
  if { if [ -e "$SETTINGS" ]; then cat "$SETTINGS"; else settings_default; fi; } |
      jq --argjson on "$want" '.chain = $on' > "$tmp" 2>/dev/null &&
    [ "$(SETTINGS=$tmp; settings_load && printf '%s' "$SET_CHAIN")" = "$want" ] &&
    mv -f "$tmp" "$SETTINGS"; then
    ok=1
  fi
  rm -f "$tmp"
  [ "$ok" = 1 ] || die "could not change $SETTINGS, so it is as it was."
  settings_check
  if [ "$want" = true ]; then
    say "The chain is on now. Once ocnus's watch has recorded a card's merge, it starts each card that card was blocking that is ready, and every half hour it starts the ready cards a merge did not start."
  else
    say "The chain is off now. ocnus's watch starts no card: a card that task start held waits in Todo until you start it, or run: ocnus task ready <space>"
  fi
}

# --- which cards are ready --------------------------------------------------

# Every space's Linear teams, as one line of JSON: each team's key, and the
# spaces that list it, in the order of their names.
#   {"ABC":["demo"],"XYZ":["shop","web"]}
# A space whose teams file cannot be read lists none here, and space_teams
# has said why on stderr.
chain_teams() {
  local d name keys key lines=''
  for d in "$SPACES"/*/; do
    [ -d "$d" ] || continue
    d=${d%/}
    name=${d##*/}
    valid_name "$name" || continue
    keys=$(space_teams "$d") || continue
    for key in $keys; do lines+=$key$'\t'$name$'\n'; done
  done
  printf '%s' "$lines" | jq -Rcn '[inputs | split("\t")] | reduce .[] as $l ({}; .[$l[0]] += [$l[1]])'
}

# Judge each card that waits, from {cards}, as linear_blocks and
# linear_waiting print them (CHAIN_DEFS in linear.sh), on stdin. $teams is
# what chain_teams prints, and $home the space to start a card in when its
# teams hold the card's team, or '' when there is none. $merged is the card
# whose merge freed them, or '' at the catch-up. It prints a line for each
# card that is ready and each that is not, its fields separated by the unit
# separator:
#   start <card> <the card to start> <its space>
#   skip  <card> <>                  <>          <why it was not started>
#   skip  <card> <>                  <its space> <why> <held> <comment> <question> <options>
# The card to start is the card itself, or its first open slice when it was
# sliced. A card that is started, done or canceled already does not wait, so
# it gets no line; neither does a sliced card with every slice started or
# closed.
#
# A card that another card still blocks is held: open when each of them is
# not done yet, and canceled when one of them was canceled, which no merge
# will ever make done. At a merge, a held card's line has what chain_tell
# says of it, each on one line: the comment to make on it, and for a card
# a canceled card holds, the question to ask the human and its options. They
# name the command that starts it once the relation is gone: `task start`,
# of the card itself, or of its first open slice when it was sliced.
#
# The space is $home when its teams hold the card's team, or else the one
# space that lists the team. A card's team is what its ID starts with. The
# checks come in the order the reasons are worth giving: a card that is not
# approved is not looked at any further.
#
# A slice's own blockers are not read with the card it was sliced from, since
# Linear caps what one question may cost: `task start` reads them, and holds
# the slice while one is not done. A slice that waits in its own right is a
# card here too, with its blockers and a line of its own, and chain_start
# goes by that line.
CHAIN_VERDICTS='
  def lacks: if (.spec or .plan) | not then "no Specification and no Plan"
    elif .spec | not then "no Specification"
    elif .plan | not then "no Plan"
    else null end;
  def in_status: if .status == "" then "in a status ocnus could not read" else "in \(.status)" end;
  def over: .type == "started" or .type == "completed" or .type == "canceled";
  def blocks($card): "\(.id), \(in_status), still blocks "
    + (if .of == $card then "it" else "\(.of), the card it was sliced from" end);
  def first_open: [.subs[] | select(over | not)] | .[0];
  def still($c; $why): "\($merged) has merged, but \($watch) did not start \($c.id): \($why). "
    + "\($watch) starts \($c.id) once every card that blocks it"
    + (if $c.parent == null then "" else ", or the card it was sliced from," end) + " is done.";
  def asking($c; $space; $gone; $open):
    $c.id as $id
    | ($gone | length) as $n
    | (if $n == 1 then "the relation" else "those relations" end) as $rel
    | (($gone | map("\(.id), which blocks "
          + (if .of == $id then $id else "\(.of), the card \($id) was sliced from" end)) | join(", and "))
        + ", \(if $n == 1 then "was" else "were" end) canceled, so \($id) cannot start while "
        + (if $n == 1 then "that relation stays." else "those relations stay." end)) as $why
    | "What should happen to \($id)?" as $ask
    | ($c | first_open) as $sub
    | (if $sub == null then "start \($id)" else "start \($sub.id), its first open slice," end) as $how
    | "ocnus task start \($space) \($sub.id // $id)" as $cmd
    | {question: "\($why) \($ask)",
       options: "remove \($rel) in Linear, then \($how) with: \($cmd) | cancel \($id) in Linear",
       comment: ("\($merged) has merged, but \($watch) did not start \($id): \($why) "
         + (if ($open | length) > 0 then ($open | map(blocks($id)) | join(", and ")) + ", too. " else "" end)
         + "\($ask) Remove \($rel) in Linear, then \($how) with: `\($cmd)`. Or cancel \($id).")};
  def sliced: first_open as $sub
    | if $sub == null then empty
      elif $sub.type != "unstarted" then
        {kind: "skip", why: "its first open slice, \($sub.id), is \($sub | in_status), so it is not approved yet"}
      elif ($sub | lacks) != null then {kind: "skip", why: "its first open slice, \($sub.id), has \($sub | lacks)"}
      else {kind: "start", start: $sub.id}
      end;
  .cards[]
  | . as $c
  | (.id | sub("-[0-9]+$"; "") | ascii_upcase) as $team
  | ($teams[$team] // []) as $spaces
  | (if any($spaces[]; . == $home) then $home
     elif ($spaces | length) == 1 then $spaces[0]
     else null end) as $space
  | [.blockers[] | select(.type != "completed")] as $open
  | [$open[] | select(.type == "canceled")] as $gone
  | [$open[] | select(.type != "canceled")] as $waits
  | (if over then empty
     elif .type != "unstarted" then {kind: "skip", why: "it is \(in_status), so it is not approved yet"}
     elif lacks != null then {kind: "skip", why: "it has \(lacks)"}
     elif ($spaces | length) == 0 then {kind: "skip", why: "its team, \($team), is in the teams of no space"}
     elif $space == null then
       {kind: "skip", why: "its team, \($team), is in the teams of more than one space (\($spaces | join(", "))), so ocnus cannot tell which one to start it in"}
     elif ($open | length) > 0 then
       {kind: "skip", why: ($open | map(blocks($c.id)) | join(", and ")),
        held: (if ($gone | length) > 0 then "canceled" else "open" end)}
       | if $merged == "" then .
         elif .held == "canceled" then . + asking($c; $space; $gone; $waits)
         else . + {comment: still($c; .why)} end
     elif .cut then
       {kind: "skip", why: "it, or the card it was sliced from, has more relations in Linear than ocnus reads, so a card that blocks it may be among the rest"}
     elif .subsCut then
       {kind: "skip", why: "it has more sub-issues in Linear than ocnus reads, so its first open slice may be among the rest"}
     elif (.subs | length) > 0 then sliced
     else {kind: "start", start: .id}
     end) as $v
  | [$v.kind, .id, ($v.start // ""), (if $v.kind == "start" or $v.held != null then $space else "" end),
     ($v.why // ""), ($v.held // ""), ($v.comment // ""), ($v.question // ""), ($v.options // "")]
  | join("\u001f")'

# Whether a card has a task in a space already: a folder for it under the
# space's tasks, as task_folder looks for one.
#   chain_has_task <the space's folder> <card ID, in upper case>
chain_has_task() {
  local low f
  low=$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]')
  for f in "$1/tasks/$low" "$1/tasks/$low-"*; do
    [ ! -d "$f" ] || return 0
  done
  return 1
}

# Whether a card's merge is the last thing recorded of it in a space. Without
# the store, nothing is recorded of it.
#   chain_merged <space> <card ID, in upper case>
chain_merged() {
  have_sqlite && [ -e "$STORE" ] || return 1
  [ "$(store "$STORE" "select coalesce((select status = 'done' and next = 'merged' from handoffs
    where space = $(sql_str "$1") and card = $(sql_str "$2") order by id desc limit 1), 0);" 2>/dev/null)" = 1 ]
}

# Start each ready card among the cards given, and print a line, on stdout,
# for each card started and each card not started:
#   ABC-123 was started
#   ABC-131 was started, the first open slice of ABC-130
#   ABC-124 was not started: ABC-122, in In Review, still blocks it
# Given the card whose merge freed them, it tells the human about each card
# another card still holds (chain_tell), and says so at the end of its line:
#   ABC-124 was not started: ABC-122, in In Review, still blocks it (a comment on it in Linear says so)
# A card is started with `task start <space> <card>`, run as its own command,
# as the human would run it, so that a start that stops does not stop this.
# All it prints goes to stderr, for whoever is watching, and a start that
# stops is a card not started, with why. `task start` reads the card again,
# and holds it when a card that blocks it is not done after all. A card is
# never started twice in one run, nor when it has a task on this machine
# already, nor when its merge is the last thing recorded of it here: Linear
# may still have such a card where it was, when it could not be moved. Nor
# is a slice started through the card it was sliced from when it is among
# the cards given and not ready itself: its own line says why, and a `task
# start` that could only hold it would ask Linear for nothing.
#
# CHAIN_FAILED is 1 when a card that was ready could not be started.
#   chain_start <the cards, as linear_blocks or linear_waiting prints them> <the home space, or ''>
#               [<the card whose merge freed them>]
CHAIN_FAILED=0
chain_start() {
  local found=$1 home=$2 merged=${3:-} teams lines sep=$'\x1f' kind card start space why of dir out rc line held stopped
  local tried=' ' left=' ' hold comment question options
  CHAIN_FAILED=0
  teams=$(chain_teams) || teams='{}'
  if ! lines=$(printf '%s' "$found" | jq -r --argjson teams "$teams" --arg home "$home" \
      --arg merged "$merged" --arg watch "ocnus's watch" "$CHAIN_VERDICTS" 2>/dev/null); then
    CHAIN_FAILED=1
    say "no card was started: what Linear said of the cards that wait is not something ocnus can read"
    return 0
  fi
  # The cards that are not ready, each of which has a line of its own.
  while IFS=$sep read -r kind card start space why hold comment question options; do
    [ "$kind" != skip ] || left+="$card "
  done <<< "$lines"
  while IFS=$sep read -r kind card start space why hold comment question options; do
    case $kind in
      skip)
        if [ -n "$merged" ] && [ -n "$hold" ] && [ -n "$comment" ]; then
          say "$card was not started: $why$(chain_tell "$merged" "$space" "$card" "$why" "$hold" "$comment" "$question" "$options")"
        else
          say "$card was not started: $why"
        fi
        continue
        ;;
      start) ;;
      *) continue ;;
    esac
    # A slice of a sliced card may be on the list itself: started once, and
    # not at all when its own line says it is not ready.
    case $tried in *" $start "*) continue ;; esac
    case $left in *" $start "*) continue ;; esac
    tried+="$start "
    of=''
    [ "$start" = "$card" ] || of=", the first open slice of $card"
    if ! dir=$(space_dir "$space" 2>/dev/null); then
      say "$start was not started: there is no space called '$space'"
      continue
    fi
    if chain_has_task "$dir" "$start"; then
      say "$start was not started: it has a task in '$space' already, though Linear has it as a card that waits"
      continue
    fi
    if chain_merged "$space" "$start"; then
      say "$start was not started: its merge is recorded in '$space', though Linear has it as a card that waits"
      continue
    fi
    say "Starting $start in '$space'$of" >&2
    rc=0
    # Nothing it runs may read the list of cards this loop is reading.
    out=$("$REPO/cli/ocnus" task start "$space" "$start" </dev/null 2>&1) || rc=$?
    [ -z "$out" ] || printf '%s\n' "$out" >&2
    if [ "$rc" = 0 ]; then
      say "$start was started$of"
      continue
    fi
    # Why it stopped is the line die printed, the last one. A card that was
    # held is one that still waits, and each card that holds it is on a line
    # of its own (held_message).
    stopped='' held=''
    while IFS= read -r line; do
      case $line in
        'ocnus: '*) stopped=$line ;;
        '  blocker   '*) held=${held:+$held, and }${line#  blocker   } ;;
      esac
    done <<< "$out"
    case $stopped in
      "ocnus: $start $HELD_SAYS"*)
        say "$start was not started$of: ${held:-a card that blocks it is not done yet}"
        ;;
      *)
        CHAIN_FAILED=1
        [ -n "$stopped" ] || stopped=${out##*$'\n'}
        stopped=$(first_sentence "$stopped")
        say "$start was not started$of: task start stopped${stopped:+: $stopped}"
        ;;
    esac
  done <<< "$lines"
}

# --- at a merge -------------------------------------------------------------

# Tell the human about a card that the merge of $1 freed in part, which
# another card still holds, and print what came of it, for the end of the
# card's line: a comment on it in Linear, and for a card a canceled card
# holds, the question recorded too (chain_ask). Neither stops anything: what
# could not be done is said instead.
#   chain_tell <the merged card> <the card's space> <card> <why it was not started>
#              <open|canceled> <the comment> <the question> <its options>
chain_tell() {
  local merged=$1 space=$2 card=$3 why=$4 held=$5 comment=$6 question=$7 options=$8 out made=0 told summary
  # In a subshell of its own: it stops, as die does, when Linear cannot make
  # the comment.
  if out=$(linear_comment "$card" "$comment" 2>&1); then
    made=1
  else
    out=$(first_sentence "$out")
    [ -n "$out" ] || out='linear_comment stopped without saying why'
  fi
  if [ "$held" != canceled ]; then
    if [ "$made" = 1 ]; then printf ' (a comment on it in Linear says so)'
    else printf ' (the comment on it in Linear was not made: %s)' "$out"
    fi
    return 0
  fi
  told='a comment on it in Linear asks you what to do'
  summary="$merged has merged, but ocnus's watch did not start $card: $why. Recorded by ocnus's watch."
  if [ "$made" = 1 ]; then
    summary+=" A comment on $card in Linear asks the same."
  else
    told="the comment on it in Linear was not made: $out"
    summary+=" The comment on $card in Linear that asks the same was not made: $out."
  fi
  if chain_ask "$space" "$card" "$summary" "$question" "$options"; then
    if [ "$made" = 1 ]; then printf ' (%s, and task log shows it waiting on you)' "$told"
    else printf ' (%s, but task log shows it waiting on you)' "$told"
    fi
  elif [ "$made" = 1 ]; then
    printf ' (%s, but the question could not be recorded, so task log does not show it)' "$told"
  else
    printf ' (%s, and the question could not be recorded, so task log does not show it)' "$told"
  fi
}

# Record the question ocnus's watch asks about a card a canceled card holds
# as a hand-off of the card's, step start and status needs-human, so that it
# waits on the human until the card starts or the human answers it. Only the
# watch records a start that is not done: `task handoff` refuses step start
# (handoff.sh). Each line is cut to fit HANDOFF_LINE_MAX. Nothing is recorded
# when the card's latest hand-off is the same question already, as when a
# later merge frees it in part again, or is its merge. It fails when the
# question is not waiting once it is done.
#   chain_ask <space> <card> <summary> <question> <options>
chain_ask() {
  local space=$1 card=$2 v id lines=()
  for v in "$3" "$4" "$5"; do
    v=$(plain_note "$v")
    [ "${#v}" -le "$HANDOFF_LINE_MAX" ] || v="${v:0:$((HANDOFF_LINE_MAX - 3))}..."
    lines+=("$v")
  done
  have_sqlite && store_ready || return 1
  [ "$(store "$STORE" "select coalesce((select step = 'start' and status = 'needs-human'
      and question is $(sql_str "${lines[1]}") from handoffs
    where space = $(sql_str "$space") and card = $(sql_str "$card") order by id desc limit 1), 0);")" != 1 ] ||
    return 0
  id=$(store_handoff --unless-merged "$space" "$card" start needs-human '' "${lines[0]}" '' "${lines[1]}" "${lines[2]}" '' '' '') ||
    return 1
  case $id in '' | *[!0-9]*) return 1 ;; esac
}

# Start the cards that the card $2, whose merge was just recorded in the
# space $1, was blocking, and print a line for each card started and each
# card not started, as chain_start does, for the merge's flags. It asks
# Linear once for the cards, and once more for each comment on a card another
# card still holds. It never stops what called it: what it could not do is a
# line too, and the catch-up starts what it missed.
#
# With the chain off, it does nothing. With no Linear key saved, it does
# nothing either, and says nothing: Linear is not used on this machine, which
# the note on the card's move says already.
#   merge_chain <space> <card ID, in upper case>
merge_chain() {
  local space=$1 card=$2 found
  if ! settings_load; then
    say "the cards $card was blocking were not looked for: $(first_sentence "$SETTINGS_WHY")"
    return 0
  fi
  [ "$SET_CHAIN" = true ] || return 0
  [ -n "${LINEAR_API_KEY:-}" ] || return 0
  # Only the last line is the answer: anything before it was said on stderr.
  if ! found=$(linear_blocks "$card" 2>&1); then
    say "the cards $card was blocking were not looked for: $(first_sentence "$found")"
    return 0
  fi
  found=${found##*$'\n'}
  [ "$(printf '%s' "$found" | jq -r '.cut' 2>/dev/null)" != true ] ||
    say "$card blocks more cards in Linear than ocnus reads at once, so some were not looked at"
  chain_start "$found" "$space" "$card"
}

# --- the catch-up -----------------------------------------------------------

# Start every card of a space's teams that waits and is ready, and print a
# line for each card started and each card not started, as chain_start does.
# It asks Linear once for every WAITING_PAGE cards that wait. It stops, as
# die does, when the space has no team or Linear cannot be asked.
#
# The human names the space, so every card starts in it. The watch names
# none, so a card whose team more than one space lists is not started: it
# cannot tell which one the human means.
#   ready_cards <space> <the space's folder> <named|watch>
ready_cards() {
  local name=$1 dir=$2 how=$3 keys team teams=() found home=$1
  keys=$(space_teams "$dir") || exit 1
  while IFS= read -r team; do [ -z "$team" ] || teams+=("$team"); done <<< "$keys"
  [ "${#teams[@]}" -gt 0 ] ||
    die "space '$name' has no Linear team, so there are no cards to start. Set it with: ocnus space team $name <team key>, like: ocnus space team $name ABC"
  found=$(linear_waiting "${teams[@]}") || exit 1
  if [ "$(printf '%s' "$found" | jq -r '.cards | length' 2>/dev/null)" = 0 ]; then
    say "No card of '$name' waits to start."
    return 0
  fi
  [ "$how" = named ] || home=''
  chain_start "$found" "$home"
}
