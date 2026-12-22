{ self, ... }:
{
  flake.modules.nixos.homelab-seerr-signal =
    { config, pkgs, ... }:
    let
      credential = "/var/lib/seerr-signal-credentials/config";
      seerr = "seerr.${self.nixosConfigurations.lili.config.homelab.domain}";
    in
    {
      services.nginx.virtualHosts."seerr-signal.${config.homelab.domain}".locations."= /webhook" = {
        proxyPass = "http://127.0.0.1:18764";
        extraConfig = config.homelab.privateClientsOnly + ''
          client_max_body_size 16k;
        '';
      };

      systemd.services.seerr-signal = {
        wantedBy = [ "multi-user.target" ];
        unitConfig.ConditionPathExists = credential;
        serviceConfig = {
          ExecStart = "${pkgs.python3}/bin/python ${./notify.py} ${seerr}";
          LoadCredential = "config:${credential}";
          DynamicUser = true;
          StateDirectory = "seerr-signal";
          StateDirectoryMode = "0700";
          WorkingDirectory = "/var/lib/seerr-signal";
          UMask = "0077";
          ProtectHome = true;
          PrivateTmp = true;
          Restart = "on-failure";
          RestartSec = 10;
        };
      };
    };
}
