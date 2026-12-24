{ inputs, ... }:
{
  imports = [
    inputs.devshell.flakeModule
    inputs.git-hooks.flakeModule
  ];

  perSystem =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      checks = {
        inherit (config.packages) tern;

        # Fails in seconds; the package first fetches a toolchain and its dependencies.
        patches = pkgs.runCommand "tern-patches" { inherit (config.packages.tern) src patches; } ''
          cp --recursive --no-preserve=mode $src source
          cd source
          for patch in $patches; do
            patch --strip=1 --input="$patch"
          done
          touch $out
        '';
      }
      // import ./tests { inherit inputs lib pkgs; };

      pre-commit.settings = {
        # Reformatting a patch breaks it.
        excludes = [ "\\.patch$" ];

        hooks = {
          actionlint.enable = true;
          deadnix.enable = true;
          nixfmt.enable = true;
          prettier.enable = true;
          ruff.enable = true;
          ruff-format.enable = true;
          statix.enable = true;
        };
      };

      devshells.default = {
        devshell = {
          name = "nix-tern";
          startup.pre-commit = lib.noDepEntry config.pre-commit.installationScript;
          packages = [
            pkgs.git
            pkgs.openssl
            pkgs.python3
            pkgs.ruff
            config.pre-commit.settings.package
          ];
        };

        commands = [
          {
            name = "update-tern";
            help = "Pin the latest stable release of Tern";
            command = ''exec python3 "$PRJ_ROOT/package/update.py" "$@"'';
          }
        ];
      };
    };
}
