{
  description = "Unofficial flake that builds Stencil's Tern terminal from source, with patches for NixOS";

  nixConfig = {
    extra-substituters = [ "https://nix-tern.cachix.org" ];
    extra-trusted-public-keys = [
      "nix-tern.cachix.org-1:3bOr4gb93qEdbFCZI4IZX9eDyYg1hTkkmXlIGzDF4o0="
    ];
  };

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ flake-parts, self, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [ flake-parts.flakeModules.partitions ];

      systems = [ "x86_64-linux" ];

      flake.nixosModules.default = import ./modules/nixos.nix { inherit self; };

      perSystem =
        {
          config,
          lib,
          pkgs,
          ...
        }:
        {
          packages = {
            default = config.packages.tern;
            tern = pkgs.callPackage ./package {
              rustToolchain = (inputs.rust-overlay.lib.mkRustBin { } pkgs).fromRustupToolchain {
                channel = (lib.importJSON ./package/source.json).rustToolchain;
                profile = "minimal";
              };
            };
          };
        };

      # Keeps the inputs only development needs out of the lock files of users.
      partitions.dev = {
        extraInputsFlake = ./dev;
        module = ./dev/flake-module.nix;
      };
      partitionedAttrs = {
        checks = "dev";
        devShells = "dev";
      };
    };
}
