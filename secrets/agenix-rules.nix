let
  jakob = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOquQ/e3s3yYUYjwk2vth18wWGTNlOmNUzjPXUzKeXZI 20231225_jakob_lichterfeld";
  MainServer = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIN864FN+RrNE1z3xYtZQlybMHfnMzos10wqOKNWYEQaF MainServer";
  MainDev = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICUGfnXZMrs16zvYXYIRfnrwFgK4OOnfBraugRpuDtF2 MainDev"; # private and pub key pair created with sudo mkdir -p -m 700 /var/lib/agenix && sudo ssh-keygen -t ed25519 -N "" -C "MainDev" -f /var/lib/agenix/id_ed25519 (no passphrase: agenix decrypts unattended at boot)
  WslEnvDataIndexer = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAVF6cqDNzA7b9EgRQqC8/jZgqDDp+TmejvyccObARP8 20260102_wsl_env_data_indexer"; # private and pub key pair created with ssh-keygen -t ed25519 -a 32 -C "20260102_wsl_env_data_indexer" -f ~/.ssh/id_ed25519_wsl_env_data_indexer
in
{
  "dataIndexerJwt.age".publicKeys = [
    jakob
    WslEnvDataIndexer
  ];
  "ddnsToken.age".publicKeys = [
    jakob
    MainServer
  ];
  "deadmanPingEnvMainServer.age".publicKeys = [
    jakob
    MainServer
  ];
  "deadmanPingEnvWslEnvDataIndexer.age".publicKeys = [
    jakob
    WslEnvDataIndexer
  ];
  "dmarcImapPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "dnsApiCredentials.age".publicKeys = [
    jakob
    MainServer
  ];
  "fritzboxExporterEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "githubRunnerPat.age".publicKeys = [
    jakob
    MainDev
  ];
  "grafanaAdminPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "grafanaSecretKeyFile.age".publicKeys = [
    jakob
    MainServer
  ];
  "hashedUserPassword.age".publicKeys = [
    jakob
    MainServer
    WslEnvDataIndexer
  ];
  "hashedUserPasswordChristine.age".publicKeys = [
    jakob
    MainServer
  ];
  "linkwardenEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "matomoCloudflared.age".publicKeys = [
    jakob
    MainServer
  ];
  "openSeoEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "paperlessEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "paperlessPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "postizEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "resticPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "s3StorageEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "sambaPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "sambaPasswordChristine.age".publicKeys = [
    jakob
    MainServer
  ];
  "smtpPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "syncthingGuiPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "tailscaleAuthKey.age".publicKeys = [
    jakob
    MainServer
  ];
  "telegramCredentials.age".publicKeys = [
    jakob
    MainServer
  ];
  "teslamateEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "teslamateEnvABRP.age".publicKeys = [
    jakob
    MainServer
  ];
  "teslamateEnvTelegramBot.age".publicKeys = [
    jakob
    MainServer
  ];
  "umamiAppSecretFile.age".publicKeys = [
    jakob
    MainServer
  ];
  "umamiCloudflared.age".publicKeys = [
    jakob
    MainServer
  ];
  "vaultwardenEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "watchdogPingUrlMainServer.age".publicKeys = [
    jakob
    MainServer
  ];
}
