# Tests for the banner the CLI opens with (cli/lib/banner.sh): which commands
# show it, what a terminal of each size gets, NO_COLOR and a dumb terminal,
# piped output, Ctrl-C while it moves, and an npm install. A case runs
# ocnus in a terminal with in_terminal, unless it says piped. Sourced by
# test/run.sh.

# The byte that every code for a colour, the cursor or a movement starts with.
ESC=$'\033'

# The OCNUS letters with no colour: six lines, 44 columns wide.
LETTERS=' ██████╗  ██████╗███╗   ██╗██╗   ██╗███████╗
██╔═══██╗██╔════╝████╗  ██║██║   ██║██╔════╝
██║   ██║██║     ██╔██╗ ██║██║   ██║███████╗
██║   ██║██║     ██║╚██╗██║██║   ██║╚════██║
╚██████╔╝╚██████╗██║ ╚████║╚██████╔╝███████║
 ╚═════╝  ╚═════╝╚═╝  ╚═══╝ ╚═════╝ ╚══════╝'

# The first line of help, and of the usage an unknown command gets.
HELP_FIRST='ocnus: set up and maintain this machine from the ocnus repo'
# The first line install prints, on a machine where Herdr has been opened.
install_first() {
  printf 'Linking mods and layouts into %s, skills into %s, and agent profiles into %s' "$APP" "$SK" "$AG"
}

# What is on stdin, without its codes for a colour.
no_colour() { LC_ALL=C sed "s/$ESC\\[[0-9;]*m//g"; }

# The first lines of the file $1, three unless $2 says how many, with each
# escape written out, for a failure to show.
shown() { head -n "${2:-3}" "$1" | LC_ALL=C sed "s/$ESC/\\\\033/g"; }

# Whether the file $1 starts with all of the file $2.
starts_with() {
  local n
  n=$(wc -c < "$2" | tr -d ' ')
  [ "$n" -gt 0 ] && cmp -s "$2" <(head -c "$n" "$1")
}

# What the banner's own functions hold, as the CLI prints them, for a case to
# set a terminal's output against:
#   $TMP/art     the still banner
#   $TMP/frame1  its first frame
#   $TMP/moving  what follows the still banner where the banner moves: the
#                code that hides the cursor, every frame in order, and the
#                code that shows the cursor again
#   $TMP/banner  the still banner and what follows it there
banner_parts() {
  (
    # shellcheck source=/dev/null
    . "$REPO/cli/lib/banner.sh" || exit 1
    banner_art | while IFS= read -r line; do printf '%b\n' "$line"; done > "$TMP/art"
    banner_frames | sed -n 1p | while IFS= read -r line; do printf '%b' "${line#* }"; done > "$TMP/frame1"
    {
      printf '\033[?25l'
      banner_frames | while IFS= read -r line; do printf '%b' "${line#* }"; done
      printf '\033[?25h'
    } > "$TMP/moving"
    cat "$TMP/art" "$TMP/moving" > "$TMP/banner"
  ) || fail "could not read the banner from cli/lib/banner.sh"
}

# The terminal's output has to open with the whole banner where it moves: the
# still banner, then its frames, once, with the cursor hidden. $1 says which
# run it was. What follows the banner is left in $TMP/rest.
opens_with_the_banner() {
  : > "$TMP/rest"
  if starts_with "$TMP/terminal" "$TMP/banner"; then
    tail -c "+$(($(wc -c < "$TMP/banner" | tr -d ' ') + 1))" "$TMP/terminal" > "$TMP/rest"
  else
    fail "$1 did not open with the banner and its frames: $(shown "$TMP/terminal")"
  fi
}

# The terminal's output has to open with the six lines of the OCNUS letters,
# in the colour the banner gives them, or with plain as $2 in no colour at
# all. $1 says which run it was. What follows the letters is left in
# $TMP/rest.
opens_with_the_letters() {
  local what=$1 plain=${2:-} i=0 line
  head -n 6 "$TMP/terminal" > "$TMP/top"
  tail -n +7 "$TMP/terminal" > "$TMP/rest"
  [ "$(no_colour < "$TMP/top")" = "$LETTERS" ] ||
    { fail "$what did not open with the OCNUS letters: $(shown "$TMP/terminal" 7)"; return; }
  if [ -n "$plain" ]; then
    ! grep -q "$ESC" "$TMP/top" || fail "$what gave the letters a colour: $(shown "$TMP/top" 6)"
    return
  fi
  # Each line is the banner's own, down to where its drawing starts, and
  # ends with the code that puts the colour back.
  while IFS= read -r line; do
    i=$((i + 1))
    case $line in
      *"$ESC[38;5;"*"$ESC[0m") ;;
      *) fail "$what: line $i of the letters has no colour, or does not end by putting the colour back: $(shown "$TMP/top" 6)" ;;
    esac
    line=${line%"$ESC[0m"}
    case $(sed -n "${i}p" "$TMP/art") in
      "$line"*) ;;
      *) fail "$what: line $i of the letters is not how the banner starts its own line $i: $(shown "$TMP/top" 6)" ;;
    esac
  done < "$TMP/top"
}

# After the letters, the terminal's output has to go on with what the file
# $2 holds and nothing else, with no code but a colour's, so none for the
# cursor, and nothing may have paused. $1 says which run it was.
nothing_moved_after_the_letters() {
  cmp -s "$TMP/rest" "$2" ||
    fail "$1 did not go on, after the letters, with what it prints piped: $(shown "$TMP/rest")"
  no_colour < "$TMP/terminal" > "$TMP/plain"
  ! grep -q "$ESC" "$TMP/plain" || fail "$1 printed a code that is not a colour's, such as one for the cursor"
  [ ! -e "$TMP/sleep-calls.log" ] || fail "$1 paused, as the banner does where it moves: $(sleeps)"
}

# --- the whole banner -------------------------------------------------------

# In a terminal that can show the whole banner, 79 columns by 24 rows,
# install, ocnus with no command and help, under each of its names, open
# with it, above their own first line. The banner is 23 lines, and its first
# six hold the OCNUS letters with the drawing beside them.
the_banner_tops_install_and_help() {
  local args first line i=0
  stub_sleep
  banner_parts
  [ "$(grep -c '' "$TMP/art")" = 23 ] || fail "the banner is $(grep -c '' "$TMP/art") lines, not 23"
  while IFS= read -r line; do
    i=$((i + 1))
    case $(sed -n "${i}p" "$TMP/art" | no_colour) in
      "$line"*[![:space:]]) ;;
      *) fail "line $i of the banner does not hold the OCNUS letters with the drawing beside them" ;;
    esac
  done <<< "$LETTERS"
  for args in install '' help -h --help; do
    first=$HELP_FIRST
    [ "$args" != install ] || first=$(install_first)
    # shellcheck disable=SC2086
    in_terminal 79 24 "$E" $args || fail "\`ocnus $args\` exited $? in a terminal"
    opens_with_the_banner "\`ocnus $args\`"
    [ "$(head -n 1 "$TMP/rest")" = "$first" ] ||
      fail "\`ocnus $args\` did not go on, below the banner, with its own first line: $(shown "$TMP/rest" 1)"
  done
}

# There the banner moves once, for about three seconds: after the still
# banner the cursor is hidden, the 29 frames are printed in order, with a
# pause after each but the last, and the cursor is shown again. Then comes
# what the command prints piped, and nothing else.
the_banner_moves_once_then_the_command_goes_on() {
  local frames n ms
  stub_sleep
  banner_parts
  # shellcheck source=/dev/null
  frames=$( (. "$REPO/cli/lib/banner.sh" && banner_frames) | grep -c '')
  [ "$frames" = 29 ] || fail "the banner has $frames frames, not 29"
  "$E" help > "$TMP/piped" || fail "help exited non-zero piped"
  in_terminal 79 24 "$E" help || fail "help exited $? in a terminal"
  cat "$TMP/banner" "$TMP/piped" > "$TMP/want"
  cmp -s "$TMP/terminal" "$TMP/want" ||
    fail "help did not print the banner, its frames between the codes that hide and show the cursor, then what it prints piped: $(cmp "$TMP/terminal" "$TMP/want" 2>&1)"
  n=$(grep -c '' "$TMP/sleep-calls.log" 2>/dev/null) || true
  [ "$n" = 28 ] || fail "the banner paused ${n:-0} times, not 28, once after each frame but the last: $(sleeps)"
  ms=$(awk '{ s += $1 } END { printf "%d", s * 1000 + 0.5 }' "$TMP/sleep-calls.log" 2>/dev/null) || ms=
  [ "${ms:-0}" -ge 2500 ] && [ "${ms:-0}" -le 3500 ] ||
    fail "the banner's pauses add up to ${ms:-0} ms, not about three seconds: $(sleeps)"
}

# With NO_COLOR set, there, the banner is still and has no colour: the output
# holds no escape code at all, the command's own output follows the banner,
# and nothing pauses.
no_color_gets_the_still_banner_without_colour() {
  stub_sleep
  banner_parts
  "$E" help > "$TMP/piped" || fail "help exited non-zero piped"
  NO_COLOR=1 in_terminal 79 24 "$E" help || fail "help exited $? in a terminal with NO_COLOR set"
  ! grep -q "$ESC" "$TMP/terminal" || fail "help printed an escape code with NO_COLOR set: $(shown "$TMP/terminal")"
  { no_colour < "$TMP/art"; cat "$TMP/piped"; } > "$TMP/want"
  cmp -s "$TMP/terminal" "$TMP/want" ||
    fail "help did not print the banner without its colours, then what it prints piped, with NO_COLOR set: $(cmp "$TMP/terminal" "$TMP/want" 2>&1)"
  [ ! -e "$TMP/sleep-calls.log" ] || fail "the banner moved with NO_COLOR set: it paused $(sleeps)"
}

# --- the letters alone ------------------------------------------------------

# A terminal that cannot show the whole banner, but is at least 44 columns
# wide, gets the OCNUS letters alone, six lines above the command's output,
# and nothing moves: one a column too narrow, one a row too short, and the
# smallest that takes the letters. The letters are in the banner's colour.
# They have none where TERM is dumb, which gets the letters however large the
# terminal is, and none with NO_COLOR set.
a_smaller_terminal_gets_the_letters_alone() {
  local size
  stub_sleep
  banner_parts
  "$E" help > "$TMP/piped" || fail "help exited non-zero piped"
  for size in '78 24' '79 23' '44 10'; do
    # shellcheck disable=SC2086
    in_terminal $size "$E" help || fail "help exited $? in a terminal of $size"
    opens_with_the_letters "help in a terminal of $size"
    nothing_moved_after_the_letters "help in a terminal of $size" "$TMP/piped"
  done
  TERM=dumb in_terminal 100 40 "$E" help || fail "help exited $? in a dumb terminal"
  opens_with_the_letters "help in a dumb terminal" plain
  nothing_moved_after_the_letters "help in a dumb terminal" "$TMP/piped"
  ! grep -q "$ESC" "$TMP/terminal" || fail "help printed an escape code in a dumb terminal"
  NO_COLOR=1 in_terminal 78 24 "$E" help || fail "help exited $? in a terminal of 78 24 with NO_COLOR set"
  opens_with_the_letters "help with NO_COLOR set" plain
  nothing_moved_after_the_letters "help with NO_COLOR set" "$TMP/piped"
  ! grep -q "$ESC" "$TMP/terminal" || fail "help printed an escape code with NO_COLOR set"
  # install opens with them too, above its own first line.
  in_terminal 78 24 "$E" install || fail "install exited $? in a terminal of 78 24"
  opens_with_the_letters "install in a terminal of 78 24"
  [ "$(head -n 1 "$TMP/rest")" = "$(install_first)" ] ||
    fail "install did not go on, below the letters, with its own first line: $(shown "$TMP/rest" 1)"
  [ ! -e "$TMP/sleep-calls.log" ] || fail "install paused in a terminal of 78 24: $(sleeps)"
}

# --- no banner --------------------------------------------------------------

# Piped or sent to a file, install and help print what they always have: no
# escape code, and their own first line first. So do they in a terminal
# narrower than 44 columns, where help prints exactly what a pipe gets.
piped_or_too_narrow_shows_no_banner() {
  local out
  stub_sleep
  out=$("$E" help) || fail "help exited non-zero piped"
  case $out in "$HELP_FIRST"$'\n'*) ;; *) fail "help, piped, did not start with its own first line: ${out%%$'\n'*}" ;; esac
  case $out in *"$ESC"*) fail "help, piped, printed an escape code" ;; esac
  "$E" help > "$TMP/piped" || fail "help exited non-zero sent to a file"
  [ "$(cat "$TMP/piped")" = "$out" ] || fail "help, sent to a file, did not print what it prints piped"
  in_terminal 43 40 "$E" help || fail "help exited $? in a terminal of 43 columns"
  cmp -s "$TMP/terminal" "$TMP/piped" ||
    fail "help, in a terminal of 43 columns, did not print exactly what it prints piped: $(shown "$TMP/terminal")"
  in_terminal 43 40 "$E" install || fail "install exited $? in a terminal of 43 columns"
  [ "$(head -n 1 "$TMP/terminal")" = "$(install_first)" ] ||
    fail "install, in a terminal of 43 columns, did not start with its own first line: $(shown "$TMP/terminal" 1)"
  ! grep -q "$ESC" "$TMP/terminal" || fail "install, in a terminal of 43 columns, printed an escape code"
  out=$("$E" install) || fail "install exited non-zero piped"
  [ "${out%%$'\n'*}" = "$(install_first)" ] || fail "install, piped, did not start with its own first line: ${out%%$'\n'*}"
  case $out in *"$ESC"*) fail "install, piped, printed an escape code" ;; esac
  "$E" install > "$TMP/file" || fail "install exited non-zero sent to a file"
  [ "$(head -n 1 "$TMP/file")" = "$(install_first)" ] ||
    fail "install, sent to a file, did not start with its own first line: $(shown "$TMP/file" 1)"
  ! grep -q "$ESC" "$TMP/file" || fail "install, sent to a file, printed an escape code"
  [ ! -e "$TMP/sleep-calls.log" ] || fail "something paused, as the banner does where it moves: $(sleeps)"
}

# Every other command prints, in a terminal that could show the whole banner,
# exactly what it prints piped, its own first line first, with no escape
# code, and exits as it does piped. The usage an unknown command gets is one
# of them, and that command still exits 2.
other_commands_show_no_banner() {
  local args first code got
  stub_sleep
  stub_core
  "$E" install >/dev/null || fail "install exited non-zero"
  "$E" space new demo >/dev/null || fail "space new exited non-zero"
  for args in status 'update --no-pull' 'space ls' nonsense; do
    case $args in
      status) first="Repo:  $REPO" ;;
      update*) first=$(install_first) ;;
      space*) first=demo ;;
      *) first=$HELP_FIRST ;;
    esac
    # shellcheck disable=SC2086
    "$E" $args > "$TMP/piped" 2>&1 && code=0 || code=$?
    # shellcheck disable=SC2086
    in_terminal 100 40 "$E" $args && got=0 || got=$?
    [ "$got" = "$code" ] || fail "\`ocnus $args\` exited $got in a terminal, and $code piped"
    [ "$(head -n 1 "$TMP/terminal")" = "$first" ] ||
      fail "\`ocnus $args\` did not start with its own first line in a terminal: $(shown "$TMP/terminal" 1)"
    ! grep -q "$ESC" "$TMP/terminal" || fail "\`ocnus $args\` printed an escape code in a terminal"
    cmp -s "$TMP/terminal" "$TMP/piped" ||
      fail "\`ocnus $args\` did not print in a terminal exactly what it prints piped: $(diff "$TMP/piped" "$TMP/terminal" | head -n 6)"
  done
  [ "$code" = 2 ] || fail "an unknown command exited $code, not 2"
  [ ! -e "$TMP/sleep-calls.log" ] || fail "a command that shows no banner paused: $(sleeps)"
}

# --- Ctrl-C -----------------------------------------------------------------

# A stand-in for `sleep` whose first call notes that it has begun, in
# $TMP/sleep-began, and then really sleeps, for thirty seconds whatever it
# was asked for, so that a case can type Ctrl-C while the banner waits
# between two frames. It logs the seconds each call was given, as
# stub_sleep's does, and every later call returns at once.
stub_sleep_holds_the_first() {
  { printf '#!/usr/bin/env bash\nT=%q\n' "$TMP"; cat <<'EOF'; } > "$TMP/bin/sleep"
echo "$*" >> "$T/sleep-calls.log"
[ ! -e "$T/sleep-began" ] || exit 0
: > "$T/sleep-began"
PATH=/usr/bin:/bin exec sleep 30
EOF
  chmod +x "$TMP/bin/sleep"
}

# How many bytes the files named hold between them, not counting carriage
# returns, which a terminal puts before each newline it passes on. A file
# that is not there yet holds none.
bytes_in() { cat "$@" 2>/dev/null | LC_ALL=C tr -d '\r' | wc -c | tr -d ' '; }

# Ctrl-C while the banner moves stops ocnus before the command runs, as
# Ctrl-C stops any command, with 130, and leaves the terminal usable. Typed
# during install's banner, in its first pause, the terminal is sent the still
# banner, the code that hides the cursor and the first frame, whole, and then
# the codes that put the colour back and show the cursor, and a newline, so
# that the prompt comes back below the banner. Nothing was linked: the
# machine is as it was, and nothing was asked of Herdr or launchd.
ctrl_c_stops_ocnus_and_leaves_the_terminal_usable() {
  local before code printed n=0
  stub_sleep_holds_the_first
  banner_parts
  before=$(machine_snapshot)
  # Ctrl-C is typed once the banner waits in its first pause and the terminal
  # has passed on all it printed before it: the still banner, the six bytes
  # that hide the cursor and the first frame. Typed sooner, the terminal would
  # drop what it had not passed on yet (in_terminal), as a real one does.
  printed=$(($(bytes_in "$TMP/art" "$TMP/frame1") + 6))
  {
    until { [ -e "$TMP/sleep-began" ] && [ "$(bytes_in "$TMP/terminal.raw")" -ge "$printed" ]; } ||
      [ "$n" -ge 100 ]; do
      /bin/sleep 0.1
      n=$((n + 1))
    done
    printf '\003'
  } | in_terminal 79 24 "$E" install
  code=${PIPESTATUS[1]}
  [ -e "$TMP/sleep-began" ] || fail "the banner never paused, so Ctrl-C was typed after it"
  [ "$code" = 130 ] || fail "ocnus exited $code, not 130 as a command that Ctrl-C stopped does"
  { cat "$TMP/art"; printf '\033[?25l'; cat "$TMP/frame1"; printf '\033[0m\033[?25h\n'; } > "$TMP/want"
  cmp -s "$TMP/terminal" "$TMP/want" ||
    fail "the terminal was not sent the banner, its first frame whole, then the codes that put the colour back and show the cursor, and a newline: $(cmp "$TMP/terminal" "$TMP/want" 2>&1)"
  [ "$(sleeps)" = 0.110 ] || fail "the banner went on after Ctrl-C: it paused $(sleeps)"
  [ "$(machine_snapshot)" = "$before" ] ||
    fail "install ran after Ctrl-C: $(diff <(printf '%s\n' "$before") <(machine_snapshot))"
  [ ! -s "$TMP/herdr-calls.log" ] || fail "install asked Herdr after Ctrl-C: $(cat "$TMP/herdr-calls.log")"
  [ -z "$(launchctl_calls)" ] || fail "install asked launchd after Ctrl-C: $(launchctl_calls)"
}

# --- an npm install ---------------------------------------------------------

# A machine that installed ocnus through npm gets the banner and the letters
# as a clone does. The case's copy with no .git stands in for one, as in
# test/install.sh. The package npm publishes holds the banner: its files
# cover cli/lib/, where banner.sh is.
an_npm_install_shows_the_banner_too() {
  stub_sleep
  rmdir "$REPO/.git"
  banner_parts
  in_terminal 79 24 "$E" install || fail "install exited $? in a terminal"
  opens_with_the_banner "install from an npm install"
  [ "$(head -n 1 "$TMP/rest")" = "$(install_first)" ] ||
    fail "install from an npm install did not go on, below the banner, with its own first line: $(shown "$TMP/rest" 1)"
  [ ! -e "$HOME/.local/bin/ocnus" ] || fail "the case's copy was not an npm install: it linked itself onto PATH"
  in_terminal 79 24 "$E" help || fail "help exited $? in a terminal"
  opens_with_the_banner "help from an npm install"
  [ "$(head -n 1 "$TMP/rest")" = "$HELP_FIRST" ] ||
    fail "help from an npm install did not go on, below the banner, with its own first line: $(shown "$TMP/rest" 1)"
  rm -f "$TMP/sleep-calls.log"
  "$E" help > "$TMP/piped" || fail "help exited non-zero piped"
  in_terminal 44 10 "$E" help || fail "help exited $? in a terminal of 44 10"
  opens_with_the_letters "help from an npm install in a terminal of 44 10"
  nothing_moved_after_the_letters "help from an npm install in a terminal of 44 10" "$TMP/piped"
  jq -e '.files | index("cli/lib/") != null' "$ROOT/package.json" >/dev/null 2>&1 ||
    fail "the files in package.json do not cover cli/lib/, where banner.sh is"
  [ -f "$ROOT/cli/lib/banner.sh" ] || fail "there is no cli/lib/banner.sh for npm to publish"
}

CASES="the_banner_tops_install_and_help the_banner_moves_once_then_the_command_goes_on
no_color_gets_the_still_banner_without_colour a_smaller_terminal_gets_the_letters_alone
piped_or_too_narrow_shows_no_banner other_commands_show_no_banner
ctrl_c_stops_ocnus_and_leaves_the_terminal_usable an_npm_install_shows_the_banner_too"
