{ self, ... }:
{
  flake.modules.nixos.homelab-homepage =
    { config, ... }:
    let
      domain = "homepage.${config.homelab.domain}";
      zazaDomain = self.nixosConfigurations.zaza.config.homelab.domain;
      inherit (import ./backup/_shared.nix { inherit self; }) nodeJob;
      metric = label: type: query: {
        inherit label query;
        format.type = type;
      };
      hostCard = host: job: extraMetrics: {
        ${host} = {
          href = "https://node-exporter.${self.nixosConfigurations.${host}.config.homelab.domain}";
          icon = "mdi-server";
          widget = {
            type = "prometheusmetric";
            url = "https://prometheus.${zazaDomain}";
            metrics = [
              (metric "CPU" "percent"
                ''100 * (1 - avg(rate(node_cpu_seconds_total{mode="idle",job="${job}"}[5m])))''
              )
              (metric "Memory free" "bytes" ''node_memory_MemAvailable_bytes{job="${job}"}'')
              (metric "/ free" "bytes" ''node_filesystem_avail_bytes{job="${job}",mountpoint="/"}'')
            ]
            ++ extraMetrics;
          };
        };
      };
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
            Hosts = {
              style = "row";
              columns = 3;
            };
            Media = { };
            Infrastructure = { };
            Monitoring = { };
            Home = { };
            Utilities = { };
            Development = { };
          };
        };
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
            Hosts = [
              (hostCard "zaza" "node" [
                (metric "Backup free" "bytes"
                  ''node_filesystem_avail_bytes{job="node",mountpoint="${self.nixosConfigurations.zaza.config.dataDisks.partitions.backup.mountPoint}"}''
                )
              ])
              (hostCard "lili" (nodeJob "lili") [
                (metric "HDD free" "bytes"
                  ''node_filesystem_avail_bytes{job="${nodeJob "lili"}",mountpoint="${dirOf config.homelab.mediaTree}"}''
                )
              ])
              (hostCard "vivi" (nodeJob "vivi") [ ])
            ];
          }
          {
            Media = [
              {
                Jellyfin = {
                  href = "https://jellyfin.haahr.me";
                  icon = "jellyfin.png";
                  description = "Media server";
                };
              }
              {
                Seerr = {
                  href = "https://seerr.${config.homelab.domain}";
                  icon = "seerr.png";
                  description = "Requests";
                };
              }
              {
                Sonarr = {
                  href = "https://sonarr.${config.homelab.domain}";
                  icon = "sonarr.png";
                  description = "Shows";
                };
              }
              {
                Radarr = {
                  href = "https://radarr.${config.homelab.domain}";
                  icon = "radarr.png";
                  description = "Movies";
                };
              }
              {
                Prowlarr = {
                  href = "https://prowlarr.${config.homelab.domain}";
                  icon = "prowlarr.png";
                  description = "Indexers";
                };
              }
              {
                Bazarr = {
                  href = "https://bazarr.${config.homelab.domain}";
                  icon = "bazarr.png";
                  description = "Subtitles";
                };
              }
              {
                qBittorrent = {
                  href = "https://qbittorrent.${config.homelab.domain}";
                  icon = "qbittorrent.png";
                  description = "Downloads";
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
            Monitoring = [
              {
                Grafana = {
                  href = "https://grafana.${zazaDomain}";
                  icon = "grafana.png";
                  description = "Dashboards and alerts";
                };
              }
              {
                Prometheus = {
                  href = "https://prometheus.${zazaDomain}";
                  icon = "prometheus.png";
                  description = "Metrics";
                };
              }
              {
                ntfy = {
                  href = "https://ntfy.${zazaDomain}";
                  icon = "ntfy.png";
                  description = "Alert notifications, tailnet only";
                };
              }
              {
                Speedtest = {
                  href = "https://speedtest.${zazaDomain}";
                  icon = "librespeed.png";
                  description = "Network speed test";
                };
              }
            ];
          }
          {
            Home = [
              {
                Hjem = {
                  href = "https://hjem.haahr.me";
                  icon = "mdi-home";
                  description = "Independent Blood dashboard";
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
                Excalidraw = {
                  href = "https://draw.${config.homelab.domain}";
                  icon = "excalidraw.png";
                  description = "Whiteboard";
                };
              }
              {
                Postiz = {
                  href = "https://postiz.${zazaDomain}";
                  icon = "postiz.png";
                  description = "Social scheduler";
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
                  icon = "mdi-robot";
                  description = "Agent gateway";
                };
              }
              {
                "T3 Code" = {
                  href = "https://t3code.${zazaDomain}";
                  icon = "mdi-console";
                  description = "Coding agents";
                };
              }
              {
                Executor = {
                  href = "https://executor.${zazaDomain}";
                  icon = "mdi-connection";
                  description = "MCP connectors";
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
      hosts = self.nixosConfigurations;
      config = hosts.lili.config;
      domain = host: hosts.${host}.config.homelab.domain;
      port = config.services.homepage-dashboard.listenPort;
      firewall = config.networking.firewall;
      dashboard = config.services.homepage-dashboard;
      vhosts = lib.unique (
        lib.concatMap (host: lib.attrNames host.config.services.nginx.virtualHosts) (
          lib.attrValues (lib.filterAttrs (_: host: host.config.services.nginx.enable) hosts)
        )
      );
      linked = lib.concatMap (
        group:
        lib.concatMap (
          entries:
          map (
            entry:
            lib.head (lib.splitString "/" (lib.removePrefix "https://" (lib.head (lib.attrValues entry)).href))
          ) entries
        ) (lib.attrValues group)
      ) dashboard.services;
      unlinked = [
        "homepage.${domain "lili"}"
        "immich.${domain "lili"}"
        "openhome.${domain "lili"}"
        "backup.${domain "zaza"}"
        "immich-ml.${domain "zaza"}"
        "hermes-api.${domain "zaza"}"
        "firecrawl.${domain "zaza"}"
        "seerr-signal.${domain "zaza"}"
        "yt-studio.${domain "zaza"}"
        "dns.haahr.me"
        "dns.${domain "vivi"}"
      ];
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
        ) "homepage admits more than private clients"
        ++ map (vhost: "homepage neither links nor leaves out ${vhost}") (
          lib.subtractLists (linked ++ unlinked) vhosts
        )
        ++ map (name: "homepage names ${name}, which no host serves") (
          lib.subtractLists vhosts (linked ++ unlinked)
        )
        ++ map (group: "homepage's group ${group} is not in its layout") (
          lib.subtractLists (lib.attrNames dashboard.settings.layout) (
            lib.concatMap lib.attrNames dashboard.services
          )
        );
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
