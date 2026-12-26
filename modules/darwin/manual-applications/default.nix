{
  config,
  lib,
  ...
}:

let
  cfg = config.system.manualApplications;

  reportIfMissing = name: application: ''
    if [ ! -e ${lib.escapeShellArg application.path} ]; then
      printf >&2 '⚠️  Please download and install %s from: %s\n' \
        ${lib.escapeShellArg name} ${lib.escapeShellArg application.source}
      applicationMissing=true
    fi
  '';
in
{
  options.system.manualApplications = lib.mkOption {
    type = lib.types.attrsOf (
      lib.types.submodule (
        { name, ... }:
        {
          options = {
            path = lib.mkOption {
              type = lib.types.pathWith {
                inStore = false;
                absolute = true;
              };
              default = "/Applications/${name}.app";
              defaultText = lib.literalExpression ''"/Applications/''${name}.app"'';
              description = "The path that exists once the application is installed.";
            };

            source = lib.mkOption {
              type = lib.types.str;
              example = "https://example.com/download";
              description = "Where to get the application, shown as long as it is missing.";
            };
          };
        }
      )
    );
    default = { };
    example = lib.literalExpression ''
      {
        "Example Editor".source = "https://example.com/download";
        "Example Suite" = {
          path = "/Applications/Example Writer.app";
          source = "https://example.com/suite";
        };
      }
    '';
    description = ''
      Applications that this configuration expects but does not install, so they have to be
      installed by hand. The name is the one shown in the message.

      Every activation reports the ones that are missing, or that none is missing.
    '';
  };

  config = lib.mkIf (cfg != { }) {
    # A missing application is only reported, so it never aborts an activation
    system.activationScripts.postActivation.text = lib.mkAfter ''
      echo >&2 "🔍 Checking the applications that have to be installed by hand..."
      applicationMissing=false
      ${lib.concatStrings (lib.mapAttrsToList reportIfMissing cfg)}
      if [ "$applicationMissing" = false ]; then
        echo >&2 "No application is missing"
      fi
    '';
  };
}
