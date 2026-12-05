# The brief of a card's agent, from outside its tab: `ocnus task brief`.
# Sourced by cli/ocnus.

# The brief skill gives a brief in the session it is asked in: the original
# task, what has happened so far and what the agent is doing right now, in no
# more than five lines (skills/brief). `task brief` gets the human that brief
# of a card's agent without going near the agent. claude makes it in a copy of
# the card's newest Claude Code session, the one ocnus recorded when it
# started the agent (sessions.sh), asked with the /brief skill:
#   claude -p --resume=<ID> --fork-session --no-session-persistence --tools=
#     --strict-mcp-config --model=haiku --effort=low --output-format=json
# --fork-session gives the copy a session of its own and
# --no-session-persistence keeps it from being saved, so the agent's
# conversation gains no message and nothing is sent to its tab: the agent
# goes on as it was, whatever it is doing. The copy has no tools and no MCP
# servers, so it can only answer. In place of what the skill reads for
# itself, ocnus gives it the card's log, the card and its parent in Linear,
# and the commits on the task's branches, after `/brief ocnus task brief`,
# which the skill's section for such a copy starts from.
#
# The copy starts as an agent does (profile_args, in task.sh): without
# ANTHROPIC_API_KEY and ANTHROPIC_AUTH_TOKEN, and with billing on api with
# the apiKeyHelper that gives it the saved key, so that a brief is paid for
# as the agents are. It starts without the variables of a Claude Code
# session that ran the command (without_claude_session), in the space's
# folder, which is there for as long as the space is: claude finds a session
# by its ID in any of its folders of transcripts, so a build session started
# in the task's folder, which `task finish` removes, is found from there.
#
# A new brief is a model call, so the last one of each card is kept, in the
# briefs table of the hand-off store, with the card's latest hand-off and the
# session it was made from. Asked again before the card has another hand-off,
# or another agent, the command gives the kept one, saying when it was made,
# with no model call; --refresh makes a new one. Nothing else is written: no
# hand-off and no session, and nothing in Linear, the space's repos or the
# task.

BRIEF_USAGE='usage: ocnus task brief <space> <card> [--json] [--refresh]'
# A brief only reads, so it is made on a small, quick model at low effort.
# OCNUS_BRIEF_MODEL picks another model.
BRIEF_DEFAULT_MODEL=haiku BRIEF_EFFORT=low
# What claude said, in a reason, is cut to this many characters.
BRIEF_SAID_MAX=400
# What stops a new brief on api with no key saved.
BRIEF_NO_KEY="billing is on api, and no Anthropic API key is saved, so no brief was made: a new brief is a model call, paid for as the agents are. Save one with: ocnus billing key, or go back to the subscription with: ocnus billing subscription"

# What task_brief found, for brief_show: the phase and the session ID of the
# card's newest agent, when the brief was made, whether it is the kept one
# (true or false), its three parts, and why there is none.
B_PHASE='' B_SESSION='' B_AT='' B_KEPT=false B_TASK='' B_SO_FAR='' B_NOW='' B_WHY=''

# ocnus task brief <space> <card> [--json] [--refresh]: give the brief of the
# card's newest agent, in words or, with --json, as one line for programs. It
# exits non-zero, saying why, when there is none.
task_brief() {
  local json=0 refresh=0 a
  local args=()
  for a in "$@"; do
    case $a in
      --json) json=1 ;;
      --refresh) refresh=1 ;;
      -*) die "$BRIEF_USAGE" ;;
      *) args+=("$a") ;;
    esac
  done
  set -- ${args[@]+"${args[@]}"}
  local name=${1:-} card=${2:-}
  [ -n "$name" ] || die "$BRIEF_USAGE"
  space_named "$name" || die "there is no ocnus space called '$name'. See: ocnus space ls"
  [ "$#" -le 2 ] || die "$BRIEF_USAGE"
  card=$(handoff_card "$name" "$card" brief) || exit 1
  need_jq
  settings_check
  B_PHASE='' B_SESSION='' B_AT='' B_KEPT=false B_TASK='' B_SO_FAR='' B_NOW='' B_WHY=''
  brief_find "$name" "$card" "$refresh"
  brief_show "$name" "$card" "$json"
}

# Find the brief to give, into B_PHASE to B_NOW: the kept one, when the card
# has had no hand-off and no agent since it was made, or else a new one. When
# there is none it says why in B_WHY. Every reason there can be no new brief
# is found before claude is run.
#   brief_find <space> <card> <refresh: 1 or 0>
brief_find() {
  local name=$1 card=$2 refresh=$3 newest at harness handoff kept model
  local k_at k_handoff k_session k_task k_so_far k_now
  if ! have_sqlite; then
    B_WHY="$SQLITE is not installed, so ocnus has recorded no agent's session on this machine, and there is no brief to give."
    return
  fi
  newest=$(newest_session "$name" "$card") || die "could not read the hand-offs in $STORE. It may not be ocnus's store."
  [ -z "$newest" ] || IFS=$SESSION_SEP read -r at B_PHASE harness B_SESSION <<< "$newest"
  handoff=$(brief_handoff "$name" "$card") || die "could not read the hand-offs in $STORE. It may not be ocnus's store."
  if [ "$refresh" = 0 ] && [ -n "$B_SESSION" ]; then
    kept=$(brief_kept "$name" "$card") || die "could not read the briefs kept in $STORE. It may not be ocnus's store."
    if [ -n "$kept" ]; then
      IFS=$SESSION_SEP read -r k_at k_handoff k_session k_task k_so_far k_now <<< "$kept"
      if [ "$k_handoff" = "$handoff" ] && [ "$k_session" = "$B_SESSION" ]; then
        B_AT=$k_at B_KEPT=true B_TASK=$k_task B_SO_FAR=$k_so_far B_NOW=$k_now
        return
      fi
    fi
  fi
  if [ -z "$newest" ]; then
    B_WHY="ocnus has recorded no Claude Code session of $card's agent, so there is no brief to give: no agent was started on $card, or only before ocnus recorded sessions."
    return
  fi
  if [ -z "$B_SESSION" ]; then
    B_WHY="$card's $B_PHASE agent was started in $harness, not claude, so it has no Claude Code session to brief from."
    return
  fi
  if ! session_transcript "$B_SESSION" >/dev/null; then
    B_WHY="Claude Code no longer keeps the transcript of $card's $B_PHASE session, $B_SESSION, so there is nothing to brief from."
    return
  fi
  if [ ! -f "$SKILLS_HOME/brief/SKILL.md" ]; then
    B_WHY="the brief skill is not in $SKILLS_HOME, so Claude Code could not give the brief. Run: ocnus update"
    return
  fi
  if [ "$SET_BILLING" = api ] && [ -z "$SAVED_ANTHROPIC_KEY" ]; then
    B_WHY=$BRIEF_NO_KEY
    return
  fi
  model=${OCNUS_BRIEF_MODEL:-$BRIEF_DEFAULT_MODEL}
  if ! is_model "$model"; then
    B_WHY="OCNUS_BRIEF_MODEL is '$model', which is not $TAKES_MODEL, so no brief was made."
    return
  fi
  if ! command -v "$harness" >/dev/null 2>&1; then
    B_WHY="'$harness', which started $card's $B_PHASE agent, is not on your PATH, so no brief was made."
    return
  fi
  brief_make "$name" "$card" "$harness" "$model" "$handoff"
}

# Print the id of the card's latest hand-off, the row the brief is made at,
# or nothing when it has none.
#   brief_handoff <space> <card>
brief_handoff() {
  [ -e "$STORE" ] || return 0
  store "$STORE" "select coalesce(max(id), '') from handoffs where space = $(sql_str "$1") and card = $(sql_str "$2");"
}

# Print the card's kept brief, with SESSION_SEP between its values: when it
# was made, the hand-off it was made at, the session it was made from, then
# its three parts. Nothing when no brief of the card is kept, and none when
# the store has no briefs table, which is made only to keep one.
#   brief_kept <space> <card>
brief_kept() {
  local n
  [ -e "$STORE" ] || return 0
  n=$(store "$STORE" "select count(*) from sqlite_master where type = 'table' and name = 'briefs';") || return 1
  [ "$n" = 1 ] || return 0
  store -separator "$SESSION_SEP" "$STORE" "select at, coalesce(handoff, ''), session, task, so_far, now from briefs
    where space = $(sql_str "$1") and card = $(sql_str "$2");"
}

# Keep the brief just made, in place of the card's last one, with the
# hand-off it was made at and the session it was made from. A brief that
# cannot be kept is still given, with a note that the next one is a model
# call too.
#   brief_keep <space> <card> <hand-off id, or empty>
brief_keep() {
  store "$STORE" "create table if not exists briefs (
      space text not null, card text not null, at text not null, handoff integer,
      session text not null, task text not null, so_far text not null, now text not null,
      primary key (space, card));
    insert or replace into briefs (space, card, at, handoff, session, task, so_far, now)
    values ($(sql_str "$1"), $(sql_str "$2"), $(sql_str "$B_AT"), $(sql_str "$3"), $(sql_str "$B_SESSION"),
      $(sql_str "$B_TASK"), $(sql_str "$B_SO_FAR"), $(sql_str "$B_NOW"));" ||
    printf 'ocnus: could not keep the brief in %s, so asking again makes a new one.\n' "$STORE" >&2
}

# Make a new brief: run claude on a copy of the session in B_SESSION, with
# the prompt brief_prompt writes on its stdin, and take the brief's three
# parts out of its answer. When claude exits non-zero, its answer is marked
# as an error, or it has not all three parts, it says why in B_WHY, with
# what Claude Code said, and keeps nothing.
#   brief_make <space> <card> <the claude to run> <model> <hand-off id, or empty>
brief_make() {
  local name=$1 card=$2 harness=$3 model=$4 handoff=$5 dir scratch rc=0 said result error
  local args=(-p "--resume=$B_SESSION" --fork-session --no-session-persistence --tools= --strict-mcp-config
    "--model=$model" "--effort=$BRIEF_EFFORT" --output-format=json)
  # The account the agents run on (profile_args): with billing on api, the
  # apiKeyHelper that gives claude the saved key, which is in no argument.
  [ "$SET_BILLING" != api ] || args+=("--settings={\"apiKeyHelper\":\"$(json_str "$(billing_helper)")\"}")
  dir=$(cd -P "$SPACES/$name" && pwd)
  scratch=$(mktemp -d) || die "could not make a folder for the brief's prompt. No brief was made."
  # shellcheck disable=SC2064
  trap "rm -rf $(sh_quote "$scratch")" EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  brief_prompt "$name" "$card" "$dir" "$scratch" > "$scratch/prompt"
  if (without_claude_session; cd "$dir" && exec env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN "$harness" "${args[@]}") \
      < "$scratch/prompt" > "$scratch/out" 2> "$scratch/err"; then
    rc=0
  else
    rc=$?
  fi
  # Claude Code's JSON is one value: its answer is .result, and is_error is
  # true when it is not one.
  result=$(jq -rs 'last | if type == "object" and (.result | type) == "string" then .result else empty end' \
    "$scratch/out" 2>/dev/null) || result=''
  error=$(jq -rs 'last | if type == "object" then (.is_error == true | tostring) else "none" end' \
    "$scratch/out" 2>/dev/null) || error=none
  said=$(brief_said "$(cat "$scratch/err" 2>/dev/null)")
  [ -n "$said" ] || said=$(brief_said "$result")
  [ -n "$said" ] || said=$(brief_said "$(cat "$scratch/out" 2>/dev/null)")
  rm -rf "$scratch"
  trap - EXIT INT TERM
  if [ "$rc" != 0 ]; then
    B_WHY="Claude Code could not make the brief: claude exited $rc${said:+, saying: $said}"
  elif [ "$error" = none ]; then
    B_WHY="Claude Code's answer was not the JSON ocnus asked for, so there is no brief${said:+. It said: $said}"
  elif [ "$error" = true ]; then
    B_WHY="Claude Code could not make the brief${said:+: $said}"
  elif ! brief_parts "$result"; then
    B_WHY="Claude Code gave no brief with its three parts, Task, So far and Now${said:+. It said: $said}"
  fi
  if [ -n "$B_WHY" ]; then
    B_TASK='' B_SO_FAR='' B_NOW=''
    return
  fi
  B_AT=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  brief_keep "$name" "$card" "$handoff"
}

# Write the copy's prompt: the brief skill's name and `ocnus task brief`,
# which its section for such a copy starts from, then what the skill reads
# for a card: its log, whose last line is what Herdr sees of the agent, the
# card and its parent in Linear, and, while the task's folder is there, the
# commits on its branch in each of its worktrees. A part that cannot be read
# says why, and the brief is still made.
#   brief_prompt <space> <card> <the space's folder> <a folder for its files>
brief_prompt() {
  local name=$1 card=$2 dir=$3 scratch=$4 parent tdir why i wt base log
  printf '/brief ocnus task brief %s %s\n\n' "$name" "$card"
  printf '%s\n\n' "ocnus made you from a copy of the session of $card's $B_PHASE agent, in the ocnus space $name, to give the human its brief from outside the agent's tab. The agent goes on in its tab without you. Here is what the brief skill reads for a card, read by ocnus as the copy was made."
  brief_part "ocnus task log $name $card" "$scratch" task_log "$name" "$card"
  brief_part "ocnus linear read $card" "$scratch" linear_read "$card"
  # The card's parent is on a line of its own in the card's head, which ends
  # at its first empty line.
  parent=$(printf '%s\n' "$BRIEF_READ" |
    sed -n -e '/^$/q' -e 's/^Parent: \([A-Za-z][A-Za-z0-9]*-[0-9][0-9]*\)  .*$/\1/p' | head -n 1) || parent=''
  [ -z "$parent" ] || brief_part "ocnus linear read $parent, $card's parent" "$scratch" linear_read "$parent"
  printf '## The commits on the task'\''s branch\n\n'
  if ! tdir=$(task_folder "$dir" "$card" 2>"$scratch/part-err"); then
    why=$(brief_plain "$(sed 's/^ocnus: //' "$scratch/part-err")")
    printf '%s\n' "${why% Nothing was changed.}"
    return
  fi
  if ! task_worktrees "$dir" "$tdir" "$card"; then
    # Its reason is the watch's on the merges, which a brief has no use for.
    why=$TASK_WHY
    case $why in *', so it has no pull request to watch.') why="${why%, so it has no pull request to watch.}." ;; esac
    printf 'They could not be read: %s\n' "$why"
    return
  fi
  for i in "${!TASK_WTS[@]}"; do
    wt=${TASK_WTS[$i]}
    base=$(base_ref "$wt" 2>/dev/null) || base=''
    if [ -z "$base" ]; then
      printf '%s, on %s: its default branch could not be found, so its commits could not be read.\n\n' \
        "${wt##*/}" "${TASK_BRANCHES[$i]}"
      continue
    fi
    printf '%s, on %s: git log --oneline %s..HEAD\n' "${wt##*/}" "${TASK_BRANCHES[$i]}" "$base"
    log=$(git -C "$wt" log --oneline "$base..HEAD" 2>&1) || log="It could not be read: $(brief_plain "$log")"
    printf '%s\n\n' "${log:-No commits yet.}"
  done
}

# Write one part of the prompt: a heading, then what the command printed, run
# in a subshell of its own, or why it could not be read. What it printed is
# left in BRIEF_READ too, which is empty when it failed.
#   brief_part <heading> <a folder for its files> <command> [<argument>...]
BRIEF_READ=''
brief_part() {
  local title=$1 scratch=$2 why
  shift 2
  printf '## %s\n\n' "$title"
  if BRIEF_READ=$("$@" 2>"$scratch/part-err"); then
    printf '%s\n\n' "${BRIEF_READ:-It printed nothing.}"
    return
  fi
  BRIEF_READ=''
  why=$(brief_plain "$(sed 's/^ocnus: //' "$scratch/part-err")")
  printf 'It could not be read: %s\n\n' "${why:-the command failed.}"
}

# Take the brief's three parts out of claude's answer, each made one plain
# line, into B_TASK, B_SO_FAR and B_NOW, or fail when one is missing or
# empty. A part is the text after its name, **Task:**, **So far:** or
# **Now:**, up to the next part's name: Task and So far may run onto more
# lines, but Now is the rest of its own line. What comes before Task, such as
# a line saying here is the brief, and what comes after Now's line, such as
# the agent's question asked again, is dropped, and so is a list's mark left
# before a part's name.
brief_parts() {
  local text=$1 line part='' task='' so_far='' now='' mark
  local only_mark='^[[:space:]]*([-*+]|[0-9]+[.)])?[[:space:]]*$'
  # Each part's name starts a line of its own, so that what is before it on
  # its line, such as a list's mark, is left on the line before.
  for mark in '**Task:**' '**So far:**' '**Now:**'; do
    text=${text//"$mark"/$'\n'"$mark"}
  done
  while IFS= read -r line || [ -n "$line" ]; do
    case $line in
      '**Task:**'*) part=task task=${line#'**Task:**'} ;;
      '**So far:**'*)
        [ "$part" = task ] || return 1
        part=so_far so_far=${line#'**So far:**'} ;;
      '**Now:**'*)
        [ "$part" = so_far ] || return 1
        part=now now=${line#'**Now:**'}
        break ;;
      *)
        [[ ! $line =~ $only_mark ]] || continue
        case $part in
          task) task="$task $line" ;;
          so_far) so_far="$so_far $line" ;;
        esac ;;
    esac
  done <<< "$text"
  [ "$part" = now ] || return 1
  B_TASK=$(brief_plain "$task") B_SO_FAR=$(brief_plain "$so_far") B_NOW=$(brief_plain "$now")
  [ -n "$B_TASK" ] && [ -n "$B_SO_FAR" ] && [ -n "$B_NOW" ]
}

# Text made one plain line: each control character, a newline among them, a
# space, as plain_note makes one, then each run of spaces one space, with
# none at either end.
brief_plain() {
  local s
  s=$(plain_note "$1" | tr -s ' ')
  s=${s#"${s%%[![:space:]]*}"}
  printf '%s' "${s%"${s##*[![:space:]]}"}"
}

# What Claude Code said, for a reason: one plain line, cut to
# BRIEF_SAID_MAX characters.
brief_said() {
  local s
  s=$(brief_plain "$1")
  [ "${#s}" -le "$BRIEF_SAID_MAX" ] || s="${s:0:$BRIEF_SAID_MAX}..."
  printf '%s' "$s"
}

# Give what brief_find found: in words, a first line with the card, its
# agent's phase, when the brief was made and whether it is the kept one, then
# Task, So far and Now, a line each; with --json, one line with each of them.
# With no brief, it says why, on stderr in words, and exits non-zero.
#   brief_show <space> <card> <json: 1 or 0>
brief_show() {
  local name=$1 card=$2 json=$3
  if [ "$json" = 1 ]; then
    jq -cn --arg space "$name" --arg card "$card" --arg phase "$B_PHASE" --arg session "$B_SESSION" \
      --arg at "$B_AT" --argjson kept "$B_KEPT" --arg task "$B_TASK" --arg so_far "$B_SO_FAR" \
      --arg now "$B_NOW" --arg why "$B_WHY" '
      def v: if . == "" then null else . end;
      {space: $space, card: $card, phase: ($phase | v), session: ($session | v), at: ($at | v),
       kept: $kept, task: ($task | v), so_far: ($so_far | v), now: ($now | v), why: ($why | v)}'
    [ -z "$B_WHY" ] || exit 1
    return 0
  fi
  [ -z "$B_WHY" ] || die "$B_WHY"
  if [ "$B_KEPT" = true ]; then
    say "Brief of $card's $B_PHASE agent, kept from $B_AT: no hand-off since, so no model call (--refresh makes a new one)"
  else
    say "Brief of $card's $B_PHASE agent, made $B_AT"
  fi
  say "Task: $B_TASK"
  say "So far: $B_SO_FAR"
  say "Now: $B_NOW"
}
