{ self, ... }:
let
  uid = 903;
in
{
  flake.modules.nixos.homelab-prowlarr =
    { config, lib, ... }:
    let
      apps = lib.removeAttrs config.homelab.arr.provision [ "prowlarr" ];
      origin = app: "http://127.0.0.1:${toString config.services.${app}.settings.server.port}";
      units = map (app: "${app}.service") (lib.attrNames apps) ++ [ "flaresolverr.service" ];
    in
    {
      imports = [
        self.modules.nixos.homelab-flaresolverr
        ((import ./_shared.nix { inherit self; }).servarr {
          name = "prowlarr";
          database = "prowlarr.db";
          api = "v1";
        })
      ];

      homelab.arr.provision.prowlarr = {
        waitFor = lib.mapAttrs' (_: app: lib.nameValuePair app.url app.apiKey) apps;
        tags = [ "flaresolverr" ];
        providers = {
          indexerProxy.FlareSolverr = {
            implementation = "FlareSolverr";
            fields = {
              host = "http://127.0.0.1:${toString config.services.flaresolverr.port}/";
              requestTimeout = 60;
            };
            tags = [ "flaresolverr" ];
          };
          applications = lib.mapAttrs' (
            app: desired:
            lib.nameValuePair (lib.toSentenceCase app) {
              implementation = lib.toSentenceCase app;
              syncLevel = "fullSync";
              fields = {
                prowlarrUrl = origin "prowlarr";
                baseUrl = origin app;
                inherit (desired) apiKey;
              };
            }
          ) apps;
        };
      };

      users = {
        users.prowlarr = {
          inherit uid;
          isSystemUser = true;
          group = "prowlarr";
        };
        groups.prowlarr.gid = uid;
      };

      systemd.services = {
        prowlarr-provision = {
          wants = units;
          after = units;
        };

        prowlarr.preStart = ''
          mkdir -p ${config.services.prowlarr.dataDir}/Definitions
          ln -sfnT ${./prowlarr-definitions} ${config.services.prowlarr.dataDir}/Definitions/Custom
        '';

        prowlarr.serviceConfig = {
          DynamicUser = lib.mkForce false;
          User = "prowlarr";
          Group = "prowlarr";
          CapabilityBoundingSet = "";
          NoNewPrivileges = true;
          ProtectHome = true;
          ProtectClock = true;
          ProtectKernelLogs = true;
          PrivateTmp = true;
          PrivateDevices = true;
          PrivateUsers = true;
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectControlGroups = true;
          RestrictSUIDSGID = true;
          RemoveIPC = true;
          ProtectHostname = true;
          ProtectProc = "invisible";
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
            "AF_UNIX"
          ];
          RestrictNamespaces = true;
          RestrictRealtime = true;
          LockPersonality = true;
          SystemCallArchitectures = "native";
          SystemCallFilter = [
            "@system-service"
            "~@privileged"
            "~@debug"
            "~@mount"
          ];
        };
      };
    };
}
