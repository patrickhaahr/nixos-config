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
          stateProblems =
            at: stateDir:
            lib.optional (!lib.elem stateDir c.homelab.backup.paths) "${at}: ${stateDir} is not backed up"
            ++ lib.optional (
              (c.dataDisks.state or { }) != { }
              && !(lib.any (s: s.path == stateDir) (lib.attrValues c.dataDisks.state))
            ) "${at}: ${stateDir} is not state on a data disk";
          mediaWriterProblems =
            at: name:
            let
              unit = c.systemd.services.${name};
            in
            lib.optional (
              unit.serviceConfig.Group or null != "media" || unit.serviceConfig.UMask or null != "0002"
            ) "${at} does not write as group media with umask 0002"
            ++ lib.optional (
              !lib.elem c.homelab.mediaTree (lib.toList (unit.unitConfig.RequiresMountsFor or [ ]))
              || !lib.elem "media-tree.service" unit.requires
            ) "${at} does not require the HDD's media tree";
          provisionerProblems =
            at: name:
            let
              provisioner = c.systemd.services."${name}-provision" or null;
            in
            if provisioner == null then
              [ "${at} has no ${name}-provision" ]
            else
              lib.optional (
                provisioner.serviceConfig.Restart or null != "on-failure"
                || provisioner.startLimitBurst == null
                || provisioner.startLimitIntervalSec == null
              ) "${at}: ${name}-provision does not retry within a start limit"
              ++ lib.optional (
                !lib.any (lib.hasSuffix "is-active ${name}.service") (
                  lib.toList (provisioner.serviceConfig.ExecCondition or [ ])
                )
              ) "${at}: ${name}-provision does not skip while ${name} is down";
          appProblems =
            name:
            let
              cfg = c.services.${name};
              unit = c.systemd.services.${name}.serviceConfig;
              at = "${host}: ${name}";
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
            ++ stateProblems at "/var/lib/${name}"
            ++ lib.optionals (lib.elem name mediaApps) (mediaWriterProblems at name)
            ++ provisionerProblems at name
            ++ lib.optional (
              lib.elem name mediaApps
              && c.services.qbittorrent.enable
              && !lib.all (category: c.homelab.qbittorrent.categories ? ${category}) (
                lib.attrValues (
                  lib.filterAttrs (
                    field: _: lib.hasSuffix "Category" field
                  ) c.homelab.arr.provision.${name}.providers.downloadclient.qBittorrent.fields
                )
              )
            ) "${at}: its qBittorrent category is not one qBittorrent declares";
          bazarr =
            let
              cfg = c.services.bazarr;
              declared = c.homelab.bazarr.settings;
              at = "${host}: bazarr";
            in
            lib.optional (declared.general.ip or "*" != "127.0.0.1") "${at} does not listen on loopback"
            ++ lib.optional (lib.elem cfg.listenPort openPorts) "${at}: its port is open in the firewall"
            ++ lib.optional (declared.auth.type or null != "form") "${at} does not require its own login"
            ++ lib.optional (
              !(c.services.nginx.virtualHosts ? "bazarr.${c.homelab.domain}")
            ) "${at} has no vhost"
            ++ lib.optional (c.users.users.${cfg.user}.uid == null) "${at} has no fixed uid"
            ++ stateProblems at cfg.dataDir
            ++ mediaWriterProblems at "bazarr"
            ++ provisionerProblems at "bazarr";
          seerr =
            let
              cfg = c.services.seerr;
              unit = c.systemd.services.seerr;
              user = unit.serviceConfig.User or null;
              at = "${host}: seerr";
            in
            lib.optional (unit.environment.HOST or null != "127.0.0.1") "${at} does not listen on loopback"
            ++ lib.optional (
              cfg.openFirewall || lib.elem cfg.port openPorts
            ) "${at}: its port is open in the firewall"
            ++ lib.optional (
              c.services.nginx.virtualHosts."seerr.${c.homelab.domain}".locations."/".extraConfig or null
              != c.homelab.privateClientsOnly
            ) "${at} has no vhost admitting only private clients"
            ++ lib.optional (unit.serviceConfig.DynamicUser or false) "${at} runs as a dynamic user"
            ++ lib.optional (user == null || c.users.users.${user}.uid == null) "${at} has no fixed uid"
            ++ lib.optional (
              unit.serviceConfig.StateDirectoryMode or null != "0700"
            ) "${at}: its state is not private"
            ++ stateProblems at cfg.configDir
            ++ provisionerProblems at "seerr";
          flaresolverr =
            let
              unit = c.systemd.services.flaresolverr;
              at = "${host}: flaresolverr";
            in
            lib.optional (unit.environment.HOST or null != "127.0.0.1") "${at} does not listen on loopback"
            ++ lib.optional (lib.elem c.services.flaresolverr.port openPorts) "${at}: its port is open in the firewall"
            ++ lib.optional (
              unit.serviceConfig.MemoryHigh or null == null || unit.serviceConfig.MemoryMax or null == null
            ) "${at} has no memory limit"
            ++ lib.optional (
              let
                filter = unit.serviceConfig.SystemCallFilter or [ ];
                position = entry: lib.lists.findFirstIndex (e: e == entry) null filter;
                denied = position "~@setuid";
                allowed = position "@setuid";
              in
              filter == [ ]
              || !lib.hasPrefix "~" (lib.head filter)
              || allowed == null
              || (denied != null && allowed < denied)
            ) "${at}: its system-call filter is not a deny list that lets Chromium's sandbox call setuid";
        in
        lib.concatMap appProblems (lib.filter (name: c.services.${name}.enable) apps)
        ++ lib.optionals c.services.bazarr.enable bazarr
        ++ lib.optionals c.services.seerr.enable seerr
        ++ lib.optionals c.services.flaresolverr.enable flaresolverr;

      failures = lib.concatLists (
        lib.mapAttrsToList (host: h: problems host h.config) self.nixosConfigurations
      );
    in
    {
      checks = {
        homelab-arr =
          if failures == [ ] then
            pkgs.runCommand "homelab-arr" { nativeBuildInputs = [ pkgs.python3 ]; } ''
              python3 -B -m unittest discover -s ${./.}
              touch $out
            ''
          else
            throw "homelab-arr check failed:\n${lib.concatStringsSep "\n" failures}";
      };
    };
}
