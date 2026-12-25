# nix-tern

An unofficial flake that builds Stencil's [Tern](https://github.com/stencil-hq/tern) from source with a few patches, and exports a NixOS module.

- `package/`: the package, its pinned version (`source.json`), the patches, and `update.py`, which a daily workflow runs.
- `modules/nixos.nix`: `programs.tern`.
- `dev/`: checks, Git hooks and the development shell. Its inputs have their own lock file, so users of the flake don't get them.

## Invariants

- Upstream releases almost daily and an automated pull request bumps the version, so every patch **MUST** survive that: change as few existing lines as possible, put new code in new files or at the end of a file, and don't reformat.
- The patches **MUST** touch different hunks. Each one applies to the pinned version alone, and all of them apply in the order that `package/default.nix` lists.
- A patch starts with a short header that says what it does and why, and follows upstream's `AGENTS.md`, as if it could be merged there.
- **NEVER** wrap Tern in a script that changes files in `$HOME`. Behavior belongs in a patch, configuration in the managed settings.
- `modules/nixos.nix` sets defaults only for what can't work on NixOS, with `mkDefault`. Personal preferences belong in the user's configuration.
- The flake **MUST** evaluate without import from derivation: `rustToolchain` in `source.json` is a copy of the channel in upstream's `rust-toolchain.toml`, which `update.py` keeps in sync.
- The module takes its package from this flake, built with the flake's own nixpkgs. A user's nixpkgs would give a different build.
- CI pushes what it builds on `main` to the `nix-tern` Cachix cache. Pull requests only pull. `CACHIX_AUTH_TOKEN` **MUST** only be passed to the nix-magic-setup step.

## Changing a patch

```sh
git clone https://github.com/stencil-hq/tern && cd tern
git checkout "$(jq -r .rev ../nix-tern/package/source.json)"
git apply ../nix-tern/package/patches/pane-scopes.patch
# edit
git add --intent-to-add .
git diff > /tmp/pane-scopes.diff
```

Replace the diff below the header of the patch with the new one. Then check that all patches still apply together, without building Tern:

```sh
nix build .#checks.x86_64-linux.patches
```

## Checks

`nix flake check` runs all of them. It builds Tern if the [binary cache](README.md#binary-cache) doesn't have it, for example after a change to a patch, which takes about an hour and 16 GB of memory. To run one:

```sh
nix build .#checks.x86_64-linux.pre-commit # linters and formatters
nix build .#checks.x86_64-linux.patches    # applies the patches
nix build .#checks.x86_64-linux.module     # evaluates the module, without building Tern
nix build .#checks.x86_64-linux.vm         # opens a Tern window in a NixOS VM; its screenshot is in result/
```

`nix flake check --no-build` fails with "path is not valid" when the inputs of `dev/` aren't in the store yet. Evaluate a check first.

Without KVM, pass `--option system-features "kvm nixos-test benchmark big-parallel"` to run the VM test in slower emulation, which takes a few minutes.
