_: {
  flake.modules.homeManager.devenv =
    { pkgs, lib, ... }:
    {
      home.packages = [ pkgs.devenv ];

      xdg.configFile."direnv/direnvrc".source = pkgs.runCommand "devenv-direnvrc" { } ''
        ${lib.getExe pkgs.devenv} direnvrc > "$out"
      '';
    };
}
