{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.claude-code;

  # PreToolUse hook that checks the tool calls of Claude Code against the policy described in the
  # header of ../agent-hooks/policy/policy.sh. A system the flake has no apps for is an evaluation
  # error here: without their names the hook would silently stop denying them.
  policyHook = pkgs.callPackage ../agent-hooks/policy {
    flakeApps = inputs.self.apps.${pkgs.stdenv.hostPlatform.system};
  };

  autoModeEnvironment = import ./auto-mode/environment.nix;

  gitCrypt = import ../../../lib/git-crypt.nix { inherit lib; };
in
{
  # Only what Nix declares is in effect: a file that Home-Manager manages below the configuration
  # directory of Claude Code replaces what is already there, instead of keeping it as a backup copy.
  # Set for every such file at once, by extending the entries of home.file.
  options.home.file = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule (
        { name, ... }:
        {
          config.force = lib.mkIf (cfg.enable && lib.hasPrefix "${cfg.configDir}/" name) true;
        }
      )
    );
  };

  config = {
    programs.claude-code = {
      enable = true;

      # settings.json is a link into the Nix store, which Claude Code cannot write: a setting changed
      # in a session (/config, /model, a plugin switched on or off) lasts until that session ends.
      mutableSettings = false;

      # Instructions for every project, linked as ~/.claude/CLAUDE.md. The file is not named
      # CLAUDE.md here: Claude Code would load it a second time, as instructions of this repository.
      context = ./context.md;

      settings = {
        model = "opus[1m]";
        effortLevel = "high";
        modelSettings = {
          "claude-opus-5-6" = {
            effortLevel = "xhigh";
            autoCompactWindow = 800000;
          };
          "claude-sonnet-5-6".autoCompactWindow = 800000;
          "claude-opus-5-5" = {
            effortLevel = "xhigh";
            autoCompactWindow = 800000;
          };
          "claude-fable-5-2".autoCompactWindow = 800000;
          "claude-sonnet-5-5".autoCompactWindow = 800000;
          "claude-haiku-5-5".autoCompactWindow = 800000;
          "claude-fable-5-1".autoCompactWindow = 800000;
          "claude-sonnet-5".autoCompactWindow = 800000;
          "claude-opus-5".autoCompactWindow = 800000;
          "claude-fable-5".autoCompactWindow = 800000;
          "claude-opus-4-8".autoCompactWindow = 800000;
          "claude-opus-4-7".autoCompactWindow = 800000;
        };
        switchModelsOnFlag = false;

        outputStyle = "Concise";
        theme = "dark";
        agentPushNotifEnabled = true;

        enabledPlugins."figma@claude-plugins-official" = true;
        extraKnownMarketplaces = { };

        includeCoAuthoredBy = false;

        permissions = {
          allow = [
            "Bash(dart analyze:*)"
            "Bash(dart test:*)"
            "Bash(flutter test:*)"
            "Bash(dart run build_runner build:*)"
          ];
          ask = [ "Edit(~/.claude/**)" ];
          # Evaluating this flake copies the repository into the Nix store, readable for everyone and
          # with the git-crypt files decrypted. Their exact paths, because a rule for any depth would
          # also deny files of that name in the sources of nixpkgs and Home-Manager.
          deny = map (file: "Read(//nix/store/*-source${file})") gitCrypt.files;
        };

        hooks.PreToolUse = [
          {
            # The shell tools, and the file tools whose path is checked against git-crypt
            matcher = "Bash|Monitor|mcp__terminal__run_in_terminal|Read|Edit|Write|NotebookEdit|Grep";
            hooks = [
              {
                type = "command";
                # Called from the Nix store, so the agent it restricts cannot edit it: a change has
                # to go through this repository and a switch.
                command = lib.getExe policyHook;
                # Claude Code lets a call pass when its hook fails. The hook blocks on its own when
                # the policy fails (../agent-hooks/fail-closed-wrapper.sh); onFailure covers the hook
                # itself: one that cannot be started, gets killed, or runs into the timeout below.
                onFailure = "block";
                # Longer than the hook gives its policy, so that the hook reports the reason itself
                timeout = policyHook.seconds + 10;
                statusMessage = "Checking tool call against policy";
              }
            ];
          }
        ];

        # Shell commands run in the sandbox of the operating system. It is what makes the Read and
        # Edit deny rules of a project hold for them: outside of it they only match a command that
        # names the file literally, so `cat <glob>` or a script reads a denied file all the same.
        sandbox = {
          enabled = true;
          # Without this, Claude Code runs every command outside the sandbox, and says nothing,
          # where the sandbox cannot be started. With it, Claude Code does not start there.
          failIfUnavailable = true;
          # Without this, Claude runs a command outside the sandbox again when it fails inside
          allowUnsandboxedCommands = false;
          # Evaluating a flake reads every file of it, the denied ones included, so these
          # subcommands cannot run in the sandbox. The price: nix itself can read a denied file.
          # They run outside of it next to nothing but `cd` and other excluded commands: a pipe, a
          # redirect to a file or any other program keeps the whole command in the sandbox.
          # `nix run` and `nix shell` stay inside: they would run any program outside of it.
          excludedCommands = [
            "nix eval:*"
            "nix build:*"
            "nix flake:*"
          ];
          network = {
            # nix talks to its daemon through this socket: without it every nix command fails
            allowUnixSockets = [ "/nix/var/nix/daemon-socket/socket" ];
            # Tests open local ports and connect to a local database. The price: every command in the
            # sandbox reaches every service on this machine, and a server that it starts may listen
            # on the network too.
            allowLocalBinding = true;
          };
          filesystem.allowWrite = [
            # The Trash, where `trash` moves a file: the policy hook denies rm
            (if pkgs.stdenv.hostPlatform.isDarwin then "~/.Trash" else "~/.local/share/Trash")
            # The caches of nix: without them the subcommands that stay in the sandbox fail as
            # soon as they fetch a flake, `nix run` and `nix shell` among them
            "~/.cache/nix"
          ];
        };

        autoMode = {
          allow = [
            "$defaults"
            "Trash: Moving files to the Trash with the trash command is routine: they stay recoverable."
          ];
          soft_deny = [
            "$defaults"
            # Written out like the built-in rules. The read-only subcommands are those that the
            # policy hook lets pass (../agent-hooks/policy/policy.sh) and that ./context.md names.
            "Git Mutation: Any git command other than the read-only subcommands status, log, diff, show, blame, rev-parse, ls-files and grep is not routine: the user makes every change to a repository themselves."
            # The harmless lanes are those that the header of the policy hook names
            "Fastlane Release: Any fastlane command other than lanes that only test, scan or take screenshots is not routine: it can commit, tag, push, upload to a store or submit for review, and the user does that themselves."
          ];
          environment = autoModeEnvironment.lines;
        };
      };
    };

    assertions = lib.mkIf cfg.enable [
      {
        assertion = lib.versionAtLeast cfg.package.version "2.1.295";
        message = ''
          dots/dev/claude: Claude Code ${cfg.package.version} does not know the onFailure field of a hook
          (2.1.295 or later), so a call would pass unchecked when the policy hook fails.
        '';
      }
    ];

    # Not referenced by any setting, so it is made part of the generation here: a switch fails when
    # the declared autoMode.environment no longer fits the Claude Code that gets installed.
    home.extraDependencies = lib.mkIf cfg.enable [
      (pkgs.callPackage ./auto-mode/environment-check {
        claude-code = cfg.package;
        environment = autoModeEnvironment;
      })
    ];
  };
}
