{
  inputs,
  lib,
  config,
  pkgs,
  ...
}:
{
  imports = [
    ../../dots/bash/default.nix
    ../../dots/claude/default.nix
    ../../dots/codegraph/default.nix
    ../../dots/direnv/default.nix
    ../../dots/fastfetch/default.nix
    ../../dots/gh/default.nix
    ../../dots/gpg/default.nix
    ../../dots/shell/default.nix
    ../../dots/starship/default.nix
    ../../dots/zsh/default.nix
    ./packages.nix
    ./git.nix
    ./ssh.nix
  ];

  programs.nix-index = {
    enable = true;
    enableZshIntegration = true;
  };

  programs.home-manager.enable = true;

  systemd.user.startServices = "sd-switch";
}
