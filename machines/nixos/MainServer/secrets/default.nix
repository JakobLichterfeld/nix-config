{ config, lib, ... }:
let
  secretsBasePath = ./../../../../secrets;
in
{
  age.secrets.ddnsToken = {
    file = secretsBasePath + /ddnsToken.age; # content: see services.dns-updater.ddnsTokenFile
    # cd secrets && EDITOR=nano agenix -e ddnsToken.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.deadmanPingEnvMainServer = {
    file = secretsBasePath + /deadmanPingEnvMainServer.age; # content: see services.deadman-ping.credentialsFile
    # cd secrets && EDITOR=nano agenix -e deadmanPingEnvMainServer.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.dmarcImapPassword = {
    file = secretsBasePath + /dmarcImapPassword.age; # content: see homelab.services.dmarc-monitor.imap.passwordFile
    # cd secrets && EDITOR=nano agenix -e dmarcImapPassword.age -i ~/.config/age/jakob_pq.age
    group = "dmarc-secret"; # the monitor and mailbox check units run with DynamicUser and join this group, see homelab/services/professional/dmarc-monitor
    mode = "0440";
  };

  age.secrets.dnsApiCredentials = {
    file = secretsBasePath + /dnsApiCredentials.age; # content: see homelab.services.dnsApiCredentialsFile
    # cd secrets && EDITOR=nano agenix -e dnsApiCredentials.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.fritzboxExporterEnv = {
    file = secretsBasePath + /fritzboxExporterEnv.age; # content: see homelab.services.fritzbox-exporter.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e fritzboxExporterEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.grafanaAdminPassword = {
    file = secretsBasePath + /grafanaAdminPassword.age; # content: see homelab.services.prometheus.grafana.adminPasswordFile
    # cd secrets && EDITOR=nano agenix -e grafanaAdminPassword.age -i ~/.config/age/jakob_pq.age
    owner = "grafana";
  };

  age.secrets.grafanaSecretKeyFile = {
    file = secretsBasePath + /grafanaSecretKeyFile.age; # content: see homelab.services.prometheus.grafana.secretKeyFile
    # cd secrets && EDITOR=nano agenix -e grafanaSecretKeyFile.age -i ~/.config/age/jakob_pq.age
    owner = "grafana";
  };

  age.secrets.hashedUserPassword = {
    file = secretsBasePath + /hashedUserPassword.age; # content: result of `mkpasswd -m sha-512`
    # cd secrets && EDITOR=nano agenix -e hashedUserPassword.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.hashedUserPasswordChristine = {
    file = secretsBasePath + /hashedUserPasswordChristine.age; # content: result of `mkpasswd -m sha-512`
    # cd secrets && EDITOR=nano agenix -e hashedUserPasswordChristine.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.linkwardenEnv = {
    file = secretsBasePath + /linkwardenEnv.age; # content: see homelab.services.linkwarden.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e linkwardenEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.matomoCloudflared = {
    file = secretsBasePath + /matomoCloudflared.age; # content: see homelab.services.matomo.cloudflared.credentialsFile
    # cd secrets && EDITOR=nano agenix -e matomoCloudflared.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.openSeoEnv = {
    file = secretsBasePath + /openSeoEnv.age; # content: see homelab.services.open-seo.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e openSeoEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.paperlessEnv = {
    file = secretsBasePath + /paperlessEnv.age; # content: see homelab.services.paperless.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e paperlessEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.paperlessPassword = {
    file = secretsBasePath + /paperlessPassword.age; # content: see homelab.services.paperless.passwordFile
    # cd secrets && EDITOR=nano agenix -e paperlessPassword.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.postizEnv = {
    file = secretsBasePath + /postizEnv.age; # content: see homelab.services.postiz.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e postizEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.resticPassword = {
    file = secretsBasePath + /resticPassword.age; # content: see homelab.services.backup.passwordFile
    # cd secrets && EDITOR=nano agenix -e resticPassword.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.s3StorageEnv = {
    file = secretsBasePath + /s3StorageEnv.age; # content: see homelab.services.backup.s3.environmentFile
    # cd secrets && EDITOR=nano agenix -e s3StorageEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.sambaPassword = {
    file = secretsBasePath + /sambaPassword.age; # content: see homelab.samba.sambaUsers.*.passwordFile
    # cd secrets && EDITOR=nano agenix -e sambaPassword.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.sambaPasswordChristine = {
    file = secretsBasePath + /sambaPasswordChristine.age; # content: see homelab.samba.sambaUsers.*.passwordFile
    # cd secrets && EDITOR=nano agenix -e sambaPasswordChristine.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.smtpPassword = {
    file = secretsBasePath + /smtpPassword.age; # content: see email.smtpPasswordPath
    # cd secrets && EDITOR=nano agenix -e smtpPassword.age -i ~/.config/age/jakob_pq.age
    owner = "matomo"; # matomo-archive-processing runs scheduled tasks as the matomo user and invokes msmtp/sendmail, which reads this file via passwordeval; without this it fails with "Permission denied" and the oneshot exits non-zero
  };

  age.secrets.syncthingGuiPassword = lib.mkIf config.services.syncthing.enable {
    file = secretsBasePath + /syncthingGuiPassword.age; # content: see homelab.services.syncthing.guiPasswordFile
    # cd secrets && EDITOR=nano agenix -e syncthingGuiPassword.age -i ~/.config/age/jakob_pq.age
    owner = config.services.syncthing.user;
    group = config.services.syncthing.group;
  };

  age.secrets.tailscaleAuthKey = {
    file = secretsBasePath + /tailscaleAuthKey.age; # content: see services.tailscale-node.authKeyFile
    # cd secrets && EDITOR=nano agenix -e tailscaleAuthKey.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.telegramCredentials = {
    file = secretsBasePath + /telegramCredentials.age; # content: see homelab.services.prometheus.telegram.credentialsFile
    # cd secrets && EDITOR=nano agenix -e telegramCredentials.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.teslamateEnv = {
    file = secretsBasePath + /teslamateEnv.age; # content: see homelab.services.teslamate.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e teslamateEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.teslamateEnvABRP = {
    file = secretsBasePath + /teslamateEnvABRP.age; # content: see homelab.services.teslamate-abrp.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e teslamateEnvABRP.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.teslamateEnvTelegramBot = {
    file = secretsBasePath + /teslamateEnvTelegramBot.age; # content: see homelab.services.teslamate-telegram-bot.secretsFile
    # cd secrets && EDITOR=nano agenix -e teslamateEnvTelegramBot.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.teslamateMqttExporterEnv = {
    file = secretsBasePath + /teslamateMqttExporterEnv.age; # content: see homelab.services.teslamate.mqtt.exporterEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e teslamateMqttExporterEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.teslamateMqttPassword = {
    file = secretsBasePath + /teslamateMqttPassword.age; # content: see homelab.services.teslamate.mqtt.passwordFile
    # cd secrets && EDITOR=nano agenix -e teslamateMqttPassword.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.teslamateMqttReaderPassword = {
    file = secretsBasePath + /teslamateMqttReaderPassword.age; # content: see homelab.services.teslamate.mqtt.readerPasswordFile
    # cd secrets && EDITOR=nano agenix -e teslamateMqttReaderPassword.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.umamiAppSecretFile = {
    file = secretsBasePath + /umamiAppSecretFile.age; # content: see homelab.services.umami.appSecretFile
    # cd secrets && EDITOR=nano agenix -e umamiAppSecretFile.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.umamiCloudflared = {
    file = secretsBasePath + /umamiCloudflared.age; # content: see homelab.services.umami.cloudflared.credentialsFile
    # cd secrets && EDITOR=nano agenix -e umamiCloudflared.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.vaultwardenEnv = {
    file = secretsBasePath + /vaultwardenEnv.age; # content: see homelab.services.vaultwarden.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e vaultwardenEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.watchdogPingUrlMainServer = {
    file = secretsBasePath + /watchdogPingUrlMainServer.age; # content: see homelab.services.prometheus.watchdog.credentialsFile
    # cd secrets && EDITOR=nano agenix -e watchdogPingUrlMainServer.age -i ~/.config/age/jakob_pq.age
  };
}
