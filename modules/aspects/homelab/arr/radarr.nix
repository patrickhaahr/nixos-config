{ self, ... }:
{
  flake.modules.nixos.homelab-radarr = (import ./_shared.nix { inherit self; }).servarr {
    name = "radarr";
    database = "radarr.db";
    writesMedia = true;
  };
}
