{
  config,
  lib,
  pkgs,
  ...
}:
let
  service = "falco";
  cfg = config.homelab.services.${service};

  # Unreviewed Falco events are the state of the FalcoUnreviewedEvents alert:
  # every *.jsonl file in openDir holds events nobody has reviewed yet, and
  # falco-review moves them to reviewedDir once they were looked at.
  openDir = "/var/lib/falco/open";
  reviewedDir = "/var/lib/falco/reviewed";

  projector = "falco-alert-projector";
  projectorIntervalSeconds = 60;
  alertmanagerUrl = "http://127.0.0.1:${toString config.services.prometheus.alertmanager.port}";

  # Event text is attacker-controlled (command lines, file names): control, bidi and
  # zero-width characters are replaced so they cannot drive the reviewer's root
  # terminal, fake extra lines or reorder what is shown.
  jqLib = pkgs.writeTextDir "falco-text.jq" ''
    def printable:
      explode
      | map(
          if . < 32 or (. >= 127 and . < 160)
            or (. >= 8203 and . <= 8207) # U+200B-U+200F zero-width spaces and marks
            or (. >= 8234 and . <= 8238) # U+202A-U+202E bidi embeddings and overrides
            or (. >= 8288 and . <= 8297) # U+2060-U+2069 invisible operators and bidi isolates
            or . == 65279 # U+FEFF zero-width no-break space
          then 63 else . end
        )
      | implode;
  '';

  # One alert per rule from all open events; the jq variables are passed in by the projector.
  # Command lines may hold secrets and the Alertmanager API is readable by every local
  # process, so the alert carries only rule, count and users; falco-review shows the rest.
  openAlerts = pkgs.writeText "falco-open-alerts.jq" ''
    include "falco-text";

    def severity: if IN("Emergency", "Alert", "Critical", "Error") then "critical" else "warning" end;
    def minute: .[0:16] | sub("T"; " ") + " UTC";

    group_by(.rule)
    | map(
        min_by(.time) as $first
        | max_by(.time) as $last
        | {
            labels: {
              alertname: "FalcoUnreviewedEvents",
              severity: ($last.priority | severity),
              rule_name: $last.rule,
              priority: $last.priority
            },
            annotations: {
              summary: "Falco rule \"\($last.rule)\" matched \(length)x since \($first.time | minute), awaiting review",
              description: "Users: \(map(.output_fields["user.name"] // "?") | unique | join(", ") | printable | .[0:100]). Details and acknowledgement on \($host): sudo falco-review"
            },
            startsAt: $first.time,
            endsAt: $endsAt
          }
      )
  '';

  # The alerts posted by the previous run whose events are no longer open, ended now.
  # Only falco-review archives events, so their texts change from open to reviewed:
  # Alertmanager shows the texts of this last post in the RESOLVED message.
  # $open comes from --slurpfile, so $open[0] is the array of open alerts.
  resolvedAlerts = pkgs.writeText "falco-resolved-alerts.jq" ''
    map(
      select((.labels.rule_name | IN($open[0][].labels.rule_name)) | not)
      | .endsAt = $now
      | .annotations.summary |= sub(", awaiting review$"; ", reviewed")
      | .annotations.description = "Reviewed events: ${reviewedDir} on ${config.networking.hostName}"
    )
  '';

  reviewDisplay = pkgs.writeText "falco-review-display.jq" ''
    include "falco-text";

    (.[] | .output // "(no output)" | printable),
    "",
    (group_by(.rule)[] | "\(length)x \(.[0].rule | printable)")
  '';

  # Each run posts the open alerts with an endsAt three runs ahead, so they keep
  # firing as long as their events are open; an alert ends only when falco-review
  # archived its events (or when this projector stops, see FalcoAlertProjectorStale).
  projectorScript = pkgs.writeShellApplication {
    name = projector;
    runtimeInputs = with pkgs; [
      coreutils
      curl
      jq
    ];
    # Event data never goes into command-line arguments, which every local user can
    # read via /proc/<pid>/cmdline; it only moves through files in the state directory.
    text = ''
      work="$STATE_DIRECTORY"
      now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
      ends_at=$(date -u -d "+${toString (3 * projectorIntervalSeconds)} seconds" +%Y-%m-%dT%H:%M:%SZ)
      if [ ! -e "$work/posted.json" ]; then
        echo '[]' > "$work/posted.json"
      fi

      shopt -s nullglob
      : > "$work/events.json"
      # One jq per file: --raw-input over several files joins a last line without
      # newline to the first line of the next file, and fromjson? drops both.
      for file in ${openDir}/*.jsonl; do
        # fromjson? skips a line Falco is still writing; the next run reads it complete.
        if ! jq --raw-input --compact-output 'fromjson?' "$file" >> "$work/events.json"; then
          if [ ! -e "$file" ]; then
            # falco-review renamed it during this run, so its events are missing here;
            # posting now would resolve their alerts, the next run sees the new name.
            echo "$file vanished during this run, posting nothing"
            exit 0
          fi
          exit 1
        fi
      done
      jq --slurp -L ${jqLib} --from-file ${openAlerts} \
        --arg endsAt "$ends_at" --arg host ${config.networking.hostName} \
        "$work/events.json" > "$work/open.json"
      jq --from-file ${resolvedAlerts} --slurpfile open "$work/open.json" --arg now "$now" "$work/posted.json" \
        > "$work/resolved.json"
      jq --slurp add "$work/open.json" "$work/resolved.json" > "$work/alerts.json"

      if [ "$(jq length "$work/alerts.json")" -gt 0 ]; then
        curl --fail --silent --show-error --max-time 30 \
          --header 'Content-Type: application/json' --data-binary @"$work/alerts.json" \
          ${alertmanagerUrl}/api/v2/alerts
      fi
      # Only after a successful post, so a failed resolve is retried by the next run.
      mv "$work/open.json" "$work/posted.json"
    '';
  };

  reviewScript = pkgs.writeShellApplication {
    name = "falco-review";
    runtimeInputs = with pkgs; [
      coreutils
      jq
      systemd
    ];
    text = ''
      if [ "$(id -u)" -ne 0 ]; then
        echo "falco-review must run as root: sudo falco-review" >&2
        exit 1
      fi

      # Falco reopens events.jsonl for every event, so after this rename events
      # arriving during the review land in a new file and stay open.
      if [ -e ${openDir}/events.jsonl ]; then
        mv ${openDir}/events.jsonl "${openDir}/review-$(date +%Y%m%dT%H%M%S%N).jsonl"
      fi

      shopt -s nullglob
      files=(${openDir}/review-*.jsonl)
      if [ "''${#files[@]}" -eq 0 ]; then
        echo "No unreviewed Falco events."
        exit 0
      fi

      sizes_shown=$(stat --format=%s "''${files[@]}")
      # One jq per file, see the projector. An unparsable line (one Falco is still
      # writing, or one cut off for good) is shown as such, so nothing is archived unseen.
      for file in "''${files[@]}"; do
        jq --raw-input --compact-output 'fromjson? // {rule: "(unparsable line)", output: .}' "$file"
      done | jq --raw-output --slurp -L ${jqLib} --from-file ${reviewDisplay}
      echo
      read -r -p "Mark these events as reviewed? [y/N] " answer
      if [ "$answer" != y ] && [ "$answer" != Y ]; then
        echo "Nothing changed, the events stay open."
        exit 0
      fi

      # Falco may still have been writing to the renamed file while it was shown;
      # never archive an event that was not displayed.
      if [ "$(stat --format=%s "''${files[@]}")" != "$sizes_shown" ]; then
        echo "Events arrived while reviewing, nothing archived; run falco-review again." >&2
        exit 1
      fi
      mv "''${files[@]}" ${reviewedDir}/
      # Resolve the alert now instead of waiting for the next projector run.
      systemctl start ${projector}.service
      echo "Marked as reviewed. The alert resolves unless new events arrived in the meantime."
    '';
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

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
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
            # JSON for every output (the journal too), so the projector can parse the open events.
            json_output = true;
            # keep_alive = false reopens the file for every event, so falco-review can
            # rename it without losing events written afterwards.
            file_output = {
              enabled = true;
              keep_alive = false;
              filename = "${openDir}/events.jsonl";
            };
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
          # Every activation (deploy, switch, boot) runs NixOS' user management script,
          # which reads /etc/shadow like useradd. The script path is rebuilt from the same
          # nixpkgs file, so it is the exact store path the activation runs: no other perl
          # script is exempted.
          rules."50-nixos-activation" = [
            {
              macro = "user_known_read_sensitive_files_activities";
              condition = "or (proc.exepath=${pkgs.perl}/bin/perl and proc.args startswith \"-w ${
                pkgs.path + "/nixos/modules/config/update-users-groups.pl"
              } \")";
              override.condition = "append";
            }
          ];
        };

        # Event details contain command lines of every user, so root only.
        systemd.services.falco.serviceConfig = {
          StateDirectory = [
            "falco"
            "falco/open"
            "falco/reviewed"
          ];
          StateDirectoryMode = "0700";
        };

        environment.systemPackages = [ reviewScript ];

        # Alert rules are appended via NixOS module merge: the service owning the
        # metrics declares them, Prometheus only aggregates. Falco being dead is
        # covered by SystemdUnitFailed and TargetDown.
        services.prometheus.ruleFiles = lib.mkIf config.services.prometheus.enable [
          (pkgs.writeText "falco.rules.yml" (
            builtins.toJSON {
              groups = [
                {
                  name = service;
                  rules =
                    [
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
                    ]
                    ++ lib.optional config.services.prometheus.alertmanager.enable {
                      # Without the projector, open FalcoUnreviewedEvents alerts expire and
                      # look resolved although nobody reviewed them. A failing projector run
                      # is covered by SystemdUnitFailed, this catches a timer that stopped.
                      alert = "FalcoAlertProjectorStale";
                      expr = ''time() - node_systemd_timer_last_trigger_seconds{name="${projector}.timer"} > 5 * 60 or absent(node_systemd_timer_last_trigger_seconds{name="${projector}.timer"})'';
                      # Until its first run after boot (OnBootSec) the timer reports 0 as last trigger.
                      for = "2m";
                      labels = {
                        severity = "critical";
                      };
                      annotations = {
                        summary = "${projector} has not run for over 5 min, unreviewed Falco events may show as resolved";
                      };
                    };
                }
              ];
            }
          ))
        ];
      }

      (lib.mkIf config.services.prometheus.alertmanager.enable {
        # Alertmanager notifies an already firing alert again only after repeat_interval
        # (default 4 h), so new matches of a rule that is still open would stay silent
        # that long; remind hourly while events are unreviewed.
        homelab.services.alertmanager.routes = [
          {
            matchers = [ ''alertname="FalcoUnreviewedEvents"'' ];
            # All open rules share one group, so the hourly reminder is a single message.
            # A rule joining the group is notified after group_interval, shortened from
            # the default 5 min; the projector's minutely re-posts change nothing in the
            # group and trigger no message.
            group_interval = "30s";
            repeat_interval = "1h";
          }
        ];

        systemd.services.${projector} = {
          description = "Post unreviewed Falco events to Alertmanager";
          after = [ "alertmanager.service" ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = lib.getExe projectorScript;
            # The state files hold event details, root only like the events themselves.
            StateDirectory = projector;
            StateDirectoryMode = "0700";
            UMask = "0077";
            # Alertmanager on loopback is the only peer.
            IPAddressAllow = "localhost";
            IPAddressDeny = "any";
            ProtectSystem = "strict";
            ProtectHome = true;
            PrivateTmp = true;
            NoNewPrivileges = true;
            CapabilityBoundingSet = "";
            RestrictAddressFamilies = [
              "AF_INET"
              "AF_INET6"
            ];
          };
        };
        systemd.timers.${projector} = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "1min";
            OnUnitActiveSec = "${toString projectorIntervalSeconds}s";
            # The default accuracy of 1 min could stretch a gap past the posted endsAt.
            AccuracySec = "1s";
          };
        };
      })
    ]
  );
}
