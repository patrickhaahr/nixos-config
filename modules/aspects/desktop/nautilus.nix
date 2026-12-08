{ self, ... }:
{
  flake.modules.nixos.nautilus = { pkgs, ... }: {
    imports = [ self.modules.nixos.desktop-session ];
    environment.systemPackages = [ pkgs.nautilus ];
    services = {
      gvfs.enable = true;
      udisks2.enable = true;
    };
    desktop.binds."Mod+E".command = [ "nautilus" ];
  };
}
