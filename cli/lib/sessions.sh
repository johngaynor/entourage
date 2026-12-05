# The Claude Code sessions of the agents ocnus starts. Sourced by cli/ocnus.

# `task new` and `task build` choose the session ID of the claude they start
# and give it to claude with --session-id=, so ocnus knows which conversation
# is a card's agent's without asking Claude Code. `task build --continue`
# continues the card's newest build session by that ID, and `task brief`
# (brief.sh) makes a copy of the card's newest session to brief the human
# from. Each start is a row of the sessions table, in the hand-off store
# (handoff.sh): when, the space, the card, the phase (write-up or build), the
# harness, and the session ID, which is null for a harness other than claude,
# whose sessions ocnus cannot name. A session ocnus did not start has no row.

# Where Claude Code keeps its transcripts: a folder for each folder a session
# was started in, holding <session ID>.jsonl for each session there.
TRANSCRIPTS=${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects
# What card_sessions puts between a row's values: the unit separator, which no
# value can hold, and which lets `read` keep an empty value, as a tab does not.
SESSION_SEP=$'\x1f'

# Print a new session ID: a version 4 UUID in lower case, which is what
# `claude --session-id` takes. It is read from /dev/urandom, as new_herdr_id
# reads its ids. The 13th digit is the version, 4, and the 17th the variant,
# one of 8, 9, a and b.
session_id() {
  local hex
  hex=$(LC_ALL=C od -A n -t x1 -N 16 /dev/urandom | LC_ALL=C tr -d ' \n')
  [ "${#hex}" = 32 ] || die "could not read /dev/urandom to make a session ID for Claude Code"
  printf '%s-%s-4%s-%x%s-%s\n' "${hex:0:8}" "${hex:8:4}" "${hex:13:3}" \
    "$(( (0x${hex:16:1} & 3) | 8 ))" "${hex:17:3}" "${hex:20:12}"
}

# Choose the session of a claude that is about to start: its ID in SESSION,
# and the flag that gives it to claude in SESSION_ARGS, which goes after the
# profile's flags, last before the first message. --session-id= is Claude
# Code's, so another harness (HARNESS, in task.sh) is given none, and both
# are left empty. Call it in the shell that starts the agent, not in a
# subshell: it sets them, and stops when no ID could be made.
SESSION='' SESSION_ARGS=()
session_new() {
  SESSION='' SESSION_ARGS=()
  [ "${HARNESS##*/}" = claude ] || return 0
  SESSION=$(session_id) || exit 1
  SESSION_ARGS=("--session-id=$SESSION")
}

# Make the sessions table on its first use, in a store that has the
# hand-offs' table too (store_ready), which `task log` reads in any store.
sessions_ready() {
  store_ready &&
    store "$STORE" 'create table if not exists sessions (
      id integer primary key, at text not null, space text not null,
      card text not null, phase text not null, harness text not null,
      session text);'
}

# Note the session of an agent that is about to start, or has just started,
# timed now in UTC as a hand-off is. An empty session ID is recorded as null.
# Like record_start, it never fails the command that starts the agent: it
# only says when it could not record.
#   session_record <space> <card> <phase> <harness> <session ID, or empty>
session_record() {
  local at values='' v
  if ! have_sqlite; then
    say "  note      $SQLITE is not installed, so the agent's session is not recorded"
    return 0
  fi
  at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  for v in "$at" "$@"; do values="$values${values:+, }$(sql_str "$v")"; done
  { sessions_ready &&
    store "$STORE" "insert into sessions (at, space, card, phase, harness, session) values ($values);"; } ||
    say "  note      could not record the agent's session in $STORE"
}

# Whether the store has the sessions table. A store made before sessions were
# recorded has none until an agent is started, and reading never makes it. It
# fails with 2 when the store cannot be read at all.
store_has_sessions() {
  local n
  [ -e "$STORE" ] || return 1
  n=$(store "$STORE" "select count(*) from sqlite_master where type = 'table' and name = 'sessions';") || return 2
  [ "$n" = 1 ]
}

# Print a card's sessions, oldest first, a line each: when it was started,
# its phase, its harness and its session ID, which is empty for a harness
# other than claude, with SESSION_SEP between them. It prints nothing for a
# card with none, with no store, and for a store with no sessions table, and
# it makes neither. It fails only when the store cannot be read.
#   card_sessions <space> <card>
card_sessions() {
  local rc=0
  have_sqlite || return 0
  store_has_sessions || rc=$?
  case $rc in
    0) ;;
    1) return 0 ;;
    *) return 1 ;;
  esac
  store -separator "$SESSION_SEP" "$STORE" "select at, phase, harness, coalesce(session, '') from sessions
    where space = $(sql_str "$1") and card = $(sql_str "$2") order by id;"
}

# Print the newest of a card's sessions, as card_sessions prints it, or the
# newest of one phase when $3 names it: the build agent started last, or the
# write-up agent. Nothing for a card with none, and it fails as card_sessions
# does.
#   newest_session <space> <card> [<phase>]
newest_session() {
  local rows at phase harness session found=''
  rows=$(card_sessions "$1" "$2") || return 1
  while IFS=$SESSION_SEP read -r at phase harness session; do
    [ -n "$at" ] || continue
    [ -z "${3:-}" ] || [ "$phase" = "$3" ] || continue
    found=$at$SESSION_SEP$phase$SESSION_SEP$harness$SESSION_SEP$session
  done <<< "$rows"
  [ -z "$found" ] || printf '%s\n' "$found"
}

# Print the path of a session's transcript, <session ID>.jsonl in one of the
# folders under TRANSCRIPTS, or fail when Claude Code keeps none. Those
# folders' names start with a -, so each is looked in by its whole path.
#   session_transcript <session ID>
session_transcript() {
  local f
  [ -n "${1:-}" ] || return 1
  for f in "$TRANSCRIPTS"/*/"$1.jsonl"; do
    [ -f "$f" ] || continue
    printf '%s\n' "$f"
    return 0
  done
  return 1
}
