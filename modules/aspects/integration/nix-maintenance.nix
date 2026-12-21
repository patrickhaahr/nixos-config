{ self, ... }:
{
  flake.modules.nixos = {
    nix-maintenance = {
      nix = {
        settings = {
          min-free = 20 * 1024 * 1024 * 1024;
          max-free = 50 * 1024 * 1024 * 1024;
        };

        gc = {
          automatic = true;
          dates = "daily";
          options = "--delete-older-than 7d";
        };

        optimise = {
          automatic = true;
          dates = [ "weekly" ];
        };
      };
    };

    zaza-maintenance =
      { lib, ... }:
      {
        imports = [ self.modules.nixos.nix-maintenance ];
        nix.settings.min-free = lib.mkForce (35 * 1024 * 1024 * 1024);
        nix.gc.options = lib.mkForce "--delete-older-than 3d";
        services.journald.settings.Journal.SystemMaxUse = "1G";
      };
  };
}
