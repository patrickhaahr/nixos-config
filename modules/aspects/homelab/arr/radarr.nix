{ self, ... }:
let
  shared = import ./_shared.nix { inherit self; };
in
{
  flake.modules.nixos.homelab-radarr = {
    imports = [
      (shared.servarr {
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
      })
    ];

    homelab.arr.provision.radarr.qualityProfiles.language = {
      id = shared.languages.any;
      name = "Any";
    };
  };
}
