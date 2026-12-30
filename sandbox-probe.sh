host_net_ns="$1"
host_has_dri="$2"
host_charmap="$3"
outside_path="$4"
host_display="$5"

failures=0
pass() { echo "ok    $1"; }
fail() {
  echo "FAIL  $1"
  failures=$((failures + 1))
}
expect() {
  if [ "$2" = "$3" ]; then
    pass "$1"
  else
    fail "$1: expected $2, got $3"
  fi
}

state="${XDG_CONFIG_HOME:?}/nuvio"
cache="${XDG_CACHE_HOME:?}/nuvio"

home_entries=$(find "$HOME" -mindepth 1 -maxdepth 3 \( -path "$state" -o -path "$cache" \) -prune -o -print)
strays=0
while IFS= read -r entry; do
  [ -n "$entry" ] || continue
  case "$state/" in "$entry"/*) continue ;; esac
  case "$cache/" in "$entry"/*) continue ;; esac
  fail "the home holds $entry"
  strays=$((strays + 1))
done <<<"$home_entries"
expect "the home holds only the way to the app's two folders" "0" "$strays"

for folder in "$state" "$cache"; do
  if touch "$folder/.sandbox-probe" && rm "$folder/.sandbox-probe"; then
    pass "$folder is writable"
  else
    fail "$folder is not writable"
  fi
done

bus_folder=$(dirname "${DBUS_SESSION_BUS_ADDRESS#unix:path=}")
writable=0
while read -r _ _ _ root folder options rest; do
  case ",$options," in *,rw,*) ;; *) continue ;; esac
  case "${rest#*- } $root" in
  "proc "* | "devpts "* | "mqueue "* | "devtmpfs "* | "tmpfs "*" /" | "tmpfs "*" /newroot") continue ;;
  esac
  case "$folder" in
  "$state" | "$cache" | "$bus_folder") ;;
  *)
    fail "$folder can be written on the host"
    writable=$((writable + 1))
    ;;
  esac
done </proc/self/mountinfo
expect "nothing else of the host can be written" "0" "$writable"

allowed=" HOME USER PATH XDG_CONFIG_HOME XDG_CACHE_HOME XDG_RUNTIME_DIR DISPLAY XCURSOR_PATH XCURSOR_THEME MESA_SHADER_CACHE_DIR JAVA_TOOL_OPTIONS NIXOS_XDG_OPEN_USE_PORTAL NO_AT_BRIDGE DBUS_SESSION_BUS_ADDRESS LOCALE_ARCHIVE PWD OLDPWD SHLVL _ LANG LANGUAGE LC_ALL TZ GTK_THEME XCURSOR_SIZE XDG_CURRENT_DESKTOP @passedWhenSet@ "
names=$(env -0 | cut -z -d= -f1 | tr '\0' ' ')
foreign=0
for name in $names; do
  case "$allowed" in
  *" $name "*) ;;
  *)
    fail "the environment holds $name"
    foreign=$((foreign + 1))
    ;;
  esac
done
expect "the environment holds only the declared names" "0" "$foreign"

expect "the network is the host's" "$host_net_ns" "$(readlink /proc/self/ns/net)"
expect "the first process is the sandbox itself" "bwrap" "$(cat /proc/1/comm)"

if [ -e /dev/dri ]; then has_dri=yes; else has_dri=no; fi
expect "the GPU nodes are there when the host has them" "$host_has_dri" "$has_dri"

udev_says() {
  grep -qxF "E:$2" "/run/udev/data/c$(stat -c '%Hr:%Lr' "$1")"
}

others=0
for node in /dev/input/event* /dev/input/js* /dev/input/mouse* /dev/input/mice; do
  [ -e "$node" ] || continue
  udev_says "$node" ID_INPUT_JOYSTICK=1 || others=$((others + 1))
done
expect "no input device but a game controller is there" "0" "$others"

cameras=0
for node in /dev/video*; do
  [ -e "$node" ] || continue
  udev_says "$node" ID_V4L_CAPABILITIES=: || cameras=$((cameras + 1))
done
expect "no video device but a decoder is there" "0" "$cameras"

if [ -e "$outside_path" ]; then
  fail "the store shows $outside_path, which the app does not use"
else
  pass "the store shows only what the app uses"
fi

if DISPLAY="$host_display" xdpyinfo >/dev/null; then
  fail "the session's X server answers, so the app could read other programs' windows and keys"
else
  pass "the session's X server is out of reach"
fi

if xdpyinfo >/dev/null; then
  pass "the sandbox's own X server answers"
else
  fail "the sandbox's own X server does not answer"
fi

expect "text is encoded as on the host" "$host_charmap" "$(locale charmap)"

bus_call() {
  @gdbus@ call --session --dest "$1" --object-path "$2" --method "$3" "${@:4}"
}

if bus_call org.freedesktop.systemd1 /org/freedesktop/systemd1 org.freedesktop.DBus.Peer.Ping; then
  fail "the session's service manager answers, so the app could start a program outside"
else
  pass "the session's service manager is out of reach"
fi

portal=(org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop)
if bus_call "${portal[@]}" org.freedesktop.portal.OpenURI.OpenURI "" "no link" "{}"; then
  pass "the portal takes a link to open"
else
  fail "the portal takes no link to open"
fi

if bus_call "${portal[@]}" org.freedesktop.portal.OpenURI.SchemeSupported https "{}"; then
  fail "the portal does more with links than open them, so the app could have its own files run outside"
elif bus_call "${portal[@]}" org.freedesktop.DBus.Properties.Get org.freedesktop.portal.Background version; then
  fail "the portal answers beyond links, so the app could start itself at login or ask for the screen"
else
  pass "the portal does nothing but open links"
fi

screen_saver=(org.freedesktop.ScreenSaver /org/freedesktop/ScreenSaver)
if bus_call "${screen_saver[@]}" org.freedesktop.ScreenSaver.Inhibit nuvio-sandbox-probe "sandbox probe"; then
  pass "the screen can be kept on"
else
  fail "the screen cannot be kept on"
fi

if bus_call "${screen_saver[@]}" org.freedesktop.ScreenSaver.GetActive; then
  fail "the screen saver answers beyond keeping the screen on"
else
  pass "the screen saver does nothing but keep the screen on"
fi

if owned=$(bus_call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.RequestName org.mpris.MediaPlayer2.nuvio.sandboxprobe 4); then
  expect "a media-key name can be owned" "(uint32 1,)" "$owned"
else
  fail "a media-key name cannot be owned"
fi

if bus_call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.RequestName org.mpris.MediaPlayer2.sandboxprobe 4; then
  fail "another player's media-key name can be owned"
else
  pass "no other name can be owned"
fi

echo "failures: $failures"
[ "$failures" -eq 0 ]
