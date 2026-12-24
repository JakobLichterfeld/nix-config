# What a machine for development gets on top of users/jakob/home.nix. A server does not import this
{
  imports = [ ./codex/policy-hook.nix ];

  home-manager.users.jakob.imports = [
    ./antigravity
    ./claude
    ./codegraph
    ./codex
    ./direnv
    ./elixir
    ./flutter
    ./gh
    ./opencode
  ];
}
