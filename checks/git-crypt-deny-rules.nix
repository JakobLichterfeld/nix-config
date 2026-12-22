{
  lib,
  runCommand,
}:
# Fails when the deny rules of Claude Code for this repository (../.claude/settings.json) and the
# files that the .gitattributes files hand to git-crypt differ. The rules keep the agent from
# reading or writing a decrypted secret; they are a list of their own, so a file that gets
# encrypted later would stay readable without anyone noticing.
#
# The comparison happens during evaluation, so `nix flake check --no-build` runs it as well.
let
  inherit (import ../lib/git-crypt.nix { inherit lib; }) rulePaths;

  # Read covers the tools that read and search, Edit those that write
  expected = lib.concatMap (path: [
    "Read(${path})"
    "Edit(${path})"
  ]) rulePaths;

  declared = lib.filter (rule: lib.hasPrefix "Read(" rule || lib.hasPrefix "Edit(" rule) (
    (lib.importJSON ../.claude/settings.json).permissions.deny
  );

  missing = lib.subtractLists declared expected;
  stale = lib.subtractLists expected declared;
in
runCommand "git-crypt-deny-rules"
  {
    # The rules that .claude/settings.json has to hold: nix eval --json .#checks.<system>.git-crypt-deny-rules.expected
    passthru = { inherit expected; };

    rulesFit =
      assert lib.assertMsg (missing == [ ] && stale == [ ]) ''
        .claude/settings.json: the deny rules do not fit the git-crypt files of the .gitattributes files.
        Missing: ${lib.concatStringsSep " " missing}
        Without a git-crypt file: ${lib.concatStringsSep " " stale}
      '';
      true;
  }
  ''
    touch "$out"
  ''
