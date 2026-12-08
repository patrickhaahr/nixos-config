{
  flake.modules.nixos.homelab-flaresolverr =
    { lib, ... }:
    {
      services.flaresolverr.enable = true;

      systemd.services.flaresolverr = {
        environment.HOST = "127.0.0.1";
        serviceConfig = {
          MemoryHigh = "1G";
          MemoryMax = "1500M";
          OOMScoreAdjust = 500;
          SystemCallFilter = lib.mkAfter [ "@setuid" ];
        };
      };
    };
}
