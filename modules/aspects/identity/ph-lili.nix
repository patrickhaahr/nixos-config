{ self, ... }:
{
  flake.modules.nixos.identity-ph-lili = {
    imports = [ self.modules.nixos.home-manager ];

    users.users.ph = {
      isNormalUser = true;
      extraGroups = [ "wheel" ];
      openssh.authorizedKeys.keyFiles = [ ./ph-vivi.pub ];
    };
    security.sudo.wheelNeedsPassword = false;

    home-manager.users.ph = {
      imports = [
        self.modules.homeManager.identity-ph
        self.modules.homeManager.nushell
      ];
      programs.neovim.enable = true;
      home.stateVersion = "26.05";
    };
  };
}
