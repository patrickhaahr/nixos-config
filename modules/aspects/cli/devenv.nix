_: {
  flake.modules.homeManager.devenv =
    { pkgs, lib, ... }:
    let
      devenv = pkgs.devenv.override {
        nixVersions = pkgs.nixVersions // {
          nixComponents_git = pkgs.nixVersions.nixComponents_2_35;
        };
      };
    in
    {
      home.packages = [ devenv ];

      xdg.configFile."direnv/direnvrc".source = pkgs.runCommand "devenv-direnvrc" { } ''
        ${lib.getExe devenv} direnvrc > "$out"
      '';
    };
}
