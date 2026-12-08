{ self, ... }:
{
  flake.modules.nixos.homelab-radarr = (import ./_shared.nix { inherit self; }).servarr {
    name = "radarr";
    writesMedia = true;
  };
}
