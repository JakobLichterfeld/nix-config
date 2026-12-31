{
  config,
  lib,
  pkgs,
  machinesSensitiveVars,
  ...
}:
let
  hl = config.homelab;
in
{
  age.identityPaths = [ "/persist/ssh/age_pq" ];

  nixpkgs.config.packageOverrides = pkgs: {
    vaapiIntel = pkgs.vaapiIntel.override { enableHybridCodec = true; };
  };
  hardware = {
    enableRedistributableFirmware = true;
    cpu.intel.updateMicrocode = true;
    graphics = {
      enable = true;
      extraPackages = with pkgs; [
        intel-media-driver
        intel-vaapi-driver
        libva-vdpau-driver
        intel-compute-runtime # OpenCL filter support (hardware tonemapping and subtitle burn-in)
        vpl-gpu-rt # QSV on 11th gen or newer
      ];
    };
  };
  boot = {
    kernel.sysctl = {
      # increase the maximum send and the receive socket buffer size, see https://github.com/quic-go/quic-go/wiki/UDP-Buffer-Sizes#non-bsd
      "net.core.rmem_max" = 7500000; # The maximum receive socket buffer size in bytes.
      "net.core.wmem_max" = 7500000; # The maximum send socket buffer size in bytes
    };
    kernelParams = [
      "consoleblank=60"
      "acpi_enforce_resources=lax"
      "nvme_core.default_ps_max_latency_us=50000" # Set NVMe power state transition latency to 50ms for better resume from power saving
      # Cap the ZFS ARC at 8 GiB. The default c_max on this box is ~30 GiB
      # (RAM minus 1 GiB); nightly backup churn balloons the ARC toward
      # that limit and pushes idle service anon pages into the 4 GiB swap,
      # which then fills within a day. 8 GiB is above the ~6.5 GiB daytime
      # steady state, so only the backup ballooning is cut.
      "zfs.zfs_arc_max=8589934592"
    ];
    kernelModules = [
      "kvm-intel"
      "coretemp" # for CPU temperature sensors
      "jc42"
      "lm78"
      "xhci_pci"
      "ahci" # for SATA drives
      "nvme" # for NVMe drives
      "usb_storage" # for USB drives
      "r8169" # for the Realtek network card
      "sd_mod"
      "i2c_i801" # for i2c sensors
    ];
    blacklistedKernelModules = [
      #"i915" # disable the graphics driver, as it is a headless server, commenting out for HW decoding
      "snd_hda_intel" # disable the onboard audio driver, as it is a headless server
      "snd_sof_pci_intel_tgl" # disable the onboard audio driver, as it is a headless server
      "mei_me" # disable the Intel Management Engine driver, as it is not needed
      "mei" # disable the Intel Management Engine driver, as it is not needed
      "8250" # disable the serial port driver, as it is not needed
      "8250_serial" # disable the serial port driver, as it is not needed
    ];
  };
  networking = {
    useDHCP = false; # we use static IPs
    enableIPv6 = false; # we do not use IPv6 on this server
    networkmanager.enable = false;
    hostName = machinesSensitiveVars.MainServer.hostName;
    usePredictableInterfaceNames = true; # use predictable interface names to avoid issues with interface names changing on reboot
    interfaces = {
      enp1s0 = {
        ipv4.addresses = [
          {
            address = machinesSensitiveVars.MainServer.ipAddress;
            prefixLength = 24;
          }
        ];
      };
      # Uncomment the following lines if you want to enable the second network interface
      # This is currently disabled to prevent potential routing issues.
      # enp2s0 = {
      #   ipv4.addresses = [
      #     {
      #       address = machinesSensitiveVars.MainServer.ipAddress2;
      #       prefixLength = 24;
      #     }
      #   ];
      # };
    };
    nameservers = machinesSensitiveVars.MainServer.nameservers;
    defaultGateway = {
      address = machinesSensitiveVars.MainServer.defaultGateway;
      interface = "enp1s0";
    };
    hostId = machinesSensitiveVars.MainServer.hostId;
    firewall = {
      enable = true;
      allowPing = true;
    };
  };

  # The second onboard NIC (enp2s0) is present but unconfigured and has no link.
  # The node_exporter ethtool collector probes it every scrape and logs
  # "ethtool link info error ... no such device errno=19" because the link
  # settings cannot be retrieved while the interface is down. Exclude it from
  # the collector to silence the recurring error (host-specific, so kept here
  # rather than in the shared prometheus module).
  services.prometheus.exporters.node.extraFlags = lib.mkAfter [
    "--collector.ethtool.device-exclude=^enp2s0$"
  ];
  zfs-root = {
    boot = {
      partitionScheme = {
        biosBoot = "-part1";
        efiBoot = "-part3";
        swap = "-part5";
        bootPool = "-part2";
        rootPool = "-part4";
        cachePool = "-part6";
      };
      bootDevices = [ "nvme-FIKWOT_FN960_2TB_AA234330561" ];
      immutable = true;
      availableKernelModules = [
        "xhci_pci"
        "ahci"
        "nvme"
        "usb_storage"
        "sd_mod"
      ];
      removableEfi = true;
    };
  };
  imports = [
    ./filesystems
    #./backup
    ./homelab
    ./secrets
  ];

  virtualisation.docker.storageDriver = "overlay2";

  # The major version selects the data directory; change it only via pg_upgrade.
  services.postgresql.package = pkgs.postgresql_18;

  services.mover = {
    enable = true;
    cacheArray = hl.mounts.fast;
    backingArray = hl.mounts.slower;
    # user = config.homelab.user;
    # group = config.homelab.group;
    maxUsedPercentage = 60; # move data off the cache only once it is >60% *used* (not 60% free); lower this to flush sooner onto the parity-protected array
    excludedPaths =
      [
        ".DS_Store"
        ".cache"
      ]
      ++ lib.lists.optionals config.homelab.services.paperless.enable [
        config.homelab.services.paperless.consumptionDir
      ];
  };

  powerManagement = {
    enable = true;
    cpuFreqGovernor = "powersave";
    powertop.enable = false;
  };

  environment.systemPackages = with pkgs; [
    pciutils # A collection of programs for inspecting and manipulating configuration of PCI devices
    glances # Cross-platform curses-based monitoring tool
    hdparm # A tool to get/set ATA/SATA drive parameters under Linux
    hd-idle # Spins down external disks after a period of idle time
    hddtemp # Tool for displaying hard disk temperature
    smartmontools # Tools for monitoring the health of hard drives
    cpufrequtils # Tools to display or change the CPU governor settings
    gnumake
    gcc
    intel-gpu-tools # Tools for debugging the Intel graphics driver
    powertop # Analyze power consumption on Intel-based laptops
    nvme-cli # Command line interface for NVMe devices
  ];

  services.dns-updater = {
    enable = true;
    updateUrl = machinesSensitiveVars.dns.updateUrl;
    domain = "${config.homelab.baseDomain}";
    ipv4Address = machinesSensitiveVars.MainServer.ipAddressTailscale;
    # ipv6Address = machinesSensitiveVars.MainServer.ip6AddressTailscale; # currently disabled as we do not use IPv6
    ddnsTokenFile = config.age.secrets.ddnsToken.path;
  };

  services.tailscale-node = {
    enable = true;
    authKeyFile = config.age.secrets.tailscaleAuthKey.path;
  };

  services.tailscale-policy-check = {
    enable = true;
    dnsServerAddress = machinesSensitiveVars.MainServer.ipAddressTailscale;
    credentialsFile = config.age.secrets.tailscalePolicyCheckEnv.path;
  };

  email = {
    enable = true;
    fromAddress = machinesSensitiveVars.Mail.fromAddress;
    toAddress = machinesSensitiveVars.Mail.toAddress;
    smtpServer = machinesSensitiveVars.Mail.smtpServer;
    smtpUsername = machinesSensitiveVars.Mail.smtpUsername;
    smtpPasswordPath = config.age.secrets.smtpPassword.path;
    accounts.professional = {
      fromAddress = machinesSensitiveVars.OperatingCompany.mail.fromAddress;
      smtpServer = machinesSensitiveVars.OperatingCompany.mail.smtpServer;
      smtpPasswordPath = config.age.secrets.professionalSmtpPassword.path;
    };
  };

  services.nvme-thermal-management = {
    enable = true;
    thermalThresholdLower = 110; # Set TMT1 to 110°C, as this is the minimum allowed value for lower limit by this NVMe drive
    thermalThresholdUpper = 118; # Set TMT2 to 118°C, as this is the minimum allowed value for upper limit by this NVMe drive
  };

  services.deadman-ping = {
    enable = true;
    credentialsFile = config.age.secrets.deadmanPingEnvMainServer.path;
  };

  # Swap fills monotonically over uptime: the kernel only ever pages
  # anonymous memory back in on access, never proactively, so cold pages
  # from idle containers accumulate until a reboot. This reclaims them
  # without one. Guarded, not unconditional: swapoff must place the full
  # currently-swapped amount back into RAM, so it only runs when
  # MemAvailable covers that plus a 2 GiB margin -- the margin keeps page
  # cache and OOM headroom intact while pages stream back in, and absorbs
  # allocations happening between the check and the swapoff. If the guard
  # trips, the existing HostSwapIsFillingUp alert is the notification
  # path, no second one is added here.
  systemd.services.swap-reclaim = {
    description = "Reclaim swap by moving pages back to RAM if headroom allows";
    script = ''
      available=$(${pkgs.gawk}/bin/awk '/MemAvailable/{print $2}' /proc/meminfo)
      swapused=$(${pkgs.gawk}/bin/awk '/SwapTotal/{t=$2} /SwapFree/{f=$2} END{print t-f}' /proc/meminfo)
      if [ "$swapused" -eq 0 ]; then
        echo "no swap in use, nothing to do"
        exit 0
      fi
      margin=2097152 # 2 GiB in kB
      if [ "$available" -le "$((swapused + margin))" ]; then
        echo "insufficient headroom: available=''${available}kB swapused=''${swapused}kB margin=''${margin}kB, skipping"
        exit 0
      fi
      ${pkgs.util-linux}/bin/swapoff -a
      ${pkgs.util-linux}/bin/swapon -a
    '';
    serviceConfig = {
      Type = "oneshot";
      # The script runs with bash -e, so a failed swapoff would skip the
      # in-script swapon; ExecStopPost runs even then and re-enables swap.
      ExecStopPost = "${pkgs.util-linux}/bin/swapon -a";
    };
  };
  systemd.timers.swap-reclaim = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      # Must dodge both daytime usage and the 03:30-05:30 backup
      # swap-activity window.
      OnCalendar = "Sun 07:00:00";
      Persistent = false; # skip a missed run rather than firing at an unpredictable catch-up time
    };
  };
}
