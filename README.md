# Nuvio Desktop (Nix)

A Nix flake that builds [Nuvio Desktop](https://github.com/NuvioMedia/NuvioDesktop)
from source. Nuvio is an open-source media app that turns your own addons into
a library with artwork, ratings and synced watch progress. The flake is for
anyone who wants the desktop app on NixOS on an ARM machine, where upstream
ships no build.

It is packaged for `aarch64-linux` and needs a Wayland session. It was tried on
a kernel with 16K pages; one with 4K pages has not been tried.

It is done when the app starts from its menu entry, plays video with the
machine's decoder, and reaches nothing it does not need. One check starts the
player with nothing around it and fails when its controls do not load; the
sandbox is proven by a probe run in a desktop session.

## What you get

- `nuvio`, the desktop app, with a menu entry and the `nuvio://` and
  `stremio://` link handlers.
- No torrent client. The build leaves the peer-to-peer path out and ships no
  torrent engine, so the app never joins a swarm; a torrent result plays only
  through a debrid service.
- The self-updater switched off. A new version arrives with this flake.
- Crash reports switched off at build time.
- A sandbox around the app: it sees its own two folders and nothing else of
  your home.
- One id for the menu entry, the window and the media keys, so the icon shows
  in all three.

## Install

Add the flake:

```nix
{
  inputs.nuvio-desktop = {
    url = "github:Daaboulex/nuvio-desktop-nix";
    inputs.nixpkgs.follows = "nixpkgs";
  };
}
```

Then add the overlay and install the package:

```nix
{
  nixpkgs.overlays = [ inputs.nuvio-desktop.overlays.default ];
  environment.systemPackages = [ pkgs.nuvio-desktop ];
}
```

To try it without installing anything, from a clone:

```bash
nix run .#default
```

## Where Nuvio writes

- Settings and sign-in tokens: `~/.config/nuvio`, as plain files.
- Cache, and the player library it unpacks at first start: `~/.cache/nuvio`.
- Downloads for offline viewing: `~/.config/nuvio/downloads`.

Nothing else is written: the Java runtime's own files in the home root land in
the sandbox and are gone when the app closes.

## What the sandbox allows

`nuvio` starts the app inside bubblewrap. The app gets:

- its two folders above, read and write, and an empty home around them;
- the network, which includes this machine's own services and your local
  network;
- sound, which includes the microphone;
- the GPU, the video decoders and the game controllers;
- an X server of its own, drawn into your Wayland session;
- on the session bus: opening a link in your browser, keeping the screen on,
  and its own media-key name.

It does not get your other files, your environment variables, the keyboard or
mouse devices, cameras, other programs' windows, the rest of the session bus,
or the parts of the Nix store it does not use.

## Known limits

- The app cannot open or save a file outside its two folders, so importing a
  subtitle font finds none.
- The button that opens the downloads folder, external players and the Discord
  status do nothing: each one needs a program outside the sandbox.
- A game controller has to be connected before the app starts.
- Usenet streaming and audio-based subtitle sync are missing: upstream ships
  those two parts for x86 only.
- A torrent stream cannot be played or downloaded directly, by design.
- An X11 session is not supported. Upstream forces the X11 backend, and the
  sandbox's own X server needs a Wayland session to draw into.
- Sign-in tokens are not kept in a keyring.

## When something does not work

Start `nuvio` from a terminal: the app logs there and keeps no log file.
`NUVIO_BRIDGE_DEBUG=1 nuvio` adds the player's own log, which names the
decoder each video uses.

## More

- [docs/DESIGN.md](docs/DESIGN.md): what the package changes in upstream's
  build, and why
- [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md): building, and moving to a new
  release
- [SECURITY.md](SECURITY.md): how to report a vulnerability

## License

This packaging flake is [MIT](./LICENSE) licensed. Upstream [Nuvio Desktop](https://github.com/NuvioMedia/NuvioDesktop) is GPL-3.0.
