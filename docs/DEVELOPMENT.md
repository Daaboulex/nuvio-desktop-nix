# Development

## Build and check

```bash
nix flake check --no-eval-cache
```

```bash
nix build .#default
```

## Moving to a new release

```bash
scripts/update.sh
```

It reads upstream's newest release, sets the version and hashes in
[package.nix](../package.nix) and, when upstream moved its Usenet engine, in
[usenet-engine.nix](../usenet-engine.nix). Then it records the dependency lock
again, runs the checks and builds the app. It changes nothing when no newer
release exists.

Then start the app and play a video.

## Prove the sandbox

In a desktop session:

```bash
nix run .#sandbox-proof
```

`.#unconfined` is the app with no sandbox, for comparing a failure inside it
with one outside.
