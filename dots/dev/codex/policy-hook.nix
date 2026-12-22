{
  inputs,
  lib,
  pkgs,
  ...
}:
# Checks the shell commands of Codex against the policy described in the header of
# ../agent-hooks/policy/policy.sh.
#
# A module of the system, not of Home-Manager: Codex skips a hook in ~/.codex until the user has
# reviewed it, again after every change, and the path of this one changes with the policy. A hook in
# /etc/codex is trusted without a review, and the user cannot switch it off by accident.
let
  policyHook = pkgs.callPackage ../agent-hooks/policy {
    flakeApps = inputs.self.apps.${pkgs.stdenv.hostPlatform.system};
  };
in
{
  environment.etc."codex/hooks.json".source = (pkgs.formats.json { }).generate "codex-hooks.json" {
    hooks.PreToolUse = [
      {
        matcher = "^Bash$";
        hooks = [
          {
            type = "command";
            command = lib.getExe policyHook;
            # Longer than the hook gives its policy: Codex lets a call pass when a hook runs into
            # this limit, while the hook itself blocks when its policy takes too long
            timeout = policyHook.seconds + 10;
            statusMessage = "Checking tool call against policy";
          }
        ];
      }
    ];
  };
}
