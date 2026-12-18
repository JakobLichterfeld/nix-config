{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.system.defaultFileHandlers;

  user = lib.escapeShellArg config.system.primaryUser;

  # The file type associations are per user, so duti runs as the user and not as root
  duti = ''launchctl asuser "$(id -u -- ${user})" sudo --user=${user} -- ${lib.getExe pkgs.duti}'';

  # Prints the bundle identifier of the current default application, as the last line
  currentHandler =
    fileType:
    if lib.hasPrefix "." fileType then
      "${duti} -x ${lib.escapeShellArg (lib.removePrefix "." fileType)}"
    else
      "${duti} -d ${lib.escapeShellArg fileType}";

  # macOS asks the user to confirm every change, so a file type that already has its
  # application is left alone and an activation without changes shows no dialog.
  setHandler = fileType: bundleId: ''
    if [ "$(${currentHandler fileType} 2>/dev/null | tail -n 1)" != ${lib.escapeShellArg bundleId} ]; then
      if ! ${duti} -s ${lib.escapeShellArg bundleId} ${lib.escapeShellArg fileType} all >&2; then
        printf >&2 '\e[1;31merror: could not make %s the default application for %s\e[0m\n' \
          ${lib.escapeShellArg bundleId} ${lib.escapeShellArg fileType}
      fi
    fi
  '';
in
{
  options.system.defaultFileHandlers = {
    enable = lib.mkEnableOption "declarative default applications for file types";

    handlers = lib.mkOption {
      type = lib.types.attrsOf (lib.types.strMatching "[A-Za-z0-9.-]+");
      default = { };
      example = lib.literalExpression ''
        {
          "public.json" = "com.microsoft.VSCode";
          ".toml" = "com.microsoft.VSCode";
        }
      '';
      description = ''
        The application that opens a file type by default, as shown under
        Finder > Get Info > Open with.

        The name is the file type, either a uniform type identifier such as `public.json`
        or a file extension with a leading dot such as `.toml`. The value is the bundle
        identifier of the application, which `osascript -e 'id of app "Name"'` prints.

        Only a file type that macOS knows by a uniform type identifier can be set. An
        extension without one, such as `.nix` or `.rs`, fails with error -50 on every
        activation. `duti -e <extension>` prints the identifier if there is one.

        macOS asks the user to confirm each change in a dialog. A file type that already
        has its application is not set again.

        The application has to be installed by this configuration or by hand, this module
        does not install it. A file type removed from here keeps its last application,
        macOS has no way to restore the previous one.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # postActivation, because Homebrew installs the applications before it and macOS only
    # accepts an application it already knows. The system is activated at this point, so a
    # failure is reported and does not abort.
    system.activationScripts.postActivation.text = lib.mkAfter ''
      echo >&2 "setting up the default applications for file types..."
      ${lib.concatStrings (lib.mapAttrsToList setHandler cfg.handlers)}
    '';
  };
}
