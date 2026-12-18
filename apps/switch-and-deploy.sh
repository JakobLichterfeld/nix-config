# shellcheck shell=bash
# Roll out the published configuration: switch this machine, then deploy
# MainServer. Changes nothing in git.
#
# Not a standalone script: needs the functions of lib.sh, see there.
#
# Order of the steps:
#   1. Check that the working tree is exactly the published state, so every
#      machine runs a configuration that is in git.
#   2. Switch this machine first: it is the least critical one, so a broken
#      configuration shows here before it reaches production.
#   3. Deploy MainServer last.

echo "[1/3] Checking preconditions..."
enter_repo_root
require_clean_worktree
require_in_sync_with_upstream

echo "[2/3] Switching this machine..."
rebuild switch ||
  die "switching this machine failed; MainServer was not deployed."

echo "[3/3] Deploying MainServer..."
"${NIX[@]}" run .#deployMainServer ||
  die "deploying MainServer failed; this machine is already switched."

ok "This machine is switched and MainServer is deployed."
