{
  flake.modules.nixos.bloodshot = { pkgs, ... }: {
    environment.systemPackages = [
      (pkgs.stdenv.mkDerivation rec {
        pname = "bloodshot";
        version = "0.1.1";
        src = pkgs.fetchurl rec {
          sha256 = "81e318b5fcd81b150e132d4a982801979933cabb27cb2b17d537fe5045decb1f";
          url = "https://anoma.ly/release/bloodshot/files/${sha256}/bloodshot-${version}-linux-x64.tar.gz";
        };

        sourceRoot = ".";
        nativeBuildInputs = [ pkgs.autoPatchelfHook ];
        buildInputs = with pkgs; [
          wayland
          libxkbcommon
          libxcb
          harfbuzz
          fontconfig
          freetype
          libGLU
          fribidi
          libexif
          cairo
          ffmpeg_8
          zlib
          libpng
          stdenv.cc.cc.lib
        ];

        installPhase = ''
          install -Dm755 bloodshot "$out/bin/bloodshot"
          install -Dm644 -t "$out/share/doc/bloodshot" LICENSE THIRD-PARTY-NOTICES.md
        '';

        meta.platforms = [ "x86_64-linux" ];
      })
    ];
  };
}
