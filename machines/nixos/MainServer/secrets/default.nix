{ config, ... }:
let
  secretsBasePath = ./../../../../secrets;
in
{
  age.secrets.ddnsToken = {
    file = secretsBasePath + /ddnsToken.age; # content: see services.dns-updater.ddnsTokenFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e ddnsToken.age
  };

  age.secrets.deadmanPingEnvMainServer = {
    file = secretsBasePath + /deadmanPingEnvMainServer.age; # content: see services.deadman-ping.credentialsFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e deadmanPingEnvMainServer.age
  };

  age.secrets.dmarcImapPassword = {
    file = secretsBasePath + /dmarcImapPassword.age; # content: see homelab.services.dmarc-monitor.imap.passwordFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e dmarcImapPassword.age
    group = "dmarc-secret"; # the monitor and mailbox check units run with DynamicUser and join this group, see homelab/services/professional/dmarc-monitor
    mode = "0440";
  };

  age.secrets.dnsApiCredentials = {
    file = secretsBasePath + /dnsApiCredentials.age; # content: see homelab.services.dnsApiCredentialsFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e dnsApiCredentials.age
  };

  age.secrets.fritzboxExporterEnv = {
    file = secretsBasePath + /fritzboxExporterEnv.age; # content: see homelab.services.fritzbox-exporter.secretEnvironmentFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e fritzboxExporterEnv.age
  };

  age.secrets.grafanaAdminPassword = {
    file = secretsBasePath + /grafanaAdminPassword.age; # content: see homelab.services.prometheus.grafana.adminPasswordFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e grafanaAdminPassword.age
    owner = "grafana";
  };

  age.secrets.grafanaSecretKeyFile = {
    file = secretsBasePath + /grafanaSecretKeyFile.age; # content: see homelab.services.prometheus.grafana.secretKeyFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e grafanaSecretKeyFile.age
    owner = "grafana";
  };

  age.secrets.hashedUserPassword = {
    file = secretsBasePath + /hashedUserPassword.age; # content: result of `mkpasswd -m sha-512`
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e hashedUserPassword.age
  };

  age.secrets.hashedUserPasswordChristine = {
    file = secretsBasePath + /hashedUserPasswordChristine.age; # content: result of `mkpasswd -m sha-512`
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e hashedUserPasswordChristine.age
  };

  age.secrets.linkwardenEnv = {
    file = secretsBasePath + /linkwardenEnv.age; # content: see homelab.services.linkwarden.secretEnvironmentFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e linkwardenEnv.age
  };

  age.secrets.matomoCloudflared = {
    file = secretsBasePath + /matomoCloudflared.age; # content: see homelab.services.matomo.cloudflared.credentialsFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e matomoCloudflared.age
  };

  age.secrets.openSeoEnv = {
    file = secretsBasePath + /openSeoEnv.age; # content: see homelab.services.open-seo.secretEnvironmentFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e openSeoEnv.age
  };

  age.secrets.paperlessEnv = {
    file = secretsBasePath + /paperlessEnv.age; # content: see homelab.services.paperless.secretEnvironmentFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e paperlessEnv.age
  };

  age.secrets.paperlessPassword = {
    file = secretsBasePath + /paperlessPassword.age; # content: see homelab.services.paperless.passwordFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e paperlessPassword.age
  };

  age.secrets.postizEnv = {
    file = secretsBasePath + /postizEnv.age; # content: see homelab.services.postiz.secretEnvironmentFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e postizEnv.age
  };

  age.secrets.resticPassword = {
    file = secretsBasePath + /resticPassword.age; # content: see homelab.services.backup.passwordFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e resticPassword.age
  };

  age.secrets.s3StorageEnv = {
    file = secretsBasePath + /s3StorageEnv.age; # content: see homelab.services.backup.s3.environmentFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e s3StorageEnv.age
  };

  age.secrets.sambaPassword = {
    file = secretsBasePath + /sambaPassword.age; # content: see homelab.samba.sambaUsers.*.passwordFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e sambaPassword.age
  };

  age.secrets.sambaPasswordChristine = {
    file = secretsBasePath + /sambaPasswordChristine.age; # content: see homelab.samba.sambaUsers.*.passwordFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e sambaPasswordChristine.age
  };

  age.secrets.smtpPassword = {
    file = secretsBasePath + /smtpPassword.age; # content: see email.smtpPasswordPath
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e smtpPassword.age
    owner = "matomo"; # matomo-archive-processing runs scheduled tasks as the matomo user and invokes msmtp/sendmail, which reads this file via passwordeval; without this it fails with "Permission denied" and the oneshot exits non-zero
  };

  age.secrets.syncthingGuiPassword = {
    file = secretsBasePath + /syncthingGuiPassword.age; # content: see homelab.services.syncthing.guiPasswordFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e syncthingGuiPassword.age
    owner = config.services.syncthing.user;
    group = config.services.syncthing.group;
  };

  age.secrets.tailscaleAuthKey = {
    file = secretsBasePath + /tailscaleAuthKey.age; # content: see services.tailscale-node.authKeyFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e tailscaleAuthKey.age
  };

  age.secrets.telegramCredentials = {
    file = secretsBasePath + /telegramCredentials.age; # content: see homelab.services.prometheus.telegram.credentialsFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e telegramCredentials.age
  };

  age.secrets.teslamateEnv = {
    file = secretsBasePath + /teslamateEnv.age; # content: see homelab.services.teslamate.secretEnvironmentFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e teslamateEnv.age
  };

  age.secrets.teslamateEnvABRP = {
    file = secretsBasePath + /teslamateEnvABRP.age; # content: see homelab.services.teslamate-abrp.secretEnvironmentFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e teslamateEnvABRP.age
  };

  age.secrets.teslamateEnvTelegramBot = {
    file = secretsBasePath + /teslamateEnvTelegramBot.age; # content: see homelab.services.teslamate-telegram-bot.secretsFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e teslamateEnvTelegramBot.age
  };

  age.secrets.umamiAppSecretFile = {
    file = secretsBasePath + /umamiAppSecretFile.age; # content: see homelab.services.umami.appSecretFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e umamiAppSecretFile.age
  };

  age.secrets.umamiCloudflared = {
    file = secretsBasePath + /umamiCloudflared.age; # content: see homelab.services.umami.cloudflared.credentialsFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e umamiCloudflared.age
  };

  age.secrets.vaultwardenEnv = {
    file = secretsBasePath + /vaultwardenEnv.age; # content: see homelab.services.vaultwarden.secretEnvironmentFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e vaultwardenEnv.age
  };

  age.secrets.watchdogPingUrlMainServer = {
    file = secretsBasePath + /watchdogPingUrlMainServer.age; # content: see homelab.services.prometheus.watchdog.credentialsFile
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e watchdogPingUrlMainServer.age
  };
}
