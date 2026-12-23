{
  description = "The island protocol: its specification, wire format and test vectors";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    core-flake = {
      url = "github:purplenoodlesoop/core-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { core-flake, ... }:
    core-flake.lib.evalFlake {
      perSystem.imports = [
        core-flake.nixosModules.tasks
        ./nix/proto.nix
        ./nix/vectors.nix
        ./nix/fmt.nix
      ];

      topLevel.lib = {
        proto = ./proto;
        vectors = ./vectors/vectors.json;
      };
    };
}
