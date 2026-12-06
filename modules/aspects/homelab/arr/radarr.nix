{ self, ... }:
{
  flake.modules.nixos.homelab-radarr = (import ./_shared.nix { inherit self; }).servarr {
    name = "radarr";
    database = "radarr.db";
    api = "v3";
    library = {
      folder = "movies";
      category = "movies";
      categoryField = "movieCategory";
      triggers = [
        "onDownload"
        "onUpgrade"
        "onRename"
        "onMovieDelete"
        "onMovieFileDelete"
        "onMovieFileDeleteForUpgrade"
      ];
    };
  };
}
