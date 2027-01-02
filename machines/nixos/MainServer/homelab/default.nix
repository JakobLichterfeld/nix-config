{
  config,
  lib,
  homelabLib,
  machinesSensitiveVars,
  ...
}:
let
  hl = config.homelab;
in
{
  homelab = {
    enable = true;
    baseDomain = machinesSensitiveVars.dns.baseDomain;

    timeZone = "Europe/Berlin";
    mounts = {
      slower = "/mnt/mergerfs_slower";
      fast = "/mnt/cache";
      merged = "/mnt/user";
    };
    samba = {
      enable = true;
      sambaUsers = [
        {
          username = "jakob";
          passwordFile = config.age.secrets.sambaPassword.path;
        }
        {
          username = "christine";
          passwordFile = config.age.secrets.sambaPasswordChristine.path;
        }
      ];
      shares = {
        TimeMachine = {
          path = "${hl.mounts.fast}/TimeMachine";
          filesystemOwner = "jakob";
          filesystemGroup = "users";
          validUsers = "@users";
          extraOptions = {
            "fruit:time machine" = "yes";
          };
        };
        # Operating Company
        ${machinesSensitiveVars.OperatingCompany.name} = {
          path = "${hl.mounts.merged}/${machinesSensitiveVars.OperatingCompany.name}";
          filesystemOwner = "${lib.toLower machinesSensitiveVars.OperatingCompany.name}";
          filesystemGroup = "${lib.toLower machinesSensitiveVars.OperatingCompany.name}";
          validUsers = "@${lib.toLower machinesSensitiveVars.OperatingCompany.name}";
        };
        # Holding Company Jakob
        ${machinesSensitiveVars.HoldingCompanyJakob.name} = {
          path = "${hl.mounts.merged}/${machinesSensitiveVars.HoldingCompanyJakob.name}";
          filesystemOwner = "${lib.toLower machinesSensitiveVars.HoldingCompanyJakob.name}";
          filesystemGroup = "${lib.toLower machinesSensitiveVars.HoldingCompanyJakob.name}";
          validUsers = "@${lib.toLower machinesSensitiveVars.HoldingCompanyJakob.name}";
        };
        # Holding Company Christine
        ${machinesSensitiveVars.HoldingCompanyChristine.name} = {
          path = "${hl.mounts.merged}/${machinesSensitiveVars.HoldingCompanyChristine.name}";
          filesystemOwner = "${lib.toLower machinesSensitiveVars.HoldingCompanyChristine.name}";
          filesystemGroup = "${lib.toLower machinesSensitiveVars.HoldingCompanyChristine.name}";
          validUsers = "@${lib.toLower machinesSensitiveVars.HoldingCompanyChristine.name}";
        };
        # Personal Shares
        Jakob = {
          path = "${hl.mounts.merged}/Jakob";
          filesystemOwner = "jakob";
          filesystemGroup = "jakob";
          validUsers = "@jakob";
        };
        Christine = {
          path = "${hl.mounts.merged}/Christine";
          filesystemOwner = "christine";
          filesystemGroup = "christine";
          validUsers = "@christine";
        };
        # Paperless Import Share
        "Paperless-Import" = {
          path = config.homelab.services.paperless.consumptionDir;
          managePermissions = false; # Let the paperless module handle permissions
          validUsers = "@users"; # Allow all users to access the import share
          extraOptions = {
            "guest ok" = "yes";
            "writable" = "yes";
          };
        };
        # Immich Upload Shares (separate for each user)
        "Immich-Upload-Jakob" = {
          path = "${hl.mounts.merged}/immich-upload/jakob";
          filesystemOwner = "jakob";
          filesystemGroup = "media";
          validUsers = "@jakob";
          extraOptions = {
            "force group" = "media";
          };
        };
        "Immich-Upload-Christine" = {
          path = "${hl.mounts.merged}/immich-upload/christine";
          filesystemOwner = "christine";
          filesystemGroup = "media";
          validUsers = "@christine";
          extraOptions = {
            "force group" = "media";
          };
        };
        "Audiobooks" = {
          path = hl.services.audiobookshelf.audiobooksDir;
          filesystemOwner = "jakob";
          filesystemGroup = "media";
          validUsers = "@media";
          extraOptions = {
            "force group" = "media";
          };
        };
        "Podcasts" = {
          path = hl.services.audiobookshelf.podcastsDir;
          filesystemOwner = "jakob";
          filesystemGroup = "media";
          validUsers = "@media";
          extraOptions = {
            "force group" = "media";
          };
        };
        "Postiz-Upload" = {
          path = hl.services.postiz.uploadDir;
          filesystemOwner = hl.services.postiz.user;
          filesystemGroup = "media";
          validUsers = "@media";
          extraOptions = {
            "force group" = "media";
          };
        };
      };
    };
    services = {
      enable = true;
      dnsApiCredentialsFile = config.age.secrets.dnsApiCredentials.path;

      audiobookshelf.enable = true;

      backup = {
        enable = true;
        passwordFile = config.age.secrets.resticPassword.path;
        s3.enable = true;
        s3.url = machinesSensitiveVars.S3Storage.url;
        s3.environmentFile = config.age.secrets.s3StorageEnv.path;
        secretRestartTriggers = [
          config.age.secrets.resticPassword.file
          config.age.secrets.s3StorageEnv.file
        ];
        local.enable = true;
      };

      blocky.enable = true;

      castsponsorskip.enable = true;

      changedetection-io = {
        enable = true;
        secretEnvironmentFile = config.age.secrets.changedetectionEnv.path;
        secretRestartTriggers = [ config.age.secrets.changedetectionEnv.file ];
      };

      falco.enable = true;

      home-assistant.enable = false;

      homepage = {
        enable = true;
        extraServices = [
          {
            category = "Other Devices";
            name = "FritzBox";
            description = "DSL/Cable Modem WebUI";
            href = "http://${machinesSensitiveVars.MainServer.defaultGateway}";
            siteMonitor = "http://${machinesSensitiveVars.MainServer.defaultGateway}";
            icon = "avm-fritzbox.png";
          }
          {
            category = "Other Devices";
            name = "Devolo Powerline Adapter Wohnzimmer";
            description = "Powerline Adapter im Wohnzimmer";
            icon = "mdi-lan";
            href = "http://${machinesSensitiveVars.Powerline.ipAddressLivingRoom}";
            siteMonitor = "http://${machinesSensitiveVars.Powerline.ipAddressLivingRoom}";
          }
          {
            category = "Other Devices";
            name = "Devolo Powerline Adapter Schlafzimmer";
            description = "Powerline Adapter im Schlafzimmer";
            icon = "mdi-lan";
            href = "http://${machinesSensitiveVars.Powerline.ipAddressBedroom}";
            siteMonitor = "http://${machinesSensitiveVars.Powerline.ipAddressBedroom}";
          }
          {
            category = "Mobile";
            name = "Join";
            description = "Service to seamless share clipboard, files, notifications";
            icon = "https://play-lh.googleusercontent.com/hXPaRP8HSOYVgaMHCYx7mYOqb8hhcpVxFFz0_n61v543ZzxCME98chPwFlElv9M3D7U=w240-h480-rw";
            href = "https://joinjoaomgcd.appspot.com";
            siteMonitor = "https://joinjoaomgcd.appspot.com";
          }
          {
            category = "Mobile";
            name = "Localsend Web";
            description = "Service to seamless share clipboard, files, notifications";
            icon = "https://play-lh.googleusercontent.com/t2xwoWAJPoIHZlYiw82J31fZl40kj962j5DVHohn-Pgn7ZiuoXCl-2_NMyMERa7cCFw=w240-h480-rw";
            href = "https://web.localsend.org";
            siteMonitor = "https://web.localsend.org";
          }
          {
            category = "Mobile";
            name = "WhatsApp Web";
            description = "Quickly send and receive WhatsApp messages right from your browser";
            icon = "whatsapp";
            href = "https://web.whatsapp.com";
            siteMonitor = "https://web.whatsapp.com";
          }
          {
            category = "Mobile";
            name = "AirDroid ${machinesSensitiveVars.MobileMainDev.name}";
            description = "Dateiübertragung und -verwaltung";
            icon = "https://img-2-cdn.airdroid.com/assets/img/home/logo_airdroid_square-e472fb0a24.png";
            href = "https://${machinesSensitiveVars.MobileMainDev.ipAddress}:${toString machinesSensitiveVars.MobileMainDev.airDroidPort}";
            siteMonitor = "https://${machinesSensitiveVars.MobileMainDev.ipAddress}:${toString machinesSensitiveVars.MobileMainDev.airDroidPort}";
          }
          {
            category = "Mobile";
            name = "AirDroid ${machinesSensitiveVars.MobileMainDevTablet.name}";
            description = "Dateiübertragung und -verwaltung";
            icon = "https://img-2-cdn.airdroid.com/assets/img/home/logo_airdroid_square-e472fb0a24.png";
            href = "https://${machinesSensitiveVars.MobileMainDevTablet.ipAddress}:${toString machinesSensitiveVars.MobileMainDevTablet.airDroidPort}";
            siteMonitor = "https://${machinesSensitiveVars.MobileMainDevTablet.ipAddress}:${toString machinesSensitiveVars.MobileMainDevTablet.airDroidPort}";
          }
          {
            category = "External Services";
            name = "deSEC";
            description = "Dynamic DNS Service";
            icon = "https://talk.desec.io/uploads/default/original/1X/21bb400aa6eda4c68f9a6824d4c4b65ada9462d1.jpeg";
            href = "https://desec.io/domains";
            siteMonitor = "https://desec.io";
          }
          {
            category = "External Services";
            name = "DuckDNS";
            description = "Dynamic DNS Service";
            icon = "duckdns";
            href = "https://www.duckdns.org/domains";
            siteMonitor = "https://www.duckdns.org";
          }
          {
            category = "External Services";
            name = "Tailscale";
            description = "Secure networks between devices";
            icon = "tailscale";
            href = "https://login.tailscale.com/admin/machines";
            siteMonitor = "https://login.tailscale.com";
          }
          {
            category = "External Services";
            name = "HealthChecks";
            description = "Cron Job Monitorings";
            icon = "https://healthchecks.io/static/img/logo.svg";
            href = "https://healthchecks.io/projects/fad147f3-3d1c-4a26-8a22-48dfd032b9f5/checks/";
            siteMonitor = "https://healthchecks.io";
          }
        ];
      };

      immich.enable = true;

      languagetool.enable = true;

      linkwarden = {
        enable = true;
        secretEnvironmentFile = config.age.secrets.linkwardenEnv.path;
        secretRestartTriggers = [ config.age.secrets.linkwardenEnv.file ];
      };

      loki.enable = true;

      ntfy-sh.enable = true;

      owntracks-recorder.enable = true;

      pairdrop.enable = false;

      paperless = {
        enable = true;
        passwordFile = config.age.secrets.paperlessPassword.path;
        secretEnvironmentFile = config.age.secrets.paperlessEnv.path;
        secretRestartTriggers = [
          config.age.secrets.paperlessPassword.file
          config.age.secrets.paperlessEnv.file
        ];
      };

      # professional
      dmarc-monitor = {
        enable = true;
        imap = {
          host = "${machinesSensitiveVars.OperatingCompany.dmarc.imapHost}";
          username = "${machinesSensitiveVars.OperatingCompany.dmarc.imapUsername}";
          passwordFile = config.age.secrets.dmarcImapPassword.path;
        };
      };

      matomo = {
        enable = true;
        enableConsole = true;
        noreplyEmailAddress = config.email.accounts.professional.fromAddress;
        homepage.category = "${machinesSensitiveVars.OperatingCompany.name}";
        cloudflared = {
          fqdn = "${machinesSensitiveVars.OperatingCompany.statsA.fqdn}";
          tunnelId = "${machinesSensitiveVars.OperatingCompany.statsA.tunnelId}";
          credentialsFile = config.age.secrets.matomoCloudflared.path;
        };
        secretRestartTriggers = [ config.age.secrets.matomoCloudflared.file ];
      };

      open-seo = {
        enable = true;
        secretEnvironmentFile = config.age.secrets.openSeoEnv.path;
        secretRestartTriggers = [ config.age.secrets.openSeoEnv.file ];
        homepage.category = "${machinesSensitiveVars.OperatingCompany.name}";
      };

      postiz = {
        enable = true;
        secretEnvironmentFile = config.age.secrets.postizEnv.path;
        # The decrypted file keeps its path. The encrypted source is a Nix path, its store path
        # follows the content.
        secretRestartTriggers = [ config.age.secrets.postizEnv.file ];
        homepage.category = "${machinesSensitiveVars.OperatingCompany.name}";
      };

      search-submission = {
        enable = true;
        siteUrl = machinesSensitiveVars.OperatingCompany.website.url;
        bingApiKeyFile = config.age.secrets.bingWebmasterApiKey.path;
        googleServiceAccountFile = config.age.secrets.searchConsoleServiceAccount.path;
        mailSender = config.email.accounts.professional.fromAddress;
        mailRecipient = "${machinesSensitiveVars.OperatingCompany.searchSubmission.mailRecipient}";
        homepage.category = "${machinesSensitiveVars.OperatingCompany.name}";
      };

      umami = {
        enable = true;
        appSecretFile = config.age.secrets.umamiAppSecretFile.path;
        trackerScriptName = "${machinesSensitiveVars.OperatingCompany.statsW.trackerScriptName}";
        collectApiEndpoint = "${machinesSensitiveVars.OperatingCompany.statsW.collectApiEndpoint}";
        replayScriptName = "${machinesSensitiveVars.OperatingCompany.statsW.replayScriptName}";
        recordApiEndpoint = "${machinesSensitiveVars.OperatingCompany.statsW.recordApiEndpoint}";
        preview.originToBlock = "${machinesSensitiveVars.OperatingCompany.statsW.previewOriginToBlock}";
        preview.refererToBlock = "${machinesSensitiveVars.OperatingCompany.statsW.previewRefererToBlock}";
        homepage.category = "${machinesSensitiveVars.OperatingCompany.name}";
        cloudflared = {
          fqdn = "${machinesSensitiveVars.OperatingCompany.statsW.fqdn}";
          tunnelId = "${machinesSensitiveVars.OperatingCompany.statsW.tunnelId}";
          credentialsFile = config.age.secrets.umamiCloudflared.path;
        };
        secretRestartTriggers = [
          config.age.secrets.umamiAppSecretFile.file
          config.age.secrets.umamiCloudflared.file
        ];
      };

      prometheus = {
        enable = true;
        fritzboxExporter.enable = true;
        telegram.credentialsFile = config.age.secrets.telegramCredentials.path;
        telegram.chatId = machinesSensitiveVars.MainServer.telegramChatId;
        watchdog = {
          enable = true;
          credentialsFile = config.age.secrets.watchdogPingUrlMainServer.path;
        };
        grafana.secretKeyFile = config.age.secrets.grafanaSecretKeyFile.path;
        grafana.adminPasswordFile = config.age.secrets.grafanaAdminPassword.path;
        secretRestartTriggers = [
          config.age.secrets.telegramCredentials.file
          config.age.secrets.watchdogPingUrlMainServer.file
          config.age.secrets.grafanaSecretKeyFile.file
          config.age.secrets.grafanaAdminPassword.file
        ];
        blackbox.hostSpecificTargets =
          [
            (homelabLib.blackbox.mkHttpTargetCritical "networking-router"
              "http://${machinesSensitiveVars.MainServer.defaultGateway}"
              "network"
            )
          ]
          ++ lib.optional config.services.tailscale.enable (
            homelabLib.blackbox.mkIcmpTargetCritical "tailscale_self"
              machinesSensitiveVars.MainServer.ipAddressTailscale
              "self"
          );
      };

      # enabled by prometheus.fritzboxExporter
      fritzbox-exporter = {
        secretEnvironmentFile = config.age.secrets.fritzboxExporterEnv.path;
        secretRestartTriggers = [ config.age.secrets.fritzboxExporterEnv.file ];
        usbStorageMetrics = false;
      };

      stirling-pdf.enable = false;
      bentopdf.enable = true;

      syncthing.enable = false;

      teslamate = {
        enable = true;
        secretEnvironmentFile = config.age.secrets.teslamateEnv.path;
        mqtt.passwordFile = config.age.secrets.teslamateMqttPassword.path;
        mqtt.readerPasswordFile = config.age.secrets.teslamateMqttReaderPassword.path;
        mqtt.exporterEnvironmentFile = config.age.secrets.teslamateMqttExporterEnv.path;
        secretRestartTriggers = [
          config.age.secrets.teslamateEnv.file
          config.age.secrets.teslamateMqttPassword.file
          config.age.secrets.teslamateMqttReaderPassword.file
          config.age.secrets.teslamateMqttExporterEnv.file
          config.age.secrets.grafanaSecretKeyFile.file
        ];
      };
      teslamate-grafana.secretKeyFile = config.age.secrets.grafanaSecretKeyFile.path;
      teslamate-abrp = {
        enable = true;
        secretEnvironmentFile = config.age.secrets.teslamateEnvABRP.path;
        secretRestartTriggers = [ config.age.secrets.teslamateEnvABRP.file ];
      };
      teslamate-telegram-bot = {
        enable = true;
        secretsFile = config.age.secrets.teslamateEnvTelegramBot.path;
        secretRestartTriggers = [ config.age.secrets.teslamateEnvTelegramBot.file ];
      };

      uptime-kuma.enable = false;

      vaultwarden = {
        enable = true;
        secretEnvironmentFile = config.age.secrets.vaultwardenEnv.path;
        secretRestartTriggers = [ config.age.secrets.vaultwardenEnv.file ];
      };
    };
  };
}
