{
  config,
  lib,
  homelabLib,
  pkgs,
  ...
}:
# Submits new, changed and removed pages of a website to Bing, Google and Brave.
#
# A timer runs the job. What it cannot finish itself (Brave has no API, Google decides when to
# crawl) is shown in a small web list, where it can be ticked off. Both share one SQLite file.
let
  service = "search-submission";
  cfg = config.homelab.services.${service};
  homelab = config.homelab;
  package = pkgs.callPackage ./package.nix { };
in
{
  options.homelab.services.${service} = {
    enable = lib.mkEnableOption "the submission of changed pages to search engines";
    siteUrl = lib.mkOption {
      type = lib.types.strMatching "https://[a-z0-9-]+(\\.[a-z0-9-]+)+/";
      description = ''
        Address of the website, with `https://` and with the slash at the end. The Google Search
        Console and the Bing Webmaster Tools have to know the website. Its pages have to be
        served from exactly this host and offer their change date as JSON (see `_read_version`
        in site.py).
      '';
      example = "https://example.com/";
    };
    bingApiKeyFile = lib.mkOption {
      type = lib.types.path;
      description = ''
        File with the API key of the Bing Webmaster Tools (Settings > API access). Expected
        content:

            <key>
      '';
      example = "/run/secrets/bing-webmaster-api-key";
    };
    googleServiceAccountFile = lib.mkOption {
      type = lib.types.path;
      description = ''
        File with the key of a Google service account. The Search Console API has to be enabled
        in its project, and its address has to be owner or user with full permission of a
        property with the website, either the domain property or the one for `siteUrl`. Expected
        content:

            <the JSON key file as downloaded from the Google Cloud Console>
      '';
      example = "/run/secrets/search-console-service-account";
    };
    mailSenderName = lib.mkOption {
      type = lib.types.str;
      description = "Name shown as the sender of the mails about open entries.";
      default = "Search Submissions";
    };
    mailSender = lib.mkOption {
      type = lib.types.str;
      description = ''
        Address the mails about open entries come from. They are handed to the sendmail of the
        system, which has to be able to send from it.
      '';
      example = "noreply@example.com";
    };
    mailRecipient = lib.mkOption {
      type = lib.types.str;
      description = "Address the mails about open entries go to.";
      example = "john@example.com";
    };
    intervalHours = lib.mkOption {
      type = lib.types.enum (lib.filter (hours: lib.mod 24 hours == 0) (lib.range 1 12));
      description = ''
        Hours between two runs, a divisor of 24. The job runs at every multiple of this, counted
        from midnight.
      '';
      default = 6;
    };
    overdueAfterSeconds = lib.mkOption {
      type = lib.types.ints.positive;
      description = ''
        Age of the last run in seconds from which on it is overdue: the web list says so and the
        alert SearchSubmissionStale fires.
      '';
      # Two intervals, so two runs in a row are missing, plus 1800 seconds (30 minutes) of
      # tolerance: the age counts from the end of a run, and with a slow site or a repeated
      # attempt this comes later than usual.
      default = 2 * cfg.intervalHours * 3600 + 1800;
    };
    stateDir = lib.mkOption {
      type = lib.types.path;
      description = "Directory containing the persistent state data to back up";
      default = "/var/lib/${service}";
    };
    backup.servicesToManage = lib.mkOption {
      type = with lib.types; listOf str;
      default = [
        "${service}.service"
        "${service}-job.timer"
      ];
      description = ''
        A list of systemd units to stop before a backup and start afterwards, so that the SQLite
        state is not copied while it is being written. A run stops together with the web list,
        and without its timer no scheduled one starts. A run that was due meanwhile follows as
        soon as the timer is back.
      '';
    };
    url = lib.mkOption {
      type = lib.types.str;
      default = "${service}.${homelab.baseDomain}";
    };
    listenAddress = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
    };
    listenPort = lib.mkOption {
      type = lib.types.port;
      default = 4009;
    };
    homepage.name = lib.mkOption {
      type = lib.types.str;
      default = "Search Submissions";
    };
    homepage.description = lib.mkOption {
      type = lib.types.str;
      default = "Pages waiting for search engines";
    };
    homepage.icon = lib.mkOption {
      type = lib.types.str;
      default = "mdi-send-check";
    };
    homepage.category = lib.mkOption {
      type = lib.types.str;
      default = "Professional";
    };
    blackbox.targets = homelabLib.mkBlackboxTargetsOption {
      defaultTargets = [
        (homelabLib.blackbox.mkHttpTarget "${service}" "${cfg.url}" "external")
      ];
    };
    prometheus.scrapeConfig = lib.mkOption {
      type = lib.types.attrs;
      default = {
        job_name = service;
        static_configs = [
          {
            targets = [ "${cfg.listenAddress}:${toString cfg.listenPort}" ];
          }
        ];
      };
      description = "Prometheus scrape configuration for ${service}.";
    };
  };

  config = lib.mkIf cfg.enable {
    users.groups.${service} = { };
    users.users.${service} = {
      isSystemUser = true;
      description = "Runs ${service}";
      group = service;
    };
    systemd.tmpfiles.rules = [ "d ${cfg.stateDir} 0700 ${service} ${service} - -" ];

    # The default configuration file of the program. Holds no secret, these are passed as
    # credentials of the job.
    environment.etc."${service}.json".text = builtins.toJSON {
      site_url = cfg.siteUrl;
      state_dir = cfg.stateDir;
      list_url = "https://${cfg.url}";
      listen_address = cfg.listenAddress;
      listen_port = cfg.listenPort;
      interval_hours = cfg.intervalHours;
      overdue_after_seconds = cfg.overdueAfterSeconds;
      timezone = homelab.timeZone;
      mail_sender_name = cfg.mailSenderName;
      mail_sender = cfg.mailSender;
      mail_recipient = cfg.mailRecipient;
    };

    # `search-submission dry-run` shows what is due without submitting or storing anything. It
    # needs root to read the state.
    environment.systemPackages = [ package ];

    systemd.services = lib.mkMerge [
      {
        # The web list. It has no secrets and no way to the network.
        ${service} = {
          description = "Web list of pages waiting for search engines";
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" ];
          restartTriggers = [ config.environment.etc."${service}.json".source ];
          serviceConfig = {
            ExecStart = "${lib.getExe package} serve";
            Restart = "on-failure";
            RestartSec = 10;
            IPAddressDeny = "any";
            IPAddressAllow = cfg.listenAddress; # also the address local clients come from
            MemoryMax = "256M";
          };
        };

        "${service}-job" = {
          description = "Submit changed pages to search engines";
          wants = [ "network-online.target" ];
          # A backup stops the web list, and this stops a run along with it: both write the
          # state. A deployment that changes the web list does the same. What is still due then
          # follows in the next run.
          partOf = [ "${service}.service" ];
          after = [
            "${service}.service" # reversed for a stop, so the backup waits for the end of the run
            "network-online.target"
            "nss-lookup.target"
          ];
          # A run fails only if the service itself does not work, not because of single pages:
          # those are in the web list and the mail. The job repeats a failed attempt itself. If
          # that does not help, the unit stays failed until the next run and raises the alarm for
          # failed units. No Restart: a deployment while the unit waits for its restart counts as
          # failed and is rolled back.
          restartIfChanged = false; # a deployment must not wait for a run
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe package} run";
            TimeoutStartSec = "3h";
            SuccessExitStatus = "SIGTERM"; # stopped along with the web list, which is no failure
            LoadCredential = [
              "bing-api-key:${cfg.bingApiKeyFile}"
              "google-service-account:${cfg.googleServiceAccountFile}"
            ];
            RestrictAddressFamilies = [ "AF_UNIX" ]; # name resolution through nscd
          };
        };
      }

      # What both have in common
      (lib.genAttrs [ service "${service}-job" ] (_: {
        serviceConfig = {
          User = service;
          Group = service;
          ReadWritePaths = [ cfg.stateDir ];

          CapabilityBoundingSet = [ "" ];
          LockPersonality = true;
          MemoryDenyWriteExecute = true;
          NoNewPrivileges = true;
          PrivateDevices = true;
          PrivateMounts = true;
          PrivateTmp = true;
          PrivateUsers = true;
          ProcSubset = "pid";
          ProtectClock = true;
          ProtectControlGroups = true;
          ProtectHome = true;
          ProtectHostname = true;
          ProtectKernelLogs = true;
          ProtectKernelModules = true;
          ProtectKernelTunables = true;
          ProtectProc = "invisible";
          ProtectSystem = "strict";
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
          ];
          RestrictNamespaces = true;
          RestrictRealtime = true;
          RestrictSUIDSGID = true;
          SystemCallArchitectures = "native";
          SystemCallFilter = [
            "@system-service"
            "~@privileged"
          ];
          UMask = "0077";
        };
      }))
    ];

    systemd.timers."${service}-job" = {
      description = "Submit changed pages to search engines";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "*-*-* 00/${toString cfg.intervalHours}:00:00 ${homelab.timeZone}";
        Persistent = true; # catch up after downtime instead of skipping a run
      };
    };

    # The very first run follows the deployment. If it is interrupted, the calendar starts the
    # next one. A timer starts it and not the activation: a site or a search engine that does not
    # answer would otherwise fail the deployment and roll it back.
    systemd.timers."${service}-first-run" = {
      description = "Submit pages for the first time";
      wantedBy = [ "timers.target" ];
      unitConfig.ConditionDirectoryNotEmpty = "!${cfg.stateDir}";
      timerConfig = {
        Unit = "${service}-job.service";
        OnActiveSec = "1min";
        # Lets the next deployment start it again if the job could not create the state.
        RemainAfterElapse = false;
      };
    };

    services.prometheus.ruleFiles = [
      (pkgs.writeText "${service}.rules.yml" (
        builtins.toJSON {
          groups = [
            {
              name = service;
              rules = [
                {
                  # A failing run leaves a failed unit. This one is for runs that no longer
                  # happen.
                  alert = "SearchSubmissionStale";
                  expr = "time() - search_submission_last_run_timestamp_seconds > ${toString cfg.overdueAfterSeconds}";
                  for = "0m";
                  labels = {
                    severity = "warning";
                  };
                  annotations = {
                    summary = "${service} has not run for {{ $value | humanizeDuration }} (instance {{ $labels.instance }})";
                  };
                }
              ];
            }
          ];
        }
      ))
    ];

    services.caddy.virtualHosts."${cfg.url}" = {
      useACMEHost = homelab.baseDomain;
      extraConfig = ''
        reverse_proxy http://${cfg.listenAddress}:${toString cfg.listenPort}
      '';
    };
  };
}
