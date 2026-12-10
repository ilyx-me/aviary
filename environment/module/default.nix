{
  config,
  inputs,
  lib,
  pkgs,
  utils,
  ...
}:

let
  inherit (builtins)
    readFile
    pathExists
    ;

  inherit (lib)
    foldl'
    listToAttrs
    mkDefault
    mkForce
    mkIf
    mkOption
    nameValuePair
    optional
    sortOn
    ;

  inherit (lib.attrsets)
    attrsToList
    ;

  inherit (lib.types)
    bool
    nullOr
    str
    ;

  inherit (pkgs)
    writeShellScript
    ;

  inherit (utils)
    escapeSystemdPath
    ;

  host = config.networking.hostName;

  # UID keys for user map lookups and sops secret references
  adminUid = "999";

  # True when running under `nixos-rebuild` test / runNixOSTest
  isTest = config.system.nixos.variant_id == "test";

  # Shared DHCP/wireless network definitions, applied to both
  # boot.initrd.systemd.network and systemd.network.
  networks = {
    "99-ethernet-default-dhcp" = {
      matchConfig = {
        Kind = "!*";
        Type = "ether";
      };
      networkConfig = {
        DHCP = "yes";
        IPv6PrivacyExtensions = "kernel";
      };
    };
    "99-wireless-client-dhcp" = {
      matchConfig.WLANInterfaceType = "station";
      networkConfig = {
        DHCP = "yes";
        IPv6PrivacyExtensions = "kernel";
      };
      dhcpV4Config.RouteMetric = 1025;
      ipv6AcceptRAConfig.RouteMetric = 1025;
    };
  };

  pcr15 = config.aviary.pcr15;

  secrets = config.sops.secrets;
  secretsName = config.aviary.secrets;

  # Drive name resolved once, reused for both luks device paths
  driveSuffix =
    if pathExists /tmp/aviaryInstall/egg-drive-name then
      readFile /tmp/aviaryInstall/egg-drive-name
    else
      host;

  deviceDiskPrimary = "disk-primary-luks-${driveSuffix}";
  deviceMapperPrimary = "disk-primary-luks-btrfs-${driveSuffix}";

  cryptsetupEarlyExecStart = writeShellScript "cryptsetup-early.sh" (
    readFile ../../script/systemd/cryptsetupEarly.sh
  );

  impermanenceExecStart = writeShellScript "impermanence.sh" (
    readFile ../../script/systemd/impermanence.sh
  );

  pcrExecStart = writeShellScript "pcr15-check.sh" (
    readFile ../../script/systemd/pcr15Check.sh
  );

  tpmAutoEnrollExecStart = writeShellScript "tpm-auto-enroll.sh" (
    readFile ../../script/systemd/tpmAutoEnroll.sh
  );

  wpaExecStart = writeShellScript "initrdwificonnect" (
    readFile ../../script/systemd/initrdwifi.sh
  );

  systemdPath = config.boot.initrd.systemd.package;

  u1904693245-chicken = readFile "${inputs.secrets}/1904693245/chicken-ssh-user-pub";
  u1904693245-ibis = readFile "${inputs.secrets}/1904693245/ibis-ssh-user-pub";

in
{

  options.aviary = {

    graphical = mkOption {
      type = bool;
      default = false;
      example = true;
      description = "Graphical environment flag";
    };

    # All credit for cryptsetup pcr15 check goes to patrick
    # https://forge.lel.lol/patrick/nix-config/src/branch/master/modules/ensure-pcr.nix
    pcr15 = mkOption {
      type = nullOr str;
      default = null;
      example = "6214de8c3d861c4b451acc8c4e24294c95d55bcec516bbf15c077ca3bffb6547";
      description = ''
        The expected value of PCR 15 after all luks partitions have been unlocked
        Should be a 64 character hex string as output by the sha256 field of
        'systemd-analyze pcrs 15 --json=short'
        If set to null (the default) it will not check the value.
        If the check fails the boot will abort and you will be dropped into an
        emergency shell, if enabled.
        In emergency shell type:
        'systemctl disable check-pcrs'
        'systemctl default'
        to continue booting
      '';
    };

    uID = mkOption {
      type = nullOr str;
      default = null;
      example = "00";
      description = "Aviary user ID for primary system user";
    };

    primaryUuid = mkOption {
      type = nullOr str;
      default = null;
      example = "XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX";
      description = "Kanidm uuid for the primary system user";
    };

    primaryGid = mkOption {
      type = nullOr str;
      default = null;
      example = 1904693246;
      description = "Kanidm gid for the primary system user";
    };

    secrets = {

      hash = mkOption {
        type = str;
        default = host + "-hash";
        example = "hostname-hash";
        description = "SOPS-Nix secret storing the password hash for the recovery user";
      };

      luksRecovery = mkOption {
        type    = str;
        default = host + "-luks";
        example = "hostname-luks";
        description = "SOPS-Nix secret storing a TPM LUKS unlock key";
      };

      ssh = mkOption {
        type = str;
        default = host + "-ssh";
        example = "hostname-ssh";
        description = "SOPS-Nix secret storing the recovery SSH private key";
      };

      st = mkOption {
        type = str;
        default = host + "-st-key";
        description = "SOPS-Nix secret storing the syncthing key.pem";
      };

      sshPub = mkOption {
        type = str;
        default = host + "-ssh-pub";
        example = "hostname-ssh-pub";
        description = "Private file storing the recovery SSH public key";
      };

      ts = mkOption {
        type = str;
        default = host + "-ts";
        example = "hostname-ts";
        description = "SOPS-Nix secret storing tailscale key";
      };

      tsInitrd = mkOption {
        type = str;
        default = host + "-ts-initrd";
        example = "hostname-ts-initrd";
        description = "Private file storing tailscale initrd key";
      };
    };
  };

  config = {

    # ---------------------------------------------------------------------
    # Base
    # ---------------------------------------------------------------------

    documentation.doc.enable = false;
    hardware.enableAllFirmware = true;
    nix.channel.enable = false;

    nix = {
      settings = {
        accept-flake-config = true;
        experimental-features = [
          "nix-command"
          "flakes"
        ];
        trusted-users = [
          "root"
          "${config.users.users.${adminUid}.name}"
          "@wheel"
        ];
      };
    };

    nixpkgs.config = mkIf (!isTest) {
      allowUnfree = true;
    };

    system.stateVersion = mkDefault config.system.nixos.release;

    fileSystems."/persist".neededForBoot = true;

    environment = {
      enableAllTerminfo = true;
      defaultPackages = [ ]; # Defaults to [ pkgs.perl, pkgs.rsync, pkgs.strace ]
      systemPackages = with pkgs; [
        age
        btop
        disko
        efitools
        jq
        linux-firmware
        nix-your-shell
        nixos-anywhere
        rsync
        sbctl
        sbsigntool
        shpool
        sops
        tio
      ];

      # Impermanence mounts - includes /var/lib/tailscale so the tailscale
      # daemon state survives across reboots.
      persistence."/persist" = {
        hideMounts = true;

        directories = [
          "/etc/nixos"
          "/srv"
          "/var/cache/kanidm-unixd"
          "/var/log"
          "/var/lib/kanidm-unixd"
          "/var/lib/nixos"
          "/var/lib/systemd/coredump"
          "/var/lib/tailscale"
        ];

        files = [
          "/etc/machine-id"
          "/etc/ssh/ssh_host_ed25519_key"
          "/var/keys/age_host_key"
        ];
      };
    };

    # ---------------------------------------------------------------------
    # Security
    # ---------------------------------------------------------------------

    security = {
      sudo.enable = false;
      doas = {
        enable = true;
        extraRules = [
          {
            groups = [ "wheel" ];
            keepEnv = true;
            persist = true;
          }

          {
            users = [ config.users.users.${adminUid}.name ];
            keepEnv = true;
            noPass = true;
          }
        ];
      };
    };

    # ---------------------------------------------------------------------
    # sops / secrets
    # ---------------------------------------------------------------------

    sops = {
      age.keyFile = "/persist/var/keys/age_host_key";
      defaultSopsFile = lib.mkDefault "${inputs.secrets}/${host}.yaml";

      secrets = {

        ${secretsName.luksRecovery} = {
          mode = "0400";
          owner = "root";
          group = "root";
        };

        ${secretsName.ssh} = mkForce {
          mode = "0400";
          owner = config.users.users.${adminUid}.name;
          group = "admins";
          path = "/home/${adminUid}/.ssh/id_ed25519";
        };

        ${secretsName.st} = mkIf (config.aviary.primaryGid != null) {
          mode = "0400";
          owner = "root";
          group = "syncthing";
        };

        ${secretsName.hash} = {
          neededForUsers = true;
          mode = "0440";
          owner = "root";
          group = "admins";
        };

        "${secretsName.ts}" = {
          mode = "0440";
          owner = config.users.users.${adminUid}.name;
          group = "admins";
        };
      };
    };

    # ---------------------------------------------------------------------
    # i18n / networking base
    # ---------------------------------------------------------------------

    i18n = {
      defaultLocale = "en_US.UTF-8";

      # LC_MEASUREMENT does not follow defaultLocale for US-style units
      extraLocaleSettings.LC_MEASUREMENT = "en_US.UTF-8";
    };

    networking = {
      useDHCP = false;
      nftables.enable = true;
      firewall.allowedTCPPorts = [ 22 ];
    };

    # ---------------------------------------------------------------------
    # boot.initrd (merged from what was previously service/default.nix)
    # ---------------------------------------------------------------------

    boot.initrd = {

      availableKernelModules = [
        "ccm"
        "ctr"
        "tun"
        "nft_chain_nat"
      ];

      network = {
        enable = true;

        ssh = {
          enable = true;
          extraConfig = "HostKey /etc/ssh/ssh_host_ed25519_key";
          authorizedKeys = config.users.users.${adminUid}.openssh.authorizedKeys.keys;
          ignoreEmptyHostKeys = true; # We're deploying keys out of band.
          port = 2222; # prevents clients from throwing MITM error.
        };
      };

      systemd = {

        enable = true;

        packages = [
          pkgs.wpa_supplicant
          pkgs.tailscale
          pkgs.openssh
        ];
        initrdBin = [
          pkgs.wpa_supplicant
          pkgs.tailscale
          pkgs.openssh
        ];

        users.root.shell = "/bin/systemd-tty-ask-password-agent";

        tmpfiles.settings = {

          # Copy the ts key into initrd.
          #
          # This exposes the key to everyone on the system via nix store or
          # anyone with physical access to the system which is why we use a
          # different tailscale key from the main system and
          # ENSURE THIS KEY IS COMPLETELY LOCKED DOWN VIA TAILSCALE ACLS.
          "20-ts"."/run/secretsInitrd/ts-initrd".f = {
            group = "root";
            mode = "0400";
            user = "root";
            argument =
              if isTest then
                readFile "${inputs.secrets-test}/${host}/${host}-ts-initrd"
              else if (config.aviary.primaryGid != null) then
                readFile "${inputs.secrets}/${config.aviary.primaryGid}/${host}-ts-initrd"
              else
                readFile "${inputs.secrets}/${host}/${host}-ts-initrd";
          };
        };

        network = {
          enable = true;

          links."10-wifi" = {
            matchConfig.Type = "wlan";
            linkConfig.Name = "wifi0";
          };

          networks = networks // {
            "20-tailscale" = {
              matchConfig.Name = config.services.tailscale.interfaceName;
              linkConfig = {
                Unmanaged = true;
                ActivationPolicy = "manual";
              };
            };
          };
        };

        targets.cryptsetup.wants = [ "wpa_supplicant-initrd.service" ];

        services = {

          systemd-ask-password-console.wantedBy = [ "cryptsetup.target" ];

          "check-pcrs" = mkIf (pcr15 != null) {
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              ExecStart = "${pcrExecStart} ${pcr15}";
            };
            unitConfig.DefaultDependencies = "no";
            after = [ "cryptsetup.target" ];
            before = [ "sysroot.mount" ];
            requiredBy = [ "sysroot.mount" ];
          };

          "impermanence" = {
            unitConfig.DefaultDependencies = "no";
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              ExecStart = "${impermanenceExecStart} ${deviceMapperPrimary}";
            };
            after = [ "systemd-makefs@dev-mapper-${escapeSystemdPath deviceMapperPrimary}.service" ]; # For runNixOSTest
            before = [ "sysroot.mount" ];
            wants = [ "systemd-makefs@dev-mapper-${escapeSystemdPath deviceMapperPrimary}.service" ]; # For runNixOSTest
            wantedBy = [ "cryptsetup.target" ];
          };

          "systemd-cryptsetup-early" = {
            unitConfig = {
              Description = "Early cryptography setup for ${deviceMapperPrimary}";
              DefaultDependencies = "no";
              IgnoreOnIsolate = true;
              Conflicts = [ "umount.target" ];
              BindsTo = [
                "dev-disk-${escapeSystemdPath "by-partlabel"}-${escapeSystemdPath deviceDiskPrimary}.device"
              ];
            };
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              TimeoutSec = "infinity";
              KeyringMode = "shared";
              OOMScoreAdjust = 500;
              ImportCredential = "cryptsetup.*";
              ExecStart = "${cryptsetupEarlyExecStart} ${systemdPath} ${deviceMapperPrimary} ${deviceDiskPrimary} discard,headless,tpm2-device=auto,tpm2-measure-pcr=yes";
            };
            after = [
              "cryptsetup-pre.target"
              "systemd-udevd-kernel.socket"
              "dev-disk-${escapeSystemdPath "by-partlabel"}-${escapeSystemdPath deviceDiskPrimary}.device"
            ]
            ++ (optional config.boot.initrd.systemd.tpm2.enable "systemd-tpm2-setup-early.service");
            before = [
              "blockdev@dev-mapper-${deviceMapperPrimary}.target"
              "cryptsetup.target"
              "umount.target"
              "wpa_supplicant-initrd.service"
            ];
            wants = [ "blockdev@dev-mapper-${deviceMapperPrimary}.target" ];
            requiredBy = [
              "sysroot.mount"
              "wpa_supplicant-initrd.service"
            ];
          };

          sshd = {
            wantedBy = [ "systemd-ask-password-console.service" ];
            preStart = ''
              ssh-keygen -t ed25519 -f /etc/ssh/ssh_host_ed25519_key -N "" -q
            '';
          };

          "wpa_supplicant@".enable = false;

          "wpa_supplicant-initrd" = {
            description = "WPA supplicant daemon (for interface wifi0)";
            before = [ "network.target" ];
            wants = [ "network.target" ];
            wantedBy = [ "multi-user.target" ];

            serviceConfig = {
              ExecStart =
                if pathExists /tmp/egg-drive-name then
                  "${wpaExecStart} disk-primary-luks-btrfs-${readFile /tmp/egg-drive-name}"
                else
                  "${wpaExecStart} disk-primary-luks-btrfs-${host}";
              TimeoutStartSec = 0;
              Type = "notify";
              NotifyAccess = "main";
            };

            unitConfig.DefaultDependencies = false;
          };

          # Initrd tailscale daemon. Post-boot is driven from the systemd
          # block below (see systemd.services.tailscaled).
          tailscaled = {
            wantedBy = [ "cryptsetup.target" ];
            unitConfig.DefaultDependencies = false;
            serviceConfig = {
              LogLevelMax = "notice";
              TimeoutSec = "infinity";
              Environment = [
                "PORT=${toString config.services.tailscale.port}"
                "FLAGS=\"--tun ${config.services.tailscale.interfaceName}\""
              ];
            };
            postStart = ''
              authKey="$(cat /run/secretsInitrd/ts-initrd)"
              tailscale up -authkey "$authKey"
            '';
            preStop = "${pkgs.tailscale}/bin/tailscale logout";
          };
        }
        // (listToAttrs (
          foldl' (
            acc: attrs:
            [
              (nameValuePair "systemd-cryptsetup@${escapeSystemdPath attrs.name}" {
                overrideStrategy = "asDropin";

                after = [
                  "wpa_supplicant-initrd.service"
                ]
                ++ optional (acc != [ ]) "${(builtins.head acc).name}.service";

                before = [ "impermanence.service" ];

                requiredBy = [ "impermanence.service" ];
                requires = [ "wpa_supplicant-initrd.service" ];

                wants = [ "network-online.target" ];
              })
            ]
            ++ acc
          ) [ ] (sortOn (x: x.name) (attrsToList config.boot.initrd.luks.devices))
        ));

        storePaths = [
          impermanenceExecStart
          cryptsetupEarlyExecStart
          pcrExecStart
          wpaExecStart
        ];
      };
    };

    # ---------------------------------------------------------------------
    # Post-boot systemd (services + networkd)
    # ---------------------------------------------------------------------

    systemd = {
      enableEmergencyMode = false;
      tmpfiles.rules = [
        "d /home/${adminUid} 0700 ${config.users.users.${adminUid}.name} admins - -"
        "d /home/${adminUid}/.ssh 0700 ${config.users.users.${adminUid}.name} admins - -"
        "L /home/${config.users.users.${adminUid}.name} 0777 root root - /home/${adminUid}"
      ] ++ optional (config.aviary.primaryGid != null)
        "d /home/${config.aviary.primaryUuid} 0750 ${config.aviary.primaryGid} ${config.aviary.primaryGid} - -";

      network = {
        enable = true;
        networks = networks;
        wait-online.anyInterface = true;
      };

      services = {

        "tpm-auto-enroll" = {
          after = [ "multi-user.target" ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${tpmAutoEnrollExecStart} ${pkgs.systemd} ${host}";
          };
          unitConfig.ConditionPathExists = "/var/lib/sbctl/keys";
        };

        kanidm-unixd = {
          before = [ "getty.target" "greetd.service" ];
          wants = [ "getty.target" "greetd.service" ];
        };

        "hjem-activate@" = {
          after = [ "kanidm-unixd.service" ];
          before = [ "getty.target" "greetd.service" ];
          wants = [ "kanidm-unixd.service" "getty.target" "greetd.service" ];
        };

        syncthing.after = [ "kanidm-unixd.service" ];

        # Main drop-in for `tailscaled.service` (provided by nixpkgs tailscale module).
        tailscaled = {
          after = [ "systemd-networkd.service" ];
          serviceConfig.LogLevelMax = "notice";
        };

        # Separate small unit to give tailscaled a moment before login services
        # start, so users see a connected state.
        tailscaled-autoconnect = {
          before = [ "kanidm-unixd.service" "getty.target" "greetd.service" ];
          wants = [ "kanidm-unixd.service" "getty.target" "greetd.service" ];
          serviceConfig = {
            TimeoutSec = 5;
            RemainAfterExit = true;
          };
        };
      };
    };

    # ---------------------------------------------------------------------
    # Services (post-boot)
    # ---------------------------------------------------------------------

    services = {

      fwupd.enable = true;
      timesyncd.enable = false;

      # Prevent https://github.com/tailscale/tailscale/issues/4254
      resolved.enable = true;

      tailscale = {
        enable = true;
        authKeyFile = secrets.${secretsName.ts}.path;
        useRoutingFeatures = "client";
      };

      openssh = {
        enable = true;
        ports = [ 22 ];
        settings = {
          PasswordAuthentication = false;
          PubkeyAuthentication = true;
          KbdInteractiveAuthentication = false;
          UseDns = true;
          UsePAM = true;
          PermitEmptyPasswords = false;
          PermitRootLogin = "no";
          GSSAPIAuthentication = false;
          KerberosAuthentication = false;
        };

        hostKeys = [
          {
            path = "/etc/ssh/ssh_host_ed25519_key";
            type = "ed25519";
          }
        ];
      };

      kanidm = {

        package = pkgs.kanidmWithSecretProvisioning_1_12;

        client = {
          enable = true;
          settings.uri =
            if isTest then
              "https://idm.example.invalid"
            else
              "https://${readFile "${inputs.secrets}/container/kanidm/kanidm-cert-domain"}";
        };

        unix = {
          enable = true;
          sshIntegration = true;
          settings = {
            default_shell = "${pkgs.fish}/bin/fish";
            kanidm = {
              pam_allowed_login_groups = [ "users" "admins" ];
              map_group = [
                {
                  local = "wheel";
                  "with" = "admins";
                }
                {
                  local = "syncthing";
                  "with" = "users";
                }
              ];
            };
          };
        };
      };

      "ntpd-rs" = {
        enable = true;
        settings.observability.log-level = "warn";
      };

      syncthing = mkIf (config.aviary.primaryGid != null) {
        enable = true;
        key = "${secrets.${secretsName.st}.path}";
        cert = "${inputs.secrets}/${config.aviary.primaryGid}/${host}-st-cert";
        # Syncthing supports Unix Sockets for GUI+API but the Noctalia plugin does not
        # guiAddress = "${config.hjem.users.${config.aviary.primaryGid}.directory}/.config/syncthing/st.socket";
        user = config.aviary.primaryGid;
        group = config.aviary.primaryGid;
        dataDir = config.hjem.users.${config.aviary.primaryGid}.directory;
        overrideDevices = true;
        overrideFolders = true;
        settings.folders = {
          "Documents".path = "~/Documents";
          "Music".path = "~/Music";
          "Pictures" = {
            path = "~/Pictures";
            ignorePatters = [
              "Wallpapers/Dark/default.png"
              "Wallpapers/Light/default.png"
            ];
          };
          "Templates".path = "~/Templates";
          "Videos".path = "~/Videos";
        };
      };
    };

    # ---------------------------------------------------------------------
    # Users + programs
    # ---------------------------------------------------------------------

    users = {

      groups."admins" = { };
      groups."syncthing" = { };
      mutableUsers = false;
      defaultUserShell = pkgs.fish;

      users = {

        root = {
          description = mkForce "root";
        };

        ${adminUid} = {
          isSystemUser = true;
          name = "admin";
          description = "Admin";
          extraGroups = [ "wheel" ];
          group = "admins";
          useDefaultShell = true;
          hashedPasswordFile = secrets.${secretsName.hash}.path;
          openssh.authorizedKeys.keys =
            if isTest then
              [ "none" ]
            else
              [
                u1904693245-chicken
                u1904693245-ibis
              ];
          home = "/home/${adminUid}";
        };
      };
    };

    programs = {
      fish = {
        enable = true;
        interactiveShellInit = ''
          set -g fish_greeting
          nix-your-shell fish | source
        '';
      };
      git = {
        enable = true;
        config.safe.directory = [
          "/home/${adminUid}/aviary"
        ] ++ optional (config.aviary.primaryGid != null)
          "/home/${config.aviary.primaryUuid}/aviary";
      };
      nano.enable = false;
      neovim = {
        enable = true;
        defaultEditor = true;
        viAlias = true;
        vimAlias = true;
      };

      # Prevent GUI for inputting SSH credentials
      ssh.askPassword = "";
    };

    # ---------------------------------------------------------------------
    # Hjem
    # ---------------------------------------------------------------------

    hjem = mkIf (config.aviary.primaryGid != null) {
      clobberByDefault = true;
      users = {
        ${config.aviary.primaryGid} = {
          externalIdp = true;
          directory = "${config.users.defaultUserHome}/${config.aviary.primaryUuid}";
        };
      };
    };
  };
}
