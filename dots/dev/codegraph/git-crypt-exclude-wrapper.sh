# shellcheck shell=bash
# Wrapper around codegraph that keeps git-crypt files out of its index.
#
# CodeGraph prints the source of every file in its index, and neither the deny
# rules nor the sandbox of Claude Code apply to that. It takes exclusions only
# from the codegraph.json of a project. So every start first writes the files
# that git names as encrypted into that file. If this fails, codegraph is not
# started.
#
# Usage: git-crypt-exclude-wrapper.sh <codegraph> [<argument of codegraph>...]
#
# Not covered: a file that gets encrypted while a server is running, until the
# next start, and the files of submodules.
set -euo pipefail

codegraph="$1"
shift

fail() {
  printf 'codegraph is not started, its index could contain git-crypt files: %s\n' "$1" >&2
  exit 1
}

# Prints the nearest directory, from the given one upwards, that holds the
# given path. Fails when there is none.
nearest_with() {
  local dir="$1"
  while [ ! -e "$dir/$2" ]; do
    [ "$dir" != / ] || return 1
    dir="$(dirname "$dir")"
  done
  printf '%s' "$dir"
}

# Prints the git-crypt files below a directory as a JSON list of patterns for
# codegraph.json, which are anchored there and match nothing but the file.
git_crypt_patterns() {
  git -C "$1" ls-files -z --cached --others --exclude-standard |
    git -C "$1" check-attr -z --stdin filter |
    jq -Rs '
      split("\u0000")
      | [range(0; length - 2; 3) as $i | {path: .[$i], filter: .[$i + 2]}]
      | map(select(.filter | startswith("git-crypt")) | "/" + (.path | gsub("(?<c>[\\\\*?\\[\\] ])"; "\\\(.c)")))
      | unique'
}

exclude_git_crypt_files() {
  local project="$1" config="$1/codegraph.json" patterns old='{}' new
  nearest_with "$project" .git >/dev/null || return 0

  patterns="$(git_crypt_patterns "$project")" || fail "git gave no answer for $project"
  [ "$patterns" != '[]' ] || return 0

  [ ! -e "$config" ] || old="$(<"$config")"
  # Last in the list, so that no earlier pattern with a ! brings a file back
  new="$(jq --argjson patterns "$patterns" \
    '.exclude = ((.exclude // []) - $patterns) + $patterns' <<<"$old")" ||
    fail "$config cannot be read"
  [ "$new" != "$old" ] || return 0

  # In one step: codegraph ignores a file that is only half written
  if ! { printf '%s\n' "$new" >"$config.$$" && mv "$config.$$" "$config"; }; then
    fail "$config cannot be written"
  fi
}

# The directories that codegraph can take as its project: the current one, and
# every argument that names one (index <path>, --path <path>, --path=<path>)
directories=("$PWD")
for argument in "$@"; do
  [ ! -d "${argument#*=}" ] || directories+=("$(cd "${argument#*=}" && pwd)")
done

for directory in "${directories[@]}"; do
  # init makes the directory itself a project. Otherwise the nearest index counts.
  if [ "${1-}" = init ]; then
    project="$directory"
  else
    project="$(nearest_with "$directory" .codegraph/codegraph.db)" || project="$directory"
  fi
  exclude_git_crypt_files "$project"
done

exec "$codegraph" "$@"
