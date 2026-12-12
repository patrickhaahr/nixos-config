{
  flake.modules.nixos.roblox =
    { pkgs, lib, ... }:
    let
      studioMcp = pkgs.writeShellApplication {
        name = "roblox-studio-mcp";
        runtimeInputs = [ pkgs.gnugrep ];
        text = ''
          wine_bin=$(grep -aom1 '/nix/store/[a-z0-9]\{32\}-wine64-[^/:]*/bin' ${lib.getExe pkgs.vinegar})
          appdata="''${XDG_DATA_HOME:-$HOME/.local/share}/vinegar/appdata"
          export WINEPREFIX="''${XDG_DATA_HOME:-$HOME/.local/share}/vinegar/prefixes/studio"
          export WINEDEBUG=-all
          exec "$wine_bin/wine" cmd /c "Z:''${appdata//\//\\}\\Roblox\\mcp.bat" "$@"
        '';
      };
    in
    {
      environment.systemPackages = [
        pkgs.vinegar
        studioMcp
      ];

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
