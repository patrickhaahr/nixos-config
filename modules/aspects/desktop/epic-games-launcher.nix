{ self, ... }:
{
  flake.modules.nixos.epic-games-launcher =
    { pkgs, ... }:
    {
      imports = [ self.modules.nixos.desktop-session ];

      environment.systemPackages = [ pkgs.epic-games-launcher ];
      desktop.capsLockWindows = [
        {
          appId = "^steam_proton$";
          title = "^Fortnite";
        }
      ];
    };
}
