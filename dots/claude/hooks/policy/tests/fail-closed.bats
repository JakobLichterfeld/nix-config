#!/usr/bin/env bats
# Fail closed: when a tool of the policy fails, the call is denied, never passed unchecked.

load ../../tests/helpers

# A directory the tests may not enter stays in the way of the cleanup otherwise
teardown() {
  chmod -R u+rwx "$BATS_TEST_TMPDIR"
}

@test "without jq every call is denied" {
  mkdir "$BATS_TEST_TMPDIR/empty"
  hook_path="$BATS_TEST_TMPDIR/empty" denies 'ls'
  hook_path="$BATS_TEST_TMPDIR/empty" denies_tool Read '/etc/hosts'
}

# Prints a directory with a jq that fails only when it is asked for the given field
jq_failing_on() {
  local dir="$BATS_TEST_TMPDIR/jq-failing-on$1"
  mkdir -p "$dir"
  printf '#!%s\ncase "$*" in *%s*) exit 1 ;; esac\nexec %s "$@"\n' \
    "$BASH" "$1" "$(command -v jq)" >"$dir/jq"
  chmod +x "$dir/jq"
  printf '%s' "$dir"
}

@test "when jq cannot read the session directory, the call is denied" {
  hook_path="$(jq_failing_on .cwd):$PATH"
  denies 'ls'
  denies_tool Read '/etc/hosts'
}

@test "when jq cannot read the path of a file tool, the call is denied" {
  hook_path="$(jq_failing_on .file_path):$PATH"
  for name in Read Edit Write NotebookEdit Grep; do
    denies_tool "$name" '/etc/hosts'
  done
  allows 'ls'
}

# Each allowlist removes what it allows with sed, and denies what is left
@test "when sed fails, every allowlist denies what it would allow" {
  hook_path="$(failing sed 1):$PATH"
  denies 'git status'
  denies 'git-crypt status'
  denies 'nix eval .#x'
  denies 'darwin-rebuild build'
  denies 'nix run nix-darwin -- build'
  denies 'curl -X POST http://localhost:3000/api'
  denies 'gh pr view 12'
  denies 'npx wrangler dev'
  denies 'npx tsx firebase_admin_sdk/src/cli.ts sendPromoEmails --dry-run'
  denies 'firebase projects:list'
  allows 'ls'
}

@test "when realpath cannot run, a path is denied instead of left unchecked" {
  hook_path="$(failing realpath 2):$PATH"
  denies_tool Read '/etc/hosts'
  cwd="$BATS_TEST_TMPDIR" denies 'cat file'
}

@test "when the paths of a command cannot be told apart, it is denied instead of left unchecked" {
  for name in tr grep; do
    hook_path="$(failing "$name" 2):$PATH"
    cwd="$BATS_TEST_TMPDIR" denies 'cat file'
  done
}

@test "a name longer than a file can have passes" {
  name="$(printf 'a%.0s' {1..300})"
  allows_tool Read "/tmp/$name"
  cwd="$BATS_TEST_TMPDIR" allows "cat $name"
}

@test "a session directory that cannot be entered denies the command" {
  mkdir "$BATS_TEST_TMPDIR/locked"
  chmod 000 "$BATS_TEST_TMPDIR/locked"
  cwd="$BATS_TEST_TMPDIR/locked" denies 'ls'
}
