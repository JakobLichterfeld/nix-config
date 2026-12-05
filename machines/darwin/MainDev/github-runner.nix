{
  config,
  lib,
  pkgs,
  machinesSensitiveVars,
  ...
}:
let
  # The runner is named after the machine (networking.hostName, also upstream's default runner name); its URL and token
  # path come from its own options below; everything else derives from them
  cfg = config.services.github-runners.${config.networking.hostName};
  # REST scope of the registration-token endpoint: "repos/<owner>/<repo>" for a repo URL, "orgs/<org>" for an org URL;
  # only valid for the URL forms the assertion below admits
  apiScope =
    let
      path = lib.removeSuffix "/" (lib.removePrefix "https://github.com/" cfg.url);
    in
    if lib.hasInfix "/" path then "repos/${path}" else "orgs/${path}";
  stateDir = "/var/lib/github-runners/${cfg.name}"; # same derivation as nix-darwin's github-runner module (mkStateDir)
  runnersDir = dirOf stateDir; # holds the module's state dir and its default work dir (_work/<name>, mkWorkDir); also the runner user's home
  logsDir = "/var/log/github-runners"; # holds the module's log dir (<name>, mkLogDir) and the registration-token daemon's log
  registrationTokenDir = dirOf cfg.tokenFile;
  registrationTokenLog = "${logsDir}/${cfg.name}-registration-token.log";
  patFile = config.age.secrets.githubRunnerPat.path;
  # Shell functions for the two root scripts below, which both work inside directories that root alone must control.
  # githubRunnerLockDir makes root the only one who can change a directory's entries: owner and mode, and the ACL too,
  # because a former owner could have granted itself write access through one. It has to run before an entry of that
  # directory is checked or used, so nothing can be swapped in between.
  rootDirGuards = ''
    githubRunnerRefuseSymlink() {
      if [[ -L "$1" ]]; then
        echo "refusing to continue: $1 is a symlink, and root would follow it" >&2
        exit 1
      fi
    }

    githubRunnerLockDir() {
      githubRunnerRefuseSymlink "$1"
      if [[ -d "$1" ]]; then # absent before the first activation; the module then creates it as root
        /usr/sbin/chown root:wheel "$1"
        /bin/chmod -N "$1"
        /bin/chmod go-w "$1"
      fi
    }
  '';
in
{
  # apiScope only maps these two URL forms to an API endpoint; any other form (http://, www., a GitHub Enterprise Server
  # host, an enterprise account on github.com itself (/enterprises/<slug>, shaped like <owner>/<repo>), extra path
  # segments, .git) would make the token daemon retry a 404 every 30 s, visible only in its log
  assertions = [
    {
      assertion =
        builtins.match "https://github\\.com/[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)?/?" cfg.url != null
        && !lib.hasSuffix ".git" (lib.removeSuffix "/" cfg.url)
        && !lib.hasPrefix "https://github.com/enterprises/" cfg.url;
      message = "The GitHub runner url must be https://github.com/<org> or https://github.com/<owner>/<repo>, because the registration-token daemon derives its API endpoint from it.";
    }
  ];

  # GitHub Actions self-hosted runner, runs as the nix-darwin managed `_github-runner` user
  services.github-runners.${config.networking.hostName} = {
    enable = true;
    url = machinesSensitiveVars.MainDev.githubRunnerUrl; # org URL for an org-wide runner, repo URL for a repo runner
    tokenFile = "/run/github-runner-${cfg.name}/registration-token"; # minted by the daemon below; /run is cleared on boot, so no token outlives a reboot; the module's WatchPaths starts the runner when this file changes while it is not running, e.g. between failed registration attempts, but never restarts a running one
    replace = true; # registration only runs while the state dir has no .runner file; after losing it, the runner name still exists on GitHub and an unattended registration without --replace fails
    extraPackages = [
      pkgs.yq-go # subosito/flutter-action reads flutter-version-file with `yq eval` (mikefarah syntax); macOS ships no yq
      pkgs.gnupg # codecov/codecov-action verifies its CLI download with gpg; macOS ships no gpg
      pkgs.treefmt
      pkgs.shellcheck
      pkgs.shfmt
      pkgs.prettier
      pkgs.clang-tools # clang-format
      pkgs.ruff
    ];
    # Workaround: nix-darwin's github-runner service.nix sets `KeepAlive = { Crashed = false; } // mkIf cfg.ephemeral { … }`;
    # `//` copies mkIf's `_type`/`condition` into the attrset, so with ephemeral = false the whole KeepAlive is discarded
    # and launchd never restarts the runner. This restores the value upstream intends; drop it once upstream is fixed.
    serviceOverrides.KeepAlive.Crashed = false;
  };

  # The module's PATH holds only Nix packages, but a runner labeled macOS must provide the macOS base system the actions
  # expect (jq, curl, unzip, awk, sed, grep, shasum, arch, sysctl, xcrun, …). mkAfter keeps the Nix tools first
  # (bash 5 over /bin/bash 3.2, GNU tar over bsdtar). The module names this daemon after the attribute and its paths
  # after cfg.name; both coincide because name keeps its default, the attribute.
  launchd.daemons."github-runner-${cfg.name}".path = lib.mkAfter [
    "/usr/bin"
    "/bin"
    "/usr/sbin"
    "/sbin"
  ];

  # Root works on entries of directories the runner user must not control: on every activation the module prepares the
  # runner's state, work and log dir (mkdir -p, then a chown that follows symlinks), and launchd opens the
  # registration-token daemon's log as root. If the runner user owns one of the parent directories, a job can swap such
  # an entry for a symlink, and root then hands the symlink's target to the runner user or writes through it: job → root.
  # Root creates all of these directories, but nothing keeps them that way; ${runnersDir} is also the runner user's home,
  # where one manual chown is enough. So this enforces it before the module's part of the activation runs (preActivation
  # precedes the launchd section) and refuses to activate over a symlink that is already planted.
  # Not covered on purpose: the runner daemon's own logs (launchd-stdout.log, launchd-stderr.log) in the runner-owned
  # log dir. launchd opens a job's log paths with the rights of its UserName, so a symlink there gains the runner user
  # nothing. Verified: a daemon running as nobody with its log in a root-only directory fails with "Unable to open
  # stdout path … Permission denied".
  system.activationScripts.preActivation.text = ''
    ${rootDirGuards}
    githubRunnerLockDir ${lib.escapeShellArg runnersDir}
    githubRunnerLockDir ${lib.escapeShellArg "${runnersDir}/_work"}
    githubRunnerLockDir ${lib.escapeShellArg logsDir}

    githubRunnerRefuseSymlink ${lib.escapeShellArg stateDir}
    githubRunnerRefuseSymlink ${lib.escapeShellArg "${runnersDir}/_work/${cfg.name}"}
    githubRunnerRefuseSymlink ${lib.escapeShellArg "${logsDir}/${cfg.name}"}
    githubRunnerRefuseSymlink ${lib.escapeShellArg registrationTokenLog}
  '';

  # Mints the runner's registration token (valid for 1 hour) as root from the root-only PAT, so no long-lived
  # credential is readable by jobs, which run as the runner user. Runs at load (boot, or an activation that changes its plist) and every 50 minutes:
  # unregistered → a fresh token before the previous one expires, registered → the leftover token is removed.
  # To re-register: delete .runner in the runner's state dir, kickstart this daemon (or wait for its next run), then
  # restart the runner daemon with `launchctl kickstart -k`: the runner checks .runner only when it starts, and WatchPaths
  # never restarts a running job. A runner removed on GitHub exits by itself, so there launchd's restart suffices.
  # Token dir and log sit in directories that root alone controls, which is enforced, not assumed: this daemon locks the
  # token dir on every run, the activation guard above locks the log's directory. So the runner user cannot plant
  # symlinks that root then writes through.
  launchd.daemons."github-runner-${cfg.name}-registration-token" = {
    path = [
      pkgs.coreutils
      pkgs.curl
      pkgs.jq
    ];
    script = ''
      set -euo pipefail

      ${rootDirGuards}
      if [[ -f ${lib.escapeShellArg "${stateDir}/.runner"} ]]; then
        # registered: the runner authenticates with its own credentials, so the token goes at the latest one interval after registration
        rm -f ${lib.escapeShellArg cfg.tokenFile}
        exit 0
      fi

      if [[ ! -s ${lib.escapeShellArg patFile} ]]; then
        echo ${lib.escapeShellArg "${patFile} not decrypted yet"} >&2
        exit 1
      fi

      # the PAT goes in as a header on stdin, never as an argument: process arguments are visible to every user, jobs included
      token=$(curl --fail --silent --show-error --request POST \
        --header @- \
        --header "Accept: application/vnd.github+json" \
        --header "X-GitHub-Api-Version: 2022-11-28" \
        ${lib.escapeShellArg "https://api.github.com/${apiScope}/actions/runners/registration-token"} \
        <<< "Authorization: Bearer $(< ${lib.escapeShellArg patFile})" \
        | jq --exit-status --raw-output .token)

      mkdir -p -m 755 ${lib.escapeShellArg registrationTokenDir}
      githubRunnerLockDir ${lib.escapeShellArg registrationTokenDir} # mkdir -p takes an existing directory as it is
      tmp=$(mktemp ${lib.escapeShellArg "${registrationTokenDir}/.registration-token.XXXXXX"})
      printf '%s' "$token" > "$tmp"
      chown ${lib.escapeShellArg "${config.users.users._github-runner.name}:${config.users.groups._github-runner.name}"} "$tmp"
      chmod 0400 "$tmp"
      mv "$tmp" ${lib.escapeShellArg cfg.tokenFile}
    '';
    serviceConfig = {
      RunAtLoad = true;
      StartInterval = 3000; # 50 minutes, below the token's 1 hour validity
      KeepAlive.SuccessfulExit = false; # retry failures, e.g. at boot before agenix has decrypted the PAT or the network is up
      ThrottleInterval = 30;
      StandardErrorPath = registrationTokenLog;
    };
  };
}
