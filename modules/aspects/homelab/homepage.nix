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
      unit = config.systemd.services.homepage-dashboard;
      port = config.services.homepage-dashboard.listenPort;
      vhost = config.services.nginx.virtualHosts."homepage.lili.haahr.me";
      firewall = config.networking.firewall;
      portOpen =
        lib.elem port firewall.allowedTCPPorts
        || lib.any (iface: lib.elem port iface.allowedTCPPorts) (lib.attrValues firewall.interfaces);
      servicesYaml = config.environment.etc."homepage-dashboard/services.yaml".source;
      bookmarksYaml = config.environment.etc."homepage-dashboard/bookmarks.yaml".source;
      dockerYaml = config.environment.etc."homepage-dashboard/docker.yaml".source;
    in
    {
      checks = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        homelab-homepage-wiring = pkgs.runCommand "homelab-homepage-wiring" { } ''
          test '127.0.0.1' = '${unit.environment.HOSTNAME}'
          test 'homepage.lili.haahr.me' = '${unit.environment.HOMEPAGE_ALLOWED_HOSTS}'
          test '8082' = '${unit.environment.PORT}'
          test 'false' = '${builtins.toJSON portOpen}'

          test 'lili.haahr.me' = '${vhost.useACMEHost}'
          test 'true' = '${builtins.toJSON vhost.forceSSL}'
          test 'http://127.0.0.1:8082' = '${vhost.locations."/".proxyPass}'
          grep -F 'allow 100.64.0.0/10;' <<<'${vhost.locations."/".extraConfig}'
          grep -F 'deny all;' <<<'${vhost.locations."/".extraConfig}'

          for url in \
            https://jellyfin.haahr.me \
            https://immich.haahr.me \
            https://vault.haahr.me \
            https://searxng.zaza.haahr.me \
            https://qbittorrent.lili.haahr.me \
            https://draw.lili.haahr.me \
            https://forgejo.haahr.me \
            https://hermes.zaza.haahr.me \
            https://openhome.haahr.me
          do
            grep -F "$url" '${servicesYaml}'
          done

          for dead in \
            wishlist \
            pandora \
            search.haahr.me \
            draw.haahr.me \
            qbittorrent.haahr.me \
            hermes.haahr.me
          do
            ! grep -iF "$dead" '${servicesYaml}'
          done

          grep -F 'https://gethomepage.dev' '${bookmarksYaml}'
          ! grep -iF 'caddy' '${bookmarksYaml}'
          ! grep -F 'docker.sock' '${dockerYaml}'

          touch "$out"
        '';
      };
    };
}
