# The top-level commands: install, update, status. Sourced by cli/entourage.

# What install and update link, and where. Before Herdr's first run that is
# the skills and the profiles, and the mods and layouts wait.
link_line() {
  if herdr_opened; then
    say "Linking mods and layouts into $APP_HOME, skills into $SKILLS_HOME, and agent profiles into $AGENTS_HOME"
  else
    say "Linking skills into $SKILLS_HOME, and agent profiles into $AGENTS_HOME"
  fi
}

cmd_install() {
  require_herdr
  CHANGED=0 SKIPPED=0
  link_line
  link_all
  herdr_opened || say "  waiting  $HERDR_WAITS"
  settings_init
  write_review_profiles

  # npm already put the command on PATH; a clone has to do it itself.
  if is_clone; then
    say "Putting entourage on your PATH"
    mkdir -p "$BIN_DIR"
    local me=$REPO/cli/entourage dst=$BIN_DIR/entourage
    case $(state_of "$me" "$dst") in
      linked) say "  already at $dst" ;;
      missing) ln -s "$me" "$dst"; say "  linked   $dst" ;;
      *) say "  skipped  $dst (something else is already there)" ;;
    esac
    case ":$PATH:" in
      *":$BIN_DIR:"*) ;;
      *) say "  note: $BIN_DIR is not on your PATH; add it to run 'entourage' from anywhere" ;;
    esac
  fi
  # What brings entourage's watch on the merges back after a restart.
  merges_launchd

  # Before Herdr's first run there is no app to refresh, and nothing linked
  # for it to read.
  if herdr_opened; then
    say "Refreshing Herdr"
    refresh_herdr
  fi
  say "Done. Switch Herdr to the default layout: pick it from the Layout dropdown, or press ctrl-shift-l until it shows, as you must from Herdr's own layout, which has no dropdown."
}

cmd_update() {
  local pull=1
  case ${1:-} in
    --no-pull) pull=0 ;;
    '') ;;
    *) die "unknown option for update: $1" ;;
  esac
  require_herdr
  CHANGED=0 SKIPPED=0
  local before=none after=none
  if [ "$pull" = 1 ] && ! is_clone; then
    # Installed by npm: reinstall, then hand over to the new copy to relink.
    command -v npm >/dev/null 2>&1 || die "npm is needed to update this install, and it is not on your PATH."
    say "Updating entourage with npm ($NPM_SPEC)"
    npm install -g "$NPM_SPEC" || die "npm install failed; nothing was changed in Herdr."
    exec entourage update --no-pull
  fi
  if is_clone; then before=$(git -C "$REPO" rev-parse HEAD 2>/dev/null || echo none); fi
  if [ "$pull" = 1 ]; then
    say "Pulling $REPO"
    git -C "$REPO" pull --ff-only || die "git pull failed; fix that in $REPO and run update again."
  fi
  if is_clone; then after=$(git -C "$REPO" rev-parse HEAD 2>/dev/null || echo none); fi

  link_line
  link_all
  prune
  herdr_opened || say "  waiting  $HERDR_WAITS"
  settings_init
  write_review_profiles
  # What brings entourage's watch on the merges back after a restart, written
  # again when it has changed, such as with another PATH.
  merges_launchd

  if herdr_opened; then
    say "Refreshing Herdr"
    if [ "$before" != "$after" ] || [ "$CHANGED" -gt 0 ] || [ "$pull" = 0 ]; then
      refresh_herdr
    else
      say "  nothing changed"
    fi
  fi
  # entourage's watch on the merges, for a card that waits on one with no
  # agent watching it, such as one that waited before the watch was there.
  # Only while herdr-core runs: an update never starts it (merges.sh).
  merges_wake
}

cmd_status() {
  say "Repo:  $REPO"
  say "Herdr: $APP_HOME"
  say "Skills: $SKILLS_HOME"
  say "Agents: $AGENTS_HOME"
  local src dst s problems=0 herdr_problems=0 settings_problems=0 unread='' core=none
  # herdr-core runs each agent's terminal, so whether it is running is what
  # matters, not whether the app's window is open. Not running is in order: task new and
  # task start start it. herdr-app and hc both come with Herdr, so either one
  # missing is Herdr not installed. It is asked once, and what it answered
  # goes to the watch on the merges below.
  if ! { have_herdr && have_hc; }; then
    printf '  %-10s %s\n' problem "Herdr is not installed. Install it: $HERDR_INSTALL"
    herdr_problems=1
  elif hc_cmd server status --json >/dev/null 2>&1; then
    core=up
    printf '  %-10s %s\n' herdr-core running
  else
    core=down
    printf '  %-10s %s\n' herdr-core "not running; entourage starts it when a task needs it"
  fi
  # Before Herdr's first run the mods and layouts wait for its folder, which
  # is in order.
  if ! herdr_opened; then
    while IFS=$'\t' read -r src dst; do
      printf '  %-10s %s\n' waiting "$(label "$dst")"
    done < <(herdr_wanted)
  fi
  while IFS=$'\t' read -r src dst; do
    s=$(state_of "$src" "$dst")
    [ "$s" = linked ] || problems=$((problems + 1))
    printf '  %-10s %s\n' "$s" "$(label "$dst")"
  done < <(wanted)
  # The settings file, which stops task new and task build when it is not
  # valid settings. Without it read, a review subagent entourage wrote cannot
  # be compared with what it would write now.
  if ! settings_load; then
    say "  problem    $SETTINGS_WHY"
    settings_problems=1 unread=1
  fi
  # The review subagents a clone writes, rather than links (settings.sh).
  if is_clone; then
    for src in "$REVIEW_SOURCES"/*.md; do
      [ -f "$src" ] || continue
      is_profile "$(review_profile_of "$src")" || continue
      dst=$AGENTS_HOME/${src##*/}
      s=$(review_state "$src" "$dst" "$unread")
      [ "$s" = written ] || problems=$((problems + 1))
      printf '  %-10s %s\n' "$s" "$(label "$dst")"
    done
  fi
  [ "$problems" = 0 ] || say "$problems not linked or not up to date. Run: entourage update"
  herdr_opened || say "Herdr has not been opened yet, so the mods and layouts wait. Open it once, then run: entourage update"
  say "Spaces: $SPACES"
  local space_problems=0
  check_spaces || space_problems=$?
  # Only worth saying on a machine that has spaces to start tasks in.
  if ! have_just && [ -n "$(ls -d "$SPACES"/*/ 2>/dev/null)" ]; then
    say "  note       just is not installed, so tasks start without setup. Install it: https://just.systems"
  fi
  if ! have_sqlite && [ -n "$(ls -d "$SPACES"/*/ 2>/dev/null)" ]; then
    say "  note       $SQLITE is not installed, so hand-offs are not recorded."
  fi
  # entourage's watch on the merges, and the launchd agent that brings it
  # back after a restart (merges.sh). It only reads: it starts neither.
  local merges_problems=0
  merges_status "$core" || merges_problems=$?
  # The Linear key, asked of Linear itself. A key Linear rejects, one that is
  # no key at all, and one that works but cannot change cards are problems.
  # With none saved the rest of entourage still works, and a key that could
  # not be checked may work too.
  local key_problems=0 key_rc=0 key_out writes_rc=0 writes_out
  if [ -n "$KEY_EXPORTED" ]; then say "Linear key: LINEAR_API_KEY, exported in your environment"
  else say "Linear key: $ENV_FILE"
  fi
  key_out=$(linear_key_state 2>&1) || key_rc=$?
  case $key_rc in
    0) printf '  %-10s %s\n' works "the key of ${key_out:-a user with no name}"
       # Only a key that works is asked whether it can change cards too.
       writes_out=$(linear_key_writes "$LINEAR_API_KEY" 2>&1) || writes_rc=$?
       case $writes_rc in
         0) printf '  %-10s %s\n' writes "the key can change cards" ;;
         1) printf '  %-10s %s\n' problem "$NO_WRITE_WHY"
            key_problems=1 ;;
         *) printf '  %-10s %s\n' note "whether the key can change cards was not checked${writes_out:+: $writes_out}" ;;
       esac ;;
    1) key_out=${key_out#entourage: }
       printf '  %-10s %s\n' problem "${key_out%%$'\n'*}"
       key_problems=1 ;;
    2) printf '  %-10s %s\n' note "no Linear key is saved, and task ls and the Cards panel need one, as does task start unless it is given the card's type and title. Make one in $KEY_PLACE, then save it with: entourage linear key" ;;
    # Only the first sentence of why, as task new gives it: the rest of
    # linear_ask's message is advice for a command that stops.
    *) key_out=$(first_sentence "$key_out")
       printf '  %-10s %s\n' note "the key was not checked${key_out:+: $key_out}" ;;
  esac
  # Which account the agents run on (billing.sh), and whether an Anthropic
  # API key is saved, never the key itself. On api with none saved, task new
  # and task build stop before an agent starts, so that is a problem. From a
  # settings file that cannot be read, listed above, nothing is said.
  local billing_problems=0
  if [ -z "$unread" ]; then
    say "Billing: $SETTINGS"
    if [ "$SET_BILLING" = api ]; then
      printf '  %-10s %s\n' mode "api: every agent task new and task build start runs on an Anthropic API key"
    else
      printf '  %-10s %s\n' mode "subscription: every agent task new and task build start runs on the Claude subscription Claude Code is signed in to"
    fi
    if [ -n "$SAVED_ANTHROPIC_KEY" ]; then
      printf '  %-10s %s\n' key "an Anthropic API key is saved in $ENV_FILE"
    elif [ "$SET_BILLING" = api ]; then
      printf '  %-10s %s\n' problem "no Anthropic API key is saved, so task new and task build stop before an agent starts. Save one with: entourage billing key, or go back to the subscription with: entourage billing subscription"
      billing_problems=1
    else
      printf '  %-10s %s\n' key "no Anthropic API key is saved, and the subscription needs none"
    fi
  fi
  if [ "$problems" -gt 0 ] || [ "$herdr_problems" -gt 0 ] || [ "$space_problems" -gt 0 ] ||
    [ "$merges_problems" -gt 0 ] || [ "$settings_problems" -gt 0 ] || [ "$key_problems" -gt 0 ] ||
    [ "$billing_problems" -gt 0 ]; then
    [ "$space_problems" = 0 ] || say "$space_problems space problem(s)."
    return 1
  fi
  say "Everything is in order."
}
