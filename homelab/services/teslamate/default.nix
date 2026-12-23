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
        File with secret environment variables. Expected content:

            ENCRYPTION_KEY=<secret>
            DATABASE_PASS=<password>
            RELEASE_COOKIE='<secret>'
            DATABASE_TIMEOUT=<timeout>
            MQTT_PASSWORD=<password, same as in mqtt.passwordFile>
            TZ=<time zone>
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
    mqtt.user = lib.mkOption {
      description = "MQTT user TeslaMate publishes with.";
      type = lib.types.str;
      default = "teslamate";
    };
    mqtt.passwordFile = lib.mkOption {
      description = ''
        File with the password of the MQTT user TeslaMate publishes with. Expected content:

            <password, generate with `openssl rand -hex 32`>
      '';
      type = lib.types.path;
      example = "/run/secrets/teslamate-mqtt-password";
    };
    mqtt.readerUser = lib.mkOption {
      description = "MQTT user for clients that only read the data of TeslaMate.";
      type = lib.types.str;
      default = "teslamate-reader";
    };
    mqtt.readerPasswordFile = lib.mkOption {
      description = ''
        File with the password of the MQTT user for clients that only read. Expected content:

            <password, generate with `openssl rand -hex 32`>
      '';
      type = lib.types.path;
      example = "/run/secrets/teslamate-mqtt-reader-password";
    };
    mqtt.exporterEnvironmentFile = lib.mkOption {
      description = ''
        File with secret environment variables of the Prometheus MQTT exporter. Expected content:

            MQTT_PASSWORD=<password, same as in mqtt.readerPasswordFile>
      '';
      type = lib.types.path;
      example = "/run/secrets/teslamate-mqtt-exporter-env";
    };
    blackbox.targets = homelabLib.mkBlackboxTargetsOption {
      defaultTargets = [
        (homelabLib.blackbox.mkHttpTarget "${
          service
        }" "http://127.0.0.1:${toString cfg.listenPort}" "internal")
        (homelabLib.blackbox.mkHttpTarget "${service}" "${cfg.url}" "external")
        (homelabLib.blackbox.mkHttpTarget "${
          service
        }" "http://127.0.0.1:${toString cfg.listenPort}/health_check" "internal") # health check endpoint
        (homelabLib.blackbox.mkHttpTarget "${service}" "${cfg.url}/health_check" "external") # health check endpoint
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

    blackbox.targets = homelabLib.mkBlackboxTargetsOption {
      defaultTargets = [
        (homelabLib.blackbox.mkHttpTarget "teslamate-grafana"
          "http://127.0.0.1:${toString cfgGrafana.listenPort}"
          "internal"
        )
        (homelabLib.blackbox.mkHttpTarget "teslamate-grafana" "${cfgGrafana.url}" "external")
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
        listenAddress = "127.0.0.1";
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

    systemd.services.teslamate.environment.MQTT_USERNAME = cfg.mqtt.user;

    # TeslaMate loads the environment file at start, Grafana its secret key.
    systemd.services.teslamate.restartTriggers = cfg.secretRestartTriggers;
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
          settings.allow_anonymous = false;
          users = {
            ${cfg.mqtt.user} = {
              passwordFile = cfg.mqtt.passwordFile;
              acl = [ "write teslamate/#" ];
            };
            ${cfg.mqtt.readerUser} = {
              passwordFile = cfg.mqtt.readerPasswordFile;
              acl = [ "read teslamate/#" ];
            };
          };
        }
      ];
    };
    services.prometheus.exporters.mqtt = {
      mqttUsername = cfg.mqtt.readerUser;
      environmentFile = cfg.mqtt.exporterEnvironmentFile;
    };
    systemd.services.prometheus-mqtt-exporter =
      lib.mkIf config.services.prometheus.exporters.mqtt.enable
        {
          restartTriggers = cfg.secretRestartTriggers;
        };

    # Direct access from the LAN without the reverse proxy
    networking.firewall.interfaces.${config.networking.defaultGateway.interface}.allowedTCPPorts = [
      cfg.listenPort
    ];

    # Passwords are sent unencrypted, so only open the broker for containers, e.g. teslamate-abrp.
    networking.firewall.interfaces.${config.virtualisation.podman.defaultNetwork.settings.network_interface}.allowedTCPPorts = [
      cfg.mqtt.listenPort
    ];
    systemd.services.mosquitto = {
      restartTriggers = cfg.secretRestartTriggers;
      serviceConfig = {
        IPAddressDeny = "any";
        IPAddressAllow = [
          "localhost"
          (lib.head config.virtualisation.podman.defaultNetwork.settings.subnets).subnet
        ];
      };
    };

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
