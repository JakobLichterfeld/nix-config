{ pkgs, ... }:
{
  programs.antigravity = {
    enable = true;
    # The default of the module is the old name of this package, which nixpkgs warns about
    package = pkgs.antigravity-ide;
  };

  # Only for the MCP servers: the IDE reads them from the same file as the CLI
  programs.antigravity-cli = {
    enable = true;
    package = null;

    # Antigravity writes this file itself. What Nix declares is merged into it on every switch and
    # takes precedence.
    mutableSettings = true;
  };
}
