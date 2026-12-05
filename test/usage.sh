# Tests for the usage reading (cli/lib/usage.sh): `usage record`, which an
# agent's statusLine runs with the status line JSON on stdin, `usage` and
# `usage --json`, which say what the last reading holds, and the Usage
# section that draws it. Sourced by test/run.sh.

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
    five_hour: null, seven_day: null, note: "No reading yet"}' <<< "$view" >/dev/null ||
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
  for args in "nonsense" "--json --json" "record now" "--JSON"; do
    # shellcheck disable=SC2086
    out=$("$E" usage $args 2>&1 </dev/null) && fail "usage $args exited zero: $out"
    case $out in *"usage: ocnus usage [--json]"*) ;; *) fail "usage $args did not say what it takes: $out" ;; esac
  done
  [ ! -e "$(usage_file)" ] || fail "a refusal wrote a reading"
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

CASES="usage_record_saves_both_limits usage_record_replaces_the_last_reading
  usage_record_keeps_the_reading_without_limits usage_record_writes_a_whole_file
  usage_with_no_reading_says_so usage_shows_a_reset_limit_as_reset usage_says_how_old_the_reading_is
  usage_says_when_each_limit_resets usage_refuses_anything_else usage_needs_jq
  usage_says_billing_is_on_the_api usage_mod_asks_ocnus"
