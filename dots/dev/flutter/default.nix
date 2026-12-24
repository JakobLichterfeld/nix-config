{ config, pkgs, ... }:
let
  # Where fvm keeps the SDKs
  sdks = "${config.home.homeDirectory}/fvm";
in
{
  home = {
    packages = [
      pkgs.fvm # Flutter Version Management: A simple CLI to manage Flutter SDK versions.
    ];
    sessionVariables.FVM_CACHE_PATH = sdks;
    # The SDK that `fvm global` selects
    sessionPath = [ "${sdks}/default/bin" ];
  };

  # The start script of the Flutter SDK writes to its cache on every call, which the sandbox of Claude
  # Code denies. Only these files: the cache also holds programs that run outside of the sandbox.
  programs.claude-code.settings.sandbox.filesystem.allowWrite = [
    "${sdks}/versions/*/bin/cache/engine.realm"
    "${sdks}/versions/*/bin/cache/engine.stamp*"
    "${sdks}/versions/*/bin/cache/lockfile"
    # What the tool notes about itself: it crashes when it cannot write its telemetry
    "~/.config/flutter/tool_state"
    "~/.dart-tool"
  ];
}
