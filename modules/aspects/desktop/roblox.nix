{
  flake.modules.nixos.roblox =
    { pkgs, ... }:
    {
      environment.systemPackages = [ pkgs.vinegar ];

      services.flatpak.enable = true;
      systemd.services.flatpak-sober = {
        description = "Install or update the Sober Roblox player from Flathub";
        wantedBy = [ "multi-user.target" ];
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        path = [ pkgs.flatpak ];
        serviceConfig.Type = "oneshot";
        script = ''
          flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
          flatpak install --system --noninteractive --or-update flathub org.vinegarhq.Sober
        '';
      };
    };
}
