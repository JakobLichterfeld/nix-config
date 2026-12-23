{ pkgs, lib, ... }:
{
  nix.settings = {
    substituters = [
      "https://nix-community.cachix.org"
    ];
    # only use trusted public keys
    # this is a list of public keys that are used to sign the substituters
    trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    ];
  };
}
