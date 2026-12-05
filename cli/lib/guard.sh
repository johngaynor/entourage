# The guard on a worktree's copy of ocnus. Sourced by cli/ocnus.

# A copy of ocnus in a linked git worktree is a change being built, not
# the copy this machine runs. Run without being asked to act on the real
# machine, it runs only the commands that read, and stops before any other
# does anything: a slip must not open a real tab, make a real task, change a
# card in Linear, or change the human's spaces, hand-offs, links or skills.
# OCNUS_LIVE=1, set for the run, lets it act on the machine for real. The
# file cannot set it (see load_env in cli/ocnus), so it is never left on
# for every run. The main checkout and an npm install are never guarded.

# 1 while this run is a worktree's copy that was not asked to act on the real
# machine. guard_worktree sets it; `store` in handoff.sh then opens the
# hand-off store read-only, so that a read cannot change it either.
GUARDED=0

# Whether this copy is in a linked git worktree. Its .git is then a file whose
# gitdir: line names a folder in the worktrees/ folder of the repo it was made
# from. The main checkout has a .git folder, an npm install has no .git, and
# a submodule's .git file points into modules/. The shell reads the file, so
# no git is needed. Only where this script is counts, never the folder it is
# run from, so plain `ocnus` run inside a worktree is not guarded.
is_worktree_copy() {
  local line='' re='^gitdir:[[:space:]]*(.*/)?worktrees/[^/]+/?$'
  [ -f "$REPO/.git" ] || return 1
  { IFS= read -r line || [ -n "$line" ]; } < "$REPO/.git" 2>/dev/null || return 1
  line=${line%$'\r'}
  [[ $line =~ $re ]]
}

# Whether a command line only reads. The list names what may run, not what
# may not, so a command added later is refused until it is added here as a
# read. Each of these leaves the machine as it was, the hand-off store
# included; `task ls` asks Linear, and only reads. `task merges` asks
# GitHub, but it records the merges it sees and moves their cards in Linear,
# so it is not a read and is not here. `task asks` reads the questions that
# wait on the human, from the store, the files beside it and hc. `task
# answer` types into an agent's terminal or merges pull requests on GitHub,
# and `task hold`, the hook behind a permission prompt, writes its question
# and can allow a tool, so neither is a read. Nor is `task brief`, though it
# leaves the agent and its card alone: a new brief is a model call, paid for
# on the human's account, and it writes the brief it keeps into the store.
# `profile ls` reads the settings file; `profile set` changes it,
# and the review subagents in Claude Code's agents folder. `linear archive`
# alone, or with --json, reads whether archiving is on; with on or off it
# changes the settings file. `tests` alone, or with --json, reads how the
# test runs use the processors; with share or queue it changes the settings
# file too. `tests ls`, alone or with --json, reads the test runs going from
# the pool test/run.sh keeps, and removes nothing from it, not even an entry
# whose process has gone.
# `approval` alone, or with --json, reads whether the breakdown approval is
# on; with --breakdown on or off it changes the settings file. `billing`
# alone, or with --json, reads which account the agents run on, and whether
# an Anthropic key is saved; with api or subscription it changes the
# settings file, and with key the env file. `billing key --print` changes
# nothing, but it prints the saved key, so it is not a read either: it is for
# an agent's apiKeyHelper, which runs the copy that started the agent. `chain`
# alone, or with --json, reads whether the chain is on; with on or off it
# changes the settings file. `task ready` starts cards, as `task start`
# does, so it is not a read.
# `usage` alone, or with --json, reads the last reading of the Claude usage
# limits, and with billing on api what the agents spent, from the cost file;
# `usage record` writes the reading, and with an agent's space, card, phase
# and account after it the cost file too, so it is refused with the words or
# without, and is for an agent's statusLine. `task log` reads the cost file
# beside the store, both read-only. `host`
# alone says whether the host is recorded, and `host report` reads its
# readings: alone, with a period, or as `host report --card <space> <card>
# --json`, a card's readings, which is six words with --card and --json
# among them. Any other number of words is refused, as `host report 7d 1h`
# is. `host on` and `host off` make and delete the readings, and `host
# record` writes them.
is_read() {
  local word card=0 json=0
  case ${1:-help} in
    help | -h | --help | status) return 0 ;;
    space)
      case ${2:-} in
        ls | list) return 0 ;;
        # With keys after the name it writes the space's teams.
        team) [ "$#" -le 3 ] ;;
        *) return 1 ;;
      esac
      ;;
    profile)
      case ${2:-} in
        ls | list) return 0 ;;
        *) return 1 ;;
      esac
      ;;
    linear)
      [ "${2:-}" = archive ] || return 1
      case $# in
        2) return 0 ;;
        3) [ "$3" = --json ] ;;
        *) return 1 ;;
      esac
      ;;
    tests)
      case $# in
        1) return 0 ;;
        2) [ "$2" = --json ] || [ "$2" = ls ] ;;
        3) [ "$2" = ls ] && [ "$3" = --json ] ;;
        *) return 1 ;;
      esac
      ;;
    approval | billing | chain | usage)
      case $# in
        1) return 0 ;;
        2) [ "$2" = --json ] ;;
        *) return 1 ;;
      esac
      ;;
    task)
      case ${2:-} in
        ls | list | log | asks) return 0 ;;
        *) return 1 ;;
      esac
      ;;
    host)
      case ${2:-} in
        '') [ "$#" -le 1 ] ;;
        report)
          [ "$#" -gt 3 ] || return 0
          [ "$#" -eq 6 ] || return 1
          for word in "${@:3}"; do
            case $word in --card) card=1 ;; --json) json=1 ;; esac
          done
          [ "$card$json" = 11 ]
          ;;
        *) return 1 ;;
      esac
      ;;
    *) return 1 ;;
  esac
}

# A command line as a shell would read it back, each word quoted only when it
# needs to be.
shell_words() {
  local w out=''
  for w in "$@"; do
    case $w in
      '' | *[!A-Za-z0-9_./:=@%+,-]*) w=$(sh_quote "$w") ;;
    esac
    out="$out${out:+ }$w"
  done
  printf '%s' "$out"
}

# Stop a worktree's copy before a command that would change the machine, and
# say which copy to run instead. Run before the command is dispatched.
guard_worktree() {
  is_worktree_copy || return 0
  [ "${OCNUS_LIVE:-}" != 1 ] || return 0
  GUARDED=1
  ! is_read "$@" || return 0
  die "this is the copy of ocnus in the worktree $REPO. It runs only the commands that read (help, status, space ls, space team <name>, profile ls, linear archive, tests, tests ls, approval, billing, chain, usage, task ls, task log, task asks, host and host report), so \`$(shell_words "$@")\` was not run: it could change this machine's Herdr, spaces and tasks, hand-offs, host readings, Linear key or cards, or Claude Code's skills, agents and trust file.
  - For the card's own steps, such as recording a hand-off, run plain \`ocnus\`: the copy this machine runs, not this one.
  - To try a command that changes the machine, write a test case for it, in test/.
  - To run it on this machine for real, only when that is wanted:
      OCNUS_LIVE=1 $(shell_words "$REPO/cli/ocnus" "$@")"
}
