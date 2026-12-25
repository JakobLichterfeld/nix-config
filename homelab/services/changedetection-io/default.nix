{
  config,
  lib,
  homelabLib,
  pkgs,
  ...
}:
let
  service = "changedetection-io";
  cfg = config.homelab.services.${service};
  homelab = config.homelab;
  playwright-image = "dgtlmoon/sockpuppetbrowser";
  # Digest and hash of the image, both change with every update. To get them, run this
  # in the repository and copy imageDigest and hash from its output:
  # nix run --inputs-from . nixpkgs#nix-prefetch-docker -- --image-name dgtlmoon/sockpuppetbrowser --image-tag latest --os linux --arch amd64
  playwright-image-digest = "sha256:3eba6b4286c1477152a35a38937d20a51c684b86d2d6352e1c812abc646fbc34";
  playwright-image-hash = "sha256-PiMeSuhIfw9z+bpBHsyr/AuoZI37Dz+bny4Q80dgkyM=";
in
{
  options.homelab.services.${service} = {
    enable = lib.mkEnableOption {
      description = "Enable ${service}";
    };
    stateDir = lib.mkOption {
      type = lib.types.path;
      description = "Directory containing the persistent state data to back up";
      default = "/var/lib/changedetection-io";
    };
    url = lib.mkOption {
      type = lib.types.str;
      default = "changedetection.${homelab.baseDomain}";
    };
    listenPort = lib.mkOption {
      type = lib.types.int;
      default = 5000;
    };
    chromePort = lib.mkOption {
      type = lib.types.int;
      description = "A free port on which webDriverSupport or playwrightSupport listen on localhost.";
      default = 4444;
    };
    secretEnvironmentFile = lib.mkOption {
      description = ''
        File with secret environment variables. Expected content:

            SALTED_PASS=<salted hash of the login password>

        This command, run in the repository, asks for the password without showing it and prints the line above:

            nix shell --inputs-from . nixpkgs#openssl -c bash -c 'read -rsp "Password: " p; echo; s=$(openssl rand -hex 16); echo "SALTED_PASS=$( (printf %s $s; openssl kdf -binary -keylen 32 -kdfopt digest:SHA256 -kdfopt iter:100000 -kdfopt salt:$s -kdfopt "pass:$p" PBKDF2) | openssl base64 -A)"'
      '';
      type = lib.types.path;
      example = "/run/secrets/changedetection-io-env";
    };
    secretRestartTriggers = homelabLib.mkSecretRestartTriggersOption;
    homepage.name = lib.mkOption {
      type = lib.types.str;
      default = "Changedetection.io";
    };
    homepage.description = lib.mkOption {
      type = lib.types.str;
      default = "Website change detection";
    };
    homepage.icon = lib.mkOption {
      type = lib.types.str;
      default = "changedetection.svg";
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
  config = lib.mkIf cfg.enable {
    services.${service} = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = cfg.listenPort;
      baseURL = "https://${cfg.url}";
      behindProxy = true;
      chromePort = cfg.chromePort; # A free port on which webDriverSupport or playwrightSupport listen on localhost.
      datastorePath = cfg.stateDir;
      environmentFile = cfg.secretEnvironmentFile;
      playwrightSupport = true; # Enable Playwright support for web scraping.
      # webDriverSupport = true; # Enable WebDriver support for web scraping.
    };

    # browserless logs without level tags; without this, every stderr line of
    # the playwright container would show up as level "err" in Loki
    homelab.services.loki.untaggedContainerLogUnits =
      lib.mkIf config.services.changedetection-io.playwrightSupport
        [ "podman-changedetection-io-playwright.service" ];

    virtualisation = {
      podman.enable = true;
      # Part of the build: a new image is downloaded while the old container keeps
      # running, a failed download stops nothing.
      oci-containers.containers = lib.mkIf config.services.changedetection-io.playwrightSupport {
        changedetection-io-playwright = {
          # Replaces the outdated nixpkgs default with the image changedetection.io recommends.
          image = lib.mkForce playwright-image;
          imageFile = pkgs.dockerTools.pullImage {
            imageName = playwright-image;
            imageDigest = playwright-image-digest;
            hash = playwright-image-hash;
          };
          environment.MAX_CONCURRENT_CHROME_PROCESSES = "10";
        };
      };
    };

    systemd.services.changedetection-io = {
      restartTriggers = cfg.secretRestartTriggers;
      # Without SALTED_PASS changedetection.io starts without a login, so refuse to start instead.
      preStart = ''
        : "''${SALTED_PASS:?is not set in ${cfg.secretEnvironmentFile}}"
      '';
    };

    # Playwright can currently leak memory. See https://github.com/dgtlmoon/changedetection.io/wiki/Playwright-content-fetcher#playwright-memory-leak
    # To mitigate this, we can limit the memory usage of the service.
    # This is a workaround until the issue is resolved upstream.
    systemd.services.changedetection-io.serviceConfig =
      lib.mkIf config.services.changedetection-io.playwrightSupport
        {
          MemoryMax = "500M"; # Limit memory usage to 500MB
          Restart = "on-failure";
          RestartSec = "10s";
        };

    services.caddy.virtualHosts."${cfg.url}" = {
      useACMEHost = homelab.baseDomain;
      extraConfig = ''
        reverse_proxy http://127.0.0.1:${toString cfg.listenPort}
      '';
    };
  };
}
