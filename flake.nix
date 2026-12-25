{
  description = "island: a private, post-quantum WireGuard network that its owner runs, with its protocol";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    core-flake = {
      url = "github:purplenoodlesoop/core-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Its inputs stay its own: the programs are then what was tested here, whichever nixpkgs a host
    # has these follow. Kelp builds with one Go, and its core-flake brings that too.
    kelp.url = "github:purplenoodlesoop/kelp/fafa7474c76cbfd5bcdbedcdcdffb54d7e7e016f";
  };

  outputs =
    {
      self,
      nixpkgs,
      core-flake,
      kelp,
      ...
    }:
    let
      # What another implementation needs too.
      protocol = {
        proto = ./protocol/proto;
        vectors = ./protocol/vectors/vectors.json;
      };
    in
    core-flake.lib.evalFlake {
      specialArgs = {
        inherit
          kelp
          nixpkgs
          protocol
          self
          ;
      };

      perSystem.imports = [
        core-flake.nixosModules.tasks
        ./nix/protocol.nix
        ./nix/proto.nix
        ./nix/backend.nix
        ./nix/bundle.nix
        ./nix/bundle-vm-test.nix
        ./nix/fmt.nix
        ./nix/machine-tests.nix
        ./nix/android.nix
        ./nix/macos.nix
        ./nix/release.nix
        ./nix/linux-app.nix
      ];

      topLevel = {
        lib = protocol;
        nixosModules = rec {
          island = import ./nixos/module.nix self;
          default = island;
        };
      };
    };
}
