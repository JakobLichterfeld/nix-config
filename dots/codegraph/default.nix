{ lib, pkgs, ... }:
let
  codegraph = pkgs.callPackage ./package.nix { };
in
{
  home.packages = [
    codegraph # Code intelligence CLI/MCP server: indexes a workspace into a SQLite knowledge graph
  ];

  programs.claude-code = {
    mcpServers.codegraph = {
      command = lib.getExe codegraph;
      args = [
        "serve"
        "--mcp"
      ];
    };

    # Home-Manager passes its MCP servers to Claude Code in a plugin named hm. This is the only tool
    # that the server offers by default.
    settings.permissions.allow = [ "mcp__plugin_hm_codegraph__codegraph_explore" ];

    rules.codegraph = pkgs.callPackage ./instructions.nix { };
  };
}
