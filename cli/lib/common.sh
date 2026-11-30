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

# --- entourage's env file ---------------------------------------------------
#
# The keys the human saves, Linear's with `linear key` and Anthropic's with
# `billing key`, are lines of entourage's env file, $ENV_FILE. These are the
# rules both commands save a key by.

# Print the top folder of the git repo a folder is in, through any links on
# the way, or fail when it is in none. A folder not made yet is looked for
# from the nearest folder above it that is, where mkdir -p would make it.
#   git_repo_around <folder>
git_repo_around() {
  local dir=$1
  while [ ! -d "$dir" ]; do dir=$(dirname "$dir"); done
  dir=$(cd -P "$dir" 2>/dev/null && pwd) || return 1
  while [ ! -e "$dir/.git" ]; do
    [ "$dir" != / ] || return 1
    dir=$(dirname "$dir")
  done
  printf '%s\n' "$dir"
}

# Stop before a key is asked for when the env file is not one entourage may
# write a key into, so that nobody pastes one for nothing. $1 is the name of
# the key's line, which the message tells the human to add by hand.
#   env_file_writable <name>
env_file_writable() {
  local name=$1 repo
  # A linked env file is often kept in a dotfiles repo. Replacing the link
  # would cut it loose, and writing through it would put the key in that
  # repo, so it is left alone, as trust.sh leaves a linked Claude Code file.
  # (Anything else there that is not a file has stopped cli/entourage already.)
  [ ! -L "$ENV_FILE" ] ||
    die "$ENV_FILE is a link, so entourage left it alone and saved no key. Add the line $name=<your key> to the file it links to yourself, or put a plain file in its place and run this again."
  # The same goes for a plain file in a git repo, where the key could be
  # committed and pushed. GNU Stow, for one, links a whole folder into a
  # dotfiles repo when it can, so entourage's folder may lead into one.
  if repo=$(git_repo_around "$ENT_HOME"); then
    die "$ENT_HOME is in the git repo at $repo, where a saved key could be committed and pushed, so entourage saved no key. Add the line $name=<your key> to $ENV_FILE yourself if that repo ignores the file, or move $ENT_HOME out of the repo and run this again."
  fi
}

# Read a secret into SECRET: asked for without echo when stdin is a
# terminal, with the prompt $1 on stderr, or else read as the first line of
# stdin. Spaces and a line ending around it, which a pasted key often brings,
# are taken off. It is never an argument, so that it stays out of the
# shell's history and out of ps.
#   read_secret <prompt>
SECRET=''
read_secret() {
  local tty_was
  SECRET=''
  if [ -t 0 ]; then
    printf '%s' "$1" >&2
    # read -s turns the terminal's echo off, and Ctrl-C at the prompt would
    # leave it off. Put the terminal back as it was, then stop as Ctrl-C would
    # have, so that whatever ran this sees it end the same way.
    tty_was=$(stty -g 2>/dev/null) || tty_was=
    trap 'stty "$tty_was" 2>/dev/null || stty echo 2>/dev/null; printf "\n" >&2; trap - INT; kill -INT $$' INT
    IFS= read -rs SECRET || true
    trap - INT
    printf '\n' >&2
  else
    IFS= read -r SECRET || true
  fi
  SECRET=${SECRET%$'\r'}
  SECRET=${SECRET#"${SECRET%%[![:space:]]*}"}
  SECRET=${SECRET%"${SECRET##*[![:space:]]}"}
}

# Write the line <name>=<value> into the env file, in place of every line
# the loader in cli/entourage would read as that name, one that starts with
# the mark some editors put at the start of a file included. The file is the
# human's too: every other line of it is kept. It is written beside itself
# and moved into place whole, so a run cut short leaves the old file or the
# new one, never half of one, and it is made for its owner's eyes only.
# Fails, leaving the file as it was, when it cannot be written.
#   env_file_put <name> <value>
env_file_put() {
  local name=$1 value=$2 tmp
  local line=$'^(\357\273\277)?[[:space:]]*(export[[:space:]]+)?'"$name"'[[:space:]]*='
  mkdir -p "$ENT_HOME" 2>/dev/null || return 1
  tmp=$ENV_FILE.entourage.$$
  # grep -a: a file with a NUL or another odd byte in it is still text here.
  # Without it grep calls the file binary and prints a note in place of its
  # lines. LC_ALL=C: macOS grep in a UTF-8 locale does not match that mark
  # in such a file, so its old line would be kept. grep exits 1 when no line
  # is left, which is fine; 2 is an error, and must not leave a file with
  # only the new line in it.
  if (umask 077
      {
        if [ -f "$ENV_FILE" ]; then
          LC_ALL=C grep -a -v -E "$line" "$ENV_FILE"
          [ "$?" -le 1 ]
        fi &&
        printf '%s=%s\n' "$name" "$value"
      } > "$tmp") 2>/dev/null && mv -f "$tmp" "$ENV_FILE" 2>/dev/null; then
    chmod 600 "$ENV_FILE" 2>/dev/null || true
    return 0
  fi
  rm -f "$tmp" 2>/dev/null || true
  return 1
}
