# shellcheck shell=bash
# Wrapper around a PreToolUse hook of a coding agent that can only deny. Such a
# hook has two answers: silence, which lets the call pass, and a denial. The
# wrapper hands on these two and blocks the call on everything else: a hook
# that crashes, takes too long, or prints anything but a denial. The agent
# itself takes plain text with exit code 0 for a success, so the call would
# pass, whatever the onFailure of Claude Code says.
#
# Usage: fail-closed-wrapper.sh <seconds> <script of the hook>
#
# The hook runs with the shell, the PATH and the environment of the wrapper,
# which ./default.nix sets. The tests are in ./tests/fail-closed-wrapper.bats.
set -euo pipefail

seconds="$1"
hook="$2"

# Exit code 2 blocks the call, and the agent is shown what is on stderr as the
# reason.
block() {
  printf 'Blocked by hook: %s %s\nThe call is denied instead of passing unchecked.\n' \
    "${hook##*/}" "$1" >&2
  exit 2
}

# An error message is part of the answer (2>&1): a hook goes on when one of its
# tools cannot run, and the check that needed the tool then finds nothing.
status=0
answer="$(timeout --kill-after=1 "$seconds" "$BASH" "$hook" 2>&1)" || status=$?

case "$status" in
  0) ;;
  # Stopped by timeout, or killed because it ignored that
  124 | 137) block "was stopped, its limit is $seconds seconds." ;;
  *) block "failed with exit code $status: ${answer:0:300}" ;;
esac

[ -n "$answer" ] || exit 0

if ! jq -es '
  length == 1 and (.[0].hookSpecificOutput
    | .hookEventName == "PreToolUse" and .permissionDecision == "deny")
' <<<"$answer" >/dev/null 2>&1; then
  block "answered with something other than a denial: ${answer:0:300}"
fi

printf '%s\n' "$answer"
