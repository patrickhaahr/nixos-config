_: {
  flake.modules.nixos.homelab-dns-over-https =
    { config, ... }:
    let
      locations = {
        "/".return = "404";
        "= /dns-query" = {
          proxyPass = "http://10.0.10.1:3000";
          extraConfig = ''
            access_log off;
            ${config.homelab.privateClientsOnly}'';
        };
      };
    in
    {
      services.nginx.virtualHosts = {
        "dns.${config.homelab.domain}" = { inherit locations; };
        "dns.haahr.me" = { inherit locations; };
      };
    };
}
