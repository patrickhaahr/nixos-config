{ self, ... }:
let
  webuiPort = 8080;
  torrentPort = 6881;
  credentials = [
    "username"
    "password"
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

      options.homelab.qbittorrent.categories = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        description = "Categories qBittorrent holds at every start besides those added in the web UI, by name, with the path each saves to.";
      };

      config = {
        homelab = {
          qbittorrent.categories = lib.genAttrs [
            "tv"
            "movies"
          ] (name: "${tree}/downloads/${name}");
          backup.paths = [ (lib.removeSuffix "/" cfg.profileDir) ];
        };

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
              Password_PBKDF2 = placeholder "password";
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
            ExecStartPre = lib.mkAfter [
              "${lib.getExe pkgs.replace-secret} ${placeholder "username"} %d/webui-username ${profile}/config/qBittorrent.conf"
              "${lib.getExe pkgs.python3} -I -B ${./prepare_profile.py} ${profile}/config --password-file=%d/webui-password --placeholder=${placeholder "password"} --categories=${pkgs.writeText "qbittorrent-categories.json" (builtins.toJSON config.homelab.qbittorrent.categories)}"
            ];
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
      system,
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
            pkgs.runCommand "homelab-qbittorrent" { nativeBuildInputs = [ pkgs.python3 ]; } ''
              python3 -B -m unittest discover -s ${./.}
              touch $out
            ''
          else
            throw "homelab-qbittorrent check failed:\n${lib.concatStringsSep "\n" failures}";
      }
      // lib.optionalAttrs (system == "x86_64-linux") {
        homelab-qbittorrent-vm = pkgs.testers.runNixOSTest {
          name = "homelab-qbittorrent";

          nodes.lili =
            {
              config,
              lib,
              pkgs,
              ...
            }:
            {
              imports = [ self.modules.nixos.homelab-qbittorrent ];

              options.homelab.domain = lib.mkOption { default = "lili.test"; };

              config = {
                virtualisation = {
                  emptyDiskImages = [ 256 ];
                  fileSystems.${dirOf config.homelab.mediaTree} = {
                    device = "/dev/vdb";
                    fsType = "ext4";
                    autoFormat = true;
                    options = [ "nofail" ];
                  };
                };

                sops.secrets = lib.mkForce { };
                services.restic.backups = lib.mkForce { };
                systemd.services.qbittorrent.serviceConfig.LoadCredential = lib.mkForce [
                  "webui-username:${pkgs.writeText "username" "tester"}"
                  "webui-password:${pkgs.writeText "password" "adminadmin"}"
                ];

                environment.systemPackages = [ pkgs.curl ];
              };
            };

          testScript =
            { nodes, ... }:
            let
              cfg = nodes.lili.services.qbittorrent;
              profile = "${lib.removeSuffix "/" cfg.profileDir}/qBittorrent";
              tree = nodes.lili.homelab.mediaTree;
            in
            ''
              import json

              api = "http://qbittorrent.lili.test:${toString webuiPort}/api/v2"
              curl = "curl -s --resolve '*:${toString webuiPort}:127.0.0.1'"
              conf = "${profile}/config/qBittorrent.conf"

              def expect(statuses, arguments):
                  status = lili.succeed(f"{curl} -o /dev/null -w '%{{http_code}}' {arguments}").strip()
                  assert status in statuses, f"{arguments} answered {status}, not {statuses}"

              lili.wait_for_unit("qbittorrent.service")
              lili.wait_for_open_port(${toString webuiPort}, "127.0.0.1")

              with subtest("the web UI listens on loopback only"):
                  listeners = lili.succeed("ss -Hltn 'sport = :${toString webuiPort}'").strip().splitlines()
                  assert len(listeners) == 1 and " 127.0.0.1:${toString webuiPort} " in listeners[0], listeners

              with subtest("a loopback client still has to log in, with the login from the credentials"):
                  login = "--data 'username=tester&password={}' " + api + "/auth/login"
                  expect(["403"], f"{api}/app/version")
                  expect(["401"], login.format("wrong"))
                  expect(["200", "204"], "-c /tmp/jar " + login.format("adminadmin"))
                  expect(["200"], f"-b /tmp/jar {api}/app/version")

              with subtest("only the vhost name is answered"):
                  expect(["401"], "-b /tmp/jar " + api.replace("qbittorrent.lili.test", "elsewhere.test") + "/app/version")

              with subtest("qBittorrent runs with the declared settings"):
                  running = json.loads(lili.succeed(f"{curl} -f -b /tmp/jar {api}/app/preferences"))
                  declared = {
                      "web_ui_address": "127.0.0.1",
                      "web_ui_port": ${toString webuiPort},
                      "web_ui_username": "tester",
                      "bypass_local_auth": False,
                      "web_ui_domain_list": "qbittorrent.lili.test",
                      "web_ui_host_header_validation_enabled": True,
                      "web_ui_csrf_protection_enabled": True,
                      "web_ui_clickjacking_protection_enabled": True,
                      "web_ui_secure_cookie_enabled": True,
                      "web_ui_reverse_proxy_enabled": True,
                      "web_ui_reverse_proxies_list": "127.0.0.1",
                      "web_ui_upnp": False,
                      "upnp": False,
                      "listen_port": ${toString torrentPort},
                      "save_path": "${tree}",
                      "auto_tmm_enabled": True,
                      "temp_path": "${tree}/temp",
                      "temp_path_enabled": True,
                      "excluded_file_names_enabled": True,
                      "excluded_file_names": open("${./excluded-file-names}").read().strip(),
                      "add_stopped_enabled": False,
                      "queueing_enabled": True,
                      "max_ratio_act": 0,
                      "auto_delete_mode": 0,
                      "proxy_type": "None",
                      "proxy_hostname_lookup": False,
                      "proxy_bittorrent": True,
                      "proxy_misc": True,
                      "proxy_rss": True,
                      "locale": "en",
                      "resolve_peer_countries": True,
                      "mail_notification_auth_enabled": True,
                      "rss_download_repack_proper_episodes": True,
                      "rss_smart_episode_filters": "\n".join([
                          r"s(\d+)e(\d+)",
                          r"(\d+)x(\d+)",
                          r"(\d{4}[.\-]\d{1,2}[.\-]\d{1,2})",
                          r"(\d{1,2}[.\-]\d{1,2}[.\-]\d{4})",
                      ]),
                      "file_log_enabled": True,
                      "file_log_path": "${profile}/data/logs",
                      "file_log_backup_enabled": True,
                      "file_log_delete_old": True,
                      "file_log_max_size": 65,
                      "file_log_age": 1,
                      "file_log_age_type": 1,
                  }
                  different = {name: running.get(name) for name, value in declared.items() if running.get(name) != value}
                  assert not different, different

              with subtest("the declared categories save into the media tree's downloads"):
                  categories = json.loads(lili.succeed(f"{curl} -f -b /tmp/jar {api}/torrents/categories"))
                  saved = {name: category["savePath"] for name, category in categories.items()}
                  assert saved == ${builtins.toJSON nodes.lili.homelab.qbittorrent.categories}, saved

              with subtest("qBittorrent writes group-writable files into the setgid media tree"):
                  lili.succeed(
                      "echo episode > ${tree}/shows/episode",
                      f"{curl} -f -b /tmp/jar -d sourcePath=${tree}/shows/episode -d torrentFilePath=${tree}/temp/written.torrent {api}/torrentcreator/addTask",
                  )
                  lili.wait_until_succeeds("test -s ${tree}/temp/written.torrent")
                  assert lili.succeed("stat -c '%U %G %a' ${tree}/temp/written.torrent").strip() == "qbittorrent media 664"
                  assert lili.succeed("stat -c '%G %a' ${tree}/temp").strip() == "media 2775"

              with subtest("the profile and the password hash in it are private"):
                  lili.succeed(f"grep -q '^Password_PBKDF2=\"@ByteArray' {conf}")
                  lili.fail(f"grep -q '@webui-' {conf}")
                  lili.succeed("test -d ${profile}/data/BT_backup")
                  lili.fail(f"setpriv --reuid nobody --regid media --clear-groups cat {conf}")

              with subtest("a category added in the web UI survives a restart, and the login with a fresh salt"):
                  lili.succeed(f"{curl} -f -b /tmp/jar -d category=music -d savePath=${tree}/music {api}/torrents/createCategory")
                  salted = lili.succeed(f"grep '^Password_PBKDF2=' {conf}")
                  lili.systemctl("restart qbittorrent.service")
                  lili.wait_for_open_port(${toString webuiPort}, "127.0.0.1")
                  assert lili.succeed(f"grep '^Password_PBKDF2=' {conf}") != salted
                  expect(["200", "204"], "-c /tmp/jar " + login.format("adminadmin"))
                  categories = json.loads(lili.succeed(f"{curl} -f -b /tmp/jar {api}/torrents/categories"))
                  assert sorted(categories) == ["movies", "music", "tv"], categories
            '';
        };
      };
    };
}
