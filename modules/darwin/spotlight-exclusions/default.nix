{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.system.spotlightExclusions;

  spotlight-exclude = pkgs.callPackage ./package { };

  # `sync` makes the list exactly the declared one, `add` never removes an entry
  command = if cfg.mutable then "add" else "sync";

  user = lib.escapeShellArg config.system.primaryUser;
in
{
  options.system.spotlightExclusions = {
    enable = lib.mkEnableOption "declarative management of the Spotlight Search Privacy list";

    directories = lib.mkOption {
      type = lib.types.listOf (
        lib.types.pathWith {
          inStore = false;
          absolute = true;
        }
      );
      default = [ ];
      example = lib.literalExpression ''[ "/Users/alice/Projects" ]'';
      description = ''
        Directories that Spotlight must not index, the list shown under
        System Settings > Spotlight > Search Privacy.

        macOS cannot exclude a path that does not exist. Such a directory is skipped and
        reported, and the next activation after it has been created excludes it.

        Spotlight, Finder search and `mdfind` find nothing in an excluded directory.
      '';
    };

    mutable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether entries made outside of this configuration, in System Settings, are kept.

        If off, the list is exactly `directories`: every activation removes all other entries.
        The list is also a privacy setting, so a directory excluded by hand is indexed again
        after the next activation unless it is declared here too.

        If on, an activation only adds the missing directories and never removes an entry.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # First step of the activation (preActivation, before every other module's part), so a
    # failure stops it before anything else has changed instead of leaving the system
    # half-activated.
    system.activationScripts.preActivation.text = lib.mkBefore ''
      echo >&2 "setting up the Spotlight Search Privacy list..."
      # The list needs no privileges, so this runs as the user and not as root
      if ! launchctl asuser "$(id -u -- ${user})" sudo --user=${user} -- \
        ${lib.getExe spotlight-exclude} ${command} ${lib.escapeShellArgs cfg.directories} >&2; then
        printf >&2 '\e[1;31merror: could not set the Spotlight Search Privacy list, aborting the activation before any other change\e[0m\n'
        printf >&2 'To activate without it, set system.spotlightExclusions.enable = false.\n'
        exit 1
      fi
    '';
  };
}
