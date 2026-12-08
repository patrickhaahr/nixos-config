{ self, ... }:
{
  flake.modules.nixos.identity-ph-lili = {
    imports = [ self.modules.nixos.home-manager ];

    users.users.ph = {
      isNormalUser = true;
      uid = 1000;
      group = "ph";
      extraGroups = [ "wheel" ];
      openssh.authorizedKeys.keyFiles = [ ./ph-vivi.pub ];
    };
    users.groups.ph.gid = 1000;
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
