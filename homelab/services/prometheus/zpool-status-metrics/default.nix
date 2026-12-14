# ZFS error counters as Prometheus metrics.
#
# The ZFS exporter only exposes pool properties (health, size, ...). Read, write and
# checksum errors of a vdev and data errors of a pool are only visible in
# `zpool status`, and a pool can count such errors while its health is still ONLINE.
# A timer therefore renders `zpool status` into a file for the textfile collector of
# the node exporter. Alert rules fire on the counters and on the metrics going
# missing or stale, so a failure of this path is noticed as well.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.homelab.services.prometheus;

  unitName = "zpool-status-metrics";
  metricsFileName = "zpool_status.prom";
  metricsFile = "${cfg.nodeExporter.textfileDirectory}/${metricsFileName}";

  intervalMinutes = 5;
  # the metrics count as stale after three missed runs
  staleAfterSeconds = 3 * intervalMinutes * 60;

  writeMetrics = pkgs.writeShellApplication {
    name = unitName;
    runtimeInputs = [
      config.boot.zfs.package # zpool matching the loaded kernel module
      pkgs.coreutils
      pkgs.jq
    ];
    text = ''
      # Written next to the target and renamed, so the exporter never reads a partial
      # file. The temporary name does not end in .prom and is therefore ignored.
      tmp="$(mktemp "${metricsFile}.XXXXXX")"
      trap 'rm -f "$tmp"' EXIT

      zpool status --json --json-int | jq --raw-output --from-file ${./metrics.jq} > "$tmp"

      chmod 0644 "$tmp"
      mv "$tmp" "${metricsFile}"
    '';
  };
in
{
  config = lib.mkIf (cfg.enable && config.boot.zfs.enabled) {
    systemd.services.${unitName} = {
      description = "Write ZFS error counters for the Prometheus node exporter";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe writeMetrics;
        # only needs to read the pool state and write one file
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        ReadWritePaths = [ cfg.nodeExporter.textfileDirectory ];
      };
    };

    systemd.timers.${unitName} = {
      wantedBy = [ "timers.target" ];
      timerConfig.OnCalendar = "*:0/${toString intervalMinutes}";
    };

    services.prometheus.ruleFiles = [
      (pkgs.writeText "zpool-status.rules.yml" (
        builtins.toJSON {
          groups = [
            {
              name = "zpool-status";
              rules = [
                {
                  # a device reports errors; the pool may still be ONLINE, so
                  # ZfsPoolStatusDegraded does not cover this
                  alert = "ZfsVdevErrors";
                  expr = "zpool_status_vdev_errors > 0";
                  for = "0m";
                  labels = {
                    severity = "warning";
                  };
                  annotations = {
                    summary = "ZFS vdev {{ $labels.vdev }} of pool {{ $labels.pool }} has {{ $value }} {{ $labels.type }} errors (instance {{ $labels.instance }})";
                    description = "Details: zpool status {{ $labels.pool }}";
                  };
                }
                {
                  # data could not be repaired from redundancy
                  alert = "ZfsPoolDataErrors";
                  expr = "zpool_status_pool_data_errors > 0";
                  for = "0m";
                  labels = {
                    severity = "critical";
                  };
                  annotations = {
                    summary = "ZFS pool {{ $labels.pool }} has {{ $value }} data errors (instance {{ $labels.instance }})";
                    description = "Affected files: zpool status -v {{ $labels.pool }}";
                  };
                }
                {
                  # without these metrics the two alerts above can never fire
                  alert = "ZfsStatusMetricsMissing";
                  expr = ''absent(zpool_status_pool_data_errors) or (time() - node_textfile_mtime_seconds{file=~".*${
                    builtins.replaceStrings [ "." ] [ "\\\\." ] metricsFileName
                  }"}) > ${toString staleAfterSeconds}'';
                  for = "10m";
                  labels = {
                    severity = "warning";
                  };
                  annotations = {
                    summary = "ZFS error counters are missing or stale, ZFS errors would go unnoticed";
                    description = "Check ${unitName}.service";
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
