{ pkgs, ... }:
{
  home.packages = [ pkgs.beamPackages.elixir_1_20 ];

  # mix locks parallel runs of a project through a local port, which the sandbox of Claude Code
  # denies. The price: nothing keeps mix from compiling a project twice at the same time there.
  programs.claude-code.settings.env.MIX_OS_CONCURRENCY_LOCK = "0";
}
