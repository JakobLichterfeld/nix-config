{ config, lib, ... }:
let
  zfsFilesystems = lib.attrsets.filterAttrs (n: v: v.fsType == "zfs") config.fileSystems;
  zfsEnabled = zfsFilesystems != { };
in
{
  imports = [ ./snapraid.nix ];
  services = lib.mkIf zfsEnabled {
    zfs = {
      autoScrub.enable = true;
      trim.enable = true;
      zed.settings = {
        ZED_DEBUG_LOG = "/tmp/zed.debug.log";

        ZED_USE_ENCLOSURE_LEDS = true;
        ZED_SCRUB_AFTER_RESILVER = true;
      };
      zed.enableMail = false;
    };
  };
}
