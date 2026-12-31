{
  config,
  lib,
  pkgs,
  machinesSensitiveVars,
  inputs,
  ...
}:
let
  acmeSharedGroup = "acme-shared";
  cfg = config.homelab.services;
in
{
  options.homelab.services = {
    enable = lib.mkEnableOption "Settings and services for the homelab";

    dnsApiCredentialsFile = lib.mkOption {
      type = lib.types.path;
      description = ''
        File with the secrets for the DNS provider API used for ACME DNS challenges. Expected content:

            <environment variables of the provider, see https://go-acme.github.io/lego/dns/>
      '';
      example = "/run/secrets/dns-api-credentials";
    };
  };

  config = lib.mkIf config.homelab.services.enable {
    networking.firewall.allowedTCPPorts = [
      80
      443
    ];
    users.groups.${acmeSharedGroup} = { };
    users.users.caddy = {
      isSystemUser = true;
      description = "Runs Caddy service";
      group = "caddy";
      extraGroups = [ acmeSharedGroup ]; # Add to shared group for ACME certificate access.
    };

    security.acme = {
      acceptTerms = true;
      defaults = {
        email = "${machinesSensitiveVars.dns.letsencryptEmail}";
      };
      # No defaults.reloadServices: every consumer registers its reload on the
      # certificate it reads. The nixpkgs caddy module does that for every
      # certificate a virtual host uses via useACMEHost, blocky does it in its
      # own module. A per-certificate definition replaces the default, so a
      # global list would silently not apply exactly where it matters.
      certs = {
        "${config.homelab.baseDomain}" = {
          domain = "${config.homelab.baseDomain}";
          extraDomainNames = [ "*.${config.homelab.baseDomain}" ];
          dnsProvider = "${machinesSensitiveVars.dns.challengeProvider}";
          # Both true only so the module emits no --dns.propagation.disable-* flag, which lego 5
          # rejects together with --dns.propagation.wait (that one disables both checks anyway).
          dnsAuthoritativePropagationCheck = true;
          dnsRecursivePropagationCheck = true;
          dnsResolver = "1.1.1.1:53";
          group = acmeSharedGroup;
          environmentFile = cfg.dnsApiCredentialsFile;
          # The DNS provider's anycast frontends can lag minutes behind the API (more than 135 s
          # observed on 2026-11-19), so Let's Encrypt intermittently fails the wildcard challenge
          # with "No TXT record found" even though lego's propagation check already passed. Skip
          # the check and give the record a fixed head start before validation instead.
          extraLegoFlags = [ "--dns.propagation.wait=300s" ];
        };
      };
    };
    # services.caddy itself lives in ./caddy (baseline infrastructure, always
    # active); the ACME certificates, firewall openings and the caddy user with
    # the shared ACME group stay here as cross-cutting concerns.
    # nixpkgs.config.permittedInsecurePackages = [
    # ];
    virtualisation.podman = {
      dockerCompat = true;
      autoPrune = {
        enable = true;
        flags = [ "--all" ]; # also remove unused tagged images, otherwise every version bump leaves its old image behind
      };
      extraPackages = [ pkgs.zfs ];
      defaultNetwork.settings = {
        network_interface = "podman0";
        subnets = [
          {
            gateway = "10.88.0.1";
            subnet = "10.88.0.0/16";
          }
        ];
        dns_enabled = lib.mkForce (!config.homelab.services.blocky.enable); # only enable podman's internal DNS if blocky is not enabled
      };
    };
    virtualisation.oci-containers = {
      backend = "podman";
    };
    # nixpkgs sets TimeoutStartSec=0, so a hanging image load would hold the
    # switch-to-configuration lock forever. 20min covers the largest image. Keep this
    # below deploy-rs' activationTimeout, so a hanging start fails the activation
    # within the deploy window and triggers a real rollback.
    systemd.services = lib.mapAttrs' (
      name: _:
      lib.nameValuePair "podman-${name}" {
        serviceConfig.TimeoutStartSec = lib.mkForce "20min";
      }
    ) config.virtualisation.oci-containers.containers;

    networking.firewall.interfaces.${config.virtualisation.podman.defaultNetwork.settings.network_interface}.allowedUDPPorts =
      lib.lists.optionals config.virtualisation.podman.enable
        [ 53 ];
  };

  imports = [
    ./audiobookshelf
    ./backup
    ./bentopdf
    ./blocky
    ./caddy
    ./castsponsorskip
    ./changedetection-io
    ./falco
    ./home-assistant
    ./homepage
    ./immich
    ./languagetool
    ./linkwarden
    ./loki
    ./ntfy-sh
    ./owntracks-recorder
    ./pairdrop
    ./paperless-ngx
    ./professional/dmarc-monitor
    ./professional/matomo
    ./professional/open-seo
    ./professional/postiz
    ./professional/search-submission
    ./professional/umami
    ./prometheus
    ./stirling-pdf
    ./syncthing
    ./teslamate
    ./teslamate-abrp
    ./teslamate-telegram-bot
    ./uptime-kuma
    ./vaultwarden
  ];
}
