# Tests for the usage reading (cli/lib/usage.sh): `usage record`, which an
# agent's statusLine runs with the status line JSON on stdin, `usage` and
# `usage --json`, which say what the last reading holds, and the Usage
# section that draws it. Also for what `usage record` adds to the cost file
# when it is given its agent's words (cli/lib/cost.sh), against the real
# sqlite3, and the spend `usage` gives from it. Sourced by test/run.sh.

# `usage --json`, which must exit zero, as one line.
usage_json() {
  local out
  out=$("$E" usage --json 2>&1) || fail "usage --json exited non-zero: $out"
  printf '%s' "$out"
}

# Write a reading into the usage file as `usage record` would: read $1
# seconds ago, the five-hour limit $2% used and resetting at $3, and the
# weekly one $4% used and resetting at $5. A limit given as - is left out.
put_reading() {
  local now
  now=$(date +%s)
  mkdir -p "$HOME/.config/ocnus"
  jq -cn --argjson at "$((now - $1))" --arg f "$2" --arg fr "$3" --arg w "$4" --arg wr "$5" '
    def win($u; $r): if $u == "-" then null else {used: ($u | tonumber), resets_at: ($r | tonumber)} end;
    {read_at: $at, five_hour: win($f; $fr), seven_day: win($w; $wr)}' > "$(usage_file)"
}

# A time in seconds since 1970 as `date -u` prints it with the format $2,
# in C's words, on macOS or on Linux.
utc_date() { LC_ALL=C date -u -r "$1" "+$2" 2>/dev/null || LC_ALL=C date -u -d "@$1" "+$2"; }

# Set TZ to a zone of whole hours whose clock now reads between noon and
# one, so that a time this afternoon is still today whenever the case runs.
# ZONE_OFF is how many hours the zone is behind UTC, and DAY0 the time its
# day began, in seconds since 1970.
noon_zone() {
  local now
  now=$(date +%s)
  ZONE_OFF=$((now % 86400 / 3600 - 12))
  if [ "$ZONE_OFF" -ge 0 ]; then export TZ="ZZZ+$ZONE_OFF"; else export TZ="ZZZ$ZONE_OFF"; fi
  DAY0=$((now - (now - ZONE_OFF * 3600) % 86400))
}
# The zone's weekday, Sun to Sat, of the time $1.
zone_day() {
  local days=$((($1 - ZONE_OFF * 3600) / 86400))
  printf '%s' "$(printf 'Sun Mon Tue Wed Thu Fri Sat' | cut -d' ' -f$(((days + 4) % 7 + 1)))"
}
# The zone's date of the time $1, as "Dec 9".
zone_date() {
  local t=$(($1 - ZONE_OFF * 3600))
  printf '%s %s' "$(utc_date "$t" %b)" "$((10#$(utc_date "$t" %d)))"
}

# `usage record` reads the status line JSON on stdin, prints nothing, exits
# zero and saves both limits, which `usage --json` then gives back with when
# each resets, as a person reads it, the reading's age, and no note. Plain
# `usage` says the same in words.
usage_record_saves_both_limits() {
  local now out view f5 f7
  now=$(date +%s)
  f5=$((now + 2 * 3600)) f7=$((now + 3 * 86400))
  out=$(status_json 42.4 "$f5" 18 "$f7" | "$E" usage record 2>&1) || fail "usage record exited non-zero: $out"
  [ -z "$out" ] || fail "usage record printed something, which would show in the agent's status line: $out"
  [ -f "$(usage_file)" ] || { fail "usage record saved no reading in $(usage_file)"; return; }
  jq -e --argjson f5 "$f5" --argjson f7 "$f7" '
    keys == ["five_hour", "read_at", "seven_day"]
    and .five_hour == {used: 42.4, resets_at: $f5} and .seven_day == {used: 18, resets_at: $f7}' \
    "$(usage_file)" >/dev/null || fail "the reading saved is not the two limits and when they were read: $(cat "$(usage_file)")"
  view=$(usage_json)
  jq -e --argjson f5 "$f5" --argjson f7 "$f7" --arg file "$(usage_file)" --argjson now "$now" '
    .file == $file and (.read_at - $now | . >= 0 and . < 60) and (.age | test("^[0-9]+s$")) and .stale == false
    and .note == null
    and .five_hour.used == 42.4 and .five_hour.resets_at == $f5 and .five_hour.reset == false
    and (.five_hour.resets | type) == "string" and (.five_hour.resets | length) > 0
    and .seven_day.used == 18 and .seven_day.resets_at == $f7 and .seven_day.reset == false
    and (.seven_day.resets | test("^(Sun|Mon|Tue|Wed|Thu|Fri|Sat) [0-9]+(:[0-9][0-9])?(am|pm)$"))' <<< "$view" >/dev/null ||
    fail "usage --json does not give both limits as recorded: $view"
  out=$("$E" usage 2>&1) || fail "usage exited non-zero: $out"
  case $out in *"Claude usage limits, read "*" ago:"*) ;; *) fail "usage does not say when it was read: $out" ;; esac
  printf '%s\n' "$out" | grep -qx "  five-hour  42% used, resets $(jq -r '.five_hour.resets' <<< "$view")" ||
    fail "usage does not give the five-hour limit: $out"
  printf '%s\n' "$out" | grep -qx "  weekly     18% used, resets $(jq -r '.seven_day.resets' <<< "$view")" ||
    fail "usage does not give the weekly limit: $out"
}

# A second reading takes the place of the first, whole.
usage_record_replaces_the_last_reading() {
  local now
  now=$(date +%s)
  status_json 10 $((now + 3600)) 20 $((now + 86400)) | "$E" usage record || fail "the first usage record exited non-zero"
  status_json 55 $((now + 7200)) 60.5 $((now + 2 * 86400)) | "$E" usage record || fail "the second usage record exited non-zero"
  jq -e --argjson now "$now" '(.five_hour | {used, resets_at}) == {used: 55, resets_at: ($now + 7200)}
    and (.seven_day | {used, resets_at}) == {used: 60.5, resets_at: ($now + 2 * 86400)}' <<< "$(usage_json)" >/dev/null ||
    fail "the second reading did not take the first's place: $(usage_json)"
}

# What has no limits in it leaves the last reading as it was, exits zero and
# prints nothing: a status line from before the first answer, or on an API
# key, with no rate_limits; one with none of the two windows in them; one
# whose windows are not numbers; something that is not JSON; and nothing.
# A JSON with one window saves that one, and the other as none.
usage_record_keeps_the_reading_without_limits() {
  local now before input out
  now=$(date +%s)
  status_json 30 $((now + 3600)) 40 $((now + 86400)) | "$E" usage record || fail "usage record exited non-zero"
  before=$(cat "$(usage_file)")
  while IFS= read -r input; do
    out=$(printf '%s' "$input" | "$E" usage record 2>&1) || fail "usage record exited non-zero on '$input': $out"
    [ -z "$out" ] || fail "usage record printed something on '$input': $out"
    [ "$(cat "$(usage_file)")" = "$before" ] || fail "'$input' changed the reading: $(cat "$(usage_file)")"
  done <<'EOF'
{"model":{"id":"claude-opus-5-5"},"cwd":"/tmp"}
{"rate_limits":null}
{"rate_limits":{}}
{"rate_limits":{"spend_limit":{"used_percentage":12,"resets_at":1}}}
{"rate_limits":{"five_hour":{"used_percentage":"12","resets_at":1},"seven_day":{"used_percentage":12}}}
[1,2]
not json {

EOF
  out=$("$E" usage record </dev/null 2>&1) || fail "usage record exited non-zero with nothing on stdin: $out"
  [ "$(cat "$(usage_file)")" = "$before" ] || fail "nothing on stdin changed the reading"
  printf '{"rate_limits":{"five_hour":{"used_percentage":71,"resets_at":%s}}}' $((now + 600)) | "$E" usage record ||
    fail "usage record exited non-zero with one window"
  jq -e --argjson now "$now" '.five_hour == {used: 71, resets_at: ($now + 600)} and .seven_day == null' \
    "$(usage_file)" >/dev/null || fail "a JSON with one window did not save it alone: $(cat "$(usage_file)")"
  [ -z "$(find "$HOME/.config/ocnus" -name 'usage.json.*')" ] ||
    fail "usage record left files behind: $(find "$HOME/.config/ocnus" -name 'usage.json.*')"
}

# Agents writing at once leave one whole reading, and nothing beside it.
usage_record_writes_a_whole_file() {
  local now n
  now=$(date +%s)
  for n in 1 2 3 4 5 6 7 8 9 10; do
    status_json "$n" $((now + 3600)) "$n" $((now + 86400)) | "$E" usage record &
  done
  wait
  jq -e '(.five_hour.used | IN(1, 2, 3, 4, 5, 6, 7, 8, 9, 10)) and .five_hour.used == .seven_day.used' \
    "$(usage_file)" >/dev/null || fail "the reading is not one whole reading: $(cat "$(usage_file)")"
  [ "$(ls -A "$HOME/.config/ocnus" | grep -c '^usage\.json')" = 1 ] ||
    fail "usage record left files behind: $(ls -A "$HOME/.config/ocnus")"
}

# With no reading, `usage --json` gives no numbers and the one line to show
# instead, and `usage` says so, and where a reading comes from. With a file
# that cannot be read as a reading, it says that instead. Either way it
# exits zero, so that the Usage section shows the line, not an error.
usage_with_no_reading_says_so() {
  local view out body
  view=$(usage_json)
  jq -e --arg file "$(usage_file)" '. == {file: $file, read_at: null, age: null, stale: false,
    five_hour: null, seven_day: null, note: "No reading yet", spend: null}' <<< "$view" >/dev/null ||
    fail "usage --json with no reading: $view"
  out=$("$E" usage 2>&1) || fail "usage exited non-zero with no reading: $out"
  case $out in "No reading of your Claude usage limits yet."*"Claude subscription"*) ;; *) fail "usage with no reading: $out" ;; esac
  mkdir -p "$HOME/.config/ocnus"
  while IFS= read -r body; do
    printf '%s\n' "$body" > "$(usage_file)"
    view=$(usage_json)
    jq -e '.read_at == null and .five_hour == null and .seven_day == null
      and .note == "The last reading could not be read"' <<< "$view" >/dev/null ||
      fail "usage --json with the file '$body': $view"
    out=$("$E" usage 2>&1) || fail "usage exited non-zero with the file '$body': $out"
    case $out in *"could not be read"*) ;; *) fail "usage with the file '$body' did not say it could not be read: $out" ;; esac
  done <<'EOF'
not json
[1,2]
{"read_at":"yesterday"}
{"read_at":1} {"read_at":2}
EOF
  rm -f "$(usage_file)"; mkdir "$(usage_file)"
  view=$(usage_json)
  jq -e '.note == "The last reading could not be read"' <<< "$view" >/dev/null || fail "usage --json with a folder for the file: $view"
}

# A limit whose reset has passed since the reading is shown as reset: no
# number, and when it reset. When both have, there are no numbers to show,
# and the note says why.
usage_shows_a_reset_limit_as_reset() {
  local now view out
  now=$(date +%s)
  put_reading 60 33 $((now - 120)) 12 $((now + 86400))
  view=$(usage_json)
  jq -e --argjson now "$now" '.note == null
    and .five_hour.reset == true and .five_hour.used == null and .five_hour.resets_at == ($now - 120)
    and .seven_day.reset == false and .seven_day.used == 12' <<< "$view" >/dev/null ||
    fail "usage --json does not show the five-hour limit as reset: $view"
  out=$("$E" usage 2>&1) || fail "usage exited non-zero: $out"
  printf '%s\n' "$out" | grep -qx "  five-hour  reset at $(jq -r '.five_hour.resets' <<< "$view"), no reading since" ||
    fail "usage does not say the five-hour limit has reset: $out"
  printf '%s\n' "$out" | grep -qx "  weekly     12% used, resets $(jq -r '.seven_day.resets' <<< "$view")" ||
    fail "usage does not give the weekly limit: $out"
  put_reading 60 33 $((now - 120)) 12 "$now"
  view=$(usage_json)
  jq -e '.five_hour.reset and .seven_day.reset and .note == "Both limits have reset since the last reading"' <<< "$view" >/dev/null ||
    fail "usage --json with both limits reset: $view"
  put_reading 60 - - 12 $((now - 5))
  view=$(usage_json)
  jq -e '.five_hour == null and .seven_day.reset and .note == "Both limits have reset since the last reading"' <<< "$view" >/dev/null ||
    fail "usage --json with one limit read, and reset: $view"
  put_reading 60 - - 12 $((now + 600))
  view=$(usage_json)
  jq -e '.five_hour == null and .seven_day.used == 12 and .note == null' <<< "$view" >/dev/null ||
    fail "usage --json with one limit read: $view"
  out=$("$E" usage 2>&1)
  printf '%s\n' "$out" | grep -qx '  five-hour  no reading' || fail "usage does not say the five-hour limit has no reading: $out"
}

# A reading says how old it is, and is stale once older than ten minutes.
usage_says_how_old_the_reading_is() {
  local now ago want view
  now=$(date +%s)
  while read -r ago want; do
    put_reading "$ago" 5 $((now + 3600)) 5 $((now + 86400))
    view=$(usage_json)
    jq -e --arg want "$want" --argjson stale "$([ "$ago" -gt 600 ] && echo true || echo false)" \
      '.age == $want and .stale == $stale' <<< "$view" >/dev/null || fail "read $ago seconds ago: $view"
  done <<'EOF'
120 2m
590 9m
660 11m
11100 3h 5m
180000 2d 2h
EOF
  # A clock set back since is no age below nothing.
  put_reading -30 5 $((now + 3600)) 5 $((now + 86400))
  jq -e '.age == "0s" and .stale == false' <<< "$(usage_json)" >/dev/null || fail "a reading from ahead of now: $(usage_json)"
}

# When each limit resets, in the machine's own time: the clock alone on the
# same day, the weekday with it within six days, and the date with it further
# away, with no :00 on the hour, as Claude Code's own /usage says it.
usage_says_when_each_limit_resets() {
  noon_zone
  local t5 t7 view
  while read -r t5 t7; do
    t5=$((DAY0 + t5)) t7=$((DAY0 + t7))
    put_reading 0 1 "$t5" 1 "$t7"
    view=$(usage_json)
    printf '%s\n' "$(jq -r '.five_hour.resets, .seven_day.resets' <<< "$view")" > "$TMP/got"
    printf '%s\n' "$(when_label "$t5")" "$(when_label "$t7")" > "$TMP/want"
    cmp -s "$TMP/got" "$TMP/want" || fail "in $TZ: $(tr '\n' ' ' < "$TMP/want")is not $(tr '\n' ' ' < "$TMP/got")($view)"
  done <<EOF
$((15 * 3600)) $((15 * 3600 + 40 * 60))
$((12 * 3600)) $((23 * 3600 + 59 * 60))
$((86400 + 30 * 60)) $((2 * 86400 + 9 * 3600))
$((10 * 86400 + 21 * 3600 + 5 * 60)) $((-9 * 86400 + 8 * 3600))
EOF
}
# What usage_says_when_each_limit_resets wants for the time $1, worked out
# apart from jq: the clock alone on the zone's day of now, the weekday with
# it within six days of now, and the date with it further away.
when_label() {
  local t=$1 now far s h m clock
  now=$(date +%s)
  far=$((t > now ? t - now : now - t))
  s=$(((t - ZONE_OFF * 3600) % 86400))
  h=$((s / 3600)) m=$((s % 3600 / 60))
  clock="$(((h + 11) % 12 + 1))$([ "$m" = 0 ] || printf ':%02d' "$m")$([ "$h" -lt 12 ] && echo am || echo pm)"
  if [ "$t" -ge "$DAY0" ] && [ "$t" -lt $((DAY0 + 86400)) ]; then
    printf '%s' "$clock"
  elif [ "$far" -lt $((6 * 86400)) ]; then
    printf '%s %s' "$(zone_day "$t")" "$clock"
  else
    printf '%s %s' "$(zone_date "$t")" "$clock"
  fi
}

usage_refuses_anything_else() {
  local args out
  for args in "nonsense" "--json --json" "record now" "--JSON" "record demo ABC-1 build" "show demo ABC-1 build api"; do
    # shellcheck disable=SC2086
    out=$("$E" usage $args 2>&1 </dev/null) && fail "usage $args exited zero: $out"
    case $out in *"usage: ocnus usage [--json]"*) ;; *) fail "usage $args did not say what it takes: $out" ;; esac
  done
  [ ! -e "$(usage_file)" ] || fail "a refusal wrote a reading"
  [ ! -e "$(cost_file)" ] || fail "a refusal made a cost file"
}

# Without jq, `usage` stops and says so. `usage record`, an agent's status
# line command, still exits zero and prints nothing, and saves nothing.
usage_needs_jq() {
  local now out json
  now=$(date +%s)
  json=$(status_json 1 $((now + 60)) 2 $((now + 120)))
  hide_cmd jq
  out=$("$E" usage 2>&1) && fail "usage exited zero without jq: $out"
  case $out in *"jq is not installed"*) ;; *) fail "usage did not say jq is missing: $out" ;; esac
  out=$("$E" usage --json 2>&1) && fail "usage --json exited zero without jq: $out"
  case $out in *"jq is not installed"*) ;; *) fail "usage --json did not say jq is missing: $out" ;; esac
  out=$(printf '%s' "$json" | "$E" usage record 2>&1) || fail "usage record exited non-zero without jq: $out"
  [ -z "$out" ] || fail "usage record printed something without jq: $out"
  [ ! -e "$(usage_file)" ] || fail "usage record saved a reading without jq"
}

# With billing on the API, the agents read no limits, and `usage` says why
# its reading does not change.
usage_says_billing_is_on_the_api() {
  "$E" billing api >/dev/null || fail "billing api exited non-zero"
  local out
  out=$("$E" usage 2>&1) || fail "usage exited non-zero: $out"
  case $out in *"Billing is on the API"*"ocnus billing subscription"*) ;; *) fail "usage did not say billing is on the API: $out" ;; esac
  "$E" billing subscription >/dev/null || fail "billing subscription exited non-zero"
  out=$("$E" usage 2>&1)
  case $out in *"Billing is on the API"*) fail "usage said billing is on the API on the subscription: $out" ;; esac
}

# The Usage section draws what `ocnus usage --json` gives, every 30
# seconds, and nothing it works out itself: it runs ocnus, or the copy it
# is linked from, and nothing else, and reads no file.
usage_mod_asks_ocnus() {
  local f=$ROOT/herdr/mods/usage/main.js code runner rest runs want
  [ -f "$f" ] || { fail "there is no herdr/mods/usage/main.js"; return; }
  grep -qF '["usage", "--json"]' "$f" || fail "main.js does not run usage --json"
  grep -qE '^const READ_MS = 30000;' "$f" || fail "main.js does not read every 30 seconds"
  grep -qF 'const LINKED_AT = "/herdr/mods/usage";' "$f" || fail "main.js does not find the copy it is linked from"
  # Its code, without comments or the sample `herdr-app check` draws.
  code=$(awk '/^const SAMPLE = /{ skip = 1 } !skip && !/^ *\/\//{ print } skip && /^};/{ skip = 0 }' "$f")
  for want in usage.json readTextFile writeTextFile watchFolder Date toLocale rate_limits; do
    case $code in *"$want"*) fail "main.js names $want outside its sample: that is ocnus's to say" ;; esac
  done
  runner=$(printf '%s\n' "$code" | awk '/^  async ocnus\(args\) \{/{ on = 1 } on { print } on && /^  }/{ exit }')
  [ -n "$runner" ] || { fail "main.js has no ocnus(args)"; return; }
  rest=$(printf '%s\n' "$code" | awk '/^  async ocnus\(args\) \{/{ on = 1 } !on { print } on && /^  }/{ on = 0 }')
  case $rest in *'exec('*) fail "main.js runs a command outside ocnus(): $(printf '%s\n' "$rest" | grep -F 'exec(')" ;; esac
  runs=$(printf '%s\n' "$runner" | grep -o 'exec([^,]*' | grep -vx 'exec(this\.cmd' | grep -vx 'exec("readlink"')
  [ -z "$runs" ] || fail "ocnus() runs something other than ocnus: $runs"
  jq -e '.place == "none" and .title == "Usage"' "$ROOT/herdr/mods/usage/mod.json" >/dev/null 2>&1 ||
    fail "herdr/mods/usage/mod.json is not titled Usage and placed by the layouts alone"
}

# --- what `usage record` adds to the cost file ------------------------------

# What the cost file holds for the session $1: its input, output, cache read
# and cache write tokens, then its cost in millionths of a dollar.
spent_of() {
  cost_q "select coalesce(sum(input), 0) || ' ' || coalesce(sum(output), 0) || ' ' || coalesce(sum(cache_read), 0)
    || ' ' || coalesce(sum(cache_write), 0) || ' ' || coalesce(sum(cost), 0) from spent where session = '$1';"
}
# Fail unless the cost file holds $2 for the session $1, as spent_of gives
# it. $3 says what was just done.
spent_is() { [ "$(spent_of "$1")" = "$2" ] || fail "$3: the session $1 has '$(spent_of "$1")', not '$2'"; }

# A session's first reading counts nothing: it saves the session, with its
# card, phase and transcript, marks each transcript file as read to its end
# and takes the cost so far as the base, so that nothing a continued or
# copied session did before is counted. From then on each turn is counted
# once: a turn already there is not, nor a later part of its last message,
# and a turn written since is. A total below the last seen is a session
# whose count began again, and is added whole.
usage_record_counts_a_session_from_its_first_reading() {
  local t
  t=$(transcript s1)
  turn_line "$t" msg_old1 2026-01-01T10:00:00Z 1 10 100 50
  turn_line "$t" msg_old2 2026-01-01T10:01:00Z 2 20 200 0
  turn_line "$(subagent s1 x1)" msg_old3 2026-01-01T10:01:30Z 3 30 300 0
  reading ABC-1 build subscription s1 2.50
  [ "$(cost_q "select id || '|' || space || '|' || card || '|' || phase || '|' || transcript || '|' || cost || '|' || readings from sessions;")" = \
    "s1|demo|ABC-1|build|$t|2500000|1" ] || fail "the first reading did not save the session: $(cost_q 'select * from sessions;')"
  cost_q 'select first_at from sessions;' | grep -Eqx '[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z' ||
    fail "the first reading is not timed in UTC as a hand-off is: $(cost_q 'select first_at from sessions;')"
  spent_is s1 '0 0 0 0 0' 'the first reading'
  [ "$(cost_q "select count(*) from files where bytes > 0;")" = 2 ] ||
    fail "the first reading did not mark both transcript files as read: $(cost_q 'select * from files;')"
  # Another part of the last message, then a new turn, and a subagent's.
  turn_line "$t" msg_old2 2026-01-01T10:01:01Z 2 20 200 0
  turn_line "$t" msg_new1 2026-01-01T10:02:00Z 10 100 1000 500
  turn_line "$(subagent s1 x1)" msg_new2 2026-01-01T10:02:30Z 20 200 2000 0
  turn_line "$(subagent s1 x2)" msg_new3 2026-01-01T10:02:40Z 30 300 3000 0
  reading ABC-1 build subscription s1 2.60
  spent_is s1 '60 600 6000 500 100000' 'the second reading'
  [ "$(cost_q "select account || '|' || handoff from spent;")" = 'subscription|0' ] ||
    fail "the turns are not kept by the account, with no hand-off to follow: $(cost_q 'select * from spent;')"
  cost_q 'select day from spent;' | grep -Eqx '[0-9]{4}-[0-9]{2}-[0-9]{2}' || fail "the day is not a date: $(cost_q 'select day from spent;')"
  # The count began again.
  reading ABC-1 build subscription s1 0.03
  spent_is s1 '60 600 6000 500 130000' 'a total below the last seen'
  reading ABC-1 build subscription s1 0.05
  spent_is s1 '60 600 6000 500 150000' 'the reading after it'
}

# No turn is counted twice: not when `usage record` runs again on the same
# transcript, not a message whose lines are read in two readings, not a line
# still being written, which is read once it is whole, and not when a
# reading began before another reading of its session was saved, as when
# Claude Code runs two at once: it adds nothing, and the next goes on from
# the bytes saved.
usage_record_counts_each_turn_once() {
  local t sqlite
  t=$(transcript s1)
  reading ABC-1 build subscription s1 0
  turn_line "$t" msg_a 2026-01-01T10:01:00Z 10 100 1000 500
  reading ABC-1 build subscription s1 0.10
  spent_is s1 '10 100 1000 500 100000' 'the first turn'
  reading ABC-1 build subscription s1 0.10
  spent_is s1 '10 100 1000 500 100000' 'the same transcript read again'
  # A message's first line, a reading, then its second line and another message.
  turn_line "$t" msg_b 2026-01-01T10:02:00Z 20 200 2000 0
  reading ABC-1 build subscription s1 0.15
  turn_line "$t" msg_b 2026-01-01T10:02:01Z 20 200 2000 0
  turn_line "$t" msg_c 2026-01-01T10:03:00Z 30 300 3000 0
  reading ABC-1 build subscription s1 0.30
  spent_is s1 '60 600 6000 500 300000' 'a message read in two readings'
  # Half a line, a reading, then the rest of it.
  turn_line "$TMP/one" msg_d 2026-01-01T10:04:00Z 40 400 4000 0
  head -c 100 "$TMP/one" >> "$t"
  reading ABC-1 build subscription s1 0.30
  spent_is s1 '60 600 6000 500 300000' 'half a line'
  tail -c +101 "$TMP/one" >> "$t"
  reading ABC-1 build subscription s1 0.40
  spent_is s1 '100 1000 10000 500 400000' 'the rest of the line'
  # A stand-in sqlite3 that, the first time it is run, answers, and then has
  # another reading of the session saved before the reading that ran it goes on.
  turn_line "$t" msg_e 2026-01-01T10:05:00Z 50 500 5000 0
  sqlite=$(command -v sqlite3)
  session_json s1 "$t" 0.55 > "$TMP/between.json"
  cat > "$TMP/bin/sqlite-between" <<EOF
#!/usr/bin/env bash
if [ ! -e "$TMP/between" ]; then
  : > "$TMP/between"
  out=\$("$sqlite" "\$@")
  code=\$?
  env -u OCNUS_SQLITE "$E" usage record demo ABC-1 build subscription < "$TMP/between.json"
  [ -z "\$out" ] || printf '%s\\n' "\$out"
  exit "\$code"
fi
exec "$sqlite" "\$@"
EOF
  chmod +x "$TMP/bin/sqlite-between"
  OCNUS_SQLITE=sqlite-between reading ABC-1 build subscription s1 0.60
  [ -e "$TMP/between" ] || fail "the stand-in sqlite3 was not run"
  spent_is s1 '150 1500 15000 500 550000' 'a reading that began before another was saved'
  reading ABC-1 build subscription s1 0.60
  spent_is s1 '150 1500 15000 500 600000' 'the reading after it'
}

# An agent whose figures cannot be recorded works as before: `usage record`
# with its words still saves the limits, prints nothing and exits zero, with
# a transcript that is not there, with words that are not a space, a card, a
# phase and an account, with no session in the JSON, with a cost file that
# cannot be written, and with no sqlite3. It records the session only in the
# first of those.
usage_record_never_stops_an_agent() {
  local now json out words n=10
  now=$(date +%s)
  # Hand `usage record` a status line JSON with the limits $n% used and the
  # session $1, after the words in $2, and fail unless it is quiet and the
  # limits are saved. $3 says what the case is.
  quiet_record() {
    n=$((n + 1))
    json=$(status_json "$n" $((now + 3600)) "$n" $((now + 86400)) | jq -c --arg s "$1" --arg t "$(transcript "$1")" \
      '.transcript_path = $t | if $s == "" then del(.session_id) else .session_id = $s end')
    # shellcheck disable=SC2086
    out=$(printf '%s' "$json" | "$E" usage record $2 2>&1) || fail "$3: usage record exited non-zero: $out"
    [ -z "$out" ] || fail "$3: usage record printed something: $out"
    [ "$(jq -r '.five_hour.used' "$(usage_file)" 2>&1)" = "$n" ] || fail "$3: the limits were not saved: $(cat "$(usage_file)" 2>&1)"
  }
  quiet_record s1 'demo ABC-1 build subscription' 'a transcript that is not there'
  [ "$(cost_q 'select id from sessions;')" = s1 ] || fail "the session was not recorded with no transcript: $(cost_q 'select * from sessions;')"
  quiet_record s1 'demo ABC-1 build subscription' 'a transcript that is not there, read again'
  for words in 'Demo ABC-1 build subscription' 'demo ABC build subscription' 'demo ABC-1 review subscription' \
      'demo ABC-1 build free' "demo ABC-1 build ''"; do
    eval "set -- $words"
    quiet_record s2 "$words" "the words '$words'"
  done
  quiet_record '' 'demo ABC-1 build subscription' 'no session in the JSON'
  [ "$(cost_q 'select id from sessions;')" = s1 ] || fail "a session was recorded that should not be: $(cost_q 'select * from sessions;')"
  # A cost file that cannot be written: a folder is in its place.
  rm -f "$(cost_file)"; mkdir "$(cost_file)"
  quiet_record s3 'demo ABC-1 build subscription' 'a cost file that cannot be written'
  [ -z "$(ls -A "$(cost_file)")" ] || fail "something was written where the cost file should be: $(ls -A "$(cost_file)")"
  rmdir "$(cost_file)"
  hide_cmd sqlite3
  quiet_record s4 'demo ABC-1 build subscription' 'no sqlite3'
  [ ! -e "$(cost_file)" ] || fail "a cost file was made without sqlite3"
}

# The hand-off store of the case, and one statement against it.
handoffs_q() { sqlite3 -init /dev/null -batch "$HOME/.config/ocnus/ocnus.db" "$1" 2>&1; }
# Cents as dollars: 445 is $4.45.
dollars() { printf '$%d.%02d' $(($1 / 100)) $(($1 % 100)); }

# With billing on api, `usage` and `usage --json` give what the agents
# started on an API key have spent today and this week, from Monday, in this
# machine's time: yesterday's spend is not today's, and last Sunday's is not
# this week's. Beside today's total is the card that has spent the most
# today, and beside the week's how many cards it is for and how many of
# those have merged. A session on the subscription is in none of it, and on
# the subscription there is no spend at all.
usage_gives_the_spend_on_the_api_key() {
  noon_zone
  local now t wd back today yesterday monday sunday view out
  now=$(date +%s)
  t=$((now - ZONE_OFF * 3600))
  wd=$(((t / 86400 + 4) % 7))
  back=$(((wd + 6) % 7))
  today=$(utc_date "$t" %Y-%m-%d)
  yesterday=$(utc_date $((t - 86400)) %Y-%m-%d)
  monday=$(utc_date $((t - back * 86400)) %Y-%m-%d)
  sunday=$(utc_date $((t - (back + 1) * 86400)) %Y-%m-%d)
  "$E" billing api >/dev/null || fail "billing api exited non-zero"
  # Nothing spent yet, and no cost file.
  view=$(usage_json)
  jq -e --arg monday "$monday" '.spend == {today: {usd: 0, text: "$0.00", top: null},
    week: {usd: 0, text: "$0.00", from: $monday, cards: 0, merged: 0}}' <<< "$view" >/dev/null ||
    fail "in $TZ, usage --json with nothing spent: $view"
  [ ! -e "$(cost_file)" ] || fail "usage made a cost file"
  # Have the session $1 of the card $2 of the space $3 spend $4 dollars on
  # the account $5, on the day $6.
  spend_on() {
    session_json "$1" "$(transcript "$1")" 0 | "$E" usage record "$3" "$2" build "$5" || fail "usage record exited non-zero"
    session_json "$1" "$(transcript "$1")" "$4" | "$E" usage record "$3" "$2" build "$5" || fail "usage record exited non-zero"
    cost_q "update spent set day = '$6' where session = '$1';" >/dev/null
  }
  spend_on a ABC-1 demo 3.10 api "$today"
  spend_on b ABC-2 demo 1.10 api "$today"
  spend_on c ABC-3 demo 2.00 api "$yesterday"
  spend_on d ABC-4 demo 7.00 api "$sunday"
  spend_on e ABC-5 demo 0.50 api "$monday"
  spend_on f ABC-6 demo 9.00 subscription "$today"
  spend_on g ABC-1 other 0.25 api "$today"
  # ABC-2 and ABC-4 have merged. ABC-1 waits on its pull request, and ABC-5
  # merged and was then written up again.
  "$E" space new demo >/dev/null
  printf 'step: define\nstatus: done\nnext: plan\nsummary: Made the store.\n' | "$E" task handoff demo ABC-9 >/dev/null ||
    fail "could not make the hand-off store"
  handoffs_q "insert into handoffs (at, space, card, step, status, next) values
    ('2026-01-01T10:00:00Z', 'demo', 'ABC-1', 'pr', 'needs-human', null),
    ('2026-01-01T10:00:00Z', 'demo', 'ABC-2', 'pr', 'needs-human', null),
    ('2026-01-01T10:10:00Z', 'demo', 'ABC-2', 'pr', 'done', 'merged'),
    ('2026-01-01T10:10:00Z', 'demo', 'ABC-4', 'pr', 'done', 'merged'),
    ('2026-01-01T10:10:00Z', 'demo', 'ABC-5', 'pr', 'done', 'merged'),
    ('2026-01-01T10:20:00Z', 'demo', 'ABC-5', 'new', 'done', 'define');" >/dev/null
  # In cents: today's, and the week's, which holds yesterday's unless today
  # is Monday, when Monday's is today's too.
  local day=445 week=495 cards=4
  [ "$wd" != 1 ] || day=495
  [ "$wd" = 1 ] || week=695 cards=5
  view=$(usage_json)
  jq -e --argjson day "$day" --arg daytext "$(dollars "$day")" '.spend.today
    == {usd: ($day / 100), text: $daytext, top: {space: "demo", card: "ABC-1", usd: 3.1, text: "$3.10"}}' <<< "$view" >/dev/null ||
    fail "in $TZ on weekday $wd, today's spend is not $(dollars "$day"), most of it ABC-1's: $(jq -c .spend.today <<< "$view")"
  jq -e --argjson week "$week" --arg weektext "$(dollars "$week")" --arg monday "$monday" --argjson cards "$cards" '.spend.week
    == {usd: ($week / 100), text: $weektext, from: $monday, cards: $cards, merged: 1}' <<< "$view" >/dev/null ||
    fail "in $TZ on weekday $wd, the week's spend is not $(dollars "$week") from $monday for $cards cards, 1 merged: $(jq -c .spend.week <<< "$view")"
  out=$("$E" usage 2>&1) || fail "usage exited non-zero: $out"
  printf '%s\n' "$out" | grep -qxF "Spent on the API key today: $(dollars "$day"), most of it on ABC-1 in demo (\$3.10)" ||
    fail "usage does not give today's spend: $out"
  printf '%s\n' "$out" | grep -qxF "Spent on the API key this week, from Monday $monday: $(dollars "$week"), on $cards cards, 1 of them merged" ||
    fail "usage does not give the week's spend: $out"
  # On the subscription there is none, whatever the cost file holds.
  "$E" billing subscription >/dev/null || fail "billing subscription exited non-zero"
  view=$(usage_json)
  jq -e '.spend == null and has("spend")' <<< "$view" >/dev/null || fail "usage --json gives a spend on the subscription: $view"
  out=$("$E" usage 2>&1) || fail "usage exited non-zero on the subscription: $out"
  case $out in *'Spent on the API key'*) fail "usage gives a spend on the subscription: $out" ;; esac
}

COST_CASES="usage_record_counts_a_session_from_its_first_reading usage_record_counts_each_turn_once
  usage_record_never_stops_an_agent usage_gives_the_spend_on_the_api_key"

CASES="usage_record_saves_both_limits usage_record_replaces_the_last_reading
  usage_record_keeps_the_reading_without_limits usage_record_writes_a_whole_file
  usage_with_no_reading_says_so usage_shows_a_reset_limit_as_reset usage_says_how_old_the_reading_is
  usage_says_when_each_limit_resets usage_refuses_anything_else usage_needs_jq
  usage_says_billing_is_on_the_api usage_mod_asks_ocnus
  $COST_CASES"
