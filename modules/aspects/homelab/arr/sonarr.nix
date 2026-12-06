{ self, ... }:
{
  flake.modules.nixos.homelab-sonarr = (import ./_shared.nix { inherit self; }).servarr {
    name = "sonarr";
    database = "sonarr.db";
    writesMedia = true;
  };
}
