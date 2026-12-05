# What each card's agents used, in tokens and in dollars, by step: the cost
# file, what writes it and what reads it. Sourced by cli/ocnus.

# Every agent `task new` and `task build` start in claude has a status line
# command, `ocnus usage record <space> <card> <phase> <account>`
# (usage.sh). Claude Code runs it as the session starts and each time the
# status line updates, and hands it a JSON that names the session, the file
# of its transcript and cost.total_cost_usd: what the session has cost so far
# at API prices, the subagents it started among it. The transcript is a file
# of JSON lines that only grows. A model turn is one message, written as a
# line for each of its parts, each with the message's id and the same usage:
# its input, output, cache read and cache write tokens. A subagent's turns
# are in a file of its own, under subagents/ in the folder named as the
# transcript is without .jsonl.
#
# cost_record adds what was written since the last reading to sums in the
# cost file, so the figures move as the agent works and are still there once
# Claude Code no longer keeps the transcript. No row is kept for a turn, only
# the sums:
#   sessions  each Claude Code session an agent ran in: its space, card and
#             phase, its transcript, when it was first and last read, in UTC
#             as a hand-off's time is, the cost last seen and how many
#             readings were saved
#   files     each transcript file: how many bytes of it were read, and the
#             last message counted
#   spent     the tokens, and the cost in whole millionths of a dollar, by
#             session, by the hand-off the turns came after, by the day the
#             reading was saved on, in this machine's time, and by the
#             account the agent ran on, api or subscription
# `task log` (handoff.sh) and `usage` (usage.sh) only read it, attached
# read-only, as host_work (host.sh) attaches the hand-off store.
COST_DB=$ENT_HOME/cost.db

COST_TABLES='create table if not exists sessions (
    id text primary key, space text not null, card text not null, phase text not null,
    transcript text, first_at text not null, last_at text not null,
    cost integer not null default 0, readings integer not null default 0);
  create table if not exists files (
    session text not null, path text not null, bytes integer not null default 0, last text,
    primary key (session, path));
  create table if not exists spent (
    session text not null, handoff integer not null, day text not null, account text not null,
    input integer not null default 0, output integer not null default 0,
    cache_read integer not null default 0, cache_write integer not null default 0,
    cost integer not null default 0,
    primary key (session, handoff, day, account));'

# A message's id as a transcript gives it: letters, digits, _ and -. Nothing
# else goes into a statement, so no line of a transcript can change one.
COST_ID='^[A-Za-z0-9_-]{1,200}$'

# Is $1 a space's name: lowercase letters, digits and dashes? Each is named,
# with no range: in a UTF-8 locale, bash 3.2 takes a-z in a pattern for
# upper case letters too.
cost_space() { case ${1:-} in '' | *[!abcdefghijklmnopqrstuvwxyz0123456789-]*) return 1 ;; esac; }

# The statement that attaches the file $1 read-only under the name $2, as
# host_work attaches the hand-off store: its path as a URI, in which %, ? and
# # would be read as something else.
cost_attach() {
  local uri=${1//\%/%25}
  uri=${uri//\?/%3F}
  uri=${uri//\#/%23}
  printf 'attach %s as %s;' "$(sql_str "file:$uri?mode=ro")" "$2"
}

# How many of the $3 bytes that follow the first $2 bytes of the file $1 are
# whole lines: all of them when the last is a newline, and else those up to
# the last newline, since a line Claude Code is still writing is read once
# it is whole.
cost_whole() {
  local f=$1 from=$2 n=$3 lines
  [ "$n" -gt 0 ] || { printf 0; return 0; }
  if [ "$(tail -c +"$((from + n))" "$f" 2>/dev/null | head -c 1 | wc -l | tr -d '[:space:]')" = 1 ]; then
    printf '%s' "$n"
    return 0
  fi
  lines=$(tail -c +"$((from + 1))" "$f" 2>/dev/null | head -c "$n" | wc -l | tr -d '[:space:]')
  case $lines in '' | 0 | *[!0-9]*) printf 0; return 0 ;; esac
  tail -c +"$((from + 1))" "$f" 2>/dev/null | head -c "$n" | head -n "$lines" | wc -c | tr -d '[:space:]'
}

# The id of the last model turn in the first $2 bytes of the transcript file
# $1, or nothing: the message a first reading marks as counted, so that a
# part of it written later is not taken for a new turn. Only the last
# megabyte is looked at, so a long transcript costs no more than a short one.
cost_last() {
  local f=$1 whole=$2 from=0
  [ "$whole" -le 1048576 ] || from=$((whole - 1048576))
  tail -c +"$((from + 1))" "$f" 2>/dev/null | head -c "$((whole - from))" |
    jq -rRn --arg id "$COST_ID" '[inputs | fromjson? | select(type == "object" and .type == "assistant")
      | .message | select(type == "object") | .id | strings | select(test($id))] | last // ""' 2>/dev/null
}

# The jq that reads whole lines of a transcript, as raw lines on stdin, and
# prints: the id of the last model turn in them, or $last when there is none;
# then, for each message but $last, which an earlier reading counted, a
# statement that puts its time, cut to the second, and its four counts into
# the table turns; then the word read, which says that every line was read.
# A message's lines are one turn: the time is its first line's and the
# counts its last line's. A line that is not JSON, or not a model turn, is
# passed over, and a time that is not one is $now. $q is the quote around a
# value in a statement: an id and a time hold none.
# shellcheck disable=SC2016
COST_TURNS='def n: if type == "number" and . >= 0 then floor else 0 end;
  [inputs | fromjson? | select(type == "object" and .type == "assistant") | . as $line | .message
   | select(type == "object" and (.id | type) == "string" and (.usage | type) == "object")
   | select(.id | test($id))
   | {id, at: ($line.timestamp
        | if type == "string" and test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?Z$")
          then .[0:19] + "Z" else $now end),
      u: (.usage | [(.input_tokens | n), (.output_tokens | n), (.cache_read_input_tokens | n),
                    (.cache_creation_input_tokens | n)])}]
  | (if length > 0 then .[-1].id else $last end),
    (reduce .[] as $m ({ids: [], by: {}};
        if .by[$m.id] then .by[$m.id].u = $m.u else .ids += [$m.id] | .by[$m.id] = $m end)
      | . as $all | $all.ids[] | select(. != $last) | $all.by[.]
      | "insert into turns values (\($q)\(.id)\($q), \($q)\(.at)\($q), \(.u[0]), \(.u[1]), \(.u[2]), \(.u[3]));"),
    "read"'

# Add to the cost file what the session in the status line JSON $1 has used
# since its last reading. The four words after it are the ones its agent was
# started with: the space, the card, the phase, write-up or build, and the
# account, api or subscription. usage_record runs it in a shell of its own,
# with no output, so nothing it does can show in the agent's status line or
# stop it.
#
# A session's first reading saves the session, marks each of its transcript
# files as read to its end and takes its cost so far as the base. Claude Code
# runs the status line as a session starts, so a new session is counted
# whole, and nothing a continued or copied session did before its first
# reading is counted.
#
# Every later reading reads the whole lines added to the transcript and to
# each .jsonl file under subagents/, a file that was not there before from
# its top, and counts each message's usage once (COST_TURNS). A turn follows
# the card's latest hand-off whose time is earlier than its own, read from
# the hand-off store, attached read-only. The row that ends its agent's phase
# is left out: a write-up agent's turn follows only a new, define, plan or
# breakdown row, and a build agent's never the merge, done with merged next.
# So what an agent says after `task start`, or after its merge is recorded,
# counts on that row. The cost added is the total less the one last seen, put
# with the newest turn read, or with the latest hand-off when none was read.
# A total below the last seen is a session whose count began again, and is
# added whole.
#
# A reading is saved in one transaction, and only when no other reading of
# the session was saved since this one began, by the count in sessions. So a
# run Claude Code cancels, or two at once, never count a turn twice, and the
# next run goes on from the bytes saved.
#
# Nothing is recorded without jq or sqlite3, with words that are not a
# space, a card ID, a phase and an account, with no session ID in the JSON,
# or when the cost file cannot be written.
#   cost_record <status line JSON> <space> <card> <phase> <account>
cost_record() {
  local json=$1 space=$2 card=$3 phase=$4 account=$5
  command -v jq >/dev/null 2>&1 && have_sqlite || return 0
  cost_space "$space" && [[ $card =~ $CARD_RE ]] || return 0
  case $phase in write-up | build) ;; *) return 0 ;; esac
  case $account in api | subscription) ;; *) return 0 ;; esac
  card=$(printf '%s' "$card" | tr '[:lower:]' '[:upper:]')

  # The session, its cost so far in millionths of a dollar, or nothing when
  # the JSON has none, and its transcript.
  local sep=$'\x1f' sid='' total='' transcript=''
  IFS=$sep read -r sid total transcript <<< "$(jq -rn '[inputs] | last | select(type == "object")
    | (.session_id | if type == "string" and test("^[A-Za-z0-9_.-]{1,128}$") then . else "" end) as $s
    | (.cost | if type == "object" then .total_cost_usd else null end
       | if type == "number" and . >= 0 and . < 1000000000 then . * 1000000 | round else "" end) as $c
    | (.transcript_path | if type == "string" and (test("[[:cntrl:]]") | not) then . else "" end) as $t
    | "\($s)\u001f\($c)\u001f\($t)"' <<< "$json" 2>/dev/null)"
  [ -n "$sid" ] || return 0
  case $total in *[!0-9]*) total='' ;; esac
  case $transcript in /*) ;; *) transcript='' ;; esac
  mkdir -p "$ENT_HOME" 2>/dev/null || return 0

  # What the cost file holds of the session: how many readings were saved and
  # the cost last seen, and how far each of its files was read.
  local now state kind a b c readings='' seen=0
  local paths=() bytes=() lasts=()
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  state=$(store -separator "$sep" "$COST_DB" "$COST_TABLES
    select 's', readings, cost from sessions where id = $(sql_str "$sid");
    select 'f', path, bytes, coalesce(last, '') from files where session = $(sql_str "$sid");") || return 0
  while IFS=$sep read -r kind a b c; do
    case $kind in
      s) readings=$a seen=$b ;;
      f) paths+=("$a"); bytes+=("$b"); lasts+=("$c") ;;
    esac
  done <<< "$state"
  case $readings$seen in *[!0-9]*) return 0 ;; esac

  # The session's transcript files: its own, and its subagents'.
  local files=() f
  if [ -n "$transcript" ]; then
    files=("$transcript")
    if [ "${transcript%.jsonl}" != "$transcript" ] && [ -d "${transcript%.jsonl}/subagents" ]; then
      while IFS= read -r f; do
        case $f in '' | *[[:cntrl:]]*) ;; *) files+=("$f") ;; esac
      done <<< "$(find "${transcript%.jsonl}/subagents" -type f -name '*.jsonl' 2>/dev/null | LC_ALL=C sort)"
    fi
  fi

  local sqlsid turns='' filed='' i size from last whole got
  sqlsid=$(sql_str "$sid")
  for f in ${files[@]+"${files[@]}"}; do
    [ -f "$f" ] && [ -r "$f" ] || continue
    size=$(wc -c < "$f" 2>/dev/null | tr -d '[:space:]')
    case $size in '' | *[!0-9]*) continue ;; esac
    from=0 last='' i=0
    while [ "$i" -lt "${#paths[@]}" ]; do
      if [ "${paths[$i]}" = "$f" ]; then
        from=${bytes[$i]} last=${lasts[$i]}
        break
      fi
      i=$((i + 1))
    done
    case $from in '' | *[!0-9]*) continue ;; esac
    if [ -z "$readings" ] || [ "$size" -lt "$from" ]; then
      # The first reading, or a file shorter than what was read of it, which
      # is another file by now: it is read from its end on.
      whole=$(cost_whole "$f" 0 "$size")
      case $whole in '' | *[!0-9]*) continue ;; esac
      last=$(cost_last "$f" "$whole")
      [[ $last =~ $COST_ID ]] || last=''
      from=0
    else
      whole=$(cost_whole "$f" "$from" "$((size - from))")
      case $whole in '' | 0 | *[!0-9]*) continue ;; esac
      got=$(tail -c +"$((from + 1))" "$f" 2>/dev/null | head -c "$whole" |
        jq -rRn --arg id "$COST_ID" --arg last "$last" --arg now "$now" --arg q "'" "$COST_TURNS" 2>/dev/null)
      # Without its last word, jq did not read every line: read them again
      # next time.
      [ "${got##*$'\n'}" = read ] || continue
      got=${got%read}
      got=${got%$'\n'}
      last=${got%%$'\n'*}
      [[ $last =~ $COST_ID ]] || last=''
      case $got in *$'\n'*) turns="$turns${got#*$'\n'}"$'\n' ;; esac
    fi
    filed="$filed
      insert into files (session, path, bytes, last)
        select $sqlsid, $(sql_str "$f"), $((from + whole)), $(sql_str "$last") where exists (select 1 from ok)
        on conflict (session, path) do update set bytes = excluded.bytes, last = excluded.last;"
  done

  # The cost to add, and the cost to remember.
  local delta=0 cost=$seen
  if [ -n "$total" ]; then
    cost=$total
    if [ -z "$readings" ]; then delta=0
    elif [ "$total" -ge "$seen" ]; then delta=$((total - seen))
    else delta=$total
    fi
  fi

  # The hand-offs a turn of this agent can follow, and the one it follows:
  # @ stands for the turn's time.
  local attach='' hand allowed follows sqlnow guard session
  hand='(select null as id, null as at, null as space, null as card, null as step, null as status, null as next where 0)'
  if [ -f "$STORE" ]; then
    attach=$(cost_attach "$STORE" h)
    hand=h.handoffs
  fi
  if [ "$phase" = write-up ]; then allowed="x.step in ('new', 'define', 'plan', 'breakdown')"
  else allowed="not (x.status = 'done' and coalesce(x.next, '') = 'merged')"
  fi
  follows="coalesce((select x.id from $hand x where x.space = $(sql_str "$space") and x.card = $(sql_str "$card")
    and $allowed and x.at < @ order by x.at desc, x.id desc limit 1), 0)"
  sqlnow=$(sql_str "$now")
  if [ -z "$readings" ]; then
    guard="not exists (select 1 from sessions where id = $sqlsid)"
    session="insert into sessions (id, space, card, phase, transcript, first_at, last_at, cost, readings)
      select $sqlsid, $(sql_str "$space"), $(sql_str "$card"), $(sql_str "$phase"), $(sql_str "$transcript"),
        $sqlnow, $sqlnow, $cost, 1
      where exists (select 1 from ok);"
  else
    guard="(select readings from sessions where id = $sqlsid) = $readings"
    session="update sessions set last_at = $sqlnow, cost = $cost, readings = readings + 1,
        transcript = coalesce($(sql_str "$transcript"), transcript)
      where id = $sqlsid and exists (select 1 from ok);"
  fi
  # The statements go to sqlite3 on its stdin: a long reading's turns are too
  # many for one argument. -bail stops at the first that fails, and the
  # transaction it leaves open is never saved.
  printf '%s\n' "$attach
    begin immediate;
    create temp table turns (id text, at text, input integer, output integer, cache_read integer, cache_write integer);
    $turns
    create temp table ok as select 1 as yes where $guard;
    create temp table placed as select t.*, ${follows//@/t.at} as handoff from turns t;
    insert into spent (session, handoff, day, account, input, output, cache_read, cache_write)
      select $sqlsid, handoff, date('now', 'localtime'), '$account',
        sum(input), sum(output), sum(cache_read), sum(cache_write)
      from placed where exists (select 1 from ok) group by handoff
      on conflict (session, handoff, day, account) do update set
        input = input + excluded.input, output = output + excluded.output,
        cache_read = cache_read + excluded.cache_read, cache_write = cache_write + excluded.cache_write;
    insert into spent (session, handoff, day, account, cost)
      select $sqlsid, coalesce((select handoff from placed order by at desc, rowid desc limit 1), ${follows//@/$sqlnow}),
        date('now', 'localtime'), '$account', $delta
      where $delta <> 0 and exists (select 1 from ok)
      on conflict (session, handoff, day, account) do update set cost = cost + excluded.cost;
    $filed
    $session
    commit;" | store -bail "$COST_DB" >/dev/null || return 0
}

# --- the figures beside the log's rows ----------------------------------------

# SQL for a count of tokens as text with room for little: 950, 42k, 1.2M,
# 3.4B. @ stands for the count.
sql_tokens() {
  local t="case when @ < 1000 then cast(@ as text)
    when @ < 999500 then cast(round(@ / 1000.0) as integer) || 'k'
    when @ < 999950000 then printf('%.1f', @ / 1000000.0) || 'M'
    else printf('%.1f', @ / 1000000000.0) || 'B' end"
  printf '%s' "${t//@/$1}"
}

# SQL for millionths of a dollar as dollars and cents: $1.09. @ stands for
# the millionths.
sql_dollars() {
  local t="'\$' || printf('%.2f', @ / 1000000.0)"
  printf '%s' "${t//@/$1}"
}

# SQL that goes on from the log's view (log_view, in handoff.sh) of the space
# $1, after its table shown, and adds the table told: what the agents used,
# for each row of the log, for the step each card is in, and for each card.
# $2 is 1 when the cost file is attached as c, and 0 when there is none to
# read, which leaves every row not recorded.
#
#   part 0  a row of the log, by its id. Its figures are those of the turns
#           that follow the row before it, so they are the step's that the
#           row ended.
#   part 1  the step the card is in: the turns that follow its latest row,
#           under that row's id. A card that has merged has none.
#   part 2  the card: the rows' figures and the step's it is in, added.
#           missing is how many of those are not recorded.
#
# A row's figures are recorded when a session of its phase, build for the
# build, review and pr rows and write-up for the define, plan and breakdown
# rows, had its first reading in the row's run and no later than the row. A
# new or start row goes by the row after it, so by the write-up's session and
# the build's, and the step the card is in by any session of its phase in
# the run. The question ocnus's watch asks about a card it could not start,
# and the human's answer to it, come between the write-up phase and the
# build phase, with no agent of their own: what the write-up agent said after
# the approval is on them, as on a start row, so they go by the write-up's
# session. What is not recorded has null in tokens and cost, never 0, and
# adds nothing to its card's total.
#
# tokens and cost are JSON, as `task log --json` gives them:
#   {"total", "input", "output", "cache_read", "cache_write", "cache_share",
#    "short", "text"}: total is the four added, cache_share is cache read
#     over all that went in, input, cache read and cache write, from 0 to 1,
#     short is as 420k, and text as 378k in (88% from cache), 42k out
#   {"usd", "spent", "kind", "text"}: spent is the part of usd from sessions
#     on an API key, and kind says which cost it is: api-prices, what the
#     work would cost at API prices, not money paid; spend, on a key; or
#     both. What used nothing says what its card's sessions say.
# line is the two texts, as the plain log gives them.
cost_view() {
  local space on=$2
  space=$(sql_str "$1")
  if [ "$on" = 1 ]; then
    printf '%s' ", sess as (select id, card, phase, first_at from c.sessions where space = $space),
    used as (
      select s.card as card, p.handoff as handoff, sum(p.input) as input, sum(p.output) as output,
        sum(p.cache_read) as cache_read, sum(p.cache_write) as cache_write, sum(p.cost) as cost,
        sum(case when p.account = 'api' then p.cost else 0 end) as api,
        max(p.account = 'api') as on_api, max(p.account <> 'api') as on_sub
      from c.spent p join c.sessions s on s.id = p.session where s.space = $space
      group by s.card, p.handoff)"
  else
    printf '%s' ", sess (id, card, phase, first_at) as (select null, null, null, null where 0),
    used (card, handoff, input, output, cache_read, cache_write, cost, api, on_api, on_sub) as (
      select null, null, null, null, null, null, null, null, null, null where 0)"
  fi
  printf '%s' ", accounts as (select card, max(on_api) as on_api, max(on_sub) as on_sub from used group by card),
    spans as (
      select id, at, card, step, status, next, after, prev,
        min(at) over (partition by card, run) as run_at,
        lead(at) over (partition by card order by id) as next_at
      from shown),
    phased as (
      select *,
        case when step in ('new', 'define', 'plan', 'breakdown') or (step = 'start' and status <> 'done')
            then 'write-up'
          when step in ('start', 'build', 'review', 'pr') then 'build' end as phase,
        case when step = 'new' or (step = 'start' and status = 'done') then next_at else at end as until,
        case when status = 'done' and next is not null then next else step end as stands
      from spans),
    units as (
      select p.card as card, p.id as id, 0 as part, p.step as step,
        exists (select 1 from sess s where s.card = p.card and s.phase = p.phase
          and s.first_at >= p.run_at and (p.until is null or s.first_at <= p.until)) as recorded,
        coalesce(u.input, 0) as input, coalesce(u.output, 0) as output,
        coalesce(u.cache_read, 0) as cache_read, coalesce(u.cache_write, 0) as cache_write,
        coalesce(u.cost, 0) as cost, coalesce(u.api, 0) as api,
        coalesce(u.on_api, 0) as on_api, coalesce(u.on_sub, 0) as on_sub
      from phased p left join used u on u.card = p.card and u.handoff = p.prev
      union all
      select p.card, p.id, 1, p.stands,
        exists (select 1 from sess s where s.card = p.card and s.first_at >= p.run_at
          and s.phase = case when p.stands in ('build', 'review', 'pr') then 'build' else 'write-up' end),
        coalesce(u.input, 0), coalesce(u.output, 0), coalesce(u.cache_read, 0), coalesce(u.cache_write, 0),
        coalesce(u.cost, 0), coalesce(u.api, 0), coalesce(u.on_api, 0), coalesce(u.on_sub, 0)
      from phased p left join used u on u.card = p.card and u.handoff = p.id
      where p.after is null and not (p.status = 'done' and coalesce(p.next, '') = 'merged')),
    sums as (
      select card, id, part, step, recorded, input, output, cache_read, cache_write, cost, api, on_api, on_sub,
        0 as missing
      from units
      union all
      select card, null, 2, null, max(recorded),
        sum(case when recorded then input else 0 end), sum(case when recorded then output else 0 end),
        sum(case when recorded then cache_read else 0 end), sum(case when recorded then cache_write else 0 end),
        sum(case when recorded then cost else 0 end), sum(case when recorded then api else 0 end),
        max(case when recorded then on_api else 0 end), max(case when recorded then on_sub else 0 end),
        sum(not recorded)
      from units group by card),
    sized as (
      select s.*, s.input + s.output + s.cache_read + s.cache_write as total,
        s.input + s.cache_read + s.cache_write as went_in,
        case when s.on_api and s.on_sub then 'both' when s.on_api then 'spend' when s.on_sub then 'api-prices'
          when a.on_api and not a.on_sub then 'spend' else 'api-prices' end as kind
      from sums s left join accounts a on a.card = s.card),
    worded as (
      select *,
        $(sql_tokens went_in) || ' in ('
          || cast(round(case when went_in > 0 then cache_read * 100.0 / went_in else 0 end) as integer)
          || '% from cache), ' || $(sql_tokens output) || ' out' as tokens_text,
        case kind when 'spend' then $(sql_dollars cost) || ' spent on the API key'
          when 'both' then '≈' || $(sql_dollars cost) || ' at API prices, ' || $(sql_dollars api)
            || ' of it spent on the API key'
          else '≈' || $(sql_dollars cost) || ' at API prices' end as cost_text
      from sized),
    told as (
      select card, id, part, step, recorded, missing, total,
        case when recorded then json_object('total', total, 'input', input, 'output', output,
          'cache_read', cache_read, 'cache_write', cache_write,
          'cache_share', case when went_in > 0 then round(cache_read * 1.0 / went_in, 4) else 0 end,
          'short', $(sql_tokens total), 'text', tokens_text) end as tokens,
        case when recorded then json_object('usd', cost / 1000000.0, 'spent', api / 1000000.0,
          'kind', kind, 'text', cost_text) end as cost,
        $(sql_tokens total) as short, cost_text,
        case when recorded then tokens_text || ', ' || cost_text else 'not recorded' end as line
      from worded)"
}

# What the agents ocnus started on an Anthropic API key have spent, as one
# line of JSON, for `usage` with billing on api:
#   {"today": {"usd", "text", "top": {"space", "card", "usd", "text"} | null},
#    "week": {"usd", "text", "from", "cards", "merged"}}
# today is from midnight and week from Monday at midnight, in this machine's
# time, by the day each reading was saved on. top is the card that has spent
# the most today, null with nothing spent today. from is Monday's date, cards
# how many cards the week's spend is for, and merged how many of those have
# merged: their latest hand-off is done with merged next. Work done on the
# subscription is in none of it. With no cost file nothing was spent. It
# fails, and prints nothing, when sqlite3 is not installed or the cost file
# cannot be read.
cost_spend() {
  have_sqlite || return 1
  local attach='' spent sessions hand
  spent='(select null as session, null as day, null as account, null as cost where 0)'
  sessions='(select null as id, null as space, null as card where 0)'
  hand='(select null as id, null as space, null as card, null as status, null as next where 0)'
  if [ -f "$COST_DB" ]; then
    attach=$(cost_attach "$COST_DB" c)
    spent=c.spent sessions=c.sessions
  fi
  if [ -f "$STORE" ]; then
    attach="$attach $(cost_attach "$STORE" h)"
    hand=h.handoffs
  fi
  store :memory: "$attach
    with days as (select date('now', 'localtime') as today,
        date('now', 'localtime', 'weekday 0', '-6 days') as monday),
      api as (
        select s.space as space, s.card as card, p.day as day, sum(p.cost) as cost
        from $spent p join $sessions s on s.id = p.session where p.account = 'api'
        group by s.space, s.card, p.day),
      by_day as (
        select space, card, sum(cost) as cost from api, days where day = today
        group by space, card having sum(cost) > 0),
      by_week as (
        select space, card, sum(cost) as cost from api, days where day >= monday
        group by space, card having sum(cost) > 0)
    select json_object(
      'today', json_object('usd', (select coalesce(sum(cost), 0) from by_day) / 1000000.0,
        'text', $(sql_dollars '(select coalesce(sum(cost), 0) from by_day)'),
        'top', json((select json_object('space', space, 'card', card, 'usd', cost / 1000000.0,
            'text', $(sql_dollars cost))
          from by_day order by cost desc, space, card limit 1))),
      'week', json_object('usd', (select coalesce(sum(cost), 0) from by_week) / 1000000.0,
        'text', $(sql_dollars '(select coalesce(sum(cost), 0) from by_week)'),
        'from', (select monday from days), 'cards', (select count(*) from by_week),
        'merged', (select count(*) from by_week w where coalesce((
          select x.status = 'done' and coalesce(x.next, '') = 'merged' from $hand x
          where x.space = w.space and x.card = w.card order by x.id desc limit 1), 0))));"
}
