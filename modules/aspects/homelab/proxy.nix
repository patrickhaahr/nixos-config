{ self, ... }:
{

  flake.modules.nixos.homelab-proxy =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.homelab) domain;
      zone = "haahr.me";
      keptNames = lib.filter (name: lib.hasSuffix ".${zone}" name && !lib.hasSuffix ".${domain}" name) (
        lib.attrNames config.services.nginx.virtualHosts
      );
      propagationWaitFlag =
        if lib.versionAtLeast pkgs.lego.version "5" then
          "--dns.propagation.wait"
        else
          "--dns.propagation-wait";
    in
    {
      imports = [ self.modules.nixos.sops ];

      options.homelab = {
        domain = lib.mkOption {
          type = lib.types.str;
          default = "${config.networking.hostName}.${zone}";
          readOnly = true;
          description = "Domain under which this host's homelab services are named, covered by its wildcard certificate.";
        };

        monitored = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Whether zaza scrapes this host, alerts when it is down or a data disk is unmounted, and watches its backup's age. Off for a host not yet in service.";
        };

        privateClientsOnly = lib.mkOption {
          type = lib.types.lines;
          default = ''
            allow 10.0.0.0/8;
            allow 172.16.0.0/12;
            allow 192.168.0.0/16;
            allow 100.64.0.0/10;
            allow 127.0.0.0/8;
            allow fc00::/7;
            allow fe80::/10;
            allow ::1;
            deny all;
          '';
          readOnly = true;
          description = "nginx access rules that admit only LAN, tailnet and loopback clients.";
        };
      };

      options.services.nginx.virtualHosts = lib.mkOption {
        type = lib.types.attrsOf (
          lib.types.submodule {
            useACMEHost = lib.mkDefault domain;
            forceSSL = lib.mkDefault true;
          }
        );
      };

      config = {
        sops.secrets.cloudflare_dns_api_token = { };

        security.acme = {
          acceptTerms = true;
          defaults.email = lib.mkDefault "traefik@haahr.me";
          certs.${domain} = {
            domain = "*.${domain}";
            extraDomainNames = keptNames;
            dnsProvider = "cloudflare";

            extraLegoFlags = [
              propagationWaitFlag
              "120s"
            ];
            credentialFiles.CF_DNS_API_TOKEN_FILE = config.sops.secrets.cloudflare_dns_api_token.path;
            group = config.services.nginx.group;
          };
        };

        services.nginx = {
          enable = true;
          recommendedProxySettings = true;
          recommendedTlsSettings = true;
          recommendedGzipSettings = true;
          recommendedOptimisation = true;
        };

        networking.firewall.allowedTCPPorts = [
          80
          443
        ];
      };
    };
}
