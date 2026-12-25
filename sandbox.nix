{
  jailLib,
  pkgs,
}:
let
  jail = jailLib.extend {
    inherit pkgs;
    basePermissions =
      combinators: with combinators; [
        (unsafe-add-raw-args ''--proc /proc --dev /dev --tmpfs /tmp --tmpfs "$HOME" --clearenv'')
        (fwd-env "HOME")
        (add-pkg-deps [ pkgs.coreutils ])
        bind-nix-store-runtime-closure
      ];
  };

  passedWhenSet = [
    "LANG"
    "LC_ALL"
    "TZ"
    "XCURSOR_SIZE"
    "GTK_THEME"
    "NUVIO_BRIDGE_DEBUG"
    "NUVIO_MPV_GPU_CONTEXT"
    "NUVIO_MPV_HWDEC"
    "NUVIO_MPV_AUDIO_DEVICE"
    "NUVIO_TRAILER_DEBUG"
    "NUVIO_DESKTOP_SMOKE_PLAYER_URL"
  ];

  permissions =
    combinators:
    with combinators;
    [
      (share-ns "net")
      time-zone
      (readonly "/sys")
      (tmpfs "/run")
      (add-runtime ''
        config_home="''${XDG_CONFIG_HOME:-$HOME/.config}"
        cache_home="''${XDG_CACHE_HOME:-$HOME/.cache}"
        runtime_dir="''${XDG_RUNTIME_DIR:?XDG_RUNTIME_DIR is not set, so there is no session to attach to}"
        : "''${WAYLAND_DISPLAY:?WAYLAND_DISPLAY is not set: the app needs a Wayland session, which its own X server draws into}"
        export DBUS_SESSION_BUS_ADDRESS="''${DBUS_SESSION_BUS_ADDRESS:-unix:path=$runtime_dir/bus}"
        state="$config_home/nuvio"
        cache="$cache_home/nuvio"
        mkdir -p "$state" "$cache"

        udev_says() {
          ${pkgs.gnugrep}/bin/grep -qxF "E:$2" "/run/udev/data/c$(stat -c '%Hr:%Lr' "$1")"
        }
        pass_device() {
          RUNTIME_ARGS+=(--dev-bind "$1" "$1")
        }
        if [ -e /dev/dri ]; then
          pass_device /dev/dri
        fi
        for node in /dev/nvidia* /dev/nvidia-caps/*; do
          if [ -c "$node" ]; then
            pass_device "$node"
          fi
        done
        for node in /dev/input/event* /dev/input/js*; do
          if [ -c "$node" ] && udev_says "$node" ID_INPUT_JOYSTICK=1; then
            pass_device "$node"
          fi
        done
        for node in /dev/video*; do
          if [ -c "$node" ] && udev_says "$node" ID_V4L_CAPABILITIES=:; then
            pass_device "$node"
            for media in "/sys/dev/char/$(stat -c '%Hr:%Lr' "$node")/device"/media*; do
              if [ -c "/dev/''${media##*/}" ]; then
                pass_device "/dev/''${media##*/}"
              fi
            done
          fi
        done

        cursor_theme="''${XCURSOR_THEME:-}"
        if [ -z "$cursor_theme" ] && reply=$(${pkgs.glib.bin}/bin/gdbus call --session --timeout 2 \
          --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop \
          --method org.freedesktop.portal.Settings.ReadOne org.gnome.desktop.interface cursor-theme); then
          cursor_theme=$(cut -d "'" -f 2 <<<"$reply")
        fi
        IFS=: read -ra data_folders <<<"$HOME/.local/share:''${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
        for folder in "''${data_folders[@]}"; do
          if [ -n "$cursor_theme" ] && [ -d "$folder/icons/$cursor_theme/cursors" ]; then
            RUNTIME_ARGS+=(
              --ro-bind "$(readlink -f "$folder/icons/$cursor_theme/cursors")" "/run/icons/$cursor_theme/cursors"
              --setenv XCURSOR_PATH /run/icons
              --setenv XCURSOR_THEME "$cursor_theme"
            )
            break
          fi
        done

        if [ -n "''${LOCALE_ARCHIVE:-}" ] && [ -e "$LOCALE_ARCHIVE" ]; then
          locale_archive=$(readlink -f "$LOCALE_ARCHIVE")
          RUNTIME_ARGS+=(--ro-bind "$locale_archive" "$locale_archive" --setenv LOCALE_ARCHIVE "$locale_archive")
        fi
      '')
      (unsafe-add-raw-args ''--dir "$runtime_dir"'')
      (add-cleanup ''
        if [ -n "''${PROXIED_DBUS_SOCKET_DIR-}" ]; then
          rm -rf "$PROXIED_DBUS_SOCKET_DIR"
        fi
      '')
      (readwrite (noescape ''"$state"''))
      (readwrite (noescape ''"$cache"''))
      (write-text "/etc/machine-id" "${builtins.hashString "md5" "nuvio"}\n")
      (try-readonly "/etc/passwd")
      (try-readonly "/run/udev")
      (try-readonly "/run/nscd")
      (try-readonly "/run/systemd/resolve")
      (try-readonly (noescape ''"$runtime_dir/pipewire-0"''))
      (try-readonly (noescape ''"$runtime_dir/pulse"''))
      (readonly (noescape ''"$runtime_dir/$WAYLAND_DISPLAY"''))
      (fwd-env "WAYLAND_DISPLAY")
      (set-env "XDG_RUNTIME_DIR" (noescape ''"$runtime_dir"''))
      (set-env "DISPLAY" ":42")
      (wrap-entry (entry: ''
        ${pkgs.lib.getExe pkgs.xwayland-satellite} "$DISPLAY" -nolisten local &
        x_server=$!
        until [ -S "/tmp/.X11-unix/X''${DISPLAY#:}" ]; do
          kill -0 "$x_server"
          sleep 0.05
        done
        unset WAYLAND_DISPLAY
        ${entry}
      ''))
      (set-env "USER" (noescape ''"''${USER:-nuvio}"''))
      (set-env "XDG_CONFIG_HOME" (noescape ''"$config_home"''))
      (set-env "XDG_CACHE_HOME" (noescape ''"$cache_home"''))
      (set-env "MESA_SHADER_CACHE_DIR" (noescape ''"$cache/mesa"''))
      (set-env "JAVA_TOOL_OPTIONS" (noescape ''"-Djava.util.prefs.userRoot=$state/java-prefs"''))
      (set-env "NIXOS_XDG_OPEN_USE_PORTAL" "1")
      (set-env "NO_AT_BRIDGE" "1")
      (dbus {
        call = [
          "org.freedesktop.portal.Desktop=org.freedesktop.portal.OpenURI.OpenURI@/org/freedesktop/portal/desktop"
          "org.freedesktop.portal.Desktop=org.freedesktop.DBus.Introspectable.Introspect@/org/freedesktop/portal/desktop"
          "org.freedesktop.ScreenSaver=org.freedesktop.ScreenSaver.Inhibit@/org/freedesktop/ScreenSaver"
          "org.freedesktop.ScreenSaver=org.freedesktop.ScreenSaver.UnInhibit@/org/freedesktop/ScreenSaver"
          "org.gnome.SessionManager=org.gnome.SessionManager.Inhibit@/org/gnome/SessionManager"
          "org.gnome.SessionManager=org.gnome.SessionManager.Uninhibit@/org/gnome/SessionManager"
        ];
        own = [ "org.mpris.MediaPlayer2.nuvio.*" ];
      })
    ]
    ++ map runtime-deep-ro-bind [
      "/etc/fonts"
      "/etc/hosts"
      "/etc/nsswitch.conf"
      "/etc/resolv.conf"
      "/etc/ssl"
      "/run/opengl-driver"
    ]
    ++ map try-fwd-env passedWhenSet;
in
{
  inherit passedWhenSet;
  wrap = name: entry: jail name entry permissions;
  confine =
    app:
    pkgs.runCommand "${app.pname}-${app.version}"
      {
        inherit (app) pname version;
        passthru.unconfined = app;
        meta = app.meta // {
          mainProgram = "nuvio";
        };
      }
      ''
        mkdir -p $out/bin
        ln -s ${app}/share $out/share
        ln -s ${
          pkgs.lib.getExe (jail "nuvio" "${app}/libexec/nuvio-unsandboxed" permissions)
        } $out/bin/nuvio
      '';
}
