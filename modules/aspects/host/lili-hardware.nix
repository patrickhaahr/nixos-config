{ inputs, ... }:
{
  flake.modules.nixos.lili-hardware = {
    imports = with inputs.nixos-raspberrypi.nixosModules; [
      raspberry-pi-5.base
      raspberry-pi-5.bluetooth
      sd-image
    ];
  };
}
