{ self, inputs, ... }:
{
  flake.overlays.lili-latest-packages =
    _final: prev:
    let
      latest = import inputs.nixpkgs { inherit (prev.stdenv.hostPlatform) system; };
    in
    prev.lib.genAttrs [
      "bazarr"
      "forgejo"
      "homepage-dashboard"
      "immich"
      "postgresql_18"
      "qbittorrent-nox"
      "seerr"
    ] (name: latest.${name})
    // prev.lib.genAttrs [ "prowlarr" "radarr" "sonarr" ] (
      name:
      latest.${name}.override {
        dotnetCorePackages = latest.dotnetCorePackages // {
          sdk_10_0 = latest.dotnetCorePackages.sdk_10_0-bin;
          aspnetcore_10_0 = latest.dotnetCorePackages.aspnetcore_10_0-bin;
        };
      }
    );

  flake.modules.nixos.lili-latest-packages =
    { pkgs, ... }:
    {
      nixpkgs.overlays = [ self.overlays.lili-latest-packages ];
      services.postgresql.package = pkgs.postgresql_18;
    };
}
