# Who may reach what in the tailnet, see https://tailscale.com/kb/1337/policy-syntax.
#
# This applies to the whole tailnet, so it must not depend on the configuration of a single machine.
{ dnsServerAddress }:
{
  tagOwners."tag:dns-only" = [ "autogroup:admin" ];

  hosts.dns-server = dnsServerAddress;

  grants = [
    # Devices of the users, all without a tag, reach everything.
    {
      src = [ "autogroup:member" ];
      dst = [ "*" ];
      ip = [ "*" ];
    }
    # For devices that need nothing else, e.g. because they are exposed to the internet.
    {
      src = [ "tag:dns-only" ];
      dst = [ "dns-server" ];
      ip = [
        "udp:53"
        "tcp:53"
      ];
    }
  ];

  # Tailscale does not save a policy that fails its tests.
  tests = [
    {
      src = "tag:dns-only";
      accept = [ "dns-server:53" ];
      deny = [
        "dns-server:443"
        "dns-server:445"
      ];
    }
  ];
}
