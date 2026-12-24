{
  inputs,
  lib,
  pkgs,
}:
let
  args = {
    inherit lib pkgs;
    module = inputs.self.nixosModules.default;
  };
in
{
  module = import ./module.nix args;
  vm = import ./vm.nix args;
}
