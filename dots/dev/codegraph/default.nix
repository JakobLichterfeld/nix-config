{
  config,
  lib,
  pkgs,
  ...
}:
let
  codegraph = pkgs.callPackage ./package.nix { };
  instructionsFor = pkgs.callPackage ./instructions.nix { };

  mcpServer = {
    command = lib.getExe codegraph;
    args = [
      "serve"
      "--mcp"
    ];
  };
in
{
  home.packages = [
    codegraph # Code intelligence CLI/MCP server: indexes a workspace into a SQLite knowledge graph
  ];

  programs.claude-code = {
    mcpServers.codegraph = mcpServer;

    # Home-Manager passes its MCP servers to Claude Code in a plugin named hm. This is the only tool
    # that the server offers by default.
    settings.permissions.allow = [ "mcp__plugin_hm_codegraph__codegraph_explore" ];

    rules.codegraph = instructionsFor {
      agent = "claude";
      file = ".claude/CLAUDE.md";
    };
  };

  programs.codex.settings.mcp_servers.codegraph = mcpServer // {
    tools.codegraph_explore.approval_mode = "approve";
  };
  programs.opencode.settings.mcp.servers.codegraph = {
    type = "local";
    command = [ mcpServer.command ] ++ mcpServer.args;
  };
  programs.antigravity-cli.mcpServers.codegraph = mcpServer;

  # The context option of both programs takes no file that is built, so the text is linked here
  home.file.".codex/AGENTS.md" = lib.mkIf config.programs.codex.enable {
    source = instructionsFor {
      agent = "codex";
      file = "AGENTS.md";
    };
  };
  xdg.configFile."opencode/AGENTS.md" = lib.mkIf config.programs.opencode.enable {
    source = instructionsFor {
      agent = "opencode";
      file = "AGENTS.md";
    };
  };
}
