# Compares the policy that is active in the tailnet with the one in ./policy.nix.
#
# The policy is changed by hand in the admin console, so that no machine needs a credential that can open the
# tailnet. This check only reads it. If the two differ, the unit fails and the alert for failed units reports it,
# whether a change was not carried over or somebody else changed the policy.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  service = "tailscale-policy-check";
  cfg = config.services.${service};
  policyFormat = pkgs.formats.json { };
  policyFile = policyFormat.generate "tailscale-policy.json" cfg.policy;
  policyDiffersExitStatus = 10;
in
{
  options.services.${service} = {
    enable = lib.mkEnableOption "the periodic comparison of the active tailnet policy with the expected one";

    dnsServerAddress = lib.mkOption {
      description = "Address in the tailnet of the DNS server that devices with `tag:dns-only` may use.";
      type = lib.types.str;
      example = "100.64.0.1";
    };
    policy = lib.mkOption {
      description = ''
        Expected tailnet policy from ./policy.nix. Print it for the "Access controls" page of the Tailscale
        admin console with:

            nix eval --json .#nixosConfigurations.<machine>.config.services.${service}.policy | jq

        It ends up in the world-readable Nix store.
      '';
      type = policyFormat.type;
      readOnly = true;
      default = import ./policy.nix { inherit (cfg) dnsServerAddress; };
      defaultText = lib.literalExpression "import ./policy.nix { inherit (cfg) dnsServerAddress; }";
    };
    credentialsFile = lib.mkOption {
      description = ''
        File with the OAuth client used to read the policy. Create it on the "Trust credentials" page of the
        Tailscale admin console with the scope `policy_file:read` only. Expected content:

            TS_OAUTH_CLIENT_ID=<client ID>
            TS_OAUTH_CLIENT_SECRET=<client secret>
      '';
      type = lib.types.path;
      example = "/run/secrets/tailscale-policy-check-env";
    };
    interval = lib.mkOption {
      description = "systemd OnCalendar expression for the timer";
      type = lib.types.str;
      default = "daily";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.${service} = {
      description = "Compare the active tailnet policy with the expected one";
      after = [
        "network-online.target"
        "nss-lookup.target"
      ];
      wants = [ "network-online.target" ];
      # Retry when the API is not reachable, and leave the unit failed after 5 attempts. They must fit into the
      # interval, each with TimeoutStartSec and RestartSec, otherwise the unit retries forever and never fails.
      # A policy that differs does not change by retrying, so it fails at once.
      startLimitBurst = 5;
      startLimitIntervalSec = 600;
      path = [
        pkgs.curl
        pkgs.diffutils
        pkgs.hujsonfmt
        pkgs.jq
      ];
      serviceConfig = {
        Type = "oneshot";
        TimeoutStartSec = 80; # above the two requests of 30 s each; without it, a oneshot unit may hang forever
        Restart = "on-failure";
        RestartSec = 30;
        RestartPreventExitStatus = policyDiffersExitStatus;
        EnvironmentFile = cfg.credentialsFile;
        # Hardening
        DynamicUser = true;
        RuntimeDirectory = service;
        CapabilityBoundingSet = [ "" ];
        DeviceAllow = [ "" ];
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        PrivateDevices = true;
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
        ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        SystemCallArchitectures = "native";
        UMask = "0077";
      };
      script = ''
        set -euo pipefail
        cd "$RUNTIME_DIRECTORY"

        api=https://api.tailscale.com/api/v2

        request() {
          curl --silent --show-error --fail --max-time 30 "$@"
        }

        # Plain JSON with sorted keys, so that comments, formatting and the order of the sections do not matter.
        normalize() {
          hujsonfmt -s | jq --sort-keys .
        }

        # The secret and the token are passed through file descriptors, as arguments are visible to all users.
        access_token=$(
          printf '%s' "$TS_OAUTH_CLIENT_SECRET" \
            | request --data-urlencode "client_id=$TS_OAUTH_CLIENT_ID" --data-urlencode client_secret@- \
              "$api/oauth/token" \
            | jq --raw-output '.access_token // error("no access token in the answer")'
        )
        request --header "Accept: application/hujson" \
          --header @<(printf 'Authorization: Bearer %s\n' "$access_token") \
          "$api/tailnet/-/acl" > active.hujson
        normalize < active.hujson > active.json
        normalize < ${policyFile} > expected.json

        # diff exits with 1 if the files differ and with 2 if it could not compare them.
        diff_status=0
        diff --unified --label expected --label active expected.json active.json || diff_status=$?
        if (( diff_status == 1 )); then
          echo "The active tailnet policy differs from the expected one." >&2
          exit ${toString policyDiffersExitStatus}
        elif (( diff_status > 1 )); then
          exit "$diff_status"
        fi
        echo "The active tailnet policy is the expected one."
      '';
    };

    systemd.timers.${service} = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = cfg.interval;
        Persistent = true;
      };
    };
  };
}
