{
  lib,
  stdenvNoCC,
  makeWrapper,
  runtimeShell,
  bats,
  codegraph,
  coreutils,
  gitMinimal,
  jq,
  shellcheck,
}:
# codegraph from nixpkgs inside ./git-crypt-exclude-wrapper.sh. The build runs the tests in ./tests.
let
  source = "${./.}";
  wrapper = "${source}/git-crypt-exclude-wrapper.sh";
  tools = [
    coreutils
    gitMinimal
    jq
  ];
in
stdenvNoCC.mkDerivation {
  pname = "codegraph-without-git-crypt-files";
  inherit (codegraph) version;

  dontUnpack = true;

  nativeBuildInputs = [ makeWrapper ];
  installPhase = ''
    runHook preInstall
    makeWrapper ${runtimeShell} "$out/bin/codegraph" \
      --prefix PATH : ${lib.makeBinPath tools} \
      --add-flags "${wrapper} ${lib.getExe codegraph}"
    runHook postInstall
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [
    bats
    shellcheck
  ] ++ tools;
  # What the tests read, see their head
  env = {
    WRAPPED = "${placeholder "out"}/bin/codegraph";
    WRAPPER = wrapper;
    WRAPPER_SHELL = runtimeShell;
  };
  installCheckPhase = ''
    runHook preInstallCheck
    shellcheck ${wrapper}
    bats ${source}/tests
    runHook postInstallCheck
  '';

  meta.mainProgram = "codegraph";
}
