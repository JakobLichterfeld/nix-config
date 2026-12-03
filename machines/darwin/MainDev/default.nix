{
  inputs,
  pkgs,
  lib,
  machinesSensitiveVars,
  ...
}:
let
  masApps = import ./masApps.nix;
  brews = import ./brews.nix;
  casks = import ./casks.nix;
in
{
  imports = [
    ./github-runner.nix
    ./secrets
  ];

  age.identityPaths = [ "/var/lib/agenix/id_ed25519" ];

  networking = {
    hostName = machinesSensitiveVars.MainDev.hostName;
  };
  time.timeZone = "Europe/Berlin";

  homebrew = {
    masApps = masApps;
    brews = brews;
    casks = casks;
  };

  environment.systemPackages =
    with inputs.nixpkgs-unstable.legacyPackages."${pkgs.stdenv.hostPlatform.system}";
    pkgs.callPackage ./packages.nix { };

  # PATH for the fvm global Flutter SDK (fvm: ./packages.nix)
  environment.systemPath = [
    "$HOME/fvm/default/bin"
  ];
}
