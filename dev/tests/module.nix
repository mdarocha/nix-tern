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
    disasm.ghidra_install_dir = "/opt/ghidra";
    git.auto_fetch_minutes = 15;
  };

  disasm = {
    auto_provision_ghidra = false;
    ghidra_install_dir = "${pkgs.ghidra}/lib/ghidra";
    ghidra_java_home = "${pkgs.openjdk25}/lib/openjdk";
    ghidra_python = (pkgs.python3.withPackages (ps: [ ps.pyghidra ])).interpreter;
  };
in
assert lib.assertMsg (
  toplevel [ module ] == toplevel [ ]
) "the module changes the system when Tern is disabled";
pkgs.runCommand "tern-module" { nativeBuildInputs = [ pkgs.jq ]; } ''
  jq --exit-status --argjson disasm ${lib.escapeShellArg (builtins.toJSON disasm)} '. == {
    auto_update: false,
    first_run_prompts: false,
    update_tools: false,
    disasm: $disasm
  }' ${settingsFile { }}

  jq --exit-status --argjson disasm ${lib.escapeShellArg (builtins.toJSON disasm)} '. == {
    auto_update: true,
    first_run_prompts: false,
    update_tools: false,
    disasm: ($disasm + { ghidra_install_dir: "/opt/ghidra" }),
    git: { auto_fetch_minutes: 15 }
  }' ${settingsFile overridden}

  test -e ${disasm.ghidra_install_dir}/Ghidra/Features/PyGhidra/lib/PyGhidra.jar
  grep --quiet '^JAVA_VERSION="25' ${disasm.ghidra_java_home}/release
  ${disasm.ghidra_python} -c 'import pyghidra'

  touch $out
''
