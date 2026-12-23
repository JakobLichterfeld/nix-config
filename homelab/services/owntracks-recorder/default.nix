{
  config,
  lib,
  homelabLib,
  pkgs,
  ...
}:
let
  service = "owntracks-recorder";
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
      default = "/var/lib/owntracks-recorder";
    };
    backup.servicesToManage = lib.mkOption {
      type = with lib.types; listOf str;
      default = [ "${service}.service" ];
      description = ''
        A list of systemd service names to stop before a backup and start afterwards,
        so that the LMDB database in ghash/ is not copied while it is being written.
      '';
    };
    url = lib.mkOption {
      type = lib.types.str;
      default = "owntracks.${homelab.baseDomain}";
    };
    listenAddress = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      example = "127.0.0.1";
      description = "IP address where the http interface is exposed";
    };
    listenPort = lib.mkOption {
      type = lib.types.int;
      default = 8083;
    };
    mqtt = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable MQTT integration for Owntracks Recorder";
      };

      host = lib.mkOption {
        type = lib.types.str;
        default = "127.0.0.1";
        description = "MQTT host";
      };

      port = lib.mkOption {
        type = with lib.types; nullOr port;
        default = 1883;
        description = "MQTT port.";
      };

      user = lib.mkOption {
        type = lib.types.str;
        default = "owntracks-recorder";
        description = "MQTT user the recorder subscribes with. Its password is OTR_PASS in secretEnvironmentFile.";
      };

      topic = lib.mkOption {
        type = lib.types.str;
        default = "owntracks/#";
        description = "MQTT topic(s) the recorder should subscribe to";
      };
    };
    secretEnvironmentFile = lib.mkOption {
      description = ''
        File with secret environment variables. Expected content:

            OTR_GEOKEY=<geokey>
            OTR_PASS=<optional, password of mqtt.user, only needed with mqtt.enable>
      '';
      type = with lib.types; nullOr path;
      default = null;
      example = "/run/secrets/owntracks-recorder-env";
    };
    secretRestartTriggers = homelabLib.mkSecretRestartTriggersOption;
    frontend = {
      enable = lib.mkOption {
        type = lib.types.bool;
        description = "Enable more advanced frontend interface with more functionality compared to the basic HTTP interface from the recorder";
        default = true;
      };
    };
    homepage.name = lib.mkOption {
      type = lib.types.str;
      default = "Owntracks Recorder & Frontend";
    };
    homepage.description = lib.mkOption {
      type = lib.types.str;
      default = "Store and access data published by OwnTracks apps";
    };
    homepage.icon = lib.mkOption {
      type = lib.types.str;
      default = "owntracks.svg";
    };
    homepage.category = lib.mkOption {
      type = lib.types.str;
      default = "Services";
    };
    blackbox.targets = homelabLib.mkBlackboxTargetsOption {
      defaultTargets = [
        (homelabLib.blackbox.mkTcpTarget "${service}" "127.0.0.1:${toString cfg.listenPort}" "internal")
        (homelabLib.blackbox.mkHttpTarget "${
          service
        }" "http://127.0.0.1:${toString cfg.listenPort}" "internal")
        (homelabLib.blackbox.mkHttpTarget "${service}" "${cfg.url}" "external")
      ];
    };
  };
  config =
    let
      # see here for all Options: https://github.com/owntracks/frontend/blob/main/docs/config.md
      owntracksFrontendConfig = pkgs.writeText "owntracks-frontend-config.js" ''
        window.owntracks = window.owntracks || {};
        window.owntracks.config = {
          api: {
            baseUrl: "https://${cfg.url}",
          },
          ignorePingLocation: true,
          locale: "de-DE",
          map: {
            layers: {
              heatmap: true,
            },
          },
        };
      '';
      owntracksRemoteConfig = pkgs.writeText "config.otrc" (
        builtins.toJSON {
          _type = "configuration";
          _id = "ab5dea50";
          waypoints = [ ];
          _build = 420503003;
          autostartOnBoot = true;
          cmd = true;
          connectionTimeoutSeconds = 30;
          debugLog = false;
          deviceId = "TODO";
          dontReuseHttpClient = false;
          enableMapRotation = true;
          encryptionKey = "";
          experimentalFeatures = [ ];
          extendedData = true;
          fusedRegionDetection = true;
          ignoreInaccurateLocations = 100;
          ignoreStaleLocations = 0.0;
          locatorDisplacement = 50;
          locatorInterval = 60;
          mapLayerStyle = "GoogleMapDefault";
          mode = 3;
          monitoring = 1;
          moveModeLocatorInterval = 10;
          notificationEvents = true;
          notificationGeocoderErrors = true;
          notificationHigherPriority = false;
          notificationLocation = true;
          opencageApiKey = "";
          osmTileScaleFactor = 1.0;
          password = "";
          pegLocatorFastestIntervalToInterval = false;
          ping = 15;
          publishLocationOnConnect = false;
          remoteConfiguration = false;
          reverseGeocodeProvider = "Device";
          showRegionsOnMap = true;
          theme = 2;
          tid = "";
          url = "https://${cfg.url}/pub";
          username = "TODO";
        }
      );
      owntracksFrontend = pkgs.buildNpmPackage {
        pname = "owntracks-frontend";
        version = "2.15.3";

        src = pkgs.fetchFromGitHub {
          owner = "owntracks";
          repo = "frontend";
          rev = "v2.15.3";
          sha256 = "sha256-omNsCD6sPwPrC+PdyftGDUeZA8nOHkHkRHC+oHFC0eM=";
        };

        npmDepsHash = "sha256-sZkOvffpRoUTbIXpskuVSbX4+k1jiwIbqW4ckBwnEHM=";
        nodejs = pkgs.nodejs;

        postBuild = ''
          mkdir -p $out/usr/share/owntracks-frontend
          cp -r dist/* $out/usr/share/owntracks-frontend/
          ${lib.optionalString (owntracksFrontendConfig != null) ''
            mkdir -p $out/usr/share/owntracks-frontend/config
            cp ${owntracksFrontendConfig} $out/usr/share/owntracks-frontend/config/config.js
          ''}
          ${lib.optionalString (owntracksRemoteConfig != null) ''
            mkdir -p $out/usr/share/owntracks-frontend/config
            cp ${owntracksRemoteConfig} $out/usr/share/owntracks-frontend/config/config.otrc
          ''}
        '';
      };
    in
    lib.mkIf cfg.enable {
      assertions = lib.optionals cfg.mqtt.enable [
        {
          assertion = config.services.mosquitto.enable;
          message = "${service} cannot be enabled with MQTT integration when mosquitto is not enabled.";
        }
        {
          assertion = cfg.secretEnvironmentFile != null;
          message = "${service} cannot be enabled with MQTT integration without secretEnvironmentFile, which holds the password of mqtt.user.";
        }
      ];

      environment.systemPackages = [
        pkgs.owntracks-recorder
      ] ++ lib.optional cfg.frontend.enable owntracksFrontend;

      users.groups.owntracks = { };
      users.users.owntracks = {
        isSystemUser = true;
        createHome = lib.mkForce false;
        description = "Runs owntracks service";
        group = "owntracks";
      };

      # Create directory for Owntracks-Recoder and enforce the correct permissions and ownership recursively.
      systemd.tmpfiles.rules = [
        "d ${cfg.stateDir} 0750 owntracks owntracks - -"
        "Z ${cfg.stateDir} 0750 owntracks owntracks - -"
      ];

      systemd.services."owntracks-recorder" = {
        description = "Store and access data published by OwnTracks apps";
        after =
          [
            "network-online.target"
          ]
          ++ lib.optionals cfg.mqtt.enable [
            "mosquitto.service"
          ];
        requires = lib.optionals cfg.mqtt.enable [
          "mosquitto.service"
        ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        restartTriggers = cfg.secretRestartTriggers;
        serviceConfig = {
          User = "owntracks";
          Restart = "on-failure";
          RestartSec = 5;
          WorkingDirectory = cfg.stateDir;
          ExecStart = "${pkgs.owntracks-recorder}/bin/ot-recorder --storage ${cfg.stateDir} ${cfg.mqtt.topic}"; # topic is always needed, even if MQTT is not enabled
          EnvironmentFile = lib.mkIf (cfg.secretEnvironmentFile != null) cfg.secretEnvironmentFile;
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectHome = true;
          ProtectHostname = true;
          ProtectKernelModules = true;
          ProtectKernelTunables = true;
          ProtectControlGroups = true;
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
          ]; # IPv4 + IPv6 only
          RestrictRealtime = true;
          SystemCallArchitectures = "native";
          LockPersonality = true;
          MemoryDenyWriteExecute = true;
          ProtectSystem = "strict";
          ReadWritePaths = [ cfg.stateDir ];
        };
        environment = lib.mkMerge [
          {
            OTR_STORAGEDIR = cfg.stateDir;
            OTR_HTTPHOST = cfg.listenAddress;
            OTR_HTTPPORT = toString cfg.listenPort;
            OTR_HTTPLOGDIR = cfg.stateDir;
            OTR_PRECISION = "8"; # see https://github.com/owntracks/recorder?tab=readme-ov-file#precision
            OTR_PORT = lib.mkIf (!cfg.mqtt.enable) "0"; # disable MQTT if MQTT is not enabled
          }
          (lib.mkIf cfg.mqtt.enable {
            OTR_HOST = cfg.mqtt.host;
            OTR_PORT = toString cfg.mqtt.port;
            OTR_USER = cfg.mqtt.user; # OTR_PASS comes from secretEnvironmentFile
          })
        ];
      };

      services.caddy.virtualHosts."${cfg.url}" = {
        useACMEHost = homelab.baseDomain;
        extraConfig =
          if cfg.frontend.enable then # if frontend is enabled, the Caddy server serves the frontend interface, and the pub and api endpoint of the recorder
            ''
              handle /pub* {
                reverse_proxy http://127.0.0.1:${toString cfg.listenPort}
              }
              handle /api* {
                reverse_proxy http://127.0.0.1:${toString cfg.listenPort}
              }
              handle /ws* {
                reverse_proxy http://127.0.0.1:${toString cfg.listenPort}
              }
              handle /recorder* {
                reverse_proxy http://127.0.0.1:${toString cfg.listenPort}
              }
              handle {
                root * ${lib.escapeShellArg "${owntracksFrontend}/usr/share/owntracks-frontend"}
                file_server
              }
            ''
          # if frontend is not enabled, the basic HTTP interface of the recorder is exposed as well
          else
            ''
              reverse_proxy http://127.0.0.1:${toString cfg.listenPort}
            '';
      };
      # Android App and iOS App can be configured to use the Caddy URL as the HTTP interface, use HTTP mode with the url: ${cfg.url}/pub
      # the config for the Android App and the iOS App is available at: ${cfg.url}/config/config.otrc, just copy it to the app and fill the deviceId, username and tid
    };
}
