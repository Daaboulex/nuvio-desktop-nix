# Nuvio Desktop for NixOS

[Nuvio](https://nuvio.tv) turns your own addons into one library with artwork, ratings and synced watch progress. This flake builds the desktop app from source for NixOS, where upstream ships nothing, and keeps it in a sandbox. It is done when the app starts from the menu, plays video on the graphics chip and sees only its own files.

| | |
| --- | --- |
| **Systems** | `aarch64-linux` and `x86_64-linux`; CI builds and starts the app on both |
| **Desktop** | Any Wayland session |
| **Left out** | Torrent client, self-updater, crash reports |

## Install

```nix
{
  inputs.nuvio-desktop = {
    url = "github:Daaboulex/nuvio-desktop-nix";
    inputs.nixpkgs.follows = "nixpkgs";
  };
}
```

```nix
{
  nixpkgs.overlays = [ inputs.nuvio-desktop.overlays.default ];
  environment.systemPackages = [ pkgs.nuvio-desktop ];
}
```

To try it first, from a clone: `nix run .#default`

## The sandbox

| Nuvio can | Nuvio cannot |
| --- | --- |
| Use the network, sound, the GPU and its video decoder | See your other files or environment variables |
| Read game controllers | Read the keyboard and mouse devices or a camera |
| Open links, keep the screen on, answer the media keys | See other windows or use the rest of the session bus |

## Where it keeps things

| What | Where |
| --- | --- |
| Settings and sign-in, as plain files | `~/.config/nuvio` |
| Downloads | `~/.config/nuvio/downloads` |
| Cache | `~/.cache/nuvio` |

## Known limits

- Connect a game controller before you start the app.
- These need something outside the sandbox and do nothing: subtitle font import, the downloads folder button, external players, Discord status.
- A torrent plays only through a debrid service.
- X11 sessions are not supported.
- Hardware video decoding is proven on `aarch64-linux` only.
- On ARM, subtitles cannot be synced by audio: upstream ships that library for x86 only.

## When something does not work

| Command | Shows |
| --- | --- |
| `nuvio` | The app's log, in the terminal |
| `NUVIO_BRIDGE_DEBUG=1 nuvio` | The player's log too, with the decoder each video uses and full links, so do not share it |

## More

- [docs/DESIGN.md](docs/DESIGN.md): what the build changes, and why
- [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md): building, and moving to a new release
- [SECURITY.md](SECURITY.md): how to report a vulnerability

## License

The packaging is [MIT](./LICENSE). [Nuvio Desktop](https://github.com/NuvioMedia/NuvioDesktop) itself is GPL-3.0.
