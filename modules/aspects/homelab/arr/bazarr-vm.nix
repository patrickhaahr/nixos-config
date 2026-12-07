{ self, inputs, ... }:
let
  keys = {
    bazarr = "3123456789abcdef0123456789abcdef";
    sonarr = "0123456789abcdef0123456789abcdef";
    radarr = "1123456789abcdef0123456789abcdef";
  };
  login = {
    username = "admin";
    password = "correct-horse";
  };
  jellyfin = {
    port = 8096;
    key = "jellyfin-test-key";
  };
  profileName = "English and Danish";
in
{
  perSystem =
    {
      lib,
      pkgs,
      system,
      ...
    }:
    let
      credentials = lib.mapAttrsToList (id: text: "${id}:${pkgs.writeText id text}") {
        bazarr_api_key = keys.bazarr;
        sonarr_env = "SONARR__AUTH__APIKEY=${keys.sonarr}\n";
        radarr_env = "RADARR__AUTH__APIKEY=${keys.radarr}\n";
        arr_username = login.username;
        arr_password = login.password;
        opensubtitles_username = "subtitler";
        opensubtitles_password = "subtitles-secret";
        jellyfin_api_key = jellyfin.key;
      };
      jellyfinStub = pkgs.writeText "jellyfin-stub.py" ''
        import http.server
        import json
        import re

        LIBRARIES = [
            {"Name": "Shows", "CollectionType": "tvshows"},
            {"Name": "Films", "CollectionType": "movies"},
            {"Name": "Music", "CollectionType": "music"},
        ]
        MEDIA_FOLDERS = {"Items": [
            {"Name": "Shows", "Id": "tv1", "CollectionType": "tvshows", "Type": "CollectionFolder"},
            {"Name": "Films", "Id": "mv1", "CollectionType": "movies", "Type": "CollectionFolder"},
            {"Name": "Music", "Id": "mu1", "CollectionType": "music", "Type": "CollectionFolder"},
            {"Name": "Playlists", "Id": "pl1", "CollectionType": "playlists", "Type": "ManualPlaylistsFolder"},
        ]}

        class Stub(http.server.BaseHTTPRequestHandler):
            def answer(self):
                token = re.search(r'Token="([^"]*)"', self.headers.get("Authorization", ""))
                print(self.command, self.path.split("?")[0], token and token.group(1), flush=True)
                body = {"/Library/VirtualFolders": LIBRARIES, "/Library/MediaFolders": MEDIA_FOLDERS, "/Items": {"Items": []}}.get(self.path.split("?")[0], {})
                payload = json.dumps(body).encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)

            do_GET = do_POST = answer

        http.server.HTTPServer(("127.0.0.1", ${toString jellyfin.port}), Stub).serve_forever()
      '';
      arrStub =
        tree: ports:
        pkgs.writeText "arr-stub.py" ''
          import http.server
          import json
          import threading
          import urllib.parse

          SERIES = {
              "id": 1, "title": "Test Show", "sortTitle": "test show", "path": "${tree}/shows/Test Show",
              "tvdbId": 1, "year": 2020, "seriesType": "standard", "monitored": True,
              "images": [], "alternateTitles": [], "tags": [],
          }
          ANSWERS = {
              ${toString ports.sonarr}: {"/api/system/status": {"version": "4.0.15.2941"}, "/api/v3/series": [SERIES], "/api/v3/series/1": SERIES},
              ${toString ports.radarr}: {"/api/system/status": {"version": "5.26.2.10099"}},
          }

          class Stub(http.server.BaseHTTPRequestHandler):
              def answer(self):
                  url = urllib.parse.urlsplit(self.path)
                  path = url.path.rstrip("/")
                  key = urllib.parse.parse_qs(url.query).get("apikey", [self.headers.get("X-Api-Key")])[0]
                  print(self.server.server_port, self.command, path, key, flush=True)
                  payload = json.dumps(ANSWERS[self.server.server_port].get(path, [])).encode()
                  self.send_response(200)
                  self.send_header("Content-Type", "application/json")
                  self.send_header("Content-Length", str(len(payload)))
                  self.end_headers()
                  self.wfile.write(payload)

              do_GET = do_POST = answer

          servers = [http.server.ThreadingHTTPServer(("127.0.0.1", port), Stub) for port in ANSWERS]
          for server in servers[1:]:
              threading.Thread(target=server.serve_forever, daemon=True).start()
          servers[0].serve_forever()
        '';
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      checks.homelab-bazarr-vm =
        inputs.nixos-raspberrypi.inputs.nixpkgs.legacyPackages.${system}.testers.runNixOSTest
          {
            name = "homelab-bazarr";
            node.pkgsReadOnly = false;

            nodes.lili =
              {
                config,
                lib,
                pkgs,
                ...
              }:
              {
                imports = with self.modules.nixos; [
                  homelab-bazarr
                  lili-latest-packages
                ];

                options.homelab = {
                  domain = lib.mkOption { default = "lili.test"; };
                  privateClientsOnly = lib.mkOption { default = ""; };
                };

                config = {
                  virtualisation = {
                    memorySize = 2048;
                    cores = 2;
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

                  homelab.bazarr.settings.jellyfin.url = lib.mkForce "http://127.0.0.1:${toString jellyfin.port}";

                  systemd = {
                    tmpfiles.rules = [ "f /run/bazarr-provision-held" ];
                    services = {
                      bazarr.serviceConfig.LoadCredential = lib.mkForce credentials;
                      bazarr-provision = {
                        unitConfig.ConditionPathExists = "!/run/bazarr-provision-held";
                        serviceConfig.LoadCredential = lib.mkForce credentials;
                      };
                      jellyfin-stub = {
                        wantedBy = [ "multi-user.target" ];
                        before = [ "bazarr.service" ];
                        serviceConfig.ExecStart = "${lib.getExe pkgs.python3} -I -B ${jellyfinStub}";
                      };
                      arr-stub = {
                        wantedBy = [ "multi-user.target" ];
                        before = [ "bazarr.service" ];
                        serviceConfig.ExecStart = "${lib.getExe pkgs.python3} -I -B ${
                          arrStub config.homelab.mediaTree (
                            lib.genAttrs [ "sonarr" "radarr" ] (app: config.services.${app}.settings.server.port)
                          )
                        }";
                      };
                    };
                  };

                  environment.systemPackages = [ pkgs.curl ];
                };
              };

            testScript =
              { nodes, ... }:
              let
                tree = nodes.lili.homelab.mediaTree;
                port = nodes.lili.services.bazarr.listenPort;
                sonarrPort = nodes.lili.services.sonarr.settings.server.port;
              in
              ''
                import hashlib
                import json
                import shlex

                keys = ${builtins.toJSON keys}
                origin = "http://127.0.0.1:${toString port}"
                curl = f"curl -sf --max-time 300 -H 'X-API-KEY: {keys['bazarr']}'"

                def api(path, form=()):
                    fields = "".join(f" --data-urlencode {shlex.quote(f'{key}={value}')}" for key, value in form)
                    answer = lili.succeed(f"{curl}{fields} '{origin}/api/{path}'")
                    return json.loads(answer) if answer.strip() else None

                def provision():
                    lili.succeed("systemctl restart bazarr-provision.service", "journalctl --sync")
                    invocation = lili.succeed("systemctl show -P InvocationID bazarr-provision.service").strip()
                    return lili.succeed(f"journalctl -o cat _SYSTEMD_INVOCATION_ID={invocation}")

                def assert_loopback_only():
                    listeners = lili.succeed("ss -Hltn 'sport = :${toString port}'").strip().splitlines()
                    assert listeners and all(" 127.0.0.1:${toString port} " in line for line in listeners), listeners

                def wait_for_bazarr():
                    lili.wait_for_unit("bazarr.service")
                    lili.wait_for_open_port(${toString port}, "127.0.0.1", timeout=300)
                    lili.wait_until_succeeds(f"{curl} {origin}/api/system/status", timeout=300)

                wait_for_bazarr()

                with subtest("Bazarr listens on loopback only"):
                    assert_loopback_only()

                with subtest("the declared API key authenticates, and nothing else does"):
                    lili.fail(f"curl -sf -H 'X-API-KEY: wrong' {origin}/api/system/status")
                    lili.fail(f"curl -sf {origin}/api/system/status")

                with subtest("the Forms login takes the declared credentials"):
                    def log_in(password):
                        return lili.succeed(f"curl -s -o /dev/null -c /tmp/bazarr.jar -w '%{{http_code}}' --data action=login --data-urlencode username=${login.username} --data-urlencode password={password} {origin}/api/system/account").strip()
                    assert log_in("wrong") == "403"
                    assert log_in("${login.password}") == "204"
                    assert keys["bazarr"] in lili.succeed(f"curl -sf -b /tmp/bazarr.jar {origin}/")
                    assert keys["bazarr"] not in lili.succeed(f"curl -sf {origin}/")

                with subtest("Bazarr runs with the declared settings and secrets in a private state directory"):
                    settings = api("system/settings")
                    assert settings["general"]["ip"] == "127.0.0.1", settings["general"]
                    assert settings["general"]["enabled_providers"] == ["opensubtitlescom", "gestdown", "yifysubtitles", "tvsubtitles"], settings["general"]
                    assert all(settings["general"][key] for key in ["use_sonarr", "use_radarr", "use_jellyfin", "use_embedded_subs", "serie_default_enabled", "movie_default_enabled"]), settings["general"]
                    assert settings["auth"] == {"type": "form", "username": "${login.username}", "password": hashlib.md5(b"${login.password}").hexdigest(), "apikey": keys["bazarr"]}, settings["auth"]
                    assert (settings["sonarr"]["apikey"], settings["radarr"]["apikey"]) == (keys["sonarr"], keys["radarr"])
                    assert (settings["opensubtitlescom"]["username"], settings["opensubtitlescom"]["password"]) == ("subtitler", "subtitles-secret")
                    assert (settings["jellyfin"]["url"], settings["jellyfin"]["apikey"]) == ("http://127.0.0.1:${toString jellyfin.port}", "${jellyfin.key}")
                    assert settings["jellyfin"]["update_series_library"] and settings["jellyfin"]["update_movie_library"]
                    assert lili.succeed("stat -c %a /var/lib/bazarr").strip() == "700"

                with subtest("Bazarr syncs a Sonarr series without a profile while the provisioner is held"):
                    api("system/tasks", [("taskid", "update_series")])
                    lili.wait_until_succeeds(f"{curl} '{origin}/api/series?profileid=none' | grep -q sonarrSeriesId", timeout=120)
                    lili.succeed("journalctl -u arr-stub | grep -q '${toString sonarrPort} GET /api/v3/series {}'".format(keys["sonarr"]))

                with subtest("the provisioner creates the profile, makes it the default, gives it to the series, and selects Jellyfin's libraries by type"):
                    lili.succeed("rm /run/bazarr-provision-held")
                    provision()
                    [profile] = [item for item in api("system/languages/profiles") if item["name"] == "${profileName}"]
                    assert [(item["language"], item["hi"], item["forced"], item["audio_exclude"], item["audio_only_include"]) for item in profile["items"]] == [("en", "False", "False", "False", "False"), ("da", "False", "False", "False", "False")], profile
                    assert sorted(item["code2"] for item in api("system/languages") if item["enabled"]) == ["da", "en"]
                    settings = api("system/settings")
                    assert (settings["general"]["serie_default_profile"], settings["general"]["movie_default_profile"]) == (profile["profileId"],) * 2, settings["general"]
                    jellyfin = settings["jellyfin"]
                    assert (jellyfin["series_library_ids"], jellyfin["series_library"], jellyfin["movie_library_ids"], jellyfin["movie_library"]) == (["tv1"], ["Shows"], ["mv1"], ["Films"]), jellyfin
                    assert [item["profileId"] for item in api("series")["data"]] == [profile["profileId"]]
                    lili.succeed("journalctl -u jellyfin-stub | grep -q 'GET /Library/VirtualFolders ${jellyfin.key}'")

                with subtest("a second run posts nothing, and an unreachable Jellyfin keeps the stored libraries"):
                    assert "POST" not in provision()
                    lili.succeed("systemctl stop jellyfin-stub.service")
                    assert "POST" not in provision()
                    assert api("system/settings")["jellyfin"]["series_library_ids"] == ["tv1"]
                    lili.succeed("systemctl start jellyfin-stub.service")

                with subtest("a restart keeps undeclared settings and resets declared ones"):
                    secret = lili.succeed("grep flask_secret_key /var/lib/bazarr/config/config.yaml")
                    api("system/settings", [("settings-general-page_size", "50"), ("settings-general-ip", "0.0.0.0")])
                    lili.succeed("systemctl restart bazarr.service")
                    wait_for_bazarr()
                    assert_loopback_only()
                    general = api("system/settings")["general"]
                    assert (general["ip"], general["page_size"], general["serie_default_profile"]) == ("127.0.0.1", 50, profile["profileId"]), general
                    assert lili.succeed("grep flask_secret_key /var/lib/bazarr/config/config.yaml") == secret

                with subtest("Bazarr's sandbox writes group-writable files into the setgid media tree"):
                    pid = lili.succeed("systemctl show -P MainPID bazarr.service").strip()
                    lili.succeed(f"grep -q '^Umask:\t0002$' /proc/{pid}/status")
                    lili.succeed(f"nsenter --target {pid} --all --setuid $(id -u bazarr) --setgid $(getent group media | cut -d: -f3) sh -c 'umask 0002; echo subtitle > ${tree}/shows/episode.en.srt'")
                    assert lili.succeed("stat -c '%U %G %a' ${tree}/shows/episode.en.srt").strip() == "bazarr media 664"
              '';
          };
    };
}
