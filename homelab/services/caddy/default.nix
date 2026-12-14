{
  config,
  lib,
  pkgs,
  ...
}:
# Caddy is baseline infrastructure for the homelab: every service publishes its
# virtual host through it, so it is always active together with
# homelab.services.enable and deliberately has no enable option of its own --
# a toggle nobody may switch off would only fake variability. Cross-cutting
# concerns stay in ../default.nix: ACME certificates (also consumed by blocky),
# the firewall openings and the caddy user with the shared ACME group.
let
  # services published under a host of their own; per_host labels their requests with it
  serviceHosts =
    lib.mapAttrsToList
      (serviceName: homelabService: {
        name = serviceName;
        host = lib.toLower homelabService.url;
      })
      (
        lib.filterAttrs (
          _: homelabService: (homelabService.enable or false) && homelabService ? url
        ) config.homelab.services
      );

  # Caddy service 5xx error rate is above 5%
  # from https://samber.github.io/awesome-prometheus-alerts/rules
  # Per host a single failed request of a rarely used service already makes 100 %, so at
  # least 5 errors within the window are required as well.
  http5xxRateAbove5Percent =
    hostMatcher:
    ''sum(rate(caddy_http_request_duration_seconds_count{code=~"5..", ${hostMatcher}}[3m])) by (instance, host) / sum(rate(caddy_http_request_duration_seconds_count{${hostMatcher}}[3m])) by (instance, host) * 100 > 5 and sum(increase(caddy_http_request_duration_seconds_count{code=~"5..", ${hostMatcher}}[3m])) by (instance, host) >= 5'';
in
{
  config = lib.mkIf config.homelab.services.enable {
    services.caddy = {
      enable = true;
      globalConfig = ''
        auto_https off
        # HTTP metrics are opt-in since Caddy 2.9; exposed via the admin endpoint at localhost:2019/metrics.
        # per_host adds the host label that maps a 5xx alert to its service.
        metrics {
          per_host
        }
      '';
      virtualHosts = {
        "http://${config.homelab.baseDomain}" = {
          extraConfig = ''
            redir https://{host}{uri} 308
          '';
        };
        "http://*.${config.homelab.baseDomain}" = {
          extraConfig = ''
            redir https://{host}{uri} 308
          '';
        };
        # Without an HTTPS catch-all Caddy answers a subdomain that has no virtual host
        # (removed service, typo) with an empty 200, so every monitor reports it healthy.
        # Caddy matches the most specific host first, so service virtual hosts still win.
        "*.${config.homelab.baseDomain}" = {
          useACMEHost = config.homelab.baseDomain;
          extraConfig = ''
            respond 404
          '';
        };
      };
    };

    services.logrotate = {
      enable = true;

      settings.caddy = {
        files = "${config.services.caddy.logDir}/*.log"; # rotate all Caddy log files in the configured log directory

        frequency = "weekly"; # run log rotation once per week
        rotate = 12; # keep the last 12 rotated log files --> 12 weeks

        compress = true; # compress rotated logs to save disk space
        delaycompress = true; # delay compression until the next rotation cycle

        missingok = true; # do not fail if log files are missing
        notifempty = true; # skip rotation for empty log files

        sharedscripts = true; # run postrotate only once even if multiple files match

        create = "0640 ${config.services.caddy.user} ${config.services.caddy.group}"; # create new log files with correct permissions

        postrotate = ''
          systemctl reload caddy
        ''; # reload Caddy so it reopens the log files
      };

    };

    # Caddy's monitoring (scrape job and alert rules) is appended to the
    # Prometheus configuration via NixOS module merge: the service owning the
    # endpoint declares itself, Prometheus only aggregates. Without a
    # homelab.services entry Caddy cannot use the
    # homelab.services.<name>.prometheus.scrapeConfig collector.
    services.prometheus = lib.mkIf config.services.prometheus.enable {
      scrapeConfigs = [
        {
          job_name = "caddy";
          static_configs = [
            {
              targets = [ "localhost:2019" ]; # Caddy admin endpoint exposes /metrics
            }
          ];
        }
      ];
      ruleFiles = [
        (pkgs.writeText "caddy.rules.yml" (
          builtins.toJSON {
            groups = [
              {
                name = "caddy";
                rules =
                  [
                    # {
                    #   # A Caddy reverse proxy upstream is down
                    #   # from https://samber.github.io/awesome-prometheus-alerts/rules
                    #   alert = "CaddyReverseProxyDown";
                    #   expr = ''caddy_reverse_proxy_upstreams_healthy == 0'';
                    #   for = "0m";
                    #   labels = {
                    #     severity = "critical";
                    #   };
                    #   annotations = {
                    #     summary = "reverse proxy upstream {{ $labels.upstream }} down (instance {{ $labels.instance }})";
                    #   };
                    # }
                  ]
                  # deliberately no 4xx-rate alert: 4xx is client behavior (scanners probing
                  # the public domains), and at homelab traffic levels a percentage threshold
                  # without a volume floor flaps on a handful of requests; 5xx below is the
                  # actual server failure signal.
                  # One 5xx alert per service host, labelled with the service, so that the
                  # Alertmanager inhibition can mute it while the service is stopped on purpose.
                  ++ map (h: {
                    alert = "CaddyHighHttp5xxErrorRateService";
                    expr = http5xxRateAbove5Percent ''host="${h.host}"'';
                    for = "1m";
                    labels = {
                      severity = "critical";
                      service = h.name;
                    };
                    annotations = {
                      summary = "${h.name}: HTTP 5xx rate above 5 % ({{ $value | humanize }} %) (instance {{ $labels.instance }})";
                    };
                  }) serviceHosts
                  ++ [
                    {
                      # every other host, e.g. a DoH or API host, and _other for unconfigured ones
                      alert = "CaddyHighHttp5xxErrorRateService";
                      expr = http5xxRateAbove5Percent ''host!~"${
                        lib.concatMapStringsSep "|" (h: builtins.replaceStrings [ "." ] [ "\\\\." ] h.host) serviceHosts
                      }"'';
                      for = "1m";
                      labels = {
                        severity = "critical";
                      };
                      annotations = {
                        summary = "{{ $labels.host }}: HTTP 5xx rate above 5 % ({{ $value | humanize }} %) (instance {{ $labels.instance }})";
                      };
                    }
                  ];
              }
            ];
          }
        ))
      ];
    };
  };
}
