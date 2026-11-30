# Which account every agent entourage starts runs on: the human's Claude
# subscription, or an Anthropic API key they have saved. Sourced by
# cli/entourage.

# The choice is "billing" in the settings file (settings.sh), "subscription"
# or "api", and the subscription when the file leaves it out. It is read as
# `task new` and `task build` start claude (profile_args, in task.sh), so a
# change reaches the next agent started, and an agent already running keeps
# the account it started on.
#
# The key is the line ANTHROPIC_API_KEY=… in entourage's env file, which
# `billing key` writes by the rules `linear key` follows (common.sh).
# cli/entourage's load_env reads it from the file alone, into
# SAVED_ANTHROPIC_KEY, which is not exported: an ANTHROPIC_API_KEY exported
# in the shell never takes its place, and no program entourage starts finds
# the saved key in its environment.
#
# On api, claude starts with --settings= holding an apiKeyHelper: a command
# claude runs to get the key, `entourage billing key --print`. So the key is
# in no argument given to claude, hc or herdr-app, and in no agent's
# environment. The helper prints the saved key whatever billing is set to
# when claude asks, so an agent started on the API keeps it after a switch,
# and an agent started on the subscription has no helper to ask.

# What `entourage billing` takes after it.
TAKES_BILLING='api or subscription, key to save an Anthropic API key, or nothing to say which is set (--json for programs)'
BILLING_USAGE="usage: entourage billing [--json | api | subscription | key]: it takes $TAKES_BILLING"
BILLING_KEY_USAGE='usage: entourage billing key (it asks for the key, or reads it from stdin; the key is never an argument)'
# What an Anthropic API key is made of: sk-ant- and then letters, digits, -
# and _, as in sk-ant-api03-…. Every letter is spelled out, as in
# valid_group, so no locale changes what a letter is. A key with anything
# else in it could not be read back from the env file as it was written.
ANTHROPIC_KEY_RE='^sk-ant-[abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-]+$'
# Where the human makes a key.
ANTHROPIC_KEY_PLACE='the Claude Console, under API keys'
# What stops `task new` and `task build` on api with no key saved.
BILLING_NO_KEY="billing is on api, and no Anthropic API key is saved, so no agent was started. Save one with: entourage billing key, or go back to the subscription with: entourage billing subscription"

# entourage billing [--json | api | subscription | key | key --print]: say
# which account the agents run on, set it, or save the key. --json prints it
# as one line for programs, with the file it is kept in and whether a key is
# saved. api and subscription write "billing" into the settings file as
# approval_set writes "approval": everything is checked before the file is
# touched, and the new file is checked before it takes the old one's place,
# so a refusal or a failure leaves the file as it was. `key --print` is for
# claude's apiKeyHelper alone.
cmd_billing() {
  if [ "${1:-}" = key ]; then
    shift
    case $# in
      0) billing_key ;;
      1) [ "$1" = --print ] || die "$BILLING_KEY_USAGE"
         billing_key_print ;;
      *) die "$BILLING_KEY_USAGE" ;;
    esac
    return
  fi
  case $# in
    0) billing_show plain ;;
    1)
      case $1 in
        --json) billing_show json ;;
        api | subscription) billing_set "$1" ;;
        *) die "'$1' is not api or subscription. entourage billing takes $TAKES_BILLING." ;;
      esac
      ;;
    *) die "$BILLING_USAGE" ;;
  esac
}

# Whether an Anthropic API key is saved: true or false.
billing_key_saved() { if [ -n "$SAVED_ANTHROPIC_KEY" ]; then printf true; else printf false; fi; }

# Say which account the agents run on: plain, for a person, or json, for
# programs, as {"file":…,"billing":"subscription","key":true}.
billing_show() {
  need_jq
  settings_check
  if [ "$1" = json ]; then
    printf '{"file":"%s","billing":"%s","key":%s}\n' "$(json_str "$SETTINGS")" "$SET_BILLING" "$(billing_key_saved)"
  elif [ "$SET_BILLING" = api ]; then
    if [ -n "$SAVED_ANTHROPIC_KEY" ]; then
      say "Billing is on the API: every agent task new and task build start runs on the Anthropic API key saved in $ENV_FILE."
    else
      say "Billing is on the API: every agent task new and task build start runs on an Anthropic API key, and none is saved, so they stop before an agent starts."
      say "Save one with: entourage billing key"
    fi
    say "Go back to the subscription with: entourage billing subscription"
  else
    say "Billing is on the subscription: every agent task new and task build start runs on the Claude subscription Claude Code is signed in to."
    if [ -n "$SAVED_ANTHROPIC_KEY" ]; then
      say "An Anthropic API key is saved. Run the agents on it with: entourage billing api"
    else
      say "To run them on an Anthropic API key, save one with: entourage billing key, then run: entourage billing api"
    fi
  fi
}

# Write "billing": "subscription" or "api" into the settings file, leaving
# the rest of it as it is. With no file yet, the new one starts from the
# defaults, so that it names every profile.
billing_set() {
  local want=$1 tmp ok=0
  need_jq
  settings_check
  mkdir -p "${SETTINGS%/*}"
  tmp=$SETTINGS.entourage.$$
  if { if [ -e "$SETTINGS" ]; then cat "$SETTINGS"; else settings_default; fi; } |
      jq --arg v "$want" '.billing = $v' > "$tmp" 2>/dev/null &&
    [ "$(SETTINGS=$tmp; settings_load && printf '%s' "$SET_BILLING")" = "$want" ] &&
    mv -f "$tmp" "$SETTINGS"; then
    ok=1
  fi
  rm -f "$tmp"
  [ "$ok" = 1 ] || die "could not change $SETTINGS, so it is as it was."
  settings_check
  if [ "$want" = api ]; then
    say "Billing is on the API now. The next agent task new or task build starts runs on the saved Anthropic API key; an agent already running keeps the account it started on."
    [ -n "$SAVED_ANTHROPIC_KEY" ] ||
      say "  note      no Anthropic API key is saved, so task new and task build stop until you save one with: entourage billing key"
  else
    say "Billing is on the subscription now. The next agent task new or task build starts runs on your Claude subscription; an agent already running keeps the account it started on."
  fi
}

# Save the human's Anthropic API key as ANTHROPIC_API_KEY in entourage's env
# file. The key is asked for or read from stdin, never taken as an argument,
# so that it stays out of the shell's history, and it is not checked with
# Anthropic.
billing_key() {
  local key
  # Before the key is asked for, so nobody pastes one for nothing.
  env_file_writable ANTHROPIC_API_KEY
  read_secret 'Anthropic API key (it is not shown as you type or paste it): '
  key=$SECRET
  [ -n "$key" ] || die "no key was given. Make one in $ANTHROPIC_KEY_PLACE, then run this again."
  [[ $key =~ $ANTHROPIC_KEY_RE ]] ||
    die "that is not an Anthropic API key. A key is sk-ant- and then letters, digits, - and _. Make one in $ANTHROPIC_KEY_PLACE."
  env_file_put ANTHROPIC_API_KEY "$key" || die "could not write $ENV_FILE, so the key was not saved."
  SAVED_ANTHROPIC_KEY=$key
  say "Saved the Anthropic API key in $ENV_FILE"
  # Which account the agents run on now, when the settings can be read.
  if settings_load; then
    if [ "$SET_BILLING" = api ]; then
      say "Billing is on the API, so the next agent task new or task build starts runs on it."
    else
      say "Billing is on the subscription, so no agent runs on it until you run: entourage billing api"
    fi
  fi
}

# Print the saved key, for claude's apiKeyHelper, or fail, printing nothing
# on stdout, when none is saved. It prints it whatever billing is set to.
billing_key_print() {
  [ -n "$SAVED_ANTHROPIC_KEY" ] ||
    die "no Anthropic API key is saved in $ENV_FILE. Save one with: entourage billing key"
  printf '%s\n' "$SAVED_ANTHROPIC_KEY"
}

# The command claude's apiKeyHelper runs: this copy of entourage, told where
# entourage's folder is, so that it reads the same env file whatever the
# agent's environment says, printing the saved key. Each word is quoted for
# the shell claude runs it in.
billing_helper() {
  printf 'ENTOURAGE_HOME=%s %s billing key --print' "$(sh_quote "$ENT_HOME")" "$(sh_quote "$REPO/cli/entourage")"
}
