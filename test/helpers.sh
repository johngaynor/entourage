# Shared by every test file. Each case runs against a throwaway copy of the
# repo layout, a throwaway HOME, and a stub herdr-app, so nothing real is
# touched. Sourced by test/run.sh.

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
failures=0
TMP=

fail() { printf 'FAIL: %s: %s\n' "$case_name" "$*"; failures=$((failures + 1)); case_failed=1; }

setup() {
  # The case before may have left a PATH inside its own folder, now removed.
  export PATH=/usr/bin:/bin
  TMP=$(mktemp -d)
  TMP=$(cd -P "$TMP" && pwd)
  REPO=$TMP/repo
  export HOME=$TMP/home
  unset HERDR_APP_HOME
  APP=$HOME/.config/herdr-app
  mkdir -p "$REPO/.git" "$REPO/cli" "$REPO/herdr/mods/cpu" "$REPO/herdr/mods/layout-switch" "$REPO/herdr/layouts"
  cp "$ROOT/cli/ocnus" "$REPO/cli/ocnus"
  cp "$ROOT/cli/host-mark" "$REPO/cli/host-mark"
  cp -R "$ROOT/cli/lib" "$REPO/cli/lib"
  # Every real mod has a mod.json, and a folder without one is not linked.
  echo x > "$REPO/herdr/mods/cpu/main.js"
  echo '{}' > "$REPO/herdr/mods/cpu/mod.json"
  echo x > "$REPO/herdr/mods/layout-switch/main.js"
  echo '{}' > "$REPO/herdr/mods/layout-switch/mod.json"
  echo '{}' > "$REPO/herdr/layouts/default.json"
  echo '{}' > "$REPO/herdr/layouts/test.json"
  mkdir -p "$REPO/herdr/spaces/template"
  cp "$ROOT/herdr/spaces/template/SPACE.md" "$REPO/herdr/spaces/template/SPACE.md"
  cp -R "$ROOT/skills" "$REPO/skills"
  cp -R "$ROOT/prompts" "$REPO/prompts"
  cp -R "$ROOT/agents" "$REPO/agents"
  # The reviewer and verifier for work on ocnus, which a clone writes
  # into Claude Code's agents folder.
  mkdir -p "$REPO/.claude"
  cp -R "$ROOT/.claude/profiles" "$REPO/.claude/profiles"
  # A key exported in the shell that runs the tests must not reach a case.
  unset CLAUDE_CONFIG_DIR OCNUS_HARNESS OCNUS_SETUP OCNUS_SQLITE LINEAR_API_KEY
  # Nor may a run asking a worktree's copy to act on the real machine, nor
  # the card and space `task build` names to the agent running the tests, nor
  # the profile Claude Code names to it: `task answer` refuses to run in the
  # session of an agent ocnus started, and a build agent running the tests
  # is not the agent in a case. Nor may a model the human has `task brief`
  # make its briefs on.
  unset OCNUS_LIVE OCNUS_SPACE OCNUS_CARD CLAUDE_CODE_AGENT OCNUS_BRIEF_MODEL
  # Nor may what the banner reads: a case sets its own, for the terminal
  # in_terminal gives it.
  unset NO_COLOR TERM
  SK=$HOME/.claude/skills
  AG=$HOME/.claude/agents
  # Nor may the file the run writes each case's times to (OCNUS_TEST_TIMES
  # in test/run.sh), or a run the case starts would write to it too.
  unset OCNUS_HOME OCNUS_TEST_TIMES
  P=$HOME/.config/ocnus/spaces
  mkdir -p "$APP/mods" "$APP/layouts" "$TMP/bin"
  # Stub herdr-app: logs calls, and the environment each one sees in
  # herdr-env.log (see in_claude_session), reports the "test" layout as
  # shown, and names the terminal of a tab it is asked to make. While
  # $TMP/herdr-closed exists it answers as the app does with its window
  # closed: status shows no layout, and ls and do fail.
  cat > "$TMP/bin/herdr-app" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/herdr-calls.log"
{ printf '@@ %s\n' "\${*:1:2}"; env; } >> "$TMP/herdr-env.log"
if [ -e "$TMP/herdr-closed" ]; then
  [ "\$1" = status ] && { echo '{"errors": ["the Herdr window is not open"]}'; exit 0; }
  echo 'herdr-app: the Herdr window is not open' >&2
  exit 1
fi
[ "\$1" = status ] && echo '  "layout": "test",'
[ "\$1" = ls ] && [ -f "$TMP/herdr-ls.json" ] && cat "$TMP/herdr-ls.json"
[ "\$2" = tab.new ] && echo '  "terminal": "t9"'
exit 0
EOF
  chmod +x "$TMP/bin/herdr-app"
  # install and update load a launchd agent; no case may reach this
  # machine's launchd.
  stub_launchctl
  export PATH=$TMP/bin:/usr/bin:/bin
  E=$REPO/cli/ocnus
}

# A stand-in for macOS's launchctl, which every case has, so that no case
# loads anything into this machine's launchd. It logs each call's arguments
# on a line of launchctl-calls.log, and answers, as launchctl does:
#   print <service>        with $TMP/launchctl-print, while the agent is
#                          loaded, or fails with 113 when it is not, as for a
#                          service launchd does not know. A case writes the
#                          file to have it loaded already.
#   bootstrap <domain> <plist>
#                          by writing $TMP/launchctl-print, or fails with 5,
#                          as launchctl does, while the agent is loaded
#                          already or while $TMP/launchctl-fails exists
#   bootout <service>      by removing it, or fails with 3 while it is not
#                          loaded
# and fails for anything else.
stub_launchctl() {
  { printf '#!/usr/bin/env bash\nT=%q\n' "$TMP"; cat <<'EOF'; } > "$TMP/bin/launchctl"
printf '%s\n' "$*" >> "$T/launchctl-calls.log"
case ${1:-} in
  print)
    if [ -f "$T/launchctl-print" ]; then cat "$T/launchctl-print"; exit 0; fi
    printf 'Bad request.\nCould not find service "%s" in domain for user gui: %s\n' "${2##*/}" "$(id -u)" >&2
    exit 113 ;;
  bootstrap)
    if [ -e "$T/launchctl-fails" ] || [ -f "$T/launchctl-print" ]; then
      echo 'Bootstrap failed: 5: Input/output error' >&2
      exit 5
    fi
    printf '%s = {\n\tpath = %s\n\tstate = not running\n}\n' "$2" "$3" > "$T/launchctl-print"
    exit 0 ;;
  bootout)
    if [ -f "$T/launchctl-print" ]; then rm -f "$T/launchctl-print"; exit 0; fi
    echo 'Boot-out failed: 3: No such process' >&2
    exit 3 ;;
esac
echo "Unrecognized subcommand: ${1:-}" >&2
exit 64
EOF
  chmod +x "$TMP/bin/launchctl"
}
# Every call made to the stand-in launchctl, a line each.
launchctl_calls() { cat "$TMP/launchctl-calls.log" 2>/dev/null; }

# A case passes when it fails no check. The runner counts it from the case's
# count of failures and shows only a case that failed, so a passing case
# prints nothing of its own here.
run_case() {
  case_name=$1 case_failed=0
  # A name in CASES with no function behind it would otherwise pass.
  declare -F "$1" >/dev/null || { fail "there is no test case with this name"; return; }
  setup
  "$1"
  rm -rf "$TMP"
}

is_link_to() { [ -L "$1" ] && [ "$(readlink "$1")" = "$2" ]; }

# A stub command that logs its arguments and exits with the given code.
stub() {
  printf '#!/usr/bin/env bash\necho "$*" >> "%s"\nexit %s\n' "$TMP/$1-calls.log" "${2:-0}" > "$TMP/bin/$1"
  chmod +x "$TMP/bin/$1"
}

# The last thing asked of Herdr.
last_call() { tail -n 1 "$TMP/herdr-calls.log"; }

# A stand-in for `just`, for tests that want it installed. It answers
# `just --justfile <file> --summary` with the file's recipe names on one line,
# and fails for a file that contains the line BROKEN, as just does for a
# justfile it cannot parse. `just --justfile <file> <recipe>` runs a recipe
# whose body is @echo lines, by printing what they echo, and fails for a
# recipe the file does not have. Every call is logged.
stub_just() {
  cat > "$TMP/bin/just" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/just-calls.log"
[ "\$1" = --justfile ] && [ -n "\${3:-}" ] || exit 2
grep -qx BROKEN "\$2" && { echo "error: could not parse" >&2; exit 1; }
if [ "\$3" = --summary ]; then
  sed -n 's/^\([a-zA-Z0-9_-][a-zA-Z0-9_-]*\):.*/\1/p' "\$2" | tr '\n' ' ' | sed 's/ \$//'
  echo
  exit 0
fi
awk -v r="\$3" '
  index(\$0, r ":") == 1 { on = 1; found = 1; next }
  on && /^[ \t]/ { l = \$0; sub(/^[ \t]+/, "", l)
                   if (sub(/^@echo /, "", l)) { if (l ~ /^".*"\$/) l = substr(l, 2, length(l) - 2); print l }
                   next }
  { on = 0 }
  END { exit !found }' "\$2" || { echo "error: justfile does not contain recipe \$3" >&2; exit 1; }
EOF
  chmod +x "$TMP/bin/just"
}

# Every call made to the stand-in `hc`, one line each: `stub hc` and the
# stand-ins below all log them here.
hc_calls() { cat "$TMP/hc-calls.log" 2>/dev/null; }

# A stand-in for `hc` that knows what each terminal is doing, for tests of
# what `task log` says about a card's agent. It logs each call's arguments on
# one line, answers `hc get <t> --json` with $TMP/hc-get-<t>.json, and fails
# as hc does for any other terminal, or any other command. The environment
# each call sees goes in hc-env.log, as stub_core's does.
stub_hc_status() {
  cat > "$TMP/bin/hc" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/hc-calls.log"
{ printf '@@ %s\n' "\${*:1:2}"; env; } >> "$TMP/hc-env.log"
if [ "\$1" = get ] && [ "\${3:-}" = --json ] && [ -f "$TMP/hc-get-\$2.json" ]; then
  cat "$TMP/hc-get-\$2.json"
  exit 0
fi
echo '{"error":{"kind":"not_found","message":"no such terminal"}}' >&2
exit 3
EOF
  chmod +x "$TMP/bin/hc"
}

# A stand-in for herdr-core's `hc`, for tests of the agents ocnus starts
# and labels in it. It logs each call's arguments on one line of
# hc-calls.log, and answers:
#   server status    with the core, or fails while $TMP/core-stopped exists
#   server start     by removing $TMP/core-stopped, or fails and leaves it
#                    while $TMP/core-wont-start exists
#   run              with the new terminal's address, t9. Its arguments go in
#                    $TMP/hc-run.json as a JSON list, one string each, since
#                    the first message they end with has several lines, and
#                    the same list goes on a line of $TMP/hc-runs.jsonl, which
#                    keeps every run. A run with --name <name> fails instead,
#                    running nothing and writing neither, while
#                    $TMP/hc-live-<name> exists: as hc refuses a name that a
#                    live terminal holds.
#   ls --json        with $TMP/hc-ls.json, or no terminals, keeping those whose
#                    "labels" have every --label given. As the real one does,
#                    it shows no labels: `get` does.
#   get <t> --json   with $TMP/hc-get-<t>.json, as stub_hc_status does
#   send <t> <text>, wait <t>
#                    by moving $TMP/hc-get-<t>.after-send.json, or
#                    .after-wait.json, over $TMP/hc-get-<t>.json when it is
#                    there: what hc shows once the agent has exited, or once
#                    its turn has ended. A send fails, as hc refusing it,
#                    while $TMP/hc-send-fails exists.
#   label, kill      by doing nothing
# and fails as hc does for anything else. The environment each call sees goes
# in hc-env.log (see in_claude_session).
stub_core() {
  { printf '#!/usr/bin/env bash\nT=%q\n' "$TMP"; cat <<'EOF'; } > "$TMP/bin/hc"
printf '%s\n' "$*" >> "$T/hc-calls.log"
{ printf '@@ %s\n' "${*:1:2}"; env; } >> "$T/hc-env.log"
case $1 in
  server)
    case ${2:-} in
      status)
        if [ -e "$T/core-stopped" ]; then
          echo '{"error":{"kind":"unavailable","message":"herdr-core is not running"}}' >&2
          exit 1
        fi
        echo '{"core":{"name":"test"},"live":0,"version":"0.1.22"}'
        exit 0 ;;
      start)
        if [ -e "$T/core-wont-start" ]; then
          echo 'herdr-core did not start: address already in use' >&2
          exit 1
        fi
        rm -f "$T/core-stopped"
        exit 0 ;;
    esac ;;
  run)
    shift
    prev=''
    for a in "$@"; do
      [ "$a" != -- ] || break
      if [ "$prev" = --name ] && [ -e "$T/hc-live-$a" ]; then
        printf '{"error":{"kind":"conflict","message":"a live terminal is called %s already"}}\n' "$a" >&2
        exit 1
      fi
      prev=$a
    done
    # Through NULs, not jq's --args, which would take --bg for its own.
    printf '%s\0' "$@" | jq -Rsc 'split("\u0000") | .[:-1]' > "$T/hc-run.json"
    cat "$T/hc-run.json" >> "$T/hc-runs.jsonl"
    echo '{"address":"t9","state":"live"}'
    exit 0 ;;
  ls)
    out=$(cat "$T/hc-ls.json" 2>/dev/null) || out='{"terminals":[]}'
    while [ "$#" -gt 0 ]; do
      if [ "$1" = --label ]; then
        out=$(printf '%s' "$out" | jq -c --arg k "${2%%=*}" --arg v "${2#*=}" \
          '.terminals |= map(select((.labels // {})[$k] == $v))')
        shift
      fi
      shift
    done
    printf '%s' "$out" | jq -c 'del(.terminals[].labels)'
    exit 0 ;;
  get)
    if [ "${3:-}" = --json ] && [ -f "$T/hc-get-$2.json" ]; then
      cat "$T/hc-get-$2.json"
      exit 0
    fi ;;
  send | wait)
    if [ "$1" = send ] && [ -e "$T/hc-send-fails" ]; then
      echo '{"error":{"kind":"busy","message":"the terminal did not take the text"}}' >&2
      exit 1
    fi
    [ ! -f "$T/hc-get-${2:-}.after-$1.json" ] || mv "$T/hc-get-$2.after-$1.json" "$T/hc-get-$2.json"
    exit 0 ;;
  label | kill) exit 0 ;;
esac
echo '{"error":{"kind":"not_found","message":"no such terminal"}}' >&2
exit 3
EOF
  chmod +x "$TMP/bin/hc"
}

# The arguments of the last `hc run` after its --: the command it runs. The
# session ID an agent's claude is given, as --session-id=<ID>, is new at each
# start, so it is set aside: the ID alone goes in $TMP/hc-session, which is
# empty when the command had none, and the arguments are printed without it.
hc_run_argv() {
  jq -r '.[(index("--") + 1):][] | select(startswith("--session-id=")) | ltrimstr("--session-id=")' \
    "$TMP/hc-run.json" > "$TMP/hc-session" 2>/dev/null
  jq -c '.[(index("--") + 1):] | map(select(startswith("--session-id=") | not))' "$TMP/hc-run.json" 2>&1
}
# Its arguments before the --: its options.
hc_run_opts() { jq -c '.[:index("--")]' "$TMP/hc-run.json" 2>&1; }
# The value of the label $1 that the last `hc run` gave, or nothing.
hc_run_label() {
  jq -r --arg k "$1" '. as $a | [range(0; index("--")) | select($a[.] == "--label") | $a[. + 1]]
    | map(select(startswith($k + "="))) | (.[0] // "") | ltrimstr($k + "=")' "$TMP/hc-run.json" 2>/dev/null
}

# The tabs Herdr has open in demo's space, which the stub herdr-app prints for
# `herdr-app ls`: one argument per tab, its name and its terminals, as
# ABC-122:t1 or abc-122-fix-it:t2,t3 (ABC-122: for a tab with none). Another
# space, for another folder, has tabs of the same names, whose terminal tx
# hc knows nothing about, so a card's agent is looked for in its own space
# alone.
herdr_tabs() {
  local dir spec tabs='[]'
  dir=$(cd -P "$P/demo" && pwd)
  for spec in "$@"; do
    tabs=$(jq -c --arg name "${spec%%:*}" --arg terms "${spec#*:}" \
      '. + [{id: ("tb-" + $name), name: $name, active: false, settled: false,
        terminals: [$terms | splits(",") | select(. != "") | {terminal: ., status: null}]}]' <<< "$tabs")
  done
  jq -n --arg dir "$dir" --arg other "$TMP/elsewhere" --argjson tabs "$tabs" \
    '{recent: [], spaces: [
      {id: "sp-other", name: "other", folder: $other, tabs: [
        {id: "tb-x1", name: "ABC-122", terminals: [{terminal: "tx", status: "blocked"}]},
        {id: "tb-x2", name: "abc-122-fix-it", terminals: [{terminal: "tx", status: "blocked"}]}]},
      {id: "sp-demo", name: "demo", folder: $dir, tabs: $tabs}]}' > "$TMP/herdr-ls.json"
}

# The terminals herdr-core runs, which stub_core prints for `hc ls --json`,
# labelled as `task new` and `task start` label an agent's terminal: one
# argument per tab of demo's space, its name and its terminals, as
# ABC-122:t1 or abc-122-fix-it:t2,t3, each labelled with the space, the card
# and the tab. Another space has a terminal, ty, labelled with a tab named
# ABC-122, whose agent hc says is blocked, so a card's agent is looked for
# among its own space's terminals alone. hc_term, run after this, gives each
# terminal's `hc get` the same labels.
core_terminals() {
  local spec terms='[]'
  for spec in "$@"; do
    terms=$(jq -c --arg name "${spec%%:*}" --arg terms "${spec#*:}" '
      (($name | ascii_upcase | capture("^(?<c>[A-Z]+-[0-9]+)") | .c) // $name) as $card
      | . + [$terms | splits(",") | select(. != "")
        | {address: ., agent: "claude-code", state: "live",
           labels: {"ocnus.space": "demo", "ocnus.card": $card, "ocnus.tab": $name}}]' <<< "$terms")
  done
  jq -n --argjson terms "$terms" '{terminals: ($terms + [{address: "ty", agent: "claude-code", state: "live",
    labels: {"ocnus.space": "other", "ocnus.card": "ABC-122", "ocnus.tab": "ABC-122"}}])}' > "$TMP/hc-ls.json"
  printf '%s\n' '{"address":"ty","pid":4300,"state":"live","labels":{"ocnus.space":"other","ocnus.card":"ABC-122","ocnus.tab":"ABC-122"},"foreground":{"pid":4301,"name":"2.1.332"},"status":{"app":"claude-code","state":"blocked","kind":"permission"},"status_ms":null,"reported":true}' \
    > "$TMP/hc-get-ty.json"
}

# What hc says about the terminal $1: its status $2 (blocked, error, working,
# done or idle, or none for one that has reported none), the kind $3 a
# blocked one gives (permission, question or auth, or nothing), and $4 what
# is in its foreground: agent, a program other than its shell (the default),
# or shell, its own shell, as when the agent has exited or never started. A
# status changed 125 seconds ago. Its labels are the ones core_terminals
# gave it, or none.
hc_term() {
  local t=$1 state=$2 kind=${3:-} fg=${4:-agent} status=null ms=null fgpid=4201 labels='{}'
  [ "$fg" = agent ] || fgpid=4200
  if [ "$state" != none ]; then
    status=$(jq -cn --arg s "$state" --arg k "$kind" \
      '{app: "claude-code", state: $s} + (if $k == "" then {} else {kind: $k} end)')
    ms=$(( ($(date +%s) - 125) * 1000 ))
  fi
  [ ! -f "$TMP/hc-ls.json" ] ||
    labels=$(jq -c --arg t "$t" 'first(.terminals[]? | select(.address == $t) | .labels) // {}' "$TMP/hc-ls.json")
  printf '{"address":"%s","pid":4200,"state":"live","argv":["/bin/zsh","-l"],"labels":%s,"foreground":{"pid":%s,"name":"2.1.332"},"status":%s,"status_ms":%s,"reported":%s}\n' \
    "$t" "$labels" "$fgpid" "$status" "$ms" "$([ "$state" = none ] && echo false || echo true)" > "$TMP/hc-get-$t.json"
}

# A stand-in for herdr-app that logs its calls, and the environment each one
# sees in herdr-env.log, says Herdr is running only when $1 is running, and
# answers `ls` with the tabs herdr_tabs wrote, exiting with $2 (0 when left
# out).
herdr_as() {
  cat > "$TMP/bin/herdr-app" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/herdr-calls.log"
{ printf '@@ %s\n' "\${*:1:2}"; env; } >> "$TMP/herdr-env.log"
if [ "\$1" = status ] && [ "$1" = running ]; then echo '  "layout": "test",'; fi
if [ "\$1" = ls ]; then cat "$TMP/herdr-ls.json"; exit ${2:-0}; fi
exit 0
EOF
  chmod +x "$TMP/bin/herdr-app"
}

# --- run from inside a Claude Code session ----------------------------------

# The variables a Claude Code session gives the commands run in it, such as
# ocnus when an agent runs it, with ANTHROPIC_BASE_URL, which is not
# Claude Code's own, and a CLAUDE_CONFIG_DIR in the case's folder. Run it
# before the case's install, which links the skills into CLAUDE_CONFIG_DIR.
in_claude_session() {
  export CLAUDECODE=1 CLAUDE_CODE_CHILD_SESSION=1 CLAUDE_CODE_SESSION_ID=0b7e6c1e-session
  export CLAUDE_PID=4242 CLAUDE_EFFORT=xhigh
  export ANTHROPIC_BASE_URL=https://gateway.example/anthropic CLAUDE_CONFIG_DIR=$TMP/claude-config
}

# The stand-ins for hc and herdr-app log the environment each call sees, in
# $TMP/hc-env.log and $TMP/herdr-env.log: a line `@@ <its first two
# arguments>`, then its variables, as env prints them. Each is named here by
# its log, hc or herdr. These are the calls the stand-in $1 logged.
env_calls() { sed -n 's/^@@ //p' "$TMP/$1-env.log" 2>/dev/null; }
# The variables whose names start with CLAUDE that the stand-in $1 saw, as
# NAME=value, once each.
claude_seen() { grep -h '^CLAUDE[A-Za-z0-9_]*=' "$TMP/$1-env.log" 2>/dev/null | sort -u; }
# Start the logs of both stand-ins afresh.
env_logs_afresh() { rm -f "$TMP/hc-env.log" "$TMP/herdr-env.log"; }

# Fail unless every call the stand-in $1 logged saw none of a Claude Code
# session's variables, but saw CLAUDE_CONFIG_DIR, PATH, HOME and
# ANTHROPIC_BASE_URL with the values the case has. $2 says which run it was.
saw_no_session() {
  local who=$1 calls name want n leaked
  calls=$(env_calls "$who" | grep -c .) || true
  [ "$calls" -gt 0 ] || { fail "nothing called the $who stand-in ($2)"; return; }
  leaked=$(claude_seen "$who" | grep -v '^CLAUDE_CONFIG_DIR=') || true
  [ -z "$leaked" ] || fail "the $who stand-in saw the session's variables ($2): $(printf '%s' "$leaked" | tr '\n' ' ')"
  for name in CLAUDE_CONFIG_DIR PATH HOME ANTHROPIC_BASE_URL; do
    want="$name=${!name}"
    n=$(grep -cxF "$want" "$TMP/$who-env.log") || true
    [ "$n" = "$calls" ] || fail "the $who stand-in saw $want in $n of its $calls calls ($2)"
  done
}

# --- a worktree's copy ------------------------------------------------------

# Make the case's copy of ocnus a worktree's: its .git folder becomes a
# file naming a folder in another repo's worktrees/ folder, as `git worktree
# add` leaves it. The usual copy, with a .git folder, is a main checkout's.
as_worktree() {
  rm -rf "$REPO/.git"
  mkdir -p "$TMP/main/.git/worktrees/repo"
  printf 'gitdir: %s\n' "$TMP/main/.git/worktrees/repo" > "$REPO/.git"
}

# Every folder, file and link under the throwaway HOME, one per line: a file
# with its checksum, a link with where it points. When two snapshots match,
# nothing on the machine changed in between: the projects and their tasks,
# the hand-off store, the env file, Herdr's links, the skills, and Claude
# Code's own file all live under HOME.
machine_snapshot() {
  local f
  (cd "$HOME" && find . -print | LC_ALL=C sort | while IFS= read -r f; do
    if [ -L "$f" ]; then printf 'link %s -> %s\n' "$f" "$(readlink "$f")"
    elif [ -f "$f" ]; then printf 'file %s %s\n' "$f" "$(cksum < "$f")"
    elif [ -d "$f" ]; then printf 'dir  %s\n' "$f"
    else printf 'else %s\n' "$f"
    fi
  done)
}

# --- Claude Code's own file -------------------------------------------------

# Claude Code's own file in the throwaway HOME, holding the given JSON ({} when
# none is given), with the permissions Claude Code gives it.
claude_state() {
  local json=${1:-}
  [ -n "$json" ] || json='{}'
  printf '%s\n' "$json" > "$HOME/.claude.json"
  chmod 600 "$HOME/.claude.json"
}

# Whether Claude Code would start in a folder without asking. $2 is the state
# file, when it is not the one in HOME.
is_trusted() {
  jq -e --arg d "$1" '.projects[$d].hasTrustDialogAccepted == true' "${2:-$HOME/.claude.json}" >/dev/null 2>&1
}

# A PATH with every command but $1, for a machine that does not have it, such
# as jq or curl. A stand-in of that name in $TMP/bin goes too.
hide_cmd() {
  mkdir "$TMP/no$1"
  ln -s /usr/bin/* /bin/* "$TMP/no$1/" 2>/dev/null
  rm -f "$TMP/no$1/$1" "$TMP/bin/$1"
  export PATH=$TMP/bin:$TMP/no$1
}

# A stand-in for jq 1.6, which Debian 12 and Ubuntu 22.04 ship. With -e it
# exits zero when it is given no JSON at all, where later versions exit 4.
# This one exits zero wherever the real jq exits 4, which covers that.
old_jq() {
  local real
  real=$(command -v jq)
  cat > "$TMP/bin/jq" <<EOF
#!/usr/bin/env bash
"$real" "\$@"
code=\$?
[ "\$code" = 4 ] && exit 0
exit "\$code"
EOF
  chmod +x "$TMP/bin/jq"
}

# Fail if a run left a temp file or a lock beside the state file. $1 is the
# folder the state file is in, when it is not HOME.
no_trust_litter() {
  local f
  for f in "${1:-$HOME}"/.claude.json.*; do
    [ -e "$f" ] || [ -L "$f" ] || continue
    fail "left behind: $f"
  done
}

# --- Claude Code's transcripts ----------------------------------------------

# A version 4 UUID in lower case, as `claude --session-id` takes one: the
# form of the session ID ocnus gives each claude it starts.
UUID4='^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'

# The transcript Claude Code keeps of the session $1, in the throwaway HOME
# or in CLAUDE_CONFIG_DIR: <session ID>.jsonl, in a folder named after the
# folder the session was started in, $2, with a - for each character that is
# not a letter or a digit, so that its name starts with a -, as Claude Code
# names it. It prints the file's path. A real one holds the conversation, a
# line of JSON for each message; this one holds a first message.
write_transcript() {
  local dir
  dir=${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/$(printf '%s' "${2:-/tmp/demo}" | LC_ALL=C tr -c 'A-Za-z0-9' '-')
  mkdir -p "$dir"
  printf '{"type":"user","sessionId":"%s","message":{"role":"user","content":"Build the card."}}\n' "$1" > "$dir/$1.jsonl"
  printf '%s\n' "$dir/$1.jsonl"
}

# A stand-in for `claude`, for tests of `task brief`, which runs it with -p
# on a copy of an agent's session. Run with -p, it keeps what it was given,
# each run's in place of the last's: its arguments, as a JSON list, in
# brief-argv.json, its stdin, the prompt, in brief-prompt, its environment,
# as env prints it, in brief-environ, and the folder it ran in, in
# brief-folder. It adds a line to brief-runs for each run. Then it answers as
# --output-format=json does, with one line of JSON whose result is what
# $TMP/brief-answer holds, and whose is_error is false, or true while
# $TMP/brief-is-error exists. While $TMP/brief-exit holds a number, it
# prints what $TMP/brief-stderr holds on stderr instead, and exits with it.
# Run without -p, as `task build` starts an agent, it adds its arguments to
# claude-calls.log, a call a line, as `stub claude` does, and as a JSON list
# to agent-calls.jsonl, and exits zero.
stub_brief_claude() {
  { printf '#!/usr/bin/env bash\nT=%q\n' "$TMP"; cat <<'EOF'; } > "$TMP/bin/claude"
print=0
for a in "$@"; do
  case $a in -p | --print) print=1 ;; esac
done
if [ "$print" = 0 ]; then
  echo "$*" >> "$T/claude-calls.log"
  printf '%s\0' "$@" | jq -Rsc 'split("\u0000") | .[:-1]' >> "$T/agent-calls.jsonl"
  exit 0
fi
printf '%s\0' "$@" | jq -Rsc 'split("\u0000") | .[:-1]' > "$T/brief-argv.json"
cat > "$T/brief-prompt"
env > "$T/brief-environ"
pwd -P > "$T/brief-folder"
echo run >> "$T/brief-runs"
if [ -f "$T/brief-exit" ]; then
  cat "$T/brief-stderr" >&2 2>/dev/null
  exit "$(cat "$T/brief-exit")"
fi
error=false
[ ! -e "$T/brief-is-error" ] || error=true
jq -cn --rawfile result "$T/brief-answer" --argjson error "$error" \
  '{type: "result", subtype: (if $error then "error_during_execution" else "success" end), is_error: $error,
    result: ($result | rtrimstr("\n")), session_id: "5d0c4a8e-0000-4000-8000-00000000f0c4", num_turns: 1}'
EOF
  chmod +x "$TMP/bin/claude"
}
# How many times the stand-in claude was run with -p: the briefs it made.
brief_runs() {
  if [ -f "$TMP/brief-runs" ]; then grep -c '' "$TMP/brief-runs" || true; else echo 0; fi
}

# --- Linear -----------------------------------------------------------------

# A Linear API key for tests. No test reaches Linear, so it opens nothing.
KEY=lin_api_Test0123456789

# ocnus's own environment file in the throwaway HOME.
env_file() { printf '%s' "$HOME/.config/ocnus/.env"; }

# A status line JSON, on one line, as Claude Code hands one to a statusLine
# command on the subscription: the five-hour limit $1% used and resetting at
# $2, and the weekly one $3% used and resetting at $4, in seconds since 1970,
# among the rest of what it hands over.
status_json() {
  jq -cn --argjson f "$1" --argjson fr "$2" --argjson w "$3" --argjson wr "$4" '{
    session_id: "0b1c2d3e", transcript_path: "/tmp/t.jsonl", cwd: "/tmp",
    model: {id: "claude-opus-5-5", display_name: "Opus"},
    workspace: {current_dir: "/tmp", project_dir: "/tmp"}, version: "2.1.337",
    cost: {total_cost_usd: 0.42, total_duration_ms: 1000},
    rate_limits: {five_hour: {used_percentage: $f, resets_at: $fr},
                  seven_day: {used_percentage: $w, resets_at: $wr}}}'
}
# The usage reading `usage record` saves, in the case's ocnus folder.
usage_file() { printf '%s' "$HOME/.config/ocnus/usage.json"; }

# --- what a card's agents used ----------------------------------------------

# The cost file `usage record` adds to, in the case's ocnus folder.
cost_file() { printf '%s' "$HOME/.config/ocnus/cost.db"; }
# One statement against it, and its answer.
cost_q() { sqlite3 -init /dev/null -batch "$(cost_file)" "$1" 2>&1; }

# The transcript Claude Code keeps of the session $1, in the case's folder,
# and that of the subagent $2 the session started.
transcript() { printf '%s' "$TMP/claude/$1.jsonl"; }
subagent() { printf '%s' "$TMP/claude/$1/subagents/agent-$2.jsonl"; }

# One line of a model turn, added to the transcript file $1 as Claude Code
# writes it: the message $2, written at $3, a time in UTC as a hand-off's is,
# with what the turn used: $4 input tokens, $5 output tokens, $6 read from the
# cache and $7 written to it. Claude Code writes a line for each part of a
# message, all with the same usage, so a message of three parts is this three
# times over.
#   turn_line <file> <message ID> <time> <input> <output> <cache read> <cache write>
turn_line() {
  mkdir -p "${1%/*}"
  jq -cn --arg id "$2" --arg at "${3%Z}.250Z" --argjson i "$4" --argjson o "$5" --argjson r "$6" --argjson w "$7" '{
    parentUuid: null, isSidechain: false, type: "assistant", timestamp: $at, sessionId: "0b1c2d3e",
    message: {id: $id, type: "message", role: "assistant", model: "claude-opus-5-5",
      content: [{type: "text", text: "Done."}], stop_reason: "end_turn",
      usage: {input_tokens: $i, output_tokens: $o, cache_read_input_tokens: $r,
        cache_creation_input_tokens: $w, service_tier: "standard"}}}' >> "$1"
}

# A status line JSON, on one line, as Claude Code hands one to a statusLine
# command: the session $1, whose transcript is the file $2 and which has cost
# $3 dollars so far at API prices. It has no usage limits in it.
session_json() {
  jq -cn --arg s "$1" --arg t "$2" --argjson c "$3" '{
    session_id: $s, transcript_path: $t, cwd: "/tmp",
    model: {id: "claude-opus-5-5", display_name: "Opus"},
    workspace: {current_dir: "/tmp", project_dir: "/tmp"}, version: "2.1.337",
    cost: {total_cost_usd: $c, total_duration_ms: 1000}}'
}

# One reading of an agent's session, as its status line runs it: the agent of
# the card $1 of demo, in the phase $2, on the account $3, whose session $4
# has cost $5 dollars so far. Its transcript is transcript's file for the
# session. It must exit zero and print nothing.
#   reading <card> <phase> <account> <session> <cost so far>
reading() {
  local out
  out=$(session_json "$4" "$(transcript "$4")" "$5" | "$E" usage record demo "$1" "$2" "$3" 2>&1) ||
    fail "usage record exited non-zero for the session $4: $out"
  [ -z "$out" ] || fail "usage record printed something for the session $4, which would show in the agent's status line: $out"
}
# Date the first reading of the session $1 at $2, a time in UTC as a
# hand-off's is. A case puts its hand-offs in at set times in the past, and a
# row's figures are recorded only when a session of its agent was first read
# in the row's run and no later than the row, so the case says when that was.
first_read() { cost_q "update sessions set first_at = '$2' where id = '$1';" >/dev/null; }

# A machine where the key is already saved, as `linear key` leaves it.
saved_key() {
  mkdir -p "$HOME/.config/ocnus"
  printf 'LINEAR_API_KEY=%s\n' "${1:-$KEY}" > "$(env_file)"
  chmod 600 "$(env_file)"
}

# The key the environment file holds, or nothing.
key_in_file() { sed -n 's/^LINEAR_API_KEY=//p' "$(env_file)" 2>/dev/null; }

# The key curl was last handed on stdin, or nothing.
key_given_to_curl() { sed -n 's/^header = "Authorization: \(.*\)"$/\1/p' "$TMP/curl-stdin.log" 2>/dev/null | tail -n 1; }

# A stand-in for `curl`, for tests that ask Linear something. Each call's
# arguments go on one line of curl-calls.log, and what it was given on stdin
# goes in curl-stdin.log. It answers its Nth call with $TMP/linear/N.json, or
# with the last answer there is, and then a line holding the HTTP status
# ($TMP/linear/N.status, else $TMP/linear/status, else 200), as the real one
# does for --write-out '\n%{http_code}'. With $TMP/linear/exit it answers
# nothing and exits with that code, as curl does when it cannot reach the
# server; with $TMP/linear/exit-from, it does that from the call it names on.
stub_linear() {
  mkdir -p "$TMP/linear"
  cat > "$TMP/bin/curl" <<EOF
#!/usr/bin/env bash
d="$TMP/linear"
printf '%s\n' "\$*" >> "$TMP/curl-calls.log"
cat >> "$TMP/curl-stdin.log"
n=\$(( \$(cat "\$d/count" 2>/dev/null || echo 0) + 1 ))
echo "\$n" > "\$d/count"
if [ -f "\$d/exit" ] || { [ -f "\$d/exit-from" ] && [ "\$n" -ge "\$(cat "\$d/exit-from")" ]; }; then
  echo "curl: (6) Could not resolve host: api.linear.app" >&2
  exit "\$(cat "\$d/exit" 2>/dev/null || echo 6)"
fi
status=\$(cat "\$d/\$n.status" 2>/dev/null || cat "\$d/status" 2>/dev/null || echo 200)
while [ ! -f "\$d/\$n.json" ] && [ "\$n" -gt 1 ]; do n=\$((n - 1)); done
[ ! -f "\$d/\$n.json" ] || cat "\$d/\$n.json"
printf '\n%s' "\$status"
EOF
  chmod +x "$TMP/bin/curl"
}

# What Linear answers next: one argument for each call, in order.
linear_answers() {
  local n=0 answer
  for answer in "$@"; do n=$((n + 1)); printf '%s\n' "$answer" > "$TMP/linear/$n.json"; done
}

# A Linear that answers with what is given, one answer for each call, and a
# key to ask it with.
linear_for_moves() { export LINEAR_API_KEY=$KEY; stub_linear; linear_answers "$@"; }

# The HTTP status of every answer from now on.
linear_status() { echo "$1" > "$TMP/linear/status"; }
# The HTTP status of the Nth answer alone: linear_status_at <N> <status>.
linear_status_at() { echo "$2" > "$TMP/linear/$1.status"; }
# Linear out of reach from the Nth call on, as when the network goes.
linear_gone_from() { echo "$1" > "$TMP/linear/exit-from"; }

# Linear's answer when asked for one card: the card $1, titled $2, with $3 as
# its label in the Type group, or with no labels when $3 is empty, and $4 as
# the card it was sliced from, or no parent when $4 is left out. The title
# goes into the JSON as it is, so keep quotes and backslashes out of it.
card_answer() {
  local labels='[]' parent=null
  [ -z "${3:-}" ] || labels="[{\"name\":\"$3\",\"parent\":{\"name\":\"Type\"}}]"
  [ -z "${4:-}" ] || parent="{\"identifier\":\"$4\"}"
  printf '{"data":{"issues":{"nodes":[{"identifier":"%s","title":"%s","labels":{"nodes":%s},"parent":%s}]}}}' \
    "$1" "$2" "$labels" "$parent"
}
# Linear's answer when it has no such card.
NO_CARD='{"data":{"issues":{"nodes":[]}}}'

# Linear's answer when asked for one card, with the cards that block it: the
# card $1, titled $2, of the type $3, in Lab's status named $4, and blocked
# by the cards $5, given with their statuses, as JSON in Linear's order, like
# {"ABC-121":"In Progress","ABC-120":"Done"}. $6 is the card it was sliced
# from, or none when empty, blocked by the cards $7, given the same way. $8,
# when it is cut, says Linear has more of the card's relations than it sent.
# Each card is also related to ABC-999, which is not done, as a card that
# does not block it.
blocked_card_answer() {
  local none='{}'
  jq -cn --arg card "$1" --arg title "$2" --arg type "$3" --arg now "$4" --argjson blockers "${5:-$none}" \
    --arg parent "${6:-}" --argjson above "${7:-$none}" --arg cut "${8:-}" --argjson states "$LAB_STATUSES" '
    def status($name): $states[] | select(.name == $name) | {name, type};
    def relations($by; $more): {nodes: ([{type: "related", issue: {identifier: "ABC-999", state: status("Todo")}}]
        + [$by | to_entries[] | {type: "blocks", issue: {identifier: .key, state: status(.value)}}]),
      pageInfo: {hasNextPage: $more}};
    {data: {issues: {nodes: [{identifier: $card, title: $title, state: {name: $now},
      labels: {nodes: [{name: $type, parent: {name: "Type"}}]},
      inverseRelations: relations($blockers; $cut == "cut"),
      parent: (if $parent == "" then null
        else {identifier: $parent, inverseRelations: relations($above; false)} end)}]}}}'
}

# A Linear that has the card $1, titled $2, of the type $3, and a key to ask
# it with. The key is exported, so it is found wherever ocnus's home is
# and whatever a case writes in the env file.
linear_has_card() {
  export LINEAR_API_KEY=$KEY
  stub_linear
  linear_answers "$(card_answer "$@")"
}

# A team's statuses as Linear keeps them, each with its kind and its place in
# the team's order, listed out of that order as Linear may send them. Lab's
# and PHY's, with two started statuses:
LAB_STATUSES='[{"id":"s-review","name":"In Review","type":"started","position":4},
  {"id":"s-done","name":"Done","type":"completed","position":5},
  {"id":"s-progress","name":"In Progress","type":"started","position":3},
  {"id":"s-todo","name":"Todo","type":"unstarted","position":2},
  {"id":"s-backlog","name":"Backlog","type":"backlog","position":1},
  {"id":"s-triage","name":"Triage","type":"triage","position":0},
  {"id":"s-canceled","name":"Canceled","type":"canceled","position":6},
  {"id":"s-duplicate","name":"Duplicate","type":"canceled","position":7}]'
# And a team that calls them something else.
OTHER_STATUSES='[{"id":"o-shipped","name":"Shipped","type":"completed","position":40},
  {"id":"o-checking","name":"Checking","type":"started","position":30},
  {"id":"o-doing","name":"Doing","type":"started","position":20},
  {"id":"o-waiting","name":"Waiting","type":"unstarted","position":10}]'
# A team like PHY's, whose cards start in Triage and whose first not-started
# status is Ready for Dev. It has two, listed out of their order.
PHY_STATUSES='[{"id":"p-triage","name":"Triage","type":"triage","position":0},
  {"id":"p-backlog","name":"Backlog","type":"backlog","position":1},
  {"id":"p-next","name":"Up Next","type":"unstarted","position":3},
  {"id":"p-ready","name":"Ready for Dev","type":"unstarted","position":2},
  {"id":"p-progress","name":"In Progress","type":"started","position":4},
  {"id":"p-done","name":"Done","type":"completed","position":5}]'

# A card as a move's answer lists it: the card $1, in its team's status
# named $2, with the team's statuses ($3 as JSON, or Lab's).
move_card() {
  jq -cn --arg card "$1" --arg now "$2" --argjson states "${3:-$LAB_STATUSES}" \
    '{id: ("id-" + $card), identifier: $card,
      state: ($states[] | select(.name == $now)), team: {states: {nodes: $states}}}'
}
# Linear's answer to a move's question: the card $1, in its team's status
# named $2, with the team's statuses ($3 as JSON, or Lab's), and its
# sub-issues ($4, a JSON list of move_card's, or none). For a slice, the card
# it was sliced from: $5 its ID, $6 its status, by name, in the same team's
# statuses, and $7 its sub-issues with their statuses, as JSON in Linear's
# order, like {"ABC-122":"Done","ABC-123":"In Progress"}. With no $5 the card
# has no parent.
move_answer() {
  local parent=null none='{}'
  [ -z "${5:-}" ] || parent=$(jq -cn --argjson card "$(move_card "$5" "$6" "${3:-}")" \
    --argjson subs "${7:-$none}" --argjson states "${3:-$LAB_STATUSES}" \
    '$card + {children: {nodes: [$subs | to_entries[]
       | {identifier: .key, state: (.value as $now | $states[] | select(.name == $now) | {type})}],
     pageInfo: {hasNextPage: false}}}')
  jq -cn --argjson card "$(move_card "$1" "$2" "${3:-}")" --argjson subs "${4:-[]}" --argjson parent "$parent" \
    '{data: {issues: {nodes: [$card + {children: {nodes: $subs}, parent: $parent}]}}}'
}
# Linear's answer to the move itself: the card now in the status named $1
# ($2 the team's statuses as JSON, or Lab's).
moved_answer() {
  jq -cn --arg now "$1" --argjson states "${2:-$LAB_STATUSES}" \
    '{data: {issueUpdate: {success: true, issue: {state: ($states[] | select(.name == $now))}}}}'
}
# Linear's answer to a change that a key with Read permission alone may not
# make, at HTTP 400.
NO_WRITE='{"errors":[{"message":"Invalid scope: `write` required","extensions":{"type":"forbidden","code":"FORBIDDEN","statusCode":403,"userError":true,"userPresentableMessage":"You need the write scope to make this change."}}]}'
# Linear's answer to a change of a card it does not have, which `status` and
# `linear key` ask for to learn whether a key may change cards.
NO_SUCH_CARD='{"errors":[{"message":"Entity not found: Issue","path":["issueUpdate"],"locations":[{"line":1,"column":12}],"extensions":{"type":"invalid input","code":"INPUT_ERROR","statusCode":400,"userError":true,"userPresentableMessage":"Could not find referenced Issue."}}],"data":null}'

# The calls that asked Linear to change a card, one line each.
changes_sent() { curl_calls | grep issueUpdate || true; }

# Linear's answer to a comment made on the card $1: the comment, on that card.
comment_answer() {
  jq -cn --arg card "$1" '{data: {commentCreate: {success: true,
    comment: {id: "comment-1", body: "What the comment says.", issue: {identifier: $card}}}}}'
}
# The comments Linear was asked to make, one line each: the card the comment
# is on, a tab, then its text.
comments_sent() {
  curl_calls | grep -F commentCreate | sed 's/.*--data-binary \(.*\) --write-out .*/\1/' |
    jq -r '.variables.input | "\(.issueId)\t\(.body)"' 2>/dev/null || true
}
# The calls that asked Linear to remove or change a relation between two
# cards, one line each. Nothing in ocnus does either.
relations_changed() { curl_calls | grep -E 'issueRelation(Delete|Update)' || true; }

# --- the chain --------------------------------------------------------------

# A card that waits to start, as the chain's questions list it: the card $1,
# in Lab's status named $2, blocked by the cards $3, given with their
# statuses, as JSON in Linear's order, like {"ABC-1":"Done"}, or by none when
# empty. $4 says which sections its description has: both, when left out,
# spec or plan for that one alone, none, shown for both in the form Linear's
# own tools write, with \r at the end of each line, or fenced for both inside
# a code block alone, which are the card's text and no sections. $5 is the
# card it was sliced from, or none when empty, blocked by the cards $6, given
# as $3 is. $7 is its sub-issues, a JSON list in the order Linear sends them,
# each [<ID>, <status>, <sections>, <n>]: n is its place in the order they
# were made, 1 when left out, and its sections both when left out. $8, when
# it is cut, says Linear has more of the card's relations than it sent. Each
# card is also related to ABC-999, which is not done, as a card that does not
# block it.
waiting_card() {
  local none='{}'
  jq -cn --arg card "$1" --arg now "$2" --argjson blockers "${3:-$none}" --arg sections "${4:-both}" \
    --arg parent "${5:-}" --argjson above "${6:-$none}" --argjson subs "${7:-[]}" --arg cut "${8:-}" \
    --argjson states "$LAB_STATUSES" '
    def status($name): $states[] | select(.name == $name) | {name, type};
    def text($s): "What is wanted.\n\n" + (
      if $s == "both" then "+++ ## Specification\n\n**Why:** x\n\n+++\n\n+++ ## Plan\n\n**Approach:** y\n\n+++"
      elif $s == "spec" then "+++ ## Specification\n\n**Why:** x\n\n+++"
      elif $s == "plan" then "+++ ## Plan\n\n**Approach:** y\n\n+++"
      elif $s == "shown" then ">>> ## Specification\r\n\r\n**Why:** x\r\n\r\n>>>\r\n\r\n>>> ## Plan\r\n\r\n**Approach:** y\r\n\r\n>>>\r"
      elif $s == "fenced" then "```\n+++ ## Specification\n+++\n+++ ## Plan\n+++\n```"
      else "" end) + "\n\n## Breakdown\n\nOne piece.";
    def relations($by; $more): {nodes: ([{type: "related", issue: {identifier: "ABC-999", state: status("Todo")}}]
        + [$by | to_entries[] | {type: "blocks", issue: {identifier: .key, state: status(.value)}}]),
      pageInfo: {hasNextPage: $more}};
    {identifier: $card, description: text($sections), state: status($now),
     inverseRelations: relations($blockers; $cut == "cut"),
     parent: (if $parent == "" then null else {identifier: $parent, inverseRelations: relations($above; false)} end),
     children: {nodes: [$subs[] | {identifier: .[0], state: status(.[1]), description: text(.[2] // "both"),
         createdAt: ("2026-01-0\(.[3] // 1)T00:00:00.000Z")}],
       pageInfo: {hasNextPage: false}}}'
}
# Linear's answer to the chain's question about a merged card: the card $1, in
# Lab's status named $2, which blocks the cards $3, a JSON list of
# waiting_card's, or none when left out. $4 is the card it was sliced from,
# or none when empty, in the status named $5, which blocks the cards $6,
# given as $3 is. $7, when it is cut, says Linear has more of the card's
# relations than it sent. Each of the two is also related to ABC-998, a card
# that is ready but that it does not block.
blocks_answer() {
  jq -cn --arg card "$1" --arg now "$2" --argjson waits "${3:-[]}" --arg parent "${4:-}" --arg then "${5:-}" \
    --argjson above "${6:-[]}" --arg cut "${7:-}" --argjson related "$(waiting_card ABC-998 Todo)" \
    --argjson states "$LAB_STATUSES" '
    def status($name): $states[] | select(.name == $name) | {name, type};
    def relations($cards; $more): {nodes: ([{type: "related", relatedIssue: $related}]
        + [$cards[] | {type: "blocks", relatedIssue: .}]), pageInfo: {hasNextPage: $more}};
    {data: {issues: {nodes: [{identifier: $card, state: status($now), relations: relations($waits; $cut == "cut"),
      parent: (if $parent == "" then null
        else {identifier: $parent, state: status($then), relations: relations($above; false)} end)}]}}}'
}
# Linear's answer with one page of the cards that wait to start: $1, a JSON
# list of waiting_card's, and $2, where the next page starts, or nothing when
# this page is the last.
waiting_page() {
  jq -cn --argjson cards "$1" --arg next "${2:-}" \
    '{data: {issues: {nodes: $cards,
       pageInfo: {hasNextPage: ($next != ""), endCursor: (if $next == "" then null else $next end)}}}}'
}
# The watch's catch-up last ran $1 seconds ago, as a pass notes it.
#   ready_ran <age>
ready_ran() {
  mkdir -p "$HOME/.config/ocnus/merges"
  printf '%s\n' "$(($(date +%s) - $1))" > "$HOME/.config/ocnus/merges/.ready"
}

# --- archiving --------------------------------------------------------------

# A card as the archive's questions list it: the card $1, in Lab's status
# named $2, with the parent card $3 (an ID, or none when empty) in Lab's
# status named $4, and the sub-issues $5 (a JSON list of IDs, or none).
archive_node() {
  jq -cn --arg card "$1" --arg now "$2" --arg parent "${3:-}" --arg then "${4:-}" --argjson kids "${5:-[]}" \
    --argjson states "$LAB_STATUSES" \
    '{id: ("id-" + $card), identifier: $card,
      state: ($states[] | select(.name == $now) | {name, type}),
      parent: (if $parent == "" then null
        else {identifier: $parent, state: ($states[] | select(.name == $then) | {name, type})} end),
      children: {nodes: [$kids[] | {identifier: .}]}}'
}
# Linear's answer to the archive's question about the merged card: the card
# $1, in Lab's status named $2, with the parent card $3 (an ID, or none when
# empty) in Lab's status named $4, and the sub-issues $5 (a JSON list of IDs,
# or none).
archive_card_answer() {
  jq -cn --argjson card "$(archive_node "$@")" '{data: {issues: {nodes: [$card]}}}'
}
# A card as a page of closed cards lists it, with the same arguments.
closed_card() { archive_node "$@"; }
# Linear's answer to the archive's question about a family: the parent card
# $1, in Lab's status named $2, and its sub-issues $3 with their statuses, as
# JSON in Linear's order, like {"ABC-122":"Done","ABC-123":"Canceled"}. $4 is
# a JSON list of the sub-issues that have sub-issues of their own, or none;
# $5 is true when Linear has more sub-issues than it was asked for; and $6 is
# the parent's own parent, or none.
family_answer() {
  local none='{}'
  jq -cn --arg card "$1" --arg now "$2" --argjson subs "${3:-$none}" --argjson deep "${4:-[]}" \
    --argjson more "${5:-false}" --arg parent "${6:-}" --argjson states "$LAB_STATUSES" \
    'def status($name): $states[] | select(.name == $name) | {name, type};
     {data: {issues: {nodes: [{id: ("id-" + $card), identifier: $card, state: status($now),
       parent: (if $parent == "" then null else {identifier: $parent} end),
       children: {nodes: [$subs | to_entries[]
           | .key as $sub
           | {id: ("id-" + $sub), identifier: $sub, state: status(.value),
              children: {nodes: (if any($deep[]; . == $sub) then [{identifier: ($sub + "0")}] else [] end)}}],
         pageInfo: {hasNextPage: $more}}}]}}}'
}
# Linear's answer with one page of closed cards: $1, a JSON list of
# closed_card's, and $2, where the next page starts, or nothing when this
# page is the last.
closed_page() {
  jq -cn --argjson cards "$1" --arg next "${2:-}" \
    '{data: {issues: {nodes: $cards,
       pageInfo: {hasNextPage: ($next != ""), endCursor: (if $next == "" then null else $next end)}}}}'
}
# Linear's answer to archiving a card.
ARCHIVED='{"data":{"issueArchive":{"success":true}}}'

# The calls that asked Linear to archive a card, one line each.
archives_sent() { curl_calls | grep issueArchive || true; }

# Every call made to curl, one line each, and how many there were.
curl_calls() { cat "$TMP/curl-calls.log" 2>/dev/null; }
curl_count() { curl_calls | grep -c '' || true; }

# --- GitHub -----------------------------------------------------------------

# A stand-in for `gh`, for tests of ocnus's watch on the merges, and of
# an answer that merges a card's pull requests. It
# answers from the files the case writes for each repo, by its name, one
# answer per call that names the repo: the repo's Nth call gets
# $TMP/gh/<repo>/N.json, or the last answer there is, and a repo with no
# answers gets []. An answer is a list of pull requests (pr_answer). It
# answers `gh api graphql`, as `task merges` calls it, and nothing else:
# each repository() of the query, by the owner, name and branch passed for
# it with -f, from the answers of the repo of that name: its pull requests on
# that branch, or on any branch when they name none (pr_on), newest first and
# as many as the query asks for. Each has its url, its state and its
# mergeable, and, only when the query asks for statusCheckRollup { state },
# what its checks came to: the answer's own statusCheckRollup, which is null
# for a pull request with no checks, or one still PENDING when the answer has
# none. A pull request whose answer has a checksError gets null for them, and
# the whole answer an error at its statusCheckRollup with those words, after
# which gh exits 1, as it does when its token may not read the checks. A
# call counts once for each repo it names,
# however many times. With $TMP/gh/<repo>/N.missing, GitHub cannot find the
# repo at its Nth call: its part of the answer is null, with an error, and gh
# exits 1 once it has printed the answer, as it does.
# With $TMP/gh/<repo>/N.exit, the repo's Nth call fails with that code, as gh
# does when it cannot reach GitHub, saying what $TMP/gh/<repo>/N.err says, or
# that it could not connect, and the whole call fails. Each call goes on a
# line of gh-calls.log: graphql, then <owner>/<name>:<branch> for each
# repository() of the query, in its order. Any other command is logged as it
# is, and fails.
#
# A query that asks for mergeStateStatus is the one `task answer` makes
# before it merges. It is answered the same way, and logged as graphql
# mergeable, then its repos. Each pull request then has an id,
# PR_<repo>_<number>, from its URL; its mergeStateStatus, the answer's own
# (pr_merge_state), else DIRTY for one in conflict and CLEAN for any other;
# and its headRefOid, the answer's own, else head-of-<id>. Each repo has its
# viewerDefaultMergeMethod: what $TMP/gh/<repo>/method says (gh_method), or
# MERGE.
#
# A mergePullRequest mutation merges one pull request, named by that id, and
# is logged as: graphql merge <id> <method> <head commit>. From then on,
# every answer of its repo shows it as MERGED. It is refused, as GitHub
# refuses one, with gh exiting 1, when the head commit given is not the pull
# request's, when the pull request is not open, or with what
# $TMP/gh/<repo>/merge.err says while that file is there (gh_merge_refused).
# With $TMP/gh/<repo>/merge.queued, GitHub takes the merge and the pull
# request stays open, as in a repo with a merge queue. With
# $TMP/gh/<repo>/merge.head, the pull request's head commit is what that file
# says by the time of the merge, as after a push since GitHub was asked
# (gh_head_moved). The text of every query and mutation goes on a line of
# gh-queries.log.
stub_gh() {
  mkdir -p "$TMP/gh"
  { printf '#!/usr/bin/env bash\nTMP=%q\n' "$TMP"; cat <<'EOF'
# The number of this call that names the repo $1, counted in its folder.
next_call() {
  local d=$TMP/gh/$1 n
  mkdir -p "$d"
  n=$(( $(cat "$d/count" 2>/dev/null || echo 0) + 1 ))
  echo "$n" > "$d/count"
  echo "$n"
}
# Fail as gh does when the case says the repo $1's call $2 fails.
fail_at() {
  local d=$TMP/gh/$1
  [ -f "$d/$2.exit" ] || return 0
  if [ -f "$d/$2.err" ]; then cat "$d/$2.err" >&2; else echo 'error connecting to api.github.com' >&2; fi
  exit "$(cat "$d/$2.exit")"
}
# The repo $1's answer at its call $2, or [].
answer_at() {
  local d=$TMP/gh/$1 n=$2
  while [ ! -f "$d/$n.json" ] && [ "$n" -gt 1 ]; do n=$((n - 1)); done
  if [ -f "$d/$n.json" ]; then cat "$d/$n.json"; else echo '[]'; fi
}

if [ "${1:-} ${2:-}" != 'api graphql' ]; then
  printf '%s\n' "$*" >> "$TMP/gh-calls.log"
  echo "gh stand-in: answers only gh api graphql, not: $*" >&2
  exit 2
fi

# gh api graphql -f query=<query> -f <variable>=<value>...
shift 2
query=''
while [ $# -gt 0 ]; do
  [ "$1" = -f ] && [ $# -ge 2 ] || { echo "gh stand-in: cannot read $*" >&2; exit 2; }
  k=${2%%=*} v=${2#*=}
  shift 2
  if [ "$k" = query ]; then query=$v; continue; fi
  [[ $k =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || { echo "gh stand-in: bad variable $k" >&2; exit 2; }
  printf -v "var_$k" '%s' "$v"
done
printf '%s\n' "$query" >> "$TMP/gh-queries.log"
# A merge of one pull request, whose id, method and head commit are variables.
re='mergePullRequest\(input: \{pullRequestId: \$([A-Za-z0-9_]+), mergeMethod: \$([A-Za-z0-9_]+), expectedHeadOid: \$([A-Za-z0-9_]+)\}\)'
if [[ $query =~ $re ]]; then
  iv=var_${BASH_REMATCH[1]} mv=var_${BASH_REMATCH[2]} ov=var_${BASH_REMATCH[3]}
  id=${!iv-} method=${!mv-} oid=${!ov-}
  printf 'graphql merge %s %s %s\n' "$id" "$method" "$oid" >> "$TMP/gh-calls.log"
  repo=${id#PR_} number=${id##*_}
  repo=${repo%_*}
  d=$TMP/gh/$repo
  # Refuse the merge with GitHub's words, as gh does: the answer, then exit 1.
  refuse() {
    jq -cn --arg m "$1" '{data: {mergePullRequest: null},
      errors: [{type: "UNPROCESSABLE", path: ["mergePullRequest"], message: $m}]}'
    echo "gh: $1" >&2
    exit 1
  }
  [ ! -f "$d/merge.err" ] || refuse "$(cat "$d/merge.err")"
  pr=$(answer_at "$repo" "$(cat "$d/count" 2>/dev/null || echo 1)" |
    jq -c --arg n "$number" 'first(.[] | select(.url | endswith("/pull/" + $n))) // empty')
  [ -n "$pr" ] || refuse "Could not resolve to a node with the global id of '$id'"
  [ "$(printf '%s' "$pr" | jq -r '.state')" = OPEN ] || refuse 'Pull Request is not mergeable'
  head=$(cat "$d/merge.head" 2>/dev/null) ||
    head=$(printf '%s' "$pr" | jq -r --arg id "$id" '.headRefOid // ("head-of-" + $id)')
  [ "$oid" = "$head" ] || refuse 'Head branch was modified. Review and try the merge again.'
  state=OPEN
  if [ ! -f "$d/merge.queued" ]; then
    state=MERGED
    for f in "$d"/*.json; do
      jq -c --arg n "$number" 'map(if (.url | endswith("/pull/" + $n)) then .state = "MERGED" else . end)' "$f" > "$f.new" &&
        mv "$f.new" "$f"
    done
  fi
  printf '%s' "$pr" | jq -c --arg s "$state" '{data: {mergePullRequest: {pullRequest: {url: .url, state: $s}}}}'
  exit 0
fi

# Whether the query asks what a merge needs, as `task answer` does.
mergeable=0
case $query in *mergeStateStatus*) mergeable=1 ;; esac
first=null order=''
re='first: ([0-9]+)'
[[ $query =~ $re ]] && first=${BASH_REMATCH[1]}
re='orderBy: \{field: CREATED_AT, direction: (ASC|DESC)\}'
[[ $query =~ $re ]] && order=${BASH_REMATCH[1]}
rollup=false
re='statusCheckRollup \{ state \}'
[[ $query =~ $re ]] && rollup=true
re='([A-Za-z0-9_]+): repository\(owner: \$([A-Za-z0-9_]+), name: \$([A-Za-z0-9_]+)\) \{ pullRequests\(headRefName: \$([A-Za-z0-9_]+)'
aliases=() owners=() names=() branches=() rest=$query
while [[ $rest =~ $re ]]; do
  ov=var_${BASH_REMATCH[2]} nv=var_${BASH_REMATCH[3]} bv=var_${BASH_REMATCH[4]}
  aliases+=("${BASH_REMATCH[1]}") owners+=("${!ov}") names+=("${!nv}") branches+=("${!bv}")
  rest=${rest#*"${BASH_REMATCH[0]}"}
done
log=graphql
[ "$mergeable" = 0 ] || log='graphql mergeable'
for ((i = 0; i < ${#aliases[@]}; i++)); do log="$log ${owners[i]}/${names[i]}:${branches[i]}"; done
printf '%s\n' "$log" >> "$TMP/gh-calls.log"
# Each repo named counts this call once; then any of them may fail it.
repos=() calls=()
for name in "${names[@]}"; do
  case " ${repos[*]-} " in *" $name "*) continue ;; esac
  repos+=("$name") calls+=("$(next_call "$name")")
done
for ((i = 0; i < ${#repos[@]}; i++)); do fail_at "${repos[i]}" "${calls[i]}"; done
entries=()
for ((i = 0; i < ${#aliases[@]}; i++)); do
  for ((j = 0; j < ${#repos[@]}; j++)); do [ "${repos[j]}" != "${names[i]}" ] || n=${calls[j]}; done
  if [ -f "$TMP/gh/${names[i]}/$n.missing" ]; then
    entries+=("$(jq -cn --arg a "${aliases[i]}" --arg r "${owners[i]}/${names[i]}" \
      '{alias: $a, data: null,
        error: {type: "NOT_FOUND", path: [$a], message: "Could not resolve to a Repository with the name \u0027\($r)\u0027."}}')")
    continue
  fi
  method=$(cat "$TMP/gh/${names[i]}/method" 2>/dev/null || echo MERGE)
  entries+=("$(answer_at "${names[i]}" "$n" |
    jq -c --arg a "${aliases[i]}" --arg b "${branches[i]}" --arg order "$order" --argjson first "$first" \
      --argjson mergeable "$mergeable" --arg method "$method" --argjson rollup "$rollup" \
      '(map(select((.headRefName // $b) == $b))
        | (if $order == "" then . else sort_by(.createdAt) | (if $order == "DESC" then reverse else . end) end)
        | (if $first == null then . else .[:$first] end)) as $prs
      | {alias: $a, data: ({pullRequests: {nodes: ($prs
          | map(if $mergeable == 0 then
                {url, state, mergeable: (.mergeable // "MERGEABLE")}
                + (if $rollup | not then {}
                   elif has("checksError") then {statusCheckRollup: null}
                   elif has("statusCheckRollup") then {statusCheckRollup}
                   else {statusCheckRollup: {state: "PENDING"}} end)
              else ("PR_" + (.url | capture("/(?<r>[^/]+)/pull/(?<n>[0-9]+)$") | "\(.r)_\(.n)")) as $id
                | {id: $id, url, state,
                   mergeStateStatus: (.mergeStateStatus // (if .mergeable == "CONFLICTING" then "DIRTY" else "CLEAN" end)),
                   headRefOid: (.headRefOid // ("head-of-" + $id))}
              end))}}
          + (if $mergeable == 0 then {} else {viewerDefaultMergeMethod: $method} end))}
        + (if $rollup | not then {} else
            ([$prs | to_entries[] | select(.value | has("checksError"))
              | {type: "FORBIDDEN", path: [$a, "pullRequests", "nodes", .key, "statusCheckRollup"],
                 message: .value.checksError}]
             | if length > 0 then {error: .[0]} else {} end) end)')")
done
body=$(printf '%s\n' "${entries[@]}" |
  jq -cs '{data: (map({(.alias): .data}) | add)} + (map(.error // empty) | if length > 0 then {errors: .} else {} end)')
printf '%s\n' "$body"
msg=$(printf '%s' "$body" | jq -r '.errors[0].message // empty')
[ -z "$msg" ] || { echo "gh: $msg" >&2; exit 1; }
EOF
  } > "$TMP/bin/gh"
  chmod +x "$TMP/bin/gh"
}

# What GitHub answers for the repo $1: one argument for each check, in order.
gh_answers() {
  local repo=$1 n=0 answer
  shift
  mkdir -p "$TMP/gh/$repo"
  for answer in "$@"; do n=$((n + 1)); printf '%s\n' "$answer" > "$TMP/gh/$repo/$n.json"; done
}

# The Nth check of the repo $1 fails: gh_fails_at <repo> <N>.
gh_fails_at() { mkdir -p "$TMP/gh/$1"; echo 1 > "$TMP/gh/$1/$2.exit"; }

# At the Nth check of the repo $1, gh is signed out: it exits 4, its code for
# a command that needs signing in, saying so as gh does.
gh_signed_out_at() {
  mkdir -p "$TMP/gh/$1"
  echo 4 > "$TMP/gh/$1/$2.exit"
  printf '%s\n' 'To get started with GitHub CLI, please run:  gh auth login' \
    'Alternatively, populate the GH_TOKEN environment variable with a GitHub API authentication token.' \
    > "$TMP/gh/$1/$2.err"
}

# At the Nth check of the repo $1, GitHub refuses gh's token: gh exits 1,
# naming HTTP 401, as it does for a token that has expired or been revoked.
gh_refused_at() {
  mkdir -p "$TMP/gh/$1"
  echo 1 > "$TMP/gh/$1/$2.exit"
  printf '%s\n' 'HTTP 401: Bad credentials (https://api.github.com/graphql)' \
    'Try authenticating with:  gh auth login' > "$TMP/gh/$1/$2.err"
}

# What GitHub answers for the repo $1 from its Nth check on, until the next
# answer given: gh_answer_at <repo> <N> <answer>.
gh_answer_at() { mkdir -p "$TMP/gh/$1"; printf '%s\n' "$3" > "$TMP/gh/$1/$2.json"; }

# At the Nth call that names the repo $1, GitHub cannot find it, as for a
# repo that is not there or that gh's token cannot see: for `gh api graphql`,
# that repo's part of the answer is null, with an error, and gh exits 1.
gh_no_repo_at() { mkdir -p "$TMP/gh/$1"; : > "$TMP/gh/$1/$2.missing"; }

# Forget every call to gh and to sleep, and every answer given so far, for a
# second pass in the same case.
gh_reset() { rm -rf "$TMP/gh" "$TMP/gh-calls.log" "$TMP/gh-queries.log" "$TMP/sleep-calls.log"; mkdir -p "$TMP/gh"; }

# GitHub's answer for one pull request: state $1 (OPEN, MERGED or
# CLOSED), URL $2, opened $3 seconds ago, whether it can be merged, $4
# (MERGEABLE when left out or empty, CONFLICTING, or UNKNOWN while GitHub
# works it out), and what its checks came to, $5, as GitHub's
# statusCheckRollup says it: PENDING when left out, so that the pull request
# is open and not yet ready to merge, SUCCESS, FAILURE, ERROR or EXPECTED,
# none for a pull request with no checks, whose statusCheckRollup is null, or
# forbidden for one whose checks GitHub will not give gh's token.
pr_answer() {
  jq -cn --arg state "$1" --arg url "$2" --argjson ago "$3" --arg mergeable "${4:-MERGEABLE}" \
    --arg checks "${5:-PENDING}" \
    '[{url: $url, state: $state, mergeable: $mergeable, createdAt: ((now | floor) - $ago | todate)}
      + (if $checks == "forbidden" then {checksError: "Resource not accessible by personal access token"}
         elif $checks == "none" then {statusCheckRollup: null}
         else {statusCheckRollup: {state: $checks}} end)]'
}

# The answer $2, as pr_answer makes it, on the branch $1 alone: the stand-in
# answers `gh api graphql` for another branch of the repo without it.
#   pr_on <branch> <answer>
pr_on() { printf '%s' "$2" | jq -c --arg b "$1" 'map(. + {headRefName: $b})'; }
# The answers given, as pr_answer and pr_on make them, as one answer.
pr_all() { printf '%s\n' "$@" | jq -cs 'add'; }

# The answer $1, as pr_answer makes it, with what GitHub says of merging it:
# its mergeStateStatus $2, such as CLEAN, UNSTABLE, DIRTY or BLOCKED, and its
# head commit $3, when one is given.
#   pr_merge_state <answer> <mergeStateStatus> [<head commit>]
pr_merge_state() {
  printf '%s' "$1" | jq -c --arg s "$2" --arg o "${3:-}" \
    'map(. + {mergeStateStatus: $s} + (if $o == "" then {} else {headRefOid: $o} end))'
}
# The method GitHub's merge button would use for the human in the repo $1:
# MERGE, SQUASH or REBASE.
#   gh_method <repo> <method>
gh_method() { mkdir -p "$TMP/gh/$1"; printf '%s\n' "$2" > "$TMP/gh/$1/method"; }
# GitHub refuses every merge in the repo $1, with the words $2.
#   gh_merge_refused <repo> <GitHub's words>
gh_merge_refused() { mkdir -p "$TMP/gh/$1"; printf '%s\n' "$2" > "$TMP/gh/$1/merge.err"; }
# A push reaches the repo $1's pull request after GitHub is asked about it
# and before it is merged: its head commit is $2 by then.
#   gh_head_moved <repo> <head commit>
gh_head_moved() { mkdir -p "$TMP/gh/$1"; printf '%s\n' "$2" > "$TMP/gh/$1/merge.head"; }
# The merges asked of GitHub, a line each: its pull request's id, the method
# and the head commit.
gh_merges() { gh_calls | sed -n 's/^graphql merge //p'; }

# Every call made to gh, one line each, and how many there were.
gh_calls() { cat "$TMP/gh-calls.log" 2>/dev/null; }
gh_count() { gh_calls | grep -c '' || true; }

# A stand-in for `sleep` that returns at once, logging the seconds it was
# given, one call to a line.
stub_sleep() {
  printf '#!/usr/bin/env bash\necho "$*" >> "%s"\n' "$TMP/sleep-calls.log" > "$TMP/bin/sleep"
  chmod +x "$TMP/bin/sleep"
}
# The seconds each sleep was given, in order, on one line.
sleeps() { cat "$TMP/sleep-calls.log" 2>/dev/null | tr '\n' ' ' | sed 's/ $//'; }

# A stand-in for `sleep` that logs the seconds it was given, as stub_sleep's
# does, and fails at its call number $1, as a sleep that is stopped does, so
# that whatever sleeps between checks ends there.
stub_sleep_ends_at() {
  cat > "$TMP/bin/sleep" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/sleep-calls.log"
[ "\$(grep -c '' "$TMP/sleep-calls.log")" -lt $1 ]
EOF
  chmod +x "$TMP/bin/sleep"
}

# A stand-in for `ps` that answers `ps -A -o args=`, the command line of
# every process, with the lines given, one argument each, and runs the real
# one for anything else.
stub_ps() {
  printf '%s\n' "$@" > "$TMP/ps-lines"
  cat > "$TMP/bin/ps" <<EOF
#!/usr/bin/env bash
if [ "\$*" = '-A -o args=' ]; then cat "$TMP/ps-lines"; exit 0; fi
PATH=/usr/bin:/bin exec ps "\$@"
EOF
  chmod +x "$TMP/bin/ps"
}

# The machine has this many processors, as test/run.sh and `tests ls` see it.
stub_getconf() {
  printf '#!/usr/bin/env bash\necho %s\n' "$1" > "$TMP/bin/getconf"
  chmod +x "$TMP/bin/getconf"
}

# What ocnus's watch on the merges leaves for `task log`, as `task
# merges` writes it. merges_file: its pass $3 seconds ago saw, for the card
# $2 of the space $1, what $4 says: ready, open, merged, closed <urls>,
# conflict <urls>, failed <gh's error> or none.
#   merges_file <space> <card> <age> <what>
merges_file() {
  mkdir -p "$HOME/.config/ocnus/merges/$1"
  printf '%s %s\n' "$(($(date +%s) - $3))" "$4" > "$HOME/.config/ocnus/merges/$1/$2"
}
# The pull requests ocnus's watch last saw for the card $2 of the space
# $1, as a pass leaves them in the card's .pulls file: a line each, its state,
# open, conflict, merged or closed, then its URL.
#   merges_pulls_file <space> <card> <line>...
merges_pulls_file() {
  local space=$1 card=$2
  shift 2
  mkdir -p "$HOME/.config/ocnus/merges/$space"
  printf '%s\n' "$@" > "$HOME/.config/ocnus/merges/$space/$card.pulls"
}
# The watch last began a pass $1 seconds ago.
#   merges_alive <age>
merges_alive() {
  mkdir -p "$HOME/.config/ocnus/merges"
  printf '%s\n' "$(($(date +%s) - $1))" > "$HOME/.config/ocnus/merges/.alive"
}
# The watch's pass $1 seconds ago could not ask GitHub: $2 is sign-in when gh
# needs signing in, else failed, and $3 is gh's words, as a pass leaves them
# in merges/.gh for `status`.
#   merges_gh <age> <sign-in|failed> <gh's words>
merges_gh() {
  mkdir -p "$HOME/.config/ocnus/merges"
  printf '%s %s %s\n' "$(($(date +%s) - $1))" "$2" "$3" > "$HOME/.config/ocnus/merges/.gh"
}

# --- the host ---------------------------------------------------------------

# Stand-ins for the macOS tools `ocnus host` reads, for tests of the
# recorder. They answer from the files of the current sample, n, which is in
# $TMP/host/n and starts at 1:
#   uname        `uname -s` prints $TMP/host/uname, or Darwin; anything else
#                runs the real one
#   osascript, ps, vm_stat, sysctl, ioreg, df, scutil, netstat, nettop and
#   pmset
#                print $TMP/host/<n>/<tool>, or fail when there is none. ioreg
#                asked for the device tree (-p IODeviceTree) prints
#                $TMP/host/ioreg-tree, which is the same in every sample.
#                osascript also writes the arguments after its script to
#                osascript-args.log, a line a call; every other one writes
#                its name and arguments to host-calls.log.
#   date         `date +%s` prints $TMP/host/<n>/date; anything else runs the
#                real one
#   sleep        logs its seconds to sleep-calls.log, as stub_sleep does, then
#                moves on to the next sample, and copies its hc-ls.json for
#                stub_core, or lists no terminals when it has none. A sample
#                with a file called gone deletes the host folder first, and
#                one called hangup hangs the recorder up, as `hc kill` does.
#                One with a file called sql runs it on the readings, as a
#                test run that ends between two samples writes its row.
#   sudo, powermetrics, wdutil, curl, ssh and nc
#                log their calls, as stub does, and fail
stub_host() {
  local tool
  mkdir -p "$TMP/host/1"
  echo 1 > "$TMP/host/n"
  for tool in osascript ps vm_stat sysctl ioreg df scutil netstat nettop pmset; do
    { printf '#!/usr/bin/env bash\nT=%q\n' "$TMP"; cat <<'STUB'; } > "$TMP/bin/$tool"
f=$T/host/$(cat "$T/host/n")/${0##*/}
[ "${0##*/}" != ioreg ] || case " $* " in *" IODeviceTree "*) f=$T/host/ioreg-tree ;; esac
if [ "${0##*/}" = osascript ]; then
  while [ "$#" -gt 0 ] && [ "$1" != -e ]; do shift; done
  if [ "$#" -ge 2 ]; then shift 2; else set --; fi
  echo "$*" >> "$T/osascript-args.log"
else
  echo "${0##*/} $*" >> "$T/host-calls.log"
fi
[ -f "$f" ] || exit 1
cat "$f"
STUB
    chmod +x "$TMP/bin/$tool"
  done
  { printf '#!/usr/bin/env bash\nT=%q\n' "$TMP"; cat <<'STUB'; } > "$TMP/bin/uname"
if [ "$*" != -s ]; then
  for u in /usr/bin/uname /bin/uname; do [ ! -x "$u" ] || exec "$u" "$@"; done
fi
cat "$T/host/uname" 2>/dev/null || echo Darwin
STUB
  { printf '#!/usr/bin/env bash\nT=%q\n' "$TMP"; cat <<'STUB'; } > "$TMP/bin/date"
f=$T/host/$(cat "$T/host/n")/date
if [ "$*" = +%s ] && [ -f "$f" ]; then cat "$f"; exit 0; fi
exec /bin/date "$@"
STUB
  { printf '#!/usr/bin/env bash\nT=%q\nH=%q\n' "$TMP" "$HOME"; cat <<'STUB'; } > "$TMP/bin/sleep"
echo "$*" >> "$T/sleep-calls.log"
n=$(( $(cat "$T/host/n") + 1 ))
echo "$n" > "$T/host/n"
[ ! -e "$T/host/$n/gone" ] || rm -rf "$H/.config/ocnus/host"
[ ! -f "$T/host/$n/sql" ] || sqlite3 -init /dev/null -batch "$H/.config/ocnus/host/readings.db" < "$T/host/$n/sql" >/dev/null
if [ -f "$T/host/$n/hc-ls.json" ]; then cp "$T/host/$n/hc-ls.json" "$T/hc-ls.json"
else echo '{"terminals":[]}' > "$T/hc-ls.json"
fi
[ ! -e "$T/host/$n/hangup" ] || kill -HUP "$PPID"
exit 0
STUB
  chmod +x "$TMP/bin/uname" "$TMP/bin/date" "$TMP/bin/sleep"
  for tool in sudo powermetrics wdutil curl ssh nc; do stub "$tool" 1; done
}

# Write what the tool $2 prints in sample $1: host_tool <n> <tool> <output>.
host_tool() { mkdir -p "$TMP/host/$1"; printf '%s\n' "$3" > "$TMP/host/$1/$2"; }

# vm_stat's output, with the counts that make a reading, of 16 KB pages:
#   vm_stat_out <anonymous> <purgeable> <wired> <compressor> <swapins> <swapouts>
vm_stat_out() {
  printf 'Mach Virtual Memory Statistics: (page size of 16384 bytes)
Pages free:                               5030.
Pages wired down:                       %8s.
Pages purgeable:                        %8s.
"Translation faults":                 14569437630.
Anonymous pages:                        %8s.
Pages occupied by compressor:           %8s.
Swapins:                                %8s.
Swapouts:                               %8s.\n' "$3" "$2" "$1" "$4" "$5" "$6"
}
# ioreg's Statistics line for one disk, with its bytes read and written.
ioreg_out() {
  printf '+-o IOBlockStorageDriver  <class IOBlockStorageDriver>\n    "Statistics" = {"Operations (Write)"=81848662,"Bytes (Read)"=%s,"Errors (Write)"=0,"Bytes (Write)"=%s,"Operations (Read)"=179738519}\n' "$1" "$2"
}
# df -k's output for the home folder's disk: its size and what is available,
# in KB.
df_out() {
  printf 'Filesystem   1024-blocks      Used Available Capacity iused      ifree %%iused  Mounted on\n/dev/disk3s1 %s 1 %s 50%% 6917751 4724709840    0%%   /System/Volumes/Data\n' "$1" "$2"
}
# scutil --nwi's output, with the interface the host's traffic goes by, $1,
# or none when it is left out, and the interface's addresses.
nwi_out() {
  printf 'Network information\n\nIPv4 network interface information\n'
  if [ -n "${1:-}" ]; then
    printf '     %s : flags      : 0x7 (IPv4,IPv6,DNS)\n           address    : 192.168.77.20\n           reach      : 0x00000002 (Reachable)\n' "$1"
  else
    printf '   No IPv4 states found\n'
  fi
  printf '\n   REACH : flags 0x00000002 (Reachable)\n\nIPv6 network interface information\n   No IPv6 states found\n\n'
  printf 'Network interfaces: %s\n' "${1:-}"
}
# netstat -ibn's output for the interface $1, whose link is number $2, with
# its bytes in, $3, and out, $4, and an address line after the link's. With
# nomac as $5, the link's line has no address, as a tunnel's has not.
netstat_out() {
  local mac=a4:83:e7:12:34:56
  [ "${5:-}" != nomac ] || mac=
  printf 'Name       Mtu   Network       Address            Ipkts Ierrs     Ibytes    Opkts Oerrs     Obytes  Coll\n'
  printf '%-10s 1500  <Link#%s>   %17s 20441931     0 %s 15338345     0 %s     0\n' "$1" "$2" "$mac" "$3" "$4"
  printf '%-10s 1500  192.168.77    192.168.77.20   20441931     - %s 15338345     - %s     -\n' "$1" "$3" "$4"
}
# pmset -g batt's output, drawing from $1: AC or Battery.
pmset_out() {
  printf "Now drawing from '%s Power'\n -InternalBattery-0 (id=30474339)\t83%%; discharging; 4:12 remaining present: true\n" "$1"
}
# What osascript prints in sample $1 after the cores' ticks for the Wi-Fi
# interface, $2, or none when it is empty, with its signal and noise in dBm,
# $3 and $4, and for the power: the thermal state, $5, and Low Power Mode, $6.
# It goes after mac_sample or host_tool has written the cores' ticks:
#   wifi_power <n> <interface> <rssi> <noise> <thermal> <low power>
wifi_power() {
  { echo @wifi; [ -z "$2" ] || echo "$2 $3 $4"; echo @power; echo "$5 $6"; } >> "$TMP/host/$1/osascript"
}

# The device tree of a Mac with an E core and then a P core.
IOREG_TREE='+-o cpus  <class IOPlatformDevice, id 0x100000266>
  +-o cpu0@0  <class IOPlatformDevice, id 0x10000025d>
  |     "logical-cpu-id" = 0
  |     "cluster-type" = <"E">
  +-o cpu1@100  <class IOPlatformDevice, id 0x100000262>
  |     "cluster-type" = <"P">
  |     "logical-cpu-id" = 1'

# An agent open in sample $1, in the space demo: herdr-core lists the
# terminal t1, labelled with the space, whose shell is the process 77, and ps
# shows the agent, 500, as its child, each with its pid, ppid and RSS in KB.
# With closed as $2, the terminal holds its shell alone. Every sample before
# it is the same unless written again.
host_agent() {
  mkdir -p "$TMP/host/$1"
  printf '%s\n' '{"terminals":[{"address":"t1","agent":"claude","state":"live","labels":{"ocnus.space":"demo"}}]}' \
    > "$TMP/host/$1/hc-ls.json"
  printf '%s\n' '{"address":"t1","pid":77,"state":"live"}' > "$TMP/hc-get-t1.json"
  if [ "${2:-}" = closed ]; then host_tool "$1" ps $'    1     0  20480\n   77     1   4096'
  else host_tool "$1" ps $'    1     0  20480\n   77     1   4096\n  500    77 409600'
  fi
  [ "$1" != 1 ] || cp "$TMP/host/1/hc-ls.json" "$TMP/hc-ls.json"
}
# No agent open in sample $1: herdr-core lists no terminal of a space.
host_no_agent() {
  mkdir -p "$TMP/host/$1"
  echo '{"terminals":[]}' > "$TMP/host/$1/hc-ls.json"
  host_tool "$1" ps $'    1     0  20480\n   77     1   4096\n  500    77 409600'
  [ "$1" != 1 ] || cp "$TMP/host/1/hc-ls.json" "$TMP/hc-ls.json"
}
# A terminal open in sample $1, in the space demo, labelled as `task new` and
# `task start` label an agent's: herdr-core lists the terminal $2, labelled
# with the space, the card $3 and the tab $4, and `hc get` gives it those
# labels and its shell, the first of its processes. Each process, as
# "pid ppid rss", goes on the sample's ps after those already there, and the
# terminal on its list after those already there, so a sample can hold
# several. With HOST_STATUS set, the terminal has that status on the list,
# as hc ls gives one: working, idle, done, blocked or error. Without it, it
# has none, as one whose agent has reported none. It goes after mac_sample,
# and after work_sample in test/host.sh, which leaves a sample with no
# terminal:
#   [HOST_STATUS=<status>] host_terminal <n> <terminal> <card> <tab> <pid ppid rss>...
host_terminal() {
  local n=$1 t=$2 card=$3 tab=$4 list p pp rss
  shift 4
  mkdir -p "$TMP/host/$n"
  list=$(cat "$TMP/host/$n/hc-ls.json" 2>/dev/null) || list='{"terminals":[]}'
  printf '%s' "$list" | jq -c --arg t "$t" --arg card "$card" --arg tab "$tab" --arg status "${HOST_STATUS:-}" \
    '.terminals += [{address: $t, agent: "claude", state: "live",
      labels: {"ocnus.space": "demo", "ocnus.card": $card, "ocnus.tab": $tab}}
      + (if $status == "" then {} else {status: $status} end)]' > "$TMP/host/$n/hc-ls.json"
  read -r p pp rss <<< "$1"
  jq -nc --arg t "$t" --argjson pid "$p" --arg card "$card" --arg tab "$tab" \
    '{address: $t, pid: $pid, state: "live",
      labels: {"ocnus.space": "demo", "ocnus.card": $card, "ocnus.tab": $tab}}' > "$TMP/hc-get-$t.json"
  for p in "$@"; do
    read -r p pp rss <<< "$p"
    printf '%5s %5s %6s\n' "$p" "$pp" "$rss" >> "$TMP/host/$n/ps"
  done
  [ "$n" != 1 ] || cp "$TMP/host/1/hc-ls.json" "$TMP/hc-ls.json"
}
# The CPU time of the agents' processes that osascript prints in sample $1,
# after the cores' ticks, so it goes after mac_sample or host_tool has
# written those: agent_times <n> <pid> <secs> [<pid> <secs> …].
agent_times() {
  local n=$1
  shift
  { echo @time; while [ "$#" -ge 2 ]; do echo "$1 $2"; shift 2; done; } >> "$TMP/host/$n/osascript"
}
# The pids osascript was given in sample $1, in order of number.
osascript_pids() {
  sed -n "${1}p" "$TMP/osascript-args.log" 2>/dev/null | tr ' ' '\n' | sed '/^$/d' | sort -n | tr '\n' ' ' | sed 's/ $//'
}

# Sample $1 of a Mac with two cores, at the time $2, with an agent open, on
# Wi-Fi and on AC power: every tool answers, and each counter has gone up by
# the same amount since the sample before, 10 seconds earlier.
mac_sample() {
  local n=$1
  host_tool "$n" date "$2"
  host_tool "$n" osascript "$((300 * n)) $((100 * n)) $((600 * n)) 0
$((300 * n)) $((100 * n)) $((600 * n)) 0"
  wifi_power "$n" en0 -60 -90 0 0
  host_tool "$n" vm_stat "$(vm_stat_out 100000 4000 50000 10048 $((10 * n)) $((5 * n)))"
  host_tool "$n" sysctl '1
total = 2048.00M  used = 512.00M  free = 1536.00M  (encrypted)'
  host_tool "$n" ioreg "$(ioreg_out $((1048576 * n)) $((2097152 * n)))"
  host_tool "$n" df "$(df_out 1000000 400000)"
  host_tool "$n" scutil "$(nwi_out en0)"
  host_tool "$n" netstat "$(netstat_out en0 12 $((1048576 * n)) $((524288 * n)))"
  host_tool "$n" nettop ",bytes_out,re-tx,
launchd.1,0,0,
curl.555,$((100000 * n)),$((1000 * n)),"
  host_tool "$n" pmset "$(pmset_out AC)"
  host_agent "$n"
  printf '%s\n' "$IOREG_TREE" > "$TMP/host/ioreg-tree"
}

# The host folder, and its readings.
host_dir() { printf '%s' "$HOME/.config/ocnus/host"; }
host_db() { printf '%s' "$HOME/.config/ocnus/host/readings.db"; }
# A query of the readings.
host_sql() { sqlite3 -init /dev/null -batch "$(host_db)" "$1" 2>&1; }
# One column of the newest reading, as sqlite3 prints it (NULL as nothing).
host_row() { host_sql "select $1 from readings order by at desc limit 1;"; }
host_rows() { host_sql 'select count(*) from readings;'; }
# The calls that started the recorder.
recorder_runs() { hc_calls | grep -- '--name ocnus-host' || true; }

# The marks of an agent's time, as Claude Code's hooks write them with
# cli/host-mark, for the card $1 of the space demo in the phase $2: each mark
# and its time after them, in seconds since 1970, a line each, after those
# already there.
#   host_marks <card> <phase> <mark> <time> [<mark> <time>...]
host_marks() {
  local f=$HOME/.config/ocnus/host/marks/demo/$1.$2
  shift 2
  mkdir -p "${f%/*}"
  while [ "$#" -ge 2 ]; do printf '%s %s\n' "$1" "$2" >> "$f"; shift 2; done
}
# A reading at $1 covering the $7 seconds before it, or 10, on a Mac of 4
# cores, with one agent open, whose share is the card $2, the phase $3 and
# the step $4, or none, at 5% of the cores and 100 MB, and whose split is $5
# seconds on the host and $6 waiting on the model.
#   split_at <at> <card> <phase> <step> <host secs> <model secs> [<secs>]
split_at() {
  host_sql "insert into readings (at, secs, agents, cores) values ($1, ${7:-10}, 1, 4);
    insert into shares (at, card, phase, step, open, cpu, mem_mb) values ($1, '$2', '$3', nullif('$4', ''), 1, 5, 100);
    insert into splits (at, card, phase, step, host_secs, model_secs) values ($1, '$2', '$3', nullif('$4', ''), $5, $6);" >/dev/null
}
# A wait on the model that ended at $1 and took the $2 seconds before it, of
# the agent on the card $3, the phase $4 and the step $5, or ABC-1's build
# step.
#   wait_at <ended> <secs> [<card> <phase> <step>]
wait_at() {
  host_sql "insert into model_waits (card, phase, step, started, ended)
    values ('${3:-ABC-1}', '${4:-build}', '${5:-build}', $1 - $2, $1);" >/dev/null
}

# --- test runs --------------------------------------------------------------

# A stand-in for macOS's /usr/bin/time, which `ocnus tests run` runs the
# test command under: CI runs on Ubuntu, whose time has no -l. It takes
# `time -l -o <file> <command> [<arg>...]`, writes its pid to time-pid and
# its arguments to time-calls.log, runs the command as it is, then writes
# what macOS's `time -l` writes into <file>, with these figures, and exits
# as the command did:
#   stub_time <real secs> <user secs> <sys secs> <peak bytes>
# While $TMP/time-waits is there, it runs the command only once ps has
# printed its process, so that the sampler has seen the run.
stub_time() {
  { printf '#!/usr/bin/env bash\nT=%q\nREAL=%q USER_S=%q SYS_S=%q PEAK=%q\n' "$TMP" "$1" "$2" "$3" "$4"; cat <<'STUB'; } > "$TMP/bin/time"
echo "$$" > "$T/time-pid"
echo "$*" >> "$T/time-calls.log"
out=
while [ "$#" -gt 0 ]; do
  case $1 in
    -l) shift ;;
    -o) out=$2; shift 2 ;;
    *) break ;;
  esac
done
if [ -e "$T/time-waits" ]; then
  n=0
  until [ -e "$T/ps-saw-job" ] || [ "$n" -ge 200 ]; do sleep 0.05; n=$((n + 1)); done
fi
code=0
"$@" || code=$?
printf '%13s real %12s user %12s sys\n%20s  maximum resident set size\n%20s  average shared memory size\n%20s  peak memory footprint\n' \
  "$REAL" "$USER_S" "$SYS_S" "$PEAK" 0 "$PEAK" > "$out"
exit "$code"
STUB
  chmod +x "$TMP/bin/time"
}
# The calls made to the stand-in time.
time_calls() { cat "$TMP/time-calls.log" 2>/dev/null; }

# A test run's row, put straight into the readings, started at $3, which
# took $4 seconds, used $5 seconds of CPU and held $6 MB at most, with $7
# seconds of recording's own CPU, or none, and $8 as the fingerprint of its
# command, or none, as a run from before they were kept:
#   host_test_run <card> <repo> <started> <secs> <cpu secs> <mem MB> [<watch secs>] [<cmd>]
host_test_run() {
  host_sql "insert into test_runs (card, repo, started, ended, secs, cpu_secs, mem_mb, watch_secs, pid, cut, cmd)
    values ('$1', '$2', $3, $3 + $4, $4, $5, $6, ${7:-NULL}, 99999, 0, ${8:-NULL});" >/dev/null
}

# --- a terminal -------------------------------------------------------------

# What runs a command inside the terminal in_terminal makes, with perl:
#   <columns> <rows> <code file> <command> [<arg>...]
# It gives the terminal its size, with stty, and turns its echo off: macOS and
# Linux do not show the same of what a case types. A case ignores Ctrl-C and
# Ctrl-\, as all a test run starts does, and bash cannot undo that for what it
# starts, so perl lets them through to the command, as a terminal a person
# opened does. It ignores them itself, to stay and write how the command
# ended into the code file: its exit code, or 128 and the signal's number
# for one a signal stopped, as a shell gives it.
IN_TERMINAL='my ($cols, $rows, $code, @cmd) = @ARGV;
system("stty", "columns", $cols, "rows", $rows, "-echo") == 0
  or die "in_terminal: stty could not give the terminal its size\n";
$SIG{INT} = $SIG{QUIT} = "IGNORE";
defined(my $pid = fork()) or die "in_terminal: $!\n";
if (!$pid) {
  $SIG{INT} = $SIG{QUIT} = "DEFAULT";
  exec { $cmd[0] } @cmd or do { print STDERR "in_terminal: $cmd[0]: $!\n"; exit 127 };
}
waitpid($pid, 0);
my $status = ($? & 127) ? 128 + ($? & 127) : $? >> 8;
open(my $out, ">", $code) or die "in_terminal: $code: $!\n";
print $out "$status\n";
close($out);
exit($status);'

# in_terminal <columns> <rows> <command> [<arg>...]: run a command in a
# terminal of that size, as a person runs it in one: its stdin, stdout and
# stderr are the terminal, and Ctrl-C reaches it. TERM is xterm-256color
# unless the case gives another, as in `TERM=dumb in_terminal 100 40 "$E"
# help`. What a case pipes into this function is typed into the terminal,
# such as \003 for Ctrl-C. Any other stdin types nothing: a test run gives a
# case /dev/null, and macOS's `script` will not start on a socket, which an
# agent's shell may give a case run by hand. What the terminal was sent is
# left in $TMP/terminal, without the carriage returns a terminal puts before
# each newline, and the function returns as the command exited, or with 125
# when it could not be run. A terminal puts one there, and macOS's now and
# then two, which show as one: it sent two before lines 284 and 349 of
# help, every time, once help had grown to them. A command's own carriage
# return before a newline would go too, and none that a case runs prints one.
#
# While the command runs, $TMP/terminal.raw holds what the terminal has
# passed on so far, carriage returns and all. A case that types Ctrl-C waits
# for what it expects there first: Ctrl-C makes a terminal drop whatever the
# command has printed that has not been passed on yet.
#
# The terminal is the one `script` makes, which macOS and Linux both ship.
# macOS's takes the command as its arguments and Linux's as one string after
# -c, with -e to pass on how it ended, so the command goes in a file that
# both can run. macOS's also shows a ^D when its stdin ends, which is dropped.
in_terminal() {
  local cols=$1 rows=$2 code run
  shift 2
  rm -f "$TMP/terminal" "$TMP/terminal.raw" "$TMP/terminal.code"
  {
    printf '#!/usr/bin/env bash\nexec perl -e %q' "$IN_TERMINAL"
    printf ' %q' "$cols" "$rows" "$TMP/terminal.code" "$@"
    printf '\n'
  } > "$TMP/in-terminal"
  chmod +x "$TMP/in-terminal"
  case $(script --version 2>&1) in
    *util-linux*) run=(script -qec "$(printf '%q' "$TMP/in-terminal")" /dev/null) ;;
    *) run=(script -q /dev/null "$TMP/in-terminal") ;;
  esac
  if [ -p /dev/stdin ]; then TERM=${TERM:-xterm-256color} "${run[@]}" > "$TMP/terminal.raw"
  else TERM=${TERM:-xterm-256color} "${run[@]}" < /dev/null > "$TMP/terminal.raw"
  fi
  LC_ALL=C sed -e $'s/\\^D\b\b//g' -e $'s/\r*$//' "$TMP/terminal.raw" > "$TMP/terminal"
  code=$(cat "$TMP/terminal.code" 2>/dev/null) || code=
  case $code in '' | *[!0-9]*) return 125 ;; esac
  return "$code"
}
