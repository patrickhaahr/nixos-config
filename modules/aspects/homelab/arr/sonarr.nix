{ self, ... }:
{
  flake.modules.nixos.homelab-sonarr = (import ./_shared.nix { inherit self; }).servarr {
    name = "sonarr";
    writesMedia = true;
  };
}
