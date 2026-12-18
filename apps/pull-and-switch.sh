# shellcheck shell=bash
# Pull the published configuration into this checkout and switch this machine
# to it. Deploys nothing to other machines.
#
# Not a standalone script: needs the functions of lib.sh, see there.

step "[1/2] Pulling latest config from Git and rebase if needed..."
enter_repo_root
# Use --rebase to maintain a clean, linear history, especially for config updates on target machines.
git pull --rebase ||
  die "pull failed; this machine was not switched."

step "[2/2] Rebuilding and switching this machine..."
rebuild switch ||
  die "switching this machine failed; the pulled configuration is checked out but not active."

ok "This machine is switched to the pulled configuration."
