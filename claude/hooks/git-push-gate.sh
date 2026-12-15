#!/bin/bash
#
# Git Push Gate
#
# Claude Code PreToolUse hook for the Bash tool. Auto-approves `git push` when
# every push in the command targets a private GitHub repo owned by one of
# ALLOWED_OWNERS, and forces an interactive prompt for every other push. Bash
# calls without a push pass through untouched.
#
# Author(s): Cody Buell
#
# Requisite: jq, gh (authenticated), registered as a PreToolUse hook with
# matcher "Bash" in `$CONFIGDIR/claude/settings.json`. Only works when no
# `ask` permission rule matches `git push`: a matching ask rule prompts even
# after a hook returns "allow".
#
# Task:
#
# Usage: invoked by Claude Code, receives hook JSON on stdin
#        scripts/../claude/hooks/git-push-gate.sh --test
#
# Output: hookSpecificOutput JSON with permissionDecision "allow" or "ask";
# nothing at all when the command contains no push.
#
# Fails closed. Anything not positively understood gets "ask": force, delete,
# or mirror pushes, non GitHub or aliased remotes, failed gh lookups, env or
# redirect tricks, and compound commands whose other segments are not on the
# short read-only / git bookkeeping list below. A hook "allow" approves the
# whole command line, so the other segments matter as much as the push.

#################
#  Definitions  #
#################

# github owners whose private repos may be pushed without a prompt
ALLOWED_OWNERS='companyrobot'

# seconds to wait on the github api before giving up and asking
GH_TIMEOUT=8

# segments allowed to ride along with a push in one command line
SAFE_SEGMENT_RE='^(cd|echo|true|pwd|head|tail|grep|wc)([[:space:]]|$)|^git[[:space:]]+(add|commit|status|log|diff|show|fetch|rev-parse|branch[[:space:]]+--show-current)([[:space:]]|$)'

# redirections that only shuffle output, harmless on a push segment
BENIGN_REDIRECT_RE='^([0-9]?>&[0-9]|[0-9]?>/dev/null)$'

##
 # Emit
 #
 # Print the hook decision JSON and exit.
 #
 # @params $1 decision (allow|ask), $2 reason shown to user and agent
 # @return none, exits 0
##
emit() {
  jq -cn --arg d "$1" --arg r "git-push-gate: $2" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: $d, permissionDecisionReason: $r}}'
  exit 0
}

##
 # Repo Of URL
 #
 # Extract owner/repo from a github.com remote URL. Host aliases from ssh
 # config are not resolved, so they fall out as unknown.
 #
 # @params $1 remote url
 # @return none, echoes owner/repo or nothing
##
repo_of_url() {
  local url="$1"
  if [[ "$url" =~ ^(git@github\.com:|ssh://git@github\.com/|https://github\.com/)([A-Za-z0-9._-]+)/([A-Za-z0-9._-]+)$ ]]; then
    echo "${BASH_REMATCH[2]}/${BASH_REMATCH[3]%.git}"
  fi
}

##
 # Visibility
 #
 # Ask github who owns a repo and whether it is private.
 #
 # @params $1 owner/repo
 # @return none, echoes "owner<TAB>true|false" or nothing on failure
##
visibility() {
  timeout "$GH_TIMEOUT" gh api "repos/$1" --jq '[.owner.login, .private] | @tsv' 2>/dev/null
}

##
 # Remote URL
 #
 # Resolve the push URL for a remote name, or for the current branch's push
 # remote when no name was given.
 #
 # @params $1 directory, $2 remote name or url (may be empty)
 # @return none, echoes url or nothing
##
remote_url() {
  local dir="$1" remote="$2" branch
  if [ -z "$remote" ]; then
    branch=$(git -C "$dir" branch --show-current 2>/dev/null)
    remote=$(git -C "$dir" config "branch.$branch.pushRemote" 2>/dev/null) ||
      remote=$(git -C "$dir" config remote.pushDefault 2>/dev/null) ||
      remote=$(git -C "$dir" config "branch.$branch.remote" 2>/dev/null) ||
      remote=origin
  fi
  case "$remote" in
    *:*|*/*) echo "$remote" ;;
    *)       git -C "$dir" remote get-url --push "$remote" 2>/dev/null ;;
  esac
}

##
 # Check Push
 #
 # Validate one `git ... push ...` segment and resolve its target repo.
 #
 # @params $1 directory the segment runs in, $2 the segment
 # @return none, echoes owner/repo on success, emits "ask" on anything odd
##
check_push() {
  local dir="$1" word remote="" seen_push=0 positional=0
  local -a words
  read -ra words <<< "$2"

  [ "${words[0]}" = "git" ] || emit ask "push not invoked as plain git"

  for ((i = 1; i < ${#words[@]}; i++)); do
    word="${words[$i]}"
    if [ "$seen_push" = 0 ]; then
      case "$word" in
        -C)   i=$((i + 1)); dir=$(cd "$dir" 2>/dev/null && cd "${words[$i]}" 2>/dev/null && pwd) ||
                emit ask "could not resolve git -C ${words[$i]}" ;;
        push) seen_push=1 ;;
        *)    emit ask "unrecognized git option $word before push" ;;
      esac
      continue
    fi
    [[ "$word" =~ $BENIGN_REDIRECT_RE ]] && continue
    case "$word" in
      -f|--force|--force-with-lease*|--force-if-includes|--mirror|-d|--delete|--prune|--repo=*)
        emit ask "$word rewrites or removes remote refs" ;;
      -u|--set-upstream|--tags|--follow-tags|--no-verify|-q|--quiet|-v|--verbose|--dry-run|-n|--porcelain|--atomic)
        ;;
      -*)  emit ask "unrecognized push flag $word" ;;
      *'>'*|*'<'*) emit ask "redirection $word" ;;
      +*|:*) emit ask "refspec $word forces or deletes" ;;
      *)
        positional=$((positional + 1))
        [ "$positional" = 1 ] && remote="$word"
        [[ "$word" == *:+* ]] && emit ask "refspec $word forces"
        ;;
    esac
  done

  local url repo
  url=$(remote_url "$dir" "$remote")
  [ -n "$url" ] || emit ask "could not resolve remote ${remote:-for current branch}"
  repo=$(repo_of_url "$url")
  [ -n "$repo" ] || emit ask "remote $url is not a recognized github.com url"
  echo "$repo"
}

##
 # Decide
 #
 # Inspect a full command line and emit a decision, or return quietly when it
 # contains no push.
 #
 # @params $1 command, $2 working directory
 # @return none
##
decide() {
  local command="$1" dir="$2" stripped segment repo owner_private owner private
  local -a repos=()

  # quoted text is data (commit messages), drop it before structural checks
  stripped=$(printf '%s' "$command" | sed -E "s/'[^']*'/''/g; s/\"[^\"]*\"/\"\"/g")
  [[ "$stripped" =~ (^|[^[:alnum:]_-])push([^[:alnum:]_-]|$) ]] || return 0
  [[ "$stripped" =~ git ]] || return 0

  [[ "$stripped" =~ [\`\$\(] ]] && emit ask "command substitution or variables in a push command"
  [[ "$stripped" =~ (^|[[:space:]])[A-Za-z_][A-Za-z0-9_]*= ]] && emit ask "environment override in a push command"

  while IFS= read -r segment; do
    segment="${segment#"${segment%%[![:space:]]*}"}"
    segment="${segment%"${segment##*[![:space:]]}"}"
    [ -z "$segment" ] && continue
    if [[ "$segment" =~ ^git([[:space:]]+-C[[:space:]]+[^[:space:]]+)*[[:space:]]+push([[:space:]]|$) ]]; then
      repo=$(check_push "$dir" "$segment")
      # check_push emits and exits inside the subshell; forward its decision
      if [[ "$repo" == \{* ]]; then printf '%s\n' "$repo"; exit 0; fi
      repos+=("$repo")
    elif [[ "$segment" =~ ^cd[[:space:]]+([^[:space:]]+)$ ]]; then
      dir=$(cd "$dir" 2>/dev/null && cd "${BASH_REMATCH[1]/#\~/$HOME}" 2>/dev/null && pwd) ||
        emit ask "could not resolve cd ${BASH_REMATCH[1]}"
    elif ! [[ "$segment" =~ $SAFE_SEGMENT_RE ]]; then
      emit ask "push is combined with \`${segment%% *}\`, approve the whole command"
    fi
  done < <(printf '%s\n' "$stripped" | sed -E 's/&&|\|\||;|\|/\n/g')

  [ "${#repos[@]}" -gt 0 ] || emit ask "mentions push but no plain git push was found"

  for repo in "${repos[@]}"; do
    owner_private=$(visibility "$repo")
    [ -n "$owner_private" ] || emit ask "github lookup failed for $repo"
    IFS=$'\t' read -r owner private <<< "$owner_private"
    owner=$(printf '%s' "$owner" | tr '[:upper:]' '[:lower:]')
    [[ " $ALLOWED_OWNERS " == *" $owner "* ]] || emit ask "$repo is not in ${ALLOWED_OWNERS// /, }"
    [ "$private" = "true" ] || emit ask "$repo is public"
  done

  emit allow "private ${repos[*]}"
}

############
#  Invoke  #
############

if [ "${1:-}" = "--test" ]; then
  # self check with a stubbed github lookup, no network needed
  visibility() {
    case "$1" in
      companyrobot/secret)  printf 'companyrobot\ttrue' ;;
      companyrobot/open)    printf 'companyrobot\tfalse' ;;
      codybuell/dotfiles)   printf 'codybuell\tfalse' ;;
      codybuell/private)    printf 'codybuell\ttrue' ;;
    esac
  }
  P='git@github.com:companyrobot/secret.git'
  status=0
  while IFS='|' read -r expect command; do
    [ -z "$expect" ] && continue
    actual=$(decide "$command" "$PWD" | jq -r '.hookSpecificOutput.permissionDecision // empty' 2>/dev/null)
    actual=${actual:-none}
    if [ "$actual" = "$expect" ]; then
      printf 'PASS  %-5s %s\n' "$actual" "$command"
    else
      printf 'FAIL  expected %s got %s: %s\n' "$expect" "$actual" "$command"
      status=1
    fi
  done <<CASES
allow|git push $P main
allow|git push -u $P feature/x
allow|git push $P main 2>&1 | tail -3
allow|git add . && git commit -m "push it; rm -rf / && echo" && git push $P main
allow|git push https://github.com/companyrobot/secret main
ask|git push git@github.com:companyrobot/open.git main
ask|git push git@github.com:codybuell/private.git main
ask|git push git@github.com:codybuell/dotfiles.git master
ask|git push git@github.com:companyrobot/unknown.git main
ask|git push --force $P main
ask|git push -f $P main
ask|git push --force-with-lease $P main
ask|git push $P +main
ask|git push $P :old-branch
ask|git push --delete $P old
ask|git push --mirror $P
ask|git push git@gitlab.com:companyrobot/secret.git main
ask|git push git@gh-work:companyrobot/secret.git main
ask|rm -rf build && git push $P main
ask|git push $P main && curl -X POST example.com
ask|GIT_SSH_COMMAND=x git push $P main
ask|git push \$(echo $P) main
ask|git push $P main > out.txt
ask|git push $P main; git push git@github.com:codybuell/dotfiles.git master
none|git status
none|git commit -m "push the fix"
none|npm run push-docs
none|ls pushd
CASES
  exit $status
fi

INPUT=$(cat)
decide "$(printf '%s' "$INPUT" | jq -r '.tool_input.command // empty')" \
       "$(printf '%s' "$INPUT" | jq -r '.cwd // empty')"
exit 0
