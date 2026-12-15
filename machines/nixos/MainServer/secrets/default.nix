{ config, ... }:
let
  secretsBasePath = ./../../../../secrets;
in
{
  age.secrets.ddnsToken = {
    file = secretsBasePath + /ddnsToken.age; # content is the plain DDNS token
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e ddnsToken.age
  };

  age.secrets.deadmanPingEnvMainServer = {
    file = secretsBasePath + /deadmanPingEnvMainServer.age; # content is the deadman ping env file, with PING_URL= according to modules/deadman-ping
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e deadmanPingEnvMainServer.age
  };

  age.secrets.dmarcImapPassword = {
    file = secretsBasePath + /dmarcImapPassword.age; # content is the plain IMAP password of the mailbox the DMARC aggregate reports are delivered to
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e dmarcImapPassword.age
    group = "dmarc-secret"; # the monitor and mailbox check units run with DynamicUser and join this group, see homelab/services/professional/dmarc-monitor
    mode = "0440";
  };

  age.secrets.dnsApiCredentials = {
    file = secretsBasePath + /dnsApiCredentials.age; # content is according to the provider, see https://go-acme.github.io/lego/dns/
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e dnsApiCredentials.age
  };

  age.secrets.fritzboxExporterEnv = {
    file = secretsBasePath + /fritzboxExporterEnv.age; # content is the fritzbox_exporter env file, so USERNAME='your FritzBox username goes here', PASSWORD='your FritzBox password goes here', GATEWAY_URL='http://<IP of your FritzBox>:49000', GATEWAY_LUAURL='http://<your FritzBox IP>'
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e fritzboxExporterEnv.age
  };

  age.secrets.grafanaAdminPassword = {
    file = secretsBasePath + /grafanaAdminPassword.age; # content is the plaintext Grafana admin password, applied on first creation of the admin user (e.g. after a state reset)
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e grafanaAdminPassword.age
    owner = "grafana";
  };

  age.secrets.grafanaSecretKeyFile = {
    file = secretsBasePath + /grafanaSecretKeyFile.age; # content is the Grafana secret_key for signing data source settings like secrets and passwords. generated for example by running openssl rand -hex 32
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e grafanaSecretKeyFile.age
    owner = "grafana";
  };

  age.secrets.hashedUserPassword = {
    file = secretsBasePath + /hashedUserPassword.age; # content is result of: `mkpasswd -m sha-512`
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e hashedUserPassword.age
  };

  age.secrets.hashedUserPasswordChristine = {
    file = secretsBasePath + /hashedUserPasswordChristine.age; # content is result of: `mkpasswd -m sha-512`
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e hashedUserPasswordChristine.age
  };

  age.secrets.linkwardenEnv = {
    file = secretsBasePath + /linkwardenEnv.age; # content is the linkwarden env file, so NEXTAUTH_SECRET=<secret> and optional POSTGRES_PASSWORD=<pass>
    # to generate the NEXTAUTH_SECRET, you can use `openssl rand -base64 32`
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e linkwardenEnv.age
  };

  age.secrets.matomoCloudflared = {
    file = secretsBasePath + /matomoCloudflared.age;
    # https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/do-more-with-tunnels/local-management/tunnel-permissions/
    # First get a Account certificate (cert.pem) by running:
    # nix run nixpkgs#cloudflared -- tunnel login <the-token-you-see-in-dashboard>
    # Then get the credentialsFile (<TUNNEL-UUID>.json) which is needed here:
    # nix run nixpkgs#cloudflared -- tunnel create <tunnel-name>
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e matomoCloudflared.age
  };

  age.secrets.openSeoEnv = {
    file = secretsBasePath + /openSeoEnv.age; # content are the sensitive env vars: DATAFORSEO_API_KEY= (base64 of "email:password", see https://github.com/every-app/open-seo/blob/main/docs/DATAFORSEO_API_KEY.md)
    # optional: OPENROUTER_API_KEY= (AI features like SAM), GOOGLE_CLIENT_ID=, GOOGLE_CLIENT_SECRET= and BETTER_AUTH_SECRET= (Google Search Console integration; BETTER_AUTH_SECRET encrypts the stored OAuth tokens)
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e openSeoEnv.age
  };

  age.secrets.paperlessEnv = {
    file = secretsBasePath + /paperlessEnv.age; # content is the paperless env file, so PAPERLESS_SECRET_KEY=<secret>
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e paperlessEnv.age
  };

  age.secrets.paperlessPassword = {
    file = secretsBasePath + /paperlessPassword.age; # content is the paperless admin password to the Paperless-ngx web interface
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e paperlessPassword.age
  };

  age.secrets.postizEnv = {
    file = secretsBasePath + /postizEnv.age; # content are the sensitive env vars, like JWT_SECRET= and Social Media API Settings
    # to generate a JWT secret, run for example: `node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"`
    # for all options see https://docs.postiz.com/configuration/reference
    # EXCLUDE_QUEUE= takes the comma-separated queues that get no worker, to save CPU while idle, see homelab/services/professional/postiz
    # to list the queues that still have a worker, run on the server: `sudo podman logs postiz-app 2>&1 | grep -o "taskQueue: '[^']*'" | sort -u`
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e postizEnv.age
  };

  age.secrets.resticPassword = {
    file = secretsBasePath + /resticPassword.age; # content is the restic password
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e resticPassword.age
  };

  age.secrets.s3StorageEnv = {
    file = secretsBasePath + /s3StorageEnv.age; # content is the s3 storage env file, so AWS_DEFAULT_REGION=, AWS_ACCESS_KEY_ID= and AWS_SECRET_ACCESS_KEY=
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e s3StorageEnv.age
  };

  age.secrets.sambaPassword = {
    file = secretsBasePath + /sambaPassword.age; # content is the samba password
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e sambaPassword.age
  };

  age.secrets.sambaPasswordChristine = {
    file = secretsBasePath + /sambaPasswordChristine.age; # content is the samba password
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e sambaPasswordChristine.age
  };

  age.secrets.smtpPassword = {
    file = secretsBasePath + /smtpPassword.age; # content is the SMTP password, the file must end with a newline (\n), if you use gmail, you need an app specific password https://myaccount.google.com/apppasswords
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e smtpPassword.age
    owner = "matomo"; # matomo-archive-processing runs scheduled tasks as the matomo user and invokes msmtp/sendmail, which reads this file via passwordeval; without this it fails with "Permission denied" and the oneshot exits non-zero
  };

  age.secrets.syncthingGuiPassword = {
    file = secretsBasePath + /syncthingGuiPassword.age; # content is the plaintext password for Syncthing's GUI.
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e syncthingGuiPassword.age
    owner = config.services.syncthing.user;
    group = config.services.syncthing.group;
  };

  age.secrets.tailscaleAuthKey = {
    file = secretsBasePath + /tailscaleAuthKey.age; # generate for max 90 day at https://login.tailscale.com/admin/settings/keys
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e tailscaleAuthKey.age
  };

  age.secrets.telegramCredentials = {
    file = secretsBasePath + /telegramCredentials.age; # content is the telegram BOT_TOKEN and CHAT_ID according to alertmanager
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e telegramCredentials.age
  };

  age.secrets.teslamateEnv = {
    file = secretsBasePath + /teslamateEnv.age; # content is the teslamate env file, so ENCRYPTION_KEY=, DATABASE_PASS=, RELEASE_COOKIE=, DATABASE_TIMEOUT= and TZ=
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e teslamateEnv.age
  };

  age.secrets.teslamateEnvABRP = {
    file = secretsBasePath + /teslamateEnvABRP.age; # content is the ABRP teslamate env file, so USER_TOKEN= , CAR_NUMBER= and CAR_MODEL=
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e teslamateEnvABRP.age
  };

  age.secrets.teslamateEnvTelegramBot = {
    file = secretsBasePath + /teslamateEnvTelegramBot.age; # content is the Teslamate Telegram Bot env file, so TELEGRAM_BOT_API_KEY= and TELEGRAM_BOT_CHAT_ID=
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e teslamateEnvTelegramBot.age
  };

  age.secrets.umamiAppSecretFile = {
    file = secretsBasePath + /umamiAppSecretFile.age; # content is a secure random string. This is used for signing user sessions.
    # to generate a random string, you can use `openssl rand -base64 32`
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e umamiAppSecretFile.age
  };

  age.secrets.umamiCloudflared = {
    file = secretsBasePath + /umamiCloudflared.age;
    # https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/do-more-with-tunnels/local-management/tunnel-permissions/
    # First get a Account certificate (cert.pem) by running:
    # nix run nixpkgs#cloudflared -- tunnel login <the-token-you-see-in-dashboard>
    # Then get the credentialsFile (<TUNNEL-UUID>.json) which is needed here:
    # nix run nixpkgs#cloudflared -- tunnel create <tunnel-name>
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e umamiCloudflared.age
  };

  age.secrets.vaultwardenEnv = {
    file = secretsBasePath + /vaultwardenEnv.age; # content is the Vaultwarden env file, so ADMIN_TOKEN=$argon2id$v=19$m=65540,t=3,p=4$..., SMTP_PASSWORD= and DATABASE_URL=postgresql://vaultwarden:secretpassword@localhost/vaultwarden or DATABASE_URL=postgresql://vaultwarden@/vaultwarden if using different auth method
    # if you use gmail, you need an app specific password https://myaccount.google.com/apppasswords
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e vaultwardenEnv.age
  };

  age.secrets.watchdogPingUrlMainServer = {
    file = secretsBasePath + /watchdogPingUrlMainServer.age; # content is nothing but the ping URL of the external heartbeat check, e.g. https://hc-ping.com/<uuid>, see homelab.services.prometheus.watchdog
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e watchdogPingUrlMainServer.age
  };
}
