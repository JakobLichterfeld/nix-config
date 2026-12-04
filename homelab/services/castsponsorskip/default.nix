{ config, lib, ... }:
let
  service = "castsponsorskip";
  cfg = config.homelab.services.${service};
in
{
  options.homelab.services.${service} = {
    enable = lib.mkEnableOption {
      description = "Enable ${service}";
    };
  };

  config = lib.mkIf cfg.enable {
    services.castsponsorskip.enable = true;
    # Settings go via the CSS_* environment variables on systemd.services.${service}, see
    # https://github.com/gabe565/CastSponsorSkip/blob/main/docs/envs.md
    # The upstream `services.castsponsorskip.config` option is broken: any non-empty
    # value fails evaluation and the generated config file is always empty.

    # Device discovery uses mDNS, whose multicast responses arrive on this port.
    networking.firewall.allowedUDPPorts = [ 5353 ];

    systemd.services.${service} = {
      # Upstream only orders after network.target, and a failed discovery is retried
      # without delay. Start once the network is up.
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
    };
  };
}
