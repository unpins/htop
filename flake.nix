{
  description = "htop as a single self-contained binary";

  nixConfig = {
    extra-substituters = [ "https://unpins.cachix.org" ];
    extra-trusted-public-keys = [ "unpins.cachix.org-1:DDaShjbZ8VvcqxeTcAU3kV9vxZQBlyb7V/uLBHfTynI=" ];
  };

  inputs.unpins-lib.url = "github:unpins/nix-lib";

  outputs = { self, unpins-lib }:
    unpins-lib.lib.mkStandaloneFlake {
      inherit self;
      name = "htop";
      smoke = [ "--version" ];
      smokePattern = "^htop [0-9]+\\.[0-9]+";

      engine = "unpin-llvm";
      multicall = {
        # The mega relinks from bitcode, so it can't see htop's own configure
        # -framework flags — declare them here so the mega-link names them.
        requires.frameworks = [ "IOKit" "CoreFoundation" ];
        programs = [{ name = "htop"; }];
      };

      build = pkgs:
        let
          p = pkgs.pkgsStatic;
          # Fallback terminfo is baked centrally for every engine ncurses, linux +
          # darwin (native-overlay/ncurses.nix), so p.ncurses already carries it.
        in
        if p.stdenv.hostPlatform.isLinux then
          (p.htop.override {
            # nixpkgs turns sensors off for static builds (`sensorsSupport ?
            # isLinux && !isStatic`), but htop's BUILD_STATIC path links
            # libsensors directly instead of dlopen'ing it: the CPU temperature
            # meter works.
            sensorsSupport = true;
            # lm_sensors propagates perl+bash for sensors-detect, which we don't
            # ship; drop them and the script.
            lm_sensors = p.lm_sensors.overrideAttrs (old: {
              propagatedBuildInputs = p.lib.filter
                (i: !builtins.elem (i.pname or "") [ "perl" "bash" ])
                (old.propagatedBuildInputs or [ ]);
              postInstall = (old.postInstall or "") + ''
                rm -f $out/bin/sensors-detect $out/bin/sensors-conf-convert
                rm -f $out/sbin/sensors-detect $out/sbin/sensors-conf-convert
              '';
            });
          }).overrideAttrs (_: {
            # nixpkgs' postPatch also rewrites linux/LibNl.c's dlopen sonames
            # (delay accounting) to store paths, a runtime-closure leak that a
            # static binary can't use anyway; keep only its configure.ac edit.
            postPatch = ''
              substituteInPlace configure.ac \
                --replace-fail /usr/include/libnl3 ${p.lib.getDev p.libnl}/include/libnl3
            '';
          })
        else
          # darwin: the SDK-always engine gives htop's platform code the SDK
          # headers + frameworks; ncurses fallback-terminfo is centralized, so
          # plain pkgsStatic.htop is enough.
          p.htop;
    };
}
