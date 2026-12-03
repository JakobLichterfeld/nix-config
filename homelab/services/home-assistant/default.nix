{
  config,
  lib,
  pkgs,
  pkgsUnstable,
  inputs,
  ...
}:
let
  service = "home-assistant";
  homelab = config.homelab;
  cfg = config.homelab.services.home-assistant;

  # Since 2026.8 Home Assistant reads its HTTP settings only from .storage/http (format:
  # homeassistant/components/http/config.py, storage version 3.1) and ignores the YAML
  # http block. Stored configs are not validated on load, so every key HA writes must be
  # present, including the ones left at their HA default.
  httpStorage = pkgs.writeText "home-assistant-http-storage.json" (
    builtins.toJSON {
      version = 3;
      minor_version = 1;
      key = "http";
      data = {
        stable = {
          server_port = cfg.listenPort;
          server_host = [ "127.0.0.1" ];
          trusted_proxies = [ "127.0.0.1/32" ];
          use_x_forwarded_for = true;
          # HA defaults
          cors_allowed_origins = [ "https://cast.home-assistant.io" ];
          use_x_frame_options = true;
          login_attempts_threshold = -1;
          ssl_profile = "intermediate_v6";
          ip_ban_enabled = true;
          # metadata only; a fixed value keeps the generated file reproducible
          created_at = "1970-01-01T00:00:00+00:00";
          error = null;
          error_message = null;
        };
        pending = null;
        yaml_migration_done = true;
      };
    }
  );
in
{
  # Use the NixOS module from the same nixpkgs revision as the package, as the module relies on package internals.
  disabledModules = [ "services/home-automation/home-assistant.nix" ];
  imports = [
    "${inputs.nixpkgs-unstable}/nixos/modules/services/home-automation/home-assistant.nix"
  ];

  options.homelab.services.${service} = {
    enable = lib.mkEnableOption {
      description = "Enable Home Assistant";
    };
    stateDir = lib.mkOption {
      type = lib.types.path;
      description = "Directory containing the persistent state data to back up";
      default = "/var/lib/hass";
    };
    url = lib.mkOption {
      type = lib.types.str;
      default = "${service}.${homelab.baseDomain}";
    };
    listenPort = lib.mkOption {
      type = lib.types.int;
      default = 8123;
    };
    homepage.name = lib.mkOption {
      type = lib.types.str;
      default = "Home Assistant";
    };
    homepage.description = lib.mkOption {
      type = lib.types.str;
      default = "Home automation platform";
    };
    homepage.icon = lib.mkOption {
      type = lib.types.str;
      default = "home-assistant.svg";
    };
    homepage.category = lib.mkOption {
      type = lib.types.str;
      default = "Smart Home";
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
    assertions = [
      {
        assertion = config.services.postgresql.enable;
        message = "Home Assistant requires PostgreSQL in this config. Please set services.postgresql.enable = true;";
      }
    ];

    services.home-assistant = {
      enable = true;
      package = pkgsUnstable.home-assistant;
      extraPackages = ps: with ps; [ psycopg2 ]; # recorder postgresql support

      extraComponents = [
        # Components required to complete the onboarding
        "analytics"
        "google_translate" # Google Translate text-to-speech
        "met" # default weather provider: Meteorologisk institutt (Met.no)
        "radio_browser"
        "shopping_list"
        "isal" # Intelligent Storage Acceleration, recommended for fast zlib compression, see https://www.home-assistant.io/integrations/isal

        "apple_tv" # Apple TV
        "devolo_home_control" # Devolo Home Control
        "devolo_home_network" # Devolo
        "dlna_dmr" # DLNA Digital Media Renderer
        "fritz" # AVM FRITZ!Box Tools, presence detection via TR-064
        "fritzbox" # AVM FRITZ!SmartHome
        "home_connect" # Home Connect
        "nmap_tracker" # Nmap Tracker
        "upnp" # Universal Plug and Play to collect data from routers
        "vacuum" # home cleaning robots

      ];

      config = {
        homeassistant.time_zone = homelab.timeZone;

        # Use PostgreSQL as the database backend for the recorder component
        recorder.db_url = "postgresql://@/hass"; # connect via UNIX socket using peer auth; no password needed if user matches

        # Includes dependencies for a basic setup
        # https://www.home-assistant.io/integrations/default_config/
        default_config = { };

        # YAML configuration files
        "automation nixos" = [
          # YAML automations go here
        ];
        "scene nixos" = [
          # YAML scenes go here
        ];
        "script nixos" = [
          # YAML scripts go here
        ];

        # YAML files written by the UI editors; the tmpfiles rules below create them if missing
        "automation ui" = "!include automations.yaml";
        "scene ui" = "!include scenes.yaml";
        "script ui" = "!include scripts.yaml";
      };
    };

    # Same initial content as Home Assistant writes into a new config directory
    # (homeassistant/config.py); "f" only creates a missing file, an existing one is kept.
    systemd.tmpfiles.rules = [
      "f ${config.services.home-assistant.configDir}/automations.yaml 0600 hass hass - []"
      "f ${config.services.home-assistant.configDir}/scenes.yaml 0600 hass hass -"
      "f ${config.services.home-assistant.configDir}/scripts.yaml 0600 hass hass -"
    ];

    # Write the HTTP settings on every start so Nix stays their source of truth;
    # changes made in the frontend are reset by the next start.
    systemd.services.home-assistant.preStart = lib.mkAfter ''
      install -D -m 0600 ${httpStorage} "${config.services.home-assistant.configDir}/.storage/http"
    '';

    # use the PostgreSQL database for Home Assistant for improved performance and reliability
    services.postgresql = {
      enable = true;
      ensureDatabases = [ "hass" ];
      ensureUsers = [
        {
          name = "hass";
          ensureDBOwnership = true;
        }
      ];
    };

    services.caddy.virtualHosts."${cfg.url}" = {
      useACMEHost = homelab.baseDomain;
      extraConfig = ''
        reverse_proxy http://127.0.0.1:${toString cfg.listenPort}
      '';
    };
  };
}
