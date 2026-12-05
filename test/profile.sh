# Tests for each agent profile's model and effort: the settings file and the
# `ocnus profile` command (cli/lib/settings.sh), and the settings button
# that shows and changes them in Herdr. Sourced by test/run.sh.

settings() { printf '%s' "$HOME/.config/ocnus/settings.json"; }

# Every value in the settings file, one profile to a line: its name, model
# and effort.
all_values() {
  jq -r '.profiles | to_entries[] | "\(.key) \(.value.model) \(.value.effort)"' "$(settings)" 2>&1 | LC_ALL=C sort
}

# A settings file holding the JSON given.
settings_file() {
  mkdir -p "$HOME/.config/ocnus"
  printf '%s\n' "$1" > "$(settings)"
}

# Run `profile set` with the arguments given, which it must refuse with a
# message holding $1, leaving the settings file byte for byte as it was.
refuses_set() {
  local want=$1 before out
  shift
  before=$(cksum < "$(settings)")
  if out=$("$E" profile set "$@" 2>&1); then fail "profile set $* exited zero: $out"; fi
  case $out in *"$want"*) ;; *) fail "profile set $* did not say it takes $want: $out" ;; esac
  [ "$(cksum < "$(settings)")" = "$before" ] || fail "profile set $* changed the file: $(cat "$(settings)")"
}

# --- showing them -----------------------------------------------------------

profile_ls_shows_each_profile() {
  "$E" install >/dev/null
  out=$("$E" profile ls) || fail "profile ls exited non-zero: $out"
  printf '%s\n' "$out" | grep -Eq '^write-up +opus +xhigh +task new$' || fail "no line for the write-up: $out"
  printf '%s\n' "$out" | grep -Eq '^build +opus +xhigh +task build$' || fail "no line for the build: $out"
  printf '%s\n' "$out" | grep -Eq '^reviewer +opus +xhigh +the ocnus-reviewer subagent$' || fail "no line for the reviewer: $out"
  printf '%s\n' "$out" | grep -Eq '^verifier +opus +xhigh +the ocnus-verifier subagent$' || fail "no line for the verifier: $out"
  [ "$(printf '%s\n' "$out" | grep -c '')" = 4 ] || fail "expected four lines: $out"
}

profile_ls_json_lists_profiles_models_and_efforts() {
  "$E" install >/dev/null
  out=$("$E" profile ls --json) || fail "profile ls --json exited non-zero: $out"
  [ "$(printf '%s\n' "$out" | grep -c '')" = 1 ] || fail "not one line: $out"
  printf '%s' "$out" | jq -e --arg f "$(settings)" '
    .file == $f
    and ([.profiles[] | .name] == ["write-up", "build", "reviewer", "verifier"])
    and ([.profiles[] | .model + " " + .effort] | unique == ["opus xhigh"])
    and ([.profiles[] | .for] == ["task new", "task build", "the ocnus-reviewer subagent", "the ocnus-verifier subagent"])
    and .models == ["fable", "opus", "sonnet", "haiku"]
    and .efforts == ["low", "medium", "high", "xhigh", "max"]' >/dev/null ||
    fail "the JSON does not list the profiles, models and efforts: $out"
}

# With no file, every profile is on the default, and the list says so.
profile_ls_defaults_with_no_file() {
  out=$("$E" profile ls) || fail "profile ls exited non-zero: $out"
  [ "$(printf '%s\n' "$out" | grep -Ec '^[a-z-]+ +opus +xhigh ')" = 4 ] || fail "not every profile is on opus at xhigh: $out"
  case $out in *"no $(settings)"*"ocnus update"*) ;; *) fail "did not say there is no file: $out" ;; esac
  out=$("$E" profile ls --json) || fail "profile ls --json exited non-zero: $out"
  printf '%s' "$out" | jq -e '[.profiles[] | .model + " " + .effort] == ["opus xhigh", "opus xhigh", "opus xhigh", "opus xhigh"]' >/dev/null ||
    fail "the JSON does not give the defaults: $out"
  [ ! -e "$(settings)" ] || fail "profile ls made the file"
}

# A profile, or a value, the file leaves out is the default.
profile_ls_defaults_a_missing_field() {
  settings_file '{"profiles":{"build":{"effort":"high"},"reviewer":{"model":"sonnet"}}}'
  out=$("$E" profile ls) || fail "profile ls exited non-zero: $out"
  printf '%s\n' "$out" | grep -Eq '^build +opus +high ' || fail "the build is not on opus at high: $out"
  printf '%s\n' "$out" | grep -Eq '^reviewer +sonnet +xhigh ' || fail "the reviewer is not on sonnet at xhigh: $out"
  printf '%s\n' "$out" | grep -Eq '^write-up +opus +xhigh ' || fail "the write-up is not on the defaults: $out"
  printf '%s\n' "$out" | grep -Eq '^verifier +opus +xhigh ' || fail "the verifier is not on the defaults: $out"
  settings_file '{}'
  out=$("$E" profile ls) || fail "profile ls exited non-zero with {}: $out"
  [ "$(printf '%s\n' "$out" | grep -Ec '^[a-z-]+ +opus +xhigh ')" = 4 ] || fail "{} is not every profile on the defaults: $out"
}

# A file that is not valid settings stops it, saying what is wrong.
profile_ls_says_what_is_wrong_with_the_file() {
  local body want
  while IFS='|' read -r body want; do
    settings_file "$body"
    if out=$("$E" profile ls 2>&1); then fail "profile ls exited zero with the file '$body': $out"; continue; fi
    case $out in *"$(settings) is not valid settings: $want"*) ;; *) fail "the file '$body' did not give '$want': $out" ;; esac
  done <<'EOF'
not json|it is not JSON
[1, 2]|it is not a JSON object
{"profiles":[]}|its "profiles" is not an object
{"profiles":{"planner":{"model":"opus"}}}|it names the profile "planner", which is not one of write-up, build, reviewer or verifier
{"profiles":{"build":"opus"}}|its profile "build" is a string, not an object
{"profiles":{"build":{"model":"gpt-5"}}}|the model of build is "gpt-5", which is not an alias (fable, opus, sonnet or haiku) or a full model name
{"profiles":{"build":{"model":7}}}|the model of build is 7
{"profiles":{"build":{"effort":"extreme"}}}|the effort of build is "extreme", which is not low, medium, high, xhigh or max
{} {}|it holds more than one JSON value
EOF
  : > "$(settings)"
  out=$("$E" profile ls 2>&1) && fail "profile ls exited zero with an empty file"
  case $out in *"is not valid settings: it is empty"*) ;; *) fail "an empty file did not say so: $out" ;; esac
}

# --- changing them ----------------------------------------------------------

profile_set_changes_one_value() {
  "$E" install >/dev/null
  before=$(all_values)
  out=$("$E" profile set build effort high) || fail "profile set exited non-zero: $out"
  case $out in *"build"*"effort is high"*"task build"*) ;; *) fail "did not say what changed and what it reaches: $out" ;; esac
  want=$(printf '%s\n' "$before" | sed 's/^build opus xhigh$/build opus high/')
  [ "$(all_values)" = "$want" ] || fail "the file is not the build at high with the rest as it was: $(cat "$(settings)")"
  out=$("$E" profile ls)
  printf '%s\n' "$out" | grep -Eq '^build +opus +high +task build$' || fail "profile ls does not show the change: $out"
  "$E" profile set write-up model sonnet >/dev/null || fail "profile set of the write-up's model exited non-zero"
  out=$("$E" profile ls)
  printf '%s\n' "$out" | grep -Eq '^write-up +sonnet +xhigh ' || fail "profile ls does not show the write-up on sonnet: $out"
  printf '%s\n' "$out" | grep -Eq '^build +opus +high ' || fail "the second change undid the first: $out"
}

# With no file yet, the change makes one that names every profile.
profile_set_makes_a_missing_file() {
  "$E" profile set verifier effort low >/dev/null || fail "profile set exited non-zero with no file"
  [ "$(all_values)" = "$(printf '%s\n' 'build opus xhigh' 'reviewer opus xhigh' 'verifier opus low' 'write-up opus xhigh')" ] ||
    fail "the file made is not the defaults with the verifier at low: $(cat "$(settings)" 2>&1)"
}

profile_set_takes_a_full_model_name() {
  "$E" install >/dev/null
  local m
  for m in claude-opus-5-5 'claude-sonnet-5-5[1m]' claude-haiku-4.5-20251001 fable haiku; do
    "$E" profile set build model "$m" >/dev/null || fail "profile set refused the model $m"
    [ "$(jq -r '.profiles.build.model' "$(settings)")" = "$m" ] || fail "the file does not hold $m: $(cat "$(settings)")"
  done
  out=$("$E" profile ls --json)
  printf '%s' "$out" | jq -e '.profiles[1].model == "haiku"' >/dev/null || fail "profile ls --json does not show it: $out"
}

profile_set_refuses_an_unknown_effort() {
  "$E" install >/dev/null
  local e
  for e in extreme HIGH '' 'high ' 'low medium'; do refuses_set 'low, medium, high, xhigh or max' build effort "$e"; done
}

profile_set_refuses_an_unknown_model() {
  "$E" install >/dev/null
  local m
  for m in gpt-5 Opus claude- claude-Opus-5 'claude-opus-5-5[2m]' 'opus;rm' '' 'opus sonnet' ../opus; do
    refuses_set 'an alias (fable, opus, sonnet or haiku) or a full model name' build model "$m"
  done
}

profile_set_refuses_an_unknown_profile() {
  "$E" install >/dev/null
  local p
  for p in planner Build '' 'write-up build' ocnus-build; do
    refuses_set 'write-up, build, reviewer or verifier' "$p" effort high
  done
  refuses_set 'model or effort' build temperature high
  refuses_set 'usage: ocnus profile set' build effort
  refuses_set 'usage: ocnus profile set' build effort high extra
}

# A broken file is not mended by a change on top of it.
profile_set_refuses_a_broken_file() {
  settings_file '{"profiles":{"planner":{}}}'
  refuses_set 'it names the profile "planner"' build effort high
}

# On a clone, a change to the reviewer's or the verifier's writes its file
# again, and leaves the other one as it was.
profile_set_rewrites_the_reviewer() {
  stub_core
  "$E" install >/dev/null
  local ag=$HOME/.claude/agents verifier
  verifier=$(cat "$ag/ocnus-verifier.md")
  out=$("$E" profile set reviewer model sonnet) || fail "profile set exited non-zero: $out"
  grep -qx 'model: sonnet' "$ag/ocnus-reviewer.md" || fail "the reviewer is not on sonnet: $(cat "$ag/ocnus-reviewer.md")"
  grep -qx 'effort: xhigh' "$ag/ocnus-reviewer.md" || fail "the reviewer's effort changed: $(cat "$ag/ocnus-reviewer.md")"
  [ "$(cat "$ag/ocnus-verifier.md")" = "$verifier" ] || fail "the verifier was changed"
  case $out in *"wrote    agents/ocnus-reviewer.md (sonnet, xhigh effort)"*) ;; *) fail "did not say it wrote the reviewer: $out" ;; esac
  "$E" profile set verifier effort max >/dev/null || fail "profile set of the verifier exited non-zero"
  grep -qx 'effort: max' "$ag/ocnus-verifier.md" || fail "the verifier is not at max: $(cat "$ag/ocnus-verifier.md")"
  "$E" status >/dev/null || fail "status exited non-zero after the changes"
}

profile_needs_jq() {
  "$E" install >/dev/null
  hide_cmd jq
  out=$("$E" profile ls 2>&1) && fail "profile ls exited zero without jq: $out"
  case $out in *"jq is not installed"*) ;; *) fail "did not say jq is missing: $out" ;; esac
  refuses_set 'jq is not installed' build effort high
}

# --- archiving merged cards -------------------------------------------------

# Whether `linear archive` and its --json form both say archiving is $1 (on
# or off), the JSON naming the settings file.
archive_says() {
  local want=$1 json=false out
  [ "$want" = off ] || json=true
  out=$("$E" linear archive 2>&1) || { fail "linear archive exited non-zero: $out"; return; }
  case $out in "Archiving is $want"*) ;; *) fail "linear archive did not say archiving is $want: $out" ;; esac
  out=$("$E" linear archive --json 2>&1) || { fail "linear archive --json exited non-zero: $out"; return; }
  [ "$(printf '%s\n' "$out" | grep -c '')" = 1 ] || fail "linear archive --json is not one line: $out"
  printf '%s' "$out" | jq -e --arg f "$(settings)" --argjson on "$json" '.file == $f and .archive == $on' >/dev/null ||
    fail "linear archive --json does not say $json for $(settings): $out"
}

# Run `linear archive` with the arguments given, which it must refuse with a
# message holding $1, leaving the settings file byte for byte as it was.
refuses_archive() {
  local want=$1 before out
  shift
  before=$(cksum < "$(settings)")
  if out=$("$E" linear archive "$@" 2>&1); then fail "linear archive $* exited zero: $out"; fi
  case $out in *"$want"*) ;; *) fail "linear archive $* did not say $want: $out" ;; esac
  [ "$(cksum < "$(settings)")" = "$before" ] || fail "linear archive $* changed the file: $(cat "$(settings)")"
}

# Archiving is off with no file, and with the file install makes, which has
# no "archive" in it; update adds none either.
linear_archive_is_off_by_default() {
  archive_says off
  [ ! -e "$(settings)" ] || fail "linear archive made the file"
  "$E" install >/dev/null
  archive_says off
  jq -e 'has("archive") | not' "$(settings)" >/dev/null || fail "install wrote \"archive\": $(cat "$(settings)")"
  "$E" update --no-pull >/dev/null || fail "update exited non-zero"
  archive_says off
  jq -e 'has("archive") | not' "$(settings)" >/dev/null || fail "update wrote \"archive\": $(cat "$(settings)")"
}

# on and off set "archive" in the file, and every profile stays as it was.
linear_archive_on_and_off_keep_the_profiles() {
  "$E" install >/dev/null
  "$E" profile set build effort high >/dev/null || fail "could not set the build's effort to start from"
  "$E" profile set reviewer model sonnet >/dev/null || fail "could not set the reviewer's model to start from"
  local before
  before=$(jq -c '.profiles' "$(settings)")
  out=$("$E" linear archive on) || fail "linear archive on exited non-zero: $out"
  case $out in "Archiving is on"*) ;; *) fail "linear archive on did not say archiving is on: $out" ;; esac
  [ "$(jq -c '.archive' "$(settings)")" = true ] || fail "the file does not hold \"archive\": true: $(cat "$(settings)")"
  [ "$(jq -c '.profiles' "$(settings)")" = "$before" ] || fail "linear archive on changed the profiles: $(cat "$(settings)")"
  archive_says on
  out=$("$E" linear archive off) || fail "linear archive off exited non-zero: $out"
  case $out in "Archiving is off"*) ;; *) fail "linear archive off did not say archiving is off: $out" ;; esac
  [ "$(jq -c '.archive' "$(settings)")" = false ] || fail "the file does not hold \"archive\": false: $(cat "$(settings)")"
  [ "$(jq -c '.profiles' "$(settings)")" = "$before" ] || fail "linear archive off changed the profiles: $(cat "$(settings)")"
  archive_says off
  "$E" profile ls >/dev/null || fail "profile ls exited non-zero after the changes"
}

# With no file yet, turning it on makes one, with every profile on the
# defaults.
linear_archive_on_makes_a_missing_file() {
  "$E" linear archive on >/dev/null || fail "linear archive on exited non-zero with no file"
  [ "$(jq -c '.archive' "$(settings)" 2>&1)" = true ] || fail "the file made does not hold \"archive\": true: $(cat "$(settings)" 2>&1)"
  [ "$(all_values)" = "$(printf '%s\n' 'build opus xhigh' 'reviewer opus xhigh' 'verifier opus xhigh' 'write-up opus xhigh')" ] ||
    fail "the file made does not name every profile on the defaults: $(cat "$(settings)" 2>&1)"
  archive_says on
}

# Anything but on or off, or nothing, is refused, and the file is left as it
# was.
linear_archive_refuses_anything_else() {
  "$E" install >/dev/null
  local v
  for v in yes true ON On 1 '' 'on off' --on; do refuses_archive 'on or off' "$v"; done
  refuses_archive 'usage: ocnus linear archive' on --json
  refuses_archive 'usage: ocnus linear archive' --json on
  refuses_archive 'usage: ocnus linear archive' on off
  "$E" linear archive on >/dev/null
  refuses_archive 'on or off' yes
  [ "$(jq -c '.archive' "$(settings)")" = true ] || fail "a refusal undid the setting: $(cat "$(settings)")"
}

# An "archive" that is not true or false makes the file not valid settings:
# linear archive and status say so, and nothing mends it on top.
linear_archive_says_a_broken_value() {
  stub_core
  "$E" install >/dev/null
  local body want
  while IFS='|' read -r body want; do
    settings_file "$body"
    if out=$("$E" linear archive 2>&1); then fail "linear archive exited zero with the file '$body': $out"; continue; fi
    case $out in *"$(settings) is not valid settings: $want"*) ;; *) fail "the file '$body' did not give '$want': $out" ;; esac
    if out=$("$E" status 2>&1); then fail "status exited zero with the file '$body'"; fi
    case $out in *"problem    $(settings) is not valid settings: $want"*) ;; *) fail "status did not report '$want': $out" ;; esac
    refuses_archive "$want" on
  done <<'EOF'
{"archive":"yes"}|its "archive" is "yes", which is not true or false
{"archive":1,"profiles":{}}|its "archive" is 1, which is not true or false
{"archive":null}|its "archive" is null, which is not true or false
EOF
  settings_file '{"archive":true,"profiles":{"build":{"effort":"high"}}}'
  "$E" status >/dev/null || fail "status reported a file with \"archive\": true"
  "$E" profile ls >/dev/null || fail "profile ls refused a file with \"archive\": true"
}

linear_archive_needs_jq() {
  "$E" install >/dev/null
  hide_cmd jq
  out=$("$E" linear archive 2>&1) && fail "linear archive exited zero without jq: $out"
  case $out in *"jq is not installed"*) ;; *) fail "did not say jq is missing: $out" ;; esac
  refuses_archive 'jq is not installed' on
}

# --- how test runs use the processors ---------------------------------------

# Whether `ocnus tests` and its --json form both say the test runs $1:
# share or queue, the JSON naming the settings file.
tests_says() {
  local want out
  case $1 in
    share) want='Test runs share the processors' ;;
    queue) want='Test runs go one at a time' ;;
  esac
  out=$("$E" tests 2>&1) || { fail "tests exited non-zero: $out"; return; }
  case $out in "$want:"*) ;; *) fail "tests did not say '$want': $out" ;; esac
  out=$("$E" tests --json 2>&1) || { fail "tests --json exited non-zero: $out"; return; }
  [ "$(printf '%s\n' "$out" | grep -c '')" = 1 ] || fail "tests --json is not one line: $out"
  printf '%s' "$out" | jq -e --arg f "$(settings)" --arg v "$1" '.file == $f and .tests == $v and length == 2' >/dev/null ||
    fail "tests --json does not say $1 for $(settings): $out"
}

# Run `tests` with the arguments given, which it must refuse with a message
# holding $1, leaving the settings file byte for byte as it was.
refuses_tests() {
  local want=$1 before out
  shift
  before=$(cksum < "$(settings)")
  if out=$("$E" tests "$@" 2>&1); then fail "tests $* exited zero: $out"; fi
  case $out in *"$want"*) ;; *) fail "tests $* did not say $want: $out" ;; esac
  [ "$(cksum < "$(settings)")" = "$before" ] || fail "tests $* changed the file: $(cat "$(settings)")"
}

# The runs share with no file, and with the file install makes, which has no
# "tests" in it; update adds none either.
tests_share_by_default() {
  tests_says share
  [ ! -e "$(settings)" ] || fail "tests made the file"
  "$E" install >/dev/null
  tests_says share
  jq -e 'has("tests") | not' "$(settings)" >/dev/null || fail "install wrote \"tests\": $(cat "$(settings)")"
  "$E" update --no-pull >/dev/null || fail "update exited non-zero"
  tests_says share
  jq -e 'has("tests") | not' "$(settings)" >/dev/null || fail "update wrote \"tests\": $(cat "$(settings)")"
}

# share and queue set "tests" in the file, and every profile, and "archive",
# stay as they were.
tests_share_and_queue_keep_the_rest() {
  "$E" install >/dev/null
  "$E" profile set build effort high >/dev/null || fail "could not set the build's effort to start from"
  "$E" linear archive on >/dev/null || fail "could not turn archiving on to start from"
  local before
  before=$(jq -c '{profiles, archive}' "$(settings)")
  out=$("$E" tests queue) || fail "tests queue exited non-zero: $out"
  case $out in "Test runs go one at a time now"*) ;; *) fail "tests queue did not say the runs go one at a time: $out" ;; esac
  [ "$(jq -c '.tests' "$(settings)")" = '"queue"' ] || fail "the file does not hold \"tests\": \"queue\": $(cat "$(settings)")"
  [ "$(jq -c '{profiles, archive}' "$(settings)")" = "$before" ] || fail "tests queue changed the rest: $(cat "$(settings)")"
  tests_says queue
  out=$("$E" tests share) || fail "tests share exited non-zero: $out"
  case $out in "Test runs share the processors now"*) ;; *) fail "tests share did not say the runs share: $out" ;; esac
  [ "$(jq -c '.tests' "$(settings)")" = '"share"' ] || fail "the file does not hold \"tests\": \"share\": $(cat "$(settings)")"
  [ "$(jq -c '{profiles, archive}' "$(settings)")" = "$before" ] || fail "tests share changed the rest: $(cat "$(settings)")"
  tests_says share
  "$E" profile ls >/dev/null || fail "profile ls exited non-zero after the changes"
  archive_says on
}

# With no file yet, queue makes one, with every profile on the defaults.
tests_queue_makes_a_missing_file() {
  "$E" tests queue >/dev/null || fail "tests queue exited non-zero with no file"
  [ "$(jq -c '.tests' "$(settings)" 2>&1)" = '"queue"' ] || fail "the file made does not hold \"tests\": \"queue\": $(cat "$(settings)" 2>&1)"
  [ "$(all_values)" = "$(printf '%s\n' 'build opus xhigh' 'reviewer opus xhigh' 'verifier opus xhigh' 'write-up opus xhigh')" ] ||
    fail "the file made does not name every profile on the defaults: $(cat "$(settings)" 2>&1)"
  tests_says queue
}

# Anything but share or queue, or nothing, is refused, naming both, and the
# file is left as it was.
tests_refuses_anything_else() {
  "$E" install >/dev/null
  local v
  for v in Share QUEUE one-at-a-time on true '' 'share queue' --share --JSON json; do refuses_tests 'share or queue' "$v"; done
  refuses_tests 'usage: ocnus tests [share|queue|--json]' share queue
  refuses_tests 'usage: ocnus tests [share|queue|--json]' queue --json
  refuses_tests 'usage: ocnus tests [share|queue|--json]' --json queue
  refuses_tests 'usage: ocnus tests [share|queue|--json]' --json --json
  "$E" tests queue >/dev/null
  refuses_tests 'share or queue' yes
  [ "$(jq -c '.tests' "$(settings)")" = '"queue"' ] || fail "a refusal undid the setting: $(cat "$(settings)")"
}

# A "tests" that is not share or queue makes the file not valid settings:
# tests, tests --json and status say so, and nothing mends it on top.
tests_says_a_broken_value() {
  stub_core
  "$E" install >/dev/null
  local body want plain
  while IFS='|' read -r body want; do
    settings_file "$body"
    if out=$("$E" tests 2>&1); then fail "tests exited zero with the file '$body': $out"; continue; fi
    case $out in *"$(settings) is not valid settings: $want"*) ;; *) fail "the file '$body' did not give '$want': $out" ;; esac
    plain=$out
    if out=$("$E" tests --json 2>&1); then fail "tests --json exited zero with the file '$body': $out"; fi
    [ "$out" = "$plain" ] || fail "tests --json did not refuse the file '$body' as tests does: $out"
    if out=$("$E" status 2>&1); then fail "status exited zero with the file '$body'"; fi
    case $out in *"problem    $(settings) is not valid settings: $want"*) ;; *) fail "status did not report '$want': $out" ;; esac
    refuses_tests "$want" queue
  done <<'EOF'
{"tests":"one"}|its "tests" is "one", which is not share or queue
{"tests":"Queue","profiles":{}}|its "tests" is "Queue", which is not share or queue
{"tests":true}|its "tests" is true, which is not share or queue
{"tests":null}|its "tests" is null, which is not share or queue
EOF
  settings_file '{"tests":"queue","archive":true,"profiles":{"build":{"effort":"high"}}}'
  "$E" status >/dev/null || fail "status reported a file with \"tests\": \"queue\""
  "$E" profile ls >/dev/null || fail "profile ls refused a file with \"tests\": \"queue\""
  archive_says on
  tests_says queue
}

tests_needs_jq() {
  "$E" install >/dev/null
  hide_cmd jq
  out=$("$E" tests 2>&1) && fail "tests exited zero without jq: $out"
  case $out in *"jq is not installed"*) ;; *) fail "did not say jq is missing: $out" ;; esac
  refuses_tests 'jq is not installed' queue
}

# --- the breakdown approval -------------------------------------------------

# Whether `approval` and its --json form both say the breakdown approval is
# $1 (on or off), the JSON naming the settings file.
approval_says() {
  local want=$1 json=false out
  [ "$want" = off ] || json=true
  out=$("$E" approval 2>&1) || { fail "approval exited non-zero: $out"; return; }
  case $out in "The breakdown approval is $want:"*) ;; *) fail "approval did not say the breakdown approval is $want: $out" ;; esac
  out=$("$E" approval --json 2>&1) || { fail "approval --json exited non-zero: $out"; return; }
  [ "$(printf '%s\n' "$out" | grep -c '')" = 1 ] || fail "approval --json is not one line: $out"
  printf '%s' "$out" | jq -e --arg f "$(settings)" --argjson on "$json" \
    '.file == $f and .approval == {"breakdown": $on}' >/dev/null ||
    fail "approval --json does not say $json for $(settings): $out"
}

# Run `approval` with the arguments given, which it must refuse with a
# message holding $1, leaving the settings file byte for byte as it was.
refuses_approval() {
  local want=$1 before out
  shift
  before=$(cksum < "$(settings)")
  if out=$("$E" approval "$@" 2>&1); then fail "approval $* exited zero: $out"; fi
  case $out in *"$want"*) ;; *) fail "approval $* did not say $want: $out" ;; esac
  [ "$(cksum < "$(settings)")" = "$before" ] || fail "approval $* changed the file: $(cat "$(settings)")"
}

# The breakdown approval is on with no file, and with the file install
# makes, which has no "approval" in it; update adds none either.
approval_is_on_by_default() {
  approval_says on
  [ ! -e "$(settings)" ] || fail "approval made the file"
  "$E" install >/dev/null
  approval_says on
  jq -e 'has("approval") | not' "$(settings)" >/dev/null || fail "install wrote \"approval\": $(cat "$(settings)")"
  "$E" update --no-pull >/dev/null || fail "update exited non-zero"
  approval_says on
  jq -e 'has("approval") | not' "$(settings)" >/dev/null || fail "update wrote \"approval\": $(cat "$(settings)")"
}

# --breakdown off and on set "approval" in the file, and the profiles,
# "archive" and "tests" stay as they were.
approval_off_and_on_keep_the_rest() {
  "$E" install >/dev/null
  "$E" profile set build effort high >/dev/null || fail "could not set the build's effort to start from"
  "$E" linear archive on >/dev/null || fail "could not turn archiving on to start from"
  "$E" tests queue >/dev/null || fail "could not have the test runs queue to start from"
  local before
  before=$(jq -c '{profiles, archive, tests}' "$(settings)")
  out=$("$E" approval --breakdown off) || fail "approval --breakdown off exited non-zero: $out"
  case $out in "The breakdown approval is off now."*) ;; *) fail "approval --breakdown off did not say it is off: $out" ;; esac
  [ "$(jq -c '.approval' "$(settings)")" = '{"breakdown":false}' ] ||
    fail "the file does not hold \"approval\": {\"breakdown\": false}: $(cat "$(settings)")"
  [ "$(jq -c '{profiles, archive, tests}' "$(settings)")" = "$before" ] || fail "approval --breakdown off changed the rest: $(cat "$(settings)")"
  approval_says off
  out=$("$E" approval --breakdown on) || fail "approval --breakdown on exited non-zero: $out"
  case $out in "The breakdown approval is on now."*) ;; *) fail "approval --breakdown on did not say it is on: $out" ;; esac
  [ "$(jq -c '.approval' "$(settings)")" = '{"breakdown":true}' ] ||
    fail "the file does not hold \"approval\": {\"breakdown\": true}: $(cat "$(settings)")"
  [ "$(jq -c '{profiles, archive, tests}' "$(settings)")" = "$before" ] || fail "approval --breakdown on changed the rest: $(cat "$(settings)")"
  approval_says on
  "$E" profile ls >/dev/null || fail "profile ls exited non-zero after the changes"
  archive_says on
  tests_says queue
}

# With no file yet, turning it off makes one, with every profile on the
# defaults.
approval_off_makes_a_missing_file() {
  "$E" approval --breakdown off >/dev/null || fail "approval --breakdown off exited non-zero with no file"
  [ "$(jq -c '.approval' "$(settings)" 2>&1)" = '{"breakdown":false}' ] ||
    fail "the file made does not hold \"approval\": {\"breakdown\": false}: $(cat "$(settings)" 2>&1)"
  [ "$(all_values)" = "$(printf '%s\n' 'build opus xhigh' 'reviewer opus xhigh' 'verifier opus xhigh' 'write-up opus xhigh')" ] ||
    fail "the file made does not name every profile on the defaults: $(cat "$(settings)" 2>&1)"
  approval_says off
}

# Anything but --breakdown on or off, --json or nothing is refused, naming
# what it takes, and the file is left as it was.
approval_refuses_anything_else() {
  "$E" install >/dev/null
  local takes='--breakdown on or --breakdown off, or nothing'
  local v
  for v in On ON yes true 1 Off '' 'on off'; do refuses_approval "$takes" --breakdown "$v"; done
  for v in on off yes --breakdown --on --Breakdown --plan --define nonsense ''; do refuses_approval "$takes" "$v"; done
  refuses_approval "$takes" --plan on
  refuses_approval "$takes" --plan off
  refuses_approval "$takes" on --breakdown
  refuses_approval "$takes" --json --breakdown
  refuses_approval "$takes" --breakdown off --json
  refuses_approval "$takes" --json --breakdown off
  refuses_approval "$takes" --breakdown off --plan on
  refuses_approval "$takes" --breakdown off extra
  "$E" approval --breakdown off >/dev/null
  refuses_approval "$takes" --breakdown yes
  [ "$(jq -c '.approval' "$(settings)")" = '{"breakdown":false}' ] || fail "a refusal undid the setting: $(cat "$(settings)")"
}

# An "approval" that is not an object, names an approval other than
# breakdown, or holds anything but true or false makes the file not valid
# settings: approval and status say so, and nothing mends it on top.
approval_says_a_broken_value() {
  stub_core
  "$E" install >/dev/null
  local body want
  while IFS='|' read -r body want; do
    settings_file "$body"
    if out=$("$E" approval 2>&1); then fail "approval exited zero with the file '$body': $out"; continue; fi
    case $out in *"$(settings) is not valid settings: $want"*) ;; *) fail "the file '$body' did not give '$want': $out" ;; esac
    if out=$("$E" approval --json 2>&1); then fail "approval --json exited zero with the file '$body': $out"; fi
    if out=$("$E" status 2>&1); then fail "status exited zero with the file '$body'"; fi
    case $out in *"problem    $(settings) is not valid settings: $want"*) ;; *) fail "status did not report '$want': $out" ;; esac
    refuses_approval "$want" --breakdown off
  done <<'EOF'
{"approval":"off"}|its "approval" is "off", which is not an object like {"breakdown":false}
{"approval":false,"profiles":{}}|its "approval" is false, which is not an object like {"breakdown":false}
{"approval":null}|its "approval" is null, which is not an object like {"breakdown":false}
{"approval":["breakdown"]}|its "approval" is ["breakdown"], which is not an object like {"breakdown":false}
{"approval":{"plan":false}}|its "approval" names "plan", which is not an approval: breakdown is the only one
{"approval":{"breakdown":false,"Breakdown":true}}|its "approval" names "Breakdown", which is not an approval: breakdown is the only one
{"approval":{"breakdown":"off"}}|its "approval" has "breakdown": "off", which is not true or false
{"approval":{"breakdown":0}}|its "approval" has "breakdown": 0, which is not true or false
{"approval":{"breakdown":null}}|its "approval" has "breakdown": null, which is not true or false
EOF
  settings_file '{"approval":{},"profiles":{}}'
  approval_says on
  settings_file '{"approval":{"breakdown":false},"tests":"queue","archive":true,"profiles":{"build":{"effort":"high"}}}'
  "$E" status >/dev/null || fail "status reported a file with \"approval\": {\"breakdown\": false}"
  "$E" profile ls >/dev/null || fail "profile ls refused a file with \"approval\": {\"breakdown\": false}"
  archive_says on
  tests_says queue
  approval_says off
}

approval_needs_jq() {
  "$E" install >/dev/null
  hide_cmd jq
  out=$("$E" approval 2>&1) && fail "approval exited zero without jq: $out"
  case $out in *"jq is not installed"*) ;; *) fail "did not say jq is missing: $out" ;; esac
  out=$("$E" approval --json 2>&1) && fail "approval --json exited zero without jq: $out"
  case $out in *"jq is not installed"*) ;; *) fail "--json did not say jq is missing: $out" ;; esac
  refuses_approval 'jq is not installed' --breakdown off
}

# --- billing ----------------------------------------------------------------

# An Anthropic API key for tests, and another one. No test reaches Anthropic.
ANTHROPIC_KEY=sk-ant-api03-Test0123456789_abc-DEF
OTHER_ANTHROPIC_KEY=sk-ant-api03-Exported9876543210

# The Anthropic key the env file holds, or nothing.
anthropic_key_in_file() { sed -n 's/^ANTHROPIC_API_KEY=//p' "$(env_file)" 2>/dev/null; }

# Whether `billing` and its --json form both say every agent runs on $1
# (subscription or api), and the JSON that a key is saved, $2 (true or
# false), naming the settings file.
billing_says() {
  local want=$1 key=${2:-false} said='the API' out
  [ "$want" = api ] || said='the subscription'
  out=$("$E" billing 2>&1) || { fail "billing exited non-zero: $out"; return; }
  case $out in "Billing is on $said:"*) ;; *) fail "billing did not say it is on $said: $out" ;; esac
  case $out in *"$ANTHROPIC_KEY"*) fail "billing printed the key: $out" ;; esac
  out=$("$E" billing --json 2>&1) || { fail "billing --json exited non-zero: $out"; return; }
  [ "$(printf '%s\n' "$out" | grep -c '')" = 1 ] || fail "billing --json is not one line: $out"
  printf '%s' "$out" | jq -e --arg f "$(settings)" --arg v "$want" --argjson key "$key" \
    '.file == $f and .billing == $v and .key == $key and length == 3' >/dev/null ||
    fail "billing --json does not say $want with key $key for $(settings): $out"
}

# Run `billing` with the arguments given, which it must refuse with a message
# holding $1, leaving the settings file byte for byte as it was.
refuses_billing() {
  local want=$1 before out
  shift
  before=$(cksum < "$(settings)")
  if out=$("$E" billing "$@" 2>&1); then fail "billing $* exited zero: $out"; fi
  case $out in *"$want"*) ;; *) fail "billing $* did not say $want: $out" ;; esac
  [ "$(cksum < "$(settings)")" = "$before" ] || fail "billing $* changed the file: $(cat "$(settings)")"
}

# The key is read from stdin, and saved as one line of the env file, which
# keeps its other lines, an older key's line going, and is readable by its
# owner alone. It is never printed.
billing_key_saves_the_key() {
  mkdir -p "$HOME/.config/ocnus"
  printf '%s\n' '# mine' "LINEAR_API_KEY=$KEY" 'ANTHROPIC_API_KEY=sk-ant-old' 'OCNUS_HARNESS=codex' > "$(env_file)"
  chmod 644 "$(env_file)"
  out=$(printf '%s\n' "$ANTHROPIC_KEY" | "$E" billing key 2>&1) || fail "billing key exited non-zero: $out"
  case $out in *"$ANTHROPIC_KEY"*) fail "printed the key: $out" ;; esac
  case $out in *"$(env_file)"*) ;; *) fail "did not say where the key was saved: $out" ;; esac
  want=$(printf '%s\n' '# mine' "LINEAR_API_KEY=$KEY" 'OCNUS_HARNESS=codex' "ANTHROPIC_API_KEY=$ANTHROPIC_KEY")
  [ "$(cat "$(env_file)" 2>&1)" = "$want" ] || fail "the env file holds: $(cat "$(env_file)" 2>&1)"
  case $(ls -l "$(env_file)" 2>&1) in
    -rw-------*) ;;
    *) fail "others can read the env file: $(ls -l "$(env_file)" 2>&1)" ;;
  esac
  # With no file yet, it makes one, holding the key alone.
  rm -f "$(env_file)"
  printf '%s\n' "$ANTHROPIC_KEY" | "$E" billing key >/dev/null 2>&1 || fail "billing key exited non-zero with no env file"
  [ "$(cat "$(env_file)" 2>&1)" = "ANTHROPIC_API_KEY=$ANTHROPIC_KEY" ] || fail "the env file made holds: $(cat "$(env_file)" 2>&1)"
  case $(ls -l "$(env_file)" 2>&1) in
    -rw-------*) ;;
    *) fail "others can read the env file made: $(ls -l "$(env_file)" 2>&1)" ;;
  esac
  billing_says subscription true
}

# The key is never an argument, where the shell's history and ps would show
# it: an argument after key is refused, without being printed, and nothing is
# saved.
billing_key_refuses_an_argument() {
  local args
  for args in "$ANTHROPIC_KEY" "--print $ANTHROPIC_KEY" "$ANTHROPIC_KEY --print" '--json'; do
    # shellcheck disable=SC2086
    out=$(printf '%s\n' "$ANTHROPIC_KEY" | "$E" billing key $args 2>&1) && fail "billing key $args exited zero"
    case $out in *'it asks for the key, or reads it from stdin; the key is never an argument'*) ;; *) fail "billing key $args did not say how the key is given: $out" ;; esac
    case $out in *"$ANTHROPIC_KEY"*) fail "printed the key: $out" ;; esac
  done
  [ ! -e "$(env_file)" ] || fail "saved something: $(cat "$(env_file)")"
}

# Only an Anthropic API key is saved: sk-ant- and then letters, digits, - and
# _. Anything else is refused, and the file is left as it was.
billing_key_refuses_what_is_not_a_key() {
  local k before
  mkdir -p "$HOME/.config/ocnus"
  printf '%s\n' "ANTHROPIC_API_KEY=$ANTHROPIC_KEY" > "$(env_file)"
  before=$(cksum < "$(env_file)")
  for k in '' '   ' 'sk-ant-' "$KEY" 'sk-proj-abc' 'two words' 'sk-ant-two words' 'sk-ant-quote"d' "sk-ant-it's" \
      'sk-ant-back\slash' 'sk-ant-a#b' 'sk-ant-a=b' 'SK-ANT-abc'; do
    out=$(printf '%s\n' "$k" | "$E" billing key 2>&1) && fail "accepted the key '$k'"
    case $out in *'not an Anthropic API key'* | *'no key was given'*) ;; *) fail "did not say '$k' is not a key: $out" ;; esac
  done
  [ "$(cksum < "$(env_file)")" = "$before" ] || fail "changed the env file: $(cat "$(env_file)")"
  # A key pasted with spaces or a line ending around it is the key.
  printf '  %s \r\n' "$ANTHROPIC_KEY" | "$E" billing key >/dev/null 2>&1 || fail "refused a key with spaces around it"
  [ "$(anthropic_key_in_file)" = "$ANTHROPIC_KEY" ] || fail "the env file holds: $(cat -v "$(env_file)")"
}

# A linked env file is left alone, as `linear key` leaves it, before the key
# is asked for.
billing_key_leaves_a_linked_env_file_alone() {
  mkdir -p "$HOME/.config/ocnus" "$TMP/dotfiles"
  echo 'OCNUS_HARNESS=codex' > "$TMP/dotfiles/env"
  ln -s "$TMP/dotfiles/env" "$(env_file)"
  out=$(printf '%s\n' "$ANTHROPIC_KEY" | "$E" billing key 2>&1) && fail "exited zero for a linked env file"
  is_link_to "$(env_file)" "$TMP/dotfiles/env" || fail "the link was replaced"
  [ "$(cat "$TMP/dotfiles/env")" = 'OCNUS_HARNESS=codex' ] ||
    fail "the file it links to holds: $(cat "$TMP/dotfiles/env")"
  case $out in *"is a link"*"ANTHROPIC_API_KEY=<your key>"*) ;; *) fail "did not say the env file is a link, and the line to add: $out" ;; esac
  case $out in *"$ANTHROPIC_KEY"*) fail "printed the key: $out" ;; esac
}

# Every agent runs on the subscription with no file, and with the file
# install makes, which has no "billing" in it; update adds none either.
billing_is_subscription_by_default() {
  billing_says subscription
  [ ! -e "$(settings)" ] || fail "billing made the file"
  "$E" install >/dev/null
  billing_says subscription
  jq -e 'has("billing") | not' "$(settings)" >/dev/null || fail "install wrote \"billing\": $(cat "$(settings)")"
  "$E" update --no-pull >/dev/null || fail "update exited non-zero"
  billing_says subscription
  jq -e 'has("billing") | not' "$(settings)" >/dev/null || fail "update wrote \"billing\": $(cat "$(settings)")"
}

# api and subscription set "billing" in the file, and the profiles,
# "archive", "tests" and "approval" stay as they were. api with no key saved
# says that task new and task build stop until one is.
billing_api_and_subscription_keep_the_rest() {
  "$E" install >/dev/null
  "$E" profile set build effort high >/dev/null || fail "could not set the build's effort to start from"
  "$E" linear archive on >/dev/null || fail "could not turn archiving on to start from"
  "$E" tests queue >/dev/null || fail "could not have the test runs queue to start from"
  "$E" approval --breakdown off >/dev/null || fail "could not turn the breakdown approval off to start from"
  local before
  before=$(jq -c '{profiles, archive, tests, approval}' "$(settings)")
  out=$("$E" billing api) || fail "billing api exited non-zero: $out"
  case $out in "Billing is on the API now."*) ;; *) fail "billing api did not say it is on the API: $out" ;; esac
  case $out in *"ocnus billing key"*) ;; *) fail "billing api did not say how to save the key it needs: $out" ;; esac
  [ "$(jq -c '.billing' "$(settings)")" = '"api"' ] || fail "the file does not hold \"billing\": \"api\": $(cat "$(settings)")"
  [ "$(jq -c '{profiles, archive, tests, approval}' "$(settings)")" = "$before" ] || fail "billing api changed the rest: $(cat "$(settings)")"
  billing_says api
  out=$("$E" billing subscription) || fail "billing subscription exited non-zero: $out"
  case $out in "Billing is on the subscription now."*) ;; *) fail "billing subscription did not say it is on the subscription: $out" ;; esac
  [ "$(jq -c '.billing' "$(settings)")" = '"subscription"' ] || fail "the file does not hold \"billing\": \"subscription\": $(cat "$(settings)")"
  [ "$(jq -c '{profiles, archive, tests, approval}' "$(settings)")" = "$before" ] || fail "billing subscription changed the rest: $(cat "$(settings)")"
  billing_says subscription
  # With a key saved, api does not ask for one.
  printf '%s\n' "$ANTHROPIC_KEY" | "$E" billing key >/dev/null || fail "could not save a key"
  out=$("$E" billing api) || fail "billing api exited non-zero with a key saved: $out"
  case $out in *"ocnus billing key"*) fail "billing api asked for a key with one saved: $out" ;; esac
  case $out in *"$ANTHROPIC_KEY"*) fail "billing api printed the key: $out" ;; esac
  billing_says api true
  "$E" profile ls >/dev/null || fail "profile ls exited non-zero after the changes"
  archive_says on
  tests_says queue
  approval_says off
}

# With no file yet, api makes one, with every profile on the defaults.
billing_api_makes_a_missing_file() {
  "$E" billing api >/dev/null || fail "billing api exited non-zero with no file"
  [ "$(jq -c '.billing' "$(settings)" 2>&1)" = '"api"' ] || fail "the file made does not hold \"billing\": \"api\": $(cat "$(settings)" 2>&1)"
  [ "$(all_values)" = "$(printf '%s\n' 'build opus xhigh' 'reviewer opus xhigh' 'verifier opus xhigh' 'write-up opus xhigh')" ] ||
    fail "the file made does not name every profile on the defaults: $(cat "$(settings)" 2>&1)"
  billing_says api
}

# Anything but api, subscription, key or --json, or nothing, is refused,
# naming what it takes, and the file is left as it was.
billing_refuses_anything_else() {
  "$E" install >/dev/null
  local takes='api or subscription' v
  for v in API Api Subscription sub claude console on off true '' --api --JSON json 'api subscription'; do refuses_billing "$takes" "$v"; done
  refuses_billing 'usage: ocnus billing' api subscription
  refuses_billing 'usage: ocnus billing' api --json
  refuses_billing 'usage: ocnus billing' --json api
  refuses_billing 'usage: ocnus billing' --json --json
  refuses_billing 'usage: ocnus billing' subscription extra
  "$E" billing api >/dev/null
  refuses_billing "$takes" yes
  [ "$(jq -c '.billing' "$(settings)")" = '"api"' ] || fail "a refusal undid the setting: $(cat "$(settings)")"
}

# A "billing" that is not subscription or api makes the file not valid
# settings: billing, billing --json and status say so, and nothing mends it
# on top.
billing_says_a_broken_value() {
  stub_core
  "$E" install >/dev/null
  local body want plain
  while IFS='|' read -r body want; do
    settings_file "$body"
    if out=$("$E" billing 2>&1); then fail "billing exited zero with the file '$body': $out"; continue; fi
    case $out in *"$(settings) is not valid settings: $want"*) ;; *) fail "the file '$body' did not give '$want': $out" ;; esac
    plain=$out
    if out=$("$E" billing --json 2>&1); then fail "billing --json exited zero with the file '$body': $out"; fi
    [ "$out" = "$plain" ] || fail "billing --json did not refuse the file '$body' as billing does: $out"
    if out=$("$E" status 2>&1); then fail "status exited zero with the file '$body'"; fi
    case $out in *"problem    $(settings) is not valid settings: $want"*) ;; *) fail "status did not report '$want': $out" ;; esac
    refuses_billing "$want" api
  done <<'EOF'
{"billing":"API"}|its "billing" is "API", which is not subscription or api
{"billing":"console","profiles":{}}|its "billing" is "console", which is not subscription or api
{"billing":true}|its "billing" is true, which is not subscription or api
{"billing":null}|its "billing" is null, which is not subscription or api
{"billing":{"mode":"api"}}|its "billing" is {"mode":"api"}, which is not subscription or api
EOF
  # A file with "billing": "api" is valid settings. With a key saved, since
  # status lists api with none saved as a problem of its own.
  settings_file '{"billing":"api","approval":{"breakdown":false},"tests":"queue","archive":true,"profiles":{"build":{"effort":"high"}}}'
  printf '%s\n' "$ANTHROPIC_KEY" | "$E" billing key >/dev/null 2>&1 || fail "could not save a key"
  "$E" status >/dev/null || fail "status reported a file with \"billing\": \"api\""
  "$E" profile ls >/dev/null || fail "profile ls refused a file with \"billing\": \"api\""
  archive_says on
  tests_says queue
  approval_says off
  billing_says api true
}

billing_needs_jq() {
  "$E" install >/dev/null
  hide_cmd jq
  out=$("$E" billing 2>&1) && fail "billing exited zero without jq: $out"
  case $out in *"jq is not installed"*) ;; *) fail "did not say jq is missing: $out" ;; esac
  out=$("$E" billing --json 2>&1) && fail "billing --json exited zero without jq: $out"
  case $out in *"jq is not installed"*) ;; *) fail "--json did not say jq is missing: $out" ;; esac
  refuses_billing 'jq is not installed' api
}

# `billing key --print` is what claude's apiKeyHelper runs: it prints the
# saved key, whatever billing is set to now, so that an agent started on the
# API keeps it after a switch. A key exported in the shell never takes the
# saved one's place. With no key saved, it fails, printing nothing.
billing_key_print_ignores_the_mode() {
  "$E" install >/dev/null
  out=$("$E" billing key --print 2>"$TMP/err") && fail "billing key --print exited zero with no key saved: $out"
  [ -z "$out" ] || fail "billing key --print printed something with no key saved: $out"
  grep -qF 'ocnus billing key' "$TMP/err" || fail "did not say how to save a key: $(cat "$TMP/err")"
  printf '%s\n' "$ANTHROPIC_KEY" | "$E" billing key >/dev/null || fail "could not save a key"
  local mode
  for mode in api subscription; do
    "$E" billing "$mode" >/dev/null || fail "billing $mode exited non-zero"
    out=$("$E" billing key --print 2>&1) || fail "billing key --print exited non-zero on $mode: $out"
    [ "$out" = "$ANTHROPIC_KEY" ] || fail "billing key --print on $mode printed: $out"
    out=$(ANTHROPIC_API_KEY=$OTHER_ANTHROPIC_KEY "$E" billing key --print 2>&1) || fail "billing key --print exited non-zero with a key exported"
    [ "$out" = "$ANTHROPIC_KEY" ] || fail "billing key --print printed the exported key, not the saved one: $out"
  done
  # Nor does an exported key count as saved when none is.
  rm -f "$(env_file)"
  out=$(ANTHROPIC_API_KEY=$OTHER_ANTHROPIC_KEY "$E" billing key --print 2>/dev/null) &&
    fail "billing key --print took the exported key as saved: $out"
  [ -z "$out" ] || fail "billing key --print printed the exported key: $out"
  out=$(ANTHROPIC_API_KEY=$OTHER_ANTHROPIC_KEY "$E" billing --json 2>&1)
  printf '%s' "$out" | jq -e '.key == false' >/dev/null || fail "billing --json took the exported key as saved: $out"
}

# --- the chain --------------------------------------------------------------

# Whether `ocnus chain` and its --json form both say the chain is $1 (on or
# off), the JSON naming the settings file.
chain_says() {
  local want=$1 json=false out
  [ "$want" = off ] || json=true
  out=$("$E" chain 2>&1) || { fail "chain exited non-zero: $out"; return; }
  case $out in "The chain is $want:"*) ;; *) fail "chain did not say the chain is $want: $out" ;; esac
  out=$("$E" chain --json 2>&1) || { fail "chain --json exited non-zero: $out"; return; }
  [ "$(printf '%s\n' "$out" | grep -c '')" = 1 ] || fail "chain --json is not one line: $out"
  printf '%s' "$out" | jq -e --arg f "$(settings)" --argjson on "$json" '.file == $f and .chain == $on' >/dev/null ||
    fail "chain --json does not say $json for $(settings): $out"
}

# Run `chain` with the arguments given, which it must refuse with a message
# holding $1, leaving the settings file byte for byte as it was.
refuses_chain() {
  local want=$1 before out
  shift
  before=$(cksum < "$(settings)")
  if out=$("$E" chain "$@" 2>&1); then fail "chain $* exited zero: $out"; fi
  case $out in *"$want"*) ;; *) fail "chain $* did not say $want: $out" ;; esac
  [ "$(cksum < "$(settings)")" = "$before" ] || fail "chain $* changed the file: $(cat "$(settings)")"
}

# The chain is on with no file, and with the file install makes, which has no
# "chain" in it; update adds none either. Before this change there was no
# chain, and `ocnus chain` printed the help.
chain_is_on_by_default() {
  chain_says on
  [ ! -e "$(settings)" ] || fail "chain made the file"
  "$E" install >/dev/null
  chain_says on
  jq -e 'has("chain") | not' "$(settings)" >/dev/null || fail "install wrote \"chain\": $(cat "$(settings)")"
  "$E" update --no-pull >/dev/null || fail "update exited non-zero"
  chain_says on
  jq -e 'has("chain") | not' "$(settings)" >/dev/null || fail "update wrote \"chain\": $(cat "$(settings)")"
  case $("$E" help 2>&1) in
    *'ocnus chain [on|off|--json]'*) ;;
    *) fail "the help does not name ocnus chain" ;;
  esac
}

# off and on set "chain" in the file, and say what the watch does now, and
# every other setting stays as it was.
chain_off_and_on_keep_the_rest() {
  "$E" install >/dev/null
  "$E" profile set build effort high >/dev/null || fail "could not set the build's effort to start from"
  "$E" linear archive on >/dev/null || fail "could not turn archiving on to start from"
  "$E" tests queue >/dev/null || fail "could not have the test runs queue to start from"
  "$E" approval --breakdown off >/dev/null || fail "could not turn the breakdown approval off to start from"
  local before
  before=$(jq -c '{profiles, archive, tests, approval}' "$(settings)")
  out=$("$E" chain off) || fail "chain off exited non-zero: $out"
  case $out in "The chain is off now. ocnus's watch starts no card"*) ;; *) fail "chain off did not say the chain is off: $out" ;; esac
  [ "$(jq -c '.chain' "$(settings)")" = false ] || fail "the file does not hold \"chain\": false: $(cat "$(settings)")"
  [ "$(jq -c '{profiles, archive, tests, approval}' "$(settings)")" = "$before" ] || fail "chain off changed the rest: $(cat "$(settings)")"
  chain_says off
  case $("$E" chain) in *'ocnus task ready <space>'*'Turn it on with: ocnus chain on'*) ;; *) fail "chain, off, does not say how to start the ready cards and how to turn it on: $("$E" chain)" ;; esac
  out=$("$E" chain on) || fail "chain on exited non-zero: $out"
  case $out in "The chain is on now."*) ;; *) fail "chain on did not say the chain is on: $out" ;; esac
  [ "$(jq -c '.chain' "$(settings)")" = true ] || fail "the file does not hold \"chain\": true: $(cat "$(settings)")"
  [ "$(jq -c '{profiles, archive, tests, approval}' "$(settings)")" = "$before" ] || fail "chain on changed the rest: $(cat "$(settings)")"
  chain_says on
  case $("$E" chain) in *'Turn it off with: ocnus chain off'*) ;; *) fail "chain, on, does not say how to turn it off: $("$E" chain)" ;; esac
  "$E" profile ls >/dev/null || fail "profile ls exited non-zero after the changes"
  archive_says on
  tests_says queue
  approval_says off
}

# With no file yet, turning it off makes one, with every profile on the
# defaults.
chain_off_makes_a_missing_file() {
  "$E" chain off >/dev/null || fail "chain off exited non-zero with no file"
  [ "$(jq -c '.chain' "$(settings)" 2>&1)" = false ] || fail "the file made does not hold \"chain\": false: $(cat "$(settings)" 2>&1)"
  [ "$(all_values)" = "$(printf '%s\n' 'build opus xhigh' 'reviewer opus xhigh' 'verifier opus xhigh' 'write-up opus xhigh')" ] ||
    fail "the file made does not name every profile on the defaults: $(cat "$(settings)" 2>&1)"
  chain_says off
}

# Anything but on or off, or nothing, is refused, and the file is left as it
# was.
chain_refuses_anything_else() {
  "$E" install >/dev/null
  local v
  for v in yes true ON On 1 false '' 'on off' --on --off; do refuses_chain 'on or off' "$v"; done
  refuses_chain 'usage: ocnus chain' on --json
  refuses_chain 'usage: ocnus chain' --json off
  refuses_chain 'usage: ocnus chain' on off
  "$E" chain off >/dev/null
  refuses_chain 'on or off' yes
  [ "$(jq -c '.chain' "$(settings)")" = false ] || fail "a refusal undid the setting: $(cat "$(settings)")"
}

# A "chain" that is not true or false makes the file not valid settings:
# chain and status say so, and nothing mends it on top.
chain_says_a_broken_value() {
  stub_core
  "$E" install >/dev/null
  local body want
  while IFS='|' read -r body want; do
    settings_file "$body"
    if out=$("$E" chain 2>&1); then fail "chain exited zero with the file '$body': $out"; continue; fi
    case $out in *"$(settings) is not valid settings: $want"*) ;; *) fail "the file '$body' did not give '$want': $out" ;; esac
    if out=$("$E" chain --json 2>&1); then fail "chain --json exited zero with the file '$body': $out"; fi
    if out=$("$E" status 2>&1); then fail "status exited zero with the file '$body'"; fi
    case $out in *"problem    $(settings) is not valid settings: $want"*) ;; *) fail "status did not report '$want': $out" ;; esac
    refuses_chain "$want" off
  done <<'EOF'
{"chain":"off"}|its "chain" is "off", which is not true or false
{"chain":0,"profiles":{}}|its "chain" is 0, which is not true or false
{"chain":null}|its "chain" is null, which is not true or false
{"chain":{"on":false}}|its "chain" is {"on":false}, which is not true or false
EOF
  settings_file '{"chain":false,"archive":true,"tests":"queue","profiles":{"build":{"effort":"high"}}}'
  "$E" status >/dev/null || fail "status reported a file with \"chain\": false"
  "$E" profile ls >/dev/null || fail "profile ls refused a file with \"chain\": false"
  archive_says on
  tests_says queue
  chain_says off
}

chain_needs_jq() {
  "$E" install >/dev/null
  hide_cmd jq
  out=$("$E" chain 2>&1) && fail "chain exited zero without jq: $out"
  case $out in *"jq is not installed"*) ;; *) fail "did not say jq is missing: $out" ;; esac
  out=$("$E" chain --json 2>&1) && fail "chain --json exited zero without jq: $out"
  case $out in *"jq is not installed"*) ;; *) fail "--json did not say jq is missing: $out" ;; esac
  refuses_chain 'jq is not installed' off
}

# --- in Herdr ---------------------------------------------------------------

# The default layout puts the settings button at the right end of the tab
# bar: the tab bar's block becomes a row of the tabs, which take the room
# and drag the window as before, and the button. The names mod, which draws
# nothing, comes after it (see default_layout_places_names in test/install.sh).
layouts_place_agent_settings() {
  jq -e '
    def nodes: ., (.children[]? | nodes);
    [nodes | select(.type == "row" and ([.children[]? | .content.mod] == ["tabs", "agent-settings", "names"]))] as $rows
    | ($rows | length) == 1
      and $rows[0].size.px == 42
      and $rows[0].resizable == false
      and ($rows[0].children[0] | .id == "tabs" and .size.weight == 1 and .window_drag == true)
      and ($rows[0].children[1] | .id == "agent-settings" and .type == "block" and (.size.px > 0))
      and ([nodes | select(.content.mod? == "tabs" or .content.mod? == "agent-settings")] | length) == 2' \
    "$ROOT/herdr/layouts/default.json" >/dev/null || fail "default.json does not put agent-settings beside tabs in a 42px row"
  jq -e '.place == "none" and .title == "Ocnus settings"' "$ROOT/herdr/mods/agent-settings/mod.json" >/dev/null 2>&1 ||
    fail "herdr/mods/agent-settings/mod.json is not placed by the layouts alone: $(cat "$ROOT/herdr/mods/agent-settings/mod.json" 2>&1)"
  [ -f "$ROOT/herdr/mods/agent-settings/main.js" ] || fail "there is no herdr/mods/agent-settings/main.js"
}

# The mod holds no rules: it reads what ocnus lists, choices included,
# and the breakdown approval, archiving, the tests setting and billing, each
# with its own --json, and changes a value with ocnus. It reads no file: the
# settings file is ocnus's to read and write.
agent_settings_mod_asks_ocnus() {
  local f=$ROOT/herdr/mods/agent-settings/main.js want
  [ -f "$f" ] || { fail "there is no herdr/mods/agent-settings/main.js"; return; }
  for want in '"profile", "ls", "--json"' '"profile", "set"' '.models' '.efforts' \
    '["approval", "--json"]' '["linear", "archive", "--json"]' '["tests", "--json"]' \
    '["approval", "--breakdown", "on"]' '["approval", "--breakdown", "off"]' \
    '["linear", "archive", "on"]' '["linear", "archive", "off"]' \
    '["tests", "share"]' '["tests", "queue"]' \
    '["billing", "--json"]' '["billing", "api"]' '["billing", "subscription"]' \
    '["chain", "--json"]' '["chain", "on"]' '["chain", "off"]'; do
    grep -qF -- "$want" "$f" || fail "main.js does not use $want"
  done
  # Its code, without comments or the sample `herdr-app check` draws.
  local code
  code=$(awk '/^const SAMPLE = /{ skip = 1 } !skip && !/^ *\/\//{ print } skip && /^};/{ skip = 0 }' "$f")
  for want in '"xhigh"' '"opus"' '"write-up"' 'claude-' 'settings.json' 'readTextFile' 'writeTextFile' 'watchFolder'; do
    case $code in *"$want"*) fail "main.js names $want outside its sample: that is ocnus's to say" ;; esac
  done
  # It runs a command only in ocnus(): ocnus, and readlink to find
  # the copy it is linked from, and nothing else.
  local runner rest runs
  runner=$(printf '%s\n' "$code" | awk '/^  async ocnus\(args\) \{/{ on = 1 } on { print } on && /^  }/{ exit }')
  [ -n "$runner" ] || { fail "main.js has no ocnus(args)"; return; }
  rest=$(printf '%s\n' "$code" | awk '/^  async ocnus\(args\) \{/{ on = 1 } !on { print } on && /^  }/{ on = 0 }')
  case $rest in *'exec('*) fail "main.js runs a command outside ocnus(): $(printf '%s\n' "$rest" | grep -F 'exec(')" ;; esac
  runs=$(printf '%s\n' "$runner" | grep -o 'exec([^,]*' | grep -vx 'exec(tried' | grep -vx 'exec(this\.cmd' | grep -vx 'exec("readlink"')
  [ -z "$runs" ] || fail "ocnus() runs something other than ocnus: $runs"
}

# The button is a cog, not the word "Agents": an SVG of the mod's own, with
# a tooltip and a label for a screen reader saying it opens ocnus's
# settings. The popup is titled as the mod is.
agent_settings_button_is_a_cog() {
  local dir=$ROOT/herdr/mods/agent-settings
  [ -f "$dir/main.js" ] || { fail "there is no herdr/mods/agent-settings/main.js"; return; }
  local button
  button=$(awk '/^  button\(\) \{/{ on = 1 } on { print } on && /^  }/{ exit }' "$dir/main.js")
  [ -n "$button" ] || { fail "main.js has no button()"; return; }
  case $button in *'svg("mods/agent-settings/cog.svg")'*) ;; *) fail "button() does not draw mods/agent-settings/cog.svg: $button" ;; esac
  case $button in *'.tooltip("'*"ocnus's settings"*) ;; *) fail "button()'s tooltip does not say it opens ocnus's settings: $button" ;; esac
  case $button in *'.accessibility_label("'*"ocnus's settings"*) ;; *) fail "button() has no accessibility_label naming ocnus's settings: $button" ;; esac
  local code
  code=$(awk '/^const SAMPLE = /{ skip = 1 } !skip && !/^ *\/\//{ print } skip && /^};/{ skip = 0 }' "$dir/main.js")
  case $code in *'"Agents"'*) fail "main.js still draws the word \"Agents\"" ;; esac
  [ -f "$dir/cog.svg" ] || { fail "there is no herdr/mods/agent-settings/cog.svg"; return; }
  grep -q '<svg ' "$dir/cog.svg" && grep -q 'currentColor' "$dir/cog.svg" ||
    fail "cog.svg is not an SVG drawn in currentColor: $(cat "$dir/cog.svg")"
  jq -e '.title == "Ocnus settings"' "$dir/mod.json" >/dev/null 2>&1 ||
    fail "mod.json is not titled Ocnus settings: $(cat "$dir/mod.json" 2>&1)"
  grep -qF '"Ocnus settings"' "$dir/main.js" || fail "the popup's header does not read Ocnus settings"
}

CASES="profile_ls_shows_each_profile profile_ls_json_lists_profiles_models_and_efforts
  profile_ls_defaults_with_no_file profile_ls_defaults_a_missing_field
  profile_ls_says_what_is_wrong_with_the_file
  profile_set_changes_one_value profile_set_makes_a_missing_file profile_set_takes_a_full_model_name
  profile_set_refuses_an_unknown_effort profile_set_refuses_an_unknown_model
  profile_set_refuses_an_unknown_profile profile_set_refuses_a_broken_file profile_needs_jq
  profile_set_rewrites_the_reviewer
  linear_archive_is_off_by_default linear_archive_on_and_off_keep_the_profiles
  linear_archive_on_makes_a_missing_file linear_archive_refuses_anything_else
  linear_archive_says_a_broken_value linear_archive_needs_jq
  tests_share_by_default tests_share_and_queue_keep_the_rest tests_queue_makes_a_missing_file
  tests_refuses_anything_else tests_says_a_broken_value tests_needs_jq
  approval_is_on_by_default approval_off_and_on_keep_the_rest approval_off_makes_a_missing_file
  approval_refuses_anything_else approval_says_a_broken_value approval_needs_jq
  billing_key_saves_the_key billing_key_refuses_an_argument billing_key_refuses_what_is_not_a_key
  billing_key_leaves_a_linked_env_file_alone billing_is_subscription_by_default
  billing_api_and_subscription_keep_the_rest billing_api_makes_a_missing_file
  billing_refuses_anything_else billing_says_a_broken_value billing_needs_jq
  billing_key_print_ignores_the_mode
  chain_is_on_by_default chain_off_and_on_keep_the_rest chain_off_makes_a_missing_file
  chain_refuses_anything_else chain_says_a_broken_value chain_needs_jq
  layouts_place_agent_settings agent_settings_mod_asks_ocnus agent_settings_button_is_a_cog"
