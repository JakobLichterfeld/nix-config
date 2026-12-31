{
  config,
  pkgs,
  lib,
  utils,
  ...
}:
let
  cfg = config.email;
  accounts = cfg.accounts // {
    default = cfg;
  };
in
{
  options.email = import ./account-options.nix { inherit lib; } // {
    enable = lib.mkEnableOption "Email sending functionality";
    toAddress = lib.mkOption {
      description = "The 'to' address";
      type = lib.types.nonEmptyStr;
      example = "john@example.com";
    };
    relayPort = lib.mkOption {
      description = "Port on 127.0.0.1 where the mail relay takes the mails of local programs";
      type = lib.types.port;
      default = 2525;
    };
    accounts = lib.mkOption {
      description = ''
        Further accounts by name, for services that must not send from the default account, which
        the options directly below `email` describe. The mail relay uses the account whose
        `fromAddress` is the sender of the mail (`-f` of sendmail), and the default account
        without a match. `smtpUsername` is the `fromAddress` unless it is set.
      '';
      type = lib.types.attrsOf (
        lib.types.submodule (
          { config, ... }:
          {
            options = import ./account-options.nix { inherit lib; };
            config.smtpUsername = lib.mkDefault config.fromAddress;
          }
        )
      );
      default = { };
    };
  };

  config = lib.mkIf cfg.enable {

    assertions = [
      {
        assertion = !(cfg.accounts ? default);
        message = "email.accounts.default is reserved for the options directly below email.";
      }
      {
        assertion = lib.allUnique (lib.mapAttrsToList (_: account: account.fromAddress) accounts);
        message = "Two email accounts have the same fromAddress, by which the mail relay chooses the account.";
      }
    ];

    programs.msmtp = {
      enable = true;
      setSendmail = true; # Set the system sendmail to msmtp
      accounts.default = {
        host = "127.0.0.1";
        port = cfg.relayPort;
        from = cfg.fromAddress; # sender of a mail without `-f`
      };
    };

    # sendmail runs as the user of the program that sends. It only hands the mail to this relay,
    # which logs in at the mail provider, so that no sender needs access to a password. systemd
    # starts the relay for each mail, so a changed password applies to the next one.
    systemd.sockets.mail-relay = {
      description = "Takes the mails of local programs";
      wantedBy = [ "sockets.target" ];
      listenStreams = [ "127.0.0.1:${toString cfg.relayPort}" ];
      socketConfig.Accept = true;
    };
    systemd.services."mail-relay@" = {
      description = "Sends the mail of a local program through its mail provider";
      restartIfChanged = false; # a deployment does not interrupt a mail on its way
      # sendmail reports a failure to the program that sends, so no failed unit has to stay
      unitConfig.CollectMode = "inactive-or-failed";
      serviceConfig = {
        ExecStart = utils.escapeSystemdExecArgs [
          (lib.getExe' pkgs.msmtp "msmtpd")
          "--inetd"
          "--command=${lib.getExe pkgs.msmtp} -C ${config.environment.etc."mail-relay.conf".source} -f %F --"
        ];
        StandardInput = "socket";
        StandardOutput = "socket";
        StandardError = "journal";
        DynamicUser = true;
        LoadCredential = lib.mapAttrsToList (name: account: "${name}:${account.smtpPasswordPath}") accounts;
        # Below the patience of the programs that send: once they have given up and try again, the
        # first attempt must not succeed any more.
        RuntimeMaxSec = "1min";

        CapabilityBoundingSet = [ "" ];
        LockPersonality = true;
        PrivateDevices = true;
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
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX" # name resolution through nscd
        ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        SystemCallArchitectures = "native";
        SystemCallFilter = [
          "@system-service"
          "~@privileged"
        ];
        UMask = "0077";
      };
    };
    environment.etc."mail-relay.conf".text = lib.concatLines (
      lib.mapAttrsToList (name: account: ''
        account ${name}
        host ${account.smtpServer}
        port ${toString account.smtpPort}
        from ${account.fromAddress}
        user ${account.smtpUsername}
        auth on
        tls on
        passwordeval ${lib.getExe' pkgs.coreutils "cat"} "$CREDENTIALS_DIRECTORY/${name}"
      '') accounts
    );

    systemd.services.test-email = {
      enable = false;
      script = ''
        echo "It works!" | /run/wrappers/bin/sendmail -v ${cfg.toAddress}
      '';
      wantedBy = [ "multi-user.target" ];
    };
  };

}
