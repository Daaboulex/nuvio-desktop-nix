{
  description = "Nix flake for Nuvio Desktop, the open-source media app, built from source";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    std = {
      url = "github:Daaboulex/nix-packaging-standard/release";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.git-hooks.follows = "git-hooks";
    };
    jail-nix.url = "git+https://git.sr.ht/~alexdavid/jail.nix";
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "aarch64-linux"
        "x86_64-linux"
      ];

      imports = [ inputs.std.flakeModules.base ];

      perSystem =
        {
          pkgs,
          self',
          system,
          ...
        }:
        let
          sandbox = import ./sandbox.nix {
            jailLib = inputs.jail-nix.lib;
            inherit pkgs;
          };
          probe = pkgs.writeShellApplication {
            name = "nuvio-sandbox-probe";
            runtimeInputs = [
              pkgs.coreutils
              pkgs.findutils
              pkgs.glibc.bin
              pkgs.gnugrep
              pkgs.xdpyinfo
            ];
            text =
              builtins.replaceStrings
                [ "@gdbus@" "@passedWhenSet@" ]
                [ "${pkgs.glib.bin}/bin/gdbus" (pkgs.lib.concatStringsSep " " sandbox.passedWhenSet) ]
                (builtins.readFile ./sandbox-probe.sh);
          };
          clip = pkgs.runCommand "nuvio-test-clip.mkv" { nativeBuildInputs = [ pkgs.ffmpeg-headless ]; } ''
            ffmpeg -v error -f lavfi -i testsrc=size=320x180:rate=10:duration=90 -f matroska "$out"
          '';
          probeDeclared = sandbox.wrap "nuvio-sandbox-probe-declared" (pkgs.lib.getExe probe);
        in
        {
          packages = {
            default = sandbox.confine self'.packages.unconfined;
            unconfined = pkgs.callPackage ./package.nix { };
            sandbox-proof = pkgs.writeShellApplication {
              name = "nuvio-sandbox-proof";
              text = ''
                host_net_ns=$(readlink /proc/self/ns/net)
                if [ -e /dev/dri ]; then host_has_dri=yes; else host_has_dri=no; fi
                host_charmap=$(${pkgs.glibc.bin}/bin/locale charmap)
                outside_path=$(readlink -f "$0")
                verdict=0
                echo "== inside the sandbox"
                ${pkgs.lib.getExe probeDeclared} "$host_net_ns" "$host_has_dri" "$host_charmap" "$outside_path" "''${DISPLAY:-}" || verdict=1
                echo "== no sandbox, which has to fail"
                if unconfined=$(XDG_CONFIG_HOME="''${XDG_CONFIG_HOME:-$HOME/.config}" XDG_CACHE_HOME="''${XDG_CACHE_HOME:-$HOME/.cache}" ${pkgs.lib.getExe probe} "$host_net_ns" "$host_has_dri" "$host_charmap" "$outside_path" "''${DISPLAY:-}" 2>&1); then
                  echo "the probe passed with no sandbox, so it proves nothing"
                  verdict=1
                else
                  tail -n 1 <<<"$unconfined"
                fi
                exit "$verdict"
              '';
            };
          };

          checks.no-crash-report-address = pkgs.runCommand "nuvio-no-crash-report-address" { } ''
            if grep -E '^SENTRY_(DESKTOP_)?DSN=.' ${self'.packages.unconfined.buildConstants}; then
              echo "the build constants name a crash-report address, so the build would send crash reports"
              exit 1
            fi
            touch "$out"
          '';

          checks.player-starts-bare = inputs.std.lib.guiStartsBare {
            inherit pkgs;
            seconds = 60;
            app = pkgs.writeShellApplication {
              name = "nuvio-player-start";
              runtimeInputs = [
                pkgs.coreutils
                pkgs.gnugrep
                pkgs.xwayland-satellite
              ];
              text = ''
                export DISPLAY=:42
                export __EGL_VENDOR_LIBRARY_FILENAMES=${pkgs.mesa}/share/glvnd/egl_vendor.d/50_mesa.json
                export __GLX_VENDOR_LIBRARY_NAME=mesa LIBGL_DRIVERS_PATH=${pkgs.mesa}/lib/dri LD_LIBRARY_PATH=${pkgs.mesa}/lib
                export NUVIO_BRIDGE_DEBUG=1 NUVIO_DESKTOP_SMOKE_PLAYER_URL=${clip}
                xwayland-satellite "$DISPLAY" -nolisten local &
                until [ -S /tmp/.X11-unix/X42 ]; do sleep 0.1; done
                ${self'.packages.unconfined}/libexec/nuvio-unsandboxed >"$HOME/log" 2>&1 &
                app=$!
                until grep -q 'overlay cursor hidden' "$HOME/log"; do
                  if [ "$SECONDS" -ge 45 ]; then
                    cat "$HOME/log"
                    echo "the player's controls page never asked to hide itself, so it did not load"
                    exit 1
                  fi
                  sleep 1
                done
                wait "$app"
                cat "$HOME/log"
                echo "the app stopped by itself"
                exit 1
              '';
            };
          };

          checks.overlay-resolves =
            let
              overlaid = import inputs.nixpkgs {
                inherit system;
                overlays = [ inputs.self.overlays.default ];
              };
            in
            pkgs.runCommand "nuvio-overlay-resolves" { } ''
              test -x ${overlaid.nuvio-desktop}/bin/nuvio
              touch "$out"
            '';

          checks.no-torrent-engine = pkgs.runCommand "nuvio-no-torrent-engine" { } ''
            found=$(find -L ${self'.packages.unconfined} -name '*nuvio_engine*')
            if [ -n "$found" ]; then
              echo "the package ships a torrent engine library: $found"
              exit 1
            fi
            touch "$out"
          '';
        };

      flake.overlays.default = final: _prev: {
        nuvio-desktop =
          (import ./sandbox.nix {
            jailLib = inputs.jail-nix.lib;
            pkgs = final;
          }).confine
            (final.callPackage ./package.nix { });
      };
    };
}
