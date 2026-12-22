# What a machine for development gets on top of users/jakob/home.nix. A server does not import this
{
  imports = [ ./codex/policy-hook.nix ];

  home-manager.users.jakob.imports = [
    ./claude
    ./codegraph
    ./codex
    ./direnv
    ./elixir
    ./gh
    ./opencode
  ];
}
