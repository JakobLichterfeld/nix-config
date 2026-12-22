{
  lib,
  stdenvNoCC,
  makeWrapper,
  bashInteractive,
  coreutils,
  jq,
  bats,
  shellcheck,
}:
# Builds a PreToolUse hook of Claude Code that can only deny. The result is one program that runs
# the script of the hook inside ./fail-closed-wrapper.sh, with a fixed shell and fixed tools.
#
# The build runs the tests of the wrapper and those of the hook, so a hook that fails one of them
# never becomes part of a generation.
{
  # Name of the hook: ./<name>/<name>.sh is its script, ./<name>/tests are its tests
  name,
  # Packages with the commands that the script calls, besides coreutils and jq
  tools,
  # Environment variables that the script reads
  variables ? { },
  # Environment variables that only its tests read
  testVariables ? { },
  # Time limit of the script. Claude Code has to wait longer than that, so that the wrapper can
  # still report the reason.
  seconds,
}:
let
  # Copied as a whole, because the test files load the helpers through a relative path
  hooks = "${./.}";
  wrapper = "${hooks}/fail-closed-wrapper.sh";
  script = "${hooks}/${name}/${name}.sh";

  # Not writeShellApplication: its shell is built without compgen, which expands a glob
  shell = lib.getExe bashInteractive;

  allTools = [
    coreutils
    jq
  ] ++ tools;

  wrapperArguments =
    [
      "--set"
      "PATH"
      (lib.makeBinPath allTools)
    ]
    ++ lib.concatLists (
      lib.mapAttrsToList (variable: value: [
        "--set"
        variable
        value
      ]) variables
    )
    ++ [
      "--add-flags"
      "${wrapper} ${toString seconds} ${script}"
    ];
in
stdenvNoCC.mkDerivation {
  name = "claude-code-hook-${name}";

  dontUnpack = true;

  nativeBuildInputs = [ makeWrapper ];
  installPhase = ''
    runHook preInstall
    makeWrapper ${shell} "$out/bin/${name}" ${lib.escapeShellArgs wrapperArguments}
    runHook postInstall
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [
    bats
    shellcheck
  ] ++ allTools;
  # What the tests read, see the head of each test file
  env =
    variables
    // testVariables
    // {
      HOOK = "${placeholder "out"}/bin/${name}";
      HOOK_SCRIPT = script;
      HOOK_SHELL = shell;
      WRAPPER = wrapper;
    };
  installCheckPhase = ''
    runHook preInstallCheck
    shellcheck ${wrapper} ${script} ${hooks}/tests/helpers.bash
    bats ${hooks}/tests ${hooks}/${name}/tests
    runHook postInstallCheck
  '';

  passthru = { inherit seconds; };

  meta.mainProgram = name;
}
