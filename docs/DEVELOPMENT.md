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

CI does it in a virtual machine on x86_64. On any machine with KVM:

```bash
nix build -L .#vm.sandboxed-plasma
```

The probe alone, in your own desktop session, where it meets your real devices:

```bash
nix run .#sandbox-proof
```

`.#unconfined` is the app with no sandbox, for comparing a failure inside it
with one outside.
