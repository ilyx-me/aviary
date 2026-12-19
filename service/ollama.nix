{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let

  inherit (builtins)
    readFile
    ;

  secrets = config.sops.secrets;

  ollamaDomain = readFile "${inputs.secrets}/container/ollama/ollama-cert-domain";
in
{
  config = {

    sops.secrets."ollama-cert-env" = {
      mode = "0400";
      owner = "acme";
      group = "acme";
    };

    environment.persistence."/persist".directories = [
      "/var/lib/acme"
    ];

    systemd.tmpfiles.rules = [
      "d /srv/models 0755 vu-ollama-ollama vu-ollama-ollama - - "
    ];

    users = {
      groups = {
        "vu-ollama-root".gid = 2621400;
        "vu-ollama-caddy".gid = 2621639; # container gid 239
        "vu-ollama-ollama".gid = 2622398; # container gid 998
      };
      users = {
        "vu-ollama-root" = {
          isNormalUser = true;
          uid = 2621400;
          group = "vu-ollama-root";
          shell = pkgs.shadow;
          home = "/var/empty";
        };
        "vu-ollama-caddy" = {
          isNormalUser = true;
          uid = 2621639;
          group = "vu-ollama-caddy"; # container uid 239
          shell = pkgs.shadow;
          home = "/var/empty";
        };
        "vu-ollama-ollama" = {
          isNormalUser = true;
          uid = 2622398; # container uid 998
          group = "vu-ollama-ollama";
          shell = pkgs.shadow;
          home = "/var/empty";
        };
      };
    };

    systemd.network.networks = {
      "40-ve-ollama" = {
        matchConfig.Name = "ve-ollama";
        addresses = [{
          Address = "172.16.0.0/31";
          Peer = "172.16.0.1/31";
          Broadcast = false;
        }];
        networkConfig = {
          LinkLocalAddressing = "no";
          IPv6AcceptRA = "no";
        };
      };
    };

    networking = {
      firewall.allowedTCPPorts = [ 443 ];
      nat.forwardPorts = [{
        sourcePort = 443;
        proto = "tcp";
        destination = "172.16.0.1:443";
      }];
      nftables.tables = {
        "ve-nat" = {
          family = "ip";
          content = ''
            chain postrouting {
                type nat hook postrouting priority srcnat; policy accept;
                iifname "ve-ollama" oifname "eno2" masquerade
            }
          '';
        };
        "ve-filter" = {
          family = "inet";
          content = ''
            chain forward {
                type filter hook forward priority filter; policy drop;

                ct state invalid drop
                ct state established,related accept

                iifname "tailscale0" ip daddr 172.16.0.1 tcp dport 443 accept
                iifname "ve-ollama" oifname "eno2" accept
            }
          '';
        };
      };
    };

    security.acme = {
      acceptTerms = true;
      certs."ollama" = {
        domain = ollamaDomain;
        email = readFile "${inputs.secrets}/container/ollama/ollama-cert-email";
        dnsProvider = "cloudflare";
        dnsResolver = "1.1.1.1:53";
        environmentFile = secrets."ollama-cert-env".path;
        postRun = ''
          rm -f fullchain-caddy.pem key-caddy.pem
          cp -Lv fullchain.pem fullchain-caddy.pem
          cp -Lv key.pem key-caddy.pem
          chown vu-ollama-caddy:vu-ollama-caddy /var/lib/acme/ollama/{fullchain-caddy,key-caddy}.pem
        '';
        reloadServices = [ "container@ollama.service" ];
      };
    };

    containers.ollama = {
      autoStart = true;
      ephemeral = true;
      privateUsers = 2621400;
      extraFlags = [ "--private-users-ownership=map" ];
      privateNetwork = true;
      hostAddress = "172.16.0.0";
      localAddress = "172.16.0.1";

      allowedDevices = [
        { node = "/dev/dri";              modifier = "rw"; }
        { node = "/dev/shm";              modifier = "rw"; }
        { node = "/dev/nvidia0";          modifier = "rw"; }
        { node = "/dev/nvidiactl";        modifier = "rw"; }
        { node = "/dev/nvidia-modeset";   modifier = "rw"; }
        { node = "/dev/nvidia-uvm";       modifier = "rw"; }
        { node = "/dev/nvidia-uvm-tools"; modifier = "rw"; }
      ];

      bindMounts = {
        "/run/opengl-driver" = { };
        "/dev/dri" = { };
        "/dev/shm" = { };
        "/dev/nvidia0" = { };
        "/dev/nvidiactl" = { };
        "/dev/nvidia-modeset" = { };
        "/dev/nvidia-uvm" = { };
        "/dev/nvidia-uvm-tools" = { };
        "/sys/module/nvidia" = { };
        "/sys/module/nvidia_drm" = { };
        "/sys/module/nvidia_modeset" = { };
        "/sys/module/nvidia_uvm" = { };

        "/srv/models".isReadOnly = false;
        "/var/lib/acme/ollama/fullchain-caddy.pem" = { };
        "/var/lib/acme/ollama/key-caddy.pem" = { };
      };

      config = { ... }: {
        imports = [ inputs.sops-nix.nixosModules.sops ];

        system.stateVersion = config.system.nixos.release;

        environment.enableAllTerminfo = true;

        hardware.nvidia = {
          open = true;
          package = config.boot.kernelPackages.nvidiaPackages.stable;
        };

        networking = {
          firewall.allowedTCPPorts = [ 443 ];
          useHostResolvConf = lib.mkForce false;
          nameservers = [ "1.1.1.1" "1.0.0.1" ];
        };

        services = {
          caddy = {
            enable = true;
            virtualHosts."${ollamaDomain}".extraConfig = ''
              reverse_proxy http://localhost:11434 {
                header_down X-Real-IP {http.request.remote}
                header_down X-Forwarded-For {http.request.remote}
              }
              tls /var/lib/acme/ollama/fullchain-caddy.pem /var/lib/acme/ollama/key-caddy.pem {
                protocols tls1.3
              }
            '';
          };
          ollama = {
            enable = true;
            package = pkgs.ollama-cuda;
            user = "ollama";
            group = "ollama";
            host = "0.0.0.0";
            port = 11434;
            environmentVariables = {
              OLLAMA_CONTEXT_LENGTH = "97280";
              OLLAMA_KV_CACHE_TYPE = "q4_0";
              OLLAMA_FLASH_ATTENTION = "1";

              # 26.11 GPU detection regression?
              # cuda_v13/libggml-cuda.so can't find libggml-base.so.0 one directory up
              LD_LIBRARY_PATH = "${pkgs.ollama-cuda}/lib/ollama";
            };
            modelsDir = "/srv/models";
          };
        };
      };
    };
  };
}
