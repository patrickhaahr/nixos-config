{ self, ... }:
{
  flake.modules.nixos.homelab-sonarr = (import ./_shared.nix { inherit self; }).servarr {
    name = "sonarr";
    database = "sonarr.db";
    api = "v3";
    library = {
      folder = "shows";
      category = "tv";
      categoryField = "tvCategory";
      triggers = [
        "onDownload"
        "onUpgrade"
        "onImportComplete"
        "onRename"
        "onSeriesDelete"
        "onEpisodeFileDelete"
        "onEpisodeFileDeleteForUpgrade"
      ];
    };
  };
}
