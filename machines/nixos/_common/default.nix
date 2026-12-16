{
  inputs,
  config,
  pkgs,
  lib,
  machinesSensitiveVars,
  ...
}:
{
  system.stateVersion = "26.11";
  system.autoUpgrade = {
    enable = false;
    flake = "/etc/nixos\\?submodules=1";
    flags = [
      "--update-input"
      "nixpkgs"
      "-L" # print build logs
    ];
    dates = "Sat *-*-* 06:00:00";
    randomizedDelaySec = "45min";
    allowReboot = false;
  };

  imports = [
    ./filesystems
    ./nix
    ./terminal-multiplexer
  ];

  time.timeZone = "Europe/Berlin";

  console.keyMap = "de";

  users.users = {
    root = {
      hashedPasswordFile = config.age.secrets.hashedUserPassword.path;
    };
  };
  services.openssh = {
    enable = lib.mkDefault true;
    settings = {
      PasswordAuthentication = lib.mkDefault false;
      LoginGraceTime = 0;
      PermitRootLogin = "no";
    };
    ports = [ machinesSensitiveVars.MainServer.sshPort ];
    hostKeys = [
      {
        path = "/persist/ssh/ssh_host_ed25519_key";
        type = "ed25519";
      }
      {
        path = "/persist/ssh/ssh_host_rsa_key";
        type = "rsa";
        bits = 4096;
      }
    ];
  };

  networking.firewall.allowedTCPPorts = [
    machinesSensitiveVars.MainServer.sshPort
  ];

  programs.git.enable = true;
  programs.mosh.enable = true;
  programs.htop.enable = true;
  # programs.neovim = {
  #   enable = true;
  #   viAlias = true;
  #   vimAlias = true;
  #   defaultEditor = true;
  # };

  security = {
    doas.enable = lib.mkDefault false;
    sudo = {
      enable = lib.mkDefault true;
      wheelNeedsPassword = lib.mkDefault false;
    };
  };

  # homelab.motd.enable = true;

  # Firmware updates
  # to search for available updates, run `fwupdmgr refresh` and `sudo fwupdmgr get-updates`
  services.fwupd.enable = true;

  environment.systemPackages = with pkgs; [
    wget
    iperf3
    eza # A modern, maintained replacement for ls
    fastfetch
    rsync
    iotop
    ncdu
    nmap
    jq
    ripgrep
    inputs.agenix.packages."${pkgs.stdenv.hostPlatform.system}".default
    lm_sensors
    jc
    moreutils
    lsof
    fatrace
    git-crypt
    gnupg
    bfg-repo-cleaner
    nix-diff # compare two derivations recursively; used to verify refactors are behavior-neutral before switching
    nvd # package-level diff between system generations (nvd diff /run/current-system ./result)
  ];

  # Refuse to encrypt secrets to keys a quantum computer could break, the repository is public
  environment.variables.AGE_PQC_REQUIRED = "ALLOW_ONLY_DECRYPT";

}
