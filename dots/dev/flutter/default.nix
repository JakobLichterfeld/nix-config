{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Where fvm keeps the SDKs
  sdks = "${config.home.homeDirectory}/fvm";
in
{
  home = {
    packages =
      [
        pkgs.fvm # Flutter Version Management: A simple CLI to manage Flutter SDK versions.
      ]
      # For the iOS and macOS builds, which only a Mac can do
      ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
        pkgs.cocoapods # or use, gem install cocoapods
      ];
    sessionVariables = {
      FVM_CACHE_PATH = sdks;
      # Do not send usage data to Google: the first is for Dart, the second for Flutter
      DASH__SUPPRESS_ANALYTICS = "true";
      FLUTTER_SUPPRESS_ANALYTICS = "true";
    };
    # The SDK that `fvm global` selects
    sessionPath = [ "${sdks}/default/bin" ];
  };

  # The start script of the Flutter SDK writes to its cache on every call, which the sandbox of Claude
  # Code denies. Only these files: the cache also holds programs that run outside of the sandbox.
  programs.claude-code.settings.sandbox.filesystem.allowWrite = [
    "${sdks}/versions/*/bin/cache/engine.realm"
    "${sdks}/versions/*/bin/cache/engine.stamp*"
    "${sdks}/versions/*/bin/cache/lockfile"
    # What the tool notes about itself
    "~/.config/flutter/tool_state"
  ];
}
