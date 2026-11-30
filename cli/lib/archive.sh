# Archiving closed cards in Linear, when the human turns it on. Sourced by
# cli/entourage.

# Linear's free plan stops making cards once 250 are not archived, and a card
# that is done stays in its team's lists until Linear's own auto-archive takes
# it, months later. With archiving on, recording a card's merge archives the
# card, once its move to Done has put it in a closed status, and every other
# closed card of the space's teams: done, canceled or a duplicate. An
# archived card is not deleted: it can still be opened by its ID, and
# restored from its team's archive. Archiving is off unless the settings file
# says "archive": true (settings.sh), which `linear archive on` writes.
#
# A card that has a parent card or sub-issues is archived with its family: the
# parent and its sub-issues, the slices it was cut into. A family is archived
# only once all of it is closed, since archiving a card archives its
# sub-issues with it: each slice, and then the parent. A family that is open
# anywhere, or deeper than a parent and its slices, is left as it is. The
# merge of a parent's last open slice closes the parent (linear.sh), so that
# merge archives the whole family.

# What `linear archive` takes after it.
TAKES_ARCHIVE='on or off, or nothing to say whether archiving is on (--json for programs)'

# --- the setting ------------------------------------------------------------

# entourage linear archive [on|off] [--json]: say whether archiving is on, or
# turn it on or off. --json prints it as one line for programs, with the file
# it is kept in, for a Herdr mod. on and off write "archive" into the
# settings file as profile_set writes a profile: everything is checked before
# the file is touched, and the new file is checked before it takes the old
# one's place, so a refusal or a failure leaves the file as it was.
linear_archive_cmd() {
  local usage="usage: entourage linear archive [on|off|--json]: it takes $TAKES_ARCHIVE"
  case $# in
    0) archive_show plain ;;
    1)
      case $1 in
        --json) archive_show json ;;
        on) archive_set true ;;
        off) archive_set false ;;
        *) die "'$1' is not on or off. entourage linear archive takes $TAKES_ARCHIVE." ;;
      esac
      ;;
    *) die "$usage" ;;
  esac
}

# Say whether archiving is on: plain, for a person, or json, for programs.
archive_show() {
  need_jq
  settings_check
  if [ "$1" = json ]; then
    printf '{"file":"%s","archive":%s}\n' "$(json_str "$SETTINGS")" "$SET_ARCHIVE"
  elif [ "$SET_ARCHIVE" = true ]; then
    say "Archiving is on: recording a card's merge archives it in Linear, and every other closed card of the space's teams. A sliced card is archived with its slices, once all of them are closed."
    say "Turn it off with: entourage linear archive off"
  else
    say "Archiving is off: a merged card stays in Done in Linear."
    say "Turn it on with: entourage linear archive on"
  fi
}

# Write "archive": true or false into the settings file. With no file yet,
# the new one starts from the defaults, so that it names every profile.
archive_set() {
  local want=$1 tmp ok=0
  need_jq
  settings_check
  mkdir -p "${SETTINGS%/*}"
  tmp=$SETTINGS.entourage.$$
  if { if [ -e "$SETTINGS" ]; then cat "$SETTINGS"; else settings_default; fi; } |
      jq --argjson on "$want" '.archive = $on' > "$tmp" 2>/dev/null &&
    [ "$(SETTINGS=$tmp; settings_load && printf '%s' "$SET_ARCHIVE")" = "$want" ] &&
    mv -f "$tmp" "$SETTINGS"; then
    ok=1
  fi
  rm -f "$tmp"
  [ "$ok" = 1 ] || die "could not change $SETTINGS, so it is as it was."
  settings_check
  if [ "$want" = true ]; then
    say "Archiving is on now. The next merge recorded archives its card in Linear, and every other closed card of the space's teams."
  else
    say "Archiving is off now. A merged card stays in Done in Linear."
  fi
}

# --- archiving at the merge -------------------------------------------------

# The merged card's question: its status, its parent with its status, and
# whether it has sub-issues.
ARCHIVE_CARD_QUERY='query($team: String!, $number: Float!) {
  issues(first: 1, filter: {team: {key: {eq: $team}}, number: {eq: $number}}) {
    nodes { id identifier state { name type } parent { identifier state { name type } }
      children(first: 1) { nodes { identifier } } }
  }
}'
# The kinds of status a closed card is in: done, and canceled, which is where
# a duplicate is too.
CLOSED_TYPES='["completed","canceled"]'
# One page of the closed cards of some teams, in the order they were made,
# as linear_open_cards pages through the open ones.
CLOSED_QUERY='query($teams: [String!], $types: [String!], $first: Int, $after: String) {
  issues(first: $first, after: $after, orderBy: createdAt,
      filter: {team: {key: {in: $teams}}, state: {type: {in: $types}}}) {
    nodes { id identifier state { name type } parent { identifier state { name type } }
      children(first: 1) { nodes { identifier } } }
    pageInfo { hasNextPage endCursor }
  }
}'
# How many sub-issues of a parent are read, to tell whether all are closed.
FAMILY_SUBS=50
# A family's question: the parent card, its status, whether it has a parent
# of its own, and its sub-issues, each with its status and whether it has
# sub-issues of its own. It is asked once for each family, not for each card
# on a page of closed cards: a hundred cards with fifty sub-issues each would
# cost more than Linear lets one question cost.
FAMILY_QUERY='query($team: String!, $number: Float!) {
  issues(first: 1, filter: {team: {key: {eq: $team}}, number: {eq: $number}}) {
    nodes { id identifier state { name type } parent { identifier }
      children(first: '$FAMILY_SUBS') {
        nodes { id identifier state { name type } children(first: 1) { nodes { identifier } } }
        pageInfo { hasNextPage } } }
  }
}'
# Archive one card. Without trash, so it is archived, not deleted.
ARCHIVE_MUTATION='mutation($id: String!) { issueArchive(id: $id) { success } }'

# Whether a card, in the answer to the merged card's question or on a page
# of closed cards, is to be archived. why is why it is left as it is, or null
# when it is to be archived, alone or with its family; family is the ID of
# its family's parent, which is its own parent when it is a slice and itself
# when it has sub-issues, or null when it has neither. A slice whose parent
# is open is left without asking about the family. A card whose id, ID,
# status, parent or sub-issues cannot be read did not come from Linear, so
# the whole answer is unreadable and nothing is archived on its say; a card
# is never just left out. A status's name is anyone's text, so a control
# character in it becomes a space, as `task ls` does, and the why stays on
# one line.
ARCHIVE_WHY='
  def plain: explode | map(if . < 32 or (. > 126 and . < 160) then 32 else . end) | implode;
  def is_card_id: (.identifier | type) == "string" and (.identifier | test("^[A-Za-z][A-Za-z0-9]*-[0-9]+$"));
  def closed: .state.type | . == "completed" or . == "canceled";
  def status: (.state.name // .state.type) | tostring | plain;
  def why:
    if (.id | type) != "string" or (.id | test("^\\S+$") | not) or (is_card_id | not)
      or (.state | type) != "object" or (.state.type | type) != "string"
      or (.children | type) != "object" or (.children.nodes | type) != "array"
      or (.parent != null and ((.parent | type) != "object" or (.parent | is_card_id | not)
        or (.parent.state | type) != "object" or (.parent.state.type | type) != "string"))
    then error("unreadable")
    elif (closed | not) then "it is in \(status), which is not closed"
    elif .parent != null and (.parent | closed | not)
      then "its parent \(.parent.identifier | ascii_upcase) is in \(.parent | status), which is not closed"
    else null end;
  def family:
    if .parent != null then .parent.identifier | ascii_upcase
    elif (.children.nodes | length) > 0 then .identifier | ascii_upcase
    else null end;'

# From the answer to FAMILY_QUERY, on stdin, what to do with a family: the
# cards to archive, in order, each slice in Linear's order and then the
# parent, as {"cards": [{"card": "ABC-123", "id": <Linear's id>}]}; or why
# the family is left as it is, as {"why": <the rest of a sentence about the
# parent>}, such as "is in In Progress, which is not closed". A family is
# archived only when the parent is closed and is no one's sub-issue, every
# one of its sub-issues is closed and has none of its own, and Linear has
# listed them all. An answer that cannot be read did not come from Linear.
FAMILY_PLAN='
  def plain: explode | map(if . < 32 or (. > 126 and . < 160) then 32 else . end) | implode;
  def card_id: if (.identifier | type) != "string" or (.identifier | test("^[A-Za-z][A-Za-z0-9]*-[0-9]+$") | not)
    then error("unreadable") else .identifier | ascii_upcase end;
  def read: if (.id | type) != "string" or (.id | test("^\\S+$") | not)
      or (.state | type) != "object" or (.state.type | type) != "string"
      or (.children | type) != "object" or (.children.nodes | type) != "array"
    then error("unreadable") else . end;
  def closed: .state.type | . == "completed" or . == "canceled";
  if (.issues.nodes | type) != "array" then error("no list of cards")
  elif (.issues.nodes | length) == 0 then {why: "is not a card the saved key can see"}
  else .issues.nodes[0] | read
    | if (.children.pageInfo.hasNextPage | type) != "boolean"
        or (.parent != null and (.parent | type) != "object")
      then error("unreadable") else . end
    | {card: card_id, id} as $parent
    | [.children.nodes[] | read | {card: card_id, id, closed: closed, deep: ((.children.nodes | length) > 0)}] as $subs
    | [$subs[] | select(.closed | not) | .card] as $open
    | if (closed | not) then {why: "is in \((.state.name // .state.type) | tostring | plain), which is not closed"}
      elif .parent != null then {why: "is itself a sub-issue of \((.parent.identifier // "another card") | tostring | plain)"}
      elif .children.pageInfo.hasNextPage then {why: "has more than '$FAMILY_SUBS' sub-issues, more than entourage reads"}
      elif ($open | length) > 0
        then {why: "has \($open | length) of its \($subs | length) slices still open (\($open | join(", ")))"}
      elif any($subs[]; .deep)
        then {why: "has a slice with sub-issues of its own (\([$subs[] | select(.deep) | .card] | first))"}
      else {cards: ([$subs[] | {card, id}] + [$parent])}
      end
  end'

# The variables of a question about one card, by its team and number, or
# stop and say why.
#   archive_vars <card ID>
archive_vars() {
  jq -cn --arg team "${1%-*}" --arg number "${1##*-}" \
    '{team: $team, number: ($number | tonumber)}' 2>/dev/null ||
    die "'$1' is not a card ID like ABC-122."
}

# What to do with the merged card, as one line of JSON, or stop and say why:
#   {"id": <Linear's id for it>, "why": <why it is left as it is, or null>,
#    "family": <its family's parent, or null>}
#   archive_card_plan <key> <card ID, in upper case>
archive_card_plan() {
  local key=$1 card=$2 vars data plan
  vars=$(archive_vars "$card") || exit 1
  data=$(linear_ask "$key" "$ARCHIVE_CARD_QUERY" "$vars") || exit 1
  plan=$(printf '%s' "$data" | jq -c "$ARCHIVE_WHY"'
    if (.issues.nodes | type) != "array" then error("no list of cards")
    elif (.issues.nodes | length) == 0 then "none"
    else .issues.nodes[0] | {id, why: why, family: family} end' 2>/dev/null) || plan=
  case $plan in
    '{'*) printf '%s\n' "$plan" ;;
    '"none"') die "Linear has no card $card that the saved key can see." ;;
    *) die "Linear's answer was not one entourage can read." ;;
  esac
}

# What to do with a family, by FAMILY_PLAN, as one line of JSON, or stop and
# say why.
#   family_plan <key> <the family's parent, in upper case>
family_plan() {
  local key=$1 card=$2 vars data plan
  vars=$(archive_vars "$card") || exit 1
  data=$(linear_ask "$key" "$FAMILY_QUERY" "$vars") || exit 1
  plan=$(printf '%s' "$data" | jq -c "$FAMILY_PLAN" 2>/dev/null) || plan=
  case $plan in
    '{'*) printf '%s\n' "$plan" ;;
    *) die "Linear's answer was not one entourage can read." ;;
  esac
}

# Why a card of a family that is left as it is was not archived, from why
# the family is left, which is about its parent: about the card itself when
# it is the parent, and else about its parent.
#   family_why <card ID> <the family's parent> <why, from FAMILY_PLAN>
family_why() {
  if [ "$1" = "$2" ]; then printf 'it %s' "$3"
  else printf 'its parent %s %s' "$2" "$3"
  fi
}

# The closed cards of some teams, but for the merged card and its family, as
# one line of JSON, or stop and say why. They are taken a family at a time,
# in the order of the first of each that is listed, so that each family is
# asked about once:
#   {"more": <whether Linear had more than it was asked for>,
#    "units": [{"card": "ABC-1", "id": <Linear's id>, "why": <or null>},
#              {"family": "ABC-7", "cards": ["ABC-8", "ABC-7"]}]}
# A card with no family, or one left as it is without asking about its
# family, such as a slice whose parent is open, is a unit of its own; the
# rest are their family's, with the cards of it that are listed.
# Every page is fetched before a card is archived, since a card archived
# drops out of the pages after it. Past LINEAR_PAGES pages, the cards listed
# so far are the list, and the next merge lists the rest.
#   archive_closed_cards <key> <the teams, as a JSON list> <card ID> <its family's parent, or nothing>
archive_closed_cards() {
  local key=$1 teams=$2 card=$3 family=${4:-} vars data pages='' after='' more asked=0 rest=false list
  while :; do
    asked=$((asked + 1))
    [ "$asked" -le "$LINEAR_PAGES" ] || { rest=true; break; }
    vars=$(jq -cn --argjson teams "$teams" --argjson types "$CLOSED_TYPES" --argjson first "$LINEAR_PAGE" \
      --arg after "$after" \
      '{teams: $teams, types: $types, first: $first, after: (if $after == "" then null else $after end)}')
    data=$(linear_ask "$key" "$CLOSED_QUERY" "$vars") || exit 1
    pages+=$data$'\n'
    more=$(printf '%s' "$data" | jq -r '.issues.pageInfo.hasNextPage == true' 2>/dev/null) ||
      die "Linear's answer was not one entourage can read."
    [ "$more" = true ] || break
    after=$(printf '%s' "$data" | jq -r '.issues.pageInfo.endCursor | strings' 2>/dev/null) || after=
    [ -n "$after" ] ||
      die "Linear said it had more closed cards but not where the next ones start."
  done
  # A card on two pages is listed once, where it came first.
  list=$(printf '%s' "$pages" | jq -cs --arg card "$card" --arg family "$family" --argjson rest "$rest" "$ARCHIVE_WHY"'
    if any(.[]; (.issues.nodes | type) != "array") then error("no list of cards") else . end
    | [.[].issues.nodes[]]
    | if any(.[]; (.identifier | type) != "string") then error("unreadable") else . end
    | reduce .[] as $c ({seen: {}, cards: []};
        if .seen[$c.identifier] then . else .seen[$c.identifier] = true | .cards += [$c] end)
    | {more: $rest,
       units: ([.cards[] | {card: (.identifier | ascii_upcase), id, why: why, family: family}
                | select(.card != $card and .family != $family)]
         | reduce .[] as $c ({units: [], at: {}};
             if $c.why != null or $c.family == null then .units += [{card: $c.card, id: $c.id, why: $c.why}]
             elif .at[$c.family] != null then .at[$c.family] as $i | .units[$i].cards += [$c.card]
             else .at[$c.family] = (.units | length) | .units += [{family: $c.family, cards: [$c.card]}]
             end)
         | .units)}' 2>/dev/null) ||
    die "Linear's answer was not one entourage can read."
  printf '%s\n' "$list"
}

# Archive one card, and read Linear's word that it did, or stop and say why.
#   archive_card <key> <Linear's id for the card>
archive_card() {
  local data
  data=$(linear_ask "$1" "$ARCHIVE_MUTATION" "$(jq -cn --arg id "$2" '{id: $id}')") || exit 1
  [ "$(printf '%s' "$data" | jq -r '.issueArchive.success' 2>/dev/null)" = true ] ||
    die "Linear did not say it archived the card."
}

# Archive cards in order, one "<card ID><tab><Linear's id>" a line, until one
# fails. Each card archived adds one to ARCHIVE_COUNT, and with say, it says
# so. At the first that fails it says why, naming the card, sets
# ARCHIVE_STOPPED to it and returns 1: the cards after it are not tried.
#   archive_cards <key> <the cards> [say]
archive_cards() {
  local key=$1 c id out
  while IFS=$'\t' read -r c id; do
    [ -n "$c" ] || continue
    if out=$(archive_card "$key" "$id" 2>&1); then
      ARCHIVE_COUNT=$((ARCHIVE_COUNT + 1))
      [ "${3:-}" != say ] || say "$c archived in Linear"
    else
      say "$c was not archived in Linear: $(first_sentence "$out")"
      ARCHIVE_STOPPED=$c
      return 1
    fi
  done <<< "$2"
}

# The cards of a family plan that is to be archived, as archive_cards takes
# them.
#   family_cards <a plan from family_plan>
family_cards() { printf '%s' "$1" | jq -r '.cards[] | .card + "\t" + .id'; }

# Archive the merged card, with its family when it has one, and the other
# closed cards of the space's teams, once the merge is recorded and the card
# moved to Done, when archiving is on; with it off, Linear is asked nothing.
# The merged card's family is asked about after the moves, so a merge that
# closed the last open slice, and with it the parent, finds the family closed.
# The merge is recorded by now, so this never stops: each part that can stop
# runs in a subshell of its own. It says one line for each card it archives
# at the merge, and for each card it leaves as it is, the card's ID and then
# why, in the first sentence of it, and one line with how many other closed
# cards it archived. The first call to Linear that fails ends it, naming the
# card it was on: a key that cannot write, or a Linear out of reach, would
# fail every card after it the same way, and each call waits for Linear, so
# going on could keep the hand-off for minutes. The next merge tries again.
# It returns 1 when a card was not archived.
#   linear_archive_note <space> <card ID, in upper case>
linear_archive_note() {
  local project=$1 card=$2 key plan id why family='' fam teams shown list each kind c cards
  local stopped='' rc=0 more noun line
  ARCHIVE_COUNT=0 ARCHIVE_STOPPED=
  if ! settings_load; then
    say "$card was not archived in Linear: $(first_sentence "$SETTINGS_WHY")"
    return 1
  fi
  [ "$SET_ARCHIVE" = true ] || return 0
  # The merged card, with its family when it has one.
  if ! key=$( { linear_tools && linear_saved_key; } 2>&1); then
    stopped=$key
  elif ! plan=$(archive_card_plan "$key" "$card" 2>&1); then
    stopped=$plan
  else
    id=$(printf '%s' "$plan" | jq -r '.id')
    why=$(printf '%s' "$plan" | jq -r '.why // empty')
    family=$(printf '%s' "$plan" | jq -r '.family // empty')
    if [ -n "$why" ]; then
      say "$card was not archived in Linear: $why"
      rc=1
    elif [ -z "$family" ]; then
      archive_cards "$key" "$card"$'\t'"$id" say || true
    elif ! fam=$(family_plan "$key" "$family" 2>&1); then
      stopped=$fam
    elif why=$(printf '%s' "$fam" | jq -r '.why // empty') && [ -n "$why" ]; then
      say "$card was not archived in Linear: $(family_why "$card" "$family" "$why")"
      rc=1
    else
      archive_cards "$key" "$(family_cards "$fam")" say || true
    fi
  fi
  if [ -n "$stopped" ]; then
    say "$card was not archived in Linear: $(first_sentence "$stopped")"
    ARCHIVE_STOPPED=$card
  fi
  if [ -n "$ARCHIVE_STOPPED" ]; then
    say "The other closed cards were not archived in Linear: archiving stopped at $ARCHIVE_STOPPED, and the next merge tries again"
    return 1
  fi
  # The other closed cards of the space's teams, but for the merged card's
  # family, which is dealt with above.
  if ! teams=$( { dir=$(space_dir "$project") && space_teams "$dir"; } 2>&1); then
    say "The other closed cards were not archived in Linear: $(first_sentence "$teams")"
    return 1
  fi
  if [ -z "$teams" ]; then
    say "The other closed cards were not archived in Linear: space '$project' has no Linear team"
    return "$rc"
  fi
  teams=$(printf '%s\n' "$teams" | jq -Rcn '[inputs]')
  shown=$(printf '%s' "$teams" | jq -r 'join(", ")')
  if ! list=$(archive_closed_cards "$key" "$teams" "$card" "$family" 2>&1); then
    say "The other closed cards of $shown were not archived in Linear: $(first_sentence "$list")"
    return 1
  fi
  more=$(printf '%s' "$list" | jq -r '.more')
  # One line for each card on its own: card, its ID, Linear's id for it, and
  # why it is left, when it is. The why comes last, so that an empty one is
  # no field at all. And one for each family: family, its parent's ID, and the
  # IDs of its cards that were listed.
  each=$(printf '%s' "$list" | jq -r '.units[]
    | if .family then ["family", .family, (.cards | join(" "))] else ["card", .card, .id, (.why // "")] end
    | join("\t")')
  ARCHIVE_COUNT=0
  while IFS=$'\t' read -r kind c id why; do
    [ -n "$c" ] || continue
    if [ "$kind" = family ]; then
      cards=$id
      if ! fam=$(family_plan "$key" "$c" 2>&1); then
        say "$c was not archived in Linear: $(first_sentence "$fam")"
        ARCHIVE_STOPPED=$c rc=1
        break
      fi
      why=$(printf '%s' "$fam" | jq -r '.why // empty')
      if [ -n "$why" ]; then
        for id in $cards; do say "$id was not archived in Linear: $(family_why "$id" "$c" "$why")"; done
        rc=1
      elif ! archive_cards "$key" "$(family_cards "$fam")"; then
        rc=1
        break
      fi
    elif [ -n "$why" ]; then
      say "$c was not archived in Linear: $why"
      rc=1
    elif ! archive_cards "$key" "$c"$'\t'"$id"; then
      rc=1
      break
    fi
  done <<< "$each"
  noun=cards
  [ "$ARCHIVE_COUNT" != 1 ] || noun=card
  line="Archived $ARCHIVE_COUNT other closed $noun of $shown in Linear"
  if [ -n "$ARCHIVE_STOPPED" ]; then line="$line, and stopped at $ARCHIVE_STOPPED: the next merge tries the rest"
  elif [ "$more" = true ]; then line="$line; Linear has more, which the next merge archives"
  fi
  say "$line"
  return "$rc"
}
