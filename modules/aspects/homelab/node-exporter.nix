{ self, ... }:
let
  fsTypesExcludeFlag = "--collector.filesystem.fs-types-exclude=";
in
{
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
        extraFlags = [
          "${fsTypesExcludeFlag}^(autofs|binfmt_misc|bpf|cgroup2?|configfs|debugfs|devpts|devtmpfs|fusectl|hugetlbfs|iso9660|mqueue|nsfs|overlay|proc|procfs|pstore|rpc_pipefs|securityfs|selinuxfs|squashfs|erofs|sysfs|tracefs|nfs|nfs4)$"
        ];
      };

      services.nginx.virtualHosts."node-exporter.${config.homelab.domain}".locations."/" = {
        proxyPass = "http://127.0.0.1:${toString node.port}";
        extraConfig = config.homelab.privateClientsOnly;
      };
    };

  perSystem =
    { lib, pkgs, ... }:
    let
      exporterHosts = lib.filterAttrs (
        _: host: host.config.services.prometheus.exporters.node.enable
      ) self.nixosConfigurations;

      problems =
        host: c:
        let
          flags = lib.filter (lib.hasPrefix fsTypesExcludeFlag) c.services.prometheus.exporters.node.extraFlags;
          regex = lib.removePrefix fsTypesExcludeFlag (lib.head flags);
          networkMounts = lib.filterAttrs (_: fs: lib.hasPrefix "nfs" fs.fsType) c.fileSystems;
        in
        if lib.length flags != 1 then
          [ "${host}: node exporter has ${toString (lib.length flags)} fs-types-exclude flags, expected 1" ]
        else
          lib.mapAttrsToList (
            mount: fs: "${host}: node exporter statfs()es network mount ${mount} (${fs.fsType})"
          ) (lib.filterAttrs (_: fs: builtins.match regex fs.fsType == null) networkMounts);

      failures = lib.concatLists (lib.mapAttrsToList (host: h: problems host h.config) exporterHosts);
    in
    {
      checks.node-exporter =
        if failures == [ ] then
          pkgs.runCommand "node-exporter" { } "touch $out"
        else
          throw "node-exporter check failed:\n${lib.concatStringsSep "\n" failures}";
    };
}
