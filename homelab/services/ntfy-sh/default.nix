{
  config,
  lib,
  homelabLib,
  ...
}:
let
  service = "ntfy-sh";
  cfg = config.homelab.services.${service};
  homelab = config.homelab;
in
{
  options.homelab.services.${service} = {
    enable = lib.mkEnableOption {
      description = "Enable ${service}";
    };
    stateDir = lib.mkOption {
      type = lib.types.path;
      description = "Directory containing the persistent state data to back up";
      default = "/var/lib/private/ntfy-sh"; # real directory of the DynamicUser StateDirectory; /var/lib/ntfy-sh is only a symlink to it
    };
    backup.servicesToManage = lib.mkOption {
      type = with lib.types; listOf str;
      default = [ "${service}.service" ];
      description = ''
        A list of systemd service names to stop before a backup and start afterwards,
        so that user.db and cache-file.db (SQLite) are not copied while they are being written.
      '';
    };
    url = lib.mkOption {
      type = lib.types.str;
      default = "ntfy.${homelab.baseDomain}";
    };
    listenPort = lib.mkOption {
      type = lib.types.int;
      default = 8080;
    };
    homepage.name = lib.mkOption {
      type = lib.types.str;
      default = "Ntfy";
    };
    homepage.description = lib.mkOption {
      type = lib.types.str;
      default = "Push notifications to your devices";
    };
    homepage.icon = lib.mkOption {
      type = lib.types.str;
      default = "ntfy";
    };
    homepage.category = lib.mkOption {
      type = lib.types.str;
      default = "System Services";
    };

    blackbox.targets = homelabLib.mkBlackboxTargetsOption {
      defaultTargets = [
        (homelabLib.blackbox.mkHttpTarget "${
          service
        }" "http://127.0.0.1:${toString cfg.listenPort}" "internal")
        (homelabLib.blackbox.mkHttpTarget "${service}" "${cfg.url}" "external")
      ];
    };
  };
  config = lib.mkIf cfg.enable {
    services.${service} = {
      enable = true;
      settings = {
        base-url = "https://${cfg.url}";
        listen-http = "127.0.0.1:${toString cfg.listenPort}";
        behind-proxy = true;
      };
    };
    services.caddy.virtualHosts."${cfg.url}" = {
      useACMEHost = homelab.baseDomain;
      extraConfig = ''
        reverse_proxy http://127.0.0.1:${toString cfg.listenPort}
      '';
    };
  };

}
