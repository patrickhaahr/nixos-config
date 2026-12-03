_: {
  flake.modules.nixos.homelab-dns-over-https =
    { config, ... }:
    {
      services.nginx.virtualHosts."dns.${config.homelab.domain}".locations = {
        "/".return = "404";
        "= /dns-query" = {
          proxyPass = "http://10.0.10.1:3000";
          extraConfig = ''
            access_log off;
            ${config.homelab.privateClientsOnly}'';
        };
      };
    };
}
