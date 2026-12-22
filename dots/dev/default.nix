# What a machine for development gets on top of users/jakob/home.nix. A server does not import this
{
  imports = [
    ./claude
    ./codegraph
    ./codex
    ./direnv
    ./gh
    ./opencode
  ];
}
