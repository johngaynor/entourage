# How the runs of entourage's own tests on this machine use its processors.
# Sourced by cli/entourage.

# `npm test`, which is test/run.sh, runs its cases side by side, and test
# runs going at the same time share the machine's processors between them.
# That is share, and it is the default. With queue, the runs go one at a
# time instead: a run that starts while another is going waits its turn, in
# the order the runs started, and then has every processor. The choice is
# "tests" in the settings file (settings.sh), "share" or "queue", and share
# when the file leaves it out. test/run.sh reads it with jq each time a run
# starts, so every run that starts after a change follows it.

# What `entourage tests` takes after it.
TAKES_TESTS='share or queue, or nothing to say which is set'

# entourage tests [share|queue]: say how test runs use the processors, or set
# it. share and queue write "tests" into the settings file as archive_set
# writes "archive": everything is checked before the file is touched, and the
# new file is checked before it takes the old one's place, so a refusal or a
# failure leaves the file as it was.
cmd_tests() {
  case $# in
    0) tests_show ;;
    1)
      case $1 in
        share | queue) tests_set "$1" ;;
        *) die "'$1' is not share or queue. entourage tests takes $TAKES_TESTS." ;;
      esac
      ;;
    *) die "usage: entourage tests [share|queue]: it takes $TAKES_TESTS" ;;
  esac
}

# Say which is set.
tests_show() {
  need_jq
  settings_check
  if [ "$SET_TESTS" = queue ]; then
    say "Test runs go one at a time: a run that starts while another is going waits its turn, in the order the runs started, then has every processor."
    say "Have them share the processors with: entourage tests share"
  else
    say "Test runs share the processors: runs going at the same time run one case per processor between them."
    say "Have them go one at a time with: entourage tests queue"
  fi
}

# Write "tests": "share" or "queue" into the settings file. With no file yet,
# the new one starts from the defaults, so that it names every profile.
tests_set() {
  local want=$1 tmp ok=0
  need_jq
  settings_check
  mkdir -p "${SETTINGS%/*}"
  tmp=$SETTINGS.entourage.$$
  if { if [ -e "$SETTINGS" ]; then cat "$SETTINGS"; else settings_default; fi; } |
      jq --arg v "$want" '.tests = $v' > "$tmp" 2>/dev/null &&
    [ "$(SETTINGS=$tmp; settings_load && printf '%s' "$SET_TESTS")" = "$want" ] &&
    mv -f "$tmp" "$SETTINGS"; then
    ok=1
  fi
  rm -f "$tmp"
  [ "$ok" = 1 ] || die "could not change $SETTINGS, so it is as it was."
  settings_check
  if [ "$want" = queue ]; then
    say "Test runs go one at a time now. The next one to start while another is going waits its turn."
  else
    say "Test runs share the processors now. The next one to start runs beside any that are going."
  fi
}
