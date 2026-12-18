# shellcheck shell=bash
# Roll out the published configuration: switch this machine, then deploy
# MainServer. Changes nothing in git.
#
# Not a standalone script: needs the functions of lib.sh, see there.
#
# Order of the steps:
#   1. Check that the working tree is exactly the published state, so every
#      machine runs a configuration that is in git.
#   2. Evaluate every configuration of the flake before any machine is
#      switched. deploy-rs' own check in step 4 covers only the system it runs
#      on, so on the Mac it does not evaluate MainServer.
#   3. Switch this machine first: it is the least critical one, so a broken
#      configuration shows here before it reaches production.
#   4. Deploy MainServer last.

step "[1/4] Checking preconditions..."
enter_repo_root
require_clean_worktree
require_in_sync_with_upstream

step "[2/4] Evaluating all configurations..."
"${NIX[@]}" flake check --no-build --all-systems ||
  die "evaluation failed; no machine was switched."

step "[3/4] Switching this machine..."
rebuild switch ||
  die "switching this machine failed; MainServer was not deployed."

step "[4/4] Deploying MainServer..."
"${NIX[@]}" run .#deployMainServer ||
  die "deploying MainServer failed; this machine is already switched."

ok "This machine is switched and MainServer is deployed."
