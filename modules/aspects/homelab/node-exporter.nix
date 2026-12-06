_: {
  flake.modules.nixos.homelab-node-exporter =
    { config, ... }:
    let
      node = config.services.prometheus.exporters.node;
    in
    {
      key = "homelab-node-exporter";

      services.prometheus.exporters.node = {
        enable = true;
        listenAddress = "127.0.0.1";
        enabledCollectors = [ "systemd" ];
      };

      services.nginx.virtualHosts."node-exporter.${config.homelab.domain}".locations."/" = {
        proxyPass = "http://127.0.0.1:${toString node.port}";
        extraConfig = config.homelab.privateClientsOnly;
      };
    };
}
