#!/usr/bin/env bats
# The wrapper around codegraph: every start brings the git-crypt files into codegraph.json.
#
# The build (../package.nix) passes in:
#   WRAPPED       the built codegraph with the wrapper around it
#   WRAPPER       ../git-crypt-exclude-wrapper.sh
#   WRAPPER_SHELL the shell it runs with

bats_require_minimum_version 1.5.0

# A repository with an index, and a codegraph that only shows how it was called
setup() {
  repo="$(realpath "$BATS_TEST_TMPDIR")/repo"
  mkdir -p "$repo/sub/deep" "$repo/.codegraph"
  git -C "$repo" init --quiet
  printf '%s\n' 'secret.nix filter=git-crypt-pq diff=git-crypt-pq' 'sub/here.nix filter=git-crypt' \
    >"$repo/.gitattributes"
  touch "$repo/.codegraph/codegraph.db" "$repo/plain.nix" "$repo/secret.nix" "$repo/sub/here.nix" \
    "$repo/sub/plain.nix" "$repo/sub/deep/secret.nix" "$repo/sub/deep/here.nix"

  fake="$BATS_TEST_TMPDIR/codegraph"
  printf '#!%s\necho "called with: $*"\ncat\n' "$WRAPPER_SHELL" >"$fake"
  chmod +x "$fake"
}

# Runs the wrapper in the given directory with the further arguments
start() {
  local dir="$1"
  shift
  cd "$dir"
  run --separate-stderr "$WRAPPER_SHELL" "$WRAPPER" "$fake" "$@" <<<'the input'
}

excluded() {
  jq -c '.exclude' "$1/codegraph.json"
}

all='["/secret.nix","/sub/deep/secret.nix","/sub/here.nix"]'

@test "the git-crypt files are excluded, and only those" {
  start "$repo" serve --mcp
  [ "$status" -eq 0 ]
  [ "$(excluded "$repo")" = "$all" ]
}

@test "codegraph gets its arguments and its input, and nothing else is printed" {
  start "$repo" explore 'two words'
  [ "$output" = "called with: explore two words
the input" ]
  [ -z "$stderr" ]
}

@test "a file that gets encrypted later is excluded from the next start on" {
  start "$repo" status
  echo 'plain.nix filter=git-crypt' >>"$repo/.gitattributes"
  start "$repo" status
  [ "$(excluded "$repo")" = '["/plain.nix","/secret.nix","/sub/deep/secret.nix","/sub/here.nix","/sub/plain.nix"]' ]
}

@test "without git-crypt files nothing is written" {
  echo '*.nix text' >"$repo/.gitattributes"
  start "$repo" status
  [ "$status" -eq 0 ]
  [ ! -e "$repo/codegraph.json" ]
}

@test "outside of a repository nothing is written" {
  mkdir "$BATS_TEST_TMPDIR/plain"
  start "$BATS_TEST_TMPDIR/plain" status
  [ "$status" -eq 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/plain/codegraph.json" ]
}

@test "the project is the nearest directory with an index" {
  start "$repo/sub/deep" serve --mcp
  [ "$(excluded "$repo")" = "$all" ]
  [ ! -e "$repo/sub/deep/codegraph.json" ]
}

@test "a project that is named as an argument is covered" {
  mkdir "$BATS_TEST_TMPDIR/elsewhere"
  start "$BATS_TEST_TMPDIR/elsewhere" index "$repo"
  [ "$(excluded "$repo")" = "$all" ]
  mv "$repo/codegraph.json" "$BATS_TEST_TMPDIR/first.json"
  start "$BATS_TEST_TMPDIR/elsewhere" serve --mcp "--path=$repo"
  [ "$(excluded "$repo")" = "$all" ]
}

@test "init covers the directory itself, also below another project" {
  start "$repo" init sub
  [ "$(excluded "$repo/sub")" = '["/deep/secret.nix","/here.nix"]' ]
}

@test "what codegraph.json already holds is kept, and the git-crypt files come last" {
  echo '{"exclude": ["*.x", "!keep.x", "/secret.nix"], "webRoot": "public"}' >"$repo/codegraph.json"
  start "$repo" status
  [ "$(jq -c . "$repo/codegraph.json")" = '{"exclude":["*.x","!keep.x","/secret.nix","/sub/deep/secret.nix","/sub/here.nix"],"webRoot":"public"}' ]
}

@test "a second start leaves the file alone" {
  start "$repo" status
  chmod a-w "$repo/codegraph.json" "$repo"
  start "$repo" status
  chmod u+w "$repo"
  [ "$status" -eq 0 ]
}

@test "codegraph is not started when the files cannot be excluded" {
  echo 'not json' >"$repo/codegraph.json"
  start "$repo" status
  [ "$status" -ne 0 ]
  [ -z "$output" ]
  [[ "$stderr" == *'codegraph.json'* ]]
}

@test "codegraph is not started when git gives no answer" {
  mkdir "$BATS_TEST_TMPDIR/broken"
  : >"$BATS_TEST_TMPDIR/broken/.git"
  start "$BATS_TEST_TMPDIR/broken" status
  [ "$status" -ne 0 ]
  [ -z "$output" ]
}

@test "built codegraph: no git-crypt file gets into the index, whatever its name" {
  export HOME="$BATS_TEST_TMPDIR" CODEGRAPH_NO_DAEMON=1 CODEGRAPH_TELEMETRY=0
  project="$BATS_TEST_TMPDIR/real"
  mkdir -p "$project/with space"
  git -C "$project" init --quiet
  echo '**/secret* filter=git-crypt' >"$project/.gitattributes"
  for file in plain.nix 'with space/plain.nix' secret.nix 'with space/secret.nix' 'secret [1].nix' 'secret*.nix'; do
    echo '{ value = 1; }' >"$project/$file"
  done
  cd "$project"
  "$WRAPPED" init . >/dev/null
  run --separate-stderr "$WRAPPED" files --format flat
  [ "$status" -eq 0 ]
  [[ "$output" == *plain.nix* ]]
  [[ "$output" != *secret* ]]
}
