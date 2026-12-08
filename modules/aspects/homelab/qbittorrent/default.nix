{ self, ... }:
let
  webuiPort = 8080;
  torrentPort = 6881;
  credentials = [
    "username"
    "password_hash"
  ];
  placeholder = name: "@webui-${name}@";
in
{
  flake.modules.nixos.homelab-qbittorrent =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.qbittorrent;
      tree = config.homelab.mediaTree;
      profile = "${lib.removeSuffix "/" cfg.profileDir}/qBittorrent";
      vhost = "qbittorrent.${config.homelab.domain}";
      secret = name: "qbittorrent_webui_${name}";
    in
    {
      imports = with self.modules.nixos; [
        homelab-media-host
        homelab-backup-client
        sops
      ];

      config = {
        homelab.backup.paths = [ (lib.removeSuffix "/" cfg.profileDir) ];

        sops.secrets = lib.genAttrs (map secret credentials) (_: {
          sopsFile = ../../../../secrets/${config.networking.hostName}-qbittorrent.yaml;
          restartUnits = [ "qbittorrent.service" ];
        });

        users.users.qbittorrent.uid = 902;

        services.qbittorrent = {
          enable = true;
          group = "media";
          inherit webuiPort;
          torrentingPort = torrentPort;
          serverConfig = {
            Meta.MigrationVersion = 12;

            Application.FileLogger = {
              Enabled = true;
              Path = "${profile}/data/logs";
              Backup = true;
              DeleteOld = true;
              MaxSizeBytes = 66560;
              Age = 1;
              AgeType = 1;
            };

            BitTorrent = {
              ExcludedFileNamesEnabled = true;
              Session = {
                DefaultSavePath = tree;
                DisableAutoTMMByDefault = false;
                TempPath = "${tree}/temp";
                TempPathEnabled = true;
                ExcludedFileNames = lib.concatStringsSep ", " (
                  lib.splitString "\n" (lib.removeSuffix "\n" (builtins.readFile ./excluded-file-names))
                );
                AddTorrentStopped = false;
                QueueingSystemEnabled = true;
                ShareLimitAction = "Stop";
              };
            };

            Core.AutoDeleteAddedTorrentFile = "Never";

            Network = {
              PortForwardingEnabled = false;
              Proxy = {
                HostnameLookupEnabled = false;
                Profiles = {
                  BitTorrent = true;
                  Misc = true;
                  RSS = true;
                };
              };
            };

            Preferences = {
              General.Locale = "en";
              Connection.ResolvePeerCountries = true;
              MailNotification.req_auth = true;
            };

            RSS.AutoDownloader = {
              DownloadRepacks = true;
              SmartEpisodeFilter = ''s(\\d+)e(\\d+), (\\d+)x(\\d+), "(\\d{4}[.\\-]\\d{1,2}[.\\-]\\d{1,2})", "(\\d{1,2}[.\\-]\\d{1,2}[.\\-]\\d{4})"'';
            };

            WebUI = {
              Address = "127.0.0.1";
              Username = placeholder "username";
              Password_PBKDF2 = placeholder "password_hash";
              LocalHostAuth = true;
              ServerDomains = vhost;
              HostHeaderValidation = true;
              CSRFProtection = true;
              ClickjackingProtection = true;
              SecureCookie = true;
              ReverseProxySupportEnabled = true;
              TrustedReverseProxiesList = "127.0.0.1";
              UseUPnP = false;
            };
          };
        };

        systemd.tmpfiles.settings.qbittorrent.${dirOf profile}.d = {
          mode = "0700";
          inherit (cfg) user group;
        };

        systemd.services.qbittorrent = {
          requires = [ "media-tree.service" ];
          after = [ "media-tree.service" ];
          unitConfig.RequiresMountsFor = [ tree ];
          serviceConfig = {
            UMask = "0002";
            LoadCredential = map (name: "webui-${name}:${config.sops.secrets.${secret name}.path}") credentials;
            ExecStartPre = lib.mkAfter (
              map (
                name:
                "${lib.getExe pkgs.replace-secret} ${placeholder name} %d/webui-${name} ${profile}/config/qBittorrent.conf"
              ) credentials
            );
          };
        };

        networking.firewall = {
          allowedTCPPorts = [ torrentPort ];
          allowedUDPPorts = [ torrentPort ];
        };

        services.nginx.virtualHosts.${vhost}.locations."/" = {
          proxyPass = "http://127.0.0.1:${toString webuiPort}";
          extraConfig = ''
            client_max_body_size 100M;
          '';
        };
      };
    };

  perSystem =
    {
      lib,
      pkgs,
      ...
    }:
    let
      hosts = lib.filterAttrs (_: host: host.config.services.qbittorrent.enable) self.nixosConfigurations;

      problems =
        host: hostConfig:
        let
          at = "${host}: qbittorrent";
          cfg = hostConfig.services.qbittorrent;
          webui = cfg.serverConfig.WebUI or { };
          inherit (hostConfig.networking) firewall;
          openTo =
            ports: port:
            lib.elem port firewall.${ports}
            || lib.any (interface: lib.elem port interface.${ports}) (lib.attrValues firewall.interfaces);
        in
        lib.optional (
          (webui.Address or null) != "127.0.0.1"
        ) "${at}: the web UI does not listen on loopback"
        ++ lib.optional (
          cfg.serverConfig ? Preferences && cfg.serverConfig.Preferences ? WebUI
        ) "${at}: web UI settings under Preferences are ignored from config schema 11 on"
        ++ lib.optional (
          !(webui.LocalHostAuth or false)
        ) "${at}: nginx's loopback connections would skip the login"
        ++ lib.optional (
          map (name: webui.${name} or null) [
            "Username"
            "Password_PBKDF2"
          ] != map placeholder credentials
        ) "${at}: the web UI login is in the store, not a runtime placeholder"
        ++ lib.optional (openTo "allowedTCPPorts" cfg.webuiPort) "${at}: the web UI port is open in the firewall"
        ++ lib.optional (
          !(lib.elem cfg.torrentingPort firewall.allowedTCPPorts)
          || !(lib.elem cfg.torrentingPort firewall.allowedUDPPorts)
        ) "${at}: the torrent port is not open"
        ++ lib.optional (
          cfg.group != "media" || hostConfig.systemd.services.qbittorrent.serviceConfig.UMask != "0002"
        ) "${at} does not write as group media with umask 0002"
        ++ lib.optional (
          (hostConfig.dataDisks.state or { }) != { }
          && !(lib.any (state: state.path == lib.removeSuffix "/" cfg.profileDir) (
            lib.attrValues hostConfig.dataDisks.state
          ))
        ) "${at}: the profile in ${cfg.profileDir} is not state on a data disk";

      failures = lib.concatLists (lib.mapAttrsToList (host: h: problems host h.config) hosts);
    in
    {
      checks = {
        homelab-qbittorrent =
          if failures == [ ] then
            pkgs.runCommand "homelab-qbittorrent" { } "touch $out"
          else
            throw "homelab-qbittorrent check failed:\n${lib.concatStringsSep "\n" failures}";
      };
    };
}
