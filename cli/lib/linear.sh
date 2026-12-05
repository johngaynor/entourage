# Linear: the one place ocnus talks to Linear. Sourced by cli/ocnus.

# Cards live in Linear. An agent reaches them through its own Linear tools.
# ocnus reaches them here, with a Linear API key the human saves once, so
# that listing cards needs no agent and a Linear step goes the same way on
# every run.
#
# Linear is asked through its GraphQL API with curl, and its answers are read
# with jq. The rest of ocnus needs neither, so a command here says which
# one is missing.

LINEAR_URL=https://api.linear.app/graphql
# The key is one of ocnus's variables, LINEAR_API_KEY. It comes from the
# environment, or from ocnus's env file ($ENV_FILE), which cli/ocnus
# has read by now and `linear key` writes.
#
# What a key is made of. Linear's are lin_api_ and then letters and digits. A
# key with a quote, a backslash or a space in it is not one, and could not be
# handed to curl as a line of its config.
KEY_RE='^[A-Za-z0-9_.-]+$'
# How many seconds to wait for Linear before giving up.
LINEAR_WAIT=20
# Where the human makes a key.
KEY_PLACE='Linear, under Settings, Account, Security & access, Personal API keys'
# What is said of a LINEAR_API_KEY that does not hold a key at all.
NOT_A_KEY="LINEAR_API_KEY does not hold a Linear API key. Check your environment and $ENV_FILE, or save a new key with: ocnus linear key"
# How linear_ask exits when Linear rejects the key, so that `status` can tell
# it from Linear out of reach. It exits 1, as die does, for everything else.
KEY_REJECTED=2

# Stop unless the two programs every Linear command needs are here.
linear_tools() {
  local tool
  for tool in curl jq; do
    command -v "$tool" >/dev/null 2>&1 ||
      die "$tool is not installed, and ocnus needs it to ask Linear anything. Install it, then run this again."
  done
}

# Put one question to Linear and print its answer as it came, then the HTTP
# status on a last line of its own.
#   linear_post <key> <query> [<the query's variables, as JSON>]
# The key goes to curl on stdin, as a line of its config: other programs on
# the machine can read a command's arguments, and cannot read its stdin. It
# stops, as die does, only when the question cannot be put together or Linear
# cannot be reached. What Linear answered is for the caller to judge.
linear_post() {
  local key=$1 query=$2 vars=${3:-} body out code=0 said
  [ -n "$vars" ] || vars='{}'
  body=$(jq -cn --arg q "$query" --argjson v "$vars" '{query: $q, variables: $v}') ||
    die "could not put a question to Linear together."
  # --disable has to be curl's first argument. It keeps a person's ~/.curlrc
  # from changing how Linear's answers are read, as -init /dev/null does for
  # sqlite3 in handoff.sh: a --fail or --include there would make a rejected
  # key look like the network, or a good answer unreadable. The key's own
  # --config - is still read.
  out=$(printf 'header = "Authorization: %s"\n' "$key" |
    curl --disable --silent --show-error --max-time "$LINEAR_WAIT" --config - \
      --header 'Content-Type: application/json' --data-binary "$body" \
      --write-out '\n%{http_code}' "$LINEAR_URL" 2>&1) || code=$?
  if [ "$code" -ne 0 ]; then
    said=$(printf '%s\n' "$out" | grep -m 1 '^curl: ') || said=
    die "could not reach Linear${said:+ ($said)}. Check the network, then run this again."
  fi
  printf '%s' "$out"
}

# Ask Linear one thing and print the data it answers with, as one line of JSON.
#   linear_ask <key> <query> [<the query's variables, as JSON>]
# It asks through linear_post. The ways this fails are told apart, because
# what the human does next differs: check the network, or replace the key. A
# rejected key also has an exit code of its own, KEY_REJECTED; every other
# failure exits 1.
linear_ask() {
  local key=$1 out status said
  # linear_post has said why on stderr when it stops.
  out=$(linear_post "$@") || exit 1
  # curl ends what it prints with the HTTP status, on a line of its own.
  status=${out##*$'\n'}
  out=${out%$'\n'*}
  # A key Linear does not know: a 401, whatever comes with it.
  [ "$status" != 401 ] || key_rejected
  # Linear's API always answers with JSON, so an empty answer did not come
  # from it. It is stopped here, before jq judges it: jq 1.6 exits zero for
  # -e when it is given no JSON at all, so the tests below would pass on it.
  case $out in
    *[![:space:]]*) ;;
    *) die "Linear's answer was empty, with HTTP status $status. Something between this machine and Linear may be answering for it: check the network, then run this again." ;;
  esac
  # Linear's own word for a key it does not know, at any status. A 403 counts
  # only when it is Linear's own answer: a page from a proxy or a firewall
  # says nothing about the key, and a new key would not get past it.
  if { [ "$status" = 403 ] && printf '%s' "$out" | jq -e 'type == "object" and has("errors")' >/dev/null 2>&1; } ||
    [ "$(printf '%s' "$out" | jq -r '[.errors[]?.extensions | ((.type // "") + " " + (.code // "")) | test("authentication"; "i")] | any' 2>/dev/null)" = true ]; then
    key_rejected
  fi
  said=$(printf '%s' "$out" | jq -r '.errors[0].message // empty' 2>/dev/null) || said=
  [ -z "$said" ] || die "Linear answered with an error: ${said//"$key"/<the key>}"
  # An answer that is not JSON did not come from Linear's API.
  [ "$status" = 200 ] || printf '%s' "$out" | jq -e . >/dev/null 2>&1 ||
    die "something between this machine and Linear answered for it, with HTTP status $status. Check the network, then run this again."
  [ "$status" = 200 ] || die "Linear answered with HTTP status $status and no result. Try again in a minute."
  printf '%s' "$out" | jq -ce '.data // empty' 2>/dev/null ||
    die "Linear's answer was not one ocnus can read. Something between this machine and Linear may be answering for it."
}

# Stop as die does, saying Linear rejected the key, with the exit code that
# says so.
key_rejected() {
  printf 'ocnus: Linear rejected the key. Make a new one in %s, then save it with: ocnus linear key\n' "$KEY_PLACE" >&2
  exit "$KEY_REJECTED"
}

# Print the key ocnus has been given, or stop and say how to save one.
linear_saved_key() {
  local key=${LINEAR_API_KEY:-}
  [ -n "$key" ] ||
    die "no Linear key is saved, so ocnus cannot read Linear. Make one in $KEY_PLACE, then save it with: ocnus linear key"
  [[ $key =~ $KEY_RE ]] || die "$NOT_A_KEY"
  printf '%s' "$key"
}

# The question that tells whose a key is. `linear key` asks it before it saves
# a key, and `status` asks it of the saved one.
VIEWER_QUERY='query { viewer { id name } }'

# Whether the saved key works, for `status` to say. It asks Linear whose the
# key is, as `linear key` does, but it never stops: what it found is in how it
# returns, as with linear_card_known.
#   linear_key_state
# It returns:
#   0  the key works; its owner's name is on stdout, with every control
#      character made a space, as `task ls` does for titles
#   1  Linear rejected the key, or LINEAR_API_KEY does not hold a key; why is
#      on stderr
#   2  no key is saved, so nothing was asked
#   3  the key could not be checked; why is on stderr
# Only 1 says the key is bad. 3 says nothing of it: curl or jq is missing,
# Linear is out of reach, or something else answered in its place.
linear_key_state() {
  local key=${LINEAR_API_KEY:-} tool data rc=0
  [ -n "$key" ] || return 2
  # Not a key, whether or not curl and jq are here to ask Linear about it.
  [[ $key =~ $KEY_RE ]] || { printf '%s\n' "$NOT_A_KEY" >&2; return 1; }
  for tool in curl jq; do
    command -v "$tool" >/dev/null 2>&1 || { printf '%s is not installed\n' "$tool" >&2; return 3; }
  done
  # linear_ask stops with its own message, on stderr, when it cannot ask.
  data=$(linear_ask "$key" "$VIEWER_QUERY") || rc=$?
  case $rc in
    0) ;;
    "$KEY_REJECTED") return 1 ;;
    *) return 3 ;;
  esac
  # As in linear_key: an answer that names nobody did not come from Linear.
  [ -n "$(printf '%s' "$data" | jq -r '.viewer.id | strings' 2>/dev/null)" ] ||
    { printf "Linear's answer did not say whose key it is\n" >&2; return 3; }
  printf '%s' "$data" |
    jq -r 'def plain: explode | map(if . < 32 or (. > 126 and . < 160) then 32 else . end) | implode;
      .viewer.name | strings | plain' 2>/dev/null || true
}

# The change that tells whether a key may change cards. Linear's API has no
# field that says what a personal key may do, so it is asked to change a card
# that cannot exist, the nil UUID, with nothing in the change. A key without
# Write permission is refused for want of the write scope; a key with it is
# told there is no such card. Nothing is changed either way.
WRITE_QUERY='mutation { issueUpdate(id: "00000000-0000-0000-0000-000000000000", input: {}) { success } }'

# What is said of a key that can read cards but not change them, by `status`
# as a problem and by `linear key` once it has saved such a key.
NO_WRITE_WHY="The key can read cards but not change them, so linear type, linear section, linear slices, linear block and linear move fail with it. Make a key with Write permission in $KEY_PLACE, then save it with: ocnus linear key"

# How Linear's answer to WRITE_QUERY reads, as one word and what follows it:
#   cannot  a refusal: an error of type or code forbidden, or one whose
#           message names the write scope
#   can     an error saying there is no such card
#   error   another error; Linear's message for the first one follows
#   none    no error at all
# It prints nothing for what is not JSON. It needs PLAIN_DEF before it.
WRITE_VERDICT='
  def message: .message? | strings // "";
  def kind: [.extensions.type?, .extensions.code?] | map(strings) | join(" ");
  def said: message + " " + (.extensions.userPresentableMessage? | strings // "");
  (if type == "object" then [.errors[]? | objects] else [] end) as $errors
  | if any($errors[]; (kind | test("forbidden"; "i"))
        or (message | test("scope"; "i") and test("write"; "i")))
    then "cannot"
    elif any($errors[]; said | test("not found|could not find"; "i")) then "can"
    elif ($errors | length) > 0 then "error " + ($errors[0] | message | plain)
    else "none" end'

# Whether a key Linear knows may change cards, for `status` and `linear key`
# to say. It asks WRITE_QUERY, and never stops: what it found is in how it
# returns, as with linear_key_state.
#   linear_key_writes <key>
# It returns:
#   0  the key can change cards
#   1  it cannot
#   3  that was not checked; why is on stderr, with any key in what Linear
#      said shown as <the key>
# Only Linear's own answer decides, at any HTTP status: a 403 that names the
# write scope is a refusal, not a rejected key, since the key has said whose
# it is by now.
linear_key_writes() {
  local key=$1 out status verdict
  # linear_post prints nothing on stdout when it stops, only why on stderr.
  if ! out=$(linear_post "$key" "$WRITE_QUERY" 2>&1); then
    printf '%s\n' "$(first_sentence "$out")" >&2
    return 3
  fi
  status=${out##*$'\n'}
  out=${out%$'\n'*}
  # What jq prints decides, not how it exits: jq 1.6 exits zero when it is
  # given no JSON at all.
  verdict=$(printf '%s' "$out" | jq -r "$PLAIN_DEF$WRITE_VERDICT" 2>/dev/null) || verdict=
  case $verdict in
    can) return 0 ;;
    cannot) return 1 ;;
    none) printf "Linear's answer did not say whether the key can change cards\n" >&2 ;;
    'error '*) verdict=${verdict#error }
      printf 'Linear answered with an error%s\n' "${verdict:+: ${verdict//"$key"/<the key>}}" >&2 ;;
    *) printf 'something between this machine and Linear answered for it, with HTTP status %s\n' "$status" >&2 ;;
  esac
  return 3
}

# The kinds of status an open card is in, as Linear names them, in the order
# Linear shows them. A card that is done, cancelled or a duplicate is in one
# of the other kinds, and is never asked for.
OPEN_TYPES='["triage","backlog","unstarted","started"]'
# How many cards to ask for at a time, and how many times to ask before
# deciding that Linear will never say it has no more.
LINEAR_PAGE=100
LINEAR_PAGES=50
# For `task ls --json`: how many cards one question about blockers asks
# about, and how many of each card's relations it reads. Linear caps what one
# question may cost, and a list inside a list counts once for each card it is
# asked of, however few it holds (SLICE_RELATIONS), so both are kept small. A
# card with more relations than are read may have blockers that were not
# read, which the list says of it.
LIST_BLOCKED=50
LIST_RELATIONS=20

# The teams Linear knows of those asked for, their open statuses, and one page
# of their open cards, with when each was last changed. Linear pages through
# the cards in the order it is asked for, each page starting where the last
# ended. That order is when each card was made, which nothing changes: in the
# order they were last changed, a card edited while the pages are fetched
# would move onto a page already fetched, and never be listed. Each card
# comes with Linear's own id for it, its parent, and the first of the
# relations that name it as the related card. That one tells whether any
# card is related to it at all, and so whether one may block it: the
# blockers themselves are asked for afterwards, of those cards alone
# (LIST_BLOCKERS_QUERY), since reading them here would cost every card on the
# page a list of them.
LIST_QUERY='query($teams: [String!], $types: [String!], $first: Int, $after: String) {
  teams(filter: {key: {in: $teams}}) { nodes { key } }
  workflowStates(first: 250, filter: {team: {key: {in: $teams}}, type: {in: $types}}) {
    nodes { name type position team { key } }
  }
  issues(first: $first, after: $after, orderBy: createdAt,
      filter: {team: {key: {in: $teams}}, state: {type: {in: $types}}}) {
    nodes { id identifier title url updatedAt state { name type position }
      parent { id identifier title }
      inverseRelations(first: 1) { nodes { id } } }
    pageInfo { hasNextPage endCursor }
  }
}'

# One page of the sub-issues of some cards, the parents the open cards name,
# by Linear's own ids for them: every sub-issue, whatever its status and its
# team, with when it was made, the kind of status it is in and which of the
# cards it is a sub-issue of. All the parents are asked about in one
# question, which is paged through as the list is, in the order the
# sub-issues were made, so that no parent's count stops short.
LIST_SUBS_QUERY='query($parents: [ID!], $first: Int, $after: String) {
  issues(first: $first, after: $after, orderBy: createdAt, filter: {parent: {id: {in: $parents}}}) {
    nodes { identifier createdAt state { type } parent { id } }
    pageInfo { hasNextPage endCursor }
  }
}'

# The relations of some cards, by Linear's own ids for them, that name each
# as the related card, as CARD_BLOCKERS_READ reads them for one card, with
# the other card's title too. Those of the kind "blocks" name a card that
# blocks it. Whether a card has more of them than were read comes with them.
LIST_BLOCKERS_QUERY='query($ids: [ID!], $first: Int) {
  issues(first: $first, filter: {id: {in: $ids}}) {
    nodes { id
      inverseRelations(first: '$LIST_RELATIONS') { nodes { type issue { identifier title state { name type } } } pageInfo { hasNextPage } } }
  }
}'

# From the pages of the list (as for LIST_SHAPE, on stdin), what `task ls
# --json` asks Linear next, by Linear's own ids: parents, the cards whose
# sub-issues to read, which are the parents the cards name; and ids, the
# cards whose blockers to read, which are the cards that some card is related
# to and the parents of the cards in a not-started status, since a card that
# blocks its parent holds such a card too. Each id is there once.
LIST_ASK='
  [.[].list.issues.nodes[]?] as $cards
  | {parents: ([$cards[] | .parent.id? | strings] | unique),
     ids: ([$cards[]
            | (select((.inverseRelations.nodes? // []) | length > 0) | .id?),
              (select(.state.type? == "unstarted") | .parent.id?)
            | strings] | unique)}'

# Turn what Linear answered (on stdin, a line of JSON for each answer, under
# a name that says which question it answers: list for a page of the list,
# subs for a page of sub-issues and blockers for an answer about blockers)
# into the list: every open status, in Linear's order, with its cards. Teams
# often share a status name; a status of one name and kind is one group,
# whichever teams have it. $space, $teams, $types and $detail are given by
# the caller.
#   - Under each status the card changed last comes first. Cards changed at
#     the same moment keep the order Linear gave them in.
#   - Should a card come on two pages, the first copy is kept.
#   - The statuses are the ones the first page names, and any a card is in
#     that it did not, such as one made while the pages were fetched, so that
#     no card is dropped for want of a group.
#   - A closed status is never listed, should Linear send one.
# A card is its id, title and url. When $detail is true, it also says where
# it stands, from the other two questions' answers:
#   - parent is the card it is a sub-issue of, with how many sub-issues that
#     card has and how many of them are done, which is in a completed status.
#     Every sub-issue counts, whatever its status. place is where the card
#     comes among them, from 1, in the order they were made, the order
#     READ_SHAPE gives subIssues in; it is null should the card not be among
#     them, as when its parent changed between the questions. Both are null
#     for a card with no parent.
#   - blockedBy is the cards that block it, done or not, as READ_SHAPE gives
#     them, and none for a card no card is related to.
#   - held is whether `task start` would hold it, by the test card_branch
#     applies (task.sh): it is in a not-started status, and a card that
#     blocks it or its parent is not done. waitsOn is those cards, its own
#     blockers and then its parent's, each once, and none when it is not held.
#   - blockersCut is true when blockers may be missing from that: the card
#     has more relations than were read, or its parent has, when the parent's
#     can hold it, or Linear's answer left one of the two out.
# A sub-issue or a blocker that is not in the form Linear gives it in did not
# come from Linear, so nothing is listed. The list's own pages are read as
# they always were: a card with no parent or relations in the answer has
# neither.
LIST_SHAPE='
  def text: if type == "string" then . else error("unreadable") end;
  def nodes: if (.issues.nodes | type) == "array" then .issues.nodes[] else error("unreadable") end;
  def status: if type == "object" then {name: (.name | text), type: (.type | text)} else error("unreadable") end;
  ($types | to_entries | map({key: .value, value: .key}) | from_entries) as $rank
  | [.[] | .list | values] as $pages
  | $pages[0] as $first
  | ([$pages[].issues.nodes[]] | to_entries | unique_by(.value.identifier)
      | sort_by([.value.updatedAt, -.key]) | reverse | map(.value)) as $cards
  | ([.[] | .subs | values | nodes
        | {id: (.identifier | text), at: (.createdAt | text), done: ((.state.type | text) == "completed"),
           of: (.parent.id | text)}]
      | to_entries | unique_by(.value.id) | sort_by([.value.at, .key]) | map(.value)
      | group_by(.of) | map({key: .[0].of, value: .}) | from_entries) as $subs
  | ([.[] | .blockers | values | nodes
        | {key: (.id | text),
           value: (.inverseRelations
             | if type == "object" and (.nodes | type) == "array" and (.pageInfo.hasNextPage | type) == "boolean"
               then {cut: .pageInfo.hasNextPage,
                     by: [.nodes[] | select((.type | text) == "blocks") | .issue
                          | if type == "object"
                            then {id: (.identifier | text), title: (.title | text), status: (.state | status)}
                            else error("unreadable") end]}
               else error("unreadable") end)}]
      | from_entries) as $read
  | def none: {by: [], cut: false};
    def read($id): if ($id | type) == "string" and ($read | has($id)) then $read[$id] else {by: [], cut: true} end;
    def detail:
      . as $card
      | (if .parent == null then null
         elif (.parent | type) == "object"
           then .parent | {key: (.id | text), id: (.identifier | text), title: (.title | text)}
         else error("unreadable") end) as $parent
      | (if $parent == null then [] else $subs[$parent.key] // [] end) as $among
      | (if ((.inverseRelations.nodes? // []) | length) > 0 then read(.id) else none end) as $own
      | (if $parent != null and .state.type == "unstarted" then read($parent.key) else none end) as $above
      | (reduce ($own.by[], $above.by[] | select(.status.type != "completed")) as $by ([];
           if any(.[]; .id == $by.id) then . else . + [$by] end)) as $open
      | (.state.type == "unstarted" and ($open | length) > 0) as $held
      | {parent: (if $parent == null then null
           else {id: $parent.id, title: $parent.title, subIssues: ($among | length),
                 done: ([$among[] | select(.done)] | length)} end),
         place: (($among | map(.id) | index($card.identifier)) as $at | if $at == null then null else $at + 1 end),
         blockedBy: $own.by,
         blockersCut: ($own.cut or $above.cut),
         held: $held,
         waitsOn: (if $held then $open else [] end)};
    {
      missing: ($teams - [$first.teams.nodes[].key]),
      space: $space,
      teams: $teams,
      statuses: [
        ($first.workflowStates.nodes + [$cards[].state])
        | map(select($rank[.type] != null))
        | group_by([.type, .name])
        | map({name: .[0].name, type: .[0].type, position: ((map(.position | numbers) | min) // 1000000)})
        | sort_by([$rank[.type], .position, .name])
        | .[]
        | . as $status
        | {
            name: $status.name,
            type: $status.type,
            cards: [
              $cards[]
              | select(.state.name == $status.name and .state.type == $status.type)
              | {id: .identifier, title: .title, url: .url} + (if $detail then detail else {} end)
            ]
          }
      ]
    }'

# Ask Linear a question that pages through cards, up to the last page, and
# print each page's answer as a line of JSON under a name, like
# {"list": <the answer>}, for LIST_SHAPE to tell the questions' answers
# apart by. The query takes $first and $after with the variables given, and
# answers with issues { nodes pageInfo { hasNextPage endCursor } }. When the
# pages cannot be read to the last one, it stops, as die does: what came so
# far would pass a part for the whole.
#   linear_pages <key> <name> <what the pages hold, for a message> <query> <its other variables, as JSON>
linear_pages() {
  local key=$1 name=$2 what=$3 query=$4 base=$5 vars data after='' more asked=0
  while :; do
    asked=$((asked + 1))
    [ "$asked" -le "$LINEAR_PAGES" ] ||
      die "Linear still had more $what after $LINEAR_PAGES pages of $LINEAR_PAGE, which is more than ocnus lists."
    vars=$(jq -cn --argjson base "$base" --argjson first "$LINEAR_PAGE" --arg after "$after" \
      '$base + {first: $first, after: (if $after == "" then null else $after end)}') ||
      die "could not put a question to Linear together."
    data=$(linear_ask "$key" "$query" "$vars") || exit 1
    printf '{"%s":%s}\n' "$name" "$data"
    more=$(printf '%s' "$data" | jq -r '.issues.pageInfo.hasNextPage == true' 2>/dev/null) ||
      die "Linear's answer was not one ocnus can read."
    [ "$more" = true ] || break
    # Listing what came so far would pass a part of the list for the whole.
    after=$(printf '%s' "$data" | jq -r '.issues.pageInfo.endCursor | strings' 2>/dev/null) || after=
    [ -n "$after" ] ||
      die "Linear said it had more $what but not where the next ones start, so the list would be cut short."
  done
}

# Print the open cards of some Linear teams as one line of JSON, grouped by
# status:
#   {"space":"demo","teams":["ABC"],"statuses":[
#     {"name":"Backlog","type":"backlog","cards":[{"id":"ABC-1","title":"…","url":"…"}]}]}
# Every open status of the teams is there, with no cards when it has none.
# With the detail, which `task ls --json` asks for, each card also says
# where it stands (LIST_SHAPE):
#   {"id":"ABC-123","title":"…","url":"…",
#    "parent":{"id":"ABC-100","title":"…","subIssues":3,"done":1},"place":2,
#    "blockedBy":[{"id":"ABC-122","title":"…","status":{"name":"In Progress","type":"started"}}],
#    "blockersCut":false,"held":true,
#    "waitsOn":[{"id":"ABC-122","title":"…","status":{"name":"In Progress","type":"started"}}]}
# That takes up to two more questions, each asked only when the list holds
# something to ask about: the sub-issues of the parents the cards name, all
# in one question, paged to its end, and then the blockers of the cards
# that some card is related to and of the parents of not-started cards,
# LIST_BLOCKED cards at a time. When one of them fails, or cannot be read to
# its end, nothing is printed, as for the list itself.
#   linear_open_cards <space> <true, for the detail, or false> <team key>...
linear_open_cards() {
  local space=$1 detail=$2 key teams pages ask count at=0 vars data list missing
  shift 2
  linear_tools
  key=$(linear_saved_key) || exit 1
  teams=$(printf '%s\n' "$@" | jq -Rcn '[inputs]')
  pages=$(linear_pages "$key" list cards "$LIST_QUERY" \
    "$(jq -cn --argjson teams "$teams" --argjson types "$OPEN_TYPES" '{teams: $teams, types: $types}')") || exit 1
  if [ "$detail" = true ]; then
    # The pages go to jq on stdin, here and below, not as an argument: a
    # long list of cards is more than a command's arguments may hold.
    ask=$(printf '%s\n' "$pages" | jq -cs "$LIST_ASK" 2>/dev/null) ||
      die "Linear's answer was not one ocnus can read."
    if [ "$(printf '%s' "$ask" | jq -r '.parents | length')" != 0 ]; then
      data=$(linear_pages "$key" subs sub-issues "$LIST_SUBS_QUERY" "$(printf '%s' "$ask" | jq -c '{parents}')") || exit 1
      pages+=$'\n'$data
    fi
    count=$(printf '%s' "$ask" | jq -r '.ids | length')
    while [ "$at" -lt "$count" ]; do
      # As many cards are asked for as are named, and no more.
      vars=$(printf '%s' "$ask" |
        jq -c --argjson at "$at" --argjson n "$LIST_BLOCKED" '.ids[$at:($at + $n)] | {ids: ., first: length}')
      data=$(linear_ask "$key" "$LIST_BLOCKERS_QUERY" "$vars") || exit 1
      pages+=$'\n'"{\"blockers\":$data}"
      at=$((at + LIST_BLOCKED))
    done
  fi
  list=$(printf '%s\n' "$pages" |
    jq -cs --arg space "$space" --argjson teams "$teams" --argjson types "$OPEN_TYPES" --argjson detail "$detail" \
      "$LIST_SHAPE" 2>/dev/null) ||
    die "Linear's answer was not one ocnus can read."
  missing=$(printf '%s' "$list" | jq -r '.missing | join(", ")')
  [ -z "$missing" ] ||
    die "Linear has no team with the key $missing that the saved key can see. See the space's teams with: ocnus space team $space"
  printf '%s' "$list" | jq -c 'del(.missing)'
}

# How many of a card's relations, and of its parent's, the card's question
# reads, to find the cards that block it. A card with more than that has
# blockers that were not read, which CARD_SHAPE says.
CARD_RELATIONS=50
# A card's relations of every kind that name it as the related card. Those of
# the kind "blocks" name a card that blocks it, its blocker, as their issue.
CARD_BLOCKERS_READ='inverseRelations(first: '$CARD_RELATIONS') {
        nodes { type issue { identifier state { name type } } } pageInfo { hasNextPage } }'
# Find a card by its team's key and its number, as Linear keeps them: ABC-122
# is team ABC, number 122. Its title, its status, its labels, the card it was
# sliced from, its parent, and the cards that block either of them, come with
# it.
CARD_QUERY='query($team: String!, $number: Float!) {
  issues(first: 1, filter: {team: {key: {eq: $team}}, number: {eq: $number}}) {
    nodes { identifier title state { name } labels { nodes { name parent { name } } }
      '$CARD_BLOCKERS_READ'
      parent { identifier
        '$CARD_BLOCKERS_READ' } }
  }
}'
# The label group a card's type is in. sdlc-define sets the type there.
TYPE_GROUP=Type
# Turn Linear's answer to CARD_QUERY into the card, {id, title, type, parent,
# status, blockers, blockersCut}, or "none" when Linear has no such card. type
# is null when the card has no label in the Type group ($group), parent, the
# parent's ID, when it has no parent, and status, the name of its status,
# when the answer has none. blockers are the cards that block it and those
# that block its parent, each as {id, status, type, of}: its ID, the name and
# kind of its status (completed for a card that is done), and the ID of the
# card it blocks. blockersCut is true when the card or its parent has more
# relations than were read, so that blockers may not be all of them. An
# answer with no list of cards in it is not Linear saying it has none, so it
# is an error.
CARD_SHAPE='
  def blockers: (.identifier? | strings) as $of
    | [.inverseRelations.nodes[]? | select(.type? == "blocks") | .issue
       | select(.identifier? | strings)
       | {id: .identifier, status: ((.state.name? | strings) // ""), type: ((.state.type? | strings) // ""), of: $of}];
  def cut: .inverseRelations.pageInfo.hasNextPage? == true;
  if (.issues.nodes | type) != "array" then error("no list of cards")
  elif (.issues.nodes | length) == 0 then "none"
  else .issues.nodes[0]
    | {id: .identifier, title: (.title // ""),
       type: ([.labels.nodes[]? | select(.parent.name? == $group) | .name] | first),
       parent: ((.parent.identifier? | strings) // null),
       status: ((.state.name? | strings) // null),
       blockers: (blockers + (if (.parent | type) == "object" then (.parent | blockers) else [] end)),
       blockersCut: (cut or ((.parent | type) == "object" and (.parent | cut)))}
  end'

# Print one card as one line of JSON, or stop and say why:
#   {"id":"ABC-122","title":"Export orders as CSV","type":"feat","parent":"ABC-100","status":"Todo",
#    "blockers":[{"id":"ABC-121","status":"In Progress","type":"started","of":"ABC-122"}],"blockersCut":false}
# type is null when the card has no label in the Type group, parent when it
# has no parent, and status when Linear did not say it. blockers are the
# cards that block it or its parent, done or not (CARD_SHAPE).
#   linear_card <card ID, in upper case>
linear_card() {
  local card=$1 key vars data found
  linear_tools
  key=$(linear_saved_key) || exit 1
  vars=$(jq -cn --arg team "${card%-*}" --arg number "${card##*-}" \
    '{team: $team, number: ($number | tonumber)}' 2>/dev/null) ||
    die "'$card' is not a card ID like ABC-122."
  data=$(linear_ask "$key" "$CARD_QUERY" "$vars") || exit 1
  found=$(printf '%s' "$data" | jq -c --arg group "$TYPE_GROUP" "$CARD_SHAPE" 2>/dev/null) || found=
  case $found in
    '') die "Linear's answer was not one ocnus can read. Something between this machine and Linear may be answering for it." ;;
    '"none"') die "Linear has no card $card that the saved key can see. Check the ID, then run this again." ;;
  esac
  printf '%s\n' "$found"
}

# Whether Linear has a card, for `task new` to check before it starts one, and
# for `task start` when it is given the card's type and title. It asks the
# same question as linear_card, but it never stops: what it found is in how
# it returns.
#   linear_card_known <card ID, in upper case>
# It returns how that went:
#   0  Linear has the card, which it prints on stdout as linear_card does
#   1  Linear has no such card, that the saved key can see
#   2  no key is saved, so nothing was asked
#   3  Linear could not be asked; why is on stderr
# Only 1 is a no. The rest leave the card to start, so that a missing key,
# the network or a rejected key never keeps an agent from starting. Only 0
# prints anything on stdout.
linear_card_known() {
  local card=$1 key=${LINEAR_API_KEY:-} tool vars data found
  [ -n "$key" ] || return 2
  for tool in curl jq; do
    command -v "$tool" >/dev/null 2>&1 || { printf '%s is not installed\n' "$tool" >&2; return 3; }
  done
  [[ $key =~ $KEY_RE ]] || { printf 'LINEAR_API_KEY does not hold a Linear API key\n' >&2; return 3; }
  vars=$(jq -cn --arg team "${card%-*}" --arg number "${card##*-}" \
    '{team: $team, number: ($number | tonumber)}' 2>/dev/null) ||
    { printf '%s is not a card ID\n' "$card" >&2; return 3; }
  # linear_ask stops with its own message, on stderr, when it cannot ask.
  data=$(linear_ask "$key" "$CARD_QUERY" "$vars") || return 3
  # Judged by what jq prints: some versions exit zero on an empty answer. Only
  # a real list counts (CARD_SHAPE), and a missing one must not read as
  # Linear saying it has no such card.
  found=$(printf '%s' "$data" | jq -c --arg group "$TYPE_GROUP" "$CARD_SHAPE" 2>/dev/null) || found=
  case $found in
    '"none"') return 1 ;;
    '{'*) printf '%s\n' "$found" ;;
    *) printf "Linear's answer was not one ocnus can read\n" >&2; return 3 ;;
  esac
}

# Save the human's Linear API key as LINEAR_API_KEY in ocnus's env file,
# once Linear has said whose it is, and say when the key cannot change cards
# or that could not be checked. The key is asked for or read from stdin,
# never taken as an argument, so that it stays out of the shell's history.
linear_key() {
  local key data who writes writes_rc=0
  [ "$#" -eq 0 ] ||
    die "usage: ocnus linear key (it asks for the key, or reads it from stdin; the key is never an argument)"
  # Before the key is asked for, so nobody pastes one for nothing.
  env_file_writable LINEAR_API_KEY
  linear_tools
  read_secret 'Linear API key (it is not shown as you type or paste it): '
  key=$SECRET
  [ -n "$key" ] || die "no key was given. Make one in $KEY_PLACE, then run this again."
  [[ $key =~ $KEY_RE ]] ||
    die "that is not a Linear API key. A key is lin_api_ and then letters and digits. Make one in $KEY_PLACE."
  data=$(linear_ask "$key" "$VIEWER_QUERY") || die "the key was not saved."
  # Linear always says who a good key belongs to. An answer that names nobody
  # did not come from Linear, so it checked nothing. What jq prints decides,
  # not how it exits: jq 1.6 exits zero for -e when it is given no JSON.
  [ -n "$(printf '%s' "$data" | jq -r '.viewer.id | strings' 2>/dev/null)" ] ||
    die "Linear's answer did not say whose key it is, so the key was not saved. Something between this machine and Linear may be answering for it."
  who=$(printf '%s' "$data" | jq -r '.viewer.name // empty' 2>/dev/null) || who=
  # Whether the key can change cards too. A key that cannot is still saved,
  # since task ls and the Cards panel work with it, and it is said below.
  writes=$(linear_key_writes "$key" 2>&1) || writes_rc=$?
  # The key gets one line, in place of any it had (common.sh).
  env_file_put LINEAR_API_KEY "$key" || die "could not write $ENV_FILE, so the key was not saved."
  say "Saved the Linear key of ${who:-a user with no name} in $ENV_FILE"
  case $writes_rc in
    0) ;;
    1) say "  note      $NO_WRITE_WHY" ;;
    *) say "  note      could not check whether the key can change cards${writes:+: $writes}" ;;
  esac
  # A key exported in the shell wins over the file, so a different one there
  # would go on being used.
  if [ -n "$KEY_EXPORTED" ] && [ "${LINEAR_API_KEY:-}" != "$key" ]; then
    say "  note      LINEAR_API_KEY is also set in your environment, to another key. That one is used while it is set, not the one just saved."
  fi
}

# --- reading a card ---------------------------------------------------------
#
# The card skills read a card here, so that the read goes the same way on
# every run, with the card's sections, comments and sub-issues. A mod reads
# it too, with --json.

# Linear's text as a line of a list or of a card: every control character
# becomes a space, so that a newline cannot start what looks like another line
# and an escape sequence cannot reach the terminal. No regex, so any jq does
# it. `task ls` uses it too.
PLAIN_DEF='def plain: explode | map(if . < 32 or (. > 126 and . < 160) then 32 else . end) | implode;'

# How many labels, comments, sub-issues and relations a read asks Linear
# for. A card with more than that is not printed, since what was read would
# pass for the whole of it. The relations are asked for each way: those from
# the card to another card, and those from another card to it.
READ_LABELS=100
READ_COMMENTS=100
READ_SUBS=50
READ_RELATIONS=50

# The question for linear read: the card whole. Its relations of the kind
# "blocks" name the cards it blocks, as their relatedIssue, and its inverse
# relations of that kind the cards that block it, as their issue.
READ_QUERY='query($team: String!, $number: Float!) {
  issues(first: 1, filter: {team: {key: {eq: $team}}, number: {eq: $number}}) {
    nodes {
      identifier title url description
      state { name type }
      labels(first: '$READ_LABELS') { nodes { name parent { name } } pageInfo { hasNextPage } }
      parent { identifier title }
      project { name }
      comments(first: '$READ_COMMENTS') { nodes { body createdAt user { name } botActor { name } } pageInfo { hasNextPage } }
      children(first: '$READ_SUBS') { nodes { identifier title createdAt state { name type } } pageInfo { hasNextPage } }
      relations(first: '$READ_RELATIONS') { nodes { type relatedIssue { identifier title state { name type } } } pageInfo { hasNextPage } }
      inverseRelations(first: '$READ_RELATIONS') { nodes { type issue { identifier title state { name type } } } pageInfo { hasNextPage } }
    }
  }
}'

# From the answer to READ_QUERY, on stdin, print "none" when Linear has no
# such card, {"more": <what>} when it has more comments, sub-issues, labels
# or relations than were asked for, or {"card": <the card>}, the card as
# linear read --json prints it. A comment's author is the app Linear credits
# with it, or else the user who wrote it. Comments come oldest first, and so
# do sub-issues, in the order they were made, which is the order linear
# slices makes a card's slices in, whatever order Linear lists them in; when
# each was made is left out. blockedBy are the cards that block it and blocks
# the cards it blocks, from its relations of the kind "blocks" alone, done or
# not, each as a sub-issue is, in the order Linear lists them. An answer with
# a card in it that is not in this form did not come from Linear. $group is
# TYPE_GROUP.
READ_SHAPE='
  def text: if type == "string" then . else error("unreadable") end;
  def list: if (.nodes | type) == "array" then .nodes[] else error("unreadable") end;
  def status: if type == "object" then {name: (.name | text), type: (.type | text)} else error("unreadable") end;
  def other: if type == "object" then {id: (.identifier | text), title: (.title | text), status: (.state | status)}
    else error("unreadable") end;
  if (.issues.nodes | type) != "array" then error("no list of cards")
  elif (.issues.nodes | length) == 0 then "none"
  else .issues.nodes[0]
    | if .comments.pageInfo.hasNextPage? == true then {more: "comments"}
      elif .children.pageInfo.hasNextPage? == true then {more: "sub-issues"}
      elif .labels.pageInfo.hasNextPage? == true then {more: "labels"}
      elif .relations.pageInfo.hasNextPage? == true or .inverseRelations.pageInfo.hasNextPage? == true
        then {more: "relations"}
      else {card: {
        id: (.identifier | text),
        title: (.title | text),
        url: (.url // "" | text),
        status: (.state | status),
        type: ([.labels | list | select(.parent.name? == $group) | .name] | first),
        labels: [.labels | list | .name | text],
        parent: (if .parent == null then null else {id: (.parent.identifier | text), title: (.parent.title | text)} end),
        blockedBy: [.inverseRelations | list | select((.type | text) == "blocks") | .issue | other],
        blocks: [.relations | list | select((.type | text) == "blocks") | .relatedIssue | other],
        project: (if .project == null then null else {name: (.project.name | text)} end),
        description: (.description // "" | text),
        comments: ([.comments | list
          | {author: (.botActor.name? // .user.name? // "unknown" | text),
             createdAt: (.createdAt | text), body: (.body // "" | text)}] | sort_by(.createdAt)),
        subIssues: ([.children | list
          | {id: (.identifier | text), title: (.title | text), status: (.state | status),
             createdAt: (.createdAt | text)}] | sort_by(.createdAt) | map(del(.createdAt)))
      }}
      end
  end'

# The card from READ_SHAPE, on stdin, laid out like the card: its head, with
# a line for each card that blocks it and each card it blocks, the
# description as written, the comments, each with its body indented under who
# wrote it and when, and the sub-issues. Every field is made plain, but the
# description and the comments keep their line breaks, without the \r Linear
# may end a line with, and lose only the blank lines at either end.
READ_TEXT=$PLAIN_DEF'
  def blank: explode | all(. == 32);
  def trim_blank: if length > 0 and (.[0] | blank) then .[1:] | trim_blank
    elif length > 0 and (.[-1] | blank) then .[:-1] | trim_blank else . end;
  def lines: split("\n") | map(rtrimstr("\r") | plain) | trim_blank;
  "\(.id | plain)  \(.title | plain)",
  "Status: \(.status.name | plain)",
  "Labels: \(if .labels == [] then "none" else .labels | map(plain) | join(", ") end)",
  (.parent // empty | "Parent: \(.id | plain)  \(.title | plain)"),
  (.blockedBy[] | "Blocked by: \(.id | plain)  \(.status.name | plain)  \(.title | plain)"),
  (.blocks[] | "Blocks: \(.id | plain)  \(.status.name | plain)  \(.title | plain)"),
  (.project // empty | "Project: \(.name | plain)"),
  "URL:    \(.url | plain)",
  "",
  ((.description | lines) as $lines | if $lines == [] then "No description." else $lines[] end),
  "",
  "Comments (\(.comments | length))",
  (.comments[]
    | "  \(.author | plain), \(.createdAt | sub("\\.[0-9]+Z$"; "Z") | plain)",
      (.body | lines[] | if blank then "" else "    " + . end)),
  "",
  "Sub-issues (\(.subIssues | length))",
  (.subIssues[] | "  \(.id | plain)  \(.status.name | plain)  \(.title | plain)")'

# Print a card whole, laid out like the card, or with --json as one line of
# JSON, for a mod:
#   {"id":"ABC-122","title":"…","url":"…","status":{"name":"In Progress","type":"started"},
#    "type":"feat","labels":["feat"],"parent":{"id":"ABC-100","title":"…"},
#    "blockedBy":[{"id":"ABC-121","title":"…","status":{"name":"In Progress","type":"started"}}],
#    "blocks":[{"id":"ABC-130","title":"…","status":{"name":"Todo","type":"unstarted"}}],
#    "project":{"name":"…"},
#    "description":"…",
#    "comments":[{"author":"…","createdAt":"…","body":"…"}],
#    "subIssues":[{"id":"ABC-123","title":"…","status":{"name":"Todo","type":"unstarted"}}]}
# type is the card's label in the Type group, or null; parent and project, the
# card's Linear project, are null for a card with none. blockedBy are the
# cards that block it, and blocks the cards it blocks, done or not. When it
# fails it prints nothing on stdout.
#   ocnus linear read <card> [--json]
linear_read() {
  local card=${1:-} json=0 key vars data shape more=''
  [ "$#" -ge 1 ] && [ "$#" -le 2 ] ||
    die "usage: ocnus linear read <card> [--json], like: ocnus linear read ABC-122"
  case ${2:-} in
    --json) json=1 ;;
    '') ;;
    *) die "unknown option for linear read: $2" ;;
  esac
  [[ $card =~ $CARD_RE ]] || die "'$card' is not a card ID like ABC-122."
  card=$(printf '%s' "$card" | tr '[:lower:]' '[:upper:]')
  linear_tools
  key=$(linear_saved_key) || exit 1
  vars=$(jq -cn --arg team "${card%-*}" --arg number "${card##*-}" '{team: $team, number: ($number | tonumber)}') ||
    die "'$card' is not a card ID like ABC-122."
  data=$(linear_ask "$key" "$READ_QUERY" "$vars") || exit 1
  # Judged by what jq prints: some versions exit zero on an empty answer.
  shape=$(printf '%s' "$data" | jq -c --arg group "$TYPE_GROUP" "$READ_SHAPE" 2>/dev/null) || shape=
  case $shape in
    '{"card":'*) ;;
    '"none"') die "Linear has no card $card that the saved key can see. Check the ID, then run this again." ;;
    '{"more":"comments"}') more="$READ_COMMENTS comments" ;;
    '{"more":"sub-issues"}') more="$READ_SUBS sub-issues" ;;
    '{"more":"labels"}') more="$READ_LABELS labels" ;;
    '{"more":"relations"}') more="$READ_RELATIONS relations" ;;
    *) die "Linear's answer was not one ocnus can read. Something between this machine and Linear may be answering for it." ;;
  esac
  [ -z "$more" ] ||
    die "$card has more than $more, more than ocnus reads, so it printed none of the card: what it read would pass for the whole. Read the card in Linear, or with an agent's Linear tools."
  if [ "$json" = 1 ]; then
    printf '%s' "$shape" | jq -c '.card'
  else
    printf '%s' "$shape" | jq -r '.card | '"$READ_TEXT"
  fi
}

# --- the card skills' writes ------------------------------------------------
#
# The card skills write four things: a card's type label, a section of its
# description, its slices, the sub-issues sdlc-breakdown makes of it, and the
# cards that block a card. Each is one command here, so that it goes the same
# way on every run, and each reads back what Linear saved before it says it
# is done. The slices and the blockers are the only things created; nothing
# else in Linear is changed, and nothing is removed.

# The types a card can have. Each is the start of the card's branch name.
CARD_TYPES='feat fix chore'

# Change a card: its fields as Linear's IssueUpdateInput names them, in $2 as
# JSON. Linear's answer gives back what is asked for in $3.
#   linear_update <key> <the card's id> <input, as JSON> <fields to read back>
linear_update() {
  local key=$1 id=$2 input=$3 fields=$4 vars
  vars=$(jq -cn --arg id "$id" --argjson input "$input" '{id: $id, input: $input}') ||
    die "could not put the change to Linear together."
  linear_ask "$key" "mutation(\$id: String!, \$input: IssueUpdateInput!) {
  issueUpdate(id: \$id, input: \$input) { success issue { $fields } }
}" "$vars"
}

# The card's own question for linear type: the card, its labels, and the
# labels of the name asked for in a group of the name asked for, the card's
# team's and the workspace's only, so that other teams' never crowd them out.
TYPE_QUERY='query($team: String!, $number: Float!, $type: String!, $group: String!) {
  issues(first: 1, filter: {team: {key: {eq: $team}}, number: {eq: $number}}) {
    nodes { id identifier labels(first: 100) { nodes { id name parent { name } } } }
  }
  issueLabels(first: 50, filter: {name: {eq: $type}, parent: {name: {eq: $group}},
      or: [{team: {key: {eq: $team}}}, {team: {null: true}}]}) {
    nodes { id name team { key } }
  }
}'

# Set a card's type: its one label in the Type group. The label is the card's
# team's, or the workspace's when the team has none. Any other label of the
# group comes off; the card's other labels are never sent, so they stay.
#   ocnus linear type <card> <feat|fix|chore>
linear_type() {
  local card=${1:-} type=${2:-} key vars data plan add remove was saved lost
  [ "$#" -eq 2 ] || die "usage: ocnus linear type <card> <feat|fix|chore>, like: ocnus linear type ABC-122 feat"
  [[ $card =~ $CARD_RE ]] || die "'$card' is not a card ID like ABC-122."
  card=$(printf '%s' "$card" | tr '[:lower:]' '[:upper:]')
  in_list "$type" "$CARD_TYPES" ||
    die "'$type' is not a card type. A card's type is one of: $CARD_TYPES (see https://conventionalbranch.org)."
  linear_tools
  key=$(linear_saved_key) || exit 1
  vars=$(jq -cn --arg team "${card%-*}" --arg number "${card##*-}" --arg type "$type" --arg group "$TYPE_GROUP" \
    '{team: $team, number: ($number | tonumber), type: $type, group: $group}') ||
    die "'$card' is not a card ID like ABC-122."
  data=$(linear_ask "$key" "$TYPE_QUERY" "$vars") || exit 1
  # What to add and take off, or why there is nothing to do.
  plan=$(printf '%s' "$data" | jq -c --arg team "${card%-*}" --arg type "$type" --arg group "$TYPE_GROUP" '
    if (.issues.nodes | type) != "array" then error("no list of cards")
    elif (.issues.nodes | length) == 0 then {state: "none"}
    else .issues.nodes[0] as $card
      | ([.issueLabels.nodes[]? | select(.name == $type)]) as $named
      | (([$named[] | select(.team.key? == $team)] + [$named[] | select(.team == null)]) | .[0]) as $label
      | if $label == null then {state: "nolabel"}
        else ([$card.labels.nodes[]? | select(.parent.name? == $group)]) as $types
          | {state: "ok", id: $card.id,
             add: (if any($types[]; .id == $label.id) then [] else [$label.id] end),
             remove: [$types[] | select(.id != $label.id) | .id],
             was: [$types[] | select(.id != $label.id) | .name],
             keep: [$card.labels.nodes[]? | select(.parent.name? != $group) | .name]}
        end
    end' 2>/dev/null) || plan=
  case $(printf '%s' "$plan" | jq -r '.state' 2>/dev/null) in
    ok) ;;
    none) die "Linear has no card $card that the saved key can see. Check the ID, then run this again." ;;
    nolabel) die "team ${card%-*} has no label '$type' in a label group called $TYPE_GROUP, and nor does the workspace, so the type was not set. ocnus makes no labels: make the $TYPE_GROUP group and its labels ($CARD_TYPES) in Linear, then run this again." ;;
    *) die "Linear's answer was not one ocnus can read. Something between this machine and Linear may be answering for it." ;;
  esac
  add=$(printf '%s' "$plan" | jq -c '.add')
  remove=$(printf '%s' "$plan" | jq -c '.remove')
  was=$(printf '%s' "$plan" | jq -r '.was | join(", ")')
  if [ "$add" = '[]' ] && [ "$remove" = '[]' ]; then
    say "$card's type is already $type"
    return
  fi
  data=$(linear_update "$key" "$(printf '%s' "$plan" | jq -r '.id')" \
    "$(jq -cn --argjson add "$add" --argjson remove "$remove" \
      '{} + (if $add == [] then {} else {addedLabelIds: $add} end) + (if $remove == [] then {} else {removedLabelIds: $remove} end)')" \
    'labels(first: 100) { nodes { name parent { name } } }') || exit 1
  # What Linear says the card now has: one type, the one asked for.
  saved=$(printf '%s' "$data" | jq -r --arg group "$TYPE_GROUP" \
    '[.issueUpdate.issue.labels.nodes[]? | select(.parent.name? == $group) | .name] | join(", ")' 2>/dev/null) || saved=
  [ "$saved" = "$type" ] ||
    die "Linear did not save $card's type as $type alone: its $TYPE_GROUP labels are now '${saved:-none}'. Look at the card in Linear."
  # And the card's other labels are all still there.
  lost=$(printf '%s' "$data" | jq -r --argjson keep "$(printf '%s' "$plan" | jq -c '.keep')" \
    '$keep - [.issueUpdate.issue.labels.nodes[]?.name] | join(", ")' 2>/dev/null) || lost='its other labels'
  [ -z "$lost" ] ||
    die "Linear set $card's type to $type, but its answer shows the card without $lost. Look at the card in Linear."
  say "Set $card's type to $type${was:+ (it was $was)}"
}

# The sections the card skills write, in the order they come on a card.
# Specification, Plan and Review are folded away; the human reads the
# Breakdown to approve the card, so it is left open. The Review, which
# sdlc-review writes, comes last: an open Breakdown ends at the next fold,
# which is the Review's heading.
CARD_SECTIONS='Specification Plan Breakdown Review'

# The question for linear section: the card and its description.
SECTION_QUERY='query($team: String!, $number: Float!) {
  issues(first: 1, filter: {team: {key: {eq: $team}}, number: {eq: $number}}) {
    nodes { id identifier description }
  }
}'

# Place a section in a description, on stdin, and print
#   {"before": <the text above it>, "new": <the description with it>}
# A folded section is "+++ ## <name>", its body, then a line "+++": the form
# Linear's API keeps it in, whatever it was written with. One written as
# ">>>", the form Linear's own tools show, is read the same. An open section
# is "## <name>" and its body, up to the next section or the end. $open,
# $replace: "true" or "false". Linear's own copy of a description can end its
# lines with \r and its sections with blank lines, so both are allowed for.
#   - A line inside a fenced code block is the card's text, never a section:
#     a card about ocnus itself may show these forms as examples.
#   - An open section ends at the next heading of level 1 or 2, or the next
#     fold. A folded one ends at its closing line, and only there: a folded
#     section that meets another fold before it is closed cannot be told
#     apart from the next one, so it is not replaced.
SECTION_FORMS='
  def trim_end: sub("\\s+\\z"; "");
  def trim_start: sub("\\A\\s+"; "");
  def is_heading: if $open == "true" then . == "## " + $name
    else . == "+++ ## " + $name or . == ">>> ## " + $name end;
  def is_close: . == "+++" or . == ">>>";
  def is_fold: test("^(\\+\\+\\+|>>>)( |$)");
  def ends_open: is_fold or test("^##? ");
  def is_fence: test("^ {0,3}(```|~~~)");
  def in_code: . as $l
    | [foreach range(0; $l | length) as $i ({in: false, out: false};
        if ($l[$i] | is_fence) then {in: (.in | not), out: true} else {in: .in, out: .in} end;
        .out)];'
SECTION_PLACE=$SECTION_FORMS'
  def section: if $open == "true" then "## " + $name + "\n" + $body
    else "+++ ## " + $name + "\n" + $body + "\n+++" end;
  def join_parts: map(select(. != "")) | join("\n\n");
  (. // "") as $d
  | ($d | split("\n")) as $raw
  | ($raw | map(rtrimstr("\r"))) as $lines
  | ($lines | in_code) as $code
  | [range(0; $lines | length) | select(($code[.] | not) and ($lines[.] | is_heading))] as $at
  | if ($at | length) > 1 then error("twice")
    elif ($at | length) == 1 and $replace != "true" then error("there")
    elif ($at | length) == 0 and $replace == "true" then error("missing")
    elif ($at | length) == 0 then
      ($d | trim_end) as $before
      | {before: $before, new: ([$before, section] | join_parts)}
    else $at[0] as $start
      | [range($start + 1; $lines | length) | select($code[.] | not)] as $later
      | (if $open == "true"
           then {at: ([$later[] | select($lines[.] | ends_open)] | .[0] // ($lines | length)), skip: 0}
           else ([$later[] | select($lines[.] | is_fold)] | .[0]) as $fold
             | {at: (if $fold != null and ($lines[$fold] | is_close) then $fold else null end), skip: 1}
         end) as $end
      | if $end.at == null then error("open") else . end
      | ($raw[0:$start] | join("\n") | trim_end) as $before
      | ($raw[($end.at + $end.skip):] | join("\n") | trim_start | trim_end) as $after
      | {before: $before, new: ([$before, section, $after] | join_parts)}
    end'

# Check a description Linear saved, on stdin: it has the section once, and
# the text above it is $before. Prints ok, or what is wrong. Line ends are
# compared without their \r, which Linear may keep or drop.
SECTION_CHECK=$SECTION_FORMS'
  ((.issueUpdate.issue.description // "") | split("\n") | map(rtrimstr("\r"))) as $lines
  | ($lines | in_code) as $code
  | [range(0; $lines | length) | select(($code[.] | not) and ($lines[.] | is_heading))] as $at
  | if ($at | length) != 1 then "count"
    elif ($lines[0:$at[0]] | join("\n") | trim_end)
      != ($before | split("\n") | map(rtrimstr("\r")) | join("\n") | trim_end) then "above"
    else "ok" end'

# Whether a section body, on stdin, has a line that would end the section
# early or start a second one: a fold line in a folded section, and a heading
# of level 1 or 2 or a fold line in an open one. Prints true or false.
SECTION_BODY_CHECK=$SECTION_FORMS'
  split("\n") | map(rtrimstr("\r")) | . as $l | ($l | in_code) as $code
  | any(range(0; $l | length);
      ($code[.] | not) and ($l[.] | if $open == "true" then ends_open else is_fold end))'

# Add a section to a card's description, below what is there, or with
# --replace put it in place of the one of that name. The body is on stdin;
# the heading and the folding are added here. The whole description is sent
# back, then what Linear saved is read: the text above the section must be as
# it was, and the section there once.
#   ocnus linear section <card> <Specification|Plan|Breakdown|Review> [--replace]
linear_section() {
  local card=${1:-} name=${2:-} replace=false open=false body key vars data id placed new before check
  [ "$#" -ge 2 ] && [ "$#" -le 3 ] ||
    die "usage: ocnus linear section <card> <$(printf '%s' "$CARD_SECTIONS" | tr ' ' '|')> [--replace], with the section's body on stdin"
  case ${3:-} in
    --replace) replace=true ;;
    '') ;;
    *) die "unknown option for linear section: $3" ;;
  esac
  [[ $card =~ $CARD_RE ]] || die "'$card' is not a card ID like ABC-122."
  card=$(printf '%s' "$card" | tr '[:lower:]' '[:upper:]')
  in_list "$name" "$CARD_SECTIONS" ||
    die "'$name' is not a section ocnus writes. The sections are: $CARD_SECTIONS."
  [ "$name" != Breakdown ] || open=true
  [ ! -t 0 ] || die "give the section's body on stdin, like: ocnus linear section $card $name <<'EOF'"
  # jq reads the body, so it is checked for before the body is.
  linear_tools
  body=$(cat)
  # Blank lines at either end are dropped: the heading and the folding come
  # with their own.
  body=$(printf '%s' "$body" | jq -Rs 'sub("\\A\\s+"; "") | sub("\\s+\\z"; "")') ||
    die "could not read the section's body."
  [ "$body" != '""' ] || die "the $name has no body. Give it on stdin."
  # Judged by what jq prints: some versions exit zero on an empty answer.
  case $(printf '%s' "$body" | jq -r --arg open "$open" --arg name "$name" "$SECTION_BODY_CHECK" 2>/dev/null) in
    false) ;;
    true)
      if [ "$open" = true ]; then
        die "the $name's body has a line that starts a heading (# or ##) or a folded section (+++ or >>>), which would end the $name early. Make it a ### heading, or take it out. The command adds the $name's own heading."
      else
        die "the $name's body has a line that starts or ends a folded section (+++ or >>>), which would end the $name early. Take that line out. The command adds the $name's own heading and closing line."
      fi ;;
    *) die "could not read the section's body." ;;
  esac
  key=$(linear_saved_key) || exit 1
  vars=$(jq -cn --arg team "${card%-*}" --arg number "${card##*-}" '{team: $team, number: ($number | tonumber)}') ||
    die "'$card' is not a card ID like ABC-122."
  data=$(linear_ask "$key" "$SECTION_QUERY" "$vars") || exit 1
  case $(printf '%s' "$data" | jq -r 'if (.issues.nodes | type) != "array" then "unreadable" elif (.issues.nodes | length) == 0 then "none" else "ok" end' 2>/dev/null) in
    ok) ;;
    none) die "Linear has no card $card that the saved key can see. Check the ID, then run this again." ;;
    *) die "Linear's answer was not one ocnus can read. Something between this machine and Linear may be answering for it." ;;
  esac
  id=$(printf '%s' "$data" | jq -r '.issues.nodes[0].id')
  placed=$(printf '%s' "$data" | jq -c --arg name "$name" --arg open "$open" --arg replace "$replace" \
    --argjson body "$body" '.issues.nodes[0].description | '"$SECTION_PLACE" 2>&1) || {
    case $placed in
      *there*) die "$card already has a $name. To put this one in its place, run it again with --replace." ;;
      *twice*) die "$card has two sections called $name, so ocnus cannot tell which to change. Make it one in Linear, then run this again." ;;
      *missing*) die "$card has no $name that ocnus can read, so there is none to replace. Look at the card in Linear: a $name written in another form needs putting right by hand." ;;
      *open*) die "$card's $name is not closed before the next folded section, so ocnus cannot tell where it ends. Close it in Linear, then run this again." ;;
      *) die "could not place the $name in $card's description." ;;
    esac
  }
  new=$(printf '%s' "$placed" | jq -c '.new')
  before=$(printf '%s' "$placed" | jq -r '.before')
  data=$(linear_update "$key" "$id" "$(jq -cn --argjson d "$new" '{description: $d}')" 'description') || exit 1
  check=$(printf '%s' "$data" | jq -r --arg name "$name" --arg open "$open" --arg before "$before" "$SECTION_CHECK" 2>/dev/null) || check=
  case $check in
    ok) ;;
    above) die "the $name was written to $card, but the text above it changed on the way: Linear's copy is not what was there before. Look at the card in Linear." ;;
    count) die "the $name was written to $card, but Linear's copy does not have it once. Look at the card in Linear." ;;
    *) die "the $name was written to $card, but Linear's answer could not be read to check it. Look at the card in Linear." ;;
  esac
  if [ "$replace" = true ]; then say "Wrote the $name on $card"
  else say "Added the $name to $card"
  fi
}

# How many of a sub-issue's relations the slices' question reads. Linear caps
# what one question may cost, and each of the card's sub-issues counts them
# again. Missing one costs nothing: Linear keeps one relation of a kind
# between two cards, so a blocker added again is the same blocker.
SLICE_RELATIONS=20

# Read the slices, on stdin, raw: a line "<n>. <name>" for each, and below it
# its description, indented. Blank lines may come anywhere. Print
# {"slices": [{n, name, description}]}, the description without the
# indentation its lines share, or {"bad": <what>, ...} for the first thing
# wrong: a line in no slice, fewer than two slices, numbers that are not 1, 2,
# 3 and so on, a name given twice, or a slice with no description.
SLICES_READ='
  def blank: test("^[ \t]*$");
  def indent: match("^[ \t]*").length;
  def drop_blank_ends: until(length == 0 or (.[0] | blank | not); .[1:])
    | until(length == 0 or (.[length - 1] | blank | not); .[:length - 1]);
  def body: drop_blank_ends
    | if length == 0 then ""
      else ([.[] | select(blank | not) | indent] | min) as $cut
        | map(if blank then "" else .[$cut:] end) | join("\n") end;
  (split("\n") | map(rtrimstr("\r"))) as $lines
  | (reduce range(0; $lines | length) as $i ({slices: [], bad: null};
      $lines[$i] as $l
      | if .bad != null then .
        elif ($l | test("^[0-9]+\\.[ \t]+[^ \t]")) then
          ($l | capture("^(?<n>[0-9]+)\\.[ \t]+(?<name>.*)$")) as $c
          | .slices += [{n: ($c.n | tonumber), name: ($c.name | sub("[ \t]+$"; "")), lines: []}]
        elif ($l | blank) then
          if (.slices | length) == 0 then . else .slices[(.slices | length) - 1].lines += [""] end
        elif ($l | indent) > 0 and (.slices | length) > 0 then .slices[(.slices | length) - 1].lines += [$l]
        else .bad = {bad: "outside", line: ($i + 1)}
        end)) as $read
  | ($read.slices | map({n, name, description: (.lines | body)})) as $slices
  | if $read.bad != null then $read.bad
    elif ($slices | length) < 2 then {bad: "fewer", count: ($slices | length)}
    elif ([$slices[].n] != [range(1; ($slices | length) + 1)]) then {bad: "order", numbers: ([$slices[].n | tostring] | join(", "))}
    elif ($slices | map(.name) | unique | length) != ($slices | length) then
      {bad: "twice", name: ($slices | group_by(.name) | map(select(length > 1)) | .[0][0].name)}
    elif any($slices[]; .description == "") then {bad: "nodesc", slice: first($slices[] | select(.description == ""))}
    else {slices: $slices} end'

# The question for linear slices: the card, its team, parent and labels, and
# its sub-issues, each with the cards that block it.
SLICES_QUERY='query($team: String!, $number: Float!) {
  issues(first: 1, filter: {team: {key: {eq: $team}}, number: {eq: $number}}) {
    nodes {
      id identifier
      team { id key }
      parent { identifier }
      labels(first: 100) { nodes { id name parent { name } } }
      children(first: '$READ_SUBS') {
        nodes { id identifier title
          inverseRelations(first: '$SLICE_RELATIONS') { nodes { type issue { id } } } }
        pageInfo { hasNextPage }
      }
    }
  }
}'

# From the answer to SLICES_QUERY, on stdin, and the slices ($slices, from
# SLICES_READ), what to do, as {"state": "ok", card, team, type, typeName,
# slices, others}: each slice with the id and identifier of its sub-issue when
# there is one, and the ids of the cards that block it; and the card's other
# sub-issues, which are left alone. Or {"state": <why not>, ...}: no such card,
# a card that is itself a sub-issue, one with no type or more than one, more
# sub-issues than were asked for, or two sub-issues of one slice's name. An
# answer with a card in it that is not in this form did not come from Linear.
# A sub-issue is a slice when its title is the slice's name, exactly.
SLICES_PLAN='
  def text: if type == "string" then . else error("unreadable") end;
  if (.issues.nodes | type) != "array" then error("no list of cards")
  elif (.issues.nodes | length) == 0 then {state: "none"}
  else .issues.nodes[0] as $card
    | ($card.id | text) as $id | ($card.team.id | text) as $team
    | (if ($card.children.nodes | type) == "array" then $card.children.nodes else error("unreadable") end
       | map({id: (.id | text), identifier: (.identifier | text), title: (.title | text),
              blockers: [.inverseRelations.nodes[]? | select(.type? == "blocks") | .issue.id? | strings]})) as $subs
    | ([$card.labels.nodes[]? | select(.parent.name? == $group)]) as $types
    | if $card.parent != null then {state: "sub", parent: ($card.parent.identifier? // "another card")}
      elif $card.children.pageInfo.hasNextPage? == true then {state: "more"}
      elif ($types | length) == 0 then {state: "notype"}
      elif ($types | length) > 1 then {state: "types", types: ([$types[].name] | join(", "))}
      else ([$slices[] | .name as $name | {slice: ., found: [$subs[] | select(.title == $name)]}]) as $each
        | if any($each[]; (.found | length) > 1) then
            first($each[] | select((.found | length) > 1))
            | {state: "twice", name: .slice.name, ids: ([.found[].identifier] | join(" and "))}
          else {state: "ok", card: $id, team: $team, type: ($types[0].id | text), typeName: ($types[0].name | text),
                slices: [$each[] | .slice + {id: (.found[0].id // null), identifier: (.found[0].identifier // null),
                         blockers: (.found[0].blockers // [])}],
                others: [$subs[] | .title as $title | select(all($slices[]; .name != $title)) | {identifier, title}]}
          end
      end
  end'

# The changes linear slices makes: a slice, and a slice's blocker. Each
# answers with what Linear made, to be read back.
SLICE_CREATE='mutation($input: IssueCreateInput!) {
  issueCreate(input: $input) { success issue { id identifier title parent { id } labels(first: 100) { nodes { id } } } }
}'
SLICE_BLOCK='mutation($input: IssueRelationCreateInput!) {
  issueRelationCreate(input: $input) { success issueRelation { type issue { id } relatedIssue { id } } }
}'

# Stop linear slices partway, saying why, and that a run again picks up
# where this one stopped. The slices made so far are on stdout by now.
#   slices_stopped <what could not be done> <why, as linear_ask said it>
slices_stopped() {
  die "$1: $(first_sentence "$2"). Run this again with the same slices to make the rest: it finds the slices already there by their names, so none is made twice."
}

# Make a card's slices as its sub-issues, in order, from the list on stdin: a
# line "<n>. <name>" for each, and its description indented below it. Each is
# made in the card's team with the card's type, the name as its title, and is
# blocked by the slice before it; the first is blocked by nothing. A slice
# whose name a sub-issue of the card has as its title is there already, and
# only its blocker is added, when it lacks it. So a run that stopped partway
# is picked up by running it again with the same slices. Every other
# sub-issue is left alone, and named. Each slice and blocker made is read back
# before the next is made. It prints one line for each slice:
#   Slice <n> of <total>: <ID> <name> (made, blocked by <ID>)
#   ocnus linear slices <card>
linear_slices() {
  local card=${1:-} given slices vars key data plan bad total i n slice name id ident how prev='' prev_ident='' made check
  [ "$#" -eq 1 ] ||
    die "usage: ocnus linear slices <card>, with the slices on stdin: a line '<n>. <name>' for each, and its description indented below it"
  [[ $card =~ $CARD_RE ]] || die "'$card' is not a card ID like ABC-122."
  card=$(printf '%s' "$card" | tr '[:lower:]' '[:upper:]')
  [ ! -t 0 ] || die "give the slices on stdin, like: ocnus linear slices $card <<'EOF'"
  # jq reads the slices, so it is checked for before they are.
  linear_tools
  given=$(cat | jq -Rsc "$SLICES_READ" 2>/dev/null) || given=
  bad=$(printf '%s' "$given" | jq -r 'if type == "object" then .bad // "" else "unreadable" end' 2>/dev/null) || bad=
  [ -n "$given" ] || bad=unreadable
  case $bad in
    '') ;;
    outside) die "line $(printf '%s' "$given" | jq -r '.line') of the slices is neither a slice, '<n>. <name>', nor indented below one as its description. Nothing was made." ;;
    fewer) die "give two slices or more: a card of one piece has no slices, and its Breakdown says so. Nothing was made." ;;
    order) die "the slices are numbered $(printf '%s' "$given" | jq -r '.numbers'), not 1, 2, 3 and so on in order. Nothing was made." ;;
    twice) die "the slice name '$(printf '%s' "$given" | jq -r "$PLAIN_DEF"' .name | plain')' is given twice, so its sub-issues could not be told apart. Nothing was made." ;;
    nodesc) die "slice $(printf '%s' "$given" | jq -r "$PLAIN_DEF"' .slice | "\(.n), \(.name | plain)"'), has no description: give one or two sentences on what it delivers, indented below its name. Nothing was made." ;;
    *) die "could not read the slices. Nothing was made." ;;
  esac
  slices=$(printf '%s' "$given" | jq -c '.slices')
  total=$(printf '%s' "$slices" | jq 'length')
  key=$(linear_saved_key) || exit 1
  vars=$(jq -cn --arg team "${card%-*}" --arg number "${card##*-}" '{team: $team, number: ($number | tonumber)}') ||
    die "'$card' is not a card ID like ABC-122."
  data=$(linear_ask "$key" "$SLICES_QUERY" "$vars") || exit 1
  # Judged by what jq prints: some versions exit zero on an empty answer.
  plan=$(printf '%s' "$data" | jq -c --arg group "$TYPE_GROUP" --argjson slices "$slices" "$SLICES_PLAN" 2>/dev/null) || plan=
  case $(printf '%s' "$plan" | jq -r '.state' 2>/dev/null) in
    ok) ;;
    none) die "Linear has no card $card that the saved key can see. Check the ID, then run this again." ;;
    sub) die "$card is itself a sub-issue, of $(printf '%s' "$plan" | jq -r "$PLAIN_DEF"' .parent | plain'), and slices go one level deep. Nothing was made." ;;
    more) die "$card has more than $READ_SUBS sub-issues, more than ocnus reads, so it cannot tell which slices are there already. Nothing was made." ;;
    notype) die "$card has no type, and its slices take the card's. Set it with: ocnus linear type $card <$(printf '%s' "$CARD_TYPES" | tr ' ' '|')>, then run this again. Nothing was made." ;;
    types) die "$card has more than one type ($(printf '%s' "$plan" | jq -r "$PLAIN_DEF"' .types | plain')), and its slices take the card's. Set the one with: ocnus linear type $card <$(printf '%s' "$CARD_TYPES" | tr ' ' '|')>, then run this again. Nothing was made." ;;
    twice) die "$card has two sub-issues titled '$(printf '%s' "$plan" | jq -r "$PLAIN_DEF"' .name | plain')', $(printf '%s' "$plan" | jq -r "$PLAIN_DEF"' .ids | plain'), so ocnus cannot tell which is the slice. Make it one in Linear, then run this again. Nothing was made." ;;
    *) die "Linear's answer was not one ocnus can read. Something between this machine and Linear may be answering for it." ;;
  esac
  for ((i = 0; i < total; i++)); do
    n=$((i + 1))
    slice=$(printf '%s' "$plan" | jq -c --argjson i "$i" '.slices[$i]')
    name=$(printf '%s' "$slice" | jq -r "$PLAIN_DEF"' .name | plain')
    id=$(printf '%s' "$slice" | jq -r '.id // empty')
    if [ -n "$id" ]; then
      ident=$(printf '%s' "$slice" | jq -r "$PLAIN_DEF"' .identifier | plain')
      how='there already'
    else
      vars=$(printf '%s' "$plan" | jq -c --argjson slice "$slice" \
        '{input: {teamId: .team, parentId: .card, labelIds: [.type], title: $slice.name, description: $slice.description}}')
      made=$(linear_ask "$key" "$SLICE_CREATE" "$vars" 2>&1) ||
        slices_stopped "could not make slice $n of $total, $name" "$made"
      # What Linear made: a sub-issue of the card, of its type, with the
      # slice's name as its title.
      check=$(printf '%s' "$made" | jq -c --arg card "$(printf '%s' "$plan" | jq -r '.card')" \
        --arg type "$(printf '%s' "$plan" | jq -r '.type')" --argjson slice "$slice" "$PLAIN_DEF"'
        .issueCreate.issue as $made
        | if ($made | type) != "object" or ($made.id | type) != "string" or ($made.identifier | type) != "string"
          then {state: "unreadable"}
          else {id: $made.id, identifier: ($made.identifier | plain)}
            + if $made.parent.id? != $card then {state: "parent"}
              elif $made.title != $slice.name then {state: "title", title: ($made.title // "" | tostring | plain)}
              elif any($made.labels.nodes[]?; .id? == $type) | not then {state: "type"}
              else {state: "ok"} end
          end' 2>/dev/null) || check=
      ident=$(printf '%s' "$check" | jq -r '.identifier // empty' 2>/dev/null) || ident=
      case $(printf '%s' "$check" | jq -r '.state' 2>/dev/null) in
        ok) ;;
        parent) die "Linear made slice $n of $total, $name, as $ident, but not as a sub-issue of $card, as its answer shows. Look at it in Linear." ;;
        title) die "Linear made slice $n of $total as $ident, but its answer shows it titled '$(printf '%s' "$check" | jq -r '.title')', not '$name'. Put its title right in Linear before running this again, or the slice would be made twice." ;;
        type) die "Linear made slice $n of $total, $name, as $ident, but its answer shows it without the type $(printf '%s' "$plan" | jq -r "$PLAIN_DEF"' .typeName | plain'). Look at it in Linear." ;;
        *) die "Linear's answer did not show slice $n of $total, $name, made. Look at $card's sub-issues in Linear, then run this again with the same slices: it makes only the ones not there." ;;
      esac
      id=$(printf '%s' "$check" | jq -r '.id')
      how=made
    fi
    # Each slice but the first is blocked by the one before it.
    if [ -n "$prev" ] &&
      [ "$(printf '%s' "$slice" | jq -r --arg prev "$prev" 'any(.blockers[]; . == $prev)')" != true ]; then
      vars=$(jq -cn --arg from "$prev" --arg to "$id" '{input: {issueId: $from, relatedIssueId: $to, type: "blocks"}}')
      if ! made=$(linear_ask "$key" "$SLICE_BLOCK" "$vars" 2>&1); then
        if [ "$how" = made ]; then
          slices_stopped "made slice $n of $total, $name, as $ident, but could not mark it as blocked by $prev_ident" "$made"
        else
          slices_stopped "could not mark slice $n of $total, $ident $name, as blocked by $prev_ident" "$made"
        fi
      fi
      [ "$(printf '%s' "$made" | jq -r --arg from "$prev" --arg to "$id" '
          .issueRelationCreate.issueRelation | type == "object" and .type? == "blocks"
            and .issue.id? == $from and .relatedIssue.id? == $to' 2>/dev/null)" = true ] ||
        die "Linear did not mark $ident as blocked by $prev_ident, as its answer shows. Look at it in Linear, then run this again with the same slices to add it."
      if [ "$how" = made ]; then how="made, blocked by $prev_ident"
      else how="there already, now blocked by $prev_ident"
      fi
    fi
    say "Slice $n of $total: $ident $name ($how)"
    prev=$id
    prev_ident=$ident
  done
  printf '%s' "$plan" | jq -r --arg card "$card" "$PLAIN_DEF"'
    .others[] | "Left alone: \(.identifier | plain) \(.title | plain), a sub-issue of \($card) that is not one of its slices"'
}

# --- recording blockers -----------------------------------------------------
#
# sdlc-breakdown records every other card a card or a slice depends on, in
# another parent card too, as one that blocks it, so that the cards start in
# the order the work needs: `task start` holds a card while a card that
# blocks it is not done, and the chain starts it once they all are
# (chain.sh). A blocker is a relation of the kind "blocks", from
# the blocker to the card, as linear slices makes between slices. Nothing
# here ever removes one.

# The question for linear block: a card's id, and the cards that block it
# now, by their ids. It finds each blocker's id too. A card with more
# relations than are read may have a blocker among the rest; asking for it
# again costs nothing, since Linear keeps one relation of a kind between two
# cards (SLICE_RELATIONS).
BLOCK_QUERY='query($team: String!, $number: Float!) {
  issues(first: 1, filter: {team: {key: {eq: $team}}, number: {eq: $number}}) {
    nodes { id identifier
      inverseRelations(first: '$CARD_RELATIONS') { nodes { type issue { id } } } }
  }
}'

# From the answer to BLOCK_QUERY, on stdin, the card as {"state": "ok", id,
# blockers}, blockers being the ids of the cards that block it, or
# {"state": "none"} when Linear has no such card. An answer with a card in it
# that is not in this form did not come from Linear.
BLOCK_SHAPE='
  def text: if type == "string" then . else error("unreadable") end;
  if (.issues.nodes | type) != "array" then error("no list of cards")
  elif (.issues.nodes | length) == 0 then {state: "none"}
  else .issues.nodes[0]
    | {state: "ok", id: (.id | text),
       blockers: [.inverseRelations.nodes[]? | select(.type? == "blocks") | .issue.id? | strings]}
  end'

# Print a card as BLOCK_SHAPE has it, one line of JSON, or stop and say why.
#   block_card <key> <card ID, in upper case>
block_card() {
  local key=$1 card=$2 vars data found
  vars=$(jq -cn --arg team "${card%-*}" --arg number "${card##*-}" '{team: $team, number: ($number | tonumber)}') ||
    die "'$card' is not a card ID like ABC-122. Nothing was recorded."
  data=$(linear_ask "$key" "$BLOCK_QUERY" "$vars") || exit 1
  # Judged by what jq prints: some versions exit zero on an empty answer.
  found=$(printf '%s' "$data" | jq -c "$BLOCK_SHAPE" 2>/dev/null) || found=
  case $(printf '%s' "$found" | jq -r '.state' 2>/dev/null) in
    ok) printf '%s\n' "$found" ;;
    none) die "Linear has no card $card that the saved key can see. Check the ID, then run this again. Nothing was recorded." ;;
    *) die "Linear's answer was not one ocnus can read. Something between this machine and Linear may be answering for it. Nothing was recorded." ;;
  esac
}

# Record in Linear that each blocker given blocks the card: a relation of the
# kind blocks, from the blocker to the card. Every card is read before
# anything is recorded, so an ID Linear does not have records nothing. A
# blocker the card has already is skipped, one given twice is recorded once,
# and each one recorded is read back before the next. A card never blocks
# itself. Nothing is removed. It prints one line for each blocker:
#   <card> is now blocked by <blocker>
#   <card> is blocked by <blocker> already
# A run that stopped partway is finished by running it again with the same
# cards.
#   ocnus linear block <card> <blocker>...
linear_block() {
  local card=${1:-} given blocker blockers='' key found card_id had ids='' id vars made
  [ "$#" -ge 2 ] ||
    die "usage: ocnus linear block <card> <blocker>..., like: ocnus linear block ABC-122 ABC-121, which records that ABC-121 blocks ABC-122"
  [[ $card =~ $CARD_RE ]] || die "'$card' is not a card ID like ABC-122. Nothing was recorded."
  card=$(printf '%s' "$card" | tr '[:lower:]' '[:upper:]')
  shift
  for given in "$@"; do
    [[ $given =~ $CARD_RE ]] || die "'$given' is not a card ID like ABC-121. Nothing was recorded."
    blocker=$(printf '%s' "$given" | tr '[:lower:]' '[:upper:]')
    [ "$blocker" != "$card" ] || die "$card cannot block itself. Nothing was recorded."
    in_list "$blocker" "$blockers" || blockers="$blockers $blocker"
  done
  linear_tools
  key=$(linear_saved_key) || exit 1
  found=$(block_card "$key" "$card") || exit 1
  card_id=$(printf '%s' "$found" | jq -r '.id')
  had=$(printf '%s' "$found" | jq -r '.blockers[]')
  # Each blocker's id, in the order given, before anything is recorded.
  for blocker in $blockers; do
    found=$(block_card "$key" "$blocker") || exit 1
    id=$(printf '%s' "$found" | jq -r '.id')
    [ "$id" != "$card_id" ] || die "$blocker is $card in Linear, and $card cannot block itself. Nothing was recorded."
    ids="$ids $id"
  done
  # The ids are Linear's, with no spaces in them, one for each blocker, in
  # the same order.
  # shellcheck disable=SC2086
  set -- $ids
  for blocker in $blockers; do
    id=$1
    shift
    if printf '%s\n' "$had" | grep -qxF -- "$id"; then
      say "$card is blocked by $blocker already"
      continue
    fi
    vars=$(jq -cn --arg from "$id" --arg to "$card_id" '{input: {issueId: $from, relatedIssueId: $to, type: "blocks"}}')
    made=$(linear_ask "$key" "$SLICE_BLOCK" "$vars" 2>&1) ||
      die "could not record $blocker as blocking $card: $(first_sentence "$made"). Run this again with the same cards to record the rest: it skips the blockers already there."
    [ "$(printf '%s' "$made" | jq -r --arg from "$id" --arg to "$card_id" '
        .issueRelationCreate.issueRelation | type == "object" and .type? == "blocks"
          and .issue.id? == $from and .relatedIssue.id? == $to' 2>/dev/null)" = true ] ||
      die "Linear did not record $blocker as blocking $card, as its answer shows. Look at $card in Linear, then run this again with the same cards to add it."
    say "$card is now blocked by $blocker"
  done
}

# --- the cards that wait to start -------------------------------------------
#
# The chain (chain.sh) starts a card once every card that blocks it is done.
# Two questions tell it which cards wait: linear_blocks, for the cards that a
# card whose merge was just recorded blocks, and linear_waiting, for every
# card of some teams that is in a not-started status, whatever blocks it.
# Neither changes anything in Linear.

# How much of each list the two questions read. Linear caps what one question
# may cost, and counts a list inside a list again for every card of the outer
# one (SLICE_RELATIONS), so each is kept small: of a card that has merged, and
# of the card it was sliced from, the relations that name the cards it blocks;
# of a card that waits, and of the card it was sliced from, the relations that
# name the cards that block it; a card's sub-issues; and how many cards that
# wait are asked for at a time. A card with more than was read says so
# (CHAIN_DEFS), and a card that was not read is found by the next question
# that asks about every card that waits.
CHAIN_RELATIONS=10
CHAIN_BLOCKERS=20
CHAIN_SUBS=20
WAITING_PAGE=20
# The kinds of status a card that waits to start is in: approved, and not
# started. A card in Backlog is not approved, and is never asked for.
WAITING_TYPES='["unstarted"]'

# A card's relations of every kind that name it as the related card
# (CARD_BLOCKERS_READ).
CHAIN_BLOCKERS_READ='inverseRelations(first: '$CHAIN_BLOCKERS') {
            nodes { type issue { identifier state { name type } } } pageInfo { hasNextPage } }'
# A card that waits, as both questions read it: its status, its description,
# which holds its sections, the cards that block it and those that block the
# card it was sliced from, and its sub-issues, each with its status, its
# description and when it was made.
CHAIN_CARD='identifier description state { name type }
          '$CHAIN_BLOCKERS_READ'
          parent { identifier
            '$CHAIN_BLOCKERS_READ' }
          children(first: '$CHAIN_SUBS') {
            nodes { identifier createdAt description state { name type } } pageInfo { hasNextPage } }'
# A card's relations of every kind that it is the first card of. Those of the
# kind "blocks" name a card it blocks, as their relatedIssue.
CHAIN_BLOCKS_READ='relations(first: '$CHAIN_RELATIONS') {
        nodes { type relatedIssue {
          '$CHAIN_CARD' } }
        pageInfo { hasNextPage } }'
# The question for linear_blocks: a card, the card it was sliced from, and
# the cards each of the two blocks.
BLOCKS_QUERY='query($team: String!, $number: Float!) {
  issues(first: 1, filter: {team: {key: {eq: $team}}, number: {eq: $number}}) {
    nodes { identifier state { name type }
      '$CHAIN_BLOCKS_READ'
      parent { identifier state { name type }
        '$CHAIN_BLOCKS_READ' } }
  }
}'
# The question for linear_waiting: one page of the cards of some teams that
# are in a status of the kinds given, in the order they were made, which
# nothing changes while the pages are fetched (LIST_QUERY).
WAITING_QUERY='query($teams: [String!], $types: [String!], $first: Int, $after: String) {
  issues(first: $first, after: $after, orderBy: createdAt,
      filter: {team: {key: {in: $teams}}, state: {type: {in: $types}}}) {
    nodes { '$CHAIN_CARD' }
    pageInfo { hasNextPage endCursor }
  }
}'

# What both shapes below are made of. waiting turns a card, as CHAIN_CARD
# reads it, into
#   {id, status, type, spec, plan, parent, blockers, cut, subs, subsCut}
# status and type are the name and the kind of its status, made plain, as
# every text of Linear's here is. spec and plan say whether its description
# has a Specification and a Plan: the heading `linear section` writes for
# each (SECTION_FORMS), which a line inside a fenced code block never is.
# parent is the ID of the card it was sliced from, or null. blockers are the
# cards that block it, and those that block its parent, each as CARD_SHAPE
# has it: {id, status, type, of}, done or not. cut is true when it or its
# parent has more relations than were read. subs are its sub-issues, in the
# order they were made, which is the order `linear slices` makes a card's
# slices in, each as {id, status, type, spec, plan}, and subsCut is true when
# it has more than were read. A card, a blocker or a sub-issue whose ID is
# not a card ID is left out: an ID is handed to `task start`.
CHAIN_DEFS=$PLAIN_DEF'
  def has_section($name; $open): '$SECTION_FORMS'
    (split("\n") | map(rtrimstr("\r"))) as $lines
    | ($lines | in_code) as $code
    | any(range(0; $lines | length); ($code[.] | not) and ($lines[.] | is_heading));
  def is_id: type == "string" and test("^[A-Za-z][A-Za-z0-9]*-[0-9]+$");
  def status: {status: ((.state.name? | strings | plain) // ""), type: ((.state.type? | strings) // "")};
  def sections: ((.description? | strings) // "") as $text
    | {spec: ($text | has_section("Specification"; "false")), plan: ($text | has_section("Plan"; "false"))};
  def blockers: .identifier as $of
    | [.inverseRelations.nodes[]? | select(.type? == "blocks") | .issue | select(.identifier? | is_id)
       | {id: .identifier} + status + {of: $of}];
  def cut: .inverseRelations.pageInfo.hasNextPage? == true;
  def above: if (.parent | type) == "object" and (.parent.identifier? | is_id) then .parent else null end;
  def waiting: above as $above
    | {id: .identifier} + status + sections
      + {parent: (if $above == null then null else $above.identifier end),
         blockers: (blockers + (if $above == null then [] else ($above | blockers) end)),
         cut: (cut or ($above != null and ($above | cut))),
         subs: ([.children.nodes[]? | select(.identifier? | is_id)] | sort_by(.createdAt? // "")
           | map({id: .identifier} + status + sections)),
         subsCut: (.children.pageInfo.hasNextPage? == true)};
  def once: reduce .[] as $c ([]; if any(.[]; .id == $c.id) then . else . + [$c] end);'

# Turn Linear's answer to BLOCKS_QUERY into {card, cards, cut}, or "none"
# when Linear has no such card. cards are the cards the card blocks, each as
# waiting has it, in Linear's order, each once. When the card it was sliced
# from is in a completed status, as once the merge of its last open slice has
# closed it, the cards that card blocks come after them: the merge has freed
# them too. While it is open, it still blocks them, so they are left out. A
# card that is only related is never one of them. cut is true when Linear has
# more of the relations than were read, so that a card it blocks may be
# missing. An answer with no list of cards in it is not Linear saying it has
# none, so it is an error (CARD_SHAPE).
BLOCKS_SHAPE=$CHAIN_DEFS'
  def blocked: [.relations.nodes[]? | select(.type? == "blocks") | .relatedIssue
    | select((type == "object") and (.identifier? | is_id)) | waiting];
  def more: .relations.pageInfo.hasNextPage? == true;
  if (.issues.nodes | type) != "array" then error("no list of cards")
  elif (.issues.nodes | length) == 0 then "none"
  else .issues.nodes[0]
    | (if (.parent | type) == "object" and (.parent.state.type? == "completed") then .parent else null end) as $closed
    | {card: .identifier,
       cards: ((blocked + (if $closed == null then [] else ($closed | blocked) end)) | once),
       cut: (more or ($closed != null and ($closed | more)))}
  end'

# Turn the pages Linear answered WAITING_QUERY with, one line of JSON each,
# into {cards}: every card that waits, as waiting has it, in the order they
# were made, each once. A page with no list of cards in it is an error.
WAITING_SHAPE=$CHAIN_DEFS'
  if any(.[]; (.issues.nodes | type) != "array") then error("no list of cards")
  else {cards: ([.[].issues.nodes[] | select((type == "object") and (.identifier? | is_id)) | waiting] | once)}
  end'

# Print the cards a card blocks, as one line of JSON (BLOCKS_SHAPE), or stop
# and say why:
#   {"card":"ABC-122","cut":false,"cards":[{"id":"ABC-123","status":"Todo","type":"unstarted",
#     "spec":true,"plan":true,"parent":"ABC-100",
#     "blockers":[{"id":"ABC-122","status":"Done","type":"completed","of":"ABC-123"}],"cut":false,
#     "subs":[],"subsCut":false}]}
# It asks Linear once.
#   linear_blocks <card ID, in upper case>
linear_blocks() {
  local card=$1 key vars data found
  linear_tools
  key=$(linear_saved_key) || exit 1
  vars=$(jq -cn --arg team "${card%-*}" --arg number "${card##*-}" \
    '{team: $team, number: ($number | tonumber)}' 2>/dev/null) ||
    die "'$card' is not a card ID like ABC-122."
  data=$(linear_ask "$key" "$BLOCKS_QUERY" "$vars") || exit 1
  # Judged by what jq prints: some versions exit zero on an empty answer.
  found=$(printf '%s' "$data" | jq -c "$BLOCKS_SHAPE" 2>/dev/null) || found=
  case $found in
    '{'*) printf '%s\n' "$found" ;;
    '"none"') die "Linear has no card $card that the saved key can see." ;;
    *) die "Linear's answer was not one ocnus can read. Something between this machine and Linear may be answering for it." ;;
  esac
}

# Print every card of some Linear teams that waits to start, as one line of
# JSON (WAITING_SHAPE), or stop and say why:
#   {"cards":[{"id":"ABC-123","status":"Todo","type":"unstarted","spec":true,"plan":true,...}]}
# It asks Linear once for every WAITING_PAGE cards that wait, so once while
# there are no more than that.
#   linear_waiting <team key>...
linear_waiting() {
  local key teams vars data pages='' after='' more asked=0 found
  linear_tools
  key=$(linear_saved_key) || exit 1
  teams=$(printf '%s\n' "$@" | jq -Rcn '[inputs]')
  while :; do
    asked=$((asked + 1))
    [ "$asked" -le "$LINEAR_PAGES" ] ||
      die "Linear still had more cards that wait to start after $LINEAR_PAGES pages of $WAITING_PAGE, which is more than ocnus reads."
    vars=$(jq -cn --argjson teams "$teams" --argjson types "$WAITING_TYPES" --argjson first "$WAITING_PAGE" \
      --arg after "$after" \
      '{teams: $teams, types: $types, first: $first, after: (if $after == "" then null else $after end)}')
    data=$(linear_ask "$key" "$WAITING_QUERY" "$vars") || exit 1
    pages+=$data$'\n'
    more=$(printf '%s' "$data" | jq -r '.issues.pageInfo.hasNextPage == true' 2>/dev/null) ||
      die "Linear's answer was not one ocnus can read."
    [ "$more" = true ] || break
    # Judging what came so far would pass a part of the cards for all of them.
    after=$(printf '%s' "$data" | jq -r '.issues.pageInfo.endCursor | strings' 2>/dev/null) || after=
    [ -n "$after" ] ||
      die "Linear said it had more cards that wait to start but not where the next ones start, so some would be missed."
  done
  found=$(printf '%s' "$pages" | jq -cs "$WAITING_SHAPE" 2>/dev/null) || found=
  case $found in
    '{'*) printf '%s\n' "$found" ;;
    *) die "Linear's answer was not one ocnus can read. Something between this machine and Linear may be answering for it." ;;
  esac
}

# --- commenting on a card ---------------------------------------------------
#
# ocnus's watch on the merges comments on a card that a merge freed in part
# but that it could not start (chain.sh), so that the human hears of it on
# the card. A comment is all it writes there: nothing else in Linear is
# changed, and no relation is removed.

# The question that makes a comment. Linear takes the card by its ID, such as
# ABC-122, and answers with the comment it made and the card it is on.
COMMENT_CREATE='mutation($input: CommentCreateInput!) {
  commentCreate(input: $input) { success comment { id body issue { identifier } } }
}'

# Comment on a card, and read back from Linear's answer that the comment was
# made, on that card, or stop and say why. Its text is not read back: Linear
# may change the Markdown as it saves it. It asks Linear once, and prints
# nothing when the comment is made.
#   linear_comment <card ID, in upper case> <the comment, in Markdown>
linear_comment() {
  local card=$1 body=$2 key vars made
  linear_tools
  key=$(linear_saved_key) || exit 1
  vars=$(jq -cn --arg card "$card" --arg body "$body" '{input: {issueId: $card, body: $body}}' 2>/dev/null) ||
    die "could not put the comment on $card together."
  made=$(linear_ask "$key" "$COMMENT_CREATE" "$vars") || exit 1
  [ "$(printf '%s' "$made" | jq -r --arg card "$card" '.commentCreate | type == "object" and .success == true
      and (.comment | type == "object") and (.comment.id | type == "string")
      and .comment.issue.identifier? == $card' 2>/dev/null)" = true ] ||
    die "Linear's answer did not show the comment made on $card. Look at $card in Linear."
}

# --- moving a card ----------------------------------------------------------
#
# ocnus moves a card at four points: the hand-off that records the
# human's approval moves it, and each of its sub-issues, to its team's first
# not-started status; `task start` moves it to its team's first started
# status; `sdlc-pr` runs `linear move <card> review` once every pull request
# for it is open, which moves it to the last started status; and the hand-off
# that records its merge moves it to the first completed one. A slice's
# start and its merge move the card it was sliced from too: its start to the
# first started status, and its merge to the first completed one once every
# one of that card's sub-issues is closed. The status is picked by its kind
# and its place in the team's order, never by its name, which each team
# chooses. A card only moves forward, so a person who has moved it further on
# by hand is never undone, and a card that is done, canceled or a duplicate
# is never moved at all.

# The kinds of status a card moves through, in order. A card in a completed
# status, or one of any other kind, is closed.
MOVE_ORDER='{"triage":0,"backlog":1,"unstarted":2,"started":3,"completed":4}'

# A card in a move's question: its ids and its status.
MOVE_FIELDS='id identifier state { id name type position }'
# The question for a move: the card, its status, and its team's statuses.
MOVE_QUERY='query($team: String!, $number: Float!) {
  issues(first: 1, filter: {team: {key: {eq: $team}}, number: {eq: $number}}) {
    nodes { '$MOVE_FIELDS'
      team { states(first: 250) { nodes { id name type position } } } }
  }
}'
# The question for a start's move and a merge's, which move a slice's parent
# too: the same, and the card's parent with its status, its team's statuses
# and its sub-issues with the kind of status each is in, so that the merge can
# tell whether they are all closed. A card with no parent has null there.
PARENT_QUERY='query($team: String!, $number: Float!) {
  issues(first: 1, filter: {team: {key: {eq: $team}}, number: {eq: $number}}) {
    nodes { '$MOVE_FIELDS'
      team { states(first: 250) { nodes { id name type position } } }
      parent { '$MOVE_FIELDS'
        team { states(first: 250) { nodes { id name type position } } }
        children(first: '$READ_SUBS') { nodes { identifier state { type } } pageInfo { hasNextPage } } } }
  }
}'
# The question for the approval's move, which moves the card's sub-issues
# too: the same, and each sub-issue with its status and its own team's
# statuses. Linear caps what one question may cost, and each sub-issue's
# statuses count again, so fewer are asked for than for the card itself.
APPROVED_QUERY='query($team: String!, $number: Float!) {
  issues(first: 1, filter: {team: {key: {eq: $team}}, number: {eq: $number}}) {
    nodes { '$MOVE_FIELDS'
      team { states(first: 250) { nodes { id name type position } } }
      children(first: 50) { nodes { '$MOVE_FIELDS'
        team { states(first: 50) { nodes { id name type position } } } } } }
  }
}'

# From the answer to MOVE_QUERY, PARENT_QUERY or APPROVED_QUERY, on stdin,
# what to do with each card: a list of {card, plan}, the card first and then,
# for approved, each of its sub-issues, or for started and completed, its
# parent, if it has one, marked parent: true; or "none" when Linear has no
# such card. $card is the card's ID, $to is where to move to, approved,
# started, review or completed, and $order is MOVE_ORDER. The target is the
# status of that kind that comes first in the card's team's order (approved is
# the first unstarted one); for review it is the started status that comes
# last, which in a team with one started status is that one. A card moves only
# when the target is further along: a later kind, or a later place within the
# same kind. For completed, a parent that would move stays instead while any
# of its sub-issues other than the card is open, with a plan of "open" naming
# them and how many it has in all; and one with more sub-issues than were
# read is "unread", since one of the rest may be open. An answer with a card
# in it that cannot be read did not come from Linear, so none is moved.
MOVE_PLAN='
  def place: (.position | numbers) // 1000000;
  def card_id: if (.identifier | type) != "string" or (.identifier | test("^[A-Za-z][A-Za-z0-9]*-[0-9]+$") | not)
    then error("unreadable") else .identifier | ascii_upcase end;
  (if $to == "review" then "started" elif $to == "approved" then "unstarted" else $to end) as $kind
  | def plan:
      .state as $now
      | if (.id | type) != "string" or ($now.id? | type) != "string"
          or ($now.type? | type) != "string" or (.team.states.nodes? | type) != "array"
        then error("unreadable") else . end
      | ([.team.states.nodes[] | select(.type == $kind and (.id | type) == "string")]
         | sort_by(place) | if $to == "review" then last else first end) as $target
      | if $target == null then {state: "notarget"}
        elif $now.id == $target.id then {state: "there", now: $now.name}
        elif $order[$now.type] == null or $now.type == "completed" then {state: "closed", now: $now.name}
        elif $order[$target.type] > $order[$now.type]
          or ($target.type == $now.type and ($target | place) > ($now | place))
          then {state: "move", id: .id, to: $target.id, name: $target.name, was: $now.name}
        else {state: "past", now: $now.name, name: $target.name}
        end;
  if (.issues.nodes | type) != "array" then error("no list of cards")
  elif (.issues.nodes | length) == 0 then "none"
  else .issues.nodes[0]
    | [{card: $card, plan: plan}]
      + if $to != "approved" then []
        elif (.children.nodes | type) != "array" then error("no list of sub-issues")
        else [.children.nodes[] | {card: card_id, plan: plan}]
        end
      + if ($to != "started" and $to != "completed") or .parent == null then []
        else .parent | card_id as $parent | plan as $plan
          | if $to != "completed" or $plan.state != "move" then [{card: $parent, plan: $plan, parent: true}]
            elif (.children.nodes | type) != "array" or (.children.pageInfo.hasNextPage | type) != "boolean"
              then error("no list of sub-issues")
            else [.children.nodes[]
                | if (.state.type? | type) != "string" then error("unreadable") else . end
                | {id: card_id, type: .state.type}] as $subs
              | [$subs[] | select(.id != $card and $order[.type] != null and .type != "completed") | .id] as $open
              | if .children.pageInfo.hasNextPage then [{card: $parent, plan: {state: "unread"}, parent: true}]
                elif ($open | length) > 0
                  then [{card: $parent, plan: {state: "open", now: $plan.was, open: $open, total: ($subs | length)}, parent: true}]
                else [{card: $parent, plan: $plan, parent: true}]
                end
            end
        end
  end'

# Ask Linear what to do with a card and, for approved, its sub-issues, or for
# started and completed, its parent, and print the list MOVE_PLAN makes, as
# one line of JSON; or stop and say why.
#   move_plans <card ID, in upper case> <approved|started|review|completed>
move_plans() {
  local card=$1 to=$2 query=$MOVE_QUERY key vars data plans
  case $to in
    approved) query=$APPROVED_QUERY ;;
    started | completed) query=$PARENT_QUERY ;;
  esac
  linear_tools
  key=$(linear_saved_key) || exit 1
  vars=$(jq -cn --arg team "${card%-*}" --arg number "${card##*-}" \
    '{team: $team, number: ($number | tonumber)}' 2>/dev/null) ||
    die "'$card' is not a card ID like ABC-122."
  data=$(linear_ask "$key" "$query" "$vars") || exit 1
  plans=$(printf '%s' "$data" |
    jq -c --arg card "$card" --arg to "$to" --argjson order "$MOVE_ORDER" "$MOVE_PLAN" 2>/dev/null) || plans=
  case $plans in
    '['*) printf '%s\n' "$plans" ;;
    '"none"') die "Linear has no card $card that the saved key can see." ;;
    *) die "Linear's answer was not one ocnus can read. Something between this machine and Linear may be answering for it." ;;
  esac
}

# Move one card by its plan from MOVE_PLAN, and read the change back: the
# card has to be in the status asked for. It says where the card is now, or
# stops and says why it was not moved. A parent whose other slices are open
# stays where it is, which is not a failure.
#   move_by_plan <card ID> <its plan, as JSON> <approved|started|review|completed>
move_by_plan() {
  local card=$1 plan=$2 kind key data saved
  case $3 in
    approved) kind=unstarted ;;
    review) kind=started ;;
    *) kind=$3 ;;
  esac
  case $(printf '%s' "$plan" | jq -r '.state' 2>/dev/null) in
    move) ;;
    there) say "$card is in $(printf '%s' "$plan" | jq -r '.now') already"; return ;;
    past) say "$card stays in $(printf '%s' "$plan" | jq -r '.now'), which is past $(printf '%s' "$plan" | jq -r '.name'): a card only moves forward"; return ;;
    closed) say "$card stays in $(printf '%s' "$plan" | jq -r '.now'), which is closed: a card that is done or canceled is never moved"; return ;;
    open) say "$card stays in $(printf '%s' "$plan" | jq -r '
        (.open | length) as $n
        | "\(.now): \($n) of its \(.total) slices \(if $n == 1 then "is" else "are" end) still open (\(.open | join(", ")))"')"
      return ;;
    unread) die "it has more than $READ_SUBS sub-issues, more than ocnus reads" ;;
    notarget) die "team ${card%-*} has no $kind status in Linear." ;;
    *) die "Linear's answer was not one ocnus can read. Something between this machine and Linear may be answering for it." ;;
  esac
  key=$(linear_saved_key) || exit 1
  data=$(linear_update "$key" "$(printf '%s' "$plan" | jq -r '.id')" \
    "$(printf '%s' "$plan" | jq -c '{stateId: .to}')" 'state { id name }') || exit 1
  # What Linear says the card is in now: the status asked for.
  saved=$(printf '%s' "$data" | jq -r '.issueUpdate.issue.state.id // empty' 2>/dev/null) || saved=
  [ "$saved" = "$(printf '%s' "$plan" | jq -r '.to')" ] ||
    die "Linear did not save $card in $(printf '%s' "$plan" | jq -r '.name'): its answer shows it in $(printf '%s' "$data" | jq -r '.issueUpdate.issue.state.name // "no status"' 2>/dev/null || printf 'no status'). Look at the card in Linear."
  say "$card moved to $(printf '%s' "$plan" | jq -r '.name') in Linear (it was $(printf '%s' "$plan" | jq -r '.was'))"
}

# What linear_move says of a card it could not move: the card's ID, then this,
# then why. A line it says of a card that moved, or stays, never matches.
NOT_MOVED_RE='^([A-Z][A-Z0-9]*-[0-9]+) was not moved in Linear(: (.*))?$'

# Move a card forward to its team's first status of a kind, or for review its
# last started one, or leave it where it is and say why. For approved, each of
# the card's sub-issues is moved after it the same way, by its own team's
# statuses: each card on its own, so one that stays or cannot be moved never
# keeps another from moving. For started and completed, the card's parent, if
# it has one, is moved after it the same way, by its own team's statuses; for
# completed only once the card itself is closed, so a card that was not moved
# leaves its parent untried, and only once every other sub-issue of the
# parent is closed too. It says one line for each card: where it is now, or
# "<card> was not moved in Linear: <why>". It returns 1 when a card was not
# moved; when Linear cannot be asked, that is the card itself.
#   linear_move <card ID, in upper case> <approved|started|review|completed>
linear_move() {
  local card=$1 to=$2 plans each out id role plan failed=0 card_failed=0
  if ! plans=$(move_plans "$card" "$to" 2>&1); then
    out=${plans#ocnus: }
    say "$card was not moved in Linear${out:+: ${out//$'\n'/ }}"
    return 1
  fi
  # One line for each card: its ID, whether it is the card's parent, then its
  # plan.
  each=$(printf '%s' "$plans" |
    jq -r '.[] | .card + " " + (if .parent == true then "parent" else "card" end) + " " + (.plan | tojson)' 2>/dev/null) || each=
  if [ -z "$each" ]; then
    say "$card was not moved in Linear: Linear's answer was not one ocnus can read"
    return 1
  fi
  while read -r id role plan; do
    [ -n "$id" ] || continue
    if [ "$role" = parent ] && [ "$to" = completed ] && [ "$card_failed" = 1 ]; then
      say "$id was not moved in Linear: its slice $card was not moved"
      failed=1
    elif out=$(move_by_plan "$id" "$plan" "$to" 2>&1); then
      say "$out"
    else
      out=${out#ocnus: }
      say "$id was not moved in Linear${out:+: ${out//$'\n'/ }}"
      failed=1
      [ "$role" = parent ] || [ "$id" != "$card" ] || card_failed=1
    fi
  done <<< "$each"
  return "$failed"
}

# The first sentence of a message from die, on one line, with no "ocnus: "
# before it. The rest of such a message is often advice for a command that
# stops, such as to run it again, which is wrong for a step that goes on.
first_sentence() {
  local why=$1
  why=${why#ocnus: }; why=${why%%$'\n'*}; why=${why%%. *}; why=${why%.}
  printf '%s' "$why"
}

# Move a card as linear_move does, for a command whose own work is done by
# then and must not be undone by Linear: it never stops. It prints what
# linear_move said, one line for each card, with only the first sentence of
# why a card was not moved, and returns 1 when a card was not moved.
#   linear_move_note <card ID, in upper case> <approved|started|completed>
linear_move_note() {
  local out line rc=0
  out=$(linear_move "$1" "$2" 2>&1) || rc=1
  while IFS= read -r line; do
    if [[ $line =~ $NOT_MOVED_RE ]] && [ -n "${BASH_REMATCH[3]}" ]; then
      say "${BASH_REMATCH[1]} was not moved in Linear: $(first_sentence "${BASH_REMATCH[3]}")"
    else
      say "$line"
    fi
  done <<< "$out"
  return "$rc"
}

# The places `linear move` takes a card to, in the order a card goes through
# them. done is the first completed status, which linear_move calls
# completed.
MOVE_WORDS='approved started review done'

# Move a card forward in Linear, by the rules of linear_move: approved is its
# team's first not-started status (Todo in Lab, Ready for Dev in PHY), and
# each of its sub-issues' too; started is its team's first started status,
# review its last started one (In Review in Lab and PHY), and done its first
# completed one. For a slice, started and done move the card it was sliced
# from too, done only once every one of that card's sub-issues is closed.
# Moving the card is the whole of this command, unlike in `task start` and
# `task handoff`, so a move that cannot be made stops it, saying which card
# was not moved, and why. A card that is there already, further on or closed
# stays where it is, and so does a parent with slices still open, and that is
# not a failure.
#   ocnus linear move <card> <approved|started|review|done>
linear_move_cmd() {
  local card=${1:-} word=${2:-} to out line
  [ "$#" -eq 2 ] ||
    die "usage: ocnus linear move <card> <$(printf '%s' "$MOVE_WORDS" | tr ' ' '|')>, like: ocnus linear move ABC-122 review"
  [[ $card =~ $CARD_RE ]] || die "'$card' is not a card ID like ABC-122."
  card=$(printf '%s' "$card" | tr '[:lower:]' '[:upper:]')
  in_list "$word" "$MOVE_WORDS" ||
    die "'$word' is not a place a card moves to. A card moves to one of: $MOVE_WORDS."
  to=$word
  [ "$word" != done ] || to=completed
  if out=$(linear_move "$card" "$to" 2>&1); then
    say "$out"
    return
  fi
  # What happened to each card is said, a card that was not moved as an
  # error, and then the command stops.
  while IFS= read -r line; do
    if [[ $line =~ $NOT_MOVED_RE ]]; then printf 'ocnus: %s\n' "$line" >&2
    else say "$line"
    fi
  done <<< "$out"
  exit 1
}

cmd_linear() {
  case ${1:-} in
    key) shift; linear_key "$@" ;;
    type) shift; linear_type "$@" ;;
    section) shift; linear_section "$@" ;;
    slices) shift; linear_slices "$@" ;;
    block) shift; linear_block "$@" ;;
    move) shift; linear_move_cmd "$@" ;;
    read) shift; linear_read "$@" ;;
    archive) shift; linear_archive_cmd "$@" ;;
    *) die "usage: ocnus linear key, or: ocnus linear read <card> [--json], or: ocnus linear type <card> <feat|fix|chore>, or: ocnus linear section <card> <Specification|Plan|Breakdown|Review> [--replace], or: ocnus linear slices <card>, or: ocnus linear block <card> <blocker>..., or: ocnus linear move <card> <approved|started|review|done>, or: ocnus linear archive [on|off|--json] (see: ocnus help)" ;;
  esac
}
