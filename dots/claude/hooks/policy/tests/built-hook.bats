#!/usr/bin/env bats
# What the build adds to the policy: its shell, its tools, the names of the apps, the wrapper.
#
# The build (../../default.nix) passes in:
#   HOOK           the built hook, as Claude Code calls it
#   FLAKE_APPS     see ./flake-apps.bats

bats_require_minimum_version 1.5.0

load ../../tests/helpers

setup() {
  repo="$(realpath "$BATS_TEST_TMPDIR")/repo"
  mkdir "$repo"
  git -C "$repo" init --quiet
  echo 'secret.nix filter=git-crypt' >"$repo/.gitattributes"
  touch "$repo/secret.nix" "$repo/plain.nix"
}

# Runs the built hook for a shell command in the repository. Nothing of the environment of the
# tests reaches it, so what it needs has to come from the build.
built() {
  local call
  call="$(cwd="$repo" shell_call "$1")"
  run --separate-stderr env -i PATH=/nonexistent "$HOOK" <<<"$call"
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
}

# Goes through every check, so a tool that is missing in the build shows here
@test "built hook: a harmless command passes in silence" {
  built 'ls "plain.nix" p*.nix'
  [ -z "$output" ]
}

@test "built hook: a denial comes through the wrapper" {
  built 'sudo ls'
  [[ "$output" == *'"deny"'*'sudo is not allowed'* ]]
}

# Expanding a glob takes a shell with compgen, which the default one of nixpkgs does not have
@test "built hook: a glob that matches a git-crypt file is denied" {
  built 'cat s*.nix'
  [[ "$output" == *'"deny"'*'is encrypted with git-crypt'* ]]
}

grep_failures=(
  'kill -KILL "$BASHPID"'
  'echo "grep: memory exhausted" >&2; return 2'
  '/no/such/grep'
)

# Runs the built hook for a tool call (JSON) with a grep that fails in the given way. The build fixes
# the path of grep, so a function from the environment stands in for it.
built_with_failing_grep() {
  run --separate-stderr env -i PATH=/nonexistent "BASH_FUNC_grep%%=() { $1; }" "$HOOK" <<<"$2"
  printf 'grep: %s\nexit code: %s\noutput: %s\nstderr: %s\n' "$1" "$status" "$output" "$stderr"
}

@test "built hook: when grep fails, the wrapper blocks a command that the policy would deny" {
  for failure in "${grep_failures[@]}"; do
    built_with_failing_grep "$failure" "$(shell_call 'sudo ls')"
    [ "$status" -eq 2 ]
    [ -z "$output" ]
    [[ "$stderr" == 'Blocked by hook: '* ]]
  done
}

@test "built hook: when grep fails, the policy still denies a git-crypt file" {
  for failure in "${grep_failures[@]}"; do
    built_with_failing_grep "$failure" "$(cwd="$repo" tool_call Read "$repo/secret.nix")"
    [ "$status" -eq 0 ]
    [[ "$output" == *'"deny"'*'is encrypted with git-crypt'* ]]
    [ -z "$stderr" ]
  done
}

# Every word of a command is looked at, and running into the time limit blocks the call
@test "built hook: a long command is checked within the time limit" {
  words="$(printf 'word%s ' {1..10000})"
  built "echo $words; cat plain.nix"
  [ -z "$output" ]
  built "echo $words; cat secret.nix"
  [[ "$output" == *'"deny"'*'is encrypted with git-crypt'* ]]
}

@test "built hook: every app of the flake is denied" {
  [ -n "$FLAKE_APPS" ]
  for app in $FLAKE_APPS; do
    built "nix run .#$app"
    [[ "$output" == *'"deny"'*'the apps of the nix-config flake'* ]]
  done
}
