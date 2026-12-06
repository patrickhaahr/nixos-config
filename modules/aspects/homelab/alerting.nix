{ self, ... }:
let
  ntfyAddress = "127.0.0.1:2586";
  topic = "homelab";
  tailnetOnly = ''
    allow 127.0.0.1;
    allow ::1;
    allow 100.64.0.0/10;
    allow fd7a:115c:a1e0::/48;
    deny all;
  '';
in
{
  flake.modules.nixos.homelab-alerting =
    { config, pkgs, ... }:
    let
      ntfyDomain = "ntfy.${config.homelab.domain}";
    in
    {
      imports = [ self.modules.nixos.sops ];

      services = {
        ntfy-sh = {
          enable = true;
          settings = {
            base-url = "https://${ntfyDomain}";
            listen-http = ntfyAddress;
            behind-proxy = true;
          };
        };

        nginx.virtualHosts.${ntfyDomain}.locations."/" = {
          proxyPass = "http://${ntfyAddress}";
          proxyWebsockets = true;
          extraConfig = ''
            ${tailnetOnly}
            proxy_buffering off;
            proxy_request_buffering off;
            proxy_connect_timeout 3m;
            proxy_send_timeout 3m;
            proxy_read_timeout 3m;
          '';
        };

        grafana.provision.alerting = {
          contactPoints.settings = {
            apiVersion = 1;
            contactPoints = [
              {
                orgId = 1;
                name = "ntfy";
                receivers = [
                  {
                    uid = "ntfy";
                    type = "webhook";
                    settings = {
                      url = "http://${ntfyAddress}/${topic}?template=grafana&priority=high";
                      httpMethod = "POST";
                      headers."X-Markdown" = "yes";
                      maxAlerts = 10;
                    };
                  }
                ];
              }
            ];
          };
          policies.settings = {
            apiVersion = 1;
            policies = [
              {
                orgId = 1;
                receiver = "ntfy";
              }
            ];
          };
        };
      };

      sops.secrets.healthchecks_ping_url = { };

      systemd.services.healthchecks-ping = {
        description = "Tell healthchecks.io that zaza is alive";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        serviceConfig = {
          Type = "oneshot";
          DynamicUser = true;
          LoadCredential = "url:${config.sops.secrets.healthchecks_ping_url.path}";
        };
        script = ''
          ${pkgs.curl}/bin/curl -fsS -m 10 --retry 5 -o /dev/null "$(cat "$CREDENTIALS_DIRECTORY/url")"
        '';
      };

      systemd.timers.healthchecks-ping = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "1m";
          OnUnitActiveSec = "5m";
        };
      };
    };

  perSystem =
    { lib, pkgs, ... }:
    let
      hosts = lib.filterAttrs (_: host: host.config.services.ntfy-sh.enable) self.nixosConfigurations;

      problems =
        host: c:
        let
          at = "${host}: alerting";
          ntfy = c.services.ntfy-sh.settings;
          vhost = c.services.nginx.virtualHosts."ntfy.${c.homelab.domain}".locations."/".extraConfig;
          prometheus = lib.findFirst (
            d: d.type == "prometheus"
          ) { } c.services.grafana.provision.datasources.settings.datasources;
        in
        lib.optional (ntfy.listen-http != ntfyAddress) "${at}: ntfy does not listen on ${ntfyAddress}"
        ++ lib.optional (
          !lib.hasInfix "deny all;" vhost || lib.hasInfix "192.168." vhost
        ) "${at}: ntfy is not tailnet-only"
        ++ lib.optional (
          (prometheus.uid or null) != "prometheus"
        ) "${at}: Grafana's Prometheus datasource lacks uid \"prometheus\"";

      failures = lib.concatLists (lib.mapAttrsToList (host: h: problems host h.config) hosts);
    in
    {
      checks.alerting =
        if failures == [ ] then
          pkgs.runCommand "alerting" { } "touch $out"
        else
          throw "alerting check failed:\n${lib.concatStringsSep "\n" failures}";
    };
}
