# Helpers shared by the homelab modules, available to each of them as the module argument
# homelabLib.
{ lib, ... }:
{
  _module.args.homelabLib = {
    # Option of a module that hands secret files to units which read them only at start.
    #
    # A secret decrypted at runtime keeps its path when its content changes, so the unit stays
    # the same and a switch leaves it running with the old secret. Only the caller knows what
    # follows the content, e.g. the encrypted source of the secret, and passes it in here. The
    # module adds the values to the restartTriggers of every unit that reads one of its secrets.
    mkSecretRestartTriggersOption = lib.mkOption {
      type = lib.types.listOf lib.types.unspecified;
      default = [ ];
      description = ''
        Values that change whenever the content of one of this module's secret files changes,
        e.g. the encrypted source of a secret. Units that read a secret only at start restart
        on a switch when one of them changes. Needed for a secret file that keeps its path
        across content changes, as a file decrypted at runtime does.
      '';
      example = lib.literalExpression "[ ./secrets/service-env.enc ]";
    };

    blackbox = import ./blackbox.nix { inherit lib; };

    mkBlackboxTargetsOption = args: import ./options/blackboxTargets.nix ({ inherit lib; } // args);

    mkAdditionalPathsToBackupOption =
      args: import ./options/backupAdditionalPathsToBackup.nix ({ inherit lib; } // args);
  };
}
