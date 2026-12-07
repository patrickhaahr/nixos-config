{ self, inputs, ... }:
let
  keys = {
    seerr = "4123456789abcdef0123456789abcdef";
    sonarr = "0123456789abcdef0123456789abcdef";
    radarr = "1123456789abcdef0123456789abcdef";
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
      credentials = [
        "seerr_api_key:${pkgs.writeText "seerr-api-key" keys.seerr}"
        "sonarr_env:${envFile "sonarr"}"
        "radarr_env:${envFile "radarr"}"
      ];
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      checks.homelab-seerr-vm =
        inputs.nixos-raspberrypi.inputs.nixpkgs.legacyPackages.${system}.testers.runNixOSTest
          {
            name = "homelab-seerr";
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
                  homelab-seerr
                  homelab-sonarr
                  homelab-radarr
                  lili-latest-packages
                ];

                options.homelab = {
                  domain = lib.mkOption { default = "lili.test"; };
                  privateClientsOnly = lib.mkOption { default = ""; };
                };

                config = {
                  system.stateVersion = "26.05";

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

                  services =
                    lib.genAttrs [ "sonarr" "radarr" ] (app: {
                      environmentFiles = lib.mkForce [ (envFile app) ];
                    })
                    // {
                      restic.backups = lib.mkForce { };
                    };

                  systemd.services = {
                    seerr.serviceConfig.EnvironmentFile = lib.mkForce (
                      pkgs.writeText "seerr-env" "API_KEY=${keys.seerr}\n"
                    );
                    seerr-provision.serviceConfig.LoadCredential = lib.mkForce credentials;
                    sonarr-provision.enable = false;
                    radarr-provision.enable = false;
                  };

                  environment.systemPackages = with pkgs; [
                    curl
                    jq
                    sqlite
                  ];
                };
              };

            testScript =
              { nodes, ... }:
              let
                tree = nodes.lili.homelab.mediaTree;
                port = nodes.lili.services.seerr.port;
                ports = lib.genAttrs [ "sonarr" "radarr" ] (app: nodes.lili.services.${app}.settings.server.port);
              in
              ''
                import json
                import shlex

                keys = ${builtins.toJSON keys}
                ports = ${builtins.toJSON ports}
                origin = "http://127.0.0.1:${toString port}/api/v1"
                state = "/var/lib/seerr"

                def request(path, key=keys["seerr"], method="GET", body=None):
                    send = "" if body is None else f"-X {method} -H 'Content-Type: application/json' --data-binary {shlex.quote(json.dumps(body))} "
                    return lili.succeed(f"curl -s --max-time 120 -o /tmp/answer -w '%{{http_code}}' -H 'X-Api-Key: {key}' {send}{origin}/{path}").strip()

                def api(path, method="GET", body=None):
                    status = request(path, method=method, body=body)
                    answer = lili.succeed("cat /tmp/answer")
                    assert status.startswith("2"), (path, status, answer)
                    return json.loads(answer) if answer.strip() else None

                def arr(app, path):
                    return json.loads(lili.succeed(f"curl -sf --max-time 120 -H 'X-Api-Key: {keys[app]}' http://127.0.0.1:{ports[app]}/api/v3/{path}"))

                def last_run():
                    lili.succeed("journalctl --sync")
                    invocation = lili.succeed("systemctl show -P InvocationID seerr-provision.service").strip()
                    return lili.succeed(f"journalctl -o cat _SYSTEMD_INVOCATION_ID={invocation}")

                def provision():
                    lili.succeed("systemctl restart seerr-provision.service")
                    return last_run()

                def writes(log):
                    return [line for line in log.splitlines() if line.split(" ")[0] in ("POST", "PUT", "DELETE")]

                def wait_for_seerr():
                    lili.wait_for_unit("seerr.service")
                    lili.wait_for_open_port(${toString port}, "127.0.0.1", timeout=300)
                    lili.wait_until_succeeds(f"curl -sf {origin}/settings/public", timeout=300)

                for app, app_port in ports.items():
                    lili.wait_for_unit(f"{app}.service")
                    lili.wait_for_open_port(app_port, "127.0.0.1", timeout=300)
                wait_for_seerr()

                with subtest("Seerr listens on loopback only, with private state"):
                    listeners = lili.succeed("ss -Hltn 'sport = :${toString port}'").strip().splitlines()
                    assert listeners and all(" 127.0.0.1:${toString port} " in line for line in listeners), listeners
                    assert lili.succeed(f"stat -c '%U %G %a' {state}").strip() == "seerr seerr 700"

                with subtest("before the setup wizard, the provisioner logs that it waits for it and writes nothing"):
                    assert json.loads(lili.succeed(f"curl -sf {origin}/settings/public"))["initialized"] is False
                    lili.wait_for_unit("seerr-provision.service", timeout=300)
                    log = last_run()
                    assert "setup wizard has not been completed" in log and not writes(log), log
                    assert lili.succeed("systemctl show -P Result seerr-provision.service").strip() == "success"

                with subtest("once the wizard has made the administrator, the declared API key authenticates as it, and nothing else does"):
                    lili.succeed(
                        "systemctl stop seerr.service",
                        f"runuser -u seerr -- sqlite3 {state}/db/db.sqlite3 \"INSERT INTO user (id, email, permissions, avatar, userType) VALUES (1, 'admin@lili.test', 2, ''', 2)\"",
                        f"runuser -u seerr -- sh -c 'jq \".public.initialized = true\" {state}/settings.json > {state}/settings.json.new && mv {state}/settings.json.new {state}/settings.json'",
                        "systemctl start seerr.service",
                    )
                    wait_for_seerr()
                    assert request("settings/network") == "200"
                    assert request("settings/network", key="wrong") == "403"

                with subtest("the provisioner creates both servers with Sonarr's and Radarr's own HD-1080p profile and trusts the proxy"):
                    lili.wait_for_unit("seerr-provision.service", timeout=300)
                    log = last_run()
                    assert sorted(writes(log)) == ["POST settings/network", "POST settings/radarr", "POST settings/sonarr"], log
                    folders = {"sonarr": "${tree}/shows", "radarr": "${tree}/movies"}
                    for app in ports:
                        [profile] = [item for item in arr(app, "qualityprofile") if item["name"] == "HD-1080p"]
                        [server] = api(f"settings/{app}")
                        expected = {
                            "name": app.capitalize(), "hostname": "127.0.0.1", "port": ports[app], "apiKey": keys[app],
                            "useSsl": False, "baseUrl": "", "activeDirectory": folders[app], "activeProfileId": profile["id"],
                            "activeProfileName": "HD-1080p", "is4k": False, "isDefault": True, "syncEnabled": True,
                        }
                        expected |= {"seriesType": "standard", "animeSeriesType": "anime", "enableSeasonFolders": True} if app == "sonarr" else {"minimumAvailability": "released"}
                        assert {key: server.get(key) for key in expected} == expected, (app, server)
                        assert "activeLanguageProfileId" not in server, server
                        tested = api(f"settings/{app}/test", "POST", {key: server[key] for key in ("hostname", "port", "apiKey", "useSsl", "baseUrl")})
                        assert "HD-1080p" in [item["name"] for item in tested["profiles"]], tested
                    assert api("settings/network")["trustProxy"] is True

                with subtest("a rerun resets declared fields, keeps UI-only ones, and a converged run writes nothing"):
                    [server] = api("settings/sonarr")
                    edited = {key: value for key, value in server.items() if key != "id"} | {"port": 1, "activeDirectory": "/elsewhere", "externalUrl": "https://sonarr.example", "tags": [7]}
                    api(f"settings/sonarr/{server['id']}", "PUT", edited)
                    assert writes(provision()) == [f"PUT settings/sonarr/{server['id']}"]
                    [reset] = api("settings/sonarr")
                    assert (reset["id"], reset["port"], reset["activeDirectory"]) == (server["id"], ports["sonarr"], "${tree}/shows"), reset
                    assert (reset["externalUrl"], reset["tags"]) == ("https://sonarr.example", [7]), reset
                    log = provision()
                    assert not writes(log), log
                    assert lili.succeed(f"stat -c '%U %a' {state}/settings.json").strip() == "seerr 600"
              '';
          };
    };
}
