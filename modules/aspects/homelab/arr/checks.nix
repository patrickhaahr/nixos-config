{ self, ... }:
let
  inherit (import ./_shared.nix { inherit self; }) apps;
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
            lib.optional (!lib.elem stateDir c.homelab.backup.paths) "${at}: ${stateDir} is not backed up";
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
            ++ lib.optional (unit.StateDirectoryMode or null != "0700") "${at}: its state is not private"
            ++ stateProblems at "/var/lib/${name}";
          bazarr =
            let
              cfg = c.services.bazarr;
              env = c.systemd.services.bazarr.environment;
              at = "${host}: bazarr";
            in
            lib.optional (
              env.DYNACONF_general__ip or null != ''@json "127.0.0.1"''
            ) "${at} does not listen on loopback"
            ++ lib.optional (lib.elem cfg.listenPort openPorts) "${at}: its port is open in the firewall"
            ++ lib.optional (
              env.DYNACONF_auth__type or null != ''@json "form"''
            ) "${at} does not require its own login"
            ++ lib.optional (
              !(c.services.nginx.virtualHosts ? "bazarr.${c.homelab.domain}")
            ) "${at} has no vhost"
            ++ stateProblems at cfg.dataDir;
          seerr =
            let
              cfg = c.services.seerr;
              unit = c.systemd.services.seerr;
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
            ++ lib.optional (
              unit.serviceConfig.StateDirectoryMode or null != "0700"
            ) "${at}: its state is not private"
            ++ stateProblems at cfg.configDir;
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
            pkgs.runCommand "homelab-arr" { } "touch $out"
          else
            throw "homelab-arr check failed:\n${lib.concatStringsSep "\n" failures}";
      };
    };
}
