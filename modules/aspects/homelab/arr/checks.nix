{ self, ... }:
let
  inherit (import ./_shared.nix { inherit self; }) apps;
  mediaApps = [
    "sonarr"
    "radarr"
  ];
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
      problems =
        host: c:
        let
          inherit (c.networking) firewall;
          openPorts =
            firewall.allowedTCPPorts
            ++ lib.concatMap (i: i.allowedTCPPorts) (lib.attrValues firewall.interfaces);
          appProblems =
            name:
            let
              cfg = c.services.${name};
              unit = c.systemd.services.${name}.serviceConfig;
              at = "${host}: ${name}";
              stateDir = "/var/lib/${name}";
            in
            lib.optional (
              cfg.settings.server.bindaddress or "*" != "127.0.0.1"
            ) "${at} does not listen on loopback"
            ++ lib.optional (lib.elem cfg.settings.server.port openPorts) "${at}: its port is open in the firewall"
            ++ lib.optional (
              (cfg.settings.auth.method or null) != "Forms" || (cfg.settings.auth.required or null) != "Enabled"
            ) "${at} does not require its own login"
            ++ lib.optional (
              !(c.services.nginx.virtualHosts ? "${name}.${c.homelab.domain}")
            ) "${at} has no vhost"
            ++ lib.optional (unit.DynamicUser or false) "${at} runs as a dynamic user"
            ++ lib.optional (unit.StateDirectoryMode or null != "0700") "${at}: its state is not private"
            ++ lib.optional (!lib.elem stateDir c.homelab.backup.paths) "${at}: ${stateDir} is not backed up"
            ++ lib.optional (
              (c.dataDisks.state or { }) != { }
              && !(lib.any (s: s.path == stateDir) (lib.attrValues c.dataDisks.state))
            ) "${at}: ${stateDir} is not state on a data disk"
            ++ lib.optional (
              lib.elem name mediaApps && (unit.Group != "media" || unit.UMask != "0002")
            ) "${at} does not write as group media with umask 0002";
        in
        lib.concatMap appProblems (lib.filter (name: c.services.${name}.enable) apps);

      failures = lib.concatLists (
        lib.mapAttrsToList (host: h: problems host h.config) self.nixosConfigurations
      );
    in
    {
      checks = {
        homelab-arr =
          if failures == [ ] then
            pkgs.runCommand "homelab-arr" { } "touch $out"
          else
            throw "homelab-arr check failed:\n${lib.concatStringsSep "\n" failures}";
      }
      // lib.optionalAttrs (system == "x86_64-linux") {
        homelab-arr-vm = pkgs.testers.runNixOSTest {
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
              ];

              options.homelab = {
                domain = lib.mkOption { default = "lili.test"; };
                privateClientsOnly = lib.mkOption { default = ""; };
              };

              config = {
                virtualisation = {
                  memorySize = 2048;
                  emptyDiskImages = [ 256 ];
                  fileSystems.${dirOf config.homelab.mediaTree} = {
                    device = "/dev/vdb";
                    fsType = "ext4";
                    autoFormat = true;
                    options = [ "nofail" ];
                  };
                };

                sops.secrets = lib.mkForce { };
                services = {
                  restic.backups = lib.mkForce { };
                  sonarr.environmentFiles = lib.mkForce [
                    (pkgs.writeText "sonarr-env" "SONARR__AUTH__APIKEY=0123456789abcdef0123456789abcdef")
                  ];
                  radarr.environmentFiles = lib.mkForce [ ];
                  prowlarr.environmentFiles = lib.mkForce [ ];
                };

                users.users.qbittorrent = {
                  isSystemUser = true;
                  group = "media";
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
              ports = ${builtins.toJSON ports}

              for name, port in ports.items():
                  lili.wait_for_unit(f"{name}.service")
                  lili.wait_for_open_port(port, "127.0.0.1", timeout=300)

              with subtest("every web UI listens on loopback only"):
                  for name, port in ports.items():
                      listeners = lili.succeed(f"ss -Hltn 'sport = :{port}'").strip().splitlines()
                      assert listeners and all(f" 127.0.0.1:{port} " in line for line in listeners), (name, listeners)

              with subtest("the API key from the environment file authenticates, and nothing else does"):
                  api = f"http://127.0.0.1:{ports['sonarr']}/api/v3/system/status"
                  lili.succeed(f"curl -sf -H 'X-Api-Key: 0123456789abcdef0123456789abcdef' {api}")
                  lili.fail(f"curl -sf -H 'X-Api-Key: wrong' {api}")

              with subtest("state is private to each service"):
                  for name in ports:
                      assert lili.succeed(f"stat -c %a /var/lib/{name}").strip() == "700", name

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
    };
}
