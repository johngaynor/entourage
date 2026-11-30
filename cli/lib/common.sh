# Helpers every part of the CLI uses. Sourced by cli/entourage.

# A git clone updates with `git pull`; an npm install updates through npm.
is_clone() { [ -e "$REPO/.git" ]; }

say() { printf '%s\n' "$*"; }
die() { printf 'entourage: %s\n' "$*" >&2; exit 1; }

# Run from inside a Claude Code session, as an agent runs it, entourage has
# that session's variables, such as CLAUDECODE and CLAUDE_CODE_CHILD_SESSION.
# Any hc command starts herdr-core when it is not running, and herdr-core
# keeps the environment of the command that started it for every terminal it
# runs until it is stopped. A claude that sees CLAUDE_CODE_CHILD_SESSION
# saves no transcript, so `claude --continue` there has nothing to resume.
# So hc and herdr-app run without any variable whose name starts with
# CLAUDE, apart from CLAUDE_CONFIG_DIR, which says where Claude Code's folder
# is for them as it does for entourage. Call it in a subshell: it unsets them
# for the rest of the shell it runs in.
without_claude_session() {
  local name
  for name in $(compgen -e); do
    case $name in
      CLAUDE_CONFIG_DIR) ;;
      CLAUDE*) unset "$name" ;;
    esac
  done
}

herdr_app() {
  if command -v herdr-app >/dev/null 2>&1; then (without_claude_session; exec herdr-app "$@")
  elif [ -x "$BIN_DIR/herdr-app" ]; then (without_claude_session; exec "$BIN_DIR/herdr-app" "$@")
  else return 127
  fi
}

have_herdr() { command -v herdr-app >/dev/null 2>&1 || [ -x "$BIN_DIR/herdr-app" ]; }

# hc is the command for Herdr's terminals; it is installed beside herdr-app.
hc_cmd() {
  if command -v hc >/dev/null 2>&1; then (without_claude_session; exec hc "$@")
  elif [ -x "$BIN_DIR/hc" ]; then (without_claude_session; exec "$BIN_DIR/hc" "$@")
  else return 127
  fi
}

have_hc() { command -v hc >/dev/null 2>&1 || [ -x "$BIN_DIR/hc" ]; }

# herdr-core runs every terminal, an agent's among them, whether or not the
# Herdr app's window is open, so starting an agent needs it and not the
# window. Make sure it is running, starting it when it is not, or stop before
# anything is made or started. herdr-app and hc both come with Herdr, so
# either one missing is Herdr not installed.
core_ready() {
  local started status
  { have_herdr && have_hc; } || die "Herdr is not installed. Install it, then run this again:
  $HERDR_INSTALL"
  hc_cmd server status --json >/dev/null 2>&1 && return 0
  started=$(hc_cmd server start 2>&1) || true
  if status=$(hc_cmd server status --json 2>&1); then
    say "Started herdr-core"
    return 0
  fi
  # What hc said: why it did not start, or else why it does not answer.
  started=$(printf '%s' "${started:-$status}" | tr -s '\n' ' ')
  started=${started% }
  die "herdr-core is not running, and it did not start${started:+: $started}. Start it with: hc server start, then run this again."
}

# A new id in the form Herdr gives its own: sp for a space or tb for a tab,
# then 32 hex digits. The Herdr app makes a new space or tab of an id it does
# not know.
new_herdr_id() {
  local hex
  hex=$(LC_ALL=C od -A n -t x1 -N 16 /dev/urandom | LC_ALL=C tr -d ' \n')
  [ "${#hex}" = 32 ] || die "could not read /dev/urandom to make an id for Herdr"
  printf '%s%s\n' "$1" "$hex"
}

# Print a string quoted for a shell to read back as one word: it's -> 'it'\''s'.
# LC_ALL=C: sed must not give up on a name that is not valid text in this locale.
sh_quote() { printf "'%s'" "$(printf '%s' "$1" | LC_ALL=C sed "s/'/'\\\\''/g")"; }

# Herdr answers `status` with the layout it shows only while its window is open.
herdr_running() { herdr_app status 2>/dev/null | grep -q '"layout"'; }

# Only that Herdr is installed: install and update link what they can before
# its first run, and space open asks the app itself whether it is open.
require_herdr() {
  have_herdr || die "Herdr is not installed. Install it, then run this again:
  $HERDR_INSTALL"
}

# Herdr makes its folder on its first start, so until it has been opened once
# there is nowhere to link the mods and layouts.
herdr_opened() { [ -d "$APP_HOME" ]; }

# What install and update say, once, before Herdr's first run.
HERDR_WAITS='mods and layouts: Herdr has not been opened yet. Open it once, then run: entourage update'

# Print a string as the inside of a JSON string. Most strings have nothing to
# escape and are printed as they are, with no program started. For the rest,
# sed and awk do the work so that the result does not depend on the bash
# version's quoting rules.
json_str() {
  case $1 in
    *[\\\"[:cntrl:]]*) ;;
    *) printf '%s' "$1"; return ;;
  esac
  printf '%s' "$1" | tr '\t\r' '  ' |
    sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' |
    awk 'BEGIN { ORS = "" } NR > 1 { print "\\n" } { print }'
}
