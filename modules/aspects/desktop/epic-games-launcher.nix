_: {
  flake.modules.nixos.epic-games-launcher = { pkgs, ... }: {
    environment.systemPackages = [ pkgs.epic-games-launcher ];
  };
}
