{
  config,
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
    ../../../modules/darwin/default-file-handlers
    ../../../modules/darwin/spotlight-exclusions
    ../../../modules/darwin/syncthing
    ./github-runner.nix
    ./secrets
  ];

  age.identityPaths = [ "/var/lib/agenix/age_pq" ];

  networking = {
    hostName = machinesSensitiveVars.MainDev.hostName;
  };
  time.timeZone = "Europe/Berlin";

  homebrew = {
    masApps = masApps;
    brews = brews;
    casks = casks;
  };

  # Indexing the repositories costs CPU time on every dependency install and build, and what
  # the coding agents record should not show up in searches. A folder that does not exist,
  # because its agent is not installed, is skipped.
  system.spotlightExclusions = {
    enable = true;
    directories =
      map (directory: "${config.users.users.${config.system.primaryUser}.home}/${directory}")
        [
          "development/repos"
          ".claude"
          ".codex"
          ".copilot"
          ".cursor"
          ".gemini"
          ".local/share/opencode"
          "Library/Application Support/Claude" # browser caches and local storage
          "Library/Application Support/Codex" # browser caches and local storage
          "Library/Application Support/Cursor" # browser caches and local storage
        ];
  };

  # Source and configuration files, which Xcode and Warp claim otherwise
  # (Visual Studio Code: ./casks.nix).
  #
  # Left out on purpose: .swift and .plist (Xcode), .html (browser), .csv, .txt and .log
  # (their viewers), and .ts, which macOS takes for an MPEG-2 video.
  #
  # Extensions that macOS has no type for, such as .nix, .rs, .go or .dart, cannot be set.
  system.defaultFileHandlers = {
    enable = true;
    handlers = lib.genAttrs [
      # data and configuration
      "public.json"
      ".yaml"
      ".yml"
      ".toml"
      ".xml"
      ".ini"
      ".cfg"
      ".sql"
      ".proto"
      ".diff"
      ".patch"
      # documentation
      ".md"
      ".markdown"
      # shell
      ".sh"
      ".bash"
      ".zsh"
      # source code
      ".py"
      ".js"
      ".mjs"
      ".tsx"
      ".css"
      ".rb"
      ".php"
      ".c"
      ".h"
      ".cpp"
      ".java"
    ] (_: "com.microsoft.VSCode");
  };

  services.syncthing-node = {
    enable = true;
    guiPasswordFile = config.age.secrets.syncthingGuiPasswordMainDev.path;
  };

  environment.systemPackages =
    with inputs.nixpkgs-unstable.legacyPackages."${pkgs.stdenv.hostPlatform.system}";
    pkgs.callPackage ./packages.nix { }
    ++ [
      # Used by `nix run .#deployMainServer` and not in any binary cache. Being part of the
      # system keeps garbage collection from forcing a rebuild from source on the next deploy.
      inputs.deploy-rs.packages."${pkgs.stdenv.hostPlatform.system}".deploy-rs
    ];

  # PATH for the fvm global Flutter SDK (fvm: ./packages.nix)
  environment.systemPath = [
    "$HOME/fvm/default/bin"
  ];
}
