{
  config,
  lib,
  homelabLib,
  pkgs,
  ...
}:

let
  service = "umami";
  cfg = config.homelab.services.${service};
  homelab = config.homelab;
  recorderCacheDir = "/var/cache/${service}";
  defaultRecordApiEndpoint = "/api/record";
  # Cache policy for the tracker and recorder scripts. They are served under fixed names without a
  # content hash, so `immutable` (RFC 8246) does not apply: browsers keep them for 1h only, while
  # Cloudflare's edge keeps them for 30 days and can be purged if a bad response got cached.
  scriptCacheControl = "public, max-age=3600, s-maxage=2592000";
in
{
  options.homelab.services.${service} = {
    enable = lib.mkEnableOption {
      description = "Enable ${service}";
    };
    url = lib.mkOption {
      type = lib.types.str;
      default = "umami.${homelab.baseDomain}";
    };
    listenAddress = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
    };
    listenPort = lib.mkOption {
      type = lib.types.port;
      default = 3030;
    };
    appSecretFile = lib.mkOption {
      type = with lib.types; nullOr path;
      default = null;
      description = ''
        Path to a file containing the application secret for Umami, used for signing user sessions.
        Expected content:

            <secure random string, generate with `openssl rand -base64 32`>
      '';
      example = "/run/secrets/umami-app-secret";
    };
    secretRestartTriggers = homelabLib.mkSecretRestartTriggersOption;
    trackerScriptName = lib.mkOption {
      type = lib.types.str;
      default = "script.js";
      description = "Custom name for the Umami tracker script.";
      example = [ "x.js" ];
    };
    collectApiEndpoint = lib.mkOption {
      type = lib.types.str;
      default = "/api/send";
      description = "Custom name for the Umami collect API endpoint.";
      example = "/api/alternate-send";
    };
    replayScriptName = lib.mkOption {
      type = lib.types.str;
      default = "recorder.js";
      description = "Custom name for the Umami replay recorder script.";
      example = [ "y.js" ];
    };
    recordApiEndpoint = lib.mkOption {
      type = lib.types.str;
      default = defaultRecordApiEndpoint;
      description = "Custom name for the Umami record API endpoint.";
      example = "/api/alternate-record";
    };
    apiHostName = lib.mkOption {
      type = lib.types.str;
      description = "Internal hostname for the Umami API endpoint, primarily used by the Cloudflare Tunnel.";
      default = "umami-api.internal";
    };
    preview.originToBlock = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      description = "Preview origin to block from tracking.";
      example = "https:/xyz.example.com";
    };
    preview.refererToBlock = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      description = "Preview referer to block from tracking.";
      example = "*example.com*";
    };
    homepage.name = lib.mkOption {
      type = lib.types.str;
      default = "Umami";
    };
    homepage.description = lib.mkOption {
      type = lib.types.str;
      default = "Website analytics";
    };
    homepage.icon = lib.mkOption {
      type = lib.types.str;
      default = "umami.svg";
    };
    homepage.category = lib.mkOption {
      type = lib.types.str;
      default = "Professional";
    };
    cloudflared = {
      fqdn = lib.mkOption {
        type = lib.types.str;
        description = "The fully qualified domain name (FQDN) for the Umami tracking API endpoint.";
        example = "stats.your-domain.com";
      };
      tunnelId = lib.mkOption {
        type = lib.types.str;
        description = "The ID of the Cloudflare Tunnel.";
        example = "00000000-0000-0000-0000-000000000000";
      };
      credentialsFile = lib.mkOption {
        type = lib.types.path;
        description = ''
          Path to the Cloudflare Tunnel credentials file.

          First get an account certificate (cert.pem) by running:
          `nix run nixpkgs#cloudflared -- tunnel login <the-token-you-see-in-dashboard>`

          Then get the credentials file (<TUNNEL-UUID>.json) which is needed here:
          `nix run nixpkgs#cloudflared -- tunnel create <tunnel-name>`

          See https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/do-more-with-tunnels/local-management/tunnel-permissions/

          Expected content:

              {"AccountTag":"<secret>","TunnelSecret":"<secret>","TunnelID":"<secret>","Endpoint":""}
        '';
        example = "/run/secrets/umami-cloudflared";
      };
    };
    blackbox.targets = import ../../../../lib/options/blackboxTargets.nix {
      inherit lib;
      defaultTargets =
        let
          blackbox = import ../../../../lib/blackbox.nix { inherit lib; };
        in
        [
          (blackbox.mkHttpTarget "${service}" "${cfg.url}" "external")
          (blackbox.mkHttpTarget "${service}" "${cfg.cloudflared.fqdn}/healthz" "external")
        ];
    };
  };

  config = lib.mkIf cfg.enable {
    services.umami = {
      enable = true;
      createPostgresqlDatabase = true;
      settings = {
        HOSTNAME = cfg.listenAddress;
        PORT = cfg.listenPort;
        APP_SECRET_FILE = cfg.appSecretFile;
        DISABLE_UPDATES = true;
        DISABLE_TELEMETRY = true;
        CLIENT_IP_HEADER = "CF-Connecting-IP";
        COLLECT_API_ENDPOINT = cfg.collectApiEndpoint;
        TRACKER_SCRIPT_NAME = [ cfg.trackerScriptName ];
      };
    };

    systemd.services."umami".restartTriggers = cfg.secretRestartTriggers;

    # Patched recorder script to use custom record api endpoint if not using default endpoint name
    systemd.services."umami".wants = lib.mkIf (cfg.recordApiEndpoint != defaultRecordApiEndpoint) [
      "umami-patch-recorder.service"
    ];
    systemd.services."umami-patch-recorder" =
      lib.mkIf (cfg.recordApiEndpoint != defaultRecordApiEndpoint)
        {
          description = "Patch Umami recorder script to use custom record api endpoint";
          after = [ "umami.service" ];
          bindsTo = [ "umami.service" ]; # Stops when umami stops
          # A NixOS switch re-starts all active targets, so an inactive or failed patch unit is (re)run on
          # every deploy instead of staying stale until umami restarts (umami.wants only covers umami starts).
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            DynamicUser = false;
            User = "caddy";
            Group = "caddy";
            CacheDirectory = "umami";
            NoNewPrivileges = true;
            PrivateTmp = true;
            ProtectHome = true;
            ProtectClock = true;
            ProtectProc = "noaccess";
            ProcSubset = "pid";
            ProtectKernelLogs = true;
            ProtectKernelModules = true;
            ProtectKernelTunables = true;
            ProtectControlGroups = true;
            ProtectHostname = true;
            RestrictSUIDSGID = true;
            RestrictRealtime = true;
            RestrictNamespaces = true;
            LockPersonality = true;
            RemoveIPC = true;
            RestrictAddressFamilies = [
              "AF_INET"
              "AF_INET6"
            ];
            CapabilityBoundingSet = "";
            SystemCallFilter = [
              "@system-service"
              "~@privileged"
            ];
            ExecStart = pkgs.writeShellScript "patch-recorder" ''
              set -euo pipefail
              target=${recorderCacheDir}/recorder-patched.js
              download=$(mktemp) # PrivateTmp
              tmp=$(mktemp ${recorderCacheDir}/recorder-patched.XXXXXX) # same filesystem as $target for an atomic mv
              trap 'rm -f "$download" "$tmp"' EXIT

              # Umami may still be starting: retry until it answers instead of racing its startup.
              ${pkgs.curl}/bin/curl -sSf --retry 60 --retry-delay 2 --retry-all-errors \
                -o "$download" http://${cfg.listenAddress}:${toString cfg.listenPort}/recorder.js

              # Not `sed -i`: it fchown()s its output file, and SystemCallFilter (~@privileged) kills that with SIGSYS.
              ${pkgs.gnused}/bin/sed 's|${defaultRecordApiEndpoint}|${cfg.recordApiEndpoint}|g' "$download" > "$tmp"

              # Fail if the patch did not apply (empty download, or Umami renamed the endpoint string).
              ${pkgs.gnugrep}/bin/grep -qF '${cfg.recordApiEndpoint}' "$tmp"

              chmod 644 "$tmp"
              # Atomic swap: a failed run keeps the last good file instead of truncating it.
              mv -f "$tmp" "$target"
            '';
          };
        };

    # Caddy VHost for the Umami Web UI
    services.caddy.virtualHosts."${cfg.url}" = {
      useACMEHost = homelab.baseDomain;
      extraConfig = ''
        reverse_proxy http://${cfg.listenAddress}:${toString cfg.listenPort}
      '';
    };

    # Internal Caddy VHost for the tracking API and recording API, exposed via Cloudflare Tunnel.
    # This serves the tracker and recorder script with a cache header and proxies the collect and record endpoint.
    services.caddy.virtualHosts."http://${cfg.apiHostName}" = {
      extraConfig = ''
        # Health check endpoint
        handle /healthz {
          respond "OK" 200
        }

        # Disallow all crawlers
        handle /robots.txt {
          respond 200 {
            body <<TXT
            User-agent: *
            Disallow: /
            TXT
          }
        }

        # Handle the tracker script with a custom cache header (see scriptCacheControl).
        # `>` defers the header until the upstream response is written, so it replaces Umami's own
        # Cache-Control instead of being merged with it.
        handle /${cfg.trackerScriptName} {
          header >Cache-Control "${scriptCacheControl}"
          reverse_proxy http://${cfg.listenAddress}:${toString cfg.listenPort} {
            header_up Host {http.reverse_proxy.upstream.hostport}
          }
        }

        # Handle the collection endpoint.
        handle ${cfg.collectApiEndpoint} {
          ${
            lib.optionalString (cfg.preview.originToBlock != null) ''
              @previewOriginToBlock header Origin ${cfg.preview.originToBlock}
              respond @previewOriginToBlock 403
            ''
          }
          ${
            lib.optionalString (cfg.preview.refererToBlock != null) ''
              @previewRefererToBlock header Referer ${cfg.preview.refererToBlock}
              respond @previewRefererToBlock 403
            ''
          }
          reverse_proxy http://${cfg.listenAddress}:${toString cfg.listenPort} {
            header_up Host {http.reverse_proxy.upstream.hostport}
          }
        }

        # Handle the replay recorder script with a custom cache header (see scriptCacheControl)
        # and if using a custom record API endpoint with a patched record API endpoint
        ${lib.optionalString (cfg.recordApiEndpoint != defaultRecordApiEndpoint) ''
          handle /${cfg.replayScriptName} {
            rewrite * /recorder-patched.js
            header >Cache-Control "${scriptCacheControl}"
            file_server {
              root ${recorderCacheDir}
            }
          }
        ''}

        # Fallback: serve recorder script directly without patching
        ${lib.optionalString (cfg.recordApiEndpoint == defaultRecordApiEndpoint) ''
          handle /${cfg.replayScriptName} {
            rewrite * /recorder.js
            header >Cache-Control "${scriptCacheControl}"
            reverse_proxy http://${cfg.listenAddress}:${toString cfg.listenPort} {
              header_up Host {http.reverse_proxy.upstream.hostport}
            }
          }
        ''}

        # Handle the record endpoint
          handle ${cfg.recordApiEndpoint} {
            ${
              lib.optionalString (cfg.preview.originToBlock != null) ''
                @previewOriginToBlock header Origin ${cfg.preview.originToBlock}
                respond @previewOriginToBlock 403
              ''
            }
            ${
              lib.optionalString (cfg.preview.refererToBlock != null) ''
                @previewRefererToBlock header Referer ${cfg.preview.refererToBlock}
                respond @previewRefererToBlock 403
              ''
            }
            ${
              lib.optionalString (cfg.recordApiEndpoint != defaultRecordApiEndpoint) ''
                rewrite * ${defaultRecordApiEndpoint}
              ''
            }
            reverse_proxy http://${cfg.listenAddress}:${toString cfg.listenPort} {
              header_up Host {http.reverse_proxy.upstream.hostport}
            }
          }

        # Catch-all for all other requests
        handle {
          respond 404
        }
      '';
    };

    # Cloudflare tunnel for the tracking endpoint
    services.cloudflared = {
      enable = true;
      tunnels = {
        "${cfg.cloudflared.tunnelId}" = {
          credentialsFile = cfg.cloudflared.credentialsFile;
          default = "http_status:404"; # All requests that do not comply with one of the following rules will be blocked.
          ingress = {
            "${cfg.cloudflared.fqdn}" = {
              service = "http://localhost";
              originRequest = {
                httpHostHeader = "${cfg.apiHostName}";
              };
            };
          };
        };
      };
    };
    systemd.services."cloudflared-tunnel-${cfg.cloudflared.tunnelId}" = {
      after = [ "nss-lookup.target" ];
      restartTriggers = cfg.secretRestartTriggers;
    };
  };
}
