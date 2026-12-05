# Linking mods and layouts into Herdr, and skills and agent profiles into
# Claude Code. Sourced by cli/ocnus.

# Whether a path in the repo is still something ocnus links: a mod
# folder while it holds a mod.json, a skill folder while it holds a SKILL.md,
# and anything else, such as a layout or a profile, while it is there. On a
# clone, git leaves a removed mod's folder behind when it still holds the
# files herdr-app check writes, which herdr/.gitignore ignores. A path deeper
# in a mod or skill folder is neither, so it only has to be there.
is_linkable() {
  case $1 in
    "$REPO"/herdr/mods/*/* | "$REPO"/skills/*/*) [ -e "$1" ] ;;
    "$REPO"/herdr/mods/*) [ -f "$1/mod.json" ] ;;
    "$REPO"/skills/*) [ -f "$1/SKILL.md" ] ;;
    *) [ -e "$1" ] ;;
  esac
}

# The mods and layouts, each (source, destination) pair one per line,
# tab-separated. They go in Herdr's folder. A layout's picture goes with it:
# the .svg beside it that its "preview" names, which Herdr's Settings shows
# for the layout and looks for in its own layouts folder. Nothing else in
# herdr/layouts is linked.
herdr_wanted() {
  local m l
  for m in "$REPO"/herdr/mods/*/; do
    m=${m%/}
    is_linkable "$m" || continue
    printf '%s\t%s\n' "$m" "$APP_HOME/mods/${m##*/}"
  done
  for l in "$REPO"/herdr/layouts/*.json "$REPO"/herdr/layouts/*.svg; do
    [ -f "$l" ] || continue
    printf '%s\t%s\n' "$l" "$APP_HOME/layouts/${l##*/}"
  done
}

# Every (source, destination) pair this repo wants linked, one per line,
# tab-separated. The mods and layouts only once Herdr has been opened.
wanted() {
  local s a
  ! herdr_opened || herdr_wanted
  for s in "$REPO"/skills/*/; do
    s=${s%/}
    is_linkable "$s" || continue
    printf '%s\t%s\n' "$s" "$SKILLS_HOME/${s##*/}"
  done
  # Only the profiles: agents/ also holds the MCP config they start with,
  # which `task new` and `task build` name by its path in the repo.
  for a in "$REPO"/agents/*.md; do
    [ -f "$a" ] || continue
    printf '%s\t%s\n' "$a" "$AGENTS_HOME/${a##*/}"
  done
}

# linked | missing | elsewhere (a link to somewhere else) | blocked (a real file)
state_of() {
  local src=$1 dst=$2
  if [ -L "$dst" ]; then
    [ "$(readlink "$dst")" = "$src" ] && echo linked || echo elsewhere
  elif [ -e "$dst" ]; then echo blocked
  else echo missing
  fi
}

# A short name for a destination: mods/cpu, layouts/default.json,
# layouts/vibe.svg, skills/sdlc-plan, agents/ocnus-build.md.
label() {
  local dst=$1
  case $dst in
    "$SKILLS_HOME"/*) say "skills/${dst#"$SKILLS_HOME"/}" ;;
    "$AGENTS_HOME"/*) say "agents/${dst#"$AGENTS_HOME"/}" ;;
    *) say "${dst#"$APP_HOME"/}" ;;
  esac
}

# Link what is missing. Never touches a real file or someone else's link.
# Makes nothing in Herdr's folder before Herdr has made it.
link_all() {
  local src dst added=0 skipped=0
  ! herdr_opened || mkdir -p "$APP_HOME/mods" "$APP_HOME/layouts"
  [ ! -d "$REPO/skills" ] || mkdir -p "$SKILLS_HOME"
  [ ! -d "$REPO/agents" ] || mkdir -p "$AGENTS_HOME"
  while IFS=$'\t' read -r src dst; do
    case $(state_of "$src" "$dst") in
      linked) ;;
      missing) ln -s "$src" "$dst"; say "  linked   $(label "$dst")"; added=$((added + 1)) ;;
      elsewhere) say "  skipped  $(label "$dst") (already a link to $(readlink "$dst"))"; skipped=$((skipped + 1)) ;;
      blocked) say "  skipped  $(label "$dst") (a real file is in the way; move it aside to use ours)"; skipped=$((skipped + 1)) ;;
    esac
  done < <(wanted)
  [ "$added" -gt 0 ] || say "  nothing new to link"
  CHANGED=$((CHANGED + added))
  SKIPPED=$skipped
}

# Remove links that point into this repo at something it no longer links (a
# mod, layout, skill or profile that was deleted or renamed upstream). A
# folder left behind stays in the repo; only its link goes. Before Herdr's
# first run its folder is not there: its patterns match nothing, which is no
# link, so only the skills and profiles are looked at.
prune() {
  local dst target why
  for dst in "$APP_HOME"/mods/* "$APP_HOME"/layouts/* "$SKILLS_HOME"/* "$AGENTS_HOME"/*; do
    [ -L "$dst" ] || continue
    target=$(readlink "$dst")
    case $target in "$REPO"/herdr/* | "$REPO"/skills/* | "$REPO"/agents/*) ;; *) continue ;; esac
    is_linkable "$target" && continue
    if [ ! -e "$target" ]; then
      why="no longer in the repo"
    else
      # Only a mod or a skill folder can be there and not be linked.
      case $target in "$REPO"/skills/*) why=SKILL.md ;; *) why=mod.json ;; esac
      why="${target#"$REPO"/} has no $why; the folder is left in the repo"
    fi
    rm "$dst"; say "  removed  $(label "$dst") ($why)"
    CHANGED=$((CHANGED + 1))
  done
}

# Herdr does not notice edits made through a link. Switching to a shipped
# layout and back makes it re-read our layouts and mods. With the app closed
# there is nothing to switch: it reads the links when it starts.
refresh_herdr() {
  local current
  current=$(herdr_app status 2>/dev/null | sed -n 's/.*"layout": *"\([^"]*\)".*/\1/p' | head -n 1) || true
  if [ -z "$current" ]; then
    say "  the Herdr app is not open; it picks everything up when it starts"
    return 0
  fi
  local other=main
  [ "$current" = main ] && other=terminals
  herdr_app do layout.switch "{\"name\":\"$other\"}" >/dev/null 2>&1 || true
  if herdr_app do layout.switch "{\"name\":\"$current\"}" >/dev/null 2>&1; then
    say "  refreshed Herdr (layout: $current)"
  else
    say "  could not switch Herdr back to '$current'; pick it from the Layout dropdown or press ctrl-shift-l"
  fi
}
