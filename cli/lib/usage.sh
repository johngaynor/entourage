# How much of the Claude subscription's usage limits is used: the five-hour
# limit and the weekly one, and when each resets. With billing on api, also
# what the agents have spent on the API key. Sourced by cli/ocnus.

# Claude Code hands a status line command a JSON on stdin each time it
# updates the status line, and while it runs on a Claude subscription,
# once the first answer has come, that JSON has rate_limits.five_hour and
# rate_limits.seven_day, each with used_percentage (0 to 100) and resets_at
# (seconds since 1970). A window is left out once its resets_at has passed,
# until the next answer, and both are left out on an API key.
#
# Every agent `task new` and `task build` start in claude, on the
# subscription or on an API key, gets a statusLine that runs `ocnus usage
# record <space> <card> <phase> <account>` (profile_args, in task.sh). It
# saves the two windows, and when they were read, to usage.json in ocnus's
# folder, and adds what the agent's session has used to the cost file
# (cost_record, in cost.sh). `ocnus usage` reads the file back, and the
# Usage section in Herdr's sidebar runs `ocnus usage --json` every 30
# seconds. So the reading is as fresh as the last update of an ocnus
# agent's status line: it ages while no agent works, says how old it is, and
# a window whose reset has passed since is shown as reset, not as a number.
# An agent on an API key hands over no windows, so it leaves the reading as
# it was. Claude Code sessions the human starts are not read: their settings
# are their own.

# The last reading: {"read_at": <seconds>, "five_hour": {"used": <0 to 100>,
# "resets_at": <seconds>} | null, "seven_day": the same | null}.
USAGE_FILE=$ENT_HOME/usage.json
USAGE_TAKES='usage: ocnus usage [--json]: it takes nothing, to say how much of your Claude usage limits is used, or --json for programs'
# A reading older than this, in seconds, says how old it is.
USAGE_STALE=600

# ocnus usage [--json | record [<space> <card> <phase> <account>]]: say
# how much of the usage limits is used, as a person reads it or, with --json,
# as one line for programs, or, with record, save the reading in the status
# line JSON on stdin. Only the agents' statusLine runs record, with the four
# words its agent was started with, so that what the session used is recorded
# as that card's too. record alone saves the limits only.
cmd_usage() {
  case $# in
    0) usage_show plain ;;
    1)
      case $1 in
        --json) usage_show json ;;
        record) usage_record ;;
        *) die "$USAGE_TAKES" ;;
      esac
      ;;
    5)
      [ "$1" = record ] || die "$USAGE_TAKES"
      shift
      usage_record "$@"
      ;;
    *) die "$USAGE_TAKES" ;;
  esac
}

# Save the two windows of the status line JSON on stdin, with the time now,
# in the usage file, through a file of its own that takes the old one's place
# at once, so that the section never reads half a file and two agents
# writing at once leave one whole reading. It is a status line command, so it
# prints nothing, and it never fails: a JSON with neither window in it, as
# before an agent's first answer or on an API key, leaves the last reading as
# it was, and so does anything that goes wrong. stdin is read once, to its
# end, either way.
#
# Given the four words an agent's statusLine has, the space, the card, the
# phase and the account, it then adds what the session in that JSON has used
# to the cost file (cost_record, in cost.sh), in a shell of its own with no
# output: an agent whose figures cannot be recorded works as before.
#   usage_record [<space> <card> <phase> <account>]
usage_record() {
  local now tmp json
  if ! command -v jq >/dev/null 2>&1 || ! mkdir -p "$ENT_HOME" 2>/dev/null; then
    cat >/dev/null 2>&1 || true
    return 0
  fi
  # A null byte is no part of a JSON, and bash would warn of one.
  json=$(tr -d '\000' 2>/dev/null) || true
  now=$(date +%s)
  tmp=$USAGE_FILE.ocnus.$$
  if jq -cn --argjson now "$now" '
      def win: if type == "object" and (.used_percentage | type) == "number" and (.resets_at | type) == "number"
        then {used: .used_percentage, resets_at: (.resets_at | floor)} else null end;
      [inputs] | last
      | (if type == "object" and (.rate_limits | type) == "object" then .rate_limits else {} end) as $r
      | {read_at: $now, five_hour: ($r.five_hour | win), seven_day: ($r.seven_day | win)}
      | select(.five_hour != null or .seven_day != null)' <<< "$json" > "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
    mv -f "$tmp" "$USAGE_FILE" 2>/dev/null || true
  fi
  rm -f "$tmp" 2>/dev/null || true
  [ "$#" -ne 4 ] || (set +e +o pipefail; cost_record "$json" "$@") >/dev/null 2>&1 || true
  return 0
}

# Say what the last reading holds: plain, for a person, or json, for
# programs, as one line:
#   {"file": …, "read_at": <seconds> | null, "age": "3m" | null,
#    "stale": <older than ten minutes>,
#    "five_hour": <window> | null, "seven_day": <window> | null,
#    "note": <the one line to show instead of numbers> | null,
#    "spend": <what the agents spent on the API key> | null}
# where a window is {"used": <0 to 100> | null, "resets_at": <seconds>,
# "reset": <its reset has passed>, "resets": "3:40pm"}: used is null once
# reset is true, since the window the reading was of is over. resets is when,
# in the machine's own time: the clock alone on the same day, the weekday
# too within six days, and the date further away. A window the reading has
# none of is null. note says why there are no numbers when there are none:
# no reading yet, a file that cannot be read, or both limits reset since.
#
# spend is null with billing on the subscription. With billing on api it is
# what the agents ocnus started on an API key have spent today and this
# week, from the cost file (cost_spend, in cost.sh), and null only when that
# cannot be read. The words give it on two lines.
usage_show() {
  local mode=$1 now got=missing reading=null view billing=subscription spend=null
  command -v jq >/dev/null 2>&1 ||
    die "jq is not installed, and ocnus reads the usage reading with it. Install it, then run this again."
  ! settings_load 2>/dev/null || billing=$SET_BILLING
  if [ "$billing" = api ]; then
    spend=$(cost_spend) && [ -n "$spend" ] && jq -e 'type == "object"' <<< "$spend" >/dev/null 2>&1 || spend=null
  fi
  now=$(date +%s)
  if [ -e "$USAGE_FILE" ] || [ -L "$USAGE_FILE" ]; then
    if reading=$(jq -cs 'if length == 1 and (.[0] | type) == "object" then .[0] else null end' "$USAGE_FILE" 2>/dev/null) &&
      [ -n "$reading" ] && [ "$reading" != null ]; then
      got=ok
    else
      got=bad reading=null
    fi
  fi
  view=$(jq -cn --argjson r "$reading" --arg got "$got" --argjson now "$now" --argjson stale "$USAGE_STALE" \
    --arg file "$USAGE_FILE" --argjson spend "$spend" '
    def num: type == "number";
    def clock: (strflocaltime("%H") | tonumber) as $h | strflocaltime("%M") as $m
      | "\(if $h % 12 == 0 then 12 else $h % 12 end)\(if $m == "00" then "" else ":" + $m end)\(if $h < 12 then "am" else "pm" end)";
    def when: (if . > $now then . - $now else $now - . end) as $far
      | if strflocaltime("%Y-%m-%d") == ($now | strflocaltime("%Y-%m-%d")) then clock
        elif $far < 6 * 86400 then "\(["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][strflocaltime("%w") | tonumber]) \(clock)"
        else "\(["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][(strflocaltime("%m") | tonumber) - 1]) \(strflocaltime("%d") | tonumber) \(clock)"
        end;
    def ago: floor
      | if . < 60 then "\(.)s" elif . < 3600 then "\(. / 60 | floor)m"
        elif . < 86400 then "\(. / 3600 | floor)h \(. % 3600 / 60 | floor)m"
        else "\(. / 86400 | floor)d \(. % 86400 / 3600 | floor)h" end;
    def window: if type == "object" and (.used | num) and (.resets_at | num) then
        (.resets_at <= $now) as $reset
        | {used: (if $reset then null else .used end), resets_at, reset: $reset, resets: (.resets_at | when)}
      else null end;
    (if ($r | type) == "object" and ($r.read_at | num) then $r else null end) as $r
    | ($r.five_hour | window) as $five | ($r.seven_day | window) as $week
    | (if $r then [$now - $r.read_at, 0] | max else null end) as $age
    | ([$five, $week] | map(select(. != null))) as $windows
    | {file: $file, read_at: $r.read_at, age: (if $age then $age | ago else null end),
       stale: ($age != null and $age > $stale), five_hour: $five, seven_day: $week,
       note: (if $got == "bad" or ($got == "ok" and $r == null) then "The last reading could not be read"
              elif $r == null or ($windows | length) == 0 then "No reading yet"
              elif ($windows | all(.reset)) then "Both limits have reset since the last reading"
              else null end),
       spend: $spend}')
  if [ "$mode" = json ]; then
    printf '%s\n' "$view"
    return
  fi
  jq -r '
    def row($name): "  \($name)  " + (if . == null then "no reading"
      elif .reset then "reset at \(.resets), no reading since"
      else "\(.used + 0.5 | floor)% used, resets \(.resets)" end);
    if .read_at == null then
      if .note == "No reading yet" then "No reading of your Claude usage limits yet."
      else "The last reading of your Claude usage limits, in \(.file), could not be read." end
    else
      "Claude usage limits, read \(.age) ago:",
      (.five_hour | row("five-hour")),
      (.seven_day | row("weekly   "))
    end' <<< "$view"
  say "An agent task new or task build starts on your Claude subscription reads them as it works, and saves the reading in $USAGE_FILE."
  [ "$billing" = api ] || return 0
  say "Billing is on the API, so the agents ocnus starts read no usage limits: switch back with: ocnus billing subscription"
  if [ "$spend" = null ]; then
    say "What they have spent on the API key could not be read from $COST_DB."
    return 0
  fi
  jq -r '
    "Spent on the API key today: \(.today.text)"
      + (if .today.top then ", most of it on \(.today.top.card) in \(.today.top.space) (\(.today.top.text))" else "" end),
    "Spent on the API key this week, from Monday \(.week.from): \(.week.text)"
      + (if .week.cards == 0 then ""
         else ", on \(.week.cards) \(if .week.cards == 1 then "card" else "cards" end), \(.week.merged) of them merged" end)' <<< "$spend"
}

# The statusLine claude is given, on either account (profile_args, in
# task.sh), as one line of JSON: a command that runs this copy of ocnus,
# told where ocnus's folder is, as billing_helper is, to save the reading
# it is handed and record what its session used as its card's. After `usage
# record` come the agent's space, card and phase and the account it runs on,
# which billing is on now. Each word is quoted for the shell claude runs it
# in, and none needs jq. There is no refreshInterval: a timer would save an
# idle agent's old limits as a new reading.
#   usage_status_line <space> <card> <phase>
usage_status_line() {
  printf '{"type":"command","command":"%s"}' \
    "$(json_str "OCNUS_HOME=$(sh_quote "$ENT_HOME") $(sh_quote "$REPO/cli/ocnus") usage record $(sh_quote "$1") $(sh_quote "$2") $(sh_quote "$3") $(sh_quote "$SET_BILLING")")"
}
