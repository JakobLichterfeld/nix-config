# shellcheck shell=bash
# Shared functions of the app scripts in this directory.
#
# Not a standalone script: flake.nix puts this file in front of an app script
# (see `updateDependencies` and `switchAndDeploy`), so run the apps with
# `nix run .#<app>`.
set -euo pipefail

# shellcheck disable=SC2034 # used by the app scripts this file is put in front of
NIX=(nix --experimental-features 'nix-command flakes')

# Lines of the app scripts carry a prefix, so they stand out from the output of
# the tools they call: `step` starts a numbered step and sets it off with an
# empty line, `substep` names one part of a step.
step() {
  printf '\n==> %s\n' "$*"
}

substep() {
  echo "--> $*"
}

# Markers that make the outcome of a run recognizable at a glance in long
# build output: `ok` once at the successful end of a run, `die` on failure.
# Both are set off with an empty line like a step.
ok() {
  printf '\n✅ %s\n' "$*"
}

die() {
  printf '\n❌ Error: %s\n' "$*" >&2
  exit 1
}

enter_repo_root() {
  local repo_root
  repo_root="$(git rev-parse --show-toplevel)" || die "not inside a git repository."
  cd "$repo_root"
}

current_branch() {
  git symbolic-ref --quiet --short HEAD || die "HEAD is detached; check out a branch first."
}

# Name of the remote the given branch tracks.
upstream_remote() {
  local branch="$1"
  git config --get "branch.${branch}.remote" ||
    die "branch '${branch}' has no upstream; set one with 'git push --set-upstream <remote> ${branch}'."
}

# Full ref (refs/heads/...) the given branch tracks on its remote.
upstream_ref() {
  local branch="$1"
  git config --get "branch.${branch}.merge" ||
    die "branch '${branch}' has no upstream branch configured."
}

require_clean_worktree() {
  local status
  status="$(git status --porcelain)"
  if [[ -n "$status" ]]; then
    echo "$status" >&2
    die "working tree is not clean; commit or discard the changes above first."
  fi
}

# The local branch and its upstream must be the same commit, so what is built
# and switched to is exactly what is published.
require_in_sync_with_upstream() {
  local branch remote counts behind ahead
  branch="$(current_branch)"
  remote="$(upstream_remote "$branch")"
  git fetch "$remote"
  counts="$(git rev-list --count --left-right '@{upstream}...HEAD')"
  read -r behind ahead <<<"$counts"
  if [[ "$behind" -ne 0 || "$ahead" -ne 0 ]]; then
    die "branch '${branch}' is ${ahead} commit(s) ahead of and ${behind} commit(s) behind its upstream; synchronize first."
  fi
}

# Run darwin-rebuild or nixos-rebuild for this machine with the given action
# (build, switch). Only switching on macOS needs root.
rebuild() {
  local action="$1"
  if [[ "$(uname -s)" == "Darwin" ]]; then
    if [[ "$action" == "switch" ]]; then
      "${SUDO_WRAPPER:-sudo}" darwin-rebuild switch --flake .#
    else
      darwin-rebuild "$action" --flake .#
    fi
  else
    nixos-rebuild "$action" --flake .#
  fi
}
