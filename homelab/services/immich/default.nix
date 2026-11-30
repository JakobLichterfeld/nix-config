{
  config,
  lib,
  pkgs,
  pkgsUnstable,
  inputs,
  ...
}:
let
  service = "immich";
  cfg = config.homelab.services.${service};
  homelab = config.homelab;
in
{
  # Use the NixOS module from the same nixpkgs revision as the package, as the module relies on package internals.
  disabledModules = [ "services/web-apps/immich.nix" ];
  imports = [ "${inputs.nixpkgs-unstable}/nixos/modules/services/web-apps/immich.nix" ];

  options.homelab.services.${service} = {
    enable = lib.mkEnableOption {
      description = "Enable ${service}";
    };
    user = lib.mkOption {
      default = "immich";
      type = lib.types.str;
      description = ''
        The user immich should run as
      '';
    };
    group = lib.mkOption {
      default = "immich";
      type = lib.types.str;
      description = ''
        The group immich should run as
      '';
    };
    mediaDir = lib.mkOption {
      type = lib.types.path;
      description = "Directory where the media files are stored.";
      #This will be backed up via the 'config.homelab.services.backup' service.";
      default = "${config.homelab.mounts.merged}/immich-library";
    };
    # backup.additionalPathsToBackup = import ../../../lib/options/backupAdditionalPathsToBackup.nix {
    #   inherit lib;
    #   additionalPathsToBackup = [ cfg.mediaDir ];
    # };
    url = lib.mkOption {
      type = lib.types.str;
      default = "${service}.${homelab.baseDomain}";
    };
    listenAddress = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
    };
    listenPort = lib.mkOption {
      type = lib.types.port;
      default = 2283;
    };
    homepage.name = lib.mkOption {
      type = lib.types.str;
      default = "Immich";
    };
    homepage.description = lib.mkOption {
      type = lib.types.str;
      default = "Self-hosted photo and video management solution";
    };
    homepage.icon = lib.mkOption {
      type = lib.types.str;
      default = "immich.svg";
    };
    homepage.category = lib.mkOption {
      type = lib.types.str;
      default = "Media";
    };
    blackbox.targets = import ../../../lib/options/blackboxTargets.nix {
      inherit lib;
      defaultTargets =
        let
          blackbox = import ../../../lib/blackbox.nix { inherit lib; };
        in
        [
          (blackbox.mkHttpTarget "${
            service
          }" "http://${cfg.listenAddress}:${toString cfg.listenPort}" "internal")
          (blackbox.mkHttpTarget "${service}" "${cfg.url}" "external")
        ];
    };
  };
  config = lib.mkIf cfg.enable {
    # Ensure media directory exists with correct permissions
    systemd.tmpfiles.rules = [
      "d ${cfg.mediaDir} 0770 ${cfg.user} ${cfg.group} - -"
      "Z ${cfg.mediaDir} 0770 ${cfg.user} ${cfg.group} - -"
    ];

    users.users.immich.extraGroups = [
      "video" # Enabling Hardware Accelerated Video Transcoding
      "render" # Enabling Hardware Accelerated Video Transcoding
      "media" # for access to upload directories
    ];

    environment.systemPackages = [
      pkgsUnstable.immich-go
    ];

    services.immich = {
      enable = true;
      package = pkgsUnstable.immich;
      host = cfg.listenAddress;
      port = cfg.listenPort;
      user = cfg.user;
      group = cfg.group;
      mediaLocation = "${cfg.mediaDir}";
      database = {
        port = config.services.postgresql.settings.port;
      };
      accelerationDevices = [ "/dev/dri/renderD128" ];
      # settings = {};
    };

    services.caddy.virtualHosts."${cfg.url}" = {
      useACMEHost = homelab.baseDomain;
      extraConfig = ''
        reverse_proxy http://${config.services.immich.host}:${toString config.services.immich.port}
      '';
    };
  };
}
