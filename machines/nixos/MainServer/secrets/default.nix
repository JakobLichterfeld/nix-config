{ config, lib, ... }:
let
  secretsBasePath = ./../../../../secrets;
in
{
  age.secrets.bingWebmasterApiKey = lib.mkIf config.homelab.services.search-submission.enable {
    file = secretsBasePath + /bingWebmasterApiKey.age; # content: see homelab.services.search-submission.bingApiKeyFile
    # cd secrets && EDITOR=nano agenix -e bingWebmasterApiKey.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.changedetectionEnv = lib.mkIf config.homelab.services.changedetection-io.enable {
    file = secretsBasePath + /changedetectionEnv.age; # content: see homelab.services.changedetection-io.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e changedetectionEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.ddnsToken = lib.mkIf config.services.dns-updater.enable {
    file = secretsBasePath + /ddnsToken.age; # content: see services.dns-updater.ddnsTokenFile
    # cd secrets && EDITOR=nano agenix -e ddnsToken.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.deadmanPingEnvMainServer = lib.mkIf config.services.deadman-ping.enable {
    file = secretsBasePath + /deadmanPingEnvMainServer.age; # content: see services.deadman-ping.credentialsFile
    # cd secrets && EDITOR=nano agenix -e deadmanPingEnvMainServer.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.dmarcImapPassword = lib.mkIf config.homelab.services.dmarc-monitor.enable {
    file = secretsBasePath + /dmarcImapPassword.age; # content: see homelab.services.dmarc-monitor.imap.passwordFile
    # cd secrets && EDITOR=nano agenix -e dmarcImapPassword.age -i ~/.config/age/jakob_pq.age
    group = "dmarc-secret"; # the monitor and mailbox check units run with DynamicUser and join this group, see homelab/services/professional/dmarc-monitor
    mode = "0440";
  };

  age.secrets.dnsApiCredentials = lib.mkIf config.homelab.services.enable {
    file = secretsBasePath + /dnsApiCredentials.age; # content: see homelab.services.dnsApiCredentialsFile
    # cd secrets && EDITOR=nano agenix -e dnsApiCredentials.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.fritzboxExporterEnv = lib.mkIf config.homelab.services.fritzbox-exporter.enable {
    file = secretsBasePath + /fritzboxExporterEnv.age; # content: see homelab.services.fritzbox-exporter.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e fritzboxExporterEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.grafanaAdminPassword = lib.mkIf config.services.grafana.enable {
    file = secretsBasePath + /grafanaAdminPassword.age; # content: see homelab.services.prometheus.grafana.adminPasswordFile
    # cd secrets && EDITOR=nano agenix -e grafanaAdminPassword.age -i ~/.config/age/jakob_pq.age
    owner = "grafana";
  };

  age.secrets.grafanaSecretKeyFile = lib.mkIf config.services.grafana.enable {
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

  age.secrets.linkwardenEnv = lib.mkIf config.services.linkwarden.enable {
    file = secretsBasePath + /linkwardenEnv.age; # content: see homelab.services.linkwarden.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e linkwardenEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.matomoCloudflared = lib.mkIf config.services.matomo.enable {
    file = secretsBasePath + /matomoCloudflared.age; # content: see homelab.services.matomo.cloudflared.credentialsFile
    # cd secrets && EDITOR=nano agenix -e matomoCloudflared.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.openSeoEnv = lib.mkIf config.homelab.services.open-seo.enable {
    file = secretsBasePath + /openSeoEnv.age; # content: see homelab.services.open-seo.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e openSeoEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.paperlessEnv = lib.mkIf config.services.paperless.enable {
    file = secretsBasePath + /paperlessEnv.age; # content: see homelab.services.paperless.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e paperlessEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.paperlessPassword = lib.mkIf config.services.paperless.enable {
    file = secretsBasePath + /paperlessPassword.age; # content: see homelab.services.paperless.passwordFile
    # cd secrets && EDITOR=nano agenix -e paperlessPassword.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.postizEnv = lib.mkIf config.homelab.services.postiz.enable {
    file = secretsBasePath + /postizEnv.age; # content: see homelab.services.postiz.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e postizEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.professionalSmtpPassword = lib.mkIf config.email.enable {
    file = secretsBasePath + /professionalSmtpPassword.age; # content: see email.accounts.<name>.smtpPasswordPath
    # cd secrets && EDITOR=nano agenix -e professionalSmtpPassword.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.resticPassword = lib.mkIf config.homelab.services.backup.enable {
    file = secretsBasePath + /resticPassword.age; # content: see homelab.services.backup.passwordFile
    # cd secrets && EDITOR=nano agenix -e resticPassword.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.s3StorageEnv = lib.mkIf config.homelab.services.backup.enable {
    file = secretsBasePath + /s3StorageEnv.age; # content: see homelab.services.backup.s3.environmentFile
    # cd secrets && EDITOR=nano agenix -e s3StorageEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.sambaPassword = lib.mkIf config.services.samba.enable {
    file = secretsBasePath + /sambaPassword.age; # content: see homelab.samba.sambaUsers.*.passwordFile
    # cd secrets && EDITOR=nano agenix -e sambaPassword.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.sambaPasswordChristine = lib.mkIf config.services.samba.enable {
    file = secretsBasePath + /sambaPasswordChristine.age; # content: see homelab.samba.sambaUsers.*.passwordFile
    # cd secrets && EDITOR=nano agenix -e sambaPasswordChristine.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.searchConsoleServiceAccount =
    lib.mkIf config.homelab.services.search-submission.enable
      {
        file = secretsBasePath + /searchConsoleServiceAccount.age; # content: see homelab.services.search-submission.googleServiceAccountFile
        # cd secrets && EDITOR=nano agenix -e searchConsoleServiceAccount.age -i ~/.config/age/jakob_pq.age
      };

  age.secrets.smtpPassword = lib.mkIf config.email.enable {
    file = secretsBasePath + /smtpPassword.age; # content: see email.smtpPasswordPath
    # cd secrets && EDITOR=nano agenix -e smtpPassword.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.syncthingGuiPassword = lib.mkIf config.services.syncthing.enable {
    file = secretsBasePath + /syncthingGuiPassword.age; # content: see homelab.services.syncthing.guiPasswordFile
    # cd secrets && EDITOR=nano agenix -e syncthingGuiPassword.age -i ~/.config/age/jakob_pq.age
    owner = config.services.syncthing.user;
    group = config.services.syncthing.group;
  };

  age.secrets.tailscaleAuthKey = lib.mkIf config.services.tailscale.enable {
    file = secretsBasePath + /tailscaleAuthKey.age; # content: see services.tailscale-node.authKeyFile
    # cd secrets && EDITOR=nano agenix -e tailscaleAuthKey.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.tailscalePolicyCheckEnv = lib.mkIf config.services.tailscale-policy-check.enable {
    file = secretsBasePath + /tailscalePolicyCheckEnv.age; # content: see services.tailscale-policy-check.credentialsFile
    # cd secrets && EDITOR=nano agenix -e tailscalePolicyCheckEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.telegramCredentials = lib.mkIf config.services.prometheus.alertmanager.enable {
    file = secretsBasePath + /telegramCredentials.age; # content: see homelab.services.prometheus.telegram.credentialsFile
    # cd secrets && EDITOR=nano agenix -e telegramCredentials.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.teslamateEnv = lib.mkIf config.services.teslamate.enable {
    file = secretsBasePath + /teslamateEnv.age; # content: see homelab.services.teslamate.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e teslamateEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.teslamateEnvABRP = lib.mkIf config.homelab.services.teslamate-abrp.enable {
    file = secretsBasePath + /teslamateEnvABRP.age; # content: see homelab.services.teslamate-abrp.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e teslamateEnvABRP.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.teslamateEnvTelegramBot = lib.mkIf config.services.teslamate-telegram-bot.enable {
    file = secretsBasePath + /teslamateEnvTelegramBot.age; # content: see homelab.services.teslamate-telegram-bot.secretsFile
    # cd secrets && EDITOR=nano agenix -e teslamateEnvTelegramBot.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.teslamateMqttExporterEnv = lib.mkIf config.services.teslamate.enable {
    file = secretsBasePath + /teslamateMqttExporterEnv.age; # content: see homelab.services.teslamate.mqtt.exporterEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e teslamateMqttExporterEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.teslamateMqttPassword = lib.mkIf config.services.teslamate.enable {
    file = secretsBasePath + /teslamateMqttPassword.age; # content: see homelab.services.teslamate.mqtt.passwordFile
    # cd secrets && EDITOR=nano agenix -e teslamateMqttPassword.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.teslamateMqttReaderPassword = lib.mkIf config.services.teslamate.enable {
    file = secretsBasePath + /teslamateMqttReaderPassword.age; # content: see homelab.services.teslamate.mqtt.readerPasswordFile
    # cd secrets && EDITOR=nano agenix -e teslamateMqttReaderPassword.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.umamiAppSecretFile = lib.mkIf config.services.umami.enable {
    file = secretsBasePath + /umamiAppSecretFile.age; # content: see homelab.services.umami.appSecretFile
    # cd secrets && EDITOR=nano agenix -e umamiAppSecretFile.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.umamiCloudflared = lib.mkIf config.services.umami.enable {
    file = secretsBasePath + /umamiCloudflared.age; # content: see homelab.services.umami.cloudflared.credentialsFile
    # cd secrets && EDITOR=nano agenix -e umamiCloudflared.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.vaultwardenEnv = lib.mkIf config.services.vaultwarden.enable {
    file = secretsBasePath + /vaultwardenEnv.age; # content: see homelab.services.vaultwarden.secretEnvironmentFile
    # cd secrets && EDITOR=nano agenix -e vaultwardenEnv.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.watchdogPingUrlMainServer = lib.mkIf config.services.prometheus.enable {
    file = secretsBasePath + /watchdogPingUrlMainServer.age; # content: see homelab.services.prometheus.watchdog.credentialsFile
    # cd secrets && EDITOR=nano agenix -e watchdogPingUrlMainServer.age -i ~/.config/age/jakob_pq.age
  };
}
