{
  config,
  lib,
  homelabLib,
  pkgs,
  ...
}:

let
  service = "open-seo";
  cfg = config.homelab.services.${service};
  homelab = config.homelab;
  open-seo-image = "ghcr.io/every-app/open-seo";
  open-seo-version = "v0.1.35";
  # Digest and hash of the image, both change with the version. To get them, run this
  # in the repository with VERSION replaced and copy imageDigest and hash from its output:
  # nix run --inputs-from . nixpkgs#nix-prefetch-docker -- --image-name ghcr.io/every-app/open-seo --image-tag VERSION --os linux --arch amd64
  open-seo-image-digest = "sha256:7333e0c993eb466ed3c9b2591a1ab9b282c5d379dc1f56fd472abb9987f9286d";
  open-seo-image-hash = "sha256-gErpCJ0manvvcKgKtvHn8ZN9RRmLxrYJ18nYsMdrmYw=";
  containerPort = 3001; # fixed app port inside the container (image EXPOSE/healthcheck)
in
{
  options.homelab.services.${service} = {
    enable = lib.mkEnableOption {
      description = "Enable ${service}";
    };
    user = lib.mkOption {
      default = "open-seo";
      type = lib.types.str;
      description = ''
        User account under which Open-SEO runs: the container's root user is
        mapped to this host user via a user namespace (--uidmap), since the
        image (node:22 based) builds its client/server bundle into /app on
        every environment change and therefore needs the in-container root.
      '';
    };
    uid = lib.mkOption {
      type = lib.types.int;
      default = 391;
      description = ''
        Static UID for the ${service} user. A fixed value is required because
        the container's user namespace mapping must be rendered at evaluation
        time. The default lies outside NixOS' dynamic system id range
        (400-999) and is unused in nixpkgs' ids.nix.
      '';
    };
    gid = lib.mkOption {
      type = lib.types.int;
      default = 391;
      description = "Static GID for the ${service} group, see `uid`.";
    };
    group = lib.mkOption {
      default = "open-seo";
      type = lib.types.str;
      description = ''
        Group under which Open-SEO runs.
      '';
    };
    createUser = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to create the user and group defined in `user` and `group` automatically as a system user.";
    };
    stateDir = lib.mkOption {
      type = lib.types.path;
      description = "Directory containing the persistent state data to back up";
      default = "/var/lib/${service}";
    };
    backup.servicesToManage = lib.mkOption {
      type = with lib.types; listOf str;
      default = [ "podman-${service}.service" ];
      description = ''
        A list of systemd service names to stop before a backup and start afterwards,
        so that the SQLite state under data/ (local D1, KV, R2, workflows) is not copied
        while it is being written.
      '';
    };
    url = lib.mkOption {
      type = lib.types.str;
      default = "open-seo.${homelab.baseDomain}";
    };
    listenAddress = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
    };
    listenPort = lib.mkOption {
      type = lib.types.port;
      default = 4008;
    };
    secretEnvironmentFile = lib.mkOption {
      description = ''
        File with secret environment variables. Expected content:

            DATAFORSEO_API_KEY=<base64 of "email:password", see https://github.com/every-app/open-seo/blob/main/docs/DATAFORSEO_API_KEY.md>
            OPENROUTER_API_KEY=<optional, for AI features like SAM>
            GOOGLE_CLIENT_ID=<optional, for the Google Search Console integration>
            GOOGLE_CLIENT_SECRET=<optional, for the Google Search Console integration>
            BETTER_AUTH_SECRET=<optional, encrypts the stored OAuth tokens of the Google Search Console integration>
      '';
      type = lib.types.path;
      example = "/run/secrets/open-seo-env";
    };
    secretRestartTriggers = homelabLib.mkSecretRestartTriggersOption;
    homepage.name = lib.mkOption {
      type = lib.types.str;
      default = "Open-SEO";
    };
    homepage.description = lib.mkOption {
      type = lib.types.str;
      default = "SEO research and rank tracking";
    };
    homepage.icon = lib.mkOption {
      type = lib.types.str;
      # no dashboard-icons entry for Open-SEO yet, fall back to a Material Design icon
      default = "mdi-magnify";
    };
    homepage.category = lib.mkOption {
      type = lib.types.str;
      default = "Professional";
    };
    blackbox.targets = import ../../../../lib/options/blackboxTargets.nix {
      inherit lib;
      defaultTargets =
        let
          blackbox = import ../../../../lib/blackbox.nix { inherit lib; };
        in
        [
          (blackbox.mkHttpTarget "${service}" "${cfg.url}" "external")
        ];
    };
  };

  config = lib.mkIf cfg.enable {
    users.groups.${cfg.group} = lib.mkIf cfg.createUser {
      gid = cfg.gid;
    };
    users.users.${cfg.user} = lib.mkIf cfg.createUser {
      uid = cfg.uid;
      isSystemUser = true;
      description = "Runs ${service} (container root is mapped to this user)";
      group = cfg.group;
    };

    # The entrypoint (pnpm/vite build and preview output) logs without level
    # tags; without this, every stderr line of the container would show up as
    # level "err" in Loki
    homelab.services.loki.untaggedContainerLogUnits = [ "podman-${service}.service" ];

    # Ensure directories exists with correct permissions
    systemd.tmpfiles.rules = [
      "d ${cfg.stateDir}/data 0770 ${cfg.user} ${cfg.group} - -"
      "Z ${cfg.stateDir}/data 0770 ${cfg.user} ${cfg.group} - -"
    ];

    virtualisation = {
      podman.enable = true;
      oci-containers = {
        containers = {
          # see https://github.com/every-app/open-seo/blob/main/docs/SELF_HOSTING_DOCKER.md
          # Single self-contained container: state (local D1/SQLite) lives in
          # /app/.wrangler, there is no external database or cache.
          "${service}" = {
            image = "${open-seo-image}:${open-seo-version}";
            # Part of the build: a version bump downloads the image while the old
            # container keeps running, a failed download stops nothing.
            imageFile = pkgs.dockerTools.pullImage {
              imageName = open-seo-image;
              imageDigest = open-seo-image-digest;
              hash = open-seo-image-hash;
              finalImageTag = open-seo-version;
            };
            autoStart = true;
            volumes = [
              "${cfg.stateDir}/data:/app/.wrangler"
            ];
            ports = [
              "${cfg.listenAddress}:${toString cfg.listenPort}:${toString containerPort}"
            ];
            environmentFiles = [ cfg.secretEnvironmentFile ];
            environment = {
              # === Required Settings
              # DATAFORSEO_API_KEY is set in secretEnvironmentFile
              # No built-in authentication: the app injects a local admin user.
              # Safe here because the Caddy vhost below is only reachable on
              # the private network; never expose this vhost publicly.
              AUTH_MODE = "local_noauth";
              # Vite preview host check: only requests with this Host header
              # are answered, which matches the reverse proxy below.
              ALLOWED_HOST = cfg.url;
              # wrangler runs the app in the local Cloudflare Workers runtime,
              # which only sees env vars passed through as bindings; this
              # forwards the container environment (DATAFORSEO_API_KEY,
              # AUTH_MODE, ...) into the Worker.
              CLOUDFLARE_INCLUDE_PROCESS_ENV = "true";

              # === Privacy Settings
              OPENSEO_TELEMETRY_DISABLED = "1";
              DO_NOT_TRACK = "1";

              # === Optional AI / Google Search Console Settings
              # OPENROUTER_API_KEY, GOOGLE_CLIENT_ID, GOOGLE_CLIENT_SECRET and
              # BETTER_AUTH_SECRET are set in secretEnvironmentFile if used
              # External URL for OAuth redirect URIs (Google Search Console):
              # the container itself speaks plain HTTP behind Caddy, so without
              # this the derived redirect_uri would be http:// and Google would
              # reject it with redirect_uri_mismatch.
              BETTER_AUTH_URL = "https://${cfg.url}";

              # === Developer Settings
              VITE_SHOW_DEVTOOLS = "false";
            };
            extraOptions = [
              # Run the container in a user namespace: the image expects to run
              # as root *inside* the container (build output and fingerprint are
              # written to /app), but that root is mapped to the unprivileged
              # open-seo user on the host (state dir ownership follows from
              # this). All other container ids map to an otherwise unused
              # sub-id range, disjoint from the range used by the Postiz
              # container.
              "--uidmap=0:${toString cfg.uid}:1"
              "--uidmap=1:200000:65535"
              "--gidmap=0:${toString cfg.gid}:1"
              "--gidmap=1:200000:65535"
              # Nothing reads the image's healthcheck, the blackbox probe covers
              # availability. Its transient unit fails while the app starts, and a
              # failed unit at the end of a switch fails the whole activation.
              "--no-healthcheck"
            ];
          };
        };
      };
    };
    systemd.services."podman-${service}" = {
      after = [
        "network-online.target"
        "nss-lookup.target"
      ];
      wants = [ "network-online.target" ];
      restartTriggers = cfg.secretRestartTriggers;
      # The app exits with 143 (128 + SIGTERM) on a regular stop and podman passes
      # that on as the unit's exit code; without this every deliberate stop, e.g.
      # by a backup, leaves the unit failed and fires SystemdUnitFailed.
      serviceConfig.SuccessExitStatus = [ 143 ];
    };

    services.caddy.virtualHosts."${cfg.url}" = {
      useACMEHost = homelab.baseDomain;
      extraConfig = ''
        reverse_proxy http://${cfg.listenAddress}:${toString cfg.listenPort}
      '';
    };
  };
}
