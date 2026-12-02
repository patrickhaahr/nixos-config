_: {
  flake.modules.nixos.easy-anti-cheat =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      specialisation = "eac";
      entry = "cachyos-eac.conf";

      sources = lib.importJSON ./sources.json;
      fetchCachyos =
        name:
        pkgs.fetchurl {
          url = "https://mirror.cachyos.org/repo/x86_64/cachyos/${sources.${name}.file}";
          inherit (sources.${name}) hash;
        };
      unpackCachyos =
        name:
        pkgs.runCommand "${name}-${sources.${name}.version}" { nativeBuildInputs = [ pkgs.zstd ]; } ''
          mkdir -p $out
          tar --zstd -xf ${fetchCachyos name} -C $out usr
        '';

      ca = "${unpackCachyos "cachyos-eac-signing-key"}/usr/share/cachyos-eac/cachyos-eac-ca";
      bootEfi = "${unpackCachyos "systemd-boot-cachyos-signed"}/usr/lib/systemd/boot/efi/systemd-bootx64.efi.signed";

      kernel = pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
        pname = "linux-cachyos-eac";
        version = lib.head (lib.splitString "-" sources.linux-cachyos-eac.version);
        src = fetchCachyos "linux-cachyos-eac";
        nativeBuildInputs = [
          pkgs.zstd
          pkgs.kmod
        ];
        dontUnpack = true;
        dontFixup = true;
        installPhase = ''
          mkdir -p $out/lib/modules
          tar --zstd -xf $src -C $out/lib/modules --strip-components=3 usr/lib/modules
          depmod -b $out ${finalAttrs.passthru.modDirVersion}
          ln -s lib/modules/${finalAttrs.passthru.modDirVersion}/vmlinuz $out/bzImage
        '';
        passthru = {
          modDirVersion = "${sources.linux-cachyos-eac.version}-cachyos-eac";
          target = "bzImage";
          buildDTBs = false;
          kernelOlder = lib.versionOlder finalAttrs.version;
          kernelAtLeast = lib.versionAtLeast finalAttrs.version;
          configfile =
            pkgs.runCommand "linux-cachyos-eac-config"
              {
                nativeBuildInputs = [
                  pkgs.zstd
                  pkgs.gnugrep
                ];
              }
              ''
                tar --zstd -xOf ${finalAttrs.src} usr/lib/modules/${finalAttrs.passthru.modDirVersion}/vmlinuz > vmlinuz
                payload=$(LC_ALL=C grep -obUaP '\x28\xb5\x2f\xfd' vmlinuz | head -n1 | cut -d: -f1)
                tail -c +$((payload + 1)) vmlinuz | zstd -dcq > vmlinux || true
                ikconfig=$(LC_ALL=C grep -obUa IKCFG_ST vmlinux | head -n1 | cut -d: -f1)
                tail -c +$((ikconfig + 9)) vmlinux | gunzip -c > $out || true
                grep -q '^CONFIG_MODULES=y$' $out
              '';
          config = rec {
            isSet = name: name == "MODULES";
            isYes = isSet;
            isEnabled = isSet;
          };
          features = {
            efiBootStub = true;
            netfilterRPFilter = true;
            ia32Emulation = true;
          };
          override =
            args:
            let
              requested = if lib.isFunction args then args { } else args;
            in
            if (requested.kernelPatches or [ ]) != [ ] then
              throw "linux-cachyos-eac is CachyOS-signed and cannot take kernelPatches"
            else
              finalAttrs.finalPackage;
        };
        meta.sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      });

      install-entry = pkgs.writeShellApplication {
        name = "install-eac-entry";
        runtimeInputs = with pkgs; [
          coreutils
          diffutils
          efibootmgr
          gnugrep
          gnused
          sbsigntool
          util-linux
          config.systemd.package
        ];
        runtimeEnv = {
          SPECIALISATION = specialisation;
          ESP = config.boot.loader.efi.efiSysMountPoint;
          CA = "${ca}.crt";
          BOOT_EFI = bootEfi;
          ENTRY = entry;
          TITLE = "Fortnite (CachyOS EAC)";
        };
        text = builtins.readFile ./install-entry.sh;
      };
    in
    {
      assertions = [
        {
          assertion = config.boot.loader.external.enable;
          message = "easy-anti-cheat installs its boot entry after the external boot loader hook (lanzaboote)";
        }
      ];

      systemd.tmpfiles.rules = [
        "d /usr/lib/systemd/system 0755 root root -"
        "d /usr/local/bin 0755 root root -"
      ];

      system.build.installBootLoader = lib.mkForce (
        pkgs.writeShellScript "install-bootloader" ''
          ${config.boot.loader.external.installHook} "$@"
          ${lib.getExe install-entry} "$1" || echo "warning: the CachyOS EAC boot entry was not updated" >&2
        ''
      );

      environment.etc."easy-anti-cheat/cachyos-eac-ca.der".source = "${ca}.der";

      specialisation.${specialisation}.configuration = {
        boot = {
          kernelPackages = lib.mkForce (
            lib.makeExtensible (_: {
              inherit kernel;
              inherit (pkgs) stdenv;
              inherit (kernel) kernelOlder kernelAtLeast;
            })
          );
          kernelPatches = lib.mkForce [ ];
          extraModulePackages = lib.mkForce [ ];
          kernelParams = [
            "lockdown=integrity"
            "iommu.passthrough=0"
            "intel_iommu=on"
            "module.sig_enforce=1"
            "sysctl.kernel.kexec_load_disabled=1"
          ];
        };
        security.lsm = lib.mkForce [
          "landlock"
          "lockdown"
          "yama"
          "integrity"
          "bpf"
        ];
      };
    };
}
