{
  runCommand,
  bats,
  jq,

  # The Claude Code whose built-in lines the declared ones are compared with
  claude-code,
  # ../environment.nix
  environment,
}:
# Fails when the lines of ../environment.nix no longer fit the built-in ones of this Claude Code:
# the settings replace the built-in list as a whole, so a line that Claude Code adds or rewords
# would otherwise be dropped or kept in its old wording without anyone noticing.
#
# The comparison itself is ./mismatches.jq. Its tests in ./tests run first.
runCommand "claude-auto-mode-environment"
  {
    nativeBuildInputs = [
      bats
      claude-code
      jq
    ];
    declared = builtins.toJSON environment;
    passAsFile = [ "declared" ];
  }
  ''
    bats ${./.}/tests
    export HOME="$TMPDIR"
    claude auto-mode defaults >defaults.json
    jq --slurp --slurpfile declared "$declaredPath" -f ${./mismatches.jq} defaults.json
    touch "$out"
  ''
