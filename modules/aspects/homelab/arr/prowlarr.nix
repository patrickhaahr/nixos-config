{ self, ... }:
let
  shared = import ./_shared.nix { inherit self; };
  uid = 903;
in
{
  flake.modules.nixos.homelab-prowlarr =
    { config, lib, ... }:
    {
      imports = [
        self.modules.nixos.homelab-flaresolverr
        (shared.servarr { name = "prowlarr"; })
      ];

      users = {
        users.prowlarr = {
          inherit uid;
          isSystemUser = true;
          group = "prowlarr";
        };
        groups.prowlarr.gid = uid;
      };

      systemd.services = {
        prowlarr.preStart = ''
          mkdir -p ${config.services.prowlarr.dataDir}/Definitions
          ln -sfnT ${./prowlarr-definitions} ${config.services.prowlarr.dataDir}/Definitions/Custom
        '';

        prowlarr.serviceConfig = shared.hardening // {
          DynamicUser = lib.mkForce false;
          User = "prowlarr";
          Group = "prowlarr";
        };
      };
    };
}
