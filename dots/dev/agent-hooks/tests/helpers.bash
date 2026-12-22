# shellcheck shell=bash
# Helpers of the test files. A case names a tool call and whether the hook lets it pass:
#
#   allows '<command>'               denies '<command>'
#   allows_tool <Tool> '<path>'      denies_tool <Tool> '<path>'
#
# The session directory of the call is $cwd, by default one that does not exist:
#
#   cwd=/p/app denies '<command>'
#
# A shell command comes from the Bash tool, unless $tool names another one:
#
#   tool=Monitor denies '<command>'
#
# $hook_path is the PATH the hook runs with, to hand it a tool that fails:
#
#   hook_path="$(failing sed 1):$PATH" denies '<command>'
#
# The build (../default.nix) passes in:
#   HOOK_SCRIPT    the script of the hook under test, without the wrapper around it
#   HOOK_SHELL     the shell that the built hook runs it with

# Fails unless the hook answers the tool call (JSON) with the expected decision. A hook that
# fails is neither: otherwise a broken hook would pass every case that expects a deny.
expect_decision() {
  local expected="$1" call="$2" answer status=0 actual
  answer="$(printf '%s' "$call" | PATH="${hook_path:-$PATH}" "$HOOK_SHELL" "$HOOK_SCRIPT" 2>/dev/null)" ||
    status=$?
  if [ "$status" -ne 0 ]; then
    actual="a failure (exit code $status)"
  elif [ -z "$answer" ]; then
    actual=allow
  elif printf '%s' "$answer" |
    jq -e '.hookSpecificOutput.permissionDecision == "deny"' >/dev/null 2>&1; then
    actual=deny
  else
    actual="an unreadable answer"
  fi
  if [ "$actual" != "$expected" ]; then
    printf 'expected %s, got %s: %.300s\n' "$expected" "$actual" "$call" >&2
    return 1
  fi
}

# The command goes in on stdin: as an argument, a very long one would not reach jq
shell_call() {
  printf '%s' "$1" | jq -Rs --arg tool "${tool:-Bash}" --arg cwd "${cwd:-/tmp/x}" \
    '{tool_name: $tool, cwd: $cwd, tool_input: {command: .}}'
}

# The file tools name their path differently
tool_call() {
  local field
  case "$1" in
    Grep) field=path ;;
    NotebookEdit) field=notebook_path ;;
    *) field=file_path ;;
  esac
  jq -n --arg tool "$1" --arg field "$field" --arg path "$2" --arg cwd "${cwd:-/tmp/x}" \
    '{tool_name: $tool, cwd: $cwd, tool_input: {($field): $path}}'
}

allows() { expect_decision allow "$(shell_call "$1")"; }
denies() { expect_decision deny "$(shell_call "$1")"; }
allows_tool() { expect_decision allow "$(tool_call "$1" "$2")"; }
denies_tool() { expect_decision deny "$(tool_call "$1" "$2")"; }

# Prints a directory that holds nothing but a command of the given name, which fails with the
# given exit code. In front of the PATH of the hook it stands in for the real tool.
failing() {
  local dir="$BATS_TEST_TMPDIR/failing-$1"
  mkdir -p "$dir"
  printf '#!%s\nexit %s\n' "$BASH" "$2" >"$dir/$1"
  chmod +x "$dir/$1"
  printf '%s' "$dir"
}
