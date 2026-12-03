{
  config,
  lib,
  pkgs,
  ...
}:
let
  service = "falco";
  cfg = config.homelab.services.${service};

  # Falco exports a rule's counter only after the rule's first match, so a new
  # series has no earlier sample and increase() alone would never see that
  # first match. The `unless … offset` branch fires on exactly those new
  # series; increase() covers every later match and survives counter resets
  # on Falco restarts and reloads.
  # Falco priorities are exported as numbers: 0 Emergency, 1 Alert,
  # 2 Critical, 3 Error, 4 Warning, 5 Notice, 6 Informational, 7 Debug.
  recentMatches =
    priorityRegex:
    let
      matches = ''falcosecurity_falco_rules_matches_total{priority=~"${priorityRegex}"}'';
    in
    ''
      sum by (rule_name, priority) (
        increase(${matches}[5m]) > 0
        or
        (${matches} unless ${matches} offset 5m)
      )
    '';

  matchAlert = severity: priorityRegex: {
    alert = "FalcoRuleMatched";
    expr = recentMatches priorityRegex;
    for = "0m";
    labels = {
      inherit severity;
    };
    annotations = {
      # A match is an event, not a state: the alert resolves after 5 min
      # without new matches, which does not mean the event was reviewed.
      summary = "Falco rule \"{{ $labels.rule_name }}\" matched {{ $value | humanize }}x in the last 5 min; details: journalctl -u falco or Loki {unit=\"falco.service\"}";
    };
  };
in
{
  options.homelab.services.${service} = {
    enable = lib.mkEnableOption {
      description = "Enable ${service}";
    };
    listenPort = lib.mkOption {
      type = lib.types.port;
      default = 8765;
      description = "Port of Falco's embedded web server (health and Prometheus metrics), bound to loopback";
    };
    prometheus.scrapeConfig = lib.mkOption {
      type = lib.types.attrs;
      default = {
        job_name = service;
        static_configs = [
          {
            targets = [ "localhost:${toString cfg.listenPort}" ];
          }
        ];
      };
    };
  };

  config = lib.mkIf cfg.enable {
    services.falco = {
      enable = true;
      settings = {
        # The web server has no authentication; the NixOS module keeps it on
        # loopback, Prometheus scrapes it locally.
        webserver = {
          enabled = true;
          listen_port = cfg.listenPort;
          prometheus_metrics_enabled = true;
        };
        # Required for /metrics to export anything beyond the health data.
        metrics.enabled = true;
      };
      # The stock macro only knows the FHS paths (/usr/lib/systemd/...); on NixOS
      # systemd-executor and systemd-userwork run from the store path of the running
      # systemd and read /etc/shadow and /etc/pam.d for every PAM session. Exact
      # paths, so no other store path can match.
      rules."50-nixos-systemd" = [
        {
          macro = "systemd_sensitive_file_readers";
          condition = "or (proc.pname=systemd and proc.exepath=${config.systemd.package}/lib/systemd/systemd-executor) or (proc.pname=systemd-userdbd and proc.exepath=${config.systemd.package}/lib/systemd/systemd-userwork)";
          override.condition = "append";
        }
      ];
    };

    # Alert rules are appended via NixOS module merge: the service owning the
    # metrics declares them, Prometheus only aggregates. Falco being dead is
    # covered by SystemdUnitFailed and TargetDown.
    services.prometheus.ruleFiles = lib.mkIf config.services.prometheus.enable [
      (pkgs.writeText "falco.rules.yml" (
        builtins.toJSON {
          groups = [
            {
              name = service;
              rules = [
                (matchAlert "critical" "[0-3]")
                (matchAlert "warning" "[4-7]")
                {
                  # Dropped kernel events are syscalls Falco never evaluated:
                  # detection is partially blind while this fires.
                  alert = "FalcoEventsDropped";
                  expr = "increase(falcosecurity_scap_n_drops_total[15m]) > 0";
                  for = "0m";
                  labels = {
                    severity = "warning";
                  };
                  annotations = {
                    summary = "Falco dropped {{ $value | humanize }} kernel events in the last 15 min, detection is partially blind (instance {{ $labels.instance }})";
                  };
                }
              ];
            }
          ];
        }
      ))
    ];
  };
}
