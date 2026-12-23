{ config, lib, ... }:
let
  cfg = config.services.syncthing-node;
  user = config.system.primaryUser;
in
{
  options.services.syncthing-node = {
    enable = lib.mkEnableOption "Syncthing for the primary user";

    guiPasswordFile = lib.mkOption {
      type = lib.types.path;
      description = ''
        Path to file containing the plaintext password for Syncthing's GUI. Expected content:

            <password>

        The primary user has to be able to read the file, and is also the username for the login.
        A changed password takes effect at the next login to macOS.
      '';
      example = "/run/secrets/syncthing-gui-password";
    };
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${user} =
      { config, lib, ... }:
      {
        services.syncthing = {
          enable = true;

          # Devices and folders are managed in the GUI. With the default of true, the module can delete
          # those that are not declared here
          overrideDevices = false;
          overrideFolders = false;

          # Without credentials, every local user could change in the GUI what is synced, and so read and
          # write the files of this user
          guiCredentials = {
            username = user;
            passwordFile = cfg.guiPasswordFile;
          };
        };

        # This agent sets the credentials at login. It fails when the password file does not exist yet,
        # and launchd would not start it again before the next login
        launchd.agents.syncthing-init.config.KeepAlive.SuccessfulExit = false;

        # Both agents of the module log to this folder, which the module does not create. Whether launchd
        # does is not documented, and an agent whose log cannot be opened does not start
        home.activation.createSyncthingLogDir =
          lib.hm.dag.entryBetween [ "setupLaunchAgents" ] [ "writeBoundary" ]
            ''
              run mkdir -p $VERBOSE_ARG "${config.home.homeDirectory}/Library/Logs/Syncthing"
            '';
      };
  };
}
