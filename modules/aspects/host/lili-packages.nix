{ self, inputs, ... }:
{
  flake.overlays.lili-latest-packages =
    _final: prev:
    let
      latest = import inputs.nixpkgs {
        inherit (prev.stdenv.hostPlatform) system;
        config.allowUnfree = true;
      };
    in
    prev.lib.genAttrs [
      "bazarr"
      "forgejo"
      "homepage-dashboard"
      "immich"
      "immich-machine-learning"
      "postgresql_18"
      "prowlarr"
      "qbittorrent-nox"
      "radarr"
      "seerr"
      "sonarr"
    ] (name: latest.${name});

  flake.modules.nixos.lili-latest-packages =
    { pkgs, ... }:
    {
      nixpkgs.overlays = [ self.overlays.lili-latest-packages ];
      services.postgresql.package = pkgs.postgresql_18;
    };
}
