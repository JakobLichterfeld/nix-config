{
  programs.codex = {
    enable = true;

    # Codex writes config.toml itself, for example which projects are trusted. What Nix declares is
    # merged into the file on every switch and takes precedence.
    mutableSettings = true;
  };
}
