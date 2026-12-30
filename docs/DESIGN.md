# Design

## Where the package comes from

[package.nix](../package.nix) starts from the
draft nixpkgs pull request 543092, which packaged release 0.1.39 for x86. This
flake carries it until nixpkgs ships the app.

## What the build changes

Each edit is a `substituteInPlace --replace-fail`, so a release that moves the
line fails the build and names it.

- The self-updater is off. It downloads a new version and runs it with no
  checksum, and a store path cannot be replaced in place.
- The peer-to-peer path is off. A torrent client shows the network address of
  the machine to everyone sharing the same file, and upstream asks to turn it
  on with one button whenever a debrid service cannot take a result. With the
  switch off at build time the button, the setting and torrent downloads are
  gone, and no engine library is packaged. The `no-torrent-engine` check fails
  when one reaches the output.
- A link in the app's output keeps its host and loses the rest. Upstream logs
  the address of every addon it loads, and a private addon carries its key in
  that address, so the key ended up in the system log. The output streams cut it
  ([HostOnlyLinksStream.kt](../HostOnlyLinksStream.kt)), so a new log line in a
  later release is covered too. The `log-holds-no-private-link` check starts the
  app with such an address and fails when the log holds more than the host.
- The Android subprojects leave the Gradle build. They need the Android SDK
  and the desktop app uses nothing from them.
- The Usenet engine is built from its own source
  ([usenet-engine.nix](../usenet-engine.nix)) and handed to the app by path.
  Upstream packs a prebuilt x86 program into the app, which finds no loader on
  NixOS, and has none for ARM.
- Upstream's prebuilt engine libraries are removed before the build, so none
  can reach the output.
- The macOS and Windows libraries are dropped as the source is downloaded.
  Upstream keeps them in Git LFS, and GitHub's archive of one release held the
  files at first and only pointers to them later. Without them the source has
  one hash in both cases.
- The window, the menu entry and the media keys carry one id,
  `com.nuvio.media.desktop`. Upstream gives each a name of its own, and a
  desktop that finds a window's icon through its menu entry then shows a
  placeholder.

The launcher also hands the app a database of file types. The player's controls
are a web page loaded from a file, and without that database WebKit shows its
source as text over the video. A desktop usually provides one; the sandbox and
a bare session do not. The `player-starts-bare` check plays a clip in a session
with no desktop data and fails when the controls do not load.

## The build constants

Upstream's build reads its backend address and its public client identifiers
from `local.properties`, which its own releases fill from CI. The build here
reads the same values out of upstream's published release, pinned by hash, so
sign-in and the metadata services work as in the official app and no key is
kept in this repository.

The class holding the two crash-report addresses is not read. The app then
reports nothing, and its setting for crash reports disappears. The
`no-crash-report-address` check fails when the constants name one.

## The dependency lock

`deps.json` records every file Gradle downloads, with its hash. It also holds
the two speech-library files upstream's build downloads from a release page.
One of those files is named after the processor, so the lock is recorded in two
passes: the build itself, then its dependency list as the other processor.

## Java

Upstream compiles the app with Java 25 and its media player library with
Java 17. The build gives Gradle both and forbids it to download one.

## The sandbox

The app shows web content, runs addon scrapers written in JavaScript and keeps
its sign-in tokens in plain files, so it starts inside bubblewrap with an empty
home, a cleared environment and its own two folders. [sandbox.nix](../sandbox.nix)
declares what it may reach, and the packaging standard's
[sandbox](https://github.com/Daaboulex/nix-packaging-standard/blob/main/docs/packaging/sandbox.md)
writes the launcher. `package.nix` builds the app with no sandbox, and the
flake's default package is that app behind the declared one.

The app is an X11 program, and the session's X server would let it read every
other X11 program's windows and keys. The launcher starts an X server for the
app alone, xwayland-satellite, which draws into the Wayland session. It listens
in the sandbox's own `/tmp` and on no abstract socket: the network is shared
with the host, so an abstract one would be reachable from outside and would
stop a second start.

Devices are passed one by one, by what udev says they are: an input device only
when it is a game controller, a video device only when it captures nothing,
which is how a decoder differs from a camera. The list is made at the start, so
a controller connected later is not seen.

Only the store paths the app needs are visible. The store is readable by every
user and can hold the source of a private configuration.

The session bus is reached through xdg-dbus-proxy. With the whole bus an app
can ask the session's service manager to run a program outside the sandbox.
The filter passes single calls: opening a link through the portal, the two idle
inhibitors the app asks for during playback, and the media-key name the app
owns. The portal's call for opening a file is left out, because the app could
have a file it wrote opened by a program outside. The button for the downloads
folder needs that call and does nothing.

During playback the app also starts `systemd-inhibit`, which needs the system
bus and finds none in here. Nothing is lost by that: on Plasma and GNOME the
idle inhibitors above hold off the suspend after idle time as well as the lock.

`/sys` is visible and read-only: the GPU driver, the decoder and the controller
library look their devices up there. The machine id is a constant, because the
media-key library needs one and the real one identifies the machine.

Java preferences are pointed into the app's config folder, because the
sandbox's home does not outlast the app.

No check can run bubblewrap inside the Nix build sandbox, so the proof runs in
a virtual machine with a Plasma session, `vm.sandboxed-plasma`. A probe inside
the sandbox tests what an app in there can see and reach, and the same probe
with no sandbox has to fail. Then the app opens its window from inside the
sandbox and plays a video. CI runs it on x86_64.
