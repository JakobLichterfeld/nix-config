{ config, lib, ... }:
{
  age.secrets.dataIndexerJwt = lib.mkIf config.services.data-indexer.enable {
    file = ./../../../../secrets/dataIndexerJwt.age; # content is the JWT secret used by the Data Indexer service
    # cd secrets && EDITOR=nano agenix -e dataIndexerJwt.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.deadmanPingEnvWslEnvDataIndexer = lib.mkIf config.services.deadman-ping.enable {
    file = ./../../../../secrets/deadmanPingEnvWslEnvDataIndexer.age; # content is the deadman ping env file, with PING_URL= according to modules/deadman-ping
    # cd secrets && EDITOR=nano agenix -e deadmanPingEnvWslEnvDataIndexer.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.hashedUserPassword = {
    file = ./../../../../secrets/hashedUserPassword.age; # content is result of: `mkpasswd -m sha-512`
    # cd secrets && EDITOR=nano agenix -e hashedUserPassword.age -i ~/.config/age/jakob_pq.age
  };
}
