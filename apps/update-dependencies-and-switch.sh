#!/usr/bin/env bash
# Update flake.lock, publish it as a single commit and switch to the result.
#
# Order of the steps:
#   1. Check all preconditions before anything is modified.
#   2. Update flake.lock.
#   3. Verify the new flake.lock before it is published, because all machines
#      share it and this machine switches to it right away: evaluate every
#      configuration of the flake, build this machine's system and build
#      MainServer on MainServer (dry activation: nothing is switched there).
#      Configurations without a deploy (WslEnvDataIndexer) are only evaluated.
#   4. Commit flake.lock.
#   5. Push it, so the running system is always in git.
#   6. Switch.
set -euo pipefail

SUDO_CMD="${SUDO_WRAPPER:-sudo}"
COMMIT_MESSAGE="chore: update flake.lock with new dependency revisions"

die() {
  echo "Error: $*" >&2
  exit 1
}

rebuild() {
  local action="$1"
  if [[ "$(uname -s)" == "Darwin" ]]; then
    if [[ "$action" == "switch" ]]; then
      "$SUDO_CMD" darwin-rebuild switch --flake .#
    else
      darwin-rebuild "$action" --flake .#
    fi
  else
    nixos-rebuild "$action" --flake .#
  fi
}

echo "[1/6] Checking preconditions..."
repo_root="$(git rev-parse --show-toplevel)" || die "not inside a git repository."
cd "$repo_root"

branch="$(git symbolic-ref --quiet --short HEAD)" || die "HEAD is detached; check out a branch first."

# The push target is the configured upstream, so the checks below and the push
# always refer to the same remote branch.
remote="$(git config --get "branch.${branch}.remote")" ||
  die "branch '${branch}' has no upstream; set one with 'git push --set-upstream <remote> ${branch}'."
remote_ref="$(git config --get "branch.${branch}.merge")" ||
  die "branch '${branch}' has no upstream branch configured."

status="$(git status --porcelain)"
if [[ -n "$status" ]]; then
  echo "$status" >&2
  die "working tree is not clean; commit or discard the changes above first."
fi

# Local branch and upstream must be identical, so the push contains exactly the
# flake.lock commit and cannot be rejected as non-fast-forward.
git fetch "$remote"
counts="$(git rev-list --count --left-right '@{upstream}...HEAD')"
read -r behind ahead <<<"$counts"
if [[ "$behind" -ne 0 || "$ahead" -ne 0 ]]; then
  die "branch '${branch}' is ${ahead} commit(s) ahead of and ${behind} commit(s) behind its upstream; synchronize first."
fi

echo "[2/6] Updating flake.lock..."
nix --experimental-features 'nix-command flakes' flake update

status="$(git status --porcelain)"
case "$status" in
"")
  echo "flake.lock is already up to date; nothing to commit or push."
  echo "[6/6] Switching to the current configuration..."
  rebuild switch
  exit 0
  ;;
" M flake.lock") ;;
*)
  echo "$status" >&2
  die "the update changed more than flake.lock; see above."
  ;;
esac

echo "[3/6] Verifying the new flake.lock..."
unverified="flake.lock is left modified and nothing was committed. Discard it with 'git restore flake.lock'."
echo "Evaluating all configurations..."
nix --experimental-features 'nix-command flakes' flake check --no-build --all-systems ||
  die "evaluation failed; ${unverified}"
echo "Building this machine's system..."
rebuild build ||
  die "build failed; ${unverified}"
# --dry-activate builds on MainServer like a real deploy, but neither sets the
# system profile nor activates anything. The following real deploy reuses the
# build result.
echo "Building MainServer on MainServer (dry activation, nothing is switched)..."
nix --experimental-features 'nix-command flakes' run .#deployMainServer -- --dry-activate ||
  die "MainServer build failed; ${unverified}"

echo "[4/6] Committing flake.lock..."
git commit --message "$COMMIT_MESSAGE" -- flake.lock ||
  die "commit failed; nothing was pushed and the system was not switched."

echo "[5/6] Pushing to ${remote}..."
git push "$remote" "HEAD:${remote_ref}" ||
  die "push failed; the flake.lock commit exists only locally and the system was not switched."

echo "[6/6] Switching to the new configuration..."
rebuild switch
