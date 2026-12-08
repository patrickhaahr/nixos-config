{ self, ... }:
{
  flake.modules.nixos.homelab-homepage =
    { config, ... }:
    let
      domain = "homepage.${config.homelab.domain}";
      zazaDomain = self.nixosConfigurations.zaza.config.homelab.domain;
    in
    {
      services.homepage-dashboard = {
        enable = true;
        allowedHosts = domain;
        settings = {
          title = "Homepage";
          description = "Homelab dashboard";
          color = "slate";
          layout = {
            Media = { };
            Infrastructure = { };
            Utilities = { };
            Development = { };
          };
        };
        widgets = [
          {
            resources = {
              cpu = true;
              memory = true;
              disk = "/";
            };
          }
        ];
        bookmarks = [
          {
            Links = [
              {
                "Homepage Docs" = [
                  { href = "https://gethomepage.dev"; }
                ];
              }
            ];
          }
        ];
        services = [
          {
            Media = [
              {
                Jellyfin = {
                  href = "https://jellyfin.haahr.me";
                  icon = "jellyfin.png";
                  description = "Media server";
                };
              }
            ];
          }
          {
            Infrastructure = [
              {
                Immich = {
                  href = "https://immich.haahr.me";
                  icon = "immich.png";
                  description = "Photo library";
                };
              }
              {
                Vaultwarden = {
                  href = "https://vault.haahr.me";
                  icon = "vaultwarden.png";
                  description = "Password manager";
                };
              }
            ];
          }
          {
            Utilities = [
              {
                SearXNG = {
                  href = "https://searxng.${zazaDomain}";
                  icon = "searxng.png";
                  description = "Search";
                };
              }
              {
                qBittorrent = {
                  href = "https://qbittorrent.${config.homelab.domain}";
                  icon = "qbittorrent.png";
                  description = "Downloads";
                };
              }
              {
                Excalidraw = {
                  href = "https://draw.${config.homelab.domain}";
                  icon = "excalidraw.png";
                  description = "Whiteboard";
                };
              }
            ];
          }
          {
            Development = [
              {
                Forgejo = {
                  href = "https://forgejo.haahr.me";
                  icon = "forgejo.png";
                  description = "Git hosting";
                };
              }
              {
                Hermes = {
                  href = "https://hermes.${zazaDomain}";
                  icon = "si-openai.svg";
                  description = "Agent gateway";
                };
              }
              {
                OpenHome = {
                  href = "https://openhome.haahr.me";
                  icon = "home-assistant.png";
                  description = "Home automation API";
                };
              }
            ];
          }
        ];
      };

      systemd.services.homepage-dashboard.environment.HOSTNAME = "127.0.0.1";

      services.nginx.virtualHosts.${domain}.locations."/" = {
        proxyPass = "http://127.0.0.1:${toString config.services.homepage-dashboard.listenPort}";
        extraConfig = config.homelab.privateClientsOnly;
      };
    };

  perSystem =
    { lib, pkgs, ... }:
    let
      config = self.nixosConfigurations.lili.config;
      port = config.services.homepage-dashboard.listenPort;
      firewall = config.networking.firewall;
      failures =
        lib.optional (
          config.systemd.services.homepage-dashboard.environment.HOSTNAME != "127.0.0.1"
        ) "homepage does not listen on loopback"
        ++ lib.optional (
          lib.elem port firewall.allowedTCPPorts
          || lib.any (iface: lib.elem port iface.allowedTCPPorts) (lib.attrValues firewall.interfaces)
        ) "homepage's port ${toString port} is open in the firewall"
        ++ lib.optional (
          config.services.nginx.virtualHosts."homepage.${config.homelab.domain}".locations."/".extraConfig
          != config.homelab.privateClientsOnly
        ) "homepage admits more than private clients";
    in
    {
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        homelab-homepage-wiring =
          if failures == [ ] then
            pkgs.runCommand "homelab-homepage-wiring" { } "touch $out"
          else
            throw "homelab-homepage-wiring failed:\n${lib.concatStringsSep "\n" failures}";
      };
    };
}
