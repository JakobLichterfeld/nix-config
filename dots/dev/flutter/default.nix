# Each project selects its Flutter version with fvm. Projects with a dev shell bring their own fvm, which comes first
{ pkgs, ... }:
{
  home = {
    packages = [
      pkgs.fvm # Flutter Version Management: A simple CLI to manage Flutter SDK versions.
    ];
    sessionVariables = {
      # Do not send usage data to Google: the first is for Dart, the second for Flutter
      DASH__SUPPRESS_ANALYTICS = "true";
      FLUTTER_SUPPRESS_ANALYTICS = "true";
    };
  };

  # The start script of the Flutter SDK writes to its cache on every call, which the sandbox of Claude
  # Code denies. Only these files: the cache also holds programs that run outside of the sandbox.
  programs.claude-code.settings.sandbox.filesystem.allowWrite = [
    "~/fvm/versions/*/bin/cache/engine.realm"
    "~/fvm/versions/*/bin/cache/engine.stamp*"
    "~/fvm/versions/*/bin/cache/lockfile"
    # What the tool notes about itself
    "~/.config/flutter/tool_state"
  ];
}
