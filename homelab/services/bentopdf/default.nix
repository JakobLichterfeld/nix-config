{
  config,
  lib,
  homelabLib,
  ...
}:
let
  service = "bentopdf";
  cfg = config.homelab.services.${service};
  homelab = config.homelab;
in
{
  options.homelab.services.${service} = {
    enable = lib.mkEnableOption {
      description = "Enable ${service}";
    };
    # NOTE: bentopdf is a purely client-side toolkit served as static files by
    # Caddy. There is no server process, no listen port and no persistent state,
    # hence no stateDir/backup target.
    url = lib.mkOption {
      type = lib.types.str;
      default = "pdf-bento.${homelab.baseDomain}";
    };
    homepage.name = lib.mkOption {
      type = lib.types.str;
      default = "BentoPDF";
    };
    homepage.description = lib.mkOption {
      type = lib.types.str;
      default = "Privacy-first, client-side PDF toolkit";
    };
    homepage.icon = lib.mkOption {
      type = lib.types.str;
      default = "bentopdf.svg";
    };
    homepage.category = lib.mkOption {
      type = lib.types.str;
      default = "Services";
    };

    blackbox.targets = homelabLib.mkBlackboxTargetsOption {
      defaultTargets = [
        # No internal target: static files are served directly by Caddy on
        # 443 (SNI), there is no local HTTP listener to probe.
        (homelabLib.blackbox.mkHttpTarget "${service}" "${cfg.url}" "external")
      ];
    };
  };
  config = lib.mkIf cfg.enable {
    services.bentopdf = {
      enable = true;
      domain = cfg.url;
      caddy = {
        enable = true;
        # Reuse the shared wildcard ACME certificate for baseDomain instead of
        # letting Caddy provision its own.
        virtualHost.useACMEHost = homelab.baseDomain;
      };
    };
    # The Office conversion runs LibreOffice as WASM and needs SharedArrayBuffer,
    # which browsers only expose to cross-origin isolated pages.
    # Set on the Caddy virtual host directly: the bentopdf module passes its
    # caddy.virtualHost option on with mkDefault, so an extraConfig set there
    # would be dropped in favour of the module's own.
    services.caddy.virtualHosts."${cfg.url}".extraConfig = ''
      header {
        Cross-Origin-Opener-Policy same-origin
        Cross-Origin-Embedder-Policy require-corp
      }
    '';
  };
}
