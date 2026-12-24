> ⚠️ **100% vibecoded codebase**

# nix-tern

[Tern](https://stencil.so/tern), a terminal workspace, built from source and patched to work well on NixOS, with a NixOS module. For x86_64-linux.

Tern is made by [Stencil](https://github.com/stencil-hq/tern). This repository is unofficial: report problems with the package, the module or the patches here, not to Stencil.

## Patches

| Patch                                                      | What it does                                                                                                                                                           | Why                                                                                                                             |
| ---------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| [Managed settings](package/patches/managed-settings.patch) | Tern reads `/etc/tern/settings.json` on top of the user's settings, and never writes its values to the user's file.                                                    | Tern saves changes to its own `settings.json`, so that file can't be a link to the Nix store.                                   |
| [Nix store](package/patches/nix-store.patch)               | Tern writes the path of its link in the system profile into autostart entries and services, finds the tools it needs without a wrapper, and knows that Nix updates it. | The store path changes with every version, and garbage collection deletes the old one.                                          |
| [Pane scopes](package/patches/pane-scopes.patch)           | Each pane's program gets its own systemd scope.                                                                                                                        | Otherwise all panes share the scope of Tern's session daemon, and systemd-oomd kills all of them when one uses too much memory. |

## Setup

Add the input:

```nix
inputs.nix-tern.url = "github:mdarocha/nix-tern";
```

Then import the module in a NixOS configuration:

```nix
{ inputs, ... }:
{
  imports = [ inputs.nix-tern.nixosModules.default ];

  programs.tern = {
    enable = true;
    settings.font_size = 14;
  };
}
```

| Option                   | Description                                                           |
| ------------------------ | --------------------------------------------------------------------- |
| `programs.tern.enable`   | Install Tern and open `tern:` links with it.                          |
| `programs.tern.package`  | The Tern package. The default is built with this flake's own nixpkgs. |
| `programs.tern.settings` | Managed settings, with the keys of Tern's `settings.json`.            |

To try Tern without the module, run `nix run github:mdarocha/nix-tern`. This compiles Tern from source, which takes about an hour and 16 GB of memory.

### Managed settings

A key in `programs.tern.settings` wins over the user's own value, and Tern undoes changes to it. All other settings can still be changed in Tern. The module sets these defaults, which you can override:

| Setting                        | Default | Why                                                                                                      |
| ------------------------------ | ------- | -------------------------------------------------------------------------------------------------------- |
| `auto_update`                  | `false` | Tern can't replace itself in the Nix store.                                                              |
| `update_tools`                 | `false` | Tern would keep downloading new versions of omp and the other tools it manages into the home directory.  |
| `disasm.auto_provision_ghidra` | `false` | The Ghidra and JDK that Tern downloads don't run on NixOS.                                               |
| `first_run_prompts`            | `false` | The first window would offer to install omp and to sign in to Stencil. Both stay in the command palette. |

### What stays mutable

Tern keeps the user's settings and plugins in `~/.config/tern`, sessions and logs in `~/.local/state/tern`, the tools it manages in `~/.local/share/tern`, and caches in `~/.cache/tern`. The module doesn't touch any of them.

## Updates

A daily workflow looks for a new stable release of Tern, checks that the patches still apply, and opens a pull request that pins it in [`package/source.json`](package/source.json). To get a merged update, run `nix flake update nix-tern` in your configuration.

Tern's session daemon keeps running when you switch to a new version, so your panes stay open. `tern restart` moves the daemon and its windows to the new version without stopping the programs in the panes.

## Development

`nix develop` opens a shell with the tools and Git hooks. `update-tern` in that shell pins the latest release. `nix flake check` runs the linters, builds Tern, and opens a Tern window in a NixOS VM.

[`AGENTS.md`](AGENTS.md) explains how to change a patch and how to run one check. The inputs used only for development are in [`dev/flake.nix`](dev/flake.nix), so they don't end up in your lock file.

## License

[MIT](LICENSE), like Tern.
