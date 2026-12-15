{
  config,
  lib,
  homelabLib,
  inputs,
  pkgs,
  ...
}:
let
  service = "teslamate";
  cfg = config.homelab.services.${service};
  homelab = config.homelab;
  cfgGrafana = config.homelab.services.teslamate-grafana;
in
{
  options.homelab.services.${service} = {
    enable = lib.mkEnableOption {
      description = "Enable ${service}";
    };
    secretEnvironmentFile = lib.mkOption {
      description = ''
        File with secret environment variables, also read by the PostgreSQL exporter.
        Expected content:

            ENCRYPTION_KEY=<secret>
            DATABASE_PASS=<password>
            RELEASE_COOKIE='<secret>'
            DATABASE_TIMEOUT=<timeout>
            TZ=<time zone>
            DATA_SOURCE_NAME=postgres://<user>:<password>@<host>:<port>/<database>?sslmode=disable
      '';
      type = lib.types.path;
      example = "/run/secrets/teslamate-env";
    };
    secretRestartTriggers = homelabLib.mkSecretRestartTriggersOption;
    url = lib.mkOption {
      type = lib.types.str;
      default = "${service}.${homelab.baseDomain}";
    };
    listenPort = lib.mkOption {
      type = lib.types.int;
      default = 4000;
    };
    homepage.name = lib.mkOption {
      type = lib.types.str;
      default = "TeslaMate";
    };
    homepage.description = lib.mkOption {
      type = lib.types.str;
      default = "A powerful, self-hosted data logger for your Tesla.";
    };
    homepage.icon = lib.mkOption {
      type = lib.types.str;
      default = "teslamate.png";
    };
    homepage.category = lib.mkOption {
      type = lib.types.str;
      default = "Tesla";
    };
    postgres.host = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
    };
    postgres.user = lib.mkOption {
      type = lib.types.str;
      default = "teslamate";
    };
    postgres.database = lib.mkOption {
      type = lib.types.str;
      default = "teslamate";
    };
    postgres.listenPort = lib.mkOption {
      type = lib.types.int;
      default = 5432;
    };
    mqtt.listenPort = lib.mkOption {
      type = lib.types.int;
      default = 1883;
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
          (blackbox.mkHttpTarget "${
            service
          }" "http://127.0.0.1:${toString cfg.listenPort}/health_check" "internal") # health check endpoint
          (blackbox.mkHttpTarget "${service}" "${cfg.url}/health_check" "external") # health check endpoint
        ];
    };
  };

  options.homelab.services.teslamate-grafana = {
    # used for automatic generation of the service entry in the homepage
    enable = lib.mkEnableOption {
      description = "Enable teslamate-grafana";
    };
    secretKeyFile = lib.mkOption {
      description = ''
        File with the Grafana secret_key for signing data source settings like secrets and passwords.
        Expected content:

            <secret key, generate with `openssl rand -hex 32`>
      '';
      type = lib.types.path;
      example = "/run/secrets/grafana-secret-key";
    };
    url = lib.mkOption {
      type = lib.types.str;
      default = "teslamate-grafana.${homelab.baseDomain}";
    };
    listenPort = lib.mkOption {
      type = lib.types.int;
      default = 3000;
    };
    homepage.name = lib.mkOption {
      type = lib.types.str;
      default = "TeslaMate Grafana";
    };
    homepage.description = lib.mkOption {
      type = lib.types.str;
      default = "Visualization of TeslaMate data.";
    };
    homepage.icon = lib.mkOption {
      type = lib.types.str;
      default = "grafana";
    };
    homepage.category = lib.mkOption {
      type = lib.types.str;
      default = "Tesla";
    };

    blackbox.targets = import ../../../lib/options/blackboxTargets.nix {
      inherit lib;
      defaultTargets =
        let
          blackbox = import ../../../lib/blackbox.nix { inherit lib; };
        in
        [
          (blackbox.mkHttpTarget "teslamate-grafana" "http://127.0.0.1:${toString cfgGrafana.listenPort}"
            "internal"
          )
          (blackbox.mkHttpTarget "teslamate-grafana" "${cfgGrafana.url}" "external")
        ];
    };
  };

  imports = [ inputs.teslamate.nixosModules.default ];

  config = lib.mkIf cfg.enable {

    services.teslamate = {
      enable = true;
      secretsFile = cfg.secretEnvironmentFile;
      autoStart = true;
      # listenAddress = "127.0.0.1"; # blank for all addresses
      port = cfg.listenPort;
      virtualHost = "${cfg.url}";
      urlPath = "/";

      postgres = {
        enable_server = true;
        package = null;
        user = cfg.postgres.user;
        database = cfg.postgres.database;
        host = "127.0.0.1";
        port = cfg.postgres.listenPort;
      };

      grafana = {
        enable = true;
        listenAddress = "0.0.0.0"; # listen on all addresses
        port = cfgGrafana.listenPort;
        urlPath = "/";
        secretKeyFile = cfgGrafana.secretKeyFile;
      };

      mqtt = {
        enable = true;
        host = "127.0.0.1";
        port = cfg.mqtt.listenPort;
      };
    };

    # enable PostgreSQL extension that tracks planning and execution statistics for all SQL queries
    services.postgresql.settings.shared_preload_libraries = [ "pg_stat_statements" ]; # Preload the extension

    # `services.postgresql.initialScript` cannot create the extension: it runs
    # only once, on the first startup of a freshly initialised data directory,
    # and against the `postgres` database — whereas the extension has to live
    # inside TeslaMate's own, long-existing database. Create it idempotently on
    # every activation instead.
    systemd.services.teslamate-pg-stat-statements = {
      description = "Create the pg_stat_statements extension in the TeslaMate database";
      wantedBy = [ "multi-user.target" ];
      requires = [ "postgresql-setup.service" ];
      after = [ "postgresql-setup.service" ];
      path = [ config.services.postgresql.finalPackage ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = "postgres";
        Group = "postgres";
      };
      script = ''
        psql -d ${cfg.postgres.database} -c 'CREATE EXTENSION IF NOT EXISTS pg_stat_statements'
      '';
    };

    # Prometheus exporter for PostgreSQL
    services.prometheus.exporters.postgres.environmentFile = cfg.secretEnvironmentFile;
    # the Environment file must contain the following with real values:
    # DATA_SOURCE_NAME=postgres://${cfg.postgres.user}:${DATABASE_PASS}@${cfg.postgres.host}:${cfg.postgres.listenPort}/${cfg.postgres.database}?sslmode=disable
    services.prometheus.exporters.postgres.dataSourceName = "$DATA_SOURCE_NAME"; # as the eventsub is not implemented for this exporter, we must use the complete data source name

    # TeslaMate and the PostgreSQL exporter load the environment file at start, Grafana its
    # secret key.
    systemd.services.teslamate.restartTriggers = cfg.secretRestartTriggers;
    systemd.services.prometheus-postgres-exporter =
      lib.mkIf config.services.prometheus.exporters.postgres.enable
        {
          restartTriggers = cfg.secretRestartTriggers;
        };
    systemd.services.grafana = lib.mkIf config.services.grafana.enable {
      restartTriggers = cfg.secretRestartTriggers;
    };

    homelab.services.teslamate-grafana = {
      enable = true;
    };

    # Mosquitto MQTT broker
    services.mosquitto = {
      enable = true;
      listeners = [
        {
          # TODO: use authentication
          acl = [ "pattern readwrite #" ];
          omitPasswordAuth = true;
          settings.allow_anonymous = true;
        }
      ];
    };

    networking.firewall.allowedTCPPorts = [ cfg.mqtt.listenPort ];

    # TeslaMate
    services.caddy.virtualHosts."${cfg.url}" = {
      useACMEHost = homelab.baseDomain;
      extraConfig = ''
        reverse_proxy http://127.0.0.1:${toString cfg.listenPort}
      '';
    };

    # Grafana
    services.caddy.virtualHosts."${cfgGrafana.url}" = {
      useACMEHost = homelab.baseDomain;
      extraConfig = ''
        reverse_proxy http://127.0.0.1:${toString cfgGrafana.listenPort}
      '';
    };
  };
}
