{
  config,
  lib,
  pkgs,
  ...
}:
let
  service = "stirling-pdf";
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
      default = "/var/lib/private/stirling-pdf"; # real directory of the DynamicUser StateDirectory; /var/lib/stirling-pdf is only a symlink to it
    };
    backup.servicesToManage = lib.mkOption {
      type = with lib.types; listOf str;
      default = [ "${service}.service" ];
      description = ''
        A list of systemd service names to stop before a backup and start afterwards,
        so that the H2 database in configs/ is not copied while it is being written.
      '';
    };
    url = lib.mkOption {
      type = lib.types.str;
      default = "pdf.${homelab.baseDomain}";
    };
    listenPort = lib.mkOption {
      type = lib.types.int;
      default = 8081;
    };
    homepage.name = lib.mkOption {
      type = lib.types.str;
      default = "Stirling PDF";
    };
    homepage.description = lib.mkOption {
      type = lib.types.str;
      default = "Perform various operations on PDF files";
    };
    homepage.icon = lib.mkOption {
      type = lib.types.str;
      default = "stirling-pdf.svg";
    };
    homepage.category = lib.mkOption {
      type = lib.types.str;
      default = "Services";
    };

    blackbox.targets = import ../../../lib/options/blackboxTargets.nix {
      inherit lib;
      defaultTargets =
        let
          blackbox = import ../../../lib/blackbox.nix { inherit lib; };
        in
        [
          (blackbox.mkHttpTarget "${service}" "http://127.0.0.1:${toString cfg.listenPort}" "internal")
          (blackbox.mkHttpTarget "${service}" "${cfg.url}" "external")
        ];
    };
  };
  config = lib.mkIf cfg.enable {
    services.${service} = {
      enable = true;
      package = pkgs.stirling-pdf-free;
      environment = {
        SERVER_PORT = "${toString cfg.listenPort}";
        SYSTEM_SHOWUPDATE = "false";
        SYSTEM_ENABLEANALYTICS = "false";
        SYSTEM_DEFAULTLOCALE = "de-DE";
        INSTALL_BOOK_AND_ADVANCED_HTML_OPS = "true";

      };
      environmentFiles = [ ];
    };
    services.caddy.virtualHosts."${cfg.url}" = {
      useACMEHost = homelab.baseDomain;
      extraConfig = ''
        reverse_proxy http://127.0.0.1:${toString cfg.listenPort}
      '';
    };
  };

}
