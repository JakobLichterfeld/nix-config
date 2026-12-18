# shellcheck shell=bash
# Update flake.lock and publish it as a single commit. Nothing is switched:
# roll the result out with `nix run .#switchAndDeploy`.
#
# Not a standalone script: needs the functions of lib.sh, see there.
#
# Order of the steps:
#   1. Check all preconditions before anything is modified.
#   2. Update flake.lock.
#   3. Verify the new flake.lock before it is published, because all machines
#      share it: evaluate every configuration of the flake, build this
#      machine's system and build MainServer on MainServer (dry activation:
#      nothing is switched there). Configurations without a deploy
#      (WslEnvDataIndexer) are only evaluated.
#   4. Commit flake.lock.
#   5. Push it.

COMMIT_MESSAGE="chore: update flake.lock with new dependency revisions"

step "[1/5] Checking preconditions..."
enter_repo_root
require_clean_worktree
require_in_sync_with_upstream

# The push target is the configured upstream, so the check above and the push
# refer to the same remote branch.
branch="$(current_branch)"
remote="$(upstream_remote "$branch")"
remote_ref="$(upstream_ref "$branch")"

step "[2/5] Updating flake.lock..."
"${NIX[@]}" flake update

status="$(git status --porcelain)"
case "$status" in
"")
  ok "flake.lock is already up to date; nothing to commit or push."
  exit 0
  ;;
" M flake.lock") ;;
*)
  echo "$status" >&2
  die "the update changed more than flake.lock; see above."
  ;;
esac

step "[3/5] Verifying the new flake.lock..."
unverified="flake.lock is left modified and nothing was committed. Discard it with 'git restore flake.lock'."
# flake.lock is modified on purpose until step 4, so Nix's warning about a dirty
# Git tree would only repeat that with every call.
export NIX_CONFIG="${NIX_CONFIG:+${NIX_CONFIG}$'\n'}warn-dirty = false"
substep "Evaluating all configurations..."
"${NIX[@]}" flake check --no-build --all-systems ||
  die "evaluation failed; ${unverified}"
# No substep line: darwin-rebuild and nixos-rebuild announce the build themselves.
rebuild build ||
  die "build failed; ${unverified}"
# --dry-activate builds on MainServer like a real deploy, but neither sets the
# system profile nor activates anything. The real deploy reuses the build
# result. deploy-rs' own `nix flake check` stays on although it repeats the
# evaluation above: on a Linux machine it also builds the deploy-rs checks.
substep "Building MainServer on MainServer (dry activation, nothing is switched)..."
"${NIX[@]}" run .#deployMainServer -- --dry-activate ||
  die "MainServer build failed; ${unverified}"

step "[4/5] Committing flake.lock..."
git commit --message "$COMMIT_MESSAGE" -- flake.lock ||
  die "commit failed; nothing was pushed."

step "[5/5] Pushing to ${remote}..."
git push "$remote" "HEAD:${remote_ref}" ||
  die "push failed; the flake.lock commit exists only locally."

ok "flake.lock is updated, verified and pushed. Roll out with: nix run .#switchAndDeploy"
