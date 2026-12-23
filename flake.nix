{
  description = "private island: an implementation of the island protocol, a private WireGuard network with a coordinator of our own";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    core-flake = {
      url = "github:purplenoodlesoop/core-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Its nixpkgs stays its own: the programs are then what was tested here, whichever nixpkgs a
    # host has these follow.
    kelp = {
      url = "github:purplenoodlesoop/kelp/9388c84a95b69f51287b9f68d7a921ce77068aa4";
      inputs.core-flake.follows = "core-flake";
    };
    protocol = {
      url = "github:island-protocol/island";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.core-flake.follows = "core-flake";
    };
    # The last one with the backend in Haskell. Machine tests take an island over from it.
    before-kelp.url = "github:island-protocol/private-island/283b7783e68de7778f122d7136717ddc330e45fa";
  };

  outputs =
    {
      self,
      nixpkgs,
      core-flake,
      kelp,
      protocol,
      before-kelp,
      ...
    }:
    core-flake.lib.evalFlake {
      specialArgs = {
        inherit
          before-kelp
          kelp
          nixpkgs
          protocol
          self
          ;
      };

      perSystem.imports = [
        core-flake.nixosModules.tasks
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

      topLevel.nixosModules = rec {
        island = import ./nixos/module.nix self;
        default = island;
      };
    };
}
