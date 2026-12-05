# Asking GitHub about the pull requests of the cards that wait on their
# merge. Sourced by cli/ocnus.
#
# ocnus's watch on the merges (merges.sh) asks GitHub about the pull
# requests of every card that waits on its merge at once, in one GraphQL call
# a pass, with `gh api graphql` (github_pulls), rather than with one `gh pr
# list` in each worktree of each card. So while cards wait on their merges,
# GitHub is asked once a minute, however many cards wait, in however many
# spaces and repos. The call names each worktree's repo, from its origin
# (github_repo), and its branch, and asks for that branch's newest pull
# request, with whether it can be merged and what its checks came to. Its
# answer is read by these rules (GITHUB_READ): only the newest pull request
# counts, an open one that GitHub says conflicts with its default branch is
# conflict, and one whose mergeable is still UNKNOWN, while GitHub works
# that out, is open. An open one is ready to merge, ready, when GitHub says
# that it can be merged, MERGEABLE, and that every check on its newest
# commit passed: its statusCheckRollup, which sums up its check runs and
# commit statuses, is SUCCESS, or null, as for a pull request with no
# checks. It is open while a check is pending, and once one has failed. A
# review that the repo's rules ask for is not a check, so ready does not say
# that GitHub would let it merge. Asking GitHub sits here alone, so that
# another host, such as GitLab, can sit beside it later.
#
# `gh search prs` asks across repos too, but it cannot say whether an open
# pull request is in conflict.
#
# `task answer` merges a card's pull requests here too, when the human
# answers its merge with merge (asks.sh). One call of the same shape asks
# what the merge of each needs (github_mergeable): whether GitHub would merge
# it as it stands, the commit at its head, and the method GitHub's merge
# button would use for the human in its repo. Then one mutation merges each
# (github_merge), by that method and only at that commit. Nothing else here
# changes anything on GitHub, and nothing turns on auto-merge.

# The most worktrees one call asks about. More are asked about in calls of
# this many, so the common case stays one call.
GITHUB_BATCH=100

# A worktree's repo on GitHub, from the URL of its origin as git keeps it,
# before any url.<base>.insteadOf rewrites it:
# https://github.com/<owner>/<name> or git@github.com:<owner>/<name>, each
# with or without .git. It sets GITHUB_OWNER and GITHUB_NAME, or fails with
# why in GITHUB_WHY: the worktree has no origin, or its origin is not on
# GitHub.
#   github_repo <worktree>
GITHUB_OWNER='' GITHUB_NAME='' GITHUB_WHY=''
github_repo() {
  local url re='^(https://github\.com/|git@github\.com:)([^/[:space:]]+)/([^/[:space:]]+)/?$'
  GITHUB_OWNER='' GITHUB_NAME='' GITHUB_WHY=''
  url=$(git -C "$1" config --get remote.origin.url 2>/dev/null) || url=''
  if [ -z "$url" ]; then
    GITHUB_WHY='it has no origin, so GitHub cannot be asked about it'
    return 1
  fi
  if [[ $url =~ $re ]] && [ -n "${BASH_REMATCH[3]%.git}" ]; then
    GITHUB_OWNER=${BASH_REMATCH[2]} GITHUB_NAME=${BASH_REMATCH[3]%.git}
    return 0
  fi
  GITHUB_WHY="its origin, $url, is not on GitHub"
  return 1
}

# GitHub's answer to github_ask's call, read as one line for each branch it
# asked about, p0 to p<$n - 1>, in order: merged, ready, open, closed or
# conflict, then the pull request's URL; none when the branch has none; or
# failed and GitHub's words when it answered that repo with an error, such
# as one it cannot find. A closed pull request is closed, whatever GitHub
# says of its conflicts, and an open one is ready only when it can be merged
# and its checks passed, or it has none. An error that GitHub gives for a
# pull request's checks alone, as when gh's token may not read them, fails
# nothing: the pull request is read without them, so an open one is open,
# never ready, and a merged one is still merged. An answer that is empty, or
# holds no data, is an error, so that the whole call counts as failed. With
# $merge, the answer is github_mergeable's, and an open pull request's line
# is open, then GitHub's mergeStateStatus for it, the repo's
# viewerDefaultMergeMethod, the pull request's id, the commit at its head,
# and its URL: never ready or conflict, which mergeStateStatus says better.
GITHUB_READ='input
  | if (.data | type) != "object" then error("no data") else . end
  | . as $all
  | ($all.errors // []) as $errors
  | range(0; $n) | "p\(.)" as $alias
  | [$errors[] | select((.path // [])[0] == $alias)] as $mine
  | ([$mine[] | select(any(.path[]; . == "statusCheckRollup") | not) | .message] | first) as $own
  | any($mine[]; any(.path[]; . == "statusCheckRollup")) as $unchecked
  | $all.data[$alias] as $repo
  | if $own != null then "failed \($own)"
    elif $repo == null then "failed \(([$errors[] | .message] | first) // "GitHub gave no answer for it")"
    else ($repo.pullRequests.nodes // [])[0] as $pr
      | if $pr == null then "none"
        elif $pr.state == "MERGED" then "merged \($pr.url)"
        elif $pr.state == "CLOSED" then "closed \($pr.url)"
        elif $merge then
          "open \($pr.mergeStateStatus // "UNKNOWN") \($repo.viewerDefaultMergeMethod // "MERGE") \($pr.id // "-") \($pr.headRefOid // "-") \($pr.url)"
        elif $pr.state == "OPEN" and $pr.mergeable == "CONFLICTING" then "conflict \($pr.url)"
        elif $pr.state == "OPEN" and $pr.mergeable == "MERGEABLE" and ($unchecked | not)
          and ($pr.statusCheckRollup == null or $pr.statusCheckRollup.state == "SUCCESS") then "ready \($pr.url)"
        else "open \($pr.url)" end
    end
  | split("\r") | join(" ") | split("\n") | join(" ")'

# Whether gh needs signing in, as the last github_pulls found: 1 when a call
# failed because gh is signed out, or GitHub refused its token.
GITHUB_SIGN_IN=0
# gh's words when a call of the last github_pulls failed as a whole, the
# first such call's, or empty when none did. A repo that GitHub answered with
# an error is not a call that failed.
GITHUB_CALL_WHY=''

# Ask GitHub for the newest pull request of each branch given, in one call,
# or in calls of GITHUB_BATCH when more are given. Each line on stdin is a
# key, which holds no space, the worktree, and its branch, with the unit
# separator between them. It prints a line for each, in the same order:
#   <key> merged|ready|open|closed|conflict <the pull request's URL>
#   <key> none                       the branch has no pull request
#   <key> failed <the worktree's folder>: <why>
# ready is an open pull request that can be merged and whose checks passed
# (GITHUB_READ). A call that fails as a whole, such as with GitHub out of
# reach, fails every line it asked about, with gh's words, which
# GITHUB_CALL_WHY keeps.
# GITHUB_SIGN_IN is 1 then when gh needs signing in: it exits 4 when it has
# no sign-in (gh help exit-codes), and names HTTP 401 when GitHub refuses its
# token. A repo that GitHub answers with an error fails only its own lines,
# with GitHub's words, and a worktree whose origin is not on GitHub is not
# asked about. With merge, it asks what github_mergeable does instead.
#   github_pulls <a folder for gh's answers> [merge]
github_pulls() {
  local scratch=$1 merge=false sep=$'\x1f' key wt branch keys=() wts=() lines=() asks=() i n
  [ "${2:-}" != merge ] || merge=true
  GITHUB_SIGN_IN=0 GITHUB_CALL_WHY=''
  while IFS=$sep read -r key wt branch; do
    [ -n "$key" ] || continue
    i=${#keys[@]}
    keys+=("$key") wts+=("$wt") lines+=('')
    if github_repo "$wt"; then
      asks+=("$i$sep$GITHUB_OWNER$sep$GITHUB_NAME$sep$branch")
    else
      lines[i]="failed ${wt##*/}: $GITHUB_WHY"
    fi
  done
  [ "${#keys[@]}" -gt 0 ] || return 0
  for ((n = 0; n < ${#asks[@]}; n += GITHUB_BATCH)); do
    github_ask "$scratch" "$merge" "${asks[@]:n:GITHUB_BATCH}"
  done
  for ((i = 0; i < ${#keys[@]}; i++)); do
    printf '%s %s\n' "${keys[i]}" "${lines[i]}"
  done
}

# One call to GitHub, for the branches given, as github_pulls's asks: the
# line's number, the repo's owner, its name and the branch, with the unit
# separator between them. Each branch is a repository() of its own in the
# query, p0, p1 and so on, with its owner, name and branch passed as
# variables, so that nothing in them is read as GraphQL. It sets
# github_pulls's line for each, in its lines, reading its wts for the
# worktree's folder, and GITHUB_SIGN_IN and GITHUB_CALL_WHY when the call
# fails as a whole. The second argument is true for github_mergeable's call,
# which asks of each pull request what its merge needs, and of each repo the
# method GitHub's merge button would use for the human.
#   github_ask <a folder for gh's answers> <true|false> <ask>...
github_ask() {
  local scratch=$1 merge=$2 sep=$'\x1f' ask i owner name branch n=0 at=() args=() vars='' body='' code=0 why answer line
  local fields='nodes { url state mergeable statusCheckRollup { state } } }'
  [ "$merge" != true ] || fields='nodes { id url state mergeStateStatus headRefOid } } viewerDefaultMergeMethod'
  shift 2
  for ask in "$@"; do
    IFS=$sep read -r i owner name branch <<< "$ask"
    at+=("$i")
    lines[i]="failed ${wts[i]##*/}: its answer could not be read"
    vars="$vars, \$o$n: String!, \$n$n: String!, \$b$n: String!"
    body="$body p$n: repository(owner: \$o$n, name: \$n$n) { pullRequests(headRefName: \$b$n, states: [OPEN, CLOSED, MERGED], first: 1, orderBy: {field: CREATED_AT, direction: DESC}) { $fields }"
    args+=(-f "o$n=$owner" -f "n$n=$name" -f "b$n=$branch")
    n=$((n + 1))
  done
  # gh prints GitHub's answer even when it names an error for some repo, and
  # then exits 1, so the answer is read whatever gh exits with.
  gh api graphql -f "query=query(${vars#, }) {$body }" "${args[@]}" > "$scratch/answer" 2> "$scratch/err" ||
    code=$?
  if answer=$(jq -rn --argjson n "$n" --argjson merge "$merge" "$GITHUB_READ" "$scratch/answer" 2>/dev/null); then
    n=0
    while IFS= read -r line; do
      [ "$n" -lt "${#at[@]}" ] || break
      i=${at[n]}
      case $line in
        'failed '*) lines[i]="failed ${wts[i]##*/}: ${line#failed }" ;;
        *) lines[i]=$line ;;
      esac
      n=$((n + 1))
    done <<< "$answer"
    return 0
  fi
  why=$(sed -n '/[^[:space:]]/{p;q;}' "$scratch/err" 2>/dev/null) || why=''
  [ "$code" != 0 ] || why='its answer could not be read'
  if [ "$code" = 4 ] || grep -qF 'HTTP 401' "$scratch/err" 2>/dev/null; then GITHUB_SIGN_IN=1; fi
  [ -n "$GITHUB_CALL_WHY" ] || GITHUB_CALL_WHY=${why:-gh failed}
  for i in "${at[@]}"; do lines[i]="failed ${wts[i]##*/}: ${why:-gh failed}"; done
}

# Ask GitHub what the merge of each branch's newest pull request needs, in
# one call, as github_pulls asks for each one's state: the same lines on
# stdin, and the same lines printed, but for an open pull request, whose line
# is:
#   <key> open <mergeStateStatus> <method> <id> <head commit> <URL>
# mergeStateStatus is GitHub's word for whether it would merge it as it
# stands: CLEAN, or HAS_HOOKS or UNSTABLE, which it merges too, or why not,
# as DIRTY for a conflict, BLOCKED for a required check or review, BEHIND,
# DRAFT, or UNKNOWN while it works that out. The method is the repo's
# viewerDefaultMergeMethod, the one GitHub's merge button would use for the
# human: MERGE, SQUASH or REBASE.
#   github_mergeable <a folder for gh's answers>
github_mergeable() { github_pulls "$1" merge; }

# Merge one pull request, as GitHub's merge button does: by the method given,
# and only while the commit at its head is still the one given, so that a
# push since github_mergeable asked is not merged unseen. The id, the method
# and the commit are passed as variables, so that nothing in them is read as
# GraphQL. It succeeds only when GitHub answers that the pull request has
# merged. Else it fails, with why in GITHUB_MERGE_WHY: GitHub's own words
# when it refuses, as for a required check that has not passed, or gh's when
# the call fails. GitHub is asked for the merge as it stands and no more:
# nothing is forced past what protects the branch, and no auto-merge is
# turned on.
#   github_merge <a folder for gh's answers> <the pull request's id> <MERGE|SQUASH|REBASE> <head commit>
GITHUB_MERGE_WHY=''
github_merge() {
  local scratch=$1 state why
  GITHUB_MERGE_WHY=''
  # gh prints GitHub's answer even when it refuses, and then exits 1, so the
  # answer is read whatever gh exits with.
  gh api graphql \
    -f 'query=mutation($id: ID!, $method: PullRequestMergeMethod!, $oid: GitObjectID!) { mergePullRequest(input: {pullRequestId: $id, mergeMethod: $method, expectedHeadOid: $oid}) { pullRequest { url state } } }' \
    -f "id=$2" -f "method=$3" -f "oid=$4" > "$scratch/merged" 2> "$scratch/err" || true
  state=$(jq -r '.data.mergePullRequest.pullRequest.state // empty' "$scratch/merged" 2>/dev/null) || state=''
  [ "$state" != MERGED ] || return 0
  why=$(jq -r '[.errors[]?.message | strings] | first // empty' "$scratch/merged" 2>/dev/null) || why=''
  [ -n "$why" ] || why=$(sed -n '/[^[:space:]]/{p;q;}' "$scratch/err" 2>/dev/null) || why=''
  [ -z "$state" ] ||
    why="GitHub took the merge, but the pull request is still $state, as in a repo that merges through a queue"
  why=${why//[[:cntrl:]]/ }
  GITHUB_MERGE_WHY=${why:-gh failed}
  return 1
}
