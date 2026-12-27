{
  description = "Configuration for MacOS and NixOS";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";
    nixpkgs-darwin-unstable.url = "github:nixos/nixpkgs/nixpkgs-unstable";
    nix-darwin-unstable = {
      url = "github:LnL7/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs-darwin-unstable";
    };
    nix-homebrew = {
      url = "github:zhaofengli-wip/nix-homebrew";
      inputs.brew-src.follows = "brew-src";
    };
    # Track brew itself alongside homebrew-core, whose formulae are written against brew main
    brew-src = {
      url = "github:Homebrew/brew/main";
      flake = false;
    };

    # Declarative tap management
    homebrew-core = {
      url = "github:homebrew/homebrew-core";
      flake = false;
    };
    homebrew-cask = {
      url = "github:homebrew/homebrew-cask";
      flake = false;
    };
    # Spotube
    homebrew-spotube = {
      url = "github:KRTirtho/homebrew-apps";
      flake = false;
    };
    # sshfs-mac
    homebrew-fuse = {
      url = "github:gromgit/homebrew-fuse";
      flake = false;
    };
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      # url = "https://github.com/nix-community/home-manager/archive/release-26.11.tar.gz"; # if the above gets timeouts
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager-darwin-unstable = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs-darwin-unstable";
    };
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    deploy-rs.url = "github:serokell/deploy-rs";

    nixos-wsl = {
      url = "github:nix-community/NixOS-WSL/main";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    teslamate = {
      url = "github:teslamate-org/teslamate?rev=737f00cf14c54318d311f47ef0c7540a34297819"; # v4.6.0 with mqtt.user option (https://github.com/teslamate-org/teslamate/pull/6130) merged and with Erlang distribution on loopback only (https://github.com/teslamate-org/teslamate/pull/6137)
      inputs.nixpkgs.follows = "nixpkgs";
    };

    teslamate-telegram-bot = {
      url = "github:JakobLichterfeld/TeslaMate-Telegram-Bot?rev=f442950101c04ac0fca19ebc98ded3639798f18d"; # v1.1.2
      inputs.nixpkgs.follows = "nixpkgs";
    };

    spotblock = {
      url = "github:vincentkenny01/spotblock";
      flake = false;
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-unstable,
      nixpkgs-darwin-unstable,
      nix-homebrew,
      homebrew-core,
      homebrew-cask,
      homebrew-spotube,
      homebrew-fuse,
      nix-darwin-unstable,
      home-manager,
      home-manager-darwin-unstable,
      agenix,
      nix-index-database,
      deploy-rs,
      nixos-wsl,
      ...
    }@inputs:
    let
      machinesSensitiveVars = builtins.fromJSON (builtins.readFile "${self}/machinesSensitiveVars.json");

      manualSensitiveDarwin = import ./machines/darwin/manualSensitive.nix;
      manualSensitiveDarwinMainDev = import ./machines/darwin/MainDev/manualSensitive.nix;

      deployRsOverlay = final: prev: {
        # Built from source, as no binary cache has it: deploy-rs 1.0.0 from nixpkgs lacks the fix for
        # auto rollbacks that get cut off (https://github.com/serokell/deploy-rs/issues/411).
        deploy-rs =
          prev.lib.warnIf (prev.lib.versionOlder "1.0.0" prev.deploy-rs.version)
            "nixpkgs now has deploy-rs ${prev.deploy-rs.version}: use it instead of the flake input, see flake.nix"
            (
              inputs.deploy-rs.packages.${prev.stdenv.hostPlatform.system}.deploy-rs.overrideAttrs (old: {
                # Nix also passes `--store` on to the local Nix daemon, which rejects it with a warning
                # on every deploy. The environment variable sets the same store without being passed on.
                postPatch =
                  (old.postPatch or "")
                  + ''
                    substituteInPlace src/push.rs --replace-fail \
                      $'.arg("--store")\n            .arg(&store_address)' \
                      '.env("NIX_REMOTE", &store_address)'
                  '';
              })
            );
      };
    in
    {
      darwinConfigurations."MainDev" = inputs.nix-darwin-unstable.lib.darwinSystem {
        system = "aarch64-darwin";
        specialArgs = {
          inherit inputs;
          inherit self;
          inherit machinesSensitiveVars;
        };
        modules = [
          {
            nixpkgs.overlays = [
              deployRsOverlay
              (final: prev: {
                memmon = prev.callPackage ./pkgs/memmon { };
              })
            ];
          }

          # Base
          inputs.agenix.darwinModules.default
          nix-homebrew.darwinModules.nix-homebrew

          # Imports
          ./machines/darwin
          ./machines/darwin/MainDev
          manualSensitiveDarwin
          manualSensitiveDarwinMainDev

          # Users
          inputs.home-manager-darwin-unstable.darwinModules.home-manager
          ./modules/home-manager.nix
          { home-manager.users.jakob.imports = [ ./users/jakob/home.nix ]; }
          ./dots/dev
        ];
      };

      deploy.nodes = {
        MainServer = {
          hostname = machinesSensitiveVars.MainServer.ipAddress;
          sshUser = machinesSensitiveVars.MainServer.sshUsername; # The user on the remote machine to log in as via SSH.
          profiles.system = {
            user = machinesSensitiveVars.MainServer.adminUsername; # The user on the remote machine to deploy the configuration as.
            sshOpts = [
              "-p"
              (builtins.toString machinesSensitiveVars.MainServer.sshPort)
            ];
            remoteBuild = true;
            interactiveSudo = false;
            autoRollback = true;
            magicRollback = true;
            confirmTimeout = 60;
            # Container images are loaded inside the activation. This must stay above
            # the containers' TimeoutStartSec: when the window closes first, deploy-rs
            # reports a failure and a rollback, while the activation keeps running on
            # the server and rolls back later on its own.
            activationTimeout = 1500;
            path = deploy-rs.lib.x86_64-linux.activate.nixos self.nixosConfigurations.MainServer;
          };
        };
      };

      nixosConfigurations =
        let
          system = "x86_64-linux";
        in
        {
          MainServer = nixpkgs.lib.nixosSystem {
            inherit system;
            specialArgs = {
              inherit inputs;
              inherit self;
              inherit machinesSensitiveVars;
              pkgsUnstable = import inputs.nixpkgs-unstable {
                inherit system;
              };
            };
            modules = [
              ./homelab

              ./machines/nixos/_common
              ./machines/nixos/MainServer

              ./modules/zfs-root

              ./modules/deadman-ping
              ./modules/dns-updater
              ./modules/email
              ./modules/mover
              ./modules/nvme-thermal-management
              ./modules/tailscale
              ./modules/tailscale-policy

              agenix.nixosModules.default

              ./users
              ./users/jakob
              ./users/christine
              home-manager.nixosModules.home-manager
              ./modules/home-manager.nix
              { home-manager.users.jakob.imports = [ ./users/jakob/home.nix ]; }
            ];
          };

          WslEnvDataIndexer = nixpkgs.lib.nixosSystem {
            # build tarball via the app: `nix run .#buildWslTarballForWslEnvDataIndexer`
            inherit system;
            specialArgs = {
              inherit inputs;
              inherit self;
              inherit machinesSensitiveVars;
              pkgsUnstable = import inputs.nixpkgs-unstable {
                inherit system;
              };
            };
            modules = [
              nixos-wsl.nixosModules.default

              ./machines/nixos/_common
              ./machines/nixos/WslEnvDataIndexer

              ./modules/data-indexer
              ./modules/deadman-ping

              agenix.nixosModules.default
            ];
          };
        };

      # Applications for managing this Nix configuration.
      apps = nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-darwin" ] (
        system:
        let
          pkgs = import nixpkgs {
            inherit system;
            overlays = [ deployRsOverlay ];
          };
          sudo-keep-alive-wrapper = pkgs.writeShellApplication {
            name = "sudo-keep-alive-wrapper";
            runtimeInputs = [ pkgs.bash ];
            text = ''
              #!/usr/bin/env bash
              set -e
              if [ "$#" -eq 0 ]; then
                echo "Usage: $0 <command-to-run-with-sudo>" >&2
                exit 1
              fi
              echo "Keeping sudo session alive for the duration of the command..."
              sudo -v
              # 240 minutes instead of unlimited, so a leftover file cannot keep sudo logins valid forever
              sudo sh -c 'echo "Defaults timestamp_timeout=240" > /etc/sudoers.d/sudo-keepalive-temp'
              # run commands in this terminal instead of an own pseudo-terminal, so the sudo login from above is also valid for nested sudo calls
              sudo sh -c 'echo "Defaults !use_pty" >> /etc/sudoers.d/sudo-keepalive-temp'
              trap 'sudo rm -f /etc/sudoers.d/sudo-keepalive-temp' EXIT
              sudo "$@"
              trap - EXIT
              sudo rm -f /etc/sudoers.d/sudo-keepalive-temp
            '';
          };
        in
        {
          # Update dependencies
          # Updates flake.lock, verifies that every machine still evaluates and that this machine and
          # MainServer still build, then commits and pushes it. Switches nothing.
          # Run with: `nix run .#updateDependencies`
          updateDependencies =
            let
              app = pkgs.writeShellApplication {
                name = "update-dependencies";
                text = ''
                  ${builtins.readFile ./apps/lib.sh}
                  ${builtins.readFile ./apps/update-dependencies.sh}
                '';
              };
            in
            {
              type = "app";
              program = "${app}/bin/update-dependencies";
              meta.description = "Update flake.lock, verify it for all machines, commit it and push it. Switches nothing.";
            };

          # Switch and deploy
          # Rolls out the published configuration: switches this machine, then deploys MainServer.
          # Run with: `nix run .#switchAndDeploy`
          switchAndDeploy =
            let
              app = pkgs.writeShellApplication {
                name = "switch-and-deploy";
                text = ''
                  export SUDO_WRAPPER="${sudo-keep-alive-wrapper}/bin/sudo-keep-alive-wrapper"
                  ${builtins.readFile ./apps/lib.sh}
                  ${builtins.readFile ./apps/switch-and-deploy.sh}
                '';
              };
            in
            {
              type = "app";
              program = "${app}/bin/switch-and-deploy";
              meta.description = "Switch this machine to the published configuration, then deploy MainServer.";
            };

          # Pull and switch
          # Pull the latest configuration from git (with rebase) and switch to it.
          # Run with: `nix run .#pullAndSwitch`
          pullAndSwitch =
            let
              app = pkgs.writeShellApplication {
                name = "pull-and-switch";
                text = ''
                  export SUDO_WRAPPER="${sudo-keep-alive-wrapper}/bin/sudo-keep-alive-wrapper"
                  ${builtins.readFile ./apps/lib.sh}
                  ${builtins.readFile ./apps/pull-and-switch.sh}
                '';
              };
            in
            {
              type = "app";
              program = "${app}/bin/pull-and-switch";
              meta.description = "Pull the latest configuration from git (with rebase) and switch to it.";
            };

          # Deploy MainServer
          # Deploys the MainServer configuration remotely using deploy-rs.
          # Run with: `nix run .#deployMainServer`
          deployMainServer =
            let
              app = pkgs.writeShellApplication {
                name = "deploy-main-server";
                runtimeInputs = [ pkgs.deploy-rs ];
                text = ''
                  deploy "${self}#MainServer" "$@"
                '';
              };
            in
            {
              type = "app";
              program = "${app}/bin/deploy-main-server";
              meta.description = "Deploy the MainServer configuration remotely using deploy-rs.";
            };
        }
        # The tarball builder is a x86_64-linux derivation and has to run on that platform,
        # so the app is only exposed there.
        // nixpkgs.lib.optionalAttrs (system == "x86_64-linux") {

          # Build WSL tarball
          # Builds the WSL tarball for NixOS-WSL machine named WslEnvDataIndexer.
          # Run on a x86_64-linux machine with: `nix run .#buildWslTarballForWslEnvDataIndexer`
          buildWslTarballForWslEnvDataIndexer =
            let
              app = pkgs.writeShellApplication {
                name = "build-wsl-tarball-for-WslEnvDataIndexer";
                text = ''
                  # Set a high limit for open files for this script's execution
                  ulimit -n 1048576

                  extra_files=$(mktemp -d)
                  # Ensure temp files are cleaned up on exit
                  trap 'rm -rf "$extra_files"' EXIT

                  mkdir -p "$extra_files/persist/ssh"
                  cp "$HOME/.config/age/wsl_env_data_indexer_pq" "$extra_files/persist/ssh/age_pq"
                  cp "$HOME/.config/age/git_crypt_pq" "$extra_files/persist/ssh/git_crypt_pq"

                  # Evaluate and build as the invoking user, only the tarball builder itself needs root.
                  tarball_builder=$(nix build --no-link --print-out-paths \
                    "${self}#nixosConfigurations.WslEnvDataIndexer.config.system.build.tarballBuilder")

                  sudo "$tarball_builder/bin/nixos-wsl-tarball-builder" \
                    --extra-files "$extra_files" \
                    --chown /persist/ssh 1000:100
                '';
              };
            in
            {
              type = "app";
              program = "${app}/bin/build-wsl-tarball-for-WslEnvDataIndexer";
              meta.description = "Builds the WSL tarball for NixOS-WSL.";
            };
        }
      );

      # git-crypt check
      # Only for aarch64-darwin: it compares two lists, with the same result on every system.
      checks.aarch64-darwin.git-crypt-deny-rules =
        nixpkgs.legacyPackages.aarch64-darwin.callPackage ./checks/git-crypt-deny-rules.nix
          { };

      # deploy-rs checks
      # Only for x86_64-linux: the deploy-activate check depends on the activation path of the
      # MainServer profile, so generating it for aarch64-darwin as well would force building the
      # whole x86_64-linux closure locally on every deploy, defeating `remoteBuild = true`.
      checks.x86_64-linux = deploy-rs.lib.x86_64-linux.deployChecks self.deploy;
    };
}
