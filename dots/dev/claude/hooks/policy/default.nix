{
  lib,
  callPackage,
  gitMinimal,
  gnugrep,
  gnused,

  # The apps of the flake for this system: the policy denies running them
  flakeApps,
}:
# The hook that checks tool calls against the policy in the header of ./policy.sh.
let
  names = lib.attrNames flakeApps;

  # Only the names of the executables: with the context of the store paths, the hook would depend on
  # the apps and build them
  programs = map (app: baseNameOf (builtins.unsafeDiscardStringContext app.program)) (
    lib.attrValues flakeApps
  );

  toAlternation = lib.concatMapStringsSep "|" lib.escapeRegex;
in
assert lib.assertMsg (flakeApps != { }) ''
  dots/dev/claude/hooks/policy: the flake has no apps for this system, so the policy could not deny them.
'';
callPackage ../. { } {
  name = "policy";

  tools = [
    gitMinimal
    gnugrep
    gnused
  ];

  variables = {
    NIX_CONFIG_APPS = toAlternation names;
    NIX_CONFIG_APP_PROGRAMS = toAlternation programs;
  };
  testVariables = {
    FLAKE_APPS = toString names;
    FLAKE_APP_PROGRAMS = toString programs;
  };

  seconds = 10;
}
