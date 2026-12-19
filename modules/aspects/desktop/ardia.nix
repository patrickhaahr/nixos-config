{ inputs, ... }: {
  flake.modules.nixos.ardia =
    { pkgs, ... }:
    {
      environment.systemPackages = [ inputs.ardia.packages.${pkgs.stdenv.hostPlatform.system}.default ];
    };
}
