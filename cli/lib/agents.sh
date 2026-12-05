# The agent on each card's current step, as Herdr sees it: waiting on a
# person in its tab, hit an error, stopped without handing off, or not
# running. `task log` reads it each time it runs and stores none of it, with
# the Herdr app open or closed. Sourced by cli/ocnus.
#
# A card's agent is the one running its current phase. That is the write-up
# phase, in the tab `task new` names after the card, until the work starts,
# then the build phase, in the tab `task start` names after the task's
# folder, tasks/<card>-... The card's latest hand-off says which. A tab is
# found by its name among the space's tabs, which come from two places:
#   - herdr-core, which runs every terminal whether or not the app is open.
#     Each live terminal labelled with the space is in the tab its
#     ocnus.tab label names, as `task new` and `task start` label it.
#   - The app, while it answers: its tabs in the Herdr space whose folder is
#     the space's, as `task finish` finds the task's tab. This is how a tab
#     opened before ocnus labelled its terminals is still found.
# A tab of the same name in both is one tab, and a terminal listed both ways
# counts once in it.
#
# For each terminal in that tab, hc says what its program last reported: its
# status (idle, working, done, blocked or error), the kind of a blocked one
# (permission, question or auth) and when the status last changed. A program
# that reports nothing has no status, and hc clears it when the terminal's own
# shell comes back to the foreground, as when the agent exits. When a tab has
# several terminals with a status, the most urgent counts: blocked, then
# error, working, done, idle.
#
# The rules:
#   - A card ocnus's watch asked the human about, since a canceled card holds
#     it (chain.sh), has no agent: its latest hand-off is start needs-human,
#     which only the watch records. Its state is asked, labelled with the
#     question, whatever Herdr says, and with Herdr's tabs read or not, so
#     that the Cards panel marks it, until the card starts or the human
#     answers. The answer, start answered, is no step under way: no agent
#     takes it (`task answer`, in asks.sh).
#   - Blocked or error always shows.
#   - While a step is under way, an agent whose turn has ended (done or idle)
#     has stopped without handing off. A step is under way when the latest
#     hand-off is an answer, but for an answer to the watch's question, or
#     done with a step an agent runs next: not start (or setup, its old
#     name), which the human runs, nor merged.
#   - While a step is under way, a tab that is closed, or whose terminals all
#     have their own shell in the foreground and no status, has no agent
#     running: it has exited, or never started.
#   - A program other than the shell that reports no status, or a terminal hc
#     cannot answer for, says nothing: what it is doing is not known.
#   - For the first 15 seconds after `task new` or `task start` records its
#     start, the agent is still starting, so it is neither stopped nor not
#     running yet.
#   - While a card's pull requests wait on the human (its latest hand-off is
#     pr needs-human), what can see them shows (merges_seen in merges.sh),
#     unless its agent is blocked or hit an error:
#       - closed or conflict: ocnus's watch is running and saw one closed
#         without merging or in conflict, and no agent runs to be woken for
#         it: the tab is closed, or its own shell is in the foreground.
#       - unwatched: nothing can watch them: hc is not installed, herdr-core
#         is not running, ocnus's watch is not running, or gh could not
#         ask GitHub. That holds whatever the agent in the tab is doing.
#     Otherwise, with ocnus's watch watching, the card shows as it does
#     with no agent state. Such a card is noted as ready to merge when the
#     watch's last pass saw every pull request of the card open and ready
#     (MERGES_READY). That is not an agent state: the log says nothing of
#     it, and only the counts in the list's JSON show it, as the mark
#     ready (counts_sql in handoff.sh).
#   - No card gets an agent state when jq is missing. None but those whose
#     pull requests wait on the human get one when hc is missing, or when
#     neither place can list the space's tabs: herdr-core cannot list its
#     terminals, and the app is not running or `herdr-app ls` fails. With no
#     tab to look in, no agent is running then.

# The seconds after a start row in which the agent is still starting.
AGENT_START_GRACE=15

# The space's tabs, read once per run by agents_read from herdr-core and from
# the Herdr app: one line per tab, its name and its terminals, separated by
# the unit separator. AGENTS_ON is 1 once either has been read.
AGENTS_ON=0
AGENT_TABS=''

# Read the space's tabs: herdr-core's live terminals labelled with the space,
# each in the tab its ocnus.tab label names, and the app's tabs in the
# space's folder while it answers. Each tab is one line, and each terminal
# counts once in it.
#   agents_read <space> <the space's folder>
agents_read() {
  local name=$1 dir=$2 out t terms gets='' core='' app='' got=0
  AGENTS_ON=0 AGENT_TABS=''
  command -v jq >/dev/null 2>&1 || return 0
  have_hc || return 0

  # hc ls shows no labels, so each terminal's tab is read with hc get. A
  # terminal hc cannot answer for has ended since it was listed. Each answer
  # goes on one line, as a string in JSON holds no newline, so that one jq
  # reads them all and passes over one it cannot read.
  if out=$(hc_cmd ls --json --label "ocnus.space=$name" 2>/dev/null) &&
    terms=$(printf '%s' "$out" |
      jq -r '.terminals[]? | select((.state // "live") == "live") | .address | strings' 2>/dev/null); then
    got=1
    for t in $terms; do
      out=$(hc_cmd get "$t" --json 2>/dev/null) && [ -n "$out" ] || continue
      gets="$gets{\"t\":\"$(json_str "$t")\",\"hc\":${out//$'\n'/ }}"$'\n'
    done
    [ -z "$gets" ] || core=$(printf '%s' "$gets" | jq -nrR '
      inputs | fromjson? | [(.hc.labels? | objects | .["ocnus.tab"] | strings), .t]
      | select(length == 2) | join("\u001f")' 2>/dev/null) || core=''
  fi

  # The app's tabs, for a tab opened before ocnus labelled its terminals.
  if herdr_running && out=$(herdr_app ls 2>/dev/null) && [ -n "$out" ] &&
    app=$(printf '%s' "$out" | jq -r --arg dir "$dir" '
      .spaces[]? | select(.folder == $dir) | .tabs[]? | select(.name | type == "string")
      | [.name, ([.terminals[]?.terminal | strings] | join(" "))] | join("\u001f")' 2>/dev/null); then
    got=1
  else
    app=''
  fi
  [ "$got" = 1 ] || return 0

  # herdr-core's tabs first, then the app's, each name once.
  local sep=$'\x1f' tab i n=0 names=() lists=()
  while IFS=$sep read -r tab terms; do
    [ -n "$tab" ] || continue
    i=0
    while [ "$i" -lt "$n" ] && [ "${names[$i]}" != "$tab" ]; do i=$((i + 1)); done
    [ "$i" -lt "$n" ] || { names[$n]=$tab; lists[$n]=''; n=$((n + 1)); }
    for t in $terms; do
      case " ${lists[$i]} " in *" $t "*) ;; *) lists[$i]=${lists[$i]:+${lists[$i]} }$t ;; esac
    done
  done <<< "$core"$'\n'"$app"
  i=0
  while [ "$i" -lt "$n" ]; do
    AGENT_TABS=$AGENT_TABS${AGENT_TABS:+$'\n'}${names[$i]}$sep${lists[$i]}
    i=$((i + 1))
  done
  AGENTS_ON=1
}

# Set TOOK to a number of seconds as text, as sql_took words it: 50s,
# 1m 44s, 1h 02m, 3d 04h.
took_text() {
  local s=$1
  if [ "$s" -lt 60 ]; then printf -v TOOK '%ss' "$s"
  elif [ "$s" -lt 3600 ]; then printf -v TOOK '%dm %02ds' $((s / 60)) $((s % 60))
  elif [ "$s" -lt 86400 ]; then printf -v TOOK '%dh %02dm' $((s / 3600)) $((s % 3600 / 60))
  else printf -v TOOK '%dd %02dh' $((s / 86400)) $((s % 86400 / 3600))
  fi
}

# What the agent in a card's tab is doing, from the tabs agents_read found:
# AGENT_SEEN is one word, and AGENT_TAB the tab it was seen in. The tab is the
# write-up phase's, named after the card, until the work starts, then the
# task's, named after its folder, as the step says. AGENT_SEEN is:
#   closed     no such tab is open
#   none       a terminal with its own shell in the foreground and no status,
#              or one that has finished: no agent runs there
#   unknown    a program that reports no status, or a terminal hc cannot
#              answer for
#   blocked, error, working, done or idle
#              what the program last reported: of several terminals with a
#              status, the most urgent, blocked first, then error, working,
#              done and idle
# AGENT_KIND is the kind of a blocked one, and AGENT_MS when the status last
# changed, in milliseconds, or empty. It sets these rather than printing them,
# which would take a subshell, and starts no program when no tab is open.
# `task log` reads it for each card (card_agent), and ocnus's watch on
# the merges for each card whose pull requests have merged (merges.sh).
#   card_seen <card> <the card in lower case> <step>
AGENT_SEEN=closed AGENT_KIND='' AGENT_MS='' AGENT_TAB=''
card_seen() {
  local card=$1 low=$2 step=$3
  AGENT_SEEN=closed AGENT_KIND='' AGENT_MS='' AGENT_TAB=''

  # The write-up phase's tab until the work starts, then the task's, named
  # after its folder: the card in lower case, alone or before a dash.
  local writeup=0 sep=$'\x1f' name terms tabs=() termlists=()
  case $step in new | define | plan | breakdown) writeup=1 ;; esac
  while IFS=$sep read -r name terms; do
    [ -n "$name" ] || continue
    if [ "$writeup" = 1 ]; then
      [ "$name" = "$card" ] || continue
    else
      case $name in "$low" | "$low"-*) ;; *) continue ;; esac
    fi
    tabs+=("$name")
    termlists+=("$terms")
  done <<< "$AGENT_TABS"
  [ "${#tabs[@]}" -gt 0 ] || return 0

  # The most urgent of the tabs' terminals: what it says, the kind of a
  # blocked one, when its status changed, and the tab it is in.
  local seen kind='' ms='' tab=${tabs[0]} i=0 t out wrapped='' failed=0
  while [ "$i" -lt "${#tabs[@]}" ]; do
    for t in ${termlists[$i]}; do
      if out=$(hc_cmd get "$t" --json 2>/dev/null) && [ -n "$out" ]; then
        wrapped="$wrapped{\"tab\":$i,\"hc\":$out}"$'\n'
      else
        failed=1
      fi
    done
    i=$((i + 1))
  done
  seen=$(printf '%s' "$wrapped" | jq -rs '
    {blocked: 0, error: 1, working: 2, done: 3, idle: 4} as $rank
    | [.[] | .tab as $tab | .hc
      | (.status | if type == "object" then .state else null end) as $s
      | if .state == "finished" then {w: "none"}
        elif .status == null then
          (if (.foreground.pid? // null) != null and .foreground.pid != .pid
           then {w: "unknown"} else {w: "none"} end)
        elif ($s | type) == "string" and ($rank | has($s))
        then {w: $s, r: $rank[$s], kind: .status.kind, ms: .status_ms, tab: $tab}
        else {w: "unknown"} end] as $t
    | ([$t[] | select(.r != null)] | sort_by(.r) | first)
      // (if any($t[]; .w == "unknown") then {w: "unknown"} else {w: "none"} end)
    | [.w, (.kind // "" | tostring), (.ms // "" | tostring), (.tab // "" | tostring)]
    | join("\u001f")' 2>/dev/null) || seen=unknown
  IFS=$sep read -r seen kind ms i <<< "$seen"
  case $i in '' | *[!0-9]*) ;; *) [ "$i" -ge "${#tabs[@]}" ] || tab=${tabs[$i]} ;; esac
  [ "$seen" != none ] || [ "$failed" = 0 ] || seen=unknown
  AGENT_SEEN=${seen:-unknown} AGENT_KIND=$kind AGENT_MS=$ms AGENT_TAB=$tab
}

# Work out a card's agent from its latest hand-off, as AGENT_JSON: null when
# there is nothing to say, or one line of JSON, {state, kind, tab, label,
# for, seconds, pulls}. state is blocked, error, stopped, not running,
# closed, conflict, unwatched or asked; kind is permission, question, auth or
# null; tab is the tab's name, or null when it is closed or there is no
# agent; pulls are the URLs of the pull requests the label names, a list that
# is empty for any state but closed and conflict. for and seconds count from
# when hc says the status last changed, or from the hand-off when it gives no
# time, and always from the hand-off for closed, conflict and unwatched,
# which are about the pull requests, and for asked, the watch's question.
# AGENT_LABEL and AGENT_FOR are the label and for as they are, for the card's
# own log. It runs for every card in the log, so it starts no
# program for a card with no tab open whose pull requests do not wait on the
# human, and sets AGENT_JSON rather than printing it, which would take a
# subshell. With Herdr's tabs not read (AGENTS_ON 0), only a card whose pull
# requests wait on the human has anything to say: with no tab to look in, no
# agent is running.
#
# AGENT_READY is 1 for a card ready to merge: its pull requests wait on the
# human, it has no agent state, and ocnus's watch says they are ready
# (merges_seen). It is 0 for any other card, and AGENT_JSON is null with it.
#   card_agent <card> <the card in lower case> <step> <status> <next>
#              <seconds since the hand-off> <space> [<the hand-off's question>]
AGENT_JSON=null AGENT_LABEL='' AGENT_FOR='' AGENT_READY=0
card_agent() {
  local card=$1 low=$2 step=$3 status=$4 next=$5 since=$6 space=$7 question=${8:-}
  AGENT_JSON=null AGENT_LABEL='' AGENT_FOR='' AGENT_READY=0
  # The watch's question about a card it could not start: the question shows.
  if [ "$step $status" = 'start needs-human' ]; then
    AGENT_LABEL="waiting on the human: $question"
    took_text "$since"
    AGENT_FOR=$TOOK
    printf -v AGENT_JSON '{"state":"asked","kind":null,"tab":null,"label":"%s","for":"%s","seconds":%s,"pulls":[]}' \
      "$(json_str "$AGENT_LABEL")" "$TOOK" "$since"
    return 0
  fi
  # Its pull requests wait on the human.
  local waits=0
  [ "$step $status" != 'pr needs-human' ] || waits=1
  [ "$AGENTS_ON" = 1 ] || [ "$waits" = 1 ] || return 0

  local under=0
  case $status in
    # An answer to the watch's question is no agent's to take.
    answered) [ "$step" = start ] || under=1 ;;
    done) case $next in '' | start | setup | merged) ;; *) under=1 ;; esac ;;
  esac

  card_seen "$card" "$low" "$step"
  # With no tab open, only a step under way, or pull requests waiting on the
  # human, have anything to say.
  [ "$AGENT_SEEN" != closed ] || [ "$under" = 1 ] || [ "$waits" = 1 ] || return 0
  local seen=$AGENT_SEEN kind=$AGENT_KIND ms=$AGENT_MS tab=$AGENT_TAB

  local state=''
  case $seen in
    blocked | error) state=$seen ;;
    done | idle) [ "$under" = 0 ] || state=stopped ;;
    none | closed) [ "$under" = 0 ] || state='not running' ;;
  esac
  # An agent that `task new` or `task start` has only just started.
  case $state in
    stopped | 'not running')
      case $step in new | start) [ "$since" -ge "$AGENT_START_GRACE" ] || state='' ;; esac
      ;;
  esac

  # What can see the pull requests. One closed or in conflict counts only
  # with no agent running to wake: the tab closed, or its own shell in the
  # foreground. An agent idle there is ocnus's watch to wake.
  local pulls=() u names=''
  if [ -z "$state" ] && [ "$waits" = 1 ]; then
    merges_seen "$space" "$card"
    case $MERGES_SEEN in
      unwatched) state=unwatched ms='' ;;
      closed | conflict)
        case $seen in none | closed) state=$MERGES_SEEN ms='' ;; esac
        ;;
    esac
    case $state in
      closed | conflict)
        read -r -a pulls <<< "$MERGES_PULLS"
        for u in ${pulls[@]+"${pulls[@]}"}; do
          pull_name "$u"
          names=${names:+$names, }$PULL_NAME
        done
        ;;
      # Nothing to say of its agent or its pull requests: it is ready to
      # merge when the watch says so.
      '') AGENT_READY=$MERGES_READY ;;
    esac
  fi

  local label
  case $state in
    blocked)
      case $kind in
        permission) label='agent waiting on a permission prompt' ;;
        question) label='agent asking a question in its tab' ;;
        auth) label='agent waiting for a sign-in' ;;
        *) kind='' label='agent waiting on you in its tab' ;;
      esac
      ;;
    error) kind='' label='agent hit an error' ;;
    stopped) kind='' label='agent stopped without handing off' ;;
    'not running') kind='' label='agent not running' ;;
    closed) kind='' label="$names closed without merging, no agent running" ;;
    conflict) kind='' label="$names in conflict, no agent running" ;;
    unwatched) kind='' label="nothing watching its pull requests: $MERGES_WHY" ;;
    *) return 0 ;;
  esac

  local secs=$since now
  case $ms in
    '' | *[!0-9]*) ;;
    *) now=$(date +%s); secs=$((now - ms / 1000)); [ "$secs" -ge 0 ] || secs=0 ;;
  esac
  local k=null tb=null list=''
  [ -z "$kind" ] || k="\"$kind\""
  [ "$seen" = closed ] || tb="\"$(json_str "$tab")\""
  for u in ${pulls[@]+"${pulls[@]}"}; do list="$list${list:+,}\"$(json_str "$u")\""; done
  took_text "$secs"
  printf -v AGENT_JSON '{"state":"%s","kind":%s,"tab":%s,"label":"%s","for":"%s","seconds":%s,"pulls":[%s]}' \
    "$state" "$k" "$tb" "$(json_str "$label")" "$TOOK" "$secs" "$list"
  AGENT_LABEL=$label AGENT_FOR=$TOOK
}

# Work out the agent of every card in a view of the log, as AGENTS_SQL: the
# SQL for the table agents (card, agent, ready) that the log's query joins,
# with each card whose agent has something to say and its JSON, with ready
# 0, and each card ready to merge, which has no agent state: its agent is
# null and its ready 1, for the list's counts (counts_sql in handoff.sh).
# The space's tabs are read here, once. AGENT_NOW is the last agent's label
# and how long it has been so, as the list shows them, for the `now:` line
# of the log of one card. Nothing is worked out without jq, which reads hc's
# answers, as ocnus's watch on the merges needs it to run. With no tabs
# read, only the cards whose pull requests wait on the human, and those the
# watch asked the human about, are looked at.
#   agents_table <view> <space> <the space's folder>
AGENTS_SQL='agents (card, agent, ready) as (select null, null, null where 0)'
AGENT_NOW=''
agents_table() {
  local view=$1 name=$2 dir=$3 rows sep=$'\x1f' card low step status next since question values='' only=''
  AGENTS_SQL='agents (card, agent, ready) as (select null, null, null where 0)' AGENT_NOW=''
  [ -n "$view" ] || return 0
  command -v jq >/dev/null 2>&1 || return 0
  agents_read "$name" "$dir"
  # With no tabs read, only the cards whose pull requests wait on the human,
  # and those the watch asked the human about.
  [ "$AGENTS_ON" = 1 ] || only="and step in ('pr', 'start') and status = 'needs-human'"
  rows=$(store -separator "$sep" "$STORE" "$view
    select card, lower(card), step, status, coalesce(next, ''),
      max(cast(strftime('%s', 'now') - strftime('%s', at) as integer), 0), coalesce(question, '')
    from shown where after is null $only order by id;") || return 0
  while IFS=$sep read -r card low step status next since question; do
    [ -n "$card" ] || continue
    card_agent "$card" "$low" "$step" "$status" "$next" "$since" "$name" "$question" ||
      AGENT_JSON=null AGENT_READY=0
    if [ "$AGENT_JSON" != null ]; then
      values="$values${values:+, }($(sql_str "$card"), $(sql_str "$AGENT_JSON"), 0)"
      AGENT_NOW="$AGENT_LABEL, for $AGENT_FOR"
    elif [ "$AGENT_READY" = 1 ]; then
      values="$values${values:+, }($(sql_str "$card"), null, 1)"
    fi
  done <<< "$rows"
  [ -z "$values" ] || AGENTS_SQL="agents (card, agent, ready) as (values $values)"
}
