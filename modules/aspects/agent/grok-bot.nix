{ inputs, ... }:
{
  flake.modules.nixos.grok-bot =
    { pkgs, ... }:
    {
      environment.systemPackages = [
        inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.grok-bot
      ];
    };
}
