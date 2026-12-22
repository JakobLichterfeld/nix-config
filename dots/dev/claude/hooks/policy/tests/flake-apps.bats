#!/usr/bin/env bats
# The apps of the flake: every one switches, deploys, or commits and pushes.
#
# The build (../default.nix) passes in:
#   NIX_CONFIG_APPS,
#   NIX_CONFIG_APP_PROGRAMS    what the policy itself reads, see its header
#   FLAKE_APPS,
#   FLAKE_APP_PROGRAMS         the same names as plain lists, in the same order, for the tests
#                              that go through them

load ../../tests/helpers

# The names of the apps and of their executables, in the same order. Without a name to go
# through, the tests below would check nothing.
setup() {
  read -ra apps <<<"${FLAKE_APPS:-}"
  read -ra programs <<<"${FLAKE_APP_PROGRAMS:-}"
  [ "${#apps[@]}" -gt 0 ] && [ "${#apps[@]}" -eq "${#programs[@]}" ]
}

@test "nix run of an app is denied" {
  for app in "${apps[@]}"; do
    denies "nix run .#$app"
    denies "nix run .#$app -- --dry-activate"
    denies "nix run '.#$app'"
    denies "nix run \".#$app\";echo done"
    denies "nix --extra-experimental-features 'nix-command flakes' run .#$app"
    denies "nix run .#apps.aarch64-darwin.$app"
    denies "nix run /Users/x/nix-config#$app"
    denies "cd ~/repo && nix run .#$app"
  done
}

@test "the built executable of an app is denied" {
  for i in "${!apps[@]}"; do
    app="${apps[i]}" program="${programs[i]}"
    denies "./result/bin/$program"
    denies "nix build .#$app && result/bin/$program"
    denies "$program --dry-activate"
    denies "$program"
    denies "\"$program\""
  done
}

@test "building and inspecting an app, and other names, pass" {
  for i in "${!apps[@]}"; do
    app="${apps[i]}" program="${programs[i]}"
    allows "nix build .#$app"
    allows "nix build .#apps.aarch64-darwin.$app.program"
    allows "nix derivation show .#$app"
    allows "nix run .#${app}Foo"
    allows "cat apps/$program.sh"
    allows "grep -n $app flake.nix"
    allows "bat apps/$program.sh apps/lib.sh"
  done
  allows 'nix run .#notAnAppOfThisFlake'
  allows 'nix flake show'
}

# Without the names, the rule above would deny nothing
@test "without the names of the flake apps every call is denied" {
  NIX_CONFIG_APPS='' denies 'ls'
  NIX_CONFIG_APP_PROGRAMS='' denies 'ls'
  (unset NIX_CONFIG_APPS && denies 'ls')
  (unset NIX_CONFIG_APP_PROGRAMS && denies 'ls')
}
