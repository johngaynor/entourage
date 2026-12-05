# Tasks: a card an agent writes up, then a worktree of each repo on one
# branch. Sourced by cli/ocnus.

# A task is one piece of work in a space, usually a Linear card. Two
# commands make it, in this order:
#   task new    an agent writes the card up, in a tab in the space
#   task start  a worktree of each repo on the card's branch, in a tab of its
#               own, which runs `task build` to start the agent that builds
#               the card. The write-up agent runs it as soon as the card is
#               approved. It makes nothing for a card that a card not done
#               yet blocks, and puts its write-up session away: the chain
#               starts it once that is done (chain.sh).
#   task ready  `task start` for every card of the space's Linear teams that
#               waits and is ready, which the watch runs each half hour
# The agent runs `task handoff` as each step ends, and `task log` shows what
# it recorded. Both are in handoff.sh. While the pull requests wait on the
# human, `task merges`, ocnus's watch on the merges, watches them on
# GitHub; it is in merges.sh. Once the work has merged, it records the merge
# and runs `task finish`, which removes the task; that is in finish.sh.

# A card ID is a team key and a number, like ABC-122.
CARD_RE='^[A-Za-z][A-Za-z0-9]*-[0-9]+$'
# The skills the agent writes a card up with, in the order it uses them.
CARD_SKILLS='sdlc-define sdlc-plan sdlc-breakdown'
# The agent's first message. {card} and {space} are filled in.
CARD_PROMPT=$REPO/prompts/task-new.md
# The skills the agent builds a card with, in the order it uses them: the
# build, then the review, which sends what it finds not met back to the build,
# then the pull request, which waits for the human to merge it.
BUILD_SKILLS='sdlc-build sdlc-review sdlc-pr'
# The build agent's first message. {card} and {space} are filled in.
BUILD_PROMPT=$REPO/prompts/task-build.md
# The harness a task's agent runs in: one word, a command on PATH. claude
# unless OCNUS_HARNESS names another.
HARNESS=${OCNUS_HARNESS:-claude}
# The profiles claude starts with: Claude Code agent definitions in agents/,
# linked into Claude Code's agents folder. Each gives the session only the
# tools its steps use. The write-up's is for `task new`, the build's for
# `task build`, whose one session also reviews the build. Each runs on the
# model and effort the settings file names for it, under the name after it
# (settings.sh).
CARD_PROFILE=ocnus-write-up CARD_SETTINGS=write-up
BUILD_PROFILE=ocnus-build BUILD_SETTINGS=build
# The MCP servers a profile's session has, and no others: Linear's own, under
# the name the profiles' tools are given with.
PROFILE_MCP=$REPO/agents/linear-mcp.json

# The flags that start claude with a profile, in PROFILE_ARGS, or stop when
# the profile is not linked or the settings file is not valid settings.
# Another harness is started as it is, with none, and the settings file is
# not read. Each flag holds its value after an =, because --mcp-config takes
# several values and would take the first message as one of them. --model=
# and --effort= beat the profile's own model and the human's own Claude Code
# settings; only CLAUDE_CODE_EFFORT_LEVEL beats --effort=.
#
# One --settings= holds everything else claude is given, as one object. It
# always has the hook behind the agent's permission prompts (ask_hooks, in
# asks.sh), which lets the human see a prompt with `task asks` and answer it
# with `task answer`. While recording is on, it has the hooks that mark the
# time of the agent of that card's phase too (host_hooks, in host.sh), the
# permission hook beside theirs; when they cannot be given, the agent starts
# without them. They are put together with jq, which those hooks need
# anyway; the rest needs no jq, so an agent starts on a machine that has
# none.
#
# On either account, the object also gives claude a statusLine: the command
# Claude Code hands a JSON to each time it updates the status line, `ocnus
# usage record` with the agent's space, card, phase and account after it
# (usage_status_line, in usage.sh). It saves the subscription's usage limits
# for the Usage section, adds what the session has used to the cost file, as
# that card's (cost.sh), and prints nothing. It overrides a statusLine of the
# human's own, for ocnus's agents alone.
#
# It also leaves in AGENT_ENV the words claude is started after, which run it
# without ANTHROPIC_API_KEY and ANTHROPIC_AUTH_TOKEN, so that the agent runs
# on the Claude subscription signed in to with /login: in Claude Code's order
# of sign-ins either variable comes first, and puts claude on the API. They
# can be exported in the terminal `task build` runs in, or by the human's
# shell profile, which the login shell around `task new`'s argv reads before
# it runs the argv. So env drops them as claude starts: unsetting them in
# ocnus's own shell would not reach `task new`'s agent.
# CLAUDE_CODE_OAUTH_TOKEN is a subscription token and is left as it is.
# Another harness gets no words, and starts as it always has.
#
# With billing on api (billing.sh), the agent runs on the Anthropic API key
# the human saved instead: the object also holds an apiKeyHelper, the
# command claude runs to get the key, which comes before the /login sign-in
# in Claude Code's order. The key itself is in no argument and in no
# environment, and env's words still drop the exported variables, which
# would come before the helper. With no key saved it stops, before an agent
# is started. An agent on the API has no usage limits to read, and its
# statusLine records what its session used all the same, as spend. The
# profile's model and effort hold either way.
#   $1 the profile   $2 its name in the settings file
#   $3 the space     $4 the card   $5 the phase, write-up or build
PROFILE_ARGS=() AGENT_ENV=()
profile_args() {
  local profile=$1 settings=$2 hooks ask more both
  PROFILE_ARGS=() AGENT_ENV=()
  [ "${HARNESS##*/}" = claude ] || return 0
  [ -f "$AGENTS_HOME/$profile.md" ] ||
    die "the $profile agent profile is not in $AGENTS_HOME, so the agent could not start with it. Run: ocnus update"
  settings_check
  PROFILE_ARGS=("--agent=$profile" --strict-mcp-config "--mcp-config=$PROFILE_MCP"
    "--model=$(profile_model "$settings")" "--effort=$(profile_effort "$settings")")
  AGENT_ENV=(env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN)
  more="{\"statusLine\":$(usage_status_line "$3" "$4" "$5")}"
  if [ "$SET_BILLING" = api ]; then
    [ -n "$SAVED_ANTHROPIC_KEY" ] || die "$BILLING_NO_KEY"
    more="{\"apiKeyHelper\":\"$(json_str "$(billing_helper)")\",${more#\{}"
  fi
  ask=$(ask_hooks "$3" "$4") || ask=''
  hooks=$(host_hooks "$3" "$4" "$5") || hooks=''
  if [ -n "$hooks" ] && both=$(jq -c --argjson ask "${ask:-null}" --argjson more "$more" '
      (if $ask == null then . else .hooks.PermissionRequest += $ask.hooks.PermissionRequest end) + $more' \
      <<< "$hooks" 2>/dev/null) && [ -n "$both" ]; then
    hooks=$both
  elif [ -n "$ask" ]; then
    # Each is one object on a line, so the two are joined as one, without jq.
    hooks="${ask%\}},${more#\{}"
  else
    hooks=$more
  fi
  PROFILE_ARGS+=("--settings=$hooks")
}

# Stop if Linear has no such card, before an agent is started on it: a
# mistyped ID is caught now, not by the agent after it has looked for the card.
# Only a definite no stops it. With no key saved, Linear is not asked; when it
# cannot be asked, the card starts as before, with a note saying why.
check_card() {
  local card=$1 why rc=0
  why=$(linear_card_known "$card" 2>&1 >/dev/null) || rc=$?
  case $rc in
    0 | 2) ;;
    1) die "Linear has no card $card that the saved key can see. Check the ID, then run this again." ;;
    # Only the first sentence of why: the rest of linear_ask's message is
    # advice for a command that stops, such as to run it again, which here
    # would start a second agent on the card.
    *) why=$(first_sentence "$why")
       say "  note      could not check $card with Linear${why:+: $why}. Starting it anyway." ;;
  esac
}

# The labels ocnus puts on an agent's terminal in herdr-core, whichever way
# it was opened, so that the terminal can be found by them with the Herdr app
# open or not: the space, the card, and the name of the card's tab. They go in
# AGENT_LABELS.
#   agent_labels <space> <card> <tab name>
AGENT_LABELS=()
agent_labels() {
  AGENT_LABELS=("ocnus.space=$1" "ocnus.card=$2" "ocnus.tab=$3")
}

# Say a note that still needs the human, and keep it in START_NOTES. `task
# start` records the notes it kept as its start row's flags (record_start), so
# that `task log` shows them once the tab that printed them has gone. `task
# new` says its notes the same way, and records none.
START_NOTES=()
start_note() {
  START_NOTES+=("$1")
  say "  note      $1"
}

# Print the herdr.space label of the terminal $1, or fail when it has none.
herdr_space_of() {
  local id
  id=$(hc_cmd get "$1" --json 2>/dev/null | jq -r '.labels["herdr.space"] // empty' 2>/dev/null) || return 1
  [ -n "$id" ] || return 1
  printf '%s\n' "$id"
}

# Print the id of the Herdr space that a space's new agent terminal goes in,
# for its herdr.space label: the one the space's terminals are already in, so
# that the Herdr app shows them together. It is the herdr.space of a live
# terminal labelled with the space, else of a live terminal whose folder is in
# the space's folder, as one the app opened there has, else a new id, of which
# the app makes a new space. The labels are read with jq; without it the id is
# new.
#   space_herdr_id <space> <space folder>
space_herdr_id() {
  local name=$1 dir=$2 t id
  if command -v jq >/dev/null 2>&1; then
    for t in $(hc_cmd ls --json --label "ocnus.space=$name" 2>/dev/null |
        jq -r '.terminals[]? | .address // empty' 2>/dev/null); do
      if id=$(herdr_space_of "$t"); then printf '%s\n' "$id"; return 0; fi
    done
    for t in $(hc_cmd ls --json 2>/dev/null |
        jq -r --arg dir "$dir" '.terminals[]? | select((.cwd // "") as $c | $c == $dir or ($c | startswith($dir + "/")))
          | .address // empty' 2>/dev/null); do
      if id=$(herdr_space_of "$t"); then printf '%s\n' "$id"; return 0; fi
    done
  fi
  new_herdr_id sp
}

# Print the first string value of the key $1 in the JSON $2, read without jq:
# tab.new's "terminal": "t8", or hc run's "address":"t9".
json_value() {
  printf '%s\n' "$2" | grep -o "\"$1\": *\"[^\"]*\"" | head -n 1 | sed 's/^[^:]*: *"//; s/"$//'
}

# Open an agent's tab: a terminal in herdr-core that runs the agent, and that
# the Herdr app shows as a tab in the space. It is the one way an agent's tab
# is opened. It leaves the terminal's address in AGENT_TERMINAL, or nothing
# when it is not known, and in AGENT_IN_APP whether the app opened it. When no
# tab could be opened it fails, with why in AGENT_ERROR, so that the caller can
# say what it had made by then.
#   open_agent_tab <space> <space folder> <folder> <tab name> <card> <first message> <argv...>
# The argv is what the tab runs, and the first message goes after it: the
# harness and its flags, then the agent's first message, for `task new`; a
# command that takes none, given '' as its first message, for `task start`.
#
# While the app answers, the app opens the tab, as it always has: show_space
# selects or makes the space, tab.new opens the tab there, and hc puts
# ocnus's labels on the terminal tab.new names. While it does not,
# herdr-core starts the terminal itself, with ocnus's labels and Herdr's
# own two, herdr.space and herdr.tab, which make the app show it as a tab of
# that space once it is opened (see Herdr's AGENTS.md). Its command is the
# wrapper Herdr's tab.new puts around an argv, as `hc get` shows for a tab the
# app opened: the login shell runs the argv, then takes its place, so that the
# tab is left with a shell when the agent ends. --no-parent keeps the agent
# running when the terminal that started it ends, since hc otherwise ends a
# terminal with the one it was started from.
AGENT_TERMINAL='' AGENT_IN_APP=0 AGENT_ERROR=''
open_agent_tab() {
  local name=$1 dir=$2 folder=$3 tab=$4 card=$5 message=$6 out arg argv='' task='' shell space_id tab_id label
  local run=()
  shift 6
  AGENT_TERMINAL='' AGENT_IN_APP=0 AGENT_ERROR=''
  agent_labels "$name" "$card" "$tab"
  if herdr_running; then
    if ! (show_space "$name" "$dir"); then
      AGENT_ERROR="could not show the space for '$name', so no agent was started."
      return 1
    fi
    # No `space` argument: the tab goes in the selected space, which
    # show_space has just selected or made. The first message is tab.new's
    # task, which Herdr puts at the end of the argv; with none there is no task.
    for arg in "$@"; do argv=${argv:+$argv,}"\"$(json_str "$arg")\""; done
    [ -z "$message" ] || task=",\"task\":\"$(json_str "$message")\""
    if ! out=$(herdr_app do tab.new "{\"name\":\"$(json_str "$tab")\",\"folder\":\"$(json_str "$folder")\",\"argv\":[$argv]$task}" 2>/dev/null); then
      AGENT_ERROR="could not open a tab for $card. Is Herdr open?"
      return 1
    fi
    AGENT_IN_APP=1
    AGENT_TERMINAL=$(json_value terminal "$out")
    # The agent is running in its tab by now, so a terminal that cannot be
    # labelled is a note, never a failure.
    [ -n "$AGENT_TERMINAL" ] && hc_cmd label "$AGENT_TERMINAL" "${AGENT_LABELS[@]}" >/dev/null 2>&1 ||
      start_note "could not label the tab's terminal in herdr-core; the agent is running in the tab"
    return 0
  fi
  # Each of these says why on its own when it fails.
  AGENT_ERROR="could not start the agent for $card in herdr-core"
  space_id=$(space_herdr_id "$name" "$dir") || return 1
  tab_id=$(new_herdr_id tb) || return 1
  shell=${SHELL:-/bin/sh}
  run=(run --bg --json --keep --no-parent --cwd "$folder")
  for label in "${AGENT_LABELS[@]}" "herdr.space=$space_id" "herdr.tab=$tab_id"; do run+=(--label "$label"); done
  [ -z "$message" ] || set -- "$@" "$message"
  # shellcheck disable=SC2016
  if ! out=$(hc_cmd "${run[@]}" -- "$shell" -lic '"$@"; exec "$0" -li' "$shell" "$@" 2>&1); then
    AGENT_ERROR="$AGENT_ERROR${out:+: $out}"
    return 1
  fi
  AGENT_ERROR=''
  AGENT_TERMINAL=$(json_value address "$out")
}

# Start writing a card up: a tab in the space, in the space's folder, running
# an agent whose first message names the card and the skills. The tab is a
# terminal in herdr-core, opened by the Herdr app while it is open, and by
# herdr-core itself while it is not (open_agent_tab).
# It makes no branch, worktree or task folder; `task start` does that once the
# card has a type.
task_new() {
  local name=${1:-} card=${2:-} dir skill prompt
  dir=$(space_dir "$name")
  [ -n "$card" ] ||
    die "which card? Usage: ocnus task new $name <card>, like: ocnus task new $name ABC-122"
  [[ $card =~ $CARD_RE ]] ||
    die "'$card' is not a card ID like ABC-122. Give the card's ID: once it is written up, ocnus task start $name <card> names its branch."
  card=$(printf '%s' "$card" | tr '[:lower:]' '[:upper:]')
  # The agent runs in a herdr-core terminal, with the Herdr app open or not,
  # so herdr-core has to be running before anything is opened.
  core_ready
  command -v "$HARNESS" >/dev/null 2>&1 ||
    die "'$HARNESS' is not on your PATH, so there is no harness to start the agent in. Install it, or set OCNUS_HARNESS to the one you use."
  for skill in $CARD_SKILLS; do
    [ -f "$SKILLS_HOME/$skill/SKILL.md" ] ||
      die "the $skill skill is not in $SKILLS_HOME, so the agent could not use it. Run: ocnus update"
  done
  profile_args "$CARD_PROFILE" "$CARD_SETTINGS" "$name" "$card" write-up
  # claude is told the ID of its session, so that ocnus knows which
  # conversation is this card's write-up agent's (sessions.sh).
  session_new
  [ -f "$CARD_PROMPT" ] || die "the agent's first message is missing from $CARD_PROMPT"
  prompt=$(sed -e "s/{card}/$card/g" -e "s/{space}/$name/g" "$CARD_PROMPT")
  check_card "$card"

  sync_links "$dir"
  # `space new` does this too. Here it covers a space made before it did,
  # or on a day Claude Code's file could not be written. It comes before the
  # tab, because the agent meets the trust question the moment it starts.
  trust_space "$name"
  # The tab is named after the card, in the space's folder. The argv is env's
  # words, the harness and its profile's flags, the session's flag, then the
  # agent's first message.
  open_agent_tab "$name" "$dir" "$dir" "$card" "$card" "$prompt" ${AGENT_ENV[@]+"${AGENT_ENV[@]}"} \
    "$HARNESS" ${PROFILE_ARGS[@]+"${PROFILE_ARGS[@]}"} ${SESSION_ARGS[@]+"${SESSION_ARGS[@]}"} || die "$AGENT_ERROR"
  record_start "$name" "$card"
  session_record "$name" "$card" write-up "$HARNESS" "$SESSION"
  # An agent is open now, so recording, when it is on, starts (host.sh), and
  # ocnus's watch on the merges, while a card waits on one or its catch-up
  # is due (merges.sh).
  host_wake
  merges_wake
  if [ "$AGENT_IN_APP" = 1 ]; then
    say "Started $card in the space for '$name'"
  else
    say "Started $card in herdr-core${AGENT_TERMINAL:+, in terminal $AGENT_TERMINAL}, since the Herdr app is not open. Opening Herdr shows it as a tab."
    [ -z "$AGENT_TERMINAL" ] || say "  attach    to see it here: hc attach $AGENT_TERMINAL"
  fi
  say "The agent writes the card up, then asks you to approve it."
}

# `task start` makes a folder in a space's tasks/ folder, named after its
# branch's description, holding one git worktree per repo of the space:
#   tasks/abc-122-short-title/api   a worktree of api on feat/abc-122-short-title

# Branch names follow Conventional Branch 1.1.0 (https://conventionalbranch.org):
# <type>/<description>. Trunk names (main, master, develop) have no type, so
# they do not match.
BRANCH_RE='^(feature|feat|bugfix|fix|hotfix|release|chore|ai|claude|codex|copilot|cursor)/[a-z0-9]+(\.[a-z0-9]+)*(-[a-z0-9]+(\.[a-z0-9]+)*)*$'

valid_branch() { [[ ${1:-} =~ $BRANCH_RE ]]; }

# A task's name is its branch without the type.
task_name() { printf '%s\n' "${1#*/}"; }

# The first four words of a card's title, on stdin, in lowercase and joined
# by hyphens: "Export orders as CSV" is export-orders-as-csv. a, an and the
# are left out, and an apostrophe joins its word ("Ada's" is adas). Anything
# else that is not a plain letter or digit ends a word, because a branch name
# cannot hold it. Every letter is spelled out, as in valid_group, and the
# bytes are read in the C locale, so no locale changes what a letter is.
short_name() {
  local word short='' n=0
  for word in $(LC_ALL=C sed -e "s/'//g" -e "s/’//g" |
      LC_ALL=C tr -c 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789' ' ' |
      LC_ALL=C tr 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' 'abcdefghijklmnopqrstuvwxyz'); do
    case $word in a | an | the) continue ;; esac
    short=${short:+$short-}$word
    n=$((n + 1))
    [ "$n" -lt 4 ] || break
  done
  printf '%s' "$short"
}

# Name the branch a card's task is on, <type>/<card ID>-<short name>: like
# feat/abc-122-export-orders-as-csv. It leaves the branch in BRANCH, in
# BRANCH_NOTES what `task start` says about where the type and title came
# from and whether the card's blockers were checked, in CARD_PARENT the card
# it was sliced from, as Linear names it, or nothing when it has none or
# Linear was not asked, and in CARD_STATUS the name of the card's status in
# Linear, or nothing. CARD_OPEN is the cards that block it or its parent and
# are not done yet, as a JSON list of {id, status, of} (CARD_SHAPE), or
# nothing when every one is done or Linear was not asked. It runs in the main
# shell, not in $( ), so that it can leave them, and every stop is before
# anything is made.
#   card_branch <space> <card ID, in upper case> [<type> <title>]
#
# Without a type and title, it asks Linear, and stops when Linear cannot be
# asked, has no such card, or the card has no type. With them, Linear still
# wins when it can be asked: Linear's type and title name the branch, by the
# same checks, with a note for each given one that differs. With no key
# saved, or a Linear that cannot be asked (a rejected key, no network, no
# curl or jq), the given ones name it, with a note on why, and a note that
# the blockers were not checked.
BRANCH='' BRANCH_NOTES=() CARD_PARENT='' CARD_STATUS='' CARD_OPEN=''
card_branch() {
  local name=$1 card=$2 given_type=${3:-} given_title=${4:-} found out rc=0 type title short branch parent
  BRANCH='' BRANCH_NOTES=() CARD_PARENT='' CARD_STATUS='' CARD_OPEN=''
  if [ -z "$given_type" ]; then
    [ -n "${LINEAR_API_KEY:-}" ] ||
      die "no Linear key is saved, so ocnus cannot read $card's type and title in Linear. Save a key with ocnus linear key (make one in $KEY_PLACE), or give the type and title: ocnus task start $name $card --type <type> --title '<title>'"
    found=$(linear_card "$card") || exit 1
  else
    # Only 0 prints anything on stdout, and only 3 on stderr, so the two
    # together are the card on 0 and why on 3.
    out=$(linear_card_known "$card" 2>&1) || rc=$?
    case $rc in
      0) found=${out##*$'\n'} ;;
      1) die "Linear has no card $card that the saved key can see. Check the ID, then run this again." ;;
      2) found=''
         BRANCH_NOTES+=("the branch is named from the type and title given, since no Linear key is saved") ;;
      *) found=''
         # Only the first sentence: the rest is advice for a command that
         # stops, and this one goes on.
         out=$(first_sentence "$out")
         BRANCH_NOTES+=("the branch is named from the type and title given, since Linear could not be asked${out:+: $out}") ;;
    esac
  fi
  if [ -n "$found" ]; then
    type=$(printf '%s' "$found" | jq -r '.type // empty')
    [ -n "$type" ] ||
      die "$card has no type in Linear, so its branch cannot be named. Write the card up first: ocnus task new $name $card"
    title=$(printf '%s' "$found" | jq -r '.title')
    # Only a card ID: it is looked for among the space's tabs.
    parent=$(printf '%s' "$found" | jq -r '.parent // empty')
    [[ ! $parent =~ $CARD_RE ]] || CARD_PARENT=$(printf '%s' "$parent" | tr '[:lower:]' '[:upper:]')
    # Linear's text, made plain, as task ls makes it, for task start to say.
    CARD_STATUS=$(printf '%s' "$found" | jq -r "$PLAIN_DEF"' .status // empty | plain')
    # A blocker not done yet holds the card. One that is done holds nothing.
    CARD_OPEN=$(printf '%s' "$found" |
      jq -c "$PLAIN_DEF"' [.blockers[]? | select(.type != "completed")
        | {id: (.id | plain), status: (.status | plain), of: (.of | plain)}] | select(length > 0)')
    if [ "$(printf '%s' "$found" | jq -r '.blockersCut')" = true ]; then
      BRANCH_NOTES+=("$card or the card it was sliced from has more relations in Linear than ocnus reads, so a card that blocks it may not have been checked")
    fi
    # The notes are said only once the branch is made, so a type of
    # Linear's that no branch can hold stops below before any is said.
    if [ -n "$given_type" ] && [ "$given_type" != "$type" ]; then
      BRANCH_NOTES+=("the type given is $given_type, but $card's in Linear is $type: the branch is named from Linear's")
    fi
    if [ -n "$given_type" ] && [ "$given_title" != "$title" ]; then
      # Linear's title is anyone's text, so it is made plain, as task ls makes it.
      BRANCH_NOTES+=("the title given is not $card's in Linear, which is '$(printf '%s' "$found" | jq -r "$PLAIN_DEF"' .title | plain')': the branch is named from Linear's")
    fi
  else
    type=$given_type title=$given_title
    # The reason is in the note above: Linear was not asked.
    BRANCH_NOTES+=("$card's blockers were not checked, since Linear was not asked: it starts whether or not a card that blocks it is done")
  fi
  short=$(printf '%s' "$title" | short_name)
  branch=$type/$(printf '%s' "$card" | tr '[:upper:]' '[:lower:]')${short:+-$short}
  valid_branch "$branch" ||
    die "$card's type in Linear is '$type', which is not a branch type, so its branch cannot be named. Set its type to feat, fix or chore (see https://conventionalbranch.org)."
  BRANCH=$branch
}

has_origin() { git -C "$1" remote get-url origin >/dev/null 2>&1; }
resolves() { git -C "$1" rev-parse -q --verify "$2^{commit}" >/dev/null 2>&1; }

# Print the ref a repo's new task branch is cut from: the remote's default
# branch, or the local one in a repo with no origin.
base_ref() {
  local repo=$1 ref
  if has_origin "$repo"; then
    ref=$(git -C "$repo" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null) || ref=
    for ref in ${ref:+"$ref"} origin/main origin/master; do
      if resolves "$repo" "$ref"; then printf '%s\n' "$ref"; return; fi
    done
  fi
  for ref in main master; do
    if resolves "$repo" "refs/heads/$ref"; then printf '%s\n' "$ref"; return; fi
  done
  git -C "$repo" rev-parse --abbrev-ref HEAD
}

# What the current `task start` is in the middle of making, so that it can be
# removed if the run fails or is interrupted. Empty when nothing is half-made.
UNDO_DIR='' UNDO_BRANCH=''
MADE=()   # the repos a worktree has been started in

# Remove a half-made task. The task folder and the branch did not exist before
# the run (task_start checks both), so this never removes someone's work.
task_undo() {
  local tdir=$UNDO_DIR branch=$UNDO_BRANCH repo
  [ -n "$tdir" ] || return 0
  UNDO_DIR=''
  for repo in ${MADE[@]+"${MADE[@]}"}; do
    git -C "$repo" worktree remove --force "$tdir/${repo##*/}" >/dev/null 2>&1 || true
    git -C "$repo" branch -q -D "$branch" >/dev/null 2>&1 || true
  done
  rm -f "$tdir/CLAUDE.md" "$tdir/AGENTS.md"
  rmdir "$tdir" 2>/dev/null || true
  rmdir "${tdir%/*}" 2>/dev/null || true
  [ ! -e "$tdir" ] || printf 'ocnus: could not remove everything in %s\n' "$tdir" >&2
}

# The commands that get a new task ready to work in, for the line its tab
# runs: `just setup` for every repo that provides the recipe (see
# recipes.sh). They go in SETUP_LINE, empty when there is nothing to run, and
# the repos they run for in SETUP_READY. Nothing in this step can fail the
# task: by now it exists.
#
# Setup is off unless OCNUS_SETUP is 1, while the local environment each
# task gets is still being worked out: a recipe that starts a whole stack
# should not run for every task in the meantime.
#   $1 the task's folder   $2... the task's repos
SETUP_LINE='' SETUP_READY=()
setup_line() {
  local tdir=$1 repo name count groups i=0
  shift
  count=$#
  SETUP_LINE='' SETUP_READY=()
  if [ "${OCNUS_SETUP:-}" != 1 ]; then
    say "  setup     not run: it is off for now (OCNUS_SETUP=1 turns it on)"
    return 0
  fi
  if ! have_just; then
    say "  setup     skipped: just is not installed (https://just.systems)"
    return 0
  fi
  for repo in "$@"; do
    name=${repo##*/}
    # This repo's groups, if its target named any: handed to its recipe as is.
    groups=${TASK_GROUPS[$i]:-}; i=$((i + 1))
    case $(recipe_state "$tdir/$name" setup) in
      ok)
        SETUP_READY+=("$name${groups:+ $groups}")
        # One repo: the tab is already in its worktree. Several: the tab is in
        # the task folder above them, and they run one after another. The ./
        # keeps the shell's CDPATH, and a name starting with a dash, from
        # sending cd somewhere else. The subshells leave the tab in the task
        # folder for what comes after them.
        if [ "$count" -eq 1 ]; then SETUP_LINE="just setup${groups:+ $groups}"
        else SETUP_LINE=${SETUP_LINE:+$SETUP_LINE && }"(cd ./$(sh_quote "$name") && just setup${groups:+ $groups})"
        fi
        ;;
      no-justfile) say "  setup     $name skipped: no justfile" ;;
      no-recipe) say "  setup     $name skipped: its justfile has no setup recipe" ;;
      *) say "  setup     $name skipped: its justfile could not be read by just" ;;
    esac
  done
}

# Say when Claude Code will ask whether to trust a task's tab. A worktree takes
# the trust of its repo's own checkout, never of a folder above it, and
# ocnus never answers for a repo (see trust.sh), so this only reads.
#   $1 the repo whose worktree the tab is in
repo_trust_note() {
  local repo name=${1##*/}
  repo=$(cd -P "$1" 2>/dev/null && pwd) || return 0
  if [ -e "$CLAUDE_STATE" ] && command -v jq >/dev/null 2>&1; then
    ! trust_recorded "$repo" "$CLAUDE_STATE" || return 0
    start_note "Claude Code will ask once in the tab whether to trust $name. It asks once for each repo."
  else
    start_note "Claude Code may ask once in the tab whether to trust $name."
  fi
}

# A group is a part of a repo, named by the repo itself: a plain word, because
# it goes into the line that /bin/sh runs in the tab. Lowercase letters,
# digits and dashes, not starting with a dash. Every allowed character is
# spelled out: a range like a-z means different things in different locales,
# and in some it lets uppercase letters and shell punctuation through.
valid_group() {
  case ${1:-} in
    '' | -* | *[!abcdefghijklmnopqrstuvwxyz0123456789-]*) return 1 ;;
  esac
}

# What `task start` was asked to work on, from its targets:
#   TARGET_REPOS   the repo each target names
#   TARGET_GROUPS  that target's groups, separated by spaces ('' for the whole repo)
# and, once the task's repos are chosen, in the same order as them:
#   TASK_GROUPS    each repo's groups
TARGET_REPOS=() TARGET_GROUPS=() TASK_GROUPS=()

# Read targets of the form <repo>[:<group>[,<group>...]] into TARGET_REPOS and
# TARGET_GROUPS, or stop. ocnus checks a group's shape only: what a group
# means, and whether it exists, is the repo's business.
#   $1 the space   $2... the space's repos, then --, then the targets
parse_targets() {
  local name=$1 known=() arg repo groups group found r i
  shift
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do known+=("${1##*/}"); shift; done
  shift
  TARGET_REPOS=() TARGET_GROUPS=()
  for arg in "$@"; do
    repo=${arg%%:*}
    found=0
    for r in "${known[@]}"; do [ "$r" != "$repo" ] || found=1; done
    [ "$found" = 1 ] ||
      die "'$repo' is not a repo in space '$name'. Its repos are: ${known[*]}"
    i=0
    while [ "$i" -lt "${#TARGET_REPOS[@]}" ]; do
      [ "${TARGET_REPOS[$i]}" != "$repo" ] ||
        die "'$repo' is named twice. Give its groups together, separated by a comma, like: $repo:athlete,coach"
      i=$((i + 1))
    done
    groups=''
    case $arg in
      *:*)
        # Split on commas by hand: an empty group (a trailing or doubled
        # comma) has to be caught, not skipped.
        r=${arg#*:},
        while [ -n "$r" ]; do
          group=${r%%,*}; r=${r#*,}
          valid_group "$group" ||
            die "'$group' in '$arg' is not a group name. A group is lowercase letters, digits and dashes, like: $repo:athlete"
          groups=${groups:+$groups }$group
        done
        ;;
    esac
    TARGET_REPOS+=("$repo"); TARGET_GROUPS+=("$groups")
  done
}

# How `task start` starts what it says of a card it holds, after the card's
# ID. The chain tells a card that was held from a start that stopped by it
# (chain_start in chain.sh).
HELD_SAYS='is held: a card that blocks it is not done yet'

# What `task start` says when it holds a card, from CARD_OPEN and
# CARD_STATUS (card_branch): each card that blocks it, or the card it was
# sliced from, and is not done yet, that the card stays where it is, and what
# starts it once they are done: ocnus's watch, with the chain on (chain.sh),
# or the human, with it off or with settings that cannot be read.
#   held_message <card ID>
held_message() {
  local card=$1 where='where it is in Linear' next='Run this again once the cards that block it are done.'
  [ -z "$CARD_STATUS" ] || where="in $CARD_STATUS"
  if settings_load 2>/dev/null; then
    if [ "$SET_CHAIN" = true ]; then
      next="ocnus's watch starts it once the cards that block it are done."
    else
      next="The chain is off, so ocnus's watch will not start it: run this again once the cards that block it are done, or turn the chain on with: ocnus chain on"
    fi
  fi
  printf '%s %s, so no task was made for it.\n' "$card" "$HELD_SAYS"
  printf '%s' "$CARD_OPEN" | jq -r --arg card "$card" '.[]
    | "  blocker   \(.id)\(if .status == "" then "" else ", in \(.status)," end) blocks "
      + (if .of == $card then $card else "\(.of), the card \($card) was sliced from" end)'
  printf '%s stays %s. %s' "$card" "$where" "$next"
}

# The write-up sessions `task start` puts away for a card (close.sh), into
# WRITEUPS: the card's own, and for a sub-issue its parent's, whose tab it
# was written up in (CARD_PARENT, from card_branch). Only one with a tab open
# in the space: a card started with no write-up session starts as before.
#   writeups_open <space> <the space's folder> <card ID>
WRITEUPS=()
writeups_open() {
  local name=$1 dir=$2 card=$3 writeup sep=$'\x1f' name_seen rest
  WRITEUPS=()
  agents_read "$name" "$dir"
  for writeup in "$card" ${CARD_PARENT:+"$CARD_PARENT"}; do
    while IFS=$sep read -r name_seen rest; do
      [ "$name_seen" != "$writeup" ] || { WRITEUPS+=("$writeup"); break; }
    done <<< "$AGENT_TABS"
  done
}

# ocnus task ready <space>: start every card of the space's Linear teams
# that waits and is ready, and say what became of each card that waits
# (ready_cards in chain.sh). It is the catch-up for a start the watch missed
# at a merge, and what the watch itself runs for every space each half hour.
# It starts them whether the chain is on or off, since the human ran it, and
# exits non-zero when a card that was ready could not be started.
task_ready() {
  local name=${1:-} dir
  [ "$#" -le 1 ] || die "usage: ocnus task ready <space>, like: ocnus task ready $name"
  dir=$(space_dir "$name")
  # Each card's agent runs in a herdr-core terminal, so herdr-core has to be
  # running before Linear is asked anything.
  core_ready
  ready_cards "$name" "$dir" named
  [ "$CHAIN_FAILED" = 0 ] || exit 1
}

# What `task start` takes after the card.
START_ARGS='[--type <type> --title <title>] [<repo>[:<group>[,<group>...]] ...]'

task_start() {
  local name=${1:-} card=${2:-} dir branch task usage given_type='' given_title='' typed=0 titled=0 note
  local targets=()
  dir=$(space_dir "$name")
  usage="ocnus task start $name <card> $START_ARGS"
  [ -n "$card" ] ||
    die "which card? Usage: $usage, like: ocnus task start $name ABC-122"
  case $card in
    */*) die "task start takes the card now, not a branch, and names the branch from the card's type and title in Linear. Give the card's ID, like: ocnus task start $name ABC-122" ;;
  esac
  [[ $card =~ $CARD_RE ]] ||
    die "'$card' is not a card ID like ABC-122. Usage: $usage"
  card=$(printf '%s' "$card" | tr '[:lower:]' '[:upper:]')
  # The card's type and title, for when Linear cannot be asked for them
  # (card_branch), come from anywhere after the card, both or neither. The
  # rest are targets. All of it is checked before Herdr or Linear is asked.
  shift 2
  while [ "$#" -gt 0 ]; do
    case $1 in
      --type | --title)
        case ${2-} in '' | --type | --title) die "$1 needs a value. Usage: $usage" ;; esac
        if [ "$1" = --type ]; then
          [ "$typed" = 0 ] || die "--type is given twice. Usage: $usage"
          given_type=$2 typed=1
        else
          [ "$titled" = 0 ] || die "--title is given twice. Usage: $usage"
          given_title=$2 titled=1
        fi
        shift 2
        ;;
      --*) die "unknown option for task start: $1. Usage: $usage" ;;
      *) targets+=("$1"); shift ;;
    esac
  done
  [ "$typed" = "$titled" ] ||
    die "give --type and --title together, or neither to have Linear name the branch. Usage: $usage"
  # The check Linear's type gets, on the card's own branch.
  [ "$typed" = 0 ] || valid_branch "$given_type/$(printf '%s' "$card" | tr '[:upper:]' '[:lower:]')" ||
    die "'$given_type' is not a branch type, so the branch cannot be named. Give --type feat, fix or chore (see https://conventionalbranch.org)."
  # The task's agent runs in a herdr-core terminal, with the Herdr app open
  # or not, so herdr-core has to be running before anything is made.
  core_ready

  # Check everything before making anything.
  local all=() repos=() bases=() repo base i tdir
  while IFS= read -r repo; do all+=("$repo"); done < <(space_repos "$dir")
  [ "${#all[@]}" -gt 0 ] ||
    die "space '$name' has no repos. Add one with: ocnus space add $name <path>"
  # The task's repos are the ones its targets name, or every repo when there
  # are no targets, always in the order of the space's repos file.
  parse_targets "$name" "${all[@]}" -- ${targets[@]+"${targets[@]}"}
  TASK_GROUPS=()
  for repo in "${all[@]}"; do
    if [ "${#TARGET_REPOS[@]}" -eq 0 ]; then
      repos+=("$repo"); TASK_GROUPS+=('')
      continue
    fi
    i=0
    while [ "$i" -lt "${#TARGET_REPOS[@]}" ]; do
      if [ "${TARGET_REPOS[$i]}" = "${repo##*/}" ]; then
        repos+=("$repo"); TASK_GROUPS+=("${TARGET_GROUPS[$i]}")
      fi
      i=$((i + 1))
    done
  done
  for repo in "${repos[@]}"; do
    is_repo "$repo" || die "$repo is missing or is not a git repo (see: ocnus status)"
  done
  # Linear names the branch, or the type and title given when Linear cannot,
  # once everything here has been checked.
  card_branch "$name" "$card" "$given_type" "$given_title"
  # A card waits until every card that blocks it, or the card it was sliced
  # from, is done, so it is held before anything is fetched or made. All
  # there is to know of a held card is in Linear, its status and its
  # blockers, and the watch opens a new build tab when it starts it, so its
  # write-up session is put away now, as it is once a build tab opens.
  local writeup
  if [ -n "$CARD_OPEN" ]; then
    printf 'ocnus: %s\n' "$(held_message "$card")" >&2
    writeups_open "$name" "$dir" "$card"
    for writeup in ${WRITEUPS[@]+"${WRITEUPS[@]}"}; do start_close "$name" "$writeup" "$dir"; done
    exit 1
  fi
  branch=$BRANCH
  task=$(task_name "$branch")
  tdir=$dir/tasks/$task
  [ ! -e "$tdir" ] || die "task '$task' already exists at $tdir"
  # Fetch first, so that the branch check below sees what is on the remote
  # and the task starts from the latest default branch.
  for repo in "${repos[@]}"; do
    has_origin "$repo" || continue
    git -C "$repo" fetch -q origin 2>/dev/null ||
      say "  warning: could not fetch ${repo##*/}; starting from what is local"
  done
  for repo in "${repos[@]}"; do
    if resolves "$repo" "refs/heads/$branch" || resolves "$repo" "refs/remotes/origin/$branch"; then
      die "branch '$branch' already exists in ${repo##*/}"
    fi
    base=$(base_ref "$repo" 2>/dev/null) && resolves "$repo" "$base" ||
      die "${repo##*/} has no commit to start a branch from"
    bases+=("$base")
  done
  sync_links "$dir"

  say "Making task '$task' for $card on branch $branch, in $tdir"
  START_NOTES=()
  for note in ${BRANCH_NOTES[@]+"${BRANCH_NOTES[@]}"}; do start_note "$note"; done
  # From here until the worktrees and links are all made, any failure or
  # interruption removes what was made.
  MADE=() UNDO_DIR=$tdir UNDO_BRANCH=$branch
  trap task_undo EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  mkdir -p "$tdir"
  i=0
  for repo in "${repos[@]}"; do
    base=${bases[$i]}; i=$((i + 1))
    # Recorded before the attempt: a failed `worktree add` can leave its branch.
    MADE+=("$repo")
    # --no-track: the branch is new work, not a copy of the default branch, so
    # a plain push or pull must not go to or from it.
    # -f: reuse a path git still has registered for a folder deleted by hand.
    git -C "$repo" worktree add -q -f --no-track -b "$branch" "$tdir/${repo##*/}" "$base" ||
      die "could not make a worktree in ${repo##*/}; the task was not made"
    say "  worktree  ${repo##*/} (from $base)"
  done
  # With several repos the session starts in the task folder, so the space's
  # doc is linked there for an agent to read.
  if [ "${#repos[@]}" -gt 1 ]; then
    ln -s "../../$SPACE_DOC" "$tdir/CLAUDE.md"
    ln -s "../../$SPACE_DOC" "$tdir/AGENTS.md"
  fi
  UNDO_DIR=''
  trap - EXIT INT TERM

  # One repo: the tab starts in its worktree, where git and the repo's own
  # docs work as usual. Several: it starts in the task folder above them.
  local folder=$tdir build line ready
  [ "${#repos[@]}" -gt 1 ] || folder=$tdir/${repos[0]##*/}
  # The tab's command is one line: the setup commands, if there are any, then
  # `ocnus task build`, which starts the agent on the card. /bin/sh runs
  # it in the tab, so nothing is typed into a shell, `task start` returns at
  # once, setup is on screen where the work will happen, and the agent cannot
  # start before setup has finished.
  setup_line "$tdir" "${repos[@]}"
  build="ocnus task build $name $card"
  line=${SETUP_LINE:+$SETUP_LINE && }$build
  # The write-up sessions to put away once the build tab is open. They are
  # looked for before the build tab opens, which is the last thing the app is
  # asked to do.
  writeups_open "$name" "$dir" "$card"
  # The task exists now. If no tab can be opened for it, keep it, and say
  # where it is and how to start its agent.
  open_agent_tab "$name" "$dir" "$folder" "$task" "$card" '' /bin/sh -c "$line" ||
    die "made the task at $folder, but $AGENT_ERROR
  To start its agent, run this in a terminal in that folder: $line"
  for ready in ${SETUP_READY[@]+"${SETUP_READY[@]}"}; do say "  setup     $ready (running in the tab)"; done
  say "  agent     starting in the tab: $build"
  if [ "$AGENT_IN_APP" = 0 ]; then
    say "  terminal  ${AGENT_TERMINAL:+$AGENT_TERMINAL }in herdr-core, since the Herdr app is not open. Opening Herdr shows it as a tab."
    [ -z "$AGENT_TERMINAL" ] || say "  attach    to see it here: hc attach $AGENT_TERMINAL"
  fi
  [ "${#repos[@]}" -gt 1 ] || repo_trust_note "${repos[0]}"
  host_wake
  merges_wake
  # The work has started, so the card shows it in Linear, and so does the card
  # it was sliced from, if it is a slice: linear_move says one line for each.
  # The task is made and open by now, so a card that cannot be moved is a
  # note, never a failure.
  local moved said notes=''
  moved=$(linear_move_note "$card" started) || true
  while IFS= read -r said; do
    [ -n "$said" ] || continue
    if [[ $said =~ $NOT_MOVED_RE ]]; then start_note "$said"
    else say "  card      $said"
    fi
  done <<< "$moved"
  # The start is recorded last, so that its flags hold every note above that
  # still needs the human, the move's too, joined by "; ".
  for note in ${START_NOTES[@]+"${START_NOTES[@]}"}; do notes=${notes:+$notes; }$note; done
  record_start "$name" "$card" start "$notes"
  # The build phase has started, so the write-up sessions found above are put
  # away. This comes last, so that a task start that stops leaves them open.
  for writeup in ${WRITEUPS[@]+"${WRITEUPS[@]}"}; do start_close "$name" "$writeup" "$dir"; done
  say "Opened task '$task' on branch $branch"
}

# Start the build agent on a card, in its task: the task's tab runs this, as
# the command `task start` gives it, after setup when setup runs. The first
# message has the agent build the card, review the build and open its pull
# request. Run it again in the tab to start a new agent when the first one
# has stopped.
#
# With --continue and a message, it continues the card's build session
# instead, with that message: ocnus's watch on the merges types
# it into the tab's shell to wake an agent that has exited (merges.sh). The
# session comes back with the build profile, model and effort, which a bare
# `claude --continue` would not give it. Only claude has --continue.
#
# A new agent is told the ID of its session, which is recorded as the card's
# newest build session (sessions.sh). --continue continues that one by its
# ID, with --resume=<ID>, while Claude Code keeps its transcript. With none
# recorded, as for an agent started before sessions were, it is claude's
# last session in this folder, with claude's own --continue. Either way it is
# the same conversation, so no session is recorded for it.
TASK_BUILD_USAGE='usage: ocnus task build <space> <card> [--continue <message>]'
task_build() {
  local name=${1:-} card=${2:-} dir here low skill prompt again='' resume=--continue newest
  dir=$(space_dir "$name")
  [ -n "$card" ] ||
    die "which card? Usage: ocnus task build $name <card>, like: ocnus task build $name ABC-122"
  [[ $card =~ $CARD_RE ]] || die "'$card' is not a card ID like ABC-122."
  case ${3-} in
    --continue)
      [ "$#" = 4 ] && [ -n "$4" ] || die "$TASK_BUILD_USAGE"
      again=$4
      ;;
    *) [ "$#" -le 2 ] || die "$TASK_BUILD_USAGE" ;;
  esac
  [ -z "$again" ] || [ "${HARNESS##*/}" = claude ] ||
    die "--continue is Claude Code's: it continues the card's build session in claude, and the harness here is '$HARNESS'. Nothing was started."
  card=$(printf '%s' "$card" | tr '[:lower:]' '[:upper:]')
  low=$(printf '%s' "$card" | tr '[:upper:]' '[:lower:]')
  # The agent works in the folder it starts in, so that has to be this card's
  # task: tasks/<card>-<short name>, or tasks/<card> for a title with no plain
  # words, or a worktree inside it. tasks/abc-12-… is not ABC-1's.
  here=$(pwd -P)
  case $here/ in
    "$dir/tasks/$low/"* | "$dir/tasks/$low-"*/*) ;;
    *) die "run this in $card's task, the folder task start made for it in $dir/tasks. To make it: ocnus task start $name $card" ;;
  esac
  command -v "$HARNESS" >/dev/null 2>&1 ||
    die "'$HARNESS' is not on your PATH, so there is no harness to start the agent in. Install it, or set OCNUS_HARNESS to the one you use."
  for skill in $BUILD_SKILLS; do
    [ -f "$SKILLS_HOME/$skill/SKILL.md" ] ||
      die "the $skill skill is not in $SKILLS_HOME, so the agent could not use it. Run: ocnus update"
  done
  profile_args "$BUILD_PROFILE" "$BUILD_SETTINGS" "$name" "$card" build
  if [ -z "$again" ]; then
    [ -f "$BUILD_PROMPT" ] || die "the agent's first message is missing from $BUILD_PROMPT"
    prompt=$(sed -e "s/{card}/$card/g" -e "s/{space}/$name/g" "$BUILD_PROMPT")
    session_new
  else
    # The session ID is the last value of the card's newest build row.
    newest=$(newest_session "$name" "$card" build 2>/dev/null) || newest=''
    newest=${newest##*"$SESSION_SEP"}
    [ -z "$newest" ] || ! session_transcript "$newest" >/dev/null || resume="--resume=$newest"
  fi
  # The agent is about to start in this tab, so recording, when it is on,
  # starts too, as it does when the build agent is started again here, and
  # so does ocnus's watch on the merges, while a card waits on one or its
  # catch-up is due.
  host_wake
  merges_wake
  # Every command the agent runs is named its space and card, so that
  # `ocnus tests run` records its test runs as this card's (tests.sh).
  export OCNUS_SPACE=$name OCNUS_CARD=$card
  # The first message goes last, after the profile's flags and the session's,
  # and so does the message a session continued with, after --continue or
  # --resume=<ID>. Either way claude starts through env's words, without the
  # variables that would put it on the API (profile_args).
  [ -z "$again" ] ||
    exec ${AGENT_ENV[@]+"${AGENT_ENV[@]}"} "$HARNESS" ${PROFILE_ARGS[@]+"${PROFILE_ARGS[@]}"} "$resume" "$again"
  # Recorded before the agent takes this command's place, since nothing runs
  # after it.
  session_record "$name" "$card" build "$HARNESS" "$SESSION"
  exec ${AGENT_ENV[@]+"${AGENT_ENV[@]}"} "$HARNESS" ${PROFILE_ARGS[@]+"${PROFILE_ARGS[@]}"} \
    ${SESSION_ARGS[@]+"${SESSION_ARGS[@]}"} "$prompt"
}

# List the open cards of a space's Linear teams, grouped by status: the
# cards `task new` can be given. Linear itself is asked in linear.sh. --json
# prints the list as one line for programs; the cards mod reads it. Only
# --json asks for the detail, where each card stands: its parent and its
# place among the parent's sub-issues, the cards that block it, and whether
# it is held. That costs up to two more questions to Linear, and the plain
# list shows none of it, so the plain list asks for the list alone.
task_ls() {
  local name=${1:-} json=0 detail=false dir team keys list
  local -a teams=()
  dir=$(space_dir "$name")
  case ${2:-} in
    --json) json=1 detail=true ;;
    '') ;;
    *) die "unknown option for task ls: $2" ;;
  esac
  [ "$#" -le 2 ] || die "usage: ocnus task ls <space> [--json]"
  # Read first, so that a bad line in the teams file stops it with its own
  # message, not one saying there is no team.
  keys=$(space_teams "$dir") || exit 1
  while IFS= read -r team; do [ -z "$team" ] || teams+=("$team"); done <<< "$keys"
  [ "${#teams[@]}" -gt 0 ] ||
    die "space '$name' has no Linear team, so there are no cards to list. Set it with: ocnus space team $name <team key>, like: ocnus space team $name ABC"
  list=$(linear_open_cards "$name" "$detail" "${teams[@]}") || exit 1
  if [ "$json" = 1 ]; then
    printf '%s\n' "$list"
    return
  fi
  # Titles and status names are anyone's text. In the list, a newline would
  # start what looks like another card, and an escape sequence would reach the
  # terminal, so every control character becomes a space (PLAIN_DEF, in
  # linear.sh, which `linear read` uses too). --json above keeps the text as
  # it is.
  printf '%s' "$list" |
    jq -r "$PLAIN_DEF"'
      .statuses[] | "\(.name | plain) (\(.cards | length))", (.cards[] | "  \(.id | plain)  \(.title | plain)")'
}

cmd_task() {
  case ${1:-} in
    new) shift; task_new "$@" ;;
    ls | list) shift; task_ls "$@" ;;
    start) shift; task_start "$@" ;;
    ready) shift; task_ready "$@" ;;
    build) shift; task_build "$@" ;;
    finish) shift; task_finish "$@" ;;
    close) shift; task_close "$@" ;;
    merges) shift; task_merges "$@" ;;
    handoff) shift; task_handoff "$@" ;;
    log) shift; task_log "$@" ;;
    asks) shift; task_asks "$@" ;;
    answer) shift; task_answer "$@" ;;
    # The hook behind a permission prompt, which Claude Code runs (asks.sh).
    # It decides nothing when anything goes wrong, so it never fails.
    hold) shift; task_hold "$@" || true ;;
    brief) shift; task_brief "$@" ;;
    *) die "usage: ocnus task ls <space> [--json], or: ocnus task new <space> <card>, or: ocnus task start <space> <card> $START_ARGS, or: ocnus task ready <space>, or: ocnus task build <space> <card> [--continue <message>], or: ocnus task close <space> <card>, or: ocnus task finish <space> <card>, or: ocnus task merges [--once | --wake], or: ocnus task handoff <space> <card>, or: ocnus task log <space> [<card>] [--json], or: ocnus task asks <space> [--json], or: ocnus task answer <space> <card> <question> <answer>, or: ocnus task brief <space> <card> [--json] [--refresh] (see: ocnus help)" ;;
  esac
}
