{ self, inputs, ... }:
{
  perSystem =
    {
      lib,
      pkgs,
      system,
      ...
    }:
    let
      config = self.nixosConfigurations.lili.config;
      hermes = config.users.users.hermes;
      hddOwnerUid = 1000;
      hddOwners = lib.attrNames (lib.filterAttrs (_: user: user.uid == hddOwnerUid) config.users.users);
      hddGroups = lib.attrNames (
        lib.filterAttrs (_: group: group.gid == hddOwnerUid) config.users.groups
      );
      liliPkgs = self.nixosConfigurations.lili.pkgs;
      mainPkgs = inputs.nixpkgs.legacyPackages.aarch64-linux;
      latestNames = lib.attrNames (self.overlays.lili-latest-packages mainPkgs mainPkgs);
      behindMain = lib.filter (
        name: lib.getVersion liliPkgs.${name} != lib.getVersion mainPkgs.${name}
      ) latestNames;
      hermesKey = lib.removeSuffix "\n" (builtins.readFile ../../../secrets/hermes/hosts.pub);
      failures = lib.filter (failure: failure != "") [
        (lib.optionalString config.sops.useSystemdActivation "sops decrypts in a systemd unit, not the activation script")
        (lib.optionalString (lib.elem "wheel" hermes.extraGroups) "hermes is in wheel")
        (lib.optionalString (lib.elem "hermes" config.users.groups.wheel.members) "hermes is a wheel member")
        (lib.optionalString (
          hermes.uid == hddOwnerUid
        ) "hermes has uid ${toString hddOwnerUid}, which owns the HDD's data")
        (lib.optionalString (hddOwners != [ "ph" ])
          "uid ${toString hddOwnerUid}, which owns the HDD's data, belongs to ${builtins.toJSON hddOwners}, not ph alone"
        )
        (lib.optionalString (hddGroups != [ "ph" ])
          "gid ${toString hddOwnerUid}, which owns the HDD's data, belongs to ${builtins.toJSON hddGroups}, not ph alone"
        )
        (lib.optionalString (
          config.dataDisks.partitions.hdd.owner != "ph" || config.users.users.ph.group != "ph"
        ) "the HDD's root is not owned by ph:ph")
        (lib.optionalString (behindMain != [ ]) "packages behind the main pin: ${toString behindMain}")
        (lib.optionalString (
          lib.getVersion config.services.postgresql.package != lib.getVersion mainPkgs.postgresql_18
        ) "services.postgresql.package is not the main pin's postgresql_18")
        (lib.optionalString (
          hermes.openssh.authorizedKeys.keys != [ hermesKey ]
        ) "hermes does not trust exactly Hermes's hosts key")
      ];
      secretsRule = pkgs.writeText "lili-secrets-rule.py" ''
        import re
        import sys

        import yaml

        text = open(sys.argv[1]).read()
        zaza = re.search(r"&zaza (age1\w+)", text).group(1)
        rule = next(r for r in yaml.safe_load(text)["creation_rules"] if re.search(r["path_regex"], "secrets/lili.yaml"))
        recipients = [key for group in rule["key_groups"] for key in group["age"]]
        actual = [entry["recipient"] for entry in yaml.safe_load(open(sys.argv[2]))["sops"]["age"]]
        assert zaza not in recipients, "the lili rule includes zaza"
        assert zaza not in actual, "secrets/lili.yaml is encrypted to zaza"
      '';
    in
    {
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        lili-wiring =
          if failures == [ ] then
            pkgs.runCommand "lili-wiring"
              { nativeBuildInputs = [ (pkgs.python3.withPackages (ps: [ ps.pyyaml ])) ]; }
              ''
                python3 -I ${secretsRule} ${../../../.sops.yaml} ${../../../secrets/lili.yaml}
                touch $out
              ''
          else
            throw "lili wiring failures: ${builtins.toJSON failures}";
      };
    };
}
