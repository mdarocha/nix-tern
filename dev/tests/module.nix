# Only evaluates configurations, so it doesn't need a built Tern.
{
  lib,
  module,
  pkgs,
}:
let
  evalConfig =
    modules:
    (import "${pkgs.path}/nixos/lib/eval-config.nix" {
      system = null;
      modules = modules ++ [
        {
          nixpkgs.pkgs = pkgs;
          boot.isContainer = true;
          # The manual would list the options of the module.
          documentation.enable = false;
          system.stateVersion = lib.trivial.release;
        }
      ];
    }).config;

  toplevel = modules: (evalConfig modules).system.build.toplevel.drvPath;

  settingsFile =
    settings:
    (evalConfig [
      module
      {
        programs.tern = {
          enable = true;
          inherit settings;
        };
      }
    ]).environment.etc."tern/settings.json".source;

  overridden = {
    auto_update = true;
    git.auto_fetch_minutes = 15;
  };
in
assert lib.assertMsg (
  toplevel [ module ] == toplevel [ ]
) "the module changes the system when Tern is disabled";
pkgs.runCommand "tern-module" { nativeBuildInputs = [ pkgs.jq ]; } ''
  jq --exit-status '. == {
    auto_update: false,
    first_run_prompts: false,
    update_tools: false,
    disasm: { auto_provision_ghidra: false }
  }' ${settingsFile { }}

  jq --exit-status '. == {
    auto_update: true,
    first_run_prompts: false,
    update_tools: false,
    disasm: { auto_provision_ghidra: false },
    git: { auto_fetch_minutes: 15 }
  }' ${settingsFile overridden}

  touch $out
''
