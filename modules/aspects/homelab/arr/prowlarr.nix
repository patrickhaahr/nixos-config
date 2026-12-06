{ self, ... }:
let
  uid = 903;
in
{
  flake.modules.nixos.homelab-prowlarr =
    { lib, ... }:
    {
      imports = [
        ((import ./_shared.nix { inherit self; }).servarr {
          name = "prowlarr";
          database = "prowlarr.db";
          writesMedia = false;
        })
      ];

      users = {
        users.prowlarr = {
          inherit uid;
          isSystemUser = true;
          group = "prowlarr";
        };
        groups.prowlarr.gid = uid;
      };

      systemd.services.prowlarr.serviceConfig = {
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
}
