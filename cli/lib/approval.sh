# Whether breakdown asks the human to approve a card, or approves it by
# itself. Sourced by cli/entourage.

# Breakdown, the last step of the write-up phase, ends with the card
# approved (skills/sdlc-breakdown). With the breakdown approval on, it asks
# the human and waits for the answer. That is the default. With it off, it
# approves a card it has no doubt about by itself and runs `task start`, as
# for an approval to start now, without asking; a card it has a doubt about,
# such as one it thinks too big, still waits for the human. The choice is
# "approval": {"breakdown": true|false} in the settings file (settings.sh),
# an object so that a later approval gets a key beside it, and on when the
# file leaves it out. sdlc-breakdown reads it with `entourage approval
# --json` when it gets to the approval, so a change reaches every card whose
# breakdown has not got there yet.

# What `entourage approval` takes after it.
TAKES_APPROVAL='--breakdown on or --breakdown off, or nothing to say whether the breakdown approval is on (--json for programs)'

# entourage approval [--json | --breakdown on|off]: say whether the
# breakdown approval is on, or turn it on or off. --json prints it as one
# line for programs, with the file it is kept in. --breakdown on and off
# write "approval" into the settings file as archive_set writes "archive":
# everything is checked before the file is touched, and the new file is
# checked before it takes the old one's place, so a refusal or a failure
# leaves the file as it was.
cmd_approval() {
  local usage="usage: entourage approval [--json | --breakdown on|off]: it takes $TAKES_APPROVAL"
  case $# in
    0) approval_show plain ;;
    1)
      case $1 in
        --json) approval_show json ;;
        --breakdown) die "$usage" ;;
        *) die "'$1' is not something entourage approval takes. It takes $TAKES_APPROVAL." ;;
      esac
      ;;
    2)
      case $1 in
        --breakdown)
          case $2 in
            on) approval_set true ;;
            off) approval_set false ;;
            *) die "'$2' is not on or off. entourage approval takes $TAKES_APPROVAL." ;;
          esac
          ;;
        --json) die "$usage" ;;
        --*) die "'$1' is not an approval: breakdown is the only one. entourage approval takes $TAKES_APPROVAL." ;;
        *) die "$usage" ;;
      esac
      ;;
    *) die "$usage" ;;
  esac
}

# Say whether the breakdown approval is on: plain, for a person, or json,
# for programs, as {"file":…,"approval":{"breakdown":true}}.
approval_show() {
  need_jq
  settings_check
  if [ "$1" = json ]; then
    printf '{"file":"%s","approval":{"breakdown":%s}}\n' "$(json_str "$SETTINGS")" "$SET_APPROVAL_BREAKDOWN"
  elif [ "$SET_APPROVAL_BREAKDOWN" = true ]; then
    say "The breakdown approval is on: breakdown asks you to approve each card, and waits for your answer."
    say "Turn it off with: entourage approval --breakdown off"
  else
    say "The breakdown approval is off: breakdown approves a card it has no doubt about by itself, and starts its build phase, without asking. A card it has a doubt about, such as one it thinks too big, still waits for you."
    say "Turn it on with: entourage approval --breakdown on"
  fi
}

# Write "approval": {"breakdown": true or false} into the settings file,
# leaving the rest of it as it is. With no file yet, the new one starts from
# the defaults, so that it names every profile.
approval_set() {
  local want=$1 tmp ok=0
  need_jq
  settings_check
  mkdir -p "${SETTINGS%/*}"
  tmp=$SETTINGS.entourage.$$
  if { if [ -e "$SETTINGS" ]; then cat "$SETTINGS"; else settings_default; fi; } |
      jq --argjson on "$want" '.approval.breakdown = $on' > "$tmp" 2>/dev/null &&
    [ "$(SETTINGS=$tmp; settings_load && printf '%s' "$SET_APPROVAL_BREAKDOWN")" = "$want" ] &&
    mv -f "$tmp" "$SETTINGS"; then
    ok=1
  fi
  rm -f "$tmp"
  [ "$ok" = 1 ] || die "could not change $SETTINGS, so it is as it was."
  settings_check
  if [ "$want" = true ]; then
    say "The breakdown approval is on now. The next breakdown to reach its approval asks you, and waits for your answer."
  else
    say "The breakdown approval is off now. The next breakdown to reach its approval approves a card it has no doubt about by itself, and starts it."
  fi
}
