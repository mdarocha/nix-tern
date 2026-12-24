{
  description = "Inputs for the checks and development shell of nix-tern";

  # Their modules use the nixpkgs of the main flake.
  inputs = {
    devshell = {
      url = "github:numtide/devshell";
      inputs.nixpkgs.follows = "";
    };
    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs = {
        nixpkgs.follows = "";
        flake-compat.follows = "";
      };
    };
  };

  outputs = _: { };
}
