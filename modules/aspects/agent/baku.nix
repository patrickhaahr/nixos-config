{ self, ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      system,
      ...
    }:
    {
      packages = lib.optionalAttrs (system == "x86_64-linux") {
        baku = pkgs.stdenv.mkDerivation rec {
          pname = "baku";
          version = "0.7.5";
          src = pkgs.fetchurl {
            url = "https://anoma.ly/release/baku/files/6fb277ebde27c2454645a63e68ce93a7a7e7de82766e4c98cf35bc5a19a32ac5/baku-${version}-linux-x64.tar.zst";
            hash = "sha256-b7J3694nwkVGRaY+aM6Tp6fn3oJ2bkyYzzW8WhmjKsU=";
          };
          nativeBuildInputs = [
            pkgs.zstd
            pkgs.makeWrapper
          ];
          dontStrip = true;
          dontPatchELF = true;
          installPhase = ''
            mkdir -p "$out/libexec/baku" "$out/share/baku"
            mv bin lib "$out/libexec/baku/"
            mv skills LICENSE "$out/share/baku/"
            for executable in "$out"/libexec/baku/bin/*; do
              patchelf --set-interpreter "$(cat "$NIX_CC/nix-support/dynamic-linker")" "$executable"
            done
            makeWrapper "$out/libexec/baku/bin/ba" "$out/bin/ba" \
              --prefix XDG_DATA_DIRS : /run/opengl-driver/share \
              --prefix LD_LIBRARY_PATH : "${
                lib.makeLibraryPath (
                  with pkgs;
                  [
                    stdenv.cc.cc.lib
                    libx11
                    libxext
                    libsm
                    libice
                    libxt
                    libglvnd
                  ]
                )
              }:/run/opengl-driver/lib"
          '';
          meta.mainProgram = "ba";
        };
      };
    };

  flake.modules.homeManager.agent-baku =
    { pkgs, ... }:
    let
      baku = self.packages.${pkgs.stdenv.hostPlatform.system}.baku;
      skill = "${baku}/share/baku/skills/baku";
    in
    {
      agents.skills.packaged.baku = skill;
      home = {
        packages = [ baku ];
        file = {
          ".hermes/skills/baku".source = skill;
          ".hermes/profiles/homelab/skills/baku".source = skill;
        };
      };
    };
}
