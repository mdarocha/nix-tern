{ self }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkOption types;
  cfg = config.programs.tern;
  settingsFormat = pkgs.formats.json { };
in
{
  options.programs.tern = {
    enable = lib.mkEnableOption "Tern, Stencil's terminal workspace";

    package = mkOption {
      type = types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.tern;
      defaultText = lib.literalMD "`tern` from this flake, built with the flake's nixpkgs";
      description = "The Tern package. It carries the desktop entries, the icons and the handler for `tern:` links.";
    };

    settings = mkOption {
      inherit (settingsFormat) type;
      default = { };
      example = {
        font_size = 14;
        git.auto_fetch_minutes = 15;
      };
      description = ''
        Managed settings, with the keys of Tern's `settings.json`. They are
        written to `/etc/tern/settings.json`, which Tern reads on top of each
        user's `~/.config/tern/settings.json`: a key set here wins, and Tern
        never copies it to the user's file. All other settings can still be
        changed in Tern.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    programs.tern.settings = lib.mapAttrsRecursive (_: lib.mkDefault) {
      # Offers to install omp, which Tern would download, and to sign in to Stencil. Both stay in the command palette.
      first_run_prompts = false;
      # Tern can't replace itself in the store.
      auto_update = false;
      # omp and other tools, downloaded into the home directory as binaries for other distributions.
      update_tools = false;
      disasm = {
        # The Ghidra and JDK it downloads don't run on NixOS.
        auto_provision_ghidra = false;
        ghidra_install_dir = "${pkgs.ghidra}/lib/ghidra";
        ghidra_java_home = "${pkgs.openjdk25}/lib/openjdk";
        ghidra_python = (pkgs.python3.withPackages (ps: [ ps.pyghidra ])).interpreter;
      };
    };

    environment = {
      systemPackages = [ cfg.package ];

      etc."tern/settings.json".source = settingsFormat.generate "tern-settings.json" cfg.settings;
    };

    xdg.mime.defaultApplications."x-scheme-handler/tern" = lib.mkDefault "so.stencil.tern.url.desktop";
  };
}
