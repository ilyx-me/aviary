{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

{

  config = {

    users = {
      groups = {
        "vu-minecraft-root".gid = 1966080;
        "vu-minecraft-minecraft".gid = 1967079; # container gid 999
      };
      users = {
        "vu-minecraft-root" = {
          isNormalUser = true;
          uid = 1966080;
          group = "vu-minecraft-root";
          shell = pkgs.shadow;
          home = "/var/empty";
        };
        "vu-minecraft-minecraft" = {
          isNormalUser = true;
          uid = 1967079; # container uid 999
          group = "vu-minecraft-minecraft";
          shell = pkgs.shadow;
          home = "/var/empty";
        };
      };
    };

    systemd.network.networks."40-ve-minecraft" = {
      matchConfig.Name = "ve-minecraft";
      addresses = [{
        Address = "172.16.30.0/31";
        Peer = "172.16.30.1/31";
        Broadcast = false;
      }];
      networkConfig = {
        LinkLocalAddressing = "no";
        IPv6AcceptRA = "no";
      };
    };

    networking = {
      firewall = {
        allowedTCPPorts = [ 25565 ];
        allowedUDPPorts = [ 19132 ];
      };
      nat.forwardPorts = [
        {
          sourcePort = 25565;
          proto = "tcp";
          destination = "172.16.30.1:25565";
        }
        {
          sourcePort = 19132;
          proto = "udp";
          destination = "172.16.30.1:19132";
        }
      ];
    };

    containers.minecraft = {
      autoStart = true;
      ephemeral = true;
      privateUsers = 1966080;
      extraFlags = [ "--private-users-ownership=map" ];
      privateNetwork = true;
      hostAddress = "172.16.30.0";
      localAddress = "172.16.30.1";

      bindMounts."minecraft-data" = {
        hostPath = "/srv/minecraft";
        mountPoint = "/srv/minecraft";
        isReadOnly = false;
      };

      config = { ... }: {

        _module.args = { inherit inputs; };
        imports = [
          inputs.nix-minecraft.nixosModules.minecraft-servers
        ];

        nixpkgs.overlays = [ inputs.nix-minecraft.overlay ];

        system.stateVersion = config.system.nixos.release;

        networking = {
          firewall.allowedTCPPorts = [ 25565 ];
          firewall.allowedUDPPorts = [ 19132 ];
          useHostResolvConf = lib.mkForce false; # https://github.com/NixOS/nixpkgs/issues/162686
        };

        services = {
          resolved.enable = true;

          minecraft-servers = {
            enable = true;
            eula = true;
            servers.papermc = {
              enable = true;
              package = pkgs.papermcServers.papermc-1_21_11;
              jvmOpts = "-Xms8G -Xmx8G -XX:+UseG1GC";
              serverProperties = {
                server-port = 25565;
                motd = "§eFully Healed! §fJK 😄";
                difficulty = 3;
                max-players = 10;
                white-list = true;
                online-mode = true;
                spawn-protection = 0;
                view-distance = 24;
                level-seed = "7565202949052331104";
              };
              # This does not automatically regenerate /srv/minecraft/papermc/whitelist.json
              whitelist = {
                user00 = "7653dfe3-f373-431a-941d-9cc4a0f192dc";
                user01 = "00000000-0000-0000-0009-01f5239d7633"; # Use https://cxkes.me/xbox/xuid hex for bedrock names
                user02 = "6871bcd9-9901-44fb-81e3-2f14ecdefe5f";
                user03 = "5f9c00d6-86e4-4210-9373-82ad8498c26d";
                user04 = "6280d57c-7aa0-4caf-bec4-906c7231e7e6";
              };
              operators = {
                user00 = {
                  uuid = "7653dfe3-f373-431a-941d-9cc4a0f192dc";
                  level = 3;
                  bypassesPlayerLimit = true;
                };
              };
              symlinks = {
                "plugins/ViaVersion.jar" = pkgs.fetchurl {
                  url = "https://hangarcdn.papermc.io/plugins/ViaVersion/ViaVersion/versions/5.11.0/PAPER/ViaVersion-5.11.0.jar";
                  sha256 = "sha256-idt2yOPmdCOPXu4rt6npor7roHYLvRuGSUd46KWlL3A=";
                };
                "plugins/Geyser-Spigot.jar" = pkgs.fetchurl {
                  url = "https://download.geysermc.org/v2/projects/geyser/versions/latest/builds/latest/downloads/spigot";
                  sha256 = "sha256-GP4NtpeIWFz80GHkjdw9wagVywg72RLtdRMwNZ+L0V4=";
                };
                "plugins/Floodgate-Spigot.jar" = pkgs.fetchurl {
                  # set auth-type to floodgate in /srv/minecraft/papermc/Geyser-Spigot/config.yml
                  url = "https://download.geysermc.org/v2/projects/floodgate/versions/latest/builds/latest/downloads/spigot";
                  sha256 = "sha256-RL25COL7T/G5dNUxPQSKYlohVVqYRM+4Ylapjo4ca9E=";
                };
              };
            };
          };
        };
      };
    };
  };
}
