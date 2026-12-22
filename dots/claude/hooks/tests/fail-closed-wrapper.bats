#!/usr/bin/env bats
# The wrapper around every hook: only silence passes a call, and only a denial is handed on.
#
# The build (../default.nix) passes in:
#   WRAPPER        ../fail-closed-wrapper.sh
#   HOOK_SHELL     the shell that the built hook runs it with

bats_require_minimum_version 1.5.0

denial='{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"no"}}'

# Runs the wrapper, with a limit of one second, around a hook that consists of the given code
wrap() {
  printf '%s\n' "$1" >"$BATS_TEST_TMPDIR/hook.sh"
  run --separate-stderr "$HOOK_SHELL" "$WRAPPER" 1 "$BATS_TEST_TMPDIR/hook.sh" <<<'the tool call'
}

# Fails unless the call is blocked, with a reason that contains the second argument
blocks() {
  wrap "$1"
  if [ "$status" -ne 2 ] || [ -n "$output" ] || [[ "$stderr" != *"$2"* ]]; then
    printf 'expected a block (%s), got exit code %s: %s\n%s\n' "$2" "$status" "$1" "$stderr" >&2
    return 1
  fi
}

@test "a silent hook passes the call" {
  wrap 'exit 0'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ -z "$stderr" ]
}

@test "a denial is handed on unchanged" {
  wrap "printf '%s\n' '$denial'"
  [ "$status" -eq 0 ]
  [ "$output" = "$denial" ]
  [ -z "$stderr" ]
}

@test "the hook gets the tool call" {
  blocks 'cat; exit 1' 'the tool call'
}

@test "a hook that fails blocks the call, whatever it printed" {
  blocks 'exit 1' 'exit code 1'
  blocks 'exit 2' 'exit code 2'
  blocks "printf '%s\n' '$denial'; exit 1" 'exit code 1'
  blocks 'if' 'exit code 2'
  blocks 'kill -SEGV $$' 'exit code 139'
}

@test "a hook that does not exist blocks the call" {
  run --separate-stderr "$HOOK_SHELL" "$WRAPPER" 1 "$BATS_TEST_TMPDIR/none.sh" <<<'the tool call'
  [ "$status" -eq 2 ]
  [ -z "$output" ]
}

@test "a hook that takes too long blocks the call, also one that ignores being stopped" {
  blocks 'sleep 20' 'its limit is 1 seconds'
  blocks "trap '' TERM; sleep 20; sleep 20" 'its limit is 1 seconds'
}

@test "every other answer blocks the call" {
  blocks 'echo done' 'other than a denial'
  blocks "echo '{}'" 'other than a denial'
  blocks "echo '${denial/deny/allow}'" 'other than a denial'
  blocks "echo '${denial/deny/ask}'" 'other than a denial'
  blocks "echo '${denial/PreToolUse/Stop}'" 'other than a denial'
  blocks "echo '$denial'; echo '$denial'" 'other than a denial'
  blocks "echo '$denial'; echo done" 'other than a denial'
}

# A hook goes on when one of its tools cannot run, and the check that needed it finds nothing
@test "an error message blocks the call, even when the hook ends well" {
  blocks 'if no-such-tool; then echo; fi; exit 0' 'no-such-tool'
  blocks "no-such-tool; echo '$denial'" 'no-such-tool'
}
