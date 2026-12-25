> ⚠️ **100% vibecoded codebase**

# nix-tern

An unofficial Nix flake for [Tern](https://stencil.so/tern), the terminal workspace by Stencil. It builds [the official source code](https://github.com/stencil-hq/tern) with a few [patches](#patches) for NixOS, and has a NixOS module. For x86_64-linux.

> [!NOTE]
> Stencil isn't involved in this flake. Report problems you have with it [here](https://github.com/mdarocha/nix-tern/issues), even if they look like bugs in Tern, because the patches can cause them.

## Patches

These are the only changes to Tern's source code. They were written for this flake and aren't part of Tern.

| Patch                                                      | What it does                                                                                                                                                           | Why                                                                                                                             |
| ---------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| [Managed settings](package/patches/managed-settings.patch) | Tern reads `/etc/tern/settings.json` on top of the user's settings, and never writes its values to the user's file.                                                    | Tern saves changes to its own `settings.json`, so that file can't be a link to the Nix store.                                   |
| [Nix store](package/patches/nix-store.patch)               | Tern writes the path of its link in the system profile into autostart entries and services, finds the tools it needs without a wrapper, and knows that Nix updates it. | The store path changes with every version, and garbage collection deletes the old one.                                          |
| [Pane scopes](package/patches/pane-scopes.patch)           | Each pane's program gets its own systemd scope.                                                                                                                        | Otherwise all panes share the scope of Tern's session daemon, and systemd-oomd kills all of them when one uses too much memory. |
| [Crash reports](package/patches/crash-reports.patch)       | Tern doesn't send crash reports to Stencil by default.                                                                                                                 | They contain recent log lines and system details, and Stencil can't fix problems of a patched build.                            |
| [Ghidra runtime](package/patches/ghidra-runtime.patch)     | Settings name the JDK and the Python that Tern runs Ghidra with.                                                                                                       | Tern otherwise needs `JAVA_HOME` in its environment, and a Python environment that it creates itself.                           |

### Crash reports

When Tern crashes or freezes, it writes a report to `~/.local/state/tern/logs/crashes`. Upstream's build sends it to Stencil, with recent log lines and details of your system and GPU. This package doesn't, unless you turn on **Send crash reports** in Tern's settings or set `programs.tern.settings.crash_reports = true`.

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

Set up the [binary cache](#binary-cache) before you enable Tern.

To try Tern without the module, run `nix run github:mdarocha/nix-tern`. Nix asks whether to use the binary cache, which works if you are a [trusted user](https://nix.dev/manual/nix/latest/command-ref/conf-file.html#conf-trusted-users) or have set it up. Otherwise, it compiles Tern from source.

### Binary cache

CI builds Tern on `main` and pushes it to [nix-tern.cachix.org](https://app.cachix.org/cache/nix-tern), so a new version is there about an hour after it's merged. Without the cache, Nix compiles Tern on your machine, which takes about an hour and 16 GB of memory. Add it to your NixOS configuration:

```nix
nix.settings = {
  substituters = [ "https://nix-tern.cachix.org" ];
  trusted-public-keys = [
    "nix-tern.cachix.org-1:3bOr4gb93qEdbFCZI4IZX9eDyYg1hTkkmXlIGzDF4o0="
  ];
};
```

> [!IMPORTANT]
> Switch to a configuration with these settings before you enable `programs.tern`. The settings only apply after a switch, so a first switch with both compiles Tern.

> [!WARNING]
> Don't override this flake's nixpkgs with `inputs.nix-tern.inputs.nixpkgs.follows`. Tern is then a different build, which the cache doesn't have.

### Managed settings

A key in `programs.tern.settings` wins over the user's own value, and Tern undoes changes to it. All other settings can still be changed in Tern. The module sets these defaults, which you can override:

| Setting                        | Default                             | Why                                                                                                      |
| ------------------------------ | ----------------------------------- | -------------------------------------------------------------------------------------------------------- |
| `auto_update`                  | `false`                             | Tern can't replace itself in the Nix store.                                                              |
| `update_tools`                 | `false`                             | Tern would keep downloading new versions of omp and the other tools it manages into the home directory.  |
| `disasm.auto_provision_ghidra` | `false`                             | The Ghidra and JDK that Tern downloads don't run on NixOS.                                               |
| `disasm.ghidra_install_dir`    | Ghidra from nixpkgs                 | Tern doesn't find Ghidra in the Nix store.                                                               |
| `disasm.ghidra_java_home`      | JDK 25 from nixpkgs                 | Ghidra needs it, and Tern would only look in `JAVA_HOME`.                                                |
| `disasm.ghidra_python`         | Python with `pyghidra` from nixpkgs | Tern would create a Python environment in the home directory.                                            |
| `first_run_prompts`            | `false`                             | The first window would offer to install omp and to sign in to Stencil. Both stay in the command palette. |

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
