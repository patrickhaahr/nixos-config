{ self, ... }:
let
  inherit (import ./_shared.nix { inherit self; }) apps;
  keys = {
    sonarr = "0123456789abcdef0123456789abcdef";
    radarr = "1123456789abcdef0123456789abcdef";
    prowlarr = "2123456789abcdef0123456789abcdef";
  };
  login = {
    username = "admin";
    password = "correct-horse";
  };
  jellyfin = {
    port = 8096;
    key = "jellyfin-test-key";
  };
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
      envFile = app: pkgs.writeText "${app}-env" "${lib.toUpper app}__AUTH__APIKEY=${keys.${app}}\n";
      credentials = lib.mapAttrsToList (id: file: "${id}:${file}") (
        lib.mapAttrs' (app: _: lib.nameValuePair "${app}_env" (envFile app)) keys
        // {
          arr_username = pkgs.writeText "arr-username" login.username;
          arr_password = pkgs.writeText "arr-password" login.password;
          qbittorrent_webui_username = pkgs.writeText "qbittorrent-username" "tester";
          qbittorrent_webui_password = pkgs.writeText "qbittorrent-password" "adminadmin";
          jellyfin_api_key = pkgs.writeText "jellyfin-api-key" jellyfin.key;
        }
      );
      jellyfinStub = pkgs.writeText "jellyfin-stub.py" ''
        import http.server

        class Stub(http.server.BaseHTTPRequestHandler):
            def answer(self):
                print(self.command, self.path, self.headers.get("X-MediaBrowser-Token"), flush=True)
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", "2")
                self.end_headers()
                self.wfile.write(b"{}")

            do_GET = do_POST = answer

        http.server.HTTPServer(("127.0.0.1", ${toString jellyfin.port}), Stub).serve_forever()
      '';
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      checks.homelab-arr-vm = pkgs.testers.runNixOSTest {
        name = "homelab-arr";

        nodes.lili =
          {
            config,
            lib,
            pkgs,
            ...
          }:
          {
            imports = with self.modules.nixos; [
              homelab-sonarr
              homelab-radarr
              homelab-prowlarr
              homelab-qbittorrent
            ];

            options.homelab = {
              domain = lib.mkOption { default = "lili.test"; };
              privateClientsOnly = lib.mkOption { default = ""; };
            };

            config = {
              virtualisation = {
                memorySize = 3072;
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

              homelab.arr.provision = lib.genAttrs [ "sonarr" "radarr" ] (_: {
                providers.notification.Jellyfin.fields = {
                  host = lib.mkForce "127.0.0.1";
                  port = lib.mkForce jellyfin.port;
                  useSsl = lib.mkForce false;
                };
              });

              services =
                lib.genAttrs apps (app: {
                  environmentFiles = lib.mkForce [ (envFile app) ];
                })
                // {
                  restic.backups = lib.mkForce { };
                };

              systemd.services =
                lib.genAttrs (map (app: "${app}-provision") apps) (_: {
                  serviceConfig.LoadCredential = lib.mkForce credentials;
                })
                // {
                  qbittorrent.serviceConfig.LoadCredential = lib.mkForce [
                    "webui-username:${pkgs.writeText "username" "tester"}"
                    "webui-password:${pkgs.writeText "password" "adminadmin"}"
                  ];
                  radarr.unitConfig.ConditionPathExists = "!/run/radarr-held";
                  jellyfin-stub = {
                    wantedBy = [ "multi-user.target" ];
                    before = [
                      "sonarr-provision.service"
                      "radarr-provision.service"
                    ];
                    serviceConfig.ExecStart = "${lib.getExe pkgs.python3} -I -B ${jellyfinStub}";
                  };
                };

              environment.systemPackages = [ pkgs.curl ];
            };
          };

        testScript =
          { nodes, ... }:
          let
            tree = nodes.lili.homelab.mediaTree;
            ports = lib.genAttrs apps (name: nodes.lili.services.${name}.settings.server.port);
          in
          ''
            import json
            import shlex

            ports = ${builtins.toJSON ports}
            keys = ${builtins.toJSON keys}
            versions = {"sonarr": "v3", "radarr": "v3", "prowlarr": "v1"}
            kinds = {"sonarr": ["rootfolder", "downloadclient", "notification"], "radarr": ["rootfolder", "downloadclient", "notification"], "prowlarr": ["applications"]}
            provisioners = " ".join(f"{name}-provision.service" for name in ports)

            def api(name, path, body=None):
                send = "" if body is None else f"-X POST -H 'Content-Type: application/json' --data-binary {shlex.quote(json.dumps(body))} "
                url = f"http://127.0.0.1:{ports[name]}/api/{versions[name]}/{path}"
                answer = lili.succeed(f"curl -sf --max-time 120 -H 'X-Api-Key: {keys[name]}' {send}{url}")
                return json.loads(answer) if answer.strip() else None

            def snapshot():
                return {name: {kind: sorted((item["id"], item.get("name") or item.get("path")) for item in api(name, kind)) for kind in kinds[name]} for name in ports}

            for name, port in ports.items():
                lili.wait_for_unit(f"{name}.service")
                lili.wait_for_open_port(port, "127.0.0.1", timeout=300)
            for name in ports:
                lili.wait_for_unit(f"{name}-provision.service", timeout=600)

            with subtest("every web UI listens on loopback only"):
                for name, port in ports.items():
                    listeners = lili.succeed(f"ss -Hltn 'sport = :{port}'").strip().splitlines()
                    assert listeners and all(f" 127.0.0.1:{port} " in line for line in listeners), (name, listeners)

            with subtest("the API key from the environment file authenticates, and nothing else does"):
                status = f"http://127.0.0.1:{ports['sonarr']}/api/v3/system/status"
                lili.succeed(f"curl -sf -H 'X-Api-Key: {keys['sonarr']}' {status}")
                lili.fail(f"curl -sf -H 'X-Api-Key: wrong' {status}")

            with subtest("state is private to each service"):
                for name in ports:
                    assert lili.succeed(f"stat -c %a /var/lib/{name}").strip() == "700", name

            with subtest("each app's Forms login takes the declared credentials"):
                for name, port in ports.items():
                    def log_in(password):
                        return lili.succeed(f"curl -s -o /dev/null -c /tmp/{name}.jar -w '%{{redirect_url}}' --data-urlencode username=${login.username} --data-urlencode password={password} http://127.0.0.1:{port}/login")
                    assert "loginFailed" in log_in("wrong"), name
                    assert "loginFailed" not in log_in("${login.password}"), name
                    assert keys[name] in lili.succeed(f"curl -sf -b /tmp/{name}.jar http://127.0.0.1:{port}/initialize.json"), name
                    assert keys[name] not in lili.succeed(f"curl -s http://127.0.0.1:{port}/initialize.json"), name

            with subtest("the declared root folders, download clients and Jellyfin connections exist and pass their tests"):
                for name, folder in {"sonarr": "shows", "radarr": "movies"}.items():
                    assert [item["path"].rstrip("/") for item in api(name, "rootfolder")] == [f"${tree}/{folder}"], name
                    [client] = api(name, "downloadclient")
                    assert (client["name"], client["enable"]) == ("qBittorrent", True), client
                    api(name, "downloadclient/test", client)
                    [notification] = api(name, "notification")
                    assert notification["name"] == "Jellyfin" and notification["onDownload"], notification
                    fields = {field["name"]: field.get("value") for field in notification["fields"]}
                    assert (fields["mapFrom"], fields["mapTo"]) == (f"${tree}/{folder}", f"/{folder}"), fields
                    api(name, "notification/test", notification)
                lili.succeed("journalctl -u jellyfin-stub | grep -q 'GET /System/Configuration ${jellyfin.key}'")

            with subtest("Prowlarr syncs to Sonarr and Radarr, and its applications pass their tests"):
                applications = api("prowlarr", "applications")
                assert sorted((item["name"], item["syncLevel"]) for item in applications) == [("Radarr", "fullSync"), ("Sonarr", "fullSync")], applications
                for application in applications:
                    api("prowlarr", "applications/test", application)

            with subtest("qBittorrent holds the declared categories and answers on its loopback address"):
                qbittorrent = "curl -sf -b /tmp/qbittorrent.jar -c /tmp/qbittorrent.jar http://127.0.0.1:8080/api/v2"
                lili.succeed(f"{qbittorrent}/auth/login --data 'username=tester&password=adminadmin'")
                categories = json.loads(lili.succeed(f"{qbittorrent}/torrents/categories"))
                assert {name: category["savePath"] for name, category in categories.items()} == ${builtins.toJSON nodes.lili.homelab.qbittorrent.categories}, categories

            with subtest("a second run resets edits to declared objects and keeps ids, counts and undeclared objects"):
                [client] = api("sonarr", "downloadclient")
                for field in client["fields"]:
                    if field["name"] == "tvCategory":
                        field["value"] = "elsewhere"
                lili.succeed(f"curl -sf -X PUT -H 'X-Api-Key: {keys['sonarr']}' -H 'Content-Type: application/json' --data-binary {shlex.quote(json.dumps(client))} 'http://127.0.0.1:{ports['sonarr']}/api/v3/downloadclient/{client['id']}?forceSave=true'")
                api("sonarr", "rootfolder", {"path": "${tree}/books"})
                before = snapshot()
                lili.succeed(f"systemctl restart {provisioners}")
                assert snapshot() == before, (before, snapshot())
                [client] = api("sonarr", "downloadclient")
                assert {field["name"]: field.get("value") for field in client["fields"]}["tvCategory"] == "tv", client

            with subtest("a provisioner whose app's start condition is unmet ends skipped, not failed"):
                lili.succeed("systemctl stop radarr.service", "touch /run/radarr-held")
                lili.execute("systemctl start radarr-provision.service")
                assert lili.succeed("systemctl show -P ActiveState radarr-provision.service").strip() == "inactive"
                lili.fail("systemctl is-failed --quiet radarr-provision.service")
                lili.succeed("rm /run/radarr-held", "systemctl start radarr.service")
                lili.wait_for_unit("radarr-provision.service", timeout=600)

            with subtest("Sonarr's sandbox can hardlink a download written by qBittorrent"):
                lili.succeed(
                    "install -d -o qbittorrent -g media -m 2775 ${tree}/downloads/tv",
                    "setpriv --reuid qbittorrent --regid media --clear-groups sh -c 'umask 0002; echo episode > ${tree}/downloads/tv/episode.mkv'",
                    "systemd-run --wait --pipe -p User=sonarr -p Group=media -p PrivateUsers=yes -p RestrictSUIDSGID=yes -p NoNewPrivileges=yes -p UMask=0002 ln ${tree}/downloads/tv/episode.mkv ${tree}/shows/episode.mkv",
                )
                assert lili.succeed("stat -c %h ${tree}/shows/episode.mkv").strip() == "2"
          '';
      };
    };
}
